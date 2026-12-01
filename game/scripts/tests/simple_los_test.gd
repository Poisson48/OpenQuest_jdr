extends SceneTree

## Tests headless de la ligne de vue (LOS) sur la carte 2D SIMPLE (task-13).
##
## Lancement (SANS --quit, le script quitte lui-même) :
##   Godot_v4.7.2-stable_win64_console.exe --headless --path game \
##       --user-data-dir .test_userdata --script res://scripts/tests/simple_los_test.gd
##
## Couverture :
##   - segments MapVision de la démo auberge (murs + porte) et murs implicites
##     des tuiles `wall` (blocage effectif) ;
##   - `GameData.recompute_dynamic_fog` : visibleNow + mémoire fogRevealed ;
##   - porte fermée bloque la vue / ouverte laisse voir, `toggle_map_door`
##     bascule l'état et la ligne de vue ;
##   - filtre vue joueur : PNJ hors LOS absents, jeton du groupe toujours visible,
##     MJ voit tout ;
##   - fallback `losEnabled=false` inchangé ;
##   - rendu pixel SubViewport (3 états brume/souvenir/visible), sans crash.
##
## Hors headless : capture docs/screenshots/carte_2d_los_joueur.png.

const VisionScript := preload("res://scripts/maps/map_vision.gd")
const RegistryScript := preload("res://scripts/session/tools/session_tool_registry.gd")
const MAP_INTERACTIVE_PATH := "res://scripts/interactive_map.gd"

const AUBERGE := "demo-auberge-simple"
const FOG_ONLY_MAP := "demo-crypte-brumeval"
const DOOR_ID := "porte-auberge"
const VIEW_SIZE := Vector2i(960, 600)
const OUT_DOCS := "res://../docs/screenshots"
const CAPTURE := "carte_2d_los_joueur"

var _failed := false
var _checks := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var gd = get_root().get_node("GameData")
	var md = get_root().get_node("MapData")
	gd.reload_builtin_scenarios()

	_test_registry()
	var map_def: Dictionary = md.get_by_id(AUBERGE)
	_assert("auberge_map_present", not map_def.is_empty())
	if map_def.is_empty():
		_finish()
		return
	_assert("auberge_los_enabled", bool(map_def.get("losEnabled", false)))
	_assert("auberge_fog_enabled", bool(map_def.get("fogEnabled", false)))
	_test_vision_segments(map_def)
	_bind_map(gd, [AUBERGE])
	_test_recompute(gd)
	_test_door_toggle(gd)
	_test_player_filter(gd, md)
	_test_fallback(gd, md)
	await _test_rendering(gd, md)
	await _test_stage_and_toolbar(gd, md)
	if DisplayServer.get_name() != "headless":
		await _capture(gd, md)
	_finish()

# ---------------------------------------------------------------------------
# Infrastructure
# ---------------------------------------------------------------------------

func _assert(label: String, ok: bool) -> void:
	_checks += 1
	print(("OK " if ok else "FAIL ") + label)
	if not ok:
		_failed = true

func _finish() -> void:
	if _failed:
		print("simple_los_test:FAIL (%d checks)" % _checks)
		quit(1)
	else:
		print("simple_los_test:PASS (%d checks)" % _checks)
		quit(0)

func _party() -> Array:
	return [
		{"id": "hero-1", "name": "Aria", "hp": 12, "isPlayer": true, "isHuman": true, "clientId": "j1"},
		{"id": "hero-2", "name": "Thorin", "hp": 14, "isPlayer": true, "isHuman": true, "clientId": "j2"},
	]

func _bind_map(gd, map_ids: Array) -> void:
	gd.active_game = {
		"id": "test-simple-los", "status": "playing", "scenarioId": "demo-valbois",
		"mapIds": map_ids.duplicate(), "gmType": "human", "questFormat": "oneshot",
		"party": _party(),
		"mapPlayState": {}, "mapNavigation": {"view": "local"}, "mapModeOverrides": {},
	}
	gd.ensure_map_play_state()

func _kale_token(entry: Dictionary) -> Dictionary:
	for token_variant in entry.get("tokens", []):
		if token_variant is Dictionary and str((token_variant as Dictionary).get("memberId", "")) == "char-kael":
			return token_variant
	return {}

func _has_cell(cells: Array, key: String) -> bool:
	return cells.has(key)

# ---------------------------------------------------------------------------
# 1. Registre : outil Porte (MJ, simple)
# ---------------------------------------------------------------------------

