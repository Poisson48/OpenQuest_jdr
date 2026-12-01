extends Control
class_name InteractiveMap

signal cell_clicked(x: int, y: int)
signal cell_paint(x: int, y: int)
signal paint_drag_finished()
signal cell_drag_started(x: int, y: int)
signal cell_dragged(x: int, y: int)
signal cell_drag_ended(x: int, y: int)
signal rect_preview(from: Vector2i, to: Vector2i)
signal navigation_requested(action: String, data: Dictionary)
signal zoom_changed(zoom_level: float)
signal token_selected(token_id: String)
signal token_moved(token_id: String, gx: float, gy: float)
signal prop_moved(prop_id: String, gx: float, gy: float)
signal inspect_requested(info: Dictionary)
signal effect_trigger_requested(effect_id: String)
signal area_hovered(area: Dictionary)
## Clic simple sur un lieu portant une interaction active (carte illustrée).
signal area_activated(area: Dictionary)

const INTERACT_CLICK := "click"
const INTERACT_PAINT := "paint"
const INTERACT_PAN := "pan"
const INTERACT_SELECT := "select"
const INTERACT_RECT := "rect"
const INTERACT_MEASURE := "measure"
const AssetLibraryScript := preload("res://scripts/maps/map_asset_library.gd")
const SimpleTilesetScript := preload("res://scripts/maps/simple/simple_tileset.gd")
const SimpleCharactersScript := preload("res://scripts/maps/simple/simple_characters.gd")
const SimplePropsScript := preload("res://scripts/maps/simple/simple_props.gd")
const EffectPresetsScript := preload("res://scripts/maps/map_effect_presets.gd")
## Socle d'icônes UI (Lucide) : badges de lieux sur le canvas carte.
const AREA_BADGE_ICON_DIR := "res://assets/icons/ui/"
const AREA_BADGE_ICONS := {
	"message": "message-square",
	"show_object": "package",
	"roll": "dice-5",
	"reveal_fog": "cloud",
	"effect": "zap",
}

## Marqueurs de session → décor pixel (contrat de rendu pixel-art). Les types
## absents (npc, etc.) gardent leur chemin historique (chibi / découpe peinte).
const PIXEL_MARKER_PROPS := {
	"poi": "panneau_bois",
	"treasure": "coffre_fer",
	"camp": "tas_foin",
	"city": "maison",
	"capital": "tour",
	"ruin": "tour",
	"dungeon": "temple_pierre",
	"exit": "porte_bois",
	"danger": "crane",
	"quest": "oriflamme",
}
## Repli si le décor dédié manque encore dans props_simple.json (tolérance).
const PIXEL_MARKER_FALLBACKS := {
	"danger": "rocher",
	"quest": "panneau_bois",
}

## Brouillard « brume » : 3 tons sombres désaturés + lisière dithered.
## Les tons restent lisibles sur capture (pas du noir plein) : la brume se
## distingue du sol par des nappes et des volutes, pas par un aplat unique.
const FOG_TONES := [
	Color(0.118, 0.128, 0.165, 1.0),
	Color(0.138, 0.148, 0.188, 1.0),
	Color(0.160, 0.170, 0.212, 1.0),
]
const FOG_EDGE_TONE := Color(0.46, 0.47, 0.56, 0.55)
const FOG_VIGNETTE := Color(0.02, 0.02, 0.035, 0.55)
## Voile « souvenir » de la ligne de vue : le déjà-vu non éclairé reste visible
## mais assombri (3e état entre le rendu normal et la brume des cases inconnues).
const LOS_MEMORY_VEIL := Color(0.02, 0.03, 0.06, 0.42)

## Rives organiques : petits éléments pixel procéduraux (aucun PNG, palette
## proche du tileset). Dessinés sous les acteurs, sur la terre au bord de l'eau.
const SHORE_PEBBLE := Color(0.42, 0.43, 0.50, 1.0)
const SHORE_PEBBLE_DARK := Color(0.27, 0.28, 0.34, 1.0)
const SHORE_REED := Color(0.24, 0.40, 0.23, 1.0)
const SHORE_REED_TIP := Color(0.40, 0.55, 0.30, 1.0)
const SHORE_FOAM := Color(0.80, 0.88, 0.94, 0.85)
const WATER_TERRAINS := ["water", "ocean"]
## Terrains naturels où une rive végétale a du sens (pas route/pierre/bâtiment).
const SHORE_LAND_TERRAINS := ["grass", "sand", "forest", "plains", "hills", "swamp", "coast", "desert", "snow"]

## Marqueurs « bâtiment » : largeur plafonnée pour rester discrets (2 cases).
const MARKER_MAX_WIDTH_CELLS := {
	"city": 2.0,
	"capital": 2.0,
	"dungeon": 2.0,
	"ruin": 2.0,
}

## Ambiance : teinte/vignettage (atmosphere) + nuit éclairée (lighting).
const AMBIENCE_DEFAULT_TINT := Color(0.10, 0.08, 0.06, 1.0)
const AMBIENCE_DEFAULT_AMBIENT := Color(0.07, 0.06, 0.10, 1.0)
const AMBIENCE_DEFAULT_LIGHT := Color(1.0, 0.82, 0.45, 1.0)

const MIN_CELL := 6
const MAX_CELL := 64
const MIN_ZOOM := 0.5
const MAX_ZOOM := 5.0
const DRAG_THRESHOLD := 5.0

var map_data: Dictionary = {}
var tokens: Array = []
var effects: Array = []
var zones: Array = []
var explored: Array = []
var revealed_markers: Array = []
var revealed_links: Array = []
var suppressed_markers: Array = []
var suppressed_areas: Array = []
var suppressed_links: Array = []
var suppressed_props: Array = []
var party: Array = []
var _sprite_cache: Dictionary = {}
var quest_format: String = "oneshot"
var fog_enabled: bool = false
var readonly: bool = false
var paint_drag_enabled: bool = false
var interaction_mode: String = INTERACT_CLICK
var overlay: Dictionary = {}
var suppress_navigation: bool = false
var nav_context: Dictionary = {}

## Ligne de vue (LOS) fournie par la session : cases éclairées à l'instant
## (`visible_now`) et état d'ouverture des portes (`door_states`). Vide = mode
## historique/fog simple sans LOS (comportement inchangé).
var visible_now: Array = []
var door_states: Dictionary = {}

var session_tool: Dictionary = { "mode": "select" }
var zoom: float = 1.0
var pan_offset: Vector2 = Vector2.ZERO
var _loaded_map_id: String = ""
var is_gm: bool = false
var owned_member_id: String = ""
var selected_token_id: String = ""
## Éditeur de carte simple : les lieux restent visibles. En session, survol seul.
var always_show_areas: bool = false
var _hovered_area_id: String = ""
## Texture du fond illustré (résolue à `configure()`, jamais décodée pendant `_draw`).
var _illustrated_texture: Texture2D = null
## Cache local des icônes Lucide des badges de lieux (chemin → Texture2D).
var _area_badge_icon_cache: Dictionary = {}

## Rendu pixel-art (atlas 16 px) : actif seulement si l'atlas est disponible.
var _pixel_active: bool = false
var _pixel_plan_sig: int = -1
var _pixel_base_terrain: String = ""
var _pixel_masks: PackedInt32Array = PackedInt32Array()
var _pixel_used_terrains: Dictionary = {}
var _pixel_draw_order: Array = []
var _pixel_decor_plan: Array = []
var _pixel_shore_plan: Array = []
var _pixel_water_frames: int = 0
var _pixel_has_characters: bool = false
var _pixel_anim_time: float = 0.0
var _pixel_anim_accum: float = 0.0
var _draw_count: int = 0
## Effets : flash de déclenchement (id → temps) et suivi des passages à
## l'état « déclenché » reçus par `configure`.
var _effect_flash: Dictionary = {}
var _effect_triggered_seen: Dictionary = {}

var _pan_dragging: bool = false
var _paint_dragging: bool = false
var _tool_dragging: bool = false
var _token_dragging: Dictionary = {}
var _prop_dragging: Dictionary = {}
var _drag_preview_cell: Vector2i = Vector2i(-1, -1)
var _prop_drag_pos: Vector2 = Vector2(-1, -1)
var _pending_click: bool = false
var _press_cell: Vector2i = Vector2i(-1, -1)
var _last_painted_cell: Vector2i = Vector2i(-99999, -99999)
var _drag_origin_cell: Vector2i = Vector2i(-1, -1)
var _last_tool_cell: Vector2i = Vector2i(-1, -1)
var _drag_start: Vector2 = Vector2.ZERO
var _pan_start: Vector2 = Vector2.ZERO
var _base_cell: int = 16
func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	mouse_exited.connect(_clear_area_hover)
	set_process(false)

func configure(p_map: Dictionary, p_tokens: Array, p_party: Array, p_explored: Array, p_quest_format: String, p_readonly: bool = false, p_nav: Dictionary = {}, p_revealed_markers: Array = [], p_revealed_links: Array = [], p_suppressed_markers: Array = [], p_suppressed_areas: Array = [], p_suppressed_links: Array = [], p_suppressed_props: Array = [], p_effects: Array = [], p_zones: Array = [], p_visible_now: Array = [], p_door_states: Dictionary = {}) -> void:
	var new_map_id: String = p_map.get("id", "")
	var same_map := not new_map_id.is_empty() and new_map_id == _loaded_map_id

	map_data = p_map
	tokens = p_tokens
	effects = p_effects
	zones = p_zones
	party = p_party
	explored = p_explored
	quest_format = p_quest_format
	readonly = p_readonly
	nav_context = p_nav
	revealed_markers = p_revealed_markers
	revealed_links = p_revealed_links
	suppressed_markers = p_suppressed_markers
	suppressed_areas = p_suppressed_areas
	suppressed_links = p_suppressed_links
	suppressed_props = p_suppressed_props
	visible_now = p_visible_now
	door_states = p_door_states
	_loaded_map_id = new_map_id
	# Carte simple illustrée : la texture est résolue ici (configure est appelé à
	# chaque synchronisation) ; le cache MapData est clé par chemin + mtime.
	_illustrated_texture = null
	if MapData.is_illustrated_simple(map_data):
		_illustrated_texture = MapData.get_background_texture(map_data)
	if not same_map:
		_hovered_area_id = ""
	# Brouillard : carte monde toujours (hors navigation locale), ou carte
	# locale dont le document l'active dès qu'un état d'exploration existe.
	# Sans état, on n'assombrit rien : les cartes existantes restent lisibles.
	var world_fog := MapData.is_world_map(map_data) and nav_context.is_empty() and not readonly
	var local_fog := false
	if not readonly and bool(map_data.get("fogEnabled", false)) and not explored.is_empty():
		var total_cells := int(map_data.get("width", 0)) * int(map_data.get("height", 0))
		local_fog = total_cells <= 0 or explored.size() < total_cells
	fog_enabled = world_fog or local_fog
	if str(session_tool.get("mode", "")) == "member":
		if str(session_tool.get("memberId", "")).is_empty() and not party.is_empty():
			session_tool["memberId"] = str(party[0].get("id", ""))

	if same_map:
		queue_redraw()
	else:
		call_deferred("_fit_to_view")
	_pixel_plan_sig = -1
	_refresh_pixel_state()
	_sync_triggered_effects()
	_refresh_anim_process()

## Un effet passé à `triggered=true` (session, autre client, presse-papiers)
## démarre son flash local une seule fois.
func _sync_triggered_effects() -> void:
	for effect_variant in effects:
		if not effect_variant is Dictionary:
			continue
		var effect: Dictionary = effect_variant
		var eid := str(effect.get("id", ""))
		if eid.is_empty():
			continue
		var triggered := bool(effect.get("triggered", false))
		if triggered and not _effect_triggered_seen.has(eid):
			_effect_triggered_seen[eid] = true
			_effect_flash[eid] = _pixel_now()
		elif not triggered:
			_effect_triggered_seen.erase(eid)
			_effect_flash.erase(eid)

## Anime (pulsation des effets) même sur une carte sans eau ni personnages.
func _refresh_anim_process() -> void:
	if not is_inside_tree():
		return
	var animated := _pixel_active and (_pixel_water_frames > 1 or _pixel_has_characters)
	set_process(animated or _has_animated_effects())

func _has_animated_effects() -> bool:
	for effect_variant in effects:
		if effect_variant is Dictionary and not bool((effect_variant as Dictionary).get("hidden", false)):
			return true
	return not _effect_flash.is_empty()

## Déclenche visuellement un effet (flash + anneau). Appelé par la session.
func trigger_effect(effect_id: String) -> void:
	if effect_id.is_empty():
		return
	_effect_flash[effect_id] = _pixel_now()
	_refresh_anim_process()
	queue_redraw()

## Déclenche tous les effets visibles (bouton ▶ de la barre d'outils).
func trigger_all_effects() -> void:
	for effect_variant in effects:
		if effect_variant is Dictionary:
			_effect_flash[str((effect_variant as Dictionary).get("id", ""))] = _pixel_now()
	_refresh_anim_process()
	queue_redraw()

func set_session_tool(mode: String, extra: Dictionary = {}) -> void:
	session_tool = { "mode": mode }
	session_tool.merge(extra)
	queue_redraw()

func set_move_policy(p_is_gm: bool, p_owned_member_id: String = "") -> void:
	is_gm = p_is_gm
	owned_member_id = p_owned_member_id

func set_selected_token(token_id: String) -> void:
	selected_token_id = token_id
	queue_redraw()

func _is_place_tool() -> bool:
	return str(session_tool.get("mode", "select")) in ["member", "marker", "erase", "effect", "zone", "fog", "door"]

## Ligne de vue active : la session a fourni les cases éclairées à l'instant.
func is_los_active() -> bool:
	return not visible_now.is_empty()

func _visible_now_set() -> Dictionary:
	var seen := {}
	for key in visible_now:
		seen[str(key)] = true
	return seen

func _door_is_open(wall: Dictionary) -> bool:
	var door_id := str(wall.get("id", ""))
	if not door_id.is_empty() and door_states.has(door_id):
		return bool(door_states[door_id])
	return bool(wall.get("open", false))

func set_interaction_mode(mode: String) -> void:
	interaction_mode = mode
	paint_drag_enabled = mode == INTERACT_PAINT

func set_overlay(data: Dictionary) -> void:
	overlay = data
	queue_redraw()

func cell_at(pos: Vector2) -> Vector2i:
	return _pos_to_cell(pos)

func cell_rect(x: int, y: int, w: float = 1.0, h: float = 1.0) -> Rect2:
	var cs := float(get_cell_size())
	return Rect2(pan_offset + Vector2(x * cs, y * cs), Vector2(w * cs, h * cs))

func get_cell_size() -> int:
	return maxi(MIN_CELL, mini(MAX_CELL, int(round(_base_cell * zoom))))

## Centre de case → pixels locaux. `height` décale vers le haut (bulles).
func grid_to_screen(gx: float, gy: float, height: float = 0.0) -> Vector2:
	var cs := float(get_cell_size())
	return pan_offset + Vector2((gx + 0.5) * cs, (gy + 0.5) * cs - height * cs)

func get_map_pixel_size() -> Vector2:
	if map_data.is_empty():
		return Vector2.ZERO
	var cs := get_cell_size()
	return Vector2(map_data.get("width", 0) * cs, map_data.get("height", 0) * cs)

