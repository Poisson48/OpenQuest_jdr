extends RefCounted

## Module extrait de `MapWater3D` : profil du tracé (sous-division, bissectrices, fondus de visibilité).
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


## Sous-échantillonne le ruban aux FORTES COURBURES : chaque segment voisin
## d'un coude est découpé jusqu'à `CURVE_STEP_MIN` cases, `y` et largeurs
## interpolés linéairement entre les points existants. Le tracé lui-même ne
## bouge pas (les points ajoutés sont exactement sur les segments) : le masque
## de profondeur reste identique, seuls les sommets du MAILLAGE se densifient —
## condition pour que le lissage latéral dessine un arc régulier au coude.
func _subdivide_curvature(dense: Array, widths: PackedFloat32Array) -> Dictionary:
	if dense.size() < 2:
		return {"dense": dense, "widths": widths}
	# Angle de virage (radians, repère XZ) au voisinage de chaque point.
	var turns = PackedFloat32Array()
	turns.resize(dense.size())
	for i in range(dense.size()):
		var d0 = Vector2.ZERO
		var d1 = Vector2.ZERO
		if i > 0:
			var pa0: Vector3 = dense[i - 1]
			var pb0: Vector3 = dense[i]
			d0 = Vector2(pb0.x - pa0.x, pb0.z - pa0.z)
		if i < dense.size() - 1:
			var pb1: Vector3 = dense[i]
			var pc1: Vector3 = dense[i + 1]
			d1 = Vector2(pc1.x - pb1.x, pc1.z - pb1.z)
		if d0.length() > 0.001 and d1.length() > 0.001:
			turns[i] = acos(clampf(d0.normalized().dot(d1.normalized()), -1.0, 1.0))
	var out: Array = []
	var out_w = PackedFloat32Array()
	out.append(dense[0])
	out_w.append(widths[0])
	for i in range(dense.size() - 1):
		var a: Vector3 = dense[i]
		var b: Vector3 = dense[i + 1]
		var seg = Vector2(b.x - a.x, b.z - a.z).length()
		var theta = maxf(turns[i], turns[i + 1])
		var step = clampf(0.25 / (1.0 + 3.0 * theta), WaterConfig.CURVE_STEP_MIN, 0.25)
		var n = maxi(1, ceili(seg / step))
		for k in range(1, n):
			var t = float(k) / float(n)
			out.append(a.lerp(b, t))
			out_w.append(lerpf(widths[i], widths[i + 1], t))
		out.append(b)
		out_w.append(widths[i + 1])
	return {"dense": out, "widths": out_w}


