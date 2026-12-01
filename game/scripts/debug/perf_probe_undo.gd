extends SceneTree

## Sonde (Lead) — undo/redo ciblé : un déplacement annulé et une retouche de
## terrain annulée ne doivent plus coûter un rebuild complet.
##
## Lancement :
##   godot --headless --path game --script res://scripts/debug/perf_probe_undo.gd

const MAP_BUILDER := preload("res://scripts/debug/cite_eau_boot.gd")


func _init() -> void:
	call_deferred("_run")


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
	var id := ""
	for elem in doc.elements_sorted():
		if str((elem as Dictionary).get("kind", "")) == "mesh":
			id = str((elem as Dictionary).get("id", ""))
			break
	var x0 := float(doc.get_element(id).get("x", 0.0))

	# --- Undo d'un déplacement ---------------------------------------------
	doc.begin_transaction()
	doc.modify_element(id, {"x": x0 + 2.0}, "Déplacement sonde")
	doc.commit_transaction()
	await process_frame
	editor._sync_engine(false, PackedStringArray(["all"]))
	var t0 := Time.get_ticks_usec()
	editor._do_undo()
	var undo_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var st: Dictionary = editor.get_last_rebuild_stats()
	print("[probe] undo déplacement : %.1f ms · sync_ms=%s layers=%s · x restauré=%.2f (attendu %.2f)" % [
		undo_ms, str(st.get("sync_ms", "?")), str(st.get("sync_layers_text", "")),
		float(doc.get_element(id).get("x", 0.0)), x0])

	# --- Undo d'une retouche de terrain ------------------------------------
	var heights: Array = doc.terrain_heights()
	var before_h := float(heights[0])
	doc.apply_terrain_heights({0: before_h + 0.5}, "Relief sonde")
	await process_frame
	t0 = Time.get_ticks_usec()
	editor._do_undo()
	var undo_terrain := float(Time.get_ticks_usec() - t0) / 1000.0
	st = editor.get_last_rebuild_stats()
	print("[probe] undo terrain : %.1f ms · sync_ms=%s layers=%s · h0=%.3f (attendu %.3f)" % [
		undo_terrain, str(st.get("sync_ms", "?")), str(st.get("sync_layers_text", "")),
		float(doc.terrain_heights()[0]), before_h])

	editor.queue_free()
	await process_frame
	print("[probe] DONE")
	quit(0)