func _test_registry() -> void:
	_assert("registry_door_gm_simple", RegistryScript.is_available(RegistryScript.DOOR, "simple", true))
	_assert("registry_door_not_player", not RegistryScript.is_available(RegistryScript.DOOR, "simple", false))
	_assert("registry_door_not_complex", not RegistryScript.is_available(RegistryScript.DOOR, "complex", true))
	_assert("registry_door_place_tool", RegistryScript.is_place_tool({ "mode": RegistryScript.DOOR }))
	_assert("registry_door_to_simple", str(RegistryScript.to_simple_tool({ "mode": RegistryScript.DOOR }).get("mode", "")) == RegistryScript.DOOR)
	_assert("registry_door_def_label", not str(RegistryScript.label(RegistryScript.DOOR)).is_empty())

# ---------------------------------------------------------------------------
# 2. Segments MapVision (murs, porte, tuiles wall)
# ---------------------------------------------------------------------------

func _test_vision_segments(map_def: Dictionary) -> void:
	var doors: Array = VisionScript.doors(map_def)
	_assert("doors_present", doors.size() == 1)
	_assert("door_id", doors.size() == 1 and str((doors[0] as Dictionary).get("id", "")) == DOOR_ID)
	var segments: Array = VisionScript.wall_segments(map_def)
	_assert("wall_segments_present", segments.size() >= 6)
	# Porte fermée : bloque ; porte ouverte : ne bloque plus.
	var door: Dictionary = map_def.get("walls", [])[5] if (map_def.get("walls", []) as Array).size() > 5 else {}
	if door.is_empty():
		for wall_variant in map_def.get("walls", []):
			if wall_variant is Dictionary and str((wall_variant as Dictionary).get("id", "")) == DOOR_ID:
				door = wall_variant
	var closed_seg: Dictionary = VisionScript.segment_of(door)
	_assert("door_closed_blocks", bool(closed_seg.get("blocks", false)))
	var open_door: Dictionary = door.duplicate(true)
	open_door["open"] = true
	var open_seg: Dictionary = VisionScript.segment_of(open_door)
	_assert("door_open_does_not_block", not bool(open_seg.get("blocks", true)))
	# Murs implicites en tuiles : le contour de l'auberge est en tuiles `wall`.
	var tile_segments: Array = VisionScript.tile_wall_segments(map_def)
	_assert("tile_wall_segments_present", not tile_segments.is_empty())
	var all_block := true
	for segment_variant in tile_segments:
		if not bool((segment_variant as Dictionary).get("blocks", false)):
			all_block = false
	_assert("tile_wall_segments_block", all_block)
	# Test isolé : une colonne de tuiles wall doit couper la vue.
	var synthetic := _synthetic_tile_wall_map()
	var sources := [{ "pos": Vector2(4, 6), "radius": 8.0 }]
	var without_tiles: Array = VisionScript.visible_cells_multi(synthetic, sources, [])
	var with_tiles: Array = VisionScript.visible_cells_multi(synthetic, sources, VisionScript.tile_wall_segments(synthetic))
	_assert("tile_walls_without_blocks", without_tiles.has("12,6"))
	_assert("tile_walls_block_los", not with_tiles.has("12,6"))
	# Ligne de vue directe à travers la colonne.
	_assert("tile_walls_has_los_false", not VisionScript.has_line_of_sight(synthetic, Vector2(4, 6), Vector2(12, 6), VisionScript.tile_wall_segments(synthetic)))

func _synthetic_tile_wall_map() -> Dictionary:
	var width := 13
	var height := 13
	var tiles: Array = []
	tiles.resize(width * height)
	tiles.fill("floor")
	for y in range(height):
		tiles[y * width + 8] = "wall"
	return {
		"id": "test-tile-walls",
		"width": width,
		"height": height,
		"tiles": tiles,
		"walls": [],
		"renderMode": "simple",
		"mapKind": "local",
	}

# ---------------------------------------------------------------------------
# 3. Recompute dynamique (visibleNow + mémoire)
# ---------------------------------------------------------------------------

