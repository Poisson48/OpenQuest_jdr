extends RefCounted

## Socle de diorama (finitions CS2) — extrait de `map_ground_3d.gd` (V2, round 8).
##
## Responsabilites : dalle de socle qui remplace la jupe historique (paroi a
## strates, arete herbeuse, pied evase, materiau shader `slab_base`), reglages
## A/B et getters de debug/tests. Geometrie IDENTIQUE (corps deplace tel quel).

const GroundConstants := preload("res://scripts/maps/map_layers/ground/ground_constants.gd")
const CLIFF_DEPTH_CELLS := GroundConstants.CLIFF_DEPTH_CELLS
const CLIFF_OUTSET_CELLS := GroundConstants.CLIFF_OUTSET_CELLS
const CLIFF_ROCK := GroundConstants.CLIFF_ROCK
const CLIFF_ROCK_LIGHT := GroundConstants.CLIFF_ROCK_LIGHT
const SLAB_BASE_DROP_CELLS := GroundConstants.SLAB_BASE_DROP_CELLS
const SLAB_BASE_FLARE_CELLS := GroundConstants.SLAB_BASE_FLARE_CELLS
const SLAB_BASE_SHADER := GroundConstants.SLAB_BASE_SHADER
const SLAB_EDGE_DROOP_CELLS := GroundConstants.SLAB_EDGE_DROOP_CELLS
const SLAB_LIP_CELLS := GroundConstants.SLAB_LIP_CELLS
const SLAB_MOSS := GroundConstants.SLAB_MOSS
const SLAB_WALL_ROWS := GroundConstants.SLAB_WALL_ROWS
const TERRAIN_EARTH := GroundConstants.TERRAIN_EARTH
const TERRAIN_GRASS := GroundConstants.TERRAIN_GRASS
const TERRAIN_NIGHT_TINT := GroundConstants.TERRAIN_NIGHT_TINT

## Sol proprietaire (MapGround3D) — non type pour eviter le cycle de preload.
var _g

func setup(ground) -> void:
	_g = ground

func _ensure_slab_instance() -> void:
	if _g._slab_instance != null and is_instance_valid(_g._slab_instance):
		return
	_g._slab_instance = MeshInstance3D.new()
	_g._slab_instance.name = "SlabBase"
	_g._slab_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_g._slab_instance.visible = false
	_g.add_child(_g._slab_instance)

func is_slab_active() -> bool:
	return _g._slab_active

func is_slab_finitions() -> bool:
	return _g._slab_finitions

func get_slab_finitions() -> float:
	return 1.0 if _g._slab_finitions else 0.0

func set_slab_finitions(on: bool) -> void:
	if _g._slab_finitions == on:
		return
	_g._slab_finitions = on
	if not _g._cliff_active:
		return
	var cell = float(_g._cfg.get("cell_size", 1.0))
	var night = bool(_g._cfg.get("night_mode", false))
	if on:
		_g._cliff_instance.visible = false
		_rebuild_slab(cell, night)
	else:
		_clear_slab()
		_g._cliff_instance.visible = true

func set_slab_strata(amount: float) -> void:
	_g._slab_strata = clampf(amount, 0.0, 1.0)
	if _g._slab_material != null:
		_g._slab_material.set_shader_parameter("slab_strata", _g._slab_strata)

func get_slab_strata() -> float:
	return _g._slab_strata

func get_slab_instance() -> MeshInstance3D:
	return _g._slab_instance

func get_slab_material() -> ShaderMaterial:
	return _g._slab_material

func get_slab_mesh() -> ArrayMesh:
	if _g._slab_instance == null:
		return null
	return _g._slab_instance.mesh as ArrayMesh

func get_slab_vertex_count() -> int:
	var mesh = get_slab_mesh()
	if mesh == null or mesh.get_surface_count() == 0:
		return 0
	var arrays: Array = mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	return verts.size()

func get_slab_row_count() -> int:
	return 4 + SLAB_WALL_ROWS + 2

