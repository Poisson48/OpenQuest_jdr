extends SceneTree

## Sonde (Lead) — coût résiduel au release d'un drag et au clic de sélection,
## après correction : commit sans delta (plus de rebuild complet), outliner
## rafraîchi sans rebuild (empreinte de structure), sélection non recalculée si
## identique, rectangle de sélection sans rebuild par frame.
##
## Lancement :
##   godot --headless --path game --script res://scripts/debug/perf_probe_panels.gd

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
	var outliner = editor._outliner
	var inspector = editor._inspector
	print("[probe] carte : %d éléments ; outliner=%s" % [
		doc.elements_sorted().size(), str(outliner != null)])

	var mesh_elem: Dictionary = {}
	for elem in doc.elements_sorted():
		if str(elem.get("kind", "")) == "mesh":
			mesh_elem = elem
			break
	var id := str(mesh_elem.get("id", ""))
	var e0: Dictionary = doc.get_element(id)
	var x0 := float(e0.get("x", 0.0))
	var y0 := float(e0.get("y", 0.0))

	# --- A. 1er clic : sélection (inspector) + outliner ---------------------
	var t0 := Time.get_ticks_usec()
	doc.select_only(id)
	var sel_sync := float(Time.get_ticks_usec() - t0) / 1000.0
	var f1: float = await _frame_ms()
	print("[probe] 1er clic : select_only %s · frame différée %s" % [_t(sel_sync), _t(f1)])
	await process_frame

	# --- B. Rebuild isolé (doit être quasi gratuit maintenant) --------------
	t0 = Time.get_ticks_usec()
	outliner.rebuild()
	print("[probe] outliner.rebuild() isolé        %s" % _t(float(Time.get_ticks_usec() - t0) / 1000.0))
	t0 = Time.get_ticks_usec()
	inspector.rebuild()
	print("[probe] inspector.rebuild() isolé       %s" % _t(float(Time.get_ticks_usec() - t0) / 1000.0))
	await process_frame

	# --- C. Release d'un déplacement RÉEL (delta) ---------------------------
	editor._press_mode = "move"
	editor._live_incremental = true
	editor._press_start_grid = Vector2(x0, y0)
	editor._drag_ids = [id]
	editor._drag_origins = {id: Vector2(x0, y0)}
	editor._press_moved = true
	doc.select_only(id)
	for _i in range(2):
		await process_frame
	t0 = Time.get_ticks_usec()
	edit_ops._on_pointer_moved(Vector2(x0 + 1.0, y0 + 1.0), Vector2(640, 360), {})
	var move_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	t0 = Time.get_ticks_usec()
	edit_ops._on_pointer_released(Vector2(x0 + 1.0, y0 + 1.0), Vector2(640, 360), MOUSE_BUTTON_LEFT, {})
	var release_sync := float(Time.get_ticks_usec() - t0) / 1000.0
	var f2: float = await _frame_ms()
	var f3: float = await _frame_ms()
	print("[probe] release avec delta : move %s · handler %s · frame+1 %s · frame+2 %s" % [
		_t(move_ms), _t(release_sync), _t(f2), _t(f3)])

	# --- D. Release d'un drag SANS delta (relâché sur place) ----------------
	editor._press_mode = "move"
	editor._live_incremental = true
	editor._press_start_grid = Vector2(x0 + 1.0, y0 + 1.0)
	editor._drag_ids = [id]
	editor._drag_origins = {id: Vector2(x0 + 1.0, y0 + 1.0)}
	editor._press_moved = true
	doc.select_only(id)
	for _i in range(2):
		await process_frame
	t0 = Time.get_ticks_usec()
	edit_ops._on_pointer_released(Vector2(x0 + 1.0, y0 + 1.0), Vector2(640, 360), MOUSE_BUTTON_LEFT, {})
	var release_noop := float(Time.get_ticks_usec() - t0) / 1000.0
	var f4: float = await _frame_ms()
	print("[probe] release SANS delta : handler %s · frame+1 %s" % [_t(release_noop), _t(f4)])

	# --- E. Rectangle de sélection : sélection par frame --------------------
	editor._press_mode = "band"
	editor._press_moved = true
	editor._overlay.band_active = true
	editor._band_base_selection.clear()
	var t_band := Time.get_ticks_usec()
	for i in range(8):
		doc.set_selection([id] if i % 2 == 0 else [])
		await process_frame
	var band_total := float(Time.get_ticks_usec() - t_band) / 1000.0
	print("[probe] rectangle : 8 changements de sélection + frames = %s (%.1f ms / frame)" % [
		_t(band_total), band_total / 8.0])
	editor._press_mode = "none"
	editor._overlay.band_active = false

	editor.queue_free()
	await process_frame
	print("[probe] DONE")
	quit(0)
