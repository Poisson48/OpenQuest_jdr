extends Control

const MapModeScript := preload("res://scripts/maps/map_mode.gd")

@onready var title_lbl: Label = %MapTitle

var _map_data: Dictionary = {}
var _edit_mode: bool = false
var _title_input: LineEdit
var _hint_lbl: Label
var _btn_mode_simple: Button
var _btn_mode_illustrated: Button
var _btn_mode_complex: Button
var _mode_hint_lbl: Label
var _simple_editor: Control
var _complex_editor: Control
var _quit_dialog: ConfirmationDialog
## Une bascule en aperçu recopie l'édition non sauvegardée dans `_map_data` ;
## on garde le drapeau pour continuer à protéger le retour au Hub.
var _unsaved_before_preview: bool = false

# --- Import / export JSON de la carte --------------------------------------
var _io_status_lbl: Label
var _json_import_dialog: FileDialog
var _json_export_dialog: FileDialog
var _import_confirm_dialog: ConfirmationDialog
var _pending_import_path: String = ""
var _last_io_error: String = ""

# --- Chrome « Atelier » (charte docs/UI_2D_CHARTE.md §5) --------------------
var _lbl_dirty: Label
var _breadcrumb_lbl: Label
var _empty_state: CenterContainer
var _dirty_tween: Tween

func _ready() -> void:
	%BtnBack.pressed.connect(_request_back_to_hub)
	_edit_mode = MapData.editor_mode == "edit"
	_bind_ui()
	_sync_chrome()
	_load_map()
	resized.connect(_on_viewer_resized)
	var vp := get_viewport()
	if vp and not vp.size_changed.is_connected(_on_viewer_resized):
		vp.size_changed.connect(_on_viewer_resized)
	_on_viewer_resized()

func _on_viewer_resized() -> void:
	_apply_responsive_chrome()
	if _complex_editor == null or not _complex_editor.visible:
		return
	if _complex_editor.has_method("_on_viewport_size_changed"):
		_complex_editor.call("_on_viewport_size_changed")

## 1024 px : on masque les éléments secondaires du header (fil d'Ariane, état,
## label MODE) pour ne jamais couper un bouton d'action.
func _apply_responsive_chrome() -> void:
	var compact := size.x < 1180.0
	if _breadcrumb_lbl:
		_breadcrumb_lbl.visible = not compact
	if _lbl_dirty:
		_lbl_dirty.visible = not compact
	if _mode_hint_lbl:
		_mode_hint_lbl.visible = false
	var mode_row := get_node_or_null("%ModeRow")
	if mode_row != null:
		var mode_label := mode_row.get_node_or_null("LblMode")
		if mode_label:
			mode_label.visible = not compact

# ===========================================================================
# Garde de sauvegarde (retour au Hub)
# ===========================================================================

## Vrai si l'éditeur actif (2D ou complexe) a du travail non enregistré.
func _editor_doc_dirty() -> bool:
	if _simple_editor and _simple_editor.visible and _simple_editor.has_method("has_unsaved_changes"):
		return bool(_simple_editor.call("has_unsaved_changes"))
	if _complex_editor and _complex_editor.visible and _complex_editor.has_method("has_unsaved_changes"):
		return bool(_complex_editor.call("has_unsaved_changes"))
	return false

func _active_editor_has_unsaved_changes() -> bool:
	return _unsaved_before_preview or _editor_doc_dirty()

func _request_back_to_hub() -> void:
	if _active_editor_has_unsaved_changes():
		_open_quit_dialog()
		return
	_go_to_hub()

## Dialogue à trois issues : Sauvegarder / Quitter sans sauver / Annuler.
func _open_quit_dialog() -> void:
	var dialog := _ensure_quit_dialog()
	dialog.popup_centered(Vector2i(460, 190))

