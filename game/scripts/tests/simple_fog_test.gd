extends SceneTree

## Tests headless du brouillard local, de la révélation et de la vue joueur
## en session de carte 2D SIMPLE (task-7).
##
## Lancement :
##   Godot_v4.7.2-stable_win64_console.exe --headless --path game \
##       --user-data-dir .test_userdata --script res://scripts/tests/simple_fog_test.gd
##
## Couverture :
##   - règle d'activation du brouillard dans `InteractiveMap` (monde / local /
##     état d'exploration, jamais de carte noircie sans état) ;
##   - source unique `GameData.get_simple_visible_cells` : union explored +
##     fogRevealed seedé depuis `playDefaults`, seed rayon 3 autour des pions,
##     carte entière sans pion ;
##   - révélation à la pose (rayon 3), au glisser (rayon 2) et en monde ;
##   - filtre vue joueur (gmOnly / hidden / cases cachées), MJ voit tout ;
##   - overlay notes MJ et mesure via `MapStagePanel` ;
##   - outil brouillard simple (peinture → signaux reveal/hide), registre ;
##   - panneau de session : notes MJ seulement, vue joueur filtrée, fog actif.

const RegistryScript := preload("res://scripts/session/tools/session_tool_registry.gd")
const STAGE_PATH := "res://scenes/session/panels/map_stage.tscn"
const WORKSPACE_PATH := "res://scenes/session/panels/map_workspace.tscn"
const MAP_INTERACTIVE_PATH := "res://scripts/interactive_map.gd"
const OUT_DOCS := "res://../docs/screenshots"
const SHOWCASE_MAP_ID := "demo-village-simple"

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
	await _test_activation(gd, md)
	_test_visible_cells_union(gd, md)
	_test_initial_seed(gd, md)
	_test_no_tokens_no_fog(gd, md)
	_test_reveal_on_actions(gd, md)
	_test_player_filter(gd, md)
	_test_erase_session_elements(gd, md)
	await _test_stage_overlays_and_tools(gd, md)
	await _test_workspace_session(gd, md)
	# Captures de contrôle : uniquement dans une exécution fenêtrée.
	if DisplayServer.get_name() != "headless":
		await _capture_fog_shot(gd, md)
		await _capture_player_view_shot(gd, md)
	_finish()

# ---------------------------------------------------------------------------
# Infrastructure de test
# ---------------------------------------------------------------------------

func _assert(label: String, ok: bool) -> void:
	_checks += 1
	print(("OK " if ok else "FAIL ") + label)
	if not ok:
		_failed = true

func _finish() -> void:
	if _failed:
		print("simple_fog_test:FAIL (%d checks)" % _checks)
		quit(1)
	else:
		print("simple_fog_test:PASS (%d checks)" % _checks)
		quit(0)

func _party() -> Array:
	return [
		{"id": "hero-1", "name": "Aria", "hp": 12, "isPlayer": true, "isHuman": true, "clientId": "j1"},
		{"id": "hero-2", "name": "Thorin", "hp": 14, "isPlayer": true, "isHuman": true, "clientId": "j2"},
	]

func _bind_map(gd, map_id: String) -> void:
	gd.active_game = {
		"id": "test-simple-fog", "status": "playing", "scenarioId": "demo-crypte",
		"mapIds": [map_id], "gmType": "human", "questFormat": "oneshot",
		"party": _party(),
		"mapPlayState": {}, "mapNavigation": {"view": "world"}, "mapModeOverrides": {},
	}
	gd.ensure_map_play_state()

func _new_local_map(md, title: String, tokens: Array = [], fog_revealed: Array = []) -> Dictionary:
	var map: Dictionary = md.create_blank_map(title, "general", "local")
	map["fogEnabled"] = true
	var pd: Dictionary = md.ensure_play_defaults(map)
	pd["tokens"] = tokens.duplicate(true)
	pd["fogRevealed"] = fog_revealed.duplicate()
	map["playDefaults"] = pd
	md.update_map(map)
	return map

func _all_cells(map: Dictionary) -> Array:
	var cells: Array = []
	var w := int(map.get("width", 0))
	var h := int(map.get("height", 0))
	for y in range(h):
		for x in range(w):
			cells.append("%d,%d" % [x, y])
	return cells

func _has_negative_key(cells: Array) -> bool:
	for key in cells:
		var parts := str(key).split(",")
		if parts.size() != 2:
			return true
		if int(parts[0]) < 0 or int(parts[1]) < 0:
			return true
	return false

# ---------------------------------------------------------------------------
# 1. Registre : mesure et outils de brouillard simple
# ---------------------------------------------------------------------------

