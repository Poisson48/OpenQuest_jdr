extends SceneTree

## Tests headless du rendu pixel « round 4 » : marqueurs de session pixel,
## brume de brouillard procédurale et variantes de décors.
##
## Lancement (SANS --quit, le script quitte lui-même) :
##   Godot_v4.7.2-stable_win64_console.exe --headless --path game \
##       --user-data-dir .test_userdata \
##       --script res://scripts/tests/simple_pixel_visual_test.gd
##
## Hors headless, le même script produit deux captures de contrôle :
##   docs/screenshots/carte_2d_pixel_brume.png     (lisière de brume)
##   docs/screenshots/carte_2d_pixel_marqueurs.png (tous les marqueurs pixel)
##
## Couverture :
##   - mapping marqueur → décor pixel (poi/treasure/camp/city/capital/ruin/
##     dungeon/exit/link/danger/quest) + replis tolérants (crane→rocher,
##     oriflamme→panneau_bois) + npc → chibi ;
##   - fallback historique intact sans atlas / sans manifeste décors ;
##   - variantes de props : hash déterministe id+position, tolérance absente ;
##   - brume : tons déterministes, lisière, dessin sans crash fog on/off ;
##   - rendu pixel complet sans crash dans un SubViewport 960x600.

const TilesetScript := preload("res://scripts/maps/simple/simple_tileset.gd")
const CharactersScript := preload("res://scripts/maps/simple/simple_characters.gd")
const PropsScript := preload("res://scripts/maps/simple/simple_props.gd")
const MAP_INTERACTIVE_PATH := "res://scripts/interactive_map.gd"

const VIEW_SIZE := Vector2i(960, 600)
const OUT_DIR := "res://../docs/screenshots"
const CAPTURE_BRUME := "carte_2d_pixel_brume"
const CAPTURE_MARQUEURS := "carte_2d_pixel_marqueurs"

## Mapping attendu (le repli est calculé dans le test si le décor dédié manque).
const MARKER_EXPECTED := {
	"poi": "panneau_bois",
	"treasure": "coffre_fer",
	"camp": "tas_foin",
	"city": "maison",
	"capital": "tour",
	"ruin": "tour",
	"dungeon": "temple_pierre",
	"exit": "porte_bois",
	"link": "porte_bois",
	"danger": "crane",
	"quest": "oriflamme",
}
const MARKER_FALLBACKS := {
	"danger": "rocher",
	"quest": "panneau_bois",
}

var _failed := false
var _checks := 0
var _viewport: SubViewport = null
var _imap: Control = null
var _interactive_script: GDScript = null

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	if not TilesetScript.is_available():
		_assert("pixel_atlas_available", false)
		print("tileset_error=", TilesetScript.error_message())
		_finish()
		return
	_interactive_script = load(MAP_INTERACTIVE_PATH)
	_viewport = SubViewport.new()
	_viewport.size = VIEW_SIZE
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(_viewport)
	_imap = _interactive_script.new()
	_viewport.add_child(_imap)
	_imap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var marker_map := _make_marker_map()
	await _configure(_imap, marker_map)
	_test_marker_mapping()
	await _test_marker_render(marker_map)
	_test_prop_variants()
	await _test_fog()
	await _test_fallbacks(marker_map)
	if DisplayServer.get_name() != "headless":
		await _capture_visuals(marker_map)

	_imap.queue_free()
	_viewport.queue_free()
	await process_frame
	_finish()

# ---------------------------------------------------------------------------
# Infrastructure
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
		print("simple_pixel_visual_test:FAIL (%d checks)" % _checks)
		quit(1)
	else:
		print("simple_pixel_visual_test:PASS (%d checks)" % _checks)
		quit(0)

func _configure(imap: Control, map: Dictionary, explored: Array = []) -> void:
	var cells := explored
	if cells.is_empty():
		cells = _explored_all(map)
	imap.configure(map, [], [], cells, "oneshot", false, {}, [], [], [], [], [], [], [], [])
	imap.suppress_navigation = true
	imap.always_show_areas = false
	for _i in range(6):
		await process_frame

func _explored_all(map: Dictionary) -> Array:
	var explored: Array = []
	for y in range(int(map.get("height", 0))):
		for x in range(int(map.get("width", 0))):
			explored.append("%d,%d" % [x, y])
	return explored

