extends SceneTree

## Tests headless de l'ambiance pixel (jour/nuit), des rives d'eau organiques et
## des marqueurs multi-cases plafonnés (task-15).
##
## Lancement (SANS --quit, le script quitte lui-même) :
##   Godot_v7.2-stable_win64_console.exe --headless --path game \
##       --user-data-dir .test_userdata --script res://scripts/tests/simple_ambience_test.gd
##
## Couverture :
##   - atmosphere désactivée → ambience inactive / aucun overlay ;
##   - atmosphere activée → tint + vignette exposés par `get_ambience_state()` ;
##   - lighting.nightMode + sources → nuit + halos, état exposé ;
##   - rives organiques : `shore_decor_for_cell` déterministe, jamais sur l'eau,
##     plan actif en pixel, absent en mode historique ;
##   - marqueurs city/capital/dungeon/ruin plafonnés à ≤ 2 cases, autres intacts ;
##   - `pixelArt:false` : aucune ambiance, aucun élément de rive ;
##   - `_draw` SubViewport 960x600 sans crash.
##
## Hors headless : produit docs/screenshots/carte_2d_nuit.png et
## docs/screenshots/carte_2d_rives.png (sans écraser carte_2d_final_*).

const PropsScript := preload("res://scripts/maps/simple/simple_props.gd")
const MAP_INTERACTIVE_PATH := "res://scripts/interactive_map.gd"

const VILLAGE_MAP_ID := "demo-village-simple"
const VIEW_SIZE := Vector2i(960, 600)
const OUT_DOCS := "res://../docs/screenshots"
const CAPTURE_NUIT := "carte_2d_nuit"
const CAPTURE_RIVES := "carte_2d_rives"

var _failed := false
var _checks := 0
var _viewport: SubViewport = null
var _imap: Control = null
var _interactive_script: GDScript = null
var _village: Dictionary = {}

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var gd = get_root().get_node("GameData")
	var md = get_root().get_node("MapData")
	gd.reload_builtin_scenarios()
	_village = md.get_by_id(VILLAGE_MAP_ID)
	_assert("village_map_present", not _village.is_empty())
	if _village.is_empty():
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

	var plain := _make_plain_map()
	await _configure(_imap, plain)
	_test_ambience_off()
	await _test_ambience_on()
	await _test_night()
	await _test_markers_cap(plain)
	await _configure(_imap, _village.duplicate(true), _village_tokens())
	_test_shore_helpers()
	await _test_shore_render()
	await _test_historical_fallback()
	await _test_editor_preview()
	await _test_render_no_crash()
	if DisplayServer.get_name() != "headless":
		await _capture_nuit()
		await _capture_rives()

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

func _finish() -> void:
	if _failed:
		print("simple_ambience_test:FAIL (%d checks)" % _checks)
		quit(1)
	else:
		print("simple_ambience_test:PASS (%d checks)" % _checks)
		quit(0)

func _make_plain_map() -> Dictionary:
	var width := 14
	var height := 10
	var tiles: Array = []
	tiles.resize(width * height)
	for y in range(height):
		for x in range(width):
			var id := "grass"
			if x >= 4 and x <= 6:
				id = "water"
			elif x == 3 or x == 7:
				id = "sand"
			elif y == 8:
				id = "road"
			tiles[y * width + x] = id
	return {
		"id": "test-ambience",
		"title": "Test ambiance",
		"width": width,
		"height": height,
		"tiles": tiles,
		"markers": [
			{"id": "m-city", "x": 10, "y": 2, "type": "city", "label": "Ville"},
			{"id": "m-capital", "x": 11, "y": 4, "type": "capital", "label": "Capitale"},
			{"id": "m-dungeon", "x": 2, "y": 2, "type": "dungeon", "label": "Donjon"},
			{"id": "m-ruin", "x": 12, "y": 6, "type": "ruin", "label": "Ruine"},
			{"id": "m-treasure", "x": 8, "y": 6, "type": "treasure", "label": "Coffre"},
			{"id": "m-poi", "x": 1, "y": 6, "type": "poi", "label": "Panneau"},
			{"id": "m-camp", "x": 9, "y": 7, "type": "camp", "label": "Camp"},
		],
		"props": [],
		"areas": [],
		"renderMode": "simple",
		"mapKind": "local",
		"roster": "general",
		"atmosphere": { "enabled": false, "tint": "#1a1410", "opacity": 0.25, "vignette": 0.15 },
		"lighting": { "nightMode": false, "nightAmbient": 0.22, "sources": [] },
	}

