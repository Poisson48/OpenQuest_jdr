extends RefCounted

## Ancrage terrain, poses et ombres de contact de la couche `MapMeshes3D`.
##
## Extrait de `map_meshes_3d.gd` (V2, round 8) : lecture du relief fourni par
## le document (`terrainHeights` / `terrainCarves` / `terrainSculpt`),
## ÃƒÂ©chantillonnage (dÃƒÂ©lÃƒÂ¨gue ÃƒÂ  `TerrainSampler` depuis le round 7), pose des
## racines sur le sol, inclinaison sur pente (`tiltToTerrain`) et ombres de
## contact peintes.
##
## **Relief de terrain (M6, faÃƒÂ§on Rust / Fallout 76)** : si
## `map_data["terrainHeights"]` a un relief non nul, chaque objet **suit le sol**
## (option `followTerrain`, dÃƒÂ©faut `true`) :
##   Ã¢â‚¬Â¢ ÃƒÂ©chantillonnage de la hauteur au centre et aux 4 coins de l'empreinte
##     (`w`/`h` en cases) et pose de la racine sur la hauteur **maximale**
##     (`base_y`), pour ne jamais s'enterrer ; un objet **droit** (bÃƒÂ¢timent) se
##     pose sur la hauteur moyenne de son empreinte et reste vertical ;
##   Ã¢â‚¬Â¢ si `tiltToTerrain = true` (rochers, arbresÃ¢â‚¬Â¦) et au-delÃƒÂ  de
##     `SLOPE_INCLINE_THRESHOLD_DEG` de pente, l'objet est inclinÃƒÂ© pour aligner
##     son axe +Y sur `terrain_normal_at`, en conservant le lacet
##     `display.rotation` ;
##   Ã¢â‚¬Â¢ l'ombre de contact reste horizontale et se pose ÃƒÂ  `base_y + 0.02` monde.
## `followTerrain = false` Ã¢â€ â€™ comportement historique (pied sur le plan y=0).

const TerrainCarveField := preload("res://scripts/maps/terrain/terrain_carve_field.gd")
const TerrainSampler := preload("res://scripts/maps/terrain/terrain_sampler.gd")
const AssetCacheScript := preload("res://scripts/maps/map_layers/meshes/asset_cache.gd")
const PathsBridgesScript := preload("res://scripts/maps/map_layers/meshes/paths_bridges.gd")

## Hauteur monde de l'ombre de contact au-dessus du sol (unitÃƒÂ©s monde).
const CONTACT_SHADOW_HEIGHT := 0.02
## Pente (en degrÃƒÂ©s) au-delÃƒÂ  de laquelle l'objet s'incline sur le terrain.
const SLOPE_INCLINE_THRESHOLD_DEG := 8.0
## Seuil sous lequel une case de relief est considÃƒÂ©rÃƒÂ©e comme plate.
const TERRAIN_RELIEF_EPSILON := 0.001

var _host = null
var _cell_size: float = 1.0
## Relief : hauteurs par case (tableau plat, convention grille centrÃƒÂ©e case).
var _terrain_heights: Array = []
## Creusements volumÃƒÂ©triques (Voie B) + champ terre/vide associÃƒÂ©.
var _terrain_carves: Array = []
var _terrain_sculpt: Dictionary = {}
var _terrain_field: TerrainCarveField = null
var _terrain_w: int = 0
var _terrain_h: int = 0
var _terrain_relief: bool = false

func setup(host) -> void:
	_host = host

func set_cell_size(cell_size: float) -> void:
	_cell_size = cell_size if cell_size > 0.0 else 1.0

func cell_size() -> float:
	return _cell_size


func terrain_relief() -> bool:
	return _terrain_relief


func terrain_field() -> TerrainCarveField:
	return _terrain_field


## Met ÃƒÂ  jour le relief **sans reconstruire les objets** (pinceau de relief de
## l'ÃƒÂ©diteur, appelÃƒÂ© ÃƒÂ  chaque mouvement : les GLB ne sont pas rÃƒÂ©instanciÃƒÂ©s).
## Repose les racines existantes sur les nouvelles hauteurs et rÃƒÂ©ÃƒÂ©value
## l'inclinaison + l'ombre de contact.
func set_terrain_heights(terrain_heights: Array, map_size: Vector2i = Vector2i.ZERO,
		dirty_rect: Rect2 = Rect2(), shared_field = null) -> void:
	_terrain_heights = terrain_heights if terrain_heights is Array else []
	if map_size.x > 0:
		_terrain_w = map_size.x
	if map_size.y > 0:
		_terrain_h = map_size.y
	_terrain_relief = false
	if _terrain_w <= 0 or _terrain_h <= 0 or _terrain_heights.size() != _terrain_w * _terrain_h:
		_terrain_heights = []
	for value in _terrain_heights:
		if absf(float(value)) > TERRAIN_RELIEF_EPSILON:
			_terrain_relief = true
			break
	_refresh_terrain_field(shared_field)
	_reseat_nodes(dirty_rect)