func _make_tiles(width: int, height: int, overrides: Dictionary = {}) -> Array:
	var tiles: Array = []
	tiles.resize(width * height)
	tiles.fill("grass")
	# Bord forêt + un chemin, un plan d'eau et une place : rendu lisible.
	for y in range(height):
		for x in range(width):
			var id := "grass"
			if x == 0 or y == 0 or x == width - 1 or y == height - 1:
				id = "forest"
			elif y == int(height / 2):
				id = "road"
			elif x >= 3 and x <= 5 and y >= 2 and y <= 3:
				id = "water"
			elif x >= width - 5 and x <= width - 3 and y >= height - 4 and y <= height - 3:
				id = "stone"
			tiles[y * width + x] = id
	for key in overrides.keys():
		var parts := str(key).split(",")
		tiles[int(parts[1]) * width + int(parts[0])] = str(overrides[key])
	return tiles

func _make_marker_map() -> Dictionary:
	var width := 12
	var height := 8
	var markers: Array = [
		{"id": "mk-poi", "x": 2, "y": 2, "type": "poi", "label": "Panneau"},
		{"id": "mk-treasure", "x": 4, "y": 2, "type": "treasure", "label": "Coffre"},
		{"id": "mk-camp", "x": 6, "y": 2, "type": "camp", "label": "Camp"},
		{"id": "mk-city", "x": 8, "y": 2, "type": "city", "label": "Ville"},
		{"id": "mk-capital", "x": 10, "y": 2, "type": "capital", "label": "Capitale"},
		{"id": "mk-ruin", "x": 1, "y": 5, "type": "ruin", "label": "Ruine"},
		{"id": "mk-dungeon", "x": 3, "y": 5, "type": "dungeon", "label": "Donjon"},
		{"id": "mk-exit", "x": 5, "y": 5, "type": "exit", "label": "Sortie"},
		{"id": "mk-danger", "x": 8, "y": 5, "type": "danger", "label": "Danger"},
		{"id": "mk-quest", "x": 10, "y": 5, "type": "quest", "label": "Quête"},
		{"id": "mk-npc", "x": 7, "y": 6, "type": "npc", "role": "Garde", "label": "Capitaine Rhen"},
	]
	var props: Array = [
		{"id": "p-arbre", "asset": "res://data/props/nature/arbre_valbois.png", "x": 2.0, "y": 6.0, "w": 1.0, "h": 1.0},
		{"id": "p-fontaine", "asset": "res://data/props/objects/fontaine.png", "x": 6.0, "y": 6.0, "w": 1.0, "h": 1.0},
	]
	return {
		"id": "test-visual-marqueurs",
		"title": "Test marqueurs",
		"width": width,
		"height": height,
		"tiles": _make_tiles(width, height),
		"markers": markers,
		"props": props,
		"areas": [],
		"renderMode": "simple",
		"mapKind": "local",
		"roster": "general",
	}

# ---------------------------------------------------------------------------
# 1. Mapping marqueur → décor pixel
# ---------------------------------------------------------------------------

func _test_marker_mapping() -> void:
	_assert("marker_pixel_active", _imap.is_pixel_art_active())
	for marker_type in MARKER_EXPECTED.keys():
		var expected := str(MARKER_EXPECTED[marker_type])
		if PropsScript.find_entry_by_id(expected).is_empty() and MARKER_FALLBACKS.has(marker_type):
			expected = str(MARKER_FALLBACKS[marker_type])
		var prop_id := str(_imap.call("marker_pixel_prop_id", marker_type))
		_assert("marker_prop_%s" % marker_type, prop_id == expected)
		var entry: Dictionary = _imap.call("marker_pixel_entry", marker_type)
		_assert("marker_entry_%s" % marker_type, not entry.is_empty())
		if not entry.is_empty():
			_assert("marker_entry_id_%s" % marker_type, str(entry.get("id", "")) == expected)
	# Le PNJ passe par la feuille chibi, pas par un décor.
	_assert("marker_npc_chibi_known", CharactersScript.has_sprite("Garde", ""))
	_assert("marker_npc_chibi_default", not CharactersScript.default_entry().is_empty())
	_assert("marker_npc_not_prop", (_imap.call("marker_pixel_entry", "npc") as Dictionary).is_empty())
	# Types inconnus : aucun décor pixel (fallback peint conservé).
	_assert("marker_unknown_prop_empty", (_imap.call("marker_pixel_entry", "inconnu") as Dictionary).is_empty())