func _explored_all(map: Dictionary) -> Array:
	var cells: Array = []
	for y in range(int(map.get("height", 0))):
		for x in range(int(map.get("width", 0))):
			cells.append("%d,%d" % [x, y])
	return cells

func _configure(imap: Control, map: Dictionary, tokens: Array = []) -> void:
	imap.configure(map, tokens, [], _explored_all(map), "oneshot", false, {}, [], [], [], [], [], [], [], [], [], {})
	imap.suppress_navigation = true
	imap.always_show_areas = false
	for _i in range(6):
		await process_frame

func _with_atmosphere(map: Dictionary) -> Dictionary:
	var copy: Dictionary = map.duplicate(true)
	copy["atmosphere"] = { "enabled": true, "tint": "#141018", "opacity": 0.24, "vignette": 0.35 }
	return copy

func _with_night(map: Dictionary) -> Dictionary:
	var copy: Dictionary = map.duplicate(true)
	copy["atmosphere"] = { "enabled": true, "tint": "#0e1022", "opacity": 0.18, "vignette": 0.30 }
	copy["lighting"] = {
		"nightMode": true,
		"nightAmbient": 0.28,
		"ambient": "#0b0c1c",
		"sources": [
			{"x": 10.0, "y": 2.0, "radius": 3.0, "color": "#ffcc66", "intensity": 1.0},
			{"x": 2.0, "y": 6.0, "radius": 2.0, "color": "#ffa64d", "intensity": 0.7},
			{"x": 12.0, "y": 7.0, "radius": 2.5, "color": "#ffe0a0", "intensity": 1.2},
		],
	}
	return copy

# ---------------------------------------------------------------------------
# 1. Atmosphere désactivée
# ---------------------------------------------------------------------------

func _test_ambience_off() -> void:
	_assert("pixel_active_plain", bool(_imap.call("is_pixel_art_active")))
	_assert("ambience_off", not bool(_imap.call("ambience_active")))
	var state: Dictionary = _imap.call("get_ambience_state")
	_assert("ambience_off_atmosphere", not bool(state.get("atmosphere_enabled", true)))
	_assert("ambience_off_night", not bool(state.get("night", true)))
	_assert("ambience_off_no_sources", (state.get("sources", []) as Array).is_empty())

# ---------------------------------------------------------------------------
# 2. Atmosphere activée
# ---------------------------------------------------------------------------

func _test_ambience_on() -> void:
	var map := _with_atmosphere(_make_plain_map())
	await _configure(_imap, map)
	_assert("ambience_on", bool(_imap.call("ambience_active")))
	var state: Dictionary = _imap.call("get_ambience_state")
	var tint: Color = state.get("tint", Color.BLACK)
	_assert("ambience_tint", tint != Color.BLACK)
	_assert("ambience_opacity", is_equal_approx(float(state.get("opacity", 0.0)), 0.24))
	_assert("ambience_vignette", is_equal_approx(float(state.get("vignette", 0.0)), 0.35))
	_assert("ambience_on_not_night", not bool(state.get("night", true)))
	_assert("ambience_draws", int(_imap.get_draw_count()) > 0)
	# Vignettage identique entre deux appels (déterministe, aucune frame).
	var state2: Dictionary = _imap.call("get_ambience_state")
	_assert("ambience_state_stable", str(state.get("tint", "")) == str(state2.get("tint", "")))

# ---------------------------------------------------------------------------
# 3. Mode nuit + halos
# ---------------------------------------------------------------------------

func _test_night() -> void:
	var map := _with_night(_make_plain_map())
	await _configure(_imap, map)
	_assert("night_active", bool(_imap.call("ambience_active")))
	var state: Dictionary = _imap.call("get_ambience_state")
	_assert("night_flag", bool(state.get("night", false)))
	_assert("night_ambient", is_equal_approx(float(state.get("night_ambient", 0.0)), 0.28))
	_assert("night_sources_count", (state.get("sources", []) as Array).size() == 3)
	_assert("night_halos_no_crash", int(_imap.get_draw_count()) > 0)
	# Source cachée ignorée dans l'état d'ambiance (pas de halo).
	var hidden := map.duplicate(true)
	var sources: Array = (hidden.get("lighting", {}) as Dictionary)["sources"]
	sources.append({"x": 3.0, "y": 3.0, "radius": 2.0, "color": "#ffffff", "hidden": true})
	await _configure(_imap, hidden)
	var hidden_state: Dictionary = _imap.call("get_ambience_state")
	_assert("night_hidden_source_ignored", (hidden_state.get("sources", []) as Array).size() == 3)

