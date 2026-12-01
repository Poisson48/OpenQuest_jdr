extends RefCounted

## Synchronisation des hauteurs/creusements — extrait de `map_ground_3d.gd`
## (V2, round 8).
##
## Responsabilites : mises a jour de hauteurs (chemin incremental des clusters),
## creusements volumetriques (SDF), sculpture, apercu de creusement et getters
## d'echantillonnage. La convention d'echantillonnage est celle de
## `TerrainSampler` (delegation uniquement, aucune formule locale).

const GroundConstants := preload("res://scripts/maps/map_layers/ground/ground_constants.gd")
const TERRAIN_RELIEF_EPSILON := GroundConstants.TERRAIN_RELIEF_EPSILON
const TerrainSampler := GroundConstants.TerrainSampler
const TerrainCarveField := GroundConstants.TerrainCarveField
const TerrainCarveChunks := GroundConstants.TerrainCarveChunks

## Sol proprietaire (MapGround3D) — non type pour eviter le cycle de preload.
var _g

func setup(ground) -> void:
	_g = ground

func set_terrain_heights(heights: Array) -> void:
	var next: Array = heights if heights is Array else []
	_g._cfg["terrain_heights"] = next
	if not _g._cfg.has("map_width"):
		_g._terrain_heights = next.duplicate()
		return
	if _g._arrays_equal(_g._terrain_heights, next):
		return
	# Chemin incrémental (terrain3d avec creusements) : les clusters de
	# creusement éloignés des cellules modifiées ne sont pas rebâtis — c'est ce
	# qui garde le pinceau de relief classique « en direct » sur une carte
	# sculptée. Sans creusement, on garde le chemin historique complet.
	if _g.is_terrain3d() and _g._carve_field != null \
			and (not _g._terrain_carves.is_empty() or not _g._terrain_sculpt.is_empty()):
		var changed = _changed_height_rect(_g._terrain_heights, next)
		_g._terrain_heights = next.duplicate()
		_g._compute_terrain_bounds()
		_g._carve_field.set_data(_g._terrain_heights, _g._terrain_w, _g._terrain_h, _g._terrain_carves)
		var cell_size = float(_g._cfg.get("cell_size", 1.0))
		_g._last_cut_mask = _g._carve_cut_mask()
		_g._mesh_instance.mesh = _g._make_terrain_mesh(cell_size)
		# La géométrie d'un cluster MC dépend aussi des hauteurs : sur carte
		# sculptée il faut rafraîchir les clusters touchés par le rectangle
		# modifié (et créer/retirer ceux dont l'emprise a changé).
		if not _g._terrain_sculpt.is_empty():
			var regions: Array = _g._carve_field.sculpt_regions()
			_g._carve_clusters = [] if _g._terrain_carves.is_empty() and regions.is_empty() \
				else TerrainCarveChunks.compute_clusters(_g._terrain_carves, regions)
			_rebuild_clusters_in_rect(changed, cell_size)
			_g._rebuild_dirty_carve_meshes(cell_size, false)
		else:
			_rebuild_clusters_in_rect(changed, cell_size)
		_g._rebuild_cliff(cell_size, bool(_g._cfg.get("night_mode", false)))
		return
	_g._apply_config()

func _changed_height_rect(old_h: Array, new_h: Array) -> Rect2:
	var r = Rect2()
	var first = true
	var n = mini(old_h.size(), new_h.size())
	for i in range(n):
		if absf(float(old_h[i]) - float(new_h[i])) > 0.0001:
			var p = Vector2(float(i % _g._terrain_w), float(i / _g._terrain_w))
			if first:
				r = Rect2(p, Vector2.ZERO)
				first = false
			else:
				r = r.expand(p)
	return r

func _rebuild_clusters_in_rect(changed: Rect2, cell_size: float) -> void:
	if _g._carve_clusters.is_empty():
		return
	var zone = changed.grow(1.0)
	for cluster in _g._carve_clusters:
		var rect: Rect2i = cluster.get("rect", Rect2i())
		var crect = Rect2(Vector2(rect.position), Vector2(rect.size))
		if not crect.intersects(zone):
			continue
		var key = _g._cluster_key(cluster)
		if _g._carve_cluster_nodes.has(key):
			var old = _g._carve_cluster_nodes[key]
			if old != null and is_instance_valid(old):
				old.queue_free()
			_g._carve_cluster_nodes.erase(key)
		_g._build_cluster_node(cluster, cell_size)

func set_terrain_carves(carves: Array, preview: bool = false) -> void:
	var next = TerrainCarveField.normalize_carves(carves)
	_g._cfg["terrain_carves"] = next
	if not _g._cfg.has("map_width"):
		_g._terrain_carves = next
		return
	var preview_changed = preview != _g._carve_preview
	_g._carve_preview = preview
	if _carves_equal(_g._terrain_carves, next) and not preview_changed:
		return
	if not _g.is_terrain3d() or _g._carve_field == null:
		_g._apply_config()
		return
	_g._terrain_carves = next
	_g._carve_field.set_carves(next)
	var sculpt_regions: Array = _g._carve_field.sculpt_regions()
	_g._carve_clusters = [] if next.is_empty() and sculpt_regions.is_empty() \
		else TerrainCarveChunks.compute_clusters(next, sculpt_regions)
	var cell_size = float(_g._cfg.get("cell_size", 1.0))
	_g._rebuild_dirty_carve_meshes(cell_size, preview_changed)
	var mask = _g._carve_cut_mask()
	if not _byte_arrays_equal(mask, _g._last_cut_mask):
		_g._last_cut_mask = mask
		_g._mesh_instance.mesh = _g._make_terrain_mesh(cell_size)

