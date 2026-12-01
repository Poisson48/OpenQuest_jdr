extends Control

## Éditeur de battlemap 3D complet.
##
## Architecture inspirée de l'éditeur Meownopoly (cf. docs/MAP_EDITOR.md) :
##   • un document (`MapEditDocument`) porte le modèle et l'historique par deltas ;
##   • une machine à états d'outils décide de l'interprétation de la souris ;
##   • le moteur 3D ne fait que rendre et projeter, l'overlay 2D dessine la
##     sélection, les liens, les aperçus et la règle ;
##   • les panneaux (inspecteur, arborescence, bibliothèque, historique) lisent
##     et écrivent uniquement à travers le document.

signal layout_changed
signal open_map_requested(map_id: String)

const ComplexMapEngineScript := preload("res://scripts/maps/complex_map_engine_3d.gd")
const MapEffectPresetsScript := preload("res://scripts/maps/map_effect_presets.gd")
const ConstructionScript := preload("res://scripts/maps/editor/map_editor_construction.gd")
const ProceduralSceneGeneratorScript := preload("res://scripts/maps/construction/procedural_scene_generator.gd")
const EditOpsScript := preload("res://scripts/maps/editor/map_editor_edit_ops.gd")
const ToolOptionsScript := preload("res://scripts/maps/editor/map_editor_tool_options.gd")
const MapEditorPathUIScript := preload("res://scripts/maps/editor/map_editor_path_ui.gd")
const MapEditorEnvironPaletteScript := preload("res://scripts/maps/editor/map_editor_environ_palette.gd")
const MapEditorPaletteV2Script := preload("res://scripts/maps/editor/v2/palette.gd")
const CartographerThemeScript := preload("res://scripts/theme/cartographer_theme.gd")
const MapEditorFloatingPanelScript := preload("res://scripts/maps/editor/v2/floating_panel.gd")
const MapEditorDraggablePaletteScript := preload("res://scripts/maps/editor/draggable_palette.gd")
const MapEditorToolFlyoutScript := preload("res://scripts/maps/editor/v2/tool_flyout.gd")
const DocumentScript := preload("res://scripts/maps/editor/map_edit_document.gd")
## Couches 3D sales (module pur) : accumulation bulk + statistiques de synchro.
const DirtyLayersScript := preload("res://scripts/core/maps/dirty_layers.gd")
const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")
const ToastScript := preload("res://scripts/maps/editor/v2/toast.gd")
const TutorialScript := preload("res://scripts/maps/editor/v2/tutorial.gd")
const OverlayScript := preload("res://scripts/maps/editor/map_editor_overlay.gd")
const MinimapScript := preload("res://scripts/maps/editor/map_editor_minimap.gd")
const InspectorScript := preload("res://scripts/maps/editor/map_editor_inspector.gd")
const OutlinerScript := preload("res://scripts/maps/editor/map_editor_outliner.gd")
const TemplatesScript := preload("res://scripts/maps/editor/map_editor_templates.gd")
const HistoryPanelScript := preload("res://scripts/maps/editor/map_editor_history_panel.gd")
const SettingsPanelScript := preload("res://scripts/maps/editor/map_editor_settings_panel.gd")
const LibraryPanelScript := preload("res://scripts/maps/editor/map_editor_library_panel.gd")
const EscMenuScript := preload("res://scripts/maps/editor/map_editor_esc_menu.gd")
const ParametresScript := preload("res://scripts/maps/editor/map_editor_parametres.gd")
const AssetLibraryScript := preload("res://scripts/maps/map_asset_library.gd")
const MapVisionScript := preload("res://scripts/maps/map_vision.gd")
const MapRenderStyleScript := preload("res://scripts/maps/map_render_style.gd")
const OrganicPathScript := preload("res://scripts/maps/construction/organic_path.gd")
const OrganicScatterScript := preload("res://scripts/maps/construction/organic_scatter.gd")
const ProceduralFlowerZoneScript := preload("res://scripts/maps/construction/procedural_flower_zone.gd")

const SAVE_MANUAL := "manual"
const SAVE_ON_CHANGE := "on_change"
const SAVE_INTERVAL := "interval"
const BUILD_TOOLS := [ToolsScript.MESH_WALL, ToolsScript.ROOM_3D, ToolsScript.ROOF_3D,
	ToolsScript.DOOR_3D, ToolsScript.WINDOW_3D, ToolsScript.STAIRS_3D, ToolsScript.FENCE_3D,
	ToolsScript.INTERIOR_3D, ToolsScript.HOUSE_3D, ToolsScript.FLOOR_3D, ToolsScript.PATH_3D,
	ToolsScript.PROC_ROOF, ToolsScript.PROC_POLY_ROOF]

# --- État --------------------------------------------------------------------
# Types via preload (pas class_name global) : clone sans .godot compile (AUDIT UI P0-1).
var doc = DocumentScript.new()
var _editable: bool = true
## Variante de thème active (`or` / `jade`) — voir CartographerTheme.
var _theme_variant: String = "or"
var _tool: String = ToolsScript.SELECT
var _snap_mode: String = "cell"
var _save_policy: String = SAVE_MANUAL
var _save_interval: float = 30.0

var _effect_preset: String = "fire"
var _marker_type: String = "npc"
var _member_index: int = 0
var _token_label: String = ""
var _token_kind: String = "member"
var _token_dialogue: String = ""
var _token_size: float = 1.0
var _zone_radius: float = 1.5
var _zone_label: String = "Zone"
var _effect_radius: float = 1.0
var _brush_size: int = 0
## Relief : pinceau de hauteurs (mode raise/lower/flatten/smooth).
var _relief_radius: float = 1.5
var _relief_strength: float = 0.35
var _relief_mode: String = "raise"
## Relief 3D (modes carve « creuser » / fill « remblayer ») : primitives SDF
## sphériques posées le long du trait (cf. `map_data["terrainCarves"]`).
var _carve_radius: float = 1.2
var _carve_offset: float = 0.4
## Force de la brosse de sculpture (cases de déplacement par tampon) — le
## tampon accumule un noyau doux, sans former de « boules ».
var _sculpt_strength: float = 0.6
## Dégradé de la brosse (courbe de falloff façon Blender : doux, sphère,
## racine, net, linéaire, constant) et auto-lissage léger du pourtour.
var _brush_falloff: int = 0
var _brush_auto_smooth: float = 0.0
## Cible de la brosse « Aplatir (3D) » : hauteur du point de départ du trait.
var _flatten_target_y: float = -INF
## Sondage de debug des traits de sculpture (tests uniquement).
var _sculpt_probe: bool = false
# --- Interface façon Blender : symétrie et raccourcis ------------------------
## Symétrie de sculpture (comme Blender) : chaque tampon est répété en miroir.
## X = gauche/droite, Y = avant/arrière (plan de la carte), Z = vertical
## (inverse la composante verticale des déformations).
var _sym_x: bool = false
var _sym_y: bool = false
var _sym_z: bool = false

## Points de sculpture d'un geste : le point visé + ses miroirs de symétrie
## (groupés dans la transaction du trait = un seul undo). Chaque entrée porte
## ses drapeaux de reflet pour les brosses de déformation.
func _sym_points(p: Vector3, _prev: Vector3, ctrl: bool = false) -> Array:
	var pts: Array = [{"p": p, "sx": false, "sy": false, "ctrl": ctrl}]
	var size := doc.terrain_size()
	var w := float(size.x)
	var h := float(size.y)
	if _sym_x:
		pts.append({"p": Vector3(w - p.x, p.y, p.z), "sx": true, "sy": false, "ctrl": ctrl})
	if _sym_y:
		pts.append({"p": Vector3(p.x, p.y, h - p.z), "sx": false, "sy": true, "ctrl": ctrl})
	if _sym_x and _sym_y:
		pts.append({"p": Vector3(w - p.x, p.y, h - p.z), "sx": true, "sy": true, "ctrl": ctrl})
	return pts
# --- Outil eau : peinture de niveau, rivières, lacs -------------------------
## Mode de l'outil eau : "paint" (niveau historique), "river" (tracé libre),
## "lake" (rectangle rempli jusqu'à son niveau).
var _water_mode: String = "paint"
var _water_river_width: float = 1.2
var _bridge_width: float = 1.6
var _water_flow_speed: float = 0.35
var _water_lake_level: float = -0.10
var _water_lake_bed: float = 0.85
## Profondeur du lit creusé sous la rivière (cases) — la nappe coule DANS un
## canal au lieu d'être peinte sur la pente. 0 = pas de creusement.
var _water_river_bed: float = 0.5
## Profondeur d'eau du lit (cases) : hauteur de la nappe au-dessus du fond
## creusé — la rivière remplit le creux qu'elle a creusé.
var _water_river_depth: float = 0.35
## Points du tracé de rivière en cours (Vector3 cases, y = niveau d'eau).
var _water_river_points: Array = []

## Fin de tracé de rivière : le sens du tracé devient le sens d'écoulement
## (le shader y dérive les vagues) et les dénivelés deviennent des **cascades**.
## Le lit est creusé le long du tracé (un seul undo avec la création).
func _finish_water_river() -> void:
	var pts := _water_river_points
	_water_river_points = []
	_overlay.polygon_points = []
	_refresh_overlay()
	if pts.size() < 2:
		_set_status("Rivière : tracé trop court.")
		return
	var path: Array = []
	for p in pts:
		path.append([snappedf((p as Vector3).x, 0.05),
			snappedf((p as Vector3).y, 0.05),
			snappedf((p as Vector3).z, 0.05)])
	# L'eau coule TOUJOURS vers le bas : si le tracé a été dessiné de l'aval
	# vers l'amont, on l'inverse pour que courant et tracé descendent ensemble.
	if path.size() >= 2 and float(path[0][1]) < float(path[path.size() - 1][1]):
		path.reverse()
	doc.begin_transaction()
	if _water_river_bed > 0.01:
		_carve_river_bed(path)
	doc.add_water_body({
		"kind": "river", "width": _water_river_width,
		"flow_speed": _water_flow_speed, "depth": _water_river_depth,
		"path": path,
	}, "Rivière")
	doc.commit_transaction()
	_set_status("Rivière créée (%d points). Le courant suit le tracé." % path.size())
	_refresh_terrain_live()
	_refresh_panels()
	_refresh_overlay()

## Creuse un canal sous le tracé (« lit de rivière ») : la nappe d'eau se
## retrouve encaissée dans le relief au lieu d'être posée dessus.
func _carve_river_bed(path: Array) -> void:
	var size: Vector2i = doc.terrain_size()
	var heights: Array = doc.terrain_heights()
	var targets: Dictionary = {}
	# Lit à peine plus large que la nappe : un lit très évasé laisserait un
	# talus de terre « à sec » autour de l'eau (caustiques sur sol apparent).
	var radius := _water_river_width * 0.5 + 0.15
	var run := 0.0
	for i in range(path.size() - 1):
		var a := Vector2(float(path[i][0]), float(path[i][2]))
		var b := Vector2(float(path[i + 1][0]), float(path[i + 1][2]))
		var segment := b - a
		var length := segment.length()
		if length < 0.001:
			continue
		var margin := radius * 1.14
		for y in range(maxi(0, floori(minf(a.y, b.y) - margin)),
				mini(size.y, ceili(maxf(a.y, b.y) + margin))):
			for x in range(maxi(0, floori(minf(a.x, b.x) - margin)),
					mini(size.x, ceili(maxf(a.x, b.x) + margin))):
				var p := Vector2(x + 0.5, y + 0.5)
				var t := clampf((p - a).dot(segment) / (length * length), 0.0, 1.0)
				var along := run + t * length
				var local_radius := radius * (1.0 + 0.14 * sin(along * 0.85))
				var ratio := p.distance_to(a.lerp(b, t)) / local_radius
				if ratio >= 1.0:
					continue
				var idx := y * size.x + x
				var current := float(heights[idx])
				var target := current - _water_river_bed * (1.0 - smoothstep(0.15, 1.0, ratio))
				# Une cellule ne descend qu'une fois, même si le tracé se recoupe.
				targets[idx] = minf(float(targets.get(idx, current)), target)
		run += length
	doc.apply_terrain_heights(targets, "Lit de rivière")

## Exporte le dernier tracé de rivière (QA) : je peux rejouer EXACTEMENT le
## tracé de l'utilisateur dans une sonde, sans le recréer à la main.
## L'emprise du geste définit une cuvette aux berges irrégulières.
func _finish_water_lake(a: Vector2, b: Vector2) -> void:
	var size: Vector2i = doc.terrain_size()
	var start := a.min(b).snapped(Vector2(0.5, 0.5)).clamp(Vector2.ZERO, Vector2(size))
	var end := a.max(b).snapped(Vector2(0.5, 0.5)).clamp(Vector2.ZERO, Vector2(size))
	_overlay.polygon_points = []
	_refresh_overlay()
	var minimum := 2.0 if _water_lake_bed > 0.0 else 0.5
	if minf(end.x - start.x, end.y - start.y) < minimum:
		_set_status("Lac : tracez une emprise d'au moins %.1f case(s) de côté." % minimum)
		return
	var center := (start + end) * 0.5
	var radius := (end - start) * 0.5
	var phase := center.dot(Vector2(0.42, 0.73))
	var area: Array = []
	var targets: Dictionary = {}
	doc.begin_transaction()
	if _water_lake_bed > 0.0:
		for i in range(32):
			var angle := TAU * float(i) / 32.0
			var p := center + Vector2.from_angle(angle) * radius * _lake_radius(angle, phase)
			area.append([p.x, p.y])
		var heights: Array = doc.terrain_heights()
		for y in range(floori(start.y), ceili(end.y)):
			for x in range(floori(start.x), ceili(end.x)):
				var local := (Vector2(x + 0.5, y + 0.5) - center) / radius
				var ratio := local.length() / _lake_radius(local.angle(), phase)
				if ratio >= 1.0:
					continue
				var idx := y * size.x + x
				var current := float(heights[idx])
				var bottom := _water_lake_level - _water_lake_bed
				var target := lerpf(bottom, current, smoothstep(0.25, 1.0, ratio))
				targets[idx] = minf(current, target)
		doc.apply_terrain_heights(targets, "Cuvette du lac")
	else:
		area = [[start.x, start.y], [end.x, start.y], [end.x, end.y], [start.x, end.y]]
	doc.add_water_body({
		"kind": "lake", "level": _water_lake_level,
		"area": area,
	}, "Lac")
	doc.commit_transaction()
	_set_status("Lac créé au niveau %.2f." % _water_lake_level)
	_refresh_terrain_live()
	_refresh_panels()
	_refresh_overlay()

func _lake_radius(angle: float, phase: float) -> float:
	return 0.9 + 0.07 * sin(3.0 * angle + phase) + 0.03 * cos(5.0 * angle - phase)
## Dernier point tamponné du trait carve/fill (espacement 3D des sphères) ;
## INF = aucun tampon depuis le début du trait.
var _carve_spacing_last: Vector3 = Vector3(INF, INF, INF)
## Emprise (cases) du trait de sculpture courant : au relâchement, seuls les
## objets proches sont reposés sur le terrain (phase 4f).
var _carve_stroke_rect: Rect2 = Rect2()
var _carve_stroke_active: bool = false
## Dernière position du curseur (coordonnées écran du contrôle) — sert à la
## sculpture 3D : le point visé est l'intersection du rayon de vue avec la
## géométrie visible, pas la hauteur de la case.
var _pointer_screen: Vector2 = Vector2.ZERO
## Relief tracé : courbe, largeur, force, lissage, mode.
var _terrain_spline_points: Array = []
var _terrain_spline_width: float = 2.0
var _terrain_spline_strength: float = 0.5
var _terrain_spline_smoothing: int = 4
var _terrain_spline_mode: String = "ridge"
## Sol : matière peinte (0 herbe, 1 terre, 2 pierre) + rayon du pinceau.
var _material_id: int = 0
var _material_radius: float = 1.5
var _fog_brush: int = 1
## Peinture eau : rayon du pinceau (en cases) et profondeur de creusement.
var _water_brush: int = 1
var _water_depth: float = 0.5
## Gomme ciblée : -1 = tout effacer, sinon id du calque à effacer.
var _erase_target: int = -1
## Sélection ciblée : -1 = tous les calques, sinon id du calque à sélectionner.
var _select_target: int = -1
var _select_picker: PopupMenu = null
var _paint_tile: String = ""
var _selected_template: String = ""
var _area_category: String = "building"
var _prop_asset: String = ""
var _prop_size: float = 2.0
var _prop_standing: bool = true
var _prop_rotation: float = 0.0
var _prop_category: String = "buildings"
## Objets 3D (carte 2.5D) : mesh GLB sélectionné dans la bibliothèque.
var _mesh_asset: String = ""
var _mesh_scale: float = 1.0
var _mesh_rotation: float = 0.0
var _mesh_snap_modules: bool = true
var _mesh_footprint_cache: Dictionary = {}
var _mesh_aabb_cache: Dictionary = {}
## Dialogue d'import de modèles 3D (GLB/glTF) pour la bibliothèque d'objets.
var _mesh_import_dialog: FileDialog
var _help_dialog: AcceptDialog
var _validate_dialog: AcceptDialog
var _validate_text: RichTextLabel
var _last_saved_at: float = 0.0
var _status_badges: HBoxContainer
var _policy_chip: Label
var _saved_ago_lbl: Label
var _autosave_lbl: Label
var _undo_depth_lbl: Label
var _status_tick: Timer
var _effect_list: VBoxContainer
var _area_label: String = ""
var _template_rotation: int = 0
var _space_held: bool = false
var _syncing: bool = false
## Aperçu session : ce que voit le joueur (brouillard + nuit/lumières). Non persisté.
var _player_view: bool = false
var _player_view_btn: Button
var _light_place_radius: float = 3.0
var _wall_height: float = 1.3
var _roof_height: float = 1.1
var _proc_roof_height: float = 1.1
var _proc_roof_overhang: float = 0.35
var _proc_roof_style: String = "gable"
var _proc_roof_tone: String = "tuiles"
var _proc_poly_roof_height: float = 1.2
var _proc_fence_height: float = 0.9
var _proc_fence_spacing: float = 1.1
var _proc_fence_tone: String = "bois"
var _proc_wall_color: String = "#a89d88"
var _proc_path_width: float = 1.2
var _proc_path_depth: float = 0.10
var _proc_path_color: String = "#8a7654"
var _auto_stack: bool = true
var _house_auto_interior: bool = false
var _house_auto_windows: bool = false
var _house_floors: int = 1
var _house_proc_roof: bool = false
var _roof_asset: String = "res://assets/objects3d/buildings/toit_2pentes.glb"
var _floor_material: int = 2
var _floor_flatten: bool = true
var _flatten_build_footprint: bool = false
var _furnish_preset: String = "salle"
var _fence_asset: String = "res://assets/objects3d/props/barriere.glb"
var _path_width: int = 1
var _path_material: int = 1
## Tracé organique (freehand) : style, lissage Catmull-Rom, espacement des modules.
var _organic_asset: String = "res://assets/objects3d/buildings/mur.glb"
var _organic_smoothing: int = 4
var _organic_spacing: float = 0.0
var _organic_points: Array = []
## Décor auto (végétation) au pinceau : mode, densité, taille, rayon, zone.
var _scatter_mode: String = "mix"
var _scatter_density: float = 1.0
var _scatter_size: float = 1.0
var _scatter_radius: float = 1.4
var _scatter_zone_mode: bool = false
var _scatter_seed: int = 0
var _scatter_active: bool = false
var _scatter_occupied: Dictionary = {}
var _scatter_ids: Array = []
var _scatter_last_point: Vector2 = Vector2.ZERO
## Zones fleuries peintes au pinceau : type, densité, taille, graine.
var _flower_zone_points: Array = []
var _flower_zone_type: String = "marguerite"
var _flower_zone_density: float = 3.0
var _flower_zone_size: float = 0.22
var _flower_zone_seed: int = 1
## Décor contextuel : rayon de recherche du mur, densité, graine.
var _context_decor_radius: float = 3.0
var _context_decor_density: float = 0.7
var _context_decor_seed: int = 1
## Générateur de scène : style, graine, densité.
var _scene_style: String = "village"
var _quick_menu: PopupMenu = null
var _lighting_menu: PopupMenu = null
var _gen_panel: PanelContainer = null
var _gen_label: Label = null
var _gen_bar: ProgressBar = null
var _path_focus: bool = false
var _path_focus_btn: Button = null
var _path_panel: VBoxContainer = null
var _environ_palette: VBoxContainer = null
var _palette_v2 = null
var _ui_hidden := false
var _history_panel = null
var _history_floating_panel = null
var _library_dock = null
var _flyout = null
var _more_tools_btn: Button = null
var _recent_buttons: Array = []
var _recent_tool_ids: Array = []
var _pinned_tool_ids: Array = []
var _icon_manifest: Dictionary = {}
var _last_path_points: Array = []
var _last_path_painted: bool = false
var _scene_seed: int = 1
var _scene_density: float = 1.0
var _scatter_rng := RandomNumberGenerator.new()

# --- Interaction --------------------------------------------------------------
var _press_mode: String = "none"
var _press_start_grid: Vector2 = Vector2.ZERO
var _press_start_screen: Vector2 = Vector2.ZERO
var _press_moved: bool = false
var _drag_ids: Array = []
## Dernière sélection notifiée : évite de reconstruire l'inspecteur/l'outliner
## quand `set_selection` réémet la même liste.
var _last_selection_ids: Array = []
## Vrai quand le drag live met à jour les nœuds 3D de façon incrémentale
## (déplacement/rotation/redimensionnement d'objets) : on saute alors le rebuild
## complet des couches dans `_on_doc_changed`.
var _live_incremental: bool = false
var _drag_origins: Dictionary = {}
var _handle_state: Dictionary = {}
var _link_source: String = ""
var _painted_cells: Dictionary = {}
var _band_base_selection: Array = []

# --- Nœuds --------------------------------------------------------------------
var _engine: Control
var _overlay
var _minimap
var _inspector
var _outliner
var _world_panel: Control
var _left_panel: VBoxContainer
var _left_scroll: ScrollContainer
var _right_tabs: TabContainer
var _right_scroll: ScrollContainer = null
var _tool_options: Container
var _history_list: VBoxContainer
var _template_list: VBoxContainer
var _asset_grid: GridContainer
var _asset_search: LineEdit
var _asset_filter_row: HFlowContainer
var _object3d_filter: String = "all"
var _object3d_search: String = ""
var _asset_category_row: HBoxContainer
var _asset_dialog: FileDialog
var _asset_hint: Label
var _status_lbl: Label
var _hint_lbl: Label
var _zoom_lbl: Label
var _fps_lbl: Label
var _dirty_lbl: Label
var _breadcrumb: HBoxContainer
var _undo_btn: Button
var _redo_btn: Button
var _tool_buttons: Dictionary = {}
var _autosave_timer: Timer
var _file_dialog: FileDialog
var _overlay_dialog: FileDialog
var _export_dialog: FileDialog
var _export_image_dialog: FileDialog
var _import_dialog: FileDialog
var _esc_menu
var _parametres: Control = null
var _fps_overlay: Label = null
var _delete_confirm_dialog: ConfirmationDialog = null
var _settings_panel
var _library_panel
var _template_name_dialog: AcceptDialog
var _template_name_input: LineEdit
var _settings_widgets: Dictionary = {}
var _split_outer: HSplitContainer
var _split_inner: HSplitContainer
var _center_column: VBoxContainer
## Largeurs de dock adaptées à la surface client réelle (recalculées au resize).
var _dock_left_w: float = 220.0
var _dock_right_w: float = 300.0
var _layout_applied_size: Vector2 = Vector2(-1, -1)
var _layout_retry: int = 0
var _layout_force: bool = true
var _viewport_frame: PanelContainer
var _immersive_header: VBoxContainer
var _immersive_dock: PanelContainer
var _immersive_buttons: Dictionary = {}
var _immersive_save: Button
var _commands: VBoxContainer
var _commands_open := false

func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(0, 0)
	clip_contents = true
	focus_mode = Control.FOCUS_ALL
	# Variante de thème choisie dans les préférences (« or » historique, « jade »).
	_theme_variant = str(AppSettings.get_interface("theme"))
	CartographerThemeScript.set_active_variant(_theme_variant)
	theme = CartographerThemeScript.build(true, _theme_variant)
	doc.changed.connect(_on_doc_changed)
	doc.selection_changed.connect(_on_selection_changed)
	doc.history_changed.connect(_on_history_changed)
	doc.dirty_changed.connect(_on_dirty_changed)
	doc.layers_changed.connect(_on_doc_layers_changed)
	_bind_ui()
	_build_generation_overlay()
	_create_parametres_menu()
	if not AppSettings.settings_changed.is_connected(_on_app_settings_changed):
		AppSettings.settings_changed.connect(_on_app_settings_changed)
	_apply_display_preferences()
	resized.connect(_on_editor_resized)
	var vp := get_viewport()
	if vp and not vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.connect(_on_viewport_size_changed)

func _process(_delta: float) -> void:
	# Compteur de performance : visibilité, position et niveau de détail sont
	# des préférences (menu Paramètres), le Label existait déjà en barre d'état.
	if _fps_lbl != null and _fps_lbl.visible:
		_fps_lbl.text = _fps_text()
	if _fps_overlay != null and _fps_overlay.visible:
		_fps_overlay.text = _fps_text()

## Texte du compteur FPS selon les préférences (« FPS 60 » ou « FPS 60 · 16.6 ms · 412 dc »).
func _fps_text() -> String:
	var fps := Engine.get_frames_per_second()
	if not bool(AppSettings.get_display("fps_details")):
		return "FPS %d" % fps
	var draw_calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	return "FPS %d · %.1f ms · %d dc" % [fps, 1000.0 / maxf(1.0, float(fps)), draw_calls]

# ===========================================================================
# API publique (consommée par map_viewer.gd)
# ===========================================================================

func set_editable(on: bool) -> void:
	_editable = on
	_apply_palette_visibility()
	if _right_scroll:
		_right_scroll.visible = on
	if _engine and _engine.has_method("set_editor_mode"):
		_engine.set_editor_mode(on)
	_sync_engine()
	_update_hint()
	_layout_force = true
	call_deferred("_apply_responsive_layout")

func load_map(map_data: Dictionary) -> void:
	doc.load_map(map_data)
	var focus_paths := str(map_data.get("focusMode", "")) == "paths"
	if focus_paths != _path_focus:
		_set_path_focus(focus_paths)
	_paint_tile = _default_tile()
	_marker_type = _first_marker_type()
	_sync_settings_ui()
	_rebuild_palettes()
	if _path_focus:
		_set_tool(ToolsScript.PROC_PATH)
	if _path_focus_btn != null:
		_path_focus_btn.set_pressed_no_signal(_path_focus)
	_refresh_asset_library()
	_refresh_templates()
	_sync_engine(true)
	_refresh_panels()
	_update_hint()
	if _world_panel != null:
		_world_panel.refresh()

func apply_to_map_data() -> Dictionary:
	if _engine and _engine.has_method("get_view_state"):
		doc.play_defaults["viewState"] = _engine.get_view_state()
	return doc.to_map_data()

func get_play_defaults() -> Dictionary:
	var snapshot := apply_to_map_data()
	var defaults = snapshot.get("playDefaults", {})
	return (defaults as Dictionary).duplicate(true) if defaults is Dictionary else {}

func save_now() -> void:
	var snapshot := apply_to_map_data()
	MapData.update_map(snapshot)
	doc.mark_saved()
	_last_saved_at = Time.get_unix_time_from_system()
	_set_status("Carte enregistrée.")
	_refresh_status_badges()
	layout_changed.emit()

# ===========================================================================
# Construction de l'interface
# ===========================================================================

func _bind_ui() -> void:
	_split_outer = %SplitOuter
	_split_inner = %SplitInner
	_left_scroll = %LeftScroll
	_left_panel = %LeftPanel
	_tool_options = %ToolOptions
	_center_column = %CenterColumn
	_viewport_frame = %ViewportFrame
	_status_lbl = %LblStatus
	_hint_lbl = %LblHint
	_right_tabs = %RightTabs
	_right_scroll = null
	_move_tool_options_above_dock()
	_left_scroll.reparent(self, false)
	_reown_recursive(_left_scroll)
	_left_scroll.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	_left_scroll.offset_left = 12.0
	_left_scroll.offset_top = 118.0
	_left_scroll.offset_bottom = -92.0
	_viewport_frame.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_float_right_palette()

## Palette droite (Inspecteur / Calques / Carte / Monde) flottante au-dessus
## de la carte, à la manière du N-panel de Blender — déplaçable par sa barre
## de titre.
func _float_right_palette() -> void:
	if _right_tabs == null:
		return
	var palette := _float_palette(_right_tabs, Control.PRESET_RIGHT_WIDE,
		Vector2(300, 0), "Inspecteur / Calques", "right")
	if palette != null:
		palette.offset_left = -318.0
		palette.offset_top = 58.0
		palette.offset_right = -8.0
		palette.offset_bottom = -8.0
	# Colonne de gauche épurée (plan) : icônes seules. Aimantation et mini-carte
	# sortent de la colonne (grille/magnétisme restent dans l'onglet Carte).
	for path in ["%SnapOption", "%MinimapHost"]:
		var legacy := get_node_or_null(path)
		if legacy is CanvasItem:
			(legacy as CanvasItem).visible = false
	var action_scroll := get_node_or_null("%ActionBarScroll")
	if action_scroll is Control:
		(action_scroll as Control).custom_minimum_size = Vector2(0, 48)
	_fps_lbl = Label.new()
	_fps_lbl.text = "FPS —"
	_fps_lbl.add_theme_font_size_override("font_size", 12)
	_fps_lbl.add_theme_color_override("font_color", CartographerThemeScript.color("muted"))
	if _status_lbl != null and _status_lbl.get_parent() is Container:
		_status_lbl.get_parent().add_child(_fps_lbl)
	# Échelle typographique (§5) : statut et aide à 12 px.
	if _status_lbl != null:
		_status_lbl.add_theme_font_size_override("font_size", 12)
	if _hint_lbl != null:
		_hint_lbl.add_theme_font_size_override("font_size", 12)
		_hint_lbl.add_theme_color_override("font_color", CartographerThemeScript.color("secondary"))

	_populate_tools(%ToolHost)
	_populate_snap(%SnapOption)
	# Nouvelle palette groupée (refonte v2) : remplace la grille d'émojis.
	_palette_v2 = MapEditorPaletteV2Script.new()
	_left_panel.add_child(_palette_v2)
	_left_panel.move_child(_palette_v2, 0)
	_palette_v2.tool_selected.connect(_set_tool)
	%ToolHost.visible = false
	_icon_manifest = _load_icon_manifest()
	_rebuild_palette_v2()
	_build_more_tools()
	_path_panel = MapEditorPathUIScript.new()
	_left_panel.add_child(_path_panel)
	_path_panel.setup(self)
	_path_panel.visible = false
	_path_panel.focus_mode_toggled.connect(_set_path_focus)
	_path_panel.blender_patch_requested.connect(_generate_blender_path_patch)
	_path_panel.help_requested.connect(func():
		if _help_dialog != null:
			_help_dialog.popup_centered()
	)
	_environ_palette = MapEditorEnvironPaletteScript.new()
	_left_panel.add_child(_environ_palette)
	_environ_palette.setup(self)
	# Doublon de l'onglet « Carte » du panneau droit → masqué pour alléger la
	# colonne de gauche. Les mêmes réglages (eau/végétation/ambiance/lumière)
	# restent accessibles dans l'onglet Carte.
	_environ_palette.visible = false
	_minimap = MinimapScript.new()
	_minimap.jump_requested.connect(func(grid_pos: Vector2):
		if _engine and _engine.has_method("center_on_grid"):
			_engine.center_on_grid(grid_pos.x - 0.5, grid_pos.y - 0.5)
			_refresh_overlay()
	)
	%MinimapHost.add_child(_minimap)
	_minimap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_build_action_bar()
	_create_engine(%ViewportStack)
	_build_immersive_chrome()
	_bind_docks()
	_build_dialogs()
	_minimap.set_context(_engine, doc)

	_autosave_timer = Timer.new()
	_autosave_timer.wait_time = _save_interval
	_autosave_timer.timeout.connect(func():
		if _save_policy == SAVE_INTERVAL and doc.is_dirty():
			save_now()
	)
	add_child(_autosave_timer)

	_status_tick = Timer.new()
	_status_tick.wait_time = 1.0
	_status_tick.timeout.connect(_refresh_status_badges)
	add_child(_status_tick)
	_status_tick.start()

	_set_tool(ToolsScript.SELECT)
	_layout_force = true
	_apply_palette_visibility()
	call_deferred("_apply_responsive_layout")
	call_deferred("_refresh_status_badges")
	# Tutoriel (P1.13) : 1ʳᵉ visite déclenchée depuis le Hub uniquement — jamais
	# dans les boots ni les tests (opt-in via la méta `editor_show_tutorial`).
	if get_tree().has_meta("editor_show_tutorial"):
		get_tree().remove_meta("editor_show_tutorial")
		if not TutorialScript.is_editor_done():
			_start_tutorial.call_deferred()
	# Disposition persistée (P2.16) : confort | artiste | minimal.
	var saved_layout := str(AppSettings.get_interface("editor_layout"))
	_apply_layout_preset(saved_layout)
	if _esc_menu != null and _esc_menu.has_method("sync_layout"):
		_esc_menu.sync_layout(saved_layout)

