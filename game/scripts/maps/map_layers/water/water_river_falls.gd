extends RefCounted

## Module extrait de `MapWater3D` : repérage des CASCADES et masques de POINTE
## du ruban de rivière.
##
## Extrait de `_build_river_body` sans reformulation : mêmes seuils
## (`FALL_MIN_SLOPE`, `FALL_MIN_DROP`, `TIP_MASK_RANGE`), même ordre de parcours,
## mêmes tableaux. Les deux fonctions renvoient leurs tableaux dans un
## dictionnaire (le corps de rivière les réutilise tels quels).

const WaterConfig := preload("res://scripts/maps/map_layers/water/water_config.gd")

## Façade `MapWater3D`.
var _w

func _init(layer) -> void:
	_w = layer


## Chutes : repérage sur le SOL VISIBLE (heightfield du terrain).
##
## `dense.y` suit la surface de POSE lissée (convention historique, utilisée par
## le ruban d'eau courante) ; le sol réellement rendu est le heightfield à
## sommets moyennés (`height_at`), décalé d'une demi-case sur les ressauts. Une
## nappe calée sur `dense.y` s'enfouit donc dans la falaise : on repère les
## descentes raides du maillage et on accroche le rideau dessus.
##
## Renvoie {"ground_y": PackedFloat32Array, "falls": Array} avec, pour chaque
## chute, [indice du point de crête, indice du point de pied] (le rideau couvre
## d'un bord du plateau à l'autre, d'un seul tenant).
func detect_falls(dense: Array, water_depth: float) -> Dictionary:
	# --- Chutes : repérage sur le SOL VISIBLE (heightfield du terrain) -------
	# `dense.y` suit la surface de POSE lissée (convention historique, utilisée
	# par le ruban d'eau courante) ; le sol réellement rendu est le heightfield
	# à sommets moyennés (`height_at`), décalé d'une demi-case sur les ressauts.
	# Une nappe calée sur `dense.y` s'enfouit donc dans la falaise : on repère
	# les descentes raides du maillage et on accroche le rideau dessus.
	var ground_y = PackedFloat32Array()
	ground_y.resize(dense.size())
	var field = _w._ensure_terrain_field()
	for gi in range(dense.size()):
		var gp: Vector3 = dense[gi]
		ground_y[gi] = field.height_at(gp.x, gp.z) + water_depth
	# Chaque entrée = [indice du point de crête, indice du point de pied] ; le
	# rideau couvre d'un bord du plateau à l'autre, d'un seul tenant.
	var falls: Array = []
	var fi = 0
	while fi < dense.size() - 1:
		var fa: Vector3 = dense[fi]
		var fb: Vector3 = dense[fi + 1]
		var f_flat = Vector2(fb.x - fa.x, fb.z - fa.z).length()
		var f_drop = ground_y[fi] - ground_y[fi + 1]
		if f_drop <= 0.0 or f_drop / maxf(f_flat, 0.001) < WaterConfig.FALL_MIN_SLOPE:
			fi += 1
			continue
		var start_i = fi
		var end_i = fi
		var total_drop = 0.0
		while end_i < dense.size() - 1:
			var e0: Vector3 = dense[end_i]
			var e1: Vector3 = dense[end_i + 1]
			var e_flat = Vector2(e1.x - e0.x, e1.z - e0.z).length()
			var e_drop = ground_y[end_i] - ground_y[end_i + 1]
			if e_drop <= 0.0 \
					or e_drop / maxf(e_flat, 0.001) < WaterConfig.FALL_MIN_SLOPE * 0.55:
				break
			total_drop += e_drop
			end_i += 1
		if total_drop >= WaterConfig.FALL_MIN_DROP:
			# Un point de plateau en amont (crête) et un point de plaine en
			# aval (pied) : le rideau joint les deux nappes sans trou.
			falls.append([maxi(0, start_i - 1), mini(dense.size() - 1, end_i + 1)])
			fi = end_i + 1
		else:
			fi = maxi(fi + 1, end_i)
	return {"ground_y": ground_y, "falls": falls}

## Distance de chaque point du tracé à l'extrémité la plus proche (cases) :
## base du fondu d'alpha en bout de ruban (nez effilé adouci, la continuité du
## milieu du chenal est intacte) + MASQUE DE POINTE (finition CS2, canal BLEU de
## la couleur de sommet : 1 au nez effilé, décroissance douce sur
## `TIP_MASK_RANGE` cases, 0 au cœur du chenal).
##
## Renvoie {"tip_dist": PackedFloat32Array, "tip_mask": PackedFloat32Array}.
func tip_masks(dense: Array) -> Dictionary:
	# Distance de chaque point du tracé à l'extrémité la plus proche (cases) :
	# base du fondu d'alpha en bout de ruban (nez effilé adouci, la continuité
	# du milieu du chenal est intacte).
	var tip_dist = PackedFloat32Array()
	tip_dist.resize(dense.size())
	var run_len = 0.0
	for i in range(1, dense.size()):
		var pa: Vector3 = dense[i - 1]
		var pb: Vector3 = dense[i]
		run_len += Vector2(pb.x - pa.x, pb.z - pa.z).length()
		tip_dist[i] = run_len
	for i in range(dense.size()):
		tip_dist[i] = minf(tip_dist[i], run_len - tip_dist[i])
	# MASQUE DE POINTE (finition CS2, canal BLEU de la couleur de sommet) :
	# 1 au nez effilé, décroissance douce sur `TIP_MASK_RANGE` cases, 0 au cœur
	# du chenal. Le shader d'eau s'en sert pour éteindre l'alpha des pointes
	# quand la caméra est très haute (vue d'ensemble) — le fond du ruban garde
	# exactement son ancien fondu d'alpha (canal R), la continuité est intacte.
	var tip_mask = PackedFloat32Array()
	tip_mask.resize(dense.size())
	for i in range(dense.size()):
		tip_mask[i] = 1.0 - smoothstep(0.0, WaterConfig.TIP_MASK_RANGE, tip_dist[i])
	return {"tip_dist": tip_dist, "tip_mask": tip_mask}
