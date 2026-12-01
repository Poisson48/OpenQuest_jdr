extends Node3D
class_name MapMeshes3D

## Objets 3D gÃ©nÃ©riques (kind Â« mesh Â») posÃ©s sur la carte 2.5D â€” **faÃ§ade**.
##
## V2 (round 8) : la couche est dÃ©coupÃ©e en modules (`map_layers/meshes/`) ; ce
## fichier garde l'API publique utilisÃ©e par le moteur, l'Ã©tat de la couche
## (`_nodes`, `_mesh_entries`, index d'occlusion) et l'orchestration :
##   â€¢ `configure()` â€” chargement COMPLET (Ã©tat final identique Ã  l'historique) ;
##   â€¢ `sync()`      â€” DIFF par rapport Ã  l'Ã©tat courant (phase 4b) : rÃ©utilise/
##                     repositionne au lieu de reconstruire, `dirty_rect` et la
##                     paritÃ© ciblÃ©â†”rebuild sont prÃ©servÃ©s (editor_commit_perf_test) ;
##   â€¢ API publiques : terrain, budget d'ombres, ponts, drag live, occlusion.
##
## Modules (chacun possÃ¨de son propre Ã©tat) :
##   â€¢ `asset_cache.gd`          instanciation GLB / fallback / AABB ;
##   â€¢ `materials_quality.gd`    presets classique/cinÃ©ma, PBR, vÃ©gÃ©tation, ombre peinte ;
##   â€¢ `shadow_budget.gd`        budget d'ombres par distance (nÅ“uds vivants) ;
##   â€¢ `grounding.gd`            relief, ancrage des racines, inclinaison, ombres de contact ;
##   â€¢ `subparts.gd`             visuels procÃ©duraux, conformation au relief, feux ;
##   â€¢ `paths_bridges.gd`        rubans de chemin texturÃ©s + tabliers de pont ;
##   â€¢ `sync_diff.gd`            signature de pose / rÃ©utilisabilitÃ© (diff) ;
##   â€¢ `outline_lod.gd`          coque `*_outline` sans ombre + culling de distance.
##
## Chaque entrÃ©e de `map_data["meshes"]` rÃ©fÃ©rence une scÃ¨ne 3D importÃ©e
## (`res://assets/objects3d/<catÃ©gorie>/<nom>.glb`), instanciÃ©e telle quelle et
## positionnÃ©e sur la grille : `x`/`y` (cases, pivot au centre), `elevation`
## (cases), `display.rotation` (degrÃ©s, lacet inversÃ©), `display.scale`.
## L'Ã©chelle racine vaut `cell_size * display.scale`.
##
## **Fallback** : si l'asset est vide/introuvable/illisible (headless avant
## import des GLB), une boÃ®te neutre est posÃ©e au sol pour que la carte reste
## lisible et testable sans asset. Voir `materials_quality.gd` (preset CS2) et
## `shadow_budget.gd` (ombres par distance).

const AssetCacheScript := preload("res://scripts/maps/map_layers/meshes/asset_cache.gd")
const MaterialsQualityScript := preload("res://scripts/maps/map_layers/meshes/materials_quality.gd")
const ShadowBudgetScript := preload("res://scripts/maps/map_layers/meshes/shadow_budget.gd")
const GroundingScript := preload("res://scripts/maps/map_layers/meshes/grounding.gd")
const SubpartsScript := preload("res://scripts/maps/map_layers/meshes/subparts.gd")
const PathsBridgesScript := preload("res://scripts/maps/map_layers/meshes/paths_bridges.gd")
const SyncDiffScript := preload("res://scripts/maps/map_layers/meshes/sync_diff.gd")
const OutlineLodScript := preload("res://scripts/maps/map_layers/meshes/outline_lod.gd")

## Constantes historiques du contrat (tests/probes) : source unique dans les
## modules, exposÃ©es ici pour compatibilitÃ© de l'API de classe.
const CONTACT_SHADOW_HEIGHT := GroundingScript.CONTACT_SHADOW_HEIGHT
const FALLBACK_BOX_SIZE := AssetCacheScript.FALLBACK_BOX_SIZE
const FALLBACK_COLOR := MaterialsQualityScript.FALLBACK_COLOR