func _get_viewport_size() -> Vector2:
	if size.x > 16 and size.y > 16:
		return size
	return Vector2(640, 320)

func _recalc_base_cell() -> void:
	if map_data.is_empty():
		return
	var w: int = maxi(1, map_data.get("width", 16))
	var h: int = maxi(1, map_data.get("height", 12))
	var avail := _get_viewport_size()
	var by_w := int(avail.x / w)
	var by_h := int(avail.y / h)
	# Cartes monde : plafond relevé en pixel-art pour que l'atlas 16 px reste
	# lisible (2×) ; le rendu historique peint garde son cadrage compact.
	var max_fit := 48
	if MapData.is_world_map(map_data):
		max_fit = 32 if _compute_pixel_active() else 12
	_base_cell = maxi(MIN_CELL, mini(max_fit, mini(by_w, by_h)))
	# Pixel-art : le cadrage complet resterait net en multiples entiers de la
	# tuile source (16 px). Les zooms manuels restent libres.
	if _compute_pixel_active() and not is_illustrated_active():
		_base_cell = maxi(16, mini(MAX_CELL, (_base_cell / 16) * 16))

## Borne le déplacement, axe par axe. Quand la carte tient dans le cadre elle
## est centrée : la borner entre 0 et 0 la collerait au coin haut-gauche et
## annulerait tout recadrage.
func _clamp_pan() -> void:
	var vp := _get_viewport_size()
	var map_px := get_map_pixel_size()
	if map_px.x <= vp.x:
		pan_offset.x = (vp.x - map_px.x) * 0.5
	else:
		pan_offset.x = clampf(pan_offset.x, vp.x - map_px.x, 0.0)
	if map_px.y <= vp.y:
		pan_offset.y = (vp.y - map_px.y) * 0.5
	else:
		pan_offset.y = clampf(pan_offset.y, vp.y - map_px.y, 0.0)

## Cadrage complet : la carte trop grande part du coin haut-gauche, la carte
## qui tient est centrée par `_clamp_pan()`.
func _center_or_clamp_pan() -> void:
	pan_offset = Vector2.ZERO
	_clamp_pan()

func _fit_to_view() -> void:
	zoom = 1.0
	_recalc_base_cell()
	_center_or_clamp_pan()
	queue_redraw()
	zoom_changed.emit(zoom)

func _apply_zoom(factor: float, anchor: Vector2) -> void:
	var old_cs := get_cell_size()
	var new_zoom := clampf(zoom * factor, MIN_ZOOM, MAX_ZOOM)
	if is_equal_approx(new_zoom, zoom):
		return

	var content_anchor := anchor - pan_offset
	zoom = new_zoom
	var new_cs := get_cell_size()
	if old_cs > 0:
		var ratio := float(new_cs) / float(old_cs)
		pan_offset = anchor - content_anchor * ratio
	_clamp_pan()
	queue_redraw()
	zoom_changed.emit(zoom)

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and not map_data.is_empty():
		_recalc_base_cell()
		_clamp_pan()
		queue_redraw()

func _draw() -> void:
	if map_data.is_empty():
		return
	_draw_count += 1
	var w: int = map_data.get("width", 0)
	var h: int = map_data.get("height", 0)
	var cs := get_cell_size()
	var explored_set := {}
	if fog_enabled:
		for key in explored:
			explored_set[key] = true

	var cluster_info: Dictionary = _build_marker_cluster_info(w, h, cs)

	_refresh_pixel_state()
	if is_illustrated_active():
		_draw_illustrated(w, h, cs, explored_set, cluster_info)
	elif _pixel_active:
		_draw_pixel_ground(w, h, cs, explored_set)
		_draw_areas()
		_draw_zones(explored_set)
		_draw_walls(cs, explored_set)
		_draw_marker_cluster_backgrounds(cluster_info)
		_draw_pixel_actors(w, h, cs, explored_set, cluster_info)
	else:
		_draw_historical(w, h, cs, explored_set, cluster_info)

	# Effets MJ : au-dessus du sol et des acteurs (pulsation / flash).
	_draw_effects(explored_set)
	# Ambiance jour/nuit : teinte/vignettage + assombrissement + halos lumineux.
	if _pixel_active and ambience_active():
		_draw_pixel_ambience(w, h, cs)
	# Ligne de vue : voile « souvenir » sur le déjà-vu qui n'est plus éclairé
	# (3e état entre le rendu normal et la brume des cases jamais vues).
	if is_los_active():
		_draw_los_memory(w, h, cs, explored_set)
	_draw_notes()
	_draw_overlay()

## Rendu historique (couleur + textures peintes + props découpés) : conservé
## tel quel quand l'atlas pixel n'est pas disponible ou que `pixelArt: false`.
func _draw_historical(w: int, h: int, cs: int, explored_set: Dictionary, cluster_info: Dictionary) -> void:
	for y in range(h):
		for x in range(w):
			var idx := y * w + x
			var tile_id: String = map_data.get("tiles", [])[idx] if idx < map_data.get("tiles", []).size() else "grass"
			var key := "%d,%d" % [x, y]
			var explored_cell := not fog_enabled or explored_set.has(key)
			var rect := Rect2(pan_offset + Vector2(x * cs, y * cs), Vector2(cs, cs))

			if explored_cell:
				_draw_ground_tile(rect, tile_id)
			else:
				draw_rect(rect, Color(0.05, 0.04, 0.06, 1.0))
				draw_rect(rect, Color(0.2, 0.16, 0.1, 0.5), false, 1.0)

	_draw_props(explored_set)
	_draw_areas()
	_draw_zones(explored_set)
	_draw_walls(cs, explored_set)
	_draw_marker_cluster_backgrounds(cluster_info)
	_draw_actors_pass(w, h, cs, explored_set, cluster_info)

## Murs pleins (`walls` sans isDoor) : segments épais qui bloquent la LOS.
## Les portes (isDoor) sont dessinées comme des acteurs triés Y par la passe
## dédiée. Seuls les murs sur cases explorées apparaissent côté joueur.
func _draw_walls(cs: int, explored_set: Dictionary) -> void:
	var walls = map_data.get("walls", [])
	if not walls is Array:
		return
	for wall_variant in walls:
		if not wall_variant is Dictionary:
			continue
		var wall: Dictionary = wall_variant
		if bool(wall.get("isDoor", false)) or bool(wall.get("hidden", false)):
			continue
		var mx := float(wall.get("x", 0.0))
		var my := float(wall.get("y", 0.0))
		if fog_enabled:
			var key := "%d,%d" % [int(floor(mx)), int(floor(my))]
			if not explored_set.has(key):
				continue
		var endpoints := _wall_endpoints(wall, cs)
		var thickness := maxf(2.0, cs * 0.22)
		draw_line(endpoints[0], endpoints[1], Color(0.13, 0.11, 0.09, 0.95), thickness)
		draw_line(endpoints[0], endpoints[1], Color(0.32, 0.28, 0.22, 0.9), maxf(1.0, thickness * 0.35))

## Extrémités écran d'un mur (centre, longueur `w` cases, rotation degrés).
func _wall_endpoints(wall: Dictionary, cs: int) -> Array:
	var display: Dictionary = wall.get("display", {}) if wall.get("display") is Dictionary else {}
	var angle := deg_to_rad(float(display.get("rotation", wall.get("rotation", 0.0))))
	var half := float(wall.get("w", 1.0)) * 0.5
	var center := pan_offset + Vector2(float(wall.get("x", 0.0)), float(wall.get("y", 0.0))) * float(cs)
	var dir := Vector2(cos(angle), sin(angle)) * half * float(cs)
	return [center - dir, center + dir]

## Marqueurs statiques, liens et jetons — passe commune au rendu historique et
## au rendu illustré (mêmes positions, même filtrage brouillard).
func _draw_actors_pass(w: int, h: int, cs: int, explored_set: Dictionary, cluster_info: Dictionary) -> void:
	for y in range(h):
		for x in range(w):
			var key := "%d,%d" % [x, y]
			var explored_cell := not fog_enabled or explored_set.has(key)
			if not explored_cell:
				continue
			var rect := Rect2(pan_offset + Vector2(x * cs, y * cs), Vector2(cs, cs))
			var static_mk: Dictionary = _static_marker_at(x, y)
			var link: Dictionary = MapData.get_location_link_at(map_data, x, y) if nav_context.is_empty() and MapData.is_world_map(map_data) else {}
			var token: Dictionary = _token_at(x, y)
			var show_link := _should_show_location_link(x, y)
			var show_marker := static_mk.is_empty() or _should_show_static_marker(static_mk)
			if show_marker and not static_mk.is_empty() and _marker_replaced_by_token(static_mk):
				show_marker = false

			if show_link and token.is_empty() and not _is_suppressed_link(x, y):
				_draw_marker_sprite(rect, "exit", "", "")
			elif show_marker and static_mk and token.is_empty() and not _is_suppressed_marker(x, y):
				_draw_static_marker(static_mk, key, rect, cs, cluster_info)
			if not token.is_empty():
				_draw_token(rect, token, cs)
				if _is_selected_token(token):
					draw_rect(rect.grow(-1), ThemeColors.GOLD, false, 2.0)
					_draw_nameplate(rect, str(token.get("label", token.get("name", ""))))

## Carte simple illustrée : l'image IA remplace les tuiles plein cadre, puis
## grille optionnelle, brume, décors, lieux, zones, fonds de clusters et acteurs.
## Les effets / ambiance / voile LOS / notes / overlay restent dessinés par
## `_draw()` comme pour les autres cartes.
func _draw_illustrated(w: int, h: int, cs: int, explored_set: Dictionary, cluster_info: Dictionary) -> void:
	var map_rect := Rect2(pan_offset, Vector2(w * cs, h * cs))
	draw_texture_rect(_illustrated_texture, map_rect, false)
	if bool(map_data.get("showGrid", false)):
		_draw_illustrated_grid(w, h, cs)
	if fog_enabled:
		_draw_pixel_fog(w, h, cs, explored_set)
		_draw_pixel_vignette(w, h, cs)
	_draw_props(explored_set)
	_draw_areas()
	_draw_zones(explored_set)
	_draw_walls(cs, explored_set)
	_draw_marker_cluster_backgrounds(cluster_info)
	_draw_actors_pass(w, h, cs, explored_set, cluster_info)

## Grille optionnelle du fond illustré : `grid.opacity` / `grid.color` du document.
func _draw_illustrated_grid(w: int, h: int, cs: int) -> void:
	var config: Dictionary = MapData.get_grid_config(map_data)
	var color := Color(1, 1, 1, 0.22)
	var hex := str(config.get("color", "#ffffff")).strip_edges()
	if Color.html_is_valid(hex):
		color = Color.html(hex)
	color.a = clampf(float(config.get("opacity", 0.22)), 0.0, 1.0)
	var line_width := maxf(1.0, float(cs) * 0.03)
	var origin := pan_offset
	var bottom := pan_offset.y + float(h) * float(cs)
	var right := pan_offset.x + float(w) * float(cs)
	for x in range(w + 1):
		var px := pan_offset.x + float(x * cs)
		draw_line(Vector2(px, origin.y), Vector2(px, bottom), color, line_width)
	for y in range(h + 1):
		var py := pan_offset.y + float(y * cs)
		draw_line(Vector2(origin.x, py), Vector2(right, py), color, line_width)

# ---------------------------------------------------------------------------
# Rendu pixel-art (atlas 16 px, contrat docs/CARTE_2D_CONTRAT_ATLAS.md)
# ---------------------------------------------------------------------------

func is_pixel_art_active() -> bool:
	_refresh_pixel_state()
	return _pixel_active

## Carte simple illustrée active : fond IA chargé (sinon repli tuiles).
func is_illustrated_active() -> bool:
	if map_data.is_empty():
		return false
	if not MapData.is_illustrated_simple(map_data):
		return false
	return _illustrated_texture != null

func get_draw_count() -> int:
	return _draw_count

func _compute_pixel_active() -> bool:
	if map_data.is_empty():
		return false
	if not bool(map_data.get("pixelArt", true)):
		return false
	if str(map_data.get("renderMode", MapData.RENDER_MODE_SIMPLE)) == MapData.RENDER_MODE_COMPLEX:
		return false
	var w := int(map_data.get("width", 0))
	var h := int(map_data.get("height", 0))
	if w <= 0 or h <= 0:
		return false
	var tiles: Array = map_data.get("tiles", [])
	if tiles.size() < w * h:
		return false
	return SimpleTilesetScript.is_available()

func _refresh_pixel_state() -> void:
	var active := _compute_pixel_active()
	if active != _pixel_active:
		_pixel_active = active
		_pixel_plan_sig = -1
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if active else CanvasItem.TEXTURE_FILTER_LINEAR
		if not active:
			_pixel_anim_time = 0.0
			_pixel_anim_accum = 0.0
	if not _pixel_active:
		_refresh_anim_process()
		return
	# Fond illustré : filtrage linéaire (image IA) même si l'atlas pixel existe.
	if is_illustrated_active():
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_ensure_pixel_plan()

func _map_signature() -> int:
	var w := int(map_data.get("width", 0))
	var h := int(map_data.get("height", 0))
	var tiles: Array = map_data.get("tiles", [])
	return int(tiles.hash()) ^ (w * 73856093) ^ (h * 19349663)

func _cell_key(x: int, y: int) -> String:
	return "%d,%d" % [x, y]

func _ensure_pixel_plan() -> void:
	var sig := _map_signature()
	if sig == _pixel_plan_sig:
		return
	_pixel_plan_sig = sig
	var w := int(map_data.get("width", 0))
	var h := int(map_data.get("height", 0))
	var tiles: Array = map_data.get("tiles", [])
	_pixel_masks = PackedInt32Array()
	_pixel_masks.resize(w * h)
	_pixel_decor_plan.clear()
	_pixel_shore_plan.clear()
	_pixel_used_terrains.clear()
	_pixel_water_frames = 0
	_pixel_base_terrain = SimpleTilesetScript.base_terrain_for(map_data, tiles)
	for y in range(h):
		for x in range(w):
			var idx := y * w + x
			var mask := SimpleTilesetScript.neighborhood_mask(tiles, w, h, x, y)
			_pixel_masks[idx] = mask
			var terrain_id := ""
			if idx < tiles.size():
				terrain_id = str(tiles[idx])
			_pixel_used_terrains[terrain_id] = true
			if SimpleTilesetScript.has_terrain(terrain_id):
				var info := SimpleTilesetScript.terrain_info(terrain_id)
				_pixel_water_frames = maxi(_pixel_water_frames, int(info.get("frames", 1)))
			if mask == 255:
				var decor := SimpleTilesetScript.decor_for_cell(x, y, terrain_id, mask)
				if not decor.is_empty():
					decor["x"] = x
					decor["y"] = y
					_pixel_decor_plan.append(decor)
	# Rives : éléments déterministes sur les cases de terre bordant l'eau.
	for y in range(h):
		for x in range(w):
			for element_variant in shore_decor_for_cell(x, y):
				var element: Dictionary = element_variant
				element["x"] = x
				element["y"] = y
				_pixel_shore_plan.append(element)
	_pixel_draw_order = _build_terrain_draw_order()
	_pixel_has_characters = _has_animatable_characters()
	_refresh_anim_process()

