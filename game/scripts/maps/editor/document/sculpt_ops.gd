extends RefCounted

## Creusements volumétriques + 20 brosses de sculpture 3D.
##
## Module pur extrait de `map_edit_document.gd` (V1) : reçoit le document
## (`_doc`) et opère sur son état, comme l'ancien code.

const DocumentDefs := preload("res://scripts/maps/editor/document/document_defs.gd")
const DirtyLayersScript := preload("res://scripts/core/maps/dirty_layers.gd")
const TerrainCarveField := preload("res://scripts/maps/terrain/terrain_carve_field.gd")

var _doc

func _init(doc = null) -> void:
	_doc = doc

func terrain_carves() -> Array:
	var raw = _doc.map_data.get("terrainCarves", [])
	if typeof(raw) != TYPE_ARRAY:
		raw = []
		_doc.map_data["terrainCarves"] = raw
	return TerrainCarveField.to_json_carves(TerrainCarveField.normalize_carves(raw))


func add_carve(entry: Dictionary, note: String = "Creusement 3D") -> String:
	var carve = TerrainCarveField.to_json_carve(TerrainCarveField.normalize_carve(entry))
	var before = TerrainCarveField.to_json_carves(terrain_carves())
	var after = before.duplicate(true)
	after.append(carve)
	_doc.map_data["terrainCarves"] = after
	_doc._push_delta({"type": DocumentDefs.D_CARVE, "before": before, "after": after, "note": note})
	_doc._notify("terrain", DirtyLayersScript.of("terrain"))
	return str(carve.get("id", ""))


func clear_carves(note: String = "Creusement effacé") -> void:
	var before = TerrainCarveField.to_json_carves(terrain_carves())
	if before.is_empty():
		return
	_doc.map_data["terrainCarves"] = []
	_doc._push_delta({"type": DocumentDefs.D_CARVE, "before": before, "after": [], "note": note})
	_doc._notify("terrain", DirtyLayersScript.of("terrain"))


func _sculpt_support() -> TerrainCarveField:
	var size = _doc.terrain_size()
	if _doc._sculpt_field == null or _doc._sculpt_field.size() != size:
		_doc._sculpt_field = TerrainCarveField.new(
			_doc._terrain_buffer(), size.x, size.y, [], _doc.map_data.get("terrainSculpt", {}))
	return _doc._sculpt_field


func sculpt_stamp(center: Vector3, radius: float, strength: float,
		note: String = "Sculpture 3D", kernel: int = 0,
		angle: float = 0.0, falloff: int = 0,
		smooth_after: float = 0.0) -> void:
	var field = _sculpt_support()
	var delta: Array = field.sculpt_stamp(center, radius, strength, kernel,
		angle, falloff, smooth_after)
	if delta.is_empty():
		return
	_doc.map_data["terrainSculpt"] = field.get_sculpt()
	_doc._push_delta({
		"type": DocumentDefs.D_SCULPT,
		"before": {"mode": "voxels", "values": delta[0]},
		"after": {"mode": "voxels", "values": delta[1]},
		"note": note,
	})
	_doc._notify("terrain", DirtyLayersScript.of("terrain"))


func sculpt_smooth(center: Vector3, radius: float,
		note: String = "Sculpture lissée") -> void:
	var field = _sculpt_support()
	var delta: Array = field.sculpt_smooth(center, radius)
	if delta.is_empty():
		return
	_doc.map_data["terrainSculpt"] = field.get_sculpt()
	_doc._push_delta({
		"type": DocumentDefs.D_SCULPT,
		"before": {"mode": "voxels", "values": delta[0]},
		"after": {"mode": "voxels", "values": delta[1]},
		"note": note,
	})
	_doc._notify("terrain", DirtyLayersScript.of("terrain"))


func sculpt_flatten(center: Vector3, radius: float, target_y: float,
		strength: float = 0.6, note: String = "Sculpture aplanie") -> void:
	var field = _sculpt_support()
	# Les hauteurs de base peuvent avoir bougé (relief classique) : on les
	# rafraîchit pour que la cible d'aplat soit juste.
	field.update_heights(_doc._terrain_buffer())
	var delta: Array = field.sculpt_flatten(center, radius, target_y, strength)
	if delta.is_empty():
		return
	_doc.map_data["terrainSculpt"] = field.get_sculpt()
	_doc._push_delta({
		"type": DocumentDefs.D_SCULPT,
		"before": {"mode": "voxels", "values": delta[0]},
		"after": {"mode": "voxels", "values": delta[1]},
		"note": note,
	})
	_doc._notify("terrain", DirtyLayersScript.of("terrain"))


