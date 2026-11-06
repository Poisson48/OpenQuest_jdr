extends SceneTree

## Tests headless de la carte 2D SIMPLE illustrée (fond IA) et de ses lieux
## interactifs (task-1).
##
## Lancement :
##   Godot_v4.7.2-stable_win64_console.exe --headless --path game \
##       --user-data-dir .test_userdata_engine \
##       --script res://scripts/tests/simple_illustrated_map_test.gd
##
## Couverture :
##   - MapInteraction : constantes, sanitize, is_active, alias tolérés ;
##   - polygones : contains (ray casting), bounds, repli rect < 3 points ;
##   - démo `demo-valbois-illustre` : champs, dimensions, lieux et interactions ;
##   - set_simple_background : copie, dimensions, cellPixels, tuiles préservées,
##     renderMode simple conservé, clear_simple_background ;
##   - get_area_at : polygones + priorité au plus petit, circle/rect inchangés ;
##   - rendu InteractiveMap illustré (SubViewport 800x600) : is_illustrated_active,
##     draw, filtre LINEAR, brouillard, grille ;
##   - fallback sans image (repli tuiles) ;
##   - non-régression d'une carte sans fond illustré (pixel/historique) ;
##   - overlay polygon_preview + signal area_activated + navigation double-clic ;
##   - badges de lieux en icônes Lucide (nom résolu, chargement, cache local).

const MapInteractionScript := preload("res://scripts/maps/map_interaction.gd")
const MAP_INTERACTIVE_PATH := "res://scripts/interactive_map.gd"

const ILLUSTRATED_ID := "demo-valbois-illustre"
const ILLUSTRATED_BG := "res://assets/maps/valbois_table_map.png"
const SOURCE_IMAGE := "res://assets/maps/place_du_marche.png"
const VIEW_SIZE := Vector2i(800, 600)

var _failed := false
var _checks := 0
var _md: Node = null
var _created_ids: Array = []
var _created_files: Array = []

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	_md = get_root().get_node("MapData")
	_test_map_interaction()
	_test_polygon_math()
	_test_demo_catalog()
	await _test_set_background()
	_test_area_at_polygon_priority()
	await _test_illustrated_render()
	await _test_fallback_without_image()
	await _test_area_shapes_render()
	_test_area_badge_icons()
	await _test_regular_map_unchanged()
	await _test_polygon_preview_and_click()
	_cleanup()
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
		print("simple_illustrated_map_test:FAIL (%d checks)" % _checks)
		quit(1)
	else:
		print("simple_illustrated_map_test:PASS (%d checks)" % _checks)
		quit(0)

func _explored_all(w: int, h: int) -> Array:
	var explored: Array = []
	for y in range(h):
		for x in range(w):
			explored.append("%d,%d" % [x, y])
	return explored

func _make_illustrated_map_extra(extra: Dictionary) -> Dictionary:
	var map := {
		"id": "test-illustrated",
		"title": "Test illustré",
		"roster": "general",
		"mapKind": "local",
		"renderMode": "simple",
		"groundMode": "illustrated",
		"backgroundImage": "",
		"cellPixels": 70,
		"showGrid": false,
		"fogEnabled": false,
		"width": 6,
		"height": 6,
		"tiles": [],
		"markers": [],
		"props": [],
		"areas": [],
	}
	var tiles: Array = []
	tiles.resize(36)
	tiles.fill("grass")
	map["tiles"] = tiles
	map.merge(extra, true)
	return map

func _configure(imap: Control, map: Dictionary, explored: Array) -> void:
	imap.configure(map, [], [], explored, "oneshot", false, {}, [], [], [], [], [], [])
	imap.suppress_navigation = true
	imap.always_show_areas = true

func _new_viewport() -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = VIEW_SIZE
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(viewport)
	return viewport

func _new_imap(viewport: SubViewport) -> Control:
	var interactive_script: GDScript = load(MAP_INTERACTIVE_PATH)
	var imap: Control = interactive_script.new()
	viewport.add_child(imap)
	imap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return imap

func _cleanup() -> void:
	for map_id in _created_ids:
		_md.delete_map(str(map_id))
	for path in _created_files:
		if FileAccess.file_exists(str(path)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(str(path)))
	_created_ids.clear()
	_created_files.clear()

# ---------------------------------------------------------------------------
# 1. MapInteraction
# ---------------------------------------------------------------------------

