extends SceneTree

## Gizmos de transformation (P2.14 du bilan 3D/UI-UX) — couche d'interaction :
## poignées d'un décor / objet 3D sélectionné (coins = échelle, molette =
## rotation), hit-test, et enchaînement bout-en-bout press → drag → release
## via la vraie chaîne d'input (`map_editor_edit_ops`).
##
## Complète `map_editor_snap_test` (redimensionnement) et `editor_drag_perf_test`
## (rotation) qui pilotent `_handle_state` directement ; ici on couvre la
## DÉTECTION des poignées et l'effet réel dans le document.

const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")
const ASSET := "res://assets/objects3d/buildings/maison.glb"

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var md = get_root().get_node("MapData")
	var base: Dictionary = md.create_complex_map("Test gizmos", "general", "local", 16, 12)
	var editor: Control = load("res://scenes/map_editor/map_editor.tscn").instantiate()
	get_root().add_child(editor)
	editor.size = Vector2(1280, 800)
	await process_frame
	editor.load_map(base)
	await process_frame
	editor._set_tool(ToolsScript.SELECT)
	var doc = editor.doc
	doc.add_element({
		"id": "giz-prop", "x": 6.0, "y": 5.0, "w": 2.0, "h": 1.5,
		"elevation": 0.0, "label": "Giz", "layer": 1, "display": {"rotation": 0.0},
	}, "prop", "Test gizmos")
	doc.add_element({
		"id": "giz-mesh", "x": 10.0, "y": 6.0, "w": 2.0, "h": 1.8,
		"sizeX": 1.95, "sizeY": 1.88, "sizeZ": 1.81, "asset": ASSET,
		"elevation": 0.0, "followTerrain": true,
		"label": "GizM", "layer": 1, "display": {"rotation": 0.0},
	}, "mesh", "Test gizmos")
	doc.add_element({
		"id": "giz-mrk", "x": 3.0, "y": 3.0, "type": "poi", "label": "M", "layer": 1,
	}, "marker", "Test gizmos")
	await process_frame

	# --- 1) Géométrie des poignées ---------------------------------------
	doc.select_only("giz-prop")
	var handles: Dictionary = editor._overlay.prop_handle_points(doc.get_element("giz-prop"))
	_assert("handles_present", not handles.is_empty())
	if handles.is_empty():
		_finish()
		return
	var corners: PackedVector2Array = handles["corners"]
	_assert("four_corners", corners.size() == 4)
	var top: Vector2 = handles["top"]
	var rot: Vector2 = handles["rotate"]
	_assert("rotate_above_top", is_equal_approx(top.distance_to(rot), 28.0))
	_assert("top_is_stem_base", top.distance_to((corners[0] + corners[1]) * 0.5) < 0.01)

	# --- 2) Hit-test ------------------------------------------------------
	_assert("hit_rotate", str(editor._overlay.handle_at_screen(rot).get("kind", "")) == "rotate")
	var hit_c0: Dictionary = editor._overlay.handle_at_screen(corners[0])
	_assert("hit_corner0", str(hit_c0.get("kind", "")) == "resize" and int(hit_c0.get("corner", -1)) == 0)
	_assert("hit_corner3",
		int(editor._overlay.handle_at_screen(corners[3]).get("corner", -1)) == 3)
	_assert("miss_far", editor._overlay.handle_at_screen(rot + Vector2(80, 80)).is_empty())

	# Marqueur : jamais de poignées ; sélection multiple : idem.
	doc.select_only("giz-mrk")
	_assert("no_handles_on_marker", editor._overlay.handle_at_screen(rot).is_empty())
	doc.select_only("giz-prop")
	doc.add_to_selection(["giz-mesh"])
	_assert("no_handles_multi", editor._overlay.handle_at_screen(rot).is_empty())
	doc.select_only("giz-prop")

	# Verrou : les poignées disparaissent.
	doc.modify_element("giz-prop", {"locked": true}, "Test gizmos")
	_assert("no_handles_locked", editor._overlay.handle_at_screen(rot).is_empty())
	doc.modify_element("giz-prop", {"locked": false}, "Test gizmos")

	# --- 3) Rotation bout-en-bout (press → drag → release) ----------------
	var center_grid := Vector2(6.0, 5.0)
	var ops = editor._edit_ops
	ops._on_pointer_pressed(center_grid, rot, 1, {"shift": false, "ctrl": false, "alt": false})
	_assert("press_sets_rotate", str(editor._press_mode) == "rotate"
		and editor._handle_state.has("rotation"))
	ops._on_pointer_moved(Vector2(6.0, 3.0), rot + Vector2(0, -20), {})
	var after_rot := float((doc.get_element("giz-prop").get("display", {}) as Dictionary).get("rotation", 0.0))
	_assert("drag_rotates", absf(after_rot) > 1.0, "rotation=%.2f" % after_rot)
	ops._on_pointer_released(Vector2(6.0, 3.0), rot + Vector2(0, -20), 1, {})
	_assert("release_clears_handle", editor._handle_state.is_empty())

	# --- 4) Échelle bout-en-bout (poignée coin) ---------------------------
	doc.select_only("giz-prop")
	var corner: Vector2 = (editor._overlay.prop_handle_points(doc.get_element("giz-prop"))["corners"] as PackedVector2Array)[0]
	var w_before := float(doc.get_element("giz-prop").get("w", 0.0))
	ops._on_pointer_pressed(center_grid, corner, 1, {"shift": false, "ctrl": false, "alt": false})
	_assert("press_sets_resize", str(editor._press_mode) == "resize"
		and editor._handle_state.has("w"))
	ops._on_pointer_moved(center_grid + Vector2(3.0, 0.0), corner + Vector2(40, 0), {})
	var w_after := float(doc.get_element("giz-prop").get("w", 0.0))
	_assert("drag_scales", absf(w_after - w_before) > 0.05, "w %.2f -> %.2f" % [w_before, w_after])
	ops._on_pointer_released(center_grid + Vector2(3.0, 0.0), corner + Vector2(40, 0), 1, {})
	_assert("release_clears_resize", editor._handle_state.is_empty())

	_finish()

# ===========================================================================

func _assert(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		print("  [ok]   ", name)
		return
	_failed = true
	printerr("  FAIL   ", name, ("" if detail.is_empty() else " — " + detail))

func _finish() -> void:
	if _failed:
		print("gizmo_handles_test:FAIL")
		quit(1)
		return
	print("gizmo_handles_test:PASS")
	quit(0)
