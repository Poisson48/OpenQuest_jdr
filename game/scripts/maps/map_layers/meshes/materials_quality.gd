extends RefCounted

## Matériaux et qualité de rendu de la couche `MapMeshes3D`.
##
## Extrait de `map_meshes_3d.gd` (V2, round 8) : lecture du preset qualité
## (`classique` / `cinema`, opt-in), matériaux non éclairés (rendu peint 2.5D),
## matériaux PBR éclairés CS2 (perspective aérienne, roughness plancher),
## matériaux de végétation en cartouches et ombre de contact peinte.
##
## Aucune référence à la scène : la couche `MapMeshes3D` possède cette instance
## et lui pousse la configuration via `apply_settings(map_data)`.
##
## **Preset qualité `cinema`** (`map_data["qualityPreset"] = "cinema"`, opt-in) :
## le rendu CS2 s'active pour les objets **importés** (GLB) —
##   • matériaux passés en **PBR éclairé** (`SHADING_MODE_PER_PIXEL`) en
##     conservant albedo + vertex colors + textures, mats (roughness plancher),
##     avec une légère **perspective aérienne** (`quality_aerial_tint`) qui
##     désature/éclaircit les objets du fond de carte ;
##   • la coque d'encre `*_outline` reste sombre (lisibilité du trait).
## En preset `classique` (défaut), le comportement est strictement identique à
## l'historique : aucun cast shadow, matériaux non éclairés.

const MapRenderStyleScript := preload("res://scripts/maps/map_render_style.gd")
const OutlineLodScript := preload("res://scripts/maps/map_layers/meshes/outline_lod.gd")
## Végétation en cartouches alpha (roseaux, buissons, haies, nénuphars…).
## Deux variantes : éclairée (cinema) et non éclairée (classique).
const VegetationCardShader := preload("res://shaders/vegetation_card.gdshader")
const VegetationCardUnshadedShader := preload("res://shaders/vegetation_card_unshaded.gdshader")

## Couleur neutre du volume de substitution (#8a7a60).
const FALLBACK_COLOR := Color(0.541176, 0.478431, 0.376471)
## Opacité au centre de l'ombre de contact (dégradé doux vers les bords).
const CONTACT_SHADOW_OPACITY := 0.25
## Roughness plancher des matériaux importés en cinéma (0 = aucun plancher).
const MIN_LIT_ROUGHNESS := 0.86

## Teinte d'ambiance du style de rendu (diorama/VTT), pour le fallback.
var _atmosphere: Color = Color(0.10, 0.10, 0.14)
var _has_atmosphere: bool = false
## Rendu non éclairé : en 2.5D l'illustration porte déjà l'éclairage, et les
## matériaux importés (PBR) assombriraient l'objet par rapport au décor peint.
## Les couleurs/AO viennent des vertex colors exportés par Blender.
var _unshaded: bool = true
## Preset qualité actif (`classique` / `cinema`) — opt-in.
var _quality_preset: String = MapRenderStyleScript.QUALITY_CLASSIQUE
## Preset qualité « cinéma » : ombres portées réelles + matériaux PBR éclairés.
var _cinema_quality: bool = false
## Facteur d'ombre de contact (1.0 = historique, 0.45 en cinéma).
var _contact_shadow_scale: float = 1.0
## Roughness plancher des matériaux importés en cinéma (0 = aucun plancher).
var _material_roughness_min: float = 0.0
## Combinaison de matériaux du style (preset qualité inclus) pour la teinte de
## profondeur des matériaux importés.
var _style_cfg: Dictionary = {}
## Texture radiale partagée par toutes les ombres de contact du calque.
var _shadow_texture: GradientTexture2D = null
## Opacité centrale de la texture d'ombre partagée (pour la régénérer quand le
## preset qualité atténue l'ombre de contact).
var _shadow_texture_opacity: float = -1.0


