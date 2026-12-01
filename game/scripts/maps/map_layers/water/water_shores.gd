extends RefCounted

## Module extrait de `MapWater3D` : textures de berge et carte d'eau du terrain.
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


## Construit / met à jour la texture de profondeur (une case = un texel) :
## R = profondeur normalisée (0 à la rive, 1 au plus profond) depuis le sol
## visible, G = masque d'eau (1.0 si le sol visible est sous le niveau — eau
## visible, 0.0 sinon : le shader ne rend rien sur ces cases), B = 0, A = 1.
## Sans creusement, le masque vaut 1 partout où la profondeur est > 0.
func _build_depth_texture(max_depth: float) -> void:
	var img = Image.create(_w._map_w, _w._map_h, false, Image.FORMAT_RGBA8)
	var inv_depth = 1.0 / maxf(max_depth, WaterConfig.WATER_EPSILON)
	for y in range(_w._map_h):
		for x in range(_w._map_w):
			var depth = _w._water_level - _w.get_cell_top_surface(x, y)
			var value = 0.0
			var mask = 0.0
			if depth > WaterConfig.WATER_EPSILON:
				value = clampf(depth * inv_depth, 0.0, 1.0)
				mask = 1.0
			elif _w._terrain_carves.is_empty():
				# Sans creusement : masque plein → aucun discard, rendu
				# strictement identique à l'ancien shader (marge et rives).
				mask = 1.0
			img.set_pixel(x, y, Color(value, mask, 0.0, 1.0))
	_w._depth_image = img
	if _w._depth_texture == null \
			or _w._depth_texture.get_width() != _w._map_w \
			or _w._depth_texture.get_height() != _w._map_h:
		_w._depth_texture = ImageTexture.create_from_image(img)
	else:
		_w._depth_texture.update(img)


## Texture de BERGE + CARTE D'EAU pour le shader du terrain, construites dans
## le MÊME passage (même boucle sur les images de profondeur des bassins) :
##   • berge : 1 = eau, dégradé = terre mouillée (union des bassins, dilatée
##     de ~2 cases) ;
##   • carte d'eau (résolution carte) : R = profondeur normalisée (0..1, max
##     sur les bassins), G = masque d'eau (1 = sous l'eau), B = 0, A = 1.
##     Le masque est INTERSECTÉ avec l'empreinte visible de chaque bassin
##     (`footprints` = maillage de la nappe : polygone du lac, ruban de la
##     rivière) : seules les cases réellement recouvertes par la surface
##     d'eau sont « sous l'eau » — la berge haute d'un lit de rivière en
##     pente (profondeur théorique mais hors nappe) reste hors masque.
func _build_shore_texture(images: Array, footprints: Array = []) -> void:
	_w._shore_texture = null
	_w._water_map_texture = null
	if images.is_empty():
		return
	var occ = PackedFloat32Array()
	occ.resize(_w._map_w * _w._map_h)
	occ.fill(0.0)
	# Carte d'eau : profondeur normalisée combinée au MAX sur les bassins et
	# masque d'eau (1 = au moins un bassin recouvre la case).
	var wdepth = PackedFloat32Array()
	wdepth.resize(_w._map_w * _w._map_h)
	wdepth.fill(0.0)
	var wmask = PackedFloat32Array()
	wmask.resize(_w._map_w * _w._map_h)
	wmask.fill(0.0)
	for bi in range(images.size()):
		var img: Image = images[bi]
		var fimg: Image = null
		if bi < footprints.size() and footprints[bi] is Image:
			fimg = footprints[bi]
		var w = img.get_width()
		var h = img.get_height()
		var sx = float(_w._map_w) / float(maxi(1, w))
		var sz = float(_w._map_h) / float(maxi(1, h))
		# L'empreinte (footprint) d'un bassin n'a pas forcément la même
		# résolution que son image de profondeur (rivière : profondeur 4×/case,
		# empreinte 1×/case) : on la ré-échantillonne sur SA grille, sinon la
		# lecture sort des bornes et le masque d'eau fuit sur la berge (web de
		# caustiques visible sur le sol sec).
		var fsx = 1.0
		var fsz = 1.0
		if fimg != null:
			fsx = float(fimg.get_width()) / float(maxi(1, w))
			fsz = float(fimg.get_height()) / float(maxi(1, h))
		for tz in range(h):
			for tx in range(w):
				var px = img.get_pixel(tx, tz)
				if px.g >= 0.5:
					var cx = clampi(int(float(tx) * sx), 0, _w._map_w - 1)
					var cz = clampi(int(float(tz) * sz), 0, _w._map_h - 1)
					# BERGE : masque brut des bassins, inchangé (la bande
					# mouillée mord volontairement au-delà de la nappe).
					occ[cz * _w._map_w + cx] = 1.0
					# CARTE D'EAU : sous l'eau = masque ET nappe visible.
					if fimg != null:
						var fx = clampi(int(float(tx) * fsx), 0, fimg.get_width() - 1)
						var fz = clampi(int(float(tz) * fsz), 0, fimg.get_height() - 1)
						if fimg.get_pixel(fx, fz).g < 0.5:
							continue
					# R = profondeur normalisée du bassin (déjà 0..1 dans son
					# image), combinée au MAX là où plusieurs bassins se
					# recouvrent ; G = masque d'eau.
					wdepth[cz * _w._map_w + cx] = maxf(wdepth[cz * _w._map_w + cx], px.r)
					wmask[cz * _w._map_w + cx] = 1.0
	# Dilate : la bande mouillée mord sur la berge (2 passes, atténuation).
	for _pass in range(2):
		var nxt = occ.duplicate()
		for cz in range(_w._map_h):
			for cx in range(_w._map_w):
				var best: float = occ[cz * _w._map_w + cx]
				for dz in range(-1, 2):
					for dx in range(-1, 2):
						var nx = cx + dx
						var nz = cz + dz
						if nx < 0 or nx >= _w._map_w or nz < 0 or nz >= _w._map_h:
							continue
						best = maxf(best, occ[nz * _w._map_w + nx] * 0.72)
				nxt[cz * _w._map_w + cx] = best
		occ = nxt
	var img2 = Image.create(_w._map_w, _w._map_h, false, Image.FORMAT_RGBA8)
	var wimg = Image.create(_w._map_w, _w._map_h, false, Image.FORMAT_RGBA8)
	for cz in range(_w._map_h):
		for cx in range(_w._map_w):
			var v: float = occ[cz * _w._map_w + cx]
			img2.set_pixel(cx, cz, Color(v, 0.0, 0.0, 1.0))
			wimg.set_pixel(cx, cz, Color(
				wdepth[cz * _w._map_w + cx], wmask[cz * _w._map_w + cx], 0.0, 1.0))
	_w._shore_texture = ImageTexture.create_from_image(img2)
	_w._water_map_texture = ImageTexture.create_from_image(wimg)
