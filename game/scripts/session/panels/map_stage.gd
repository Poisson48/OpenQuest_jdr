extends PanelContainer
class_name MapStagePanel

## Hôte des moteurs de carte — et rien d'autre.
## Structure dans `scenes/session/panels/map_stage.tscn` : les deux moteurs y
## sont de vrais nœuds, visibles et déplaçables dans l'éditeur Godot.
##
## Ne lit jamais l'état de partie : il reçoit une charge utile déjà constituée
## et renvoie les interactions brutes. La logique de jeu vit un cran au-dessus,
## dans `map_workspace.gd`.

signal cell_clicked(x: int, y: int)
signal grid_clicked(gx: float, gy: float, tool: Dictionary)
signal token_moved(token_id: String, gx: float, gy: float)
signal prop_moved(prop_id: String, gx: float, gy: float)
signal fog_revealed(cells: Array)
signal fog_hidden(cells: Array)
signal token_selected(token_id: String)
signal inspect_requested(info: Dictionary)
signal effect_trigger_requested(effect_id: String)
signal area_clicked(area: Dictionary)
signal area_hovered(area: Dictionary)
signal area_activate_requested(area: Dictionary)
## Clic simple sur un lieu interactif du mode simple : le moteur signale le
## lieu, le panneau parent décide de l'interaction à jouer.
signal simple_area_activated(area: Dictionary)
signal navigation_requested(action: String, data: Dictionary)
signal door_toggle_requested(door_id: String)
signal view_changed

## Insets HUD immersif (gauche, haut, droite, bas) — repli si le HUD n'a pas encore mesuré.
## Pas une colonne héros : le fallback doit laisser une carte jouable en 2x2 (~1720×696).
const IMMERSIVE_INSET := Vector4(16.0, 52.0, 260.0, 120.0)
## Taille de case de référence pour traduire l'échelle en pourcentage lisible.
const REFERENCE_CELL_PX := 64.0
const SpeechBubbles := preload("res://scripts/session/panels/speech_bubble_overlay.gd")
const FogOverlayScript := preload("res://scripts/session/panels/fog_overlay.gd")

@onready var _simple: Control = %SimpleMap
@onready var _complex: Control = %ComplexMap
@onready var _chrome: Control = %Chrome
@onready var _info_icon: TextureRect = %IconInfo
@onready var _info_title: Label = %LblStageTitle
@onready var _info_mode: Label = %LblStageMode
@onready var _info_scale: Label = %LblStageScale

var _mode: String = MapMode.SIMPLE
## Dernière carte configurée : alimente la pill d'info du stage (titre, mode).
var _display_map: Dictionary = {}
var _immersive: bool = false
var _immersive_inset: Vector4 = IMMERSIVE_INSET
var _loaded_map_id: String = ""
## Cadrage en attente d'une taille utilisable : voir `_arm_fit()`.
var _pending_fit: bool = false
var _fit_size: Vector2 = Vector2.ZERO
var _bubbles = null
## Voile de brouillard « vision courante » (moteur 3D uniquement).
var _fog_overlay: Control = null
## Overlay du moteur simple : notes MJ (brouillard de session) + mesure.
var _overlay: Dictionary = {}
var _tool_mode: String = SessionToolRegistry.SELECT
var _fog_tool_reveal: bool = true
var _pending_fog_cells: Array = []