func _ensure_quit_dialog() -> ConfirmationDialog:
	if _quit_dialog != null:
		return _quit_dialog
	_quit_dialog = ConfirmationDialog.new()
	_quit_dialog.title = "Modifications non sauvegardées"
	_quit_dialog.dialog_text = "La carte a des modifications non enregistrées.\nSauvegarder avant de quitter ?"
	_quit_dialog.ok_button_text = "Sauvegarder"
	_quit_dialog.cancel_button_text = "Annuler"
	_quit_dialog.add_button("Quitter sans sauver", true, "quit_without_save")
	_quit_dialog.confirmed.connect(_on_quit_dialog_save)
	_quit_dialog.custom_action.connect(_on_quit_dialog_custom_action)
	add_child(_quit_dialog)
	UiStyle2D.style_dialog(_quit_dialog)
	return _quit_dialog

func _on_quit_dialog_save() -> void:
	_save_map()
	_go_to_hub()

func _on_quit_dialog_custom_action(action: StringName) -> void:
	if str(action) == "quit_without_save":
		_go_to_hub()

func _go_to_hub() -> void:
	get_tree().change_scene_to_file("res://scenes/hub.tscn")

# ===========================================================================
# Import / export JSON de la carte
# ===========================================================================

## Dernière erreur d'import/export (chaîne vide si l'opération a réussi).
func last_io_error() -> String:
	return _last_io_error

func _set_io_status(text: String, is_error: bool = false) -> void:
	if _io_status_lbl == null:
		if not text.is_empty():
			print("[carte JSON] ", text)
		return
	_io_status_lbl.text = "" if text.is_empty() else ("⚠ %s" if is_error else "✓ %s") % text
	var color := UiStyle2D.DANGER if is_error else UiStyle2D.SUCCESS
	_io_status_lbl.add_theme_color_override("font_color", color)

## Écrit une carte en JSON indenté. Renvoie OK ou une erreur Godot.
func export_map_to_path(map_data: Dictionary, path: String) -> Error:
	_last_io_error = ""
	if map_data.is_empty():
		_last_io_error = "Aucune carte à exporter."
		return ERR_INVALID_DATA
	var target := path.strip_edges()
	if target.is_empty():
		_last_io_error = "Chemin d'export vide."
		return ERR_INVALID_PARAMETER
	var payload: Dictionary = MapData.ensure_map_schema(map_data.duplicate(true))
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file == null:
		_last_io_error = "Impossible d'écrire « %s » (erreur %d)." % [target, FileAccess.get_open_error()]
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(payload, "\t"))
	file = null
	return OK

## Exporte la carte courante (après pull de l'éditeur actif) sans la marquer
## comme sauvegardée : la garde de sortie reste armée.
func export_current_map(path: String) -> Error:
	if _map_data.is_empty():
		_last_io_error = "Aucune carte ouverte."
		return ERR_INVALID_DATA
	_pull_active_editor()
	var payload: Dictionary = _map_data.duplicate(true)
	payload["title"] = _current_title()
	return export_map_to_path(payload, path)

func _current_title() -> String:
	var title := _title_input.text.strip_edges() if _title_input else str(_map_data.get("title", ""))
	if title.is_empty():
		title = "Carte sans titre"
	return title

## Lit un fichier JSON de carte et le valide (sans l'enregistrer).
func read_map_from_path(path: String) -> Dictionary:
	_last_io_error = ""
	var source := path.strip_edges()
	if source.is_empty():
		_last_io_error = "Chemin d'import vide."
		return {}
	if not FileAccess.file_exists(source):
		_last_io_error = "Fichier introuvable : « %s »." % source
		return {}
	var text := FileAccess.get_file_as_string(source)
	if text.strip_edges().is_empty():
		_last_io_error = "Fichier JSON vide : « %s »." % source
		return {}
	var json := JSON.new()
	if json.parse(text) != OK:
		_last_io_error = "JSON invalide (ligne %d) : %s" % [
			json.get_error_line(), json.get_error_message()]
		return {}
	if typeof(json.data) != TYPE_DICTIONARY:
		_last_io_error = "JSON invalide : un objet carte (Dictionary) est attendu."
		return {}
	var map: Dictionary = MapData.ensure_map_schema((json.data as Dictionary).duplicate(true))
	var width := int(map.get("width", 0))
	var height := int(map.get("height", 0))
	if width <= 0 or height <= 0:
		_last_io_error = "Carte invalide : dimensions (width/height) absentes ou nulles."
		return {}
	if width > 512 or height > 512:
		_last_io_error = "Carte invalide : dimensions trop grandes (%d × %d)." % [width, height]
		return {}
	if str(map.get("id", "")).strip_edges().is_empty():
		map["id"] = MapData.generate_id("map")
	if str(map.get("title", "")).strip_edges().is_empty():
		map["title"] = "Carte importée"
	return map