# --- Colonne gauche : outils --------------------------------------------------

func _populate_tools(host: VBoxContainer) -> void:
	var focus_tools: Array = [ToolsScript.SELECT, ToolsScript.PAN, ToolsScript.PROC_PATH, ToolsScript.PATH_BRUSH]
	if _path_focus:
		var focus_title := Label.new()
		focus_title.text = "MODE CHEMINS"
		focus_title.add_theme_font_size_override("font_size", 12)
		focus_title.add_theme_color_override("font_color", CartographerThemeScript.color("accent_light"))
		focus_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		host.add_child(focus_title)
	for group in ToolsScript.GROUP_ORDER:
		var defs: Array = []
		for def in ToolsScript.defs_in_group(group):
			if _path_focus and not focus_tools.has(str(def.get("id", ""))):
				continue
			defs.append(def)
		if defs.is_empty():
			continue
		_section(host, str(ToolsScript.GROUP_LABELS.get(group, group)))
		var grid := GridContainer.new()
		grid.columns = 1 if _path_focus else 4
		grid.add_theme_constant_override("h_separation", 3)
		grid.add_theme_constant_override("v_separation", 3)
		host.add_child(grid)
		for def in defs:
			var tool_id := str(def["id"])
			var btn := Button.new()
			btn.text = ("%s  %s" % [str(def["icon"]), str(def["label"])]) if _path_focus else str(def["icon"])
			btn.toggle_mode = true
			btn.tooltip_text = ToolsScript.tooltip(tool_id)
			btn.custom_minimum_size = Vector2(0, 40) if _path_focus else Vector2(46, 38)
			if _path_focus:
				btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			# Touche du raccourci affichée SUR le bouton (découverte sans survol,
			# façon outilspace Blender) — P1 « raccourcis visibles » du bilan.
			var shortcut := str(def.get("shortcut", "")).strip_edges()
			if not shortcut.is_empty() and not _path_focus:
				var keycap := Label.new()
				keycap.text = shortcut
				keycap.mouse_filter = Control.MOUSE_FILTER_IGNORE
				keycap.add_theme_font_size_override("font_size", 12)
				keycap.add_theme_color_override("font_color", CartographerThemeScript.color("muted"))
				keycap.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
				keycap.offset_left = -15.0
				keycap.offset_top = -16.0
				keycap.offset_right = -2.0
				keycap.offset_bottom = -1.0
				btn.add_child(keycap)
			btn.pressed.connect(func(): _set_tool(tool_id))
			_tool_buttons[tool_id] = btn
			grid.add_child(btn)

func _populate_snap(snap_option: OptionButton) -> void:
	for i in range(ToolsScript.SNAP_MODES.size()):
		var mode: Dictionary = ToolsScript.SNAP_MODES[i]
		snap_option.add_item(str(mode["label"]), i)
		snap_option.set_item_metadata(i, str(mode["id"]))
		if str(mode["id"]) == _snap_mode:
			snap_option.select(i)
	snap_option.item_selected.connect(func(index):
		_snap_mode = str(snap_option.get_item_metadata(index))
		_set_status("Aimantation : %s" % snap_option.get_item_text(index))
	)

# --- Colonne centrale : vue 3D -------------------------------------------------

func _create_engine(stack: Control) -> void:
	_engine = ComplexMapEngineScript.new()
	_engine.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_engine.editor_mode = true
	_engine.show_camera_diagnostics = false
	_engine.editor_pointer_pressed.connect(_on_pointer_pressed)
	_engine.editor_pointer_moved.connect(_on_pointer_moved)
	_engine.editor_pointer_released.connect(_on_pointer_released)
	_engine.view_changed.connect(_refresh_overlay)
	_engine.zoom_changed.connect(func(_z): _update_zoom_label())
	_engine.token_moved.connect(_on_engine_token_moved)
	stack.add_child(_engine)

	_overlay = OverlayScript.new()
	_overlay.show_navigation_help = false
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.set_context(_engine, doc)
	stack.add_child(_overlay)

func _build_generation_overlay() -> void:
	_gen_panel = PanelContainer.new()
	_gen_panel.set_anchors_preset(Control.PRESET_CENTER)
	_gen_panel.custom_minimum_size = Vector2(480, 104)
	_gen_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_gen_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_gen_panel.z_index = 300
	_gen_panel.visible = false
	_gen_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_gen_panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	_gen_panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	margin.add_child(box)
	_gen_label = Label.new()
	_gen_label.text = "Génération…"
	_gen_label.add_theme_font_size_override("font_size", 13)
	_gen_label.add_theme_color_override("font_color", CartographerThemeScript.color("accent_light"))
	box.add_child(_gen_label)
	_gen_bar = ProgressBar.new()
	_gen_bar.min_value = 0
	_gen_bar.max_value = 100
	_gen_bar.value = 0
	_gen_bar.show_percentage = true
	box.add_child(_gen_bar)

func _show_generation(title: String) -> void:
	if _gen_panel == null:
		return
	_gen_label.text = title
	_gen_bar.value = 0
	_gen_panel.visible = true

func _update_generation(value: float, label: String) -> void:
	if _gen_panel == null or not _gen_panel.visible:
		return
	_gen_bar.value = clampf(value, 0.0, 100.0)
	_gen_label.text = label

func _hide_generation() -> void:
	if _gen_panel != null:
		_gen_panel.visible = false

func _build_action_bar() -> void:
	var bar: HBoxContainer = %ActionBar

	_undo_btn = _icon_button(bar, "↶", "Annuler (Ctrl+Z)", func(): _do_undo())
	_redo_btn = _icon_button(bar, "↷", "Rétablir (Ctrl+Y)", func(): _do_redo())
	_icon_button(bar, "💾", "Enregistrer (Ctrl+S)", func(): save_now())
	_icon_button(bar, "⧉", "Dupliquer la sélection (Ctrl+D)", func(): doc.duplicate_selection())
	_icon_button(bar, "🗑", "Supprimer la sélection (Suppr)", func(): doc.remove_elements(doc.selection()))
	_icon_button(bar, "🕘", "Historique", func(): _open_history_panel())

	bar.add_child(VSeparator.new())
	var quick_btn := Button.new()
	quick_btn.text = "✨ Démarrage"
	quick_btn.tooltip_text = "Créer une carte agréable en un clic : village, forêt, camp ou maison, avec lumière et décor prêts."
	quick_btn.add_theme_font_size_override("font_size", 12)
	quick_btn.pressed.connect(func():
		_quick_menu.position = Vector2i(quick_btn.global_position + Vector2(0, quick_btn.size.y))
		_quick_menu.popup()
	)
	bar.add_child(quick_btn)
	_quick_menu = PopupMenu.new()
	_quick_menu.add_item("🏘  Village", 0)
	_quick_menu.add_item("🌲  Forêt", 1)
	_quick_menu.add_item("⛺  Camp", 2)
	_quick_menu.add_item("🏡  Une maison", 3)
	_quick_menu.id_pressed.connect(_on_quick_start)
	add_child(_quick_menu)

	var light_btn := Button.new()
	light_btn.text = "☀"
	light_btn.tooltip_text = "Ambiance rapide : applique un preset de lumière."
	light_btn.add_theme_font_size_override("font_size", 13)
	light_btn.pressed.connect(func():
		_lighting_menu.position = Vector2i(light_btn.global_position + Vector2(0, light_btn.size.y))
		_lighting_menu.popup()
	)
	bar.add_child(light_btn)
	_lighting_menu = PopupMenu.new()
	for preset_id in MapData.LIGHTING_PRESET_ORDER:
		var preset: Dictionary = MapData.get_lighting_preset(str(preset_id))
		var idx := _lighting_menu.item_count
		_lighting_menu.add_item(str(preset.get("label", preset_id)), idx)
		_lighting_menu.set_item_metadata(idx, str(preset_id))
	_lighting_menu.id_pressed.connect(_on_quick_lighting)
	add_child(_lighting_menu)

	_path_focus_btn = Button.new()
	_path_focus_btn.text = "🛤 Chemins"
	_path_focus_btn.toggle_mode = true
	_path_focus_btn.tooltip_text = "Mode focalisé chemins : masque tous les autres outils. Cliquez à nouveau pour tout réafficher."
	_path_focus_btn.add_theme_font_size_override("font_size", 12)
	_path_focus_btn.toggled.connect(_set_path_focus)
	bar.add_child(_path_focus_btn)
	_path_focus_btn.set_pressed_no_signal(_path_focus)

	bar.add_child(VSeparator.new())
	_icon_button(bar, "⬆", "Premier plan", func(): doc.bring_to_front())
	_icon_button(bar, "⬇", "Arrière-plan", func(): doc.send_to_back())
	_icon_button(bar, "⇤", "Aligner à gauche", func(): doc.align_selection("left"))
	_icon_button(bar, "⇥", "Aligner à droite", func(): doc.align_selection("right"))
	_icon_button(bar, "⤒", "Aligner en haut", func(): doc.align_selection("top"))
	_icon_button(bar, "⤓", "Aligner en bas", func(): doc.align_selection("bottom"))
	_icon_button(bar, "⇔", "Centrer horizontalement", func(): doc.align_selection("center_h"))
	_icon_button(bar, "⇕", "Centrer verticalement", func(): doc.align_selection("center_v"))
	_icon_button(bar, "↔", "Distribuer horizontalement", func(): doc.distribute_selection(true))
	_icon_button(bar, "↕", "Distribuer verticalement", func(): doc.distribute_selection(false))

	bar.add_child(VSeparator.new())
	_breadcrumb = HBoxContainer.new()
	_breadcrumb.add_theme_constant_override("separation", 2)
	bar.add_child(_breadcrumb)

	_status_badges = HBoxContainer.new()
	_status_badges.add_theme_constant_override("separation", 6)
	_status_badges.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_status_badges)

	_dirty_lbl = Label.new()
	_dirty_lbl.add_theme_font_size_override("font_size", 12)
	_status_badges.add_child(_dirty_lbl)

	_policy_chip = _make_status_chip("Manuelle")
	_status_badges.add_child(_policy_chip)
	_saved_ago_lbl = _make_status_chip("—")
	_status_badges.add_child(_saved_ago_lbl)
	_autosave_lbl = _make_status_chip("")
	_autosave_lbl.visible = false
	_status_badges.add_child(_autosave_lbl)
	_undo_depth_lbl = _make_status_chip("↶ 0")
	_status_badges.add_child(_undo_depth_lbl)

	_icon_button(bar, "−", "Dézoomer", func(): _engine.zoom_out())
	_zoom_lbl = Label.new()
	_zoom_lbl.text = "100%"
	_zoom_lbl.custom_minimum_size = Vector2(46, 0)
	_zoom_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zoom_lbl.add_theme_color_override("font_color", CartographerThemeScript.color("accent_light"))
	bar.add_child(_zoom_lbl)
	_icon_button(bar, "+", "Zoomer", func(): _engine.zoom_in())
	_icon_button(bar, "⟲", "Recadrer sur la carte", func():
		if _engine.has_method("request_fit_to_view"):
			_engine.request_fit_to_view()
		else:
			_engine.reset_zoom()
	)
	_icon_button(bar, "🎯", "Recadrer sur la sélection (F)", func(): _focus_selection())
	_icon_button(bar, "🧭", "Vue 3D : réinitialiser l'orbite (clic droit glissé = déplacer, Maj+clic droit = orbite, molette = zoom)", func():
		if _engine.has_method("reset_editor_camera"):
			_engine.reset_editor_camera()
		else:
			_engine.request_fit_to_view()
	)
	bar.add_child(VSeparator.new())
	# Palettes repliables (façon Blender/GIMP) : la carte occupe tout l'écran,
	# les panneaux se déplient à la demande.
	_icon_button(bar, "⚙", "Palette des options d'outil (S)", func(): _toggle_palette("opts"))
	_icon_button(bar, "🗂", "Palette bibliothèque de décors (B)", func(): _toggle_palette("lib"))
	_icon_button(bar, "📋", "Palette inspecteur / calques / carte (N)", func(): _toggle_palette("right"))
	bar.add_child(VSeparator.new())
	_icon_button(bar, "‹", "Zone précédente du monde", func(): _cycle_world_map(-1))
	_icon_button(bar, "›", "Zone suivante du monde", func(): _cycle_world_map(1))
	var test_btn := Button.new()
	test_btn.text = "▶ Tester"
	test_btn.tooltip_text = "Enregistre puis lance une session de jeu sur cette carte (et son monde si elle en a un)."
	test_btn.add_theme_font_size_override("font_size", 12)
	test_btn.pressed.connect(_test_current_map)
	bar.add_child(test_btn)
	_player_view_btn = Button.new()
	_player_view_btn.toggle_mode = true
	_player_view_btn.text = "👁 Vue joueur"
	_player_view_btn.tooltip_text = "Aperçu de ce que voit le groupe (nuit, lumières, brouillard). Non enregistré."
	_player_view_btn.add_theme_font_size_override("font_size", 12)
	_player_view_btn.toggled.connect(_on_player_view_toggled)
	bar.add_child(_player_view_btn)
	_icon_button(bar, "☰", "Menu éditeur (Échap)", func(): _open_esc_menu())
	_icon_button(bar, "?", "Aide rapide : parcours et raccourcis", func(): _open_help())
	_icon_button(bar, "✓", "Vérifier la carte (tailles, objets, eau, liens)", func(): _validate_map())
	_icon_button(bar, "📷", "Exporter une image PNG de la carte", func(): _open_export_image())

# --- Colonne droite : panneaux -------------------------------------------------

func _build_immersive_chrome() -> void:
	_immersive_header = VBoxContainer.new()
	_immersive_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_immersive_header.add_theme_constant_override("separation", 6)
	add_child(_immersive_header)
	_immersive_header.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_immersive_header.offset_left = 12.0
	_immersive_header.offset_right = -12.0
	_immersive_header.offset_top = 8.0

	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_immersive_header.add_child(top)
	var brand := Label.new()
	brand.text = "OpenQuest"
	brand.add_theme_font_override("font", preload("res://assets/fonts/ringbearer_medium.ttf"))
	brand.add_theme_font_size_override("font_size", 22)
	brand.add_theme_color_override("font_color", CartographerThemeScript.color("accent"))
	brand.add_theme_color_override("font_shadow_color", CartographerThemeScript.color("brand_shadow"))
	brand.add_theme_constant_override("shadow_offset_y", 2)
	top.add_child(brand)
	var subtitle := Label.new()
	subtitle.text = "   Éditeur de cartes 3D"
	subtitle.add_theme_color_override("font_shadow_color", CartographerThemeScript.color("brand_shadow"))
	subtitle.add_theme_constant_override("shadow_offset_y", 2)
	subtitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	subtitle.clip_text = true
	top.add_child(subtitle)
	var recenter := _immersive_header_button(top, "⌖ Recentrer", "Recentrer et afficher toute la carte", func():
		if _engine != null:
			_engine.reset_editor_camera()
	)
	recenter.name = "RecenterMapButton"
	_immersive_save = _immersive_header_button(top, "Enregistrer", "Enregistrer (Ctrl+S)", save_now)
	var test := _immersive_header_button(top, "Tester", "Enregistrer puis ouvrir une session de test", _test_current_map)
	test.add_theme_stylebox_override("normal", _immersive_surface(CartographerThemeScript.color("button_accent_bg"), CartographerThemeScript.color("button_accent_border"), 6, 8))
	_immersive_header_button(top, "⚙ Paramètres", "Graphismes, compteur FPS, touches et langue (F10)", _open_parametres)

	var location := PanelContainer.new()
	location.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	location.add_theme_stylebox_override("panel", _immersive_surface(CartographerThemeScript.color("header_alpha"), CartographerThemeScript.color("border"), 8, 6))
	_immersive_header.add_child(location)
	_breadcrumb.reparent(location)

	_commands = VBoxContainer.new()
	_commands.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_immersive_header.add_child(_commands)
	var advanced := PanelContainer.new()
	advanced.add_theme_stylebox_override("panel", _immersive_surface(CartographerThemeScript.color("advanced_alpha"), CartographerThemeScript.color("border"), 8, 5))
	_commands.add_child(advanced)
	var command_rows := VBoxContainer.new()
	advanced.add_child(command_rows)
	var action_scroll: ScrollContainer = %ActionBarScroll
	action_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	action_scroll.custom_minimum_size.y = 62.0
	var status_row := _status_lbl.get_parent()
	action_scroll.reparent(command_rows)
	status_row.reparent(command_rows)
	_hint_lbl.reparent(command_rows)
	_reown_recursive(action_scroll)
	_reown_recursive(status_row)
	_reown_recursive(_hint_lbl)
	_immersive_header.resized.connect(func():
		_left_scroll.offset_top = _immersive_header.get_rect().end.y + 8.0
	)

	_immersive_dock = PanelContainer.new()
	_immersive_dock.add_theme_stylebox_override("panel", _immersive_surface(CartographerThemeScript.color("dock_alpha"), CartographerThemeScript.color("border"), 14, 6))
	add_child(_immersive_dock)
	_immersive_dock.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_immersive_dock.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_immersive_dock.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_immersive_dock.offset_bottom = -22.0
	_immersive_dock.offset_top = -86.0
	_immersive_dock.item_rect_changed.connect(func(): _fit_tool_options.call_deferred())
	var dock := HBoxContainer.new()
	dock.add_theme_constant_override("separation", 2)
	_immersive_dock.add_child(dock)
	for entry in [[ToolsScript.SELECT, "Sélection"], [ToolsScript.TERRAIN_HEIGHT, "Relief"],
			[ToolsScript.GROUND_MATERIAL, "Sol"], [ToolsScript.WATER_PAINT, "Eau"],
			[ToolsScript.HOUSE_3D, "Construction"], [ToolsScript.MESH, "Objets"]]:
		var id: String = entry[0]
		var button := Button.new()
		button.text = entry[1]
		var icon_path := str(_icon_manifest.get(id, ""))
		if not icon_path.is_empty():
			button.icon = load(icon_path) as Texture2D
		button.set_meta("skip_button_sizing", true)
		button.expand_icon = true
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		button.add_theme_constant_override("icon_max_width", 22)
		button.custom_minimum_size = Vector2(108, 52)
		button.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		button.toggle_mode = true
		button.tooltip_text = ToolsScript.hint(id)
		button.pressed.connect(_on_dock_tool_pressed.bind(id))
		dock.add_child(button)
		_immersive_buttons[id] = button
	# « Plus d'outils » (A) accessible depuis le dock : le panneau « Commandes »
	# (colonne de gauche) a été supprimé, ce bouton garde l'accès au volant complet.
	var more_tools := Button.new()
	more_tools.text = "+"
	more_tools.tooltip_text = "Plus d'outils (A)"
	more_tools.custom_minimum_size = Vector2(52, 52)
	more_tools.set_meta("skip_button_sizing", true)
	more_tools.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	more_tools.add_theme_font_size_override("font_size", 20)
	more_tools.pressed.connect(func(): _open_flyout(more_tools))
	dock.add_child(more_tools)

func _immersive_header_button(parent: Control, label: String, tooltip: String, action: Callable) -> Button:
	var button := _text_button(parent, label, action)
	button.set_meta("skip_button_sizing", true)
	button.size_flags_horizontal = Control.SIZE_SHRINK_END
	button.custom_minimum_size.y = 32.0
	button.tooltip_text = tooltip
	return button

func _immersive_surface(background: Color, border: Color, radius: int, padding: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, padding)
	return style

func _on_dock_tool_pressed(id: String) -> void:
	if id == ToolsScript.MESH:
		if not _palette_lib:
			_prop_category = "objects3d"
			_refresh_asset_library()
		_toggle_palette("lib")
	elif id == ToolsScript.WATER_PAINT:
		# Eau : palette d'outils dédiée (rivière / lac / peinture) au-dessus du
		# dock — accès direct depuis la barre d'outils principale.
		_set_palette("lib", false)
		var button: Button = _immersive_buttons[id]
		_flyout.setup({"Eau": _flyout_tools([
			ToolsScript.WATER_RIVER, ToolsScript.WATER_LAKE, ToolsScript.WATER_PAINT,
		])})
		_flyout.open_at(Vector2(
			maxf(8.0, button.global_position.x - 90.0),
			maxf(4.0, button.global_position.y - 250.0)))
	elif id == ToolsScript.HOUSE_3D:
		_set_palette("lib", false)
		var button: Button = _immersive_buttons[id]
		_flyout.setup({"Construction": _flyout_tools(BUILD_TOOLS)})
		_flyout.open_at(Vector2(button.global_position.x, maxf(4.0, button.global_position.y - 326.0)))
	else:
		_set_palette("lib", false)
		_set_tool(id)
		if id != ToolsScript.SELECT:
			_set_palette("opts", true)
	_sync_dock_buttons()

func _sync_dock_buttons() -> void:
	for id in _immersive_buttons:
		var active: bool = _tool == id
		if id == ToolsScript.MESH:
			active = _palette_lib or _tool in [ToolsScript.MESH, ToolsScript.PROP, ToolsScript.TEMPLATE]
		elif id == ToolsScript.HOUSE_3D:
			active = _tool in BUILD_TOOLS
		(_immersive_buttons[id] as Button).set_pressed_no_signal(active)

func _bind_docks() -> void:
	_inspector = %Inspector
	_inspector.set_document(doc)
	_inspector.focus_requested.connect(_focus_element)
	_inspector.unlink_requested.connect(func(a, b): doc.unlink_elements(a, b))
	_inspector.child_map_requested.connect(_on_child_map_requested)
	# Garde : le signal peut être retiré/ajouté par les vagues de refonte de
	# l'inspecteur — ne jamais casser la connexion au démarrage.
	if _inspector.has_signal("create_interior_requested"):
		_inspector.create_interior_requested.connect(_on_create_interior_requested)
	_inspector.open_map_requested.connect(_on_open_map_requested)
	_inspector.link_mode_requested.connect(func(id):
		_link_source = id
		_set_tool(ToolsScript.LINK)
		_set_status("Cliquez l'élément cible pour créer le lien.")
	)

	_outliner = %Outliner
	_outliner.set_document(doc)
	_outliner.focus_requested.connect(_focus_element)

	_world_panel = %Monde
	_world_panel.open_map_requested.connect(_on_open_map_requested)
	if _world_panel.has_method("set_editor_root"):
		_world_panel.set_editor_root(self)
	_world_panel.visibility_changed.connect(func():
		if _world_panel.visible:
			_world_panel.refresh()
	)
	if _right_tabs:
		_right_tabs.tab_changed.connect(_on_right_tab_changed)
		# Palette fermée → panneaux non reconstruits ; à l'ouverture on rafraîchit
		# l'onglet actif pour ne jamais afficher d'état périmé.
		_right_tabs.visibility_changed.connect(func():
			if _right_tabs.visible:
				_on_right_tab_changed(_right_tabs.current_tab))

	_bind_settings_tab()
	_bind_library_tab()
	_bind_history_tab()

func _on_right_tab_changed(index: int) -> void:
	if _world_panel == null or _right_tabs == null:
		return
	# Les panneaux cachés ne sont plus reconstruits à chaque édition : on les
	# rafraîchit quand leur onglet devient actif (sinon valeurs périmées).
	var current := _right_tabs.get_current_tab_control()
	if current == _inspector and _inspector != null:
		_inspector.rebuild()
	elif current == _outliner and _outliner != null:
		_outliner.refresh_selection()
	if current == _world_panel:
		_world_panel.refresh()
		if not bool(_world_panel.get("_has_fitted")):
			_world_panel.call_deferred("fit_view")

func _on_viewport_size_changed() -> void:
	_layout_force = true
	_on_editor_resized()

func _on_editor_resized() -> void:
	# Debounce : ignorer les micro-variations (focus SubViewport / clic carte).
	var measured := _measure_layout_size()
	if not _layout_force \
			and absf(measured.x - _layout_applied_size.x) < 6.0 \
			and absf(measured.y - _layout_applied_size.y) < 6.0:
		return
	_apply_responsive_layout()

## Surface client réelle de l'éditeur (jamais un ratio 16:9 déduit).
func _measure_layout_size() -> Vector2:
	var s := size
	if s.x >= 80.0 and s.y >= 60.0:
		return s
	var vp := get_viewport()
	if vp:
		var vr := vp.get_visible_rect().size
		if vr.x >= 80.0 and vr.y >= 60.0:
			return vr
	return s

## Calcule docks et chrome d'après la largeur ET la hauteur client actuelles.
func _apply_responsive_layout() -> void:
	if _split_outer == null:
		return
	var measured := _measure_layout_size()
	var total := measured.x
	var total_h := measured.y
	if total < 80.0:
		_layout_retry += 1
		if _layout_retry < 12:
			call_deferred("_apply_responsive_layout")
		return
	_layout_retry = 0

	if not _layout_force \
			and absf(total - _layout_applied_size.x) < 6.0 \
			and absf(total_h - _layout_applied_size.y) < 6.0:
		return

	# Dimensions fixes du plan « Cartographer's Desk » : barre d'outils 52 px,
	# inspecteur 310 px. On resserre seulement en fenêtre étroite.
	var left_w := 56.0
	var right_w := 310.0
	if total < 1200.0:
		right_w = 260.0
	if total < 1000.0:
		right_w = 220.0

	# Toujours laisser de la place au centre + aux deux docks.
	var min_center := clampf(total * 0.28, 120.0, 280.0)
	var max_side := maxf(0.0, (total - min_center) * 0.5)
	left_w = minf(left_w, max_side)
	right_w = minf(right_w, max_side)
	if not _editable:
		left_w = 0.0
		right_w = 0.0

	_dock_left_w = left_w
	_dock_right_w = right_w
	_layout_applied_size = measured
	_layout_force = false

	if _left_scroll:
		_left_scroll.custom_minimum_size = Vector2(left_w if left_w > 1.0 else 0.0, 0)
		_left_scroll.offset_right = _left_scroll.offset_left + (250.0 if _path_focus else left_w)
		_left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if _right_tabs:
		_right_tabs.custom_minimum_size = Vector2(right_w if right_w > 1.0 else 0.0, 0)
		# Palette flottante : sa visibilité dépend des préférences de palette.
		_right_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_apply_palette_visibility()

	# split_offset depuis la largeur ÉDITEUR mesurée (pas size interne stale).
	if _editable:
		# NB : split_offset s'AJOUTE à la largeur minimale du premier enfant —
		# le bandeau gauche se dimensionne déjà par son min (56 px), donc 0.
		_split_outer.split_offset = 0
		# La palette droite flotte AU-DESSUS de la vue : elle ne prend plus de
		# place dans le split — le centre reçoit toute la largeur restante.
		if _right_tabs != null and _right_tabs.get_parent() == _split_inner:
			var center_w := maxf(total - left_w - right_w, min_center)
			_split_inner.split_offset = int(center_w)
		else:
			_split_inner.split_offset = 0
	else:
		_split_outer.split_offset = 0
		if _split_inner:
			_split_inner.split_offset = 0

	_adapt_tool_chrome(total, total_h)

func _adapt_tool_chrome(total_w: float, total_h: float = 800.0) -> void:
	var btn_w := 46.0
	var btn_h := 38.0
	# Barre d'outils VERTICALE façon Blender : une seule colonne dans le
	# bandeau de 56 px — jamais de grille qui élargit le bandeau.
	var cols := 1
	if total_w < 1280.0 or total_h < 720.0:
		btn_w = 42.0
		btn_h = 34.0
	if total_w < 980.0 or total_h < 600.0:
		btn_w = 38.0
		btn_h = 32.0
	if total_w < 820.0:
		btn_w = 34.0
		btn_h = 30.0
	for btn in _tool_buttons.values():
		if btn is Button:
			(btn as Button).custom_minimum_size = Vector2(btn_w, btn_h)
	var tool_host := get_node_or_null("%ToolHost")
	if tool_host:
		for child in tool_host.get_children():
			if child is GridContainer:
				(child as GridContainer).columns = cols
	elif _left_panel:
		for child in _left_panel.get_children():
			if child is GridContainer:
				(child as GridContainer).columns = cols
	var mini_h := 110.0
	if total_h < 720.0 or total_w < 1280.0:
		mini_h = 90.0
	if total_h < 600.0:
		mini_h = 70.0
	if _minimap and _minimap.has_method("set_preferred_height"):
		_minimap.call("set_preferred_height", mini_h)
	elif _minimap:
		_minimap.custom_minimum_size = Vector2(0, mini_h)
	if _viewport_frame:
		# Hauteur min du viewport central : proportion de la hauteur client,
		# jamais une constante calée sur 16:9.
		var frame_min_h := clampf(total_h * 0.35, 80.0, 160.0) if total_h > 0.0 else 80.0
		_viewport_frame.custom_minimum_size = Vector2(80, frame_min_h)