func _ready() -> void:
	# Cadre de carte : la variation `StagePanel` du thème porte radius/hairline.
	_bubbles = SpeechBubbles.new()
	_bubbles.name = "SpeechBubbles"
	_bubbles.set_projector(_project_grid)
	add_child(_bubbles)
	_simple.cell_clicked.connect(_on_simple_cell_clicked)
	_simple.navigation_requested.connect(func(a: String, d: Dictionary): navigation_requested.emit(a, d))
	_simple.zoom_changed.connect(func(_z: float): view_changed.emit())
	if _simple.has_signal("token_selected"):
		_simple.token_selected.connect(func(id: String): token_selected.emit(id))
	if _simple.has_signal("token_moved"):
		_simple.token_moved.connect(func(id: String, gx: float, gy: float): token_moved.emit(id, gx, gy))
	if _simple.has_signal("prop_moved"):
		_simple.prop_moved.connect(func(id: String, gx: float, gy: float): prop_moved.emit(id, gx, gy))
	if _simple.has_signal("inspect_requested"):
		_simple.inspect_requested.connect(func(info: Dictionary): inspect_requested.emit(info))
	if _simple.has_signal("area_hovered"):
		_simple.area_hovered.connect(func(area: Dictionary): area_hovered.emit(area))
	if _simple.has_signal("area_activated"):
		_simple.area_activated.connect(func(area: Dictionary): simple_area_activated.emit(area))
	if _simple.has_signal("effect_trigger_requested"):
		_simple.effect_trigger_requested.connect(func(id: String): effect_trigger_requested.emit(id))
	# Mesure et peinture du brouillard (mode simple) : le moteur signale, la
	# scène met en forme (overlay) ou relaie au panneau parent.
	if _simple.has_signal("rect_preview"):
		_simple.rect_preview.connect(_on_simple_rect_preview)
	if _simple.has_signal("cell_drag_ended"):
		_simple.cell_drag_ended.connect(_on_simple_measure_ended)
	if _simple.has_signal("cell_paint"):
		_simple.cell_paint.connect(_on_simple_cell_paint)
	if _simple.has_signal("paint_drag_finished"):
		_simple.paint_drag_finished.connect(_on_simple_paint_finished)

	_complex.map_clicked.connect(func(gx: float, gy: float, tool: Dictionary): grid_clicked.emit(gx, gy, tool))
	_complex.token_moved.connect(func(id: String, gx: float, gy: float): token_moved.emit(id, gx, gy))
	_complex.fog_revealed.connect(func(cells: Array): fog_revealed.emit(cells))
	_complex.fog_hidden.connect(func(cells: Array): fog_hidden.emit(cells))
	_complex.token_selected.connect(func(id: String): token_selected.emit(id))
	_complex.effect_trigger_requested.connect(func(id: String): effect_trigger_requested.emit(id))
	_complex.area_clicked.connect(func(area: Dictionary): area_clicked.emit(area))
	_complex.area_hovered.connect(func(area: Dictionary): area_hovered.emit(area))
	if _complex.has_signal("area_activate_requested"):
		_complex.area_activate_requested.connect(func(area: Dictionary): area_activate_requested.emit(area))
	_complex.zoom_changed.connect(func(_z: float): view_changed.emit())
	_complex.resized.connect(_redraw_fog_overlay)
	resized.connect(_on_resized)

	# Voile de brouillard « vision courante » : enfant du moteur 3D (donc
	# au-dessus de son SubViewport), indépendant de ses couches internes.
	if _fog_overlay == null:
		_fog_overlay = FogOverlayScript.new()
		_fog_overlay.name = "FogOverlay"
		_complex.add_child(_fog_overlay)
		_complex.zoom_changed.connect(func(_z: float): _redraw_fog_overlay())
		_fog_overlay.visible = false
	# Contrôles de zoom flottants du stage (même API que le navigateur).
	%BtnStageZoomOut.pressed.connect(zoom_out)
	%BtnStageZoomIn.pressed.connect(zoom_in)
	%BtnStageFit.pressed.connect(fit)
	UiStyle2D.apply_icon(%BtnStageZoomOut, "zoom-out")
	UiStyle2D.apply_icon(%BtnStageZoomIn, "zoom-in")
	UiStyle2D.apply_icon(%BtnStageFit, "maximize")
	_info_icon.texture = UiStyle2D.icon("map")
	view_changed.connect(_update_stage_info)
	_update_stage_info()

# ---------------------------------------------------------------------------
# Affichage
# ---------------------------------------------------------------------------

