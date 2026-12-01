extends RefCounted

## Jupe de falaise du socle terrain3d — extrait de `map_ground_3d.gd` (V2, round 8).
##
## Responsabilites : anneau de falaises verticales autour de la grille (sommet
## sur les hauteurs de bord, paroi sous le niveau local, rebord « lip »),
## materiau roche a strates et getters de debug/tests. Geometrie IDENTIQUE a
## l'ancienne implementation (corps deplace tel quel).

const GroundConstants := preload("res://scripts/maps/map_layers/ground/ground_constants.gd")
const CLIFF_DEPTH_CELLS := GroundConstants.CLIFF_DEPTH_CELLS
const CLIFF_LIP := GroundConstants.CLIFF_LIP
const CLIFF_LIP_CELLS := GroundConstants.CLIFF_LIP_CELLS
const CLIFF_LIP_VARIATION := GroundConstants.CLIFF_LIP_VARIATION
const CLIFF_OUTSET_CELLS := GroundConstants.CLIFF_OUTSET_CELLS
const CLIFF_ROCK := GroundConstants.CLIFF_ROCK
const CLIFF_ROCK_LIGHT := GroundConstants.CLIFF_ROCK_LIGHT
const CLIFF_STRATA_GAIN := GroundConstants.CLIFF_STRATA_GAIN
const TERRAIN_NIGHT_TINT := GroundConstants.TERRAIN_NIGHT_TINT

## Sol proprietaire (MapGround3D) — non type pour eviter le cycle de preload.
var _g

func setup(ground) -> void:
	_g = ground

func _ensure_cliff_instance() -> void:
	if _g._cliff_instance != null and is_instance_valid(_g._cliff_instance):
		return
	_g._cliff_instance = MeshInstance3D.new()
	_g._cliff_instance.name = "CliffSkirt"
	_g._cliff_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_g._cliff_instance.visible = false
	_g.add_child(_g._cliff_instance)

func is_cliff_skirt_active() -> bool:
	return _g._cliff_active

func get_cliff_depth() -> float:
	return CLIFF_DEPTH_CELLS

func get_cliff_depth_world() -> float:
	return CLIFF_DEPTH_CELLS * maxf(0.0, float(_g._cfg.get("cell_size", 1.0)))

func get_cliff_lip_width() -> float:
	return CLIFF_LIP_CELLS

func get_cliff_lip_width_world() -> float:
	return CLIFF_LIP_CELLS * maxf(0.0, float(_g._cfg.get("cell_size", 1.0)))

func get_cliff_mesh_instance() -> MeshInstance3D:
	return _g._cliff_instance

func get_cliff_mesh() -> ArrayMesh:
	if _g._cliff_instance == null:
		return null
	return _g._cliff_instance.mesh as ArrayMesh

func get_cliff_vertex_count() -> int:
	var mesh = get_cliff_mesh()
	if mesh == null or mesh.get_surface_count() == 0:
		return 0
	var arrays: Array = mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	return verts.size()

func get_cliff_material() -> StandardMaterial3D:
	if _g._cliff_instance == null:
		return null
	return _g._cliff_instance.material_override as StandardMaterial3D

func _rebuild_cliff(cell_size: float, night_mode: bool) -> void:
	if _g._cliff_instance == null or not is_instance_valid(_g._cliff_instance):
		return
	if _g._terrain_w <= 0 or _g._terrain_h <= 0:
		_clear_cliff()
		return
	var mesh = _make_cliff_mesh(cell_size)
	if mesh == null:
		_clear_cliff()
		return
	_g._cliff_instance.mesh = mesh
	_g._cliff_instance.position = Vector3.ZERO
	_g._cliff_instance.rotation_degrees = Vector3.ZERO
	_g._cliff_instance.material_override = _make_cliff_material(night_mode)
	_g._cliff_active = true
	if _g._slab_finitions:
		_g._cliff_instance.visible = false
		_g._rebuild_slab(cell_size, night_mode)
	else:
		_g._clear_slab()
		_g._cliff_instance.visible = true

func _clear_cliff() -> void:
	_g._cliff_active = false
	_g._clear_slab()
	if _g._cliff_instance != null and is_instance_valid(_g._cliff_instance):
		_g._cliff_instance.mesh = null
		_g._cliff_instance.visible = false

