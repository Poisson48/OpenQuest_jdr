extends RefCounted

## Module extrait de `MapWater3D` : accesseurs publics (niveau, profondeur, textures, brume, décor) et comparaisons.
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


## Change le niveau d'eau (en cases), sans reconfigurer dimensions/hauteurs.
func set_water_level(level: float) -> void:
	_w._water_level = float(level)
	if _w._has_config:
		_w._rebuild()


## Met à jour les hauteurs de terrain (relief peint) et recalcule l'immersion.
func set_terrain_heights(terrain_heights: Array) -> void:
	_w._terrain_heights = terrain_heights.duplicate() if terrain_heights is Array else []
	_w._terrain_field = null
	if _w._has_config:
		_w._rebuild()


## Met à jour les creusements volumétriques (Voie B, déjà normalisés) et
## recalcule l'immersion (profondeur + masque d'eau).
func set_terrain_carves(terrain_carves: Array) -> void:
	_w._terrain_carves = terrain_carves if terrain_carves is Array else []
	_w._terrain_field = null
	if _w._has_config:
		_w._rebuild()


## Met à jour les bassins d'eau (lacs, mares, rivières) et reconstruit.
func set_water_bodies(water_bodies: Array) -> void:
	_w._water_bodies = water_bodies if water_bodies is Array else []
	if _w._has_config:
		_w._rebuild()


## Active / désactive la teinte de nuit (simple mise à jour du shader, pas de
## rebuild O(w×h) : la profondeur et les multimeshes n'ont pas changé).
func set_night_mode(on: bool) -> void:
	if _w._night_mode == on:
		return
	_w._night_mode = on
	if _w._material != null:
		_w._material.set_shader_parameter("night_tint", WaterConfig.NIGHT_TINT if _w._night_mode else Color.WHITE)
	for node in _w._body_nodes:
		if node != null and is_instance_valid(node):
			var mats: Array = []
			if node.material_override is ShaderMaterial:
				mats.append(node.material_override)
			if node.mesh is ArrayMesh:
				for si in range((node.mesh as ArrayMesh).get_surface_count()):
					var sm = (node.mesh as ArrayMesh).surface_get_material(si)
					if sm is ShaderMaterial:
						mats.append(sm)
			for m in mats:
				# Les matériaux de surface portent `night_tint` en couleur
				# (shader d'eau) ; le shader de chute attend un float 0..1.
				if (m as ShaderMaterial).get_shader_parameter("fall_speed") != null:
					(m as ShaderMaterial).set_shader_parameter("night_tint",
						1.0 if _w._night_mode else 0.0)
				else:
					(m as ShaderMaterial).set_shader_parameter("night_tint",
						WaterConfig.NIGHT_TINT if _w._night_mode else Color.WHITE)
	# Brume de pied de cascade (finition CS2) : même logique de nuit (le shader
	# de brume attend un float 0..1, comme celui de chute).
	if _w._mist_material != null:
		_w._mist_material.set_shader_parameter("night_tint",
			1.0 if _w._night_mode else 0.0)


func get_water_level() -> float:
	return _w._water_level


## Vrai si un plan d'eau est effectivement rendu (niveau >= 0 + cases immergées).
func is_active() -> bool:
	return _w._active


## Hauteur monde de la surface de l'eau (0 si pas d'eau configurée).
func get_surface_y() -> float:
	if _w._water_level <= WaterConfig.NO_WATER_LEVEL + 0.001:
		return 0.0
	return _w._water_level * _w._cell_size


func get_map_size() -> Vector2i:
	return Vector2i(_w._map_w, _w._map_h)


## Emprise monde du plan d'eau, marge comprise.
func get_water_extent() -> Vector2:
	var margin = WaterConfig.WATER_MARGIN_CELLS * _w._cell_size
	return Vector2(
		float(_w._map_w) * _w._cell_size + 2.0 * margin,
		float(_w._map_h) * _w._cell_size + 2.0 * margin
	)


func get_submerged_cell_count() -> int:
	return _w._submerged_count


func get_max_depth() -> float:
	return _w._max_depth


## Hauteur du terrain d'une case, en cases (0 hors carte / sans données).
func get_cell_height(cx: int, cy: int) -> float:
	if cx < 0 or cy < 0 or cx >= _w._map_w or cy >= _w._map_h:
		return 0.0
	var idx = cy * _w._map_w + cx
	if idx < 0 or idx >= _w._terrain_heights.size():
		return 0.0
	return float(_w._terrain_heights[idx])


## Sol visible depuis le dessus d'une case, en cases (Voie B) : creusements
## volumétriques compris. Sans creusement, strictement égal à
## `get_cell_height` (valeur historique, aucun décalage).
func get_cell_top_surface(cx: int, cy: int) -> float:
	if cx < 0 or cy < 0 or cx >= _w._map_w or cy >= _w._map_h:
		return 0.0
	return _w._ensure_terrain_field().top_surface_at(float(cx), float(cy))


## Vrai si la case est sous le niveau de l'eau (sol visible creusé compris).
func is_cell_submerged(cx: int, cy: int) -> bool:
	if _w._water_level <= WaterConfig.NO_WATER_LEVEL + 0.001:
		return false
	if cx < 0 or cy < 0 or cx >= _w._map_w or cy >= _w._map_h:
		return false
	return get_cell_top_surface(cx, cy) < _w._water_level - WaterConfig.WATER_EPSILON