func _test_recompute(gd) -> void:
	_assert("los_enabled_gd", gd.is_los_enabled(AUBERGE))
	_assert("visible_now_empty_initially", (gd.get_visible_now_cells(AUBERGE) as Array).is_empty())
	var visible: Array = gd.ensure_dynamic_fog(AUBERGE)
	_assert("visible_now_filled", not visible.is_empty())
	_assert("visible_now_equals_recompute", gd.get_visible_now_cells(AUBERGE) == visible)
	# Kael (8,9) et les PNJ de la salle sont visibles ; le seuil hors porte non.
	_assert("visible_token_cell", _has_cell(visible, "8,9"))
	_assert("visible_npc_corbin", _has_cell(visible, "4,4"))
	_assert("visible_npc_rosa", _has_cell(visible, "11,7"))
	_assert("closed_door_blocks_outside", not _has_cell(visible, "8,11"))
	_assert("wall_tile_blocks_edge", not _has_cell(visible, "0,9"))
	_assert("wall_tile_blocks_corner", not _has_cell(visible, "13,11"))
	# Mémoire du brouillard : tout ce qui est visible est mémorisé.
	var entry: Dictionary = gd.get_map_play_entry(AUBERGE)
	var memory: Array = entry.get("fogRevealed", [])
	var memory_ok := true
	for key in visible:
		if not memory.has(key):
			memory_ok = false
			break
	_assert("fog_memory_contains_visible", memory_ok)
	# Ligne de vue directe : la porte fermée coupe, les tuiles wall coupent aussi.
	_assert("los_closed_door_false", not gd.has_line_of_sight(AUBERGE, Vector2(8, 9), Vector2(8, 11)))
	_assert("los_inside_true", gd.has_line_of_sight(AUBERGE, Vector2(8, 9), Vector2(4, 4)))
	# Carte prête pour la LOS : segments de tuiles exposés.
	var los_map: Dictionary = gd.build_los_map(AUBERGE)
	_assert("build_los_map_segments", (los_map.get("losTileSegments", []) as Array).size() > 0)
	_assert("map_all_cells_gm", gd.get_session_explored_cells(AUBERGE, true).size() == 16 * 12)

# ---------------------------------------------------------------------------
# 4. Portes : bascule + impact LOS + mémoire
# ---------------------------------------------------------------------------

func _test_door_toggle(gd) -> void:
	_assert("door_initially_closed", not gd.is_door_open(AUBERGE, DOOR_ID))
	var opened: bool = gd.toggle_map_door(AUBERGE, DOOR_ID)
	_assert("door_toggle_opens", opened)
	_assert("door_state_open", gd.is_door_open(AUBERGE, DOOR_ID))
	var visible: Array = gd.get_visible_now_cells(AUBERGE)
	_assert("open_door_lets_sight_through", _has_cell(visible, "8,11"))
	_assert("los_open_door_true", gd.has_line_of_sight(AUBERGE, Vector2(8, 9), Vector2(8, 11)))
	_assert("door_states_payload", bool(gd.get_map_door_states(AUBERGE).get(DOOR_ID, false)))
	# Mémoire : la case vue par la porte ouverte reste mémorisée une fois fermée.
	var closed: bool = gd.toggle_map_door(AUBERGE, DOOR_ID)
	_assert("door_toggle_closes", not closed)
	_assert("door_state_closed", not gd.is_door_open(AUBERGE, DOOR_ID))
	_assert("closed_door_blocks_again", not _has_cell(gd.get_visible_now_cells(AUBERGE), "8,11"))
	_assert("memory_keeps_seen_cell", (gd.get_map_play_entry(AUBERGE).get("fogRevealed", []) as Array).has("8,11"))
	# Les deux états sont sérialisables (save/sync déjà appelé par toggle).
	_assert("door_state_restorable", gd.get_map_door_states(AUBERGE).has(DOOR_ID))

# ---------------------------------------------------------------------------
# 5. Filtre vue joueur (LOS : un PNJ hors champ n'existe pas)
# ---------------------------------------------------------------------------

func _test_player_filter(gd, md) -> void:
	var map_def: Dictionary = md.get_by_id(AUBERGE)
	var entry: Dictionary = gd.get_map_play_entry(AUBERGE)
	# PNJ fictif dans une case jamais visible (coin bas-gauche derrière les murs).
	entry["tokens"].append({
		"id": "tok-cache", "x": 1.0, "y": 11.0, "kind": "npc",
		"markerType": "npc", "label": "Tapis", "role": "Villageois",
	})
	var player_view: Dictionary = gd.filter_simple_map_entries_for_player(AUBERGE, false)
	var gm_view: Dictionary = gd.filter_simple_map_entries_for_player(AUBERGE, true)
	var player_has_hidden := false
	var player_has_kael := false
	for token_variant in player_view.get("tokens", []):
		var token: Dictionary = token_variant
		if str(token.get("id", "")) == "tok-cache":
			player_has_hidden = true
		if str(token.get("memberId", "")) == "char-kael":
			player_has_kael = true
	_assert("player_filter_hides_npc_out_of_los", not player_has_hidden)
	_assert("player_filter_keeps_party", player_has_kael)
	_assert("gm_filter_sees_all", (gm_view.get("tokens", []) as Array).size() >= player_view.get("tokens", []).size())
	_assert("los_player_fog_active", md.get_by_id(AUBERGE).get("fogEnabled", false))

