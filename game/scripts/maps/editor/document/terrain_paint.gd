extends RefCounted

## Peinture du terrain : rivières, chemins, spline, matières du sol, seau.
##
## Module pur extrait de `map_edit_document.gd` (V1) : reçoit le document
## (`_doc`) et opère sur son état, comme l'ancien code.

const DocumentDefs := preload("res://scripts/maps/editor/document/document_defs.gd")
const DirtyLayersScript := preload("res://scripts/core/maps/dirty_layers.gd")
const DocumentHelpers := preload("res://scripts/maps/editor/document/document_helpers.gd")

var _doc

func _init(doc = null) -> void:
	_doc = doc

func carve_path(points: Array, width: float, depth: float = 0.055,
		note: String = "Chemin") -> Dictionary:
	if points.size() < 2:
		return {}
	var size = _doc.terrain_size()
	var heights = _doc._terrain_buffer()
	var half = maxf(0.3, width * 0.5)
	var feather = clampf(width * 0.28, 0.2, 0.8)
	var d = clampf(depth, 0.0, 0.25)
	if d <= 0.0:
		return {}
	var min_x = size.x
	var max_x = 0
	var min_y = size.y
	var max_y = 0
	for p_variant in points:
		var p: Vector2 = p_variant
		min_x = mini(min_x, int(floor(p.x - half - feather)))
		max_x = maxi(max_x, int(ceil(p.x + half + feather)))
		min_y = mini(min_y, int(floor(p.y - half - feather)))
		max_y = maxi(max_y, int(ceil(p.y + half + feather)))
	min_x = maxi(0, min_x)
	min_y = maxi(0, min_y)
	max_x = mini(size.x - 1, max_x)
	max_y = mini(size.y - 1, max_y)
	var before: Dictionary = {}
	var after: Dictionary = {}
	for cy in range(min_y, max_y + 1):
		for cx in range(min_x, max_x + 1):
			var p = Vector2(cx, cy)
			var dist = DocumentHelpers._distance_to_polyline(p, points)
			if dist > half + feather:
				continue
			var falloff = 1.0
			if dist > half:
				falloff = 1.0 - smoothstep(0.0, feather, dist - half)
			var idx: int = cy * size.x + cx
			var current = float(heights[idx])
			var next = clampf(current - d * falloff, -2.0, 12.0)
			if absf(next - current) < 0.0005:
				continue
			before[str(idx)] = current
			after[str(idx)] = next
			heights[idx] = next
	if after.is_empty():
		return before
	_doc.map_data["terrainHeights"] = heights
	_doc._push_delta({"type": DocumentDefs.D_TERRAIN, "before": before, "after": after, "note": note})
	_doc._notify("terrain", DirtyLayersScript.of("terrain"))
	return before


func paint_path_material(points: Array, width: float, material: int,
		seed: int = 1, note: String = "Chemin") -> void:
	if points.size() < 2:
		return
	var size = _doc.terrain_size()
	var materials = _material_buffer()
	var half = maxf(0.3, width * 0.5)
	var feather = clampf(width * 0.45, 0.3, 1.2)
	var min_x = size.x
	var max_x = 0
	var min_y = size.y
	var max_y = 0
	for p_variant in points:
		var p: Vector2 = p_variant
		min_x = mini(min_x, int(floor(p.x - half - feather)))
		max_x = maxi(max_x, int(ceil(p.x + half + feather)))
		min_y = mini(min_y, int(floor(p.y - half - feather)))
		max_y = maxi(max_y, int(ceil(p.y + half + feather)))
	min_x = maxi(0, min_x)
	min_y = maxi(0, min_y)
	max_x = mini(size.x - 1, max_x)
	max_y = mini(size.y - 1, max_y)
	var before: Dictionary = {}
	var after: Dictionary = {}
	var target = clampi(material, DocumentDefs.MATERIAL_GRASS, DocumentDefs.MATERIAL_SAND)
	for cy in range(min_y, max_y + 1):
		for cx in range(min_x, max_x + 1):
			var p = Vector2(cx, cy)
			var dist = DocumentHelpers._distance_to_polyline(p, points)
			var wobble = 1.0 + 0.13 * sin(float(cx) * 1.7 + float(cy) * 0.9 + float(seed) * 0.37)
			var half_var = half * wobble
			if dist > half_var + feather:
				continue
			var edge = 1.0
			if dist > half_var:
				edge = 1.0 - smoothstep(0.0, feather, dist - half_var)
			# Bords déchiquetés : certaines cases de bordure restent herbe.
			var hash_noise = sin(float(cx) * 12.9898 + float(cy) * 78.233 + float(seed)) * 43758.5453
			hash_noise = hash_noise - floor(hash_noise)
			if edge < 0.55 and hash_noise > 0.55:
				continue
			var idx: int = cy * size.x + cx
			if int(materials[idx]) == target:
				continue
			before[str(idx)] = materials[idx]
			after[str(idx)] = target
			materials[idx] = target
	if after.is_empty():
		return
	_doc.map_data["terrainMaterials"] = materials
	_doc._push_delta({"type": DocumentDefs.D_TERRAIN, "before": before, "after": after, "note": note})
	_doc._notify("terrain", DirtyLayersScript.of("terrain"))

