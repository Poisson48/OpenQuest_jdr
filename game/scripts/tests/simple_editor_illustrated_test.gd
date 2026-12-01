extends SceneTree

## Éditeur 2D illustré (fond généré par IA + lieux interactifs) :
## import du fond, réglages pixels/case + grille, création des trois formes de
## lieux, section « Interaction » de l'inspecteur, round-trip du document,
## undo/redo, factory du Hub et ouverture directe sur la section Fond.
##
## Non-régression assurée par les tests existants (simple_map_editor_test,
## map_editor_test, map_areas_test, simple_map_io_test) lancés séparément.

const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")
const InteractionScript := preload("res://scripts/maps/map_interaction.gd")
const IMAGE_SOURCE := "res://assets/maps/place_du_marche.png"
const MISSING_IMAGE := "res://assets/maps/absent_illustration.png"

## Chargés à l'exécution : en mode `--script`, les autoloads (MapData) ne sont
## pas des identifiants globaux au moment de la compilation.
var DocScript: GDScript

var _failed: bool = false
var _map_ids: Array = []

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var md = get_root().get_node("MapData")
	DocScript = load("res://scripts/maps/editor/map_edit_document.gd")

	_test_document_polygon(md)
	await _test_editor_illustrated(md)
	_test_hub_factory(md)
	await _test_hub_button()
	await _test_viewer_opens_background_section(md)
	_cleanup(md)

	if _failed:
		quit(1)
		return
	print("simple_editor_illustrated_test:PASS")
	quit(0)

# ===========================================================================
# Document : polygones, boîte englobante, déplacement, round-trip, undo/redo
# ===========================================================================

func _test_document_polygon(md) -> void:
	var blank: Dictionary = md.create_blank_map("Doc polygone", "general", "local")
	_track(str(blank.get("id", "")))
	var doc: Variant = DocScript.new()
	doc.load_map(blank)

	var points := [
		{"x": 1.5, "y": 1.5},
		{"x": 4.5, "y": 1.5},
		{"x": 4.5, "y": 4.5},
		{"x": 1.5, "y": 4.5},
	]
	var area_id: String = doc.add_element({
		"shape": "polygon", "points": points,
		"label": "Place", "category": "poi",
	}, DocScript.KIND_AREA, "Lieu polygone")
	_assert("doc_poly_added", not area_id.is_empty())
	var elem: Dictionary = doc.get_element(area_id)
	_assert("doc_poly_points", (elem.get("points", []) as Array).size() == 4)
	# x/y = centre de la bbox, w/h = étendue (3×3 cases).
	_assert("doc_poly_center_x", is_equal_approx(float(elem.get("x", 0)), 3.0))
	_assert("doc_poly_center_y", is_equal_approx(float(elem.get("y", 0)), 3.0))
	_assert("doc_poly_w", is_equal_approx(float(elem.get("w", 0)), 3.0))
	_assert("doc_poly_h", is_equal_approx(float(elem.get("h", 0)), 3.0))
	_assert("doc_poly_inside", DocScript.element_contains(elem, 3.0, 3.0))
	_assert("doc_poly_outside", not DocScript.element_contains(elem, 0.6, 0.6))
	_assert("doc_poly_hit", doc.hit_element_at(2.0, 2.0) == area_id)

	# Les bornes locales sont alignées sur MapData.polygon_bounds.
	var local_bounds: Rect2 = DocScript.polygon_bounds(points)
	var map_bounds: Rect2 = md.polygon_bounds(points)
	_assert("doc_poly_bounds_match", local_bounds.position.is_equal_approx(map_bounds.position) \
		and local_bounds.size.is_equal_approx(map_bounds.size))
	_assert("doc_poly_contains_match",
		DocScript.polygon_contains(points, 3.0, 3.0) == md.polygon_contains(points, 3.0, 3.0))

	# Déplacer le centre translate aussi les sommets (hit-test cohérent).
	doc.move_elements_by([area_id], 2.0, 1.0, "Déplacement")
	var moved: Dictionary = doc.get_element(area_id)
	_assert("doc_poly_moved_center", is_equal_approx(float(moved.get("x", 0)), 5.0) \
		and is_equal_approx(float(moved.get("y", 0)), 4.0))
	_assert("doc_poly_moved_points", is_equal_approx(
		float((moved.get("points", []) as Array)[0].get("x", 0)), 3.5))
	_assert("doc_poly_moved_hit", DocScript.element_contains(moved, 5.0, 5.0))
	_assert("doc_poly_old_hit_gone", not DocScript.element_contains(moved, 2.0, 2.0))

	# Undo / redo du déplacement.
	doc.undo()
	_assert("doc_poly_undo", is_equal_approx(float(doc.get_element(area_id).get("x", 0)), 3.0))
	doc.redo()
	_assert("doc_poly_redo", is_equal_approx(float(doc.get_element(area_id).get("x", 0)), 5.0))

	# Champs d'interaction à clés plates : survivent au round-trip.
	doc.modify_element(area_id, {
		"interactionType": "effect",
		"interactionEffect": "reveal_fog",
		"interactionData": {"radius": 4, "dice": "1d20", "objectLabel": "",
			"objectText": "", "objectImage": ""},
	}, "Interaction")
	var snapshot: Dictionary = doc.to_map_data()
	var reloaded: Variant = DocScript.new()
	reloaded.load_map(snapshot)
	var round_elem: Dictionary = reloaded.get_element(area_id)
	_assert("doc_poly_roundtrip_points", (round_elem.get("points", []) as Array).size() == 4)
	_assert("doc_poly_roundtrip_shape", str(round_elem.get("shape", "")) == "polygon")
	_assert("doc_poly_roundtrip_type", str(round_elem.get("interactionType", "")) == "effect")
	_assert("doc_poly_roundtrip_radius",
		int((round_elem.get("interactionData", {}) as Dictionary).get("radius", 0)) == 4)
	_assert("doc_poly_roundtrip_active", md.area_interaction_active(round_elem))

	# La copie (presse-papiers) translate les sommets et garde la forme.
	doc.clear_selection()
	doc.select_only(area_id)
	doc.copy_selection()
	var pasted: Array = doc.paste()
	_assert("doc_poly_paste_one", pasted.size() == 1)
	var pasted_elem: Dictionary = doc.get_element(str(pasted[0]))
	_assert("doc_poly_paste_shape", str(pasted_elem.get("shape", "")) == "polygon")
	_assert("doc_poly_paste_offset", is_equal_approx(float(pasted_elem.get("x", 0)), 6.0))

