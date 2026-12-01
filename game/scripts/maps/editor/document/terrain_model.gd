extends RefCounted

## Modèle terrain : tuiles, hauteurs, pinceau, flatten, resize.
##
## Module pur extrait de `map_edit_document.gd` (V1) : reçoit le document
## (`_doc`) et opère sur son état, comme l'ancien code.

const DocumentDefs := preload("res://scripts/maps/editor/document/document_defs.gd")
const DirtyLayersScript := preload("res://scripts/core/maps/dirty_layers.gd")

var _doc

func _init(doc = null) -> void:
	_doc = doc

func paint_tiles(cells: Dictionary) -> void:
	if cells.is_empty():
		return
	var tiles: Array = _doc.map_data.get("tiles", [])
	var before: Dictionary = {}
	var after: Dictionary = {}
	for key in cells.keys():
		var idx = int(key)
		if idx < 0 or idx >= tiles.size():
			continue
		var new_value = str(cells[key])
		if str(tiles[idx]) == new_value:
			continue
		before[str(idx)] = tiles[idx]
		after[str(idx)] = new_value
		tiles[idx] = new_value
	if after.is_empty():
		return
	_doc.map_data["tiles"] = tiles
	_doc._push_delta({"type": DocumentDefs.D_TILES, "before": before, "after": after})
	_doc._notify("tiles", DirtyLayersScript.of("tiles"))


func get_tile_at(cx: int, cy: int) -> String:
	var w: int = int(_doc.map_data.get("width", 16))
	var h: int = int(_doc.map_data.get("height", 12))
	if cx < 0 or cy < 0 or cx >= w or cy >= h:
		return ""
	var tiles: Array = _doc.map_data.get("tiles", [])
	var idx = cy * w + cx
	if idx < 0 or idx >= tiles.size():
		return ""
	return str(tiles[idx])


func terrain_size() -> Vector2i:
	return Vector2i(int(_doc.map_data.get("width", 16)), int(_doc.map_data.get("height", 12)))


func _terrain_buffer() -> Array:
	var size = terrain_size()
	var expected: int = size.x * size.y
	var heights: Array = _doc.map_data.get("terrainHeights", [])
	if typeof(heights) != TYPE_ARRAY:
		heights = []
	if heights.size() != expected:
		var resized: Array = []
		resized.resize(expected)
		resized.fill(0.0)
		for i in range(mini(heights.size(), expected)):
			resized[i] = float(heights[i])
		heights = resized
		_doc.map_data["terrainHeights"] = heights
	return heights


func terrain_heights() -> Array:
	return _terrain_buffer().duplicate()


func has_terrain_relief() -> bool:
	for value in _terrain_buffer():
		if absf(float(value)) > 0.001:
			return true
	return false


func terrain_height(cx: int, cy: int) -> float:
	var size = terrain_size()
	if cx < 0 or cy < 0 or cx >= size.x or cy >= size.y:
		return 0.0
	var heights = _terrain_buffer()
	var idx: int = cy * size.x + cx
	return float(heights[idx]) if idx < heights.size() else 0.0


func set_terrain_height(cx: int, cy: int, value: float, note: String = "Relief") -> void:
	var size = terrain_size()
	if cx < 0 or cy < 0 or cx >= size.x or cy >= size.y:
		return
	var heights = _terrain_buffer()
	var idx: int = cy * size.x + cx
	var clamped = clampf(value, -2.0, 12.0)
	if is_equal_approx(float(heights[idx]), clamped):
		return
	_doc._push_delta({
		"type": DocumentDefs.D_TERRAIN,
		"before": {str(idx): heights[idx]},
		"after": {str(idx): clamped},
		"note": note,
	})
	heights[idx] = clamped
	_doc.map_data["terrainHeights"] = heights
	_doc._notify("terrain", DirtyLayersScript.of("terrain"))


func apply_terrain_heights(targets: Dictionary, note: String) -> void:
	var heights = _terrain_buffer()
	var before: Dictionary = {}
	var after: Dictionary = {}
	for key in targets:
		var idx = int(key)
		var current = float(heights[idx])
		var next = clampf(float(targets[key]), -2.0, 12.0)
		if absf(next - current) < 0.001:
			continue
		before[str(idx)] = current
		after[str(idx)] = next
		heights[idx] = next
	if after.is_empty():
		return
	_doc._push_delta({"type": DocumentDefs.D_TERRAIN, "before": before, "after": after, "note": note})
	_doc._notify("terrain", DirtyLayersScript.of("terrain"))