## Lit le style/qualité d'une carte et applique l'état de matériaux de la couche.
## `map_data` vide = configuration par défaut (classique, non éclairé).
func apply_settings(map_data: Dictionary) -> void:
	_has_atmosphere = not map_data.is_empty()
	_atmosphere = MapRenderStyleScript.atmosphere_color(map_data) if _has_atmosphere \
		else Color(0.10, 0.10, 0.14)
	_style_cfg = MapRenderStyleScript.config(map_data) if _has_atmosphere else {}
	_unshaded = not bool(_style_cfg.get("litProps", false))
	_quality_preset = MapRenderStyleScript.quality_preset(map_data) if _has_atmosphere \
		else MapRenderStyleScript.QUALITY_CLASSIQUE
	_cinema_quality = _quality_preset == MapRenderStyleScript.QUALITY_CINEMA \
		and bool(_style_cfg.get("cinemaQuality", false)) and not _unshaded
	_contact_shadow_scale = clampf(float(_style_cfg.get("contactShadowScale", 1.0)), 0.0, 2.0)
	_material_roughness_min = maxf(
		MIN_LIT_ROUGHNESS if _cinema_quality else 0.0,
		float(_style_cfg.get("materialRoughnessMin", 0.0)))


func cinema_quality() -> bool:
	return _cinema_quality


func unshaded() -> bool:
	return _unshaded


func quality_preset() -> String:
	return _quality_preset


func style_cfg() -> Dictionary:
	return _style_cfg


func contact_shadow_scale() -> float:
	return _contact_shadow_scale


## Teinte du volume de substitution : couleur neutre légèrement fondue dans
## l'ambiance du style, pour que le fallback reste cohérent avec le décor peint.
func fallback_color() -> Color:
	if not _has_atmosphere:
		return FALLBACK_COLOR
	return FALLBACK_COLOR.lerp(_atmosphere, 0.15)


## Coupe les ombres, neutralise les collisions et règle le matériau des meshes.
##
## • Preset `classique` (historique) : tout `cast_shadow = OFF` ; en 2.5D les
##   matériaux importés passent en non éclairé (palette et AO de Blender,
##   l'illustration porte la lumière) ; en VTT on garde l'éclairage.
## • Preset `cinema` : les meshes importés **projettent** leur ombre (le sol et
##   le terrain la reçoivent), la coque d'encre `*_outline` jamais ; les
##   matériaux passent en PBR éclairé avec teinte de profondeur.
func sanitize_visual(node: Node, cast_sun_shadow: bool = false, depth01: float = 1.0) -> void:
	if node is GeometryInstance3D:
		var geometry := node as GeometryInstance3D
		var allow := cast_sun_shadow and not OutlineLodScript.is_outline_node(node)
		geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if allow \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if node is CollisionObject3D:
		(node as CollisionObject3D).collision_layer = 0
		(node as CollisionObject3D).collision_mask = 0
	if node is MeshInstance3D:
		if _cinema_quality:
			apply_lit_materials(node as MeshInstance3D, depth01)
		elif _unshaded:
			apply_unshaded_materials(node as MeshInstance3D)
	for child in node.get_children():
		sanitize_visual(child, cast_sun_shadow, depth01)


## Duplique les matériaux par surface et les passe en `UNSHADED`, en activant
## les vertex colors comme albédo (mottling + AO cuits par le pipeline Blender).
## La duplication évite de modifier les ressources partagées entre instances.
func apply_unshaded_materials(mesh_instance: MeshInstance3D) -> void:
	if mesh_instance.mesh == null:
		return
	var surface_count := mesh_instance.mesh.get_surface_count()
	for i in range(surface_count):
		var source := mesh_instance.get_active_material(i)
		if is_vegetation_card(source):
			mesh_instance.set_surface_override_material(
				i, vegetation_card_material(mesh_instance, source as StandardMaterial3D, false))
			continue
		if source is StandardMaterial3D:
			var material: StandardMaterial3D = (source as StandardMaterial3D).duplicate()
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			material.vertex_color_use_as_albedo = true
			material.cull_mode = BaseMaterial3D.CULL_BACK
			mesh_instance.set_surface_override_material(i, material)
		elif source != null:
			# Matériau exotique : on le laisse tel quel plutôt que de le casser.
			pass


