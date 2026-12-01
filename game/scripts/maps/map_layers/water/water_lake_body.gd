extends RefCounted

## Module extrait de `MapWater3D` : bassins polygonaux (lacs, mares, canaux).
##
## Accès à l'état partagé et aux helpers de la façade via `_w` (référence au
## nœud `MapWater3D`). Aucune reformulation : le code est déplacé tel quel,
## seules les références aux membres sont qualifiées.

const WaterConfig := preload("res://scripts/maps/map_layers/water/water_config.gd")
const TerrainCarveField := preload("res://scripts/maps/terrain/terrain_carve_field.gd")

## Façade `MapWater3D` (état partagé, helpers non extraits).
var _w

func _init(layer) -> void:
	_w = layer


## Construit un bassin **lac/mare** : polygone de cases, rempli jusqu'à `level`.
func _build_lake_body(body: Dictionary) -> Dictionary:
	var level = float((body as Dictionary).get("level", 0.0))
	var area_raw = (body as Dictionary).get("area", [])
	if not (area_raw is Array):
		return {}
	var poly = PackedVector2Array()
	for p in (area_raw as Array):
		if p is Array and (p as Array).size() >= 2:
			poly.append(Vector2(float((p as Array)[0]), float((p as Array)[1])))
	if poly.size() < 3:
		return {}
	var mesh = _build_polygon_water_mesh(poly, level * _w._cell_size)
	if mesh == null or mesh.get_surface_count() == 0:
		return {}
	# Immersion : les cases du polygone dont le sol visible est sous le niveau.
	var submerged = 0
	var max_depth = 0.0
	var bbox = Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		bbox = bbox.expand(p)
	var x0 = maxi(0, int(floorf(bbox.position.x)))
	var x1 = mini(_w._map_w, int(ceili(bbox.end.x)))
	var y0 = maxi(0, int(floorf(bbox.position.y)))
	var y1 = mini(_w._map_h, int(ceili(bbox.end.y)))
	for cy in range(y0, y1):
		for cx in range(x0, x1):
			if not _point_in_poly(Vector2(float(cx), float(cy)), poly):
				continue
			var depth = level - _w.get_cell_top_surface(cx, cy)
			if depth > WaterConfig.WATER_EPSILON:
				submerged += 1
				max_depth = maxf(max_depth, depth)
	if submerged == 0:
		return {}
	var depth_data = _w._make_body_depth(level, max_depth, poly)
	var speed = float((body as Dictionary).get("flow_speed", 0.10))
	# Direction de courant optionnelle (canaux) : coordonnées monde
	# normalisées, comme l'UV2 du shader. Défaut historique (1, 0).
	var flow_dir = Vector2(1.0, 0.0)
	var raw_dir = (body as Dictionary).get("flow_dir", null)
	if raw_dir is Array and (raw_dir as Array).size() >= 2:
		flow_dir = Vector2(float((raw_dir as Array)[0]), float((raw_dir as Array)[1]))
	var flow_strength = float((body as Dictionary).get("flow_strength", -1.0))
	# Échelle de dérive visuelle : un canal (flow_dir explicite) peut se lire,
	# un lac doit à peine bouger. Surchargeable par bassin (`flow_visual_scale`).
	var visual_scale = float((body as Dictionary).get("flow_visual_scale", -1.0))
	if visual_scale < 0.0:
		var has_dir = raw_dir is Array and (raw_dir as Array).size() >= 2
		visual_scale = WaterConfig.CANAL_FLOW_VISUAL_SCALE if has_dir else WaterConfig.LAKE_FLOW_VISUAL_SCALE
	var mat = _w._make_body_material(depth_data["texture"],
		flow_dir, speed, 0.0, Vector2.ZERO, flow_strength, visual_scale)
	_w._add_body_node(mesh, mat)
	return {
		"mesh": mesh, "material": mat,
		"texture": depth_data["texture"], "image": depth_data["image"],
		"footprint": _w._make_poly_footprint(poly, level),
		"submerged": submerged, "max_depth": max_depth, "level": level,
	}


