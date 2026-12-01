extends SceneTree

## Sonde (Lead) — coût par frame des interactions signalées : ROTATION, MULTI-
## SÉLECTION (Ctrl+clic / rectangle) et déplacement multiple, sur la cité
## (114 objets). Mesure : frame moyenne pendant le geste, release, frame différée.
##
## Lancement :
##   godot --headless --path game --script res://scripts/debug/perf_probe_interactions.gd

const MAP_BUILDER := preload("res://scripts/debug/cite_eau_boot.gd")


func _init() -> void:
	call_deferred("_run")


func _t(ms: float) -> String:
	return "%8.1f ms" % ms


func _frame_ms() -> float:
	var t0 := Time.get_ticks_usec()
	await process_frame
	return float(Time.get_ticks_usec() - t0) / 1000.0


func _run() -> void:
	Engine.max_fps = 0
	await process_frame
	var md = get_root().get_node("MapData")
	var map: Dictionary = MAP_BUILDER.build_map(md)
	var editor: Control = (load("res://scenes/map_editor/map_editor.tscn") as PackedScene).instantiate()
	editor.size = Vector2(1280, 720)
	get_root().add_child(editor)
	await process_frame
	editor.load_map(map)
	for _i in range(4):
		await process_frame
	var doc = editor.doc
	var edit_ops = editor._edit_ops
	var ids: Array = []
	for elem in doc.elements_sorted():
		if str((elem as Dictionary).get("kind", "")) == "mesh":
			ids.append(str((elem as Dictionary).get("id", "")))
	print("[probe] %d meshes" % ids.size())

	# --- A. ROTATION d'un mesh : frame pendant le drag, release --------------
	var id := str(ids[0])
	var e0: Dictionary = doc.get_element(id)
	doc.select_only(id)
	await process_frame
	editor._press_mode = "rotate"
	editor._live_incremental = false
	editor._handle_state = {
		"id": id,
		"x": float(e0.get("x", 0.0)), "y": float(e0.get("y", 0.0)),
		"start_grid": Vector2(float(e0.get("x", 0.0)) + 1.5, float(e0.get("y", 0.0))),
		"rotation": float((e0.get("display", {}) as Dictionary).get("rotation", 0.0)),
	}
	editor._drag_ids = [id]
	var rotate_frames: Array = []
	for i in range(12):
		var a := float(i + 1) * 0.12
		edit_ops._apply_handle_rotate(Vector2(float(e0.get("x", 0.0)) + cos(a) * 1.5,
			float(e0.get("y", 0.0)) + sin(a) * 1.5))
		rotate_frames.append(await _frame_ms())
	var rot_avg := 0.0
	var rot_max := 0.0
	for f in rotate_frames:
		rot_avg += float(f)
		rot_max = maxf(rot_max, float(f))
	rot_avg /= float(rotate_frames.size())
	editor._press_moved = true
	var t0 := Time.get_ticks_usec()
	edit_ops._on_pointer_released(Vector2(float(e0.get("x", 0.0)) + 1.5, float(e0.get("y", 0.0))),
		Vector2(640, 360), MOUSE_BUTTON_LEFT, {})
	var rot_release := float(Time.get_ticks_usec() - t0) / 1000.0
	var rot_after: float = await _frame_ms()
	print("[probe] ROTATION mesh : frame moyenne pendant drag %s (pire %s) · release %s · frame+1 %s" % [
		_t(rot_avg), _t(rot_max), _t(rot_release), _t(rot_after)])

	# --- B. MULTI-SÉLECTION par Ctrl+clic (10 objets) ------------------------
	doc.clear_selection()
	await process_frame
	var t_sel := Time.get_ticks_usec()
	var sel_frames: Array = []
	for i in range(mini(10, ids.size())):
		doc.toggle_selection(str(ids[i]))
		sel_frames.append(await _frame_ms())
	var sel_total := float(Time.get_ticks_usec() - t_sel) / 1000.0
	var sel_avg := sel_total / float(sel_frames.size())
	print("[probe] MULTI-SÉLECTION (10 Ctrl+clic) : total %s · %s / clic · frame max %s" % [
		_t(sel_total), _t(sel_avg), _t(sel_frames.max())])
	await process_frame

	# --- C. DÉPLACEMENT MULTIPLE (10 objets) : drag live + commit -----------
	var multi: Array = ids.slice(0, mini(10, ids.size()))
	var origins := {}
	for mid in multi:
		var e: Dictionary = doc.get_element(str(mid))
		origins[str(mid)] = Vector2(float(e.get("x", 0.0)), float(e.get("y", 0.0)))
	editor._press_mode = "move"
	editor._live_incremental = true
	editor._press_start_grid = origins[str(multi[0])]
	editor._drag_ids = multi.duplicate()
	editor._drag_origins = origins
	var multi_frames: Array = []
	for i in range(10):
		var grid: Vector2 = (origins[str(multi[0])] as Vector2) + Vector2(0.05 * float(i + 1), 0.0)
		edit_ops._on_pointer_moved(grid, Vector2(640, 360), {})
		multi_frames.append(await _frame_ms())
	editor._press_moved = true
	var mavg := 0.0
	for f in multi_frames:
		mavg += float(f)
	mavg /= float(multi_frames.size())
	t0 = Time.get_ticks_usec()
	edit_ops._on_pointer_released((origins[str(multi[0])] as Vector2) + Vector2(0.5, 0.0),
		Vector2(640, 360), MOUSE_BUTTON_LEFT, {})
	var multi_release := float(Time.get_ticks_usec() - t0) / 1000.0
	var multi_after: float = await _frame_ms()
	print("[probe] DÉPLACEMENT x%d : frame moyenne %s · release %s · frame+1 %s" % [
		multi.size(), _t(mavg), _t(multi_release), _t(multi_after)])

	# --- D. REBUILD ISOLÉ outliner / inspecteur ------------------------------
	t0 = Time.get_ticks_usec()
	editor._outliner.rebuild()
	print("[probe] outliner.rebuild()          %s" % _t(float(Time.get_ticks_usec() - t0) / 1000.0))
	t0 = Time.get_ticks_usec()
	editor._inspector.rebuild()
	print("[probe] inspector.rebuild()         %s" % _t(float(Time.get_ticks_usec() - t0) / 1000.0))

	# --- E. ÉDITION MULTI-SÉLECTION (rotation via inspecteur) ----------------
	doc.set_selection(multi)
	await process_frame
	t0 = Time.get_ticks_usec()
	doc.modify_selection({"display": {"rotation": 45.0}}, "Rotation")
	var multi_edit := float(Time.get_ticks_usec() - t0) / 1000.0
	var multi_edit_after: float = await _frame_ms()
	print("[probe] ÉDITION MULTI x%d (modify_selection) : handler %s · frame+1 %s" % [
		multi.size(), _t(multi_edit), _t(multi_edit_after)])

	editor.queue_free()
	await process_frame
	print("[probe] DONE")
	quit(0)
