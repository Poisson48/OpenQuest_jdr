extends VBoxContainer
class_name MapEditorHistoryPanel

## Onglet Historique. Structure dans `scenes/map_editor/panels/history.tscn`.
##
## Refonte visuelle (charte docs/UI_2D_CHARTE.md §5) : en-tête avec boutons
## Annuler / Rétablir en IconButton, liste timeline (l'entrée courante est
## surlignée d'un liseré or), raccourcis en pastilles KbdLabel, empty state.
## `history_list` et les signaux `undo_pressed` / `redo_pressed` sont conservés :
## l'éditeur continue de remplir la liste lui-même.

const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")

signal undo_pressed
signal redo_pressed

var history_list: VBoxContainer
var _decorate_queued: bool = false

func _ready() -> void:
	history_list = %HistoryList
	_style_header()
	%BtnUndo.pressed.connect(func(): undo_pressed.emit())
	%BtnRedo.pressed.connect(func(): redo_pressed.emit())
	_fill_shortcuts(%ShortcutsHost)
	history_list.child_entered_tree.connect(func(_node): _schedule_decorate())
	_schedule_decorate()

## Icônes + variations des boutons (aucun emoji dans le chrome).
func _style_header() -> void:
	var header := %BtnUndo.get_parent().get_parent()
	if header is HBoxContainer:
		var icon := UiStyle2D.icon_rect("history", 20, UiStyle2D.GOLD_DIM)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		header.add_child(icon)
		header.move_child(icon, 0)
	for entry in [[%BtnUndo, "undo-2", "Annuler la dernière action (Ctrl+Z)"],
			[%BtnRedo, "redo-2", "Rétablir l'action annulée (Ctrl+Y)"]]:
		var btn := entry[0] as Button
		btn.text = ""
		btn.theme_type_variation = &"IconButton"
		btn.custom_minimum_size = Vector2(34, 34)
		btn.tooltip_text = str(entry[2])
		UiStyle2D.apply_icon(btn, str(entry[1]))

func _schedule_decorate() -> void:
	if _decorate_queued:
		return
	_decorate_queued = true
	call_deferred("_decorate_history")

## Style les libellés ajoutés par l'éditeur dans `history_list` : timeline
## compacte, entrée courante (la plus récente) surlignée d'un liseré or.
func _decorate_history() -> void:
	_decorate_queued = false
	if history_list == null:
		return
	var labels: Array = []
	for child in history_list.get_children():
		if child.is_queued_for_deletion():
			continue
		if child is Label:
			labels.append(child)
	if labels.is_empty() or _is_only_empty_note(labels):
		# L'éditeur ajoute un simple label « Aucune action… » : on le remplace
		# par un vrai empty state (icône + titre + aide), charte §5.
		if _is_only_empty_note(labels):
			(labels[0] as Label).queue_free()
		var has_empty_state := false
		for child in history_list.get_children():
			if child.is_queued_for_deletion():
				continue
			if child is VBoxContainer:
				has_empty_state = true
		if not has_empty_state:
			history_list.add_child(UiStyle2D.empty_state("history", "Aucun historique",
				"Les actions de la carte apparaîtront ici, la plus récente en tête."))
		return
	var current_marked := false
	for label_variant in labels:
		var lbl := label_variant as Label
		var is_current := not current_marked
		if is_current:
			current_marked = true
		_style_entry(lbl, is_current, false)

## Vrai si la liste ne contient qu'un label « Aucune action enregistrée. ».
func _is_only_empty_note(labels: Array) -> bool:
	if labels.size() != 1:
		return false
	return (labels[0] as Label).text.begins_with("Aucune")

func _style_entry(lbl: Label, is_current: bool, is_empty_note: bool) -> void:
	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(6)
	style.content_margin_left = 10.0
	style.content_margin_right = 8.0
	style.content_margin_top = 5.0
	style.content_margin_bottom = 5.0
	if is_current:
		style.bg_color = UiStyle2D.SURFACE_RAISED
		style.border_width_left = 3
		style.border_color = UiStyle2D.GOLD
		lbl.add_theme_color_override("font_color", UiStyle2D.TEXT)
	elif is_empty_note:
		style.bg_color = Color(0, 0, 0, 0)
		lbl.add_theme_color_override("font_color", UiStyle2D.TEXT_FAINT)
	else:
		style.bg_color = Color(0, 0, 0, 0)
		lbl.add_theme_color_override("font_color", UiStyle2D.TEXT_MUTED)
	lbl.add_theme_stylebox_override("normal", style)
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL

func _fill_shortcuts(host: VBoxContainer) -> void:
	for entry_variant in ToolsScript.SHORTCUTS:
		var entry: Dictionary = entry_variant
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 8)
		host.add_child(line)
		var keys := UiStyle2D.kbd(str(entry["keys"]))
		keys.custom_minimum_size = Vector2(96, 0)
		keys.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(keys)
		var action := Label.new()
		action.text = str(entry["action"])
		action.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action.theme_type_variation = &"CaptionLabel"
		line.add_child(action)