## Enregistre une carte importée : mise à jour si l'id existe, ajout sinon.
func apply_imported_map(map_data: Dictionary) -> Dictionary:
	if map_data.is_empty():
		return {}
	var map: Dictionary = MapData.ensure_map_schema(map_data.duplicate(true))
	var map_id := str(map.get("id", "")).strip_edges()
	if map_id.is_empty():
		map["id"] = MapData.generate_id("map")
		map_id = str(map["id"])
	var existing: Dictionary = MapData.get_by_id(map_id)
	if existing.is_empty():
		MapData.maps.append(map)
		MapData.save_maps()
	else:
		MapData.update_map(map)
	var stored: Dictionary = MapData.get_by_id(map_id)
	return stored.duplicate(true) if not stored.is_empty() else map.duplicate(true)

## Lit puis enregistre. Renvoie la carte appliquée, ou {} en cas d'erreur.
func import_map_from_path(path: String) -> Dictionary:
	var map := read_map_from_path(path)
	if map.is_empty():
		return {}
	return apply_imported_map(map)

func _make_file_dialog(title: String, mode: int, filters: Array) -> FileDialog:
	var dialog := FileDialog.new()
	dialog.title = title
	dialog.file_mode = mode
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(filters)
	add_child(dialog)
	UiStyle2D.style_file_dialog(dialog)
	return dialog

func _open_json_import_dialog() -> void:
	if not _edit_mode:
		_set_io_status("Passez en mode édition pour importer une carte.", true)
		return
	_json_import_dialog.popup_centered(Vector2i(760, 500))

func _open_json_export_dialog() -> void:
	if not _edit_mode:
		_set_io_status("Passez en mode édition pour exporter la carte.", true)
		return
	if _map_data.is_empty():
		_set_io_status("Aucune carte ouverte à exporter.", true)
		return
	_json_export_dialog.current_file = "%s.json" % str(_map_data.get("id", "carte"))
	_json_export_dialog.popup_centered(Vector2i(760, 500))

func _on_json_export_selected(path: String) -> void:
	var target := path
	if target.get_extension().to_lower() != "json":
		target += ".json"
	var err := export_current_map(target)
	if err != OK:
		_set_io_status("Export impossible : %s" % _last_io_error, true)
		return
	_set_io_status("Carte exportée : %s" % target, false)

func _on_json_import_selected(path: String) -> void:
	if _active_editor_has_unsaved_changes():
		_pending_import_path = path
		_ensure_import_confirm_dialog().popup_centered(Vector2i(500, 210))
		return
	_import_json_now(path)

func _import_json_now(path: String) -> void:
	var imported := import_map_from_path(path)
	if imported.is_empty():
		_set_io_status("Import impossible : %s" % _last_io_error, true)
		return
	_open_imported_map(imported)
	_set_io_status("Carte « %s » importée depuis %s" % [str(imported.get("title", "")), path], false)

## Recharge la vue sur la carte importée (mode édition, garde désarmée car la
## carte vient d'être écrite dans MapData).
func _open_imported_map(map_data: Dictionary) -> void:
	MapData.preview_map_id = str(map_data.get("id", ""))
	_map_data = map_data.duplicate(true)
	_unsaved_before_preview = false
	_edit_mode = true
	MapData.editor_mode = "edit"
	_sync_chrome()
	_sync_title_from_map()
	_sync_render_mode_ui()
	_sync_editor_mode()
	_update_hint()
	_refresh_map_view(true)

