extends Node3D
class_name MapWater3D

const WaterConfig := preload("res://scripts/maps/map_layers/water/water_config.gd")
const WATER_SHADER := WaterConfig.WATER_SHADER
const WATER_MARGIN_CELLS := WaterConfig.WATER_MARGIN_CELLS
const NO_WATER_LEVEL := WaterConfig.NO_WATER_LEVEL
const WATER_EPSILON := WaterConfig.WATER_EPSILON
const SHALLOW_COLOR := WaterConfig.SHALLOW_COLOR
const DEEP_COLOR := WaterConfig.DEEP_COLOR
const FOAM_COLOR := WaterConfig.FOAM_COLOR
const NIGHT_TINT := WaterConfig.NIGHT_TINT
const BASE_ALPHA := WaterConfig.BASE_ALPHA
const ALPHA_DEPTH := WaterConfig.ALPHA_DEPTH
const RIVER_FLOW_VISUAL_SCALE := WaterConfig.RIVER_FLOW_VISUAL_SCALE
const CANAL_FLOW_VISUAL_SCALE := WaterConfig.CANAL_FLOW_VISUAL_SCALE
const LAKE_FLOW_VISUAL_SCALE := WaterConfig.LAKE_FLOW_VISUAL_SCALE
const DUCKWEED_COLOR := WaterConfig.DUCKWEED_COLOR
const LILY_PAD_COLOR := WaterConfig.LILY_PAD_COLOR
const DUCKWEED_DENSITY := WaterConfig.DUCKWEED_DENSITY
const LILY_DENSITY := WaterConfig.LILY_DENSITY
const DUCKWEED_MAX := WaterConfig.DUCKWEED_MAX
const LILY_MAX := WaterConfig.LILY_MAX
const LILY_SHALLOW_DEPTH := WaterConfig.LILY_SHALLOW_DEPTH
const FALL_MIN_DROP := WaterConfig.FALL_MIN_DROP
const FALL_MIN_SLOPE := WaterConfig.FALL_MIN_SLOPE
const SIDE_SMOOTH_RADIUS := WaterConfig.SIDE_SMOOTH_RADIUS
const CURVE_STEP_MIN := WaterConfig.CURVE_STEP_MIN
const WATER_FALL_SHADER_PATH := WaterConfig.WATER_FALL_SHADER_PATH
const WATER_MIST_SHADER_PATH := WaterConfig.WATER_MIST_SHADER_PATH
const MIST_MAX_QUADS := WaterConfig.MIST_MAX_QUADS
const MIST_HEIGHT_MIN := WaterConfig.MIST_HEIGHT_MIN
const MIST_HEIGHT_MAX := WaterConfig.MIST_HEIGHT_MAX
const MIST_VEIL_WIDEN := WaterConfig.MIST_VEIL_WIDEN
const MIST_APRON_LEN := WaterConfig.MIST_APRON_LEN
const BED_AMBIENT_LIFT := WaterConfig.BED_AMBIENT_LIFT
const TIP_SOFTEN_DISTANCE := WaterConfig.TIP_SOFTEN_DISTANCE
const TIP_MASK_RANGE := WaterConfig.TIP_MASK_RANGE

## Plan d'eau (lac, étang, douve) de la carte 2.5D — mode `terrain3d`.
##
## Contrat de données (fourni par le document via `map_data["waterLevel"]`) :
## hauteur du plan d'eau en **cases**, dans le même repère que
## `terrainHeights`. `-1.0` (défaut) = pas d'eau ; toute valeur `>= 0` affiche
## un plan d'eau **si au moins une case de terrain est sous ce niveau** (sinon
## aucun nœud n'est rendu : une flaque au niveau du sol n'a pas de sens).
##
## Rendu : un quad horizontal qui couvre l'emprise de la carte avec une marge
## de `WATER_MARGIN_CELLS` case de chaque côté, positionné à
## `waterLevel * cell_size` en Y. Le matériau est un `ShaderMaterial` translucide
## (`water_surface.gdshader`) : ondulations animées (`TIME`), normales douces,
## bleu-vert avec profondeur, écume de rive. La profondeur est fournie par une
## texture générée ici à partir du sol visible du terrain (une case = un texel,
## R = profondeur normalisée, G = masque d'eau) : rive claire, large sombre. La
## nuit, une teinte sombre est appliquée (`night_tint`).
##
## Creusements volumétriques (Voie B, `map_data["terrainCarves"]`) : la
## profondeur et le masque G sont calculés depuis le sol visible
## (`TerrainCarveField.top_surface_at`) : l'eau n'est visible que sur les cases
## dont le sol visible est **sous** le niveau (le shader masque le reste, ex.
## sol d'une grotte sèche au-dessus du plan d'eau). Sans creusement, le sol
## visible est exactement la hauteur de case : aucun changement de rendu.
##
## Le calque est purement décoratif : aucune collision. Le moteur l'instancie et
## le retire en mode `illustrated`.