func _test_map_interaction() -> void:
	_assert("interaction_type_constants",
		MapInteractionScript.TYPE_NONE == "none"
		and MapInteractionScript.TYPE_MESSAGE == "message"
		and MapInteractionScript.TYPE_EFFECT == "effect")
	_assert("interaction_effect_constants",
		MapInteractionScript.EFFECT_REVEAL_FOG == "reveal_fog"
		and MapInteractionScript.EFFECT_ROLL == "roll"
		and MapInteractionScript.EFFECT_SHOW_OBJECT == "show_object")

	var empty := MapInteractionScript.default_interaction()
	_assert("interaction_default_none", str(empty.get("type", "")) == "none")
	_assert("interaction_default_data_keys",
		(empty.get("data", {}) as Dictionary).has("radius")
		and (empty.get("data", {}) as Dictionary).has("dice")
		and (empty.get("data", {}) as Dictionary).has("objectLabel")
		and (empty.get("data", {}) as Dictionary).has("objectText")
		and (empty.get("data", {}) as Dictionary).has("objectImage"))
	_assert("interaction_default_inactive", not MapInteractionScript.is_active(empty))

	# Lieu à clés plates, message.
	var message_area := {
		"interactionType": "message",
		"interactionText": "Bonjour voyageur.",
		"interactionSpeaker": "Aubergiste",
	}
	var message := MapInteractionScript.sanitize(message_area)
	_assert("interaction_message_type", str(message.get("type", "")) == "message")
	_assert("interaction_message_text", str(message.get("text", "")) == "Bonjour voyageur.")
	_assert("interaction_message_speaker", str(message.get("speaker", "")) == "Aubergiste")
	_assert("interaction_message_active", MapInteractionScript.is_active(message_area))

	# Effet dé, avec alias `formula` toléré.
	var roll_area := {
		"interactionType": "effect",
		"interactionEffect": "roll",
		"interactionData": {"formula": "2d6", "radius": 3},
	}
	var roll := MapInteractionScript.sanitize(roll_area)
	_assert("interaction_effect_roll", str(roll.get("effect", "")) == "roll")
	_assert("interaction_alias_formula_to_dice", str(roll.get("data", {}).get("dice", "")) == "2d6")
	_assert("interaction_radius_kept", int(roll.get("data", {}).get("radius", 0)) == 3)
	_assert("interaction_roll_active", MapInteractionScript.is_active(roll_area))

	# Effet invalide / none : inactif.
	var bad_effect := {"interactionType": "effect", "interactionEffect": "explosion"}
	_assert("interaction_bad_effect_inactive", not MapInteractionScript.is_active(bad_effect))
	var none_area := {"interactionType": "none", "interactionText": "ignoré"}
	_assert("interaction_none_inactive", not MapInteractionScript.is_active(none_area))
	_assert("interaction_sanitize_non_dict", str(MapInteractionScript.sanitize(null).get("type", "")) == "none")

	# Entrée déjà normalisée : idempotent.
	var normalized := MapInteractionScript.sanitize(message)
	_assert("interaction_sanitize_idempotent", normalized == message)

	# Révéler le brouillard.
	var reveal := {"interactionType": "effect", "interactionEffect": "reveal_fog",
		"interactionData": {"radius": 4}}
	var reveal_norm := MapInteractionScript.sanitize(reveal)
	_assert("interaction_reveal_fog", str(reveal_norm.get("effect", "")) == "reveal_fog")
	_assert("interaction_reveal_radius", int(reveal_norm.get("data", {}).get("radius", 0)) == 4)
	_assert("interaction_reveal_active", MapInteractionScript.is_active(reveal))

# ---------------------------------------------------------------------------
# 2. Polygones
# ---------------------------------------------------------------------------