# ===========================================================================
# Éditeur réel : import, réglages, formes, inspecteur
# ===========================================================================

func _test_editor_illustrated(md) -> void:
	var illustrated: Dictionary = md.create_illustrated_map("Carte illustrée éditeur", "general", "local")
	_track(str(illustrated.get("id", "")))
	var map_id := str(illustrated.get("id", ""))
	_assert("factory_map_nonempty", not map_id.is_empty())
	_assert("factory_illustrated", md.is_illustrated_simple(illustrated))
	_assert("factory_render_simple", md.get_render_mode(illustrated) == md.RENDER_MODE_SIMPLE)

	var editor: Control = load("res://scenes/map_viewer/simple_editor.tscn").instantiate()
	get_root().add_child(editor)
	editor.size = Vector2(1280, 800)
	await process_frame
	editor.load_map(illustrated)
	await process_frame
	_assert("ui_settings", editor._settings != null)
	# Carte illustrée neuve : pas d'image encore, mais prête à en recevoir une.
	_assert("ui_bg_status_empty",
		editor._settings.background_status_text().begins_with("Fond illustré prêt"))
	_assert("ui_bg_remove_enabled", not _settings_button(editor, "%BtnBgRemove").disabled)
	_assert("ui_cell_pixels_default", editor._settings.background_cell_pixels() == 70)
	_assert("ui_show_grid_default", not editor._settings.show_grid())
	_assert("ui_settings_section_buttons",
		editor._settings.get_node("%BtnBgImport").text.contains("Importer un fond") \
		and editor._settings.get_node("%BtnBgPrompt").text.contains("Comment générer"))

	# Prompt IA pré-rempli depuis le titre + le roster, copiable.
	var prompt: String = editor._settings.build_prompt()
	_assert("prompt_has_title", prompt.contains("Carte illustrée éditeur"))
	_assert("prompt_has_rules", prompt.contains("Aucun texte") and prompt.contains("grille"))
	_assert("prompt_copy", editor._settings.copy_prompt().contains("Carte illustrée éditeur"))

	# Ouverture directe de la section Fond (bouton Hub).
	editor.open_settings_section("background")
	_assert("ui_open_background_section", editor._right_tabs.current_tab == 2)

	# Dialogue d'import configuré (sans l'ouvrir : natif en headless).
	var dialog: FileDialog = editor._ensure_background_import_dialog()
	_assert("ui_import_dialog", dialog.file_mode == FileDialog.FILE_MODE_OPEN_FILE \
		and dialog.filters.size() > 0)

	# Erreur claire sur un chemin invalide.
	_assert("import_missing_empty", editor.import_background_from_path(MISSING_IMAGE).is_empty())
	_assert("import_missing_error", editor.last_io_error().contains("introuvable"))
	_assert("import_missing_status", editor._status_lbl.text.contains("introuvable"))

	# Import réel : copie dans user://, grille déduite, UI à jour.
	var dest: String = editor.import_background_from_path(IMAGE_SOURCE)
	_assert("import_dest_nonempty", not dest.is_empty())
	_assert("import_dest_exists", FileAccess.file_exists(dest))
	_assert("import_no_error", editor.last_io_error().is_empty())
	var stored: Dictionary = md.get_by_id(map_id)
	_assert("import_illustrated", md.is_illustrated_simple(stored))
	_assert("import_path", md.get_simple_background_path(stored) == dest)
	_assert("import_cell_pixels", int(stored.get("cellPixels", 0)) == 70)
	_assert("import_grid_size", int((stored.get("grid", {}) as Dictionary).get("size", 0)) == 70)
	_assert("import_dims", int(stored.get("width", 0)) > 0 and int(stored.get("height", 0)) > 0)
	_assert("import_doc_ground", str(editor.doc.map_data.get("groundMode", "")) == "illustrated")
	_assert("import_status_dims", editor._status_lbl.text.contains("px") \
		and editor._status_lbl.text.contains("cases"))
	_assert("import_settings_status",
		editor._settings.background_status_text().contains("-ia.png") \
		and editor._settings.background_status_text().contains("px/case"))
	_assert("import_remove_enabled", not _settings_button(editor, "%BtnBgRemove").disabled)
	_assert("import_clean", not editor.has_unsaved_changes())

	# Pixels par case + grille : document, UI, persistance MapData.
	editor.set_background_options(90, true)
	_assert("options_cell_pixels", int(editor.doc.map_data.get("cellPixels", 0)) == 90)
	_assert("options_grid_size",
		int((editor.doc.map_data.get("grid", {}) as Dictionary).get("size", 0)) == 90)
	_assert("options_show_grid", bool(editor.doc.map_data.get("showGrid", false)))
	_assert("options_ui_spin", editor._settings.background_cell_pixels() == 90)
	_assert("options_ui_check", editor._settings.show_grid())
	editor.save_now()
	var saved: Dictionary = md.get_by_id(map_id)
	_assert("options_persist_pixels", int(saved.get("cellPixels", 0)) == 90)
	_assert("options_persist_grid", bool(saved.get("showGrid", false)))
	editor.set_background_options(70, false)
	_assert("options_toggle_back", not editor._settings.show_grid())

	# Retrait du fond : retour aux tuiles.
	editor.remove_background()
	_assert("remove_not_illustrated", not md.is_illustrated_simple(md.get_by_id(map_id)))
	_assert("remove_status_empty",
		editor._settings.background_status_text().begins_with("Aucun fond"))
	_assert("remove_remove_disabled", _settings_button(editor, "%BtnBgRemove").disabled)

	# --- Lieux : rectangle, cercle, polygone -------------------------------
	var doc: Variant = editor.doc
	# Clic souris réel : les outils « au clic » posent bien un élément (le canal
	# `cell_clicked` d'InteractiveMap est actif aussi hors session).
	editor._set_tool(ToolsScript.TOKEN)
	editor._token_kind = "npc"
	editor._token_label = "Garde"
	editor._token_role = "Garde"
	var tokens_before: int = doc.count_of_kind(DocScript.KIND_TOKEN)
	_click_imap_cell(editor, 3, 2)
	await process_frame
	_assert("ui_mouse_place_token", doc.count_of_kind(DocScript.KIND_TOKEN) == tokens_before + 1)

	editor._area_label = "Place du Marché"
	editor._area_category = "poi"
	editor._set_tool(ToolsScript.AREA)
	editor.set_area_shape("rect")
	editor._create_area(Vector2i(2, 2), Vector2i(4, 3))
	var rect_area: Dictionary = _last_area(doc)
	_assert("area_rect_created", not rect_area.is_empty())
	_assert("area_rect_shape", str(rect_area.get("shape", "")) == "rect")
	_assert("area_rect_center", is_equal_approx(float(rect_area.get("x", 0)), 3.5) \
		and is_equal_approx(float(rect_area.get("y", 0)), 3.0))
	_assert("area_rect_size", is_equal_approx(float(rect_area.get("w", 0)), 3.0) \
		and is_equal_approx(float(rect_area.get("h", 0)), 2.0))

	editor.set_area_shape("circle")
	editor._create_area(Vector2i(8, 2), Vector2i(11, 4))
	var circle_area: Dictionary = _last_area(doc)
	_assert("area_circle_shape", str(circle_area.get("shape", "")) == "circle")
	_assert("area_circle_diameter", is_equal_approx(float(circle_area.get("w", 0)), 4.0) \
		and is_equal_approx(float(circle_area.get("h", 0)), 4.0))
	_assert("area_circle_center", is_equal_approx(float(circle_area.get("x", 0)), 10.0) \
		and is_equal_approx(float(circle_area.get("y", 0)), 3.5))

	editor.set_area_shape("polygon")
	var polygon_id: String = editor.add_polygon_area([
		Vector2i(1, 6), Vector2i(4, 6), Vector2i(4, 9),
	])
	_assert("area_polygon_created", not polygon_id.is_empty())
	var polygon_area: Dictionary = doc.get_element(polygon_id)
	_assert("area_polygon_shape", str(polygon_area.get("shape", "")) == "polygon")
	_assert("area_polygon_points", (polygon_area.get("points", []) as Array).size() == 3)
	_assert("area_polygon_center", is_equal_approx(float(polygon_area.get("x", 0)), 3.0) \
		and is_equal_approx(float(polygon_area.get("y", 0)), 8.0))
	_assert("area_polygon_hit", DocScript.element_contains(polygon_area, 3.0, 8.0))
	_assert("area_polygon_category", str(polygon_area.get("category", "")) == "poi")
	_assert("area_polygon_label", str(polygon_area.get("label", "")) == "Place du Marché")

	# Tracé réel au clic : un clic = un sommet, double-clic ferme.
	editor.set_area_shape("polygon")
	var areas_before: int = doc.count_of_kind(DocScript.KIND_AREA)
	_click_imap_cell(editor, 2, 10)
	_click_imap_cell(editor, 6, 10)
	_click_imap_cell(editor, 6, 13)
	_assert("polygon_three_points", editor.polygon_points().size() == 3)
	# Double-clic sur le dernier sommet : ferme et crée le lieu.
	_click_imap_cell(editor, 6, 13)
	_assert("polygon_closed_by_double_click", doc.count_of_kind(DocScript.KIND_AREA) == areas_before + 1)
	_assert("polygon_points_cleared", editor.polygon_points().is_empty())

	# --- Inspecteur : section Interaction ----------------------------------
	doc.select_only(polygon_id)
	editor._inspector.rebuild()
	await process_frame
	_assert("inspector_has_interaction_type", _find_option_with_metadata(
		editor._inspector, InteractionScript.TYPE_MESSAGE) != null)
	_assert("inspector_has_effect_choice", _find_option_with_metadata(
		editor._inspector, InteractionScript.TYPE_EFFECT) != null)

	# Message.
	editor._inspector._apply({
		"interactionType": InteractionScript.TYPE_MESSAGE,
		"interactionText": "L'odeur du ragoût flotte jusqu'à la place.",
		"interactionSpeaker": "Aubergiste",
	}, "Interaction")
	var message_state: Dictionary = md.get_area_interaction(doc.get_element(polygon_id))
	_assert("interaction_message_type", str(message_state.get("type", "")) == "message")
	_assert("interaction_message_text",
		str(message_state.get("text", "")).contains("ragoût"))
	_assert("interaction_message_speaker", str(message_state.get("speaker", "")) == "Aubergiste")
	_assert("interaction_message_active", md.area_interaction_active(doc.get_element(polygon_id)))

	# Effet « afficher un objet ».
	editor._inspector._apply({
		"interactionType": InteractionScript.TYPE_EFFECT,
		"interactionEffect": InteractionScript.EFFECT_SHOW_OBJECT,
		"interactionData": {
			"radius": 2, "dice": "1d20",
			"objectLabel": "Épée rouillée",
			"objectText": "Une lame ancienne, encore solide.",
			"objectImage": "",
		},
	}, "Interaction")
	var object_state: Dictionary = md.get_area_interaction(doc.get_element(polygon_id))
	_assert("interaction_object_effect",
		str(object_state.get("effect", "")) == InteractionScript.EFFECT_SHOW_OBJECT)
	_assert("interaction_object_label",
		str((object_state.get("data", {}) as Dictionary).get("objectLabel", "")) == "Épée rouillée")

	# Effet « lancer un dé ».
	editor._inspector._apply({
		"interactionType": InteractionScript.TYPE_EFFECT,
		"interactionEffect": InteractionScript.EFFECT_ROLL,
		"interactionData": {"radius": 2, "dice": "2d6+1", "objectLabel": "",
			"objectText": "", "objectImage": ""},
	}, "Interaction")
	_assert("interaction_roll_dice",
		str((md.get_area_interaction(doc.get_element(polygon_id)).get("data", {}) as Dictionary).get("dice", "")) == "2d6+1")

	# Effet « révéler le brouillard ».
	editor._inspector._apply({
		"interactionType": InteractionScript.TYPE_EFFECT,
		"interactionEffect": InteractionScript.EFFECT_REVEAL_FOG,
		"interactionData": {"radius": 4, "dice": "1d20", "objectLabel": "",
			"objectText": "", "objectImage": ""},
	}, "Interaction")
	var reveal_state: Dictionary = md.get_area_interaction(doc.get_element(polygon_id))
	_assert("interaction_reveal_effect",
		str(reveal_state.get("effect", "")) == InteractionScript.EFFECT_REVEAL_FOG)
	_assert("interaction_reveal_radius",
		int((reveal_state.get("data", {}) as Dictionary).get("radius", 0)) == 4)

	# Undo / redo de l'interaction (une étape par application).
	doc.undo()
	_assert("interaction_undo_roll",
		str(md.get_area_interaction(doc.get_element(polygon_id)).get("effect", "")) == "roll")
	doc.redo()
	_assert("interaction_redo_reveal",
		str(md.get_area_interaction(doc.get_element(polygon_id)).get("effect", "")) == "reveal_fog")

	# Aucune interaction : plus active, lieu conservé.
	editor._inspector._apply({"interactionType": InteractionScript.TYPE_NONE}, "Interaction")
	_assert("interaction_none_inactive",
		not md.area_interaction_active(doc.get_element(polygon_id)))
	doc.undo()
	_assert("interaction_undo_none",
		md.area_interaction_active(doc.get_element(polygon_id)))

	# --- Round-trip complet + persistance ----------------------------------
	var snapshot: Dictionary = editor.apply_to_map_data()
	var reloaded: Variant = DocScript.new()
	reloaded.load_map(snapshot)
	var reloaded_area: Dictionary = reloaded.get_element(polygon_id)
	_assert("roundtrip_editor_polygon_points",
		(reloaded_area.get("points", []) as Array).size() == 3)
	_assert("roundtrip_editor_interaction",
		str(reloaded_area.get("interactionType", "")) == InteractionScript.TYPE_EFFECT)
	md.update_map(snapshot)
	_assert("persist_interaction",
		md.area_interaction_active(md.get_area(md.get_by_id(map_id), polygon_id)))

	# Le dessin illustré est actif tant que le fond est présent (rendu testé
	# par simple_illustrated_map_test) : on vérifie ici la synchro éditeur.
	editor.import_background_from_path(IMAGE_SOURCE)
	await process_frame
	_assert("import_after_edits", md.is_illustrated_simple(md.get_by_id(map_id)))
	_assert("import_keeps_areas", (md.get_by_id(map_id).get("areas", []) as Array).size() >= 4)

	# L'éditeur ne montre PAS la section Interaction sur une carte complexe.
	var complex_map: Dictionary = md.create_complex_map("Complexe non régressé", "general", "local", 12, 10)
	_track(str(complex_map.get("id", "")))
	var complex_doc: Variant = DocScript.new()
	complex_doc.load_map(complex_map)
	var complex_area_id: String = complex_doc.add_element({
		"x": 2.0, "y": 2.0, "w": 2.0, "h": 2.0, "label": "Donjon", "category": "building",
	}, DocScript.KIND_AREA, "Lieu")
	complex_doc.select_only(complex_area_id)
	editor._inspector.set_document(complex_doc)
	editor._inspector.rebuild()
	await process_frame
	_assert("complex_no_interaction_section", _find_option_with_metadata(
		editor._inspector, InteractionScript.TYPE_MESSAGE) == null)

	editor.queue_free()
	await process_frame

