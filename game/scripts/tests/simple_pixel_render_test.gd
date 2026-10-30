extends SceneTree

## Tests headless du rendu pixel-art de la carte 2D SIMPLE (task-4).
##
## Lancement :
##   Godot_v4.7.2-stable_win64_console.exe --headless --path game \
##       --script res://scripts/tests/simple_pixel_render_test.gd --quit
##
## Couverture :
##   - manifeste tuiles valide (256 masques, variantes 0..46, terrains couverts) ;
##   - calcul du masque 8 bits (voisins, diagonales, bords de carte) ;
##   - choix du terrain de base (extérieur vs intérieur majoritaire) ;
##   - hash décor déterministe, jamais sur les cases de bord ;
##   - correspondance rôle → sprite (entrées du manifeste personnages) ;
##   - rendu historique sans atlas (fallback) + `pixelArt: false` ;
##   - `_draw` pixel dans un SubViewport 800x600 sans crash (eau animée, fog).

const TilesetScript := preload("res://scripts/maps/simple/simple_tileset.gd")
const CharactersScript := preload("res://scripts/maps/simple/simple_characters.gd")
const PropsScript := preload("res://scripts/maps/simple/simple_props.gd")
const MAP_INTERACTIVE_PATH := "res://scripts/interactive_map.gd"

const MAP_ID := "demo-crypte-brumeval"
const VIEW_SIZE := Vector2i(800, 600)

var _failed := false
var _checks := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var gd = get_root().get_node("GameData")
	var md = get_root().get_node("MapData")
	gd.reload_builtin_scenarios()
	var map: Dictionary = md.get_by_id(MAP_ID)
	_assert("map_present_%s" % MAP_ID, not map.is_empty())
	if map.is_empty():
		_finish()
		return
	_assert("map_render_mode_simple", str(map.get("renderMode", "")) == "simple")

	_test_tileset_manifest()
	_test_neighborhood_mask()
	_test_base_terrain(map)
	_test_decor_hash()
	_test_characters(map)
	_test_props()
	await _test_fallback_render(map)
	await _test_pixel_render(map)
	_finish()

# ---------------------------------------------------------------------------
# Infrastructure de test
# ---------------------------------------------------------------------------

func _assert(label: String, ok: bool) -> void:
	_checks += 1
	print(("OK " if ok else "FAIL ") + label)
	if not ok:
		_failed = true

func _skip(label: String, reason: String) -> void:
	print("SKIP %s (%s)" % [label, reason])

func _finish() -> void:
	if _failed:
		print("simple_pixel_render_test:FAIL (%d checks)" % _checks)
		quit(1)
	else:
		print("simple_pixel_render_test:PASS (%d checks)" % _checks)
		quit(0)

func _all_terrain_ids() -> Array:
	var ids: Array = []
	var raw := FileAccess.get_file_as_string("res://data/tiles.json")
	var parsed = JSON.parse_string(raw)
	if not parsed is Dictionary:
		return ids
	for group_variant in (parsed as Dictionary).values():
		if not group_variant is Dictionary:
			continue
		for terrain_id in (group_variant as Dictionary).keys():
			ids.append(str(terrain_id))
	return ids

func _make_map(width: int, height: int, tile_id: String = "grass", extra: Dictionary = {}) -> Dictionary:
	var tiles: Array = []
	tiles.resize(width * height)
	tiles.fill(tile_id)
	var result := {
		"id": "test-pixel-map",
		"width": width,
		"height": height,
		"tiles": tiles,
		"markers": [],
		"props": [],
		"areas": [],
		"renderMode": "simple",
		"mapKind": "local",
	}
	result.merge(extra, true)
	return result

func _make_tiles(width: int, height: int, default_id: String, overrides: Dictionary) -> Array:
	var tiles: Array = []
	tiles.resize(width * height)
	tiles.fill(default_id)
	for key in overrides.keys():
		var parts := str(key).split(",")
		var x := int(parts[0])
		var y := int(parts[1])
		tiles[y * width + x] = str(overrides[key])
	return tiles

func _configure_map(imap: Control, map: Dictionary, tokens: Array, explored: Array) -> void:
	imap.configure(map, tokens, [], explored, "oneshot", false, {}, [], [], [], [], [], [])
	imap.suppress_navigation = true
	imap.always_show_areas = true

