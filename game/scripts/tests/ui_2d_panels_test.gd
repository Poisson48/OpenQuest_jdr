extends SceneTree

## Test headless des PANNEAUX DU DOCK DROIT 2D (charte docs/UI_2D_CHARTE.md §5/§8).
##
## Vérifie la refonte visuelle et la non-régression des cinq panneaux partagés :
## - Inspecteur : empty state, en-tête typé, cartes de section, sections d'un
##   lieu (Interaction, pastille de résumé) et d'un token, OptionButton metadata ;
## - Calques : recherche + icône, compteur, cartes de calque, lignes typées,
##   barre d'accent or sur la sélection, empty state de recherche ;
## - Historique : boutons undo/redo en IconButton, entrée courante surlignée,
##   empty state autonome, raccourcis en pastilles ;
## - Carte/Réglages : cartes, boutons à icône, pastille de statut du fond,
##   aperçu miniature après import, dialogue prompt IA stylé ;
## - Biblio : tuiles en pastilles de couleur, marqueurs à icône Lucide, décors
##   en vignettes, empty states, imports/API conservés.
##
## Commande :
##   godot --headless --path game --user-data-dir .test_userdata_ui \
##     --script res://scripts/tests/ui_2d_panels_test.gd

const IMAGE_SOURCE := "res://assets/maps/place_du_marche.png"

var DocScript: GDScript
var _md = null
var _failed: bool = false
var _checks: int = 0
var _map_id: String = ""

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var md = get_root().get_node("MapData")
	_md = md
	DocScript = load("res://scripts/maps/editor/map_edit_document.gd")
	var illustrated: Dictionary = md.create_illustrated_map("Panneaux UI 2D", "general", "local")
	_map_id = str(illustrated.get("id", ""))
	_assert("map_created", not _map_id.is_empty())

	var editor: Control = load("res://scenes/map_viewer/simple_editor.tscn").instantiate()
	get_root().add_child(editor)
	editor.size = Vector2(1280, 800)
	await process_frame
	editor.load_map(illustrated)
	await process_frame

	_test_dock(editor)
	await _test_inspector(editor)
	await _test_outliner(editor)
	await _test_history(editor)
	await _test_settings(editor)
	await _test_library(editor)
	await _test_standalone_panels()

	md.delete_map(_map_id)
	editor.queue_free()
	await process_frame

	if _failed:
		print("ui_2d_panels_test:FAIL (", _checks, " checks)")
		quit(1)
		return
	print("ui_2d_panels_test:PASS (", _checks, " checks)")
	quit(0)

# ===========================================================================
# Dock
# ===========================================================================

func _test_dock(editor: Control) -> void:
	var tabs: TabContainer = editor._right_tabs
	_assert("dock_tabs_type", tabs is TabContainer)
	_assert("dock_tabs_count", tabs.get_tab_count() == 5)
	# editor-2d passe les onglets en icônes seules : les titres peuvent être
	# vides, l'ordre est porté par les noms de nœuds enfants.
	var expected := ["Inspecteur", "Calques", "Carte", "Biblio", "Historique"]
	for i in range(mini(tabs.get_tab_count(), expected.size())):
		_assert("dock_tab_%d" % i, str(tabs.get_child(i).name) == str(expected[i]))
		_assert("dock_tab_%d_tooltip" % i, not tabs.get_tab_tooltip(i).is_empty())
	_assert("dock_panel_inspector", editor._inspector != null and editor._inspector is VBoxContainer)
	_assert("dock_panel_outliner", editor._outliner != null and editor._outliner is VBoxContainer)
	_assert("dock_panel_settings", editor._settings != null and editor._settings is VBoxContainer)
	_assert("dock_panel_library", editor._library != null and editor._library is VBoxContainer)
	_assert("dock_panel_history", editor._history != null and editor._history is VBoxContainer)
	# En-têtes internes (lisibilité quand l'onglet n'affiche que son icône).
	_assert("dock_header_outliner", _find_label_exact(editor._outliner, "CALQUES") != null)
	_assert("dock_header_library", _find_label_exact(editor._library, "BIBLIOTHÈQUE") != null)
	_assert("dock_header_history", _find_label_exact(editor._history, "HISTORIQUE") != null)