func _wrap_scroll(content: Control, tab_name: String) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.name = tab_name
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	return scroll

# ===========================================================================
# Onglet « Carte »
# ===========================================================================

func _bind_settings_tab() -> void:
	_settings_panel = %Settings
	_settings_widgets = _settings_panel.widgets
	_settings_panel.import_background_pressed.connect(func(): _file_dialog.popup_centered(Vector2i(760, 500)))
	_settings_panel.import_overlay_pressed.connect(func(): _overlay_dialog.popup_centered(Vector2i(760, 500)))
	_settings_panel.remove_background_pressed.connect(_remove_background)
	_settings_panel.size_changed.connect(_on_size_changed)
	_settings_panel.grid_changed.connect(_on_grid_changed)
	_settings_panel.measure_changed.connect(_on_measure_changed)
	_settings_panel.fog_setting_changed.connect(_on_fog_setting_changed)
	_settings_panel.los_changed.connect(_on_los_changed)
	_settings_panel.fog_hide_all_pressed.connect(func(): doc.set_fog_cells([], "Brouillard total"))
	_settings_panel.fog_reveal_all_pressed.connect(func(): doc.reveal_all_fog())
	_settings_panel.render_style_changed.connect(_on_render_style_changed)
	_settings_panel.ground_mode_changed.connect(_on_ground_mode_changed)
	_settings_panel.water_changed.connect(_on_water_changed)
	_settings_panel.ambient_fx_changed.connect(_on_ambient_fx_changed)
	_settings_panel.vegetation_changed.connect(_on_vegetation_changed)
	_settings_panel.perspective_changed.connect(_on_perspective_changed)
	_settings_panel.atmosphere_changed.connect(_on_atmosphere_changed)
	_settings_panel.lighting_changed.connect(_on_lighting_changed)
	_settings_panel.night_mode_changed.connect(_on_night_mode_changed)
	_settings_panel.clear_light_reveal_pressed.connect(func():
		doc.clear_light_reveal()
		_sync_engine()
		_set_status("Zones éclairées effacées.")
	)
	_settings_panel.show_links_toggled.connect(func(on):
		_overlay.show_links = on and not _player_view
		_refresh_overlay()
	)
	_settings_panel.show_ids_toggled.connect(func(on):
		_overlay.show_ids = on
		_refresh_overlay()
	)
	_settings_panel.show_vision_toggled.connect(func(on):
		_overlay.show_vision = on
		_refresh_vision_preview()
	)
	_settings_panel.save_policy_changed.connect(func(policy, label):
		_save_policy = policy
		if _save_policy == SAVE_INTERVAL:
			_autosave_timer.start(_save_interval)
		else:
			_autosave_timer.stop()
		_set_status("Politique de sauvegarde : %s" % label)
		_refresh_status_badges()
		if _esc_menu and _esc_menu.has_method("sync_policy"):
			_esc_menu.sync_policy(_save_policy)
	)
	_settings_panel.export_json_pressed.connect(func(): _export_dialog.popup_centered(Vector2i(760, 500)))
	_settings_panel.import_json_pressed.connect(func(): _import_dialog.popup_centered(Vector2i(760, 500)))


# ===========================================================================
# Onglet « Bibliothèque »
# ===========================================================================

func _bind_library_tab() -> void:
	_library_panel = %Library
	_asset_hint = _library_panel.asset_hint
	_asset_category_row = _library_panel.asset_category_row
	_asset_grid = _library_panel.asset_grid
	_asset_search = _library_panel.asset_search
	_asset_filter_row = _library_panel.asset_filter_row
	if _asset_search != null:
		_asset_search.text_changed.connect(func(text):
			_object3d_search = text.strip_edges().to_lower()
			if _prop_category == "objects3d":
				_refresh_asset_library()
		)
	_effect_list = _library_panel.effect_list
	_template_list = _library_panel.template_list
	_settings_widgets["member_grid"] = _library_panel.member_grid
	_settings_widgets["marker_box"] = _library_panel.marker_box
	_settings_widgets["tile_box"] = _library_panel.tile_box
	_library_panel.import_assets_pressed.connect(func(): _asset_dialog.popup_centered(Vector2i(820, 560)))
	_library_panel.refresh_assets_pressed.connect(_refresh_asset_library)
	_library_panel.member_token_pressed.connect(func(index):
		_member_index = index
		_set_tool(ToolsScript.TOKEN)
	)
	_library_panel.effect_preset_pressed.connect(func(preset_id):
		_effect_preset = preset_id
		_set_tool(ToolsScript.EFFECT)
	)
	_library_panel.trigger_all_effects_pressed.connect(_trigger_all_effects)
	_library_panel.save_template_pressed.connect(_prompt_save_template)
	_library_panel.refresh_templates_pressed.connect(_refresh_templates)
	_move_library_to_bottom()

# ===========================================================================
# Palettes flottantes (façon Blender / GIMP)
# ===========================================================================
#
# La carte 3D occupe TOUTE la fenêtre : les panneaux ne prennent plus de
# place dans la mise en page — ils recouvrent la vue et se déplient à la
# demande, comme les docks de GIMP ou le N-panel de Blender.
#   N = palette droite (Inspecteur / Calques / Carte / Monde)
#   B = bibliothèque de décors (déjà en place)
#   S = options de l'outil actif

## Palettes repliables : droite (inspecteur), bibliothèque, options d'outil.
var _palette_right: bool = false
var _palette_lib: bool = false
var _palette_opts: bool = false
var _options_bar = null
## Conteneurs déplaçables des palettes (clé -> MapEditorDraggablePalette).
var _palette_wrappers: Dictionary = {}

func _apply_palette_visibility() -> void:
	var show_ui := _editable and not _ui_hidden
	var show_right := show_ui and _palette_right and not _path_focus
	_left_scroll.visible = show_ui and (_commands_open or _path_focus)
	if _immersive_header != null:
		_immersive_header.visible = show_ui
		_immersive_dock.visible = show_ui and not _path_focus
		_commands.visible = _commands_open
	if _right_tabs != null:
		_right_tabs.visible = show_right
	if _palette_wrappers.has("right"):
		(_palette_wrappers["right"] as CanvasItem).visible = show_right
	if _library_dock != null and _library_dock is CanvasItem:
		(_library_dock as CanvasItem).visible = show_ui and _palette_lib
	if _options_bar != null and _options_bar is CanvasItem:
		(_options_bar as CanvasItem).visible = show_ui and _palette_opts and not _palette_lib \
			and not _path_focus and _tool_options.get_child_count() > 0
	_sync_dock_buttons()

## État courant d'une palette.
func _palette_open(which: String) -> bool:
	match which:
		"right":
			return _palette_right
		"lib":
			return _palette_lib
		_:
			return _palette_opts

## Ouvre/ferme une palette (raccourcis N / B / S, boutons, ✕ des palettes).
func _set_palette(which: String, open: bool) -> void:
	match which:
		"right":
			_palette_right = open
			_set_status("Palette droite : %s." % ("ouverte" if open else "fermée"))
		"lib":
			_palette_lib = open
			_set_status("Bibliothèque : %s." % ("ouverte" if open else "fermée"))
		"opts":
			_palette_opts = open
			_set_status("Options d'outil : %s." % ("ouvertes" if open else "fermées"))
	_apply_palette_visibility()

func _toggle_palette(which: String) -> void:
	_set_palette(which, not _palette_open(which))

## Positionne un panneau en palette flottante **déplaçable** (glisser la barre
## de titre) au-dessus de la carte. `key` = "right"/"lib"/"opts".
func _float_palette(panel: Control, preset: int, size: Vector2,
		title: String, key: String) -> Control:
	if panel == null:
		return null
	if panel.get_parent() != null:
		panel.get_parent().remove_child(panel)
	var palette: Control = MapEditorDraggablePaletteScript.new()
	add_child(palette)
	# Re-propriéter le sous-arbre : après un déplacement manuel, le cache des
	# noms de scène uniques (%) ne suit plus — `owner` doit être réaffirmé.
	if palette.has_method("setup"):
		palette.setup(title, panel)
	else:
		palette.add_child(panel)
	_reown_recursive(palette)
	palette.set_anchors_and_offsets_preset(preset)
	# Minimum modeste : les palettes sont redimensionnables (poignée ◢).
	palette.custom_minimum_size = Vector2(220.0, 120.0)
	palette.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	palette.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_palette_wrappers[key] = palette
	if palette.has_signal("close_pressed"):
		palette.close_pressed.connect(func(): _set_palette(key, false))
	return palette

## Réaffirme `owner = self` sur tout un sous-arbre (garde les `%` résolubles).
func _reown_recursive(node: Node) -> void:
	if node != self:
		node.owner = self
	for child in node.get_children():
		_reown_recursive(child)

## Déplace la bibliothèque depuis l'onglet droit vers un dock inférieur
## (direction artistique « Cartographer's Desk » : la bibliothèque est en bas).
func _move_library_to_bottom() -> void:
	if _library_panel == null or _right_tabs == null or _center_column == null:
		return
	var biblio_tab: Node = _library_panel.get_parent()
	if biblio_tab == null or biblio_tab.get_parent() != _right_tabs:
		return
	_right_tabs.remove_child(biblio_tab)
	biblio_tab.visible = true
	biblio_tab.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Palette flottante déplaçable en bas de la carte (touche B).
	var palette := _float_palette(biblio_tab, Control.PRESET_BOTTOM_WIDE,
		Vector2(0, 220), "Bibliothèque de décors", "lib")
	if palette != null:
		palette.offset_left = 12.0
		palette.offset_top = -326.0
		palette.offset_right = -12.0
		palette.offset_bottom = -94.0
	_library_dock = palette

## Ancre les réglages contextuels au-dessus du dock.
func _move_tool_options_above_dock() -> void:
	if _tool_options == null or _center_column == null:
		return
	var stack := VBoxContainer.new()
	stack.name = "OptionsStack"
	stack.add_theme_constant_override("separation", 6)
	_tool_options.get_parent().remove_child(_tool_options)
	stack.add_child(_tool_options)
	var left_panel := get_node_or_null("%LeftPanel")
	if left_panel != null:
		for child in left_panel.get_children():
			if child.name == "ToolHost":
				continue
			child.hide()
			left_panel.remove_child(child)
			stack.add_child(child)
	var palette := _float_palette(stack, Control.PRESET_CENTER_BOTTOM,
		Vector2(360, 0), "Options de l'outil", "opts")
	if palette != null:
		palette.offset_left = -180.0
		palette.offset_right = 180.0
		palette.offset_top = -94.0
		palette.offset_bottom = -94.0
		palette.custom_minimum_size = Vector2(220, 0)
		palette.grow_vertical = Control.GROW_DIRECTION_BEGIN
		palette.get_node("PaletteStack/TitleBar/CloseButton").set_meta("skip_button_sizing", true)
		palette.minimum_size_changed.connect(func(): _fit_tool_options.call_deferred())
	_options_bar = palette

func _fit_tool_options() -> void:
	# Une palette déplacée manuellement conserve sa position et sa taille.
	if _options_bar == null or _immersive_dock == null or _options_bar.anchor_bottom != 1.0:
		return
	var minimum: Vector2 = _options_bar.get_combined_minimum_size()
	_options_bar.size.y = minimum.y
	_options_bar.position.x = clampf(_immersive_dock.position.x + 42.0, 8.0,
		maxf(8.0, size.x - _options_bar.size.x - 8.0))
	_options_bar.position.y = _immersive_dock.position.y - _options_bar.size.y - 9.0

func _bind_history_tab() -> void:
	var panel = %History
	panel.undo_pressed.connect(_do_undo)
	panel.redo_pressed.connect(_do_redo)
	_history_list = panel.history_list
	_history_panel = panel
	_move_history_to_floating()

## Sort l'historique du dock droit pour en faire un panneau flottant
## (direction artistique : l'historique ne mérite pas un onglet permanent).
func _move_history_to_floating() -> void:
	if _history_panel == null or _right_tabs == null:
		return
	var hist_tab: Node = _history_panel.get_parent()
	if hist_tab == null or hist_tab.get_parent() != _right_tabs:
		return
	_right_tabs.remove_child(hist_tab)
	_history_floating_panel = MapEditorFloatingPanelScript.new()
	_history_floating_panel.setup("Historique", hist_tab)
	add_child(_history_floating_panel)

func _open_history_panel() -> void:
	if _history_floating_panel == null:
		return
	_history_floating_panel.open_at(Vector2(360, 80))

# ===========================================================================
# Dialogues
# ===========================================================================

func _build_dialogs() -> void:
	_file_dialog = _make_file_dialog("Importer une battlemap", FileDialog.FILE_MODE_OPEN_FILE,
		["*.png ; Images PNG", "*.jpg, *.jpeg ; Images JPEG", "*.webp ; Images WebP"])
	_file_dialog.file_selected.connect(_on_background_imported)

	_overlay_dialog = _make_file_dialog("Importer un calque d'élévation", FileDialog.FILE_MODE_OPEN_FILE,
		["*.png ; Images PNG", "*.webp ; Images WebP"])
	_overlay_dialog.file_selected.connect(_on_overlay_imported)

	_export_dialog = _make_file_dialog("Exporter la carte", FileDialog.FILE_MODE_SAVE_FILE, ["*.json ; Carte JSON"])
	_export_dialog.file_selected.connect(_on_export_selected)
	_export_image_dialog = _make_file_dialog("Exporter une image de la carte", FileDialog.FILE_MODE_SAVE_FILE, ["*.png ; Image PNG"])
	_export_image_dialog.file_selected.connect(_on_export_image_selected)

	_import_dialog = _make_file_dialog("Importer une carte", FileDialog.FILE_MODE_OPEN_FILE, ["*.json ; Carte JSON"])
	_import_dialog.file_selected.connect(_on_import_selected)

	_asset_dialog = _make_file_dialog("Importer des décors", FileDialog.FILE_MODE_OPEN_FILES,
		["*.png ; Images PNG (fond transparent)", "*.webp ; Images WebP", "*.jpg, *.jpeg ; Images JPEG"])
	_asset_dialog.files_selected.connect(_on_assets_imported)

	_help_dialog = AcceptDialog.new()
	_help_dialog.title = "Aide — éditeur de carte 2.5D"
	add_child(_help_dialog)
	var help_box := VBoxContainer.new()
	help_box.custom_minimum_size = Vector2(680, 540)
	_help_dialog.add_child(help_box)
	var help_text := RichTextLabel.new()
	help_text.bbcode_enabled = true
	help_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	help_text.text = """[b]Parcours rapide[/b]
1. [b]Carte[/b] : choisis le [i]Type de sol[/i] « Terrain 3D ».
2. Peins le relief (⛰ [b]U[/b]) puis les matières (🟫 [b]Y[/b]) ; règle l'eau et l'ambiance (onglet Carte).
3. Onglet [b]Biblio → 🧊 Objets 3D[/b] : pose bâtiments, toits et façades (aimantation automatique).
4. Onglet [b]Monde[/b] : ajoute des zones (＋ Zone), relie leurs bords, puis [b]▶ Tester[/b].

[b]Astuces[/b]
• Les toits/facades se posent sur le bâtiment le plus proche (case « Aimantation » dans les options de l'outil).
• Un module peut être pivoté : sélection → rotation dans l'inspecteur, ou [b]R[/b] avant la pose.
• Sur le plan Monde : clic sur un point d'accroche = éditer le lien, clic droit = le retirer.
• Toits et façades héritent de la rotation du bâtiment.

[b]Raccourcis[/b]
[b]V[/b] sélection · [b]B[/b] brosse · [b]Y[/b] sol · [b]U[/b] relief · [b]P[/b] décor · [b]R[/b] pivoter
[b]Ctrl+S[/b] enregistrer · [b]Ctrl+Z / Ctrl+Y[/b] annuler/rétablir · [b]Suppr[/b] supprimer
[b]Molette[/b] zoom · [b]Espace+glisser[/b] déplacer la vue · [b]Échap[/b] menu / annuler un tracé
[b]F[/b] cadrer la sélection · [b]M[/b] (session) carte du monde

[b]Aide complète[/b] : docs/GUIDE_CARTE_25D.md et docs/MAP_EDITOR.md"""
	help_box.add_child(help_text)
	_help_dialog.confirmed.connect(func(): _help_dialog.hide())

	_validate_dialog = AcceptDialog.new()
	_validate_dialog.title = "Vérification de la carte"
	add_child(_validate_dialog)
	var validate_box := VBoxContainer.new()
	validate_box.custom_minimum_size = Vector2(560, 360)
	_validate_dialog.add_child(validate_box)
	_validate_text = RichTextLabel.new()
	_validate_text.bbcode_enabled = true
	_validate_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	validate_box.add_child(_validate_text)

	_template_name_dialog = %TemplateNameDialog
	_template_name_input = %TemplateNameInput
	_template_name_dialog.confirmed.connect(_on_template_name_confirmed)

	_esc_menu = %EscMenu
	_esc_menu.save_pressed.connect(save_now)
	_esc_menu.undo_pressed.connect(_do_undo)
	_esc_menu.redo_pressed.connect(_do_redo)
	_esc_menu.fit_view_pressed.connect(func():
		if _engine and _engine.has_method("request_fit_to_view"):
			_engine.request_fit_to_view()
		elif _engine:
			_engine.reset_zoom()
	)
	_esc_menu.clear_selection_pressed.connect(func(): doc.clear_selection())
	_esc_menu.settings_pressed.connect(_open_parametres)
	_esc_menu.tutorial_pressed.connect(_start_tutorial)
	_esc_menu.layout_selected.connect(_on_layout_selected)
	_esc_menu.import_json_pressed.connect(func(): _import_dialog.popup_centered(Vector2i(760, 500)))
	_esc_menu.export_json_pressed.connect(func(): _export_dialog.popup_centered(Vector2i(760, 500)))
	_esc_menu.save_policy_selected.connect(func(policy, label):
		_save_policy = policy
		if _save_policy == SAVE_INTERVAL:
			_autosave_timer.start(_save_interval)
		else:
			_autosave_timer.stop()
		_set_status("Sauvegarde : %s" % label)
		_refresh_status_badges()
	)
	_esc_menu.sync_policy(_save_policy)

func _make_file_dialog(title: String, mode: int, filters: Array) -> FileDialog:
	var dialog := FileDialog.new()
	dialog.title = title
	dialog.file_mode = mode
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(filters)
	dialog.ok_button_text = "Enregistrer" if mode == FileDialog.FILE_MODE_SAVE_FILE else "Ouvrir"
	dialog.cancel_button_text = "Annuler"
	add_child(dialog)
	return dialog

# ===========================================================================
# Machine à états d'outils
# ===========================================================================

func _generate_blender_path_patch() -> void:
	if _last_path_points.size() < 2:
		_set_status("Patch Blender : dessinez d'abord un chemin.")
		return
	var blender := OS.get_environment("BLENDER_BIN")
	if blender.is_empty():
		blender = "C:\\Program Files\\Blender Foundation\\Blender 4.5\\blender.exe"
	if not FileAccess.file_exists(blender):
		_set_status("Patch Blender : Blender introuvable. Définissez BLENDER_BIN.")
		return
	var script_path := ProjectSettings.globalize_path("res://../tools/blender/generate_path_patch.py")
	if not FileAccess.file_exists(script_path):
		_set_status("Patch Blender : générateur introuvable.")
		return
	var blend := OS.get_environment("BLENDER_PATH_BLEND")
	if blend.is_empty():
		blend = ProjectSettings.globalize_path(
			"res://../_tmp_path_asset/Geometry nodes- Path through grass/GeoNodesStonePath_End.blend")
	if not FileAccess.file_exists(blend):
		_set_status("Patch Blender : source .blend introuvable (BLENDER_PATH_BLEND).")
		return
	var json_path := ProjectSettings.globalize_path("user://blender_path_points.json")
	var json_points: Array = []
	for p in _last_path_points:
		json_points.append([float(p.x), float(p.y)])
	var f := FileAccess.open(json_path, FileAccess.WRITE)
	if f == null:
		_set_status("Patch Blender : écriture du tracé impossible.")
		return
	f.store_string(JSON.stringify(json_points))
	f.close()
	var out_path := ProjectSettings.globalize_path("user://generated_path.glb")
	_set_status("Patch Blender : génération Geometry Nodes…")
	var args := PackedStringArray([
		"-b", "--python", script_path, "--",
		"--blend", blend,
		"--points-file", json_path,
		"--out", out_path,
	])
	var output: Array = []
	var code := OS.execute(blender, args, output, true)
	if code != 0 or not FileAccess.file_exists(out_path):
		var detail := "\n".join(output.slice(maxi(0, output.size() - 3)))
		_set_status("Patch Blender : échec (code %d). %s" % [code, detail])
		return
	# Le patch Blender remplace le chemin peint : on retire la dernière
	# transaction de peinture pour éviter un chemin 3D qui traverse la terre.
	if _last_path_painted and doc.undo_depth() > 0:
		doc.undo()
		_last_path_painted = false
	var cx := 0.0
	var cy := 0.0
	for p in _last_path_points:
		cx += float(p.x)
		cy += float(p.y)
	cx /= float(_last_path_points.size())
	cy /= float(_last_path_points.size())
	doc.add_element({
		"x": cx, "y": cy, "w": 12.0, "h": 7.0,
		"asset": "user://generated_path.glb",
		"elevation": 0.02,
		"followTerrain": true, "tiltToTerrain": false,
		"label": "Patch Blender généré", "layer": 1,
		"display": {"rotation": 0.0, "scale": 1.0},
	}, "mesh", "Patch Blender généré")
	_sync_engine()
	_set_status("Patch Blender généré et posé.")

func _set_path_focus(on: bool) -> void:
	_path_focus = on
	if _path_focus_btn != null:
		_path_focus_btn.set_pressed_no_signal(on)
	var host := get_node_or_null("%ToolHost")
	if host != null:
		for child in host.get_children():
			child.queue_free()
		_tool_buttons.clear()
		_populate_tools(host as VBoxContainer)
	if _right_tabs != null:
		_right_tabs.visible = (not on) and _editable and _palette_right
	if _path_panel != null:
		_path_panel.visible = on
		_path_panel.set_path_focus_enabled(on)
		if on:
			_path_panel.sync_from_host()
	if _tool_options != null:
		_tool_options.visible = not on
	if on and _tool != ToolsScript.PROC_PATH and _tool != ToolsScript.PATH_BRUSH \
			and _tool != ToolsScript.SELECT and _tool != ToolsScript.PAN:
		_set_tool(ToolsScript.PROC_PATH)
	_rebuild_palette_v2()
	_apply_palette_visibility()
	_set_status("Mode chemins : trace libre, pinceau, largeur, creux et matière. Cliquez sur « Chemins » pour tout réafficher." if on else "Tous les outils réaffichés.")
	_layout_force = true
	call_deferred("_apply_responsive_layout")
	_refresh_overlay()

func _rebuild_palette_v2() -> void:
	if _palette_v2 == null:
		return
	var groups: Array = []
	if _path_focus:
		groups.append(_group_def("Chemins", [ToolsScript.SELECT, ToolsScript.PAN, ToolsScript.PROC_PATH, ToolsScript.PATH_BRUSH]))
	else:
		if not _pinned_tool_ids.is_empty():
			groups.append(_group_def("Épinglés", _pinned_tool_ids))
		groups.append(_group_def("Navigation", [ToolsScript.SELECT, ToolsScript.PAN, ToolsScript.ERASE, ToolsScript.MEASURE]))
		groups.append(_group_def("Construction", [ToolsScript.PROC_PATH, ToolsScript.WALL, ToolsScript.ZONE, ToolsScript.ZONE_RECT, ToolsScript.ZONE_POLY, ToolsScript.PLATFORM, ToolsScript.BRIDGE, ToolsScript.AREA]))
		groups.append(_group_def("Terrain", [ToolsScript.PAINT, ToolsScript.GROUND_MATERIAL, ToolsScript.TERRAIN_HEIGHT]))
		groups.append(_group_def("Eau", [ToolsScript.WATER_RIVER, ToolsScript.WATER_LAKE, ToolsScript.WATER_PAINT]))
		groups.append(_group_def("Objets", [ToolsScript.MESH, ToolsScript.SCATTER, ToolsScript.FLOWER_ZONE]))
		# Le groupe « Avancé » n'est plus dans la colonne : il vit dans le volant
		# « Plus d'outils » (MapEditorToolFlyout) + les 3 récents épinglés.
	_palette_v2.setup(groups)
	_palette_v2.set_active(_active_water_tool_id())

func _load_icon_manifest() -> Dictionary:
	var path := "res://assets/icons/lucide/manifest.json"
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if parsed is Dictionary else {}

## Icône d'un outil : chemin SVG Lucide (manifeste) sinon emoji de secours.
func _icon_for(tool_id: String, def: Dictionary) -> String:
	var svg := str(_icon_manifest.get(tool_id, ""))
	return svg if not svg.is_empty() else str(def.get("icon", "•"))

func _group_def(title: String, ids: Array) -> Dictionary:
	var tools: Array = []
	for tool_id in ids:
		var def: Dictionary = ToolsScript.get_def(str(tool_id))
		tools.append({
			"id": str(tool_id),
			"icon": _icon_for(str(tool_id), def),
			"label": str(def.get("label", tool_id)),
			"shortcut": str(def.get("shortcut", "")),
		})
	return {"title": title, "tools": tools}

func _advanced_tool_ids() -> Array:
	var main: Array = [
		ToolsScript.SELECT, ToolsScript.PAN, ToolsScript.ERASE, ToolsScript.MEASURE,
		ToolsScript.PROC_PATH, ToolsScript.WALL, ToolsScript.ZONE, ToolsScript.ZONE_RECT,
		ToolsScript.ZONE_POLY, ToolsScript.PLATFORM, ToolsScript.AREA,
		ToolsScript.PAINT, ToolsScript.GROUND_MATERIAL, ToolsScript.TERRAIN_HEIGHT,
		ToolsScript.MESH, ToolsScript.SCATTER, ToolsScript.FLOWER_ZONE,
	]
	var out: Array = []
	for def in ToolsScript.DEFS:
		var id := str(def["id"])
		if not main.has(id):
			out.append(id)
	return out

# ---------------------------------------------------------------------------
# Volant « Plus d'outils » (groupe Avancé)
# ---------------------------------------------------------------------------

func _build_more_tools() -> void:
	if _flyout == null:
		_flyout = MapEditorToolFlyoutScript.new()
		add_child(_flyout)
		_flyout.tool_chosen.connect(_on_flyout_tool_chosen)
		if _flyout.has_signal("pinned"):
			_flyout.pinned.connect(_on_flyout_pinned)
		_flyout.setup(_flyout_categories())
	if _more_tools_btn == null:
		_more_tools_btn = Button.new()
		_more_tools_btn.text = "▦"
		_more_tools_btn.tooltip_text = "Plus d'outils (A)"
		_more_tools_btn.custom_minimum_size = Vector2(42, 38)
		_more_tools_btn.pressed.connect(_open_flyout)
		_left_panel.add_child(_more_tools_btn)
	_refresh_recent_buttons()

func _flyout_categories() -> Dictionary:
	return {
		"Bâtir": _flyout_tools(BUILD_TOOLS),
		"Mobilier": _flyout_tools([ToolsScript.FURNISH_3D, ToolsScript.TEMPLATE, ToolsScript.PROP]),
		"Ambiance": _flyout_tools([
			ToolsScript.LIGHT, ToolsScript.FOG_REVEAL, ToolsScript.FOG_HIDE,
			ToolsScript.EFFECT, ToolsScript.SCENE_GEN, ToolsScript.SCENE_ZONE,
		]),
		"Jeu": _flyout_tools([ToolsScript.TOKEN, ToolsScript.MARKER, ToolsScript.LINK, ToolsScript.NOTE]),
		"Outils": _flyout_tools([ToolsScript.PAN, ToolsScript.ERASE, ToolsScript.MEASURE]),
		"Terrain": _flyout_tools([ToolsScript.PAINT]),
		"Nature": _flyout_tools([ToolsScript.SCATTER, ToolsScript.FLOWER_ZONE]),
		"Eau": _flyout_tools([
			ToolsScript.WATER_RIVER, ToolsScript.WATER_LAKE, ToolsScript.WATER_PAINT,
		]),
		"Tracés": _flyout_tools([
			ToolsScript.ORGANIC, ToolsScript.PROC_WALL, ToolsScript.PROC_FENCE,
			ToolsScript.TERRAIN_SPLINE, ToolsScript.CONTEXT_DECOR, ToolsScript.PATH_BRUSH,
			ToolsScript.BUCKET,
		]),
	}

func _flyout_tools(ids: Array) -> Array:
	var out: Array = []
	for tool_id in ids:
		var def: Dictionary = ToolsScript.get_def(str(tool_id))
		out.append({
			"id": str(tool_id),
			"icon": _icon_for(str(tool_id), def),
			"label": str(def.get("short", def.get("label", tool_id))),
		})
	return out

func _open_flyout(anchor: Control = null) -> void:
	if _flyout == null or _more_tools_btn == null:
		return
	_flyout.setup(_flyout_categories())
	var at := Vector2(66.0, 86.0)
	if anchor != null and is_instance_valid(anchor) and anchor.is_visible_in_tree():
		at = Vector2(maxf(8.0, anchor.global_position.x - 120.0),
			maxf(4.0, anchor.global_position.y - 330.0))
	_flyout.open_at(at)

func _on_flyout_tool_chosen(tool_id: String, _keep_open: bool) -> void:
	_set_tool(tool_id)
	_add_recent_tool(tool_id)
	# Outils à réglages (eau, relief, sol…) : ouvrir directement la palette
	# d'options pour que largeur/niveau/profondeur soient visibles.
	if tool_id in [ToolsScript.WATER_RIVER, ToolsScript.WATER_LAKE,
			ToolsScript.WATER_PAINT, ToolsScript.TERRAIN_HEIGHT,
			ToolsScript.GROUND_MATERIAL, ToolsScript.TERRAIN_SPLINE]:
		_set_palette("opts", true)

## Clic droit sur une tuile du volant : épingle l'outil dans la colonne
## (groupe « Épinglés », maximum 3).
func _on_flyout_pinned(tool_id: String) -> void:
	if tool_id.is_empty() or _pinned_tool_ids.has(tool_id):
		return
	_pinned_tool_ids.push_front(tool_id)
	while _pinned_tool_ids.size() > 3:
		_pinned_tool_ids.pop_back()
	_set_status("Outil épinglé : %s." % ToolsScript.label(tool_id))
	_rebuild_palette_v2()

func _add_recent_tool(tool_id: String) -> void:
	_recent_tool_ids.erase(tool_id)
	_recent_tool_ids.push_front(tool_id)
	while _recent_tool_ids.size() > 3:
		_recent_tool_ids.pop_back()
	_refresh_recent_buttons()

