extends RefCounted

## Construction du maillage du sol — extrait de `map_ground_3d.gd` (V2, round 8).
##
## Responsabilites : quad illustre, heightfield terrain3d (sommets, normales,
## couleurs de palette, AO de cavite cuite), variation de couleur, bornes de
## hauteurs et masque de lumiere de la nuit (mode illustre). Geometrie IDENTIQUE
## a l'ancienne implementation : corps deplace tel quel, echantillonnage via
## TerrainSampler uniquement (aucune formule locale). Le controleur
## (`MapGround3D`) reste proprietaire de l'etat et expose des wrappers.

const GroundConstants := preload("res://scripts/maps/map_layers/ground/ground_constants.gd")
const CAVITY_DARKEN := GroundConstants.CAVITY_DARKEN
const CAVITY_LIGHTEN := GroundConstants.CAVITY_LIGHTEN
const CAVITY_RING_RADII := GroundConstants.CAVITY_RING_RADII
const CAVITY_SCALE_CELLS := GroundConstants.CAVITY_SCALE_CELLS
const MASK_PX_PER_CELL := GroundConstants.MASK_PX_PER_CELL
const MAX_MASK_SIDE := GroundConstants.MAX_MASK_SIDE
const TERRAIN_EARTH := GroundConstants.TERRAIN_EARTH
const TERRAIN_GRASS := GroundConstants.TERRAIN_GRASS
const TERRAIN_RELIEF_EPSILON := GroundConstants.TERRAIN_RELIEF_EPSILON
const TERRAIN_ROCK := GroundConstants.TERRAIN_ROCK
const TERRAIN_TILE_CELLS := GroundConstants.TERRAIN_TILE_CELLS
const TERRAIN_VARIATION := GroundConstants.TERRAIN_VARIATION
const TerrainSampler := GroundConstants.TerrainSampler

## Sol proprietaire (MapGround3D) — non type pour eviter le cycle de preload.
var _g

func setup(ground) -> void:
	_g = ground

func update_light_mask(
	map_width: int,
	map_height: int,
	light_sources: Array,
	light_revealed: Array,
	night_ambient: float = -1.0
) -> void:
	if not _g._night_active or _g._mesh_instance == null:
		return
	var mat = _g._mesh_instance.material_override
	if not (mat is ShaderMaterial):
		return
	var mask = _g._build_light_mask(map_width, map_height, light_sources, light_revealed)
	(mat as ShaderMaterial).set_shader_parameter("light_mask", mask)
	if night_ambient >= 0.0:
		(mat as ShaderMaterial).set_shader_parameter("night_ambient", clampf(night_ambient, 0.05, 1.0))

func _build_light_mask(
	map_width: int,
	map_height: int,
	light_sources: Array,
	light_revealed: Array
) -> ImageTexture:
	var mw = maxi(1, map_width)
	var mh = maxi(1, map_height)
	var scale = MASK_PX_PER_CELL
	var tw = mini(MAX_MASK_SIDE, mw * scale)
	var th = mini(MAX_MASK_SIDE, mh * scale)
	# Recalcule scale si clamp
	var sx = float(tw) / float(mw)
	var sy = float(th) / float(mh)
	var img = Image.create(tw, th, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 1))

	# Cases explorées persistantes (soft blob ~0.65 case).
	for key_variant in light_revealed:
		var key = str(key_variant)
		var parts = key.split(",")
		if parts.size() != 2:
			continue
		var cx = float(parts[0].to_int()) + 0.5
		var cy = float(parts[1].to_int()) + 0.5
		_stamp_soft_circle(img, cx * sx, cy * sy, maxf(sx, sy) * 0.75, 0.85)

	# Lumières live (rayon en cases, falloff smoothstep).
	for src_variant in light_sources:
		if not src_variant is Dictionary:
			continue
		var src: Dictionary = src_variant
		if bool(src.get("hidden", false)):
			continue
		var lx = float(src.get("x", 0.0)) + 0.5
		var ly = float(src.get("y", 0.0)) + 0.5
		var radius = maxf(0.35, float(src.get("radius", 3.0)))
		var energy = clampf(float(src.get("energy", 1.6)) / 1.6, 0.35, 1.35)
		_stamp_soft_circle(img, lx * sx, ly * sy, radius * maxf(sx, sy), energy)

	if _g._light_mask_tex == null:
		_g._light_mask_tex = ImageTexture.create_from_image(img)
	else:
		_g._light_mask_tex.update(img)
	return _g._light_mask_tex

