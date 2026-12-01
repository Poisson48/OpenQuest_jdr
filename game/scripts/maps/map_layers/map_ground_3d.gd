extends Node3D
class_name MapGround3D

## Sol de la carte 2.5D — façade mince (V2, round 8).
##
## Deux modes : **`terrain3d`** (heightfield reel + splats + jupe de falaise
## ou socle de diorama) et **`illustrated`** (quad texture + nuit). La façade
## porte l'ETAT (hauteurs, matieres, splats, creusements, instances) et des
## wrappers d'une ligne vers les modules `ground/` : mesh_builder (quad,
## heightfield, couleurs, AO de cavite, masque de nuit), materials (modes,
## splats, materiau jour/nuit), finitions (uniformes CS2 + AO de contact),
## cliff_skirt, slabs, clusters (Marching Cubes), heights_sync (synchro
## hauteurs/creusements/sculpture), ground_config (configure/application) et
## ground_constants (source unique des constantes). Aucune formule locale :
## l'echantillonnage passe par `TerrainSampler` ; geometrie identique a
## l'implementation historique (parite verifiee).

const GroundConstants := preload("res://scripts/maps/map_layers/ground/ground_constants.gd")
const GroundConfigScript := preload("res://scripts/maps/map_layers/ground/ground_config.gd")
const GroundHeightsSyncScript := preload("res://scripts/maps/map_layers/ground/heights_sync.gd")
const GroundClustersScript := preload("res://scripts/maps/map_layers/ground/clusters.gd")
const GroundSlabsScript := preload("res://scripts/maps/map_layers/ground/slabs.gd")
const GroundCliffSkirtScript := preload("res://scripts/maps/map_layers/ground/cliff_skirt.gd")
const GroundFinitionsScript := preload("res://scripts/maps/map_layers/ground/finitions.gd")
const GroundMaterialsScript := preload("res://scripts/maps/map_layers/ground/materials.gd")
const GroundMeshBuilderScript := preload("res://scripts/maps/map_layers/ground/mesh_builder.gd")
## Aliases des constantes encore lues ici (initialiseurs d'etat) ou par les
## tests/probes ; les modules lisent directement `ground_constants.gd`.
const GROUND_MODE_ILLUSTRATED := GroundConstants.GROUND_MODE_ILLUSTRATED
const SLAB_BASE_DROP_CELLS := GroundConstants.SLAB_BASE_DROP_CELLS
const SLAB_STRATA := GroundConstants.SLAB_STRATA
const TERRAIN_AUTO_MIN_RELIEF := GroundConstants.TERRAIN_AUTO_MIN_RELIEF
const TERRAIN_BED_AMBIENT_LIFT := GroundConstants.TERRAIN_BED_AMBIENT_LIFT
const TERRAIN_CLIFF_STRATA := GroundConstants.TERRAIN_CLIFF_STRATA
const TERRAIN_MACRO_VARIATION := GroundConstants.TERRAIN_MACRO_VARIATION
const TERRAIN_OBJECT_AO := GroundConstants.TERRAIN_OBJECT_AO
const TERRAIN_SNOW_TRANSITION := GroundConstants.TERRAIN_SNOW_TRANSITION
const TerrainCarveField := GroundConstants.TerrainCarveField
const TerrainSampler := GroundConstants.TerrainSampler

var _mesh_instance: MeshInstance3D
var _mesh = null
var _mat = null
var _finitions = null
var _cliff = null
var _slabs = null
var _clusters = null
var _heights = null
var _config = null

## Modules de decoupe (composition `setup(self)`).

func _ensure_modules() -> void:
	if _mesh != null:
		return
	_mesh = GroundMeshBuilderScript.new()
	_mesh.setup(self)
	_mat = GroundMaterialsScript.new()
	_mat.setup(self)
	_finitions = GroundFinitionsScript.new()
	_finitions.setup(self)
	_cliff = GroundCliffSkirtScript.new()
	_cliff.setup(self)
	_slabs = GroundSlabsScript.new()
	_slabs.setup(self)
	_clusters = GroundClustersScript.new()
	_clusters.setup(self)
	_heights = GroundHeightsSyncScript.new()
	_heights.setup(self)
	_config = GroundConfigScript.new()
	_config.setup(self)