func _test_registry() -> void:
	_assert("registry_measure_simple", RegistryScript.is_available(RegistryScript.MEASURE, "simple", false))
	_assert("registry_measure_complex_absent", not RegistryScript.is_available(RegistryScript.MEASURE, "complex", false))
	_assert("registry_measure_not_gm_only", not bool(RegistryScript.get_def(RegistryScript.MEASURE).get("gm_only", true)))
	_assert("registry_fog_reveal_gm", RegistryScript.is_available(RegistryScript.FOG_REVEAL, "simple", true))
	_assert("registry_fog_reveal_not_player", not RegistryScript.is_available(RegistryScript.FOG_REVEAL, "simple", false))
	_assert("registry_fog_hide_gm", RegistryScript.is_available(RegistryScript.FOG_HIDE, "simple", true))
	var measure_tool: Dictionary = RegistryScript.to_simple_tool(RegistryScript.make(RegistryScript.MEASURE))
	_assert("registry_measure_tool", str(measure_tool.get("mode", "")) == RegistryScript.MEASURE)
	var reveal_tool: Dictionary = RegistryScript.to_simple_tool(RegistryScript.make(RegistryScript.FOG_REVEAL))
	_assert("registry_reveal_tool", str(reveal_tool.get("mode", "")) == RegistryScript.FOG and bool(reveal_tool.get("reveal", false)))
	var hide_tool: Dictionary = RegistryScript.to_simple_tool(RegistryScript.make(RegistryScript.FOG_HIDE))
	_assert("registry_hide_tool", str(hide_tool.get("mode", "")) == RegistryScript.FOG and not bool(hide_tool.get("reveal", true)))
	_assert("registry_hints", not RegistryScript.hint(RegistryScript.MEASURE).is_empty()
		and not RegistryScript.hint(RegistryScript.FOG_REVEAL).is_empty())

# ---------------------------------------------------------------------------
# 2. Règle d'activation dans le moteur
# ---------------------------------------------------------------------------

func _test_activation(gd, md) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(640, 480)
	get_root().add_child(viewport)
	var imap: Control = load(MAP_INTERACTIVE_PATH).new()
	viewport.add_child(imap)
	imap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame

	var map: Dictionary = _new_local_map(md, "Fog activation")
	var subset := ["0,0", "1,0", "2,0"]
	imap.configure(map, [], [], subset, "oneshot", false, {})
	_assert("activation_local_fog_on", bool(imap.fog_enabled))

	imap.configure(map, [], [], [], "oneshot", false, {})
	_assert("activation_local_no_state_off", not bool(imap.fog_enabled))

	imap.configure(map, [], [], _all_cells(map), "oneshot", false, {})
	_assert("activation_local_fully_explored_off", not bool(imap.fog_enabled))

	var no_fog_map: Dictionary = map.duplicate(true)
	no_fog_map["fogEnabled"] = false
	imap.configure(no_fog_map, [], [], subset, "oneshot", false, {})
	_assert("activation_local_fog_disabled_off", not bool(imap.fog_enabled))

	var world: Dictionary = md.create_blank_map("Fog world", "general", "world")
	imap.configure(world, [], [], subset, "oneshot", false, {})
	_assert("activation_world_on", bool(imap.fog_enabled))

	imap.configure(world, [], [], subset, "oneshot", true, {})
	_assert("activation_readonly_off", not bool(imap.fog_enabled))

	imap.queue_free()
	viewport.queue_free()
	await process_frame

# ---------------------------------------------------------------------------
# 3. Source unique : union explored + fogRevealed (seed éditeur)
# ---------------------------------------------------------------------------

func _test_visible_cells_union(gd, md) -> void:
	var map: Dictionary = _new_local_map(md, "Fog union", [], ["1,1", "2,2"])
	var map_id := str(map.get("id", ""))
	_bind_map(gd, map_id)
	var entry: Dictionary = gd.get_map_play_entry(map_id)
	_assert("seed_editor_fog", (entry.get("fogRevealed", []) as Array).has("1,1"))
	var visible: Array = gd.get_simple_visible_cells(map_id)
	_assert("visible_has_editor_cells", visible.has("1,1") and visible.has("2,2"))

	gd.reveal_cell(map_id, 5, 5)
	visible = gd.get_simple_visible_cells(map_id)
	_assert("visible_union_explored", visible.has("5,5"))
	_assert("visible_union_no_dupe", visible.count("1,1") == 1)
	_assert("visible_union_keeps_both", visible.has("1,1") and visible.has("5,5"))
	_assert("visible_restricted", gd.is_simple_fog_active(map_id))
	_assert("visible_not_all", visible.size() < _all_cells(map).size())

# ---------------------------------------------------------------------------
# 4. Seed initial rayon 3 autour des pions du groupe
# ---------------------------------------------------------------------------

func _test_initial_seed(gd, md) -> void:
	var tokens: Array = [{
		"id": "tok-aria", "x": 8.0, "y": 6.0, "kind": "member", "memberId": "hero-1", "label": "Aria",
	}]
	var map: Dictionary = _new_local_map(md, "Fog seed", tokens, [])
	var map_id := str(map.get("id", ""))
	_bind_map(gd, map_id)
	var visible: Array = gd.get_simple_visible_cells(map_id)
	_assert("seed_center", visible.has("8,6"))
	_assert("seed_radius_3", visible.has("5,6") and visible.has("8,3"))
	_assert("seed_not_radius_4", not visible.has("4,6"))
	_assert("seed_persisted", (gd.get_fog_revealed_cells(map_id) as Array).has("8,6"))
	_assert("seed_active", gd.is_simple_fog_active(map_id))
	_assert("seed_in_bounds", not _has_negative_key(visible))

	# Un repère (non-pion) ne seed pas : il ne révèle pas la carte du groupe.
	var map2: Dictionary = _new_local_map(md, "Fog seed marker", [
		{"id": "tok-npc", "x": 4.0, "y": 4.0, "kind": "marker", "markerType": "npc", "label": "PNJ"},
	], [])
	var map2_id := str(map2.get("id", ""))
	_bind_map(gd, map2_id)
	_assert("seed_no_member_no_fog", not gd.is_simple_fog_active(map2_id))