func _ensure_import_confirm_dialog() -> ConfirmationDialog:
	if _import_confirm_dialog != null:
		return _import_confirm_dialog
	_import_confirm_dialog = ConfirmationDialog.new()
	_import_confirm_dialog.title = "Importer une carte"
	_import_confirm_dialog.dialog_text = "La carte courante a des modifications non enregistrées.\nLes remplacer par la carte importée ?"
	_import_confirm_dialog.ok_button_text = "Importer"
	_import_confirm_dialog.cancel_button_text = "Annuler"
	_import_confirm_dialog.confirmed.connect(func():
		if not _pending_import_path.is_empty():
			_import_json_now(_pending_import_path)
		_pending_import_path = ""
	)
	add_child(_import_confirm_dialog)
	UiStyle2D.style_dialog(_import_confirm_dialog)
	return _import_confirm_dialog

func _bind_ui() -> void:
	_title_input = %TitleInput
	_hint_lbl = %LblHint
	_btn_mode_simple = %ModeRow.get_node("%BtnModeSimple")
	_btn_mode_illustrated = %ModeRow.get_node("%BtnModeIllustrated")
	_btn_mode_complex = %ModeRow.get_node("%BtnModeComplex")
	_mode_hint_lbl = %ModeRow.get_node("%LblModeHint")
	_simple_editor = %SimpleEditor
	_complex_editor = %MapEditor
	_io_status_lbl = %LblIoStatus
	_lbl_dirty = %LblDirty
	_breadcrumb_lbl = %LblBreadcrumb
	_empty_state = %EmptyState
	_apply_chrome_icons()
	_build_empty_state()

	%BtnSave.pressed.connect(_save_map)
	%BtnImportJson.pressed.connect(_open_json_import_dialog)
	%BtnExportJson.pressed.connect(_open_json_export_dialog)
	_json_import_dialog = _make_file_dialog("Importer une carte", FileDialog.FILE_MODE_OPEN_FILE,
		["*.json ; Carte JSON"])
	_json_import_dialog.file_selected.connect(_on_json_import_selected)
	_json_export_dialog = _make_file_dialog("Exporter la carte", FileDialog.FILE_MODE_SAVE_FILE,
		["*.json ; Carte JSON"])
	_json_export_dialog.file_selected.connect(_on_json_export_selected)
	%BtnEdit.pressed.connect(func():
		_edit_mode = true
		MapData.editor_mode = "edit"
		_rebuild_for_mode()
	)
	%BtnPreview.pressed.connect(func():
		_unsaved_before_preview = _editor_doc_dirty() or _unsaved_before_preview
		_pull_active_editor()
		_edit_mode = false
		MapData.editor_mode = "preview"
		_rebuild_for_mode()
	)
	_btn_mode_simple.pressed.connect(_on_mode_pixel)
	_btn_mode_illustrated.pressed.connect(_on_mode_illustrated)
	_btn_mode_complex.pressed.connect(func(): _set_render_mode(MapModeScript.COMPLEX))

	if _simple_editor:
		_simple_editor.open_map_requested.connect(_on_editor_open_map)
		_simple_editor.place_on_world_requested.connect(_on_place_on_world)
		_simple_editor.save_requested.connect(func():
			_map_data = _simple_editor.apply_to_map_data()
			_sync_title_from_map()
			_refresh_dirty_indicator()
		)
		if _simple_editor.doc != null:
			_simple_editor.doc.changed.connect(func(_reason): _refresh_dirty_indicator())
		_wire_simple_esc_menu()
	if _complex_editor:
		_complex_editor.open_map_requested.connect(_on_editor_open_map)
		var complex_doc = _complex_editor.get("doc")
		if complex_doc != null and complex_doc.has_signal("changed"):
			complex_doc.changed.connect(func(_reason): _refresh_dirty_indicator())

