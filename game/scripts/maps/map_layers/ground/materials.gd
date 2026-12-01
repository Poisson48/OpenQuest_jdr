extends RefCounted

## Materiaux et splats du sol — extrait de `map_ground_3d.gd` (V2, round 8).
##
## Responsabilites : mode de sol (terrain3d/illustre), matieres et textures de
## splat, materiau jour/nuit, uniformes de finitions CS2, ancrage des objets (AO
## de contact) et application des textures de berge/eau. Corps deplace tel quel :
## aucun changement de rendu (parite verifiee par les tests de materiaux/strates).

const GroundConstants := preload("res://scripts/maps/map_layers/ground/ground_constants.gd")
const GROUND_MODE_ILLUSTRATED := GroundConstants.GROUND_MODE_ILLUSTRATED
const GROUND_MODE_TERRAIN3D := GroundConstants.GROUND_MODE_TERRAIN3D
const MATERIAL_DIRT := GroundConstants.MATERIAL_DIRT
const MATERIAL_GRASS := GroundConstants.MATERIAL_GRASS
const MATERIAL_SAND := GroundConstants.MATERIAL_SAND
const MATERIAL_SNOW := GroundConstants.MATERIAL_SNOW
const MATERIAL_STONE := GroundConstants.MATERIAL_STONE
const NIGHT_SHADER := GroundConstants.NIGHT_SHADER
const TERRAIN_AUTO_MATERIAL_STRENGTH := GroundConstants.TERRAIN_AUTO_MATERIAL_STRENGTH
const TERRAIN_CAVITY_BAKE := GroundConstants.TERRAIN_CAVITY_BAKE
const TERRAIN_DETAIL_STRENGTH := GroundConstants.TERRAIN_DETAIL_STRENGTH
const TERRAIN_NIGHT_TINT := GroundConstants.TERRAIN_NIGHT_TINT
const TERRAIN_SPLAT_SHADER := GroundConstants.TERRAIN_SPLAT_SHADER
const TERRAIN_TEXTURE_DIR := GroundConstants.TERRAIN_TEXTURE_DIR
const TERRAIN_TILE_CELLS := GroundConstants.TERRAIN_TILE_CELLS

## Sol proprietaire (MapGround3D) — non type pour eviter le cycle de preload.
var _g

func setup(ground) -> void:
	_g = ground

func set_terrain_materials(materials: Array) -> void:
	_g._cfg["terrain_materials"] = materials if materials is Array else []
	if not _g._cfg.has("map_width"):
		return
	if not is_terrain3d():
		# Mode illustré : les matières ne sont pas rendues.
		_g._terrain_materials = []
		return
	var next = _normalize_materials(_g._cfg["terrain_materials"])
	var next_active = _compute_splat_active_for(next)
	if next_active != _g._splat_active:
		# Bascule shader ↔ matériau de repli : le maillage doit être reconstruit
		# (les couleurs de sommet changent : palette ou ombrage neutre).
		_g._apply_config()
		return
	if _arrays_equal(_g._terrain_materials, next):
		return
	_g._terrain_materials = next
	if _g._splat_active:
		_update_splat_texture()
		var mat = _g._mesh_instance.material_override
		if mat is ShaderMaterial:
			(mat as ShaderMaterial).set_shader_parameter("splat_tex", _g._splat_texture)
			(mat as ShaderMaterial).set_shader_parameter("splat2_tex", _g._splat2_texture)

func is_splat_active() -> bool:
	return _g._splat_active

func get_terrain_materials() -> Array:
	return _g._terrain_materials.duplicate()

func get_splat_texture() -> ImageTexture:
	return _g._splat_texture

func get_splat_image() -> Image:
	return _g._splat_image

func get_splat2_texture() -> ImageTexture:
	return _g._splat2_texture

func get_splat2_image() -> Image:
	return _g._splat2_image

func set_ground_mode(mode: String) -> void:
	_g._cfg["ground_mode"] = _normalize_ground_mode(mode)
	if _g._cfg.has("map_width"):
		_g._apply_config()

func _normalize_ground_mode(mode: String) -> String:
	var m = mode.strip_edges().to_lower()
	if m == GROUND_MODE_TERRAIN3D or m == GROUND_MODE_ILLUSTRATED:
		return m
	# Appel historique sans mode : on garde le sol illustré (compatibilité).
	return GROUND_MODE_ILLUSTRATED

func get_ground_mode() -> String:
	return _g._ground_mode

func is_terrain3d() -> bool:
	return _g._ground_mode == GROUND_MODE_TERRAIN3D

func is_night_mode_enabled() -> bool:
	return _g._night_mode_enabled