func _test_polygon_math() -> void:
	var square := [
		{"x": 2.0, "y": 2.0}, {"x": 8.0, "y": 2.0},
		{"x": 8.0, "y": 6.0}, {"x": 2.0, "y": 6.0},
	]
	_assert("polygon_contains_center", _md.polygon_contains(square, 5.0, 4.0))
	_assert("polygon_contains_corner_inside", _md.polygon_contains(square, 2.5, 2.5))
	_assert("polygon_contains_outside_right", not _md.polygon_contains(square, 9.0, 4.0))
	_assert("polygon_contains_outside_top", not _md.polygon_contains(square, 5.0, 1.0))
	_assert("polygon_contains_below_three_points", not _md.polygon_contains(
		[{"x": 0.0, "y": 0.0}, {"x": 2.0, "y": 2.0}], 1.0, 1.0))
	var bounds: Rect2 = _md.polygon_bounds(square)
	_assert("polygon_bounds_position", bounds.position == Vector2(2.0, 2.0))
	_assert("polygon_bounds_size", bounds.size == Vector2(6.0, 4.0))
	_assert("polygon_bounds_empty", _md.polygon_bounds([]).size == Vector2.ZERO)
	# Accepte aussi des Vector2.
	var vector_square: Array = [Vector2(0, 0), Vector2(4, 0), Vector2(2, 4)]
	_assert("polygon_contains_vector2", _md.polygon_contains(vector_square, 2.0, 2.0))
	var triangle_bounds: Rect2 = _md.polygon_bounds(vector_square)
	_assert("polygon_bounds_vector2", triangle_bounds.size == Vector2(4.0, 4.0))

# ---------------------------------------------------------------------------
# 3. Démo illustrée du catalogue
# ---------------------------------------------------------------------------

func _test_demo_catalog() -> void:
	_assert("demo_id_registered", _md.is_demo_map_id(ILLUSTRATED_ID))
	var map: Dictionary = _md.get_by_id(ILLUSTRATED_ID)
	_assert("demo_present", not map.is_empty())
	if map.is_empty():
		return
	_assert("demo_render_mode_simple", str(map.get("renderMode", "")) == "simple")
	_assert("demo_ground_mode_illustrated", str(map.get("groundMode", "")) == "illustrated")
	_assert("demo_eight_areas", (_md.get_areas(map) as Array).size() >= 8)
	_assert("demo_cell_pixels_70", int(map.get("cellPixels", 0)) == 70)
	_assert("demo_width_29", int(map.get("width", 0)) == 29)
	_assert("demo_height_16", int(map.get("height", 0)) == 16)
	_assert("demo_show_grid_false", not bool(map.get("showGrid", true)))
	_assert("demo_fog_disabled", not bool(map.get("fogEnabled", true)))
	_assert("demo_is_illustrated_simple", _md.is_illustrated_simple(map))
	_assert("demo_background_path", _md.get_simple_background_path(map) == ILLUSTRATED_BG)
	_assert("demo_simple_cell_pixels", _md.get_simple_cell_pixels(map) == 70)
	_assert("demo_background_exists", FileAccess.file_exists(ILLUSTRATED_BG))
	_assert("demo_tiles_fallback_size", (map.get("tiles", []) as Array).size() == 29 * 16)
	var texture: Texture2D = _md.get_background_texture(map)
	_assert("demo_texture_loaded", texture != null)
	if texture != null:
		_assert("demo_texture_2048x1103", texture.get_width() == 2048 and texture.get_height() == 1103)
	# Cache : même texture renvoyée sans redécodage.
	_assert("demo_texture_cache_identity", _md.get_background_texture(map) == texture)

	# Interactions : temple (message), forge (show_object), fontaine (roll),
	# taverne (message + targetMapId), sortie (message).
	var temple: Dictionary = _md.get_area(map, "area-temple-eliaudre")
	_assert("demo_temple_present", not temple.is_empty())
	var temple_interaction: Dictionary = _md.get_area_interaction(temple)
	_assert("demo_temple_message", str(temple_interaction.get("type", "")) == "message")
	_assert("demo_temple_text", not str(temple_interaction.get("text", "")).is_empty())
	_assert("demo_temple_active", _md.area_interaction_active(temple))

	var forge: Dictionary = _md.get_area(map, "area-forge")
	var forge_interaction: Dictionary = _md.get_area_interaction(forge)
	_assert("demo_forge_effect", str(forge_interaction.get("effect", "")) == "show_object")
	var object_image := str(forge_interaction.get("data", {}).get("objectImage", ""))
	_assert("demo_forge_object_image_exists", not object_image.is_empty() and FileAccess.file_exists(object_image))
	_assert("demo_forge_object_label", not str(forge_interaction.get("data", {}).get("objectLabel", "")).is_empty())

	var fontaine: Dictionary = _md.get_area(map, "area-fontaine")
	var fontaine_interaction: Dictionary = _md.get_area_interaction(fontaine)
	_assert("demo_fontaine_roll", str(fontaine_interaction.get("effect", "")) == "roll")
	_assert("demo_fontaine_dice", str(fontaine_interaction.get("data", {}).get("dice", "")) == "1d20")

	var taverne: Dictionary = _md.get_area(map, "area-taverne-cerf")
	_assert("demo_taverne_target", str(taverne.get("targetMapId", "")) == "demo-auberge-simple")
	_assert("demo_taverne_target_exists", not _md.get_by_id("demo-auberge-simple").is_empty())
	_assert("demo_taverne_interaction", _md.area_interaction_active(taverne))

	# Tous les lieux de la démo portent une interaction active.
	var inactive: Array = []
	for area_variant in _md.get_areas(map):
		var area: Dictionary = area_variant
		if not _md.area_interaction_active(area):
			inactive.append(str(area.get("id", "")))
	_assert("demo_all_areas_interactive", inactive.is_empty())
	if not inactive.is_empty():
		print("inactive_areas=", inactive)

	# Coordonnées : le clic au centre du temple / de la fontaine tombe juste.
	var temple_at: Dictionary = _md.get_area_at(map, 14.5, 3.5)
	_assert("demo_area_at_temple", str(temple_at.get("id", "")) == "area-temple-eliaudre")
	var fountain_at: Dictionary = _md.get_area_at(map, 14.0, 7.8)
	_assert("demo_area_at_fontaine_priority", str(fountain_at.get("id", "")) == "area-fontaine")
	var exit_at: Dictionary = _md.get_area_at(map, 14.7, 15.0)
	_assert("demo_area_at_exit", str(exit_at.get("id", "")) == "area-sortie-capitale")