func _refresh_recent_buttons() -> void:
	for b in _recent_buttons:
		if is_instance_valid(b):
			b.queue_free()
	_recent_buttons.clear()
	for tool_id in _recent_tool_ids:
		var def: Dictionary = ToolsScript.get_def(str(tool_id))
		var b := Button.new()
		b.text = str(def.get("icon", "•"))
		b.tooltip_text = str(def.get("label", tool_id))
		b.custom_minimum_size = Vector2(42, 38)
		b.pressed.connect(_set_tool.bind(str(tool_id)))
		_left_panel.add_child(b)
		_recent_buttons.append(b)

func _set_tool(tool_id: String) -> void:
	# Rivière / Lac sont des variantes explicites de l'outil Eau : elles restent
	# des outils de la palette (découvrables), mais partagent le même outil
	# moteur `water_paint` avec le mode correspondant.
	var previous_active := _active_tool_id()
	if tool_id == ToolsScript.WATER_RIVER:
		_water_mode = "river"
		tool_id = ToolsScript.WATER_PAINT
	elif tool_id == ToolsScript.WATER_LAKE:
		_water_mode = "lake"
		tool_id = ToolsScript.WATER_PAINT
	elif tool_id == ToolsScript.WATER_PAINT:
		_water_mode = "paint"
	var changed := tool_id != _tool or previous_active != _active_water_tool_id()
	_tool = tool_id
	if changed:
		_palette_opts = tool_id not in [ToolsScript.SELECT, ToolsScript.PAN]
	if _palette_v2 != null:
		_palette_v2.set_active(_active_water_tool_id())
	if _path_panel != null:
		_path_panel.set_active_tool(tool_id)
		if _path_focus:
			_path_panel.sync_from_host()
	if _engine != null and _engine.has_method("cancel_navigation_drag"):
		_engine.call("cancel_navigation_drag")
	if _engine != null and _engine.has_method("trace_event"):
		_engine.set("_trace_tool", tool_id)
		_engine.call("trace_event", "TOOL_CHANGE", tool_id)
	for key in _tool_buttons:
		(_tool_buttons[key] as Button).button_pressed = key == tool_id
	if tool_id != ToolsScript.LINK:
		_link_source = ""
	if tool_id != ToolsScript.ZONE_POLY:
		_overlay.polygon_points.clear()
	if tool_id != ToolsScript.MEASURE and _overlay:
		_overlay.measure_active = false
		_overlay.measure_from = Vector2.ZERO
		_overlay.measure_to = Vector2.ZERO
	_rebuild_tool_options()
	if changed:
		_fade_options_bar()
	_update_hint()
	_update_tool_cursor()
	_refresh_overlay()

## Curseur contextuel par outil (P2.15) : croix pour poser/peindre, main pour
## naviguer ou lier — la fonction de l'outil se lit sans texte.
func _update_tool_cursor() -> void:
	if _engine == null:
		return
	var shape := Control.CURSOR_ARROW
	if _tool == ToolsScript.PAN:
		shape = Control.CURSOR_MOVE
	elif _tool == ToolsScript.LINK:
		shape = Control.CURSOR_POINTING_HAND
	elif _tool != ToolsScript.SELECT:
		# Toute pose / peinture / sculpture / gomme : croix de précision.
		shape = Control.CURSOR_CROSS
	# Le moteur applique la forme depuis son `_gui_input` (voir `editor_tool_cursor`).
	_engine.editor_tool_cursor = shape

## Identifiant de l'outil « réel » (Rivière/Lac sont des variantes de l'eau).
func _active_water_tool_id() -> String:
	if _tool != ToolsScript.WATER_PAINT:
		return _tool
	match _water_mode:
		"river":
			return ToolsScript.WATER_RIVER
		"lake":
			return ToolsScript.WATER_LAKE
	return ToolsScript.WATER_PAINT

## Identifiant actif affiché (préfixe pour les comparaisons de changement).
func _active_tool_id() -> String:
	return _active_water_tool_id()

## Le menu « Mode » de l'outil eau a changé : rafraîchit le bouton actif de la
## palette (Rivière/Lac/Peindre) en plus des options.
func refresh_water_tool_active() -> void:
	if _palette_v2 != null:
		_palette_v2.set_active(_active_water_tool_id())
	_rebuild_tool_options()


## Fondu enchaîné de la barre d'options au changement d'outil (100 ms).
func _fade_options_bar() -> void:
	if _tool_options == null:
		return
	var row := _tool_options.get_parent()
	var bar: Node = row.get_parent() if row != null and row.get_parent() != null else row
	if bar is CanvasItem:
		(bar as CanvasItem).modulate = Color(1, 1, 1, 0)
		var tw := create_tween()
		tw.tween_property(bar, "modulate:a", 1.0, 0.1)


# --- Édition (pointeurs / sélection / poignées) : module extrait ---------------
var _edit_ops = EditOpsScript.new()

## Wrapper de compatibilité → MapEditorEditOps.
func _on_pointer_pressed(grid: Vector2, screen: Vector2, button: int, mods: Dictionary) -> void:
	_edit_ops._on_pointer_pressed(grid, screen, button, mods)

## Wrapper de compatibilité → MapEditorEditOps.
func _begin_select_or_move(grid: Vector2, screen: Vector2, mods: Dictionary) -> void:
	_edit_ops._begin_select_or_move(grid, screen, mods)

## Wrapper de compatibilité → MapEditorEditOps.
func _start_move_drag(ids: Array) -> void:
	_edit_ops._start_move_drag(ids)

## Wrapper de compatibilité → MapEditorEditOps.
func _on_pointer_moved(grid: Vector2, screen: Vector2, mods: Dictionary) -> void:
	_edit_ops._on_pointer_moved(grid, screen, mods)

## Wrapper de compatibilité → MapEditorEditOps.
func _on_pointer_released(grid: Vector2, _screen: Vector2, button: int, _mods: Dictionary) -> void:
	_edit_ops._on_pointer_released(grid, _screen, button, _mods)

## Wrapper de compatibilité → MapEditorEditOps.
func _handle_right_click(grid: Vector2) -> void:
	_edit_ops._handle_right_click(grid)

## Wrapper de compatibilité → MapEditorEditOps.
func _cancel_action() -> void:
	_edit_ops._cancel_action()

## Wrapper de compatibilité → MapEditorEditOps.
func _apply_handle_resize(grid: Vector2) -> void:
	_edit_ops._apply_handle_resize(grid)

## Wrapper de compatibilité → MapEditorEditOps.
func _apply_handle_rotate(grid: Vector2) -> void:
	_edit_ops._apply_handle_rotate(grid)

## Wrapper de compatibilité → MapEditorEditOps.
func _constrain_axis(from: Vector2, to: Vector2) -> Vector2:
	return _edit_ops._constrain_axis(from, to)

## Wrapper de compatibilité → MapEditorEditOps.
func _drag_preview_mode() -> String:
	return _edit_ops._drag_preview_mode()

func _finish_draw(to: Vector2) -> void:
	var from: Vector2 = _press_start_grid
	# Mur 3D : le tracé part de l'extrémité déjà accrochée montrée par l'aperçu.
	if _tool == ToolsScript.MESH_WALL and _overlay.drag_preview.has("from"):
		from = _overlay.drag_preview["from"]
	if _overlay.drag_preview.has("to"):
		to = _overlay.drag_preview["to"]
	if _tool == ToolsScript.AREA:
		_create_area(from, to)
	elif _tool == ToolsScript.ZONE_RECT:
		_create_rect_zone(from, to)
	elif _tool == ToolsScript.PLATFORM:
		_create_platform(from, to)
	elif _tool == ToolsScript.BRIDGE:
		_create_bridge(from, to)
	elif _tool == ToolsScript.WALL:
		_construction._create_wall(from, to)
	elif _tool == ToolsScript.MESH_WALL:
		_construction._create_mesh_wall_smooth(from, to)
	elif _tool == ToolsScript.ROOM_3D:
		_create_mesh_room(from, to)
	elif _tool == ToolsScript.ROOF_3D:
		_create_mesh_roof(from, to)
	elif _tool == ToolsScript.PROC_ROOF:
		_construction._create_procedural_roof(from, to)
	elif _tool == ToolsScript.FLOOR_3D:
		_create_floor(from, to)
	elif _tool == ToolsScript.HOUSE_3D:
		_create_mesh_house(from, to)
	elif _tool == ToolsScript.FENCE_3D:
		_create_mesh_fence(from, to)
	elif _tool == ToolsScript.PATH_3D:
		_create_path(from, to)
	elif _tool == ToolsScript.SCENE_ZONE:
		_generate_scene_area_live(from, to)
		return
	elif _tool == ToolsScript.MEASURE:
		var cells := from.distance_to(to)
		if cells < 0.15:
			_overlay.measure_active = false
			_set_status("Mesure trop courte.")
			_refresh_overlay()
			return
		_overlay.measure_active = true
		_overlay.measure_from = from
		_overlay.measure_to = to
		var measure: Dictionary = doc.map_data.get("measure", {}) if doc.map_data.get("measure") is Dictionary else {}
		_set_status("Distance : %.2f cases · %.2f %s" % [
			cells, cells * float(measure.get("perCell", 1.5)), measure.get("unit", "m")])
		_refresh_overlay()
		return
	# Les éléments/murs créés ont déjà été synchronisés par la couche ciblée
	# « add » ; le rafraîchissement terrain repose le reste sans rebuild complet.
	_refresh_terrain_live()

# ===========================================================================
# Création d'éléments
# ===========================================================================

func _snap(v: Vector2) -> Vector2:
	return ToolsScript.snap_vector(v, _snap_mode)
func _in_bounds(grid: Vector2) -> bool:
	var w := float(doc.map_data.get("width", 16))
	var h := float(doc.map_data.get("height", 12))
	return grid.x >= -0.5 and grid.y >= -0.5 and grid.x <= w and grid.y <= h

func _place_pose_element(grid: Vector2) -> void:
	if not _in_bounds(grid):
		return
	if _tool == ToolsScript.TOKEN:
		_create_token(grid)
	elif _tool == ToolsScript.DOOR_3D:
		_insert_door(grid)
	elif _tool == ToolsScript.WINDOW_3D:
		_insert_window(grid)
	elif _tool == ToolsScript.FURNISH_3D:
		_insert_furniture(grid)
	elif _tool == ToolsScript.STAIRS_3D:
		_insert_stairs(grid)
	elif _tool == ToolsScript.INTERIOR_3D:
		_create_interior_at(grid)
	elif _tool == ToolsScript.MARKER:
		_create_marker(grid)
	elif _tool == ToolsScript.EFFECT:
		_create_effect(grid)
	elif _tool == ToolsScript.ZONE:
		_create_circle_zone(grid)
	elif _tool == ToolsScript.NOTE:
		_create_note(grid)
	elif _tool == ToolsScript.LIGHT:
		_create_light(grid)
	elif _tool == ToolsScript.PROP:
		_construction._create_prop(grid)
	elif _tool == ToolsScript.MESH:
		_create_mesh(grid)
	elif _tool == ToolsScript.CONTEXT_DECOR:
		_construction._decorate_context(grid)
	elif _tool == ToolsScript.SCENE_GEN:
		_construction._generate_scene(grid)
	_refresh_terrain_live()

func _create_token(grid: Vector2) -> void:
	var label := _token_label
	if label.is_empty():
		var prefix := "Token"
		if _token_kind == "npc":
			prefix = "PNJ"
		elif _token_kind == "monster":
			prefix = "Monstre"
		label = "%s %d" % [prefix, doc.count_of_kind(DocumentScript.KIND_TOKEN) + 1]
	var color: String = str(MapData.MEMBER_COLOR_HEX[_member_index % MapData.MEMBER_COLOR_HEX.size()]) \
		if _token_kind == "member" else ("#d9b45a" if _token_kind == "npc" else "#b3513f")
	var emoji: String = str(MapData.MEMBER_PLAYER_EMOJIS_GENERAL[_member_index % MapData.MEMBER_PLAYER_EMOJIS_GENERAL.size()]) \
		if _token_kind == "member" else ("🧑" if _token_kind == "npc" else "👹")
	var portrait := _default_token_portrait() if _token_kind == "member" else ""
	var id: String = doc.add_element({
		"x": grid.x, "y": grid.y,
		"w": _token_size, "h": _token_size,
		"tokenKind": _token_kind,
		"label": label,
		"emoji": emoji,
		"color": color,
		"image": portrait,
		"scale": maxf(_token_size, 1.0),
		"layer": 4,
	}, DocumentScript.KIND_TOKEN, "Token")
	var elem: Dictionary = doc.get_element(id)
	if _token_kind == "member":
		elem["memberId"] = "editor-mock-%d" % _member_index
		elem["memberIndex"] = _member_index
	elif _token_kind == "npc" and not _token_dialogue.is_empty():
		elem["dialogue"] = _token_dialogue
	doc.select_only(id)

func _default_token_portrait() -> String:
	var known: Array = MapData.list_token_images()
	if not known.is_empty():
		return str(known[0])
	var shipped := "res://assets/portraits/voleur_kael.png"
	if ResourceLoader.exists(shipped) or FileAccess.file_exists(ProjectSettings.globalize_path(shipped)):
		var imported := MapData.import_token_image(ProjectSettings.globalize_path(shipped))
		return imported if not imported.is_empty() else shipped
	return ""

func _create_marker(grid: Vector2) -> void:
	var id: String = doc.add_element({
		"x": grid.x, "y": grid.y,
		"markerType": _marker_type,
		"label": MapData.get_marker_label(_marker_type),
		"layer": 3,
	}, DocumentScript.KIND_MARKER, "Marqueur")
	doc.select_only(id)

func _create_effect(grid: Vector2) -> void:
	var preset := MapEffectPresetsScript.get_preset(_effect_preset)
	var id: String = doc.add_element({
		"x": grid.x, "y": grid.y,
		"w": _effect_radius * 2.0, "h": _effect_radius * 2.0,
		"type": "particles",
		"preset": _effect_preset,
		"radius": _effect_radius,
		"triggered": true,
		"label": str(preset.get("label", _effect_preset)),
		"layer": 3,
	}, DocumentScript.KIND_EFFECT, "Effet")
	doc.select_only(id)

func _create_circle_zone(grid: Vector2) -> void:
	var id: String = doc.add_element({
		"x": grid.x, "y": grid.y,
		"shape": "circle",
		"radius": _zone_radius,
		"w": _zone_radius * 2.0, "h": _zone_radius * 2.0,
		"label": _zone_label,
		"color": "#c9a227",
		"layer": 3,
	}, DocumentScript.KIND_ZONE, "Zone")
	doc.select_only(id)

func _create_rect_zone(from: Vector2, to: Vector2) -> void:
	var rect := Rect2(from, to - from).abs()
	if rect.size.x < 0.25 or rect.size.y < 0.25:
		return
	var id: String = doc.add_element({
		"x": rect.get_center().x, "y": rect.get_center().y,
		"shape": "rect",
		"w": rect.size.x, "h": rect.size.y,
		"radius": maxf(rect.size.x, rect.size.y) * 0.5,
		"label": _zone_label,
		"color": "#c9a227",
		"layer": 3,
	}, DocumentScript.KIND_ZONE, "Zone rectangulaire")
	doc.select_only(id)

## Un lieu délimite une portion de la carte illustrée : une taverne, une place,
## une sortie de village. Il porte un nom affiché en cartouche et peut ouvrir
## sa propre carte, où l'on place réellement les personnages.
func _create_area(from: Vector2, to: Vector2) -> void:
	var rect := Rect2(from, to - from).abs()
	if rect.size.x < 0.5 or rect.size.y < 0.5:
		rect = Rect2(from - Vector2(1.5, 1.5), Vector2(3.0, 3.0))
	var id: String = doc.add_element({
		"x": rect.get_center().x, "y": rect.get_center().y,
		"w": rect.size.x, "h": rect.size.y,
		"shape": "rect",
		"category": _area_category,
		"label": _area_label if not _area_label.is_empty() else "Nouveau lieu",
		"targetMapId": "",
		"showCallout": true,
		"labelOffset": {"x": 0.0, "y": -(rect.size.y * 0.5 + 0.8)},
		"layer": 5,
	}, DocumentScript.KIND_AREA, "Lieu")
	doc.select_only(id)
	if _right_tabs:
		_right_tabs.current_tab = 0

func _create_platform(from: Vector2, to: Vector2) -> void:
	var rect := Rect2(from, to - from).abs()
	if rect.size.x < 0.5 or rect.size.y < 0.5:
		rect.size = Vector2(3, 3)
	var id: String = doc.add_element({
		"x": rect.position.x, "y": rect.position.y,
		"w": maxf(1.0, roundf(rect.size.x)), "h": maxf(1.0, roundf(rect.size.y)),
		"elevation": 1.0,
		"opacity": 0.38,
		"tint": "#8a7a60",
		"label": "Plateforme",
		"layer": 2,
	}, DocumentScript.KIND_PLATFORM, "Plateforme")
	doc.select_only(id)


## Pont procédural entre deux points (hauteurs différentes gérées). Le tablier,
## les garde-corps et les piles sont cuits en coordonnées monde par le moteur ;
## les deux extrémités sont stockées pour pouvoir les déplacer ensuite.
func _create_bridge(from: Vector2, to: Vector2) -> void:
	if not _in_bounds(from) or not _in_bounds(to):
		return
	if from.distance_to(to) < 0.6:
		_set_status("Pont : tracé trop court (tirez d'un bord à l'autre).")
		return
	var width := _bridge_width
	var h_from := doc.terrain_height(int(roundf(from.x)), int(roundf(from.y)))
	var h_to := doc.terrain_height(int(roundf(to.x)), int(roundf(to.y)))
	var delta := to - from
	var length := delta.length()
	var rotation := rad_to_deg(atan2(delta.y, delta.x))
	var center := (from + to) * 0.5
	doc.begin_transaction()
	var id: String = doc.add_element({
		"x": center.x, "y": center.y,
		"w": length, "h": width,
		"sizeX": length, "sizeZ": width,
		"asset": "procedural://bridge",
		"followBanks": true,
		"start": {"x": from.x, "y": from.y, "h": h_from},
		"end": {"x": to.x, "y": to.y, "h": h_to},
		"width": width,
		"seed": _scene_seed + 7,
		"label": "Pont", "layer": 1,
		"display": {"rotation": rotation, "scale": 1.0},
	}, DocumentScript.KIND_MESH, "Pont")
	doc.select_only(id)
	doc.commit_transaction()
	_refresh_terrain_live()
	_set_status("Pont créé (%.1f × %.1f cases). Déplacez les poignées pour ajuster les rives." % [length, width])
# Wrappers fins conservés pour les tests et l'API existante.
var _construction = ConstructionScript.new()

func _init() -> void:
	_construction.setup(self)
	_edit_ops.setup(self)
	_tool_opts.setup(self)

## Wrapper de compatibilité → MapEditorConstruction.
func _wall_endpoints(elem: Dictionary) -> Array:
	return _construction._wall_endpoints(elem)

## Wrapper de compatibilité → MapEditorConstruction.
func _snap_wall_endpoint(point: Vector2) -> Vector2:
	return _construction._snap_wall_endpoint(point)

## Wrapper de compatibilité → MapEditorConstruction.
func _wall_chain_plan(from: Vector2, to: Vector2) -> Dictionary:
	return _construction._wall_chain_plan(from, to)

## Wrapper de compatibilité → MapEditorConstruction.
func _wall_chain_corner_specs(plan: Dictionary) -> Array:
	return _construction._wall_chain_corner_specs(plan)

## Wrapper de compatibilité → MapEditorConstruction.
func _create_mesh_wall_chain(from: Vector2, to: Vector2) -> void:
	_construction._create_mesh_wall_chain(from, to)

## Wrapper de compatibilité → MapEditorConstruction.
func _create_mesh_room(from: Vector2, to: Vector2) -> void:
	_construction._create_mesh_room(from, to)

## Wrapper de compatibilité → MapEditorConstruction.
func _create_mesh_house(from: Vector2, to: Vector2) -> void:
	_construction._create_mesh_house(from, to)

## Wrapper de compatibilité → MapEditorConstruction.
func _create_path(from: Vector2, to: Vector2) -> void:
	_construction._create_path(from, to)

## Wrapper de compatibilité → MapEditorConstruction.
func _create_mesh_fence(from: Vector2, to: Vector2) -> void:
	_construction._create_mesh_fence(from, to)

## Wrapper de compatibilité → MapEditorConstruction.
func _build_organic_chain(points: Array) -> Array:
	return _construction._build_organic_chain(points)

## Wrapper de compatibilité → MapEditorConstruction.
func _scatter_stroke_points(points: Array) -> Array:
	return _construction._scatter_stroke_points(points)

## Wrapper de compatibilité → MapEditorConstruction.
func _insert_stairs(grid: Vector2) -> void:
	_construction._insert_stairs(grid)

## Wrapper de compatibilité → MapEditorConstruction.
func _create_interior_at(grid: Vector2) -> void:
	_construction._create_interior_at(grid)

## Wrapper de compatibilité → MapEditorConstruction.
func _insert_furniture(grid: Vector2) -> void:
	_construction._insert_furniture(grid)

## Wrapper de compatibilité → MapEditorConstruction.
func _insert_window(grid: Vector2) -> void:
	_construction._insert_window(grid)

## Wrapper de compatibilité → MapEditorConstruction.
func _insert_door(grid: Vector2) -> void:
	_construction._insert_door(grid)

## Wrapper de compatibilité → MapEditorConstruction.
func _create_mesh_roof(from: Vector2, to: Vector2) -> void:
	_construction._create_mesh_roof(from, to)

## Wrapper de compatibilité → MapEditorConstruction.
func _create_floor(from: Vector2, to: Vector2) -> void:
	_construction._create_floor(from, to)

## Wrapper de compatibilité → MapEditorConstruction.
func _create_mesh(grid: Vector2) -> void:
	_construction._create_mesh(grid)

## Wrapper de compatibilité → MapEditorConstruction.
func _mesh_actual_dimensions(elem: Dictionary) -> Vector3:
	return _construction._mesh_actual_dimensions(elem)


func _create_note(grid: Vector2) -> void:
	var id: String = doc.add_element({
		"x": grid.x, "y": grid.y,
		"label": "Note",
		"text": "",
		"layer": 5,
	}, DocumentScript.KIND_NOTE, "Note")
	doc.select_only(id)
	if _right_tabs:
		_right_tabs.current_tab = 0

func _create_light(grid: Vector2) -> void:
	var id: String = doc.add_element({
		"x": grid.x, "y": grid.y,
		"radius": _light_place_radius,
		"energy": 1.6,
		"color": "#ffb35c",
		"elevation": 0.6,
		"flicker": true,
		"label": "Lumière",
		"layer": 2,
	}, DocumentScript.KIND_LIGHT, "Lumière")
	doc.select_only(id)
	# Halo = position courante des lumières (rebuild, pas d'accumulation).
	doc.rebuild_light_reveal_from_lights("Pose lumière")
	if MapData.is_night_mode(doc.map_data):
		_set_status("Mode nuit — les lumières révèlent le jour")
	_sync_engine(false, DirtyLayersScript.of("light"))

func _close_polygon() -> void:
	var points: Array = _overlay.polygon_points.duplicate()
	_overlay.polygon_points.clear()
	if points.size() < 3:
		_refresh_overlay()
		return
	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	var serialized: Array = []
	for point_variant in points:
		var point: Vector2 = point_variant
		min_p.x = minf(min_p.x, point.x)
		min_p.y = minf(min_p.y, point.y)
		max_p.x = maxf(max_p.x, point.x)
		max_p.y = maxf(max_p.y, point.y)
		serialized.append({"x": point.x, "y": point.y})
	var center := (min_p + max_p) * 0.5
	var id: String = doc.add_element({
		"x": center.x, "y": center.y,
		"shape": "polygon",
		"points": serialized,
		"w": maxf(0.5, max_p.x - min_p.x), "h": maxf(0.5, max_p.y - min_p.y),
		"radius": maxf(max_p.x - min_p.x, max_p.y - min_p.y) * 0.5,
		"label": _zone_label,
		"color": "#7ad9a0",
		"layer": 3,
	}, DocumentScript.KIND_ZONE, "Zone libre")
	doc.select_only(id)
	_refresh_terrain_live()

## Plusieurs objets superposés : petit menu pour choisir celui à sélectionner.
func _open_select_picker(ids: Array) -> void:
	if _select_picker == null:
		_select_picker = PopupMenu.new()
		add_child(_select_picker)
		_select_picker.id_pressed.connect(_on_select_picker_chosen)
	_select_picker.clear()
	for i in range(ids.size()):
		var elem: Dictionary = doc.get_element(str(ids[i]))
		var label := str(elem.get("label", ""))
		if label.is_empty():
			label = str(elem.get("kind", "Élément"))
		_select_picker.add_item("%d. %s" % [i + 1, label], i)
	_select_picker.set_meta("candidate_ids", ids.duplicate())
	if is_inside_tree() and get_viewport() != null:
		_select_picker.position = Vector2i(get_viewport().get_mouse_position())
	_select_picker.popup()

func _on_select_picker_chosen(index: int) -> void:
	if _select_picker == null:
		return
	var ids: Array = _select_picker.get_meta("candidate_ids", [])
	if index < 0 or index >= ids.size():
		return
	doc.select_only(str(ids[index]))
	_refresh_overlay()
	_set_status("Objet sélectionné : %s." % str(doc.get_element(str(ids[index])).get("label", "")))

func _erase_at(screen: Vector2) -> void:
	var hit: String = _overlay.element_at_screen_on_layer(screen, _erase_target)
	if hit.is_empty():
		return
	# Un élément qui a creusé le terrain (chemin, dallage) doit déclencher un
	# rebuild complet (le sol change). Les autres : rafraîchissement de la seule
	# couche des objets, instantané (pas de gel).
	var elem: Dictionary = doc.get_element(hit)
	var restore: Variant = elem.get("terrain_restore", {})
	var touches_terrain: bool = restore is Dictionary and not (restore as Dictionary).is_empty()
	doc.remove_element(hit)
	if touches_terrain or _engine == null or not _engine.has_method("refresh_meshes_only"):
		_sync_engine()
	else:
		_engine.call("refresh_meshes_only")
		_refresh_overlay()

func _handle_link_click(screen: Vector2) -> void:
	var hit: String = _overlay.element_at_screen(screen)
	if hit.is_empty():
		_link_source = ""
		_set_status("Lien annulé : aucun élément sous le curseur.")
		return
	if _link_source.is_empty():
		_link_source = hit
		doc.select_only(hit)
		_set_status("Source sélectionnée. Cliquez la cible.")
		return
	if doc.link_elements(_link_source, hit):
		_set_status("Lien créé.")
	else:
		_set_status("Lien impossible (déjà existant ou identique).")
	_link_source = ""
	_refresh_overlay()

func _paint_terrain(grid: Vector2) -> void:
	var w: int = int(doc.map_data.get("width", 16))
	var cells: Dictionary = {}
	var cx := int(roundf(grid.x))
	var cy := int(roundf(grid.y))
	for dy in range(-_brush_size, _brush_size + 1):
		for dx in range(-_brush_size, _brush_size + 1):
			var x := cx + dx
			var y := cy + dy
			if doc.get_tile_at(x, y).is_empty():
				continue
			var key := str(y * w + x)
			if _painted_cells.has(key):
				continue
			_painted_cells[key] = true
			cells[key] = _paint_tile
	if not cells.is_empty():
		doc.paint_tiles(cells)

func _paint_relief(grid: Vector2, mods: Dictionary = {}) -> void:
	# Modes volumétriques : le trait sculpte le déplacement de terre (ajout,
	# retrait, lissage, aplatissement…) au lieu de déformer le heightfield.
	if _relief_mode in ["carve", "fill", "smooth3d", "flatten3d",
			"scrape3d", "fillh3d", "pinch3d", "layer3d", "clay3d", "claystrips3d",
			"grab3d", "snake3d", "thumb3d", "elastic3d", "inflate3d", "blob3d",
			"sharp3d", "boundary3d", "simplify3d", "pose3d", "cloth3d"] \
			or bool(mods.get("shift", false)):
		_paint_carve(grid, mods)
		return
	doc.paint_terrain_brush(grid, _relief_radius, _relief_strength, _relief_mode, "Relief")
	# Aperçu fluide « en direct » : qualité d'aperçu pendant le trait (les
	# clusters de creusements voisins sont rebâtis vite), polis à la relâche.
	if _engine != null and _engine.has_method("set_terrain_carve_preview"):
		_engine.call("set_terrain_carve_preview", true)
	if _engine != null and _engine.has_method("refresh_terrain"):
		# Tampon local : seuls les objets proches de la brosse sont reposés.
		var brush := _relief_radius + 1.0
		_engine.call("refresh_terrain", doc.map_data,
			Rect2(grid - Vector2(brush, brush), Vector2(brush, brush) * 2.0))
	var h := doc.terrain_height(int(round(grid.x)), int(round(grid.y)))
	_set_status("Relief %s : hauteur %.2f case(s)." % [_relief_mode_label(), h])
	_refresh_overlay()