func _build_terrain_draw_order() -> Array:
	var order: Array = []
	for terrain_variant in SimpleTilesetScript.priority():
		var terrain_id := str(terrain_variant)
		if terrain_id == _pixel_base_terrain:
			continue
		if not _pixel_used_terrains.has(terrain_id):
			continue
		order.append(terrain_id)
	for terrain_variant in _pixel_used_terrains.keys():
		var terrain_id := str(terrain_variant)
		if terrain_id == _pixel_base_terrain or order.has(terrain_id):
			continue
		if not SimpleTilesetScript.has_terrain(terrain_id):
			continue
		order.append(terrain_id)
	return order

func _has_animatable_characters() -> bool:
	if not SimpleCharactersScript.is_available():
		return false
	for token_variant in tokens:
		if not token_variant is Dictionary:
			continue
		var token: Dictionary = token_variant
		if SimpleCharactersScript.has_sprite(str(token.get("role", "")), str(token.get("label", token.get("name", "")))):
			return true
	for marker_variant in map_data.get("markers", []):
		if not marker_variant is Dictionary:
			continue
		var marker: Dictionary = marker_variant
		if SimpleCharactersScript.has_sprite(str(marker.get("role", "")), str(marker.get("label", marker.get("name", "")))):
			return true
	return false

## Animation ~8 im/s (eau 6 im/s côté tuiles, effets MJ en pulsation) : ne
## repeint que si visible.
func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_pixel_anim_time = Time.get_ticks_msec() * 0.001
	_pixel_anim_accum += delta
	if _pixel_anim_accum < 0.12:
		return
	_pixel_anim_accum = 0.0
	queue_redraw()

func _pixel_now() -> float:
	if _pixel_anim_time > 0.0:
		return _pixel_anim_time
	return Time.get_ticks_msec() * 0.001

func _draw_pixel_ground(w: int, h: int, cs: int, explored_set: Dictionary) -> void:
	var time := _pixel_now()
	var tiles: Array = map_data.get("tiles", [])
	# Passe 1 — fond opaque : variante pleine du terrain de base sous toute la carte.
	for y in range(h):
		for x in range(w):
			SimpleTilesetScript.draw_ground(self, cell_rect(x, y), _pixel_base_terrain, 255, time, cs)
	# Passe 2 — surcouches par priority (variantes transparentes = transitions douces).
	for terrain_variant in _pixel_draw_order:
		var terrain_id := str(terrain_variant)
		for y in range(h):
			for x in range(w):
				var idx := y * w + x
				if idx >= tiles.size() or str(tiles[idx]) != terrain_id:
					continue
				if fog_enabled and not explored_set.has(_cell_key(x, y)):
					continue
				var mask := 255
				if idx < _pixel_masks.size():
					mask = int(_pixel_masks[idx])
				SimpleTilesetScript.draw_ground(self, cell_rect(x, y), terrain_id, mask, time, cs)
	# Passe 3 — décors semés par hash déterministe, jamais sur les bords.
	for decor_variant in _pixel_decor_plan:
		var decor: Dictionary = decor_variant
		var dx := int(decor.get("x", 0))
		var dy := int(decor.get("y", 0))
		if fog_enabled and not explored_set.has(_cell_key(dx, dy)):
			continue
		SimpleTilesetScript.draw_decor(self, cell_rect(dx, dy), int(decor.get("row", 0)), int(decor.get("variant", 0)), cs)
	# Props plats (catégorie ground / standing = false) : collés au sol.
	_draw_flat_props()
	# Rives organiques : cailloux / roseaux / écume au bord de l'eau, sous les acteurs.
	_draw_pixel_shores(w, h, cs, explored_set)
	if fog_enabled:
		_draw_pixel_fog(w, h, cs, explored_set)
		_draw_pixel_vignette(w, h, cs)

# ---------------------------------------------------------------------------
# Brouillard « brume » pixel (déterministe, sans texture ni bruit animé)
# ---------------------------------------------------------------------------

## Hash entier stable par case : aucun RNG, aucun état → même brume à chaque frame.
func _fog_hash(x: int, y: int, salt: int = 0) -> int:
	var h := int(x) * 374761393 + int(y) * 668265263 + int(salt) * 2246822519
	h = h & 0x0fffffff
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return absi(h) & 0x7fffffff

func _fog_tone_index(x: int, y: int) -> int:
	return _fog_hash(x, y, 41) % FOG_TONES.size()

## Ton de brume d'une case (exposé pour les tests de déterminisme).
func fog_tone_for_cell(x: int, y: int) -> Color:
	return FOG_TONES[_fog_tone_index(x, y)]

## Couleur de lisière dithérée (exposé pour les tests).
func fog_edge_tone() -> Color:
	return FOG_EDGE_TONE

## Bruit de valeur basse fréquence : nappes de brume arrondies à l'échelle de
## 2 cases (interpolation bilinéaire lissée de hashes stables, sans RNG).
func _fog_noise(x: int, y: int, scale: int = 2) -> float:
	var gx := float(x) / float(maxi(1, scale))
	var gy := float(y) / float(maxi(1, scale))
	var x0 := int(floor(gx))
	var y0 := int(floor(gy))
	var fx := gx - float(x0)
	var fy := gy - float(y0)
	var sx := fx * fx * (3.0 - 2.0 * fx)
	var sy := fy * fy * (3.0 - 2.0 * fy)
	var v00 := float(_fog_hash(x0, y0, 51) % 1000) / 1000.0
	var v10 := float(_fog_hash(x0 + 1, y0, 51) % 1000) / 1000.0
	var v01 := float(_fog_hash(x0, y0 + 1, 51) % 1000) / 1000.0
	var v11 := float(_fog_hash(x0 + 1, y0 + 1, 51) % 1000) / 1000.0
	var top := lerpf(v00, v10, sx)
	var bottom := lerpf(v01, v11, sx)
	return lerpf(top, bottom, sy)

func _draw_pixel_fog(w: int, h: int, cs: int, explored_set: Dictionary) -> void:
	var cell := float(cs)
	var map_rect := Rect2(pan_offset, Vector2(w * cell, h * cell))
	for y in range(h):
		for x in range(w):
			var key := _cell_key(x, y)
			if explored_set.has(key):
				continue
			var rect := Rect2(pan_offset + Vector2(x * cell, y * cell), Vector2(cell, cell))
			# 1) Nappe de fond issue d'un bruit basse fréquence : les tons se
			# regroupent en nuages arrondis (pas de damier par case).
			var noise := _fog_noise(x, y, 2)
			var base_index := clampi(int(noise * float(FOG_TONES.size())), 0, FOG_TONES.size() - 1)
			draw_rect(rect, FOG_TONES[base_index])
			# 2) Volutes : traits fins semi-transparents (motif discret, pas de bruit).
			for k in range(4):
				var hk := _fog_hash(x, y, 400 + k)
				var wisp_w := rect.size.x * (0.65 + float(hk % 55) / 100.0)
				var wisp_h := maxf(1.0, floor(rect.size.y * (0.04 + float((hk >> 8) % 6) / 100.0)))
				var wisp_x := rect.position.x - rect.size.x * 0.15 + float((hk >> 16) % 80) / 100.0 * rect.size.x
				var wisp_y := rect.position.y + float((hk >> 24) % 95) / 100.0 * rect.size.y
				var wisp_tone: Color = FOG_TONES[(base_index + 1 + k) % FOG_TONES.size()]
				_draw_fog_patch(
					Rect2(wisp_x, wisp_y, wisp_w, wisp_h),
					Color(wisp_tone.r, wisp_tone.g, wisp_tone.b, 0.18),
					map_rect
				)
			# 3) Lisière douce : halo de brume sur la case révélée + dithering clair.
			if explored_set.has(_cell_key(x + 1, y)):
				_draw_fog_edges(rect, x, y, 1)
			if explored_set.has(_cell_key(x - 1, y)):
				_draw_fog_edges(rect, x, y, 2)
			if explored_set.has(_cell_key(x, y + 1)):
				_draw_fog_edges(rect, x, y, 3)
			if explored_set.has(_cell_key(x, y - 1)):
				_draw_fog_edges(rect, x, y, 4)

## Dessine une nappe de brume en la bornant à l'emprise de la carte (les volutes
## débordent volontairement des cases mais jamais du cadre de la carte).
func _draw_fog_patch(rect: Rect2, color: Color, clip: Rect2) -> void:
	var clipped := rect.intersection(clip)
	if clipped.size.x <= 0.0 or clipped.size.y <= 0.0:
		return
	draw_rect(clipped, color)

## side : 1=E, 2=W, 3=S, 4=N (case révélée de ce côté).
## Dessine le halo translucide côté révélé (3 épaisseurs) + le dithering clair
## côté brume : lisière de 4-8 px selon l'échelle, sans bruit animé.
func _draw_fog_edges(rect: Rect2, x: int, y: int, side: int) -> void:
	var cell := minf(rect.size.x, rect.size.y)
	var dot := maxf(1.0, floor(cell * 0.05))
	var base: Color = FOG_TONES[_fog_tone_index(x, y)]
	var dir := Vector2.ZERO
	match side:
		1:
			dir = Vector2(1, 0)
		2:
			dir = Vector2(-1, 0)
		3:
			dir = Vector2(0, 1)
		_:
			dir = Vector2(0, -1)
	# Halo côté révélé : bandes de plus en plus transparentes en s'éloignant.
	var revealed_origin := rect.position + Vector2(
		rect.size.x if dir.x > 0.0 else (-cell if dir.x < 0.0 else 0.0),
		rect.size.y if dir.y > 0.0 else (-cell if dir.y < 0.0 else 0.0)
	)
	var revealed := Rect2(revealed_origin, rect.size)
	for i in range(3):
		var depth := dot * (3.6 - 0.8 * float(i))
		var alpha := 0.42 - 0.13 * float(i)
		var strip := Rect2()
		if dir.x > 0.0:
			strip = Rect2(revealed.position, Vector2(depth, revealed.size.y))
		elif dir.x < 0.0:
			strip = Rect2(Vector2(revealed.end.x - depth, revealed.position.y), Vector2(depth, revealed.size.y))
		elif dir.y > 0.0:
			strip = Rect2(revealed.position, Vector2(revealed.size.x, depth))
		else:
			strip = Rect2(Vector2(revealed.position.x, revealed.end.y - depth), Vector2(revealed.size.x, depth))
		draw_rect(strip, Color(base.r, base.g, base.b, alpha))
	# Dithering clair côté brume : petits carrés le long du bord.
	var along_x := side <= 2
	var span := rect.size.y if along_x else rect.size.x
	var count := int(floor(span / maxf(dot * 2.0, 1.0)))
	var seed := _fog_hash(x, y, 900 + side)
	for i in range(count):
		if (seed + i * 5) % 3 == 0:
			continue
		var t := float(i) * dot * 2.0
		var pos := Vector2.ZERO
		match side:
			1:
				pos = Vector2(rect.end.x - dot * 1.5, rect.position.y + t)
			2:
				pos = Vector2(rect.position.x + dot * 0.5, rect.position.y + t)
			3:
				pos = Vector2(rect.position.x + t, rect.end.y - dot * 1.5)
			_:
				pos = Vector2(rect.position.x + t, rect.position.y + dot * 0.5)
		draw_rect(Rect2(pos, Vector2(dot, dot)), FOG_EDGE_TONE)

## Vignettage doux des bords de carte (12 bandes, aucune texture).
func _draw_pixel_vignette(w: int, h: int, cs: int) -> void:
	if w <= 0 or h <= 0:
		return
	var map_rect := Rect2(pan_offset, Vector2(w * cs, h * cs))
	var depth := maxf(4.0, float(cs) * 0.5)
	for i in range(3):
		var d := depth * (1.0 - 0.25 * float(i))
		var alpha := 0.18 * (1.0 - 0.25 * float(i))
		var col := Color(FOG_VIGNETTE.r, FOG_VIGNETTE.g, FOG_VIGNETTE.b, alpha)
		draw_rect(Rect2(map_rect.position, Vector2(map_rect.size.x, d)), col)
		draw_rect(Rect2(Vector2(map_rect.position.x, map_rect.end.y - d), Vector2(map_rect.size.x, d)), col)
		draw_rect(Rect2(map_rect.position, Vector2(d, map_rect.size.y)), col)
		draw_rect(Rect2(Vector2(map_rect.end.x - d, map_rect.position.y), Vector2(d, map_rect.size.y)), col)

# ---------------------------------------------------------------------------
# Rives d'eau organiques (procédural déterministe, aucun PNG)
# ---------------------------------------------------------------------------

## Éléments de rive d'une case de terre bordant l'eau (tableau stable, vide
## sinon). Chaque élément : {kind (0=caillou,1=roseau,2=écume), along, inward,
## phase, dir}. Déterministe : même case → mêmes éléments, aucune frame.
func shore_decor_for_cell(x: int, y: int) -> Array:
	var w := int(map_data.get("width", 0))
	var h := int(map_data.get("height", 0))
	var tiles: Array = map_data.get("tiles", [])
	if w <= 0 or h <= 0 or tiles.size() < w * h:
		return []
	if x < 0 or y < 0 or x >= w or y >= h:
		return []
	var terrain := str(tiles[y * w + x])
	if terrain in WATER_TERRAINS or not terrain in SHORE_LAND_TERRAINS:
		return []
	var water_dir := Vector2i.ZERO
	for direction in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nx: int = x + direction.x
		var ny: int = y + direction.y
		if nx < 0 or ny < 0 or nx >= w or ny >= h:
			continue
		if str(tiles[ny * w + nx]) in WATER_TERRAINS:
			water_dir = direction
			break
	if water_dir == Vector2i.ZERO:
		return []
	var seed := _fog_hash(x, y, 611)
	if seed % 100 >= 82:
		return []
	# Écume systématique sur la ligne d'eau + 2-3 éléments de terre (caillou/roseau).
	var out: Array = []
	for i in range(2):
		var hf := _fog_hash(x, y, 650 + i)
		out.append({
			"kind": 2,
			"along": 0.12 + float(hf % 70) / 100.0 * 0.74,
			"inward": -0.04 - float((hf >> 8) % 8) / 100.0,
			"phase": 0,
			"dir": water_dir,
		})
	var land_count := 2 + (seed >> 9) % 2
	for i in range(land_count):
		var hh := _fog_hash(x, y, 700 + i)
		var kind := (1 + ((seed >> 16) + i + (hh >> 16)) % 2)  # 0=caillou, 1=roseau
		var along := 0.14 + float(hh % 68) / 100.0 * 0.72
		var inward := 0.14 + float((hh >> 8) % 30) / 100.0
		if (seed >> 20) % 4 == 0 and i == 0:
			# Petit caillou posé juste dans l'eau, au bord (jamais au centre).
			kind = 0
			inward = -0.12
		out.append({
			"kind": kind,
			"along": along,
			"inward": inward,
			"phase": (hh >> 24) % 2,
			"dir": water_dir,
		})
	return out

## Vrai si des éléments de rive sont effectivement rendus (mode pixel actif).
func is_shore_decor_active() -> bool:
	return _pixel_active and not _pixel_shore_plan.is_empty()