# ---------------------------------------------------------------------------
# 2. Rendu des marqueurs, tri Y et crash
# ---------------------------------------------------------------------------

func _test_marker_render(marker_map: Dictionary) -> void:
	var before := int(_imap.get_draw_count())
	_imap.queue_redraw()
	for _i in range(4):
		await process_frame
	_assert("marker_render_draws", int(_imap.get_draw_count()) > before)
	_assert("marker_render_pixel", _imap.is_pixel_art_active())
	_assert("marker_render_map_unchanged", int((_imap.get("map_data") as Dictionary).get("height", 0)) == int(marker_map.get("height", 0)))

# ---------------------------------------------------------------------------
# 3. Variantes de décors (tolérance manifeste absent)
# ---------------------------------------------------------------------------

func _test_prop_variants() -> void:
	# Comportement sans variantes : rect unique, index 0.
	var plain := { "rect": Rect2(0, 0, 16, 16), "variants": [], "cells": Vector2(1, 1) }
	_assert("props_variant_count_plain", PropsScript.variant_count(plain) == 1)
	_assert("props_variant_index_plain", PropsScript.variant_index_for(plain, "p", 1.0, 2.0) == 0)
	_assert("props_variant_rect_plain", PropsScript.variant_rect(plain, 5) == Rect2(0, 0, 16, 16))
	# Comportement avec variantes : index déterministe id+position, borné.
	var varying := {
		"rect": Rect2(0, 0, 16, 16),
		"variants": [Rect2(16, 0, 16, 16), Rect2(32, 0, 16, 16), Rect2(48, 0, 16, 16)],
		"cells": Vector2(1, 1),
	}
	_assert("props_variant_count_3", PropsScript.variant_count(varying) == 3)
	var idx_a := PropsScript.variant_index_for(varying, "prop-arbre", 3.5, 4.25)
	var idx_b := PropsScript.variant_index_for(varying, "prop-arbre", 3.5, 4.25)
	_assert("props_variant_deterministic", idx_a == idx_b)
	_assert("props_variant_index_bounds", idx_a >= 0 and idx_a < 3)
	var chosen := PropsScript.variant_rect(varying, idx_a)
	_assert("props_variant_rect_member", chosen in varying.get("variants", []))
	_assert("props_variant_rect_wrap", PropsScript.variant_rect(varying, 4) == PropsScript.variant_rect(varying, 1))
	# Manifeste réel : si art-props a livré des variantes, elles sont exposées.
	var with_variants := 0
	for entry_variant in PropsScript.entries():
		if (entry_variant as Dictionary).get("variants", []).size() > 1:
			with_variants += 1
	if with_variants > 0:
		_assert("props_manifest_variants_present", true)
	else:
		_skip("props_manifest_variants_present", "champ `variants` pas encore livré — support tolérant validé ci-dessus")

# ---------------------------------------------------------------------------
# 4. Brume de brouillard
# ---------------------------------------------------------------------------

func _make_fog_map() -> Dictionary:
	var map := _make_marker_map()
	map["id"] = "test-visual-brume"
	map["markers"] = []
	map["props"] = []
	map["fogEnabled"] = true
	return map

