extends SceneTree

## Sonde TEMPORAIRE de parite (round 9, decoupe graph_link_overlay.gd).
## Charge l'editeur de scenario (scenario demo-valbois), force un rebuild de
## l'overlay des liens et imprime des hashes de la geometrie calculee (points de
## cable, ancres, peignes, styles, cadres d'actes, infos de noeuds).
## Supprimee apres verification.

func _init() -> void:
	call_deferred("_run")

func _wait_nodes(n: int) -> void:
	for _i in range(120):
		await process_frame
		if current_scene != null and current_scene.get_tree() != null:
			var root := current_scene
			if root and _graph() != null:
				var count := 0
				for c in _graph().get_children():
					if c is GraphNode and is_instance_valid(c) and not c.is_queued_for_deletion():
						count += 1
				if count >= n:
					return

func _graph() -> GraphEdit:
	if current_scene == null:
		return null
	return current_scene.get_node_or_null("%GraphEdit") as GraphEdit

func _find_overlay() -> Control:
	var ge := _graph()
	if ge == null:
		return null
	for child in ge.get_children():
		if child is Control and child.name == "GraphLinkOverlay":
			return child
	return null

func _points_hash(points: PackedVector2Array) -> int:
	var parts := PackedStringArray()
	for p in points:
		parts.append("%.4f,%.4f" % [p.x, p.y])
	return hash("|".join(parts))

func _run() -> void:
	await process_frame
	var gd = get_root().get_node("GameData")
	gd.editor_scenario_id = "demo-valbois"
	change_scene_to_file("res://scenes/scenario_editor.tscn")
	for _i in range(200):
		await process_frame
		if current_scene != null and _graph() != null:
			var count := 0
			for c in _graph().get_children():
				if c is GraphNode and is_instance_valid(c) and not c.is_queued_for_deletion():
					count += 1
			if count >= 9:
				break
	await process_frame
	await process_frame

	var overlay := _find_overlay()
	print("OVERLAY=", overlay != null)
	if overlay == null:
		print("PARITY_DONE")
		quit(0)
		return
	overlay.call("force_rebuild")
	await process_frame
	await process_frame

	var edges: Array = overlay.call("get_debug_edges")
	print("EDGES=", edges.size())
	var acc := PackedStringArray()
	var styles := PackedStringArray()
	var labels := PackedStringArray()
	for e in edges:
		var pts: PackedVector2Array = e.get("points", PackedVector2Array())
		acc.append("%s>%s:%d:%d" % [str(e.get("from_id", "")), str(e.get("to_id", "")),
			pts.size(), _points_hash(pts)])
		styles.append("%s|%s|%.3f|%s" % [str(e.get("from_id", "")), str(e.get("to_id", "")),
			e.get("fan_out", 0.0), str(e.get("kernel", ""))])
		labels.append(str(overlay.call("_label_text", e)))
	print("EDGES_HASH=", hash("|".join(acc)))
	print("FANS_HASH=", hash("|".join(styles)))
	print("LABELS_HASH=", hash("|".join(labels)))
	# details de chaque arete : points + mid + label_pos + couleur + largeur
	var detail := PackedStringArray()
	for e in edges:
		var pts: PackedVector2Array = e.get("points", PackedVector2Array())
		var mid: Vector2 = e.get("mid", Vector2.ZERO)
		var lp: Vector2 = e.get("label_pos", Vector2.ZERO)
		detail.append("%s>%s|%d|%d|%.3f,%.3f|%.3f,%.3f|%s|%.2f|%d|%d|%.3f|%.3f" % [
			str(e.get("from_id", "")), str(e.get("to_id", "")), pts.size(), _points_hash(pts),
			mid.x, mid.y, lp.x, lp.y,
			(e.get("color", Color.WHITE) as Color).to_html(false),
			float(e.get("width", 0.0)), int(e.get("hits", 0)),
			1 if bool(e.get("default", false)) else 0,
			float(e.get("fan_in", 0.0)), float(e.get("fan_out", 0.0))])
	print("DETAIL_HASH=", hash("|".join(detail)))

	var infos: Array = overlay.call("get_debug_node_infos")
	var ninfo := PackedStringArray()
	for info in infos:
		var r: Rect2 = info.get("rect", Rect2())
		var op: Vector2 = info.get("out_port", Vector2.ZERO)
		var ip: Vector2 = info.get("in_port", Vector2.ZERO)
		ninfo.append("%s|%.3f,%.3f,%.3f,%.3f|%.3f,%.3f|%.3f,%.3f" % [
			str(info.get("scene_id", "")), r.position.x, r.position.y, r.size.x, r.size.y,
			op.x, op.y, ip.x, ip.y])
	print("NODE_INFOS=", infos.size(), " INFOS_HASH=", hash("|".join(ninfo)))

	var frames: Array = overlay.call("get_debug_act_frames")
	var finfo := PackedStringArray()
	for f in frames:
		var r: Rect2 = f.get("rect", Rect2())
		finfo.append("%s|%.3f,%.3f,%.3f,%.3f" % [str(f.get("label", "")),
			r.position.x, r.position.y, r.size.x, r.size.y])
	print("ACT_FRAMES=", frames.size(), " FRAMES_HASH=", hash("|".join(finfo)))

	var stats: Dictionary = overlay.call("get_routing_stats")
	print("STATS_KEYS_HASH=", hash(str(stats.keys())))
	print("STATS=", str(stats))
	print("PARITY_DONE")
	quit(0)
