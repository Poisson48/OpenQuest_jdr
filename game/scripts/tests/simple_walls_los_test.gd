extends SceneTree

## V1.5a — murs dessinables (segments) pour la LOS : pose par glisser dans
## l'éditeur, sérialisation `walls`, segments de vision, portes ouvrables.
## Headless (ligne PASS, exit 0).

const VisionScript := preload("res://scripts/maps/map_vision.gd")

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var md: Node = get_root().get_node("MapData")

	var editor: Control = load("res://scenes/map_viewer/simple_editor.tscn").instantiate()
	get_root().add_child(editor)
	editor.size = Vector2(1280, 800)
	await process_frame
	var blank: Dictionary = md.create_blank_map("walls-los", "general", "local")
	editor.load_map(blank)
	await process_frame

	# ---- Outil Mur présent dans les deux modes ----
	_assert("outil_mur_tuiles", editor._tool_buttons.has("wall"))
	var ill: Dictionary = md.create_illustrated_map("walls-los-ill", "general", "local")
	editor.load_map(ill)
	await process_frame
	_assert("outil_mur_illustre", editor._tool_buttons.has("wall"))

	# ---- Pose d'un mur horizontal par glisser (2,8) → (10,8) ----
	editor.load_map(blank)
	await process_frame
	editor._create_wall(Vector2i(2, 8), Vector2i(10, 8))
	_assert("mur_pose", editor.doc.count_of_kind("wall") == 1)
	var map: Dictionary = editor.apply_to_map_data()
	var walls: Array = map.get("walls", []) as Array
	_assert("walls_serialises", walls.size() == 1)
	var wall: Dictionary = walls[0] if not walls.is_empty() else {}
	_assert("wall_blocks", bool(wall.get("blocksSight", false)))
	_assert("wall_not_door", not bool(wall.get("isDoor", true)))
	var display: Dictionary = wall.get("display", {}) if wall.get("display") is Dictionary else {}
	_assert("wall_rotation", is_equal_approx(float(display.get("rotation", -1.0)), 0.0))
	_assert("wall_length", is_equal_approx(float(wall.get("w", 0.0)), 8.0))

	# ---- Segments de vision ----
	var segments: Array = VisionScript.wall_segments(map)
	_assert("segments_count", segments.size() == 1)
	if segments.size() == 1:
		var seg: Dictionary = segments[0]
		_assert("segment_blocks", bool(seg.get("blocks", false)))
		_assert("segment_a", (seg.get("a", Vector2.ZERO) as Vector2).is_equal_approx(Vector2(2.5, 8.5)))
		_assert("segment_b", (seg.get("b", Vector2.ZERO) as Vector2).is_equal_approx(Vector2(10.5, 8.5)))

	# ---- LOS bloquée par le mur, libre au-delà ----
	_assert("los_bloquee", not VisionScript.has_line_of_sight(map, Vector2(6.5, 4.5), Vector2(6.5, 12.5)))
	_assert("los_libre_hors_mur", VisionScript.has_line_of_sight(map, Vector2(12.5, 4.5), Vector2(12.5, 12.5)))

	# ---- Porte : bloquante fermée, ouverte quand `open` ----
	editor._wall_as_door = true
	editor._create_wall(Vector2i(6, 2), Vector2i(6, 6))
	editor._wall_as_door = false
	_assert("porte_posee", editor.doc.count_of_kind("wall") == 2)
	map = editor.apply_to_map_data()
	_assert("porte_bloque_fermee", not VisionScript.has_line_of_sight(map, Vector2(4.5, 4.5), Vector2(8.5, 4.5)))
	var door_id := ""
	for elem_variant in editor.doc.elements_of_kind("wall"):
		var elem: Dictionary = elem_variant
		if bool(elem.get("isDoor", false)):
			door_id = str(elem.get("id", ""))
	_assert("porte_trouvee", not door_id.is_empty())
	editor.doc.modify_element(door_id, {"open": true}, "Porte ouverte")
	map = editor.apply_to_map_data()
	_assert("porte_ouverte_libre", VisionScript.has_line_of_sight(map, Vector2(4.5, 4.5), Vector2(8.5, 4.5)))

	# ---- Undo : l'ouverture est annulée (porte refermée), puis la porte
	# est retirée par un second undo, le mur d'origine reste. ----
	editor.doc.undo()
	map = editor.apply_to_map_data()
	_assert("undo_ouverture", (map.get("walls", []) as Array).size() == 2)
	_assert("undo_referme", not VisionScript.has_line_of_sight(map, Vector2(4.5, 4.5), Vector2(8.5, 4.5)))
	editor.doc.undo()
	map = editor.apply_to_map_data()
	_assert("undo_porte", (map.get("walls", []) as Array).size() == 1)
	_assert("undo_mur_conserve", not VisionScript.has_line_of_sight(map, Vector2(6.5, 4.5), Vector2(6.5, 12.5)))
	_assert("undo_rayon_porte_libre", VisionScript.has_line_of_sight(map, Vector2(4.5, 4.5), Vector2(8.5, 4.5)))

	editor.queue_free()
	await process_frame
	_finish()

func _assert(name: String, ok: bool) -> void:
	if ok:
		return
	_failed = true
	print("FAIL %s" % name)

func _finish() -> void:
	print("simple_walls_los_test:%s" % ("FAIL" if _failed else "PASS"))
	quit(1 if _failed else 0)