func _test_fog() -> void:
	var fog_map := _make_fog_map()
	var total := int(fog_map.get("width", 0)) * int(fog_map.get("height", 0))
	var explored: Array = []
	for y in range(int(fog_map.get("height", 0))):
		for x in range(int(fog_map.get("width", 0))):
			if x <= 6:
				explored.append("%d,%d" % [x, y])
	var before := int(_imap.get_draw_count())
	await _configure(_imap, fog_map, explored)
	_assert("fog_enabled", bool(_imap.get("fog_enabled")))
	_assert("fog_pixel_active", _imap.is_pixel_art_active())
	var tones := {}
	for y in range(8):
		for x in range(12):
			var tone: Color = _imap.call("fog_tone_for_cell", x, y)
			tones[tone] = true
	_assert("fog_tones_at_least_2", tones.size() >= 2)
	_assert("fog_tone_deterministic", _imap.call("fog_tone_for_cell", 9, 6) == _imap.call("fog_tone_for_cell", 9, 6))
	var edge_tone: Color = _imap.call("fog_edge_tone")
	_assert("fog_edge_tone_visible", edge_tone.a > 0.2)
	for _i in range(4):
		await process_frame
	_assert("fog_draw_ran", int(_imap.get_draw_count()) > before)
	_assert("fog_explored_subset", explored.size() < total)
	# Fog inactif (tout exploré) : rendu pixel sans brume, pas de crash.
	var full := _explored_all(fog_map)
	before = int(_imap.get_draw_count())
	await _configure(_imap, fog_map, full)
	_assert("fog_off_when_all_explored", not bool(_imap.get("fog_enabled")))
	for _i in range(3):
		await process_frame
	_assert("fog_off_draw_ran", int(_imap.get_draw_count()) > before)
	# Brume + objets sous brouillard : aucun crash (props/marqueurs filtrés).
	var mixed := _make_marker_map()
	mixed["id"] = "test-visual-brume-marqueurs"
	mixed["fogEnabled"] = true
	await _configure(_imap, mixed, explored)
	_assert("fog_with_markers_draw", _imap.is_pixel_art_active())

# ---------------------------------------------------------------------------
# 5. Fallbacks historiques (sans manifeste décors puis sans atlas)
# ---------------------------------------------------------------------------

func _test_fallbacks(marker_map: Dictionary) -> void:
	# (a) manifeste décors indisponible → marqueurs/décors peints historiques.
	PropsScript.set_debug_disabled(true)
	_assert("fallback_props_unavailable", not PropsScript.is_available())
	_assert("fallback_marker_poi_empty", (_imap.call("marker_pixel_entry", "poi") as Dictionary).is_empty())
	_assert("fallback_marker_treasure_empty", (_imap.call("marker_pixel_entry", "treasure") as Dictionary).is_empty())
	var before := int(_imap.get_draw_count())
	var explored := _explored_all(marker_map)
	await _configure(_imap, marker_map, explored)
	for _i in range(3):
		await process_frame
	_assert("fallback_props_draw_ran", int(_imap.get_draw_count()) > before)
	PropsScript.set_debug_disabled(false)
	# (b) atlas absent → rendu historique, marqueurs/décors comme avant.
	TilesetScript.set_debug_disabled(true)
	await _configure(_imap, marker_map, explored)
	_assert("fallback_atlas_unavailable", not TilesetScript.is_available())
	_assert("fallback_atlas_pixel_inactive", not _imap.is_pixel_art_active())
	_assert("fallback_atlas_marker_empty", (_imap.call("marker_pixel_entry", "poi") as Dictionary).is_empty())
	before = int(_imap.get_draw_count())
	_imap.queue_redraw()
	for _i in range(3):
		await process_frame
	_assert("fallback_atlas_draw_ran", int(_imap.get_draw_count()) > before)
	TilesetScript.set_debug_disabled(false)
	await _configure(_imap, marker_map, explored)
	_assert("restore_pixel_active", _imap.is_pixel_art_active())

# ---------------------------------------------------------------------------
# 6. Captures de contrôle (hors headless uniquement)
# ---------------------------------------------------------------------------

func _capture_visuals(marker_map: Dictionary) -> void:
	# Marqueurs pixel (tri Y + ombres).
	await _configure(_imap, marker_map)
	await _render_and_save(CAPTURE_MARQUEURS)
	# Lisière de brume : moitié gauche révélée, trou non exploré, bord droit masqué.
	var fog_map := _make_fog_map()
	var explored: Array = []
	for y in range(int(fog_map.get("height", 0))):
		for x in range(int(fog_map.get("width", 0))):
			if x <= 6 and not (x >= 3 and x <= 4 and y >= 4 and y <= 5):
				explored.append("%d,%d" % [x, y])
	await _configure(_imap, fog_map, explored)
	await _render_and_save(CAPTURE_BRUME)

func _render_and_save(capture_name: String) -> void:
	for _i in range(10):
		await process_frame
	var img: Image = _viewport.get_texture().get_image()
	if img == null:
		_assert("capture_%s" % capture_name, false)
		return
	var docs := ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(docs)
	var path := "%s/%s.png" % [docs, capture_name]
	var err := img.save_png(path)
	print("screenshot=", path, " err=", err)
	_assert("capture_%s" % capture_name, err == OK)
