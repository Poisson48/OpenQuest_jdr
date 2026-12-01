extends SceneTree

## Sonde (Lead) — outil Rivière : vérifie que le maillage d'eau créé reste borné
## à la carte (pas de triangles géants) et que le lit creusé ne corrompt pas le
## terrain. Sortie [probe].
##
## Lancement :
##   godot --headless --path game --script res://scripts/debug/perf_probe_river.gd

const MAP_BUILDER := preload("res://scripts/debug/cite_eau_boot.gd")
const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")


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
	var engine = editor._engine
	var edit_ops = editor._edit_ops
	var doc = editor.doc
	print("[probe] heights avant : min=%.2f max=%.2f" % [_hmin(doc), _hmax(doc)])

	editor._set_tool(ToolsScript.WATER_RIVER)
	await process_frame
	var from := Vector2(8.0, 20.0)
	var to := Vector2(28.0, 20.0)
	edit_ops._on_pointer_pressed(from, engine.grid_to_screen(from.x, from.y), MOUSE_BUTTON_LEFT, {})
	for i in range(1, 16):
		var p := from.lerp(to, float(i) / 15.0)
		edit_ops._on_pointer_moved(p, engine.grid_to_screen(p.x, p.y), {})
	edit_ops._on_pointer_released(to, engine.grid_to_screen(to.x, to.y), MOUSE_BUTTON_LEFT, {})
	for _i in range(3):
		await process_frame
	print("[probe] heights après : min=%.2f max=%.2f" % [_hmin(doc), _hmax(doc)])
	print("[probe] bassins : %s" % str(_kinds(doc)))

	var layer = engine._water_layer
	var map_rect := Rect2(0.0, 0.0, float(doc.map_data.get("width", 0)), float(doc.map_data.get("height", 0)))
	var worst := 0.0
	var meshes := 0
	if layer != null:
		for node in layer.find_children("*", "MeshInstance3D", true, false):
			var mi := node as MeshInstance3D
			if mi.mesh == null:
				continue
			meshes += 1
			var box := mi.mesh.get_aabb()
			var ext := maxf(box.size.x, maxf(box.size.y, box.size.z))
			worst = maxf(worst, ext)
			var verts := 0
			for s in range(mi.mesh.get_surface_count()):
				var arr := mi.mesh.surface_get_arrays(s)
				if arr.size() > 0 and arr[Mesh.ARRAY_VERTEX] != null:
					verts += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			print("[probe] eau mesh %s : pos=%s size=%s verts=%d surf=%d" % [
				str(mi.name), str(box.position), str(box.size), verts,
				mi.mesh.get_surface_count()])
	print("[probe] %d MeshInstance3D d'eau · plus grande étendue=%.2f cases (carte %.0fx%.0f)" % [
		meshes, worst, map_rect.size.x, map_rect.size.y])

	# Carte d'eau fournie au shader du terrain.
	var wlayer = engine._water_layer
	if wlayer != null and wlayer.has_method("get_water_map_texture"):
		var wtex = wlayer.call("get_water_map_texture")
		if wtex != null and (wtex as Texture2D).get_image() != null:
			var wimg: Image = (wtex as Texture2D).get_image()
			var minx := 99999
			var miny := 99999
			var maxx := -1
			var maxy := -1
			var n := 0
			for y in range(wimg.get_height()):
				for x in range(wimg.get_width()):
					if wimg.get_pixel(x, y).g >= 0.5:
						n += 1
						minx = mini(minx, x)
						miny = mini(miny, y)
						maxx = maxi(maxx, x)
						maxy = maxi(maxy, y)
			print("[probe] water_map %dx%d · cases masquées=%d · bbox=(%d,%d)-(%d,%d)" % [
				wimg.get_width(), wimg.get_height(), n, minx, miny, maxx, maxy])
			wimg.save_png(ProjectSettings.globalize_path("res://water_map_probe.png"))

	# Extrait du bassin rivière créé.
	for body in doc.water_bodies():
		var b: Dictionary = body
		if str(b.get("kind", "")) == "river":
			var path: Array = b.get("path", [])
			print("[probe] bassin rivière : %d points, width=%.2f, depth=%.2f, bed=%.2f" % [
				path.size(), float(b.get("width", 0.0)), float(b.get("depth", 0.0)),
				float(b.get("bed", 0.0))])
			if not path.is_empty():
				print("[probe]  premier=%s dernier=%s" % [str(path[0]), str(path[path.size() - 1])])

	editor.queue_free()
	await process_frame
	print("[probe] DONE")
	quit(0)


func _hmin(doc) -> float:
	var h: Array = doc.terrain_heights()
	var m := INF
	for v in h:
		m = minf(m, float(v))
	return m


func _hmax(doc) -> float:
	var h: Array = doc.terrain_heights()
	var m := -INF
	for v in h:
		m = maxf(m, float(v))
	return m


func _kinds(doc) -> Array:
	var out: Array = []
	for body in doc.water_bodies():
		out.append(str((body as Dictionary).get("kind", "?")))
	return out
