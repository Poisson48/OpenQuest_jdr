extends RefCounted

## Module extrait de `MapWater3D` : empreintes, textures de profondeur, échantillonnage du sol.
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


## Champ « terre/vide » (hauteurs + creusements), construit à la demande.
func _ensure_terrain_field() -> TerrainCarveField:
	if _w._terrain_field == null:
		_w._terrain_field = TerrainCarveField.new(
			_w._terrain_heights, _w._map_w, _w._map_h, _w._terrain_carves, _w._terrain_sculpt)
	return _w._terrain_field


## Sol visible (en cases) sous une position du tracé — la rivière le drape.
func _terrain_top_at(x: float, z: float) -> float:
	return _ensure_terrain_field().top_surface_at(x, z)


## Sol VISIBLE RENDU (en cases) sous (x, z) — référence des MASQUES d'eau.
##
## Sur une colonne intacte, `top_surface_at` renvoie la bilinéaire de pose
## historique, alors que le maillage de sol rendu est `height_at` (sommets
## moyennés) : sur un ressaut, le maillage monte d'une demi-case AU-DESSUS de
## la bilinéaire et découpe la nappe en un bord rectangulaire dur. Le masque de
## profondeur doit donc mesurer la profondeur face au VRAI sol visible — c'est
## le shader (fondue d'alpha + liseré de rive) qui dessine alors la ligne
## d'eau, au lieu du bord géométrique du maillage. Sur une colonne creusée ou
## sculptée, `top_surface_at` est déjà le sol visible (scan du champ) : on le
## garde tel quel, l'eau remplit toujours les creux.
func _visible_ground_at(x: float, z: float) -> float:
	var field = _ensure_terrain_field()
	var top = field.top_surface_at(x, z)
	if is_equal_approx(top, field.cell_bilinear(x, z)):
		return maxf(top, field.height_at(x, z))
	return top


func _lowest_point(pts: Array) -> float:
	var low = INF
	for p in pts:
		low = minf(low, (p as Vector3).y)
	return low if low < INF else 0.0


## Empreinte VISIBLE du maillage d'un lac (résolution carte) : 1 = la case est
## couverte par le plan polygonal du bassin ET son sol visible est sous le
## niveau (nappe réellement rendue). Sert à restreindre la carte d'eau aux
## cases recouvertes par la surface visible — une case dont le sol affleure ou
## dépasse la ligne de flottaison (fondus de nappe, ressauts) n'est pas « sous
## l'eau » à l'écran (règle d'or : pas d'effet hors de la nappe visible).
func _make_poly_footprint(poly: PackedVector2Array, level: float) -> Image:
	var img = Image.create(_w._map_w, _w._map_h, false, Image.FORMAT_RGBA8)
	var bbox = Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		bbox = bbox.expand(p)
	var x0 = maxi(0, int(floorf(bbox.position.x)))
	var x1 = mini(_w._map_w, int(ceili(bbox.end.x)))
	var y0 = maxi(0, int(floorf(bbox.position.y)))
	var y1 = mini(_w._map_h, int(ceili(bbox.end.y)))
	for cy in range(y0, y1):
		for cx in range(x0, x1):
			if not _w._point_in_poly(Vector2(float(cx), float(cy)), poly):
				continue
			if level - _visible_ground_at(float(cx), float(cy)) <= 0.05:
				continue
			img.set_pixel(cx, cy, Color(0.0, 1.0, 0.0, 1.0))
	return img


## Empreinte VISIBLE du ruban de rivière (4 texels/case, même résolution que
## `_make_river_depth`) : 1 = le texel du lit est couvert par le maillage de
## la nappe (demi-largeur locale `widths[i]/2` du ruban) ET son sol visible
## est sous le niveau local (les fondus de nappe effacent la surface au-delà).
## Au-delà de cette empreinte, la profondeur « théorique » du lissage peut
## dépasser le sol local sans qu'aucune eau ne soit visible : ces cases restent
## hors masque.
func _make_river_footprint(dense: Array, widths: PackedFloat32Array) -> Image:
	var res = 4
	var tw = _w._map_w * res
	var th = _w._map_h * res
	var img = Image.create(tw, th, false, Image.FORMAT_RGBA8)
	var inv_res = 1.0 / float(res)
	for i in range(dense.size() - 1):
		var a: Vector3 = dense[i]
		var b: Vector3 = dense[i + 1]
		var hw_a = widths[i] * 0.5
		var hw_b = widths[i + 1] * 0.5
		var half = maxf(hw_a, hw_b)
		var x0 = maxi(0, floori((minf(a.x, b.x) - half) * float(res)))
		var x1 = mini(tw - 1, ceili((maxf(a.x, b.x) + half) * float(res)))
		var z0 = maxi(0, floori((minf(a.z, b.z) - half) * float(res)))
		var z1 = mini(th - 1, ceili((maxf(a.z, b.z) + half) * float(res)))
		var ab = Vector2(b.x - a.x, b.z - a.z)
		var len2 = maxf(ab.length_squared(), 0.0001)
		for tz in range(z0, z1 + 1):
			for tx in range(x0, x1 + 1):
				var p = Vector2((float(tx) + 0.5) * inv_res,
					(float(tz) + 0.5) * inv_res)
				var t = clampf((p - Vector2(a.x, a.z)).dot(ab) / len2, 0.0, 1.0)
				var closest = Vector2(a.x, a.z) + ab * t
				if p.distance_to(closest) > lerpf(hw_a, hw_b, t):
					continue
				var level_y = lerpf(a.y, b.y, t)
				if level_y - _visible_ground_at(p.x, p.y) <= 0.05:
					continue
				img.set_pixel(tx, tz, Color(0.0, 1.0, 0.0, 1.0))
	return img