## Met ÃƒÂ  jour les creusements volumÃƒÂ©triques (Voie B) : les objets sont reposÃƒÂ©s
## sur le sol visible (fond de trou / sol de grotte si concernÃƒÂ©s).
func set_terrain_carves(carves: Array, dirty_rect: Rect2 = Rect2(), shared_field = null) -> void:
	_terrain_carves = TerrainCarveField.normalize_carves(carves)
	_refresh_terrain_field(shared_field)
	_reseat_nodes(dirty_rect)


## Met ÃƒÂ  jour la sculpture volumÃƒÂ©trique (dÃƒÂ©placement lissÃƒÂ©) : les objets sont
## reposÃƒÂ©s sur la terre sculptÃƒÂ©e.
func set_terrain_sculpt(sculpt: Dictionary, dirty_rect: Rect2 = Rect2(),
		shared_field = null) -> void:
	_terrain_sculpt = sculpt if sculpt is Dictionary else {}
	_refresh_terrain_field(shared_field)
	_reseat_nodes(dirty_rect)


## Champ de terrain : adopte le champ PARTAGÃƒâ€° fourni par le moteur (une seule
## construction par tampon) ou rafraÃƒÂ®chit le nÃƒÂ´tre en place (jamais de nouvelle
## allocation par tampon Ã¢â‚¬â€ voir phase 4f, Ã¢â€°Â¤16 ms/tampon).
func _refresh_terrain_field(shared_field = null) -> void:
	if shared_field is TerrainCarveField:
		_terrain_field = shared_field
		return
	if _terrain_field == null:
		_terrain_field = TerrainCarveField.new(
			_terrain_heights, _terrain_w, _terrain_h, _terrain_carves, _terrain_sculpt)
	else:
		_terrain_field.set_data(_terrain_heights, _terrain_w, _terrain_h, _terrain_carves)
		_terrain_field.set_sculpt(_terrain_sculpt)


## Repose les racines existantes (position, inclinaison, ombre de contact).
## `dirty_rect` (cases) restreint le reposage aux objets proches de l'ÃƒÂ©dition de
## terrain : un tampon de brosse ne doit pas repositionner les 114 objets.
func _reseat_nodes(dirty_rect: Rect2 = Rect2()) -> void:
	var region := dirty_rect.grow(2.5)
	for id in _host._nodes:
		var node: Node3D = _host._nodes[id]
		var entry: Dictionary = _host._mesh_entries.get(id, {})
		if node == null or not is_instance_valid(node) or entry.is_empty():
			continue
		if region.size.x > 0.0 and region.size.y > 0.0 \
				and not region.has_point(Vector2(float(entry.get("x", 0.0)), float(entry.get("y", 0.0)))):
			continue
		var visual: Node = node.get_meta("visual", null) if node.has_meta("visual") else null
		if visual is MeshInstance3D:
			if PathsBridgesScript.is_bridge(str(entry.get("asset", ""))):
				_host._paths_bridges.rebuild_bridge(visual, entry)
			elif visual.has_meta("flat_mesh"):
				_host._subparts.rebake_procedural_visual(visual, entry)
		place_root(node, entry)
		var shadow := AssetCacheScript.find_child_with_meta(node, "contact_shadow")
		if shadow is Node3D:
			repose_contact_shadow(node, shadow as Node3D, is_inclined(entry))


## Lit le relief fourni par le document (`terrainHeights` + `terrainCarves` +
## dimensions carte). Tableau absent / mal dimensionnÃƒÂ© Ã¢â€ â€™ terrain plat
## (comportement historique).
func read_terrain(map_data: Dictionary) -> void:
	_terrain_heights = []
	_terrain_w = maxi(0, int(map_data.get("width", 0)))
	_terrain_h = maxi(0, int(map_data.get("height", 0)))
	_terrain_relief = false
	_terrain_carves = TerrainCarveField.normalize_carves(map_data.get("terrainCarves", []))
	_terrain_sculpt = map_data.get("terrainSculpt", {}) \
		if map_data.get("terrainSculpt") is Dictionary else {}
	if _terrain_w > 0 and _terrain_h > 0:
		var raw = map_data.get("terrainHeights", [])
		if (raw is Array) and (raw as Array).size() == _terrain_w * _terrain_h:
			_terrain_heights = raw
			for value in _terrain_heights:
				if absf(float(value)) > TERRAIN_RELIEF_EPSILON:
					_terrain_relief = true
					break
	_terrain_field = TerrainCarveField.new(
		_terrain_heights, _terrain_w, _terrain_h, _terrain_carves, _terrain_sculpt)


