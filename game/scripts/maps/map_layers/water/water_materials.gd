extends RefCounted

## Module extrait de `MapWater3D` : matériaux et shaders (surface, bassins, chutes, brume, lit).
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


## Matériau du plan d'eau : shader translucide animé, teinté la nuit.
func _build_material() -> void:
	if _w._material == null:
		_w._material = ShaderMaterial.new()
		_w._material.shader = WaterConfig.WATER_SHADER
	_w._material.set_shader_parameter("depth_map", _w._depth_texture)
	_w._material.set_shader_parameter("shallow_color", WaterConfig.SHALLOW_COLOR)
	_w._material.set_shader_parameter("deep_color", WaterConfig.DEEP_COLOR)
	_w._material.set_shader_parameter("foam_color", WaterConfig.FOAM_COLOR)
	_w._material.set_shader_parameter("night_tint", WaterConfig.NIGHT_TINT if _w._night_mode else Color.WHITE)
	_w._material.set_shader_parameter("base_alpha", WaterConfig.BASE_ALPHA)
	_w._material.set_shader_parameter("alpha_depth", WaterConfig.ALPHA_DEPTH)
	_w._material.set_shader_parameter("wave_strength", 0.08)
	_w._material.set_shader_parameter("wave_speed", 0.9)
	_w._material.set_shader_parameter("foam_strength", 1.0)
	_w._material.set_shader_parameter("foam_width", 0.12)
	# Éclairage double du lit réfracté (finition CS2) : uniform exposé même sur
	# le plan historique (0 = rendu précédent exact, A/B réversible).
	_w._material.set_shader_parameter("bed_ambient_lift", _w._bed_ambient_lift)
	_w._mesh_instance.material_override = _w._material

# ===========================================================================
# Bassins d'eau multiples : lacs, mares, rivières, cascades
# ===========================================================================
#
# Chaque bassin (`map_data["waterBodies"]`) porte son niveau et son emprise :
# l'eau n'est visible que là où le **sol visible** (creusements et sculpture
# compris) est sous ce niveau — creuser un bassin y fait aussitôt apparaître
# l'eau, exactement comme un lac qui remplit une cuvette. Les rivières suivent
# leur tracé : les dénivelés deviennent des **cascades** (plans verticaux dont
# le shader s'écoule vers le bas), et la surface dérive le long du sens
# d'écoulement (uniforme `flow_dir` du shader).

## Dénivelé (cases) à partir duquel un segment de rivière devient une cascade.
## Pente du sol visible (cases de dénivelé par case horizontale) à partir de
## laquelle le ressaut est une CHUTE : en deçà, c'est une simple pente douce
## que le ruban d'eau courante suffit à draper.
## Rayon (cases) de la fenêtre de lissage des directions latérales du ruban :
## la rotation d'un coude se répartit sur ±`SIDE_SMOOTH_RADIUS` cases, donc la
## silhouette du virage décrit un ARC au lieu de deux bords rectilignes qui se
## coupent en un coin marqué.
## Pas de sous-échantillonnage minimal (cases) dans les virages serrés : le
## ruban gagne des sommets aux fortes courbures (le tracé ne bouge pas, le
## masque de profondeur est inchangé).
# --- Finitions CS2 (A/B réversible : valeur de repli = état exact précédent) --
## Brume/écume volumétrique au pied des cascades (voile bas animé qui se
## dissipe avec la hauteur) — uniform `mist_enabled` du shader de brume.
## Budget BORNÉ de quads de brume par carte (2 quads par chute) : garde-fou
## de performance, aucun système de particules n'est alloué.
## Hauteur du voile vertical, en cases : proportionnelle au ressaut mais
## bornée pour que la brume reste basse (elle ne monte pas la falaise).
## Élargissement du voile par rapport à la largeur du pied de chute : la brume
## déborde de la nappe.
## Longueur de la nappe de brume horizontale (vers l'aval), en largeurs de lit.
## Éclairage double du lit réfracté (ambiance/diffusion, uniform
## `bed_ambient_lift` des shaders d'eau et de terrain). 1 = finition active.
## Adoucissement des nez de ruban vus de très haut (uniform
## `tip_soften_distance` du shader d'eau ; masque de pointe en COLOR.b).
## Distance (cases) sur laquelle le masque de pointe s'éteint le long du ruban :
## au-delà, le chenal n'est plus considéré comme une pointe.