func paint_terrain_spline(points: Array, width: float, strength: float,
		mode: String = "ridge", note: String = "Relief (tracé)") -> void:
	if points.size() < 2:
		return
	var size = _doc.terrain_size()
	var heights = _doc._terrain_buffer()
	var w = maxf(0.5, width)
	var min_x = size.x - 1
	var max_x = 0
	var min_y = size.y - 1
	var max_y = 0
	for p_variant in points:
		var p: Vector2 = p_variant
		min_x = mini(min_x, int(floor(p.x - w)))
		max_x = maxi(max_x, int(ceil(p.x + w)))
		min_y = mini(min_y, int(floor(p.y - w)))
		max_y = maxi(max_y, int(ceil(p.y + w)))
	min_x = maxi(0, min_x)
	max_x = mini(size.x - 1, max_x)
	min_y = maxi(0, min_y)
	max_y = mini(size.y - 1, max_y)
	if min_x > max_x or min_y > max_y:
		return
	var target = 0.0
	for p_variant in points:
		var p: Vector2 = p_variant
		target += _doc.terrain_height(int(round(p.x)), int(round(p.y)))
	target /= float(points.size())
	var before: Dictionary = {}
	var after: Dictionary = {}
	for cy in range(min_y, max_y + 1):
		for cx in range(min_x, max_x + 1):
			var best = INF
			for i in range(points.size() - 1):
				var a: Vector2 = points[i]
				var b: Vector2 = points[i + 1]
				best = minf(best, DocumentHelpers._distance_point_segment(Vector2(cx, cy), a, b))
			if best > w:
				continue
			var mask = pow(clampf(1.0 - best / w, 0.0, 1.0), 2.0)
			var idx: int = cy * size.x + cx
			var current = float(heights[idx])
			var next = current
			match mode:
				"valley":
					next = current - strength * mask
				"flatten":
					next = lerpf(current, target, clampf(mask * 0.7, 0.0, 1.0))
				"smooth":
					next = lerpf(current, _terrain_neighbor_average(heights, size, cx, cy), clampf(mask * 0.75, 0.0, 1.0))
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


func fill_all_material(value: int, note: String = "Remplissage du sol") -> void:
	var materials = _material_buffer()
	var target = clampi(value, DocumentDefs.MATERIAL_GRASS, DocumentDefs.MATERIAL_SAND)
	var before: Dictionary = {}
	var after: Dictionary = {}
	for i in range(materials.size()):
		var current = int(materials[i])
		if current == target:
			continue
		before[str(i)] = current
		after[str(i)] = target
		materials[i] = target
	if after.is_empty():
		return
	_doc.map_data["terrainMaterials"] = materials
	_doc._push_delta({"type": DocumentDefs.D_TERRAIN_MATERIAL, "before": before, "after": after, "note": note})
	_doc._notify("terrain_material", DirtyLayersScript.of("ground"))


func _terrain_neighbor_average(heights: Array, size: Vector2i, cx: int, cy: int) -> float:
	var total = 0.0
	var count = 0
	for oy in range(-1, 2):
		for ox in range(-1, 2):
			var x = cx + ox
			var y = cy + oy
			if x < 0 or y < 0 or x >= size.x or y >= size.y:
				continue
			var idx: int = y * size.x + x
			if idx >= 0 and idx < heights.size():
				total += float(heights[idx])
				count += 1
	return total / float(maxi(1, count))