func configure(payload: Dictionary) -> void:
	if not is_node_ready():
		await ready
	var display_map: Dictionary = payload.get("map", {})
	if display_map.is_empty():
		return
	_mode = str(payload.get("mode", MapMode.SIMPLE))
	_display_map = display_map.duplicate(true)
	var complex_mode := MapMode.is_complex(_mode)
	_simple.visible = not complex_mode
	_complex.visible = complex_mode

	var map_id := str(display_map.get("id", ""))
	if map_id != _loaded_map_id:
		_loaded_map_id = map_id
		if _bubbles:
			_bubbles.clear()
		_arm_fit()

	if complex_mode:
		_complex.configure(
			display_map,
			payload.get("tokens", []),
			payload.get("party", []),
			payload.get("effects", []),
			payload.get("zones", []),
			payload.get("fog_revealed", []),
			bool(payload.get("readonly", false)),
			bool(payload.get("is_gm", false)),
			payload.get("tool", {}),
			payload.get("view_state", {}),
			str(payload.get("selected_token", "")),
		)
		_complex.set_session_tool(payload.get("tool", {}))
		# Préférences de confort machine (menu Paramètres) : même surcharge que
		# dans l'éditeur, réappliquée après le configure de la session.
		if AppSettings != null:
			AppSettings.apply_to_engine(_complex)
		if _complex.has_method("set_move_policy"):
			_complex.set_move_policy(bool(payload.get("is_gm", false)), str(payload.get("owned_member_id", "")))
		if _fog_overlay != null:
			_fog_overlay.visible = true
			_fog_overlay.configure(_complex, {
				"map_id": map_id,
				"is_gm": bool(payload.get("is_gm", false)),
				"fog_enabled": bool(display_map.get("fogEnabled", true)),
				"fog_revealed": payload.get("fog_revealed", []),
				"visible_now": payload.get("visible_now", []),
				"vision_polygons": payload.get("vision_polygons", []),
			})
	else:
		if _fog_overlay != null:
			_fog_overlay.visible = false
		_simple.configure(
			display_map,
			payload.get("tokens", []),
			payload.get("party", []),
			payload.get("explored", []),
			str(payload.get("quest_format", "oneshot")),
			bool(payload.get("readonly", false)),
			payload.get("nav_context", {}),
			payload.get("revealed_markers", []),
			payload.get("revealed_links", []),
			payload.get("suppressed_markers", []),
			payload.get("suppressed_areas", []),
			payload.get("suppressed_links", []),
			payload.get("suppressed_props", []),
			payload.get("effects", []),
			payload.get("zones", []),
			payload.get("visible_now", []),
			payload.get("door_states", {}),
		)
		var tool: Dictionary = payload.get("tool", {})
		_tool_mode = str(tool.get("mode", SessionToolRegistry.SELECT))
		_simple.set_session_tool(_tool_mode, tool)
		if _simple.has_method("set_move_policy"):
			_simple.set_move_policy(bool(payload.get("is_gm", false)), str(payload.get("owned_member_id", "")))
		if _simple.has_method("set_selected_token"):
			_simple.set_selected_token(str(payload.get("selected_token", "")))
		# Overlay (notes MJ, mesure) et mode d'interaction du moteur simple.
		var overlay_payload = payload.get("overlay", {})
		_overlay = overlay_payload.duplicate(true) if overlay_payload is Dictionary else {}
		_pending_fog_cells.clear()
		_fog_tool_reveal = bool(tool.get("reveal", true))
		_apply_simple_overlay()
		_apply_simple_interaction()

	call_deferred("_flush_fit")
	view_changed.emit()

func _apply_simple_overlay() -> void:
	if _simple == null:
		return
	_simple.set_overlay(_overlay)

## Mode d'interaction du moteur simple (les constantes du moteur sont des
## chaînes : « click », « measure », « paint »).
func _apply_simple_interaction() -> void:
	if _simple == null:
		return
	match _tool_mode:
		SessionToolRegistry.MEASURE:
			_simple.set_interaction_mode("measure")
		SessionToolRegistry.FOG:
			_simple.set_interaction_mode("paint")
		_:
			_simple.set_interaction_mode("click")

## Clic simple : l'outil « Porte » intercepte le clic sur une porte (le moteur
## reste muet sur l'état de partie : il signale seulement l'id de la porte).
func _on_simple_cell_clicked(x: int, y: int) -> void:
	if _tool_mode == SessionToolRegistry.DOOR:
		var door_id := _door_at_cell(x, y)
		if not door_id.is_empty():
			door_toggle_requested.emit(door_id)
			return
	cell_clicked.emit(x, y)