## Icônes Lucide du chrome (aucun emoji dans l'interface).
func _apply_chrome_icons() -> void:
	UiStyle2D.apply_icon(%BtnBack, "arrow-left")
	UiStyle2D.apply_icon(%BtnSave, "save")
	UiStyle2D.apply_icon(%BtnImportJson, "download")
	UiStyle2D.apply_icon(%BtnExportJson, "upload")
	UiStyle2D.apply_icon(%BtnPreview, "eye")
	UiStyle2D.apply_icon(%BtnEdit, "feather")
	UiStyle2D.apply_icon(_btn_mode_simple, "grid-3x3")
	UiStyle2D.apply_icon(_btn_mode_illustrated, "image")
	UiStyle2D.apply_icon(_btn_mode_complex, "layers")
	%BtnBack.text = "Hub"
	%BtnSave.text = "Enregistrer"
	%BtnPreview.text = "Aperçu"
	%BtnEdit.text = "Modifier"
	%BtnImportJson.text = ""
	%BtnExportJson.text = ""
	%BtnImportJson.tooltip_text = "Importer une carte depuis un fichier JSON."
	%BtnExportJson.tooltip_text = "Exporter la carte courante en JSON."

## État vide quand aucune carte n'a pu être ouverte.
func _build_empty_state() -> void:
	if _empty_state == null:
		return
	for child in _empty_state.get_children():
		child.queue_free()
	_empty_state.add_child(UiStyle2D.empty_state(
		"map", "Aucune carte ouverte",
		"Créez une carte depuis le Hub, puis ouvrez-la en édition pour la composer."))

## L'éditeur simple réutilise le menu Échap du mode complexe : ses boutons
## Importer/Exporter JSON sont déjà présents mais non branchés côté simple.
func _wire_simple_esc_menu() -> void:
	var esc := _simple_editor.get_node_or_null("EscMenu")
	if esc == null:
		return
	if esc.has_signal("import_json_pressed") and not esc.is_connected("import_json_pressed", _open_json_import_dialog):
		esc.connect("import_json_pressed", _open_json_import_dialog)
	if esc.has_signal("export_json_pressed") and not esc.is_connected("export_json_pressed", _open_json_export_dialog):
		esc.connect("export_json_pressed", _open_json_export_dialog)

func _sync_chrome() -> void:
	_title_input.visible = _edit_mode
	title_lbl.visible = not _edit_mode
	%BtnSave.visible = _edit_mode
	%BtnEdit.visible = not _edit_mode
	%BtnPreview.visible = _edit_mode
	%BtnImportJson.visible = _edit_mode
	%BtnExportJson.visible = _edit_mode
	var empty := _map_data.is_empty()
	if _empty_state:
		_empty_state.visible = empty
	if %EditorPanel:
		%EditorPanel.visible = not empty
	if empty:
		%BtnSave.visible = false
		%BtnEdit.visible = false
		%BtnPreview.visible = false
	_refresh_dirty_indicator()

## Indicateur « ● Modifié / ✓ Enregistré » avec pulsation douce quand sale.
func _refresh_dirty_indicator() -> void:
	if _lbl_dirty == null:
		return
	var dirty := not _map_data.is_empty() and _editor_doc_dirty()
	if _edit_mode or _map_data.is_empty():
		_lbl_dirty.text = "● Modifié" if dirty else "✓ Enregistré"
		_lbl_dirty.add_theme_color_override("font_color",
			UiStyle2D.GOLD_LIGHT if dirty else UiStyle2D.SUCCESS)
	else:
		_lbl_dirty.text = "Aperçu"
		_lbl_dirty.add_theme_color_override("font_color", UiStyle2D.TEXT_MUTED)
	_set_dirty_pulse(dirty)

func _set_dirty_pulse(dirty: bool) -> void:
	if _lbl_dirty == null:
		return
	if not dirty:
		if _dirty_tween != null:
			_dirty_tween.kill()
			_dirty_tween = null
		_lbl_dirty.modulate = Color.WHITE
		return
	if _dirty_tween != null:
		return
	_dirty_tween = create_tween().set_loops()
	_dirty_tween.tween_property(_lbl_dirty, "modulate:a", 0.55, 0.6)
	_dirty_tween.tween_property(_lbl_dirty, "modulate:a", 1.0, 0.6)

