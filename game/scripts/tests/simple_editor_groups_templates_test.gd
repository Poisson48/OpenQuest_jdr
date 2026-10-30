extends SceneTree

## Éditeur 2D simple — groupes d'éléments et templates (blocs réutilisables).
## Headless, sans --quit : vérifier la ligne PASS (exit 0).
##
## Couvre : Ctrl+G / Ctrl+Maj+G, clic sur un élément groupé = groupe entier,
## déplacement de groupe + undo, désélection groupée, reload du groupe,
## enregistrement d'une sélection en template, liste Biblio, pose au clic,
## undo/redo, rotation, round-trip load_map, nettoyage des templates de test.

const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")
var TemplatesScript: GDScript
const TEST_TEMPLATE := "zz_simple_editor_groups_tpl"
const TEST_TEMPLATE_BIS := "zz_simple_editor_groups_tpl_bis"

var DocScript: GDScript
var _failed := false
var _map_ids: Array = []

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	DocScript = load("res://scripts/maps/editor/map_edit_document.gd")
	TemplatesScript = load("res://scripts/maps/editor/map_editor_templates.gd")
	var md = get_root().get_node("MapData")

	_cleanup_templates()
	_test_tools()
	_test_document_groups(md)
	await _test_editor_groups(md)
	await _test_editor_templates(md)

	_cleanup_templates()
	_cleanup_maps(md)
	if _failed:
		print("simple_editor_groups_templates_test:FAIL")
		quit(1)
		return
	print("simple_editor_groups_templates_test:PASS")
	quit(0)

# ===========================================================================
# Outils
# ===========================================================================

func _test_tools() -> void:
	_assert("template_is_simple_tool", ToolsScript.is_simple_tool(ToolsScript.TEMPLATE))
	_assert("template_shortcut", ToolsScript.tool_for_shortcut("K") == ToolsScript.TEMPLATE)
	var tools: Array = []
	for def_variant in ToolsScript.simple_defs_in_group("tools"):
		tools.append(str((def_variant as Dictionary).get("id", "")))
	_assert("template_in_tools_group", tools.has(ToolsScript.TEMPLATE))
	_assert("shortcut_documented", ToolsScript.shortcuts_text().contains("Ctrl+G"))

# ===========================================================================
# Groupes — document
# ===========================================================================

func _test_document_groups(md) -> void:
	var blank: Dictionary = md.create_blank_map("Groupes doc", "general", "local")
	_map_ids.append(str(blank.get("id", "")))
	var doc: Variant = DocScript.new()
	doc.load_map(blank)

	var a: String = doc.add_element({ "x": 2.0, "y": 2.0, "markerType": "poi", "type": "poi", "label": "GA" }, "marker", "GA")
	var b: String = doc.add_element({ "x": 4.0, "y": 2.0, "markerType": "poi", "type": "poi", "label": "GB" }, "marker", "GB")
	doc.set_selection([a, b])
	doc.group_selection()

	var group_a := str(doc.get_element(a).get("group", ""))
	var group_b := str(doc.get_element(b).get("group", ""))
	_assert("doc_group_created", not group_a.is_empty() and group_a == group_b)
	_assert("doc_group_selection_kept", doc.selection_size() == 2)

	# Déplacement de groupe + undo.
	var before_a := Vector2(float(doc.get_element(a).get("x", 0.0)), float(doc.get_element(a).get("y", 0.0)))
	doc.move_elements_by(doc.selection(), 1.0, 0.0, "Déplacement groupe")
	_assert("doc_group_move_a", is_equal_approx(float(doc.get_element(a).get("x", 0.0)), before_a.x + 1.0))
	_assert("doc_group_move_b", is_equal_approx(float(doc.get_element(b).get("x", 0.0)), 4.0 + 1.0))
	doc.undo()
	_assert("doc_group_move_undo", is_equal_approx(float(doc.get_element(a).get("x", 0.0)), before_a.x))

	# Reload : le groupe est conservé.
	var snapshot: Dictionary = doc.to_map_data()
	var reloaded: Variant = DocScript.new()
	reloaded.load_map(snapshot)
	_assert("doc_group_reload", reloaded.count_of_kind("marker") == 2)
	var groups: Array = []
	for elem_variant in reloaded.elements_of_kind("marker"):
		groups.append(str((elem_variant as Dictionary).get("group", "")))
	_assert("doc_group_reload_kept", not str(groups[0]).is_empty() and groups[0] == groups[1])

	# Dégroupage.
	reloaded.select_all()
	reloaded.ungroup_selection()
	var cleared := true
	for elem_variant in reloaded.elements_of_kind("marker"):
		if not str((elem_variant as Dictionary).get("group", "")).is_empty():
			cleared = false
	_assert("doc_ungroup", cleared)

