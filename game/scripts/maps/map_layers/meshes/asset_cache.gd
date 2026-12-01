extends RefCounted

## Instanciation et mesure des assets 3D de la couche `MapMeshes3D`.
##
## Extrait de `map_meshes_3d.gd` (V2, round 8) : cache/chargement des GLB
## livrés ou importés par l'utilisateur, volume de substitution, boîte
## englobante et recherche de nœud par méta. Aucun état : helpers statiques.
##
## Les GLB livrés (`res://assets/objects3d/...`) sont importés par Godot
## (ResourceLoader) ; les GLB utilisateur déposés dans `user://` ne le sont pas
## et passent par GLTFDocument — c'est `MapAssetLibrary` qui tranche.

const MapAssetLibraryScript := preload("res://scripts/maps/map_asset_library.gd")

## Dimensions du volume de substitution, en unités locales (cases).
const FALLBACK_BOX_SIZE := Vector3(0.9, 1.0, 0.9)


## Instancie l'asset comme scène 3D, qu'il soit livré et importé par Godot
## (res://) ou importé par l'utilisateur dans user:// (GLTFDocument/GLTFState).
## Renvoie null si vide / introuvable / illisible / non-3D (fallback).
static func instantiate_asset(asset_path: String) -> Node3D:
	var path := asset_path.strip_edges()
	if path.is_empty():
		return null
	return MapAssetLibraryScript.instantiate_object3d_scene(path)


## Volume de substitution : boîte neutre non éclairée, pied au sol, dimensionnée
## en unités locales (donc mise à l'échelle par la racine comme un vrai asset).
static func build_fallback(color: Color) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = FALLBACK_BOX_SIZE
	mesh_instance.mesh = box
	# Le pivot de la boîte est en son centre : on la remonte d'une demi-hauteur
	# pour que sa base repose exactement sur le plan du sol.
	mesh_instance.position.y = box.size.y * 0.5
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.roughness = 1.0
	mesh_instance.material_override = mat
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh_instance.set_meta("fallback", true)
	return mesh_instance


## Boîte englobante des géométries du mesh, exprimée dans le repère de la racine.
static func visual_aabb(visual: Node) -> AABB:
	var boxes: Array = []
	collect_mesh_aabbs(visual, Transform3D.IDENTITY, boxes)
	if boxes.is_empty():
		return AABB()
	var combined: AABB = boxes[0]
	for i in range(1, boxes.size()):
		combined = combined.merge(boxes[i])
	return combined


static func collect_mesh_aabbs(node: Node, xform: Transform3D, boxes: Array) -> void:
	if node is MeshInstance3D:
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh != null:
			boxes.append(xform * mesh_instance.get_aabb())
	for child in node.get_children():
		var child_xform := xform * (child as Node3D).transform if child is Node3D else xform
		collect_mesh_aabbs(child, child_xform, boxes)


## Premier descendant portant le meta demandé (null si absent).
static func find_child_with_meta(node: Node, meta_name: String) -> Node:
	if node == null:
		return null
	for child in node.get_children():
		if child.has_meta(meta_name):
			return child
		var nested := find_child_with_meta(child, meta_name)
		if nested != null:
			return nested
	return null