# ===========================================================================
# Hub : factory + bouton
# ===========================================================================

func _test_hub_factory(md) -> void:
	var hub_map: Dictionary = md.create_illustrated_map("Carte illustrée Hub", "general", "local")
	_track(str(hub_map.get("id", "")))
	_assert("hub_factory_map", not hub_map.is_empty())
	var stored: Dictionary = md.get_by_id(str(hub_map.get("id", "")))
	_assert("hub_factory_stored", not stored.is_empty())
	_assert("hub_factory_render", md.get_render_mode(stored) == md.RENDER_MODE_SIMPLE)
	_assert("hub_factory_ground", md.is_illustrated_simple(stored))
	_assert("hub_factory_editable", not str(stored.get("title", "")).is_empty())

# Bouton « 🖼 Carte illustrée (fond IA) » présent dans la barre de création.
func _test_hub_button() -> void:
	var hub: Control = load("res://scenes/hub.tscn").instantiate()
	get_root().add_child(hub)
	for _i in range(3):
		await process_frame
	var row: Node = hub.find_child("MapsCreateRow", true, false)
	_assert("hub_create_row", row != null)
	_assert("hub_illustrated_button", row != null and _find_button_containing(row, "Carte illustrée (fond IA)") != null)
	hub.queue_free()
	await process_frame

