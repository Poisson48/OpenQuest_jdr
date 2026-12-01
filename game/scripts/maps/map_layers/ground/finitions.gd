extends RefCounted

## Finitions CS2 et ancrage des objets — extrait de `map_ground_3d.gd`
## (V2, round 8).
##
## Responsabilites : uniformes de finitions reversibles (strates, macro-variation,
## transition neige, eclairage du lit, relief minimal) et AO de contact cuite
## sous les objets poses (empreintes, texture). Corps deplace tel quel.

const GroundConstants := preload("res://scripts/maps/map_layers/ground/ground_constants.gd")
const OBJECT_AO_RADIUS_CELLS := GroundConstants.OBJECT_AO_RADIUS_CELLS
const OBJECT_AO_STRENGTH := GroundConstants.OBJECT_AO_STRENGTH
const TERRAIN_AUTO_MATERIAL_STRENGTH := GroundConstants.TERRAIN_AUTO_MATERIAL_STRENGTH
const TERRAIN_BED_AMBIENT_LIFT := GroundConstants.TERRAIN_BED_AMBIENT_LIFT
const TERRAIN_CLIFF_STRATA := GroundConstants.TERRAIN_CLIFF_STRATA
const TERRAIN_MACRO_VARIATION := GroundConstants.TERRAIN_MACRO_VARIATION
const TERRAIN_OBJECT_AO := GroundConstants.TERRAIN_OBJECT_AO
const TERRAIN_SNOW_TRANSITION := GroundConstants.TERRAIN_SNOW_TRANSITION

## Sol proprietaire (MapGround3D) — non type pour eviter le cycle de preload.
var _g

func setup(ground) -> void:
	_g = ground

func set_bed_ambient_lift(amount: float) -> void:
	_g._bed_ambient_lift = clampf(amount, 0.0, 2.0)
	if _g._mesh_instance == null:
		return
	var mat = _g._mesh_instance.material_override
	if mat is ShaderMaterial:
		(mat as ShaderMaterial).set_shader_parameter(
			"bed_ambient_lift", _g._bed_ambient_lift)

func get_bed_ambient_lift() -> float:
	return _g._bed_ambient_lift

# ===========================================================================
# Finitions terrain CS2 (strates / macro / neige / ancrage des objets)
# ===========================================================================
#
# Toutes A/B réversibles : la valeur 0 ramène EXACTEMENT le rendu précédent de
# la finition (bloc court-circuité dans `terrain_splat.gdshader`). Réglage à
# chaud par uniform, sans reconstruction du maillage.

func set_cliff_strata(amount: float) -> void:
	_g._cliff_strata = clampf(amount, 0.0, 1.0)
	_g._set_terrain_uniform("cliff_strata", _g._cliff_strata)

func get_cliff_strata() -> float:
	return _g._cliff_strata

func set_macro_variation(amount: float) -> void:
	_g._macro_variation = clampf(amount, 0.0, 1.0)
	_g._set_terrain_uniform("macro_variation", _g._macro_variation)

func get_macro_variation() -> float:
	return _g._macro_variation

func set_snow_transition(amount: float) -> void:
	_g._snow_transition = clampf(amount, 0.0, 1.0)
	_g._set_terrain_uniform("snow_transition", _g._snow_transition)

func get_snow_transition() -> float:
	return _g._snow_transition

func set_terrain_object_ao(amount: float) -> void:
	_g._terrain_object_ao = clampf(amount, 0.0, 1.0)
	_g._set_terrain_uniform("terrain_object_ao", _g._terrain_object_ao)
	_g._set_terrain_uniform("object_ao_enabled",
		1.0 if _g._object_ao_texture != null else 0.0)

func get_terrain_object_ao() -> float:
	return _g._terrain_object_ao

func set_auto_min_relief(amount: float) -> void:
	_g._auto_min_relief = clampf(amount, 0.0, 4.0)
	_g._set_terrain_uniform("auto_min_relief", _g._auto_min_relief)

func get_auto_min_relief() -> float:
	return _g._auto_min_relief

func set_object_occlusion_stamps(stamps: Array) -> void:
	_g._object_ao_stamps = []
	for entry in stamps:
		if entry is Dictionary:
			_g._object_ao_stamps.append((entry as Dictionary).duplicate())
	_rebuild_object_occlusion()

func clear_object_occlusion() -> void:
	_g._object_ao_stamps = []
	_g._object_ao_image = null
	_g._object_ao_texture = null
	_g._set_terrain_uniform("object_ao_enabled", 0.0)

func has_object_occlusion() -> bool:
	return _g._object_ao_texture != null

func get_object_occlusion_image() -> Image:
	return _g._object_ao_image

func get_object_occlusion_texture() -> ImageTexture:
	return _g._object_ao_texture

func _rebuild_object_occlusion() -> void:
	_g._object_ao_image = null
	_g._object_ao_texture = null
	if _g._terrain_w <= 0 or _g._terrain_h <= 0 or _g._object_ao_stamps.is_empty():
		_g._set_terrain_uniform("object_ao_enabled", 0.0)
		return
	var acc = PackedFloat32Array()
	acc.resize(_g._terrain_w * _g._terrain_h)
	acc.fill(0.0)
	for entry in _g._object_ao_stamps:
		if not (entry is Dictionary):
			continue
		var cx = float((entry as Dictionary).get("x", 0.0))
		var cy = float((entry as Dictionary).get("y", 0.0))
		var radius = maxf(0.15, float((entry as Dictionary).get(
			"radius", OBJECT_AO_RADIUS_CELLS)))
		var strength = clampf(float((entry as Dictionary).get(
			"strength", OBJECT_AO_STRENGTH)), 0.0, 1.0)
		var x0 = maxi(0, int(floorf(cx - radius)))
		var x1 = mini(_g._terrain_w - 1, int(ceili(cx + radius)))
		var y0 = maxi(0, int(floorf(cy - radius)))
		var y1 = mini(_g._terrain_h - 1, int(ceili(cy + radius)))
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var d = Vector2(float(x) + 0.5 - cx, float(y) + 0.5 - cy).length()
				if d >= radius:
					continue
				# Dégradé doux (contact plus sombre au centre de l'empreinte).
				var falloff = pow(1.0 - d / radius, 1.6)
				var idx = y * _g._terrain_w + x
				acc[idx] = maxf(acc[idx], falloff * strength)
	var img = Image.create(_g._terrain_w, _g._terrain_h, false, Image.FORMAT_RGBA8)
	for y in range(_g._terrain_h):
		for x in range(_g._terrain_w):
			var a = clampf(acc[y * _g._terrain_w + x], 0.0, 1.0)
			img.set_pixel(x, y, Color(a, a, a, 1.0))
	_g._object_ao_image = img
	_g._object_ao_texture = ImageTexture.create_from_image(img)
	_g._set_terrain_uniform("object_ao_tex", _g._object_ao_texture)
	_g._set_terrain_uniform("object_ao_enabled", 1.0)