func _rebuild_slab(cell_size: float, night_mode: bool) -> void:
	if _g._slab_instance == null or not is_instance_valid(_g._slab_instance):
		return
	var mesh = _make_slab_mesh(cell_size)
	if mesh == null:
		_clear_slab()
		return
	_g._slab_instance.mesh = mesh
	_g._slab_instance.position = Vector3.ZERO
	_g._slab_instance.rotation_degrees = Vector3.ZERO
	_g._slab_instance.material_override = _make_slab_material(cell_size, night_mode)
	_g._slab_instance.visible = true
	_g._slab_active = true

func _clear_slab() -> void:
	_g._slab_active = false
	if _g._slab_instance != null and is_instance_valid(_g._slab_instance):
		_g._slab_instance.mesh = null
		_g._slab_instance.visible = false

func _make_slab_material(cell_size: float, night_mode: bool) -> ShaderMaterial:
	if _g._slab_material == null:
		_g._slab_material = ShaderMaterial.new()
		_g._slab_material.shader = SLAB_BASE_SHADER
	_g._slab_material.set_shader_parameter("rock_dark", CLIFF_ROCK)
	_g._slab_material.set_shader_parameter("rock_light", CLIFF_ROCK_LIGHT)
	_g._slab_material.set_shader_parameter("moss_color", SLAB_MOSS)
	_g._slab_material.set_shader_parameter("grass_color", TERRAIN_GRASS)
	_g._slab_material.set_shader_parameter("earth_color", TERRAIN_EARTH)
	_g._slab_material.set_shader_parameter(
		"night_tint", TERRAIN_NIGHT_TINT if night_mode else Color.WHITE)
	_g._slab_material.set_shader_parameter("slab_strata", _g._slab_strata)
	_g._slab_material.set_shader_parameter("slab_ao_strength", 1.0)
	_g._slab_material.set_shader_parameter("slab_contact_strength", 1.0)
	_g._slab_material.set_shader_parameter("slab_grass_cover", 1.0)
	_g._slab_material.set_shader_parameter("slab_cell_size", maxf(cell_size, 0.001))
	return _g._slab_material

func _make_slab_mesh(cell_size: float) -> ArrayMesh:
	if _g._terrain_w <= 0 or _g._terrain_h <= 0:
		return null
	var depth = CLIFF_DEPTH_CELLS * cell_size
	var outset = CLIFF_OUTSET_CELLS * cell_size
	var lip = SLAB_LIP_CELLS * cell_size
	var droop = SLAB_EDGE_DROOP_CELLS * cell_size
	# Profil : distance horizontale vers l'extérieur + delta Y par rapport au
	# sommet de bord + masques de sommet (herbe, AO, terre/contact).
	var rows: Array = [
		{"out": 0.0, "dy": 0.0, "grass": 1.0, "ao": 1.0, "dirt": 0.0},
		{"out": lip, "dy": -0.02 * cell_size,
			"grass": 1.0, "ao": 1.0, "dirt": 0.0},
		{"out": lip + 0.10 * cell_size, "dy": -0.46 * droop,
			"grass": 0.45, "ao": 0.70, "dirt": 0.0},
		{"out": outset, "dy": -droop, "grass": 0.04, "ao": 0.42, "dirt": 0.0},
	]
	for r in range(SLAB_WALL_ROWS):
		var t = float(r + 1) / float(SLAB_WALL_ROWS + 1)
		rows.append({
			"out": outset,
			"dy": lerpf(-droop, -depth, t),
			"grass": 0.0,
			"ao": lerpf(0.68, 0.46, t),
			"dirt": 0.0,
		})
	rows.append({
		"out": outset + 0.35 * cell_size,
		"dy": -depth - 0.34 * SLAB_BASE_DROP_CELLS * cell_size,
		"grass": 0.0, "ao": 0.40, "dirt": 0.55,
	})
	rows.append({
		"out": outset + SLAB_BASE_FLARE_CELLS * cell_size,
		"dy": -depth - SLAB_BASE_DROP_CELLS * cell_size,
		"grass": 0.0, "ao": 0.30, "dirt": 1.0,
	})
	var verts: Array = []
	var colors: Array = []
	var indices: Array = []
	for side in ["north", "south", "west", "east"]:
		_g._append_slab_side(verts, colors, indices, side, cell_size, rows)
	if verts.is_empty():
		return null
	var normals = _slab_normals(verts, indices)
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(verts)
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(normals)
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray(colors)
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(indices)
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _slab_side_seed(side: String) -> int:
	match side:
		"north":
			return 3
		"south":
			return 17
		"west":
			return 31
		"east":
			return 47
	return 5