func _draw_pixel_shores(w: int, h: int, cs: int, explored_set: Dictionary) -> void:
	if _pixel_shore_plan.is_empty():
		return
	var cell := float(cs)
	var unit := maxf(1.0, floor(cell / 16.0))  # 1 px à 16, 2 à 32, 3 à 48
	for element_variant in _pixel_shore_plan:
		var element: Dictionary = element_variant
		var ex := int(element.get("x", 0))
		var ey := int(element.get("y", 0))
		if fog_enabled and not explored_set.has(_cell_key(ex, ey)):
			continue
		var dir: Vector2i = element.get("dir", Vector2i.ZERO)
		if dir == Vector2i.ZERO:
			continue
		var along := float(element.get("along", 0.5))
		var inward := float(element.get("inward", 0.2))
		var edge_pos := Vector2.ZERO
		var inward_dir := Vector2.ZERO
		if dir.x != 0:
			edge_pos = pan_offset + Vector2(
				(float(ex) + 0.5 + float(dir.x) * 0.5) * cell,
				(float(ey) + along) * cell
			)
			inward_dir = Vector2(-float(dir.x), 0.0)
		else:
			edge_pos = pan_offset + Vector2(
				(float(ex) + along) * cell,
				(float(ey) + 0.5 + float(dir.y) * 0.5) * cell
			)
			inward_dir = Vector2(0.0, -float(dir.y))
		var pos := edge_pos + inward_dir * (inward * cell)
		match int(element.get("kind", 0)):
			0:
				_draw_shore_pebble(pos, unit)
			1:
				_draw_shore_reeds(pos, unit, int(element.get("phase", 0)))
			_:
				_draw_shore_foam(pos, unit)

func _draw_shore_pebble(pos: Vector2, unit: float) -> void:
	draw_rect(Rect2(pos, Vector2(unit * 2.0, unit)), SHORE_PEBBLE)
	draw_rect(Rect2(pos + Vector2(0.0, unit), Vector2(unit * 2.0, unit * 0.6)), SHORE_PEBBLE_DARK)

func _draw_shore_reeds(pos: Vector2, unit: float, phase: int) -> void:
	var stem := maxf(1.0, unit * 0.6)
	for i in range(3):
		var dx := (float(i) - 1.0) * unit * 0.9
		var height := unit * (3.0 + 0.8 * float((i + phase) % 2))
		draw_rect(Rect2(pos + Vector2(dx, -height), Vector2(stem, height)), SHORE_REED)
		draw_rect(Rect2(pos + Vector2(dx, -height - stem), Vector2(stem, stem)), SHORE_REED_TIP)

func _draw_shore_foam(pos: Vector2, unit: float) -> void:
	var dot := maxf(1.0, floor(unit * 0.8))
	draw_rect(Rect2(pos, Vector2(dot, dot)), SHORE_FOAM)
	draw_rect(Rect2(pos + Vector2(dot * 1.6, dot * 0.4), Vector2(dot, dot)), SHORE_FOAM)
	draw_rect(Rect2(pos + Vector2(-dot * 1.4, dot * 0.6), Vector2(dot, dot)), SHORE_FOAM)

# ---------------------------------------------------------------------------
# Ambiance jour/nuit (atmosphere + lighting), rendu canvas déterministe
# ---------------------------------------------------------------------------

## État d'ambiance dérivé de `atmosphere` et `lighting` (exposé pour tests).
func get_ambience_state() -> Dictionary:
	var atmo: Dictionary = {}
	var atmo_raw = map_data.get("atmosphere", {})
	if atmo_raw is Dictionary:
		atmo = atmo_raw
	var lighting: Dictionary = MapData.get_lighting_config(map_data)
	var tint := AMBIENCE_DEFAULT_TINT
	var tint_raw := str(atmo.get("tint", "")).strip_edges()
	if not tint_raw.is_empty() and Color.html_is_valid(tint_raw):
		tint = Color.html(tint_raw)
	var ambient := AMBIENCE_DEFAULT_AMBIENT
	var ambient_raw := str(lighting.get("ambient", "")).strip_edges()
	if not ambient_raw.is_empty() and Color.html_is_valid(ambient_raw):
		ambient = Color.html(ambient_raw)
	var sources: Array = []
	for source_variant in lighting.get("sources", []):
		if not source_variant is Dictionary:
			continue
		var source: Dictionary = source_variant
		if bool(source.get("hidden", false)):
			continue
		sources.append(source)
	return {
		"atmosphere_enabled": bool(atmo.get("enabled", false)),
		"tint": tint,
		"opacity": clampf(float(atmo.get("opacity", 0.0)), 0.0, 0.85),
		"vignette": clampf(float(atmo.get("vignette", 0.0)), 0.0, 1.0),
		"night": bool(lighting.get("nightMode", false)),
		"night_ambient": clampf(float(lighting.get("nightAmbient", 0.22)), 0.02, 1.0),
		"ambient": ambient,
		"sources": sources,
	}

## Ambiance active seulement en rendu pixel (historique `pixelArt:false` intact).
func ambience_active() -> bool:
	if not _pixel_active:
		return false
	var state := get_ambience_state()
	return bool(state["atmosphere_enabled"]) or bool(state["night"])

func _draw_pixel_ambience(w: int, h: int, cs: int) -> void:
	var state := get_ambience_state()
	var map_rect := Rect2(pan_offset, Vector2(w * cs, h * cs))
	if bool(state["atmosphere_enabled"]):
		var tint: Color = state["tint"]
		tint.a = float(state["opacity"])
		draw_rect(map_rect, tint)
		if float(state["vignette"]) > 0.0:
			_draw_ambience_vignette(map_rect, float(state["vignette"]))
	if bool(state["night"]):
		var ambient: Color = state["ambient"]
		var dark_alpha := clampf(1.0 - float(state["night_ambient"]), 0.0, 0.88)
		draw_rect(map_rect, Color(ambient.r, ambient.g, ambient.b, dark_alpha))
		_draw_ambience_halos(state, cs)
		_draw_ambience_vignette(map_rect, maxf(0.25, float(state["vignette"])))

## Halos lumineux doux autour des sources de lumière (cercles dégradés, sans
## texture ni animation ; intensité par source). Plusieurs cercles concentriques
## très transparents pour éviter les anneaux durs.
func _draw_ambience_halos(state: Dictionary, cs: int) -> void:
	var cell := float(cs)
	for source_variant in state["sources"]:
		var source: Dictionary = source_variant
		var center := pan_offset + Vector2(
			float(source.get("x", 0.0)) * cell,
			float(source.get("y", 0.0)) * cell
		)
		var radius_cells := maxf(0.5, float(source.get("radius", 3.0)))
		var intensity := clampf(float(source.get("intensity", 1.0)), 0.0, 3.0)
		if intensity <= 0.0:
			continue
		var light := AMBIENCE_DEFAULT_LIGHT
		var light_raw := str(source.get("color", "")).strip_edges()
		if not light_raw.is_empty() and Color.html_is_valid(light_raw):
			light = Color.html(light_raw)
		# 8 halos du plus large au plus petit : dégradé doux sans anneaux visibles.
		var max_radius := radius_cells * cell
		for layer in range(8):
			var t := 1.0 - float(layer) / 8.0
			var radius := max_radius * t
			var alpha := (0.026 + 0.020 * (1.0 - t)) * intensity
			draw_circle(center, maxf(radius, 1.0), Color(light.r, light.g, light.b, minf(alpha, 0.12)))
		draw_circle(center, max_radius * 0.30, Color(light.r, light.g, light.b, minf(0.14 * intensity, 0.4)))

## Vignettage d'ambiance : 3 bandes alpha par côté, déterministe.
func _draw_ambience_vignette(map_rect: Rect2, strength: float) -> void:
	var depth := minf(map_rect.size.x, map_rect.size.y) * 0.16
	var base_alpha := clampf(strength, 0.0, 1.0) * 0.16
	for i in range(3):
		var d := depth * (1.0 - 0.26 * float(i))
		var alpha := base_alpha * (1.0 - 0.24 * float(i))
		var col := Color(0.01, 0.01, 0.03, alpha)
		draw_rect(Rect2(map_rect.position, Vector2(map_rect.size.x, d)), col)
		draw_rect(Rect2(Vector2(map_rect.position.x, map_rect.end.y - d), Vector2(map_rect.size.x, d)), col)
		draw_rect(Rect2(map_rect.position, Vector2(d, map_rect.size.y)), col)
		draw_rect(Rect2(Vector2(map_rect.end.x - d, map_rect.position.y), Vector2(d, map_rect.size.y)), col)

# ---------------------------------------------------------------------------
# Ligne de vue (LOS) : voile « souvenir » + portes ouvrables
# ---------------------------------------------------------------------------

## Voile sombre sur le déjà-vu qui n'est plus éclairé. Dessiné au-dessus des
## acteurs (la mémoire assombrit aussi PNJ/décors) ; motif déterministe, aucune
## animation. Les cases jamais vues restent couvertes par la brume.
func _draw_los_memory(w: int, h: int, cs: int, explored_set: Dictionary) -> void:
	var visible := _visible_now_set()
	for y in range(h):
		for x in range(w):
			var key := _cell_key(x, y)
			if visible.has(key):
				continue
			if fog_enabled and not explored_set.has(key):
				continue
			var rect := Rect2(pan_offset + Vector2(x * cs, y * cs), Vector2(cs, cs))
			draw_rect(rect, LOS_MEMORY_VEIL)
			_draw_los_memory_edges(rect, x, y, visible)

## Lisière adoucie du voile : 2 bandes dégradées sur la case encore visible.
func _draw_los_memory_edges(rect: Rect2, x: int, y: int, visible: Dictionary) -> void:
	var cell := float(get_cell_size())
	var depth := maxf(2.0, floor(cell * 0.16))
	var sides := [
		[Vector2i(1, 0), Rect2(rect.end.x, rect.position.y, depth, rect.size.y)],
		[Vector2i(-1, 0), Rect2(rect.position.x - depth, rect.position.y, depth, rect.size.y)],
		[Vector2i(0, 1), Rect2(rect.position.x, rect.end.y, rect.size.x, depth)],
		[Vector2i(0, -1), Rect2(rect.position.x, rect.position.y - depth, rect.size.x, depth)],
	]
	for side in sides:
		var dir: Vector2i = side[0]
		if not visible.has(_cell_key(x + dir.x, y + dir.y)):
			continue
		var strip: Rect2 = side[1]
		for i in range(2):
			var inset := float(i) * depth * 0.5
			var a := LOS_MEMORY_VEIL.a * (0.55 - 0.22 * float(i))
			draw_rect(
				Rect2(strip.position + Vector2(inset, inset), strip.size - Vector2(inset, inset) * 2.0),
				Color(LOS_MEMORY_VEIL.r, LOS_MEMORY_VEIL.g, LOS_MEMORY_VEIL.b, a)
			)

## Portes de `walls` (isDoor) : acteurs triés Y, dessinées en sprite pixel.
func _collect_door_actors(actors: Array, w: int, h: int, cs: int, explored_set: Dictionary) -> void:
	if not _pixel_active:
		return
	var walls = map_data.get("walls", [])
	if not walls is Array:
		return
	for wall_variant in walls:
		if not wall_variant is Dictionary:
			continue
		var wall: Dictionary = wall_variant
		if not bool(wall.get("isDoor", false)) or bool(wall.get("hidden", false)):
			continue
		var wx := int(floor(float(wall.get("x", 0.0))))
		var wy := int(floor(float(wall.get("y", 0.0))))
		if wx < 0 or wy < 0 or wx >= w or wy >= h:
			continue
		if fog_enabled and not explored_set.has(_cell_key(wx, wy)):
			continue
		var baseline := pan_offset.y + (float(wall.get("y", 0.0)) + 0.5) * float(cs)
		actors.append({ "baseline": baseline, "type": "door", "data": wall })

## Fermée = sprite plein ; ouverte = sprite atténué et légèrement coulissé.
func _draw_door(wall: Dictionary) -> void:
	var entry := SimplePropsScript.find_entry_by_id("porte_bois")
	if entry.is_empty():
		return
	var cell := get_cell_size()
	var cs := float(cell)
	var is_open := _door_is_open(wall)
	var anchor := pan_offset + Vector2(float(wall.get("x", 0.0)) * cs, (float(wall.get("y", 0.0)) + 0.5) * cs)
	var display: Dictionary = wall.get("display", {}) if wall.get("display") is Dictionary else {}
	var angle := deg_to_rad(float(display.get("rotation", 0.0)))
	var slide := Vector2(cos(angle), sin(angle)) * cs * (0.30 if is_open else 0.0)
	if not is_open:
		_draw_ground_shadow(anchor, float(cell) * 0.24)
	var modulate := Color(1, 1, 1, 0.45) if is_open else Color.WHITE
	SimplePropsScript.draw_prop(self, entry, anchor + slide, cell, 0, modulate)


func _is_flat_prop(prop: Dictionary) -> bool:
	if prop.has("standing") and not bool(prop.get("standing")):
		return true
	var display = prop.get("display", {})
	if display is Dictionary:
		var category := str((display as Dictionary).get("category", "")).strip_edges().to_lower()
		if category in ["ground", "flat", "decal", "sol"]:
			return true
	return false

func _prop_grid_pos(prop: Dictionary) -> Vector2:
	var px := float(prop.get("x", 0.0))
	var py := float(prop.get("y", 0.0))
	if not _prop_dragging.is_empty() and str(prop.get("id", "")) == str(_prop_dragging.get("id", "")) \
			and _prop_drag_pos.x >= 0.0:
		px = _prop_drag_pos.x
		py = _prop_drag_pos.y
	return Vector2(px, py)

func _prop_rect(prop: Dictionary) -> Rect2:
	var cs := float(get_cell_size())
	var grid_pos := _prop_grid_pos(prop)
	var pw := maxf(0.25, float(prop.get("w", 1.0)))
	var ph := maxf(0.25, float(prop.get("h", 1.0)))
	return Rect2(pan_offset + Vector2((grid_pos.x - pw * 0.5) * cs, (grid_pos.y - ph * 0.5) * cs), Vector2(pw * cs, ph * cs))

## Entrée pixel du manifeste de décors ({} si pas de correspondance / mode historique).
func _prop_pixel_entry(prop: Dictionary) -> Dictionary:
	if not _pixel_active:
		return {}
	return SimplePropsScript.find_entry_for(str(prop.get("asset", "")), str(prop.get("label", "")))

## Ancre bas-centre de l'empreinte du décor pixel, en pixels écran.
func _prop_pixel_anchor(prop: Dictionary, entry: Dictionary) -> Vector2:
	var cs := float(get_cell_size())
	var grid_pos := _prop_grid_pos(prop)
	var cells: Vector2 = entry.get("cells", Vector2(1, 1))
	return pan_offset + Vector2(grid_pos.x * cs, (grid_pos.y + cells.y * 0.5) * cs)

func _prop_opacity(prop: Dictionary) -> float:
	var display = prop.get("display", {})
	if display is Dictionary:
		return float((display as Dictionary).get("opacity", 1.0))
	return 1.0