## Preset `cinema` : matériaux importés en **PBR éclairé** (méthode CS2), en
## conservant l'albedo/texture et les vertex colors, mats (roughness plancher),
## avec une **perspective aérienne** très légère selon la profondeur de l'objet
## dans la carte (`depth01` = 1 au premier plan, 0 au fond).
## La duplication est indispensable : les matériaux importés sont partagés
## entre instances (et avec la ressource `.scn`), on ne les modifie pas en place.
func apply_lit_materials(mesh_instance: MeshInstance3D, depth01: float) -> void:
	var haze := MapRenderStyleScript.quality_aerial_color(_style_cfg)
	var haze_amount := MapRenderStyleScript.quality_aerial_amount(depth01, _style_cfg)
	var override := mesh_instance.material_override
	if override is StandardMaterial3D:
		# Fallback (boîte neutre) : matériau porté par `material_override`.
		mesh_instance.material_override = lit_material(
			override as StandardMaterial3D, haze, haze_amount)
		return
	if mesh_instance.mesh == null:
		return
	var surface_count := mesh_instance.mesh.get_surface_count()
	for i in range(surface_count):
		var source := mesh_instance.get_active_material(i)
		if is_vegetation_card(source):
			mesh_instance.set_surface_override_material(
				i, vegetation_card_material(mesh_instance, source as StandardMaterial3D, true))
			continue
		if source is StandardMaterial3D:
			mesh_instance.set_surface_override_material(
				i, lit_material(source as StandardMaterial3D, haze, haze_amount))


## Copie éclairée d'un matériau importé : PBR (per-pixel), vertex colors en
## albédo, métal nul, roughness plancher et perspective aérienne (l'albédo tend
## vers la brume chaude pour les objets du fond). Les textures, l'émission et
## les réglages exotiques sont conservés.
func lit_material(source: StandardMaterial3D, haze: Color, haze_amount: float) -> StandardMaterial3D:
	var material: StandardMaterial3D = source.duplicate()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	material.vertex_color_use_as_albedo = true
	material.metallic = 0.0
	material.metallic_specular = minf(material.metallic_specular, 0.22)
	material.roughness = maxf(material.roughness, _material_roughness_min)
	material.cull_mode = BaseMaterial3D.CULL_BACK
	var base: Color = material.albedo_color
	# La coque d'encre reste sombre même avec la perspective aérienne : on
	# n'éclaircit que très peu les matériaux très sombres (lisibilité du trait).
	var weight := haze_amount * (0.55 if base.get_luminance() < 0.16 else 1.0)
	if weight > 0.0001:
		var faded := base.lerp(haze, clampf(weight, 0.0, 0.5))
		faded.a = base.a
		material.albedo_color = faded
	_apply_pbr_sidecars(material, source)
	return material


## Cartes PBR dérivées (P1.12 du bilan 3D/UI-UX) : `tools/art/gen_pbr_maps.py`
## écrit `<atlas>_normal.jpg` / `<atlas>_roughness.jpg` à côté de chaque albédo
## externe du kit. Sans sidecar, le matériau reste strictement identique ; une
## normale déjà embarquée (rochers Tripo3D) et une rugosité texturée existante
## ne sont jamais écrasées.
func _apply_pbr_sidecars(material: StandardMaterial3D, source: StandardMaterial3D) -> void:
	var tex: Texture2D = source.albedo_texture
	if tex == null:
		return
	var path := String(tex.resource_path)
	# Textures embarquées dans le GLB (`...glb::Texture_x`) : pas de sidecar.
	if path.is_empty() or path.contains("::"):
		return
	var base := path.get_basename()
	if not source.normal_enabled:
		var normal_path := base + "_normal.jpg"
		if ResourceLoader.exists(normal_path):
			material.normal_enabled = true
			material.normal_texture = load(normal_path)
			material.normal_scale = 1.0
	if source.roughness_texture == null:
		var rough_path := base + "_roughness.jpg"
		if ResourceLoader.exists(rough_path):
			material.roughness_texture = load(rough_path)
			material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
			# La texture porte la rugosité (≥ plancher « mat » du kit) :
			# la multiplication reste dans [plancher ; 1.0].
			material.roughness = 1.0