func _stamp_soft_circle(img: Image, cx: float, cy: float, radius_px: float, strength: float) -> void:
	var r = maxf(1.0, radius_px)
	var r2 = r * r
	var x0 = maxi(0, int(floor(cx - r - 1.0)))
	var y0 = maxi(0, int(floor(cy - r - 1.0)))
	var x1 = mini(img.get_width() - 1, int(ceil(cx + r + 1.0)))
	var y1 = mini(img.get_height() - 1, int(ceil(cy + r + 1.0)))
	var s = clampf(strength, 0.0, 1.5)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var dx = float(x) + 0.5 - cx
			var dy = float(y) + 0.5 - cy
			var d2 = dx * dx + dy * dy
			if d2 > r2:
				continue
			var t = sqrt(d2) / r
			# smoothstep inverse : centre 1 → bord 0
			var fall = 1.0 - t
			fall = fall * fall * (3.0 - 2.0 * fall)
			var v = clampf(fall * s, 0.0, 1.0)
			var cur = img.get_pixel(x, y).r
			if v > cur:
				img.set_pixel(x, y, Color(v, 0, 0, 1))

func _make_ground_quad(w: float, h: float) -> ArrayMesh:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 0---1
	# | / |
	# 2---3   (vue depuis +Y ; 0 = (0,0,0), 3 = (w,0,h))
	var verts = [
		Vector3(0, 0, 0), Vector3(w, 0, 0),
		Vector3(0, 0, h), Vector3(w, 0, h),
	]
	# Image : U→droite, V→bas. Monde : +X→droite écran, +Z→bas écran.
	var uvs = [
		Vector2(0, 0), Vector2(1, 0),
		Vector2(0, 1), Vector2(1, 1),
	]
	var indices = [0, 1, 2, 1, 3, 2]
	for i in indices:
		st.set_normal(Vector3.UP)
		st.set_uv(uvs[i])
		st.add_vertex(verts[i])
	# Dos (normale -Y) pour CULL_DISABLED / éclairage inverse.
	var back = [0, 2, 1, 1, 2, 3]
	for i in back:
		st.set_normal(Vector3.DOWN)
		st.set_uv(uvs[i])
		st.add_vertex(verts[i])
	return st.commit()