## Jupe de falaise : mesh séparé (matériau roche) construit en terrain3d.
var _cliff_instance: MeshInstance3D
var _cliff_active: bool = false
## Socle de diorama (finitions CS2) : mesh séparé + shader de socle. Il
## REMPLACE le rendu de la jupe quand `_slab_finitions` est vrai ; la jupe
## legacy reste construite (API/tests + repli A/B exact).
var _slab_instance: MeshInstance3D
var _slab_material: ShaderMaterial = null
var _slab_active: bool = false
var _slab_finitions: bool = true
var _slab_strata: float = SLAB_STRATA
var _extent: Vector2 = Vector2.ZERO
var _light_mask_tex: ImageTexture
## Shader jour/nuit actif (mode `illustrated` uniquement).
var _night_active: bool = false
## Carte en mode nuit (le terrain3d est alors teinté sombre).
var _night_mode_enabled: bool = false
## Dernier `configure` : permet de reconstruire le maillage seul quand seules
## les hauteurs changent (`set_terrain_heights`, pinceau de relief).
var _cfg: Dictionary = {}
## Mode de sol effectif (`terrain3d` ou `illustrated`).
var _ground_mode: String = GROUND_MODE_ILLUSTRATED
## Hauteurs du terrain : tableau plat, une hauteur par case, en cases.
var _terrain_heights: Array = []
var _terrain_detail: int = 1
var _terrain_w: int = 0
var _terrain_h: int = 0
## Matières du sol : tableau plat d'entiers (0 herbe, 1 terre, 2 pierre,
## 3 neige, 4 sable).
var _terrain_materials: Array = []
## Texture de splat 1 (RGBA, width × height) : R herbe, G terre, B pierre.
var _splat_texture: ImageTexture = null
## Image CPU correspondante : source fiable pour les tests/tools et les mises à
## jour successives (`ImageTexture.update` ne garantit pas la lecture inverse).
var _splat_image: Image = null
## Texture de splat 2 (RGBA) : R neige, G sable.
var _splat2_texture: ImageTexture = null
var _splat2_image: Image = null
var _splat_active: bool = false
## Texture de BERGE fournie par la couche d'eau (bande mouillée autour de
## l'eau) : teinte la terre au bord de l'eau dans le shader de matières.
var _shore_texture: Texture2D = null
## CARTE D'EAU fournie par la couche d'eau (R = profondeur normalisée,
## G = masque d'eau) : porte les caustiques animées et l'absorption par
## profondeur du lit sous l'eau dans le shader de matières.
var _water_map_texture: Texture2D = null
## Éclairage double du lit (finition CS2) : force de l'ambiance/diffusion d'eau
## ajoutée au lit sous l'eau (`bed_ambient_lift`, 0 = rendu précédent).
var _bed_ambient_lift: float = TERRAIN_BED_AMBIENT_LIFT
## Finitions terrain CS2 (A/B : 0 = rendu exactement précédent).
var _cliff_strata: float = TERRAIN_CLIFF_STRATA
var _macro_variation: float = TERRAIN_MACRO_VARIATION
var _snow_transition: float = TERRAIN_SNOW_TRANSITION
var _terrain_object_ao: float = TERRAIN_OBJECT_AO
## Porte de relief absolu de l'auto-matériau (`auto_min_relief`, unités monde).
var _auto_min_relief: float = TERRAIN_AUTO_MIN_RELIEF
## Empreintes d'objets 3D (AO de contact), en cases :
## `[{"x": case, "y": case, "radius": cases, "strength": 0..1}, ...]`.
var _object_ao_stamps: Array = []
var _object_ao_image: Image = null
var _object_ao_texture: ImageTexture = null
## Textures de matières (chargées à la demande) :
## "grass" / "dirt" / "stone" / "snow" / "sand".
var _terrain_textures: Dictionary = {}
## Bornes des hauteurs (pour la palette du terrain3d).
var _terrain_min: float = 0.0
var _terrain_max: float = 0.0
# --- Creusements volumétriques (Voie B : trous / grottes / tunnels) --------
## Primitives SDF normalisées (`map_data["terrainCarves"]`).
var _terrain_carves: Array = []
## Sculpture volumétrique (déplacement lissé, `map_data["terrainSculpt"]`).
var _terrain_sculpt: Dictionary = {}
## Champ scalaire terre/vide (heightfield + carves) partagé avec les clusters.
var _carve_field: TerrainCarveField = null
## Clusters de creusement (emprises + bornes verticales).
var _carve_clusters: Array = []
## Un MeshInstance3D par cluster, indexé par clé (emprise + membres) : les
## clusters inchangés ne sont jamais rebâtis pendant un trait de pinceau.
var _carve_cluster_nodes: Dictionary = {}
## Dernière empreinte découpée dans le heightfield (pour ne le rebâtir que si
## la découpe a changé).
var _last_cut_mask: PackedByteArray = PackedByteArray()
## Qualité d'aperçu (pendant un trait de pinceau) : résolution MC réduite,
## polie à la relâche. Voir `set_terrain_carve_preview`.
var _carve_preview: bool = false