var _mesh_instance: MeshInstance3D
var _material: ShaderMaterial
var _depth_texture: ImageTexture = null
var _depth_image: Image = null
## Texture de BERGE (1 = eau, dégradé = terre mouillée) pour le shader du
## terrain : construite en même temps que les bassins.
var _shore_texture: ImageTexture = null
## CARTE D'EAU combinée (résolution carte = une case par texel) pour le shader
## du terrain : R = profondeur normalisée (0..1, max sur les bassins),
## G = masque d'eau (1 = sous l'eau), B = 0, A = 1. Construite dans le MÊME
## passage que la texture de berge (même boucle sur les images des bassins) :
## elle porte aux caustiques animées et à l'absorption par profondeur du lit.
var _water_map_texture: ImageTexture = null
var _water_level: float = NO_WATER_LEVEL
var _cell_size: float = 1.0
var _map_w: int = 0
var _map_h: int = 0
var _terrain_heights: Array = []
## Creusements volumétriques normalisés (Voie B), fournis par le moteur.
var _terrain_carves: Array = []
## Sculpture volumétrique (déplacement lissé) — le champ la combine au sol.
var _terrain_sculpt: Dictionary = {}
# --- Bassins multiples (lacs, mares, rivières, cascades) --------------------
## `map_data["waterBodies"]` normalisé : chacun a son niveau et son emprise ;
## l'eau ne remplit que les creux sous son niveau (masque du sol visible).
var _water_bodies: Array = []
## Un MeshInstance3D par bassin (matériaux et niveaux indépendants).
var _body_nodes: Array = []
## Brume de pied de cascade (finition CS2) : un MeshInstance3D par bassin de
## rivière qui porte des chutes (tous ses quads dans le MÊME maillage → un seul
## draw call par bassin). Le matériau de brume est partagé ; `_mist_enabled`
## pilote l'uniform `mist_enabled` (0 = aucune brume, rendu précédent exact).
var _mist_nodes: Array = []
var _mist_material: ShaderMaterial = null
var _mist_quad_count: int = 0
var _mist_enabled: bool = true
## Nombre de rideaux de chute construits au dernier rebuild (diagnostic/tests).
var _fall_count: int = 0
## Éclairage double du lit réfracté (finition CS2) : force de l'ambiance
## d'eau posée sur les matériaux de surface (0 = rendu précédent exact).
var _bed_ambient_lift: float = BED_AMBIENT_LIFT
## Adoucissement des nez de ruban vus de très haut (finition CS2), appliqué à
## tous les matériaux de ruban (0 = rendu précédent exact).
var _tip_soften_distance: float = TIP_SOFTEN_DISTANCE
## Champ « terre/vide » (hauteurs + creusements), construit paresseusement.
## Creusements volumétriques (Voie B) — préchargement explicite (fiable en
## headless, indépendant du cache global `class_name`).
const TerrainCarveField := preload("res://scripts/maps/terrain/terrain_carve_field.gd")
var _terrain_field: TerrainCarveField = null
var _night_mode: bool = false
var _active: bool = false
## Nombre de cases immergées (h < waterLevel) au dernier rebuild.
var _submerged_count: int = 0
## Profondeur maximale observée (en cases), pour normaliser la texture.
var _max_depth: float = 0.0
## État du dernier rebuild (pour ignorer les mises à jour sans changement).
var _has_config: bool = false
## Décor de surface : lentilles d'eau + nénuphars (MultiMesh pour la perf).
var _duckweed_mmi: MultiMeshInstance3D
var _lily_mmi: MultiMeshInstance3D
var _decor_seed: int = 1
var _decor_density: float = 1.0
var _duckweed_count: int = 0
var _lily_count: int = 0