func set_terrain_sculpt(sculpt: Dictionary, preview: bool = false,
		dirty_rect: Rect2 = Rect2()) -> void:
	var next: Dictionary = sculpt if sculpt is Dictionary else {}
	_g._cfg["terrain_sculpt"] = next
	if not _g._cfg.has("map_width"):
		_g._terrain_sculpt = next
		return
	if str(_g._terrain_sculpt) == str(next):
		return
	if not _g.is_terrain3d() or _g._carve_field == null:
		_g._apply_config()
		return
	_g._terrain_sculpt = next
	_g._carve_field.set_sculpt(next)
	var regions: Array = _g._carve_field.sculpt_regions()
	_g._carve_clusters = [] if _g._terrain_carves.is_empty() and regions.is_empty() \
		else TerrainCarveChunks.compute_clusters(_g._terrain_carves, regions)
	var cell_size = float(_g._cfg.get("cell_size", 1.0))
	if dirty_rect.size.x > 0.0 and dirty_rect.size.y > 0.0:
		# Tampon de brosse : seuls les clusters touchés sont re-maillés.
		_rebuild_clusters_in_rect(dirty_rect, cell_size)
		_g._rebuild_dirty_carve_meshes(cell_size, false)
	else:
		_g._rebuild_dirty_carve_meshes(cell_size, true)
	var mask = _g._carve_cut_mask()
	if not _byte_arrays_equal(mask, _g._last_cut_mask):
		_g._last_cut_mask = mask
		_g._mesh_instance.mesh = _g._make_terrain_mesh(cell_size)

func set_terrain_carve_preview(on: bool) -> void:
	if on == _g._carve_preview:
		return
	_g._carve_preview = on
	# Phase 4f : la résolution MC ne dépend plus de l'aperçu (voir
	# `_carve_resolution_for`) → AUCUNE reconstruction au relâchement. La
	# géométrie est identique pendant et après le trait (et après rechargement).

func _carve_resolution_for(cluster: Dictionary) -> int:
	var rect: Rect2i = cluster.get("rect", Rect2i())
	var area = rect.size.x * rect.size.y
	return 2 if area <= 40 else 1

func _byte_arrays_equal(a: PackedByteArray, b: PackedByteArray) -> bool:
	if a.size() != b.size():
		return false
	for i in range(a.size()):
		if a[i] != b[i]:
			return false
	return true

func is_carve_active() -> bool:
	return not _g._terrain_carves.is_empty()

func get_terrain_carves() -> Array:
	return TerrainCarveField.to_json_carves(_g._terrain_carves)

func get_carve_cluster_count() -> int:
	return _g._carve_cluster_nodes.size()

func get_carve_field() -> TerrainCarveField:
	return _g._carve_field

func _carves_equal(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in range(a.size()):
		var da: Dictionary = a[i]
		var db: Dictionary = b[i]
		for key in da.keys():
			if not db.has(key):
				return false
			if da[key] is Vector3:
				if not (db[key] is Vector3) or (da[key] as Vector3).distance_to(db[key]) > 0.00001:
					return false
			elif da[key] is Array:
				if not (db[key] is Array) or str(da[key]) != str(db[key]):
					return false
			elif da[key] != db[key]:
				return false
	return true

func is_relief_active() -> bool:
	return _g.is_terrain3d()

func has_terrain_relief() -> bool:
	return _compute_has_relief()

func _compute_has_relief() -> bool:
	if _g._terrain_w <= 0 or _g._terrain_h <= 0:
		return false
	if _g._terrain_heights.size() != _g._terrain_w * _g._terrain_h:
		return false
	for value in _g._terrain_heights:
		if absf(float(value)) > TERRAIN_RELIEF_EPSILON:
			return true
	return false

func _vertex_height(i: int, j: int) -> float:
	return TerrainSampler.vertex_height(_g._terrain_heights, _g._terrain_w, _g._terrain_h, i, j)

func _cell_height(cx: int, cy: int) -> float:
	return TerrainSampler.cell_height(_g._terrain_heights, _g._terrain_w, _g._terrain_h, cx, cy)

func get_cell_height(cx: int, cy: int) -> float:
	return _cell_height(cx, cy)

func get_terrain_heights() -> Array:
	return _g._terrain_heights.duplicate()

# ---------------------------------------------------------------------------
# Creusements volumétriques (Voie B) — clusters Marching Cubes
# ---------------------------------------------------------------------------

func get_terrain_size() -> Vector2i:
	return Vector2i(_g._terrain_w, _g._terrain_h)

func count_cells_below(level: float) -> int:
	var count = 0
	for y in range(_g._terrain_h):
		for x in range(_g._terrain_w):
			if _cell_height(x, y) < level - TERRAIN_RELIEF_EPSILON:
				count += 1
	return count

# ===========================================================================
# Jupe de falaise (îlot façon Dofus) — terrain3d uniquement
# ===========================================================================