var _cell_size: float = 1.0
## id â†’ nÅ“ud racine (Node3D) du mesh, pour le dÃ©placement live.
var _nodes: Dictionary = {}
## id â†’ transparence d'occlusion courante (pour Ã©viter les changements inutiles).
var _occlusion_alpha: Dictionary = {}
## id â†’ cible de fondu d'occlusion.
var _occlusion_targets: Dictionary = {}
## id â†’ donnÃ©e source du mesh (pour reposer au sol sur relief en drag live).
var _mesh_entries: Dictionary = {}
## Hauteur de carte (cases) pour la perspective aÃ©rienne des objets.
var _map_height: int = 1
## id â†’ nÅ“uds `GeometryInstance3D` qui projettent une ombre (budget cinÃ©ma).
## RÃ©fÃ©rence PARTAGÃ‰E avec `shadow_budget.gd` (mÃªme dictionnaire, mutations
## visibles des deux cÃ´tÃ©s) : conservÃ© ici pour les tests/probes historiques.
var _shadow_casters: Dictionary = {}

## Modules de la couche (Ã©tat propre Ã  chacun).
var _materials = MaterialsQualityScript.new()
var _shadow_budget = ShadowBudgetScript.new()
var _grounding = GroundingScript.new()
var _subparts = SubpartsScript.new()
var _paths_bridges = PathsBridgesScript.new()


func _init() -> void:
	_shadow_budget.setup(self)
	_grounding.setup(self)
	_paths_bridges.setup(self)
	_subparts.setup(self)
	# Alias : le module d'ombres Ã©crit dans le MÃŠME dictionnaire que la faÃ§ade
	# (compatibilitÃ© des tests/probes qui lisent `layer._shadow_casters`).
	_shadow_budget._shadow_casters = _shadow_casters


## Reconstruit le calque. `map_data` est acceptÃ© pour cohÃ©rence avec les autres
## calques (MapProps3D) ; il sert Ã  la teinte d'ambiance du fallback et Ã  savoir
## si le style Ã©claire les objets (VTT) ou non (diorama/DD2, rendu peint).
func configure(meshes: Array, cell_size: float, map_data: Dictionary = {}) -> void:
	_cell_size = cell_size if cell_size > 0.0 else 1.0
	_grounding.set_cell_size(_cell_size)
	_paths_bridges.set_cell_size(_cell_size)
	_materials.apply_settings(map_data)
	_shadow_budget.configure_from_style(_materials.style_cfg())
	_map_height = maxi(1, int(map_data.get("height", 1)))
	_grounding.read_terrain(map_data)
	for child in get_children():
		remove_child(child)
		child.free()
	_nodes.clear()
	_mesh_entries.clear()
	_paths_bridges.clear()
	_subparts.clear()
	_shadow_budget.clear()
	for mesh_variant in meshes:
		if not mesh_variant is Dictionary:
			continue
		var mesh: Dictionary = mesh_variant
		if bool(mesh.get("hidden", false)):
			continue
		var node := _build_mesh(mesh)
		if node == null:
			continue
		add_child(node)
		_nodes[str(mesh.get("id", ""))] = node
		_mesh_entries[str(mesh.get("id", ""))] = mesh.duplicate(true)
	_shadow_budget.refresh_active_count()