# ---------------------------------------------------------------------------
# 4. Import d'un fond IA (set_simple_background / clear)
# ---------------------------------------------------------------------------

func _test_set_background() -> void:
	var map: Dictionary = _md.create_illustrated_map("Test fond IA", "general", "local")
	var map_id := str(map.get("id", ""))
	_created_ids.append(map_id)
	_assert("create_illustrated_map_added", not _md.get_by_id(map_id).is_empty())
	_assert("create_illustrated_map_simple", str(map.get("renderMode", "")) == "simple")
	_assert("create_illustrated_map_ground_mode", str(map.get("groundMode", "")) == "illustrated")
	_assert("create_illustrated_map_fog_off", not bool(map.get("fogEnabled", true)))
	_assert("create_illustrated_map_grid_off", not bool(map.get("showGrid", true)))
	_assert("create_illustrated_map_no_background", _md.get_simple_background_path(map).is_empty())
	_assert("create_illustrated_map_texture_null", _md.get_background_texture(map) == null)

	var result: Dictionary = _md.set_simple_background(map_id, SOURCE_IMAGE)
	_assert("set_background_ok", bool(result.get("ok", false)))
	_assert("set_background_no_error", str(result.get("error", "")).is_empty())
	var dest := str(result.get("path", ""))
	_assert("set_background_path_user_dir", dest.begins_with("user://map_assets/"))
	_assert("set_background_file_copied", not dest.is_empty() and FileAccess.file_exists(dest))
	_created_files.append(dest)
	_assert("set_background_cell_pixels", int(result.get("cellPixels", 0)) == 70)
	var expected_cells: Vector2i = _md.suggest_cells_from_image(dest, 70)
	_assert("set_background_width", int(result.get("width", 0)) == expected_cells.x)
	_assert("set_background_height", int(result.get("height", 0)) == expected_cells.y)

	var updated: Dictionary = _md.get_by_id(map_id)
	_assert("set_background_ground_mode", str(updated.get("groundMode", "")) == "illustrated")
	_assert("set_background_image_field", str(updated.get("backgroundImage", "")) == dest)
	_assert("set_background_render_mode_simple", str(updated.get("renderMode", "")) == "simple")
	_assert("set_background_is_illustrated", _md.is_illustrated_simple(updated))
	_assert("set_background_path_getter", _md.get_simple_background_path(updated) == dest)
	_assert("set_background_grid_size", int(_md.get_grid_config(updated).get("size", 0)) == 70)
	_assert("set_background_tiles_resized", (updated.get("tiles", []) as Array).size() == expected_cells.x * expected_cells.y)
	_assert("set_background_texture_loaded", _md.get_background_texture(updated) != null)

	# Redimensionnement non destructif : une tuile sentinelle est conservée.
	var sentinel_map: Dictionary = _md.get_by_id(map_id)
	var sentinel_tiles: Array = sentinel_map.get("tiles", [])
	sentinel_tiles[0] = "water"
	sentinel_map["tiles"] = sentinel_tiles
	_md.update_map(sentinel_map)
	var second: Dictionary = _md.set_simple_background(map_id, SOURCE_IMAGE, 100)
	_assert("set_background_custom_cell_pixels", int(second.get("cellPixels", 0)) == 100)
	var second_cells: Vector2i = _md.suggest_cells_from_image(dest, 100)
	_assert("set_background_custom_width", int(second.get("width", 0)) == second_cells.x)
	var resized: Dictionary = _md.get_by_id(map_id)
	var resized_tiles: Array = resized.get("tiles", [])
	_assert("set_background_tiles_preserved", resized_tiles.size() == second_cells.x * second_cells.y and str(resized_tiles[0]) == "water")
	_assert("set_background_grid_size_100", int(_md.get_grid_config(resized).get("size", 0)) == 100)
	_assert("set_background_cache_refreshed", _md.get_background_texture(resized) != null)

	# Import impossible : carte inconnue.
	var bad: Dictionary = _md.set_simple_background("carte-inexistante-xyz", SOURCE_IMAGE)
	_assert("set_background_unknown_map", not bool(bad.get("ok", true)) and not str(bad.get("error", "")).is_empty())
	# Image introuvable.
	var bad_image: Dictionary = _md.set_simple_background(map_id, "res://assets/maps/inexistant.png")
	_assert("set_background_missing_image", not bool(bad_image.get("ok", true)))

	# Retour aux tuiles.
	_md.clear_simple_background(map_id)
	var cleared: Dictionary = _md.get_by_id(map_id)
	_assert("clear_background_ground_mode", str(cleared.get("groundMode", "")) == "tiles")
	_assert("clear_background_image_field", str(cleared.get("backgroundImage", "")).is_empty())
	_assert("clear_background_not_illustrated", not _md.is_illustrated_simple(cleared))
	_assert("clear_background_texture_null", _md.get_background_texture(cleared) == null)

