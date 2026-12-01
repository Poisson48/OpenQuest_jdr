extends RefCounted

## Module extrait de `MapWater3D` : orchestration des bassins et des nœuds de brume.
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


func _clear_body_nodes() -> void:
	for node in _w._body_nodes:
		if node != null and is_instance_valid(node):
			node.hide()
			node.queue_free()
	_w._body_nodes = []


## Ajoute un maillage de bassin comme enfant (un nœud par bassin : niveaux et
## matériaux indépendants).
func _add_body_node(mesh: ArrayMesh, mat: Material) -> MeshInstance3D:
	var node = MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_w.add_child(node)
	_w._body_nodes.append(node)
	return node

# ===========================================================================
# Finitions CS2 — brume de pied de cascade (A/B `mist_enabled`)
# ===========================================================================
#
# Chaque chute reçoit DEUX quads de brume (voile vertical + nappe horizontale
# basse) accumulés dans UN maillage par bassin : un seul draw call, maillage
# non éclairé sans écriture de profondeur, budget borné par `MIST_MAX_QUADS`.
# `set_mist_enabled(0)` éteint l'uniform (discard) ET masque les nœuds : le
# rendu est alors strictement l'état précédent de la finition.


func _clear_mist_nodes() -> void:
	for node in _w._mist_nodes:
		if node != null and is_instance_valid(node):
			node.hide()
			node.queue_free()
	_w._mist_nodes = []
	_w._mist_quad_count = 0


## Ajoute un maillage de brume comme enfant (hors `_body_nodes` : le nombre de
## bassins et leurs surfaces restent inchangés).
func _add_mist_node(mesh: ArrayMesh) -> void:
	if mesh == null or mesh.get_surface_count() == 0:
		return
	if _w._mist_material == null:
		_w._mist_material = _w._make_mist_material()
	if _w._mist_material == null:
		# Shader de brume absent du projet : pas de brume plutôt qu'un
		# matériau par défaut opaque au pied des chutes.
		return
	var node = MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = _w._mist_material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visible = _w._mist_enabled
	_w.add_child(node)
	_w._mist_nodes.append(node)


## Reconstruit tous les bassins (lacs polygonaux + rivières/cascades).
func _rebuild_bodies() -> void:
	_clear_body_nodes()
	_clear_mist_nodes()
	_w._fall_count = 0
	_w._mesh_instance.mesh = null
	_w._mesh_instance.visible = false
	var submerged = 0
	var max_depth = 0.0
	var first: Dictionary = {}
	var depth_images: Array = []
	var footprints: Array = []
	var mist_meshes: Array = []
	for body in _w._water_bodies:
		if not (body is Dictionary):
			continue
		var kind = str((body as Dictionary).get("kind", "lake"))
		var is_river = kind == "river" \
			or ((body as Dictionary).get("path") is Array \
				and ((body as Dictionary)["path"] as Array).size() >= 2)
		var built = _w._build_river_body(body) if is_river else _w._build_lake_body(body)
		if built.is_empty():
			continue
		var dimg = built.get("image", null)
		if dimg is Image:
			depth_images.append(dimg)
			footprints.append(built.get("footprint", null))
		var mist_mesh = built.get("mist", null)
		if mist_mesh is ArrayMesh:
			mist_meshes.append(mist_mesh)
		submerged += int(built.get("submerged", 0))
		max_depth = maxf(max_depth, float(built.get("max_depth", 0.0)))
		_w._fall_count += int(built.get("falls", 0))
		_w._mist_quad_count += int(built.get("mist_quads", 0))
		if first.is_empty():
			first = built
	for mesh in mist_meshes:
		_add_mist_node(mesh)
	_w._build_shore_texture(depth_images, footprints)
	_w._submerged_count = submerged
	_w._max_depth = max_depth
	if first.is_empty():
		_w._active = false
		_w._depth_texture = null
		_w._depth_image = null
		_w._clear_decor()
		_w.visible = false
		return
	# API historique : exposée sur le premier bassin (tests, moteur, outils).
	_w._material = first.get("material")
	_w._depth_texture = first.get("texture")
	_w._depth_image = first.get("image")
	_w._active = true
	_w.visible = true
	_w._rebuild_decor()