func clear_sculpt(note: String = "Sculpture effacée") -> void:
	var field = _sculpt_support()
	if not field.has_sculpt():
		return
	var before: Dictionary = field.get_sculpt()
	_doc.map_data["terrainSculpt"] = {}
	_doc._sculpt_field = null
	_doc._push_delta({
		"type": DocumentDefs.D_SCULPT,
		"before": {"mode": "full", "sculpt": before},
		"after": {"mode": "full", "sculpt": {}},
		"note": note,
	})
	_doc._notify("terrain", DirtyLayersScript.of("terrain"))


func sculpt_scrape(center: Vector3, radius: float, target_y: float,
		strength: float = 0.6, note: String = "Sculpture rabotée") -> void:
	var field = _sculpt_support()
	field.update_heights(_doc._terrain_buffer())
	_push_sculpt_delta(field, field.sculpt_scrape(center, radius, target_y, strength), note)


func sculpt_fill(center: Vector3, radius: float, target_y: float,
		strength: float = 0.6, note: String = "Sculpture remplie") -> void:
	var field = _sculpt_support()
	field.update_heights(_doc._terrain_buffer())
	_push_sculpt_delta(field, field.sculpt_fill(center, radius, target_y, strength), note)


func sculpt_pinch(center: Vector3, radius: float,
		strength: float = 0.6, note: String = "Sculpture pincée") -> void:
	var field = _sculpt_support()
	field.update_heights(_doc._terrain_buffer())
	_push_sculpt_delta(field, field.sculpt_pinch(center, radius, strength), note)


func sculpt_layer(center: Vector3, radius: float, target_y: float,
		strength: float = 0.6, note: String = "Sculpture en couches") -> void:
	var field = _sculpt_support()
	field.update_heights(_doc._terrain_buffer())
	_push_sculpt_delta(field, field.sculpt_layer(center, radius, target_y, strength), note)


func sculpt_clay_strips(center: Vector3, radius: float, strength: float,
		angle: float = 0.0, note: String = "Bandes d'argile") -> void:
	var field = _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_clay_strips(center, radius, strength, angle), note)


func sculpt_grab(center: Vector3, radius: float, disp: Vector3,
		note: String = "Sculpture attrapée") -> void:
	var field = _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_warp(center, radius, disp, 0), note)


func sculpt_snake(center: Vector3, radius: float, disp: Vector3,
		anchor: Vector3, note: String = "Sculpture serpent") -> void:
	var field = _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_snake(center, radius, disp, anchor), note)


func sculpt_thumb(center: Vector3, radius: float, disp: Vector3,
		note: String = "Sculpture pouce") -> void:
	var field = _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_warp(center, radius, disp, 0), note)


func sculpt_elastic(center: Vector3, radius: float, disp: Vector3,
		note: String = "Sculpture élastique") -> void:
	var field = _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_warp(center, radius, disp, 2), note)


func sculpt_inflate(center: Vector3, radius: float, strength: float,
		note: String = "Sculpture gonflée") -> void:
	var field = _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_inflate(center, radius, strength), note)


func sculpt_blob(center: Vector3, radius: float, strength: float,
		note: String = "Sculpture boule") -> void:
	var field = _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_blob(center, radius, strength), note)


func sculpt_draw_sharp(center: Vector3, radius: float, strength: float,
		note: String = "Dessin net") -> void:
	var field = _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_stamp(center, radius, strength, 3), note)


func sculpt_boundary(center: Vector3, radius: float,
		note: String = "Bords lissés") -> void:
	var field = _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_boundary(center, radius), note)


func sculpt_simplify(center: Vector3, radius: float,
		note: String = "Sculpture simplifiée") -> void:
	var field = _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_simplify(center, radius), note)


func sculpt_pose(center: Vector3, radius: float, angle: float,
		note: String = "Sculpture pivotée") -> void:
	var field = _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_pose(center, radius, angle), note)


func sculpt_cloth(center: Vector3, radius: float, strength: float,
		note: String = "Sculpture drapée") -> void:
	var field = _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_cloth(center, radius, strength), note)


func _push_sculpt_delta(field, delta: Array, note: String) -> void:
	if delta.is_empty():
		return
	_doc.map_data["terrainSculpt"] = field.get_sculpt()
	_doc._push_delta({
		"type": DocumentDefs.D_SCULPT,
		"before": {"mode": "voxels", "values": delta[0]},
		"after": {"mode": "voxels", "values": delta[1]},
		"note": note,
	})
	_doc._notify("terrain", DirtyLayersScript.of("terrain"))

