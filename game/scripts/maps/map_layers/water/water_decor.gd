extends RefCounted

## Module extrait de `MapWater3D` : décor de surface (lentilles d'eau, nénuphars).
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


func _ensure_decor() -> void:
	if _w._duckweed_mmi == null or not is_instance_valid(_w._duckweed_mmi):
		_w._duckweed_mmi = MultiMeshInstance3D.new()
		_w._duckweed_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_w._duckweed_mmi.visible = false
		_w.add_child(_w._duckweed_mmi)
	if _w._lily_mmi == null or not is_instance_valid(_w._lily_mmi):
		_w._lily_mmi = MultiMeshInstance3D.new()
		_w._lily_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_w._lily_mmi.visible = false
		_w.add_child(_w._lily_mmi)


func _clear_decor() -> void:
	_w._duckweed_count = 0
	_w._lily_count = 0
	if _w._duckweed_mmi != null and is_instance_valid(_w._duckweed_mmi):
		_w._duckweed_mmi.multimesh = null
		_w._duckweed_mmi.visible = false
	if _w._lily_mmi != null and is_instance_valid(_w._lily_mmi):
		_w._lily_mmi.multimesh = null
		_w._lily_mmi.visible = false


func _rebuild_decor() -> void:
	_ensure_decor()
	_w._duckweed_count = 0
	_w._lily_count = 0
	if _w._water_level <= WaterConfig.NO_WATER_LEVEL + 0.001 or _w._submerged_count == 0:
		_clear_decor()
		return
	var surface_y = _w.get_surface_y()
	var cell = _w._cell_size
	var off = cell * 0.02
	var duck: Array[Transform3D] = []
	var lilies: Array[Transform3D] = []
	var shallow_cells: Array = []
	for cy in range(_w._map_h):
		for cx in range(_w._map_w):
			# Sol visible (creusements compris) : rien sur une case masquée,
			# même règle que le masque G de la texture de profondeur.
			var h = _w.get_cell_top_surface(cx, cy)
			if h >= _w._water_level - WaterConfig.WATER_EPSILON:
				continue
			var depth = _w._water_level - h
			if depth <= WaterConfig.LILY_SHALLOW_DEPTH:
				shallow_cells.append(Vector2i(cx, cy))
			var r1 = _hash01(cx, cy, _w._decor_seed * 3 + 1)
			var r2 = _hash01(cx, cy, _w._decor_seed * 3 + 2)
			var r3 = _hash01(cx, cy, _w._decor_seed * 3 + 3)
			# Lentilles d'eau : petites pastilles vertes, parfois en grappes.
			if r1 < WaterConfig.DUCKWEED_DENSITY * _w._decor_density and duck.size() < WaterConfig.DUCKWEED_MAX:
				var cluster = 1 + int(r2 * 3.0)
				for k in range(cluster):
					if duck.size() >= WaterConfig.DUCKWEED_MAX:
						break
					var jx = _hash01(cx, cy, _w._decor_seed * 5 + 11 + k)
					var jz = _hash01(cx, cy, _w._decor_seed * 5 + 17 + k)
					var px = (float(cx) + jx) * cell
					var pz = (float(cy) + jz) * cell
					var radius = lerpf(0.05, 0.11, _hash01(cx, cy, _w._decor_seed * 7 + k)) * cell
					var yaw = _hash01(cx, cy, _w._decor_seed * 7 + 31 + k) * TAU
					duck.append(Transform3D(
						Basis(Vector3.UP, yaw).scaled(Vector3.ONE * radius),
						Vector3(px, surface_y + off, pz)))
			# Nénuphars : larges feuilles sur les eaux peu profondes (rive).
			if depth <= WaterConfig.LILY_SHALLOW_DEPTH and r2 < WaterConfig.LILY_DENSITY * _w._decor_density and lilies.size() < WaterConfig.LILY_MAX:
				var radius = lerpf(0.16, 0.26, r3) * cell
				var yaw = _hash01(cx, cy, _w._decor_seed * 7 + 5) * TAU
				lilies.append(Transform3D(
					Basis(Vector3.UP, yaw).scaled(Vector3.ONE * radius),
					Vector3((float(cx) + 0.5) * cell, surface_y + off, (float(cy) + 0.5) * cell)))
	# Garantie déterministe : s'il y a des hauts-fonds mais aucun nénuphar,
	# on en place un seul au « meilleur » emplacement (évite un étang vide).
	# Sauf densité nulle : dans ce cas on ne veut AUCUN décor.
	if _w._decor_density > 0.0 and lilies.is_empty() and not shallow_cells.is_empty() and _w._map_w > 0:
		var pick: Vector2i = shallow_cells[0]
		var best = -1.0
		for cand in shallow_cells:
			var cc: Vector2i = cand
			var score = _hash01(cc.x, cc.y, _w._decor_seed * 7 + 5)
			if score > best:
				best = score
				pick = cc
		var radius = lerpf(0.16, 0.24, best) * cell
		var yaw = _hash01(pick.x, pick.y, _w._decor_seed * 11 + 2) * TAU
		lilies.append(Transform3D(
			Basis(Vector3.UP, yaw).scaled(Vector3.ONE * radius),
			Vector3((float(pick.x) + 0.5) * cell, surface_y + off, (float(pick.y) + 0.5) * cell)))
	_set_multimesh(_w._duckweed_mmi, duck, WaterConfig.DUCKWEED_COLOR)
	_set_multimesh(_w._lily_mmi, lilies, WaterConfig.LILY_PAD_COLOR)
	_w._duckweed_count = duck.size()
	_w._lily_count = lilies.size()


func _set_multimesh(mmi: MultiMeshInstance3D, transforms: Array[Transform3D], color: Color) -> void:
	if transforms.is_empty():
		mmi.multimesh = null
		mmi.visible = false
		return
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _disc_mesh()
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
	mmi.multimesh = mm
	if mmi.material_override == null or not (mmi.material_override is StandardMaterial3D):
		var mat = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mmi.material_override = mat
	(mmi.material_override as StandardMaterial3D).albedo_color = color
	mmi.visible = true

## Pastille plate (disque) de rayon 1, face +Y — mise à l'échelle par instance.

func _disc_mesh() -> ArrayMesh:
	if _w._disc_mesh_cache != null:
		return _w._disc_mesh_cache
	const SEGMENTS := 12
	var verts = PackedVector3Array()
	var normals = PackedVector3Array()
	var uvs = PackedVector2Array()
	var indices = PackedInt32Array()
	verts.append(Vector3.ZERO)
	normals.append(Vector3.UP)
	uvs.append(Vector2(0.5, 0.5))
	for i in range(SEGMENTS):
		var a = TAU * float(i) / float(SEGMENTS)
		verts.append(Vector3(cos(a), 0.0, sin(a)))
		normals.append(Vector3.UP)
		uvs.append(Vector2(0.5 + 0.5 * cos(a), 0.5 + 0.5 * sin(a)))
	for i in range(SEGMENTS):
		indices.append(0)
		indices.append(1 + ((i + 1) % SEGMENTS))
		indices.append(1 + i)
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	_w._disc_mesh_cache = ArrayMesh.new()
	_w._disc_mesh_cache.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _w._disc_mesh_cache


## Hash déterministe 0..1, stable d'un rebuild à l'autre pour une même graine.
func _hash01(x: int, y: int, seed: int) -> float:
	var n: int = (x * 73856093) ^ (y * 19349663) ^ (seed * 83492791)
	n = (n ^ (n >> 13)) & 0xffffffff
	n = (n * 1274126177) & 0x7fffffff
	return float(n) / 2147483647.0