func _material_buffer() -> Array:
	var size = _doc.terrain_size()
	var expected: int = size.x * size.y
	var materials: Array = _doc.map_data.get("terrainMaterials", [])
	if typeof(materials) != TYPE_ARRAY:
		materials = []
	if materials.size() != expected:
		var resized: Array = []
		resized.resize(expected)
		resized.fill(DocumentDefs.MATERIAL_GRASS)
		for i in range(mini(materials.size(), expected)):
			resized[i] = clampi(int(materials[i]), DocumentDefs.MATERIAL_GRASS, DocumentDefs.MATERIAL_SAND)
		materials = resized
		_doc.map_data["terrainMaterials"] = materials
	return materials


func terrain_materials() -> Array:
	return _material_buffer().duplicate()


func terrain_material(cx: int, cy: int) -> int:
	var size = _doc.terrain_size()
	if cx < 0 or cy < 0 or cx >= size.x or cy >= size.y:
		return DocumentDefs.MATERIAL_GRASS
	var materials = _material_buffer()
	var idx: int = cy * size.x + cx
	return int(materials[idx]) if idx < materials.size() else DocumentDefs.MATERIAL_GRASS


func set_terrain_material(cx: int, cy: int, value: int, note: String = "Peinture du sol") -> void:
	var size = _doc.terrain_size()
	if cx < 0 or cy < 0 or cx >= size.x or cy >= size.y:
		return
	var materials = _material_buffer()
	var idx: int = cy * size.x + cx
	var next = clampi(value, DocumentDefs.MATERIAL_GRASS, DocumentDefs.MATERIAL_SAND)
	if int(materials[idx]) == next:
		return
	_doc._push_delta({
		"type": DocumentDefs.D_TERRAIN_MATERIAL,
		"before": {str(idx): int(materials[idx])},
		"after": {str(idx): next},
		"note": note,
	})
	materials[idx] = next
	_doc.map_data["terrainMaterials"] = materials
	_doc._notify("terrain_material", DirtyLayersScript.of("ground"))


func paint_terrain_material_brush(center: Vector2, radius: float, value: int,
		note: String = "Peinture du sol") -> void:
	var size = _doc.terrain_size()
	var materials = _material_buffer()
	var r = maxf(0.5, radius)
	var next = clampi(value, DocumentDefs.MATERIAL_GRASS, DocumentDefs.MATERIAL_SAND)
	var min_x = maxi(0, int(floor(center.x - r)))
	var max_x = mini(size.x - 1, int(ceil(center.x + r)))
	var min_y = maxi(0, int(floor(center.y - r)))
	var max_y = mini(size.y - 1, int(ceil(center.y + r)))
	var before: Dictionary = {}
	var after: Dictionary = {}
	for cy in range(min_y, max_y + 1):
		for cx in range(min_x, max_x + 1):
			if Vector2(cx, cy).distance_to(center) > r:
				continue
			var idx: int = cy * size.x + cx
			if int(materials[idx]) == next:
				continue
			before[str(idx)] = int(materials[idx])
			after[str(idx)] = next
			materials[idx] = next
	if after.is_empty():
		return
	_doc.map_data["terrainMaterials"] = materials
	_doc._push_delta({"type": DocumentDefs.D_TERRAIN_MATERIAL, "before": before, "after": after, "note": note})
	_doc._notify("terrain_material", DirtyLayersScript.of("ground"))



func bucket_fill(cx: int, cy: int, tile_id: String) -> void:
	var w: int = int(_doc.map_data.get("width", 16))
	var h: int = int(_doc.map_data.get("height", 12))
	var target = _doc.get_tile_at(cx, cy)
	if target.is_empty() or target == tile_id:
		return
	var cells: Dictionary = {}
	var queue: Array = [Vector2i(cx, cy)]
	var seen: Dictionary = {}
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_front()
		var key = "%d,%d" % [cell.x, cell.y]
		if seen.has(key):
			continue
		seen[key] = true
		if cell.x < 0 or cell.y < 0 or cell.x >= w or cell.y >= h:
			continue
		if _doc.get_tile_at(cell.x, cell.y) != target:
			continue
		cells[str(cell.y * w + cell.x)] = tile_id
		queue.append(Vector2i(cell.x + 1, cell.y))
		queue.append(Vector2i(cell.x - 1, cell.y))
		queue.append(Vector2i(cell.x, cell.y + 1))
		queue.append(Vector2i(cell.x, cell.y - 1))
	_doc.paint_tiles(cells)

