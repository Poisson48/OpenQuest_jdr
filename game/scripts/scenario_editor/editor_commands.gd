extends RefCounted

## Commandes et raccourcis de l'editeur de scenario — extrait de
## `scenario_editor.gd` (phase 3.6, composition `setup(editor)`).
##
## Responsabilites : sauvegarde, raccourcis clavier globaux (`_unhandled_input`),
## navigation retour/abandon, marquage sale, barre de statut et creation de
## branche par double-clic (outil Lien). Aucun changement de comportement ; le
## controleur garde des wrappers d'une ligne (contrat de test fige).

const QuestNavigation := preload("res://scripts/quest_navigation.gd")
const GraphControllerScript := preload("res://scripts/scenario_editor/graph_controller.gd")
const UiShortcuts := preload("res://scripts/shared/ui_shortcuts.gd")
const TOOL_SELECT := GraphControllerScript.TOOL_SELECT
const TOOL_LINK := GraphControllerScript.TOOL_LINK
const TOOL_NOTE := GraphControllerScript.TOOL_NOTE
const TOOL_FRAME := GraphControllerScript.TOOL_FRAME

## Editeur proprietaire (Control) — non type pour eviter le cycle de preload.
var _ed

func setup(editor) -> void:
	_ed = editor

func _on_save_pressed() -> void:
	_ed._commit_scene_editor()
	_ed._sync_graph_layout_from_nodes()
	_ed._on_meta_changed()
	var normalized = QuestNavigation.normalize_scenario(_ed._scenario.duplicate(true))
	var error = _ed._validate_scenario(normalized)
	if not error.is_empty():
		_ed._set_status("Erreur : %s" % error)
		return
	GameData.save_scenario(normalized)
	_ed._scenario = normalized.duplicate(true)
	_ed._dirty = false
	_ed._refresh_all()
	_ed._journal_add("Scénario enregistré — %d scènes, %d branches" % [
		_ed._scenario.get("scenes", []).size(),
		QuestNavigation.analyze_graph(_ed._scenario).get("branchCount", 0),
	])
	_ed._set_status("Scénario enregistré ✓")

func _unhandled_input(event: InputEvent) -> void:
	var vp = _ed.get_viewport()
	# Palette de commandes ouverte : Échap la ferme avant tout le reste.
	if _ed._palette != null and is_instance_valid(_ed._palette) and bool(_ed._palette.call("is_open")):
		if UiShortcuts.is_cancel(event):
			_ed._palette.call("close")
			if vp != null:
				vp.set_input_as_handled()
			return
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and not _ed._is_text_input_focused():
			if key.ctrl_pressed and key.keycode == KEY_K:
				_ed._open_palette()
				if vp != null:
					vp.set_input_as_handled()
				return
			match key.keycode:
				KEY_F:
					_ed._on_fit_view_pressed()
					if vp != null:
						vp.set_input_as_handled()
					return
				KEY_L:
					_ed._set_tool(TOOL_LINK)
					return
				KEY_N:
					_ed._set_tool(TOOL_NOTE)
					return
				KEY_C:
					_ed._set_tool(TOOL_FRAME)
					return
				KEY_V:
					_ed._set_tool(TOOL_SELECT)
					return
	if UiShortcuts.is_cancel(event):
		if vp != null:
			vp.set_input_as_handled()
		_ed._on_back_pressed()
	elif UiShortcuts.is_submit(event) or UiShortcuts.is_save(event):
		if vp != null:
			vp.set_input_as_handled()
		_ed._on_save_pressed()

func _on_back_pressed() -> void:
	if _ed._dirty:
		_ed._pending_action = func(): _ed._go_back()
		_ed.get_node("%ConfirmDiscard").popup_centered()
		return
	_ed._go_back()

func _on_confirm_discard() -> void:
	if _ed._pending_action.is_valid():
		_ed._pending_action.call()
		_ed._pending_action = Callable()

func _go_back() -> void:
	var mode = "investigation" if str(_ed._scenario.get("roster", "")) == "investigation" \
		or str(_ed._scenario.get("questFormat", "")) == "investigation" \
		or _ed._locked_roster == "investigation" else "adventure"
	GameData.go_to_scenario_list(mode)

func _mark_dirty(status: String = "") -> void:
	_ed._dirty = true
	_ed._history_add("Modification" if status.is_empty() else status)
	_ed._refresh_graph_health()
	if not status.is_empty():
		_ed._set_status(status)

func _set_status(text: String) -> void:
	if _ed._dirty and not text.begins_with("Scénario enregistré") and not text.begins_with("Erreur"):
		_ed.status_lbl.text = text + " · non sauvé"
	else:
		_ed.status_lbl.text = text


# ============================================================================
# Console de nœuds — shell complet (modes, outils, palette, minimap, dock)
# ============================================================================

func _handle_link_click(scene_id: String) -> void:
	if scene_id.is_empty():
		return
	var now := Time.get_ticks_msec()
	if scene_id == _ed._link_last_sid and now - _ed._link_click_ms < 350:
		return
	_ed._link_last_sid = scene_id
	_ed._link_click_ms = now
	if _ed._link_source_id.is_empty():
		_ed._link_source_id = scene_id
		_ed._open_scene_editor(scene_id, false)
		_ed._set_status("Lien : départ « %s » — cliquez la scène cible" % _ed._scene_title(scene_id))
		return
	if scene_id == _ed._link_source_id:
		_ed._link_source_id = ""
		_ed._set_status("Lien annulé (même scène)")
		return
	if _ed._has_transition(_ed._link_source_id, scene_id):
		_ed._set_status("Cette branche existe déjà")
		return
	var from_id = _ed._link_source_id
	_ed._add_or_update_transition(from_id, scene_id, "Nouvelle branche", false, false)
	_ed._connect_graph_edge(from_id, scene_id, {
		"to": scene_id,
		"label": "Nouvelle branche",
		"default": false,
		"gmOnly": false,
	})
	_ed._link_source_id = ""
	_ed._mark_dirty("Branche créée (mode Lien)")
	_ed._refresh_graph_node_chrome(from_id)
	_ed._refresh_transitions_ui()
	_ed._refresh_scene_panel()
	_ed._set_status("Branche « %s » → « %s » créée" % [_ed._scene_title(from_id), _ed._scene_title(scene_id)])