# ---------------------------------------------------------------------------
# 5. get_area_at : polygones, cercles, priorité au plus petit
# ---------------------------------------------------------------------------

func _test_area_at_polygon_priority() -> void:
	var big_polygon := {
		"id": "big", "shape": "polygon",
		"x": 5.0, "y": 5.0, "w": 10.0, "h": 10.0,
		"points": [
			{"x": 0.0, "y": 0.0}, {"x": 10.0, "y": 0.0},
			{"x": 10.0, "y": 10.0}, {"x": 0.0, "y": 10.0},
		],
	}
	var small_polygon := {
		"id": "small", "shape": "polygon",
		"x": 5.0, "y": 5.0, "w": 2.0, "h": 2.0,
		"points": [
			{"x": 4.0, "y": 4.0}, {"x": 6.0, "y": 4.0},
			{"x": 6.0, "y": 6.0}, {"x": 4.0, "y": 6.0},
		],
	}
	var circle := {
		"id": "circle", "shape": "circle",
		"x": 15.0, "y": 5.0, "w": 4.0, "h": 4.0,
	}
	var polygon_no_points := {
		"id": "fallback-rect", "shape": "polygon",
		"x": 20.0, "y": 20.0, "w": 4.0, "h": 4.0,
		"points": [{"x": 20.0, "y": 20.0}, {"x": 22.0, "y": 21.0}],
	}
	var map := {"areas": [big_polygon, small_polygon, circle, polygon_no_points]}

	_assert("area_at_polygon_smallest_wins", str(_md.get_area_at(map, 5.0, 5.0).get("id", "")) == "small")
	_assert("area_at_polygon_big_outside_small", str(_md.get_area_at(map, 2.0, 5.0).get("id", "")) == "big")
	_assert("area_at_nothing", _md.get_area_at(map, 30.0, 30.0).is_empty())
	_assert("area_at_circle_center", str(_md.get_area_at(map, 15.0, 5.0).get("id", "")) == "circle")
	_assert("area_at_circle_outside", _md.get_area_at(map, 18.5, 5.0).is_empty())
	_assert("area_at_polygon_rect_fallback", str(_md.get_area_at(map, 20.0, 20.0).get("id", "")) == "fallback-rect")