## Porte la plus proche d'une case cliquée ("" si aucune).
func _door_at_cell(x: int, y: int) -> String:
	var map_def = _simple.get("map_data") if _simple != null else null
	if not map_def is Dictionary or (map_def as Dictionary).is_empty():
		return ""
	var door := MapVision.door_near(map_def, Vector2(float(x) + 0.5, float(y) + 0.5), 1.4)
	if door.is_empty():
		door = MapVision.door_near(map_def, Vector2(float(x), float(y)), 1.4)
	return str(door.get("id", ""))

## Vrai si le moteur simple rend une ligne de vue (payload `visible_now`).
func is_simple_los_active() -> bool:
	if _simple == null or MapMode.is_complex(_mode):
		return false
	var cells = _simple.get("visible_now")
	return cells is Array and not (cells as Array).is_empty()

# ---------------------------------------------------------------------------
# Mesure et brouillard (mode simple)
# ---------------------------------------------------------------------------

func _on_simple_rect_preview(from_cell: Vector2i, to_cell: Vector2i) -> void:
	if _tool_mode != SessionToolRegistry.MEASURE:
		return
	_overlay["measure"] = { "from": from_cell, "to": to_cell }
	_apply_simple_overlay()

func _on_simple_measure_ended(_x: int, _y: int) -> void:
	if _tool_mode != SessionToolRegistry.MEASURE or not _overlay.has("measure"):
		return
	_overlay.erase("measure")
	_apply_simple_overlay()

func _on_simple_cell_paint(x: int, y: int) -> void:
	if _tool_mode != SessionToolRegistry.FOG:
		return
	_pending_fog_cells.append("%d,%d" % [x, y])

## Peinture terminée : on relaie en une seule fois (une sauvegarde par geste).
func _on_simple_paint_finished() -> void:
	if _tool_mode != SessionToolRegistry.FOG or _pending_fog_cells.is_empty():
		return
	var cells: Array = _pending_fog_cells.duplicate()
	_pending_fog_cells.clear()
	if _fog_tool_reveal:
		fog_revealed.emit(cells)
	else:
		fog_hidden.emit(cells)

# ---------------------------------------------------------------------------
# Introspection (tests de session)
# ---------------------------------------------------------------------------

func is_simple_fog_active() -> bool:
	if _simple == null or MapMode.is_complex(_mode):
		return false
	return bool(_simple.get("fog_enabled"))

func get_simple_overlay() -> Dictionary:
	return _overlay.duplicate(true)

func get_visible_token_count() -> int:
	var renderer := active_renderer()
	if renderer == null or not renderer.get("tokens") is Array:
		return 0
	return (renderer.get("tokens") as Array).size()

func get_visible_effect_count() -> int:
	var renderer := active_renderer()
	if renderer == null or not renderer.get("effects") is Array:
		return 0
	return (renderer.get("effects") as Array).size()

func get_visible_zone_count() -> int:
	var renderer := active_renderer()
	if renderer == null or not renderer.get("zones") is Array:
		return 0
	return (renderer.get("zones") as Array).size()

## Nombre de cases explorées fournies au moteur (toutes les cases = vue MJ
## sans brouillard sur une carte locale).
func get_explored_cell_count() -> int:
	var renderer := active_renderer()
	if renderer == null or not renderer.get("explored") is Array:
		return 0
	return (renderer.get("explored") as Array).size()

func set_immersive(on: bool) -> void:
	if not is_node_ready():
		await ready
	if _immersive == on:
		return
	_immersive = on
	_apply_view_inset()
	# Immersif : cadre effacé pour laisser la carte plein écran sous le HUD.
	if on:
		add_theme_stylebox_override("panel", SessionStyle.flat_stylebox(
			ThemeColors.SURFACE_DEEP, 0
		))
	else:
		remove_theme_stylebox_override("panel")
	_arm_fit()

