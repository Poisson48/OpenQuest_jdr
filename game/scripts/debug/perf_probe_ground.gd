extends SceneTree

## Sonde (Lead) — peinture du SOL (matière) : la synchro ciblée « ground » doit
## remplacer le rebuild complet de ~2,4-2,9 s par un rafraîchissement du splat.
##
## Lancement :
##   godot --headless --path game --script res://scripts/debug/perf_probe_ground.gd

const MAP_BUILDER := preload("res://scripts/debug/cite_eau_boot.gd")
const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")


func _init() -> void:
	call_deferred("_run")


func _t(ms: float) -> String:
	return "%8.1f ms" % ms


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

	# --- A. Synchro ciblée « ground » seule ---------------------------------
	var t0 := Time.get_ticks_usec()
	doc.set_terrain_material(10, 10, 2, "Sonde")
	var set_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	t0 = Time.get_ticks_usec()
	editor._sync_engine(false, PackedStringArray(["ground"]))
	var targeted_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var st: Dictionary = editor.get_last_rebuild_stats()
	print("[probe] sol ciblé : set_terrain_material %s · _sync_engine([ground]) %s · layers=%s moteur=%s" % [
		_t(set_ms), _t(targeted_ms), str(st.get("sync_layers_text", "")),
		str(st.get("engine", {}).get("layers", st.get("engine", {})))])
	await process_frame

	# --- B. Trait réel ground_material (press/move/release) -----------------
	editor._tool = ToolsScript.GROUND_MATERIAL
	editor._press_mode = "none"
	edit_ops._on_pointer_pressed(Vector2(12.0, 12.0), Vector2(640, 360), MOUSE_BUTTON_LEFT, {})
	var t_drag := Time.get_ticks_usec()
	for i in range(6):
		edit_ops._on_pointer_moved(Vector2(12.0 + float(i) * 0.6, 12.0), Vector2(640, 360), {})
	var drag_ms := float(Time.get_ticks_usec() - t_drag) / 1000.0
	print("[probe] avant release : declared=%s pending=%s press_mode=%s" % [str(editor._pending_layers_declared), str(editor._pending_layers), str(editor._press_mode)])
	t0 = Time.get_ticks_usec()
	edit_ops._on_pointer_released(Vector2(15.0, 12.0), Vector2(640, 360), MOUSE_BUTTON_LEFT, {})
	var release_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	st = editor.get_last_rebuild_stats()
	print("[probe] trait réel sol : 6 tampons %s · release %s · sync_ms=%s layers=%s" % [
		_t(drag_ms), _t(release_ms), str(st.get("sync_ms", "?")),
		str(st.get("sync_layers_text", ""))])
	await process_frame

	editor.queue_free()
	await process_frame
	print("[probe] DONE")
	quit(0)