func is_night_active() -> bool:
	return _g._night_active

func _apply_day_material(texture: Texture2D, unshaded: bool) -> void:
	var mat = StandardMaterial3D.new()
	mat.albedo_texture = texture
	mat.albedo_color = Color.WHITE
	mat.roughness = 0.92
	mat.metallic = 0.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	mat.texture_repeat = false
	if unshaded:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_g._mesh_instance.material_override = mat

func set_shore_texture(tex: Texture2D) -> void:
	_g._shore_texture = tex
	if _g._mesh_instance == null:
		return
	var mat = _g._mesh_instance.material_override
	if mat is ShaderMaterial:
		(mat as ShaderMaterial).set_shader_parameter("shore_tex", tex)
		(mat as ShaderMaterial).set_shader_parameter(
			"shore_enabled", 1.0 if tex != null else 0.0)

func set_water_map_texture(tex: Texture2D) -> void:
	_g._water_map_texture = tex
	if _g._mesh_instance == null:
		return
	var mat = _g._mesh_instance.material_override
	if mat is ShaderMaterial:
		(mat as ShaderMaterial).set_shader_parameter("water_map", tex)
		(mat as ShaderMaterial).set_shader_parameter(
			"water_map_enabled", 1.0 if tex != null else 0.0)

func _set_terrain_uniform(param: String, value) -> void:
	if _g._mesh_instance == null:
		return
	var mat = _g._mesh_instance.material_override
	if mat is ShaderMaterial:
		(mat as ShaderMaterial).set_shader_parameter(param, value)