## Demi-largeur latérale d'un ruban au point `i`.
##
## La direction latérale est perpendiculaire à la tangente LOCALE LISSÉE sur
## une fenêtre glissante (`SIDE_SMOOTH_RADIUS` cases dans chaque sens) : les
## quads voisins partagent exactement le même vecteur latéral (aucune déchirure
## aux joints) et la rotation d'un virage se répartit sur plusieurs sommets —
## la silhouette du coude décrit un ARC au lieu de deux bords rectilignes qui
## se coupent en un coin marqué. Le MITER est limité deux fois : `shrink`
## resserre le ruban selon l'angle du virage (mesuré sur la fenêtre), et le
## rayon de courbure borne la demi-largeur — le ruban ne se replie jamais sur
## lui-même dans un virage serré.
func _path_side(dense: Array, i: int, width: float) -> Vector2:
	var back = Vector2.ZERO
	var fwd = Vector2.ZERO
	var dist = 0.0
	var j = i
	while j > 0 and dist < WaterConfig.SIDE_SMOOTH_RADIUS:
		var pa: Vector3 = dense[j - 1]
		var pb: Vector3 = dense[j]
		var dv = Vector2(pb.x - pa.x, pb.z - pa.z)
		var seg = dv.length()
		if seg > 0.001:
			back += dv.normalized() * minf(seg, WaterConfig.SIDE_SMOOTH_RADIUS - dist)
			dist += seg
		j -= 1
	dist = 0.0
	j = i
	while j < dense.size() - 1 and dist < WaterConfig.SIDE_SMOOTH_RADIUS:
		var pa: Vector3 = dense[j]
		var pb: Vector3 = dense[j + 1]
		var dv = Vector2(pb.x - pa.x, pb.z - pa.z)
		var seg = dv.length()
		if seg > 0.001:
			fwd += dv.normalized() * minf(seg, WaterConfig.SIDE_SMOOTH_RADIUS - dist)
			dist += seg
		j += 1
	var d = back + fwd
	# Virage en épingle : les deux sens s'annulent → prendre la direction
	# entrante (sinon le ruban se replie).
	if d.length() <= 0.001:
		if back.length() > 0.001:
			d = back
		elif fwd.length() > 0.001:
			d = fwd
		else:
			d = Vector2.RIGHT
	# Angle du virage sur la fenêtre (radians) : base du miter limit.
	var turn = 0.0
	if back.length() > 0.001 and fwd.length() > 0.001:
		turn = acos(clampf(back.normalized().dot(fwd.normalized()), -1.0, 1.0))
	var shrink = 1.0
	if turn > 0.0:
		shrink = 0.45 + 0.55 * clampf((cos(turn) + 1.0) * 0.5, 0.0, 1.0)
	var half = width * 0.5 * shrink
	# Miter limit : la demi-largeur ne dépasse jamais le rayon de courbure du
	# virage (fenêtre / angle) — jamais de repli ni de pointe au coude.
	if turn > 0.001:
		half = minf(half, (2.0 * WaterConfig.SIDE_SMOOTH_RADIUS) / turn * 0.85)
	return Vector2(-d.y, d.x).normalized() * half


## Opacité par sommet d'un quad de ruban : la nappe s'amenuise là où elle
## affleure le sol visible rendu, et disparaît juste avant que le maillage de
## terrain ne la recouvre (talus, ressauts — la nappe de pose y plonge sous le
## sol rendu). La ligne d'eau devient un DÉGRADÉ d'alpha, jamais le bord
## rectangulaire du maillage de terrain.
func _visibility_fades(centers: Array, sides: Array) -> Array:
	var fades: Array = []
	for k in range(4):
		var c: Vector3 = centers[k]
		var sd: Vector2 = sides[k]
		var depth = c.y - _w._visible_ground_at(c.x + sd.x, c.z + sd.y)
		fades.append(smoothstep(-0.03, 0.18, depth))
	return fades

## Mousse de RIVE par sommet (canal VERT lu par le shader d'eau) : 1.0 là où le
## terrain referme la nappe au-delà du bord du maillage (tranchée, berge qui
## masque la coupe du masque) ; atténué fortement sur un bord LIBRE (maillage
## posé à nu : biefs sans tranchée, abords de chute, bourrelet de pied). Sans
## cette distinction, la mousse de rive suivait la coupe échelonnée du masque
## sur le maillage libre : bandes pâles en échelles le long des bords latéraux
## du ruban. Extrait de `water_river_body.gd` sans reformulation.
func shore_gate(centers: Array, sides: Array) -> Array:
	# --- Mousse de RIVE par sommet (canal VERT lu par le shader d'eau) ------
	# 1.0 là où le terrain referme la nappe au-delà du bord du maillage
	# (tranchée, berge qui masque la coupe du masque) ; atténué fortement sur
	# un bord LIBRE (maillage posé à nu : biefs sans tranchée, abords de
	# chute, bourrelet de pied). Sans cette distinction, la mousse de rive
	# suivait la coupe échelonnée du masque sur le maillage libre : bandes
	# pâles en échelles le long des bords latéraux du ruban.
	var gates: Array = []
	for k in range(4):
		var c: Vector3 = centers[k]
		var sd: Vector2 = sides[k]
		var closes = -1000.0
		for probe in [1.3, 1.7, 2.2]:
			closes = maxf(closes,
				_w._visible_ground_at(c.x + sd.x * probe, c.z + sd.y * probe) - c.y)
		gates.append(0.15 + 0.85 * smoothstep(-0.02, 0.12, closes))
	return gates
