extends RefCounted

## Module extrait de `MapWater3D` : cycle de vie, `configure()`/`clear()`, rebuild et plan d'eau de base.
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


func _ready() -> void:
	_ensure_mesh_instance()
	_w._ensure_decor()


func _ensure_mesh_instance() -> void:
	if _w._mesh_instance != null and is_instance_valid(_w._mesh_instance):
		return
	_w._mesh_instance = MeshInstance3D.new()
	_w._mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_w._mesh_instance.visible = false
	_w.add_child(_w._mesh_instance)


## Configure le plan d'eau. `water_level` est exprimé en **cases** (même repère
## que `terrain_heights`). Le plan n'est rendu que si le niveau est au-dessus
## du sentinelle `NO_WATER_LEVEL` (-1.0) et qu'au moins une case est immergée.
## qu'au moins une case de terrain est en dessous. `terrain_carves` porte les
## creusements volumétriques normalisés (Voie B) : profondeur et masque G
## suivent alors le sol visible (`TerrainCarveField`).
func configure(
	map_width: int,
	map_height: int,
	cell_size: float,
	water_level: float,
	terrain_heights: Array = [],
	night_mode: bool = false,
	decor_seed: int = 1,
	decor_density: float = 1.0,
	terrain_carves: Array = [],
	terrain_sculpt: Dictionary = {},
	water_bodies: Array = []
) -> void:
	var next_heights: Array = terrain_heights if terrain_heights is Array else []
	var next_carves: Array = terrain_carves if terrain_carves is Array else []
	var next_sculpt: Dictionary = terrain_sculpt if terrain_sculpt is Dictionary else {}
	var next_bodies: Array = water_bodies if water_bodies is Array else []
	var next_level = float(water_level)
	var next_w = maxi(0, map_width)
	var next_h = maxi(0, map_height)
	var next_cell = cell_size if cell_size > 0.0 else 1.0
	var next_decor_density = clampf(decor_density, 0.0, 4.0)
	if _w._has_config \
			and next_w == _w._map_w and next_h == _w._map_h \
			and is_equal_approx(next_cell, _w._cell_size) \
			and is_equal_approx(next_level, _w._water_level) \
			and _w._arrays_equal(next_heights, _w._terrain_heights) \
			and _w._carves_equal(next_carves, _w._terrain_carves) \
			and str(next_sculpt) == str(_w._terrain_sculpt) \
			and str(next_bodies) == str(_w._water_bodies) \
			and night_mode == _w._night_mode \
			and decor_seed == _w._decor_seed \
			and is_equal_approx(next_decor_density, _w._decor_density):
		return
	_w._map_w = next_w
	_w._map_h = next_h
	_w._cell_size = next_cell
	_w._water_level = next_level
	# Copie : le document édite ses tableaux en place (détection des changements).
	_w._terrain_heights = next_heights.duplicate()
	_w._terrain_carves = next_carves
	_w._terrain_sculpt = next_sculpt
	_w._water_bodies = next_bodies
	_w._terrain_field = null
	_w._night_mode = night_mode
	_w._decor_seed = decor_seed
	_w._decor_density = next_decor_density
	_w._has_config = true
	_rebuild()


## Retire complètement l'eau (mode illustré, ou carte sans plan d'eau).
func clear() -> void:
	_w._active = false
	_w._submerged_count = 0
	_w._max_depth = 0.0
	_w._depth_texture = null
	_w._depth_image = null
	_w._shore_texture = null
	_w._water_map_texture = null
	_w._terrain_carves = []
	_w._terrain_field = null
	_w._has_config = false
	_w._clear_body_nodes()
	_w._clear_mist_nodes()
	_w._fall_count = 0
	_w._clear_decor()
	if _w._mesh_instance != null:
		_w._mesh_instance.mesh = null
		_w._mesh_instance.visible = false
	_w.visible = false


