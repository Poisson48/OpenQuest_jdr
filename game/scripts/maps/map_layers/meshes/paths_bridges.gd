extends RefCounted

## Chemins texturÃ©s et ponts procÃ©duraux de la couche `MapMeshes3D`.
##
## Extrait de `map_meshes_3d.gd` (V2, round 8) : construction du ruban de chemin
## cuit en coordonnÃ©es monde (UV.x le long du tracÃ©, UV.y en travers, bords
## semi-transparents estompÃ©s par le shader `path_ribbon`), paramÃ¨tres du
## tablier de pont partagÃ©s avec le moteur (figurines, raycast) et cache des
## tabliers pour `bridge_height_at`/`bridge_endpoints`/`raycast_bridges`.
##
## La couche `MapMeshes3D` possÃ¨de cette instance ; elle rÃ©fÃ©rence l'ancrage
## terrain (`_host._grounding`) pour poser le ruban et les rives du pont.

const MapAssetLibraryScript := preload("res://scripts/maps/map_asset_library.gd")
const ProceduralBridgeMeshScript := preload("res://scripts/maps/construction/procedural_bridge_mesh.gd")
const ProceduralPathMeshScript := preload("res://scripts/maps/construction/procedural_path_mesh.gd")
const PathRibbonShader := preload("res://shaders/path_ribbon.gdshader")

## Nombre de points en travers du ruban de chemin (centre opaque â†’ bords fondus).
const PATH_ACROSS := 4

var _host = null
var _cell_size: float = 1.0
var _bridge_decks: Dictionary = {}


func setup(host) -> void:
	_host = host


func set_cell_size(cell_size: float) -> void:
	_cell_size = cell_size if cell_size > 0.0 else 1.0


func clear() -> void:
	_bridge_decks.clear()


func erase(mesh_id: String) -> void:
	_bridge_decks.erase(mesh_id)


static func is_bridge(asset: String) -> bool:
	return asset in [ProceduralBridgeMeshScript.ASSET, ProceduralBridgeMeshScript.CATALOG_ASSET]


## DÃ©placement live d'une entrÃ©e de pont (les deux extrÃ©mitÃ©s suivent).
func move_entry(entry: Dictionary, gx: float, gy: float) -> void:
	ProceduralBridgeMeshScript.move_entry(entry, gx, gy)


func rebuild_bridge(visual: MeshInstance3D, entry: Dictionary) -> void:
	var deck := bridge_mesh_params(entry)
	visual.mesh = ProceduralBridgeMeshScript.build(deck)
	_bridge_decks[str(entry.get("id", ""))] = deck


func update_bridge(entry: Dictionary) -> void:
	var id := str(entry.get("id", ""))
	var root: Node3D = _host._nodes.get(id) as Node3D
	if root != null and is_bridge(str(entry.get("asset", ""))):
		var visual := root.get_meta("visual", null) as MeshInstance3D
		if visual != null:
			_host._mesh_entries[id] = entry.duplicate(true)
			rebuild_bridge(visual, entry)


func bridge_height_at(x: float, z: float) -> float:
	var height := -INF
	for deck in _bridge_decks.values():
		height = maxf(height, ProceduralBridgeMeshScript.deck_height_at(deck, Vector2(x, z)))
	return height


func bridge_endpoints(id: String) -> PackedVector3Array:
	if not _bridge_decks.has(id):
		return PackedVector3Array()
	var deck: Dictionary = _bridge_decks[id]
	return PackedVector3Array([deck["start"], deck["end"]])


func raycast_bridges(origin: Vector3, direction: Vector3) -> Vector3:
	var closest := Vector3.INF
	var best := INF
	for deck in _bridge_decks.values():
		var hit := ProceduralBridgeMeshScript.raycast_deck(deck, origin, direction)
		if hit != Vector3.INF:
			var distance := origin.distance_squared_to(hit)
			if distance < best:
				closest = hit
				best = distance
	return closest