func _sync_render_mode_ui() -> void:
	if _btn_mode_simple == null or _map_data.is_empty():
		return
	var mode := MapData.get_render_mode(_map_data)
	var illustrated: bool = mode == MapModeScript.SIMPLE and MapData.is_illustrated_simple(_map_data)
	_btn_mode_simple.set_pressed_no_signal(mode == MapModeScript.SIMPLE and not illustrated)
	_btn_mode_illustrated.set_pressed_no_signal(illustrated)
	_btn_mode_complex.set_pressed_no_signal(mode == MapModeScript.COMPLEX)
	var editable := _edit_mode
	_btn_mode_simple.disabled = not editable
	_btn_mode_illustrated.disabled = not editable
	_btn_mode_complex.disabled = not editable
	if editable:
		if mode == MapModeScript.COMPLEX:
			var style := str(_map_data.get("renderStyle", "2.5d"))
			if style == "vtt":
				_mode_hint_lbl.text = "VTT 3D : grille, murs volumétriques, ombres, fog et tokens."
			elif style == "2.5d":
				_mode_hint_lbl.text = "Carte 2.5D : décor peint, découpes 2D et objets 3D mélangés."
			elif style == "dd2_hybrid":
				_mode_hint_lbl.text = "Hybride DD2 : fond illustré + caméra inclinée + personnages dressés."
			else:
				_mode_hint_lbl.text = "Diorama : fond illustré, lieux cliquables, décors et tokens."
		elif illustrated:
			_mode_hint_lbl.text = "Illustré : image de fond, lieux interactifs (rect/cercle/polygone), tokens, brouillard."
		else:
			_mode_hint_lbl.text = "Pixel : tuiles 16 px, peinture, décors, lieux, notes, brouillard et undo."
	else:
		_mode_hint_lbl.text = "Cliquez sur « Modifier » pour changer le mode de cette carte."

func _set_render_mode(mode: String) -> void:
	if _map_data.is_empty() or not _edit_mode:
		return
	var current := MapData.get_render_mode(_map_data)
	if mode == current:
		return
	_pull_active_editor()
	_map_data["renderMode"] = mode
	_map_data = MapData.ensure_map_schema(_map_data)
	MapData.update_map(_map_data)
	_sync_editor_mode()
	_sync_render_mode_ui()
	_update_hint()
	_refresh_map_view(true)

# ===========================================================================
# Sélecteur de mode Pixel / Illustré / 3D
# ===========================================================================

## Bascule vers la carte en tuiles (Pixel). Depuis la 3D : conversion directe ;
## depuis l'illustré : dialogue (l'image de fond est conservée, masquée).
func _on_mode_pixel() -> void:
	if _map_data.is_empty() or not _edit_mode:
		return
	if MapData.get_render_mode(_map_data) == MapModeScript.COMPLEX:
		_set_render_mode(MapModeScript.SIMPLE)
		_pull_active_editor()
		MapData.set_simple_ground_mode(str(_map_data.get("id", "")), "tiles")
		_map_data = MapData.get_by_id(str(_map_data.get("id", ""))).duplicate(true)
		_sync_editor_mode()
		_sync_render_mode_ui()
		_refresh_map_view(true)
		return
	_set_simple_style("tiles")

## Bascule vers le fond illustré. Depuis la 3D : conversion directe ;
## depuis les tuiles : dialogue (les tuiles sont conservées dessous).
func _on_mode_illustrated() -> void:
	if _map_data.is_empty() or not _edit_mode:
		return
	if MapData.get_render_mode(_map_data) == MapModeScript.COMPLEX:
		_set_render_mode(MapModeScript.SIMPLE)
		_pull_active_editor()
		MapData.set_simple_ground_mode(str(_map_data.get("id", "")), "illustrated")
		_map_data = MapData.get_by_id(str(_map_data.get("id", ""))).duplicate(true)
		_sync_editor_mode()
		_sync_render_mode_ui()
		_refresh_map_view(true)
		return
	_set_simple_style("illustrated")