# ===========================================================================
# Groupes — éditeur
# ===========================================================================

func _test_editor_groups(md) -> void:
	var editor: Control = await _make_editor(md, "Groupes UI")
	editor._set_tool(ToolsScript.SELECT)

	var a: String = editor.doc.add_element({ "x": 2.0, "y": 2.0, "markerType": "poi", "type": "poi", "label": "UA" }, "marker", "UA")
	var b: String = editor.doc.add_element({ "x": 4.0, "y": 2.0, "markerType": "poi", "type": "poi", "label": "UB" }, "marker", "UB")
	editor.doc.clear_selection()

	# Clic simple avant groupement : un seul élément.
	editor._on_cell_clicked(2, 2)
	_assert("ui_click_single", editor.doc.selection_size() == 1 and editor.doc.selection().has(a))

	# Ctrl+G via le raccourci clavier.
	editor.doc.set_selection([a, b])
	editor._unhandled_input(_key_event(KEY_G, true, false))
	var group := str(editor.doc.get_element(a).get("group", ""))
	_assert("ui_ctrl_g_groups", not group.is_empty() and group == str(editor.doc.get_element(b).get("group", "")))
	_assert("ui_ctrl_g_status", editor._status_lbl.text.contains("groupé"))

	# Undo / redo du groupement (une seule étape).
	editor.doc.undo()
	_assert("ui_ctrl_g_undo", str(editor.doc.get_element(a).get("group", "")).is_empty())
	editor.doc.redo()
	_assert("ui_ctrl_g_redo", not str(editor.doc.get_element(a).get("group", "")).is_empty())

	# Clic depuis l'outliner : sélectionne aussi tout le groupe.
	editor.doc.clear_selection()
	editor._outliner.focus_requested.emit(a)
	_assert("ui_outliner_selects_group", editor.doc.selection_size() == 2)

	# Clic sur un élément groupé = sélection du groupe entier.
	editor.doc.clear_selection()
	editor._on_cell_clicked(2, 2)
	_assert("ui_click_selects_group", editor.doc.selection_size() == 2)
	_assert("ui_click_group_members", editor.doc.selection().has(a) and editor.doc.selection().has(b))

	# Glisser un élément groupé déplace tout le groupe, puis undo.
	editor._on_drag_started(2, 2)
	editor._on_dragged(3, 3)
	editor._on_drag_ended(3, 3)
	_assert("ui_group_drag_a", is_equal_approx(float(editor.doc.get_element(a).get("x", 0.0)), 3.0) \
		and is_equal_approx(float(editor.doc.get_element(a).get("y", 0.0)), 3.0))
	_assert("ui_group_drag_b", is_equal_approx(float(editor.doc.get_element(b).get("x", 0.0)), 5.0) \
		and is_equal_approx(float(editor.doc.get_element(b).get("y", 0.0)), 3.0))
	editor.doc.undo()
	_assert("ui_group_drag_undo", is_equal_approx(float(editor.doc.get_element(a).get("x", 0.0)), 2.0) \
		and is_equal_approx(float(editor.doc.get_element(b).get("x", 0.0)), 4.0))

	# Flèches sur un seul membre sélectionné : le groupe entier se déplace.
	editor.doc.select_only(a)
	var before_nudge_b := float(editor.doc.get_element(b).get("x", 0.0))
	editor.nudge_selection(1.0, 0.0)
	_assert("ui_nudge_expands_group", is_equal_approx(float(editor.doc.get_element(b).get("x", 0.0)), before_nudge_b + 1.0))
	editor.doc.undo()

	# Ctrl+Maj+G dégroupe la sélection.
	editor.doc.set_selection([a, b])
	editor._unhandled_input(_key_event(KEY_G, true, true))
	_assert("ui_ctrl_shift_g_ungroups", str(editor.doc.get_element(a).get("group", "")).is_empty() \
		and str(editor.doc.get_element(b).get("group", "")).is_empty())
	_assert("ui_ctrl_shift_g_status", editor._status_lbl.text.contains("dégroupée"))

	# Ctrl/Maj+clic : le groupe entier s'ajoute/se retire.
	editor.doc.set_selection([a, b])
	editor.doc.group_selection()
	editor.doc.clear_selection()
	editor._toggle_group_or_element(a)
	_assert("ui_toggle_group_adds", editor.doc.selection_size() == 2)
	editor._toggle_group_or_element(a)
	_assert("ui_toggle_group_removes", editor.doc.selection_size() == 0)

	# Un retour au Hub avec le groupe groupé conserve le groupe après reload.
	var snapshot: Dictionary = editor.apply_to_map_data()
	editor.load_map(snapshot)
	await process_frame
	var ma: Dictionary = editor.doc.get_element(a)
	var mb: Dictionary = editor.doc.get_element(b)
	_assert("ui_group_reload", not ma.is_empty() and not mb.is_empty() \
		and str(ma.get("group", "")) == str(mb.get("group", "")) \
		and not str(ma.get("group", "")).is_empty())

	editor.queue_free()
	await process_frame