## Les deux entrÃ©es (outil de construction et objet du catalogue) produisent
## le mÃªme tablier, que le moteur utilise aussi pour placer les figurines.
func bridge_mesh_params(mesh: Dictionary) -> Dictionary:
	var start: Dictionary = mesh.get("start", {}) if mesh.get("start") is Dictionary else {}
	var end: Dictionary = mesh.get("end", {}) if mesh.get("end") is Dictionary else {}
	var a := Vector2(float(start.get("x", 0.0)), float(start.get("y", 0.0)))
	var b := Vector2(float(end.get("x", 0.0)), float(end.get("y", 0.0)))
	var width := float(mesh.get("width", 1.6))
	var from_catalog := str(mesh.get("asset", "")) == ProceduralBridgeMeshScript.CATALOG_ASSET
	if from_catalog:
		var center := Vector2(float(mesh.get("x", 0.0)), float(mesh.get("y", 0.0)))
		var display: Dictionary = mesh.get("display", {}) if mesh.get("display") is Dictionary else {}
		var scale_factor := maxf(0.05, float(display.get("scale", 1.0)))
		var axis := Vector2.from_angle(deg_to_rad(float(display.get("rotation", 0.0))))
		var meta := MapAssetLibraryScript.get_object3d_meta(ProceduralBridgeMeshScript.CATALOG_ASSET)
		var natural: Array = meta.get("dimensions_cells", [2.56, 1.24, 0.84])
		var length := float(mesh.get("sizeX", 0.0))
		if length <= 0.0:
			length = float(natural[0]) * scale_factor
		a = center - axis * length * 0.5
		b = center + axis * length * 0.5
		width = float(mesh.get("sizeZ", 0.0))
		if width <= 0.0:
			width = float(natural[1]) * scale_factor
	var world_a := (a + Vector2(0.5, 0.5)) * _cell_size
	var world_b := (b + Vector2(0.5, 0.5)) * _cell_size
	var height_a := float(start.get("h", 0.0)) * _cell_size
	var height_b := float(end.get("h", 0.0)) * _cell_size
	if bool(mesh.get("followBanks", from_catalog and bool(mesh.get("followTerrain", true)))):
		height_a = _host._grounding.bridge_ground_height(world_a.x, world_a.y)
		height_b = _host._grounding.bridge_ground_height(world_b.x, world_b.y)
	var clearance := (0.045 + float(mesh.get("elevation", 0.0))) * _cell_size
	return {
		"start": Vector3(world_a.x, height_a + clearance, world_a.y),
		"end": Vector3(world_b.x, height_b + clearance, world_b.y),
		"width": maxf(0.4, width) * _cell_size,
		"seed": int(mesh.get("seed", 1)),
		"ground_height": _host._grounding.bridge_ground_height,
	}


## Plus le terrain est pentu/accidentÃ© sous le chemin, plus on subdivise.
func path_detail_for(mesh: Dictionary) -> int:
	if not _host._grounding.terrain_relief():
		return 1
	var points: Array = mesh.get("points", [])
	if points.size() < 2:
		return 1
	var center := Vector2(float(mesh.get("x", 0.0)), float(mesh.get("y", 0.0)))
	var width := maxf(0.3, float(mesh.get("width", 1.2)))
	var roughness := 0.0
	var prev_h := 0.0
	for i in range(points.size()):
		var p := mesh_point_to_vector(points[i]) + center + Vector2(0.5, 0.5)
		var h: float = _host._grounding.terrain_surface_height_at(p.x, p.y)
		if i > 0:
			roughness = maxf(roughness, absf(h - prev_h))
		prev_h = h
		var normal: Vector3 = _host._grounding.terrain_normal_at(p.x, p.y)
		roughness = maxf(roughness, (1.0 - normal.y) * width * 0.8)
	return clampi(1 + int(round(roughness * 9.0)), 1, 4)


func mesh_point_to_vector(value) -> Vector2:
	if value is Vector2:
		return value
	if value is Array and value.size() >= 2:
		return Vector2(float(value[0]), float(value[1]))
	return Vector2.ZERO


## Chemin texturÃ© : ruban cuit en coordonnÃ©es **monde**, UV.x le long du tracÃ©,
## UV.y en travers. SubdivisÃ© en largeur pour que le centre soit opaque et les
## bords semi-transparents (COLOR.a) estompÃ©s par le shader `path_ribbon`.
func build_textured_path_mesh(mesh: Dictionary) -> ArrayMesh:
	var raw_points: Array = mesh.get("points", [])
	if raw_points.size() < 2:
		return ArrayMesh.new()
	var width := maxf(0.3, float(mesh.get("width", 1.2)))
	var detail := clampi(path_detail_for(mesh), 1, 4)
	var seed := int(mesh.get("seed", 1))
	var tile_length := 2.0
	# Empilement vertical des chemins : les rubans coplanaires provoquent du
	# z-fighting (le chemin peint en dernier pouvait passer SOUS le premier).
	# Chaque chemin successif monte de 2 cm, imperceptible mais dÃ©cisif pour
	# le test de profondeur.
	var path_lift := 0.035 + float(int(mesh.get("pathStack", 0))) * 0.02

	var samples: Array[Vector2] = []
	for i in range(raw_points.size() - 1):
		var a := mesh_point_to_vector(raw_points[i])
		var b := mesh_point_to_vector(raw_points[i + 1])
		for k in range(detail):
			samples.append(a.lerp(b, float(k) / float(detail)))
	samples.append(mesh_point_to_vector(raw_points[raw_points.size() - 1]))
	if samples.size() < 2:
		return ArrayMesh.new()

	# Longueur du tracÃ© en cases, convertie en UV.x en unitÃ©s monde.
	var distances: Array[float] = []
	var total := 0.0
	for i in range(samples.size()):
		if i > 0:
			total += samples[i - 1].distance_to(samples[i])
		distances.append(total)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prev_cross: Array = []
	var prev_u := 0.0
	for i in range(samples.size()):
		var dir := _path_dir_at(samples, i)
		var nrm := Vector2(-dir.y, dir.x)
		var u := distances[i] / tile_length
		var wl := 1.0 + 0.12 * sin(u * 9.0 + float(seed) * 0.7)
		var wr := 1.0 + 0.12 * sin(u * 11.0 + 1.9 + float(seed) * 0.5)
		var lp := samples[i] + nrm * width * 0.5 * wl
		var rp := samples[i] - nrm * width * 0.5 * wr
		# Points rÃ©partis en travers du ruban : le centre (sâ‰ˆ0.5) est opaque,
		# les bords (s=0 / s=1) fondent dans le terrain.
		var cross: Array = []
		for a in range(PATH_ACROSS):
			var t := float(a) / float(PATH_ACROSS - 1)
			var p := lp.lerp(rp, t)
			var w := grid_point_to_world(p)
			# Le maillage rendu du terrain a ses sommets aux COINS des cases :
			# un point de grille `p` (centre de case) est donc au coin `p + 0.5`.
			var h: float = _host._grounding.terrain_surface_height_at(p.x + 0.5, p.y + 0.5) \
				* _cell_size + path_lift
			cross.append({"pos": Vector3(w.x, h, w.y), "s": t})
		if i > 0:
			for a in range(PATH_ACROSS - 1):
				_add_path_strip(st,
					prev_cross[a]["pos"], prev_cross[a + 1]["pos"],
					cross[a + 1]["pos"], cross[a]["pos"],
					prev_u, u, prev_cross[a]["s"], prev_cross[a + 1]["s"], seed)
		prev_cross = cross
		prev_u = u
	st.generate_normals()
	return st.commit()