## Met Ã  jour la couche par DIFF par rapport Ã  l'Ã©tat courant (Ã©tape b de la
## synchro incrÃ©mentale de l'Ã©diteur) : rÃ©utilise les nÅ“uds dont l'asset et les
## paramÃ¨tres visuels n'ont pas changÃ© (nouvelle pose et ombre de contact
## seulement), instancie uniquement les nouveaux, libÃ¨re les absents.
##
## Ã€ la diffÃ©rence de `configure()` (chargement complet), `sync()` ne relit NI le
## terrain NI le style/qualitÃ© : une synchro ciblÃ©e Â« meshes Â» ne les change pas.
## Le budget d'ombres est rÃ©appliquÃ© par l'appelant (`ComplexMapEngine3D`).
##
## Renvoie `{ "reused": n, "updated": n, "added": n, "removed": n }` (traces).
func sync(meshes: Array, cell_size: float, map_data: Dictionary = {}) -> Dictionary:
	_cell_size = cell_size if cell_size > 0.0 else 1.0
	_grounding.set_cell_size(_cell_size)
	_paths_bridges.set_cell_size(_cell_size)
	if not map_data.is_empty():
		_map_height = maxi(1, int(map_data.get("height", _map_height)))
	var stats := { "reused": 0, "updated": 0, "added": 0, "removed": 0 }
	var wanted: Dictionary = {}
	for mesh_variant in meshes:
		if not mesh_variant is Dictionary:
			continue
		var mesh: Dictionary = mesh_variant
		if bool(mesh.get("hidden", false)):
			continue
		var id := str(mesh.get("id", ""))
		if id.is_empty():
			continue
		wanted[id] = mesh
	# 1) LibÃ©rer les objets absents (supprimÃ©s, ou passÃ©s en `hidden`).
	for id_variant in _nodes.keys().duplicate():
		var id := str(id_variant)
		if wanted.has(id):
			continue
		_free_mesh(id)
		stats["removed"] = int(stats["removed"]) + 1
	# 2) RÃ©utiliser / repositionner / reconstruire, dans l'ordre du document.
	for id_variant in wanted.keys():
		var id := str(id_variant)
		var mesh: Dictionary = wanted[id_variant]
		var node: Node3D = _nodes.get(id, null) as Node3D
		var previous: Dictionary = _mesh_entries.get(id, {}) \
			if _mesh_entries.get(id) is Dictionary else {}
		if node != null and is_instance_valid(node) \
				and SyncDiffScript.can_reuse(previous, mesh):
			if SyncDiffScript.pose_signature(previous) != SyncDiffScript.pose_signature(mesh):
				_refresh_mesh_entry(id, mesh)
				stats["updated"] = int(stats["updated"]) + 1
			else:
				_mesh_entries[id] = mesh.duplicate(true)
				stats["reused"] = int(stats["reused"]) + 1
			continue
		# Asset ou paramÃ¨tres visuels diffÃ©rents : reconstruction ciblÃ©e.
		_free_mesh(id)
		var built := _build_mesh(mesh)
		if built == null:
			continue
		add_child(built)
		_nodes[id] = built
		_mesh_entries[id] = mesh.duplicate(true)
		stats["added"] = int(stats["added"]) + 1
	# Les lumiÃ¨res de feu des nÅ“uds libÃ©rÃ©s ont pu disparaÃ®tre : purge.
	_subparts.purge_fire_lights()
	_shadow_budget.refresh_active_count()
	return stats


## RÃ©applique une entrÃ©e modifiÃ©e Ã  un nÅ“ud existant : repose la racine, remet
## l'ombre de contact Ã  jour, et rebake les visuels procÃ©duraux dÃ©pendants du
## terrain (chemins, clÃ´tures) ou les ponts â€” mÃªmes opÃ©rations que le reposage
## de terrain, mais sur un seul objet.
func _refresh_mesh_entry(mesh_id: String, mesh: Dictionary) -> void:
	var node: Node3D = _nodes.get(mesh_id, null) as Node3D
	if node == null or not is_instance_valid(node):
		return
	_mesh_entries[mesh_id] = mesh.duplicate(true)
	var asset := str(mesh.get("asset", ""))
	var visual: Node = node.get_meta("visual", null) if node.has_meta("visual") else null
	if visual is MeshInstance3D:
		if PathsBridgesScript.is_bridge(asset):
			_paths_bridges.rebuild_bridge(visual as MeshInstance3D, mesh)
		elif (visual as Node).has_meta("flat_mesh"):
			_subparts.rebake_procedural_visual(visual as MeshInstance3D, mesh)
	_grounding.place_root(node, mesh)
	var shadow := AssetCacheScript.find_child_with_meta(node, "contact_shadow")
	if shadow is Node3D:
		_grounding.repose_contact_shadow(node, shadow as Node3D, _grounding.is_inclined(mesh))


## LibÃ¨re un objet de la couche et purge toutes ses entrÃ©es d'index.
func _free_mesh(mesh_id: String) -> void:
	var node: Node = _nodes.get(mesh_id, null)
	if node != null and is_instance_valid(node):
		if node.get_parent() == self:
			remove_child(node)
		node.free()
	_nodes.erase(mesh_id)
	_mesh_entries.erase(mesh_id)
	_shadow_budget.erase(mesh_id)
	_paths_bridges.erase(mesh_id)
	_occlusion_alpha.erase(mesh_id)
	_occlusion_targets.erase(mesh_id)