# ---------------------------------------------------------------------------
# 6. Rendu illustré (SubViewport 800x600)
# ---------------------------------------------------------------------------

func _test_illustrated_render() -> void:
	var map: Dictionary = _md.get_by_id(ILLUSTRATED_ID)
	var viewport := _new_viewport()
	var imap := _new_imap(viewport)
	_configure(imap, map, _explored_all(29, 16))
	for _i in range(6):
		await process_frame
	_assert("illustrated_active", imap.is_illustrated_active())
	_assert("illustrated_draw_ran", imap.get_draw_count() > 0)
	_assert("illustrated_cell_size_positive", imap.get_cell_size() > 0)
	_assert("illustrated_linear_filter", imap.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR)
	_assert("illustrated_scale_matches_cell", is_equal_approx(imap.get_effective_scale(), float(imap.get_cell_size())))
	var map_px: Vector2 = imap.get_map_pixel_size()
	_assert("illustrated_map_pixel_size", is_equal_approx(map_px.x, 29.0 * float(imap.get_cell_size())))

	# Grille optionnelle : pas de crash, le rendu continue.
	var grid_map: Dictionary = map.duplicate(true)
	grid_map["showGrid"] = true
	imap.configure(grid_map, [], [], _explored_all(29, 16), "oneshot", false, {}, [], [], [], [], [], [])
	imap.suppress_navigation = true
	imap.always_show_areas = true
	var draws_before := int(imap.get_draw_count())
	for _i in range(3):
		await process_frame
	_assert("illustrated_grid_draw_ran", imap.get_draw_count() > draws_before)
	_assert("illustrated_grid_still_active", imap.is_illustrated_active())

	# Brouillard : cases non explorées → brume dessinée, pas de crash.
	var fog_map: Dictionary = map.duplicate(true)
	fog_map["fogEnabled"] = true
	imap.configure(fog_map, [], [], _explored_all(29, 16).slice(0, 40), "oneshot", false, {}, [], [], [], [], [], [])
	imap.suppress_navigation = true
	imap.always_show_areas = true
	imap.fog_enabled = true
	draws_before = int(imap.get_draw_count())
	for _i in range(4):
		await process_frame
	_assert("illustrated_fog_draw_ran", imap.get_draw_count() > draws_before)
	_assert("illustrated_fog_still_active", imap.is_illustrated_active())

	imap.queue_free()
	viewport.queue_free()
	await process_frame

# ---------------------------------------------------------------------------
# 7. Fallback sans image : repli tuiles, aucun crash
# ---------------------------------------------------------------------------
func _test_fallback_without_image() -> void:
	var map := _make_illustrated_map_extra({})
	_assert("fallback_is_illustrated_simple", _md.is_illustrated_simple(map))
	_assert("fallback_texture_null", _md.get_background_texture(map) == null)
	var viewport := _new_viewport()
	var imap := _new_imap(viewport)
	_configure(imap, map, _explored_all(6, 6))
	for _i in range(4):
		await process_frame
	_assert("fallback_illustrated_inactive", not imap.is_illustrated_active())
	_assert("fallback_draw_ran", imap.get_draw_count() > 0)
	imap.queue_free()
	viewport.queue_free()
	await process_frame

# ---------------------------------------------------------------------------
# 8. Rendu des formes de lieux (rect / circle / polygon) + badges
# ---------------------------------------------------------------------------