# ---------------------------------------------------------------------------
# 5. Sans pion ni état : carte entièrement visible (pas de fog)
# ---------------------------------------------------------------------------

func _test_no_tokens_no_fog(gd, md) -> void:
	var map: Dictionary = _new_local_map(md, "Fog empty", [], [])
	var map_id := str(map.get("id", ""))
	_bind_map(gd, map_id)
	var visible: Array = gd.get_simple_visible_cells(map_id)
	_assert("empty_all_cells", visible.size() == _all_cells(map).size())
	_assert("empty_no_fog_active", not gd.is_simple_fog_active(map_id))

# ---------------------------------------------------------------------------
# 6. Révélation à la pose (rayon 3), au glisser (rayon 2) et en monde
# ---------------------------------------------------------------------------

func _test_reveal_on_actions(gd, md) -> void:
	var map: Dictionary = _new_local_map(md, "Fog reveal", [
		{"id": "tok-aria", "x": 8.0, "y": 6.0, "kind": "member", "memberId": "hero-1", "label": "Aria"},
	], [])
	var map_id := str(map.get("id", ""))
	_bind_map(gd, map_id)
	gd.get_simple_visible_cells(map_id)
	var before: int = (gd.get_fog_revealed_cells(map_id) as Array).size()

	# Glisser : opération de session (même chemin que le drag du moteur).
	var moved: bool = gd.apply_map_op(map_id, {
		"type": gd.MAP_OP_MOVE_TOKEN, "tokenId": "tok-aria", "x": 13.0, "y": 9.0,
	})
	_assert("reveal_move_applied", moved)
	var fog: Array = gd.get_fog_revealed_cells(map_id)
	_assert("reveal_move_center", fog.has("13,9"))
	_assert("reveal_move_radius_2", fog.has("11,9") and fog.has("13,11"))
	_assert("reveal_move_radius_3_absent", not fog.has("10,9"))
	_assert("reveal_move_grew", fog.size() > before)

	# Pose : rayon 3 autour du pion posé (clic Personnage).
	gd.place_member_token(map_id, 2, 2, "hero-2")
	var fog_after_place: Array = gd.get_fog_revealed_cells(map_id)
	_assert("reveal_place_center", fog_after_place.has("2,2"))
	_assert("reveal_place_radius_3", fog_after_place.has("2,5"))
	_assert("reveal_place_in_bounds", not _has_negative_key(fog_after_place))

	# Monde : le glisser alimente `explored` (rendu monde), pas `fogRevealed`.
	var world: Dictionary = md.create_blank_map("Fog world move", "general", "world")
	var world_id := str(world.get("id", ""))
	_bind_map(gd, world_id)
	var world_entry: Dictionary = gd.get_map_play_entry(world_id)
	world_entry["tokens"] = [{"id": "tok-w", "x": 5.0, "y": 5.0, "kind": "member", "memberId": "hero-1"}]
	gd.apply_map_op(world_id, {
		"type": gd.MAP_OP_MOVE_TOKEN, "tokenId": "tok-w", "x": 10.0, "y": 10.0,
	})
	var explored: Array = gd.get_explored_cells(world_id)
	_assert("reveal_world_move_center", explored.has("10,10"))
	_assert("reveal_world_move_radius", explored.has("9,10") and explored.has("11,10"))

# ---------------------------------------------------------------------------
# 7. Filtre vue joueur : gmOnly / hidden / cases cachées
# ---------------------------------------------------------------------------