# ===========================================================================
# Inspecteur
# ===========================================================================

func _test_inspector(editor: Control) -> void:
	var inspector: Control = editor._inspector
	editor.doc.clear_selection()
	inspector.rebuild()
	await process_frame
	_assert("inspector_empty_title", _find_label_containing(inspector, "Aucune sélection") != null)
	_assert("inspector_empty_icon", _find_texture_rect(inspector) != null)
	_assert("inspector_shortcuts_card", _count_variation(inspector, &"CardPanel") >= 2)

	# Lieu : cartes de section, en-tête, pastille, OptionButton metadata.
	var area_id: String = editor.doc.add_element({
		"x": 3.0, "y": 3.0, "w": 3.0, "h": 2.0, "shape": "rect",
		"label": "Place du Marché", "category": "poi",
	}, DocScript.KIND_AREA, "Lieu test")
	editor.doc.select_only(area_id)
	inspector.rebuild()
	await process_frame
	_assert("inspector_area_header_kind", _find_label_exact(inspector, "LIEU") != null)
	_assert("inspector_area_header_label", _find_label_exact(inspector, "Place du Marché") != null)
	_assert("inspector_area_cards", _count_variation(inspector, &"CardPanel") >= 5)
	_assert("inspector_area_eyebrows", _count_variation(inspector, &"EyebrowLabel") >= 5)
	_assert("inspector_area_heading_identity", _find_label_exact(inspector, "Identité") != null)
	_assert("inspector_area_heading_transform", _find_label_exact(inspector, "Position & taille") != null)
	_assert("inspector_area_heading_interaction", _find_label_exact(inspector, "Interaction") != null)
	_assert("inspector_area_heading_childmap", _find_label_exact(inspector, "Carte de ce lieu") != null)
	_assert("inspector_area_heading_links", _find_label_exact(inspector, "Liens") != null)
	_assert("inspector_area_pill_none", _find_label_exact(inspector, "Aucune") != null)
	_assert("inspector_interaction_message_meta",
		_find_option_with_metadata(inspector, "message") != null)
	_assert("inspector_interaction_effect_meta",
		_find_option_with_metadata(inspector, "effect") != null)
	_assert("inspector_category_meta", _find_option_with_metadata(inspector, "poi") != null)
	_assert("inspector_field_label", _count_variation(inspector, &"FieldLabel") >= 3)

	# Interaction renseignée : la pastille de résumé change de ton.
	var interaction = load("res://scripts/maps/map_interaction.gd")
	inspector._apply({
		"interactionType": interaction.TYPE_MESSAGE,
		"interactionText": "Bienvenue sur la place.",
		"interactionSpeaker": "Gardien",
	}, "Interaction")
	inspector.rebuild()
	await process_frame
	_assert("inspector_pill_message", _find_label_exact(inspector, "Message") != null)
	_assert("inspector_message_field", _find_label_exact(inspector, "Orateur") != null)

	# Token : section Token + sélecteur PNJ/PJ (metadata « member »).
	var token_id: String = editor.doc.add_element({
		"x": 6.0, "y": 2.0, "label": "Lyse", "tokenKind": "member", "role": "Rôdeuse",
	}, DocScript.KIND_TOKEN, "Token test")
	editor.doc.select_only(token_id)
	inspector.rebuild()
	await process_frame
	_assert("inspector_token_heading", _find_label_exact(inspector, "Token") != null)
	_assert("inspector_token_meta_member", _find_option_with_metadata(inspector, "member") != null)
	_assert("inspector_token_kind_meta_npc", _find_option_with_metadata(inspector, "npc") != null)

	# Sélection multiple : en-tête dédié.
	editor.doc.set_selection([area_id, token_id])
	inspector.rebuild()
	await process_frame
	_assert("inspector_multi_eyebrow", _find_label_exact(inspector, "SÉLECTION MULTIPLE") != null)
	_assert("inspector_multi_heading", _find_label_exact(inspector, "Appliquer à toute la sélection") != null)

	editor.doc.clear_selection()
	inspector.rebuild()
	await process_frame