func _append_slab_side(
	verts: Array,
	colors: Array,
	indices: Array,
	side: String,
	cell_size: float,
	rows: Array
) -> void:
	var horizontal = side == "north" or side == "south"
	var segment_count = _g._terrain_w if horizontal else _g._terrain_h
	var along_max = float(segment_count) * cell_size
	var outset = CLIFF_OUTSET_CELLS * cell_size
	# Un échantillon de débord à chaque extrémité pour couvrir les coins (la
	# paroi s'y prolonge ; l'arête est miterée plus bas).
	var sample_count = segment_count + 3
	var row_count = rows.size()
	var first = verts.size()
	var seed = _slab_side_seed(side)
	var flip = side == "south" or side == "west"
	for s in range(sample_count):
		var along = s - 1
		var along_pos = 0.0
		if along < 0:
			along_pos = -outset
		elif along > segment_count:
			along_pos = along_max + outset
		else:
			along_pos = float(along) * cell_size
		var top_y = 0.0
		if horizontal:
			var edge_j = 0 if side == "north" else _g._terrain_h
			top_y = _g._vertex_height(clampi(along, 0, _g._terrain_w), edge_j) * cell_size
		else:
			var edge_i = 0 if side == "west" else _g._terrain_w
			top_y = _g._vertex_height(edge_i, clampi(along, 0, _g._terrain_h)) * cell_size
		# Irrégularité de l'arête : deux bruits déterministes par échantillon
		# (débord et descente du nez) → un contour organique, jamais un trait.
		var wob = _g._terrain_variation(along, seed)
		var wob2 = _g._terrain_variation(along + 57, seed + 11)
		var along_inner = clampf(along_pos, 0.0, along_max)
		for r in range(row_count):
			var row: Dictionary = rows[r]
			var out_distance = float(row["out"])
			var dy = float(row["dy"])
			# Les lignes 1 et 2 forment le débord herbeux : on les fait onduler.
			# La descente est toujours NÉGATIVE (l'arête ne dépasse jamais le
			# sommet du terrain : aucune marche visible au raccord).
			if r == 1 or r == 2:
				out_distance += wob * 0.20 * cell_size
				dy -= absf(wob2) * 0.035 * cell_size
			# Miter : hors carte, les lignes extérieures reculent le long du
			# bord de leur distance de sortie (coins partagés, pas de trou).
			var along_eff = along_inner
			if out_distance > 0.0001 and not is_equal_approx(along_pos, along_inner):
				along_eff += signf(along_pos - along_inner) * out_distance
			verts.append(_g._cliff_side_position(
				side, along_eff, top_y + dy, out_distance, cell_size))
			colors.append(Color(
				float(row["grass"]), 1.0, float(row["ao"]), float(row["dirt"])))
	for s in range(sample_count - 1):
		for r in range(row_count - 1):
			var a = first + s * row_count + r
			var b = a + row_count
			var c = a + 1
			var d = b + 1
			if flip:
				indices.append_array(PackedInt32Array([a, c, b, b, c, d]))
			else:
				indices.append_array(PackedInt32Array([a, b, c, b, d, c]))

func _slab_normals(verts: Array, indices: Array) -> Array:
	var normals: Array = []
	normals.resize(verts.size())
	for i in range(normals.size()):
		normals[i] = Vector3.ZERO
	for t in range(0, indices.size(), 3):
		var ia = int(indices[t])
		var ib = int(indices[t + 1])
		var ic = int(indices[t + 2])
		var va: Vector3 = verts[ia]
		var vb: Vector3 = verts[ib]
		var vc: Vector3 = verts[ic]
		var n = (vb - va).cross(vc - va)
		normals[ia] = (normals[ia] as Vector3) + n
		normals[ib] = (normals[ib] as Vector3) + n
		normals[ic] = (normals[ic] as Vector3) + n
	for i in range(normals.size()):
		var n: Vector3 = normals[i]
		normals[i] = n.normalized() if n.length() > 0.000001 else Vector3.UP
	return normals