# ===========================================================================
# Socle de diorama (finitions « qualité CS2 »)
# ===========================================================================
#
# Le socle REMPLACE le rendu de la jupe (jupe legacy masquée) : silhouette
# enrichie construite par `_g._make_slab_mesh` (arête herbeuse arrondie, paroi
# subdivisée, pied évasé vers le fond) et matériau `slab_base.gdshader`
# (strates procédurales, AO simulée, terre en pied). `slab_finitions = false`
# réaffiche EXACTEMENT la jupe historique (A/B réversible par reconstruction).

func _make_cliff_mesh(cell_size: float) -> ArrayMesh:
	if _g._terrain_w <= 0 or _g._terrain_h <= 0:
		return null
	var depth = CLIFF_DEPTH_CELLS * cell_size
	var outset = CLIFF_OUTSET_CELLS * cell_size
	# Distance externe du rebord (décalage anti z-fighting + largeur du lip).
	var lip_distance = outset + CLIFF_LIP_CELLS * cell_size
	# Arrays simples (référence) : convertis en Packed*Array au commit.
	var verts: Array = []
	var normals: Array = []
	var colors: Array = []
	var indices: Array = []
	_g._append_cliff_side(verts, normals, colors, indices, "north", cell_size, depth, outset)
	_g._append_cliff_side(verts, normals, colors, indices, "south", cell_size, depth, outset)
	_g._append_cliff_side(verts, normals, colors, indices, "west", cell_size, depth, outset)
	_g._append_cliff_side(verts, normals, colors, indices, "east", cell_size, depth, outset)
	_g._append_cliff_lip(verts, normals, colors, indices, "north", cell_size, lip_distance)
	_g._append_cliff_lip(verts, normals, colors, indices, "south", cell_size, lip_distance)
	_g._append_cliff_lip(verts, normals, colors, indices, "west", cell_size, lip_distance)
	_g._append_cliff_lip(verts, normals, colors, indices, "east", cell_size, lip_distance)
	if verts.is_empty():
		return null
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(verts)
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(normals)
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray(colors)
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(indices)
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _append_cliff_side(
	verts: Array,
	normals: Array,
	colors: Array,
	indices: Array,
	side: String,
	cell_size: float,
	depth: float,
	outset: float
) -> void:
	var horizontal = side == "north" or side == "south"
	var segment_count = _g._terrain_w if horizontal else _g._terrain_h
	# On déborde d'un échantillon de chaque côté pour couvrir les coins.
	var sample_count = segment_count + 3
	var normal = Vector3.ZERO
	match side:
		"north":
			normal = Vector3(0.0, 0.0, -1.0)
		"south":
			normal = Vector3(0.0, 0.0, 1.0)
		"west":
			normal = Vector3(-1.0, 0.0, 0.0)
		"east":
			normal = Vector3(1.0, 0.0, 0.0)
	var first_index = verts.size()
	for s in range(sample_count):
		var along = s - 1
		var along_pos = 0.0
		var top_y = 0.0
		# Décalage d'un échantillon hors carte aux deux extrémités.
		if along < 0:
			along_pos = -outset
		elif along > segment_count:
			along_pos = float(segment_count) * cell_size + outset
		else:
			along_pos = float(along) * cell_size
		if horizontal:
			var edge_j = 0 if side == "north" else _g._terrain_h
			top_y = _g._vertex_height(clampi(along, 0, _g._terrain_w), edge_j) * cell_size
		else:
			var edge_i = 0 if side == "west" else _g._terrain_w
			top_y = _g._vertex_height(edge_i, clampi(along, 0, _g._terrain_h)) * cell_size
		var top_pos = _cliff_side_position(side, along_pos, top_y, outset, cell_size)
		var bottom_pos = Vector3(top_pos.x, top_y - depth, top_pos.z)
		verts.append(top_pos)
		verts.append(bottom_pos)
		normals.append(normal)
		normals.append(normal)
		colors.append(_cliff_vertex_color(top_y, 0.0, along))
		colors.append(_cliff_vertex_color(top_y - depth, 1.0, along))
	for s in range(sample_count - 1):
		var t0 = first_index + s * 2
		var b0 = t0 + 1
		var t1 = t0 + 2
		var b1 = t0 + 3
		indices.append(t0)
		indices.append(b0)
		indices.append(t1)
		indices.append(b0)
		indices.append(b1)
		indices.append(t1)