# ---------------------------------------------------------------------------
# 1. Manifeste de l'atlas
# ---------------------------------------------------------------------------

func _test_tileset_manifest() -> void:
	if not TilesetScript.is_available():
		_assert("tileset_available", false)
		print("tileset_error=", TilesetScript.error_message())
		return
	_assert("tileset_available", true)
	var manifest: Dictionary = TilesetScript.manifest()
	var masks = manifest.get("maskToVariant", [])
	_assert("tileset_mask_count_256", masks is Array and (masks as Array).size() == 256)
	var variants_ok := true
	if masks is Array:
		for value in masks:
			var col := int(value)
			if col < 0 or col > 46:
				variants_ok = false
				break
	_assert("tileset_variants_0_46", variants_ok)
	_assert("tileset_tile_size_16", TilesetScript.tile_size() == 16)
	_assert("tileset_base_terrain_known", TilesetScript.has_terrain(str(manifest.get("baseTerrain", ""))))
	_assert("tileset_floor_terrain_known", TilesetScript.has_terrain(str(manifest.get("floorTerrain", ""))))
	var missing: Array = []
	for terrain_id in _all_terrain_ids():
		if not TilesetScript.has_terrain(terrain_id):
			missing.append(terrain_id)
	_assert("tileset_covers_tiles_json_%d" % _all_terrain_ids().size(), missing.is_empty())
	if not missing.is_empty():
		print("terrains_manquants=", missing)
	_assert("tileset_priority_non_empty", not TilesetScript.priority().is_empty())
	_assert("tileset_decor_non_empty", not TilesetScript.decor_entries().is_empty())
	# Les régions d'une frame sont bien dimensionnées.
	var regions: Array = TilesetScript.regions(3, 7, 4)
	_assert("tileset_regions_frames", regions.size() == 4)
	if not regions.is_empty():
		var region: Rect2 = regions[0]
		_assert("tileset_region_16px", region.size == Vector2(16, 16))
		_assert("tileset_region_row_major", region.position == Vector2(48, 112))

# ---------------------------------------------------------------------------
# 2. Masque 8 bits
# ---------------------------------------------------------------------------

func _test_neighborhood_mask() -> void:
	# Carte uniforme : tous les bits à 1, bords de carte compris.
	var uniform := _make_tiles(4, 4, "grass", {})
	_assert("mask_uniform_center_255", TilesetScript.neighborhood_mask(uniform, 4, 4, 1, 1) == 255)
	_assert("mask_uniform_corner_255", TilesetScript.neighborhood_mask(uniform, 4, 4, 0, 0) == 255)
	_assert("mask_uniform_edge_255", TilesetScript.neighborhood_mask(uniform, 4, 4, 2, 0) == 255)
	# Eau au centre d'une plaque d'herbe : aucun voisin identique → masque 0.
	var lone := _make_tiles(5, 5, "grass", { "2,2": "water" })
	_assert("mask_isolated_0", TilesetScript.neighborhood_mask(lone, 5, 5, 2, 2) == 0)
	# Case au nord de l'eau : bit S (4) manquant.
	var north := TilesetScript.neighborhood_mask(lone, 5, 5, 2, 1)
	_assert("mask_north_of_water_bit4_clear", (north & 16) == 0)
	_assert("mask_north_of_water_other_bits", north == 255 - 16)
	# Diagonale : eau au NW de la case centrale → bit NW (7) manquant.
	var diag := _make_tiles(3, 3, "grass", { "0,0": "water" })
	var center := TilesetScript.neighborhood_mask(diag, 3, 3, 1, 1)
	_assert("mask_diagonal_nw_clear", (center & 128) == 0)
	_assert("mask_diagonal_nw_only", center == 255 - 128)
	# Terrain explicite : la case centrale a l'eau en diagonale NW.
	var explicit := TilesetScript.neighborhood_mask(diag, 3, 3, 1, 1, "water")
	_assert("mask_explicit_terrain", explicit == 128)
	# Hors bornes → considéré comme même terrain.
	_assert("mask_out_of_bounds_255", TilesetScript.neighborhood_mask(diag, 3, 3, -1, 0) == 255)
	# Masque → variante : dans les bornes du manifeste.
	_assert("mask_to_variant_bounds", TilesetScript.mask_to_variant(center) >= 0 and TilesetScript.mask_to_variant(center) <= 46)