func _draw_prop(prop: Dictionary, with_shadow: bool = false) -> bool:
	# Substitution pixel-art prioritaire quand le manifeste fournit un match.
	if _pixel_active:
		var entry := _prop_pixel_entry(prop)
		if not entry.is_empty():
			var cell := get_cell_size()
			var anchor := _prop_pixel_anchor(prop, entry)
			var radius := SimplePropsScript.shadow_radius(entry, cell)
			if with_shadow and radius > 0.0:
				_draw_ground_shadow(anchor, radius)
			var grid_pos := _prop_grid_pos(prop)
			var stable_id := str(prop.get("id", "")) + "|" + str(prop.get("asset", ""))
			var variant := SimplePropsScript.variant_index_for(entry, stable_id, grid_pos.x, grid_pos.y)
			if SimplePropsScript.draw_prop(self, entry, anchor, cell, variant):
				return true
	var tex: Texture2D = AssetLibraryScript.load_texture(str(prop.get("asset", "")))
	if tex == null:
		return false
	var rect := _prop_rect(prop)
	if with_shadow:
		_draw_ground_shadow(Vector2(rect.get_center().x, rect.end.y), maxf(rect.size.x, rect.size.y) * 0.22)
	draw_texture_rect(tex, rect, false, Color(1, 1, 1, _prop_opacity(prop)))
	return true

func _draw_flat_props() -> void:
	for prop_variant in map_data.get("props", []):
		if not prop_variant is Dictionary:
			continue
		var prop: Dictionary = prop_variant
		if bool(prop.get("hidden", false)):
			continue
		if suppressed_props.has(str(prop.get("id", ""))):
			continue
		if not _is_flat_prop(prop):
			continue
		_draw_prop(prop, false)

func _draw_ground_shadow(center: Vector2, radius: float) -> void:
	if radius <= 0.5:
		return
	draw_set_transform(center, 0.0, Vector2(1.0, 0.45))
	for i in range(3):
		var r := radius * (1.0 - 0.22 * float(i))
		draw_circle(Vector2.ZERO, maxf(r, 0.5), Color(0.05, 0.04, 0.07, 0.15))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## Un décor `porte_bois` posé à l'emplacement d'une porte `walls` ferait double
## emploi avec le sprite de porte du moteur : on le saute.
func _prop_is_door_duplicate(prop: Dictionary) -> bool:
	if not _pixel_active:
		return false
	var entry := _prop_pixel_entry(prop)
	if entry.is_empty() or str(entry.get("id", "")) != "porte_bois":
		return false
	var walls = map_data.get("walls", [])
	if not walls is Array:
		return false
	var pos := _prop_grid_pos(prop)
	for wall_variant in walls:
		if not wall_variant is Dictionary:
			continue
		var wall: Dictionary = wall_variant
		if not bool(wall.get("isDoor", false)):
			continue
		var door_pos := Vector2(float(wall.get("x", 0.0)), float(wall.get("y", 0.0)))
		if pos.distance_to(door_pos) <= 1.4:
			return true
	return false

func _draw_pixel_actors(w: int, h: int, cs: int, explored_set: Dictionary, cluster_info: Dictionary) -> void:
	var actors: Array = []
	var los_on := is_los_active()
	var visible_set := _visible_now_set() if los_on else {}
	for prop_variant in map_data.get("props", []):
		if not prop_variant is Dictionary:
			continue
		var prop: Dictionary = prop_variant
		if bool(prop.get("hidden", false)):
			continue
		if suppressed_props.has(str(prop.get("id", ""))):
			continue
		if _is_flat_prop(prop):
			continue
		if _prop_is_door_duplicate(prop):
			continue
		if fog_enabled and not _prop_visible_under_fog(prop, explored_set):
			continue
		var prop_rect := _prop_rect(prop)
		var baseline := prop_rect.end.y
		var pixel_entry := _prop_pixel_entry(prop)
		if not pixel_entry.is_empty():
			baseline = _prop_pixel_anchor(prop, pixel_entry).y
		actors.append({ "baseline": baseline, "type": "prop", "data": prop })
	# Portes : acteurs debout triés Y comme les tokens.
	_collect_door_actors(actors, w, h, cs, explored_set)

	for y in range(h):
		for x in range(w):
			if fog_enabled and not explored_set.has(_cell_key(x, y)):
				continue
			var rect := Rect2(pan_offset + Vector2(x * cs, y * cs), Vector2(cs, cs))
			# LOS : une case « souvenir » ne montre ni repères ni PNJ non-membres.
			var memory_cell := los_on and not visible_set.has(_cell_key(x, y))
			var static_mk: Dictionary = _static_marker_at(x, y)
			var link: Dictionary = MapData.get_location_link_at(map_data, x, y) if nav_context.is_empty() and MapData.is_world_map(map_data) else {}
			var token: Dictionary = _token_at(x, y)
			var show_link := _should_show_location_link(x, y)
			var show_marker := static_mk.is_empty() or _should_show_static_marker(static_mk)
			if show_marker and not static_mk.is_empty() and _marker_replaced_by_token(static_mk):
				show_marker = false
			var baseline := rect.end.y
			var info: Dictionary = cluster_info.get(_marker_key(x, y), {})
			if not info.is_empty() and info.get("cluster_rect", null) is Rect2:
				baseline = (info["cluster_rect"] as Rect2).end.y
			if memory_cell:
				if not token.is_empty() and str(token.get("kind", "")) == "member":
					actors.append({ "baseline": rect.end.y, "type": "token", "rect": rect, "token": token })
				continue
			if show_link and token.is_empty() and not _is_suppressed_link(x, y):
				actors.append({ "baseline": baseline, "type": "link", "rect": rect })
			elif show_marker and static_mk and token.is_empty() and not _is_suppressed_marker(x, y):
				actors.append({ "baseline": baseline, "type": "marker", "rect": rect, "marker": static_mk, "key": _marker_key(x, y) })
			if not token.is_empty():
				actors.append({ "baseline": rect.end.y, "type": "token", "rect": rect, "token": token })

	actors.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("baseline", 0.0)) < float(b.get("baseline", 0.0))
	)
	for actor_variant in actors:
		var actor: Dictionary = actor_variant
		match str(actor.get("type", "")):
			"prop":
				_draw_prop(actor.get("data", {}), true)
			"door":
				_draw_door(actor.get("data", {}))
			"link":
				_draw_marker_sprite(actor.get("rect", Rect2()), "exit", "", "")
			"marker":
				_draw_static_marker(actor.get("marker", {}), str(actor.get("key", "")), actor.get("rect", Rect2()), cs, cluster_info)
			"token":
				var token: Dictionary = actor.get("token", {})
				var token_rect: Rect2 = actor.get("rect", Rect2())
				_draw_token(token_rect, token, cs)
				if _is_selected_token(token):
					draw_rect(token_rect.grow(-1), ThemeColors.GOLD, false, 2.0)
					_draw_nameplate(token_rect, str(token.get("label", token.get("name", ""))))


func _draw_props(explored_set: Dictionary = {}) -> void:
	for prop_variant in map_data.get("props", []):
		if not prop_variant is Dictionary:
			continue
		var prop: Dictionary = prop_variant
		if bool(prop.get("hidden", false)):
			continue
		if suppressed_props.has(str(prop.get("id", ""))):
			continue
		if fog_enabled and not _prop_visible_under_fog(prop, explored_set):
			continue
		_draw_prop(prop, false)

## Sous brouillard, un décor n'apparaît que si la case de son centre a été
## révélée : sinon le bâtiment trahirait une zone jamais explorée.
func _prop_visible_under_fog(prop: Dictionary, explored_set: Dictionary) -> bool:
	if not fog_enabled:
		return true
	var px := int(floor(float(prop.get("x", 0.0))))
	var py := int(floor(float(prop.get("y", 0.0))))
	return explored_set.has(_cell_key(px, py))

func _draw_areas() -> void:
	var cs := float(get_cell_size())
	for area_variant in map_data.get("areas", []):
		if not area_variant is Dictionary:
			continue
		var area: Dictionary = area_variant
		if bool(area.get("hidden", false)):
			continue
		var aid := str(area.get("id", ""))
		if suppressed_areas.has(aid):
			continue
		var hovered := aid == _hovered_area_id and not aid.is_empty()
		if not always_show_areas and not hovered:
			continue
		var rect := _area_bbox_screen(area, cs)
		if rect.size.x <= 0.0 or rect.size.y <= 0.0:
			continue
		var fill := Color(0.2, 0.45, 0.7, 0.10)
		if str(area.get("category", "")) == "exit":
			fill = Color(0.55, 0.42, 0.22, 0.08)
		elif not str(area.get("targetMapId", "")).is_empty():
			fill = Color(0.78, 0.62, 0.18, 0.12)
		if hovered:
			fill.a = 0.22
		elif not always_show_areas:
			continue
		var outline := Color(fill.r, fill.g, fill.b, 0.85 if hovered else 0.35)
		var outline_width := 2.0 if hovered else 1.0
		var shape := str(area.get("shape", "rect"))
		if shape == "circle":
			var center := rect.get_center()
			var radius := maxf(rect.size.x, rect.size.y) * 0.5
			draw_circle(center, radius, fill)
			draw_arc(center, radius, 0.0, TAU, 48, outline, outline_width)
		elif shape == "polygon":
			var points := _area_polygon_screen(area, cs)
			if points.size() >= 3:
				draw_colored_polygon(points, fill)
				var loop := points.duplicate()
				loop.append(points[0])
				draw_polyline(loop, outline, outline_width)
			else:
				# Moins de 3 points : repli rect (même règle que get_area_at).
				draw_rect(rect, fill)
				draw_rect(rect, outline, false, outline_width)
		else:
			draw_rect(rect, fill)
			draw_rect(rect, outline, false, outline_width)
		# Badge d'interaction : visible même sans survol (lieu cliquable).
		if MapData.area_interaction_active(area):
			_draw_area_badge(area, rect, cs)
		if hovered:
			var label := str(area.get("label", "")).strip_edges()
			if not label.is_empty():
				var font := ThemeDB.fallback_font
				var fs := 13
				var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
				var box := Rect2(rect.get_center() - Vector2(tw.x * 0.5 + 8.0, rect.size.y * 0.5 + tw.y + 10.0), tw + Vector2(16, 10))
				draw_rect(box.grow(1.0), Color(0.18, 0.14, 0.10, 0.88), true)
				draw_rect(box, Color(0.96, 0.92, 0.80, 0.96), true)
				draw_string(font, Vector2(box.position.x + 8.0, box.position.y + tw.y + 2.0),
					label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.16, 0.12, 0.08))

## Emprise écran d'un lieu : x/y = centre de la bbox, w/h = taille en cases.
func _area_bbox_screen(area: Dictionary, cs: float) -> Rect2:
	var ax := float(area.get("x", 0.0))
	var ay := float(area.get("y", 0.0))
	var aw := maxf(0.5, float(area.get("w", 2.0)))
	var ah := maxf(0.5, float(area.get("h", 2.0)))
	return Rect2(
		pan_offset + Vector2((ax - aw * 0.5) * cs, (ay - ah * 0.5) * cs),
		Vector2(aw * cs, ah * cs)
	)

## Sommets écran d'un lieu polygone (`points` en coordonnées continues de grille).
func _area_polygon_screen(area: Dictionary, cs: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	var raw = area.get("points", [])
	if not raw is Array:
		return points
	for value in raw:
		var point := Vector2.ZERO
		if value is Dictionary:
			point = Vector2(float(value.get("x", 0.0)), float(value.get("y", 0.0)))
		elif value is Vector2:
			point = value
		points.append(pan_offset + point * cs)
	return points

## Badge de lieu interactif : nom d'icône Lucide du socle UI (vide si inactif).
## message → message-square ; show_object → package ; roll → dice-5 ;
## reveal_fog → cloud ; autre effet → zap.
func area_badge_icon_name(area: Dictionary) -> String:
	var interaction := MapData.get_area_interaction(area)
	var type_id := str(interaction.get("type", "none"))
	if type_id == "message":
		return str(AREA_BADGE_ICONS["message"])
	if type_id == "effect":
		var effect_id := str(interaction.get("effect", ""))
		if AREA_BADGE_ICONS.has(effect_id):
			return str(AREA_BADGE_ICONS[effect_id])
		return str(AREA_BADGE_ICONS["effect"])
	return ""

## Texture du badge (chargée une seule fois, cache local chemin → Texture2D).
## Renvoie null si le socle d'icônes est absent : le badge retombe sur un glyphe.
func area_badge_texture(area: Dictionary) -> Texture2D:
	var icon_name := area_badge_icon_name(area)
	if icon_name.is_empty():
		return null
	var path := AREA_BADGE_ICON_DIR + icon_name + ".svg"
	if _area_badge_icon_cache.has(path):
		return _area_badge_icon_cache[path]
	var texture: Texture2D = null
	if ResourceLoader.exists(path):
		texture = load(path) as Texture2D
	_area_badge_icon_cache[path] = texture
	return texture

## Badge en haut à droite d'un lieu interactif : fond sombre + liseré or et
## icône Lucide teintée or/parchment (repli glyphe emoji si assets absents).
func _draw_area_badge(area: Dictionary, rect: Rect2, cs: float) -> void:
	var interaction := MapData.get_area_interaction(area)
	var icon_size := clampi(int(roundf(cs * 0.45)), 12, 20)
	var pad := 4.0
	var box_size := Vector2(float(icon_size) + pad * 2.0, float(icon_size) + pad * 2.0)
	var box_pos := Vector2(rect.end.x - box_size.x - 2.0, rect.position.y + 2.0)
	var box := Rect2(box_pos, box_size)
	draw_rect(box, Color(0.10, 0.08, 0.06, 0.72), true)
	draw_rect(box, Color(0.85, 0.70, 0.32, 0.55), false, 1.0)
	var texture := area_badge_texture(area)
	if texture != null:
		var icon_rect := Rect2(
			box_pos + (box_size - Vector2(icon_size, icon_size)) * 0.5,
			Vector2(icon_size, icon_size)
		)
		draw_texture_rect(texture, icon_rect, false, Color(1.0, 0.95, 0.82, 0.96))
		return
	# Repli sans le socle d'icônes : glyphe texte centré, aucun crash.
	var glyph := "💬" if str(interaction.get("type", "")) == "message" else "✨"
	var font := ThemeDB.fallback_font
	var font_size := clampi(icon_size, 10, 18)
	var text_size := font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	draw_string(font,
		box_pos + Vector2((box_size.x - text_size.x) * 0.5, (box_size.y + text_size.y) * 0.5 - 2.0),
		glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(1.0, 0.95, 0.82, 0.96))

# ---------------------------------------------------------------------------
# Zones et effets MJ (canvas pixel, éditeur + session simple)
# ---------------------------------------------------------------------------

## Centre d'une zone / d'un effet en pixels locaux. Convention de grille du
## document et de la session : le centre de la case x est x (comme la 3D).
func _zone_effect_center(elem: Dictionary, cs: float) -> Vector2:
	return pan_offset + Vector2(
		(float(elem.get("x", 0.0)) + 0.5) * cs,
		(float(elem.get("y", 0.0)) + 0.5) * cs
	)

## Cellule d'ancrage sous brouillard : une zone/effet n'apparaît que si sa
## case centrale a été révélée.
func _zone_effect_visible_under_fog(elem: Dictionary, explored_set: Dictionary) -> bool:
	if not fog_enabled:
		return true
	var cx := int(floor(float(elem.get("x", 0.0))))
	var cy := int(floor(float(elem.get("y", 0.0))))
	return explored_set.has(_cell_key(cx, cy))

func _zone_color(zone: Dictionary) -> Color:
	var hex := str(zone.get("color", "#c9a227")).strip_edges()
	if hex.is_empty() or not Color.html_is_valid(hex):
		return Color(0.79, 0.64, 0.15)
	var col := Color.html(hex)
	col.a = 1.0
	return col

## Zones au sol : sous les acteurs, translucides, bordure + libellé.
func _draw_zones(explored_set: Dictionary) -> void:
	var cs := float(get_cell_size())
	for zone_variant in zones:
		if not zone_variant is Dictionary:
			continue
		var zone: Dictionary = zone_variant
		if bool(zone.get("hidden", false)):
			continue
		if not _zone_effect_visible_under_fog(zone, explored_set):
			continue
		var color := _zone_color(zone)
		var center := _zone_effect_center(zone, cs)
		var radius := maxf(0.5, float(zone.get("radius", 1.5)))
		var shape := str(zone.get("shape", "circle"))
		var rect := Rect2()
		if shape == "rect":
			var zw := maxf(0.5, float(zone.get("w", zone.get("width", radius * 2.0))))
			var zh := maxf(0.5, float(zone.get("h", zone.get("height", radius * 2.0))))
			rect = Rect2(center - Vector2(zw, zh) * cs * 0.5, Vector2(zw, zh) * cs)
			draw_rect(rect, Color(color.r, color.g, color.b, 0.16))
			draw_rect(rect, Color(color.r, color.g, color.b, 0.72), false, maxf(1.0, cs * 0.08))
			# Repères de coin pixel (lisibilité sans texture).
			var mark := maxf(2.0, cs * 0.12)
			for corner in [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]:
				draw_rect(Rect2(corner - Vector2(mark, mark) * 0.5, Vector2(mark, mark)), Color(color.r, color.g, color.b, 0.9))
		else:
			var r := radius * cs
			rect = Rect2(center - Vector2(r, r), Vector2(r, r) * 2.0)
			draw_circle(center, r, Color(color.r, color.g, color.b, 0.14))
			draw_arc(center, r, 0.0, TAU, 40, Color(color.r, color.g, color.b, 0.72), maxf(1.0, cs * 0.08))
			# Pointillés intérieurs : disque lisible sans aplat lourd.
			draw_arc(center, r * 0.55, 0.0, TAU, 28, Color(color.r, color.g, color.b, 0.35), 1.0)
		var label := str(zone.get("label", "")).strip_edges()
		if not label.is_empty() and cs >= 16.0:
			_draw_zone_label(center + Vector2(0, -radius * cs - 4.0), label, color, cs)
		elif not label.is_empty():
			_draw_nameplate(rect, label)

func _draw_zone_label(anchor: Vector2, text: String, color: Color, cs: float) -> void:
	var font := ThemeDB.fallback_font
	var fs := maxi(10, int(cs * 0.30))
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var box := Rect2(anchor - Vector2(tw.x * 0.5 + 6.0, tw.y + 4.0), tw + Vector2(12.0, 8.0))
	draw_rect(box.grow(1.0), Color(0.08, 0.06, 0.05, 0.85), true)
	draw_rect(box, Color(color.r, color.g, color.b, 0.85), false, 1.0)
	draw_string(font, box.position + Vector2(6.0, tw.y + 1.0), text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.96, 0.92, 0.82))