# --- Membres de la façade (déclarés à l'origine entre deux fonctions) ------
var _disc_mesh_cache: ArrayMesh = null

# --- Modules extraits -------------------------------------------------------
const WaterCoreScript := preload("res://scripts/maps/map_layers/water/water_core.gd")
const WaterApiScript := preload("res://scripts/maps/map_layers/water/water_api.gd")
const WaterMaterialsScript := preload("res://scripts/maps/map_layers/water/water_materials.gd")
const WaterSurfaceArraysScript := preload("res://scripts/maps/map_layers/water/water_surface_arrays.gd")
const WaterDepthsScript := preload("res://scripts/maps/map_layers/water/water_depths.gd")
const WaterRiverProfileScript := preload("res://scripts/maps/map_layers/water/water_river_profile.gd")
const WaterRiverBodyScript := preload("res://scripts/maps/map_layers/water/water_river_body.gd")
const WaterLakeBodyScript := preload("res://scripts/maps/map_layers/water/water_lake_body.gd")
const WaterShoresScript := preload("res://scripts/maps/map_layers/water/water_shores.gd")
const WaterDecorScript := preload("res://scripts/maps/map_layers/water/water_decor.gd")
const WaterBodiesScript := preload("res://scripts/maps/map_layers/water/water_bodies.gd")
const WaterRiverFallsScript := preload("res://scripts/maps/map_layers/water/water_river_falls.gd")
var _core = null
var _api = null
var _materials = null
var _surface_arrays = null
var _depths = null
var _river_profile = null
var _river_body = null
var _lake_body = null
var _shores = null
var _decor = null
var _bodies = null
var _river_falls = null

func _init() -> void:
	_core = WaterCoreScript.new(self)
	_api = WaterApiScript.new(self)
	_materials = WaterMaterialsScript.new(self)
	_surface_arrays = WaterSurfaceArraysScript.new(self)
	_depths = WaterDepthsScript.new(self)
	_river_profile = WaterRiverProfileScript.new(self)
	_river_body = WaterRiverBodyScript.new(self)
	_lake_body = WaterLakeBodyScript.new(self)
	_shores = WaterShoresScript.new(self)
	_decor = WaterDecorScript.new(self)
	_bodies = WaterBodiesScript.new(self)
	_river_falls = WaterRiverFallsScript.new(self)

func _ready() -> void:
	_core._ready()
func _ensure_mesh_instance() -> void:
	_core._ensure_mesh_instance()
## Configure le plan d'eau. `water_level` est exprimé en **cases** (même repère
## que `terrain_heights`). Le plan n'est rendu que si le niveau est au-dessus
## du sentinelle `NO_WATER_LEVEL` (-1.0) et qu'au moins une case est immergée.
## qu'au moins une case de terrain est en dessous. `terrain_carves` porte les
## creusements volumétriques normalisés (Voie B) : profondeur et masque G
## suivent alors le sol visible (`TerrainCarveField`).
func configure(
	map_width: int,
	map_height: int,
	cell_size: float,
	water_level: float,
	terrain_heights: Array = [],
	night_mode: bool = false,
	decor_seed: int = 1,
	decor_density: float = 1.0,
	terrain_carves: Array = [],
	terrain_sculpt: Dictionary = {},
	water_bodies: Array = []
) -> void:
	_core.configure(map_width, map_height, cell_size, water_level, terrain_heights, night_mode, decor_seed, decor_density, terrain_carves, terrain_sculpt, water_bodies)
func clear() -> void:
	_core.clear()
func set_water_level(level: float) -> void:
	_api.set_water_level(level)
func set_terrain_heights(terrain_heights: Array) -> void:
	_api.set_terrain_heights(terrain_heights)
func set_terrain_carves(terrain_carves: Array) -> void:
	_api.set_terrain_carves(terrain_carves)
func set_water_bodies(water_bodies: Array) -> void:
	_api.set_water_bodies(water_bodies)
func set_night_mode(on: bool) -> void:
	_api.set_night_mode(on)
func get_water_level() -> float:
	return _api.get_water_level()
func is_active() -> bool:
	return _api.is_active()
func get_surface_y() -> float:
	return _api.get_surface_y()