# ---------------------------------------------------------------------------
# 3. Terrain de base
# ---------------------------------------------------------------------------

func _test_base_terrain(map: Dictionary) -> void:
	if not TilesetScript.is_available():
		return
	var manifest: Dictionary = TilesetScript.manifest()
	var base_terrain := str(manifest.get("baseTerrain", ""))
	var floor_terrain := str(manifest.get("floorTerrain", ""))
	# Cimetière de Brumeval : extérieur → terrain de base extérieur.
	var cemetery := TilesetScript.base_terrain_for(map, map.get("tiles", []))
	_assert("base_terrain_cemetery_outdoor", cemetery == base_terrain)
	# Intérieur majoritaire → floor.
	var interior := _make_map(4, 4, floor_terrain)
	_assert("base_terrain_interior_floor", TilesetScript.base_terrain_for(interior, interior.get("tiles", [])) == floor_terrain)
	# Intérieur minoritaire → base extérieur.
	var weak_interior := _make_map(4, 4, "grass")
	var weak_tiles: Array = weak_interior.get("tiles", [])
	for i in range(5):
		weak_tiles[i] = floor_terrain
	_assert("base_terrain_interior_minority", TilesetScript.base_terrain_for(weak_interior, weak_tiles) == base_terrain)
	# Carte vide → base par défaut.
	var empty_map := _make_map(0, 0)
	_assert("base_terrain_empty", TilesetScript.base_terrain_for(empty_map, []) == base_terrain)

# ---------------------------------------------------------------------------
# 4. Décors semés
# ---------------------------------------------------------------------------

func _test_decor_hash() -> void:
	if not TilesetScript.is_available():
		return
	_assert("decor_hash_deterministic", TilesetScript.decor_hash(7, 9, 3) == TilesetScript.decor_hash(7, 9, 3))
	_assert("decor_hash_roll_range", TilesetScript.decor_roll(7, 9) >= 0.0 and TilesetScript.decor_roll(7, 9) < 1.0)
	# Une case de bord (masque != 255) ne reçoit jamais de décor.
	var decor_entries := TilesetScript.decor_entries()
	if decor_entries.is_empty():
		_assert("decor_entries_present", false)
		return
	var decor_terrain := str((decor_entries[0] as Dictionary).get("terrain", ""))
	var border := TilesetScript.decor_for_cell(0, 0, decor_terrain, 127)
	_assert("decor_none_on_border", border.is_empty())
	# Déterminisme : même case = même décor, deux appels identiques.
	for x in range(1, 10):
		for y in range(1, 10):
			var a := TilesetScript.decor_for_cell(x, y, decor_terrain, 255)
			if a.is_empty():
				continue
			var b := TilesetScript.decor_for_cell(x, y, decor_terrain, 255)
			_assert("decor_same_cell_same_result", a == b)
			_assert("decor_variant_in_entry", int(a.get("variant", -1)) >= 0 and int(a.get("row", -1)) >= 0)
			return
	_skip("decor_deterministic", "aucune case semée sur la fenêtre testée")

# ---------------------------------------------------------------------------
# 5. Personnages
# ---------------------------------------------------------------------------

