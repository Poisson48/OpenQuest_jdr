extends RefCounted

## Module extrait de `MapWater3D` : corps de rivière (ruban d'eau courante, cascades, mousse de rive).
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


## Construit un bassin **rivière** : ruban le long du tracé (points
## [x, niveau, z] en cases). Les segments qui chutent de plus de
## `FALL_MIN_DROP` deviennent des cascades (plans verticaux, surface dédiée du
## maillage avec le shader de chute qui s'écoule vers le bas). Le shader de
## surface dérive le long du tracé (`flow_dir = (0, 1)`, UV.v = l'aval).
func _build_river_body(body: Dictionary) -> Dictionary:
	var path_raw = (body as Dictionary).get("path", [])
	if not (path_raw is Array):
		return {}
	var pts: Array = []
	for p in (path_raw as Array):
		if p is Array and (p as Array).size() >= 3:
			pts.append(Vector3(float((p as Array)[0]), float((p as Array)[1]),
				float((p as Array)[2])))
	if pts.size() < 2:
		return {}
	var width = maxf(0.25, float((body as Dictionary).get("width", 1.2)))
	# Profondeur d'eau du lit : la nappe se cale au-dessus du FOND du lit
	# creusé (et non au ras de la surface) — elle remplit donc le creux.
	var water_depth = maxf(0.04, float((body as Dictionary).get("depth", 0.25)))
	# Largeur du MAILLAGE un peu plus grande que le lit : la nappe déborde sur
	# les berges, le terrain la découpe → rives naturelles (pas de bande collée).
	# Pas trop large : dans les virages serrés le ruban se replierait sur
	# lui-même (triangles parasites).
	var geo_width = width + 0.6
	var cell = _w._cell_size
	# 1) Lisse le TRACÉ : les points de contrôle sont anguleux — une rivière
	#    fait des méandres ronds, pas des segments cassés.
	if pts.size() >= 3:
		var sm: Array = pts.duplicate()
		for _pass in range(5):
			var out: Array = [pts[0]]
			for i in range(1, sm.size() - 1):
				var a: Vector3 = sm[i - 1]
				var b: Vector3 = sm[i]
				var c: Vector3 = sm[i + 1]
				out.append(Vector3((a.x + 2.0 * b.x + c.x) * 0.25, b.y,
					(a.z + 2.0 * b.z + c.z) * 0.25))
			out.append(pts[pts.size() - 1])
			sm = out
		pts = sm
	# 1bis) Coudes en ÉPINGLE : un tracé qui revient sur lui-même replie le
	#        ruban sur lui-même (z-fighting sombre au coude). On retire les
	#        pointes de demi-tour, puis on relisse.
	for _pass in range(2):
		if pts.size() < 4:
			break
		var kept: Array = [pts[0]]
		for i in range(1, pts.size() - 1):
			var a: Vector3 = pts[i - 1]
			var b: Vector3 = pts[i]
			var c: Vector3 = pts[i + 1]
			var d0 = Vector2(b.x - a.x, b.z - a.z)
			var d1 = Vector2(c.x - b.x, c.z - b.z)
			if d0.length() > 0.001 and d1.length() > 0.001 \
					and d0.normalized().dot(d1.normalized()) < -0.3:
				continue
			kept.append(b)
		kept.append(pts[pts.size() - 1])
		pts = kept
		var sm2: Array = pts.duplicate()
		for _p2 in range(3):
			var out2: Array = [pts[0]]
			for i in range(1, sm2.size() - 1):
				var a2: Vector3 = sm2[i - 1]
				var b2: Vector3 = sm2[i]
				var c2: Vector3 = sm2[i + 1]
				out2.append(Vector3((a2.x + 2.0 * b2.x + c2.x) * 0.25, b2.y,
					(a2.z + 2.0 * b2.z + c2.z) * 0.25))
			out2.append(pts[pts.size() - 1])
			sm2 = out2
		pts = sm2
	# 2) Ré-échantillonnage dense : niveau d'eau = sol réel sous le lit
	#    (creusements/sculpture compris) + profondeur d'eau.
	var dense: Array = []
	for i in range(pts.size() - 1):
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var flat_ab = Vector2(b.x - a.x, b.z - a.z)
		var steps = maxi(1, ceili(flat_ab.length() / 0.25))
		for s in range(steps):
			var t = float(s) / float(steps)
			var p = a.lerp(b, t)
			p.y = _w._terrain_top_at(p.x, p.z) + water_depth
			dense.append(p)
	var tail: Vector3 = pts[pts.size() - 1]
	tail.y = _w._terrain_top_at(tail.x, tail.z) + water_depth
	dense.append(tail)
	# 3) Surface LISSE (fenêtre large) : une rivière a une pente continue,
	#    elle n'épouse pas les ondulations du fond.
	var win = 4
	for _pass in range(2):
		var ys2 = PackedFloat32Array()
		ys2.resize(dense.size())
		for i in range(dense.size()):
			var acc = 0.0
			var cnt = 0
			for k in range(-win, win + 1):
				var j = clampi(i + k, 0, dense.size() - 1)
				acc += (dense[j] as Vector3).y
				cnt += 1
			ys2[i] = acc / float(cnt)
		for i in range(dense.size()):
			var p: Vector3 = dense[i]
			p.y = ys2[i]
			dense[i] = p
	# 4) Plancher minimal : la nappe ne passe pas SOUS le sol de son axe —
	#    mais elle reste encaissée (pas de bande posée sur l'herbe).
	for i in range(dense.size()):
		var p: Vector3 = dense[i]
		p.y = maxf(p.y, _w._terrain_top_at(p.x, p.z) + 0.04)
		dense[i] = p
	# 5) Coupe les points hors carte (le tracé peut déborder du plateau) : sans
	# ça la nappe file en longue bande plate au-delà de la carte.
	var clipped: Array = []
	for p in dense:
		if p.x < 0.05 or p.x > float(_w._map_w) - 0.05 \
				or p.z < 0.05 or p.z > float(_w._map_h) - 0.05:
			continue
		clipped.append(p)
	if clipped.size() >= 2:
		dense = clipped
	if dense.size() < 2:
		return {}
	# Extrémités EFFILÉES : la rivière s'affine en pointe au lieu d'être
	# coupée au carré. Largeur du maillage par point.
	var widths = PackedFloat32Array()
	widths.resize(dense.size())
	var total_len = 0.0
	var runs = PackedFloat32Array()
	runs.resize(dense.size())
	for i in range(1, dense.size()):
		var pa: Vector3 = dense[i - 1]
		var pb: Vector3 = dense[i]
		total_len += Vector2(pb.x - pa.x, pb.z - pa.z).length()
		runs[i] = total_len
	for i in range(dense.size()):
		var from_start: float = runs[i]
		var from_end: float = total_len - runs[i]
		var taper = clampf(minf(from_start, from_end) / 1.2, 0.0, 1.0)
		widths[i] = maxf(0.10, geo_width * (0.20 + 0.80 * taper))
	# 5bis) Sous-échantillonnage aux FORTES COURBURES : les segments voisins
	#       d'un coude sont découpés plus fin (`CURVE_STEP_MIN` au plus serré),
	#       `y` et largeurs interpolés linéairement. Le tracé lui-même ne bouge
	#       pas : le masque de profondeur (rastérisé sur le même tracé) reste
	#       strictement identique, et la densité de sommets obtenue permet au
	#       lissage latéral (`_path_side`) de dessiner un vrai arc au coude.
	var refined = _w._subdivide_curvature(dense, widths)
	dense = refined["dense"]
	widths = refined["widths"]
	# Surface 0 = eau courante (ruban + bourrelets), surface 1 = cascades.
	var s0 = _w._empty_surface_arrays()
	var s1 = _w._empty_surface_arrays()
	# --- Chutes : repérage sur le SOL VISIBLE (heightfield du terrain) -------
	# Détection extraite dans `water_river_falls.gd` (mêmes seuils, même ordre).
	var falls_data = _w._detect_river_falls(dense, water_depth)
	var ground_y: PackedFloat32Array = falls_data["ground_y"]
	var falls: Array = falls_data["falls"]
	var inv_w = 1.0 / maxf(float(_w._map_w) * cell, 0.0001)
	var inv_h = 1.0 / maxf(float(_w._map_h) * cell, 0.0001)
	var v_run = 0.0
	var fall_faces = 0
	var level_sum = 0.0
	var in_fall = false
	# Mousse de RIVE par sommet (voir `_shore_gate` du module profile).
	# Distance de chaque point du tracé à l'extrémité la plus proche (cases) :
	# base du fondu d'alpha en bout de ruban — extraite dans
	# `water_river_falls.gd` avec le masque de pointe (mêmes valeurs).
	var tips = _w._river_tip_masks(dense)
	var tip_dist: PackedFloat32Array = tips["tip_dist"]
	var tip_mask: PackedFloat32Array = tips["tip_mask"]
	for i in range(dense.size() - 1):
		var a: Vector3 = dense[i]
		var b: Vector3 = dense[i + 1]
		var delta = b - a
		var flat = Vector2(delta.x, delta.z)
		if flat.length() < 0.001 and absf(delta.y) < 0.001:
			continue
		# Largeurs par bissectrice : les quads se rejoignent exactement dans
		# les virages (plus de déchirures aux coudes).
		var side_a = _w._path_side(dense, i, widths[i])
		var side_b = _w._path_side(dense, i + 1, widths[i + 1])
		var seg_len = maxf(flat.length(), 0.001) * cell
		level_sum += (a.y + b.y) * 0.5
		if absf(delta.y) < WaterConfig.FALL_MIN_DROP:
			in_fall = false
			# Segment d'eau courante (éventuellement en pente douce).
			var quad_centers = [a, a, b, b]
			var quad_sides = [-side_a, side_a, -side_b, side_b]
			var fades = _w._visibility_fades(quad_centers, quad_sides)
			# Bout de ruban : l'alpha s'amenuise sur le dernier mètre de chaque
			# extrémité (le nez effilé, trop franc vu de dessus) ; le milieu du
			# chenal n'est pas touché — continuité de la rivière intacte.
			var tip_a = smoothstep(0.0, 1.2, tip_dist[i])
			var tip_b = smoothstep(0.0, 1.2, tip_dist[i + 1])
			fades[0] = float(fades[0]) * tip_a
			fades[1] = float(fades[1]) * tip_a
			fades[2] = float(fades[2]) * tip_b
			fades[3] = float(fades[3]) * tip_b
			_w._append_quad(s0, quad_centers, quad_sides,
				[Vector2(0.0, v_run), Vector2(1.0, v_run),
					Vector2(0.0, v_run + seg_len), Vector2(1.0, v_run + seg_len)],
				Vector3.UP, cell, inv_w, inv_h, fades,
				_w._shore_gate(quad_centers, quad_sides),
				[tip_mask[i], tip_mask[i], tip_mask[i + 1], tip_mask[i + 1]])
			v_run += seg_len
		else:
			if in_fall:
				# Au milieu d'une chute déjà couverte par son rideau.
				v_run += seg_len
				continue
			# DÉBUT d'une chute : le ruban d'eau courante s'interrompt ; le
			# rideau et son bourrelet sont posés plus bas, sur le maillage.
			v_run += seg_len
			in_fall = true
	# --- BRUME DE PIED DE CASCADE (finition CS2) ---------------------------
	# Deux quads par chute, accumulés dans UNE surface (un seul draw call) :
	#   • un voile VERTICAL du pied vers le haut, qui se dissipe avec la
	#     hauteur (`UV.y`) — la colonne d'éclaboussure ;
	#   • une nappe HORIZONTALE basse qui déborde vers l'aval — la brume
	#     plaquée au sol, lisible même avec la caméra zénithale de la carte.
	# Budget borné par `MIST_MAX_QUADS` ; `set_mist_enabled(false)` éteint
	# l'uniform (discard) et masque le nœud → rendu précédent exact (A/B).
	var mist = _w._empty_mist_surface()
	var mist_quads = 0
	# --- Rideaux de chute : UNE seule nappe par ressaut, accrochée à la paroi
	# visible, du bord du plateau jusqu'au pied. Le pied s'écarte légèrement
	# vers l'aval (la lame d'eau ressort) et s'évase : la silhouette n'est pas
	# un panneau rectangle, et les bords se fondent dans l'écume.
	for fall in falls:
		var i0 = int(fall[0])
		var i1 = int(fall[1])
		if i1 <= i0:
			continue
		var top: Vector3 = dense[i0]
		var bot: Vector3 = dense[i1]
		var flat_vec = Vector2(bot.x - top.x, bot.z - top.z)
		if flat_vec.length() <= 0.001:
			continue
		var fall_dir = flat_vec.normalized()
		# Rideau TRAPÉZOÏDAL : un peu plus étroit à la crête (le seuil borde le
		# chenal), il s'évase légèrement vers le pied — la silhouette n'est plus
		# un panneau rectangulaire à coins vifs.
		var top_side = _w._path_side(dense, i0, widths[i0] * 0.96)
		var bot_side = _w._path_side(dense, i1, widths[i1] * 1.05)
		# Le pied se décolle un peu de la paroi (aval) : la lame tombe au lieu
		# d'être plaquée comme une peinture.
		var lean = minf(flat_vec.length() * 0.22, 0.55)
		# CRÊTE : on se cale sur le niveau de la rivière amont (surface lissée)
		# pour un raccord sans marche ; PIED : sur le niveau de la plaine aval.
		# Le rideau baigne ainsi dans les deux nappes, sans lèvre qui dépasse.
		var top_y = minf(top.y + 0.03, ground_y[i0] + 0.06)
		var bot_y = ground_y[i1] + 0.02
		var top_c = Vector3(top.x, top_y, top.z)
		var bot_c = Vector3(bot.x + fall_dir.x * lean, bot_y,
			bot.z + fall_dir.y * lean)
		_w._append_quad(s1,
			[top_c, top_c, bot_c, bot_c],
			[-top_side, top_side, -bot_side, bot_side],
			[Vector2(0.0, 1.0), Vector2(1.0, 1.0),
				Vector2(0.0, 0.0), Vector2(1.0, 0.0)],
			Vector3(fall_dir.x, 0.0, fall_dir.y), cell, inv_w, inv_h)
		# BOURRELET de pied : anneau d'eau EFFILÉ à la surface du bief aval,
		# juste devant le rideau — large au contact de la chute, effilé vers
		# l'aval et fondu de partout (opacité par couleur de sommet). Il reste
		# DANS le masque de profondeur (demi-largeur < 1.2 texel-case) : c'est
		# son propre bord adouci qui ferme la nappe, jamais la coupe droite du
		# masque (qui allumait une bande d'écume rectiligne de chaque côté).
		# Il porte l'écume d'impact du shader de surface et se pose au niveau
		# du bassin, pas au milieu de la pente.
		var apron_y = ground_y[i1] + 0.04
		var apron_len = width * 0.60
		var apron_end = Vector2(bot_c.x, bot_c.z) + fall_dir * apron_len
		var nose_side = bot_side * 0.20
		# Bourrelet posé à NU (pas de tranchée) : la mousse de rive y est
		# fortement atténuée (canal vert) pour ne pas allumer de bandes pâles
		# échelonnées le long de ses bords ; l'écume d'impact (crêtes) reste.
		var apron_centers = [Vector3(bot_c.x, apron_y, bot_c.z),
			Vector3(bot_c.x, apron_y, bot_c.z),
			Vector3(apron_end.x, apron_y, apron_end.y),
			Vector3(apron_end.x, apron_y, apron_end.y)]
		var apron_sides = [-bot_side * 0.92, bot_side * 0.92, -nose_side, nose_side]
		_w._append_quad(s0, apron_centers, apron_sides,
			[Vector2(0.0, v_run), Vector2(1.0, v_run),
				Vector2(0.0, v_run + apron_len * cell),
				Vector2(1.0, v_run + apron_len * cell)],
			Vector3.UP, cell, inv_w, inv_h,
			[0.45, 0.45, 0.10, 0.10],
			_w._shore_gate(apron_centers, apron_sides))
		v_run += apron_len * cell
		fall_faces += 1
		# --- BRUME DE PIED : voile vertical + nappe horizontale basse -------
		# Hauteur proportionnelle au ressaut, bornée (une brume basse ne monte
		# pas la falaise) ; largeur un peu plus grande que le pied de chute.
		if mist_quads < WaterConfig.MIST_MAX_QUADS:
			var mist_h = clampf((top_y - bot_y) * 0.55,
				WaterConfig.MIST_HEIGHT_MIN, WaterConfig.MIST_HEIGHT_MAX)
			var veil_side = bot_side * WaterConfig.MIST_VEIL_WIDEN
			var veil_top_side = bot_side * 1.05
			var base_c = Vector3(bot_c.x, bot_y - 0.02, bot_c.z)
			var head_c = Vector3(bot_c.x, bot_y + mist_h, bot_c.z)
			_w._append_mist_quad(mist,
				[base_c - Vector3(veil_side.x, 0.0, veil_side.y),
					base_c + Vector3(veil_side.x, 0.0, veil_side.y),
					head_c - Vector3(veil_top_side.x, 0.0, veil_top_side.y),
					head_c + Vector3(veil_top_side.x, 0.0, veil_top_side.y)],
				Vector3(fall_dir.x, 0.0, fall_dir.y), cell)
			mist_quads += 1
		if mist_quads < WaterConfig.MIST_MAX_QUADS:
			var ap_start = Vector2(bot_c.x, bot_c.z) + fall_dir * (width * 0.08)
			var ap_end = ap_start + fall_dir * (width * WaterConfig.MIST_APRON_LEN + 0.5)
			var ap_y = bot_y + 0.03
			var ap_start_side = bot_side * 1.7
			var ap_end_side = bot_side * 0.55
			_w._append_mist_quad(mist,
				[Vector3(ap_start.x, ap_y, ap_start.y)
						- Vector3(ap_start_side.x, 0.0, ap_start_side.y),
					Vector3(ap_start.x, ap_y, ap_start.y)
						+ Vector3(ap_start_side.x, 0.0, ap_start_side.y),
					Vector3(ap_end.x, ap_y, ap_end.y)
						- Vector3(ap_end_side.x, 0.0, ap_end_side.y),
					Vector3(ap_end.x, ap_y, ap_end.y)
						+ Vector3(ap_end_side.x, 0.0, ap_end_side.y)],
				Vector3.UP, cell)
			mist_quads += 1
	var arrays0 = _w._finish_surface_arrays(s0)
	var arrays1 = _w._finish_surface_arrays(s1)
	# NB : `_finish_surface_arrays` renvoie un tableau VIDE (pas null) sans
	# géométrie — tester `is_empty()`, sinon `add_surface_from_arrays([])`.
	if arrays0.is_empty() and arrays1.is_empty():
		return {}
	# Profondeur/masque **par cellule** le long du lit : chaque case du tracé
	# reçoit le niveau d'eau local, la profondeur = niveau − sol visible. La
	# nappe a ainsi de vraies rives et un dégradé d'eau sur toute la descente.
	var level = level_sum / float(maxi(1, dense.size() - 1))
	# Masque/carte d'eau sur la largeur RÉELLE de la nappe (+ petite marge) :
	# utiliser la largeur du ruban de maillage (geo_width, plus large) étalait
	# les caustiques sur la berge et le lit apparent.
	var depth_data = _w._make_river_depth(dense, minf(geo_width, width + 0.2))
	var speed = float((body as Dictionary).get("flow_speed", 0.35))
	# Bords de ruban FONDUS : l'alpha s'amenuise sur le dernier tiers de la
	# largeur, de chaque côté — la nappe s'achève en lame d'eau qui lappe la
	# berge au lieu d'un bord de maillage franc (silhouette vue de dessus
	# adoucie, cœur du chenal intact).
	# Déplacement du motif DANS LE REPÈRE DU RUBAN (le long du tracé), remis à
	# l'échelle monde normalisée pour garder les fréquences d'un lac.
	var ribbon_flow = Vector2(
		geo_width / maxf(float(_w._map_w) * cell, 0.0001),
		1.0 / maxf(float(_w._map_h) * cell, 0.0001))
	var mat = _w._make_body_material(depth_data["texture"], Vector2(0.0, 1.0), speed, 0.72,
		ribbon_flow)
	var mesh = ArrayMesh.new()
	if not arrays0.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays0)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
	if not arrays1.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays1)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _w._make_fall_material())
	# Matériaux portés par les SURFACES — un `material_override` au niveau du
	# nœud écraserait le shader de chute de la surface dédiée (la nappe
	# repassait en shader d'eau → masquée par le discard du terrain).
	_w._add_body_node(mesh, null)
	return {
		"mesh": mesh, "material": mat,
		"texture": depth_data["texture"], "image": depth_data["image"],
		"footprint": _w._make_river_footprint(dense, widths),
		"submerged": 1, "max_depth": maxf(level - _w._lowest_point(dense), WaterConfig.WATER_EPSILON),
		"level": level, "falls": fall_faces,
		"mist": _w._finish_mist_surface(mist), "mist_quads": mist_quads,
	}