func _test_area_shapes_render() -> void:
	var map := _make_illustrated_map_extra({
		"areas": [
			{
				"id": "shape-rect", "shape": "rect",
				"x": 2.0, "y": 2.0, "w": 1.6, "h": 1.6, "label": "Rect",
				"category": "poi", "interactionType": "message", "interactionText": "Rect",
			},
			{
				"id": "shape-circle", "shape": "circle",
				"x": 4.0, "y": 4.0, "w": 1.6, "h": 1.6, "label": "Cercle",
				"category": "poi", "interactionType": "message", "interactionText": "Cercle",
			},
			{
				"id": "shape-polygon", "shape": "polygon",
				"x": 3.0, "y": 2.0, "w": 2.0, "h": 1.0, "label": "Polygone",
				"category": "poi",
				"points": [
					{"x": 2.0, "y": 1.5}, {"x": 4.0, "y": 1.5}, {"x": 3.0, "y": 2.5},
				],
				"interactionType": "effect", "interactionEffect": "reveal_fog",
				"interactionData": {"radius": 2},
			},
		],
	})
	var viewport := _new_viewport()
	var imap := _new_imap(viewport)
	_configure(imap, map, _explored_all(6, 6))
	# Survol du polygone pour forcer le libellé au survol.
	imap._hovered_area_id = "shape-polygon"
	var draws_before := int(imap.get_draw_count())
	for _i in range(4):
		await process_frame
	_assert("area_shapes_draw_ran", imap.get_draw_count() > draws_before)
	_assert("area_shapes_still_render", imap.get_draw_count() > 0)
	# Les trois formes sont bien détectées au clic (et le polygone est actif).
	_assert("area_shapes_get_area_at_rect",
		str(_md.get_area_at(map, 2.0, 2.0).get("id", "")) == "shape-rect")
	_assert("area_shapes_get_area_at_circle",
		str(_md.get_area_at(map, 4.7, 4.0).get("id", "")) == "shape-circle")
	_assert("area_shapes_get_area_at_polygon",
		str(_md.get_area_at(map, 3.0, 1.8).get("id", "")) == "shape-polygon")
	_assert("area_shapes_polygon_inactive_outside",
		_md.get_area_at(map, 3.0, 2.9).is_empty())
	# Badges lisibles sans crash aux zooms extrêmes (50 % et 300 %).
	var zoom_anchor := Vector2(VIEW_SIZE) * 0.5
	imap._apply_zoom(0.5, zoom_anchor)
	draws_before = int(imap.get_draw_count())
	for _i in range(2):
		await process_frame
	_assert("area_shapes_zoom_out_50", imap.get_draw_count() > draws_before)
	imap._apply_zoom(6.0, zoom_anchor)
	draws_before = int(imap.get_draw_count())
	for _i in range(2):
		await process_frame
	_assert("area_shapes_zoom_in_300", imap.get_draw_count() > draws_before)
	imap.queue_free()
	viewport.queue_free()
	await process_frame

# ---------------------------------------------------------------------------
# 9. Badges de lieux en icônes Lucide (socle UI) + cache local
# ---------------------------------------------------------------------------

func _test_area_badge_icons() -> void:
	var interactive_script: GDScript = load(MAP_INTERACTIVE_PATH)
	var imap: Control = interactive_script.new()
	# Résolution du nom d'icône par type / effet d'interaction.
	_assert("badge_icon_message",
		imap.area_badge_icon_name({"interactionType": "message"}) == "message-square")
	_assert("badge_icon_show_object",
		imap.area_badge_icon_name({"interactionType": "effect", "interactionEffect": "show_object"}) == "package")
	_assert("badge_icon_roll",
		imap.area_badge_icon_name({"interactionType": "effect", "interactionEffect": "roll"}) == "dice-5")
	_assert("badge_icon_reveal_fog",
		imap.area_badge_icon_name({"interactionType": "effect", "interactionEffect": "reveal_fog"}) == "cloud")
	_assert("badge_icon_other_effect",
		imap.area_badge_icon_name({"interactionType": "effect", "interactionEffect": "inconnu"}) == "zap")
	_assert("badge_icon_inactive_empty",
		imap.area_badge_icon_name({"interactionType": "none"}).is_empty())
	# Les cinq SVG du socle existent et se chargent.
	for icon_name in ["message-square", "package", "dice-5", "cloud", "zap"]:
		var path := "res://assets/icons/ui/%s.svg" % icon_name
		_assert("badge_icon_file_%s" % icon_name, FileAccess.file_exists(path))
	var message_area := {"interactionType": "message"}
	var message_texture: Texture2D = imap.area_badge_texture(message_area)
	_assert("badge_icon_message_texture", message_texture != null)
	# Cache : deuxième appel = même texture, aucune entrée supplémentaire.
	var cache_size := (imap._area_badge_icon_cache as Dictionary).size()
	var message_texture_bis: Texture2D = imap.area_badge_texture(message_area)
	_assert("badge_icon_cache_identity", message_texture_bis == message_texture)
	_assert("badge_icon_cache_no_reload", (imap._area_badge_icon_cache as Dictionary).size() == cache_size)
	# Tous les effets résolvent une texture non nulle.
	for effect_id in ["show_object", "roll", "reveal_fog", "inconnu"]:
		var texture: Texture2D = imap.area_badge_texture(
			{"interactionType": "effect", "interactionEffect": effect_id})
		_assert("badge_icon_texture_%s" % effect_id, texture != null)
	imap.free()