func _test_characters(map: Dictionary) -> void:
	if not CharactersScript.is_available():
		_assert("characters_available", false)
		print("characters_error=", CharactersScript.error_message())
		return
	_assert("characters_available", true)
	var entries: Array = CharactersScript.entries()
	_assert("characters_at_least_9_entries", entries.size() >= 9)
	var all_match := true
	var all_distinct_rows := true
	var seen_rows := {}
	for entry_variant in entries:
		var entry: Dictionary = entry_variant
		var keywords: Array = entry.get("match", [])
		if keywords.is_empty():
			all_match = false
			continue
		var resolved_self := false
		for keyword in keywords:
			var resolved := CharactersScript.entry_for(str(keyword))
			if not resolved.is_empty() and int(resolved.get("row", -1)) == int(entry.get("row", -2)):
				resolved_self = true
				break
		if not resolved_self:
			all_match = false
		var row := int(entry.get("row", -1))
		if seen_rows.has(row):
			all_distinct_rows = false
		seen_rows[row] = true
	_assert("characters_match_keywords", all_match)
	_assert("characters_distinct_rows", all_distinct_rows)
	# Correspondances réelles (rôles présents dans les scénarios / la carte).
	_assert("characters_role_garde", not CharactersScript.entry_for("Garde").is_empty())
	_assert("characters_role_pretresse", not CharactersScript.entry_for("Prêtresse").is_empty())
	_assert("characters_role_paysan", not CharactersScript.entry_for("Paysan").is_empty())
	_assert("characters_role_unknown_empty", CharactersScript.entry_for("Astronaute").is_empty())
	_assert("characters_sheet_frames", CharactersScript.frame_count() == 3)
	_assert("characters_frame_size", CharactersScript.frame_size() == Vector2i(16, 32))
	_assert("characters_default_entry", not CharactersScript.default_entry().is_empty())
	var regions: Array = CharactersScript.regions_for(entries[0])
	_assert("characters_regions_3", regions.size() == 3)
	# Tokens de la carte : les rôles connus doivent résoudre vers une entrée.
	var resolved_tokens := 0
	var play_defaults = map.get("playDefaults", {})
	if play_defaults is Dictionary:
		for token_variant in (play_defaults as Dictionary).get("tokens", []):
			if not token_variant is Dictionary:
				continue
			var token: Dictionary = token_variant
			if not CharactersScript.entry_for(str(token.get("role", "")), str(token.get("label", ""))).is_empty():
				resolved_tokens += 1
	_assert("characters_map_tokens_resolved_%d" % resolved_tokens, resolved_tokens >= 3)

# ---------------------------------------------------------------------------
# 6. Décors pixel (manifeste optionnel, fallback obligatoire)
# ---------------------------------------------------------------------------

func _test_props() -> void:
	PropsScript.set_debug_disabled(true)
	_assert("props_disabled_unavailable", not PropsScript.is_available())
	_assert("props_disabled_no_match", PropsScript.find_entry_for("res://data/props/nature/arbre_valbois.png").is_empty())
	PropsScript.set_debug_disabled(false)
	if not PropsScript.is_available():
		_skip("props_manifest", "props_simple.json absent — fallback peint conservé")
		return
	_assert("props_available", true)
	var entries: Array = PropsScript.entries()
	_assert("props_entries_non_empty", not entries.is_empty())
	# Match prioritaire sur le nom de fichier.
	var tree_entry := PropsScript.find_entry_for("res://data/props/nature/arbre_valbois.png")
	_assert("props_match_filename_arbre", not tree_entry.is_empty())
	if not tree_entry.is_empty():
		_assert("props_arbre_shadow", PropsScript.shadow_radius(tree_entry, 48) > 0.0)
	# Match sur le label quand le nom de fichier ne matche pas.
	var label_entry := PropsScript.find_entry_for("res://data/props/unknown/xyz.png", "Vieille fontaine")
	_assert("props_match_label", not label_entry.is_empty())
	# Aucun match → fallback peint.
	_assert("props_unknown_asset_empty", PropsScript.find_entry_for("res://data/props/unknown/truc_bizarre.png", "Objet inconnu").is_empty())

# ---------------------------------------------------------------------------
# 7. Fallback historique sans atlas
# ---------------------------------------------------------------------------

func _test_fallback_render(map: Dictionary) -> void:
	TilesetScript.set_debug_disabled(true)
	CharactersScript.set_debug_disabled(true)
	var viewport := SubViewport.new()
	viewport.size = VIEW_SIZE
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(viewport)
	var interactive_script: GDScript = load(MAP_INTERACTIVE_PATH)
	var imap: Control = interactive_script.new()
	viewport.add_child(imap)
	imap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var explored := _explored_all(map)
	_configure_map(imap, map, _map_tokens(map), explored)
	for _i in range(6):
		await process_frame
	_assert("fallback_tileset_unavailable", not TilesetScript.is_available())
	_assert("fallback_pixel_inactive", not imap.is_pixel_art_active())
	_assert("fallback_draw_ran", imap.get_draw_count() > 0)
	_assert("fallback_cell_size_positive", imap.get_cell_size() > 0)
	_assert("fallback_scale_matches_cell", is_equal_approx(imap.get_effective_scale(), float(imap.get_cell_size())))
	imap.queue_free()
	viewport.queue_free()
	await process_frame
	TilesetScript.set_debug_disabled(false)
	CharactersScript.set_debug_disabled(false)