## Recalcule le cadrage immersif depuis les tailles réelles du HUD (journal, hero, barres).
func apply_immersive_inset(inset: Vector4) -> void:
	var next := inset
	if next.x < 8.0 and next.y < 8.0 and next.z < 8.0 and next.w < 8.0:
		next = IMMERSIVE_INSET
	next = _clamp_inset(next)
	if _immersive_inset.is_equal_approx(next) and _immersive:
		return
	_immersive_inset = next
	if _immersive:
		_apply_view_inset()

## Empêche les insets de bouffer la carte en demi-écran (2x2 LAN).
func _clamp_inset(inset: Vector4) -> Vector4:
	var vp := size
	if vp.x < 32.0 or vp.y < 32.0:
		return inset
	var out := inset
	var max_side := maxf(160.0, vp.x * 0.26)
	out.x = minf(maxf(out.x, 0.0), max_side)
	out.z = minf(maxf(out.z, 0.0), max_side)
	out.y = minf(maxf(out.y, 0.0), maxf(48.0, vp.y * 0.14))
	out.w = minf(maxf(out.w, 0.0), maxf(80.0, vp.y * 0.28))
	if vp.x - out.x - out.z < vp.x * 0.40:
		out.z = maxf(160.0, vp.x - out.x - vp.x * 0.40)
		if vp.x - out.x - out.z < vp.x * 0.40:
			out.x = maxf(8.0, vp.x - out.z - vp.x * 0.40)
	if vp.y - out.y - out.w < vp.y * 0.40:
		out.w = maxf(72.0, vp.y - out.y - vp.y * 0.40)
	return out

func _apply_view_inset() -> void:
	if not _complex.has_method("set_view_inset"):
		return
	if _immersive:
		_complex.set_view_inset(
			_immersive_inset.x, _immersive_inset.y, _immersive_inset.z, _immersive_inset.w
		)
	else:
		_complex.set_view_inset(0.0, 0.0, 0.0, 0.0)

# ---------------------------------------------------------------------------
# Navigation de vue
# ---------------------------------------------------------------------------

func active_renderer() -> Control:
	return _complex if MapMode.is_complex(_mode) else _simple

func zoom_in() -> void:
	active_renderer().zoom_in()

func zoom_out() -> void:
	active_renderer().zoom_out()

## Recadrage immédiat, demandé par le MJ (bouton « Cadrer »).
func fit() -> void:
	_pending_fit = false
	_fit_size = size
	var renderer := active_renderer()
	if renderer.has_method("request_fit_to_view"):
		renderer.call_deferred("request_fit_to_view")
	else:
		renderer.call_deferred("reset_zoom")

## Pixels écran par case — l'échelle réellement affichée, pas le facteur interne.
func get_effective_scale() -> float:
	var renderer := active_renderer()
	if renderer.has_method("get_effective_scale"):
		return float(renderer.get_effective_scale())
	return 0.0

# ---------------------------------------------------------------------------
# Chrome du stage : pill d'info (titre, mode, échelle) et zoom flottant
# ---------------------------------------------------------------------------

## Met à jour la pill d'info en bas à gauche du cadre de carte.
func _update_stage_info() -> void:
	if _info_title == null or _display_map.is_empty():
		return
	var title := str(_display_map.get("title", "Carte")).strip_edges()
	_info_title.text = title if not title.is_empty() else "Carte"
	_info_title.tooltip_text = _info_title.text
	var mode_text := "Simple"
	if MapMode.is_complex(_mode):
		mode_text = "Table"
	elif MapData.has_method("is_illustrated_simple") and MapData.is_illustrated_simple(_display_map):
		mode_text = "Illustré"
	_info_mode.text = mode_text
	var pixels := get_effective_scale()
	var scale_text := "—"
	if pixels > 0.0:
		scale_text = "%d %% · %d×%d" % [
			int(round(pixels / REFERENCE_CELL_PX * 100.0)),
			int(_display_map.get("width", 0)),
			int(_display_map.get("height", 0)),
		]
	_info_scale.text = scale_text