func paint_terrain_brush(center: Vector2, radius: float, strength: float,
		mode: String = "raise", note: String = "Relief") -> void:
	var size = terrain_size()
	var heights = _terrain_buffer()
	var r = maxf(0.5, radius)
	var min_x = maxi(0, int(floor(center.x - r)))
	var max_x = mini(size.x - 1, int(ceil(center.x + r)))
	var min_y = maxi(0, int(floor(center.y - r)))
	var max_y = mini(size.y - 1, int(ceil(center.y + r)))
	if min_x > max_x or min_y > max_y:
		return
	var target = terrain_height(int(round(center.x)), int(round(center.y)))
	var before: Dictionary = {}
	var after: Dictionary = {}
	for cy in range(min_y, max_y + 1):
		for cx in range(min_x, max_x + 1):
			# Coordonnées grille centrées case : la case (cx,cy) est au point (cx,cy).
			var d = Vector2(cx, cy).distance_to(center)
			if d > r:
				continue
			var mask = clampf(1.0 - d / r, 0.0, 1.0)
			mask = mask * mask  # bord doux
			var idx: int = cy * size.x + cx
			var current = float(heights[idx])
			var next = current
			match mode:
				"lower":
					next = current - strength * mask
				"flatten":
					next = lerp(current, target, clampf(mask * 0.65, 0.0, 1.0))
				"smooth":
					next = lerp(current, _doc._terrain_neighbor_average(heights, size, cx, cy), clampf(mask * 0.7, 0.0, 1.0))
				_:
					next = current + strength * mask
			next = clampf(next, -2.0, 12.0)
			if absf(next - current) < 0.001:
				continue
			before[str(idx)] = current
			after[str(idx)] = next
			heights[idx] = next
	if after.is_empty():
		return
	_doc.map_data["terrainHeights"] = heights
	_doc._push_delta({"type": DocumentDefs.D_TERRAIN, "before": before, "after": after, "note": note})
	_doc._notify("terrain", DirtyLayersScript.of("terrain"))


func flatten_terrain_rect(rect: Rect2, target: float, note: String = "Emprise aplatie") -> void:
	var size = terrain_size()
	var heights = _terrain_buffer()
	var min_x = maxi(0, int(floor(rect.position.x)))
	var max_x = mini(size.x - 1, int(ceil(rect.end.x)) - 1)
	var min_y = maxi(0, int(floor(rect.position.y)))
	var max_y = mini(size.y - 1, int(ceil(rect.end.y)) - 1)
	if min_x > max_x or min_y > max_y:
		return
	var clamped = clampf(target, -2.0, 12.0)
	var before: Dictionary = {}
	var after: Dictionary = {}
	for cy in range(min_y, max_y + 1):
		for cx in range(min_x, max_x + 1):
			var idx: int = cy * size.x + cx
			var current = float(heights[idx])
			if absf(current - clamped) < 0.001:
				continue
			before[str(idx)] = current
			after[str(idx)] = clamped
			heights[idx] = clamped
	if after.is_empty():
		return
	_doc.map_data["terrainHeights"] = heights
	_doc._push_delta({"type": DocumentDefs.D_TERRAIN, "before": before, "after": after, "note": note})
	_doc._notify("terrain", DirtyLayersScript.of("terrain"))


func clear_all_terrain(note: String = "Nivellement") -> void:
	var heights = _terrain_buffer()
	var before: Dictionary = {}
	var after: Dictionary = {}
	for i in range(heights.size()):
		var current = float(heights[i])
		if absf(current) < 0.001:
			continue
		before[str(i)] = current
		after[str(i)] = 0.0
		heights[i] = 0.0
	if after.is_empty():
		return
	_doc.map_data["terrainHeights"] = heights
	_doc._push_delta({"type": DocumentDefs.D_TERRAIN, "before": before, "after": after, "note": note})
	_doc._notify("terrain", DirtyLayersScript.of("terrain"))


func resize_grid(new_w: int, new_h: int) -> void:
	var old_w: int = int(_doc.map_data.get("width", 16))
	var old_h: int = int(_doc.map_data.get("height", 12))
	if new_w == old_w and new_h == old_h:
		return
	var old_tiles: Array = _doc.map_data.get("tiles", [])
	var fill = str(old_tiles[0]) if not old_tiles.is_empty() else "floor"
	var new_tiles: Array = []
	new_tiles.resize(new_w * new_h)
	for y in range(new_h):
		for x in range(new_w):
			var value = fill
			if x < old_w and y < old_h:
				var idx = y * old_w + x
				if idx < old_tiles.size():
					value = str(old_tiles[idx])
			new_tiles[y * new_w + x] = value
	# Le relief et les matières peintes suivent le redimensionnement (contenu
	# conservé en haut à gauche, nouvelles cases en herbe / hauteur 0).
	var old_heights: Array = _doc.map_data.get("terrainHeights", [])
	var new_heights: Array = []
	new_heights.resize(new_w * new_h)
	new_heights.fill(0.0)
	var old_materials: Array = _doc.map_data.get("terrainMaterials", [])
	var new_materials: Array = []
	new_materials.resize(new_w * new_h)
	new_materials.fill(DocumentDefs.MATERIAL_GRASS)
	for y in range(mini(new_h, old_h)):
		for x in range(mini(new_w, old_w)):
			var old_idx = y * old_w + x
			var new_idx = y * new_w + x
			if old_idx < old_heights.size():
				new_heights[new_idx] = float(old_heights[old_idx])
			if old_idx < old_materials.size():
				new_materials[new_idx] = clampi(int(old_materials[old_idx]), DocumentDefs.MATERIAL_GRASS, DocumentDefs.MATERIAL_SAND)
	_doc.begin_transaction()
	_doc.set_meta_values({
		"width": new_w, "height": new_h, "tiles": new_tiles,
		"terrainHeights": new_heights, "terrainMaterials": new_materials,
	}, "Redimensionnement")
	_doc.commit_transaction()