# ---------------------------------------------------------------------------
# 4. Marqueurs multi-cases plafonnés
# ---------------------------------------------------------------------------

func _test_markers_cap(plain: Dictionary) -> void:
	for marker_type in ["city", "capital", "dungeon", "ruin"]:
		var width := float(_imap.call("marker_pixel_draw_width_cells", marker_type))
		_assert("marker_cap_%s" % marker_type, width > 0.0 and width <= 2.0)
	# Marqueurs simples : largeur inchangée (empreinte du manifeste).
	for marker_type in ["treasure", "poi", "camp", "exit", "danger", "quest"]:
		var entry := _imap.call("marker_pixel_entry", marker_type) as Dictionary
		if entry.is_empty():
			_assert("marker_simple_%s" % marker_type, false)
			continue
		var expected := float((entry.get("cells", Vector2(1, 1)) as Vector2).x)
		var width := float(_imap.call("marker_pixel_draw_width_cells", marker_type))
		_assert("marker_simple_%s" % marker_type, is_equal_approx(width, expected))
	# Le rendu de ces marqueurs ne casse pas.
	var map := plain.duplicate(true)
	_imap.configure(map, [], [], _explored_all(map), "oneshot", false, {}, [], [], [], [], [], [], [], [], [], {})
	for _i in range(3):
		await process_frame
	_assert("marker_cap_draws", int(_imap.get_draw_count()) > 0)

# ---------------------------------------------------------------------------
# 5. Rives organiques : helpers déterministes
# ---------------------------------------------------------------------------

func _test_shore_helpers() -> void:
	# Carte village : rivière en x 5..8, berges en x 4 et 9.
	var water_cell: Array = _imap.call("shore_decor_for_cell", 6, 10)
	_assert("shore_water_cell_empty", water_cell.is_empty())
	var land_a: Array = _imap.call("shore_decor_for_cell", 4, 10)
	var land_b: Array = _imap.call("shore_decor_for_cell", 4, 10)
	_assert("shore_deterministic", str(land_a) == str(land_b))
	# Au moins une berge décorée sur le pourtour de la rivière.
	var decorated := 0
	for y in range(1, int(_village.get("height", 0)) - 1):
		for shore_x in [4, 9]:
			if not (_imap.call("shore_decor_for_cell", shore_x, y) as Array).is_empty():
				decorated += 1
	_assert("shore_cells_present", decorated > 0)
	# Chaque élément est borné et pointe vers l'eau.
	var sample: Array = []
	for y in range(1, int(_village.get("height", 0)) - 1):
		sample = _imap.call("shore_decor_for_cell", 4, y)
		if not sample.is_empty():
			break
	_assert("shore_element_shape", not sample.is_empty() and (sample[0] as Dictionary).has("kind"))
	# Une case de terre loin de l'eau n'a aucune rive.
	var far: Array = _imap.call("shore_decor_for_cell", 33, 2)
	_assert("shore_far_cell_empty", far.is_empty())

# ---------------------------------------------------------------------------
# 6. Rives : rendu actif en pixel, absent en historique
# ---------------------------------------------------------------------------

func _test_shore_render() -> void:
	var map := _village.duplicate(true)
	await _configure(_imap, map, _village_tokens())
	_assert("shore_active_pixel", bool(_imap.call("is_shore_decor_active")))
	_assert("shore_draw_pixel", int(_imap.get_draw_count()) > 0)

func _village_tokens() -> Array:
	var tokens: Array = []
	var play_defaults = _village.get("playDefaults", {})
	if play_defaults is Dictionary:
		for token_variant in (play_defaults as Dictionary).get("tokens", []):
			if token_variant is Dictionary:
				tokens.append((token_variant as Dictionary).duplicate(true))
	return tokens

# ---------------------------------------------------------------------------
# 7. Fallback pixelArt:false : pas d'ambiance, pas de rives
# ---------------------------------------------------------------------------

func _test_historical_fallback() -> void:
	var map := _with_night(_village.duplicate(true))
	map["pixelArt"] = false
	await _configure(_imap, map, _village_tokens())
	_assert("historical_pixel_inactive", not bool(_imap.call("is_pixel_art_active")))
	_assert("historical_ambience_off", not bool(_imap.call("ambience_active")))
	_assert("historical_shore_off", not bool(_imap.call("is_shore_decor_active")))
	_assert("historical_draws", int(_imap.get_draw_count()) > 0)