func _ready() -> void:
	_ensure_modules()
	_ensure_mesh_instance()

func _ensure_mesh_instance() -> void:
	_config._ensure_mesh_instance()

func _ensure_cliff_instance() -> void:
	_cliff._ensure_cliff_instance()

func _ensure_slab_instance() -> void:
	_slabs._ensure_slab_instance()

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
	_config.configure(texture, map_width, map_height, cell_size, unshaded, night_texture, night_mode, light_sources, light_revealed, night_ambient, terrain_heights, ground_mode, terrain_materials, terrain_detail, terrain_carves, terrain_sculpt)

## Met à jour les hauteurs **sans recharger le fond** (retour visuel du pinceau
## de relief dans l'éditeur) : reconstruit le maillage du sol. Si les hauteurs
## n'ont pas changé (peinture de matières seule), ne fait rien : le splat est
## mis à jour séparément par `set_terrain_materials`.
func set_terrain_heights(heights: Array) -> void:
	_heights.set_terrain_heights(heights)

## Met à jour les **creusements volumétriques** (primitives SDF) de façon
## incrémentale : seuls les clusters dont l'emprise ou les membres ont changé
## sont rebâtis, et le heightfield n'est reconstruit que si la découpe des
## quads a changé. C'est ce chemin qui rend le pinceau « en direct ».
func set_terrain_carves(carves: Array, preview: bool = false) -> void:
	_heights.set_terrain_carves(carves, preview)

## Met à jour la **sculpture volumétrique** (déplacement lissé) de façon
## incrémentale : les clusters sont rebâtis (le tampon modifie le champ sans
## déplacer les emprises) et le heightfield n'est reconstruit que si la découpe
## des quads a changé.
func set_terrain_sculpt(sculpt: Dictionary, preview: bool = false,
		dirty_rect: Rect2 = Rect2()) -> void:
	_heights.set_terrain_sculpt(sculpt, preview, dirty_rect)

## Bascule la qualité d'aperçu (résolution MC réduite pendant un trait de
## pinceau). Un changement rebâtit les clusters — la relâche « polit » le
## creusement à pleine résolution.
func set_terrain_carve_preview(on: bool) -> void:
	_heights.set_terrain_carve_preview(on)

func _carve_resolution_for(cluster: Dictionary) -> int:
	return _heights._carve_resolution_for(cluster)

## Vrai si des creusements volumétriques sont actifs.
func is_carve_active() -> bool:
	return _heights.is_carve_active()

## Copie des primitives de creusement ([] si aucune).
func get_terrain_carves() -> Array:
	return _heights.get_terrain_carves()

## Nombre de clusters MC rendus (0 sans creusement) — tests / diagnostics.
func get_carve_cluster_count() -> int:
	return _heights.get_carve_cluster_count()

## Champ terre/vide courant (null sans carte terrain3d).
func get_carve_field() -> TerrainCarveField:
	return _heights.get_carve_field()