## Vrai pour un matériau de VÉGÉTATION EN CARTOUCHES ALPHA (généré par
## `tools/blender/build_vegetation_cards.py`) : le glTF porte `alphaMode MASK`
## (donc une transparence alpha-scissor) et une texture à découpe. Ces assets ne
## doivent PAS passer par les matériaux standard (qui forcent le cull back et
## cassent la double face), mais par le shader de végétation (vent + scissor).
func is_vegetation_card(source: Material) -> bool:
	if not (source is StandardMaterial3D):
		return false
	var material := source as StandardMaterial3D
	if material.albedo_texture == null:
		return false
	if str(material.resource_name).to_lower().contains("_cards"):
		return true
	# Le glTF `alphaMode MASK` devient une transparence alpha-scissor à
	# l'import : c'est la signature fiable des cartouches (aucun autre asset
	# importé n'est transparent).
	return material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED


## Matériau de cartouches : shader éclairé (cinema) ou non éclairé (classique),
## avec vent par sommet proportionnel à la hauteur du cartouche.
func vegetation_card_material(mesh_instance: MeshInstance3D,
		source: StandardMaterial3D, lit: bool) -> ShaderMaterial:
	var height := 1.0
	if mesh_instance.mesh != null:
		height = maxf(0.15, mesh_instance.mesh.get_aabb().size.y)
	var material := ShaderMaterial.new()
	material.shader = VegetationCardShader if lit else VegetationCardUnshadedShader
	material.set_shader_parameter("albedo_tex", source.albedo_texture)
	material.set_shader_parameter("tint", source.albedo_color)
	material.set_shader_parameter("roughness",
		maxf(source.roughness, _material_roughness_min))
	material.set_shader_parameter("alpha_cutoff",
		maxf(source.alpha_scissor_threshold, 0.5) if source.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED else 0.5)
	material.set_shader_parameter("card_height", height)
	# Vent : un peu plus ample sur les grands végétaux (bosquet, roseaux).
	material.set_shader_parameter("wind_strength", clampf(0.035 + height * 0.014, 0.04, 0.09))
	material.set_shader_parameter("wind_speed", 1.35)
	return material


## Matériau de l'ombre de contact : dégradé radial noir doux, alpha, non éclairé.
## L'opacité est atténuée par le preset qualité (`contactShadowScale` : en
## cinéma le soleil projette la vraie ombre, l'ombre peinte n'est qu'un rappel).
func contact_shadow_material() -> StandardMaterial3D:
	var opacity := CONTACT_SHADOW_OPACITY * _contact_shadow_scale
	if _shadow_texture == null or not is_equal_approx(_shadow_texture_opacity, opacity):
		var gradient := Gradient.new()
		gradient.set_color(0, Color(0.0, 0.0, 0.0, opacity))
		gradient.set_color(1, Color(0.0, 0.0, 0.0, 0.0))
		if gradient.get_point_count() < 3:
			gradient.add_point(0.55, Color(0.0, 0.0, 0.0, opacity * 0.55))
		var tex := GradientTexture2D.new()
		tex.gradient = gradient
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		tex.width = 64
		tex.height = 64
		_shadow_texture = tex
		_shadow_texture_opacity = opacity
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _shadow_texture
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	# Très bas : passe avant les matériaux des décors et des meshes.
	mat.render_priority = -16
	return mat