## Maillage d'un plan de bassin (polygone de cases à hauteur `y_world`),
## triangulé par découpe d'oreilles (polygone simple, concave accepté).
func _build_polygon_water_mesh(poly: PackedVector2Array, y_world: float) -> ArrayMesh:
	var tris = _triangulate_polygon(poly)
	if tris.is_empty():
		return null
	var cell = _w._cell_size
	var inv_w = 1.0 / maxf(float(_w._map_w) * cell, 0.0001)
	var inv_h = 1.0 / maxf(float(_w._map_h) * cell, 0.0001)
	var verts = PackedVector3Array()
	var normals = PackedVector3Array()
	var uvs = PackedVector2Array()
	var uv2s = PackedVector2Array()
	for p in poly:
		var wx = p.x * cell
		var wz = p.y * cell
		verts.append(Vector3(wx, y_world, wz))
		normals.append(Vector3.UP)
		uvs.append(Vector2(p.x, p.y))
		uv2s.append(Vector2(wx * inv_w, wz * inv_h))
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = tris
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Découpe d'oreilles (ear clipping) : renvoie les triplets d'indices.
func _triangulate_polygon(poly: PackedVector2Array) -> PackedInt32Array:
	var out = PackedInt32Array()
	var idx = PackedInt32Array()
	for i in range(poly.size()):
		idx.append(i)
	# Sens constant (aire signée) pour les tests d'oreille.
	var area2 = 0.0
	for i in range(poly.size()):
		var j = (i + 1) % poly.size()
		area2 += poly[i].x * poly[j].y - poly[j].x * poly[i].y
	var guard = poly.size() * poly.size() + 8
	while idx.size() > 3 and guard > 0:
		guard -= 1
		var clipped = false
		for i in range(idx.size()):
			var i0 = idx[(i + idx.size() - 1) % idx.size()]
			var i1 = idx[i]
			var i2 = idx[(i + 1) % idx.size()]
			if not _is_ear(poly, idx, i0, i1, i2, area2):
				continue
			out.append(i0)
			out.append(i1)
			out.append(i2)
			idx.remove_at(i)
			clipped = true
			break
		if not clipped:
			break
	if idx.size() == 3:
		out.append(idx[0])
		out.append(idx[1])
		out.append(idx[2])
	elif idx.size() > 3:
		# Résidu non découpable (auto-intersection) : éventail depuis le centre.
		var center = Vector2.ZERO
		for p in poly:
			center += p
		center /= float(poly.size())
		for i in range(idx.size()):
			out.append(idx[i])
			out.append(idx[(i + 1) % idx.size()])
			out.append(idx[0])
	return out


func _is_ear(poly: PackedVector2Array, idx: PackedInt32Array,
		i0: int, i1: int, i2: int, area2: float) -> bool:
	var a = poly[i0]
	var b = poly[i1]
	var c = poly[i2]
	var cross = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
	# Convexe dans le sens du polygone.
	if area2 > 0.0 and cross <= 0.0:
		return false
	if area2 < 0.0 and cross >= 0.0:
		return false
	# Aucun autre sommet à l'intérieur de l'oreille.
	for k in idx:
		if k == i0 or k == i1 or k == i2:
			continue
		var p = poly[k]
		var d1 = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
		var d2 = (c.x - b.x) * (p.y - b.y) - (c.y - b.y) * (p.x - b.x)
		var d3 = (a.x - c.x) * (p.y - c.y) - (a.y - c.y) * (p.x - c.x)
		if (d1 >= 0.0 and d2 >= 0.0 and d3 >= 0.0) \
				or (d1 <= 0.0 and d2 <= 0.0 and d3 <= 0.0):
			return false
	return true


## Point dans un polygone — sélection des cases du bassin. Délégué à
## `Geometry2D` : la version « ray-casting » maison divisait par
## `max(pj.y - pi.y, eps)`, ce qui faussait le test dès que l'arête descendait
## (bassin à moitié à sec, masque d'eau incomplet).
func _point_in_poly(point: Vector2, poly: PackedVector2Array) -> bool:
	if poly.size() < 3:
		return false
	return Geometry2D.is_point_in_polygon(point, poly)

# ===========================================================================
# Décor de surface : lentilles d'eau + nénuphars (MultiMesh, déterministe)
# ===========================================================================
