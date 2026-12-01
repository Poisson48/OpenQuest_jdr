extends RefCounted

## Application de la configuration du sol — extrait de `map_ground_3d.gd`
## (V2, round 8).
##
## Responsabilites : `configure` (API publique conservee via wrapper), application
## de la configuration (terrain3d ou illustre : maillage, materiaux, falaise,
## socle, creusements), creation de l'instance de maillage et extension de la
## carte. Orchestration pure : geometrie et materiaux vivent dans les modules
## dedies ; corps deplace tel quel (aucun changement de rendu).

const GroundConstants := preload("res://scripts/maps/map_layers/ground/ground_constants.gd")
const GROUND_MODE_TERRAIN3D := GroundConstants.GROUND_MODE_TERRAIN3D
const TerrainCarveField := GroundConstants.TerrainCarveField
const TerrainCarveChunks := GroundConstants.TerrainCarveChunks

## Sol proprietaire (MapGround3D) — non type pour eviter le cycle de preload.
var _g

func setup(ground) -> void:
	_g = ground

func _ensure_mesh_instance() -> void:
	if _g._mesh_instance != null and is_instance_valid(_g._mesh_instance):
		return
	_g._mesh_instance = MeshInstance3D.new()
	_g.add_child(_g._mesh_instance)
	_g._ensure_cliff_instance()
	_g._ensure_slab_instance()

func configure(
	texture: Texture2D,
	map_width: int,
	map_height: int,
	cell_size: float,
	unshaded: bool = false,
	night_texture: Texture2D = null,
	night_mode: bool = false,
	light_sources: Array = [],
	light_revealed: Array = [],
	night_ambient: float = 0.22,
	terrain_heights: Array = [],
	ground_mode: String = "",
	terrain_materials: Array = [],
	terrain_detail: int = 1,
	terrain_carves: Array = [],
	terrain_sculpt: Dictionary = {}
) -> void:
	_g._ensure_modules()
	_g._cfg = {
		"texture": texture,
		"map_width": map_width,
		"map_height": map_height,
		"cell_size": cell_size,
		"unshaded": unshaded,
		"night_texture": night_texture,
		"night_mode": night_mode,
		"light_sources": light_sources,
		"light_revealed": light_revealed,
		"night_ambient": night_ambient,
		"terrain_heights": terrain_heights,
		"ground_mode": ground_mode,
		"terrain_materials": terrain_materials,
		"terrain_detail": terrain_detail,
		"terrain_carves": terrain_carves,
		"terrain_sculpt": terrain_sculpt,
	}
	_apply_config()

