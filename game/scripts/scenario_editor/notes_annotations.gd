extends RefCounted

## Notes et annotations du canevas — extrait de `scenario_editor.gd`
## (phase 3.6, composition `setup(editor)`).
##
## Responsabilites : saisie d'annotations (outils Note / Cadre), notes du MJ
## (creation, recherche, suppression, dialogue) et cadres du graphe. Aucun
## changement de comportement ; le controleur garde les wrappers.

const GraphControllerScript := preload("res://scripts/scenario_editor/graph_controller.gd")
const TOOL_NOTE := GraphControllerScript.TOOL_NOTE
const TOOL_FRAME := GraphControllerScript.TOOL_FRAME

## Editeur proprietaire (Control) — non type pour eviter le cycle de preload.
var _ed

func setup(editor) -> void:
	_ed = editor

func _handle_annotation_input(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed and _ed._tool == TOOL_NOTE:
			if _ed._delete_note_at(_ed._graph_point_from_global(mb.global_position)):
				_ed.graph_edit.accept_event()
				return true
			return false
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		var point = _ed._graph_point_from_global(mb.global_position)
		if mb.pressed:
			if _ed._tool == TOOL_NOTE:
				var note = _ed._find_note_at(point)
				if not note.is_empty():
					_ed._open_note_dialog(str(note.get("id", "")))
				else:
					_ed._create_note_at(point)
				_ed.graph_edit.accept_event()
				return true
			if _ed._tool == TOOL_FRAME:
				_ed._frame_dragging = true
				_ed._frame_drag_start = point
				_ed._set_tool_preview_graph(Rect2(point, Vector2.ZERO))
				_ed.graph_edit.accept_event()
				return true
			return false
		if _ed._tool == TOOL_FRAME and _ed._frame_dragging:
			_ed._frame_dragging = false
			var start = _ed._frame_drag_start
			var rect := Rect2(start, point - start).abs()
			_ed._clear_tool_preview()
			if rect.size.x > 60.0 and rect.size.y > 40.0:
				_ed._create_frame(rect)
			_ed.graph_edit.accept_event()
			return true
		return false
	if event is InputEventMouseMotion and _ed._frame_dragging:
		var point = _ed._graph_point_from_global((event as InputEventMouseMotion).global_position)
		_ed._set_tool_preview_graph(Rect2(_ed._frame_drag_start, point - _ed._frame_drag_start).abs())
		return true
	return false

func _notes() -> Array:
	var raw: Variant = _ed._scenario.get("editorNotes", [])
	return raw if raw is Array else []

func _create_note_at(point: Vector2) -> void:
	var notes: Array = _ed._notes()
	notes.append({
		"id": "note-%d" % (notes.size() + 1),
		"text": "Note",
		"x": point.x,
		"y": point.y,
	})
	_ed._scenario["editorNotes"] = notes
	_ed._mark_dirty("Note ajoutée")
	_ed._notify_links_changed()
	_ed._open_note_dialog("note-%d" % notes.size())

func _find_note_at(point: Vector2) -> Dictionary:
	var notes: Array = _ed._notes()
	for i in range(notes.size() - 1, -1, -1):
		var note: Dictionary = notes[i]
		var rect := Rect2(Vector2(float(note.get("x", 0.0)), float(note.get("y", 0.0))), Vector2(190, 64))
		if rect.has_point(point):
			return note
	return {}

func _delete_note_at(point: Vector2) -> bool:
	var note = _ed._find_note_at(point)
	if note.is_empty():
		return false
	var notes: Array = _ed._notes()
	var remaining: Array = []
	for entry in notes:
		if str((entry as Dictionary).get("id", "")) != str(note.get("id", "")):
			remaining.append(entry)
	_ed._scenario["editorNotes"] = remaining
	_ed._mark_dirty("Note supprimée")
	_ed._notify_links_changed()
	return true

func _ensure_note_dialog() -> void:
	if _ed._note_dialog != null and is_instance_valid(_ed._note_dialog):
		return
	_ed._note_dialog = ConfirmationDialog.new()
	_ed._note_dialog.title = "Note du plan"
	_ed._note_dialog.ok_button_text = "Valider"
	_ed._note_dialog.cancel_button_text = "Annuler"
	_ed._note_dialog.initial_position = Window.WINDOW_INITIAL_POSITION_CENTER_MAIN_WINDOW_SCREEN
	_ed.add_child(_ed._note_dialog)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	_ed._note_edit = LineEdit.new()
	_ed._note_edit.custom_minimum_size = Vector2(360, 0)
	_ed._note_edit.placeholder_text = "Texte de la note…"
	margin.add_child(_ed._note_edit)
	_ed._note_dialog.add_child(margin)
	_ed._note_dialog.confirmed.connect(_ed._on_note_dialog_confirmed)

func _open_note_dialog(note_id: String) -> void:
	_ed._ensure_note_dialog()
	_ed._note_editing_id = note_id
	var text := ""
	for entry in _ed._notes():
		if str((entry as Dictionary).get("id", "")) == note_id:
			text = str((entry as Dictionary).get("text", ""))
			break
	_ed._note_edit.text = text
	_ed._note_dialog.popup_centered(Vector2i(420, 120))
	_ed._note_edit.grab_focus()

func _on_note_dialog_confirmed() -> void:
	if _ed._note_editing_id.is_empty():
		return
	var notes: Array = _ed._notes()
	for i in range(notes.size()):
		var note: Dictionary = notes[i]
		if str(note.get("id", "")) == _ed._note_editing_id:
			note["text"] = _ed._note_edit.text.strip_edges()
			notes[i] = note
			break
	_ed._scenario["editorNotes"] = notes
	_ed._note_editing_id = ""
	_ed._mark_dirty("Note modifiée")
	_ed._notify_links_changed()

func _create_frame(rect: Rect2) -> void:
	var frames: Array = _ed._scenario.get("editorFrames", [])
	if not (frames is Array):
		frames = []
	frames.append({
		"id": "cadre-%d" % (frames.size() + 1),
		"label": "CADRE %d" % (frames.size() + 1),
		"x": rect.position.x,
		"y": rect.position.y,
		"w": rect.size.x,
		"h": rect.size.y,
	})
	_ed._scenario["editorFrames"] = frames
	_ed._mark_dirty("Cadre créé")
	_ed._notify_links_changed()


# ---------------------------------------------------------------------------
# Palette de commandes (Ctrl+K)
# ---------------------------------------------------------------------------