# ===========================================================================
# Calques
# ===========================================================================

func _test_outliner(editor: Control) -> void:
	var outliner: Control = editor._outliner
	outliner.rebuild()
	await process_frame
	_assert("outliner_search", outliner.get_node_or_null("%Search") != null)
	_assert("outliner_search_icon", _find_texture_rect(outliner.get_node("%Search").get_parent()) != null)
	_assert("outliner_counter", outliner.get_node("%LblCounter").text.contains("élément"))
	_assert("outliner_layer_cards", _count_variation(outliner, &"CardPanel") >= 2)
	_assert("outliner_element_buttons", _find_button_containing(outliner, "Place du Marché") != null)
	_assert("outliner_token_button", _find_button_containing(outliner, "Lyse") != null)
	_assert("outliner_add_layer_button", outliner.get_node_or_null("%BtnAddLayer") != null)

	# Sélection : barre d'accent or dans la carte de calque.
	var area_ids: Array = editor.doc.element_ids()
	var area_id := ""
	for id_variant in area_ids:
		if str(editor.doc.get_element(str(id_variant)).get("label", "")) == "Place du Marché":
			area_id = str(id_variant)
	_assert("outliner_area_found", not area_id.is_empty())
	if not area_id.is_empty():
		editor.doc.select_only(area_id)
		outliner.rebuild()
		await process_frame
		_assert("outliner_selection_accent", _find_panel_with_gold_border(outliner) != null)

	# Filtre : empty state dédié.
	outliner.get_node("%Search").text_changed.emit("zzz-introuvable")
	await process_frame
	_assert("outliner_filter_empty", _find_label_containing(outliner, "Aucun résultat") != null)
	outliner.get_node("%Search").text_changed.emit("")
	await process_frame
	_assert("outliner_filter_reset", _find_label_containing(outliner, "Aucun résultat") == null)

# ===========================================================================
# Historique
# ===========================================================================

func _test_history(editor: Control) -> void:
	var history: Control = editor._history
	_assert("history_list_node", history.history_list != null)
	var undo_btn := history.get_node("%BtnUndo") as Button
	var redo_btn := history.get_node("%BtnRedo") as Button
	_assert("history_undo_icon_button", undo_btn.theme_type_variation == &"IconButton" and undo_btn.icon != null)
	_assert("history_redo_icon_button", redo_btn.theme_type_variation == &"IconButton" and redo_btn.icon != null)
	_assert("history_shortcuts", history.get_node("%ShortcutsHost").get_child_count() >= 5)

	# Une action crée une entrée : l'entrée courante est surlignée or.
	editor.doc.modify_selection({"locked": true}, "Verrou test")
	editor._refresh_panels()
	await process_frame
	await process_frame
	_assert("history_entries", history.history_list.get_child_count() >= 1)
	var current := _first_history_label(history.history_list)
	_assert("history_current_highlight", current != null \
		and _stylebox_border_left(current) >= 3 \
		and _stylebox_border_color_is_gold(current))
	var other := _second_history_label(history.history_list)
	if other != null:
		_assert("history_other_flat", _stylebox_border_left(other) == 0)

# ===========================================================================
# Réglages
# ===========================================================================