# ===========================================================================
# map_viewer : ouverture directe sur la section Fond
# ===========================================================================

func _test_viewer_opens_background_section(md) -> void:
	var map: Dictionary = md.create_illustrated_map("Carte illustrée viewer", "general", "local")
	var map_id := str(map.get("id", ""))
	_track(map_id)
	md.preview_map_id = map_id
	md.editor_mode = "edit"
	md.set_meta("pending_simple_section", "background")
	var viewer: Control = load("res://scenes/map_viewer.tscn").instantiate()
	get_root().add_child(viewer)
	for _i in range(3):
		await process_frame
	_assert("viewer_has_simple_editor",
		viewer._simple_editor != null and viewer._simple_editor.visible)
	if viewer._simple_editor != null:
		_assert("viewer_settings_tab",
			viewer._simple_editor._right_tabs.current_tab == 2)
	_assert("viewer_meta_consumed", not md.has_meta("pending_simple_section"))
	viewer.queue_free()
	await process_frame

# ===========================================================================
# Utilitaires
# ===========================================================================

func _last_area(doc) -> Dictionary:
	var areas: Array = doc.elements_of_kind(DocScript.KIND_AREA)
	if areas.is_empty():
		return {}
	return areas[areas.size() - 1]

func _settings_button(editor: Control, path: String) -> Button:
	return editor._settings.get_node(path) as Button

## Simule un clic souris complet sur une case de la vue 2D (pipeline réel
## d'InteractiveMap : press → release → cell_clicked).
func _click_imap_cell(editor: Control, cx: int, cy: int) -> void:
	var imap = editor._imap
	var cell_size := float(imap.get_cell_size())
	var pos: Vector2 = imap.pan_offset + Vector2(float(cx) + 0.5, float(cy) + 0.5) * cell_size
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = pos
	imap._gui_input(press)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = pos
	imap._gui_input(release)

func _find_option_with_metadata(root: Node, metadata: String) -> OptionButton:
	if root == null:
		return null
	for child in root.get_children(true):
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
	for child in root.get_children(true):
		if child is Button and (child as Button).text.contains(text):
			return child as Button
		var found := _find_button_containing(child, text)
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
		print("simple_editor_illustrated_test:FAIL at ", name)
		_failed = true