## Changement de style de fond sur une carte simple, avec confirmation
## explicite (jamais automatique).
func _set_simple_style(style: String) -> void:
	if _map_data.is_empty() or not _edit_mode:
		return
	var target: String = "illustrated" if style == "illustrated" else "tiles"
	var current: String = "illustrated" if MapData.is_illustrated_simple(_map_data) else "tiles"
	if target == current:
		_sync_render_mode_ui()
		return
	var confirm := ConfirmationDialog.new()
	if target == "illustrated":
		confirm.title = "Passer en fond illustré"
		confirm.dialog_text = "La carte affichera une illustration de fond (à importer dans Réglages → Fond de carte).\nLes tuiles existantes sont conservées dessous. Continuer ?"
	else:
		confirm.title = "Revenir aux tuiles"
		confirm.dialog_text = "Le rendu par tuiles reprend. L'image de fond est conservée mais masquée. Continuer ?"
	confirm.ok_button_text = "Changer de mode"
	confirm.cancel_button_text = "Annuler"
	confirm.confirmed.connect(func():
		var map_id := str(_map_data.get("id", ""))
		_pull_active_editor()
		MapData.set_simple_ground_mode(map_id, target)
		_map_data = MapData.get_by_id(map_id).duplicate(true)
		_sync_editor_mode()
		_sync_render_mode_ui()
		_update_hint()
		_refresh_map_view(true)
		confirm.queue_free()
	)
	confirm.canceled.connect(func():
		_sync_render_mode_ui()
		confirm.queue_free()
	)
	get_tree().root.add_child(confirm)
	confirm.popup_centered()

func _pull_active_editor() -> void:
	if _map_data.is_empty():
		return
	if MapData.is_complex_map(_map_data) and _complex_editor:
		_map_data = _complex_editor.apply_to_map_data()
	elif _simple_editor:
		_map_data = _simple_editor.apply_to_map_data()

func _sync_editor_mode() -> void:
	if _map_data.is_empty():
		return
	var is_complex := MapData.is_complex_map(_map_data)
	if _simple_editor:
		_simple_editor.visible = not is_complex
		if not is_complex:
			_simple_editor.set_editable(_edit_mode)
			_simple_editor.load_map(_map_data)
	if _complex_editor:
		_complex_editor.visible = is_complex
		if is_complex:
			_complex_editor.set_editable(_edit_mode)
			_complex_editor.load_map(_map_data)
	if _hint_lbl:
		_hint_lbl.visible = is_complex and not _edit_mode
	_refresh_dirty_indicator()

func _load_map() -> void:
	_map_data = {}
	if not MapData.preview_map_id.is_empty():
		_map_data = MapData.get_by_id(MapData.preview_map_id).duplicate(true)
	if _map_data.is_empty() and not MapData.maps.is_empty():
		_map_data = MapData.maps[0].duplicate(true)
	if _map_data.is_empty():
		title_lbl.text = "Aucune carte"
		_sync_chrome()
		return

	_set_io_status("", false)
	_sync_title_from_map()
	_apply_pending_link_target()
	_sync_render_mode_ui()
	_update_hint()
	_sync_editor_mode()
	_refresh_map_view(true)
	_apply_pending_simple_section()
	_sync_chrome()

## Le Hub peut demander d'ouvrir directement une section des réglages 2D
## (bouton « Carte illustrée » → section Fond de carte).
func _apply_pending_simple_section() -> void:
	if not MapData.has_meta("pending_simple_section"):
		return
	var section := str(MapData.get_meta("pending_simple_section"))
	MapData.remove_meta("pending_simple_section")
	if _simple_editor == null or not _simple_editor.visible:
		return
	if _simple_editor.has_method("open_settings_section"):
		_simple_editor.call("open_settings_section", section)