func _apply_terrain_material(night_mode: bool) -> void:
	var cell_size = float(_g._cfg.get("cell_size", 1.0))
	if _g._splat_active:
		var shader_mat = ShaderMaterial.new()
		shader_mat.shader = TERRAIN_SPLAT_SHADER
		shader_mat.set_shader_parameter("grass_tex", _g._terrain_textures.get("grass"))
		shader_mat.set_shader_parameter("dirt_tex", _g._terrain_textures.get("dirt"))
		shader_mat.set_shader_parameter("stone_tex", _g._terrain_textures.get("stone"))
		shader_mat.set_shader_parameter("cliff_tex", _g._terrain_textures.get("cliff", _g._terrain_textures.get("stone")))
		shader_mat.set_shader_parameter("snow_tex", _g._terrain_textures.get("snow"))
		shader_mat.set_shader_parameter("sand_tex", _g._terrain_textures.get("sand"))
		shader_mat.set_shader_parameter("splat_tex", _g._splat_texture)
		shader_mat.set_shader_parameter("splat2_tex", _g._splat2_texture)
		shader_mat.set_shader_parameter(
			"albedo_tint", TERRAIN_NIGHT_TINT if night_mode else Color.WHITE
		)
		shader_mat.set_shader_parameter("vertex_color_strength", 1.0)
		# Mélange des splats légèrement resserré : les frontières peintes
		# restent douces mais ne forment plus de zone mitoyenne étendue
		# (moins de « dents » sombres là où deux matières se croisent).
		shader_mat.set_shader_parameter("blend_sharpness", 1.15)
		# Repère de la projection triplanaire : une répétition de texture vaut
		# TERRAIN_TILE_CELLS cases, exprimée en unités monde pour que le
		# terrain et les clusters de creusement partagent le même alignement.
		shader_mat.set_shader_parameter(
			"tile_world_size", cell_size * TERRAIN_TILE_CELLS)
		# Micro-détail procédural : grain fin qui casse la répétition des textures
		# (visible au plus près sur les 1024 px).
		shader_mat.set_shader_parameter("detail_strength", TERRAIN_DETAIL_STRENGTH)
		# Triplanar net (méthode CS2) : fenêtre de fondu décalée vers les
		# PAROIS pour que les pentes intermédiaires (flancs ≈ 30-55°) restent
		# en projection XZ — non déformée, à la bonne échelle — au lieu de
		# mélanger deux projections éloignées (le « dédoublement de motif » en
		# traînées). À plat, rendu historique strictement conservé.
		shader_mat.set_shader_parameter("triplanar_lo", 0.55)
		shader_mat.set_shader_parameter("triplanar_hi", 0.75)
		# Frontières de splats peints légèrement bruitées (bords organiques).
		shader_mat.set_shader_parameter("splat_edge_noise", 0.6)
		# AUTO-MATÉRIAU (méthode CS2) : bornes d'altitude en unités monde pour
		# que le shader place la roche sur les pentes, la terre sur les
		# contreforts et la neige sur les sommets des zones non peintes.
		shader_mat.set_shader_parameter(
			"terrain_min_height", _g._terrain_min * cell_size)
		shader_mat.set_shader_parameter(
			"terrain_max_height", _g._terrain_max * cell_size)
		shader_mat.set_shader_parameter(
			"auto_material_strength", TERRAIN_AUTO_MATERIAL_STRENGTH)
		# PORTE DE RELIEF ABSOLU de l'auto-matériau : une carte de ville quasi
		# plate (buttes de bord) ne reçoit ni neige ni terre automatiques.
		# `_g._auto_min_relief = 0` → comportement historique exact (A/B).
		shader_mat.set_shader_parameter("auto_min_relief", _g._auto_min_relief)
		# AO DE CUVETTES Cuite (méthode CS2) : les vertex colors portent
		# l'occlusion par sommet dans leur canal alpha (cuite depuis le
		# heightfield, rayon 1-2 cases) ; `cavity_bake` = 0 restitue le rendu
		# historique exact (A/B réversible).
		shader_mat.set_shader_parameter("cavity_bake", TERRAIN_CAVITY_BAKE)
		# ÉCLAIRAGE DOUBLE DU LIT (finition CS2) : ambiance/diffusion d'eau
		# ajoutée au lit des hauts-fonds (`bed_ambient_lift = 0` → rendu
		# exactement précédent, A/B réversible).
		shader_mat.set_shader_parameter("bed_ambient_lift", _g._bed_ambient_lift)
		# FINITIONS TERRAIN CS2 (A/B : 0 = rendu exactement précédent).
		# — strates géologiques obliques sur les pentes fortes ;
		# — variation macro 3D non répétitive de la teinte ;
		# — transition neige/roche/herbe adoucie + neige des creux ;
		# — ancrage des objets par AO de contact (texture cuite, si fournie).
		shader_mat.set_shader_parameter("cliff_strata", _g._cliff_strata)
		shader_mat.set_shader_parameter("macro_variation", _g._macro_variation)
		shader_mat.set_shader_parameter("snow_transition", _g._snow_transition)
		shader_mat.set_shader_parameter("terrain_object_ao", _g._terrain_object_ao)
		shader_mat.set_shader_parameter("object_ao_enabled",
			1.0 if _g._object_ao_texture != null else 0.0)
		if _g._object_ao_texture != null:
			shader_mat.set_shader_parameter("object_ao_tex", _g._object_ao_texture)
		if _g._shore_texture != null:
			shader_mat.set_shader_parameter("shore_tex", _g._shore_texture)
			shader_mat.set_shader_parameter("shore_enabled", 1.0)
		if _g._water_map_texture != null:
			shader_mat.set_shader_parameter("water_map", _g._water_map_texture)
			shader_mat.set_shader_parameter("water_map_enabled", 1.0)
		_g._mesh_instance.material_override = shader_mat
		return
	var mat = StandardMaterial3D.new()
	mat.albedo_color = TERRAIN_NIGHT_TINT if night_mode else Color.WHITE
	mat.roughness = 1.0
	mat.metallic = 0.0
	mat.metallic_specular = 0.1
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var detail = _load_terrain_detail_texture()
	if detail != null:
		mat.albedo_texture = detail
		mat.texture_repeat = true
	_g._mesh_instance.material_override = mat

func _load_terrain_detail_texture() -> Texture2D:
	var path = "res://assets/terrain/grass.png"
	if not (ResourceLoader.exists(path) or FileAccess.file_exists(ProjectSettings.globalize_path(path))):
		return null
	var res = load(path) if ResourceLoader.exists(path) else null
	if res is Texture2D:
		return res
	return null

# ---------------------------------------------------------------------------
# Matières du sol (splat herbe / terre / pierre)
# ---------------------------------------------------------------------------

func _normalize_materials(raw: Variant) -> Array:
	var materials: Array = []
	if _g._terrain_w <= 0 or _g._terrain_h <= 0:
		return materials
	var expected: int = _g._terrain_w * _g._terrain_h
	if not (raw is Array) or (raw as Array).size() != expected:
		return materials
	materials.resize(expected)
	for i in range(expected):
		materials[i] = clampi(int((raw as Array)[i]), MATERIAL_GRASS, MATERIAL_SAND)
	return materials

func _compute_splat_active_for(materials: Array) -> bool:
	if not is_terrain3d() or _g._terrain_w <= 0 or _g._terrain_h <= 0:
		return false
	if materials.size() != _g._terrain_w * _g._terrain_h:
		return false
	return _ensure_terrain_textures()

func _compute_splat_active() -> bool:
	return _compute_splat_active_for(_g._terrain_materials)

