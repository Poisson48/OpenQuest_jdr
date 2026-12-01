extends SceneTree

## Curseurs contextuels par outil + mesure EN DIRECT pendant le geste
## (P2.15 du bilan 3D/UI-UX) de l'éditeur de carte complexe.

const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var md = get_root().get_node("MapData")
	var base: Dictionary = md.create_complex_map("Test feedback", "general", "local", 12, 10)
	var editor: Control = load("res://scenes/map_editor/map_editor.tscn").instantiate()
	get_root().add_child(editor)
	editor.size = Vector2(1280, 800)
	await process_frame
	editor.load_map(base)
	await process_frame

	# --- Curseurs contextuels par outil (variable appliquée par le moteur
	# dans son flux d'input — cf. `editor_tool_cursor`) ------------------
	editor._set_tool(ToolsScript.SELECT)
	_assert("cursor_select", editor._engine.editor_tool_cursor == Control.CURSOR_ARROW)
	editor._set_tool(ToolsScript.PAN)
	_assert("cursor_pan", editor._engine.editor_tool_cursor == Control.CURSOR_MOVE)
	editor._set_tool(ToolsScript.LINK)
	_assert("cursor_link", editor._engine.editor_tool_cursor == Control.CURSOR_POINTING_HAND)
	editor._set_tool(ToolsScript.TOKEN)
	_assert("cursor_pose", editor._engine.editor_tool_cursor == Control.CURSOR_CROSS)
	editor._set_tool(ToolsScript.TERRAIN_HEIGHT)
	_assert("cursor_paint", editor._engine.editor_tool_cursor == Control.CURSOR_CROSS)
	editor._set_tool(ToolsScript.ERASE)
	_assert("cursor_erase", editor._engine.editor_tool_cursor == Control.CURSOR_CROSS)

	# --- Mesure en direct pendant le geste -----------------------------
	editor._set_tool(ToolsScript.MEASURE)
	editor._overlay.drag_preview = {"mode": "line", "from": Vector2.ZERO, "to": Vector2(3.0, 4.0)}
	editor._update_status_position(Vector2(3.0, 4.0))
	var live := str(editor._status_lbl.text)
	_assert("live_measure_cells", live.contains("5.00 cases"))
	_assert("live_measure_world", live.contains("7.50"))

	# Fin de geste : retour à la ligne de coordonnées.
	editor._overlay.drag_preview.clear()
	editor._update_status_position(Vector2(1.0, 1.0))
	_assert("status_back_to_coords", str(editor._status_lbl.text).contains("Case (1.0"))

	editor.queue_free()
	print("editor_tool_feedback_test:FAIL" if _failed else "editor_tool_feedback_test:PASS")
	quit(1 if _failed else 0)

func _assert(name: String, cond: bool) -> void:
	if not cond:
		_failed = true
		print("editor_tool_feedback_test:FAIL at ", name)