## Hauteur du terrain (en cases) aux coordonnÃƒÂ©es grille **centrÃƒÂ©es case** Ã¢â‚¬â€
## mÃƒÂªme convention que `ComplexMapEngine3D.terrain_height_at` (entier = centre
## de case, interpolation bilinÃƒÂ©aire entre centres, 0 hors carte). Avec
## creusements (Voie B) : sol visible depuis le dessus.
func terrain_height_at(gx: float, gy: float) -> float:
	if not _terrain_carves.is_empty() and _terrain_field != null:
		if gx < -0.5 or gy < -0.5 or gx > float(_terrain_w) - 0.5 or gy > float(_terrain_h) - 0.5:
			return 0.0
		return _terrain_field.top_surface_at(gx, gy)
	if not _terrain_relief or _terrain_heights.is_empty():
		return 0.0
	return TerrainSampler.sample_centered(_terrain_heights, _terrain_w, _terrain_h, gx, gy)


## Normale du terrain aux coordonnÃƒÂ©es grille (voir `terrain_normal_at` moteur).
func terrain_normal_at(gx: float, gy: float) -> Vector3:
	if not _terrain_carves.is_empty() and _terrain_field != null:
		return _terrain_field.normal_at(gx, gy)
	if not _terrain_relief:
		return Vector3.UP
	return TerrainSampler.normal_at(_terrain_heights, _terrain_w, _terrain_h, gx, gy,
		0.5, TERRAIN_RELIEF_EPSILON)


## Pente en degrÃƒÂ©s ÃƒÂ  partir d'une normale (0 = plat).
func slope_degrees(normal: Vector3) -> float:
	return rad_to_deg(acos(clampf(normal.normalized().y, -1.0, 1.0)))


## Empreinte au sol du mesh, en cases (centre + 4 coins ÃƒÂ©chantillonnÃƒÂ©s).
func mesh_footprint(mesh: Dictionary) -> Vector2:
	return Vector2(
		maxf(0.01, float(mesh.get("w", 1.0))),
		maxf(0.01, float(mesh.get("h", 1.0)))
	)


## Hauteur monde de la base sur le terrain. Objet **inclinÃƒÂ©** : max des hauteurs
## sous l'empreinte (le point haut porte l'objet). Objet **droit** (bÃƒÂ¢timents) :
## moyenne des hauteurs, pour s'asseoir dans la pente sans flotter d'un cÃƒÂ´tÃƒÂ©.
func terrain_base_y(mesh: Dictionary) -> float:
	if not _terrain_relief:
		return 0.0
	var gx := float(mesh.get("x", 0.0))
	var gy := float(mesh.get("y", 0.0))
	var footprint := mesh_footprint(mesh)
	var half := footprint * 0.5
	var samples := [
		terrain_height_at(gx, gy),
		terrain_height_at(gx - half.x, gy - half.y),
		terrain_height_at(gx + half.x, gy - half.y),
		terrain_height_at(gx - half.x, gy + half.y),
		terrain_height_at(gx + half.x, gy + half.y),
	]
	if is_inclined(mesh):
		var best := 0.0
		for value in samples:
			best = maxf(best, float(value))
		return best * _cell_size
	var total := 0.0
	for value in samples:
		total += float(value)
	return (total / float(samples.size())) * _cell_size


## RepÃƒÂ¨re de rotation qui aligne +Y sur `up` (normale du terrain) en conservant
## le lacet demandÃƒÂ© autour de cet axe.
func basis_with_up(up: Vector3, yaw: float) -> Basis:
	var up_n := up.normalized()
	var forward := Basis(Vector3.UP, yaw) * Vector3(0, 0, 1)
	forward = forward - up_n * forward.dot(up_n)
	if forward.length() < 0.001:
		forward = Vector3(0, 0, 1) - up_n * up_n.z
		if forward.length() < 0.001:
			forward = Vector3(1, 0, 0)
	forward = forward.normalized()
	var right := up_n.cross(forward).normalized()
	return Basis(right, up_n, right.cross(up_n))