func _apply_config() -> void:
	if _g._cfg.is_empty():
		return
	_ensure_mesh_instance()
	_g._ensure_cliff_instance()
	var texture: Texture2D = _g._cfg.get("texture")
	var night_texture: Texture2D = _g._cfg.get("night_texture")
	var map_width: int = int(_g._cfg.get("map_width", 1))
	var map_height: int = int(_g._cfg.get("map_height", 1))
	var cell_size: float = float(_g._cfg.get("cell_size", 1.0))
	var unshaded: bool = bool(_g._cfg.get("unshaded", false))
	var night_mode: bool = bool(_g._cfg.get("night_mode", false))
	_g._ground_mode = _g._normalize_ground_mode(str(_g._cfg.get("ground_mode", "")))
	_g._terrain_w = maxi(0, map_width)
	_g._terrain_h = maxi(0, map_height)
	var raw_heights = _g._cfg.get("terrain_heights", [])
	# Le document édite son tableau en place. Garder un instantané permet de
	# détecter ces changements, y compris quand une édition est annulée.
	_g._terrain_heights = (raw_heights as Array).duplicate() if raw_heights is Array else []
	_g._terrain_detail = clampi(int(_g._cfg.get("terrain_detail", 1)), 1, 4)
	_g._night_mode_enabled = night_mode
	_g._night_active = false

	if _g._ground_mode == GROUND_MODE_TERRAIN3D:
		# Terrain 3D : extent = grille de cases (width × height), cases carrées.
		_g._extent = Vector2(float(_g._terrain_w) * cell_size, float(_g._terrain_h) * cell_size)
		_g._compute_terrain_bounds()
		_g._terrain_materials = _g._normalize_materials(_g._cfg.get("terrain_materials", []))
		_g._splat_active = _g._compute_splat_active()
		# Creusements volumétriques : champ terre/vide + clusters MC à jour.
		_g._terrain_carves = TerrainCarveField.normalize_carves(_g._cfg.get("terrain_carves", []))
		_g._terrain_sculpt = _g._cfg.get("terrain_sculpt", {}) \
			if _g._cfg.get("terrain_sculpt") is Dictionary else {}
		_g._carve_field = TerrainCarveField.new(
			_g._terrain_heights, _g._terrain_w, _g._terrain_h, _g._terrain_carves, _g._terrain_sculpt)
		var sculpt_regions: Array = _g._carve_field.sculpt_regions()
		_g._carve_clusters = [] if _g._terrain_carves.is_empty() and sculpt_regions.is_empty() \
			else TerrainCarveChunks.compute_clusters(_g._terrain_carves, sculpt_regions)
		_g._mesh_instance.mesh = _g._make_terrain_mesh(cell_size)
		_g._mesh_instance.position = Vector3.ZERO
		_g._mesh_instance.rotation_degrees = Vector3.ZERO
		if _g._splat_active:
			_g._update_splat_texture()
		_g._apply_terrain_material(night_mode)
		# Ancrage des objets : si des empreintes ont déjà été fournies pour une
		# autre config, on les recuit à la taille courante.
		if not _g._object_ao_stamps.is_empty():
			_g._rebuild_object_occlusion()
		_g._mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if not _g._splat_active:
			_g._splat_texture = null
			_g._splat_image = null
			_g._splat2_texture = null
			_g._splat2_image = null
		_g._rebuild_carve_meshes(cell_size)
		_g._rebuild_cliff(cell_size, night_mode)
		return

	# Mode illustré (legacy) : quad plat, ratio du PNG, aucune déformation.
	_g._clear_carve_meshes()
	_g._terrain_carves = []
	_g._carve_field = null
	_g._carve_clusters = []
	_g._clear_cliff()
	_g._splat_active = false
	_g._splat_texture = null
	_g._splat_image = null
	_g._splat2_texture = null
	_g._splat2_image = null
	_g._terrain_materials = []
	var w = float(map_width) * cell_size
	var h = float(map_height) * cell_size
	# Le quad a le même ratio que le PNG : l'illustration n'est ni croppée ni étirée.
	var aspect_tex: Texture2D = texture if texture != null else night_texture
	if aspect_tex != null and aspect_tex.get_height() > 0:
		var img_aspect = float(aspect_tex.get_width()) / float(aspect_tex.get_height())
		if img_aspect > 0.01:
			h = w / img_aspect
	_g._extent = Vector2(w, h)
	_g._mesh_instance.mesh = _g._make_ground_quad(w, h)
	_g._mesh_instance.position = Vector3.ZERO
	_g._mesh_instance.rotation_degrees = Vector3.ZERO

	_g._night_active = night_mode and texture != null and night_texture != null
	if _g._night_active:
		_g._apply_night_material(
			texture, night_texture, map_width, map_height,
			_g._cfg.get("light_sources", []), _g._cfg.get("light_revealed", []),
			float(_g._cfg.get("night_ambient", 0.22))
		)
	else:
		_g._apply_day_material(texture if texture != null else night_texture, unshaded)

	_g._mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if (unshaded or _g._night_active) else GeometryInstance3D.SHADOW_CASTING_SETTING_ON

func get_map_extent() -> Vector2:
	return _g._extent