# ===========================================================================
# Templates — éditeur + bibliothèque
# ===========================================================================

func _test_editor_templates(md) -> void:
	var editor: Control = await _make_editor(md, "Templates UI")
	editor._set_tool(ToolsScript.SELECT)

	var a: String = editor.doc.add_element({ "x": 2.0, "y": 2.0, "markerType": "poi", "type": "poi", "label": "TA" }, "marker", "TA")
	var b: String = editor.doc.add_element({ "x": 3.0, "y": 3.0, "markerType": "poi", "type": "poi", "label": "TB" }, "marker", "TB")
	editor.doc.set_selection([a, b])

	# 1. Enregistrement de la sélection comme template.
	_assert("ui_save_template", editor.save_selection_as_template(TEST_TEMPLATE))
	_assert("template_file_exists", TemplatesScript.exists(TEST_TEMPLATE))
	var templates: Array = TemplatesScript.list_templates()
	var found: Dictionary = {}
	for entry_variant in templates:
		if str((entry_variant as Dictionary).get("name", "")) == TEST_TEMPLATE:
			found = entry_variant
	_assert("template_listed", not found.is_empty() and int(found.get("elementCount", 0)) == 2)

	# 2. La liste de la biblio simple affiche le template et l'arme au clic.
	var panel: Control = editor._library
	panel.rebuild_templates()
	await process_frame
	var row_button := _find_button_containing(panel.get_node("%TemplateList"), TEST_TEMPLATE)
	_assert("library_template_row", row_button != null)
	if row_button != null:
		row_button.pressed.emit()
	_assert("library_arm_template", editor._selected_template == TEST_TEMPLATE)
	_assert("library_arm_tool", editor._tool == ToolsScript.TEMPLATE)

	# 3. Pose au clic : deux éléments de plus, sélectionnés après pose.
	var before_count: int = editor.doc.element_ids().size()
	editor._template_rotation = 0
	editor._on_cell_clicked(6, 6)
	_assert("ui_place_template_count", editor.doc.element_ids().size() == before_count + 2)
	_assert("ui_place_template_selection", editor.doc.selection_size() == 2)
	var placed_positions: Array = []
	for id_variant in editor.doc.selection():
		var elem: Dictionary = editor.doc.get_element(str(id_variant))
		placed_positions.append(Vector2i(int(round(float(elem.get("x", 0.0)))), int(round(float(elem.get("y", 0.0))))))
	placed_positions.sort_custom(func(p1, p2): return (p1.x < p2.x) or (p1.x == p2.x and p1.y < p2.y))
	_assert("ui_place_template_cells", placed_positions.has(Vector2i(6, 6)) and placed_positions.has(Vector2i(7, 7)))
	_assert("ui_place_template_labels", _has_element_label(editor.doc, "TA") and _has_element_label(editor.doc, "TB"))

	# 4. Undo / redo de la pose.
	editor.doc.undo()
	_assert("ui_place_template_undo", editor.doc.element_ids().size() == before_count)
	editor.doc.redo()
	_assert("ui_place_template_redo", editor.doc.element_ids().size() == before_count + 2)

	# 5. Rotation : la pose suivante est tournée d'un quart de tour.
	editor._template_rotation = 1
	var before_rot: int = editor.doc.element_ids().size()
	editor._on_cell_clicked(10, 10)
	_assert("ui_place_template_rotated", editor.doc.element_ids().size() == before_rot + 2)
	var rotated_positions: Array = []
	for id_variant in editor.doc.selection():
		var elem: Dictionary = editor.doc.get_element(str(id_variant))
		rotated_positions.append(Vector2i(int(round(float(elem.get("x", 0.0)))), int(round(float(elem.get("y", 0.0))))))
	_assert("ui_place_template_rotation_effect", not rotated_positions.has(Vector2i(10, 10)))
	editor._template_rotation = 0

	# 6. Round-trip via load_map : les éléments posés sont sérialisés.
	var snapshot: Dictionary = editor.apply_to_map_data()
	var reloaded: Variant = DocScript.new()
	reloaded.load_map(snapshot)
	_assert("template_roundtrip", reloaded.count_of_kind("marker") == 6)
	_assert("template_roundtrip_labels", _has_element_label(reloaded, "TA") and _has_element_label(reloaded, "TB"))

	# 7. Suppression du template + la biblio se vide.
	TemplatesScript.delete_template(TEST_TEMPLATE)
	_assert("template_deleted", not TemplatesScript.exists(TEST_TEMPLATE))
	panel.rebuild_templates()
	await process_frame
	_assert("library_template_removed", _find_button_containing(panel.get_node("%TemplateList"), TEST_TEMPLATE) == null)

	# 8. Enregistrement refusé sans sélection / nom vide.
	editor.doc.clear_selection()
	_assert("template_no_selection", not editor.save_selection_as_template(TEST_TEMPLATE_BIS))
	editor.doc.set_selection([a])
	_assert("template_empty_name", not editor.save_selection_as_template("   "))

	editor.queue_free()
	await process_frame

