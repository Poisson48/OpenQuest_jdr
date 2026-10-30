extends SceneTree

## Éditeur 2D — sélection multiple, rectangle de sélection, déplacement de
## groupe, flèches, presse-papiers. Headless (ligne PASS, exit 0).

var DocScript: GDScript
var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	DocScript = load("res://scripts/maps/editor/map_edit_document.gd")
	var md = get_root().get_node("MapData")

	_test_document_clipboard()
	_test_document_rect_bounds()
	await _test_editor_marquee_and_nudge(md)
	await _test_editor_group_drag(md)

	if _failed:
		print("simple_editor_selection_test:FAIL")
		quit(1)
		return
	print("simple_editor_selection_test:PASS")
	quit(0)

func _make_doc() -> Variant:
	var blank: Dictionary = get_root().get_node("MapData").create_blank_map("Sélection 2D", "general", "local")
	var doc: Variant = DocScript.new()
	doc.load_map(blank)
	return doc

func _test_document_clipboard() -> void:
	var doc: Variant = _make_doc()
	var a: String = doc.add_element({ "x": 2.0, "y": 2.0, "markerType": "poi", "type": "poi", "label": "A" }, "marker", "A")
	var b: String = doc.add_element({ "x": 4.0, "y": 3.0, "markerType": "poi", "type": "poi", "label": "B" }, "marker", "B")
	var c: String = doc.add_element({ "x": 6.0, "y": 5.0, "text": "note" }, "note", "C")

	doc.select_all()
	_assert("select_all", doc.selection_size() == 3)

	doc.toggle_selection(a)
	_assert("toggle_off", doc.selection_size() == 2)
	doc.toggle_selection(a)
	_assert("toggle_on", doc.selection_size() == 3)

	_assert("copy", doc.copy_selection() == 3)
	_assert("clipboard_size", doc.clipboard_size() == 3)
	var pasted: Array = doc.paste()
	_assert("paste_count", pasted.size() == 3)
	_assert("paste_total", doc.count_of_kind("marker") == 4 and doc.count_of_kind("note") == 2)

	var dup: Array = doc.duplicate_selection()
	_assert("duplicate_count", dup.size() == 3)

	# Effacement multiple + undo.
	var before: int = doc.count_of_kind("marker")
	doc.remove_elements([a, b, c])
	_assert("remove_multi", doc.count_of_kind("marker") < before)
	doc.undo()
	_assert("remove_undo", doc.count_of_kind("marker") == before)

func _test_document_rect_bounds() -> void:
	var doc: Variant = _make_doc()
	doc.add_element({ "x": 1.0, "y": 1.0, "markerType": "poi", "type": "poi", "label": "A" }, "marker", "A")
	doc.add_element({ "x": 8.0, "y": 8.0, "markerType": "poi", "type": "poi", "label": "B" }, "marker", "B")
	doc.select_all()
	var bounds: Rect2 = doc.selection_bounds()
	_assert("bounds_nonempty", bounds.size.x > 0.0 and bounds.size.y > 0.0)

func _test_editor_marquee_and_nudge(md) -> void:
	var blank: Dictionary = md.create_blank_map("Marquee 2D", "general", "local")
	var editor: Control = load("res://scenes/map_viewer/simple_editor.tscn").instantiate()
	get_root().add_child(editor)
	editor.size = Vector2(1280, 800)
	await process_frame
	editor.load_map(blank)
	await process_frame
	editor._set_tool(load("res://scripts/maps/editor/map_editor_tools.gd").SELECT)

	var inside_a: String = editor.doc.add_element({ "x": 2.0, "y": 2.0, "markerType": "poi", "type": "poi", "label": "InA" }, "marker", "InA")
	var inside_b: String = editor.doc.add_element({ "x": 3.0, "y": 3.0, "markerType": "poi", "type": "poi", "label": "InB" }, "marker", "InB")
	var outside: String = editor.doc.add_element({ "x": 9.0, "y": 9.0, "markerType": "poi", "type": "poi", "label": "Out" }, "marker", "Out")
	editor.doc.clear_selection()

	# Rectangle de sélection vide (1,1) → (4,4) : attrape A et B, pas Out.
	editor._on_drag_started(1, 1)
	editor._on_dragged(4, 4)
	editor._on_drag_ended(4, 4)
	_assert("marquee_size", editor.doc.selection_size() == 2)
	_assert("marquee_contains_a", editor.doc.selection().has(inside_a))
	_assert("marquee_contains_b", editor.doc.selection().has(inside_b))
	_assert("marquee_excludes_outside", not editor.doc.selection().has(outside))

	# Flèche : décale la sélection d'une case vers la droite.
	var before_x: float = float(editor.doc.get_element(inside_a).get("x", 0.0))
	editor.nudge_selection(1.0, 0.0)
	var after_x: float = float(editor.doc.get_element(inside_a).get("x", 0.0))
	_assert("nudge_moves", is_equal_approx(after_x, before_x + 1.0))
	editor.doc.undo()
	var undone_x: float = float(editor.doc.get_element(inside_a).get("x", 0.0))
	_assert("nudge_undo", is_equal_approx(undone_x, before_x))

	# Presse-papiers au niveau éditeur.
	editor.doc.select_all()
	editor.doc.copy_selection()
	var markers_before: int = editor.doc.count_of_kind("marker")
	editor.doc.paste()
	_assert("editor_paste", editor.doc.count_of_kind("marker") > markers_before)

	editor.queue_free()
	await process_frame

func _test_editor_group_drag(md) -> void:
	var blank: Dictionary = md.create_blank_map("Groupe 2D", "general", "local")
	var editor: Control = load("res://scenes/map_viewer/simple_editor.tscn").instantiate()
	get_root().add_child(editor)
	editor.size = Vector2(1280, 800)
	await process_frame
	editor.load_map(blank)
	await process_frame
	editor._set_tool(load("res://scripts/maps/editor/map_editor_tools.gd").SELECT)

	var a: String = editor.doc.add_element({ "x": 2.0, "y": 2.0, "markerType": "poi", "type": "poi", "label": "G1" }, "marker", "G1")
	var b: String = editor.doc.add_element({ "x": 4.0, "y": 2.0, "markerType": "poi", "type": "poi", "label": "G2" }, "marker", "G2")
	editor.doc.select_all()
	# Glisser depuis le premier élément : les deux doivent bouger du même delta.
	editor._on_drag_started(2, 2)
	editor._on_dragged(3, 4)
	editor._on_drag_ended(3, 4)
	var ea: Dictionary = editor.doc.get_element(a)
	var eb: Dictionary = editor.doc.get_element(b)
	_assert("group_drag_a", is_equal_approx(float(ea.get("x", 0)), 3.0) and is_equal_approx(float(ea.get("y", 0)), 4.0))
	_assert("group_drag_b", is_equal_approx(float(eb.get("x", 0)), 5.0) and is_equal_approx(float(eb.get("y", 0)), 4.0))
	editor.doc.undo()
	_assert("group_drag_undo", is_equal_approx(float(editor.doc.get_element(a).get("x", 0)), 2.0))

	editor.queue_free()
	await process_frame

func _assert(name: String, cond: bool) -> void:
	if not cond:
		print("simple_editor_selection_test:FAIL at ", name)
		_failed = true