func _build_mesh(mesh: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = str(mesh.get("id", "mesh")) if not str(mesh.get("id", "")).is_empty() else "Mesh"
	var asset_path := str(mesh.get("asset", ""))
	var visual: Node = null
	if asset_path.begins_with("procedural://") or PathsBridgesScript.is_bridge(asset_path):
		var visual_mesh := _subparts.build_procedural_visual(mesh)
		if visual_mesh != null:
			visual = visual_mesh
	else:
		visual = AssetCacheScript.instantiate_asset(asset_path)
	var fallback := visual == null
	if fallback:
		visual = AssetCacheScript.build_fallback(_materials.fallback_color())
	root.add_child(visual)
	root.set_meta("visual", visual)
	_grounding.place_root(root, mesh)
	# Lanterne : petite lumiÃ¨re d'ambiance au sommet (le GLB porte dÃ©jÃ 
	# l'Ã©mission du verre, on ajoute juste la lueur qui Ã©claire le sol).
	if str(mesh.get("asset", "")).contains("lanterne"):
		var light := OmniLight3D.new()
		var top := AssetCacheScript.visual_aabb(visual).size.y
		light.position = Vector3(0.0, top * 0.85, 0.0)
		light.light_color = Color(1.0, 0.78, 0.45)
		light.light_energy = 1.4
		light.omni_range = 3.2
		light.shadow_enabled = false
		root.add_child(light)
	# Rendu 2.5D lÃ©ger : aucune ombre portÃ©e, aucune collision â€” SAUF preset
	# qualitÃ© `cinema` sur les assets rÃ©ellement importÃ©s (GLB) : eux seuls
	# projettent une vraie ombre de soleil (les visuels procÃ©duraux du moteur et
	# la coque d'encre `*_outline` restent sans ombre).
	var imported_asset := not asset_path.begins_with("procedural://") \
		and not PathsBridgesScript.is_bridge(asset_path)
	var cast_sun_shadow := _materials.cinema_quality() and imported_asset
	var depth01 := clampf(float(mesh.get("y", 0.0)) / float(maxi(1, _map_height)), 0.0, 1.0)
	_materials.sanitize_visual(visual, cast_sun_shadow, depth01)
	# Budget d'ombres : mÃ©morise les nÅ“uds capables de projeter pour pouvoir
	# les allumer/Ã©teindre selon la distance sans reconstruire l'objet.
	if cast_sun_shadow:
		var casters: Array = []
		ShadowBudgetScript.collect_shadow_casters(visual, casters)
		_shadow_budget.register_casters(str(mesh.get("id", "")), casters)
	# Ombre de contact peinte : ancre l'objet sur le dÃ©cor (pas d'effet Â« flottant Â»).
	# Les chemins texturÃ©s sont dÃ©jÃ  posÃ©s au ras du terrain : pas d'ombre ajoutÃ©e.
	if not (visual is Node and visual.has_meta("world_space")):
		_grounding.add_contact_shadow(root, visual, _grounding.is_inclined(mesh))
	root.set_meta("fallback", fallback)
	# DÃ©cor lÃ©ger : culling de distance pour les grandes cartes.
	if asset_path.contains("/vegetation/") or asset_path.contains("/props/"):
		OutlineLodScript.set_visibility_range(visual, 90.0)
	return root


## --- Relief de terrain (dÃ©lÃ¨gue Ã  `grounding.gd`, sans reconstruire les objets) ---

## Met Ã  jour le relief **sans reconstruire les objets** (pinceau de relief de
## l'Ã©diteur, appelÃ© Ã  chaque mouvement : les GLB ne sont pas rÃ©instanciÃ©s).
func set_terrain_heights(terrain_heights: Array, map_size: Vector2i = Vector2i.ZERO,
		dirty_rect: Rect2 = Rect2(), shared_field = null) -> void:
	_grounding.set_terrain_heights(terrain_heights, map_size, dirty_rect, shared_field)


## Met Ã  jour les creusements volumÃ©triques (Voie B) : les objets sont reposÃ©s
## sur le sol visible (fond de trou / sol de grotte si concernÃ©s).
func set_terrain_carves(carves: Array, dirty_rect: Rect2 = Rect2(), shared_field = null) -> void:
	_grounding.set_terrain_carves(carves, dirty_rect, shared_field)


## Met Ã  jour la sculpture volumÃ©trique (dÃ©placement lissÃ©).
func set_terrain_sculpt(sculpt: Dictionary, dirty_rect: Rect2 = Rect2(),
		shared_field = null) -> void:
	_grounding.set_terrain_sculpt(sculpt, dirty_rect, shared_field)


## --- Budget d'ombres par distance (preset cinÃ©ma) â€” dÃ©lÃ¨gue Ã  `shadow_budget.gd` ---

## Allume/Ã©teint les ombres des objets selon la distance au point visÃ© (monde,
## xz). `budget_cells` vient du preset (`shadowDistance`) ; -1 = illimitÃ©.
## Renvoie le nombre d'objets projetant une ombre.
func update_shadow_budget(focus_world: Vector2) -> int:
	return _shadow_budget.update_shadow_budget(focus_world)


## Force le budget d'ombres (cases ; -1 = illimitÃ©) sans reconstruire la carte.
func set_shadow_budget_cells(cells: float) -> void:
	_shadow_budget.set_shadow_budget_cells(cells)


## Budget d'ombres courant en cases (-1 = illimitÃ©).
func get_shadow_budget_cells() -> float:
	return _shadow_budget.get_shadow_budget_cells()


## Nombre d'objets projetant actuellement une ombre (budget appliquÃ©).
func get_active_shadow_casters() -> int:
	return _shadow_budget.get_active_shadow_casters()


## Nombre d'objets capables de projeter une ombre (preset cinÃ©ma).
func get_shadow_caster_count() -> int:
	return _shadow_budget.get_shadow_caster_count()


## --- Ponts (dÃ©lÃ¨gue Ã  `paths_bridges.gd`) ---

func update_bridge(entry: Dictionary) -> void:
	_paths_bridges.update_bridge(entry)


func bridge_height_at(x: float, z: float) -> float:
	return _paths_bridges.bridge_height_at(x, z)


func bridge_endpoints(id: String) -> PackedVector3Array:
	return _paths_bridges.bridge_endpoints(id)


func raycast_bridges(origin: Vector3, direction: Vector3) -> Vector3:
	return _paths_bridges.raycast_bridges(origin, direction)


## --- Estompage d'occlusion (murs/bÃ¢timents entre la camÃ©ra et le personnage) ---

## Estompe les murs/bÃ¢timents situÃ©s entre la camÃ©ra et le personnage, pour
## qu'il ne disparaisse pas derriÃ¨re une faÃ§ade. Approximation par distance au
## segment camÃ©ra â†’ personnage, sans raycast physique.
func set_occlusion_fade(camera_pos: Vector3, target_pos: Vector3) -> void:
	var from := camera_pos
	var to := target_pos
	var segment := to - from
	var length_sq := segment.length_squared()
	if length_sq < 0.01:
		return
	for id_variant in _nodes.keys():
		var id := str(id_variant)
		var root = _nodes.get(id)
		if root == null or not is_instance_valid(root):
			continue
		var entry: Dictionary = _mesh_entries.get(id, {}) if _mesh_entries.get(id) is Dictionary else {}
		var asset := str(entry.get("asset", "")).to_lower()
		var alpha := 0.0
		if OutlineLodScript.is_occludable_asset(asset):
			var center: Vector3 = root.global_position
			var t := clampf((center - from).dot(segment) / length_sq, 0.0, 1.0)
			var closest := from + segment * t
			var distance := center.distance_to(closest)
			if t > 0.04 and t < 0.96 and distance < 1.1:
				alpha = 0.42
		_occlusion_targets[id] = alpha


func _process(delta: float) -> void:
	_subparts.tick_fire(delta)
	if _occlusion_targets.is_empty():
		return
	for id_variant in _occlusion_targets.keys():
		var id := str(id_variant)
		var root = _nodes.get(id)
		if root == null or not is_instance_valid(root):
			_occlusion_targets.erase(id)
			continue
		var target := float(_occlusion_targets[id])
		var current := float(root.get_meta("occlusion_alpha", target))
		var next := lerpf(current, target, clampf(delta * 10.0, 0.0, 1.0))
		if absf(next - target) < 0.01:
			next = target
		_apply_visual_transparency(root, next)


func _apply_visual_transparency(root: Node, alpha: float) -> void:
	if root.has_meta("occlusion_alpha") and is_equal_approx(float(root.get_meta("occlusion_alpha")), alpha):
		return
	root.set_meta("occlusion_alpha", alpha)
	_set_transparency_recursive(root, alpha)


func _set_transparency_recursive(node: Node, alpha: float) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).transparency = alpha
	for child in node.get_children():
		_set_transparency_recursive(child, alpha)