func get_map_size() -> Vector2i:
	return _api.get_map_size()
func get_water_extent() -> Vector2:
	return _api.get_water_extent()
func get_submerged_cell_count() -> int:
	return _api.get_submerged_cell_count()
func get_max_depth() -> float:
	return _api.get_max_depth()
func get_cell_height(cx: int, cy: int) -> float:
	return _api.get_cell_height(cx, cy)
func get_cell_top_surface(cx: int, cy: int) -> float:
	return _api.get_cell_top_surface(cx, cy)
func _ensure_terrain_field() -> TerrainCarveField:
	return _depths._ensure_terrain_field()
func is_cell_submerged(cx: int, cy: int) -> bool:
	return _api.is_cell_submerged(cx, cy)
func get_depth_texture() -> ImageTexture:
	return _api.get_depth_texture()
func get_depth_image() -> Image:
	return _api.get_depth_image()
func get_water_material() -> ShaderMaterial:
	return _api.get_water_material()
func _rebuild() -> void:
	_core._rebuild()
func _deactivate() -> void:
	_core._deactivate()
func _build_plane_mesh() -> ArrayMesh:
	return _core._build_plane_mesh()
func _build_depth_texture(max_depth: float) -> void:
	_shores._build_depth_texture(max_depth)
func _build_material() -> void:
	_materials._build_material()
func get_body_count() -> int:
	return _api.get_body_count()
func _clear_body_nodes() -> void:
	_bodies._clear_body_nodes()
func _add_body_node(mesh: ArrayMesh, mat: Material) -> MeshInstance3D:
	return _bodies._add_body_node(mesh, mat)
func _clear_mist_nodes() -> void:
	_bodies._clear_mist_nodes()
func _add_mist_node(mesh: ArrayMesh) -> void:
	_bodies._add_mist_node(mesh)
func set_mist_enabled(on: bool) -> void:
	_api.set_mist_enabled(on)
func is_mist_enabled() -> bool:
	return _api.is_mist_enabled()
func get_mist_count() -> int:
	return _api.get_mist_count()
func get_mist_quad_count() -> int:
	return _api.get_mist_quad_count()
func get_mist_material() -> ShaderMaterial:
	return _api.get_mist_material()
func get_fall_count() -> int:
	return _api.get_fall_count()
func set_bed_ambient_lift(amount: float) -> void:
	_api.set_bed_ambient_lift(amount)
func get_bed_ambient_lift() -> float:
	return _api.get_bed_ambient_lift()
func set_tip_soften(amount: float) -> void:
	_api.set_tip_soften(amount)
func get_tip_soften() -> float:
	return _api.get_tip_soften()
func _surface_materials() -> Array:
	return _materials._surface_materials()
func _rebuild_bodies() -> void:
	_bodies._rebuild_bodies()
func _build_shore_texture(images: Array, footprints: Array = []) -> void:
	_shores._build_shore_texture(images, footprints)
func get_shore_texture() -> ImageTexture:
	return _api.get_shore_texture()
func get_water_map_texture() -> ImageTexture:
	return _api.get_water_map_texture()
func _build_lake_body(body: Dictionary) -> Dictionary:
	return _lake_body._build_lake_body(body)
func _build_river_body(body: Dictionary) -> Dictionary:
	return _river_body._build_river_body(body)
func _terrain_top_at(x: float, z: float) -> float:
	return _depths._terrain_top_at(x, z)
func _visible_ground_at(x: float, z: float) -> float:
	return _depths._visible_ground_at(x, z)
func _subdivide_curvature(dense: Array, widths: PackedFloat32Array) -> Dictionary:
	return _river_profile._subdivide_curvature(dense, widths)
func _path_side(dense: Array, i: int, width: float) -> Vector2:
	return _river_profile._path_side(dense, i, width)
func _visibility_fades(centers: Array, sides: Array) -> Array:
	return _river_profile._visibility_fades(centers, sides)
func _empty_surface_arrays() -> Dictionary:
	return _surface_arrays._empty_surface_arrays()
func _append_quad(s: Dictionary, centers: Array, sides: Array, uvs: Array,
		normal: Vector3, cell: float, inv_w: float, inv_h: float,
		fades: Array = [1.0, 1.0, 1.0, 1.0],
		foam_fades: Array = [],
		tip_fades: Array = []) -> void:
	_surface_arrays._append_quad(s, centers, sides, uvs, normal, cell, inv_w, inv_h, fades, foam_fades, tip_fades)