func _test_player_filter(gd, md) -> void:
	# 7a. Carte sans état de brouillard : seul gmOnly/hidden masque.
	var open_map: Dictionary = _new_local_map(md, "Filter open", [
		{"id": "tok-pc", "x": 3.0, "y": 3.0, "kind": "member", "memberId": "hero-1", "label": "Aria"},
		{"id": "tok-npc", "x": 4.0, "y": 3.0, "kind": "marker", "markerType": "npc", "label": "PNJ"},
		{"id": "tok-secret", "x": 5.0, "y": 3.0, "kind": "marker", "markerType": "treasure", "gmOnly": true},
		{"id": "tok-hidden", "x": 6.0, "y": 3.0, "kind": "marker", "markerType": "danger", "hidden": true},
	], [])
	var open_id := str(open_map.get("id", ""))
	_bind_map(gd, open_id)
	open_map["fogEnabled"] = false
	md.update_map(open_map)
	var gm_view: Dictionary = gd.filter_simple_map_entries_for_player(open_id, true)
	var player_view: Dictionary = gd.filter_simple_map_entries_for_player(open_id, false)
	_assert("filter_gm_all", (gm_view.get("tokens", []) as Array).size() == 4)
	_assert("filter_player_no_gm_only", not _ids(player_view.get("tokens", [])).has("tok-secret"))
	_assert("filter_player_no_hidden", not _ids(player_view.get("tokens", [])).has("tok-hidden"))
	_assert("filter_player_keeps_visible", _ids(player_view.get("tokens", [])).has("tok-npc"))
	_assert("filter_no_mutation", (gd.get_map_play_tokens(open_id) as Array).size() == 4)

	# 7b. Carte à brouillard actif : les jetons hors cases visibles disparaissent.
	var fog_map: Dictionary = _new_local_map(md, "Filter fog", [], ["1,1", "2,2"])
	var fog_id := str(fog_map.get("id", ""))
	_bind_map(gd, fog_id)
	var entry: Dictionary = gd.get_map_play_entry(fog_id)
	entry["tokens"] = [
		{"id": "tok-pc", "x": 8.0, "y": 8.0, "kind": "member", "memberId": "hero-1", "label": "Aria"},
		{"id": "tok-seen", "x": 1.0, "y": 1.0, "kind": "marker", "markerType": "npc", "label": "PNJ vu"},
		{"id": "tok-shadow", "x": 14.0, "y": 10.0, "kind": "marker", "markerType": "danger", "label": "Embusqué"},
		{"id": "tok-gm", "x": 2.0, "y": 2.0, "kind": "marker", "markerType": "treasure", "gmOnly": true},
	]
	var player_fog: Dictionary = gd.filter_simple_map_entries_for_player(fog_id, false)
	var player_ids := _ids(player_fog.get("tokens", []))
	_assert("filter_fog_keeps_own_member", player_ids.has("tok-pc"))
	_assert("filter_fog_keeps_revealed", player_ids.has("tok-seen"))
	_assert("filter_fog_hides_shadowed", not player_ids.has("tok-shadow"))
	_assert("filter_fog_hides_gm_only", not player_ids.has("tok-gm"))
	_assert("filter_fog_gm_all", (gd.filter_simple_map_entries_for_player(fog_id, true).get("tokens", []) as Array).size() == 4)

	# 7c. Monde : les jetons hors `explored` sont aussi filtrés.
	var world: Dictionary = md.create_blank_map("Filter world", "general", "world")
	var world_id := str(world.get("id", ""))
	_bind_map(gd, world_id)
	var w_entry: Dictionary = gd.get_map_play_entry(world_id)
	w_entry["tokens"] = [
		{"id": "tok-w-pc", "x": 2.0, "y": 2.0, "kind": "member", "memberId": "hero-1"},
		{"id": "tok-w-seen", "x": 3.0, "y": 2.0, "kind": "marker", "markerType": "city", "label": "Ville"},
		{"id": "tok-w-far", "x": 30.0, "y": 25.0, "kind": "marker", "markerType": "ruin", "label": "Ruine"},
	]
	gd.reveal_cell(world_id, 2, 2)
	gd.reveal_cell(world_id, 3, 2)
	var world_player := _ids(gd.filter_simple_map_entries_for_player(world_id, false).get("tokens", []))
	_assert("filter_world_keeps_seen", world_player.has("tok-w-seen"))
	_assert("filter_world_hides_unexplored", not world_player.has("tok-w-far"))
	_assert("filter_world_gm_all", (gd.filter_simple_map_entries_for_player(world_id, true).get("tokens", []) as Array).size() == 3)

func _ids(tokens: Array) -> Array:
	var out: Array = []
	for token_variant in tokens:
		if typeof(token_variant) == TYPE_DICTIONARY:
			out.append(str((token_variant as Dictionary).get("id", "")))
	return out

# ---------------------------------------------------------------------------
# 7b. Gomme de session : jeton > effet > zone, puis persistance
# ---------------------------------------------------------------------------