func _append_cliff_lip(
	verts: Array,
	normals: Array,
	colors: Array,
	indices: Array,
	side: String,
	cell_size: float,
	lip_distance: float
) -> void:
	var horizontal = side == "north" or side == "south"
	var segment_count = _g._terrain_w if horizontal else _g._terrain_h
	var first_index = verts.size()
	for k in range(segment_count + 1):
		var along_pos = float(k) * cell_size
		var top_y = 0.0
		if horizontal:
			var edge_j = 0 if side == "north" else _g._terrain_h
			top_y = _g._vertex_height(k, edge_j) * cell_size
		else:
			var edge_i = 0 if side == "west" else _g._terrain_w
			top_y = _g._vertex_height(edge_i, k) * cell_size
		var inner = _cliff_lip_inner_position(side, along_pos, top_y, cell_size)
		# Miter : aux extrémités, le sommet externe recule de lip_distance.
		var outer_along = along_pos
		if k == 0:
			outer_along = -lip_distance
		elif k == segment_count:
			outer_along = float(segment_count) * cell_size + lip_distance
		var outer = _g._cliff_lip_outer_position(side, outer_along, top_y, lip_distance, cell_size)
		verts.append(inner)
		verts.append(outer)
		normals.append(Vector3.UP)
		normals.append(Vector3.UP)
		var col = _cliff_lip_color(top_y, k)
		colors.append(col)
		colors.append(col)
	for k in range(segment_count):
		var i0 = first_index + k * 2
		var o0 = i0 + 1
		var i1 = i0 + 2
		var o1 = i0 + 3
		indices.append(i0)
		indices.append(o0)
		indices.append(i1)
		indices.append(o0)
		indices.append(o1)
		indices.append(i1)

func _cliff_lip_inner_position(side: String, along_pos: float, top_y: float, cell_size: float) -> Vector3:
	match side:
		"north":
			return Vector3(along_pos, top_y, 0.0)
		"south":
			return Vector3(along_pos, top_y, float(_g._terrain_h) * cell_size)
		"west":
			return Vector3(0.0, top_y, along_pos)
		"east":
			return Vector3(float(_g._terrain_w) * cell_size, top_y, along_pos)
	return Vector3(along_pos, top_y, 0.0)

func _cliff_lip_outer_position(
	side: String,
	along_pos: float,
	top_y: float,
	lip_distance: float,
	cell_size: float
) -> Vector3:
	match side:
		"north":
			return Vector3(along_pos, top_y, -lip_distance)
		"south":
			return Vector3(along_pos, top_y, float(_g._terrain_h) * cell_size + lip_distance)
		"west":
			return Vector3(-lip_distance, top_y, along_pos)
		"east":
			return Vector3(float(_g._terrain_w) * cell_size + lip_distance, top_y, along_pos)
	return Vector3(along_pos, top_y, 0.0)

func _cliff_lip_color(world_y: float, along: int) -> Color:
	var col = CLIFF_LIP
	var variation = _g._terrain_variation(along, int(world_y * 3.0)) * CLIFF_LIP_VARIATION
	if variation > 0.0:
		col = col.lightened(variation)
	else:
		col = col.darkened(-variation)
	col.a = 1.0
	return col

func _cliff_side_position(side: String, along_pos: float, top_y: float, outset: float, cell_size: float) -> Vector3:
	match side:
		"north":
			return Vector3(along_pos, top_y, -outset)
		"south":
			return Vector3(along_pos, top_y, float(_g._terrain_h) * cell_size + outset)
		"west":
			return Vector3(-outset, top_y, along_pos)
		"east":
			return Vector3(float(_g._terrain_w) * cell_size + outset, top_y, along_pos)
	return Vector3(along_pos, top_y, 0.0)

func _cliff_vertex_color(world_y: float, depth_frac: float, along: int) -> Color:
	var strata = sin(world_y * 4.5 + float(along) * 0.8) * 0.5 + 0.5
	var col = CLIFF_ROCK.lerp(CLIFF_ROCK_LIGHT, strata * 0.65)
	var shade = lerpf(1.0, 0.68, clampf(depth_frac, 0.0, 1.0))
	col = Color(col.r * shade, col.g * shade, col.b * shade, 1.0)
	var variation = _g._terrain_variation(along, int(world_y * 2.0)) * CLIFF_STRATA_GAIN * 0.25
	if variation > 0.0:
		col = col.lightened(variation)
	else:
		col = col.darkened(-variation)
	col.a = 1.0
	return col

func _make_cliff_material(night_mode: bool) -> StandardMaterial3D:
	var mat = StandardMaterial3D.new()
	mat.albedo_color = TERRAIN_NIGHT_TINT if night_mode else Color.WHITE
	mat.roughness = 1.0
	mat.metallic = 0.0
	mat.metallic_specular = 0.1
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return mat

# ---------------------------------------------------------------------------
# Socle de diorama — géométrie et matériau (finitions CS2)
# ---------------------------------------------------------------------------
