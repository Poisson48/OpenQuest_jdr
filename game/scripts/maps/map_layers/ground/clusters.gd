extends RefCounted

## Clusters de creusement (Marching Cubes) — extrait de `map_ground_3d.gd`
## (V2, round 8).
##
## Responsabilites : masque de cases decoupees dans le heightfield et maillages
## Marching Cubes des clusters (reconstruction complete ou incrementale pendant
## un trait de pinceau). Geometrie IDENTIQUE (corps deplace tel quel, clusters
## fournis par TerrainCarveChunks).

const GroundConstants := preload("res://scripts/maps/map_layers/ground/ground_constants.gd")
const TERRAIN_TILE_CELLS := GroundConstants.TERRAIN_TILE_CELLS
const TerrainCarveChunks := GroundConstants.TerrainCarveChunks

## Sol proprietaire (MapGround3D) — non type pour eviter le cycle de preload.
var _g

func setup(ground) -> void:
	_g = ground

func _carve_cut_mask() -> PackedByteArray:
	var mask = PackedByteArray()
	if _g._carve_clusters.is_empty() or _g._terrain_w <= 0 or _g._terrain_h <= 0:
		return mask
	mask.resize(_g._terrain_w * _g._terrain_h)
	for cluster in _g._carve_clusters:
		var rect: Rect2i = cluster.get("rect", Rect2i())
		var x0 = clampi(rect.position.x, 0, _g._terrain_w)
		var y0 = clampi(rect.position.y, 0, _g._terrain_h)
		var x1 = clampi(rect.end.x, 0, _g._terrain_w)
		var y1 = clampi(rect.end.y, 0, _g._terrain_h)
		for cy in range(y0, y1):
			for cx in range(x0, x1):
				mask[cy * _g._terrain_w + cx] = 1
	return mask

func _rebuild_carve_meshes(cell_size: float) -> void:
	_clear_carve_meshes()
	if _g._carve_clusters.is_empty() or _g._carve_field == null:
		_g._last_cut_mask = PackedByteArray()
		return
	for cluster in _g._carve_clusters:
		_build_cluster_node(cluster, cell_size)
	_g._last_cut_mask = _carve_cut_mask()

func _rebuild_dirty_carve_meshes(cell_size: float, force: bool = false) -> void:
	if _g._carve_field == null:
		return
	var seen = {}
	for cluster in _g._carve_clusters:
		var key = _cluster_key(cluster)
		seen[key] = true
		if not force and _g._carve_cluster_nodes.has(key):
			continue
		if _g._carve_cluster_nodes.has(key):
			var old = _g._carve_cluster_nodes[key]
			if old != null and is_instance_valid(old):
				old.queue_free()
			_g._carve_cluster_nodes.erase(key)
		_build_cluster_node(cluster, cell_size)
	for key in _g._carve_cluster_nodes.keys().duplicate():
		if not seen.has(key):
			var node = _g._carve_cluster_nodes[key]
			if node != null and is_instance_valid(node):
				node.queue_free()
			_g._carve_cluster_nodes.erase(key)

func _cluster_key(cluster: Dictionary) -> String:
	var ids: Array = (cluster.get("ids", []) as Array).duplicate()
	ids.sort()
	return "%s|%s" % [str(cluster.get("rect", Rect2i())), ",".join(ids)]

func _build_cluster_node(cluster: Dictionary, cell_size: float) -> void:
	var color_fn = func(hv: float, normal: Vector3, i: int, j: int) -> Color:
		if _g._splat_active:
			return _g._terrain_vertex_shade(normal, i, j)
		return _g._terrain_vertex_color(hv, normal, i, j)
	var mesh = TerrainCarveChunks.build_cluster_mesh(
		_g._carve_field, cluster,
		_g._terrain_w, _g._terrain_h, TERRAIN_TILE_CELLS, cell_size,
		color_fn, _g._carve_resolution_for(cluster))
	if mesh.get_surface_count() == 0:
		return
	var node = MeshInstance3D.new()
	node.name = "CarveCluster"
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.material_override = _g._mesh_instance.material_override
	_g.add_child(node)
	_g._carve_cluster_nodes[_cluster_key(cluster)] = node

func _clear_carve_meshes() -> void:
	for key in _g._carve_cluster_nodes.keys():
		var node = _g._carve_cluster_nodes[key]
		if node != null and is_instance_valid(node):
			node.queue_free()
	_g._carve_cluster_nodes = {}