func _finish_surface_arrays(s: Dictionary) -> Array:
	return _surface_arrays._finish_surface_arrays(s)
func _make_fall_material() -> ShaderMaterial:
	return _materials._make_fall_material()
func _make_mist_material() -> ShaderMaterial:
	return _materials._make_mist_material()
func _empty_mist_surface() -> Dictionary:
	return _surface_arrays._empty_mist_surface()
func _append_mist_quad(s: Dictionary, corners: Array, normal: Vector3,
		cell: float) -> void:
	_surface_arrays._append_mist_quad(s, corners, normal, cell)
func _finish_mist_surface(s: Dictionary) -> ArrayMesh:
	return _surface_arrays._finish_mist_surface(s)
func _lowest_point(pts: Array) -> float:
	return _depths._lowest_point(pts)
func _make_poly_footprint(poly: PackedVector2Array, level: float) -> Image:
	return _depths._make_poly_footprint(poly, level)
func _make_river_footprint(dense: Array, widths: PackedFloat32Array) -> Image:
	return _depths._make_river_footprint(dense, widths)
func _make_body_depth(level: float, max_depth: float,
		poly: PackedVector2Array = PackedVector2Array()) -> Dictionary:
	return _depths._make_body_depth(level, max_depth, poly)
func _make_river_depth(dense: Array, width: float) -> Dictionary:
	return _depths._make_river_depth(dense, width)
func _make_body_material(depth_texture: ImageTexture,
		flow_dir: Vector2, flow_speed: float,
		edge_softness: float = 0.0,
		ribbon_flow: Vector2 = Vector2.ZERO,
		flow_strength_override: float = -1.0,
		flow_visual_override: float = -1.0) -> ShaderMaterial:
	return _materials._make_body_material(depth_texture, flow_dir, flow_speed, edge_softness, ribbon_flow, flow_strength_override, flow_visual_override)
func _build_polygon_water_mesh(poly: PackedVector2Array, y_world: float) -> ArrayMesh:
	return _lake_body._build_polygon_water_mesh(poly, y_world)
func _triangulate_polygon(poly: PackedVector2Array) -> PackedInt32Array:
	return _lake_body._triangulate_polygon(poly)
func _is_ear(poly: PackedVector2Array, idx: PackedInt32Array,
		i0: int, i1: int, i2: int, area2: float) -> bool:
	return _lake_body._is_ear(poly, idx, i0, i1, i2, area2)
func _point_in_poly(point: Vector2, poly: PackedVector2Array) -> bool:
	return _lake_body._point_in_poly(point, poly)
func _ensure_decor() -> void:
	_decor._ensure_decor()
func _clear_decor() -> void:
	_decor._clear_decor()
func get_duckweed_count() -> int:
	return _api.get_duckweed_count()
func get_lily_count() -> int:
	return _api.get_lily_count()
func _rebuild_decor() -> void:
	_decor._rebuild_decor()
func _set_multimesh(mmi: MultiMeshInstance3D, transforms: Array[Transform3D], color: Color) -> void:
	_decor._set_multimesh(mmi, transforms, color)
func _disc_mesh() -> ArrayMesh:
	return _decor._disc_mesh()
func _hash01(x: int, y: int, seed: int) -> float:
	return _decor._hash01(x, y, seed)
func _arrays_equal(a: Array, b: Array) -> bool:
	return _api._arrays_equal(a, b)
func _carves_equal(a: Array, b: Array) -> bool:
	return _api._carves_equal(a, b)

## Repérage des cascades d'un tracé de rivière (module `water_river_falls`).
func _detect_river_falls(dense: Array, water_depth: float) -> Dictionary:
	return _river_falls.detect_falls(dense, water_depth)

## Masques de pointe (alpha/extinction) d'un tracé de rivière.
func _river_tip_masks(dense: Array) -> Dictionary:
	return _river_falls.tip_masks(dense)

## Mousse de rive par sommet du ruban (module `water_river_profile`).
func _shore_gate(centers: Array, sides: Array) -> Array:
	return _river_profile.shore_gate(centers, sides)