## Effets au-dessus des acteurs : glyphe pixel pulsé + lueur ; à l'état
## déclenché, flash et anneau brefs.
func _draw_effects(explored_set: Dictionary) -> void:
	if effects.is_empty():
		return
	var cs := float(get_cell_size())
	var now := _pixel_now()
	for effect_variant in effects:
		if not effect_variant is Dictionary:
			continue
		var effect: Dictionary = effect_variant
		if bool(effect.get("hidden", false)):
			continue
		if not _zone_effect_visible_under_fog(effect, explored_set):
			continue
		var eid := str(effect.get("id", ""))
		var preset_id := str(effect.get("preset", effect.get("type", "fire")))
		var preset: Dictionary = EffectPresetsScript.get_preset(preset_id)
		var color: Color = preset.get("color", Color(1.0, 0.5, 0.1, 0.9))
		if effect.get("color") is String and Color.html_is_valid(str(effect.get("color"))):
			color = Color.html(str(effect.get("color")))
			color.a = 1.0
		var center := _zone_effect_center(effect, cs)
		var radius := maxf(0.25, float(effect.get("radius", 1.0))) * cs
		var pulse := 0.5 + 0.5 * sin(now * 3.0 + float(absi(eid.hash()) % 17))
		var flash_start := float(_effect_flash.get(eid, -1000.0))
		var since := now - flash_start
		var flashing := since >= 0.0 and since < 0.9
		var triggered := bool(effect.get("triggered", false))
		# Lueur de sol.
		var glow_alpha := 0.10 + 0.10 * pulse
		if triggered:
			glow_alpha += 0.12
		if flashing:
			glow_alpha += 0.30 * (1.0 - since / 0.9)
		draw_circle(center, radius * (0.85 + 0.12 * pulse), Color(color.r, color.g, color.b, clampf(glow_alpha, 0.0, 0.65)))
		# Glyphe pixel selon le preset.
		var glyph := radius * (0.55 + 0.08 * pulse)
		_draw_effect_glyph(preset_id, center, glyph, color)
		# Anneau + flash de déclenchement.
		if flashing:
			var t := since / 0.9
			draw_arc(center, radius * (0.7 + t * 1.1), 0.0, TAU, 40, Color(1, 1, 1, 0.85 * (1.0 - t)), maxf(1.5, cs * 0.10))
			draw_circle(center, radius * (1.0 - t) * 0.9, Color(1, 1, 0.92, 0.35 * (1.0 - t)))
		if triggered and not flashing:
			var ring := 0.5 + 0.5 * sin(now * 2.2)
			draw_arc(center, radius * (0.95 + 0.15 * ring), 0.0, TAU, 36, Color(color.r, color.g, color.b, 0.35 + 0.3 * ring), maxf(1.0, cs * 0.07))
		# Libellé du preset (petit, lisible en session comme en éditeur).
		var label := str(effect.get("label", preset.get("label", preset_id))).strip_edges()
		if cs >= 20.0 and not label.is_empty():
			_draw_nameplate(Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0), label)

## Glyphes pixel-art simples, sans emoji : flamme, volutes, éclats, pluie.
func _draw_effect_glyph(preset_id: String, center: Vector2, size: float, color: Color) -> void:
	var bright := Color(minf(color.r + 0.25, 1.0), minf(color.g + 0.2, 1.0), minf(color.b + 0.15, 1.0), 0.95)
	var dim := Color(color.r, color.g, color.b, 0.8)
	match preset_id:
		"fire":
			# Flamme : trois triangles empilés (corps, cœur, étincelle).
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(0, -size), center + Vector2(size * 0.55, size * 0.5),
				center + Vector2(-size * 0.55, size * 0.5),
			]), dim)
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(0, -size * 0.45), center + Vector2(size * 0.3, size * 0.45),
				center + Vector2(-size * 0.3, size * 0.45),
			]), bright)
			draw_rect(Rect2(center + Vector2(size * 0.2, -size * 0.9), Vector2(maxf(1.0, size * 0.14), maxf(1.0, size * 0.14))), bright)
		"smoke":
			for i in range(3):
				var offset := Vector2(sin(float(i) * 2.1) * size * 0.35, -size * 0.30 * float(i))
				draw_circle(center + offset, size * (0.5 - 0.09 * float(i)), Color(color.r, color.g, color.b, 0.30))
			draw_circle(center + Vector2(0, -size * 0.7), size * 0.22, Color(color.r, color.g, color.b, 0.5))
		"magic":
			# Éclat en losange + petites étoiles.
			var diamond := PackedVector2Array([
				center + Vector2(0, -size), center + Vector2(size * 0.5, 0),
				center + Vector2(0, size), center + Vector2(-size * 0.5, 0),
			])
			draw_colored_polygon(diamond, dim)
			draw_circle(center, size * 0.22, bright)
			for angle in [0.0, 2.0, 4.0]:
				var p := center + Vector2(cos(angle), sin(angle)) * size * 0.85
				draw_rect(Rect2(p - Vector2.ONE, Vector2(2, 2) * maxf(1.0, size * 0.10)), bright)
		"rain":
			for i in range(4):
				var x := center.x - size * 0.6 + float(i) * size * 0.38
				draw_line(Vector2(x, center.y - size * 0.8), Vector2(x - size * 0.12, center.y + size * 0.35), Color(color.r, color.g, color.b, 0.55), maxf(1.0, size * 0.10))
		_:
			draw_circle(center, size * 0.6, dim)
			draw_circle(center, size * 0.28, bright)

func _draw_notes() -> void:
	if not bool(overlay.get("show_notes", false)):
		return
	var cs := get_cell_size()
	for note_variant in map_data.get("notes", []):
		if not note_variant is Dictionary:
			continue
		var note: Dictionary = note_variant
		if bool(note.get("hidden", false)):
			continue
		var nx := int(round(float(note.get("x", 0))))
		var ny := int(round(float(note.get("y", 0))))
		var rect := cell_rect(nx, ny)
		draw_rect(rect.grow(-2), Color(0.85, 0.72, 0.25, 0.35))
		_draw_centered_text(rect, "📝", cs)

func _draw_overlay() -> void:
	if overlay.is_empty():
		return
	var cs := float(get_cell_size())
	for rect_variant in overlay.get("selected_rects", []):
		if not rect_variant is Dictionary:
			continue
		var info: Dictionary = rect_variant
		var rx := float(info.get("x", 0.0))
		var ry := float(info.get("y", 0.0))
		var rw := maxf(1.0, float(info.get("w", 1.0)))
		var rh := maxf(1.0, float(info.get("h", 1.0)))
		var rect := Rect2(pan_offset + Vector2((rx - rw * 0.5) * cs, (ry - rh * 0.5) * cs), Vector2(rw * cs, rh * cs))
		if bool(info.get("cell", false)):
			rect = cell_rect(int(round(rx)), int(round(ry)))
		draw_rect(rect, Color(0.9, 0.75, 0.2, 0.12))
		draw_rect(rect, ThemeColors.GOLD, false, 2.0)
	var preview = overlay.get("preview_rect", {})
	if preview is Dictionary and not preview.is_empty():
		var from_c: Vector2i = preview.get("from", Vector2i.ZERO)
		var to_c: Vector2i = preview.get("to", Vector2i.ZERO)
		var min_x := mini(from_c.x, to_c.x)
		var min_y := mini(from_c.y, to_c.y)
		var max_x := maxi(from_c.x, to_c.x)
		var max_y := maxi(from_c.y, to_c.y)
		var prect := cell_rect(min_x, min_y, float(max_x - min_x + 1), float(max_y - min_y + 1))
		draw_rect(prect, Color(0.3, 0.55, 0.85, 0.2))
		draw_rect(prect, Color(0.45, 0.7, 1.0, 0.9), false, 2.0)
	var measure = overlay.get("measure", {})
	if measure is Dictionary and not measure.is_empty():
		var a: Vector2i = measure.get("from", Vector2i(-1, -1))
		var b: Vector2i = measure.get("to", Vector2i(-1, -1))
		if a.x >= 0 and b.x >= 0:
			var p0 := pan_offset + Vector2((a.x + 0.5) * cs, (a.y + 0.5) * cs)
			var p1 := pan_offset + Vector2((b.x + 0.5) * cs, (b.y + 0.5) * cs)
			draw_line(p0, p1, ThemeColors.GOLD_LIGHT, 2.0)
			var dist := Vector2(b - a).length()
			var per_cell := float((map_data.get("measure", {}) as Dictionary).get("perCell", 1.5)) if map_data.get("measure") is Dictionary else 1.5
			var unit := str((map_data.get("measure", {}) as Dictionary).get("unit", "m")) if map_data.get("measure") is Dictionary else "m"
			var text := "%.1f cases · %.1f %s" % [dist, dist * per_cell, unit]
			draw_string(ThemeDB.fallback_font, (p0 + p1) * 0.5 + Vector2(6, -6), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ThemeColors.GOLD_LIGHT)
	var hover = overlay.get("hover_cell", Vector2i(-1, -1))
	if hover is Vector2i and hover.x >= 0:
		draw_rect(cell_rect(hover.x, hover.y), Color(1, 1, 1, 0.12))
	# Aperçu de tracé polygone (éditeur) : points + segments ouverts.
	var polygon_preview = overlay.get("polygon_preview", [])
	if polygon_preview is Array and not (polygon_preview as Array).is_empty():
		var preview_points := PackedVector2Array()
		for value in polygon_preview:
			var point := Vector2.ZERO
			if value is Dictionary:
				point = Vector2(float(value.get("x", 0.0)), float(value.get("y", 0.0)))
			elif value is Vector2:
				point = value
			preview_points.append(pan_offset + point * cs)
		if preview_points.size() >= 2:
			draw_polyline(preview_points, Color(0.45, 0.7, 1.0, 0.9), 2.0)
		var dot := maxf(2.0, cs * 0.1)
		for point in preview_points:
			draw_circle(point, dot, Color(0.95, 0.82, 0.35, 0.95))

func _build_marker_cluster_info(w: int, h: int, cs: int) -> Dictionary:
	var cell_info: Dictionary = {}
	var marker_types: Dictionary = {}
	for mk in map_data.get("markers", []):
		if not _should_show_static_marker(mk):
			continue
		marker_types[_marker_key(int(mk.get("x", 0)), int(mk.get("y", 0)))] = str(mk.get("type", ""))

	var visited: Dictionary = {}
	for mk in map_data.get("markers", []):
		if not _should_show_static_marker(mk):
			continue
		var mx: int = int(mk.get("x", 0))
		var my: int = int(mk.get("y", 0))
		var start_key := _marker_key(mx, my)
		if visited.has(start_key):
			continue
		var mtype: String = str(mk.get("type", ""))
		if not MapData.is_mergeable_marker(mtype):
			continue

		var cluster: Array = _collect_marker_cluster(mx, my, mtype, marker_types, visited)
		if cluster.size() < 2:
			continue

		var min_x := w
		var min_y := h
		var max_x := 0
		var max_y := 0
		for cell in cluster:
			min_x = mini(min_x, cell.x)
			min_y = mini(min_y, cell.y)
			max_x = maxi(max_x, cell.x)
			max_y = maxi(max_y, cell.y)

		var cluster_rect := Rect2(
			pan_offset + Vector2(min_x * cs, min_y * cs),
			Vector2((max_x - min_x + 1) * cs, (max_y - min_y + 1) * cs)
		)
		var anchor := Vector2i(min_x, min_y)
		for cell in cluster:
			cell_info[_marker_key(cell.x, cell.y)] = {
				"cluster_size": cluster.size(),
				"is_anchor": cell.x == anchor.x and cell.y == anchor.y,
				"cluster_rect": cluster_rect,
				"marker_type": mtype,
			}
	return cell_info