## Reconstruit (ou retire) le plan d'eau à partir de l'état courant.
func _rebuild() -> void:
	_ensure_mesh_instance()
	# Bassins multiples (lacs, mares, rivières) : pipeline dédié — chacun a son
	# niveau et son sens d'écoulement, l'eau ne remplit que les creux.
	if not _w._water_bodies.is_empty() and _w._map_w > 0 and _w._map_h > 0:
		_w._rebuild_bodies()
		return
	if _w._map_w <= 0 or _w._map_h <= 0 or _w._water_level <= WaterConfig.NO_WATER_LEVEL + 0.001:
		_deactivate()
		return
	var submerged = 0
	var max_depth = 0.0
	for y in range(_w._map_h):
		for x in range(_w._map_w):
			# Profondeur mesurée depuis le sol visible (creusements compris).
			var depth = _w._water_level - _w.get_cell_top_surface(x, y)
			if depth > WaterConfig.WATER_EPSILON:
				submerged += 1
				max_depth = maxf(max_depth, depth)
	_w._submerged_count = submerged
	_w._max_depth = max_depth
	if submerged == 0 or max_depth <= WaterConfig.WATER_EPSILON:
		# Niveau >= 0 mais aucune case immergée : rien à afficher.
		_deactivate()
		return

	_w._build_depth_texture(max_depth)
	# Carte d'eau : construite depuis les images des BASSINS uniquement (même
	# passage que la texture de berge). Le plan historique n'en fournit pas :
	# on invalide toute carte héritée d'une config précédente (règle d'or :
	# sans masque d'eau, le terrain est strictement inchangé).
	_w._water_map_texture = null
	_w._build_material()
	_w._mesh_instance.mesh = _build_plane_mesh()
	_w._mesh_instance.position = Vector3(0.0, _w.get_surface_y(), 0.0)
	_w._mesh_instance.visible = true
	_w.visible = true
	_w._active = true
	_w._rebuild_decor()


func _deactivate() -> void:
	_w._active = false
	_w._submerged_count = 0
	_w._max_depth = 0.0
	_w._depth_texture = null
	_w._depth_image = null
	_w._shore_texture = null
	_w._water_map_texture = null
	_w._clear_decor()
	_w._clear_body_nodes()
	_w._clear_mist_nodes()
	_w._fall_count = 0
	if _w._mesh_instance != null:
		_w._mesh_instance.mesh = null
		_w._mesh_instance.visible = false
	_w.visible = false


## Quad horizontal couvrant la carte + marge. UV2 = coordonnées monde
## normalisées par l'emprise de la carte (0..1 sur la grille width×height), ce
## qui aligne la texture de profondeur sur les cases ; la marge dépasse
## légèrement (échantillonnage clampé sur le bord).
func _build_plane_mesh() -> ArrayMesh:
	var margin = WaterConfig.WATER_MARGIN_CELLS * _w._cell_size
	var x0 = -margin
	var x1 = float(_w._map_w) * _w._cell_size + margin
	var z0 = -margin
	var z1 = float(_w._map_h) * _w._cell_size + margin
	var inv_w = 1.0 / maxf(float(_w._map_w) * _w._cell_size, 0.0001)
	var inv_h = 1.0 / maxf(float(_w._map_h) * _w._cell_size, 0.0001)
	var verts = PackedVector3Array([
		Vector3(x0, 0.0, z0), Vector3(x1, 0.0, z0),
		Vector3(x0, 0.0, z1), Vector3(x1, 0.0, z1),
	])
	var normals = PackedVector3Array([
		Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP,
	])
	var uv2s = PackedVector2Array([
		Vector2(x0 * inv_w, z0 * inv_h),
		Vector2(x1 * inv_w, z0 * inv_h),
		Vector2(x0 * inv_w, z1 * inv_h),
		Vector2(x1 * inv_w, z1 * inv_h),
	])
	var indices = PackedInt32Array([0, 1, 2, 1, 3, 2])
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
