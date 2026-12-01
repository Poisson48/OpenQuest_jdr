extends SceneTree

## Presets « Illustré » dans l'UI (sélecteur, prompt, brief) et calibration
## d'échelle deux clics (cellPixels). Headless (ligne PASS, exit 0).

const PresetsScript := preload("res://scripts/maps/simple/illustrated_presets.gd")

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var md: Node = get_root().get_node("MapData")
	var demo: Dictionary = md.get_by_id("demo-valbois-illustre")
	_assert("demo_present", not demo.is_empty())
	if demo.is_empty():
		_finish()
		return

	var editor: Control = load("res://scenes/map_viewer/simple_editor.tscn").instantiate()
	get_root().add_child(editor)
	editor.size = Vector2(1280, 800)
	await process_frame
	editor.load_map(demo.duplicate(true))
	await process_frame

	# ---- M1 : sélecteur de presets dans le panneau Réglages ----
	var settings = editor._settings
	_assert("settings_present", settings != null)
	var select = settings._preset_select
	_assert("preset_items", select != null and select.item_count == PresetsScript.count() + 1)
	_assert("preset_default_libre", settings.selected_preset_id() == "")
	settings._preset_select.select(1)
	_assert("preset_selected_village", settings.selected_preset_id() == "village")
	var prompt: String = settings.build_prompt()
	_assert("preset_prompt_negative", prompt.contains("Negative prompt:"))
	_assert("preset_prompt_content", prompt.to_lower().contains("village"))
	settings._preset_select.select(4)
	_assert("preset_selected_cite", settings.selected_preset_id() == "cite")
	_assert("preset_prompt_cite", settings.build_prompt().to_lower().contains("city"))
	settings._preset_select.select(0)
	_assert("preset_libre_prompt", settings.build_prompt().contains("Carte de jeu de rôle"))

	# ---- M2 : calibration d'échelle ----
	_assert("demo_pixels_70", md.get_simple_cell_pixels(demo) == 70)
	# Mode calibration armé (fond illustré présent).
	editor.start_calibration()
	_assert("calib_armed", editor._calibrating)
	# Deux clics identiques → annulation propre.
	editor._calibration_click(Vector2i(5, 5))
	editor._calibration_click(Vector2i(5, 5))
	_assert("calib_same_point_cancelled", not editor._calibrating)
	# Deux clics distincts → dialogue de distance (mode resté armé).
	editor.start_calibration()
	editor._calibration_click(Vector2i(0, 8))
	editor._calibration_click(Vector2i(20, 8))
	_assert("calib_two_points_kept", editor._calibrating)
	editor._cancel_calibration()
	_assert("calib_cancel", not editor._calibrating)

	# Application directe : 29x16 @ 70 px → 20x11 @ 105 px (une étape d'undo).
	editor.commit_calibration(105, 20, 11)
	var after: Dictionary = editor.doc.map_data
	_assert("calib_width", int(after.get("width", 0)) == 20)
	_assert("calib_height", int(after.get("height", 0)) == 11)
	_assert("calib_pixels", int(after.get("cellPixels", 0)) == 105)
	var grid: Dictionary = after.get("grid", {}) if after.get("grid") is Dictionary else {}
	_assert("calib_grid_size", int(grid.get("size", 0)) == 105)
	_assert("calib_tiles_resized", (after.get("tiles", []) as Array).size() == 20 * 11)
	editor.doc.undo()
	var undone: Dictionary = editor.doc.map_data
	_assert("calib_undo_width", int(undone.get("width", 0)) == 29)
	_assert("calib_undo_pixels", int(undone.get("cellPixels", 0)) == 70)

	# Refus hors fond illustré.
	var blank: Dictionary = md.create_blank_map("calib", "general", "local")
	editor.load_map(blank)
	await process_frame
	editor.start_calibration()
	_assert("calib_refused_tiles_map", not editor._calibrating)

	editor.queue_free()
	await process_frame
	_finish()

func _assert(name: String, ok: bool) -> void:
	if ok:
		return
	_failed = true
	print("FAIL %s" % name)

func _finish() -> void:
	print("simple_presets_ui_test:%s" % ("FAIL" if _failed else "PASS"))
	quit(1 if _failed else 0)