## Texture de profondeur du plan d'eau (R = profondeur normalisée, 1 = plus
## profond ; G = masque d'eau, 1 = case visible), null si pas d'eau.
func get_depth_texture() -> ImageTexture:
	return _w._depth_texture


## Image CPU de la texture de profondeur (fiable pour les tests/tools).
func get_depth_image() -> Image:
	return _w._depth_image


func get_water_material() -> ShaderMaterial:
	return _w._material


## Nombre de bassins rendus (0 si l'eau utilise le plan historique).
func get_body_count() -> int:
	return _w._body_nodes.size()


## Active / désactive la brume de pied de cascade (finition CS2, A/B) :
## `false` = uniform `mist_enabled` à 0 (discard) et nœuds masqués — rendu
## EXACTEMENT identique à l'état précédent.
func set_mist_enabled(on: bool) -> void:
	_w._mist_enabled = on
	if _w._mist_material != null:
		_w._mist_material.set_shader_parameter("mist_enabled", 1.0 if on else 0.0)
	for node in _w._mist_nodes:
		if node != null and is_instance_valid(node):
			node.visible = on


func is_mist_enabled() -> bool:
	return _w._mist_enabled


## Nombre de nœuds de brume (0 ou 1 par bassin de rivière avec chutes).
func get_mist_count() -> int:
	return _w._mist_nodes.size()


## Nombre de quads de brume construits (2 par chute, borné par MIST_MAX_QUADS).
func get_mist_quad_count() -> int:
	return _w._mist_quad_count


## Matériau de brume partagé (null tant qu'aucune chute n'a produit de brume).
func get_mist_material() -> ShaderMaterial:
	return _w._mist_material


## Nombre de rideaux de chute du dernier rebuild (API de test/diagnostic).
func get_fall_count() -> int:
	return _w._fall_count

# ===========================================================================
# Finitions CS2 — éclairage double du lit et nez de ruban (A/B)
# ===========================================================================


## Éclairage double du lit réfracté (finition CS2) : règle `bed_ambient_lift`
## sur tous les matériaux de surface d'eau (lacs + rivières). 0 = rendu
## EXACTEMENT précédent (A/B réversible, prouvé par captures off/on).
func set_bed_ambient_lift(amount: float) -> void:
	_w._bed_ambient_lift = clampf(amount, 0.0, 2.0)
	if _w._material != null:
		_w._material.set_shader_parameter("bed_ambient_lift", _w._bed_ambient_lift)
	for mat in _w._surface_materials():
		mat.set_shader_parameter("bed_ambient_lift", _w._bed_ambient_lift)


func get_bed_ambient_lift() -> float:
	return _w._bed_ambient_lift


## Adoucissement des nez de ruban vus de très haut (finition CS2) : règle
## `tip_soften_distance` sur tous les matériaux de ruban. 0 = rendu
## EXACTEMENT précédent (A/B réversible, prouvé par captures off/on).
func set_tip_soften(amount: float) -> void:
	_w._tip_soften_distance = clampf(amount, 0.0, 1.0)
	for mat in _w._surface_materials():
		mat.set_shader_parameter("tip_soften_distance", _w._tip_soften_distance)


func get_tip_soften() -> float:
	return _w._tip_soften_distance


## Texture de berge (null si aucun bassin d'eau).
func get_shore_texture() -> ImageTexture:
	return _w._shore_texture


## Carte d'eau combinée pour le shader du terrain (R = profondeur normalisée,
## G = masque d'eau), null si aucun bassin d'eau. C'est elle qui porte les
## caustiques animées et l'absorption par profondeur du lit sous l'eau.
func get_water_map_texture() -> ImageTexture:
	return _w._water_map_texture


## Nombre de lentilles d'eau posées (0 si pas d'eau ou pas de décor).
func get_duckweed_count() -> int:
	return _w._duckweed_count


## Nombre de nénuphars posés (0 si pas d'eau ou pas de décor).
func get_lily_count() -> int:
	return _w._lily_count


## Vrai si deux tableaux plats ont le même contenu.
func _arrays_equal(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in range(a.size()):
		if typeof(a[i]) == TYPE_FLOAT or typeof(b[i]) == TYPE_FLOAT:
			if not is_equal_approx(float(a[i]), float(b[i])):
				return false
		elif a[i] != b[i]:
			return false
	return true


## Vrai si deux listes de creusements (déjà normalisées) ont le même contenu
## (même convention que `MapGround3D._carves_equal`).
func _carves_equal(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in range(a.size()):
		var da: Dictionary = a[i]
		var db: Dictionary = b[i]
		for key in da.keys():
			if not db.has(key):
				return false
			if da[key] is Vector3:
				if not (db[key] is Vector3) or (da[key] as Vector3).distance_to(db[key]) > 0.00001:
					return false
			elif da[key] is Array:
				if not (db[key] is Array) or str(da[key]) != str(db[key]):
					return false
			elif da[key] != db[key]:
				return false
	return true