## Sculpture volumétrique **3D** (façon argile de Blender/Planet Zoo) : chaque
## pas de souris **déplace la surface** avec un noyau doux — ajout (remblayer),
## retrait (creuser), lissage ou aplatissement — là où pointe le curseur, sur
## la géométrie visible (sol, flanc de butte, paroi, voûte). Aucune primitive :
## la terre se déforme en continu, sans « boules ».
func _paint_carve(grid: Vector2, mods: Dictionary = {}) -> void:
	var spacing := maxf(0.25, _carve_radius * 0.35)
	var hit := _carve_hit(grid)
	if _carve_spacing_last.distance_to(hit) < spacing:
		return
	var prev := _carve_spacing_last
	var first := is_inf(prev.x)
	_carve_spacing_last = hit
	# Raccourcis façon Blender : Maj = lisser quoi qu'il arrive, Ctrl =
	# inverser la brosse courante (ajout ↔ retrait, gonfler ↔ dégonfler…).
	var mode := _relief_mode
	if bool(mods.get("shift", false)):
		mode = "smooth3d"
	elif bool(mods.get("ctrl", false)):
		mode = _inverted_mode(_relief_mode)
	var note := "Sculpture 3D"
	# Symétrie : chaque geste est répété sur ses miroirs (un seul undo — la
	# transaction du trait est déjà ouverte).
	var entries := _sym_points(hit, prev, bool(mods.get("ctrl", false)))
	if OS.is_debug_build() and _sculpt_probe:
		print("  [paint] hit=%s entries=%d mode=%s" % [str(hit), entries.size(), mode])
	for entry in entries:
		_sculpt_op_at(entry, mode, prev, first)
	# Emprise du trait (brosse + marge) pour cibler le reposage au release.
	var stroke_radius := _carve_radius + 2.0
	if not _carve_stroke_active:
		_carve_stroke_active = true
		_carve_stroke_rect = Rect2(Vector2(hit.x, hit.z) - Vector2(stroke_radius, stroke_radius),
			Vector2(stroke_radius, stroke_radius) * 2.0)
	for entry: Dictionary in entries:
		var p3: Vector3 = entry["p"]
		_carve_stroke_rect = _carve_stroke_rect.expand(
			Vector2(p3.x, p3.z) - Vector2(stroke_radius, stroke_radius))
		_carve_stroke_rect = _carve_stroke_rect.expand(
			Vector2(p3.x, p3.z) + Vector2(stroke_radius, stroke_radius))
	match mode:
		"carve":
			note = "Creusement 3D"
		"fill":
			note = "Remblai 3D"
		"clay3d":
			note = "Argile"
		"claystrips3d":
			note = "Bandes d'argile"
		"smooth3d":
			note = "Sculpture lissée"
		"flatten3d":
			note = "Sculpture aplanie"
		"scrape3d":
			note = "Sculpture rabotée"
		"fillh3d":
			note = "Sculpture remplie"
		"pinch3d":
			note = "Sculpture pincée"
		"layer3d":
			note = "Sculpture en couches"
		"grab3d":
			note = "Sculpture attrapée"
		"snake3d":
			note = "Sculpture serpent"
		"thumb3d":
			note = "Sculpture pouce"
		"elastic3d":
			note = "Sculpture élastique"
		"inflate3d":
			note = "Sculpture gonflée"
		"blob3d":
			note = "Sculpture boule"
		"sharp3d":
			note = "Dessin net"
		"boundary3d":
			note = "Bords lissés"
		"simplify3d":
			note = "Sculpture simplifiée"
		"pose3d":
			note = "Sculpture pivotée"
		"cloth3d":
			note = "Sculpture drapée"
	# Rafraîchissement incrémental du sol. Phase 4f : la résolution Marching
	# Cubes ne dépend plus de l'aperçu (plus de « polish » à la relâche) ; le
	# rectangle de la brosse permet de ne reposer que les objets proches.
	if _engine != null and _engine.has_method("set_terrain_carve_preview"):
		_engine.call("set_terrain_carve_preview", true)
	var dirty := Rect2()
	if entries.size() <= 1:
		var b := _carve_radius + 1.0
		dirty = Rect2(Vector2(hit.x - b, hit.z - b), Vector2(b, b) * 2.0)
	_refresh_terrain_live(dirty)
	_set_status("%s : rayon %.2f, force %.2f — sculpté en (%.1f, %.1f, %.1f)." % [
		note, _carve_radius, _sculpt_strength, hit.x, hit.y, hit.z])
	_refresh_overlay()

## Mode inversé (Ctrl maintenu, comme Blender) : ajout ↔ retrait.
func _inverted_mode(mode: String) -> String:
	match mode:
		"carve":
			return "fill"
		"fill":
			return "carve"
		"scrape3d":
			return "fillh3d"
		"fillh3d":
			return "scrape3d"
		"inflate3d":
			return "inflate3d"   # sens inversé par la force négative ci-dessous
		_:
			return mode

## Applique une opération de brosse en UN point (le geste est répété sur les
## miroirs par `_paint_carve`). `entry` = {p, sx, sy} pour refléter les
## déplacements des brosses de déformation.
func _sculpt_op_at(entry: Dictionary, mode: String, prev: Vector3,
		first: bool) -> void:
	var p: Vector3 = entry["p"]
	var sx := -1.0 if bool(entry["sx"]) else 1.0
	var sy := -1.0 if bool(entry["sy"]) else 1.0
	var sign_flip := -1.0 if bool(entry["ctrl"]) else 1.0
	var dv := (p - prev) * Vector3(sx, 1.0, sy)
	match mode:
		"carve":
			doc.sculpt_stamp(p, _carve_radius, -_sculpt_strength, "Creusement 3D",
				0, 0.0, _brush_falloff, _brush_auto_smooth)
		"fill":
			doc.sculpt_stamp(p, _carve_radius, _sculpt_strength, "Remblai 3D",
				0, 0.0, _brush_falloff, _brush_auto_smooth)
		"clay3d":
			doc.sculpt_stamp(p, _carve_radius, _sculpt_strength, "Argile",
				1, 0.0, _brush_falloff, _brush_auto_smooth)
		"claystrips3d":
			var ang := atan2(dv.z, dv.x) if Vector2(dv.x, dv.z).length() > 0.01 else 0.0
			doc.sculpt_clay_strips(p, _carve_radius, _sculpt_strength, ang, "Bandes d'argile")
		"smooth3d":
			doc.sculpt_smooth(p, _carve_radius, "Sculpture lissée")
		"flatten3d":
			if first:
				_flatten_target_y = p.y
			doc.sculpt_flatten(p, _carve_radius, _flatten_target_y, _sculpt_strength, "Sculpture aplanie")
		"scrape3d":
			if first:
				_flatten_target_y = p.y
			doc.sculpt_scrape(p, _carve_radius, _flatten_target_y, _sculpt_strength, "Sculpture rabotée")
		"fillh3d":
			if first:
				_flatten_target_y = p.y
			doc.sculpt_fill(p, _carve_radius, _flatten_target_y, _sculpt_strength, "Sculpture remplie")
		"pinch3d":
			doc.sculpt_pinch(p, _carve_radius, _sculpt_strength, "Sculpture pincée")
		"layer3d":
			if first:
				_flatten_target_y = p.y + _sculpt_strength
			doc.sculpt_layer(p, _carve_radius, _flatten_target_y, _sculpt_strength, "Sculpture en couches")
		"grab3d":
			doc.sculpt_grab(p, _carve_radius, dv * (_sculpt_strength * 2.0), "Sculpture attrapée")
		"snake3d":
			var anchor := Vector3(prev.x * sx, prev.y, prev.z * sy)
			doc.sculpt_snake(p, _carve_radius, dv * (_sculpt_strength * 3.0), anchor, "Sculpture serpent")
		"thumb3d":
			if Vector2(dv.x, dv.z).length() > 0.001:
				doc.sculpt_thumb(p, _carve_radius,
					dv.normalized() * _sculpt_strength, "Sculpture pouce")
		"elastic3d":
			doc.sculpt_elastic(p, _carve_radius, dv * (_sculpt_strength * 2.5), "Sculpture élastique")
		"inflate3d":
			doc.sculpt_inflate(p, _carve_radius, _sculpt_strength * 0.5 * sign_flip, "Sculpture gonflée")
		"blob3d":
			doc.sculpt_blob(p, _carve_radius, _sculpt_strength * 0.5, "Sculpture boule")
		"sharp3d":
			doc.sculpt_draw_sharp(p, _carve_radius, _sculpt_strength, "Dessin net")
		"boundary3d":
			doc.sculpt_boundary(p, _carve_radius, "Bords lissés")
		"simplify3d":
			doc.sculpt_simplify(p, _carve_radius, "Sculpture simplifiée")
		"pose3d":
			doc.sculpt_pose(p, _carve_radius, _sculpt_strength * 0.8 * sx * sy, "Sculpture pivotée")
		"cloth3d":
			doc.sculpt_cloth(p, _carve_radius, _sculpt_strength, "Sculpture drapée")

## Point 3D visé par le curseur (en cases) : vraie intersection avec la surface
## courante (creusements compris) via le raycast du moteur ; repli sur la
## hauteur de la case si le rayon ne rencontre rien (hors carte, ciel).
func _carve_hit(grid: Vector2) -> Vector3:
	var fallback := Vector3(
		grid.x,
		doc.terrain_height(int(round(grid.x)), int(round(grid.y))),
		grid.y)
	if _engine == null or not _engine.has_method("_raycast_ground") \
			or not _engine.has_method("_control_to_viewport"):
		return fallback
	var world: Vector3 = _engine._raycast_ground(_engine._control_to_viewport(_pointer_screen))
	if world == Vector3.INF:
		return fallback
	var cell := float(_engine.get_cell_size())
	if cell <= 0.0:
		return fallback
	return world / cell

## Fin d'un trait de creusement/remblai : repasse le sol en pleine résolution
## (polissage du creusement) et rafraîchit une dernière fois.
func _finish_carve_stroke() -> void:
	if _engine != null and _engine.has_method("set_terrain_carve_preview"):
		_engine.call("set_terrain_carve_preview", false)
	# Release ciblé : l'eau/la végétation et les objets ne sont rafraîchis que
	# dans l'emprise du trait (≈28-290 ms au lieu d'un refresh complet).
	var rect := _carve_stroke_rect if _carve_stroke_active else Rect2()
	_carve_stroke_active = false
	_carve_stroke_rect = Rect2()
	_refresh_terrain_live(rect)

func _relief_mode_label() -> String:
	match _relief_mode:
		"lower":
			return "baissé"
		"flatten":
			return "aplati"
		"smooth":
			return "lissé"
		"carve":
			return "creusé"
		"fill":
			return "remblayé"
		"smooth3d":
			return "lissé (3D)"
		"flatten3d":
			return "aplati (3D)"
		"scrape3d":
			return "raboté (3D)"
		"fillh3d":
			return "rempli (3D)"
		"pinch3d":
			return "pincé (3D)"
		"layer3d":
			return "posé en couche (3D)"
		"clay3d":
			return "posé en argile"
		"claystrips3d":
			return "posé en bandes d'argile"
		"grab3d":
			return "attrapé (3D)"
		"snake3d":
			return "étiré (serpent)"
		"thumb3d":
			return "poussé (pouce)"
		"elastic3d":
			return "déformé (élastique)"
		"inflate3d":
			return "gonflé (3D)"
		"blob3d":
			return "gonflé (boule)"
		"sharp3d":
			return "détaillé (net)"
		"boundary3d":
			return "bords lissés"
		"simplify3d":
			return "simplifié"
		"pose3d":
			return "pivoté"
		"cloth3d":
			return "drapé"
		_:
			return "monté"

func _finish_terrain_spline() -> void:
	var raw_points: Array = _terrain_spline_points.duplicate()
	_terrain_spline_points.clear()
	_overlay.polygon_points.clear()
	_press_mode = "none"
	if raw_points.size() < 2:
		_set_status("Relief tracé : geste trop court (clic-glissez).")
		_refresh_overlay()
		return
	var curve := OrganicPathScript.path_points(raw_points, {
		"smoothing": _terrain_spline_smoothing,
		"spacing": 0.4,
		"nominal_length": 0.5,
	})
	if curve.size() < 2:
		_refresh_overlay()
		return
	doc.begin_transaction()
	doc.paint_terrain_spline(
		curve, _terrain_spline_width, _terrain_spline_strength,
		_terrain_spline_mode, "Relief tracé"
	)
	doc.commit_transaction()
	_refresh_terrain_live()
	_set_status("Relief tracé : %s · largeur %.1f · force %.2f." % [
		_terrain_spline_mode_label(), _terrain_spline_width, _terrain_spline_strength])
	_refresh_panels()
	_refresh_overlay()

func _preview_terrain_spline() -> void:
	var length := OrganicPathScript.total_length(_terrain_spline_points)
	_set_status("Relief tracé : %d point(s) · %.2f case(s) · %s · relâchez pour appliquer." % [
		_terrain_spline_points.size(), length, _terrain_spline_mode_label()])

func _finish_flower_zone() -> void:
	var points: Array = _flower_zone_points.duplicate()
	_flower_zone_points.clear()
	_overlay.polygon_points.clear()
	_press_mode = "none"
	if points.size() < 3:
		_set_status("Zone fleurie : dessinez une zone fermée (au moins 3 points).")
		_refresh_overlay()
		return
	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	for p_variant in points:
		var p: Vector2 = p_variant
		min_p = Vector2(minf(min_p.x, p.x), minf(min_p.y, p.y))
		max_p = Vector2(maxf(max_p.x, p.x), maxf(max_p.y, p.y))
	var center := (min_p + max_p) * 0.5
	var local: Array = []
	for p_variant in points:
		var p: Vector2 = (p_variant as Vector2) - center
		local.append([p.x, p.y])
	_flower_zone_seed = (_flower_zone_seed * 1664525 + 1013904223) % 2147483647
	var id: String = doc.add_element({
		"x": center.x, "y": center.y,
		"w": maxf(0.5, max_p.x - min_p.x),
		"h": maxf(0.5, max_p.y - min_p.y),
		"asset": "procedural://flower_zone",
		"points": local,
		"flowerType": _flower_zone_type,
		"density": _flower_zone_density,
		"size": _flower_zone_size,
		"seed": _flower_zone_seed,
		"elevation": 0.0, "followTerrain": true, "tiltToTerrain": false,
		"label": "Zone fleurie — %s" % _flower_zone_label(),
		"layer": 1,
		"display": {"rotation": 0.0, "scale": 1.0},
	}, DocumentScript.KIND_MESH, "Zone fleurie")
	doc.select_only(id)
	_set_status("Zone fleurie : %s · densité %.1f · %d point(s)." % [
		_flower_zone_label(), _flower_zone_density, points.size()])
	_refresh_terrain_live()
	_refresh_panels()
	_refresh_overlay()

func _preview_flower_zone() -> void:
	_set_status("Zone fleurie : %d point(s) · %s · relâchez pour semer." % [
		_flower_zone_points.size(), _flower_zone_label()])

func _flower_zone_label() -> String:
	return ProceduralFlowerZoneScript.type_label(_flower_zone_type)

func _terrain_spline_mode_label() -> String:
	match _terrain_spline_mode:
		"valley":
			return "Vallée"
		"flatten":
			return "Aplatir"
		"smooth":
			return "Lisser"
		_:
			return "Crête"

## Peint la matière du sol (herbe / terre / pierre) sous le curseur.
func _paint_ground_material(grid: Vector2) -> void:
	doc.paint_terrain_material_brush(grid, _material_radius, _material_id, "Sol")
	# Rafraîchissement CIBLÉ du splat (≈15 ms) au lieu de `refresh_terrain`
	# complet à chaque tampon (≈70 ms : eau/végétation/meshes reposés pour rien).
	if _engine != null and _engine.has_method("refresh_ground_materials_only"):
		_engine.call("refresh_ground_materials_only", doc.map_data)
	_refresh_overlay()

func _paint_fog(grid: Vector2) -> void:
	var cx := int(roundf(grid.x))
	var cy := int(roundf(grid.y))
	var cells: Array = []
	for dy in range(-_fog_brush, _fog_brush + 1):
		for dx in range(-_fog_brush, _fog_brush + 1):
			if absi(dx) + absi(dy) > _fog_brush:
				continue
			cells.append("%d,%d" % [cx + dx, cy + dy])
	if _tool == ToolsScript.FOG_REVEAL:
		doc.reveal_fog(cells)
	else:
		doc.hide_fog(cells)

## Peint de l'eau en creusant le sol sous le niveau d'eau (Maj : remonte le sol).
func _paint_water(grid: Vector2, erase: bool = false) -> void:
	var cx := int(roundf(grid.x))
	var cy := int(roundf(grid.y))
	var level := float(doc.map_data.get("waterLevel", -1.0))
	if level <= -0.5:
		# Aucun plan d'eau : on l'active à une hauteur de départ.
		level = 0.2
		doc.map_data["waterLevel"] = level
	for dy in range(-_water_brush, _water_brush + 1):
		for dx in range(-_water_brush, _water_brush + 1):
			var x := cx + dx
			var y := cy + dy
			if not _in_bounds(Vector2(x, y)):
				continue
			var h := doc.terrain_height(x, y)
			if erase:
				# Retire l'eau : remonte le sol sous le niveau au-dessus du niveau.
				if h < level:
					doc.set_terrain_height(x, y, level + 0.05, "Effacer eau")
			else:
				# Remplit / creuse : on ne touche PAS les cases déjà sous le
				# niveau (un creux existant se remplit d'eau tout seul) ; seules
				# les cases AU-DESSUS du niveau sont abaissées pour créer le lit.
				if h >= level - 0.01:
					doc.set_terrain_height(x, y, level - _water_depth, "Peinture eau")
	# Rafraîchissement de terrain en direct (le rebuild complet par tampon
	# coûtait plusieurs secondes dès qu'une carte a des objets 3D).
	_refresh_terrain_live()

# ===========================================================================
# Templates
# ===========================================================================

func _prompt_save_template() -> void:
	if doc.selection().is_empty():
		_set_status("Sélectionnez d'abord des éléments à enregistrer.")
		return
	_template_name_input.text = ""
	_template_name_dialog.popup_centered(Vector2i(420, 160))

func _on_template_name_confirmed() -> void:
	var name := _template_name_input.text.strip_edges()
	if name.is_empty():
		return
	var elements: Array = []
	for id in doc.selection():
		elements.append(doc.get_element(str(id)))
	if TemplatesScript.save_template(name, elements):
		_set_status("Template « %s » enregistré (%d éléments)." % [name, elements.size()])
		_refresh_templates()
	else:
		_set_status("Échec de l'enregistrement du template.")

## Bibliothèque de décors : une rangée de catégories, puis les vignettes.
## Cliquer une vignette arme l'outil Décor avec cet asset.
func _refresh_asset_library() -> void:
	if _asset_category_row == null or _asset_grid == null:
		return
	for child in _asset_category_row.get_children():
		child.queue_free()
	for child in _asset_grid.get_children():
		child.queue_free()
	var objects_mode := _prop_category == "objects3d"
	if _asset_search != null:
		_asset_search.visible = objects_mode
	if _asset_filter_row != null:
		_asset_filter_row.visible = objects_mode
		for child in _asset_filter_row.get_children():
			child.queue_free()

	# Catégorie spéciale en tête : objets 3D livrés (GLB exportés de Blender).
	var mesh_btn := Button.new()
	mesh_btn.text = "🧊 Objets 3D"
	mesh_btn.toggle_mode = true
	mesh_btn.button_pressed = _prop_category == "objects3d"
	mesh_btn.add_theme_font_size_override("font_size", 12)
	mesh_btn.tooltip_text = "Meshes 3D posables (bâtiments, tours, ponts, rochers…)\nExport Blender : voir docs/BLENDER_PIPELINE.md"
	mesh_btn.pressed.connect(func():
		_prop_category = "objects3d"
		_refresh_asset_library()
	)
	_asset_category_row.add_child(mesh_btn)

	for category_variant in AssetLibraryScript.CATEGORIES:
		var category: Dictionary = category_variant
		var category_id := str(category["id"])
		var btn := Button.new()
		btn.text = "%s %s" % [category["icon"], category["label"]]
		btn.toggle_mode = true
		btn.button_pressed = category_id == _prop_category
		btn.add_theme_font_size_override("font_size", 12)
		btn.pressed.connect(func():
			_prop_category = category_id
			_refresh_asset_library()
		)
		_asset_category_row.add_child(btn)

	if _prop_category == "objects3d":
		_build_object3d_filters()
		_refresh_object3d_library()
		return

	var assets: Array = AssetLibraryScript.list_assets(_prop_category)
	if assets.is_empty():
		_asset_hint.text = "Aucun décor dans « %s ». Importez des PNG détourés (fond transparent) : maisons, charrettes, tonneaux, arbres…" % \
			AssetLibraryScript.category(_prop_category).get("label", _prop_category)
		return
	_asset_hint.text = "%d décor(s) — cliquez pour armer l'outil, puis cliquez la carte." % assets.size()

	for asset_variant in assets:
		var asset: Dictionary = asset_variant
		var path := str(asset.get("path", ""))
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(84, 92)
		btn.tooltip_text = "%s\n%s" % [asset.get("name", ""), path.get_file()]
		btn.toggle_mode = true
		btn.button_pressed = path == _prop_asset
		btn.icon = AssetLibraryScript.load_thumbnail(path)
		btn.expand_icon = true
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		btn.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		btn.text = str(asset.get("name", "")).substr(0, 12)
		btn.add_theme_font_size_override("font_size", 12)
		btn.pressed.connect(func(): _select_prop_asset(asset))
		_asset_grid.add_child(btn)

		var remove := Button.new()
		remove.text = "✕"
		remove.flat = true
		remove.custom_minimum_size = Vector2(18, 18)
		remove.tooltip_text = "Retirer de la bibliothèque"
		remove.pressed.connect(func():
			AssetLibraryScript.remove_asset(path)
			if _prop_asset == path:
				_prop_asset = ""
			_refresh_asset_library()
		)
		btn.add_child(remove)

## Filtres rapides de la bibliothèque 3D (bâtiments, toits, personnages…).
const OBJECT3D_FILTERS := [
	["all", "Tous"],
	["buildings", "Bâtiments"],
	["roofs", "Toits & façades"],
	["characters", "Personnages"],
	["nature", "Nature"],
	["interiors", "Intérieurs"],
	["furniture", "Mobilier"],
]

func _build_object3d_filters() -> void:
	if _asset_filter_row == null:
		return
	for entry in OBJECT3D_FILTERS:
		var filter_id := str(entry[0])
		var btn := Button.new()
		btn.text = str(entry[1])
		btn.toggle_mode = true
		btn.button_pressed = _object3d_filter == filter_id
		btn.add_theme_font_size_override("font_size", 12)
		btn.pressed.connect(func():
			_object3d_filter = filter_id
			_refresh_asset_library()
		)
		_asset_filter_row.add_child(btn)

func _object3d_filter_matches(asset: Dictionary) -> bool:
	var path := str(asset.get("path", ""))
	var name := str(asset.get("name", "")).to_lower()
	var file := path.get_file().get_basename().to_lower()
	if not _object3d_search.is_empty():
		var haystack := "%s %s" % [name, file]
		if not haystack.contains(_object3d_search):
			return false
	if _object3d_filter == "all":
		return true
	var is_character := file.begins_with("pnj_")
	var roof_prefixes := ["toit_", "cheminee", "clocheton", "colombage", "porte_", "fenetre_", "balcon", "auvent", "escalier_"]
	var is_roof := false
	for prefix in roof_prefixes:
		if file.begins_with(str(prefix)):
			is_roof = true
			break
	var interior_names := [
		"table_tabourets", "comptoir", "tapis", "lit", "tonneau_couche",
		"sarcophage", "pile_os", "herse", "chaine_murale", "torche_murale",
	]
	var is_interior := file in interior_names
	var is_nature := path.contains("/vegetation/") or path.contains("/terrain/")
	var is_building := path.contains("/buildings/") and not is_roof and not is_character
	match _object3d_filter:
		"characters":
			return is_character
		"roofs":
			return is_roof
		"interiors":
			return is_interior
		"nature":
			return is_nature
		"buildings":
			return is_building
		"furniture":
			return not is_character and not is_roof and not is_interior and not is_nature and not is_building
	return true

## Liste les meshes 3D livrés et importés par l'utilisateur
## (res://assets/objects3d/<catégorie>/*.glb + user://map_assets/objects3d/...).
func _refresh_object3d_library() -> void:
	if _mesh_import_dialog == null:
		_mesh_import_dialog = FileDialog.new()
		_mesh_import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_mesh_import_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_mesh_import_dialog.filters = PackedStringArray(["*.glb, *.gltf ; Modèles 3D"])
		_mesh_import_dialog.title = "Importer un modèle 3D (GLB / glTF)"
		_mesh_import_dialog.ok_button_text = "Importer"
		_mesh_import_dialog.cancel_button_text = "Annuler"
		_mesh_import_dialog.file_selected.connect(_on_object3d_import_selected)
		add_child(_mesh_import_dialog)

	var assets: Array = AssetLibraryScript.list_object3d_assets()
	var filtered: Array = []
	for asset_variant in assets:
		if _object3d_filter_matches(asset_variant as Dictionary):
			filtered.append(asset_variant)
	_asset_hint.text = "%d / %d objet(s) 3D — cliquez pour armer l'outil, puis cliquez la carte." % [filtered.size(), assets.size()] if not assets.is_empty() \
		else "Aucun objet 3D. Cliquez « Importer un GLB… » ou déposez des .glb dans game/assets/objects3d/."

	var import_btn := Button.new()
	import_btn.text = "＋ Importer un GLB…"
	import_btn.custom_minimum_size = Vector2(84, 40)
	import_btn.tooltip_text = "Ajoute un modèle .glb/.gltf à VOTRE bibliothèque (user://map_assets/objects3d/). Une vignette est générée automatiquement."
	import_btn.add_theme_font_size_override("font_size", 12)
	import_btn.pressed.connect(func(): _mesh_import_dialog.popup_centered(Vector2i(900, 620)))
	_asset_grid.add_child(import_btn)

	for asset_variant in filtered:
		var asset: Dictionary = asset_variant
		var path := str(asset.get("path", ""))
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(84, 92)
		btn.tooltip_text = "%s\n%s\n%s" % [asset.get("name", ""), path.get_file(), path]
		btn.toggle_mode = true
		btn.button_pressed = path == _mesh_asset
		var thumb: Texture2D = AssetLibraryScript.load_object3d_thumbnail(path)
		if thumb != null:
			btn.icon = thumb
			btn.expand_icon = true
			btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			btn.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		else:
			btn.text = "🧊"
		btn.add_theme_font_size_override("font_size", 12)
		btn.pressed.connect(func(): _select_mesh_asset(asset))
		_asset_grid.add_child(btn)

		# Les assets importés par l'utilisateur peuvent être retirés.
		if bool(asset.get("user", false)):
			var remove := Button.new()
			remove.text = "✕"
			remove.flat = true
			remove.custom_minimum_size = Vector2(18, 18)
			remove.tooltip_text = "Retirer cet objet 3D importé"
			remove.pressed.connect(func():
				AssetLibraryScript.remove_object3d(path)
				if _mesh_asset == path:
					_mesh_asset = ""
				_refresh_asset_library()
			)
			btn.add_child(remove)

## Import d'un GLB choisi par le MJ : copie dans user://, vignette auto, outil armé.
func _on_object3d_import_selected(source_path: String) -> void:
	var entry: Dictionary = AssetLibraryScript.import_object3d(source_path, "imports")
	if entry.is_empty():
		_set_status("Import 3D impossible : fichier .glb/.gltf invalide ou illisible.")
		return
	var asset_path := str(entry.get("path", ""))
	await _generate_object3d_thumbnail(asset_path)
	_prop_category = "objects3d"
	_mesh_asset = asset_path
	_mesh_scale = 1.0
	_mesh_rotation = 0.0
	_set_tool(ToolsScript.MESH)
	_refresh_asset_library()
	_set_status("Objet 3D « %s » importé — cliquez la carte." % entry.get("name", ""))

## Génère une vignette 256×256 du GLB (rendu hors écran) pour la bibliothèque.
## Silencieux en cas d'échec : la bibliothèque affiche alors l'icône 🧊.
func _generate_object3d_thumbnail(asset_path: String) -> void:
	var thumb_path := AssetLibraryScript.object3d_thumb_path(asset_path)
	if thumb_path.is_empty():
		return
	if FileAccess.file_exists(ProjectSettings.globalize_path(thumb_path)):
		return
	var scene: Node3D = AssetLibraryScript.instantiate_object3d_scene(asset_path)
	if scene == null:
		return
	var boxes: Array = []
	_construction._collect_mesh_aabbs(scene, Transform3D.IDENTITY, boxes)
	if boxes.is_empty():
		scene.free()
		return
	var merged: AABB = boxes[0]
	for i in range(1, boxes.size()):
		merged = merged.merge(boxes[i])
	var max_dim := maxf(merged.size.x, maxf(merged.size.y, merged.size.z))
	if max_dim <= 0.0001:
		scene.free()
		return
	var fit := 1.8 / max_dim
	scene.scale = Vector3.ONE * fit
	scene.position = Vector3(
		-(merged.position.x + merged.size.x * 0.5) * fit,
		-merged.position.y * fit,
		-(merged.position.z + merged.size.z * 0.5) * fit
	)

	var viewport := SubViewport.new()
	viewport.size = Vector2i(256, 256)
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.add_child(scene)
	var camera := Camera3D.new()
	camera.fov = 35.0
	viewport.add_child(camera)
	camera.look_at_from_position(Vector3(1.55, 1.25, 2.1), Vector3(0.0, 0.55, 0.0))
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, -38.0, 0.0)
	sun.light_energy = 1.15
	viewport.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-30.0, 140.0, 0.0)
	fill.light_energy = 0.35
	viewport.add_child(fill)
	add_child(viewport)
	for _i in range(5):
		await get_tree().process_frame
	var image: Image = viewport.get_texture().get_image()
	if image != null:
		image.convert(Image.FORMAT_RGBA8)
		image.save_png(ProjectSettings.globalize_path(thumb_path))
		AssetLibraryScript.clear_caches()
	viewport.queue_free()

## Les bâtiments restent droits sur une pente ; la végétation et les rochers
## peuvent s'incliner pour épouser le terrain.
func _mesh_tilt_default(asset: Dictionary) -> bool:
	var category := str(asset.get("category", ""))
	return category == "vegetation" or category == "terrain"

func _select_mesh_asset(asset: Dictionary) -> void:
	_mesh_asset = str(asset.get("path", ""))
	_mesh_scale = 1.0
	_mesh_rotation = 0.0
	_set_tool(ToolsScript.MESH)
	_refresh_asset_library()
	_set_status("Objet 3D « %s » prêt — cliquez la carte." % asset.get("name", ""))

func _select_prop_asset(asset: Dictionary) -> void:
	_prop_asset = str(asset.get("path", ""))
	_prop_size = float(asset.get("size", 2.0))
	_prop_standing = bool(asset.get("standing", true))
	if MapRenderStyleScript.prefer_flat_props(doc.map_data):
		_prop_standing = false
	_prop_rotation = 0.0
	_set_tool(ToolsScript.PROP)
	_refresh_asset_library()
	_set_status("Décor « %s » prêt — cliquez la carte." % asset.get("name", ""))

func _on_assets_imported(paths: PackedStringArray) -> void:
	var count := 0
	for path in paths:
		if not (AssetLibraryScript.import_asset(path, _prop_category) as Dictionary).is_empty():
			count += 1
	_refresh_asset_library()
	_set_status("%d décor(s) importé(s) dans « %s »." % [
		count, AssetLibraryScript.category(_prop_category).get("label", _prop_category)])

func _refresh_templates() -> void:
	if _template_list == null:
		return
	for child in _template_list.get_children():
		child.queue_free()
	var templates: Array = TemplatesScript.list_templates()
	if templates.is_empty():
		var empty := Label.new()
		empty.text = "Aucun template. Sélectionnez des éléments puis « ＋ Depuis la sélection »."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.add_theme_font_size_override("font_size", 12)
		empty.add_theme_color_override("font_color", CartographerThemeScript.color("muted"))
		_template_list.add_child(empty)
		return
	for entry_variant in templates:
		var entry: Dictionary = entry_variant
		var template_name := str(entry["name"])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 3)
		_template_list.add_child(row)
		var btn := Button.new()
		btn.text = "🧩 %s (%d)" % [template_name, int(entry.get("elementCount", 0))]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.clip_text = true
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func():
			_selected_template = template_name
			_template_rotation = 0
			_set_tool(ToolsScript.TEMPLATE)
			_set_status("Template « %s » prêt — cliquez la carte (R pour pivoter)." % template_name)
		)
		row.add_child(btn)
		var rot := Button.new()
		rot.text = "⟳"
		rot.custom_minimum_size = Vector2(28, 24)
		rot.tooltip_text = "Pivoter de 90°"
		rot.pressed.connect(func():
			_selected_template = template_name
			_template_rotation = (_template_rotation + 1) % 4
			_set_status("Rotation du template : %d°" % (_template_rotation * 90))
			_refresh_ghost()
		)
		row.add_child(rot)
		var del := Button.new()
		del.text = "✕"
		del.custom_minimum_size = Vector2(26, 24)
		del.pressed.connect(func():
			TemplatesScript.delete_template(template_name)
			_refresh_templates()
		)
		row.add_child(del)