## État de la chrome du stage (surface de test de la refonte UI).
func get_stage_info() -> Dictionary:
	return {
		"title": _info_title.text if _info_title != null else "",
		"mode": _info_mode.text if _info_mode != null else "",
		"scale": _info_scale.text if _info_scale != null else "",
		"chrome_visible": _chrome.visible if _chrome != null else false,
		"zoom_buttons": _chrome.get_node_or_null("%BtnStageZoomIn") != null if _chrome != null else false,
	}

func get_view_state() -> Dictionary:
	if MapMode.is_complex(_mode) and _complex.has_method("get_view_state"):
		return _complex.get_view_state()
	return {}

func set_snap_to_grid(on: bool) -> void:
	if _complex.has_method("set_snap_to_grid"):
		_complex.set_snap_to_grid(on)

func play_effect(effect_id: String) -> void:
	if MapMode.is_complex(_mode):
		if _complex.has_method("trigger_effect"):
			_complex.trigger_effect(effect_id)
	elif _simple != null and _simple.has_method("trigger_effect"):
		_simple.trigger_effect(effect_id)

## Pulsation de cadrage à l'arrivée sur une zone (déléguée au moteur carte).
func play_arrival_pulse(strength: float = 1.0) -> void:
	var renderer := active_renderer()
	if renderer != null and renderer.has_method("play_arrival_pulse"):
		renderer.play_arrival_pulse(strength)

## Vrai pendant la pulsation d'arrivée (tests/captures).
func is_arrival_pulse_playing() -> bool:
	var renderer := active_renderer()
	if renderer != null and renderer.has_method("is_arrival_pulse_playing"):
		return bool(renderer.is_arrival_pulse_playing())
	return false

func _redraw_fog_overlay() -> void:
	if _fog_overlay != null:
		_fog_overlay.queue_redraw()

## Voile de brouillard « vision courante » (null avant _ready). Tests/QA.
func fog_overlay() -> Control:
	return _fog_overlay

func show_speech(speaker: String, text: String, grid: Vector2 = Vector2(-1, -1)) -> void:
	if _bubbles == null:
		return
	var pos := grid
	if pos.x < 0.0:
		pos = GameData.find_speaker_grid(speaker)
	if pos.x < 0.0:
		pos = _fallback_grid()
	_bubbles.enqueue(speaker, text, pos)

func center_on_grid(gx: float, gy: float) -> void:
	var renderer := active_renderer()
	if renderer != null and renderer.has_method("center_on_grid"):
		renderer.center_on_grid(gx, gy)

func speech_bubble_count() -> int:
	return _bubbles.visible_count() if _bubbles else 0

func _project_grid(grid: Vector2) -> Vector2:
	var renderer := active_renderer()
	if renderer == null or not renderer.has_method("grid_to_screen"):
		return Vector2(-100000.0, -100000.0)
	var gx := grid.x
	var gy := grid.y
	if gx < 0.0:
		var fallback := _fallback_grid()
		gx = fallback.x
		gy = fallback.y
	# La texture StagePanel ajoute des marges internes : le moteur reste ancré
	# à sa propre origine, on replace la bulle dans le repère du stage.
	return renderer.grid_to_screen(gx, gy, SpeechBubbles.LIFT_CELLS) + renderer.position

func _fallback_grid() -> Vector2:
	var renderer := active_renderer()
	if renderer != null and renderer.get("map_data") is Dictionary:
		var map_data: Dictionary = renderer.map_data
		return Vector2(float(map_data.get("width", 8)) * 0.5, float(map_data.get("height", 8)) * 0.5)
	return Vector2(4, 4)

func _on_resized() -> void:
	_update_stage_info()
	if _pending_fit:
		call_deferred("_flush_fit")

## Arme un cadrage qui n'aura lieu qu'une fois la taille définitive connue.
## Basculer en mode immersif change la géométrie une frame plus tard : cadrer
## tout de suite reviendrait à cadrer sur l'ancienne taille, et la carte
## resterait plantée dans un coin.
func _arm_fit() -> void:
	_pending_fit = true
	call_deferred("_flush_fit")

func _flush_fit() -> void:
	if not _pending_fit or size.x < 32.0 or size.y < 32.0:
		return
	if size.is_equal_approx(_fit_size):
		return
	fit()