## Hauteur de la surface **rendue** du terrain (maillage ÃƒÂ  un sommet par nÃ…â€œud,
## moyennes de coins), et non la hauteur des centres de cases : indispensable
## pour que chemins, clÃƒÂ´tures et rochers ne flottent pas sur les pentes.
func terrain_surface_height_at(gx: float, gy: float) -> float:
	if not _terrain_relief or _terrain_w <= 0 or _terrain_h <= 0:
		return 0.0
	return TerrainSampler.vertex_bilinear(_terrain_heights, _terrain_w, _terrain_h, gx, gy)


func terrain_vertex_height(i: int, j: int) -> float:
	return TerrainSampler.vertex_height(_terrain_heights, _terrain_w, _terrain_h, i, j)


## Hauteur du sol sous un pont (champ de terrain, en unitÃƒÂ©s monde).
func bridge_ground_height(x: float, z: float) -> float:
	if _terrain_field == null:
		return 0.0
	return _terrain_field.top_surface_at(x / _cell_size, z / _cell_size, true) * _cell_size


## Facteurs d'ÃƒÂ©chelle par axe pour obtenir les dimensions dÃƒÂ©clarÃƒÂ©es (en cases).
## `sizeX`/`sizeY`/`sizeZ` permettent de redimensionner un objet 3D par axe
## (calculÃƒÂ©es depuis l'AABB du GLB ÃƒÂ  la pose, ÃƒÂ©ditables dans l'inspecteur).
func mesh_dimensions(mesh: Dictionary, visual: Node) -> Vector3:
	var sx := float(mesh.get("sizeX", 0.0))
	var sy := float(mesh.get("sizeY", 0.0))
	var sz := float(mesh.get("sizeZ", 0.0))
	if sx <= 0.0 and sy <= 0.0 and sz <= 0.0:
		return Vector3.ZERO
	var display: Dictionary = mesh.get("display", {}) if mesh.get("display") is Dictionary else {}
	var display_scale := maxf(0.01, float(display.get("scale", 1.0)))
	var natural := AssetCacheScript.visual_aabb(visual).size
	var out := Vector3.ONE * display_scale
	if sx > 0.0:
		out.x = sx / maxf(0.001, natural.x)
	if sy > 0.0:
		out.y = sy / maxf(0.001, natural.y)
	if sz > 0.0:
		out.z = sz / maxf(0.001, natural.z)
	return out


## Pose / repose la racine d'un mesh : pied sur le terrain (hauteur **moyenne**
## de l'empreinte pour un bÃƒÂ¢timent droit, **maximale** pour un objet inclinÃƒÂ© via
## `tiltToTerrain`), ÃƒÂ©lÃƒÂ©vation, puis inclinaison si la pente dÃƒÂ©passe le seuil.
func place_root(root: Node3D, mesh: Dictionary) -> void:
	var visual_node: Node = root.get_meta("visual", null) if root.has_meta("visual") else null
	# Mesh dÃƒÂ©jÃƒÂ  cuit en coordonnÃƒÂ©es monde (chemin texturÃƒÂ©) : aucune translation
	# ni mise ÃƒÂ  l'ÃƒÂ©chelle de la racine Ã¢â‚¬â€ les sommets sont directement dans le
	# repÃƒÂ¨re du monde (comme le terrain lui-mÃƒÂªme).
	if visual_node != null and visual_node.has_meta("world_space"):
		root.position = Vector3.ZERO
		root.rotation_degrees = Vector3.ZERO
		root.scale = Vector3.ONE
		return
	var display: Dictionary = mesh.get("display", {}) if mesh.get("display") is Dictionary else {}
	var display_scale := maxf(0.01, float(display.get("scale", 1.0)))
	var gx := float(mesh.get("x", 0.0))
	var gy := float(mesh.get("y", 0.0))
	var elevation := float(mesh.get("elevation", 0.0)) * _cell_size
	var terrain_baked := visual_node != null and visual_node.has_meta("terrain_baked")
	var base_y := 0.0 if terrain_baked else (
		terrain_base_y(mesh) if follows_terrain(mesh) else 0.0)
	var yaw := -float(display.get("rotation", 0.0))
	var visual: Node = visual_node
	var dimensions := mesh_dimensions(mesh, visual) if visual != null else Vector3.ZERO
	var scale_vec: Vector3
	if dimensions == Vector3.ZERO:
		scale_vec = Vector3.ONE * _cell_size * display_scale
	else:
		# Dimensions en cases ; l'unitÃƒÂ© de l'asset vaut 1 case (world = cases * cell).
		scale_vec = dimensions * _cell_size
	root.position = Vector3(
		gx * _cell_size + _cell_size * 0.5,
		base_y + elevation,
		gy * _cell_size + _cell_size * 0.5
	)
	if is_inclined(mesh):
		var normal := terrain_normal_at(gx, gy)
		var basis := basis_with_up(normal, deg_to_rad(yaw))
		root.transform = Transform3D(basis.scaled(scale_vec), root.position)
	else:
		root.rotation_degrees = Vector3(0.0, yaw, 0.0)
		root.scale = scale_vec