# ---------------------------------------------------------------------------
# 6. Fallback losEnabled=false inchangé
# ---------------------------------------------------------------------------

func _test_fallback(gd, md) -> void:
	_assert("fallback_map_present", not md.get_by_id(FOG_ONLY_MAP).is_empty())
	_assert("fallback_los_off", not gd.is_los_enabled(FOG_ONLY_MAP))
	_assert("fallback_recompute_empty", (gd.recompute_dynamic_fog(FOG_ONLY_MAP) as Array).is_empty())
	_assert("fallback_visible_now_empty", (gd.get_visible_now_cells(FOG_ONLY_MAP) as Array).is_empty())
	_assert("fallback_no_tile_segments", (gd.get_los_tile_segments(FOG_ONLY_MAP) as Array).is_empty())

# ---------------------------------------------------------------------------
# 7. Rendu : 3 états + portes, SubViewport sans crash
# ---------------------------------------------------------------------------

func _configure_imap(imap: Control, map_def: Dictionary, gd, with_visible_now: bool) -> void:
	var tokens: Array = gd.filter_simple_map_entries_for_player(AUBERGE, false).get("tokens", [])
	var explored: Array = gd.get_session_explored_cells(AUBERGE, false)
	var visible: Array = gd.get_visible_now_cells(AUBERGE) if with_visible_now else []
	var doors: Dictionary = gd.get_map_door_states(AUBERGE)
	imap.configure(
		map_def, tokens, _party(), explored, "oneshot", false,
		{}, [], [], [], [], [], [], [], [], visible, doors
	)
	imap.suppress_navigation = true
	imap.always_show_areas = false

func _test_rendering(gd, md) -> void:
	var map_def: Dictionary = md.get_by_id(AUBERGE)
	gd.recompute_dynamic_fog(AUBERGE)
	var viewport := SubViewport.new()
	viewport.size = VIEW_SIZE
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(viewport)
	var interactive_script: GDScript = load(MAP_INTERACTIVE_PATH)
	var imap: Control = interactive_script.new()
	viewport.add_child(imap)
	imap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_configure_imap(imap, map_def, gd, true)
	for _i in range(8):
		await process_frame
	_assert("render_pixel_active", imap.is_pixel_art_active())
	_assert("render_los_active", imap.is_los_active())
	_assert("render_visible_now_provided", (imap.get("visible_now") as Array).size() > 0)
	_assert("render_draw_ran", int(imap.get_draw_count()) > 0)
	_assert("render_door_states", (imap.get("door_states") as Dictionary).has(DOOR_ID))
	# Fallback : même carte sans visible_now → comportement sans LOS.
	_configure_imap(imap, map_def, gd, false)
	for _i in range(3):
		await process_frame
	_assert("render_without_los_inactive", not imap.is_los_active())
	_assert("render_without_los_draws", int(imap.get_draw_count()) > 0)
	# Mode historique (pixelArt false) + LOS : voile souvenir dessiné sans crash.
	var historical: Dictionary = map_def.duplicate(true)
	historical["pixelArt"] = false
	_configure_imap(imap, historical, gd, true)
	for _i in range(3):
		await process_frame
	_assert("render_historical_los", imap.is_los_active())
	_assert("render_historical_draws", int(imap.get_draw_count()) > 0)
	# Porte ouverte : rendu sans crash + l'état est pris en compte par le moteur.
	gd.toggle_map_door(AUBERGE, DOOR_ID)
	gd.recompute_dynamic_fog(AUBERGE)
	_configure_imap(imap, map_def, gd, true)
	for _i in range(3):
		await process_frame
	_assert("render_open_door", bool((imap.get("door_states") as Dictionary).get(DOOR_ID, false)))
	_assert("render_open_door_draws", int(imap.get_draw_count()) > 0)
	gd.toggle_map_door(AUBERGE, DOOR_ID)
	gd.recompute_dynamic_fog(AUBERGE)
	imap.queue_free()
	viewport.queue_free()
	await process_frame

# ---------------------------------------------------------------------------
# 8. Intégration panneau : payload visible_now + clic porte (outil MJ)
# ---------------------------------------------------------------------------

