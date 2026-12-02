extends PopupPanel
class_name MapEditorEscMenu

## Menu Échap. Structure dans `scenes/map_editor/panels/esc_menu.tscn`.

const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")

signal save_pressed
signal undo_pressed
signal redo_pressed
signal fit_view_pressed
signal clear_selection_pressed
signal settings_pressed
signal tutorial_pressed
signal import_json_pressed
signal export_json_pressed
signal save_policy_selected(policy: String, label: String)
signal layout_selected(layout: String, label: String)

const SAVE_MANUAL := "manual"
const SAVE_ON_CHANGE := "on_change"
const SAVE_INTERVAL := "interval"

const LAYOUT_CONFORT := "confort"
const LAYOUT_ARTISTE := "artiste"
const LAYOUT_MINIMAL := "minimal"

var _policy_buttons: Dictionary = {}
var _layout_buttons: Dictionary = {}

func _ready() -> void:
	# Icônes Lucide (charte Atelier) sur les actions du menu.
	UiStyle2D.apply_icon(%BtnSave, "save")
	UiStyle2D.apply_icon(%BtnUndo, "undo-2")
	UiStyle2D.apply_icon(%BtnRedo, "redo-2")
	UiStyle2D.apply_icon(%BtnFit, "maximize")
	UiStyle2D.apply_icon(%BtnClearSel, "x")
	UiStyle2D.apply_icon(%BtnParametres, "settings-2")
	UiStyle2D.apply_icon(%BtnTutorial, "circle-help")
	UiStyle2D.apply_icon(%BtnImportJson, "download")
	UiStyle2D.apply_icon(%BtnExportJson, "upload")
	%BtnSave.pressed.connect(func():
		save_pressed.emit()
		hide()
	)
	%BtnUndo.pressed.connect(func(): undo_pressed.emit())
	%BtnRedo.pressed.connect(func(): redo_pressed.emit())
	%BtnFit.pressed.connect(func():
		fit_view_pressed.emit()
		hide()
	)
	%BtnClearSel.pressed.connect(func():
		clear_selection_pressed.emit()
		hide()
	)
	%BtnParametres.pressed.connect(func():
		hide()
		settings_pressed.emit()
	)
	%BtnTutorial.pressed.connect(func():
		hide()
		tutorial_pressed.emit()
	)
	%BtnImportJson.pressed.connect(func():
		hide()
		import_json_pressed.emit()
	)
	%BtnExportJson.pressed.connect(func():
		hide()
		export_json_pressed.emit()
	)
	_policy_buttons[SAVE_MANUAL] = %BtnPolicyManual
	_policy_buttons[SAVE_ON_CHANGE] = %BtnPolicyChange
	_policy_buttons[SAVE_INTERVAL] = %BtnPolicyInterval
	for policy in _policy_buttons.keys():
		var key := str(policy)
		var btn: Button = _policy_buttons[key]
		var label := btn.text
		btn.pressed.connect(func():
			_set_policy_ui(key)
			save_policy_selected.emit(key, label)
			hide()
		)
	_layout_buttons[LAYOUT_CONFORT] = %BtnLayoutConfort
	_layout_buttons[LAYOUT_ARTISTE] = %BtnLayoutArtiste
	_layout_buttons[LAYOUT_MINIMAL] = %BtnLayoutMinimal
	for layout in _layout_buttons.keys():
		var lkey := str(layout)
		var lbtn: Button = _layout_buttons[lkey]
		var llabel := lbtn.text
		lbtn.pressed.connect(func():
			_set_layout_ui(lkey)
			layout_selected.emit(lkey, llabel)
			hide()
		)
	%LblHelp.text = ToolsScript.shortcuts_text()

func sync_policy(policy: String) -> void:
	_set_policy_ui(policy)

## Met à jour l'état visuel des boutons de disposition (aucun signal émis).
func sync_layout(layout: String) -> void:
	_set_layout_ui(layout)

func _set_layout_ui(layout: String) -> void:
	for key in _layout_buttons:
		(_layout_buttons[key] as Button).button_pressed = (str(key) == layout)

func open_centered() -> void:
	popup_centered(Vector2i(340, 520))

func _set_policy_ui(policy: String) -> void:
	for key in _policy_buttons:
		(_policy_buttons[key] as Button).button_pressed = (str(key) == policy)