func _place_template(grid: Vector2) -> void:
	if _selected_template.is_empty():
		_set_status("Choisissez un template dans la bibliothèque.")
		return
	var footprint: Vector2 = TemplatesScript.footprint(_selected_template, _template_rotation)
	var origin := grid - footprint * 0.5
	var elements: Array = TemplatesScript.elements_for_placement(_selected_template, origin.x, origin.y, _template_rotation)
	if elements.is_empty():
		_set_status("Template vide.")
		return
	doc.begin_transaction()
	var new_ids: Array = []
	for elem_variant in elements:
		var elem: Dictionary = elem_variant
		new_ids.append(doc.add_element(elem, str(elem.get("kind", DocumentScript.KIND_TOKEN)), "Template"))
	doc.commit_transaction()
	doc.set_selection(new_ids)
	_refresh_terrain_live()
	_set_status("Template posé (%d éléments)." % new_ids.size())

# ===========================================================================
# Clavier
# ===========================================================================

func _unhandled_key_input(event: InputEvent) -> void:
	if not _editable or not is_visible_in_tree():
		return
	if not (event is InputEventKey):
		return
	# Menu Paramètres ouvert : il capte ses propres touches (Échap / F10).
	if _parametres != null and _parametres.visible:
		return
	var key := event as InputEventKey
	if key.keycode == KEY_SPACE:
		_space_held = key.pressed
		return
	if not key.pressed or key.echo:
		return
	# Remap des raccourcis (menu Paramètres) : la touche personnalisée est
	# traduite vers la touche d'origine AVANT les tests de keycode ci-dessous,
	# et l'ancienne touche d'une action remappée est neutralisée (null).
	var translated := AppSettings.translate_key_event(key) as InputEventKey
	if translated == null:
		get_viewport().set_input_as_handled()
		return
	key = translated

	# Pendant un drag / tracé : Échap annule, le reste des raccourcis outils est ignoré.
	var gesturing := _press_mode != "none"
	if gesturing and key.keycode != KEY_ESCAPE:
		if key.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_DELETE, KEY_BACKSPACE]:
			get_viewport().set_input_as_handled()
			return
		# Les lettres d'outils ne doivent pas changer d'outil en plein geste.
		var tool_probe := ToolsScript.tool_for_shortcut(OS.get_keycode_string(key.keycode))
		if not tool_probe.is_empty() and not key.ctrl_pressed:
			get_viewport().set_input_as_handled()
			return

	# Raccourcis façon Blender : [ ] = rayon de brosse − / + (sculpture).
	if key.keycode in [KEY_BRACKETLEFT, KEY_BRACKETRIGHT]:
		if _tool == ToolsScript.TERRAIN_HEIGHT:
			var factor := 0.9 if key.keycode == KEY_BRACKETLEFT else 1.1
			_carve_radius = clampf(_carve_radius * factor, 0.3, 6.0)
			_rebuild_tool_options()
			_refresh_ghost()
			_set_status("Rayon de brosse : %.2f case(s)." % _carve_radius)
			get_viewport().set_input_as_handled()
		return

	if key.ctrl_pressed:
		match key.keycode:
			KEY_Z:
				if key.shift_pressed:
					_do_redo()
				else:
					_do_undo()
			KEY_Y:
				_do_redo()
			KEY_C:
				_set_status("%d élément(s) copié(s)." % doc.copy_selection())
			KEY_X:
				_set_status("%d élément(s) coupé(s)." % doc.cut_selection())
				_refresh_terrain_live()
			KEY_V:
				if _overlay.hover_valid:
					doc.paste(_snap(_overlay.hover_grid).x, _snap(_overlay.hover_grid).y)
				else:
					doc.paste()
				_refresh_terrain_live()
			KEY_D:
				doc.duplicate_selection()
				_refresh_terrain_live()
			KEY_A:
				doc.select_all()
			KEY_I:
				doc.invert_selection()
			KEY_G:
				if key.shift_pressed:
					doc.ungroup_selection()
				else:
					doc.group_selection()
			KEY_S:
				save_now()
			KEY_K:
				if _asset_search != null:
					_asset_search.grab_focus()
					_set_status("Recherche d'asset (Ctrl+K).")
			_:
				return
		get_viewport().set_input_as_handled()
		return

	match key.keycode:
		KEY_DELETE, KEY_BACKSPACE:
			_delete_selection()
		KEY_ESCAPE:
			if _overlay and _overlay.measure_active:
				_overlay.measure_active = false
				_refresh_overlay()
				_set_status("Mesure effacée.")
			elif _press_mode != "none" or not _overlay.polygon_points.is_empty() or not _link_source.is_empty():
				_cancel_action()
			else:
				_open_esc_menu()
		KEY_ENTER, KEY_KP_ENTER:
			if not _overlay.polygon_points.is_empty():
				_close_polygon()
		KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN:
			var step := 1.0 if key.shift_pressed else maxf(ToolsScript.snap_step(_snap_mode), 0.25)
			var delta := Vector2.ZERO
			if key.keycode == KEY_LEFT:
				delta.x = -step
			elif key.keycode == KEY_RIGHT:
				delta.x = step
			elif key.keycode == KEY_UP:
				delta.y = -step
			else:
				delta.y = step
			doc.move_elements_by(doc.selection(), delta.x, delta.y)
			# La mutation a déclaré ses couches (meshes/props/…) : la synchro
			# ciblée de `_on_doc_changed` suffit, pas de rebuild complet.
		KEY_PAGEUP:
			doc.bring_forward()
			_sync_engine(false, DirtyLayersScript.of("meshes"))
		KEY_PAGEDOWN:
			doc.send_backward()
			_sync_engine(false, DirtyLayersScript.of("meshes"))
		KEY_TAB:
			_toggle_ui(key.shift_pressed)
		KEY_F10:
			_open_parametres()
		KEY_F11:
			_toggle_fullscreen()
		KEY_HOME:
			_focus_map()
		KEY_B:
			_toggle_palette("lib")
		KEY_N:
			# N comme le N-panel de Blender : palette droite (Inspecteur…).
			_toggle_palette("right")
		KEY_S:
			# S : options de l'outil actif (Rayon, Force, symétrie…).
			_toggle_palette("opts")
		KEY_A:
			_open_flyout()
		KEY_I:
			if _right_tabs != null:
				_right_tabs.current_tab = 0
		KEY_L:
			if _right_tabs != null:
				_right_tabs.current_tab = 1
		KEY_C:
			if _right_tabs != null:
				_right_tabs.current_tab = 2
		KEY_R:
			if _tool == ToolsScript.TEMPLATE:
				_template_rotation = (_template_rotation + 1) % 4
				_refresh_ghost()
			elif _tool == ToolsScript.PROP:
				_prop_rotation = fmod(_prop_rotation + 90.0, 360.0)
				_set_status("Rotation du décor : %d°" % int(_prop_rotation))
				_refresh_ghost()
			elif _tool == ToolsScript.MESH:
				_mesh_rotation = fmod(_mesh_rotation + 90.0, 360.0)
				_set_status("Rotation de l'objet 3D : %d°" % int(_mesh_rotation))
				_refresh_ghost()
			else:
				_apply_shortcut_tool(key)
				return
		_:
			_apply_shortcut_tool(key)
			return
	get_viewport().set_input_as_handled()

func _apply_shortcut_tool(key: InputEventKey) -> void:
	if _press_mode != "none":
		return
	var text := OS.get_keycode_string(key.keycode)
	var tool_id := ToolsScript.tool_for_shortcut(text)
	if tool_id.is_empty():
		return
	_set_tool(tool_id)
	get_viewport().set_input_as_handled()

## Masque / réaffiche l'interface (Tab) pour laisser la carte en plein écran.
## `immersive` (Shift+Tab) masque tout ; Tab simple masque aussi les docks mais
## garde la barre supérieure.
func _toggle_ui(immersive: bool) -> void:
	_ui_hidden = not _ui_hidden
	_apply_palette_visibility()
	_set_status("Interface masquée (Tab pour réafficher)." if _ui_hidden else "Interface affichée.")

# ---------------------------------------------------------------------------
# Dispositions persistées (P2.16) — presets de layout façon workspaces Blender.
# ---------------------------------------------------------------------------

## `ui_hidden` = canevas nu ; `library` = dock bibliothèque visible.
const LAYOUT_PRESETS := {
	"confort": {"ui_hidden": false, "library": true},
	"artiste": {"ui_hidden": false, "library": false},
	"minimal": {"ui_hidden": true, "library": false},
}

## Applique une disposition nommée (confort | artiste | minimal).
func _apply_layout_preset(layout: String) -> void:
	var preset: Dictionary = LAYOUT_PRESETS.get(layout, LAYOUT_PRESETS["confort"])
	_ui_hidden = bool(preset.get("ui_hidden", false))
	_palette_lib = bool(preset.get("library", true))
	_apply_palette_visibility()

## Choix utilisateur (menu Échap) : applique la disposition ET la persiste.
func _on_layout_selected(layout: String, label: String) -> void:
	_apply_layout_preset(layout)
	AppSettings.set_value("interface", "editor_layout", layout)
	_set_status("Disposition « %s » appliquée." % label)

## Bascule le plein écran (F11).
func _toggle_fullscreen() -> void:
	var mode := DisplayServer.window_get_mode()
	if mode == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	# Le réglage persiste (menu Paramètres → Fenêtre & boucle de rendu).
	AppSettings.sync_window_mode_from_display()

# ===========================================================================
# Menu Paramètres (atelier plein écran) & préférences d'application
# ===========================================================================

## Construit l'atelier de paramètres (caché au démarrage) et enregistre le
## moteur 3D auprès d'`AppSettings` pour que les surcharges suivent la carte.
func _create_parametres_menu() -> void:
	if _parametres != null:
		return
	if _engine != null:
		AppSettings.register_engine(_engine)
	_parametres = ParametresScript.new()
	_parametres.setup(self)
	_parametres.closed.connect(func(): _set_status("Paramètres fermés."))
	add_child(_parametres)

func _open_parametres() -> void:
	if _parametres == null:
		return
	if _esc_menu != null and _esc_menu.visible:
		_esc_menu.hide()
	_parametres.call("open")

## Applique les préférences d'affichage de l'éditeur : compteur FPS, mini-carte,
## barre d'aide et délai des infobulles.
func _apply_display_preferences() -> void:
	var fps_visible := bool(AppSettings.get_display("fps_visible"))
	var position := str(AppSettings.get_display("fps_position"))
	if _fps_lbl != null:
		_fps_lbl.visible = fps_visible and position == "status"
		_fps_lbl.text = _fps_text()
	if _fps_overlay == null:
		_build_fps_overlay()
	if _fps_overlay != null:
		_fps_overlay.visible = fps_visible and position == "top_right"
	var show_minimap := bool(AppSettings.get_interface("show_minimap"))
	for path in ["%MinimapHost", "%LblMinimap"]:
		var node := get_node_or_null(path)
		if node is CanvasItem:
			(node as CanvasItem).visible = show_minimap
	if _hint_lbl != null:
		_hint_lbl.visible = bool(AppSettings.get_interface("show_hint_bar"))
	AppSettings.apply_tooltip_delay()

## Compteur FPS en surimpression (préférence « coin supérieur droit »).
func _build_fps_overlay() -> void:
	_fps_overlay = Label.new()
	_fps_overlay.text = "FPS —"
	_fps_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fps_overlay.z_index = 320
	_fps_overlay.add_theme_font_size_override("font_size", 12)
	_fps_overlay.add_theme_color_override("font_color", CartographerThemeScript.color("muted"))
	_fps_overlay.add_theme_color_override("font_shadow_color", CartographerThemeScript.color("brand_shadow"))
	_fps_overlay.add_theme_constant_override("shadow_offset_y", 2)
	_fps_overlay.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_fps_overlay.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_fps_overlay.offset_right = -14.0
	_fps_overlay.offset_top = 12.0
	_fps_overlay.visible = false
	add_child(_fps_overlay)

func _on_app_settings_changed(section: String) -> void:
	match section:
		AppSettings.SECTION_DISPLAY:
			_apply_display_preferences()
		AppSettings.SECTION_INTERFACE:
			_apply_display_preferences()
			_apply_theme_preferences()
			# La taille de l'interface passe par le facteur du canvas racine :
			# les docks doivent recalculer leurs largeurs.
			_layout_force = true
			call_deferred("_apply_responsive_layout")
		AppSettings.SECTION_RENDERING:
			AppSettings.apply_to_engine(_engine)
		AppSettings.SECTION_KEYS:
			_rebuild_palette_v2()

# --- Thème : variante de palette ------------------------------------------

## Propriétés de couleur et de style que les composants posent en local
## (`add_theme_*_override`) : on les re-colore à chaud en changeant de variante.
const THEME_COLOR_OVERRIDES := [
	"font_color", "font_hover_color", "font_pressed_color", "font_focus_color",
	"font_disabled_color", "font_shadow_color", "font_outline_color",
	"font_color_disabled", "font_selected_color", "font_unselected_color",
	"font_accelerator_color", "caret_color", "selection_color",
	"icon_normal_color", "icon_hover_color", "icon_pressed_color",
	"icon_focus_color", "icon_disabled_color",
]
const THEME_STYLEBOX_OVERRIDES := [
	"panel", "normal", "hover", "pressed", "disabled", "focus",
	"tab_selected", "tab_unselected", "tab_hovered",
	"scroll", "grabber", "slider", "grabber_area", "separator",
	"background", "content", "frame", "fill",
]

## Applique la variante de thème : reconstruit le `Theme` Godot, re-colore les
## surcharges locales déjà posées dans tout l'éditeur (chrome immersive,
## palettes, inspecteur, docks, menu Paramètres…) puis rafraîchit les rares
## composants qui dessinent leurs propres couleurs.
func _apply_theme_preferences() -> void:
	var variant := str(AppSettings.get_interface("theme"))
	if variant == _theme_variant:
		return
	var previous := _theme_variant
	_theme_variant = variant
	CartographerThemeScript.set_active_variant(variant)
	theme = CartographerThemeScript.build(true, variant)
	_retheme_subtree(self, CartographerThemeScript.retheme_colors(previous, variant))
	# Palettes reconstruites avec les nouvelles couleurs (elles lisent la
	# palette active au moment de la construction).
	_rebuild_palette_v2()
	if _flyout != null and is_instance_valid(_flyout):
		_flyout.queue_free()
		_flyout = null
	_build_more_tools()
	_rebuild_tool_options()
	if _parametres != null and _parametres.has_method("refresh_theme_palette"):
		_parametres.call("refresh_theme_palette")
	_set_status("Thème : %s." % CartographerThemeScript.variant_label(variant))

## Re-colore récursivement les surcharges locales qui portent une couleur de
## l'ancienne palette. Les couleurs fonctionnelles (matières du terrain, poignées
## de sélection, aperçus d'objets) ne sont pas dans la table : elles ne bougent pas.
func _retheme_subtree(node: Node, mapping: Dictionary) -> void:
	if mapping.is_empty():
		return
	if node is Control:
		var control: Control = node
		for item in THEME_COLOR_OVERRIDES:
			if not control.has_theme_color_override(item):
				continue
			var current := control.get_theme_color(item)
			if mapping.has(current):
				control.add_theme_color_override(item, mapping[current])
		for item in THEME_STYLEBOX_OVERRIDES:
			if not control.has_theme_stylebox_override(item):
				continue
			var style := control.get_theme_stylebox(item)
			if not (style is StyleBoxFlat):
				continue
			var flat := style as StyleBoxFlat
			var recolored := flat.duplicate() as StyleBoxFlat
			if mapping.has(flat.bg_color):
				recolored.bg_color = mapping[flat.bg_color]
			if mapping.has(flat.border_color):
				recolored.border_color = mapping[flat.border_color]
			control.add_theme_stylebox_override(item, recolored)
	for child in node.get_children():
		_retheme_subtree(child, mapping)

## Suppression de la sélection, avec confirmation optionnelle (menu Paramètres).
func _delete_selection() -> void:
	if doc.selection().is_empty():
		return
	if not bool(AppSettings.get_interface("confirm_delete")):
		_delete_selection_now()
		return
	if _delete_confirm_dialog == null:
		_delete_confirm_dialog = ConfirmationDialog.new()
		_delete_confirm_dialog.title = "Supprimer la sélection"
		_delete_confirm_dialog.dialog_text = "Supprimer définitivement les éléments sélectionnés ?"
		_delete_confirm_dialog.ok_button_text = "Supprimer"
		_delete_confirm_dialog.cancel_button_text = "Annuler"
		_delete_confirm_dialog.confirmed.connect(func(): _delete_selection_now())
		add_child(_delete_confirm_dialog)
	_delete_confirm_dialog.popup_centered()

## Supprime la sélection en une seule passe : la synchro ciblée « remove »
## (couches du kind) retire les nœuds 3D ; seul un élément qui avait creusé le
## terrain (chemin, dallage…) demande un rafraîchissement de terrain. Le
## rebuild complet qui suivait coûtait ≈1,45 s sur la cité.
func _delete_selection_now() -> void:
	if doc.selection().is_empty():
		return
	var needs_terrain := false
	for id_variant in doc.selection():
		var elem: Dictionary = doc.get_element(str(id_variant))
		var restore = elem.get("terrain_restore", {})
		if restore is Dictionary and not (restore as Dictionary).is_empty():
			needs_terrain = true
			break
	doc.remove_elements(doc.selection())
	if needs_terrain:
		_refresh_terrain_live()
	_set_status("Sélection supprimée.")

## Cadre toute la carte (Home).
func _focus_map() -> void:
	var w := float(doc.map_data.get("width", 16))
	var h := float(doc.map_data.get("height", 12))
	if _engine != null and _engine.has_method("focus_grid_rect"):
		_engine.focus_grid_rect(Rect2(0.0, 0.0, w, h))
		_refresh_overlay()

## Affiche / masque le dock de bibliothèque (B).
func _toggle_library_dock() -> void:
	_toggle_palette("lib")

func _do_undo() -> void:
	# `doc.undo()` émet `changed("undo")` avec les couches réellement restaurées :
	# la synchro ciblée de `_on_doc_changed` s'en charge (plus de rebuild complet).
	if doc.undo():
		_set_status("Annulé.")
	else:
		_set_status("Rien à annuler.")

func _do_redo() -> void:
	if doc.redo():
		_set_status("Rétabli.")
	else:
		_set_status("Rien à rétablir.")

## Enregistre la carte puis lance une session de test (monde entier si la carte
## appartient à un monde de zones).
func _test_current_map() -> void:
	var map_id := str(doc.map_data.get("id", ""))
	if map_id.is_empty():
		_set_status("Impossible de tester : carte non enregistrée.")
		return
	save_now()
	var gd = get_node_or_null("/root/GameData")
	if gd == null or not gd.has_method("start_world_playtest"):
		_set_status("Session de test indisponible.")
		return
	var ids: Array = [map_id]
	var world_id := str(doc.map_data.get("worldId", ""))
	if not world_id.is_empty():
		var world_ids: Array = []
		for map_variant in MapData.maps:
			if not map_variant is Dictionary:
				continue
			var map: Dictionary = map_variant
			if str(map.get("worldId", "")) == world_id and str(map.get("renderMode", "")) == "complex":
				world_ids.append(str(map.get("id", "")))
		if not world_ids.is_empty():
			ids = world_ids
	if gd.start_world_playtest(ids, map_id):
		_set_status("Session de test lancée (%d zone(s))." % ids.size())
	else:
		_set_status("Impossible de lancer la session de test.")

## Vérifie la carte et affiche un rapport (tailles de tampons, objets hors
## limites, assets manquants, eau sans dépression, liens de zone cassés).
func _validate_map() -> void:
	if _validate_dialog == null:
		_build_dialogs()
	var issues := _collect_map_issues()
	var header := _map_report_header()
	if issues.is_empty():
		_validate_text.text = "%s\n[color=#9fe08a]✓ Aucun problème détecté.[/color]" % header
	else:
		var lines: Array = ["%s" % header, "[b]%d problème(s) détecté(s)[/b]" % issues.size(), ""]
		for issue in issues:
			lines.append("• %s" % str(issue))
		_validate_text.text = "\n".join(lines)
	_validate_dialog.popup_centered(Vector2i(620, 420))
	_set_status("Vérification : %d problème(s)." % issues.size())

## Résumé chiffré de la carte affiché en tête du rapport de vérification.
func _map_report_header() -> String:
	var map: Dictionary = doc.map_data
	var w := int(map.get("width", 0))
	var h := int(map.get("height", 0))
	var counts := {"mesh": 0, "prop": 0, "marker": 0}
	for key in [["meshes", "mesh"], ["props", "prop"], ["markers", "marker"]]:
		var elements = map.get(key[0], [])
		if elements is Array:
			counts[key[1]] = (elements as Array).size()
	var heights = map.get("terrainHeights", [])
	var min_h := 0.0
	var max_h := 0.0
	if heights is Array and not (heights as Array).is_empty():
		min_h = float((heights as Array)[0])
		max_h = min_h
		for value in heights:
			min_h = minf(min_h, float(value))
			max_h = maxf(max_h, float(value))
	var mat_counts := [0, 0, 0, 0, 0]
	var materials = map.get("terrainMaterials", [])
	if materials is Array:
		for value in materials:
			var m := clampi(int(value), 0, 4)
			mat_counts[m] += 1
	var water := float(map.get("waterLevel", -1.0))
	var world_id := str(map.get("worldId", ""))
	return ("[b]Carte[/b] : %s — %d×%d cases · objets %d, décors %d, marqueurs %d\n" \
		+ "Relief : %.2f à %.2f · eau : %s · monde : %s\n"
		+ "Sols : herbe %d, terre %d, pierre %d, neige %d, sable %d") % [
		str(map.get("title", "Carte")), w, h,
		int(counts["mesh"]), int(counts["prop"]), int(counts["marker"]),
		min_h, max_h,
		("niveau %.2f" % water) if water > -1.0 else "aucune",
		world_id if not world_id.is_empty() else "—",
		int(mat_counts[0]), int(mat_counts[1]), int(mat_counts[2]),
		int(mat_counts[3]), int(mat_counts[4]),
	]

## Liste des problèmes détectés sur la carte courante (vide si tout est bon).
func _collect_map_issues() -> Array:
	var issues: Array = []
	var map: Dictionary = doc.map_data
	var w := int(map.get("width", 0))
	var h := int(map.get("height", 0))
	if w <= 0 or h <= 0:
		issues.append("Dimensions invalides (%d×%d)." % [w, h])
		return issues
	var expected := w * h
	for key in ["terrainHeights", "terrainMaterials"]:
		var buffer = map.get(key, [])
		if not buffer is Array or (buffer as Array).size() != expected:
			issues.append("%s : %d valeurs pour %d cases." % [key, (buffer as Array).size() if buffer is Array else 0, expected])
	for key in ["meshes", "props", "markers"]:
		var elements = map.get(key, [])
		if not elements is Array:
			continue
		for element_variant in elements:
			if not element_variant is Dictionary:
				continue
			var element: Dictionary = element_variant
			var ex := float(element.get("x", 0.0))
			var ey := float(element.get("y", 0.0))
			if ex < -0.5 or ey < -0.5 or ex > float(w) - 0.5 or ey > float(h) - 0.5:
				issues.append("%s hors carte en %.1f,%.1f." % [str(element.get("label", element.get("id", key))), ex, ey])
			var asset := str(element.get("asset", ""))
			if not asset.is_empty() and not FileAccess.file_exists(asset):
				issues.append("Asset introuvable : %s." % asset)
	var water := float(map.get("waterLevel", -1.0))
	if water > -1.0:
		var heights = map.get("terrainHeights", [])
		var has_hollow := false
		if heights is Array:
			for value in heights:
				if float(value) < water - 0.01:
					has_hollow = true
					break
		if not has_hollow:
			issues.append("Eau au niveau %.2f sans dépression : la carte serait inondée." % water)
	var world_id := str(map.get("worldId", ""))
	if not world_id.is_empty():
		var edges: Dictionary = map.get("edges", {}) if map.get("edges") is Dictionary else {}
		for side in edges:
			var edge = edges[side]
			if not edge is Dictionary:
				continue
			var target := str((edge as Dictionary).get("target", ""))
			if target.is_empty():
				continue
			if MapData.get_by_id(target).is_empty():
				issues.append("Lien %s vers une zone inexistante (%s)." % [side, target])
	return issues

func _open_export_image() -> void:
	_export_image_dialog.current_file = "%s.png" % str(doc.map_data.get("title", "carte")).validate_filename()
	_export_image_dialog.popup_centered_ratio(0.6)

func _on_export_image_selected(path: String) -> void:
	var save_path := path if path.to_lower().ends_with(".png") else path + ".png"
	_export_map_image(save_path)

## Capture le viewport 3D de la carte (sans l'UI) et l'écrit en PNG.
func _export_map_image(path: String) -> void:
	_do_export_map_image(path)

func _do_export_map_image(path: String) -> void:
	await get_tree().process_frame
	if _engine == null or _engine._viewport == null:
		_set_status("Capture impossible.")
		return
	var texture: Texture2D = _engine._viewport.get_texture()
	if texture == null:
		_set_status("Capture impossible (viewport vide).")
		return
	var image: Image = texture.get_image()
	if image == null:
		_set_status("Capture impossible (mode headless).")
		return
	image.convert(Image.FORMAT_RGBA8)
	var err := image.save_png(path)
	if err == OK:
		_set_status("Image exportée : %s" % path)
	else:
		_set_status("Échec de l'écriture de l'image.")

func _open_help() -> void:
	if _help_dialog == null:
		_build_dialogs()
	_help_dialog.popup_centered(Vector2i(720, 600))

func _open_esc_menu() -> void:
	if _esc_menu == null:
		return
	if _esc_menu.has_method("sync_policy"):
		_esc_menu.sync_policy(_save_policy)
	if _esc_menu.has_method("open_centered"):
		_esc_menu.open_centered()
	else:
		_esc_menu.popup_centered(Vector2i(340, 520))

## Crée la carte d'un lieu. La carte courante est enregistrée d'abord : elle
## doit contenir le lieu pour que MapData puisse y écrire le lien retour.
func _on_create_interior_requested(element_id: String) -> void:
	var elem: Dictionary = doc.get_element(element_id)
	if elem.is_empty():
		return
	_create_interior_at(Vector2(float(elem.get("x", 0.0)), float(elem.get("y", 0.0))))

func _on_child_map_requested(area_id: String) -> void:
	var map_id := str(doc.map_data.get("id", ""))
	if map_id.is_empty() or area_id.is_empty():
		return
	save_now()
	var child := MapData.create_child_map_for_area(map_id, area_id)
	if child.is_empty():
		_set_status("Impossible de créer la carte de ce lieu.")
		return
	# On recharge pour récupérer le lien écrit côté MapData.
	doc.load_map(MapData.get_by_id(map_id))
	_sync_settings_ui()
	_refresh_panels()
	_refresh_breadcrumb()
	_set_status("Carte « %s » créée. Ouvrez-la pour la composer." % child.get("title", ""))

func _on_open_map_requested(map_id: String) -> void:
	if map_id.is_empty():
		return
	if doc.is_dirty():
		save_now()
	open_map_requested.emit(map_id)

## Ouvre la zone précédente/suivante du monde courant (navigation rapide).
func _cycle_world_map(direction: int) -> void:
	var map_id := str(doc.map_data.get("id", ""))
	var world_id := str(doc.map_data.get("worldId", ""))
	if map_id.is_empty() or world_id.is_empty():
		_set_status("Cette carte n'appartient pas à un monde.")
		return
	var zones: Array = []
	for map_variant in MapData.maps:
		if not map_variant is Dictionary:
			continue
		var map: Dictionary = map_variant
		if str(map.get("worldId", "")) != world_id or str(map.get("renderMode", "")) != "complex":
			continue
		zones.append(map)
	if zones.size() <= 1:
		return
	zones.sort_custom(func(a, b):
		var ay := int((a as Dictionary).get("zoneY", 0))
		var by := int((b as Dictionary).get("zoneY", 0))
		if ay == by:
			return int((a as Dictionary).get("zoneX", 0)) < int((b as Dictionary).get("zoneX", 0))
		return ay < by
	)
	var current := -1
	for i in range(zones.size()):
		if str((zones[i] as Dictionary).get("id", "")) == map_id:
			current = i
			break
	if current < 0:
		return
	var next := (current + direction + zones.size()) % zones.size()
	if next == current:
		return
	_on_open_map_requested(str((zones[next] as Dictionary).get("id", "")))

func _focus_selection() -> void:
	var bounds: Rect2 = doc.selection_bounds()
	if bounds.size == Vector2.ZERO:
		_engine.reset_zoom()
		return
	_engine.focus_grid_rect(bounds)
	_refresh_overlay()

func _focus_element(element_id: String) -> void:
	doc.select_only(element_id)
	_focus_selection()

# ===========================================================================
# Synchronisation moteur / panneaux
# ===========================================================================

## Accumulation des couches sales. Pendant un bulk edit (construction de scène),
## `changed` est débranché : les mutations n'appellent donc pas `_on_doc_changed`,
## et les couches s'empilent ici pour être consommées par la synchro unique de fin
## de bulk (une seule reconstruction, comme aujourd'hui).
var _pending_layers: PackedStringArray = PackedStringArray()
## Vrai dès qu'une mutation a déclaré ses couches (`layers_changed`). Permet de
## distinguer « aucune couche sale » (commit d'un drag sans delta) de
## « couches non déclarées » (repli sûr = rebuild complet).
var _pending_layers_declared: bool = false
## Couches réellement passées à la dernière synchro (`["all"]` = configure complet).
var _last_sync_layers: PackedStringArray = PackedStringArray()
## Statistiques du dernier `_sync_engine` (total + durées par couche du moteur).
var _last_sync_stats: Dictionary = {}
## Profondeur d'un bulk edit (0 = édition normale). Informatif : la synchro reste
## pilotée par `changed` ; aucune logique n'en dépend à l'étape (a).
var _sync_batch_depth: int = 0


## Une mutation a déclaré ses couches 3D sales : on les accumule seulement. La
## synchro reste déclenchée par `changed`, inchangée à l'étape (a).
func _on_doc_layers_changed(layers: PackedStringArray) -> void:
	# Même une liste vide est une DÉCLARATION (mutation 2D / commit sans delta) :
	# elle signifie « aucun calque 3D touché », à distinguer de « couches non
	# déclarées » (repli sûr = rebuild complet).
	_pending_layers_declared = true
	if layers.is_empty():
		return
	_pending_layers = DirtyLayersScript.union(_pending_layers, layers)


func _take_pending_layers() -> PackedStringArray:
	var layers := _pending_layers
	_pending_layers = PackedStringArray()
	return layers