func _draw_marker_cluster_backgrounds(cluster_info: Dictionary) -> void:
	var drawn: Dictionary = {}
	for key in cluster_info:
		var info: Dictionary = cluster_info[key]
		if not info.get("is_anchor", false):
			continue
		var rect: Rect2 = info.get("cluster_rect", Rect2())
		var rect_key := "%f,%f,%f,%f" % [rect.position.x, rect.position.y, rect.size.x, rect.size.y]
		if drawn.has(rect_key):
			continue
		drawn[rect_key] = true
		var mtype: String = info.get("marker_type", "")
		var fill := Color(0.24, 0.2, 0.14, 0.42)
		match mtype:
			"city", "capital":
				fill = Color(0.35, 0.3, 0.18, 0.48)
			"camp":
				fill = Color(0.28, 0.32, 0.2, 0.45)
			"ruin", "dungeon":
				fill = Color(0.22, 0.2, 0.24, 0.48)
		draw_rect(rect, fill)
		draw_rect(rect, Color(0.78, 0.66, 0.34, 0.75), false, maxf(1.0, rect.size.y * 0.06))

func _draw_static_marker(mk: Dictionary, key: String, rect: Rect2, cs: int, cluster_info: Dictionary) -> void:
	var mtype: String = str(mk.get("type", ""))
	var info: Dictionary = cluster_info.get(key, {})
	if not info.is_empty() and str(info.get("marker_type", "")) != mtype:
		info = {}

	if info.is_empty() or int(info.get("cluster_size", 0)) < 2:
		_draw_marker_sprite(rect, mtype, str(mk.get("role", "")), str(mk.get("label", "")))
		return
	var cluster_rect: Rect2 = info.get("cluster_rect", rect)
	if info.get("is_anchor", false):
		_draw_marker_sprite(cluster_rect, mtype, str(mk.get("role", "")), str(mk.get("label", "")))

func _marker_key(x: int, y: int) -> String:
	return "%d,%d" % [x, y]

func _revealed_marker_set() -> Dictionary:
	var result := {}
	for key in revealed_markers:
		result[str(key)] = true
	return result

func _revealed_link_set() -> Dictionary:
	var result := {}
	for key in revealed_links:
		result[str(key)] = true
	return result

func _should_show_static_marker(static_mk: Dictionary) -> bool:
	if static_mk.is_empty():
		return false
	var mk_type: String = str(static_mk.get("type", ""))
	var mx: int = int(static_mk.get("x", 0))
	var my: int = int(static_mk.get("y", 0))
	if _is_suppressed_marker(mx, my):
		return false
	if not MapData.is_investigation_hidden_marker(mk_type, map_data, quest_format):
		return true
	return _revealed_marker_set().has(_marker_key(mx, my))

func _should_show_location_link(x: int, y: int) -> bool:
	if _is_suppressed_link(x, y):
		return false
	var link: Dictionary = MapData.get_location_link_at(map_data, x, y)
	if link.is_empty() or not link.has("targetMapId"):
		return false
	if not MapData.is_investigation_hidden_link(map_data, quest_format):
		return true
	return _revealed_link_set().has(_marker_key(x, y))

func _draw_emoji_in_rect(rect: Rect2, text: String, font_size: int) -> void:
	var font := ThemeDB.fallback_font
	var pos := rect.position + Vector2(
		(rect.size.x - font_size) * 0.5,
		(rect.size.y + font_size) * 0.5 - font_size * 0.2
	)
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x, font_size)

func _collect_marker_cluster(x: int, y: int, marker_type: String, marker_types: Dictionary, visited: Dictionary) -> Array:
	var cluster: Array = []
	var stack: Array = [Vector2i(x, y)]
	while not stack.is_empty():
		var cell: Vector2i = stack.pop_back()
		var key := "%d,%d" % [cell.x, cell.y]
		if visited.has(key):
			continue
		if marker_types.get(key, "") != marker_type:
			continue
		visited[key] = true
		cluster.append(cell)
		for offset in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			stack.append(cell + offset)
	return cluster

func _draw_centered_text(rect: Rect2, text: String, cs: int, y_ratio: float = 0.7) -> void:
	var font := ThemeDB.fallback_font
	var fs := maxi(10, int(cs * 0.55))
	draw_string(font, rect.position + Vector2(cs * 0.15, cs * y_ratio), text, HORIZONTAL_ALIGNMENT_LEFT, cs, fs)

func _draw_ground_tile(rect: Rect2, tile_id: String) -> void:
	var fill := MapData.get_tile_color(map_data, tile_id)
	# Toujours peindre la couleur de case d'abord : les textures Gemini
	# détourées ont de l'alpha et laisseraient voir le fond sombre de l'UI.
	draw_rect(rect, fill)
	var tex := _load_sprite(MapData.get_tile_texture_path(tile_id))
	if tex != null:
		draw_texture_rect(tex, rect, false)
	draw_rect(rect, Color(0, 0, 0, 0.08), false, 1.0)

func _load_sprite(path: String) -> Texture2D:
	var key := path.strip_edges()
	if key.is_empty():
		return null
	if _sprite_cache.has(key):
		return _sprite_cache[key]
	if not MapData.is_usable_sprite(key):
		_sprite_cache[key] = null
		return null
	var tex: Texture2D = AssetLibraryScript.load_texture(key)
	_sprite_cache[key] = tex
	return tex

func _draw_sprite_fitted(rect: Rect2, tex: Texture2D) -> void:
	if tex == null or rect.size.x <= 1.0 or rect.size.y <= 1.0:
		return
	var tw := float(tex.get_width())
	var th := float(tex.get_height())
	var scale := minf(rect.size.x / maxf(tw, 1.0), rect.size.y / maxf(th, 1.0))
	var size := Vector2(tw, th) * scale
	var dest := Rect2(rect.get_center() - size * 0.5, size)
	draw_texture_rect(tex, dest, false)

## Identifiant de décor pixel associé à un type de marqueur ("" = aucun).
## Tolérant : si le décor dédié manque encore au manifeste, repli documenté.
func marker_pixel_prop_id(marker_type: String) -> String:
	var key := marker_type.strip_edges().to_lower()
	if key == "link":
		key = "exit"
	var prop_id := str(PIXEL_MARKER_PROPS.get(key, ""))
	if prop_id.is_empty():
		return ""
	if SimplePropsScript.find_entry_by_id(prop_id).is_empty() and PIXEL_MARKER_FALLBACKS.has(key):
		prop_id = str(PIXEL_MARKER_FALLBACKS[key])
	return prop_id

## Entrée pixel d'un marqueur ({} en mode historique ou décor introuvable).
func marker_pixel_entry(marker_type: String) -> Dictionary:
	if not _pixel_active:
		return {}
	var prop_id := marker_pixel_prop_id(marker_type)
	if prop_id.is_empty():
		return {}
	return SimplePropsScript.find_entry_by_id(prop_id)

## Largeur maximale (cases) d'un marqueur « bâtiment » ; 0 = aucune limite.
func marker_pixel_max_width_cells(marker_type: String) -> float:
	return float(MARKER_MAX_WIDTH_CELLS.get(marker_type.strip_edges().to_lower(), 0.0))

## Largeur réellement dessinée d'un marqueur, en cases (0 si aucun sprite).
func marker_pixel_draw_width_cells(marker_type: String) -> float:
	var entry := marker_pixel_entry(marker_type)
	if entry.is_empty():
		return 0.0
	var cells: Vector2 = entry.get("cells", Vector2(1, 1))
	var cap := marker_pixel_max_width_cells(marker_type)
	if cap > 0.0:
		return minf(cells.x, cap)
	return cells.x

## Dessine un marqueur comme décor pixel (ombre + variante déterministe).
func _draw_marker_pixel_visual(anchor: Vector2, marker_type: String, entry: Dictionary) -> bool:
	var cell := get_cell_size()
	var radius := SimplePropsScript.shadow_radius(entry, cell)
	if radius > 0.0:
		_draw_ground_shadow(anchor, radius)
	var stable_id := "marker:" + marker_type.strip_edges().to_lower()
	var variant := SimplePropsScript.variant_index_for(
		entry, stable_id,
		anchor.x / maxf(float(cell), 1.0), anchor.y / maxf(float(cell), 1.0)
	)
	var max_cells := marker_pixel_max_width_cells(marker_type)
	return SimplePropsScript.draw_prop(self, entry, anchor, cell, variant, Color.WHITE, max_cells)

## Porte `walls` la plus proche du centre d'un rect écran (grille), ou {}.
func _door_near_rect(rect: Rect2) -> Dictionary:
	var walls = map_data.get("walls", [])
	if not walls is Array:
		return {}
	var cs := float(get_cell_size())
	if cs <= 0.0:
		return {}
	var grid_pos := (rect.get_center() - pan_offset) / cs
	return MapVision.door_near(map_data, grid_pos, 1.5)

func _draw_marker_sprite(rect: Rect2, marker_type: String, role: String, label: String) -> void:
	# Une sortie déjà matérialisée par une porte `walls` ne double pas le sprite
	# (uniquement en rendu pixel : en historique la porte n'est pas dessinée).
	if _pixel_active and marker_type.strip_edges().to_lower() in ["exit", "link"] and not _door_near_rect(rect).is_empty():
		return
	var feet := Vector2(rect.get_center().x, rect.end.y)
	if _pixel_active:
		# PNJ : feuille chibi (rôle + label), sinon chibi générique.
		if marker_type.strip_edges().to_lower() == "npc":
			var cell := get_cell_size()
			_draw_ground_shadow(feet, float(cell) * 0.32)
			if SimpleCharactersScript.has_sprite(role, label):
				if SimpleCharactersScript.draw_character(self, feet, cell, role, label, _pixel_now()):
					return
			if SimpleCharactersScript.draw_default_character(self, feet, cell, _pixel_now()):
				return
		# Autres types : décor pixel dédié (même tri Y / ombre que les props).
		var entry := marker_pixel_entry(marker_type)
		if not entry.is_empty() and _draw_marker_pixel_visual(feet, marker_type, entry):
			return
	var path := MapData.get_marker_sprite_path(marker_type)
	if path.is_empty() and (marker_type == "npc" or not role.is_empty()):
		path = MapData.get_character_sprite_path(role, label)
	var tex := _load_sprite(path)
	if tex != null:
		_draw_sprite_fitted(rect.grow(-1), tex)
		return
	_draw_quiet_pin(rect, marker_type)

func _draw_quiet_pin(rect: Rect2, marker_type: String) -> void:
	var color := Color(0.72, 0.58, 0.28, 0.85)
	match marker_type:
		"danger":
			color = Color(0.72, 0.38, 0.22, 0.8)
		"treasure":
			color = Color(0.82, 0.68, 0.28, 0.85)
		"exit":
			color = Color(0.48, 0.36, 0.22, 0.55)
		"poi":
			color = Color(0.55, 0.62, 0.72, 0.75)
	var r := mini(rect.size.x, rect.size.y) * 0.16
	draw_circle(rect.get_center(), r, color)

func _draw_nameplate(rect: Rect2, text: String) -> void:
	var label := text.strip_edges()
	if label.is_empty():
		return
	var font := ThemeDB.fallback_font
	var fs := maxi(10, int(get_cell_size() * 0.28))
	var pos := Vector2(rect.position.x, rect.end.y + fs * 0.15)
	draw_string(font, pos + Vector2(1, 1), label, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x * 1.6, fs, Color(0, 0, 0, 0.55))
	draw_string(font, pos, label, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x * 1.6, fs, Color(0.925490, 0.878431, 0.768627, 0.95))

func _is_suppressed_marker(x: int, y: int) -> bool:
	return suppressed_markers.has(_marker_key(x, y))

func _is_suppressed_link(x: int, y: int) -> bool:
	return suppressed_links.has(_marker_key(x, y))

func _draw_token(rect: Rect2, token: Dictionary, cs: int) -> void:
	var pad := 1.0
	var inner := rect.grow(-pad)
	var image := str(token.get("image", token.get("portrait", ""))).strip_edges()
	var kind := str(token.get("kind", ""))
	var marker_type := str(token.get("markerType", token.get("type", "")))
	var role := str(token.get("role", ""))
	var label := str(token.get("label", token.get("name", "")))
	# Feuille pixel animée prioritaire (correspondance rôle + label du manifeste).
	if _pixel_active:
		var feet := Vector2(rect.get_center().x, rect.end.y)
		_draw_ground_shadow(feet, float(cs) * 0.32)
		if SimpleCharactersScript.has_sprite(role, label):
			if SimpleCharactersScript.draw_character(self, feet, cs, role, label, _pixel_now()):
				return
		elif kind == "member" or kind == "npc" or marker_type == "npc":
			# Sans correspondance rôle/label : chibi générique pixel plutôt que la
			# découpe peinte (illisible à 1 case). Le portrait reste le fallback
			# quand la feuille pixel n'est pas disponible.
			if SimpleCharactersScript.draw_default_character(self, feet, cs, _pixel_now()):
				return
	if image.is_empty() and kind == "member":
		var member := _find_member(str(token.get("memberId", "")))
		image = str(member.get("portrait", member.get("image", ""))).strip_edges()
		if image.is_empty():
			image = MapData.get_character_sprite_path(str(member.get("class", "")), label)
	if image.is_empty() and (kind == "npc" or marker_type == "npc"):
		image = MapData.get_character_sprite_path(role, label)
	if image.is_empty() and not marker_type.is_empty():
		image = MapData.get_marker_sprite_path(marker_type)
	var tex := _load_sprite(image)
	if tex != null:
		_draw_sprite_fitted(inner, tex)
		return
	if kind == "member":
		var col := MapData.get_member_color(token.get("memberId", ""), party)
		draw_circle(inner.get_center(), mini(inner.size.x, inner.size.y) * 0.38, col)
		draw_arc(inner.get_center(), mini(inner.size.x, inner.size.y) * 0.38, 0.0, TAU, 24, Color(0, 0, 0, 0.45), 1.5)
		return
	_draw_quiet_pin(inner, marker_type)

## Effet dont la case d'ancrage correspond au clic (déclenchement au clic).
func _effect_at(x: int, y: int) -> Dictionary:
	for effect_variant in effects:
		if not effect_variant is Dictionary:
			continue
		var effect: Dictionary = effect_variant
		if bool(effect.get("hidden", false)):
			continue
		if int(round(float(effect.get("x", -999)))) == x and int(round(float(effect.get("y", -999)))) == y:
			return effect
	return {}

func _static_marker_at(x: int, y: int) -> Dictionary:
	for mk in map_data.get("markers", []):
		if int(mk.get("x", -1)) == x and int(mk.get("y", -1)) == y:
			return mk
	return {}

func _token_at(x: int, y: int) -> Dictionary:
	if not _token_dragging.is_empty() and _drag_preview_cell.x == x and _drag_preview_cell.y == y:
		return _token_dragging
	var best: Dictionary = {}
	var best_dist := 0.85
	for t in tokens:
		if not t is Dictionary:
			continue
		if _is_drag_token(t):
			continue
		var tx := float(t.get("x", -999))
		var ty := float(t.get("y", -999))
		var dist := Vector2(tx - float(x), ty - float(y)).length()
		if dist <= best_dist:
			best_dist = dist
			best = t
	return best