## Matériaux de SURFACE d'eau des bassins (les matériaux de chute et de brume
## n'ont pas ces uniforms et sont ignorés).
func _surface_materials() -> Array:
	var mats: Array = []
	for node in _w._body_nodes:
		if node == null or not is_instance_valid(node):
			continue
		if node.material_override is ShaderMaterial:
			mats.append(node.material_override)
		if node.mesh is ArrayMesh:
			for si in range((node.mesh as ArrayMesh).get_surface_count()):
				var sm = (node.mesh as ArrayMesh).surface_get_material(si)
				if sm is ShaderMaterial and not mats.has(sm):
					mats.append(sm)
	return mats


## Matériau de cascade (chute animée vers le bas, écume aux deux extrémités).
func _make_fall_material() -> ShaderMaterial:
	var mat = ShaderMaterial.new()
	if ResourceLoader.exists(WaterConfig.WATER_FALL_SHADER_PATH):
		mat.shader = load(WaterConfig.WATER_FALL_SHADER_PATH)
	else:
		mat.shader = WaterConfig.WATER_SHADER
	mat.set_shader_parameter("fall_speed", 1.6)
	# Teinte SATURÉE : une chute pâle se lave en blanc sous la lumière.
	mat.set_shader_parameter("water_tint", Color(0.12, 0.34, 0.42))
	mat.set_shader_parameter("foam_color", Color(0.82, 0.92, 0.95))
	mat.set_shader_parameter("night_tint", 1.0 if _w._night_mode else 0.0)
	return mat


## Matériau de BRUME de pied de cascade (finition CS2) : voile bas animé,
## non éclairé, transparent, sans écriture de profondeur. `mist_enabled = 0`
## (discard) → rendu strictement identique à l'état précédent (A/B).
## Si le shader est absent du projet, aucune brume n'est construite : on ne
## retombe jamais sur le shader d'eau (qui exigerait une texture de profondeur).
func _make_mist_material() -> ShaderMaterial:
	if not ResourceLoader.exists(WaterConfig.WATER_MIST_SHADER_PATH):
		return null
	var mat = ShaderMaterial.new()
	mat.shader = load(WaterConfig.WATER_MIST_SHADER_PATH)
	mat.set_shader_parameter("mist_color", Color(0.82, 0.89, 0.92))
	mat.set_shader_parameter("mist_density", 0.48)
	mat.set_shader_parameter("mist_speed", 0.35)
	mat.set_shader_parameter("mist_scale", 2.4)
	mat.set_shader_parameter("night_tint", 1.0 if _w._night_mode else 0.0)
	mat.set_shader_parameter("mist_enabled", 1.0 if _w._mist_enabled else 0.0)
	return mat