func _sync_title_from_map() -> void:
	var title: String = _map_data.get("title", "Carte")
	if _title_input:
		_title_input.text = title
	title_lbl.text = title
	# Ellipsis à l'écran, titre complet en infobulle.
	title_lbl.tooltip_text = title

func _apply_pending_link_target() -> void:
	if MapData.pending_link_target_id.is_empty():
		return
	if not MapData.is_world_map(_map_data):
		return
	var target_id := MapData.pending_link_target_id
	MapData.pending_link_target_id = ""
	if _simple_editor and _simple_editor.has_method("_set_tool"):
		_simple_editor._link_target = target_id
		var target_map := MapData.get_by_id(target_id)
		if not target_map.is_empty():
			_simple_editor._link_label = str(target_map.get("title", ""))
		_simple_editor.call("_set_tool", "link")

func _on_place_on_world(world_id: String, local_id: String) -> void:
	if world_id.is_empty():
		return
	_save_map()
	_unsaved_before_preview = false
	MapData.preview_map_id = world_id
	MapData.editor_mode = "edit"
	MapData.pending_link_target_id = local_id
	get_tree().change_scene_to_file("res://scenes/map_viewer.tscn")

func _refresh_map_view(_reset_view: bool = false) -> void:
	if MapData.is_complex_map(_map_data):
		if _complex_editor:
			_complex_editor.set_editable(_edit_mode)
			_complex_editor.load_map(_map_data)
		return
	if _simple_editor:
		_simple_editor.set_editable(_edit_mode)
		_simple_editor.load_map(_map_data)

func _update_hint() -> void:
	if not _hint_lbl:
		return
	if not _edit_mode:
		var mode := MapData.get_render_mode(_map_data) if not _map_data.is_empty() else MapModeScript.SIMPLE
		if mode == MapModeScript.COMPLEX:
			_hint_lbl.text = "Aperçu battlemap 3D — tokens, effets et brouillard configurés dans l'éditeur."
		else:
			_hint_lbl.text = "Aperçu 2D — molette pour zoomer · glisser pour déplacer."
		return
	_hint_lbl.text = ""

func _save_map() -> void:
	var title := _title_input.text.strip_edges() if _title_input else str(_map_data.get("title", ""))
	if title.is_empty():
		title = "Carte sans titre"
	_pull_active_editor()
	_map_data["title"] = title
	if MapData.is_complex_map(_map_data) and _complex_editor:
		_map_data = _complex_editor.apply_to_map_data()
		_map_data["title"] = title
		MapData.update_map(_map_data)
		if _complex_editor.has_method("save_now"):
			_complex_editor.save_now()
	elif _simple_editor:
		_simple_editor.apply_title(title)
		_map_data = _simple_editor.apply_to_map_data()
		MapData.update_map(_map_data)
		_simple_editor.mark_saved()
	else:
		MapData.update_map(_map_data)
	_unsaved_before_preview = false
	title_lbl.text = str(_map_data.get("title", "Carte"))
	_refresh_dirty_indicator()

## Ctrl+S en secours : l'éditeur 2D gère déjà le raccourci ; ce repli sert quand
## le focus est dans un champ du header.
func _unhandled_input(event: InputEvent) -> void:
	if not _edit_mode or _map_data.is_empty():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if key.ctrl_pressed and key.keycode == KEY_S:
			_save_map()
			accept_event()

func _rebuild_for_mode() -> void:
	_sync_chrome()
	_load_map()

func _on_editor_open_map(map_id: String) -> void:
	if map_id.is_empty() or map_id == _map_data.get("id", ""):
		return
	var target := MapData.get_by_id(map_id)
	if target.is_empty():
		return
	MapData.preview_map_id = map_id
	_map_data = target.duplicate(true)
	_unsaved_before_preview = false
	_sync_title_from_map()
	_sync_render_mode_ui()
	_sync_editor_mode()
	_update_hint()
	_refresh_map_view(true)