# ---------------------------------------------------------------------------
# 10. Non-régression : cartes sans fond illustré
# ---------------------------------------------------------------------------

func _test_regular_map_unchanged() -> void:
	var village: Dictionary = _md.get_by_id("demo-village-simple")
	_assert("regular_map_present", not village.is_empty())
	if not village.is_empty():
		_assert("regular_map_not_illustrated", not _md.is_illustrated_simple(village))
		var viewport := _new_viewport()
		var imap := _new_imap(viewport)
		_configure(imap, village, _explored_all(int(village.get("width", 0)), int(village.get("height", 0))))
		for _i in range(5):
			await process_frame
		_assert("regular_map_illustrated_inactive", not imap.is_illustrated_active())
		_assert("regular_map_draw_ran", imap.get_draw_count() > 0)
		imap.queue_free()
		viewport.queue_free()
		await process_frame
	# Carte monde avec brouillard : rendu toujours fonctionnel.
	var world: Dictionary = _md.get_by_id("demo-valbois-monde")
	if not world.is_empty():
		var viewport_w := _new_viewport()
		var imap_w := _new_imap(viewport_w)
		imap_w.configure(world, [], [], _explored_all(36, 24).slice(0, 80), "oneshot", false, {}, [], [], [], [], [], [])
		imap_w.suppress_navigation = true
		imap_w.always_show_areas = true
		for _i in range(4):
			await process_frame
		_assert("world_fog_draw_ran", imap_w.get_draw_count() > 0)
		imap_w.queue_free()
		viewport_w.queue_free()
		await process_frame

# ---------------------------------------------------------------------------
# 11. Overlay polygon_preview + clic sur lieu interactif + navigation
# ---------------------------------------------------------------------------

func _test_polygon_preview_and_click() -> void:
	var map: Dictionary = _md.get_by_id(ILLUSTRATED_ID)
	var viewport := _new_viewport()
	var imap := _new_imap(viewport)
	_configure(imap, map, _explored_all(29, 16))
	imap.suppress_navigation = false
	imap.always_show_areas = false
	for _i in range(4):
		await process_frame

	# Aperçu de tracé polygone : dessiné sans crash.
	imap.set_overlay({"polygon_preview": [
		{"x": 1.0, "y": 1.0}, {"x": 3.0, "y": 2.0}, {"x": 5.0, "y": 1.0},
	]})
	var draws_before := int(imap.get_draw_count())
	for _i in range(3):
		await process_frame
	_assert("polygon_preview_draw_ran", imap.get_draw_count() > draws_before)

	# Clic simple sur le temple → area_activated.
	var activated: Array = []
	imap.area_activated.connect(func(area: Dictionary) -> void: activated.append(area))
	var navigation: Array = []
	imap.navigation_requested.connect(func(action: String, data: Dictionary) -> void:
		navigation.append({"action": action, "data": data}))
	imap._handle_cell_click(14, 3, false)
	_assert("click_temple_activated", activated.size() == 1)
	if activated.size() == 1:
		_assert("click_temple_area_id", str((activated[0] as Dictionary).get("id", "")) == "area-temple-eliaudre")
	_assert("click_temple_no_navigation", navigation.is_empty())

	# Clic simple sur la taverne (interaction active) → interaction, pas navigation.
	imap._handle_cell_click(9, 6, false)
	_assert("click_taverne_activated", activated.size() == 2)
	if activated.size() == 2:
		_assert("click_taverne_area_id", str((activated[1] as Dictionary).get("id", "")) == "area-taverne-cerf")
	_assert("click_taverne_no_navigation", navigation.is_empty())

	# Double-clic sur la taverne → navigation existante conservée (enter_area).
	imap._handle_cell_click(9, 6, true)
	_assert("double_click_navigation", navigation.size() == 1)
	if navigation.size() == 1:
		var nav_entry: Dictionary = navigation[0]
		_assert("double_click_action", str(nav_entry.get("action", "")) == "enter_area")
		_assert("double_click_area_id", str((nav_entry.get("data", {}) as Dictionary).get("areaId", "")) == "area-taverne-cerf")
	_assert("double_click_no_extra_activation", activated.size() == 2)

	imap.queue_free()
	viewport.queue_free()
	await process_frame