## Texture de profondeur **par bassin** (R = profondeur normalisée depuis le
## niveau du bassin, G = masque : 1 uniquement là où le sol visible est sous ce
## niveau — c'est ce qui fait « remplir les creux » et évite l'eau dans les
## grottes sèches). `poly` confine le bassin à son emprise : une cuvette
## étrangère au même niveau (autre mare, terrain creusé plus loin) reste à sec.
func _make_body_depth(level: float, max_depth: float,
		poly: PackedVector2Array = PackedVector2Array()) -> Dictionary:
	var img = Image.create(_w._map_w, _w._map_h, false, Image.FORMAT_RGBA8)
	var inv_depth = 1.0 / maxf(max_depth, WaterConfig.WATER_EPSILON)
	var confined = poly.size() >= 3
	for y in range(_w._map_h):
		for x in range(_w._map_w):
			if confined and not _w._point_in_poly(Vector2(float(x) + 0.5, float(y) + 0.5), poly):
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 1.0))
				continue
			var depth = level - _w.get_cell_top_surface(x, y)
			var value = 0.0
			var mask = 0.0
			if depth > WaterConfig.WATER_EPSILON:
				value = clampf(depth * inv_depth, 0.0, 1.0)
				mask = 1.0
			img.set_pixel(x, y, Color(value, mask, 0.0, 1.0))
	var tex = ImageTexture.create_from_image(img)
	return {"image": img, "texture": tex}


## Profondeur/masque d'une rivière à HAUTE RÉSOLUTION (4 texels par case) :
## chaque texel du lit reçoit le niveau d'eau local (interpolé le long du
## tracé), la profondeur = niveau − sol visible échantillonné en sub-cellule.
## Résultat : des rives NETTES (la texture 1 texel/case ba vait sur une case
## entière → bande floue) et un dégradé d'eau correct sur toute la descente.
func _make_river_depth(dense: Array, width: float) -> Dictionary:
	var res = 4
	var tw = _w._map_w * res
	var th = _w._map_h * res
	var img = Image.create(tw, th, false, Image.FORMAT_RGBA8)
	var levels = PackedFloat32Array()
	levels.resize(tw * th)
	levels.fill(-INF)
	var half = maxf(0.3, width * 0.5 + 0.1)
	var inv_res = 1.0 / float(res)
	var field = _ensure_terrain_field()
	# Rasterise le lit : les texels à moins de `half` du tracé prennent le
	# niveau interpolé du segment le plus proche.
	for i in range(dense.size() - 1):
		var a: Vector3 = dense[i]
		var b: Vector3 = dense[i + 1]
		var x0 = maxi(0, floori((minf(a.x, b.x) - half) * float(res)))
		var x1 = mini(tw - 1, ceili((maxf(a.x, b.x) + half) * float(res)))
		var z0 = maxi(0, floori((minf(a.z, b.z) - half) * float(res)))
		var z1 = mini(th - 1, ceili((maxf(a.z, b.z) + half) * float(res)))
		var ab = Vector2(b.x - a.x, b.z - a.z)
		var len2 = maxf(ab.length_squared(), 0.0001)
		for tz in range(z0, z1 + 1):
			for tx in range(x0, x1 + 1):
				var p = Vector2((float(tx) + 0.5) * inv_res,
					(float(tz) + 0.5) * inv_res)
				var t = clampf((p - Vector2(a.x, a.z)).dot(ab) / len2, 0.0, 1.0)
				var closest = Vector2(a.x, a.z) + ab * t
				if p.distance_to(closest) > half:
					continue
				var idx = tz * tw + tx
				levels[idx] = maxf(levels[idx], lerpf(a.y, b.y, t))
	var max_depth = WaterConfig.WATER_EPSILON
	for tz in range(th):
		for tx in range(tw):
			var idx = tz * tw + tx
			if levels[idx] == -INF:
				continue
			var wx = (float(tx) + 0.5) * inv_res
			var wz = (float(tz) + 0.5) * inv_res
			# Profondeur face au sol de pose (masque historique inchangé).
			max_depth = maxf(max_depth, levels[idx] - field.top_surface_at(wx, wz))
	var inv_depth = 1.0 / maxf(max_depth, 0.02)
	for tz in range(th):
		for tx in range(tw):
			var idx = tz * tw + tx
			var value = 0.0
			var mask = 0.0
			if levels[idx] != -INF:
				# Masque par PROFONDEUR : l'eau n'apparaît que là où le sol
				# est SOUS le niveau — c'est le terrain qui dessine les rives
				# (le maillage déborde, la nappe est découpée au bord). Le
				# masque garde la convention historique (`top_surface_at`) :
				# c'est le SHADER (opacité par sommet + fondus de bord) qui
				# adoucit la ligne d'eau, jamais le masque lui-même.
				var wx = (float(tx) + 0.5) * inv_res
				var wz = (float(tz) + 0.5) * inv_res
				var depth = levels[idx] - field.top_surface_at(wx, wz)
				if depth > 0.015:
					mask = 1.0
					value = clampf(depth * inv_depth, 0.0, 1.0)
			img.set_pixel(tx, tz, Color(value, mask, 0.0, 1.0))
	var tex = ImageTexture.create_from_image(img)
	return {"image": img, "texture": tex}
