extends SceneTree

## Dispositions persistÃ©es de l'Ã©diteur (P2.16 du bilan 3D/UI-UX) :
## presets de layout Â« Confort / Artiste / Minimal Â» appliquÃ©s depuis le menu
## Ã‰chap, persistÃ©s dans AppSettings (`interface/editor_layout`).

const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var md = get_root().get_node("MapData")
	var app_settings = get_root().get_node("AppSettings")
	app_settings.set_value("interface", "editor_layout", "confort", false)
	var base: Dictionary = md.create_complex_map("Test layout", "general", "local", 12, 10)
	var editor: Control = load("res://scenes/map_editor/map_editor.tscn").instantiate()
	get_root().add_child(editor)
	editor.size = Vector2(1280, 800)
	await process_frame
	editor.load_map(base)
	await process_frame

	# --- DÃ©faut : Confort (tout visible) ---------------------------------
	_assert("default_confort", str(app_settings.get_interface("editor_layout")) == "confort")
	_assert("confort_ui", not editor._ui_hidden and editor._palette_lib)
	_assert("confort_dock", editor._immersive_dock.visible)
	_assert("confort_esc_sync", editor._esc_menu._layout_buttons["confort"].button_pressed)

	# --- Artiste : UI visible, bibliothÃ¨que masquÃ©e ----------------------
	editor._on_layout_selected("artiste", "Artiste")
	_assert("artiste_ui", not editor._ui_hidden and not editor._palette_lib)
	_assert("artiste_library_hidden",
		editor._library_dock == null or not (editor._library_dock as CanvasItem).visible)
	_assert("artiste_persisted",
		str(app_settings.get_interface("editor_layout")) == "artiste")

	# --- Minimal : canevas nu (via le SIGNAL du menu Ã‰chap) --------------
	editor._esc_menu.layout_selected.emit("minimal", "Minimal")
	_assert("minimal_ui", editor._ui_hidden)
	_assert("minimal_dock_hidden", not editor._immersive_dock.visible)
	_assert("minimal_persisted", str(app_settings.get_interface("editor_layout")) == "minimal")

	# --- Retour Confort + relecture du rÃ©glage sauvegardÃ© ----------------
	editor._esc_menu.layout_selected.emit("confort", "Confort")
	_assert("back_to_confort", not editor._ui_hidden and editor._palette_lib)
	editor._apply_layout_preset(str(app_settings.get_interface("editor_layout")))
	_assert("reload_matches_settings", not editor._ui_hidden and editor._palette_lib)

	# Ne pas polluer le profil des autres tests.
	app_settings.set_value("interface", "editor_layout", "confort", false)
	editor.queue_free()
	print("editor_layout_preset_test:FAIL" if _failed else "editor_layout_preset_test:PASS")
	quit(1 if _failed else 0)

func _assert(name: String, cond: bool) -> void:
	if not cond:
		_failed = true
		print("editor_layout_preset_test:FAIL at ", name)