func _test_settings(editor: Control) -> void:
	var settings: Control = editor._settings
	_assert("settings_cards", _count_variation(settings, &"CardPanel") >= 3)
	var import_btn := settings.get_node("%BtnBgImport") as Button
	_assert("settings_import_label", import_btn.text.contains("Importer un fond"))
	_assert("settings_import_icon", import_btn.icon != null)
	_assert("settings_import_accent", import_btn.theme_type_variation == &"AccentButton")
	var prompt_btn := settings.get_node("%BtnBgPrompt") as Button
	_assert("settings_prompt_label", prompt_btn.text.contains("Comment générer"))
	_assert("settings_prompt_icon", prompt_btn.icon != null)
	_assert("settings_remove_icon", (settings.get_node("%BtnBgRemove") as Button).icon != null)

	var status_lbl := settings.get_node("%LblBgStatus") as Label
	_assert("settings_status_label", status_lbl != null and not status_lbl.text.is_empty())
	_assert("settings_status_pill", settings.get_node_or_null("%BgStatusPill") != null \
		and settings.get_node("%BgStatusPill").get_theme_stylebox(&"panel") != null)
	_assert("settings_world_spin", settings.get_node_or_null("%SpinWidth") != null)
	_assert("settings_measure", settings.get_node_or_null("%SpinMeasure") != null)
	_assert("settings_fog_buttons", settings.get_node_or_null("%BtnFogHide") != null \
		and settings.get_node_or_null("%BtnFogReveal") != null)

	# Import réel : vignette cadrée + pastille « success ».
	var dest: String = editor.import_background_from_path(IMAGE_SOURCE)
	await process_frame
	_assert("settings_import_dest", not dest.is_empty())
	_assert("settings_status_updated", status_lbl.text.contains("px/case"))
	var preview := settings.get_node("%BgPreview") as TextureRect
	var preview_frame := settings.get_node("%BgPreviewFrame") as Control
	_assert("settings_preview_visible", preview_frame.visible and preview.texture != null)
	_assert("settings_preview_frame_style",
		preview_frame.get_theme_stylebox(&"panel") is StyleBoxFlat)
	_assert("settings_status_pill_success", _pill_is_success(settings.get_node("%BgStatusPill")))
	_assert("settings_sync_pixels", settings.background_cell_pixels() == editor.doc.map_data.get("cellPixels", -1))
	_assert("settings_api_prompt", not settings.build_prompt().is_empty())

	# Dialogue prompt IA : contenu scrollable pleine largeur, footer toujours
	# visible, taille bornée (min(760, w-80) × min(620, h-200)), position clampée.
	var size_1024: Vector2i = settings.prompt_dialog_size(Vector2(1024, 700))
	var size_1600: Vector2i = settings.prompt_dialog_size(Vector2(1600, 900))
	_assert("settings_dialog_size_1024",
		size_1024.x <= 760 and size_1024.y <= 500 \
		and size_1024.x <= 1024 - 80 and size_1024.y <= 700 - 200)
	_assert("settings_dialog_size_900",
		size_1600.x <= 760 and size_1600.y <= 620 \
		and size_1600.x <= 1600 - 80 and size_1600.y <= 900 - 200)
	var pos_1024: Vector2i = settings.prompt_dialog_position(Vector2(1024, 700), size_1024)
	var pos_1600: Vector2i = settings.prompt_dialog_position(Vector2(1600, 900), size_1600)
	_assert("settings_dialog_pos_1024", pos_1024.y >= 72 and pos_1024.x >= 24 \
		and pos_1024.y + size_1024.y <= 700 - 24 and pos_1024.x + size_1024.x <= 1024 - 24)
	_assert("settings_dialog_pos_1600", pos_1600.y >= 72 and pos_1600.x >= 24 \
		and pos_1600.y + size_1600.y <= 900 - 24 and pos_1600.x + size_1600.x <= 1600 - 24)
	var dialog: AcceptDialog = settings._ensure_prompt_dialog()
	await process_frame
	_assert("settings_dialog_type", dialog is AcceptDialog)
	_assert("settings_dialog_panel", dialog.get_theme_stylebox(&"panel") != null)
	_assert("settings_dialog_ok_accent",
		dialog.get_ok_button() != null and dialog.get_ok_button().theme_type_variation == &"AccentButton")
	_assert("settings_dialog_sections", _count_variation(dialog, &"EyebrowLabel") >= 2)
	_assert("settings_dialog_prompt_filled", settings.prompt_text().contains("Panneaux UI 2D"))
	var scroll := _find_scroll_container(dialog)
	_assert("settings_dialog_scroll", scroll != null \
		and scroll.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED \
		and scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED)
	var copy_btn := _find_button_containing(dialog, "Copier le prompt")
	_assert("settings_dialog_copy_button", copy_btn != null)
	_assert("settings_dialog_footer_outside_scroll",
		copy_btn != null and scroll != null and not _is_descendant_of(copy_btn, scroll))

	# Ouverture réelle (headless) : pas de débordement horizontal du contenu,
	# position sous le header (y ≥ 72), voile dim dans la scène de l'éditeur.
	settings.open_prompt_dialog()
	await process_frame
	await process_frame
	_assert("settings_dialog_popup_visible", dialog.visible)
	_assert("settings_dialog_popup_bounded", dialog.size.x <= 760 and dialog.size.y <= 620)
	_assert("settings_dialog_popup_below_header", dialog.position.y >= 72)
	var prompt_width: float = settings._prompt_edit.size.x
	var style_width: float = settings._style_edit.size.x
	var scroll_width: float = scroll.size.x
	_assert("settings_dialog_no_horizontal_overflow",
		prompt_width <= scroll_width + 1.0 and style_width <= scroll_width + 1.0)
	# Largeur minimale naturelle du contenu ≤ largeur utile du dialogue 1024.
	var content_root := scroll.get_parent() as Control
	_assert("settings_dialog_content_fits_1024",
		content_root != null and content_root.get_combined_minimum_size().x <= size_1024.x - 40)
	_assert("settings_dialog_prompt_wraps",
		settings._prompt_edit.wrap_mode == TextEdit.LINE_WRAPPING_BOUNDARY)
	var dim := settings._prompt_dim as ColorRect
	_assert("settings_dialog_dim", dim != null and dim.visible)
	_assert("settings_dialog_dim_in_editor",
		dim != null and _is_descendant_of(dim, editor))
	_assert("settings_dialog_dim_z_order", dim != null and dim.get_parent() != null \
		and dim.get_index() == dim.get_parent().get_child_count() - 1)
	_assert("settings_dialog_dim_style", dim != null \
		and dim.mouse_filter == Control.MOUSE_FILTER_STOP \
		and is_equal_approx(dim.color.a, 0.55) and is_equal_approx(dim.color.r, 0.04))
	_assert("settings_dialog_feedback_visible", settings.copy_prompt().contains("Panneaux UI 2D"))
	_assert("settings_dialog_feedback_text", settings._prompt_status.text.contains("copié"))
	_assert("settings_dialog_feedback_not_truncated", not settings._prompt_status.text.is_empty())
	dialog.hide()
	await process_frame
	_assert("settings_dialog_dim_hidden", dim != null and not dim.visible)

	# Remise à l'état tuiles : pastille neutre.
	editor.remove_background()
	await process_frame
	_assert("settings_status_reset", status_lbl.text.begins_with("Aucun fond"))