# ---------------------------------------------------------------------------
# 8. Rendu pixel dans un SubViewport 800x600
# ---------------------------------------------------------------------------

func _test_pixel_render(map: Dictionary) -> void:
	if not TilesetScript.is_available():
		_assert("pixel_render_atlas_available", false)
		return
	var viewport := SubViewport.new()
	viewport.size = VIEW_SIZE
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(viewport)
	var interactive_script: GDScript = load(MAP_INTERACTIVE_PATH)
	var imap: Control = interactive_script.new()
	viewport.add_child(imap)
	imap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var explored := _explored_all(map)
	_configure_map(imap, map, _map_tokens(map), explored)
	for _i in range(8):
		await process_frame
	_assert("pixel_active", imap.is_pixel_art_active())
	_assert("pixel_draw_ran", imap.get_draw_count() > 0)
	_assert("pixel_cell_size_positive", imap.get_cell_size() > 0)
	var base_cell := int(imap.get("_base_cell"))
	_assert("pixel_base_cell_multiple_16", base_cell > 0 and base_cell % 16 == 0)
	_assert("pixel_nearest_filter", imap.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST)
	var terrain_frames := 0
	var tiles: Array = map.get("tiles", [])
	for tile_variant in tiles:
		var info := TilesetScript.terrain_info(str(tile_variant))
		terrain_frames = maxi(terrain_frames, int(info.get("frames", 1)))
	_assert("pixel_water_animated", terrain_frames > 1)
	_assert("pixel_animation_process", imap.is_processing())
	# `pixelArt: false` → rendu historique même avec l'atlas présent.
	var legacy_map: Dictionary = map.duplicate(true)
	legacy_map["pixelArt"] = false
	imap.configure(legacy_map, _map_tokens(map), [], explored, "oneshot", false, {}, [], [], [], [], [], [])
	for _i in range(3):
		await process_frame
	_assert("pixel_art_false_historical", not imap.is_pixel_art_active())
	_assert("pixel_art_false_linear_filter", imap.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR)
	# Fog : le rendu pixel doit rester stable avec des cases non explorées.
	var fog_map: Dictionary = map.duplicate(true)
	imap.configure(fog_map, _map_tokens(map), [], explored.slice(0, 20), "oneshot", false, {}, [], [], [], [], [], [])
	imap.fog_enabled = true
	imap.queue_redraw()
	var draws_before := int(imap.get_draw_count())
	for _i in range(4):
		await process_frame
	_assert("pixel_fog_draw_ran", imap.get_draw_count() > draws_before)
	# Props pixel : substitution quand le manifeste est présent, sinon fallback.
	var props_available := PropsScript.is_available()
	var pixel_props := 0
	var painted_props := 0
	for prop_variant in map.get("props", []):
		if not prop_variant is Dictionary:
			continue
		var prop: Dictionary = prop_variant
		if not imap._prop_pixel_entry(prop).is_empty():
			pixel_props += 1
		else:
			painted_props += 1
	if props_available:
		_assert("pixel_props_substituted_%d" % pixel_props, pixel_props > 0)
	else:
		_skip("pixel_props_substituted", "manifeste décors absent — fallback peint")
	_assert("pixel_props_accounted", pixel_props + painted_props == map.get("props", []).size())
	imap.queue_free()
	viewport.queue_free()
	await process_frame

# ---------------------------------------------------------------------------

func _explored_all(map: Dictionary) -> Array:
	var explored: Array = []
	var w: int = int(map.get("width", 0))
	var h: int = int(map.get("height", 0))
	for y in range(h):
		for x in range(w):
			explored.append("%d,%d" % [x, y])
	return explored

func _map_tokens(map: Dictionary) -> Array:
	var play_defaults = map.get("playDefaults", {})
	if play_defaults is Dictionary:
		return (play_defaults as Dictionary).get("tokens", [])
	return []