func _carves_equal(a: Array, b: Array) -> bool:
	return _heights._carves_equal(a, b)

## Met à jour les **matières du sol** sans reconstruire le viewport : met à jour
## la texture de splat (peinture fluide) et bascule le matériau seulement si
## l'activation du splat change (matières présentes/absentes, textures).
func set_terrain_materials(materials: Array) -> void:
	_mat.set_terrain_materials(materials)

## Vrai si le shader de matières (splat) est actif sur le terrain3d.
func is_splat_active() -> bool:
	return _mat.is_splat_active()

## Copie des matières du sol (vide si la carte n'en fournit pas).
func get_terrain_materials() -> Array:
	return _mat.get_terrain_materials()

## Texture de splat 1 (R herbe, G terre, B pierre) — null si inactif.
func get_splat_texture() -> ImageTexture:
	return _mat.get_splat_texture()

## Image CPU du splat 1 (toujours à jour, contrairement à `get_image()` d'une
## `ImageTexture` mise à jour) — pour les outils et les tests.
func get_splat_image() -> Image:
	return _mat.get_splat_image()

## Texture de splat 2 (R neige, G sable) — null si inactif.
func get_splat2_texture() -> ImageTexture:
	return _mat.get_splat2_texture()

## Image CPU du splat 2 (neige/sable).
func get_splat2_image() -> Image:
	return _mat.get_splat2_image()

## Change le mode de sol à chaud (le moteur recharge ensuite ses paramètres).
func set_ground_mode(mode: String) -> void:
	_mat.set_ground_mode(mode)

func _normalize_ground_mode(mode: String) -> String:
	return _mat._normalize_ground_mode(mode)

func get_ground_mode() -> String:
	return _mat.get_ground_mode()

func is_terrain3d() -> bool:
	return _mat.is_terrain3d()

## Vrai si le sol est le vrai terrain 3D (heightfield), même à plat.
## (Nom historique : « relief actif » signifiait autrefois « hauteurs non
## nulles rendues » ; le mode terrain3d rend toujours un maillage 3D.)
func is_relief_active() -> bool:
	return _heights.is_relief_active()

## Vrai si la carte a un relief non nul (au moins une case ≠ 0).
func has_terrain_relief() -> bool:
	return _heights.has_terrain_relief()

## Vrai si la carte est en mode nuit (terrain3d teinté / shader illustré).
func is_night_mode_enabled() -> bool:
	return _mat.is_night_mode_enabled()

func _apply_config() -> void:
	_config._apply_config()

func update_light_mask(
	map_width: int,
	map_height: int,
	light_sources: Array,
	light_revealed: Array,
	night_ambient: float = -1.0
) -> void:
	_mesh.update_light_mask(map_width, map_height, light_sources, light_revealed, night_ambient)

func is_night_active() -> bool:
	return _mat.is_night_active()

func _apply_day_material(texture: Texture2D, unshaded: bool) -> void:
	_mat._apply_day_material(texture, unshaded)

## Matériau du terrain 3D.
##
## Texture de BERGE (bande mouillée autour de l'eau) fournie par la couche
## d'eau : la terre au bord de l'eau est assombrie et brunie.
func set_shore_texture(tex: Texture2D) -> void:
	_mat.set_shore_texture(tex)

## Matériau du terrain 3D.
##
## CARTE D'EAU (profondeur + masque d'eau des bassins) fournie par la couche
## d'eau : le lit sous l'eau est assombri/teinté par la profondeur (absorption)
## et éclairé par des caustiques animées. `water_map_enabled = 0` (ou une
## carte nulle) rend EXACTEMENT le rendu historique (A/B réversible).
func set_water_map_texture(tex: Texture2D) -> void:
	_mat.set_water_map_texture(tex)

## ÉCLAIRAGE DOUBLE DU LIT (finition CS2) : règle `bed_ambient_lift` sur le
## matériau de terrain (ambiance/diffusion d'eau sur le lit des hauts-fonds).
## 0 = rendu EXACTEMENT précédent (A/B réversible, prouvé par captures).
func set_bed_ambient_lift(amount: float) -> void:
	_finitions.set_bed_ambient_lift(amount)