func _test_stage_and_toolbar(gd, md) -> void:
	var map_def: Dictionary = md.get_by_id(AUBERGE)
	var stage_scene: PackedScene = load("res://scenes/session/panels/map_stage.tscn")
	if stage_scene == null:
		_assert("stage_scene_present", false)
		return
	var stage: Control = stage_scene.instantiate()
	get_root().add_child(stage)
	await process_frame
	var tokens: Array = gd.filter_simple_map_entries_for_player(AUBERGE, false).get("tokens", [])
	stage.configure({
		"map": map_def,
		"mode": "simple",
		"party": _party(),
		"readonly": false,
		"is_gm": false,
		"quest_format": "oneshot",
		"nav_context": {},
		"tokens": tokens,
		"explored": gd.get_session_explored_cells(AUBERGE, false),
		"visible_now": gd.get_visible_now_cells(AUBERGE),
		"door_states": gd.get_map_door_states(AUBERGE),
		"tool": { "mode": RegistryScript.DOOR },
	})
	for _i in range(4):
		await process_frame
	_assert("stage_los_active", stage.is_simple_los_active())
	var renderer: Control = stage.active_renderer()
	_assert("stage_engine_visible_now", not (renderer.get("visible_now") as Array).is_empty())
	var emitted := [""]
	stage.door_toggle_requested.connect(func(door_id: String): emitted[0] = door_id)
	stage.call("_on_simple_cell_clicked", 8, 10)
	_assert("stage_door_click_emits", str(emitted[0]) == DOOR_ID)
	stage.queue_free()
	await process_frame
	# Barre d'outils : le bouton « Porte » n'apparaît que si la carte a des portes.
	var toolbar_scene: PackedScene = load("res://scenes/session/panels/map_toolbar.tscn")
	if toolbar_scene != null:
		var toolbar: Control = toolbar_scene.instantiate()
		get_root().add_child(toolbar)
		await process_frame
		toolbar.rebuild({
			"mode": "simple", "is_gm": true, "readonly": false, "explore_mode": false,
			"party": _party(), "quest_format": "oneshot", "display_map": map_def,
			"tool": {}, "snap": true, "show_mode_toggle": false, "pending_nav": {},
		})
		await process_frame
		_assert("toolbar_door_button", _has_button_text(toolbar, RegistryScript.glyph(RegistryScript.DOOR)))
		toolbar.queue_free()
		await process_frame

func _has_button_text(toolbar: Control, text: String) -> bool:
	var row: Node = toolbar.get_node_or_null("%ToolRow")
	if row == null:
		return false
	for child in row.get_children():
		if child is Button and str((child as Button).text) == text:
			return true
	return false

# ---------------------------------------------------------------------------
# 9. Capture fenêtrée : vue joueur auberge (visible / mémoire / brume)
# ---------------------------------------------------------------------------

func _capture(gd, md) -> void:
	var map_def: Dictionary = md.get_by_id(AUBERGE)
	var entry: Dictionary = gd.get_map_play_entry(AUBERGE)
	var kael := _kale_token(entry)
	# Exploration scénarisée : porte ouverte + pion déplacé un instant (mémoire),
	# puis retour au centre et porte fermée (mémoire sombre + visible net).
	if not kael.is_empty():
		gd.toggle_map_door(AUBERGE, DOOR_ID)
		kael["x"] = 2.0
		kael["y"] = 2.0
		gd.recompute_dynamic_fog(AUBERGE)
		kael["x"] = 8.0
		kael["y"] = 9.0
		gd.toggle_map_door(AUBERGE, DOOR_ID)
		gd.recompute_dynamic_fog(AUBERGE)
	var viewport := SubViewport.new()
	viewport.size = VIEW_SIZE
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(viewport)
	var interactive_script: GDScript = load(MAP_INTERACTIVE_PATH)
	var imap: Control = interactive_script.new()
	viewport.add_child(imap)
	imap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_configure_imap(imap, map_def, gd, true)
	for _i in range(12):
		await process_frame
	var img: Image = viewport.get_texture().get_image()
	if img == null:
		_assert("capture_%s" % CAPTURE, false)
	else:
		var docs := ProjectSettings.globalize_path(OUT_DOCS)
		DirAccess.make_dir_recursive_absolute(docs)
		var path := "%s/%s.png" % [docs, CAPTURE]
		var err := img.save_png(path)
		print("screenshot=", path, " err=", err)
		_assert("capture_%s" % CAPTURE, err == OK)
	imap.queue_free()
	viewport.queue_free()
	await process_frame
