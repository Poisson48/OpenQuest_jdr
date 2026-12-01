extends SceneTree

## Chrome de l'éditeur 2D « Atelier » (charte docs/UI_2D_CHARTE.md §5) :
## header, rail d'outils, stage, barre de statut, menu Échap, indicateur sale.
## Vérifie aussi la NON-RÉGRESSION des noms de nœuds/APIs utilisés par les
## autres tests (listes §8) et la lisibilité en 1024×700.

const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")

const FORBIDDEN_CHROME_EMOJI := [
	"💾", "⬇", "⬆", "👁", "✏️", "☰", "↶", "↷", "🧲", "⚙️",
	"🗺", "🎯", "🧹", "🔗", "🖼", "🏠", "📐", "🌫", "📏",
]

var _failed: bool = false
var _map_ids: Array = []

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var md = get_root().get_node("MapData")
	await _test_simple_editor_chrome(md)
	await _test_viewer_chrome(md)
	_cleanup(md)

	if _failed:
		quit(1)
		return
	print("ui_2d_editor_test:PASS")
	quit(0)

# ===========================================================================
# Éditeur simple : rail, stage, action bar, statut, menu Échap
# ===========================================================================

func _test_simple_editor_chrome(md) -> void:
	var map: Dictionary = md.create_blank_map("Chrome UI éditeur", "general", "local")
	_track(str(map.get("id", "")))
	var editor: Control = load("res://scenes/map_viewer/simple_editor.tscn").instantiate()
	get_root().add_child(editor)
	editor.size = Vector2(1280, 800)
	await process_frame
	editor.load_map(map)
	editor._set_tool(ToolsScript.PAINT)
	await process_frame

	var stage: Node = editor.get_node("%SimpleStage")
	# Nœuds critiques conservés (charte §8).
	for path in ["%LeftDock", "%LeftScroll", "%LeftPanel", "%ToolHost", "%BottomDock",
			"%ToolOptions", "%SnapOption", "%ActionBar", "%SimpleStage", "%RightTabs",
			"%LblStatus", "%EscMenu"]:
		_assert("editor_node_" + path, editor.get_node_or_null(path) != null)
	for path in ["%MapHost", "%MapHeader", "%LblHint", "%LblZoom", "%BtnZoomOut",
			"%BtnZoomIn", "%BtnZoomReset", "%LblMapMeta"]:
		_assert("stage_node_" + path, stage.get_node_or_null(path) != null)
	for path in ["%BtnUndo", "%BtnRedo", "%BtnMenu", "%BtnToggleRail", "%LblToolName", "%LblToolHelp"]:
		_assert("action_node_" + path, editor.get_node("%ActionBar").get_node_or_null(path) != null)

	# RightTabs : ordre des onglets inchangé, icônes seules + infobulles.
	var tabs: TabContainer = editor.get_node("%RightTabs")
	var tab_names := ["Inspecteur", "Calques", "Carte", "Biblio", "Historique"]
	_assert("tabs_container", tabs is TabContainer)
	_assert("tabs_count", tabs.get_tab_count() == 5)
	for i in range(mini(tabs.get_tab_count(), tab_names.size())):
		_assert("tab_child_name_%d" % i, tabs.get_child(i).name == tab_names[i])
		_assert("tab_icon_only_%d" % i, tabs.get_tab_title(i).is_empty())
		_assert("tab_icon_%d" % i, tabs.get_tab_icon(i) != null)
		_assert("tab_tooltip_%d" % i, tabs.get_tab_tooltip(i) == tab_names[i])
	_assert("tabs_current_inspector", tabs.current_tab == 0)
	# Les 5 icônes tiennent dans la largeur du dock, sans flèches de défilement.
	if tabs.has_method("get_tab_bar"):
		var bar = tabs.get_tab_bar()
		if bar != null and bar.has_method("get_tab_rect"):
			_assert("tabs_fit_dock", bar.get_tab_rect(4).end.x <= tabs.size.x + 2.0)
	_assert("tabs_min_width", tabs.custom_minimum_size.x >= 260.0)

	# Rail : boutons avec icônes Lucide, libellés, raccourcis en infobulle.
	_assert("rail_tool_count", editor._tool_buttons.size() >= 10)
	for key in editor._tool_buttons:
		var btn: Button = editor._tool_buttons[key]
		_assert("rail_btn_icon_" + str(key), btn.icon != null)
		_assert("rail_btn_label_" + str(key), not btn.text.strip_edges().is_empty())
		_assert("rail_btn_tooltip_" + str(key), btn.tooltip_text.contains("("))
		_assert("rail_btn_toggle_" + str(key), btn.toggle_mode)
	_assert("rail_active", editor._tool_buttons[ToolsScript.PAINT].button_pressed)

	# Action bar : infos d'outil + barre de statut basse renseignées.
	_assert("tool_name", not editor._tool_name_lbl.text.strip_edges().is_empty())
	_assert("tool_help_shortcut", editor._tool_help_lbl.text.contains("Raccourci"))
	_assert("status_scale", not editor._scale_lbl.text.strip_edges().is_empty())
	_assert("status_mode", not editor._map_mode_lbl.text.strip_edges().is_empty())
	_assert("status_default_text", editor._status_lbl.text.contains("Prêt"))
	_assert("status_icon_visible", editor._status_icon.visible)
	_assert("stage_meta", editor._map_meta_lbl.text.contains("cases"))

	# Dock gauche : options + aimantation épinglées (toujours visibles).
	var bottom_dock: Control = editor.get_node("%BottomDock")
	_assert("bottom_dock_visible", bottom_dock.visible and bottom_dock.size.y > 80.0)
	_assert("snap_pinned", editor.get_node("%SnapOption").is_visible_in_tree())
	_assert("options_scroll", editor.get_node("%ToolOptions").get_parent() is ScrollContainer)

	# Hint de stage : jamais vide quand un outil est armé.
	_assert("stage_hint", not editor._hint_lbl.text.strip_edges().is_empty())

	# Zoom flottant dans le stage.
	_assert("zoom_label", editor._zoom_lbl.text.ends_with("%"))

	# Icônes des boutons de chrome (undo/redo/menu) + infobulles conservées.
	var action: Control = editor.get_node("%ActionBar")
	_assert("undo_icon", action.get_node("%BtnUndo").icon != null)
	_assert("redo_icon", action.get_node("%BtnRedo").icon != null)
	_assert("menu_icon", action.get_node("%BtnMenu").icon != null)
	_assert("zoom_icons", stage.get_node("%BtnZoomOut").icon != null \
		and stage.get_node("%BtnZoomIn").icon != null \
		and stage.get_node("%BtnZoomReset").icon != null)
	_assert("status_node", editor._status_lbl != null)

	# Stage : pills hint/zoom dans une bande basse, hors du canvas (pas de recouvrement).
	var footer: Control = editor.get_node("%SimpleStage").get_node("%Footer")
	var canvas: Control = editor.get_node("%SimpleStage").get_node("%CanvasArea")
	_assert("stage_footer_out_of_canvas", footer.get_global_rect().position.y \
		>= canvas.get_global_rect().end.y - 0.5)
	_assert("stage_meta_visible_edit", editor._meta_pill.visible)
	_assert("stage_meta_inset", editor._meta_pill.position.x >= 7.9 \
		and editor._meta_pill.position.y >= 7.9)

	# Aperçu : la méta d'édition disparaît, hint/zoom restent dans la bande basse.
	editor.set_editable(false)
	await process_frame
	_assert("preview_meta_hidden", not editor._meta_pill.visible)
	_assert("preview_footer_visible", footer.is_visible_in_tree())
	_assert("preview_hint_visible", editor._hint_lbl.is_visible_in_tree())
	_assert("preview_zoom_visible",
		stage.get_node("%BtnZoomReset").is_visible_in_tree())
	_assert("preview_dock_hidden", not editor._left_dock.visible \
		and not tabs.visible)
	# Aperçu : barre d'action (undo/redo, menu, nom d'outil) masquée.
	var preview_action: Control = editor.get_node("%ActionBar")
	_assert("preview_actionbar_hidden", not preview_action.visible)
	_assert("preview_no_undo_redo",
		not preview_action.get_node("%BtnUndo").is_visible_in_tree() \
		and not preview_action.get_node("%BtnRedo").is_visible_in_tree() \
		and not preview_action.get_node("%BtnMenu").is_visible_in_tree())
	_assert("preview_no_tool_label",
		not editor._tool_name_lbl.is_visible_in_tree() \
		and not editor._tool_help_lbl.is_visible_in_tree())
	editor.set_editable(true)
	await process_frame
	_assert("edit_actionbar_restored", preview_action.visible \
		and preview_action.get_node("%BtnUndo").is_visible_in_tree())

	# Rail compact : icônes seules (tooltips), bouton de dépliage réversible.
	_assert("rail_full_by_default", not editor._rail_compact)
	editor._toggle_rail()
	_assert("rail_compact", editor._rail_compact)
	_assert("rail_compact_width", editor._left_dock.custom_minimum_size.x <= 70.0)
	_assert("rail_compact_icons_only",
		editor._tool_buttons[ToolsScript.PAINT].text.is_empty())
	_assert("rail_compact_tooltip",
		editor._tool_buttons[ToolsScript.PAINT].tooltip_text.contains("("))
	_assert("rail_compact_options_hidden", not editor.get_node("%BottomDock").visible)
	_assert("rail_compact_right_dock", tabs.custom_minimum_size.x <= 250.0)
	editor._toggle_rail()
	_assert("rail_expanded", not editor._rail_compact)
	_assert("rail_expanded_labels",
		not editor._tool_buttons[ToolsScript.PAINT].text.is_empty())
	_assert("rail_expanded_options", editor.get_node("%BottomDock").visible)

	# Dialoques stylés « Atelier » (fond/panneau + boutons accentués).
	var import_dialog: FileDialog = editor._ensure_background_import_dialog()
	_assert("import_dialog_styled", import_dialog.has_theme_stylebox_override("panel"))
	var template_dialog: AcceptDialog = editor._ensure_template_dialog()
	_assert("template_dialog_styled", template_dialog.has_theme_stylebox_override("panel"))

	# Menu Échap : noms/signaux conservés, icônes + raccourcis KbdLabel.
	var esc: Node = editor.get_node("%EscMenu")
	_assert("esc_menu_nodes", esc.get_node_or_null("%MenuBox") != null \
		and esc.get_node_or_null("%BtnSave") != null \
		and esc.get_node_or_null("%BtnPolicyManual") != null)
	_assert("esc_menu_help", esc.get_node("%LblHelp").text.length() > 40)
	_assert("esc_menu_icon", esc.get_node("%BtnSave").icon != null)
	_assert("esc_menu_kbd", _find_label_containing(esc, "Ctrl+S") != null)

	# Aucun emoji résiduel dans le chrome.
	_assert("no_emoji_tool", _no_forbidden_emoji(editor._tool_buttons[ToolsScript.PAINT].text))
	_assert("no_emoji_header", _no_forbidden_emoji(action.get_node("%LblToolName").text))
	_assert("no_emoji_status", _no_forbidden_emoji(editor._map_meta_lbl.text))

	# 1024×700 : le rail passe auto en icônes seules, la carte garde ≥55 %.
	editor.size = Vector2(1024, 700)
	await process_frame
	editor._on_editor_resized()
	_assert("narrow_stage_size", editor.get_node("%SimpleStage").size.x > 240.0)
	_assert("narrow_tabs_size", tabs.size.x > 180.0)
	_assert("narrow_action_size", editor.get_node("%ActionBar").size.x > 200.0)
	_assert("narrow_hint_ellipsis", editor._hint_lbl.text_overrun_behavior \
		== TextServer.OVERRUN_TRIM_ELLIPSIS)
	_assert("narrow_rail_auto_compact", editor._rail_compact)
	_assert("narrow_bottom_dock_hidden", not editor.get_node("%BottomDock").visible)
	_assert("narrow_zoom_fit", stage.get_node("%BtnZoomReset").is_visible_in_tree())
	var centre_ratio: float = editor.get_node("%SimpleStage").size.x / editor.size.x
	_assert("narrow_centre_ratio", centre_ratio >= 0.55)

	editor.queue_free()
	await process_frame