## ===========================================================================
# Drag live : transform d'un objet sans reconstruire la scÃ¨ne
## ===========================================================================

## Repositionne un mesh sans reconstruire la scÃ¨ne (glisser en cours).
## Sur relief, le pied est reposÃ© sur la nouvelle hauteur et l'inclinaison
## rÃ©Ã©valuÃ©e ; sur terrain plat, comportement historique (x/z seulement).
func set_mesh_position(mesh_id: String, gx: float, gy: float) -> void:
	if not _nodes.has(mesh_id):
		return
	var node: Node3D = _nodes[mesh_id]
	var entry: Dictionary = _mesh_entries.get(mesh_id, {})
	if not entry.is_empty():
		_paths_bridges.move_entry(entry, gx, gy)
		if PathsBridgesScript.is_bridge(str(entry.get("asset", ""))):
			update_bridge(entry)
			return
		_mesh_entries[mesh_id] = entry
		if _grounding.terrain_relief():
			_grounding.place_root(node, entry)
			var shadow := AssetCacheScript.find_child_with_meta(node, "contact_shadow")
			if shadow is Node3D:
				_grounding.repose_contact_shadow(
					node, shadow as Node3D, _grounding.is_inclined(entry))
			return
	node.position.x = gx * _cell_size + _cell_size * 0.5
	node.position.z = gy * _cell_size + _cell_size * 0.5