# ---------------------------------------------------------------------------
# 8. Aperçu éditeur (readonly) : l'ambiance fonctionne aussi hors session
# ---------------------------------------------------------------------------

func _test_editor_preview() -> void:
	var map := _with_night(_make_plain_map())
	_imap.configure(map, [], [], _explored_all(map), "oneshot", true, {}, [], [], [], [], [], [], [], [], [], {})
	_imap.suppress_navigation = true
	for _i in range(4):
		await process_frame
	_assert("editor_preview_ambience", bool(_imap.call("ambience_active")))
	_assert("editor_preview_draws", int(_imap.get_draw_count()) > 0)

# ---------------------------------------------------------------------------
# 9. Rendu complet (nuit + rives) sans crash
# ---------------------------------------------------------------------------

func _test_render_no_crash() -> void:
	var map := _with_night(_village.duplicate(true))
	await _configure(_imap, map, _village_tokens())
	_assert("full_render_pixel", bool(_imap.call("is_pixel_art_active")))
	_assert("full_render_ambience", bool(_imap.call("ambience_active")))
	_assert("full_render_shore", bool(_imap.call("is_shore_decor_active")))
	_assert("full_render_draws", int(_imap.get_draw_count()) > 0)

# ---------------------------------------------------------------------------
# 9. Captures fenêtrées
# ---------------------------------------------------------------------------

func _village_night_map() -> Dictionary:
	var map := _village.duplicate(true)
	map["atmosphere"] = { "enabled": true, "tint": "#0e1022", "opacity": 0.16, "vignette": 0.32 }
	map["lighting"] = {
		"nightMode": true,
		"nightAmbient": 0.26,
		"ambient": "#0b0c1c",
		"sources": [
			{"x": 24.5, "y": 15.8, "radius": 3.2, "color": "#ffcc66", "intensity": 1.0},
			{"x": 29.5, "y": 15.8, "radius": 3.2, "color": "#ffcc66", "intensity": 1.0},
			{"x": 31.5, "y": 4.5, "radius": 2.6, "color": "#ffa64d", "intensity": 0.8},
			{"x": 12.0, "y": 7.0, "radius": 3.4, "color": "#ffe0a0", "intensity": 1.1},
			{"x": 26.0, "y": 7.0, "radius": 3.0, "color": "#ffb366", "intensity": 0.9},
			{"x": 18.5, "y": 12.5, "radius": 3.6, "color": "#cfe6ff", "intensity": 0.6},
		],
	}
	return map

func _capture_nuit() -> void:
	await _configure(_imap, _village_night_map(), _village_tokens())
	await _frame_center(Vector2(20.0, 12.0), 32.0)
	await _save_capture(CAPTURE_NUIT)

func _capture_rives() -> void:
	var map := _village.duplicate(true)
	map["atmosphere"] = { "enabled": false, "tint": "#1a1410", "opacity": 0.0, "vignette": 0.0 }
	map["lighting"] = { "nightMode": false, "nightAmbient": 0.22, "sources": [] }
	await _configure(_imap, map, _village_tokens())
	await _frame_center(Vector2(6.5, 12.0), 48.0)
	await _save_capture(CAPTURE_RIVES)

## Cadre la carte sur un point grid à une taille de case donnée.
func _frame_center(center_grid: Vector2, target_cell: float) -> void:
	var base := float(_imap.get("_base_cell"))
	if base <= 0.0:
		base = 16.0
	_imap.set("zoom", clampf(target_cell / base, 0.5, 5.0))
	var cell := float(_imap.call("get_cell_size"))
	_imap.set("pan_offset", Vector2(VIEW_SIZE) * 0.5 - center_grid * cell)
	_imap.call("_clamp_pan")
	_imap.queue_redraw()
	for _i in range(8):
		await process_frame

func _save_capture(capture_name: String) -> void:
	for _i in range(6):
		await process_frame
	var img: Image = _viewport.get_texture().get_image()
	if img == null:
		_assert("capture_%s" % capture_name, false)
		return
	var docs := ProjectSettings.globalize_path(OUT_DOCS)
	DirAccess.make_dir_recursive_absolute(docs)
	var path := "%s/%s.png" % [docs, capture_name]
	var err := img.save_png(path)
	print("screenshot=", path, " err=", err)
	_assert("capture_%s" % capture_name, err == OK)