## Matériau de surface d'un bassin : copie du shader d'eau avec le sens
## d'écoulement (les vagues dérivent le long de `flow_dir`). `edge_softness`
## atténue l'alpha sur les bords latéraux du ruban (rivières).
##
## Réglages « qualité CS2 » : mousse de contact, micro-vagues, lisibilité du
## lit et scintillement se règlent ici — l'échelle de détail n'est pas la même
## sur un lac que sur un ruban de rivière. Les uniforms non posés gardent les
## valeurs par défaut du shader.
func _make_body_material(depth_texture: ImageTexture,
		flow_dir: Vector2, flow_speed: float,
		edge_softness: float = 0.0,
		ribbon_flow: Vector2 = Vector2.ZERO,
		flow_strength_override: float = -1.0,
		flow_visual_override: float = -1.0) -> ShaderMaterial:
	var mat = ShaderMaterial.new()
	mat.shader = WaterConfig.WATER_SHADER
	mat.set_shader_parameter("depth_map", depth_texture)
	# Lac : teinte historique, surface plutôt calme avec une dérive lente (le
	# vent anime l'eau, sans courant marqué), mousse de rive discrète mais
	# lisible, caustiques visibles sur le lit des hauts-fonds.
	var shallow = WaterConfig.SHALLOW_COLOR
	var deep = WaterConfig.DEEP_COLOR
	var foam = 0.62
	var foam_w = 0.05
	var wave_strength = 0.08
	var wave_speed = 0.8
	var flow_strength = 0.65
	var foam_scale = 1.8
	var glint = 0.9
	var caustic = 0.45
	var bed = Color(0.44, 0.48, 0.31)
	# Ciel réfléchi (dégradé) et extinction par profondeur : l'eau d'un lac est
	# plus « dense » en profondeur qu'un ruisseau peu profond. L'horizon reste
	# teinté ciel (pas blanc) : le reflet de rase est lisible sans laver la
	# surface.
	var sky = Color(0.52, 0.66, 0.76)
	var horizon = Color(0.76, 0.83, 0.87)
	var extinction = 2.2
	var depth_bias = 0.0
	# Sonde de contact (texels) : le masque du lac a 1 texel/case. Rayon réduit
	# (~0,6 texel) : le liseré de mousse reste lisible à la rive mais FIN, et
	# sa largeur en cases suit la pente locale du fond (portée bornée par la
	# profondeur dans le shader) — plus d'anneau blanc épais et uniforme.
	var shore_texels = 0.6
	var sky_reflect = 0.24
	# Réflexion ÉCRAN (screen-space) : le décor (berges, falaises) se mire
	# dans la surface avec le poids Fresnel. Lac : reflet doux (0.35) qui
	# colore la rive proche sans laver l'eau.
	var reflect_on = 1.0
	var reflect_str = 0.35
	# Réfraction ÉCRAN (screen-space) : le lit déjà rendu transparaît dans les
	# hauts-fonds, déformé par les micro-vagues. Lac : distorsion douce (0.35),
	# le fond du haut-fond se lit sans « loupe » qui tord le sable.
	var refr_on = 1.0
	var refr_str = 0.35
	# Rivière (ruban animé) : teinte un peu plus vive, mousse de contact plus
	# fine et plus marquée le long des berges, dérive pleine dans le sens du
	# courant, caustiques plus discrètes (lit plus profond et plus ombré).
	if edge_softness > 0.0:
		shallow = Color(0.24, 0.55, 0.58)
		deep = Color(0.05, 0.18, 0.30)
		foam = 0.75
		foam_w = 0.07
		wave_strength = 0.18
		wave_speed = 1.1
		flow_strength = 1.0
	# Un canal (lac polygonal) peut demander une dérive plus marquée dans SA
	# direction, sans passer par les réglages du ruban de rivière.
	if flow_strength_override >= 0.0:
		flow_strength = clampf(flow_strength_override, 0.0, 1.0)
		foam_scale = 2.4
		glint = 1.0
		caustic = 0.28
		bed = Color(0.40, 0.44, 0.30)
		sky = Color(0.58, 0.70, 0.78)
		horizon = Color(0.76, 0.83, 0.87)
		# Eau courante mince : le fond reste lisible plus longtemps (la
		# profondeur normalisée du ruban est proche de 1 partout).
		extinction = 1.6
		depth_bias = -0.28
		# Masque de rivière à 4 texels/case : rayon de 1,2 texel — liseré fin
		# (~0,2 unité monde) de chaque côté du chenal, portée bornée par la
		# profondeur locale (bandes pâles échelonnées sinon sur les bords
		# libres du ruban, surtout près des chutes).
		shore_texels = 1.2
		sky_reflect = 0.22
		# Ruban étroit entre des berges proches : reflet écran présent mais
		# discret (0.32), pour que les rives se lisent dans le chenal sans
		# laver la clarté du flux.
		reflect_str = 0.32
		# Rivière claire et agitée : distorsion du lit un peu plus marquée
		# (0.40) — le courant plisse nettement le fond du chenal.
		refr_str = 0.40
		# DÉRIVE CALME : le `flow_speed` des données reste la vitesse de courant
		# « donnée » (le test la lit telle quelle) ; c'est la dérive VISIBLE du
		# motif qui est tempérée par `flow_visual_scale` (uniform du shader,
		# posé plus bas pour les rubans de rivière).
	mat.set_shader_parameter("shallow_color", shallow)
	mat.set_shader_parameter("deep_color", deep)
	mat.set_shader_parameter("foam_color", WaterConfig.FOAM_COLOR)
	mat.set_shader_parameter("bed_color", bed)
	mat.set_shader_parameter("sky_color", sky)
	mat.set_shader_parameter("horizon_color", horizon)
	mat.set_shader_parameter("depth_extinction", extinction)
	mat.set_shader_parameter("depth_bias", depth_bias)
	mat.set_shader_parameter("night_tint", WaterConfig.NIGHT_TINT if _w._night_mode else Color.WHITE)
	mat.set_shader_parameter("base_alpha", WaterConfig.BASE_ALPHA)
	mat.set_shader_parameter("alpha_depth", WaterConfig.ALPHA_DEPTH)
	mat.set_shader_parameter("wave_strength", wave_strength)
	mat.set_shader_parameter("wave_speed", wave_speed)
	mat.set_shader_parameter("foam_strength", foam)
	mat.set_shader_parameter("foam_width", foam_w)
	mat.set_shader_parameter("foam_scale", foam_scale)
	mat.set_shader_parameter("glint_strength", glint)
	mat.set_shader_parameter("caustic_strength", caustic)
	mat.set_shader_parameter("flow_dir", flow_dir)
	mat.set_shader_parameter("flow_speed", flow_speed)
	mat.set_shader_parameter("flow_strength", flow_strength)
	# Rivières : le motif dérive DANS LE REPÈRE DU RUBAN (u en travers, v le
	# long du tracé, ramenés à l'échelle monde normalisée) → le courant suit
	# les méandres au lieu de défiler dans une direction monde fixe.
	if ribbon_flow != Vector2.ZERO:
		mat.set_shader_parameter("flow_ribbon", 1.0)
		mat.set_shader_parameter("flow_ribbon_u_scale", ribbon_flow.x)
		mat.set_shader_parameter("flow_ribbon_v_scale", ribbon_flow.y)
		# Dépendance VISUELLE calmée (le `flow_speed` des données est conservé).
		mat.set_shader_parameter("flow_visual_scale", WaterConfig.RIVER_FLOW_VISUAL_SCALE)
	else:
		# Lac / canal : dérive discrète (un canal se lit, un lac frémit à peine).
		mat.set_shader_parameter("flow_visual_scale",
			flow_visual_override if flow_visual_override >= 0.0 else WaterConfig.LAKE_FLOW_VISUAL_SCALE)
	mat.set_shader_parameter("edge_softness", edge_softness)
	# Liseré de mousse de contact (rayon de sonde en texels) et reflet de ciel.
	mat.set_shader_parameter("shore_texels", shore_texels)
	mat.set_shader_parameter("sky_reflect", sky_reflect)
	# Réflexion écran (screen-space) : activée par défaut, `reflect_on = 0`
	# rend exactement l'ancien rendu (A/B réversible) ; `reflect_str` dose le
	# mélange décor/ciel réfléchi.
	mat.set_shader_parameter("reflection_enabled", reflect_on)
	mat.set_shader_parameter("reflection_strength", reflect_str)
	# Réfraction écran (screen-space) : activée par défaut, `refr_on = 0`
	# rend exactement l'état précédent (A/B réversible) ; `refr_str` dose la
	# distorsion du lit réfracté dans les hauts-fonds.
	mat.set_shader_parameter("refraction_enabled", refr_on)
	mat.set_shader_parameter("refraction_strength", refr_str)
	# FINITIONS CS2 (A/B réversible : 0 = état exact précédent).
	# — Éclairage double du lit réfracté : ambiance/diffusion d'eau déposée
	#   sur le lit des hauts-fonds, à côté des caustiques directes.
	mat.set_shader_parameter("bed_ambient_lift", _w._bed_ambient_lift)
	# — Adoucissement des nez de ruban vus de très haut : l'alpha s'éteint sur
	#   la pointe (masque COLOR.b) quand l'empreinte écran grandit (caméra
	#   haute / carte dézoomée). Les lacs n'ont pas de pointe (edge_softness
	#   nul) : l'effet ne les touche pas.
	mat.set_shader_parameter("tip_soften_distance", _w._tip_soften_distance)
	mat.set_shader_parameter("tip_soften_lo", 0.025)
	mat.set_shader_parameter("tip_soften_hi", 0.075)
	# Taille d'un texel de profondeur (UV) : le shader sonde le masque d'eau
	# voisin pour placer la mousse de contact au VRAI bord terre/eau.
	var tex_size = depth_texture.get_size()
	mat.set_shader_parameter("depth_texel", Vector2(
		1.0 / maxf(1.0, tex_size.x), 1.0 / maxf(1.0, tex_size.y)))
	return mat
