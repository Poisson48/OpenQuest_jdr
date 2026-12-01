extends Node

## CAPTURES OUTILS EAU (debug) — crée une rivière puis un lac via les vrais
## handlers de l'éditeur, capture le résultat et journalise l'état des bassins.
##
## Lancement :
##   godot --path game --scene <chemin>\game\scenes\debug\ui_water_capture_boot.tscn

const CiteBoot := preload("res://scripts/debug/cite_eau_boot.gd")
const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")


func _ready() -> void:
	var md = get_tree().root.get_node("MapData")
	var map: Dictionary = CiteBoot.build_map(md)
	var editor: Control = (load("res://scenes/map_editor/map_editor.tscn") as PackedScene).instantiate()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(editor)
	await get_tree().process_frame
	editor.load_map(map)
	for _i in range(4):
		await get_tree().process_frame
	var engine = editor._engine
	var edit_ops = editor._edit_ops
	var doc = editor.doc
	print("[water] avant : %d bassin(s) — %s" % [doc.water_bodies().size(),
		str(doc.map_data.get("waterLevel", -1.0))])
	_dump_terrain(engine, "avant")
	await _shot("ui_water_0_avant.png")

	# --- Rivière A : verticale à x=30 (ne croise pas le canal) --------------
	editor._set_tool(ToolsScript.WATER_RIVER)
	await get_tree().process_frame
	var from := Vector2(30.0, 6.0)
	var to := Vector2(30.0, 26.0)
	edit_ops._on_pointer_pressed(from, engine.grid_to_screen(from.x, from.y), MOUSE_BUTTON_LEFT, {})
	for i in range(1, 16):
		var p := from.lerp(to, float(i) / 15.0)
		edit_ops._on_pointer_moved(p, engine.grid_to_screen(p.x, p.y), {})
	edit_ops._on_pointer_released(to, engine.grid_to_screen(to.x, to.y), MOUSE_BUTTON_LEFT, {})
	for _i in range(4):
		await get_tree().process_frame
	print("[water] après rivière : %d bassin(s) — kinds=%s" % [
		doc.water_bodies().size(), str(_kinds(doc))])
	_dump_terrain(engine, "après rivière")
	await _shot("ui_water_1_riviere.png")

	# --- Rivière B : horizontale qui croise le canal (cascades) -------------
	var from2 := Vector2(8.0, 20.0)
	var to2 := Vector2(28.0, 20.0)
	edit_ops._on_pointer_pressed(from2, engine.grid_to_screen(from2.x, from2.y), MOUSE_BUTTON_LEFT, {})
	for i in range(1, 16):
		var p2 := from2.lerp(to2, float(i) / 15.0)
		edit_ops._on_pointer_moved(p2, engine.grid_to_screen(p2.x, p2.y), {})
	edit_ops._on_pointer_released(to2, engine.grid_to_screen(to2.x, to2.y), MOUSE_BUTTON_LEFT, {})
	for _i in range(4):
		await get_tree().process_frame
	print("[water] après rivière canal : %d bassin(s) — kinds=%s" % [
		doc.water_bodies().size(), str(_kinds(doc))])
	await _shot("ui_water_1b_riviere_canal.png")

	# --- Diagnostic : quel calque dessine les « toiles » ? -------------------
	if engine._water_layer != null:
		engine._water_layer.visible = false
		for _i in range(3):
			await get_tree().process_frame
		await _shot("ui_water_4_no_water.png")
		engine._water_layer.visible = true
	if engine._ground != null:
		for child in engine._ground.get_children():
			print("[water] ground child: %s (%s)" % [str(child.name), child.get_class()])
		var cliff = engine._ground.get_node_or_null("CliffSkirt")
		if cliff != null:
			cliff.visible = false
			for _i in range(3):
				await get_tree().process_frame
			await _shot("ui_water_7_no_cliff.png")
			cliff.visible = true
		var slab = engine._ground.get_node_or_null("SlabBase")
		if slab != null:
			slab.visible = false
			for _i in range(3):
				await get_tree().process_frame
			await _shot("ui_water_8_no_slab.png")
			slab.visible = true
	if engine._ground != null:
		engine._ground.visible = false
		for _i in range(3):
			await get_tree().process_frame
		await _shot("ui_water_5_no_ground.png")
		engine._ground.visible = true
	# Diagnostic : texture de berge (shore_tex) fournie par la couche eau au sol.
	if engine._ground != null and engine._ground.has_method("set_shore_texture"):
		engine._ground.call("set_shore_texture", null)
		for _i in range(3):
			await get_tree().process_frame
		await _shot("ui_water_6_no_shore.png")
	# Diagnostic : carte d'eau (caustiques/absorption) et AO d'objets.
	if engine._ground != null:
		var mi := engine._ground.get_child(0) as MeshInstance3D
		if mi != null and mi.material_override is ShaderMaterial:
			var gmat := mi.material_override as ShaderMaterial
			gmat.set_shader_parameter("water_map_enabled", 0.0)
			for _i in range(3):
				await get_tree().process_frame
			await _shot("ui_water_9_no_water_map.png")
			gmat.set_shader_parameter("object_ao_enabled", 0.0)
			for _i in range(3):
				await get_tree().process_frame
			await _shot("ui_water_10_no_ao.png")

	# --- Lac : rectangle (12,4) → (18,9) ------------------------------------
	editor._set_tool(ToolsScript.WATER_LAKE)
	await get_tree().process_frame
	var a := Vector2(12.0, 4.0)
	var b := Vector2(18.0, 9.0)
	edit_ops._on_pointer_pressed(a, engine.grid_to_screen(a.x, a.y), MOUSE_BUTTON_LEFT, {})
	edit_ops._on_pointer_moved(b, engine.grid_to_screen(b.x, b.y), {})
	edit_ops._on_pointer_released(b, engine.grid_to_screen(b.x, b.y), MOUSE_BUTTON_LEFT, {})
	for _i in range(4):
		await get_tree().process_frame
	print("[water] après lac : %d bassin(s) — kinds=%s" % [
		doc.water_bodies().size(), str(_kinds(doc))])
	await _shot("ui_water_2_lac.png")

	# --- Zoom sur la rivière pour voir le rendu -----------------------------
	if engine != null and engine.has_method("focus_grid_rect"):
		engine.focus_grid_rect(Rect2(6.0, 15.0, 24.0, 10.0))
	for _i in range(6):
		await get_tree().process_frame
	await _shot("ui_water_3_riviere_zoom.png")

	get_tree().quit(0)


func _dump_terrain(engine, label: String) -> void:
	if engine == null or engine._ground == null:
		return
	var mi = engine._ground.get_child(0)
	if mi == null or not (mi is MeshInstance3D):
		return
	var mesh: Mesh = (mi as MeshInstance3D).mesh
	if mesh == null:
		return
	var surf: int = mesh.get_surface_count()
	var verts: int = 0
	for s in range(surf):
		var arr: Array = mesh.surface_get_arrays(s)
		if arr.size() > 0 and arr[Mesh.ARRAY_VERTEX] != null:
			verts += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	print("[water] terrain %s : surfaces=%d verts=%d aabb=%s" % [
		label, surf, verts, str(mesh.get_aabb().size)])


func _kinds(doc) -> Array:
	var out: Array = []
	for body in doc.water_bodies():
		out.append(str((body as Dictionary).get("kind", "?")))
	return out


func _shot(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://" + file_name)
	var err := img.save_png(path)
	print("[shot] %s -> %s (err=%d)" % [file_name, path, err])