func get_bed_ambient_lift() -> float:
	return _finitions.get_bed_ambient_lift()

## Strates géologiques obliques sur les pentes fortes (0 = roche lisse).
func set_cliff_strata(amount: float) -> void:
	_finitions.set_cliff_strata(amount)

func get_cliff_strata() -> float:
	return _finitions.get_cliff_strata()

## Variation macro 3D non répétitive de la teinte (0 = inchangé).
func set_macro_variation(amount: float) -> void:
	_finitions.set_macro_variation(amount)

func get_macro_variation() -> float:
	return _finitions.get_macro_variation()

## Transition neige/roche/herbe adoucie + neige des creux (0 = précédent).
func set_snow_transition(amount: float) -> void:
	_finitions.set_snow_transition(amount)

func get_snow_transition() -> float:
	return _finitions.get_snow_transition()

## Ancrage des objets : force de l'AO de contact cuite (0 = terrain inchangé).
func set_terrain_object_ao(amount: float) -> void:
	_finitions.set_terrain_object_ao(amount)

func get_terrain_object_ao() -> float:
	return _finitions.get_terrain_object_ao()

## Porte de relief ABSOLU de l'auto-matériau (unités monde) : sous cette
## amplitude, roche/terre/neige automatiques ne s'appliquent pas (cartes de
## ville quasi plates). `0` = comportement historique exact (A/B réversible).
func set_auto_min_relief(amount: float) -> void:
	_finitions.set_auto_min_relief(amount)

func get_auto_min_relief() -> float:
	return _finitions.get_auto_min_relief()

## Fournit les empreintes des objets 3D posés sur le sol pour l'AO de contact :
## chaque entrée `{"x": case, "y": case, "radius": cases, "strength": 0..1}`
## (rayon et force facultatifs). La texture carte est recuite UNE fois par mise
## à jour (pas par frame) ; le shader assombrit alors légèrement le sol sous
## chaque objet. Peu coûteux et indépendant de la scène 3D (le calque objets
## reste la source autoritaire de sa propre ombre de contact).
func set_object_occlusion_stamps(stamps: Array) -> void:
	_finitions.set_object_occlusion_stamps(stamps)

## Retire l'AO de contact des objets (terrain strictement inchangé).
func clear_object_occlusion() -> void:
	_finitions.clear_object_occlusion()

func has_object_occlusion() -> bool:
	return _finitions.has_object_occlusion()

## Image CPU de l'AO de contact (fiable pour les tests), null si aucune.
func get_object_occlusion_image() -> Image:
	return _finitions.get_object_occlusion_image()

func get_object_occlusion_texture() -> ImageTexture:
	return _finitions.get_object_occlusion_texture()

func _rebuild_object_occlusion() -> void:
	_finitions._rebuild_object_occlusion()

func _set_terrain_uniform(param: String, value) -> void:
	_mat._set_terrain_uniform(param, value)

func _apply_terrain_material(night_mode: bool) -> void:
	_mat._apply_terrain_material(night_mode)

func _normalize_materials(raw: Variant) -> Array:
	return _mat._normalize_materials(raw)

func _compute_splat_active() -> bool:
	return _mat._compute_splat_active()

func _update_splat_texture() -> void:
	_mat._update_splat_texture()

func _arrays_equal(a: Array, b: Array) -> bool:
	return _mat._arrays_equal(a, b)

func _apply_night_material(
	day_tex: Texture2D,
	night_tex: Texture2D,
	map_width: int,
	map_height: int,
	light_sources: Array,
	light_revealed: Array,
	night_ambient: float
) -> void:
	_mat._apply_night_material(day_tex, night_tex, map_width, map_height, light_sources, light_revealed, night_ambient)

## Masque R8 : 0 = nuit (comme brouillard), 1 = jour révélé.
## Sources live + cases `lightRevealed` persistantes (façon fogRevealed).
func _build_light_mask(
	map_width: int,
	map_height: int,
	light_sources: Array,
	light_revealed: Array
) -> ImageTexture:
	return _mesh._build_light_mask(map_width, map_height, light_sources, light_revealed)