## Vrai si ce mesh doit suivre le terrain (option par objet, dÃƒÂ©faut oui).
func follows_terrain(mesh: Dictionary) -> bool:
	return _terrain_relief and bool(mesh.get("followTerrain", true))


## Vrai si le mesh doit ÃƒÂªtre inclinÃƒÂ© : relief suivi + option `tiltToTerrain`
## activÃƒÂ©e (dÃƒÂ©faut false : les bÃƒÂ¢timents restent droits, mÃƒÂªme en pente) + pente > seuil.
func is_inclined(mesh: Dictionary) -> bool:
	if not follows_terrain(mesh):
		return false
	if not bool(mesh.get("tiltToTerrain", false)):
		return false
	var normal := terrain_normal_at(float(mesh.get("x", 0.0)), float(mesh.get("y", 0.0)))
	return slope_degrees(normal) > SLOPE_INCLINE_THRESHOLD_DEG


## Ajoute l'ombre de contact peinte : quad horizontal alpha, dÃƒÂ©gradÃƒÂ© radial,
## centrÃƒÂ© sur l'empreinte XZ rÃƒÂ©elle du mesh, posÃƒÂ© ÃƒÂ  `CONTACT_SHADOW_HEIGHT`
## unitÃƒÂ©s monde au-dessus de la **base de l'objet** (donc au-dessus du terrain,
## pas du plan y=0). Sur une pente, l'ombre reste horizontale (le parent est
## inclinÃƒÂ© : on contre-rotations dans son repÃƒÂ¨re).
func add_contact_shadow(root: Node3D, visual: Node, inclined: bool = false) -> void:
	var bounds := AssetCacheScript.visual_aabb(visual)
	var footprint := Vector2(bounds.size.x, bounds.size.z)
	if footprint.x <= 0.001 or footprint.y <= 0.001:
		# ScÃƒÂ¨ne sans gÃƒÂ©omÃƒÂ©trie mesurable : empreinte par dÃƒÂ©faut d'une case.
		footprint = Vector2(AssetCacheScript.FALLBACK_BOX_SIZE.x,
			AssetCacheScript.FALLBACK_BOX_SIZE.z)
	var center := Vector2(bounds.position.x + bounds.size.x * 0.5,
		bounds.position.z + bounds.size.z * 0.5)

	var shadow := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = footprint
	shadow.mesh = quad
	# Quad XY Ã¢â€ â€™ couchÃƒÂ© sur XZ, face vers le haut (mÃƒÂªme convention que les dÃƒÂ©cors
	# ÃƒÂ  plat de MapProps3D).
	shadow.material_override = _host._materials.contact_shadow_material()
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shadow.set_meta("contact_shadow", true)
	shadow.set_meta("contact_center", center)
	shadow.set_meta("shadow_inclined", inclined)
	root.add_child(shadow)
	repose_contact_shadow(root, shadow, inclined)


## Repositionne / rÃƒÂ©oriente l'ombre de contact aprÃƒÂ¨s un dÃƒÂ©placement ou un
## changement de pente. Toujours horizontale en monde, `CONTACT_SHADOW_HEIGHT`
## au-dessus de la base de la racine.
func repose_contact_shadow(root: Node3D, shadow: Node3D, inclined: bool) -> void:
	var center: Vector2 = shadow.get_meta("contact_center", Vector2.ZERO)
	# DÃƒÂ©calage vertical monde constant : compensÃƒÂ© par l'ÃƒÂ©chelle/rotation racine.
	var vertical_local: Vector3 = root.transform.basis.inverse() * Vector3(0.0, CONTACT_SHADOW_HEIGHT, 0.0)
	shadow.position = Vector3(
		center.x + vertical_local.x,
		vertical_local.y,
		center.y + vertical_local.z
	)
	var flat_basis := Basis(Vector3.RIGHT, -PI * 0.5)
	if inclined:
		# La racine est inclinÃƒÂ©e : annuler sa rotation pour garder l'ombre ÃƒÂ  plat.
		var parent_rot := root.transform.basis.orthonormalized()
		shadow.transform = Transform3D(parent_rot.inverse() * flat_basis, shadow.position)
	else:
		shadow.transform = Transform3D(flat_basis, shadow.position)