## Entre / sort d'un bulk edit (appelés par `map_editor_construction`).
func _begin_sync_batch() -> void:
	_sync_batch_depth += 1


func _end_sync_batch() -> void:
	_sync_batch_depth = maxi(0, _sync_batch_depth - 1)


## Couches passées à la dernière synchro (`["all"]` = rebuild complet).
func get_last_sync_layers() -> PackedStringArray:
	return _last_sync_layers.duplicate()


## Statistiques du dernier rebuild : durée totale de `_sync_engine`, couches
## demandées et durées par couche relues du moteur 3D.
func get_last_rebuild_stats() -> Dictionary:
	return _last_sync_stats.duplicate(true)


func _sync_engine(reset_view: bool = false, layers: PackedStringArray = PackedStringArray()) -> void:
	if _engine == null or doc.map_data.is_empty():
		return
	# Synchro incrémentale — étape (b) : si la mutation ne touche QUE la couche
	# `meshes`, le moteur met à jour cette seule couche par DIFF (les objets
	# inchangés sont réutilisés, cf. `MapMeshes3D.sync()`). Tout le reste
	# (`["all"]`, terrain, style, mode joueur…) garde le `configure()` complet,
	# qui reste le chemin de référence.
	# Une liste vide retombe sur les couches accumulées, puis sur `["all"]`
	# (repli sûr : on ne suppose jamais « rien à reconstruire »).
	var sync_t0 := Time.get_ticks_usec()
	if layers.is_empty():
		# Un appel explicite `_sync_engine()` consomme les couches accumulées par
		# les mutations. Une déclaration « aucune couche 3D » (liste vide) est un
		# no-op, pas un repli sur `all` : un trait de pinceau sans changement ne
		# doit pas coûter un rebuild complet.
		var declared := _pending_layers_declared
		_pending_layers_declared = false
		layers = _take_pending_layers()
		if layers.is_empty():
			if declared:
				_last_sync_stats = {
					"sync_ms": 0.0, "sync_layers": [], "sync_layers_text": "[]",
					"sync_targeted_meshes": false, "sync_targeted_layers": [],
					"sync_batch_depth": _sync_batch_depth, "engine": {},
				}
				return
			layers = DirtyLayersScript.all()
	var meshes_only := _is_meshes_only(layers)
	var targeted := _targeted_sync_layers(layers)
	_last_sync_layers = layers
	if _engine.has_method("start_camera_trace") and str(_engine.get("_trace_path")).is_empty() \
			and OS.has_environment("OPENQUEST_CAMERA_TRACE"):
		# Trace caméra = outil de diagnostic uniquement (écrit un fichier à
		# chaque événement) : jamais active en jeu normal.
		_engine.call("start_camera_trace")
	var snapshot: Dictionary = doc.to_map_data()
	var defaults: Dictionary = snapshot.get("playDefaults", {})
	var view_state: Dictionary = defaults.get("viewState", {}) if defaults.get("viewState") is Dictionary else {}
	var tokens: Array = defaults.get("tokens", [])
	_ensure_token_portraits(tokens)
	_engine.set_snap_to_grid(_snap_mode == "cell")
	if _engine.has_method("trace_event"):
		_engine.call("trace_event", "SYNC_BEFORE", "tokens=%d view=%s" % [tokens.size(), not view_state.is_empty()])
	var targeted_done := false
	if not targeted.is_empty() and _engine.has_method("update_layers"):
		# Synchro CIBLÉE (meshes/props/walls/lights/fog) : ni caméra, ni
		# style/qualité, ni mode joueur, ni autres couches ne bougent.
		targeted_done = bool(_engine.call("update_layers", targeted, snapshot))
	if targeted_done:
		if _engine.has_method("trace_event"):
			_engine.call("trace_event", "SYNC_LAYERS",
				"layers=%s meshes=%d" % [DirtyLayersScript.describe(targeted),
					(snapshot.get("meshes", []) as Array).size()])
	else:
		# Vue joueur : is_gm=false → brouillard joueur + présentation contrainte.
		var as_gm := not _player_view
		_engine.configure(
			snapshot,
			tokens,
			_mock_party(),
			defaults.get("effects", []),
			defaults.get("zones", []),
			defaults.get("fogRevealed", []),
			not _editable,
			as_gm,
			{"mode": "select"},
			view_state,
		)
		# Préférences de confort machine (menu Paramètres) : `configure()` vient de
		# remettre le rendu aux valeurs de la carte, on réapplique les surcharges.
		AppSettings.apply_to_engine(_engine)
		if _engine.has_method("trace_event"):
			_engine.call("trace_event", "SYNC_AFTER", "tokens=%d view=%s" % [tokens.size(), not view_state.is_empty()])
	if reset_view and view_state.is_empty():
		if _engine.has_method("request_fit_to_view"):
			_engine.call_deferred("request_fit_to_view")
		else:
			_engine.call_deferred("reset_zoom")
	call_deferred("_update_zoom_label")
	_apply_player_view_overlay()
	_refresh_overlay()
	# Instrumentation (étape a) : durée totale de synchro + durées par couche
	# relues du moteur. Aucun effet sur le rendu ni sur les appels.
	var engine_stats: Dictionary = {}
	if _engine.has_method("get_last_rebuild_stats"):
		engine_stats = _engine.call("get_last_rebuild_stats")
	_last_sync_stats = {
		"sync_ms": snappedf(float(Time.get_ticks_usec() - sync_t0) / 1000.0, 0.01),
		"sync_layers": Array(layers),
		"sync_layers_text": DirtyLayersScript.describe(layers),
		"sync_targeted_meshes": meshes_only,
		"sync_targeted_layers": Array(targeted) if targeted_done else [],
		"sync_batch_depth": _sync_batch_depth,
		"engine": engine_stats,
	}

## Vrai si la synchro ne concerne QUE la couche meshes (aucune autre couche) :
## c'est la seule condition qui autorise le diff ciblé de l'étape (b). Toute
## autre couche (terrain, eau, style, reliquat « all »…) impose le configure complet.
func _is_meshes_only(layers: PackedStringArray) -> bool:
	return layers.size() == 1 and layers[0] == DirtyLayersScript.MESHES


## Couches qu'une synchro CIBLÉE peut traiter (miroir de `ComplexMapEngine3D.
## TARGETED_LAYERS`) : aucune caméra/style/mode joueur n'est touché. Une seule
## couche hors liste (terrain, eau, végétation, « all »…) ⇒ liste vide, donc
## `configure()` complet (repli sûr).
const TARGETED_SYNC_LAYERS: Array = ["terrain", "ground", "water", "vegetation", "grid", "tiles", "world_env", "fog", "props", "meshes", "walls", "lights"]


func _targeted_sync_layers(layers: PackedStringArray) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for layer_variant in layers:
		var layer := str(layer_variant)
		if not layer in TARGETED_SYNC_LAYERS:
			return PackedStringArray()
		if not out.has(layer):
			out.append(layer)
	return out


func _ensure_token_portraits(tokens: Array) -> void:
	var portrait := _default_token_portrait()
	if portrait.is_empty():
		return
	for tok_variant in tokens:
		if not (tok_variant is Dictionary):
			continue
		var tok: Dictionary = tok_variant
		if str(tok.get("image", "")).strip_edges().is_empty():
			tok["image"] = portrait

func _mock_party() -> Array:
	var portrait := _default_token_portrait()
	var party: Array = []
	for i in range(MapData.MEMBER_COLOR_HEX.size()):
		party.append({
			"id": "editor-mock-%d" % i,
			"name": "Token %d" % (i + 1),
			"isPlayer": true,
			"portrait": portrait,
			"image": portrait,
		})
	# Alias Kael démo → même portrait (tokens playDefaults memberId=char-kael).
	if not portrait.is_empty():
		party.append({
			"id": "char-kael",
			"name": "Kael",
			"isPlayer": true,
			"portrait": portrait,
			"image": portrait,
		})
	return party

func _refresh_overlay() -> void:
	if _overlay:
		_overlay.queue_redraw()
	if _minimap:
		_minimap.queue_redraw()

## Oublie les couches sales accumulées : un rafraîchissement direct du terrain
## (`refresh_terrain`) les a déjà traitées. Sans cela, une couche « terrain »
## restée en attente serait rejouée plus tard en rebuild complet.
func _discard_pending_layers() -> void:
	_pending_layers = PackedStringArray()
	_pending_layers_declared = false

## Rafraîchissement de terrain « en direct » (pinceaux) : met à jour sol, eau,
## végétation, décors et ancrage des objets **sans rebuild complet**, puis vide
## les couches sales traitées.
func _refresh_terrain_live(dirty_rect: Rect2 = Rect2()) -> void:
	if _engine != null and _engine.has_method("refresh_terrain"):
		_engine.call("refresh_terrain", doc.map_data, dirty_rect)
	_discard_pending_layers()

## Recalcule l'aperçu de ligne de vue depuis l'élément sélectionné (ou le
## curseur si rien n'est sélectionné).
func _refresh_vision_preview() -> void:
	if _overlay == null:
		return
	_overlay.vision_cells.clear()
	_overlay.has_vision_origin = false
	if not _overlay.show_vision or doc.map_data.is_empty():
		_refresh_overlay()
		return
	var origin := Vector2.ZERO
	var selected: Array = doc.selection()
	if not selected.is_empty():
		var elem: Dictionary = doc.get_element(str(selected[0]))
		origin = Vector2(float(elem.get("x", 0.0)), float(elem.get("y", 0.0)))
	elif _overlay.hover_valid:
		origin = _snap(_overlay.hover_grid)
	else:
		_refresh_overlay()
		return
	for key in MapVisionScript.visible_cells(doc.to_map_data(), origin, MapVisionScript.DEFAULT_VISION_RADIUS):
		_overlay.vision_cells[str(key)] = true
	_overlay.vision_origin = origin
	_overlay.has_vision_origin = true
	_refresh_overlay()

func _refresh_ghost() -> void:
	if _overlay == null:
		return
	if not _editable:
		_overlay.ghost.clear()
		return
	if _tool == ToolsScript.SCATTER:
		# Pinceau de dispersion : cercle de rayon réglable autour du curseur.
		var brush_radius := maxf(0.3, _scatter_radius) * 2.0
		_overlay.ghost = {
			"x": _overlay.hover_grid.x,
			"y": _overlay.hover_grid.y,
			"w": brush_radius, "h": brush_radius,
			"icon": "🌿", "kind": "ground_material",
			"color": Color(0.55, 0.85, 0.45, 0.9),
		}
	elif _tool == ToolsScript.PROP and not _prop_asset.is_empty():
		var ratio := AssetLibraryScript.aspect_ratio(_prop_asset)
		var snapped := _snap(_overlay.hover_grid)
		_overlay.ghost = {
			"x": snapped.x, "y": snapped.y,
			"w": maxf(0.25, _prop_size * ratio), "h": maxf(0.25, _prop_size),
			"icon": "",
			"texture": AssetLibraryScript.load_texture(_prop_asset),
			"rotation": _prop_rotation,
			"standing": _prop_standing and not MapRenderStyleScript.prefer_flat_props(doc.map_data),
			"kind": "prop",
		}
	elif ToolsScript.is_pose_tool(_tool):
		var size := _ghost_size()
		var snapped := _snap(_overlay.hover_grid)
		var ghost := {
			"x": snapped.x,
			"y": snapped.y,
			"w": size.x, "h": size.y,
			"icon": _ghost_icon_for_tool(),
			"kind": _tool,
		}
		if _tool == ToolsScript.MESH:
			var mesh_footprint: Vector2 = _construction._mesh_footprint_cells(_mesh_asset)
			ghost["w"] = mesh_footprint.x
			ghost["h"] = mesh_footprint.y
			ghost["icon"] = "🧊"
			ghost["rotation"] = _mesh_rotation
			ghost["texture"] = AssetLibraryScript.load_object3d_thumbnail(_mesh_asset)
			ghost["standing"] = true
			# Aperçu de l'aimantation : montre où le module sera réellement posé.
			if _mesh_snap_modules and not _mesh_asset.is_empty():
				var snap_preview: Dictionary = _construction._snap_module_placement(_mesh_asset, _overlay.hover_grid)
				if not snap_preview.is_empty():
					ghost["x"] = float(snap_preview.get("x", ghost["x"]))
					ghost["y"] = float(snap_preview.get("y", ghost["y"]))
					ghost["rotation"] = float(snap_preview.get("rotation", 0.0))
					ghost["snapped"] = true
			# Aperçu de l'empilement : hauteur du dessus de l'objet survolé.
			if _auto_stack and not _mesh_asset.is_empty():
				var stack_top: float = _construction._stack_top_at(
					Vector2(float(ghost["x"]), float(ghost["y"])),
					mesh_footprint
				)
				if stack_top > 0.02:
					ghost["elevation"] = stack_top
		if _tool == ToolsScript.TOKEN:
			ghost["color"] = MapData.MEMBER_COLOR_HEX[_member_index % MapData.MEMBER_COLOR_HEX.size()]
		elif _tool == ToolsScript.EFFECT:
			var preset := MapEffectPresetsScript.get_preset(_effect_preset)
			ghost["color"] = preset.get("color", Color(1, 0.6, 0.2, 0.8))
		elif _tool == ToolsScript.MARKER:
			ghost["color"] = Color(0.95, 0.75, 0.35, 0.9)
		elif _tool == ToolsScript.LIGHT:
			ghost["color"] = Color(1.0, 0.72, 0.35, 0.9)
			ghost["radius"] = _light_place_radius
		_overlay.ghost = ghost
	elif _tool == ToolsScript.MESH_WALL or _tool == ToolsScript.ROOM_3D \
			or _tool == ToolsScript.HOUSE_3D:
		# Feedback de construction : matérialise le point d'accroche au réseau
		# (extrémité ou flanc) quand le curseur en approche un.
		var wall_snap := _construction._snap_wall_point(_snap(_overlay.hover_grid))
		var snap_kind := str(wall_snap.get("kind", "free"))
		if snap_kind != "free":
			var snap_point: Vector2 = wall_snap.get("point", _overlay.hover_grid)
			_overlay.ghost = {
				"x": snap_point.x, "y": snap_point.y,
				"w": 0.8, "h": 0.8,
				"icon": "🧱", "kind": "wall_snap",
				"color": Color(0.95, 0.8, 0.4, 0.95),
				"snapped": true,
			}
		else:
			_overlay.ghost.clear()
	elif _tool == ToolsScript.TEMPLATE and not _selected_template.is_empty():
		var footprint: Vector2 = TemplatesScript.footprint(_selected_template, _template_rotation)
		_overlay.ghost = {
			"x": _snap(_overlay.hover_grid).x,
			"y": _snap(_overlay.hover_grid).y,
			"w": footprint.x, "h": footprint.y,
			"icon": "🧩",
			"kind": "template",
			"rotation": float(_template_rotation * 90),
		}
	elif _tool == ToolsScript.TERRAIN_HEIGHT:
		# Modes 3D (creuser/remblayer) : l'aperçu épouse le rayon du creusement.
		var brush_radius := _carve_radius if _relief_mode == "carve" or _relief_mode == "fill" else _relief_radius
		var relief_brush := brush_radius * 2.0
		_overlay.ghost = {
			"x": _overlay.hover_grid.x,
			"y": _overlay.hover_grid.y,
			"w": relief_brush, "h": relief_brush,
			"icon": "⛰",
			"kind": "terrain_height",
		}
	elif _tool == ToolsScript.GROUND_MATERIAL:
		var material_brush := _material_radius * 2.0
		var mat_colors := {
			MapData.MATERIAL_GRASS: Color(0.42, 0.66, 0.34),
			MapData.MATERIAL_DIRT: Color(0.62, 0.48, 0.32),
			MapData.MATERIAL_STONE: Color(0.66, 0.64, 0.60),
			MapData.MATERIAL_SNOW: Color(0.88, 0.91, 0.96),
			MapData.MATERIAL_SAND: Color(0.86, 0.76, 0.56),
		}
		_overlay.ghost = {
			"x": _overlay.hover_grid.x,
			"y": _overlay.hover_grid.y,
			"w": material_brush, "h": material_brush,
			"icon": "🟫",
			"kind": "ground_material",
			"color": mat_colors.get(_material_id, Color(0.7, 0.7, 0.7)),
		}
	elif ToolsScript.is_paint_tool(_tool):
		var brush := float(_brush_size if _tool == ToolsScript.PAINT else (_water_brush if _tool == ToolsScript.WATER_PAINT else _fog_brush)) * 2.0 + 1.0
		_overlay.ghost = {
			"x": roundf(_overlay.hover_grid.x),
			"y": roundf(_overlay.hover_grid.y),
			"w": brush, "h": brush,
			"icon": ToolsScript.icon(_tool),
			"kind": _tool,
		}
	else:
		_overlay.ghost.clear()

func _ghost_icon_for_tool() -> String:
	if _tool == ToolsScript.TOKEN:
		return str(MapData.MEMBER_PLAYER_EMOJIS_GENERAL[_member_index % MapData.MEMBER_PLAYER_EMOJIS_GENERAL.size()])
	if _tool == ToolsScript.MARKER:
		return MapData.get_marker_emoji(_marker_type)
	if _tool == ToolsScript.EFFECT:
		return str(MapEffectPresetsScript.get_preset(_effect_preset).get("emoji", "✨"))
	return ToolsScript.icon(_tool)
func _ghost_size() -> Vector2:
	if _tool == ToolsScript.TERRAIN_HEIGHT:
		# Modes 3D (creuser/remblayer) : même rayon que le pinceau de creusement.
		var gsize := _carve_radius if _relief_mode == "carve" or _relief_mode == "fill" else _relief_radius
		return Vector2(gsize * 2.0, gsize * 2.0)
	if _tool == ToolsScript.GROUND_MATERIAL:
		return Vector2(_material_radius * 2.0, _material_radius * 2.0)
	if _tool == ToolsScript.TOKEN:
		return Vector2(_token_size, _token_size)
	if _tool == ToolsScript.EFFECT:
		return Vector2(_effect_radius * 2.0, _effect_radius * 2.0)
	if _tool == ToolsScript.ZONE:
		return Vector2(_zone_radius * 2.0, _zone_radius * 2.0)
	if _tool == ToolsScript.LIGHT:
		return Vector2(_light_place_radius * 2.0, _light_place_radius * 2.0)
	return Vector2.ONE

## Fil d'Ariane : village → place du marché → taverne. Chaque échelon ramène
## à la carte correspondante.
func _refresh_breadcrumb() -> void:
	if _breadcrumb == null:
		return
	for child in _breadcrumb.get_children():
		_breadcrumb.remove_child(child)
		child.queue_free()
	var map_id := str(doc.map_data.get("id", ""))
	var chain: Array = MapData.get_map_breadcrumb(map_id) if not map_id.is_empty() else []
	if chain.is_empty():
		chain = [{"id": map_id, "title": doc.map_data.get("title", "Carte")}]
	for i in range(chain.size()):
		var step: Dictionary = chain[i]
		if i > 0:
			var sep := Label.new()
			sep.text = "›"
			sep.add_theme_color_override("font_color", CartographerThemeScript.color("muted"))
			_breadcrumb.add_child(sep)
		var is_current := i == chain.size() - 1
		var btn := Button.new()
		btn.text = str(step.get("title", "Carte"))
		btn.flat = true
		btn.set_meta("skip_button_sizing", true)
		btn.disabled = is_current
		btn.clip_text = true
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		btn.custom_minimum_size = Vector2(clampf(btn.text.length() * 7.0 + 16.0, 54.0, 136.0), 26)
		btn.add_theme_font_size_override("font_size", 13)
		btn.tooltip_text = btn.text
		if is_current:
			btn.add_theme_color_override("font_color_disabled", CartographerThemeScript.color("accent_light"))
		var target := str(step.get("id", ""))
		btn.pressed.connect(func(): _on_open_map_requested(target))
		_breadcrumb.add_child(btn)

func _refresh_panels() -> void:
	# Ne pas reconstruire un panneau caché : l'ouverture d'onglet le rafraîchit
	# (`_on_right_tab_changed`). Sur 114 objets, l'inspecteur coûte ~30 ms et
	# l'outliner doit rester léger (rafraîchissement de sélection).
	if _inspector and _inspector.is_visible_in_tree():
		_inspector.call_deferred("rebuild")
	if _outliner:
		_outliner.call_deferred("rebuild")
	if _minimap:
		_minimap.set_context(_engine, doc)
	_refresh_breadcrumb()
	_refresh_history()
	_refresh_effect_list()
	_refresh_status_badges()

func _refresh_history() -> void:
	if _history_list == null:
		return
	for child in _history_list.get_children():
		child.queue_free()
	var labels: Array = doc.history_labels()
	if labels.is_empty():
		var empty := Label.new()
		empty.text = "Aucune action enregistrée."
		empty.add_theme_font_size_override("font_size", 12)
		empty.add_theme_color_override("font_color", CartographerThemeScript.color("muted"))
		_history_list.add_child(empty)
		return
	for i in range(labels.size() - 1, -1, -1):
		var lbl := Label.new()
		lbl.text = "%d. %s" % [i + 1, labels[i]]
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", CartographerThemeScript.color("text") if i == labels.size() - 1 else CartographerThemeScript.color("muted"))
		_history_list.add_child(lbl)

func _on_doc_changed(reason: String) -> void:
	if reason in ["undo", "redo", "meta", "load"]:
		_sync_settings_ui()
	if reason in ["add", "remove", "undo", "redo", "order", "modify", "commit"]:
		# Pas de rebuild panneaux pendant un drag live (positions changeantes).
		if _press_mode not in ["move", "resize", "rotate"]:
			_refresh_panels()
	# Drag live incrémental (move/resize/rotate) : les nœuds 3D sont déjà mis à
	# jour par le moteur, on ne reconstruit PAS les couches à chaque mouvement
	# (c'était le freeze d'environ 1 s sur une carte remplie d'assets HD).
	var live_incremental := _press_mode in ["move", "resize", "rotate"] and _live_incremental
	# Ne consommer les couches accumulées QUE pour les motifs qui déclenchent une
	# synchro : `terrain`/`terrain_material`/`water` sont rafraîchis en direct par
	# le pinceau (ou au release) ; consommer ici perdrait leurs couches.
	if reason in ["undo", "redo", "meta", "fog", "tiles", "order", "light_reveal", "modify", "commit", "add", "remove"]:
		var declared := _pending_layers_declared
		_pending_layers_declared = false
		var pending := _take_pending_layers()
		# Déclaration explicite d'aucune couche 3D (mutation 2D, commit d'un drag
		# sans delta) : rien à reconstruire. Le repli « liste vide → all » ne doit
		# s'appliquer qu'aux mutations qui n'ont rien déclaré (repli sûr).
		var nothing_to_sync := declared and pending.is_empty()
		if not nothing_to_sync and not (live_incremental and reason == "modify"):
			# Les couches de la mutation viennent d'être émises (`layers_changed`
			# avant `changed`) : on les consomme pour la trace de l'étape (b).
			_sync_engine(false, pending)
	_refresh_overlay()
	if _save_policy == SAVE_ON_CHANGE and doc.is_dirty() and reason != "load" \
			and not live_incremental:
		save_now()
	layout_changed.emit()

func _on_selection_changed(ids: Array) -> void:
	var same := _same_selection(ids, _last_selection_ids)
	_last_selection_ids = ids.duplicate()
	if _overlay and _overlay.show_vision:
		call_deferred("_refresh_vision_preview")
	# Pendant un drag live — y compris le rectangle de sélection, qui modifie la
	# sélection à chaque mouvement de souris — pas de rebuild de panneaux par
	# frame. Une sélection simple ne rafraîchit que l'état des lignes (léger).
	if not same and _press_mode not in ["move", "resize", "rotate", "band"]:
		if _inspector and _inspector.is_visible_in_tree():
			_inspector.call_deferred("rebuild")
		if _outliner:
			_outliner.call_deferred("refresh_selection")
	_update_status_selection()
	_refresh_overlay()