func _test_erase_session_elements(gd, md) -> void:
	var map: Dictionary = _new_local_map(md, "Gomme session", [], [])
	var map_id := str(map.get("id", ""))
	_bind_map(gd, map_id)

	# Un effet posé au-dessus d'une zone, un pion au-dessus des deux.
	var fx: Dictionary = gd.place_map_effect(map_id, "fire", 5.0, 5.0, 1.0)
	var zone: Dictionary = gd.place_map_zone(map_id, 5.0, 5.0, "circle", 2.0)
	var fx_id := str(fx.get("id", ""))
	var zone_id := str(zone.get("id", ""))
	gd.place_member_token(map_id, 5, 5, "hero-1")
	_assert("erase_setup", gd.member_token_on_map(map_id, "hero-1")
		and _ids(gd.get_map_effects(map_id)).has(fx_id) and _ids(gd.get_map_zones(map_id)).has(zone_id))

	# 1) Le pion au-dessus part d'abord ; effet et zone restent.
	gd.apply_map_play_action(map_id, 5, 5, { "mode": "erase" })
	_assert("erase_token_first", not gd.member_token_on_map(map_id, "hero-1"))
	_assert("erase_token_keeps_effect", _ids(gd.get_map_effects(map_id)).has(fx_id))
	_assert("erase_token_keeps_zone", _ids(gd.get_map_zones(map_id)).has(zone_id))

	# 2) L'effet (dessiné au-dessus de la zone) part ensuite.
	gd.apply_map_play_action(map_id, 5, 5, { "mode": "erase" })
	_assert("erase_effect_second", not _ids(gd.get_map_effects(map_id)).has(fx_id))
	_assert("erase_effect_keeps_zone", _ids(gd.get_map_zones(map_id)).has(zone_id))

	# 3) Puis la zone.
	gd.apply_map_play_action(map_id, 5, 5, { "mode": "erase" })
	_assert("erase_zone_third", not _ids(gd.get_map_zones(map_id)).has(zone_id))

	# 4) Un clic dans le rayon d'un effet le retire, même hors de sa case.
	var fx2: Dictionary = gd.place_map_effect(map_id, "smoke", 9.0, 4.0, 1.0)
	var fx2_id := str(fx2.get("id", ""))
	gd.apply_map_play_action(map_id, 10, 4, { "mode": "erase" })
	_assert("erase_effect_radius", not _ids(gd.get_map_effects(map_id)).has(fx2_id))
	# Zone rectangulaire : une case de son emprise suffit.
	var rect_zone: Dictionary = gd.place_map_zone(map_id, 12.0, 8.0, "rect", 2.0)
	var rect_id := str(rect_zone.get("id", ""))
	gd.apply_map_play_action(map_id, 13, 9, { "mode": "erase" })
	_assert("erase_rect_zone", not _ids(gd.get_map_zones(map_id)).has(rect_id))

	# 5) Case vide : comportement historique conservé, aucun élément inventé.
	var nothing: String = gd.erase_session_element_at(map_id, 0, 11)
	_assert("erase_empty_cell_noop", nothing.is_empty())
	_assert("erase_empty_cell_state", (gd.get_map_effects(map_id) as Array).is_empty()
		and (gd.get_map_zones(map_id) as Array).is_empty())

	# 6) Persistance : l'état gommé est bien celui rechargé depuis la sauvegarde.
	var game_id := str(gd.active_game.get("id", ""))
	var had_game: bool = not game_id.is_empty() and gd.load_game_by_id(game_id)
	_assert("erase_saved_game_reload", had_game)
	if had_game:
		_assert("erase_saved_no_effect", not _ids(gd.get_map_effects(map_id)).has(fx_id))
		_assert("erase_saved_no_zone", not _ids(gd.get_map_zones(map_id)).has(zone_id))

# ---------------------------------------------------------------------------
# 8. Scène : overlay notes, mesure, peinture du brouillard
# ---------------------------------------------------------------------------

func _test_stage_overlays_and_tools(gd, md) -> void:
	var map: Dictionary = _new_local_map(md, "Stage fog", [
		{"id": "tok-pc", "x": 5.0, "y": 5.0, "kind": "member", "memberId": "hero-1", "label": "Aria"},
	], ["1,1"])
	var map_id := str(map.get("id", ""))
	_bind_map(gd, map_id)

	var viewport := SubViewport.new()
	viewport.size = Vector2i(900, 600)
	get_root().add_child(viewport)
	var stage: Control = load(STAGE_PATH).instantiate()
	viewport.add_child(stage)
	await process_frame
	await process_frame

	var payload := {
		"map": map,
		"mode": "simple",
		"party": _party(),
		"tokens": gd.get_map_play_tokens(map_id),
		"explored": gd.get_simple_visible_cells(map_id),
		"quest_format": "oneshot",
		"nav_context": {},
		"is_gm": true,
		"owned_member_id": "",
		"tool": RegistryScript.to_simple_tool(RegistryScript.make(RegistryScript.SELECT)),
		"overlay": { "show_notes": true },
	}
	stage.configure(payload)
	await process_frame
	_assert("stage_notes_gm_overlay", bool(stage.get_simple_overlay().get("show_notes", false)))
	var renderer: Control = stage.active_renderer()
	_assert("stage_renderer_notes_overlay", bool(renderer.overlay.get("show_notes", false)))
	_assert("stage_fog_active", stage.is_simple_fog_active())

	# Notes masquées côté joueur.
	var player_payload: Dictionary = payload.duplicate(true)
	player_payload["overlay"] = { "show_notes": false }
	stage.configure(player_payload)
	await process_frame
	_assert("stage_notes_player_hidden", not bool(stage.get_simple_overlay().get("show_notes", true)))

	# Mesure : outil → mode interaction, aperçu → overlay avec distance.
	var measure_payload: Dictionary = payload.duplicate(true)
	measure_payload["tool"] = RegistryScript.to_simple_tool(RegistryScript.make(RegistryScript.MEASURE))
	measure_payload["overlay"] = { "show_notes": true }
	stage.configure(measure_payload)
	await process_frame
	_assert("stage_measure_interaction", str(renderer.get("interaction_mode")) == "measure")
	renderer.emit_signal("rect_preview", Vector2i(1, 1), Vector2i(5, 4))
	await process_frame
	var overlay: Dictionary = stage.get_simple_overlay()
	_assert("stage_measure_overlay", overlay.get("measure", {}) is Dictionary and not (overlay.get("measure", {}) as Dictionary).is_empty())
	renderer.emit_signal("cell_drag_ended", 5, 4)
	await process_frame
	_assert("stage_measure_cleared", not stage.get_simple_overlay().has("measure"))

	# Peinture brouillard : révéler puis voiler.
	var reveal_cells: Array = []
	var hide_cells: Array = []
	stage.fog_revealed.connect(func(cells: Array): reveal_cells.append_array(cells))
	stage.fog_hidden.connect(func(cells: Array): hide_cells.append_array(cells))
	var reveal_payload: Dictionary = payload.duplicate(true)
	reveal_payload["tool"] = RegistryScript.to_simple_tool(RegistryScript.make(RegistryScript.FOG_REVEAL))
	stage.configure(reveal_payload)
	await process_frame
	_assert("stage_fog_paint_interaction", str(renderer.get("interaction_mode")) == "paint")
	renderer.emit_signal("cell_paint", 2, 3)
	renderer.emit_signal("cell_paint", 3, 3)
	renderer.emit_signal("paint_drag_finished")
	await process_frame
	_assert("stage_fog_reveal_signal", reveal_cells.has("2,3") and reveal_cells.has("3,3"))
	_assert("stage_fog_reveal_single_flush", reveal_cells.size() == 2)

	var hide_payload: Dictionary = payload.duplicate(true)
	hide_payload["tool"] = RegistryScript.to_simple_tool(RegistryScript.make(RegistryScript.FOG_HIDE))
	stage.configure(hide_payload)
	await process_frame
	renderer.emit_signal("cell_paint", 4, 4)
	renderer.emit_signal("paint_drag_finished")
	await process_frame
	_assert("stage_fog_hide_signal", hide_cells.has("4,4"))

	stage.queue_free()
	viewport.queue_free()
	await process_frame