func _ensure_terrain_textures() -> bool:
	for name in ["grass", "dirt", "stone", "snow", "sand"]:
		if not _g._terrain_textures.has(name):
			_g._terrain_textures[name] = _load_terrain_texture(name)
		if _g._terrain_textures[name] == null:
			return false
	# Matière « terre de chemin » générée par IA : utilisée si elle est livrée.
	if not _g._terrain_textures.has("dirt_ai"):
		_g._terrain_textures["dirt_ai"] = _load_terrain_texture("dirt_ai")
	if _g._terrain_textures["dirt_ai"] != null:
		_g._terrain_textures["dirt"] = _g._terrain_textures["dirt_ai"]
	# La roche de falaise est un enrichissement visuel, pas une dépendance : en
	# cas de projet ancien ou d'asset absent, on garde la pierre existante.
	if not _g._terrain_textures.has("cliff"):
		_g._terrain_textures["cliff"] = _load_terrain_texture("cliff")
	if _g._terrain_textures["cliff"] == null:
		_g._terrain_textures["cliff"] = _g._terrain_textures.get("stone")
	return true

func _load_terrain_texture(texture_name: String) -> Texture2D:
	var path = TERRAIN_TEXTURE_DIR + texture_name + ".png"
	var abs_path = ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path):
		var img = Image.new()
		if img.load(abs_path) == OK:
			img.convert(Image.FORMAT_RGBA8)
			img.generate_mipmaps()
			return ImageTexture.create_from_image(img)
	if ResourceLoader.exists(path):
		var res = load(path)
		if res is Texture2D:
			return res
	push_warning("[MapGround3D] texture de matière manquante : %s" % path)
	return null

func _update_splat_texture() -> void:
	if not _g._splat_active or _g._terrain_w <= 0 or _g._terrain_h <= 0:
		return
	var img1 = Image.create(_g._terrain_w, _g._terrain_h, false, Image.FORMAT_RGBA8)
	var img2 = Image.create(_g._terrain_w, _g._terrain_h, false, Image.FORMAT_RGBA8)
	for y in range(_g._terrain_h):
		for x in range(_g._terrain_w):
			var idx = y * _g._terrain_w + x
			var material = MATERIAL_GRASS
			if idx >= 0 and idx < _g._terrain_materials.size():
				material = int(_g._terrain_materials[idx])
			img1.set_pixel(x, y, _material_splat_color(material))
			img2.set_pixel(x, y, _material_splat2_color(material))
	_g._splat_image = img1
	_g._splat2_image = img2
	if _g._splat_texture == null \
			or _g._splat_texture.get_width() != _g._terrain_w \
			or _g._splat_texture.get_height() != _g._terrain_h:
		_g._splat_texture = ImageTexture.create_from_image(img1)
	else:
		_g._splat_texture.update(img1)
	if _g._splat2_texture == null \
			or _g._splat2_texture.get_width() != _g._terrain_w \
			or _g._splat2_texture.get_height() != _g._terrain_h:
		_g._splat2_texture = ImageTexture.create_from_image(img2)
	else:
		_g._splat2_texture.update(img2)

func _material_splat_color(material: int) -> Color:
	match material:
		MATERIAL_DIRT:
			return Color(0.0, 1.0, 0.0, 1.0)
		MATERIAL_STONE:
			return Color(0.0, 0.0, 1.0, 1.0)
		MATERIAL_SNOW, MATERIAL_SAND:
			# Neige/sable : aucun poids dans le splat 1 (tout est dans le splat 2).
			return Color(0.0, 0.0, 0.0, 1.0)
		_:
			return Color(1.0, 0.0, 0.0, 1.0)

func _material_splat2_color(material: int) -> Color:
	match material:
		MATERIAL_SNOW:
			return Color(1.0, 0.0, 0.0, 1.0)
		MATERIAL_SAND:
			return Color(0.0, 1.0, 0.0, 1.0)
		_:
			return Color(0.0, 0.0, 0.0, 1.0)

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

func _apply_night_material(
	day_tex: Texture2D,
	night_tex: Texture2D,
	map_width: int,
	map_height: int,
	light_sources: Array,
	light_revealed: Array,
	night_ambient: float
) -> void:
	var mat = ShaderMaterial.new()
	mat.shader = NIGHT_SHADER
	mat.set_shader_parameter("day_tex", day_tex)
	mat.set_shader_parameter("night_tex", night_tex)
	mat.set_shader_parameter("night_ambient", clampf(night_ambient, 0.05, 1.0))
	mat.set_shader_parameter("reveal_gamma", 1.15)
	mat.set_shader_parameter(
		"light_mask",
		_g._build_light_mask(map_width, map_height, light_sources, light_revealed)
	)
	_g._mesh_instance.material_override = mat