# ===========================================================================
# Utilitaires
# ===========================================================================

func _make_editor(md, title: String) -> Control:
	var blank: Dictionary = md.create_blank_map(title, "general", "local")
	_map_ids.append(str(blank.get("id", "")))
	var editor: Control = load("res://scenes/map_viewer/simple_editor.tscn").instantiate()
	get_root().add_child(editor)
	editor.size = Vector2(1280, 800)
	await process_frame
	editor.load_map(blank)
	await process_frame
	return editor

func _key_event(keycode: Key, ctrl: bool, shift: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	event.ctrl_pressed = ctrl
	event.shift_pressed = shift
	return event

func _has_element_label(doc, label_text: String) -> bool:
	for elem_variant in doc.elements():
		if str((elem_variant as Dictionary).get("label", "")) == label_text:
			return true
	return false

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

func _cleanup_templates() -> void:
	TemplatesScript.delete_template(TEST_TEMPLATE)
	TemplatesScript.delete_template(TEST_TEMPLATE_BIS)

func _cleanup_maps(md) -> void:
	for map_id_variant in _map_ids:
		var map_id := str(map_id_variant)
		if not map_id.is_empty() and not md.get_by_id(map_id).is_empty():
			md.delete_map(map_id)

func _assert(name: String, cond: bool) -> void:
	if not cond:
		print("simple_editor_groups_templates_test:FAIL at ", name)
		_failed = true