# ---------------------------------------------------------------------------
# 9. Panneau de session : notes MJ, vue joueur filtrée, fog actif
# ---------------------------------------------------------------------------

func _test_workspace_session(gd, md) -> void:
	var map: Dictionary = _new_local_map(md, "Workspace fog", [
		{"id": "tok-pc", "x": 8.0, "y": 8.0, "kind": "member", "memberId": "hero-1", "label": "Aria"},
		{"id": "tok-seen", "x": 1.0, "y": 1.0, "kind": "marker", "markerType": "npc", "label": "PNJ vu"},
		{"id": "tok-shadow", "x": 14.0, "y": 10.0, "kind": "marker", "markerType": "danger", "label": "Embusqué"},
		{"id": "tok-gm", "x": 2.0, "y": 2.0, "kind": "marker", "markerType": "treasure", "gmOnly": true},
	], ["1,1", "2,2"])
	var map_id := str(map.get("id", ""))
	_bind_map(gd, map_id)
	# Les lieux/notes sont dessinés dans l'aperçu : on vérifie l'overlay de session.
	map["notes"] = [{ "x": 1, "y": 1, "text": "Notes du MJ" }]
	md.update_map(map)
	# Effets / zones : le MJ voit tout, la vue joueur filtre gmOnly.
	gd.place_map_effect(map_id, "fire", 3.0, 3.0, 1.0)
	gd.place_map_effect(map_id, "magic", 4.0, 3.0, 1.0, true)
	gd.place_map_zone(map_id, 8.0, 8.0, "circle", 1.5, "Sort")
	gd.place_map_zone(map_id, 9.0, 8.0, "circle", 1.5, "Piège MJ", "#c9a227", true)
	var total_cells := _all_cells(map).size()

	var mm = get_root().get_node("MultiplayerManager")
	mm.player_role = "gm"
	mm.is_gm = true

	var host := Control.new()
	host.size = Vector2(1200, 800)
	get_root().add_child(host)
	var workspace: Control = load(WORKSPACE_PATH).instantiate()
	host.add_child(workspace)
	await process_frame
	await process_frame
	workspace.refresh()
	for _i in range(6):
		await process_frame

	var gm_report: Dictionary = workspace.describe()
	print("workspace_gm=", gm_report)
	_assert("workspace_gm_notes", bool(gm_report.get("simple_overlay", {}).get("show_notes", false)))
	# MJ : toute la carte locale visible, le brouillard ne s'applique qu'aux joueurs.
	_assert("workspace_gm_no_fog", not bool(gm_report.get("fog_active", true)))
	_assert("workspace_gm_explored_all", int(gm_report.get("explored_cells", -1)) == total_cells)
	_assert("workspace_gm_all_tokens", int(gm_report.get("visible_tokens", -1)) == 4)
	_assert("workspace_gm_all_effects", int(gm_report.get("visible_effects", -1)) == 2)
	_assert("workspace_gm_all_zones", int(gm_report.get("visible_zones", -1)) == 2)

	# Glisser un pion depuis la session (même chemin que la souris) révèle
	# autour de la destination ; le MJ reste sans brouillard.
	workspace.ui_move_token("tok-pc", 11.0, 11.0)
	for _i in range(4):
		await process_frame
	_assert("workspace_move_reveals_fog", (gd.get_fog_revealed_cells(map_id) as Array).has("11,11"))
	_assert("workspace_move_gm_no_fog", not bool(workspace.describe().get("fog_active", true)))

	# Poser un second pion (outil Personnage) révèle aussi rayon 3.
	workspace.ui_select_tool(RegistryScript.make(RegistryScript.MEMBER, { "member_id": "hero-2" }))
	for _i in range(3):
		await process_frame
	workspace.call("_on_cell_clicked", 6, 3)
	for _i in range(4):
		await process_frame
	_assert("workspace_place_reveals_fog", (gd.get_fog_revealed_cells(map_id) as Array).has("6,3"))
	_assert("workspace_place_token", gd.member_token_on_map(map_id, "hero-2"))
	workspace.ui_select_select_tool()
	for _i in range(3):
		await process_frame

	# Barre d'outils : Mesure présente pour tous, brouillard MJ en simple.
	var toolbar: Control = workspace.get_node("%MapToolbar")
	_assert("workspace_gm_toolbar_measure", _has_button_text(toolbar, RegistryScript.glyph(RegistryScript.MEASURE)))
	_assert("workspace_gm_toolbar_fog", _has_button_text(toolbar, RegistryScript.glyph(RegistryScript.FOG_REVEAL)))
	workspace.ui_select_tool(RegistryScript.make(RegistryScript.MEASURE))
	for _i in range(3):
		await process_frame
	var stage: Control = workspace.get_node("%MapStage")
	_assert("workspace_measure_selected", str(workspace.describe().get("tool", "")) == RegistryScript.MEASURE)
	_assert("workspace_measure_interaction", str(stage.active_renderer().get("interaction_mode")) == "measure")
	workspace.ui_select_tool(RegistryScript.make(RegistryScript.FOG_REVEAL))
	for _i in range(3):
		await process_frame
	_assert("workspace_fog_tool_interaction", str(stage.active_renderer().get("interaction_mode")) == "paint")
	workspace.ui_select_select_tool()
	for _i in range(3):
		await process_frame

	workspace.set_player_preview(true)
	for _i in range(6):
		await process_frame
	var player_report: Dictionary = workspace.describe()
	print("workspace_player=", player_report)
	_assert("workspace_player_no_notes", not bool(player_report.get("simple_overlay", {}).get("show_notes", true)))
	_assert("workspace_player_fog_active", bool(player_report.get("fog_active", false)))
	_assert("workspace_player_explored_restricted", int(player_report.get("explored_cells", -1)) < total_cells)
	_assert("workspace_player_filtered_tokens", int(player_report.get("visible_tokens", -1)) == 3)
	_assert("workspace_player_filtered_effects", int(player_report.get("visible_effects", -1)) == 1)
	_assert("workspace_player_filtered_zones", int(player_report.get("visible_zones", -1)) == 1)
	_assert("workspace_player_toolbar_measure", _has_button_text(toolbar, RegistryScript.glyph(RegistryScript.MEASURE)))
	_assert("workspace_player_no_fog_button", not _has_button_text(toolbar, RegistryScript.glyph(RegistryScript.FOG_REVEAL)))

	workspace.set_player_preview(false)
	await process_frame
	mm.player_role = "player"
	mm.is_gm = false
	workspace.queue_free()
	host.queue_free()
	await process_frame