# ===========================================================================
# Map viewer : header, mode segmenté, état sale, visibilité édition/aperçu
# ===========================================================================

func _test_viewer_chrome(md) -> void:
	var map: Dictionary = md.create_blank_map("Chrome UI viewer", "general", "local")
	var map_id := str(map.get("id", ""))
	_track(map_id)
	md.preview_map_id = map_id
	md.editor_mode = "edit"
	var viewer: Control = load("res://scenes/map_viewer.tscn").instantiate()
	get_root().add_child(viewer)
	viewer.size = Vector2(1280, 800)
	for _i in range(3):
		await process_frame

	# Nœuds du header (charte §8).
	for path in ["%BtnBack", "%TitleInput", "%MapTitle", "%BtnSave", "%BtnImportJson",
			"%BtnExportJson", "%BtnEdit", "%BtnPreview", "%ModeRow",
			"%LblIoStatus", "%LblHint", "%SimpleEditor", "%MapEditor",
			"%LblDirty", "%LblBreadcrumb"]:
		_assert("viewer_node_" + path, viewer.get_node_or_null(path) != null)
	_assert("viewer_editor_panel", viewer.get_node_or_null("%EditorPanel") != null)
	var mode_row: Node = viewer.get_node("%ModeRow")
	for path in ["%BtnModeSimple", "%BtnModeComplex", "%LblModeHint"]:
		_assert("viewer_node_" + path, mode_row.get_node_or_null(path) != null)

	# Icônes du header.
	_assert("header_icons", viewer.get_node("%BtnBack").icon != null \
		and viewer.get_node("%BtnSave").icon != null \
		and viewer.get_node("%BtnImportJson").icon != null \
		and viewer.get_node("%BtnExportJson").icon != null \
		and viewer.get_node("%BtnPreview").icon != null \
		and viewer.get_node("%BtnEdit").icon != null)
	_assert("mode_icons", mode_row.get_node("%BtnModeSimple").icon != null \
		and mode_row.get_node("%BtnModeComplex").icon != null)
	_assert("header_titles", _no_forbidden_emoji(viewer.get_node("%MapTitle").text) \
		and _no_forbidden_emoji(viewer.get_node("%BtnBack").text))
	_assert("mode_segmented", mode_row.get_node("%BtnModeSimple").theme_type_variation == &"SegmentedButton")

	# Édition : boutons d'édition visibles, aperçu masqué.
	_assert("edit_mode_buttons", viewer.get_node("%BtnSave").visible \
		and viewer.get_node("%BtnPreview").visible \
		and viewer.get_node("%BtnImportJson").visible \
		and viewer.get_node("%BtnExportJson").visible \
		and not viewer.get_node("%BtnEdit").visible)

	# Indicateur : carte fraîche = enregistré ; édition = modifié.
	var dirty: Label = viewer.get_node("%LblDirty")
	_assert("dirty_clean", dirty.text.contains("Enregistré"))
	viewer._simple_editor.doc.add_element({
		"x": 2.0, "y": 2.0, "label": "Repère test",
	}, "note", "Note")
	await process_frame
	_assert("dirty_modified", dirty.text.contains("Modifié"))
	_assert("dirty_color", dirty.get_theme_color("font_color") == UiStyle2D.GOLD_LIGHT)
	viewer._save_map()
	await process_frame
	_assert("dirty_saved", dirty.text.contains("Enregistré"))

	# Aperçu : boutons d'édition masqués + méta de stage masquée.
	viewer._edit_mode = false
	viewer._sync_chrome()
	viewer._sync_editor_mode()
	await process_frame
	_assert("preview_buttons", not viewer.get_node("%BtnSave").visible \
		and not viewer.get_node("%BtnImportJson").visible \
		and not viewer.get_node("%BtnExportJson").visible \
		and viewer.get_node("%BtnEdit").visible)
	var preview_editor = viewer.get_node("%SimpleEditor")
	_assert("preview_meta_hidden", not preview_editor._meta_pill.visible)
	_assert("preview_hint_zoom_footer", preview_editor._stage_footer.is_visible_in_tree() \
		and preview_editor._hint_lbl.is_visible_in_tree())
	viewer._edit_mode = true
	viewer._sync_chrome()
	viewer._sync_editor_mode()
	await process_frame
	_assert("preview_meta_restored", preview_editor._meta_pill.visible)

	# Responsive 1024 : fil d'Ariane/état/LABEL MODE masqués, actions conservées.
	viewer.size = Vector2(1024, 700)
	await process_frame
	viewer._on_viewer_resized()
	_assert("compact_breadcrumb_hidden", not viewer.get_node("%LblBreadcrumb").visible)
	_assert("compact_dirty_hidden", not viewer.get_node("%LblDirty").visible)
	var compact_mode_row: Node = viewer.get_node("%ModeRow")
	_assert("compact_mode_label_hidden", not compact_mode_row.get_node("LblMode").visible)
	_assert("compact_mode_buttons", compact_mode_row.get_node("%BtnModeSimple").visible \
		and compact_mode_row.get_node("%BtnModeComplex").visible)
	_assert("compact_save_visible", viewer.get_node("%BtnSave").visible)
	# Titre : ellipsis + infobulle du titre complet.
	_assert("title_ellipsis", viewer.get_node("%MapTitle").text_overrun_behavior \
		== TextServer.OVERRUN_TRIM_ELLIPSIS)
	_assert("title_tooltip", not viewer.get_node("%MapTitle").tooltip_text.is_empty())
	# Rail automatiquement compact à 1024, carte ≥55 % de la largeur.
	var narrow_editor = viewer.get_node("%SimpleEditor")
	narrow_editor._on_editor_resized()
	_assert("compact_rail_auto", narrow_editor._rail_compact)
	_assert("compact_rail_width", narrow_editor._left_dock.custom_minimum_size.x <= 70.0)
	var viewer_centre_ratio: float = narrow_editor.get_node("%SimpleStage").size.x \
		/ narrow_editor.size.x
	_assert("compact_centre_ratio", viewer_centre_ratio >= 0.55)

	# Dialogues (quit / import) stylés.
	var quit_dialog: ConfirmationDialog = viewer._ensure_quit_dialog()
	_assert("quit_dialog_styled", quit_dialog.has_theme_stylebox_override("panel"))
	_assert("quit_dialog_labels", quit_dialog.get_ok_button().text == "Sauvegarder" \
		and quit_dialog.get_cancel_button().text == "Annuler")

	viewer.queue_free()
	await process_frame

# ===========================================================================
# Utilitaires
# ===========================================================================

func _no_forbidden_emoji(text: String) -> bool:
	for emoji in FORBIDDEN_CHROME_EMOJI:
		if text.contains(emoji):
			return false
	return true

func _find_label_containing(root: Node, text: String) -> Label:
	if root == null:
		return null
	for child in root.get_children(true):
		if child is Label and (child as Label).text.contains(text):
			return child as Label
		var found := _find_label_containing(child, text)
		if found != null:
			return found
	return null

func _track(map_id: String) -> void:
	if not map_id.is_empty():
		_map_ids.append(map_id)

func _cleanup(md) -> void:
	for id_variant in _map_ids:
		md.delete_map(str(id_variant))
	_map_ids.clear()

func _assert(name: String, cond: bool) -> void:
	if not cond:
		print("ui_2d_editor_test:FAIL at ", name)
		_failed = true