# ===========================================================================
# Bibliothèque
# ===========================================================================

func _test_library(editor: Control) -> void:
	var library: Control = editor._library
	var map_data: Dictionary = editor.doc.map_data

	library.rebuild_tiles(map_data, "")
	await process_frame
	var palette: Dictionary = _md.get_tile_palette(map_data)
	var tile_buttons := _buttons_in(library.get_node("%TileBox"))
	_assert("library_tiles_built", tile_buttons.size() == palette.size() and palette.size() > 0)
	var tile_btn := tile_buttons[0] as Button if not tile_buttons.is_empty() else null
	if tile_btn != null:
		var style := tile_btn.get_theme_stylebox(&"normal")
		_assert("library_tile_style", style is StyleBoxFlat)
		_assert("library_tile_color", _tile_button_color_matches(map_data, tile_btn))

	library.rebuild_markers(map_data, "")
	await process_frame
	var marker_types: Array = _md.get_editor_marker_types(map_data)
	var marker_buttons := _buttons_in(library.get_node("%MarkerBox"))
	_assert("library_markers_built", marker_buttons.size() == marker_types.size())
	for marker_variant in marker_buttons:
		var marker_btn := marker_variant as Button
		_assert("library_marker_icon", marker_btn.icon != null)
		_assert("library_marker_no_emoji", not marker_btn.text.contains("📍") and not marker_btn.text.is_empty())

	library.rebuild_props()
	await process_frame
	var prop_grid := library.get_node("%PropGrid")
	var prop_empty := library.get_node("%PropEmptyHost")
	var prop_buttons := _buttons_in(prop_grid)
	if prop_buttons.is_empty():
		_assert("library_props_empty_state",
			_find_label_containing(prop_empty, "Aucun décor") != null)
	else:
		_assert("library_props_thumb", (prop_buttons[0] as Button).icon != null)
		_assert("library_props_name", not (prop_buttons[0] as Button).text.is_empty())

	library.rebuild_templates()
	await process_frame
	var template_list := library.get_node("%TemplateList")
	_assert("library_templates_rebuilt", template_list.get_child_count() >= 1)
	_assert("library_import_button_kept", library.get_node_or_null("%BtnImportProps") != null)
	_assert("library_import_hint_kept", library.get_node_or_null("%LblImportHint") != null)
	_assert("library_size_spin_kept", library.get_node_or_null("%PropImportSize") != null)
	_assert("library_category_tabs", _buttons_in(library.get_node("%PropCategoryRow")).size() >= 6)