## Grille (centre de case) â†’ coordonnÃ©es monde (le terrain est dessinÃ© en unitÃ©s
## monde, sommet de coin Ã  `i * cell`, centre de case Ã  `(i + 0.5) * cell`).
func grid_point_to_world(p: Vector2) -> Vector2:
	return Vector2((p.x + 0.5) * _cell_size, (p.y + 0.5) * _cell_size)


## Quad entre deux sections transversales : `pl`/`pr` = section prÃ©cÃ©dente
## (s0/s1), `r`/`l` = section courante (s1/s0).
func _add_path_strip(st: SurfaceTool, pl: Vector3, pr: Vector3, r: Vector3, l: Vector3,
		u0: float, u1: float, s0: float, s1: float, seed: int) -> void:
	_add_path_vertex(st, pl, Vector2(u0, s0), seed)
	_add_path_vertex(st, pr, Vector2(u0, s1), seed)
	_add_path_vertex(st, r, Vector2(u1, s1), seed)
	_add_path_vertex(st, pl, Vector2(u0, s0), seed)
	_add_path_vertex(st, r, Vector2(u1, s1), seed)
	_add_path_vertex(st, l, Vector2(u1, s0), seed)


func _add_path_vertex(st: SurfaceTool, pos: Vector3, uv: Vector2, seed: int) -> void:
	st.set_uv(uv)
	st.set_color(Color(1.0, 1.0, 1.0, _path_edge_alpha(uv.y, uv.x, seed)))
	st.add_vertex(pos)


## Alpha du bord : 1 au centre du ruban, 0 sur les bords, avec une frontiÃ¨re
## sinusoÃ¯dale qui ne suit pas une ligne droite le long du tracÃ©.
func _path_edge_alpha(s: float, u: float, seed: int) -> float:
	var d := absf(s - 0.5) * 2.0
	var edge := clampf(
		0.72 + 0.07 * sin(u * 19.0 + float(seed) * 0.7) + 0.04 * sin(u * 37.0 + float(seed) * 1.3),
		0.55, 0.92
	)
	return 1.0 - smoothstep(edge, 1.0, d)


## Texture de chemin selon la matiÃ¨re : 1 = terre, 2 = pierre, 4 = sable.
func path_material_texture(material_id: int) -> Texture2D:
	var path := "res://assets/terrain/dirt.png"
	match material_id:
		2:
			path = "res://assets/terrain/stone.png"
		4:
			path = "res://assets/terrain/sand.png"
	return load(path) as Texture2D


## Teinte de la matiÃ¨re de chemin (la texture de base reste reconnaissable).
func path_material_tint(material_id: int) -> Color:
	match material_id:
		2:
			return Color(0.93, 0.91, 0.87)
		4:
			return Color(1.0, 0.96, 0.82)
	return Color(1.0, 1.0, 1.0)


func _path_dir_at(points: Array, index: int) -> Vector2:
	var a: Vector2
	var b: Vector2
	if index <= 0:
		a = points[0]
		b = points[1]
	elif index >= points.size() - 1:
		a = points[points.size() - 2]
		b = points[points.size() - 1]
	else:
		a = points[index - 1]
		b = points[index + 1]
	var d := b - a
	return d.normalized() if d.length() > 0.001 else Vector2.RIGHT