func _prop_at_cell(x: int, y: int) -> Dictionary:
	var best: Dictionary = {}
	var best_area := INF
	var cx := float(x) + 0.5
	var cy := float(y) + 0.5
	for prop_variant in map_data.get("props", []):
		if not prop_variant is Dictionary:
			continue
		var prop: Dictionary = prop_variant
		if bool(prop.get("hidden", false)):
			continue
		if suppressed_props.has(str(prop.get("id", ""))):
			continue
		if not _prop_dragging.is_empty() and str(prop.get("id", "")) == str(_prop_dragging.get("id", "")):
			continue
		var px := float(prop.get("x", 0.0))
		var py := float(prop.get("y", 0.0))
		var pw := maxf(0.25, float(prop.get("w", 1.0)))
		var ph := maxf(0.25, float(prop.get("h", 1.0)))
		var rect := Rect2(px - pw * 0.5, py - ph * 0.5, pw, ph)
		if not rect.has_point(Vector2(cx, cy)):
			continue
		var area := pw * ph
		if area < best_area:
			best_area = area
			best = prop
	return best

func _can_move_prop(prop: Dictionary) -> bool:
	if prop.is_empty() or readonly or not is_gm:
		return false
	return not str(prop.get("id", "")).is_empty()

func _is_drag_token(token: Dictionary) -> bool:
	if _token_dragging.is_empty():
		return false
	var drag_id := str(_token_dragging.get("id", ""))
	return not drag_id.is_empty() and str(token.get("id", "")) == drag_id

func _is_selected_token(token: Dictionary) -> bool:
	return not selected_token_id.is_empty() and str(token.get("id", "")) == selected_token_id

func _marker_replaced_by_token(mk: Dictionary) -> bool:
	var label := str(mk.get("label", mk.get("name", ""))).strip_edges().to_lower()
	if label.is_empty():
		return false
	for t in tokens:
		if not t is Dictionary:
			continue
		var tok_label := str(t.get("label", t.get("name", ""))).strip_edges().to_lower()
		if tok_label == label:
			return true
	return false

func _can_move_token(token: Dictionary) -> bool:
	if token.is_empty() or readonly:
		return false
	var token_id := str(token.get("id", ""))
	if token_id.is_empty():
		return false
	if is_gm:
		return true
	return str(token.get("kind", "")) == "member" and str(token.get("memberId", "")) == owned_member_id

func _inspect_payload(x: int, y: int) -> Dictionary:
	var token := _token_at(x, y)
	if not token.is_empty():
		return {
			"kind": str(token.get("kind", "token")),
			"token_id": str(token.get("id", "")),
			"label": str(token.get("label", token.get("name", ""))),
			"member_id": str(token.get("memberId", "")),
			"marker_type": str(token.get("markerType", "")),
			"role": str(token.get("role", "")),
			"x": x,
			"y": y,
		}
	var mk := _static_marker_at(x, y)
	if not mk.is_empty() and _should_show_static_marker(mk) and not _is_suppressed_marker(x, y):
		return {
			"kind": "marker",
			"token_id": "",
			"label": str(mk.get("label", mk.get("name", ""))),
			"marker_type": str(mk.get("type", "")),
			"role": str(mk.get("role", "")),
			"x": x,
			"y": y,
		}
	var area := MapData.get_area_at(map_data, float(x) + 0.5, float(y) + 0.5)
	if not area.is_empty() and not suppressed_areas.has(str(area.get("id", ""))):
		return {
			"kind": "area",
			"token_id": "",
			"label": str(area.get("label", "")),
			"area_id": str(area.get("id", "")),
			"target_map_id": str(area.get("targetMapId", "")),
			"x": x,
			"y": y,
		}
	var prop := _prop_at_cell(x, y)
	if not prop.is_empty():
		return {
			"kind": "prop",
			"token_id": "",
			"prop_id": str(prop.get("id", "")),
			"label": str(prop.get("label", prop.get("asset", "Décor"))).get_file().get_basename(),
			"x": x,
			"y": y,
		}
	return { "kind": "", "x": x, "y": y }

func _find_member(member_id: String) -> Dictionary:
	for m in party:
		if m.get("id") == member_id:
			return m
	return {}

func _gui_input(event: InputEvent) -> void:
	if map_data.is_empty():
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if readonly and not mb.ctrl_pressed:
				return
			_apply_zoom(1.1, mb.position)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if readonly and not mb.ctrl_pressed:
				return
			_apply_zoom(1.0 / 1.1, mb.position)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_on_left_pressed(mb)
			else:
				_on_left_released(mb)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_pan_dragging = mb.pressed
			_pending_click = false
			_paint_dragging = false
			_tool_dragging = false
			if mb.pressed:
				_drag_start = mb.position
				_pan_start = pan_offset
				accept_event()
			else:
				accept_event()
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _paint_dragging:
			_try_paint_at(motion.position)
			accept_event()
		elif _tool_dragging:
			var cell := _pos_to_cell(motion.position)
			if cell.x >= 0:
				_last_tool_cell = cell
				cell_dragged.emit(cell.x, cell.y)
				if interaction_mode in [INTERACT_RECT, INTERACT_MEASURE]:
					rect_preview.emit(_drag_origin_cell, cell)
			accept_event()
		elif not _token_dragging.is_empty():
			var cell := _pos_to_cell(motion.position)
			if cell.x >= 0:
				_drag_preview_cell = cell
				queue_redraw()
			accept_event()
		elif not _prop_dragging.is_empty():
			var cell2 := _pos_to_cell(motion.position)
			if cell2.x >= 0:
				_prop_drag_pos = Vector2(float(cell2.x) + 0.5, float(cell2.y) + 0.5)
				queue_redraw()
			accept_event()
		elif _pending_click and not _pan_dragging:
			if _drag_start.distance_to(motion.position) >= DRAG_THRESHOLD:
				var press_token := _token_at(_press_cell.x, _press_cell.y) if _press_cell.x >= 0 else {}
				if not _is_place_tool() and _can_move_token(press_token):
					_token_dragging = press_token.duplicate(true)
					_drag_preview_cell = _press_cell
					_pending_click = false
					queue_redraw()
				elif not _is_place_tool():
					var press_prop := _prop_at_cell(_press_cell.x, _press_cell.y) if _press_cell.x >= 0 else {}
					if _can_move_prop(press_prop):
						_prop_dragging = press_prop.duplicate(true)
						_prop_drag_pos = Vector2(float(_press_cell.x) + 0.5, float(_press_cell.y) + 0.5)
						_pending_click = false
						queue_redraw()
					else:
						_pan_dragging = true
						_pending_click = false
				else:
					_pan_dragging = true
					_pending_click = false
		if _pan_dragging:
			pan_offset = _pan_start + (motion.position - _drag_start)
			_clamp_pan()
			queue_redraw()
			accept_event()
		else:
			_update_area_hover(motion.position)

func _on_left_pressed(mb: InputEventMouseButton) -> void:
	var force_pan := mb.shift_pressed or interaction_mode == INTERACT_PAN
	var cell := _pos_to_cell(mb.position)
	if force_pan:
		_pan_dragging = false
		_pending_click = true
		_press_cell = cell
		_drag_start = mb.position
		_pan_start = pan_offset
		accept_event()
		return
	if not readonly and (paint_drag_enabled or interaction_mode == INTERACT_PAINT):
		_paint_dragging = true
		_pan_dragging = false
		_pending_click = false
		_last_painted_cell = Vector2i(-99999, -99999)
		_try_paint_at(mb.position)
		accept_event()
		return
	if not readonly and interaction_mode in [INTERACT_SELECT, INTERACT_RECT, INTERACT_MEASURE]:
		_tool_dragging = true
		_pan_dragging = false
		_pending_click = false
		_drag_origin_cell = cell
		_last_tool_cell = cell
		_press_cell = cell
		_drag_start = mb.position
		if cell.x >= 0:
			cell_drag_started.emit(cell.x, cell.y)
			if interaction_mode in [INTERACT_RECT, INTERACT_MEASURE]:
				rect_preview.emit(cell, cell)
		accept_event()
		return
	_pan_dragging = false
	_pending_click = true
	_press_cell = cell
	_drag_start = mb.position
	_pan_start = pan_offset
	accept_event()

func _on_left_released(mb: InputEventMouseButton) -> void:
	if _paint_dragging:
		_paint_dragging = false
		_last_painted_cell = Vector2i(-99999, -99999)
		paint_drag_finished.emit()
	elif _tool_dragging:
		var cell := _last_tool_cell if _last_tool_cell.x >= 0 else _press_cell
		cell_drag_ended.emit(cell.x, cell.y)
		_tool_dragging = false
		_last_tool_cell = Vector2i(-1, -1)
	elif not _token_dragging.is_empty():
		var dest := _drag_preview_cell if _drag_preview_cell.x >= 0 else _press_cell
		var token_id := str(_token_dragging.get("id", ""))
		if not token_id.is_empty() and dest.x >= 0:
			for tok_variant in tokens:
				if tok_variant is Dictionary and str(tok_variant.get("id", "")) == token_id:
					tok_variant["x"] = dest.x
					tok_variant["y"] = dest.y
					break
		_token_dragging = {}
		_drag_preview_cell = Vector2i(-1, -1)
		queue_redraw()
		if not token_id.is_empty() and dest.x >= 0:
			token_moved.emit(token_id, float(dest.x), float(dest.y))
	elif not _prop_dragging.is_empty():
		var dest_pos := _prop_drag_pos if _prop_drag_pos.x >= 0.0 else Vector2(float(_press_cell.x) + 0.5, float(_press_cell.y) + 0.5)
		var prop_id := str(_prop_dragging.get("id", ""))
		if not prop_id.is_empty() and dest_pos.x >= 0.0:
			for prop_variant in map_data.get("props", []):
				if prop_variant is Dictionary and str(prop_variant.get("id", "")) == prop_id:
					prop_variant["x"] = dest_pos.x
					prop_variant["y"] = dest_pos.y
					break
		_prop_dragging = {}
		_prop_drag_pos = Vector2(-1, -1)
		queue_redraw()
		if not prop_id.is_empty() and dest_pos.x >= 0.0:
			prop_moved.emit(prop_id, dest_pos.x, dest_pos.y)
	elif _pending_click and not _pan_dragging and _press_cell.x >= 0:
		_handle_cell_click(_press_cell.x, _press_cell.y, mb.double_click)
	_pan_dragging = false
	_pending_click = false
	accept_event()

func _try_paint_at(pos: Vector2) -> void:
	var cell := _pos_to_cell(pos)
	if cell.x < 0:
		return
	if cell == _last_painted_cell:
		return
	if _last_painted_cell.x > -9999:
		for point in _cells_on_line(_last_painted_cell, cell):
			cell_paint.emit(point.x, point.y)
	else:
		cell_paint.emit(cell.x, cell.y)
	_last_painted_cell = cell

func _cells_on_line(from: Vector2i, to: Vector2i) -> Array:
	var points: Array = []
	var x0 := from.x
	var y0 := from.y
	var x1 := to.x
	var y1 := to.y
	var dx := absi(x1 - x0)
	var dy := -absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy
	while true:
		points.append(Vector2i(x0, y0))
		if x0 == x1 and y0 == y1:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x0 += sx
		if e2 <= dx:
			err += dx
			y0 += sy
	return points

func _pos_to_grid(pos: Vector2) -> Vector2:
	var cs := float(get_cell_size())
	if cs <= 0.0:
		return Vector2(-1, -1)
	var local := pos - pan_offset
	return Vector2(local.x / cs, local.y / cs)

func _clear_area_hover() -> void:
	if _hovered_area_id.is_empty():
		return
	_hovered_area_id = ""
	area_hovered.emit({})
	queue_redraw()

func _update_area_hover(screen_pos: Vector2) -> void:
	if always_show_areas:
		return
	var grid := _pos_to_grid(screen_pos)
	var area := MapData.get_area_at(map_data, grid.x, grid.y)
	# Un lieu sous brouillard ne s'annonce pas depuis une case jamais explorée.
	if not area.is_empty() and fog_enabled \
			and not explored.has(_cell_key(int(floor(grid.x)), int(floor(grid.y)))):
		area = {}
	var aid := str(area.get("id", ""))
	if suppressed_areas.has(aid):
		area = {}
		aid = ""
	if aid == _hovered_area_id:
		return
	_hovered_area_id = aid
	area_hovered.emit(area)
	queue_redraw()

func _pos_to_cell(pos: Vector2) -> Vector2i:
	var cs := get_cell_size()
	var local := pos - pan_offset
	var x := int(floor(local.x / cs))
	var y := int(floor(local.y / cs))
	var w: int = map_data.get("width", 0)
	var h: int = map_data.get("height", 0)
	if x < 0 or y < 0 or x >= w or y >= h:
		return Vector2i(-1, -1)
	return Vector2i(x, y)

func _handle_cell_click(x: int, y: int, double_click: bool = false) -> void:
	if readonly:
		return
	var key := "%d,%d" % [x, y]
	if fog_enabled and not explored.has(key):
		return

	if double_click and not suppress_navigation and _try_session_navigation(x, y):
		return

	if _is_place_tool():
		cell_clicked.emit(x, y)
		return

	# Lieu interactif (fond illustré) : clic simple = interaction du lieu.
	# Le double-clic navigation (targetMapId) est traité plus haut et reste actif.
	if not suppress_navigation:
		var clicked_area := MapData.get_area_at(map_data, float(x) + 0.5, float(y) + 0.5)
		if not clicked_area.is_empty() \
				and not suppressed_areas.has(str(clicked_area.get("id", ""))) \
				and MapData.area_interaction_active(clicked_area):
			area_activated.emit(clicked_area)
			return

	# Clic sur un effet (outil Sélection, session MJ) : le déclencher visuellement.
	var effect := _effect_at(x, y)
	if is_gm and not effect.is_empty() and _token_at(x, y).is_empty():
		effect_trigger_requested.emit(str(effect.get("id", "")))
		return

	var info := _inspect_payload(x, y)
	var token_id := str(info.get("token_id", ""))
	selected_token_id = token_id
	token_selected.emit(token_id)
	inspect_requested.emit(info)
	queue_redraw()

func _try_session_navigation(x: int, y: int) -> bool:
	var static_mk := _static_marker_at(x, y)
	if nav_context.get("mode") == "local" and static_mk.get("type") == "exit":
		navigation_requested.emit("exit_world", {})
		return true
	if nav_context.is_empty() and MapData.is_world_map(map_data):
		var link := MapData.get_location_link_at(map_data, x, y)
		if link.has("targetMapId"):
			navigation_requested.emit("enter_local", { "x": x, "y": y, "targetMapId": link.get("targetMapId") })
			return true
	var area := MapData.get_area_at(map_data, float(x) + 0.5, float(y) + 0.5)
	if not area.is_empty() and not str(area.get("targetMapId", "")).is_empty():
		navigation_requested.emit("enter_area", { "areaId": str(area.get("id", "")) })
		return true
	return false

## Échelle réellement affichée : pixels écran par case de grille.
func get_effective_scale() -> float:
	return float(get_cell_size())

func zoom_in() -> void:
	_apply_zoom(1.15, _get_viewport_size() * 0.5)

func zoom_out() -> void:
	_apply_zoom(1.0 / 1.15, _get_viewport_size() * 0.5)

func reset_zoom() -> void:
	_fit_to_view()