func _make_terrain_mesh(cell_size: float) -> ArrayMesh:
	var w = _g._terrain_w
	var h = _g._terrain_h
	var detail = clampi(_g._terrain_detail, 1, 4)
	var cols = w * detail + 1
	var rows = h * detail + 1
	var count = cols * rows
	var verts = PackedVector3Array()
	var normals = PackedVector3Array()
	var uvs = PackedVector2Array()
	## UV2 : 0..1 sur toute la carte, pour la texture de splat des matières.
	var uv2s = PackedVector2Array()
	var colors = PackedColorArray()
	verts.resize(count)
	normals.resize(count)
	uvs.resize(count)
	uv2s.resize(count)
	colors.resize(count)

	# Hauteurs échantillonnées à la résolution de détail (bilinéaire).
	var heights = PackedFloat32Array()
	heights.resize(count)
	for j in range(rows):
		for i in range(cols):
			heights[j * cols + i] = _vertex_height_at(float(i) / float(detail), float(j) / float(detail))

	# AO DE CUVETTES Cuite (méthode CS2) : une valeur par case, calculée
	# depuis le heightfield (rayon 1-2 cases), lissée, puis lue par sommet
	# dans le CANAL ALPHA des vertex colors — chemin splat seul. Le RGB reste
	# strictement l'ombrage historique (A/B `cavity_bake` réversible).
	var cavity = _compute_cavity_ao() if _g._splat_active else PackedFloat32Array()

	for j in range(rows):
		for i in range(cols):
			var idx = j * cols + i
			var hv = heights[idx]
			var gx = float(i) / float(detail)
			var gy = float(j) / float(detail)
			verts[idx] = Vector3(gx * cell_size, hv * cell_size, gy * cell_size)
			uvs[idx] = Vector2(gx / TERRAIN_TILE_CELLS, gy / TERRAIN_TILE_CELLS)
			uv2s[idx] = Vector2(
				gx / float(maxi(1, w)),
				gy / float(maxi(1, h))
			)
			var x0 = maxi(i - 1, 0)
			var x1 = mini(i + 1, cols - 1)
			var z0 = maxi(j - 1, 0)
			var z1 = mini(j + 1, rows - 1)
			var dhdx = (heights[j * cols + x1] - heights[j * cols + x0]) / maxf(0.001, float(x1 - x0) / float(detail))
			var dhdz = (heights[z1 * cols + i] - heights[z0 * cols + i]) / maxf(0.001, float(z1 - z0) / float(detail))
			var normal = Vector3(-dhdx, 1.0, -dhdz).normalized()
			normals[idx] = normal
			if _g._splat_active:
				colors[idx] = _terrain_vertex_shade(
					normal, int(floor(gx)), int(floor(gy)),
					_vertex_cavity_ao(cavity, int(floor(gx)), int(floor(gy))))
			else:
				colors[idx] = _terrain_vertex_color(hv, normal, int(floor(gx)), int(floor(gy)))

	var cell_cols = cols - 1
	var cell_rows = rows - 1
	var indices = PackedInt32Array()
	indices.resize(cell_cols * cell_rows * 6)
	var n = 0
	# Découpe : les quads des cellules creusées sont rendus par le maillage
	# Marching Cubes du cluster (même surface, raccord au bord de cellule).
	var cut = _g._carve_cut_mask()
	for j in range(cell_rows):
		for i in range(cell_cols):
			if not cut.is_empty():
				var cell_idx = (j / detail) * _g._terrain_w + (i / detail)
				if cell_idx >= 0 and cell_idx < cut.size() and cut[cell_idx] != 0:
					continue
			var a = j * cols + i
			var b = a + 1
			var c = (j + 1) * cols + i
			var d = c + 1
			indices[n] = a
			indices[n + 1] = b
			indices[n + 2] = c
			indices[n + 3] = b
			indices[n + 4] = d
			indices[n + 5] = c
			n += 6
	# Quads découpés (creusements) : tronquer à la taille réelle.
	indices.resize(n)

	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _vertex_height_at(gx: float, gy: float) -> float:
	return TerrainSampler.vertex_bilinear(_g._terrain_heights, _g._terrain_w, _g._terrain_h, gx, gy)

func _terrain_vertex_color(hv: float, normal: Vector3, i: int, j: int) -> Color:
	var slope_deg = rad_to_deg(acos(clampf(normal.y, -1.0, 1.0)))
	var span = _g._terrain_max - _g._terrain_min
	var height01 = 0.0
	if span > TERRAIN_RELIEF_EPSILON:
		height01 = clampf((hv - _g._terrain_min) / span, 0.0, 1.0)
	# Roche : pentes fortes, sommets hauts. Terre : pentes douces + bas-fonds.
	var rock = smoothstep(20.0, 38.0, slope_deg)
	rock = maxf(rock, smoothstep(0.72, 1.0, height01) * 0.85)
	var earth = (1.0 - rock) * smoothstep(5.0, 18.0, slope_deg)
	earth = maxf(earth, (1.0 - rock) * (1.0 - smoothstep(0.0, 0.20, height01)) * 0.45)
	var col = TERRAIN_GRASS.lerp(TERRAIN_EARTH, earth).lerp(TERRAIN_ROCK, rock)
	var variation = _terrain_variation(i, j) * TERRAIN_VARIATION
	if variation > 0.0:
		col = col.lightened(variation)
	else:
		col = col.darkened(-variation)
	col.a = 1.0
	return col