func _has_button_text(toolbar: Control, text: String) -> bool:
	if toolbar == null:
		return false
	var row: Node = toolbar.get_node_or_null("%ToolRow")
	if row == null:
		return false
	for child in row.get_children():
		if child is Button and str((child as Button).text) == text:
			return true
	return false

# ---------------------------------------------------------------------------
# 10. Capture fenêtrée (optionnelle) : session simple avec brouillard
# ---------------------------------------------------------------------------

func _capture_fog_shot(gd, md) -> void:
	var map: Dictionary = md.get_by_id(SHOWCASE_MAP_ID)
	if map.is_empty():
		skip_shot("carte_2d_fog_session", "carte vitrine absente")
		return
	map = map.duplicate(true)
	map["fogEnabled"] = true
	var center := Vector2(18.0, 12.0)
	var explored: Array = []
	var w := int(map.get("width", 0))
	var h := int(map.get("height", 0))
	for y in range(h):
		for x in range(w):
			if Vector2(float(x), float(y)).distance_to(center) <= 5.0:
				explored.append("%d,%d" % [x, y])
	var tokens: Array = []
	var play_defaults = map.get("playDefaults", {})
	if play_defaults is Dictionary:
		for token_variant in (play_defaults as Dictionary).get("tokens", []):
			if typeof(token_variant) != TYPE_DICTIONARY:
				continue
			var token: Dictionary = (token_variant as Dictionary).duplicate(true)
			var key := "%d,%d" % [int(roundf(float(token.get("x", 0)))), int(roundf(float(token.get("y", 0))))]
			if explored.has(key):
				tokens.append(token)
	tokens.append({"id": "tok-shot-aria", "x": 18.0, "y": 12.0, "kind": "member", "memberId": "hero-1", "label": "Aria"})
	map["notes"] = [{ "x": 18, "y": 13, "text": "Notes MJ" }]

	var host := SubViewport.new()
	host.size = Vector2i(960, 600)
	host.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(host)
	var imap: Control = load(MAP_INTERACTIVE_PATH).new()
	host.add_child(imap)
	imap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	imap.configure(map, tokens, [], explored, "oneshot", false, {})
	imap.suppress_navigation = true
	imap.set_overlay({
		"show_notes": true,
		"measure": { "from": Vector2i(15, 12), "to": Vector2i(22, 12) },
	})
	for _i in range(8):
		await process_frame
	_assert("shot_fog_active", bool(imap.fog_enabled))
	var docs := ProjectSettings.globalize_path(OUT_DOCS)
	DirAccess.make_dir_recursive_absolute(docs)
	var path := "%s/carte_2d_fog_session.png" % docs
	var err := host.get_texture().get_image().save_png(path)
	print("screenshot=", path, " err=", err)
	_assert("shot_carte_2d_fog_session", err == OK)
	host.queue_free()
	await process_frame