func _same_selection(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in range(a.size()):
		if str(a[i]) != str(b[i]):
			return false
	return true

func _on_history_changed() -> void:
	if _undo_btn:
		_undo_btn.disabled = not doc.can_undo()
		_undo_btn.tooltip_text = "Annuler : %s" % doc.undo_label() if doc.can_undo() else "Annuler (Ctrl+Z)"
	if _redo_btn:
		_redo_btn.disabled = not doc.can_redo()
	_refresh_history()
	_refresh_status_badges()

func _on_dirty_changed(is_dirty: bool) -> void:
	if _immersive_save:
		_immersive_save.text = "Enregistrer •" if is_dirty else "Enregistrer"
	if _dirty_lbl:
		_dirty_lbl.text = "● non enregistré" if is_dirty else "✓ enregistré"
		_dirty_lbl.add_theme_color_override("font_color",
			CartographerThemeScript.color("accent_light") if is_dirty else CartographerThemeScript.color("muted"))

var _pending_action: Callable = Callable()

func _confirm_discard_or(action: Callable) -> void:
	if doc and doc.is_dirty():
		_pending_action = action
		var dlg := ConfirmationDialog.new()
		dlg.title = "Modifications non sauvegardées"
		dlg.dialog_text = "Vous avez des modifications non sauvegardées. Voulez-vous les perdre ?"
		dlg.ok_button_text = "Perdre les modifications"
		dlg.cancel_button_text = "Continuer l'édition"
		dlg.confirmed.connect(func():
			if _pending_action.is_valid():
				_pending_action.call()
				_pending_action = Callable()
			dlg.queue_free()
		)
		dlg.canceled.connect(func(): dlg.queue_free())
		get_tree().root.add_child(dlg)
		dlg.popup_centered()
	else:
		action.call()
	_refresh_status_badges()

func _on_engine_token_moved(token_id: String, gx: float, gy: float) -> void:
	if not doc.has_element(token_id):
		return
	doc.modify_element(token_id, {"x": gx, "y": gy}, "Déplacement")

# ===========================================================================
# Réglages carte
# ===========================================================================

func _sync_settings_ui() -> void:
	if _settings_widgets.is_empty() or doc.map_data.is_empty():
		return
	_syncing = true
	_set_spin("width", float(doc.map_data.get("width", 16)))
	_set_spin("height", float(doc.map_data.get("height", 12)))
	var grid: Dictionary = MapData.get_grid_config(doc.map_data)
	_set_spin("grid_size", float(grid.get("size", 70)))
	_set_spin("grid_opacity", float(grid.get("opacity", 0.22)))
	_set_check("grid_enabled", bool(grid.get("enabled", true)))
	_set_color("grid_color", str(grid.get("color", "#ffffff")))
	_set_check("fog_enabled", bool(doc.map_data.get("fogEnabled", true)))
	_set_check("los_enabled", bool(doc.map_data.get("losEnabled", false)))
	var measure: Dictionary = doc.map_data.get("measure", {}) if doc.map_data.get("measure") is Dictionary else {}
	_set_spin("measure_per_cell", float(measure.get("perCell", 1.5)))
	_set_line("measure_unit", str(measure.get("unit", "m")))
	var atmo: Dictionary = doc.map_data.get("atmosphere", {}) if doc.map_data.get("atmosphere") is Dictionary else {}
	_set_check("atmo_enabled", bool(atmo.get("enabled", false)))
	_set_color("atmo_tint", str(atmo.get("tint", "#141018")))
	_set_spin("atmo_opacity", float(atmo.get("opacity", 0.12)))
	_set_spin("atmo_vignette", float(atmo.get("vignette", 0.18)))
	var light: Dictionary = MapData.get_lighting_config(doc.map_data)
	_set_check("light_enabled", bool(light.get("enabled", false)))
	_set_spin("light_intensity", float(light.get("intensity", 0.35)))
	_set_check("night_mode", bool(light.get("nightMode", false)))
	_set_spin("night_ambient", float(light.get("nightAmbient", 0.22)))
	_select_metadata("light_dir", str(light.get("direction", "nw")))
	_select_metadata("light_preset", str(light.get("preset", "jour")))
	_select_metadata("perspective", MapData.get_perspective(doc.map_data))
	_select_metadata("render_style", str(doc.map_data.get("renderStyle", "2.5d")))
	_select_metadata("ground_mode", MapData.get_ground_mode(doc.map_data))
	_set_spin("water_level", float(doc.map_data.get("waterLevel", -1.0)))
	_set_spin("water_decor_density", float(doc.map_data.get("waterDecorDensity", 1.0)))
	_set_spin("water_decor_seed", float(doc.map_data.get("waterDecorSeed", 1)))
	_select_metadata("ambient_fx", str(doc.map_data.get("ambientFx", "")))
	_set_check("vegetation_enabled", bool(doc.map_data.get("vegetationEnabled", false)))
	_set_spin("vegetation_density", float(doc.map_data.get("vegetationDensity", 1.0)))
	_refresh_bg_status()
	if _environ_palette != null:
		_environ_palette.sync_from_host()
	_syncing = false

func _on_size_changed() -> void:
	if _syncing:
		return
	doc.resize_grid(int(_get_spin("width")), int(_get_spin("height")))
	_sync_engine(true)

func _on_grid_changed() -> void:
	if _syncing:
		return
	doc.set_meta_values({"grid": {
		"size": int(_get_spin("grid_size")),
		"opacity": _get_spin("grid_opacity"),
		"color": _get_color("grid_color"),
		"enabled": _get_check("grid_enabled"),
	}}, "Grille")

func _on_measure_changed() -> void:
	if _syncing:
		return
	doc.set_meta_values({"measure": {
		"perCell": _get_spin("measure_per_cell"),
		"unit": _get_line("measure_unit"),
	}}, "Échelle")

func _on_perspective_changed() -> void:
	if _syncing:
		return
	var option: OptionButton = _settings_widgets.get("perspective")
	if option == null or option.selected < 0:
		return
	doc.set_meta_values({"perspective": str(option.get_item_metadata(option.selected))}, "Perspective")

func _on_render_style_changed() -> void:
	if _syncing:
		return
	var option: OptionButton = _settings_widgets.get("render_style")
	if option == null or option.selected < 0:
		return
	var style := str(option.get_item_metadata(option.selected))
	var patch := {"renderStyle": style}
	# VTT : grille visible ; diorama / DD2 : grille masquée par défaut.
	var grid: Dictionary = MapData.get_grid_config(doc.map_data).duplicate(true)
	grid["show"] = style == "vtt"
	patch["grid"] = grid
	if style == "diorama" or style == "dd2_hybrid" or style == "2.5d":
		patch["perspective"] = MapData.PERSPECTIVE_TILT
	doc.set_meta_values(patch, "Style de rendu")
	_sync_settings_ui()
	# `set_meta_values` a déjà déclenché la synchro (rebuild complet nécessaire
	# pour un changement de style) ; on ne recadre que la vue.
	if _engine != null and _engine.has_method("request_fit_to_view"):
		_engine.call_deferred("request_fit_to_view")

func _on_ground_mode_changed() -> void:
	if _syncing:
		return
	var option: OptionButton = _settings_widgets.get("ground_mode")
	if option == null or option.selected < 0:
		return
	var mode := str(option.get_item_metadata(option.selected))
	doc.set_meta_values({"groundMode": mode}, "Type de sol")
	_sync_engine(true)
	_set_status("Sol : %s" % ("terrain 3D" if mode == "terrain3d" else "fond illustré plat"))

func _on_water_changed() -> void:
	if _syncing:
		return
	var level := _get_spin("water_level")
	doc.set_meta_values({
		"waterLevel": level,
		"waterDecorDensity": _get_spin("water_decor_density"),
		"waterDecorSeed": int(_get_spin("water_decor_seed")),
	}, "Eau")
	if level >= 0.0:
		_set_status("Eau : niveau %.1f case(s) — les creux du relief sont immergés." % level)
	else:
		_set_status("Eau désactivée.")

func _on_ambient_fx_changed() -> void:
	if _syncing:
		return
	var option: OptionButton = _settings_widgets.get("ambient_fx")
	if option == null or option.selected < 0:
		return
	var fx := str(option.get_item_metadata(option.selected))
	doc.set_meta_values({"ambientFx": fx}, "Ambiance")
	if fx.is_empty():
		_set_status("Ambiance animée désactivée.")
	else:
		_set_status("Ambiance animée : %s." % option.get_item_text(option.selected))

func _on_vegetation_changed() -> void:
	if _syncing:
		return
	doc.set_meta_values({
		"vegetationEnabled": _get_check("vegetation_enabled"),
		"vegetationDensity": _get_spin("vegetation_density"),
	}, "Végétation")
	_set_status("Végétation procédurale %s (densité %.1f)." % [
		"activée" if _get_check("vegetation_enabled") else "désactivée",
		_get_spin("vegetation_density"),
	])

func _on_atmosphere_changed() -> void:
	if _syncing:
		return
	doc.set_meta_values({"atmosphere": {
		"enabled": _get_check("atmo_enabled"),
		"tint": _get_color("atmo_tint"),
		"opacity": _get_spin("atmo_opacity"),
		"vignette": _get_spin("atmo_vignette"),
	}}, "Atmosphère")

## Démarrage rapide : une carte agréable sans passer par dix outils.
func _on_quick_start(index: int) -> void:
	_run_quick_start(index)

func _run_quick_start(index: int) -> void:
	var width := int(doc.map_data.get("width", 0))
	var height := int(doc.map_data.get("height", 0))
	if width < 8 or height < 8:
		_set_status("Démarrage rapide : carte trop petite (8 × 8 minimum).")
		return
	var styles := ["village", "forest", "camp"]
	_show_generation("Préparation de la carte…")
	await get_tree().process_frame
	if index >= 0 and index < styles.size():
		_scene_style = styles[index]
		_apply_quick_visuals(_scene_style)
		_scene_seed = (int(Time.get_unix_time_from_system()) + randi()) % 1000000
		_update_generation(8, "WFC : plaques de sol…")
		await get_tree().process_frame
		var wfc_patches: int = _construction.apply_wfc_ground(_scene_style)
		_update_generation(18, "Plan de scène…")
		await get_tree().process_frame
		var plan: Dictionary = ProceduralSceneGeneratorScript.generate(
			_scene_style, width, height, _scene_seed, _scene_density
		)
		var counts: Dictionary = await _apply_plan_progressive(plan)
		_update_generation(94, "Rochers Marching Cubes…")
		await get_tree().process_frame
		var rocks: int = _construction.add_procedural_rocks(4)
		_set_status("Démarrage rapide : %s généré avec %d plaque(s) WFC, %d rocher(s) sculpté(s), %d pierre(s) empilée(s)." % [
			ProceduralSceneGeneratorScript.style_label(_scene_style), wfc_patches, rocks,
			int(counts.get("rocks", 0))])
	else:
		_apply_quick_visuals("house")
		_update_generation(30, "Maison rapide…")
		await get_tree().process_frame
		var center := Vector2(float(width) * 0.5, float(height) * 0.5)
		_house_floors = 1
		_house_auto_windows = true
		_house_proc_roof = false
		_construction._create_mesh_house(center - Vector2(2.2, 1.8), center + Vector2(2.2, 1.8))
		_update_generation(85, "Lumière et finitions…")
		await get_tree().process_frame
		_set_status("Démarrage rapide : maison prête, à toi de l'habiller.")
	_update_generation(100, "Prêt.")
	await get_tree().process_frame
	_hide_generation()
	if _engine != null and _engine.has_method("request_fit_to_view"):
		_engine.request_fit_to_view()
	_sync_engine()
	_refresh_panels()

## Applique un plan étape par étape avec une vraie barre de progression.
func _apply_plan_progressive(plan: Dictionary) -> Dictionary:
	var counts := {"paths": 0, "houses": 0, "fences": 0, "flowers": 0, "rocks": 0, "props": 0}
	_update_generation(24, "Chemins…")
	await get_tree().process_frame
	counts["paths"] = _construction._apply_scene_paths(plan)

	var houses: Array = plan.get("houses", [])
	_update_generation(32, "Maisons…")
	for i in range(houses.size()):
		var rect: Rect2 = houses[i]
		_construction._create_mesh_house(rect.position, rect.end)
		counts["houses"] = int(counts["houses"]) + 1
		_update_generation(32.0 + 36.0 * float(i + 1) / float(maxi(1, houses.size())),
			"Maison %d / %d…" % [i + 1, houses.size()])
		await get_tree().process_frame

	_update_generation(70, "Clôtures…")
	await get_tree().process_frame
	counts["fences"] = _construction._apply_scene_fences(plan)

	_update_generation(78, "Zones fleuries…")
	await get_tree().process_frame
	counts["flowers"] = _construction._apply_scene_flower_zones(plan)

	_update_generation(82, "Rochers empilés…")
	await get_tree().process_frame
	counts["rocks"] = _construction._apply_scene_rocks(plan)

	_update_generation(86, "Décor…")
	await get_tree().process_frame
	counts["props"] = _construction._apply_scene_props(plan)

	_update_generation(92, "Finalisation…")
	await get_tree().process_frame
	_construction._finalize_scene_status(counts)
	return counts

## Génération à l'intérieur d'une zone dessinée (grandes lignes du MJ).
func _generate_scene_area_live(from: Vector2, to: Vector2) -> void:
	var width := int(doc.map_data.get("width", 0))
	var height := int(doc.map_data.get("height", 0))
	var area := Rect2(Vector2(minf(from.x, to.x), minf(from.y, to.y)),
		Vector2(absf(to.x - from.x), absf(to.y - from.y)))
	if area.size.x < 8.0 or area.size.y < 8.0:
		_set_status("Esquisse : dessinez une zone d'au moins 8 × 8 cases.")
		return
	_show_generation("Esquisse de scène…")
	await get_tree().process_frame
	var plan: Dictionary = ProceduralSceneGeneratorScript.generate_in_area(
		_scene_style, width, height, area, _scene_seed, _scene_density
	)
	await _apply_plan_progressive(plan)
	_update_generation(100, "Zone complétée.")
	await get_tree().process_frame
	_hide_generation()
	if _engine != null and _engine.has_method("request_fit_to_view"):
		_engine.request_fit_to_view()
	_refresh_panels()

func _on_quick_lighting(index: int) -> void:
	if _lighting_menu == null:
		return
	var preset_id := str(_lighting_menu.get_item_metadata(index))
	var preset: Dictionary = MapData.get_lighting_preset(preset_id)
	var light: Dictionary = MapData.get_lighting_config(doc.map_data)
	light["enabled"] = true
	light["preset"] = preset_id
	for key in preset.keys():
		if key != "sources" and key != "id":
			light[key] = preset[key]
	doc.set_meta_values({"lighting": light}, "Ambiance rapide")
	_set_status("Ambiance : %s." % str(preset.get("label", preset_id)))

## Applique les défauts visuels qui rendent une carte immédiatement agréable.
func _apply_quick_visuals(style_id: String) -> void:
	var light: Dictionary = MapData.get_lighting_config(doc.map_data)
	var preset: Dictionary = MapData.get_lighting_preset("tiny_glade")
	light["enabled"] = true
	light["preset"] = "tiny_glade"
	for key in preset.keys():
		if key != "sources" and key != "id":
			light[key] = preset[key]
	var fx := "leaves" if style_id == "forest" else ("fireflies" if style_id == "camp" else "leaves")
	doc.set_meta_values({
		"renderStyle": "2.5d",
		"groundMode": "terrain3d",
		"lighting": light,
		"ambientFx": fx,
	}, "Démarrage rapide")

func _on_lighting_changed() -> void:
	if _syncing:
		return
	var light: Dictionary = MapData.get_lighting_config(doc.map_data)
	light["enabled"] = _get_check("light_enabled")
	light["intensity"] = _get_spin("light_intensity")
	var option: OptionButton = _settings_widgets.get("light_dir")
	if option and option.selected >= 0:
		light["direction"] = str(option.get_item_metadata(option.selected))
	var preset_option: OptionButton = _settings_widgets.get("light_preset")
	if preset_option and preset_option.selected >= 0:
		var preset_id := str(preset_option.get_item_metadata(preset_option.selected))
		var preset: Dictionary = MapData.get_lighting_preset(preset_id)
		light["preset"] = preset_id
		for key in ["sunColor", "sunEnergy", "sunAngle", "sunYaw",
				"ambientColor", "ambientEnergy", "exposure", "fogDensity"]:
			if preset.has(key):
				light[key] = preset[key]
	# Preserve night fields when editing directional lighting.
	light["nightMode"] = _get_check("night_mode") if _settings_widgets.has("night_mode") else bool(light.get("nightMode", false))
	light["nightAmbient"] = _get_spin("night_ambient") if _settings_widgets.has("night_ambient") else float(light.get("nightAmbient", 0.22))
	doc.set_meta_values({"lighting": light}, "Éclairage")

func _on_night_mode_changed() -> void:
	if _syncing:
		return
	var light: Dictionary = MapData.get_lighting_config(doc.map_data)
	light["nightMode"] = _get_check("night_mode")
	light["nightAmbient"] = _get_spin("night_ambient")
	doc.set_meta_values({"lighting": light}, "Mode nuit")
	if bool(light.get("nightMode", false)):
		_set_status("Mode nuit — les lumières révèlent le jour")
	else:
		_set_status("Mode jour")

func _on_player_view_toggled(on: bool) -> void:
	_player_view = on
	if _player_view_btn:
		_player_view_btn.text = "👁 Vue joueur ●" if on else "👁 Vue joueur"
	_apply_player_view_overlay()
	_sync_engine()
	if on:
		_set_status("Vue joueur — ce que voit le groupe")
	else:
		_set_status("Vue MJ — édition complète")

func _apply_player_view_overlay() -> void:
	if _overlay == null:
		return
	_overlay.player_preview = _player_view
	# Chrome éditeur masqué / atténué en aperçu joueur ; lumières restent visibles.
	if _player_view:
		_overlay.show_links = false
		_overlay.show_ids = false
		_overlay.show_vision = false
	_refresh_overlay()

func _stamp_moved_lights(ids: Array) -> void:
	_rebuild_lights_illumination(ids)

func _rebuild_lights_illumination(ids: Array = []) -> void:
	var touch := ids.is_empty()
	for id_variant in ids:
		if str(doc.get_element(str(id_variant)).get("kind", "")) == DocumentScript.KIND_LIGHT:
			touch = true
			break
	if not touch and not ids.is_empty():
		return
	doc.rebuild_light_reveal_from_lights("Déplacement lumière")
	_refresh_light_mask_live()

func _refresh_light_mask_live() -> void:
	if _engine == null or not MapData.is_night_mode(doc.map_data):
		return
	# Masque = lumières live (positions actuelles). Pas d'ancien stamp résiduel.
	_engine.refresh_night_light_mask(doc.collect_light_sources(), [])

func _on_los_changed() -> void:
	if _syncing:
		return
	doc.set_meta_values({"losEnabled": _get_check("los_enabled")}, "Ligne de vue")
	_refresh_overlay()

func _on_fog_setting_changed() -> void:
	if _syncing:
		return
	doc.set_meta_values({"fogEnabled": _get_check("fog_enabled")}, "Brouillard")

func _refresh_bg_status() -> void:
	var lbl: Label = _settings_widgets.get("bg_status")
	if lbl == null:
		return
	var path := str(doc.map_data.get("backgroundImage", "")).strip_edges()
	if path.is_empty():
		lbl.text = "Aucune image — le sol est généré depuis les tuiles de terrain."
		return
	var px := MapData.get_image_pixel_size(path)
	var night_path := MapData.resolve_night_image_path(doc.map_data)
	var night_note := ""
	if MapData.night_image_exists(doc.map_data):
		night_note = " · nuit : %s" % night_path.get_file()
	elif not path.is_empty():
		night_note = " · nuit procédurale (pas de *_night.png)"
	if px != Vector2i.ZERO:
		lbl.text = "Fond : %s (%d×%d px)%s" % [path.get_file(), px.x, px.y, night_note]
	else:
		lbl.text = "Fond : %s%s" % [path.get_file(), night_note]

func _on_background_imported(path: String) -> void:
	var map_id := str(doc.map_data.get("id", ""))
	if map_id.is_empty():
		return
	var grid_px := int(_get_spin("grid_size"))
	var cells := MapData.suggest_cells_from_image(path, grid_px)
	var dest := MapData.import_background_image(map_id, path)
	if dest.is_empty():
		_set_status("Import impossible.")
		return
	doc.begin_transaction()
	doc.set_meta_values({"backgroundImage": dest, "groundMode": MapData.GROUND_ILLUSTRATED}, "Fond de carte")
	doc.commit_transaction()
	if cells != Vector2i.ZERO:
		doc.resize_grid(cells.x, cells.y)
	_sync_settings_ui()
	_sync_engine(true)
	_set_status("Battlemap importée : %s" % dest.get_file())

func _on_overlay_imported(path: String) -> void:
	var map_id := str(doc.map_data.get("id", ""))
	if map_id.is_empty():
		return
	var dest := MapData.import_elevation_overlay(map_id, path)
	if dest.is_empty():
		return
	# L'import a écrit dans MapData : on récupère le calque et on le rejoue
	# à travers le document pour qu'il entre dans l'historique.
	var stored := MapData.get_by_id(map_id)
	var layers: Array = stored.get("elevationLayers", [])
	if layers.is_empty():
		return
	var last: Dictionary = layers[layers.size() - 1]
	doc.add_element({
		"image": str(last.get("image", dest)),
		"opacity": float(last.get("opacity", 0.92)),
		"elevation": float(last.get("elevation", 0.18)),
		"mapWidth": int(last.get("mapWidth", doc.map_data.get("width", 16))),
		"mapHeight": int(last.get("mapHeight", doc.map_data.get("height", 12))),
		"x": 0.0, "y": 0.0,
		"w": float(last.get("mapWidth", doc.map_data.get("width", 16))),
		"h": float(last.get("mapHeight", doc.map_data.get("height", 12))),
		"label": dest.get_file(),
		"layer": 1,
	}, DocumentScript.KIND_OVERLAY, "Calque")
	_sync_engine()
	_set_status("Calque ajouté : %s" % dest.get_file())

func _remove_background() -> void:
	var map_id := str(doc.map_data.get("id", ""))
	if not map_id.is_empty():
		MapData.clear_background_image(map_id)
	doc.set_meta_values({"backgroundImage": "", "groundMode": MapData.GROUND_TERRAIN3D}, "Fond de carte")
	_sync_settings_ui()
	_sync_engine()

func _on_export_selected(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_set_status("Export impossible : %s" % path)
		return
	file.store_string(JSON.stringify(apply_to_map_data(), "\t"))
	_set_status("Carte exportée : %s" % path.get_file())

func _on_import_selected(path: String) -> void:
	if not FileAccess.file_exists(path):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		_set_status("Fichier JSON invalide.")
		return
	var imported: Dictionary = parsed
	# On conserve l'identité de la carte courante pour ne pas casser les liens.
	imported["id"] = doc.map_data.get("id", imported.get("id", ""))
	doc.load_map(imported)
	_sync_settings_ui()
	_rebuild_palettes()
	_sync_engine(true)
	_refresh_panels()
	_set_status("Carte importée depuis %s" % path.get_file())

func _trigger_all_effects() -> void:
	doc.begin_transaction()
	for elem_variant in doc.elements_of_kind(DocumentScript.KIND_EFFECT):
		var elem: Dictionary = elem_variant
		doc.modify_element(str(elem.get("id", "")), {"triggered": true}, "Déclenchement")
	doc.commit_transaction()
	_sync_engine()
	_refresh_effect_list()

func _trigger_effect(effect_id: String) -> void:
	if effect_id.is_empty() or not doc.has_element(effect_id):
		return
	doc.modify_element(effect_id, {"triggered": true}, "Déclenchement")
	_sync_engine()
	_refresh_effect_list()

func _refresh_effect_list() -> void:
	if _effect_list == null:
		return
	for child in _effect_list.get_children():
		child.queue_free()
	var effects: Array = doc.elements_of_kind(DocumentScript.KIND_EFFECT)
	if effects.is_empty():
		var empty := Label.new()
		empty.text = "Aucun effet sur la carte."
		empty.add_theme_font_size_override("font_size", 12)
		empty.add_theme_color_override("font_color", CartographerThemeScript.color("muted"))
		_effect_list.add_child(empty)
		return
	for elem_variant in effects:
		var elem: Dictionary = elem_variant
		var eid := str(elem.get("id", ""))
		var preset := MapEffectPresetsScript.get_preset(str(elem.get("preset", "fire")))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		_effect_list.add_child(row)
		var lbl := Label.new()
		var active := "●" if bool(elem.get("triggered", false)) else "○"
		lbl.text = "%s %s %s" % [active, preset.get("emoji", "✨"), elem.get("label", preset.get("label", "Effet"))]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.clip_text = true
		row.add_child(lbl)
		var trig := Button.new()
		trig.text = "▶"
		trig.tooltip_text = "Déclencher cet effet"
		trig.custom_minimum_size = Vector2(28, 24)
		trig.pressed.connect(func(): _trigger_effect(eid))
		row.add_child(trig)
		var sel := Button.new()
		sel.text = "◎"
		sel.tooltip_text = "Sélectionner"
		sel.custom_minimum_size = Vector2(28, 24)
		sel.pressed.connect(func():
			doc.select_only(eid)
			_set_tool(ToolsScript.SELECT)
		)
		row.add_child(sel)

func _make_status_chip(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", CartographerThemeScript.color("muted"))
	return lbl

func _save_policy_label() -> String:
	match _save_policy:
		SAVE_ON_CHANGE:
			return "À chaque modif"
		SAVE_INTERVAL:
			return "Toutes les 30 s"
		_:
			return "Manuelle"

func _refresh_status_badges() -> void:
	if _policy_chip:
		_policy_chip.text = "💾 %s" % _save_policy_label()
	if _saved_ago_lbl:
		if _last_saved_at <= 0.0:
			_saved_ago_lbl.text = "jamais sauvé"
		else:
			var ago := int(Time.get_unix_time_from_system() - _last_saved_at)
			if ago < 5:
				_saved_ago_lbl.text = "sauvé à l'instant"
			elif ago < 60:
				_saved_ago_lbl.text = "sauvé il y a %ds" % ago
			elif ago < 3600:
				_saved_ago_lbl.text = "sauvé il y a %d min" % int(ago / 60.0)
			else:
				_saved_ago_lbl.text = "sauvé il y a %d h" % int(ago / 3600.0)
	if _autosave_lbl:
		if _save_policy == SAVE_INTERVAL and _autosave_timer and not _autosave_timer.is_stopped():
			_autosave_lbl.visible = true
			_autosave_lbl.text = "⏱ %ds" % maxi(0, int(ceil(_autosave_timer.time_left)))
		else:
			_autosave_lbl.visible = false
	if _undo_depth_lbl:
		var depth := doc.undo_depth() if doc.has_method("undo_depth") else 0
		_undo_depth_lbl.text = "↶ %d" % depth
		_undo_depth_lbl.tooltip_text = "%d action(s) annulable(s)" % depth

# ===========================================================================
# Palettes contextuelles
# ===========================================================================

func _rebuild_palettes() -> void:
	var marker_box: VBoxContainer = _settings_widgets.get("marker_box")
	if marker_box:
		for child in marker_box.get_children():
			child.queue_free()
		for marker_id_variant in MapData.get_editor_marker_types(doc.map_data):
			var marker_id := str(marker_id_variant)
			var btn := Button.new()
			btn.text = "%s %s" % [MapData.get_marker_emoji(marker_id), MapData.get_marker_label(marker_id)]
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			btn.custom_minimum_size = Vector2(0, 28)
			btn.pressed.connect(func():
				_marker_type = marker_id
				_set_tool(ToolsScript.MARKER)
			)
			marker_box.add_child(btn)

	var tile_box: VBoxContainer = _settings_widgets.get("tile_box")
	if tile_box:
		for child in tile_box.get_children():
			child.queue_free()
		var palette: Dictionary = MapData.get_tile_palette(doc.map_data)
		for tile_id_variant in palette.keys():
			var tile_id := str(tile_id_variant)
			var def: Dictionary = palette[tile_id]
			var btn := Button.new()
			btn.text = str(def.get("label", tile_id))
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			btn.custom_minimum_size = Vector2(0, 28)
			var style := StyleBoxFlat.new()
			style.bg_color = Color.html(str(def.get("color", "#444444")))
			style.set_corner_radius_all(3)
			style.content_margin_left = 8
			btn.add_theme_stylebox_override("normal", style)
			btn.add_theme_color_override("font_color", Color.WHITE)
			btn.pressed.connect(func():
				_paint_tile = tile_id
				_set_tool(ToolsScript.PAINT)
			)
			tile_box.add_child(btn)

# --- Options d'outils : module extrait ---------------------------------------
var _tool_opts = ToolOptionsScript.new()

## Wrapper de compatibilité → MapEditorToolOptions.
func _rebuild_tool_options() -> void:
	_tool_opts._rebuild_tool_options()
	for button in _tool_options.find_children("*", "BaseButton", true, false):
		button.set_meta("skip_button_sizing", true)
	if _options_bar != null:
		var title: Label = _options_bar.get_node("PaletteStack/TitleBar/TitleLabel")
		title.text = "Pinceau de terrain" if _tool == ToolsScript.TERRAIN_HEIGHT else ToolsScript.label(_tool)
		_fit_tool_options.call_deferred()
	_apply_palette_visibility()

func _set_status(text: String) -> void:
	if _status_lbl:
		_status_lbl.text = text
	# Feedback visuel des actions (P1 « toasts animés ») : les coordonnées de
	# souris passent par `_update_status_position` et ne toaste donc pas.
	_ensure_toast()
	if _toast != null:
		_toast.show_text(text)

var _toast = null

## Toast flottant créé à la demande (haut-centre de l'éditeur).
func _ensure_toast() -> void:
	if _toast != null:
		return
	_toast = ToastScript.new()
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.offset_left = -240.0
	_toast.offset_right = 240.0
	_toast.offset_top = 14.0
	_toast.offset_bottom = 64.0
	_toast.z_index = 200
	add_child(_toast)

var _tutorial = null

## Parcours guidé « première carte » (P1.13) — rejouable via le menu Échap.
func _start_tutorial() -> void:
	if _tutorial != null and is_instance_valid(_tutorial):
		return
	_tutorial = TutorialScript.new()
	add_child(_tutorial)
	_tutorial.step_changed.connect(func(idx: int, _total: int):
		_tutorial.set_target(_tutorial_target(str(TutorialScript.STEPS[idx].get("target", "")))))
	_tutorial.finished.connect(func(_skipped: bool): _tutorial = null)
	_tutorial.set_target(_tutorial_target(str(TutorialScript.STEPS[0].get("target", ""))))

## Contrôle surligné par l'étape du tutoriel ("" ou inconnu = pas de surlignage).
func _tutorial_target(key: String) -> Control:
	match key:
		"tools":
			var sel: Variant = _tool_buttons.get(ToolsScript.SELECT)
			if sel is Button:
				return (sel as Button).get_parent() as Control
	return null

func _update_status_position(grid: Vector2) -> void:
	if _status_lbl == null:
		return
	# Mesure EN DIRECT (P2.15) : pendant le glissement de l'outil Mesure, la
	# distance remplace les coordonnées dans la barre de statut (rétroaction
	# chiffrée pendant le geste, pas seulement à la relâche).
	if _tool == ToolsScript.MEASURE and _overlay != null \
			and _overlay.drag_preview.has("from") and _overlay.drag_preview.has("to"):
		var from: Vector2 = _overlay.drag_preview["from"]
		var to: Vector2 = _overlay.drag_preview["to"]
		var cells := from.distance_to(to)
		var measure: Dictionary = doc.map_data.get("measure", {}) if doc.map_data.get("measure") is Dictionary else {}
		_status_lbl.text = "📏 %.2f cases · %.2f %s" % [
			cells, cells * float(measure.get("perCell", 1.5)), measure.get("unit", "m")]
		return
	_status_lbl.text = "Case (%.1f, %.1f) · %d sélectionné(s) · %s" % [
		grid.x, grid.y, doc.selection_size(), ToolsScript.label(_tool)
	]

func _update_status_selection() -> void:
	if _status_lbl == null:
		return
	var selected: Array = doc.selection()
	if selected.size() == 1:
		var elem: Dictionary = doc.get_element(str(selected[0]))
		# Feedback d'édition directe : dimensions du mur et geste attendu.
		if _construction._is_wall_mesh(elem):
			_status_lbl.text = "Mur 3D : %.2f case(s) de long · hauteur %.2f · poignées : étirer une extrémité" % [
				_construction._wall_length(elem), float(elem.get("sizeY", 0.0))]
			return
		if str(elem.get("kind", "")) == DocumentScript.KIND_MESH:
			var dims: Vector3 = _mesh_actual_dimensions(elem)
			_status_lbl.text = "Objet 3D : %.2f × %.2f × %.2f · poignées : redimensionner / pivoter" % [
				dims.x, dims.z, dims.y]
			return
	_status_lbl.text = "%d élément(s) sélectionné(s)" % doc.selection_size()

func _update_hint() -> void:
	if _hint_lbl == null:
		return
	if not _editable:
		_hint_lbl.text = "Aperçu 3D — molette pour zoomer, clic droit glissé pour déplacer la vue."
		return
	_hint_lbl.text = "%s %s — %s · Molette : zoom · clic droit glissé : déplacer · Maj+clic droit : orbite" % [
		ToolsScript.icon(_tool), ToolsScript.label(_tool), ToolsScript.hint(_tool)]

func _update_zoom_label() -> void:
	if _zoom_lbl and _engine:
		_zoom_lbl.text = "%d%%" % int(round(_engine.zoom * 100.0))

func _default_tile() -> String:
	if MapData.is_world_map(doc.map_data):
		return "plains"
	if str(doc.map_data.get("roster", "")) == "investigation":
		return "street"
	return "floor"

func _first_marker_type() -> String:
	var types: Array = MapData.get_editor_marker_types(doc.map_data)
	return str(types[0]) if not types.is_empty() else "npc"

# ===========================================================================
# Fabrique de widgets
# ===========================================================================

func _section(parent: Control, text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_color_override("font_color", CartographerThemeScript.color("accent_light"))
	lbl.add_theme_font_size_override("font_size", 12)
	parent.add_child(lbl)

func _hbox(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(row)
	return row

func _icon_button(parent: Control, text: String, tooltip: String, action: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.tooltip_text = tooltip
	btn.custom_minimum_size = Vector2(32, 28)
	btn.pressed.connect(action)
	parent.add_child(btn)
	return btn

func _text_button(parent: Control, text: String, action: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.pressed.connect(action)
	parent.add_child(btn)
	return btn

func _spin(parent: Control, label_text: String, min_v: float, max_v: float, value: float, step: float, on_change: Callable) -> SpinBox:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 1)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(col)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", CartographerThemeScript.color("muted"))
	col.add_child(lbl)
	var spin := SpinBox.new()
	spin.min_value = min_v
	spin.max_value = max_v
	spin.step = step
	spin.set_value_no_signal(clampf(value, min_v, max_v))
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.value_changed.connect(func(v): on_change.call(v))
	col.add_child(spin)
	return spin

func _checkbox(parent: Control, text: String, value: bool, on_change: Callable) -> CheckBox:
	var check := CheckBox.new()
	check.text = text
	check.set_pressed_no_signal(value)
	check.add_theme_font_size_override("font_size", 12)
	check.toggled.connect(func(on): on_change.call(on))
	parent.add_child(check)
	return check

func _line_row(parent: Control, label_text: String, value: String, on_change: Callable) -> LineEdit:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 1)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(col)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", CartographerThemeScript.color("muted"))
	col.add_child(lbl)
	var edit := LineEdit.new()
	edit.text = value
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.text_submitted.connect(func(text): on_change.call(text))
	edit.focus_exited.connect(func(): on_change.call(edit.text))
	col.add_child(edit)
	return edit

func _color_row(parent: Control, label_text: String, value: String, on_change: Callable) -> ColorPickerButton:
	var row := _hbox(parent)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(70, 0)
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", CartographerThemeScript.color("muted"))
	row.add_child(lbl)
	var picker := ColorPickerButton.new()
	picker.custom_minimum_size = Vector2(64, 26)
	picker.edit_alpha = false
	picker.color = Color.html(value) if not value.is_empty() else Color.WHITE
	picker.color_changed.connect(func(color): on_change.call("#" + color.to_html(false)))
	row.add_child(picker)
	return picker

# --- Accès typés aux widgets de réglage ---------------------------------------

func _set_spin(key: String, value: float) -> void:
	var spin: SpinBox = _settings_widgets.get(key)
	if spin:
		spin.set_value_no_signal(clampf(value, spin.min_value, spin.max_value))

func _get_spin(key: String) -> float:
	var spin: SpinBox = _settings_widgets.get(key)
	return spin.value if spin else 0.0

func _set_check(key: String, value: bool) -> void:
	var check: CheckBox = _settings_widgets.get(key)
	if check:
		check.set_pressed_no_signal(value)

func _get_check(key: String) -> bool:
	var check: CheckBox = _settings_widgets.get(key)
	return check.button_pressed if check else false

func _set_line(key: String, value: String) -> void:
	var edit: LineEdit = _settings_widgets.get(key)
	if edit:
		edit.text = value

func _get_line(key: String) -> String:
	var edit: LineEdit = _settings_widgets.get(key)
	return edit.text.strip_edges() if edit else ""

func _set_color(key: String, value: String) -> void:
	var picker: ColorPickerButton = _settings_widgets.get(key)
	if picker and not value.is_empty():
		picker.color = Color.html(value)

func _get_color(key: String) -> String:
	var picker: ColorPickerButton = _settings_widgets.get(key)
	return "#" + picker.color.to_html(false) if picker else "#ffffff"

func _select_metadata(key: String, value: String) -> void:
	var option: OptionButton = _settings_widgets.get(key)
	if option == null:
		return
	for i in range(option.item_count):
		if str(option.get_item_metadata(i)) == value:
			option.select(i)
			return