# ===========================================================================
# Panneaux autonomes (empty states + structure)
# ===========================================================================

func _test_standalone_panels() -> void:
	var history: Control = load("res://scenes/map_editor/panels/history.tscn").instantiate()
	get_root().add_child(history)
	await process_frame
	await process_frame
	_assert("history_empty_state", _find_label_containing(history, "Aucun historique") != null)
	_assert("history_cards", _count_variation(history, &"CardPanel") >= 2)
	history.queue_free()
	await process_frame

	var outliner: Control = load("res://scenes/map_editor/panels/outliner.tscn").instantiate()
	get_root().add_child(outliner)
	await process_frame
	_assert("outliner_empty_state", _find_label_containing(outliner, "Aucun document") != null)
	outliner.queue_free()
	await process_frame

	var inspector: Control = load("res://scenes/map_editor/panels/inspector.tscn").instantiate()
	get_root().add_child(inspector)
	await process_frame
	inspector.rebuild()
	await process_frame
	_assert("inspector_empty_state_standalone",
		_find_label_containing(inspector, "Aucune sélection") != null)
	inspector.queue_free()
	await process_frame

# ===========================================================================
# Utilitaires
# ===========================================================================

func _buttons_in(root: Node) -> Array:
	var out: Array = []
	for child in root.get_children():
		if child is Button:
			out.append(child)
	return out

func _count_variation(root: Node, variation: StringName) -> int:
	var count := 0
	for child in root.get_children():
		if child is Control and (child as Control).theme_type_variation == variation:
			count += 1
		count += _count_variation(child, variation)
	return count

func _find_label_containing(root: Node, text: String) -> Label:
	if root == null:
		return null
	for child in root.get_children():
		if child is Label and (child as Label).text.contains(text):
			return child as Label
		var found := _find_label_containing(child, text)
		if found != null:
			return found
	return null

func _find_label_exact(root: Node, text: String) -> Label:
	if root == null:
		return null
	for child in root.get_children():
		if child is Label and (child as Label).text == text:
			return child as Label
		var found := _find_label_exact(child, text)
		if found != null:
			return found
	return null

func _find_texture_rect(root: Node) -> TextureRect:
	if root == null:
		return null
	for child in root.get_children():
		if child is TextureRect:
			return child as TextureRect
		var found := _find_texture_rect(child)
		if found != null:
			return found
	return null