func _make_ground_quad(w: float, h: float) -> ArrayMesh:
	return _mesh._make_ground_quad(w, h)

func _make_terrain_mesh(cell_size: float) -> ArrayMesh:
	return _mesh._make_terrain_mesh(cell_size)

func _vertex_height_at(gx: float, gy: float) -> float:
	return _mesh._vertex_height_at(gx, gy)

func _terrain_vertex_color(hv: float, normal: Vector3, i: int, j: int) -> Color:
	return _mesh._terrain_vertex_color(hv, normal, i, j)

func _terrain_vertex_shade(normal: Vector3, i: int, j: int, ao: float = 1.0) -> Color:
	return _mesh._terrain_vertex_shade(normal, i, j, ao)

func _compute_cavity_ao() -> PackedFloat32Array:
	return _mesh._compute_cavity_ao()

func _terrain_variation(i: int, j: int) -> float:
	return _mesh._terrain_variation(i, j)

func _compute_terrain_bounds() -> void:
	_mesh._compute_terrain_bounds()

func _vertex_height(i: int, j: int) -> float:
	return _heights._vertex_height(i, j)

## Hauteur du terrain (en cases) d'une case de la grille — exposée pour les
## calques qui doivent détecter une immersion (eau) ou poser des objets.
## 0 hors carte / sans données de relief.
func get_cell_height(cx: int, cy: int) -> float:
	return _heights.get_cell_height(cx, cy)

## Copie des hauteurs par case ([] si la carte n'en fournit pas).
func get_terrain_heights() -> Array:
	return _heights.get_terrain_heights()

func _carve_cut_mask() -> PackedByteArray:
	return _clusters._carve_cut_mask()

func _rebuild_carve_meshes(cell_size: float) -> void:
	_clusters._rebuild_carve_meshes(cell_size)

func _rebuild_dirty_carve_meshes(cell_size: float, force: bool = false) -> void:
	_clusters._rebuild_dirty_carve_meshes(cell_size, force)

func _cluster_key(cluster: Dictionary) -> String:
	return _clusters._cluster_key(cluster)

func _build_cluster_node(cluster: Dictionary, cell_size: float) -> void:
	_clusters._build_cluster_node(cluster, cell_size)

func _clear_carve_meshes() -> void:
	_clusters._clear_carve_meshes()

## Taille de la grille du sol en cases.
func get_terrain_size() -> Vector2i:
	return _heights.get_terrain_size()

## Nombre de cases dont la hauteur est sous `level` (immersion, en cases).
func count_cells_below(level: float) -> int:
	return _heights.count_cells_below(level)

## Vrai si la jupe de falaise est rendue (mode terrain3d uniquement).
func is_cliff_skirt_active() -> bool:
	return _cliff.is_cliff_skirt_active()

## Profondeur de la falaise sous le niveau local, en cases.
func get_cliff_depth() -> float:
	return _cliff.get_cliff_depth()

## Profondeur de la falaise en unités monde (cases × cell_size).
func get_cliff_depth_world() -> float:
	return _cliff.get_cliff_depth_world()

## Largeur du rebord horizontal au sommet, en cases.
func get_cliff_lip_width() -> float:
	return _cliff.get_cliff_lip_width()

## Largeur du rebord horizontal en unités monde (cases × cell_size).
func get_cliff_lip_width_world() -> float:
	return _cliff.get_cliff_lip_width_world()

## Nœud de la jupe de falaise (null tant que rien n'est construit).
func get_cliff_mesh_instance() -> MeshInstance3D:
	return _cliff.get_cliff_mesh_instance()

## Maillage de la jupe (null en mode illustré / sans terrain).
func get_cliff_mesh() -> ArrayMesh:
	return _cliff.get_cliff_mesh()

## Nombre de sommets du maillage de falaise (0 si aucune jupe).
func get_cliff_vertex_count() -> int:
	return _cliff.get_cliff_vertex_count()

## Matériau de la jupe (StandardMaterial3D éclairé, roche + strates).
func get_cliff_material() -> StandardMaterial3D:
	return _cliff.get_cliff_material()