## Met Ã  jour la transform d'un objet 3D **sans reconstruire la scÃ¨ne**
## (drag live : dÃ©placement, rotation, redimensionnement). `fields` reprend les
## clÃ©s du document (x, y, w, h, sizeX/Y/Z, displayâ€¦). Ã‰vite le rebuild complet
## des couches Ã  chaque mouvement de souris (freeze d'environ 1 s avec le kit HD).
func set_mesh_fields(mesh_id: String, fields: Dictionary) -> void:
	if not _nodes.has(mesh_id):
		return
	var node: Node3D = _nodes[mesh_id]
	var entry: Dictionary = _mesh_entries.get(mesh_id, {})
	if entry.is_empty():
		return
	entry = entry.duplicate()
	for key in fields:
		if key == "display" and fields[key] is Dictionary:
			var display: Dictionary = (entry.get("display", {}) as Dictionary).duplicate()
			for dkey in (fields[key] as Dictionary):
				display[dkey] = (fields[key] as Dictionary)[dkey]
			entry["display"] = display
		else:
			entry[key] = fields[key]
	_mesh_entries[mesh_id] = entry
	if PathsBridgesScript.is_bridge(str(entry.get("asset", ""))):
		update_bridge(entry)
		return
	_grounding.place_root(node, entry)
	var shadow := AssetCacheScript.find_child_with_meta(node, "contact_shadow")
	if shadow is Node3D:
		_grounding.repose_contact_shadow(node, shadow as Node3D, _grounding.is_inclined(entry))


## --- CompatibilitÃ© des anciens points d'entrÃ©e privÃ©s (tests/probes) ---
#
# `map_terrain_test` et les sondes de perf (`scripts/debug/perf_probe_*.gd`)
# appellent encore ces helpers sur la couche : wrappers d'une ligne vers les
# modules, pour ne pas casser l'outillage existant.

## Premier descendant portant le meta demandÃ© (null si absent).
func _find_child_with_meta(node: Node, meta_name: String) -> Node:
	return AssetCacheScript.find_child_with_meta(node, meta_name)


## BoÃ®te englobante des gÃ©omÃ©tries du mesh, exprimÃ©e dans le repÃ¨re de la racine.
func _visual_aabb(visual: Node) -> AABB:
	return AssetCacheScript.visual_aabb(visual)


## Instancie un asset GLB (scÃ¨ne 3D) â€” null si indisponible (fallback).
func _instantiate_asset(asset_path: String) -> Node3D:
	return AssetCacheScript.instantiate_asset(asset_path)


## Coupe les ombres, neutralise les collisions et rÃ¨gle le matÃ©riau des meshes.
func _sanitize_visual(node: Node, cast_sun_shadow: bool = false, depth01: float = 1.0) -> void:
	_materials.sanitize_visual(node, cast_sun_shadow, depth01)


func has_mesh(mesh_id: String) -> bool:
	return _nodes.has(mesh_id)


## Vrai si le mesh `mesh_id` est rendu par le volume de substitution.
func is_fallback(mesh_id: String) -> bool:
	if not _nodes.has(mesh_id):
		return false
	return bool((_nodes[mesh_id] as Node).get_meta("fallback", false))