func _find_scroll_container(root: Node) -> ScrollContainer:
	if root == null:
		return null
	for child in root.get_children():
		if child is ScrollContainer:
			return child as ScrollContainer
		var found := _find_scroll_container(child)
		if found != null:
			return found
	return null

func _is_descendant_of(node: Node, ancestor: Node) -> bool:
	var current := node.get_parent()
	while current != null:
		if current == ancestor:
			return true
		current = current.get_parent()
	return false

func _find_option_with_metadata(root: Node, metadata: String) -> OptionButton:
	if root == null:
		return null
	for child in root.get_children():
		if child is OptionButton:
			var option := child as OptionButton
			for i in range(option.item_count):
				if str(option.get_item_metadata(i)) == metadata:
					return option
		var found := _find_option_with_metadata(child, metadata)
		if found != null:
			return found
	return null

func _find_button_containing(root: Node, text: String) -> Button:
	if root == null:
		return null
	for child in root.get_children():
		if child is Button and (child as Button).text.contains(text):
			return child as Button
		var found := _find_button_containing(child, text)
		if found != null:
			return found
	return null

## Panneau de ligne sélectionnée : liseré or 3 px à gauche.
func _find_panel_with_gold_border(root: Node) -> PanelContainer:
	if root == null:
		return null
	for child in root.get_children():
		if child is PanelContainer:
			var panel := child as PanelContainer
			var style = panel.get_theme_stylebox(&"panel")
			if style is StyleBoxFlat:
				var flat := style as StyleBoxFlat
				if flat.border_width_left >= 3 and flat.border_color.is_equal_approx(UiStyle2D.GOLD):
					return panel
		var found := _find_panel_with_gold_border(child)
		if found != null:
			return found
	return null

func _first_history_label(list: Node) -> Label:
	for child in list.get_children():
		if child is Label:
			return child as Label
	return null

func _second_history_label(list: Node) -> Label:
	var seen := 0
	for child in list.get_children():
		if child is Label:
			if seen == 1:
				return child as Label
			seen += 1
	return null

func _stylebox_border_left(label: Label) -> int:
	var style = label.get_theme_stylebox(&"normal")
	if style is StyleBoxFlat:
		return (style as StyleBoxFlat).border_width_left
	return 0

func _stylebox_border_color_is_gold(label: Label) -> bool:
	var style = label.get_theme_stylebox(&"normal")
	if style is StyleBoxFlat:
		var color := (style as StyleBoxFlat).border_color
		return is_equal_approx(color.r, UiStyle2D.GOLD.r) \
			and is_equal_approx(color.g, UiStyle2D.GOLD.g) \
			and is_equal_approx(color.b, UiStyle2D.GOLD.b)
	return false

func _pill_is_success(pill: PanelContainer) -> bool:
	var style = pill.get_theme_stylebox(&"panel")
	if style is StyleBoxFlat:
		var color := (style as StyleBoxFlat).border_color
		return is_equal_approx(color.r, UiStyle2D.SUCCESS.r) \
			and is_equal_approx(color.g, UiStyle2D.SUCCESS.g) \
			and is_equal_approx(color.b, UiStyle2D.SUCCESS.b)
	return false

func _tile_button_color_matches(map_data: Dictionary, btn: Button) -> bool:
	var style = btn.get_theme_stylebox(&"normal")
	if not style is StyleBoxFlat:
		return false
	var palette: Dictionary = _md.get_tile_palette(map_data)
	for tile_id in palette.keys():
		var def: Dictionary = palette[tile_id]
		if str(def.get("label", tile_id)) == btn.text:
			return (style as StyleBoxFlat).bg_color.is_equal_approx(
				_md.get_tile_color(map_data, str(tile_id)))
	return false

func _assert(name: String, condition: bool) -> void:
	_checks += 1
	if condition:
		return
	_failed = true
	print("ui_2d_panels_test:FAIL at ", name)