func _rebuild_cliff(cell_size: float, night_mode: bool) -> void:
	_cliff._rebuild_cliff(cell_size, night_mode)

func _clear_cliff() -> void:
	_cliff._clear_cliff()

## Vrai si le socle de diorama est rendu à la place de la jupe legacy.
func is_slab_active() -> bool:
	return _slabs.is_slab_active()

## Flag maître A/B de la finition socle (1 = nouveau socle, 0 = jupe legacy).
func is_slab_finitions() -> bool:
	return _slabs.is_slab_finitions()

func get_slab_finitions() -> float:
	return _slabs.get_slab_finitions()

## Active / coupe la finition socle (reconstruit le rendu visible). Le maillage
## legacy n'est jamais détruit : `get_cliff_mesh()` reste stable et le retour à
## 0 réaffiche la jupe historique à l'identique.
func set_slab_finitions(on: bool) -> void:
	_slabs.set_slab_finitions(on)

## Option strates du socle (1 = bandes géologiques, 0 = roche unie).
func set_slab_strata(amount: float) -> void:
	_slabs.set_slab_strata(amount)

func get_slab_strata() -> float:
	return _slabs.get_slab_strata()

func get_slab_instance() -> MeshInstance3D:
	return _slabs.get_slab_instance()

func get_slab_material() -> ShaderMaterial:
	return _slabs.get_slab_material()

func get_slab_mesh() -> ArrayMesh:
	return _slabs.get_slab_mesh()

## Nombre de sommets du socle (0 si absent).
func get_slab_vertex_count() -> int:
	return _slabs.get_slab_vertex_count()

## Nombre de lignes du profil du socle (haut → pied), utile aux tests.
func get_slab_row_count() -> int:
	return _slabs.get_slab_row_count()

func _rebuild_slab(cell_size: float, night_mode: bool) -> void:
	_slabs._rebuild_slab(cell_size, night_mode)

func _clear_slab() -> void:
	_slabs._clear_slab()

## Ajoute une bande de falaise (un côté de la carte) aux tableaux de géométrie.
func _append_cliff_side(
	verts: Array,
	normals: Array,
	colors: Array,
	indices: Array,
	side: String,
	cell_size: float,
	depth: float,
	outset: float
) -> void:
	_cliff._append_cliff_side(verts, normals, colors, indices, side, cell_size, depth, outset)

## Ajoute le **rebord horizontal** d'un côté : bande entre la limite de la carte
## (niveau exact des hauteurs de bord) et `lip_distance` vers l'extérieur.
## Normales vers le haut, couleur roche plus claire que la paroi. Les coins sont
## miterés : le premier/dernier sommet externe recule de `lip_distance` le long
## du bord, ce qui partage l'arête de coin avec la bande perpendiculaire (pas de
## trou ni de recouvrement coplanaire).
func _append_cliff_lip(
	verts: Array,
	normals: Array,
	colors: Array,
	indices: Array,
	side: String,
	cell_size: float,
	lip_distance: float
) -> void:
	_cliff._append_cliff_lip(verts, normals, colors, indices, side, cell_size, lip_distance)

## Position monde du bord **extérieur** du rebord.
func _cliff_lip_outer_position(
	side: String,
	along_pos: float,
	top_y: float,
	lip_distance: float,
	cell_size: float
) -> Vector3:
	return _cliff._cliff_lip_outer_position(side, along_pos, top_y, lip_distance, cell_size)

func _cliff_side_position(side: String, along_pos: float, top_y: float, outset: float, cell_size: float) -> Vector3:
	return _cliff._cliff_side_position(side, along_pos, top_y, outset, cell_size)

func _make_slab_mesh(cell_size: float) -> ArrayMesh:
	return _slabs._make_slab_mesh(cell_size)

## Ajoute un côté du socle (grille échantillons × lignes) aux tableaux.
func _append_slab_side(
	verts: Array,
	colors: Array,
	indices: Array,
	side: String,
	cell_size: float,
	rows: Array
) -> void:
	_slabs._append_slab_side(verts, colors, indices, side, cell_size, rows)

func get_map_extent() -> Vector2:
	return _config.get_map_extent()