func _terrain_vertex_shade(normal: Vector3, i: int, j: int, ao: float = 1.0) -> Color:
	var slope_deg = rad_to_deg(acos(clampf(normal.y, -1.0, 1.0)))
	var darken = smoothstep(8.0, 36.0, slope_deg) * 0.22
	var variation = _terrain_variation(i, j) * TERRAIN_VARIATION
	var shade = clampf(1.0 - darken + variation, 0.6, 1.0)
	return Color(shade, shade, shade, clampf(ao, 0.0, 1.0 + CAVITY_LIGHTEN))

func _compute_cavity_ao() -> PackedFloat32Array:
	var ao = PackedFloat32Array()
	if _g._terrain_w <= 0 or _g._terrain_h <= 0:
		return ao
	if _g._terrain_heights.size() != _g._terrain_w * _g._terrain_h:
		return ao
	ao.resize(_g._terrain_w * _g._terrain_h)
	for cy in range(_g._terrain_h):
		for cx in range(_g._terrain_w):
			var idx = cy * _g._terrain_w + cx
			var h = float(_g._terrain_heights[idx])
			var total = 0.0
			var samples = 0
			for ring in CAVITY_RING_RADII:
				for dy in range(-ring, ring + 1):
					for dx in range(-ring, ring + 1):
						if maxi(absi(dx), absi(dy)) != ring:
							continue
						# Hors carte : le bord est prolongé (pas de faux creux
						# ni de fausse crête le long de la limite).
						var sx = clampi(cx + dx, 0, _g._terrain_w - 1)
						var sy = clampi(cy + dy, 0, _g._terrain_h - 1)
						total += float(_g._terrain_heights[sy * _g._terrain_w + sx])
						samples += 1
			var cavity = total / float(maxi(1, samples)) - h
			cavity *= 1.0 + _terrain_variation(cx, cy) * 0.35
			var t = clampf(cavity / CAVITY_SCALE_CELLS, -1.0, 1.0)
			ao[idx] = clampf(
				1.0 - CAVITY_DARKEN * maxf(t, 0.0) + CAVITY_LIGHTEN * maxf(-t, 0.0),
				0.55, 1.0 + CAVITY_LIGHTEN)
	# Flou 3×3 : les marches entre cases disparaissent, la cuisson reste
	# douce (rayon d'effet ~1-2 cases).
	var blurred = PackedFloat32Array()
	blurred.resize(ao.size())
	for cy in range(_g._terrain_h):
		for cx in range(_g._terrain_w):
			var total = 0.0
			for oy in range(-1, 2):
				for ox in range(-1, 2):
					var sx = clampi(cx + ox, 0, _g._terrain_w - 1)
					var sy = clampi(cy + oy, 0, _g._terrain_h - 1)
					total += ao[sy * _g._terrain_w + sx]
			blurred[cy * _g._terrain_w + cx] = total / 9.0
	return blurred

func _vertex_cavity_ao(ao: PackedFloat32Array, i: int, j: int) -> float:
	if ao.size() != _g._terrain_w * _g._terrain_h:
		return 1.0
	var total = 0.0
	var samples = 0
	for oy in range(-1, 1):
		var cy = j + oy
		if cy < 0 or cy >= _g._terrain_h:
			continue
		for ox in range(-1, 1):
			var cx = i + ox
			if cx < 0 or cx >= _g._terrain_w:
				continue
			total += ao[cy * _g._terrain_w + cx]
			samples += 1
	if samples == 0:
		return 1.0
	return total / float(samples)

func _terrain_variation(i: int, j: int) -> float:
	var v = sin(float(i) * 12.9898 + float(j) * 78.233) * 43758.5453
	return (v - floorf(v)) * 2.0 - 1.0

func _compute_terrain_bounds() -> void:
	_g._terrain_min = 0.0
	_g._terrain_max = 0.0
	if _g._terrain_w <= 0 or _g._terrain_h <= 0:
		return
	if _g._terrain_heights.size() != _g._terrain_w * _g._terrain_h:
		return
	if _g._terrain_heights.is_empty():
		return
	var first = true
	for value in _g._terrain_heights:
		var v = float(value)
		if first:
			_g._terrain_min = v
			_g._terrain_max = v
			first = false
			continue
		_g._terrain_min = minf(_g._terrain_min, v)
		_g._terrain_max = maxf(_g._terrain_max, v)