func skip_shot(_name: String, reason: String) -> void:
	print("SKIP screenshot (%s)" % reason)

# ---------------------------------------------------------------------------
# 11. Capture fenêtrée : VUE JOUEUR d'une session simple (brouillard + gmOnly)
# ---------------------------------------------------------------------------

func _radius_cells(map: Dictionary, cx: int, cy: int, radius: int) -> Array:
	var cells: Array = []
	var w := int(map.get("width", 0))
	var h := int(map.get("height", 0))
	for y in range(cy - radius, cy + radius + 1):
		for x in range(cx - radius, cx + radius + 1):
			if x < 0 or y < 0 or x >= w or y >= h:
				continue
			if absi(x - cx) + absi(y - cy) <= radius:
				cells.append("%d,%d" % [x, y])
	return cells

## Monte une vraie scène de session en rôle joueur, sur une carte simple à
## brouillard avec un token gmOnly, vérifie la vue filtrée puis capture.
func _capture_player_view_shot(gd, md) -> void:
	var showcase: Dictionary = md.get_by_id(SHOWCASE_MAP_ID)
	if showcase.is_empty():
		skip_shot("carte_2d_vue_joueur", "carte vitrine absente")
		return
	var mm = get_root().get_node("MultiplayerManager")
	var map_id := SHOWCASE_MAP_ID
	gd.create_new_game("demo-valbois", "multi", "human", "oneshot", _party(), [map_id])
	gd.active_game["mapIds"] = [map_id]
	gd.active_game["currentMapId"] = map_id
	gd.ensure_map_play_state()
	# Brouillard local + tokens (dont un gmOnly qui ne doit jamais atteindre le joueur).
	var map: Dictionary = md.get_by_id(map_id).duplicate(true)
	map["fogEnabled"] = true
	md.update_map(map)
	var entry: Dictionary = gd.get_map_play_entry(map_id)
	var tokens: Array = []
	var play_defaults = map.get("playDefaults", {})
	if play_defaults is Dictionary:
		for token_variant in (play_defaults as Dictionary).get("tokens", []):
			if typeof(token_variant) == TYPE_DICTIONARY:
				tokens.append((token_variant as Dictionary).duplicate(true))
	tokens.append({"id": "tok-vue-aria", "x": 18.0, "y": 12.0, "kind": "member", "memberId": "hero-1", "label": "Aria"})
	tokens.append({
		"id": "tok-vue-gm", "x": 18.0, "y": 10.0, "kind": "marker", "markerType": "danger",
		"label": "Piège secret", "gmOnly": true,
	})
	entry["tokens"] = tokens
	entry["fogRevealed"] = _radius_cells(map, 18, 12, 5)
	# Rôle joueur : le brouillard doit rester actif et gmOnly absent.
	mm.player_role = "player"
	mm.is_gm = false
	change_scene_to_file("res://scenes/session/session.tscn")
	for _i in range(120):
		await process_frame

	var shell: Node = current_scene
	_assert("player_capture_shell", shell != null and shell.has_method("describe"))
	if shell == null or not shell.has_method("describe"):
		return
	var report: Dictionary = shell.describe()
	var map_report: Dictionary = report.get("map", {})
	print("vue_joueur_map=", map_report)
	_assert("player_capture_role", str(report.get("role", "")) == "player")
	_assert("player_capture_fog_active", bool(map_report.get("fog_active", false)))
	var total_cells := int(map.get("width", 0)) * int(map.get("height", 0))
	_assert("player_capture_explored_restricted", int(map_report.get("explored_cells", -1)) < total_cells)

	var map_panel: Control = shell.get_panel("map")
	var stage: Control = map_panel.get_node("%MapStage")
	var renderer: Control = stage.active_renderer()
	var token_ids: Array = []
	for token_variant in renderer.get("tokens"):
		if typeof(token_variant) == TYPE_DICTIONARY:
			token_ids.append(str((token_variant as Dictionary).get("id", "")))
	_assert("player_capture_gm_only_absent", not token_ids.has("tok-vue-gm"))
	_assert("player_capture_own_token_present", token_ids.has("tok-vue-aria"))
	_assert("player_capture_fog_engine", bool(renderer.get("fog_enabled")))

	var docs := ProjectSettings.globalize_path(OUT_DOCS)
	DirAccess.make_dir_recursive_absolute(docs)
	var path := "%s/carte_2d_vue_joueur.png" % docs
	var err := get_root().get_texture().get_image().save_png(path)
	print("screenshot=", path, " err=", err)
	_assert("shot_carte_2d_vue_joueur", err == OK)
