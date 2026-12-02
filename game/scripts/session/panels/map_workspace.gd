extends VBoxContainer
class_name MapWorkspacePanel

## Assemble la zone carte : navigateur (haut), scène (centre), outils (bas).
## Structure dans `scenes/session/panels/map_workspace.tscn`.
##
## Seul endroit de la session qui parle « carte » à GameData : les trois
## panneaux enfants restent muets sur l'état de jeu.

signal speaker_focus_requested(npc_name: String)
signal notice_requested(text: String)
## Interaction de lieu qui réclame un dé : la coquille le fait rouler avec
## l'autorité existante du modèle (hôte en P2P).
signal interaction_dice_requested(formula: String)
## Interaction de lieu qui révèle un objet : la coquille ouvre `MapObjectCard`.
signal object_card_requested(card: Dictionary)

## Transitions de zone (fondu) et pulsation d'arrivée (façon Dofus).
const FADE_IN_SECONDS := 0.22
const FADE_OUT_SECONDS := 0.30
const ARRIVAL_PULSE_STRENGTH := 1.0

@onready var navigator: MapNavigatorPanel = %MapNavigator
@onready var stage: MapStagePanel = %MapStage
@onready var toolbar: MapToolbarPanel = %MapToolbar
@onready var _empty_state: PanelContainer = %EmptyState
@onready var _header: HBoxContainer = %MapHeader
@onready var _header_title: Label = %LblMapTitle
@onready var _header_eyebrow: Label = %LblMapEyebrow
@onready var _badges: HBoxContainer = %BadgeRow

var _active_map_id: String = ""
var _tool: Dictionary = {}
var _mode: String = MapMode.SIMPLE
var _explore_mode: bool = false
## Voile noir de transition entre zones (créé à la première utilisation).
var _fade: ColorRect
var _transitioning: bool = false
var _readonly: bool = false
var _player_preview: bool = false
var _snap: bool = true
var _is_gm: bool = false
var _gm_view: bool = true
var _immersive: bool = false
var _pending_nav: Dictionary = {}
var _inspect_hint: String = ""
## Dernière interaction de lieu jouée (surface de test) : { areaId, type, effect }.
var _last_interaction: Dictionary = {}
## Une carte objet est-elle ouverte ? La coquille prévient quand elle se ferme.
var _object_card_open: bool = false

func _ready() -> void:
	navigator.map_selected.connect(_on_map_selected)
	navigator.exit_area_requested.connect(func(): GameData.exit_area(); refresh())
	navigator.exit_to_world_requested.connect(func(): GameData.exit_to_world_map(); refresh())
	navigator.zoom_in_requested.connect(func(): stage.zoom_in())
	navigator.zoom_out_requested.connect(func(): stage.zoom_out())
	navigator.fit_requested.connect(func(): stage.fit())

	stage.cell_clicked.connect(_on_cell_clicked)
	stage.grid_clicked.connect(_on_grid_clicked)
	stage.token_moved.connect(_on_token_moved)
	if stage.has_signal("prop_moved"):
		stage.prop_moved.connect(_on_prop_moved)
	stage.fog_revealed.connect(_on_fog_revealed)
	stage.fog_hidden.connect(_on_fog_hidden)
	if stage.has_signal("door_toggle_requested"):
		stage.door_toggle_requested.connect(_on_door_toggle_requested)
	stage.token_selected.connect(_on_token_selected)
	stage.effect_trigger_requested.connect(_on_effect_triggered)
	stage.area_clicked.connect(_on_area_clicked)
	stage.area_hovered.connect(_on_area_hovered)
	stage.inspect_requested.connect(_on_inspect_requested)
	if stage.has_signal("area_activate_requested"):
		stage.area_activate_requested.connect(_on_area_activate_requested)
	# Carte simple illustrée : un clic simple sur un lieu interactif joue son
	# interaction. Le double-clic / bouton Entrer gardent la navigation.
	if stage.has_signal("simple_area_activated"):
		stage.simple_area_activated.connect(_on_simple_area_activated)
	stage.navigation_requested.connect(_on_navigation_requested)
	stage.view_changed.connect(_sync_scale)

	toolbar.tool_selected.connect(_on_tool_selected)
	toolbar.mode_selected.connect(_on_mode_selected)
	toolbar.snap_toggled.connect(_on_snap_toggled)
	toolbar.trigger_requested.connect(_on_trigger_effects)
	if toolbar.has_signal("enter_requested"):
		toolbar.enter_requested.connect(_on_enter_requested)

	%BtnEmptyHub.pressed.connect(_on_empty_hub_pressed)
	%BtnEmptyMaps.pressed.connect(_on_empty_maps_pressed)

# ---------------------------------------------------------------------------
# API
# ---------------------------------------------------------------------------

func set_immersive(on: bool) -> void:
	if not is_node_ready():
		await ready
	_immersive = on
	_apply_chrome_visibility()
	stage.set_immersive(on)

func apply_immersive_inset(inset: Vector4) -> void:
	if stage != null and stage.has_method("apply_immersive_inset"):
		stage.apply_immersive_inset(inset)

## Le porteur du rôle décide qui voit le caché : `GameData.is_gm_view_for_map`
## ignore la vue joueur forcée, on ne peut donc pas s'y fier seul.
func set_gm_view(on: bool) -> void:
	if _gm_view == on:
		return
	_gm_view = on
	refresh()

## Aperçu MJ de la vue joueur : la carte est filtrée comme pour un joueur.
func set_player_preview(on: bool) -> void:
	if _player_preview == on:
		return
	_player_preview = on
	refresh()

func refresh() -> void:
	if not is_node_ready():
		await ready
	var state: Dictionary = GameData.active_game
	var map_ids: Array = state.get("mapIds", [])
	visible = true
	if map_ids.is_empty():
		_show_empty_state(true)
		return

	_show_empty_state(false)
	_readonly = str(state.get("status", "")) == "completed"
	var active_id := _resolve_active_map_id(map_ids)
	var ctx := GameData.get_session_display_map(active_id)
	var display_map: Dictionary = ctx.get("displayMap", {})
	if display_map.is_empty():
		_show_empty_state(true)
		return
	var map_id := str(display_map.get("id", ""))

	# Les cartes illustrées portent elles aussi un `backgroundImage` (le fond
	# généré par IA) mais restent des cartes SIMPLES : ne pas les confondre
	# avec l'ancien mode « exploration » qui bascule sur le moteur complexe.
	var illustrated := false
	if MapData.has_method("is_illustrated_simple"):
		illustrated = bool(MapData.is_illustrated_simple(display_map))
	_explore_mode = not illustrated \
		and not str(display_map.get("backgroundImage", "")).strip_edges().is_empty()
	_mode = MapMode.COMPLEX if _explore_mode else GameData.get_effective_render_mode(active_id)
	_is_gm = _gm_view and GameData.is_gm_view_for_map(map_id) and not _player_preview
	if _tool.is_empty() or (not _is_gm and SessionToolRegistry.is_place_tool(_tool)):
		_tool = SessionToolRegistry.default_tool()

	_update_header(display_map)
	_render_navigator(ctx, map_ids, active_id)
	_render_toolbar(state, display_map)
	_configure_stage(state, ctx, map_id)
	_apply_chrome_visibility()

func _show_empty_state(on: bool) -> void:
	if _empty_state:
		_empty_state.visible = on
	if _header:
		_header.visible = not on and not _immersive
	navigator.visible = not on and not _immersive
	stage.visible = not on
	toolbar.visible = not on and not _immersive

func _on_empty_hub_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/hub.tscn")

func _on_empty_maps_pressed() -> void:
	get_tree().set_meta("hub_tab", "Cartes")
	get_tree().change_scene_to_file("res://scenes/hub.tscn")

## La barre d'outils se rend visible en se reconstruisant : en vue immersive on
## la remasque après coup, sinon la carte perdrait sa pleine page au premier
## rafraîchissement.
func _apply_chrome_visibility() -> void:
	if _empty_state and _empty_state.visible:
		return
	if _header:
		_header.visible = not _immersive
	if _immersive:
		navigator.visible = false
		toolbar.visible = false
	else:
		navigator.visible = true
		toolbar.visible = true

## Entête du panneau carte : titre de la carte + pastilles d'état (mode de
## rendu, vue joueur). Purement présentationnel — les tests lisent `describe()`.
func _update_header(display_map: Dictionary) -> void:
	if _header_title == null:
		return
	var title := str(display_map.get("title", "Carte")).strip_edges()
	_header_title.text = title if not title.is_empty() else "Carte"
	_header_title.tooltip_text = _header_title.text
	if _header_eyebrow != null:
		_header_eyebrow.text = "CARTE DE SESSION"
	if _badges == null:
		return
	for child in _badges.get_children():
		_badges.remove_child(child)
		child.queue_free()
	var mode_label := "Plan"
	var mode_tone := "neutral"
	if _explore_mode or MapMode.is_complex(_mode):
		mode_label = "Table"
	elif MapData.has_method("is_illustrated_simple") and MapData.is_illustrated_simple(display_map):
		mode_label = "Illustré"
		mode_tone = "success"
	_badges.add_child(UiStyle2D.status_pill(mode_label, mode_tone))
	if _player_preview:
		_badges.add_child(UiStyle2D.status_pill("Vue joueur", "warning"))
	elif not _is_gm:
		_badges.add_child(UiStyle2D.status_pill("Vue joueur", "warning"))
	if _readonly:
		_badges.add_child(UiStyle2D.status_pill("Terminée", "danger"))

## Décrit l'état carte — utilisé par les tests de mise en page.
func describe() -> Dictionary:
	return {
		"map_id": _active_map_id,
		"mode": _mode,
		"is_gm": _is_gm,
		"tool": _tool.get("mode", ""),
		"pending_nav": _pending_nav.duplicate(true),
		"scale": stage.get_effective_scale() if stage else 0.0,
		"stage_size": stage.size if stage else Vector2.ZERO,
		"chrome_visible": navigator.visible if navigator else false,
		"speech_bubbles": stage.speech_bubble_count() if stage else 0,
		"fog_active": stage.is_simple_fog_active() if stage else false,
		"visible_tokens": stage.get_visible_token_count() if stage else 0,
		"visible_effects": stage.get_visible_effect_count() if stage else 0,
		"visible_zones": stage.get_visible_zone_count() if stage else 0,
		"explored_cells": stage.get_explored_cell_count() if stage else 0,
		"los_active": stage.is_simple_los_active() if stage else false,
		"simple_overlay": stage.get_simple_overlay() if stage else {},
		"last_interaction": _last_interaction.duplicate(true),
		"object_card_open": _object_card_open,
		"header_visible": _header.visible if _header else false,
		"header_title": _header_title.text if _header_title else "",
		"badges": _badge_texts(),
		"stage_info": stage.get_stage_info() if stage and stage.has_method("get_stage_info") else {},
		"toolbar": toolbar.describe() if toolbar and toolbar.has_method("describe") else {},
	}

## Libellés des pastilles d'état de l'entête (surface de test).
func _badge_texts() -> Array:
	var out: Array = []
	if _badges == null:
		return out
	for child in _badges.get_children():
		var label := child.get_node_or_null("PillLabel")
		if label is Label:
			out.append((label as Label).text)
	return out

func show_npc_speech(speaker: String, text: String) -> void:
	if stage == null:
		return
	var grid := GameData.find_speaker_grid(speaker)
	stage.show_speech(speaker, text, grid)

func focus_speaker(speaker: String) -> void:
	if stage == null:
		return
	var grid := GameData.find_speaker_grid(speaker)
	if grid.x < 0.0:
		return
	if stage.has_method("center_on_grid"):
		stage.center_on_grid(grid.x, grid.y)

# ---------------------------------------------------------------------------
# Rendu
# ---------------------------------------------------------------------------

func _render_navigator(ctx: Dictionary, map_ids: Array, active_id: String) -> void:
	var tabs: Array = []
	if not _explore_mode:
		for map_id_variant in map_ids:
			var entry := MapData.get_by_id(str(map_id_variant))
			if entry.is_empty() or not str(entry.get("parentMapId", "")).is_empty():
				continue
			tabs.append({ "id": str(entry.get("id", "")), "title": str(entry.get("title", "Carte")) })
	navigator.set_tabs(tabs, active_id)
	var nav_ctx: Dictionary = ctx.get("navContext", {}).duplicate(true)
	nav_ctx["title"] = str(ctx.get("displayMap", {}).get("title", "Carte"))
	navigator.set_breadcrumb(nav_ctx)

func _render_toolbar(state: Dictionary, display_map: Dictionary) -> void:
	toolbar.rebuild({
		"mode": _mode,
		"is_gm": _is_gm,
		"readonly": _readonly,
		"explore_mode": _explore_mode,
		"party": state.get("party", []),
		"quest_format": str(state.get("questFormat", "oneshot")),
		"display_map": display_map,
		"tool": _tool,
		"snap": _snap,
		"show_mode_toggle": _is_gm and not _explore_mode,
		"pending_nav": _pending_nav,
	})

func _configure_stage(state: Dictionary, ctx: Dictionary, map_id: String) -> void:
	var payload := {
		"map": ctx.get("displayMap", {}),
		"mode": _mode,
		"party": state.get("party", []),
		"readonly": _readonly,
		"is_gm": _is_gm,
		"quest_format": str(state.get("questFormat", "oneshot")),
		"nav_context": ctx.get("navContext", {}),
		"owned_member_id": _owned_member_id(),
	}
	if MapMode.is_complex(_mode):
		var view: Dictionary = GameData.filter_map_entry_for_player(map_id, _is_gm)
		payload["tokens"] = view.get("tokens", [])
		payload["effects"] = view.get("effects", [])
		payload["zones"] = view.get("zones", [])
		payload["fog_revealed"] = view.get("fogRevealed", [])
		payload["view_state"] = GameData.get_map_view_state(map_id)
		payload["selected_token"] = GameData.get_selected_token_id(map_id)
		payload["tool"] = SessionToolRegistry.to_complex_tool(_tool)
	else:
		# Vue simple : brouillard local = union explored + fogRevealed (seedé
		# depuis playDefaults), et vue joueur filtrée (gmOnly/hidden + fog).
		var simple_view: Dictionary = GameData.filter_simple_map_entries_for_player(map_id, _is_gm)
		payload["tokens"] = simple_view.get("tokens", [])
		payload["effects"] = simple_view.get("effects", [])
		payload["zones"] = simple_view.get("zones", [])
		# MJ : toute la carte locale (le brouillard est une vue joueur) ;
		# joueurs et aperçu « Vue joueur » : cases filtrées par le brouillard.
		payload["explored"] = GameData.get_session_explored_cells(map_id, _is_gm)
		# Ligne de vue : la session recalcule les cases éclairées (murs + portes
		# + murs en tuiles) ; le moteur distingue brume / souvenir / visible.
		var los_on := GameData.is_los_enabled(map_id)
		if los_on and not _readonly:
			GameData.recompute_dynamic_fog(map_id)
		payload["visible_now"] = [] if _is_gm or not los_on else GameData.get_visible_now_cells(map_id)
		payload["door_states"] = GameData.get_map_door_states(map_id)
		payload["revealed_markers"] = GameData.get_revealed_markers(map_id)
		payload["revealed_links"] = GameData.get_revealed_links(map_id)
		payload["suppressed_markers"] = GameData.get_suppressed_marker_keys(map_id)
		payload["suppressed_areas"] = GameData.get_suppressed_area_ids(map_id)
		payload["suppressed_links"] = GameData.get_suppressed_link_keys(map_id)
		payload["suppressed_props"] = GameData.get_suppressed_prop_ids(map_id)
		payload["selected_token"] = GameData.get_selected_token_id(map_id)
		payload["tool"] = SessionToolRegistry.to_simple_tool(_tool)
		# Notes MJ : visibles du seul maître de jeu (aperçu joueur compris).
		payload["overlay"] = { "show_notes": _is_gm }
	stage.configure(payload)
	_sync_scale()

func _sync_scale() -> void:
	navigator.set_effective_scale(stage.get_effective_scale())

func _resolve_active_map_id(map_ids: Array) -> String:
	var play_id := GameData.get_active_play_map_id()
	if not play_id.is_empty() and map_ids.has(play_id):
		_active_map_id = play_id
		return play_id
	if not _active_map_id.is_empty() and map_ids.has(_active_map_id):
		if str(MapData.get_by_id(_active_map_id).get("parentMapId", "")).is_empty():
			return _active_map_id
	for map_id_variant in map_ids:
		var entry := MapData.get_by_id(str(map_id_variant))
		if not entry.is_empty() and str(entry.get("parentMapId", "")).is_empty():
			_active_map_id = str(map_id_variant)
			return _active_map_id
	_active_map_id = str(map_ids[0])
	return _active_map_id

func _current_map_id() -> String:
	return str(GameData.get_session_display_map(_active_map_id).get("displayMap", {}).get("id", ""))

# ---------------------------------------------------------------------------
# Interactions
# ---------------------------------------------------------------------------

func _on_map_selected(map_id: String) -> void:
	_active_map_id = map_id
	refresh()

func _on_tool_selected(tool: Dictionary) -> void:
	_tool = tool
	refresh()

func _on_mode_selected(mode: String) -> void:
	if mode == _mode or _active_map_id.is_empty():
		return
	GameData.set_map_render_mode_override(_active_map_id, mode)
	refresh()

func _on_snap_toggled(enabled: bool) -> void:
	_snap = enabled
	stage.set_snap_to_grid(enabled)

func _owned_member_id() -> String:
	if _is_gm:
		return ""
	if MultiplayerManager.is_p2p_active():
		return str(MultiplayerManager.get_my_party_member(GameData.active_game).get("id", ""))
	for member_variant in GameData.active_game.get("party", []):
		if typeof(member_variant) != TYPE_DICTIONARY:
			continue
		var member: Dictionary = member_variant
		if bool(member.get("isPlayer", false)) or bool(member.get("isHuman", false)):
			return str(member.get("id", ""))
	return ""

func _on_cell_clicked(x: int, y: int) -> void:
	var map_id := _current_map_id()
	if map_id.is_empty():
		return
	if str(_tool.get("mode", "")) == SessionToolRegistry.DOOR:
		notice_requested.emit("Aucune porte ici.")
		return
	if not SessionToolRegistry.is_place_tool(_tool):
		return
	# Delta réseau : on n'envoie que l'opération (le MJ valide/diffuse), jamais
	# l'état complet de la partie.
	var mode := str(_tool.get("mode", ""))
	var op := {
		"type": GameData.MAP_OP_ERASE if mode == SessionToolRegistry.ERASE else GameData.MAP_OP_PLACE,
		"x": float(x), "y": float(y),
		"tool": SessionToolRegistry.to_simple_tool(_tool),
	}
	if not GameData.submit_map_op(map_id, op):
		notice_requested.emit("Action refusée ou indisponible.")
	refresh()

func _on_grid_clicked(gx: float, gy: float, tool: Dictionary) -> void:
	var map_id := _current_map_id()
	if map_id.is_empty():
		return
	var effective := tool if not tool.is_empty() else _tool
	if str(effective.get("mode", "")) == SessionToolRegistry.MOVE:
		_move_selected_token(gx, gy)
		return
	if not SessionToolRegistry.is_place_tool(effective):
		return
	GameData.apply_complex_map_click(map_id, gx, gy, tool)
	refresh()

# ===========================================================================
# Outil « Déplacer » (clic / clavier) + collisions + transitions de zone
# Re-port des fonctionnalités branche courante (5c782e8, 11f0766, 9eed607).
# ===========================================================================

## Outil « Déplacer » : clic vers une case pour le personnage sélectionné
## (sinon le personnage actif du tour). Le franchissement de bord reste géré.
func _move_selected_token(gx: float, gy: float) -> void:
	var map_id := _current_map_id()
	if map_id.is_empty():
		return
	var token_id := _selected_token_for_move(map_id)
	if token_id.is_empty():
		notice_requested.emit("Sélectionnez un personnage à déplacer.")
		return
	if _cell_has_other_token(map_id, gx, gy, token_id):
		notice_requested.emit("Cette case est déjà occupée.")
		return
	if _cell_blocked_by_building(map_id, gx, gy):
		notice_requested.emit("Un mur ou un bâtiment bloque le passage.")
		return
	_on_token_moved(token_id, gx, gy)

func _selected_token_for_move(map_id: String) -> String:
	var token_id := GameData.get_selected_token_id(map_id)
	if not token_id.is_empty():
		return token_id
	var active: Dictionary = GameData.get_active_member()
	var member_id := str(active.get("id", ""))
	if member_id.is_empty():
		return ""
	for tok_variant in GameData.get_map_play_tokens(map_id):
		if not tok_variant is Dictionary:
			continue
		var tok: Dictionary = tok_variant
		if str(tok.get("kind", "")) == "member" and str(tok.get("memberId", "")) == member_id:
			return str(tok.get("id", ""))
	return ""

## Déplacement au clavier (flèches) du personnage sélectionné, case par case.
func _move_selected_step(direction: Vector2i) -> void:
	var map_id := _current_map_id()
	if map_id.is_empty() or direction == Vector2i.ZERO:
		return
	var token_id := _selected_token_for_move(map_id)
	if token_id.is_empty():
		notice_requested.emit("Sélectionnez un personnage à déplacer.")
		return
	var token: Dictionary = GameData.find_map_token(map_id, token_id)
	var pos := Vector2i(roundi(float(token.get("x", 0.0))), roundi(float(token.get("y", 0.0))))
	var map := MapData.get_by_id(map_id)
	var target := Vector2i(
		clampi(pos.x + direction.x, 0, maxi(0, int(map.get("width", 1)) - 1)),
		clampi(pos.y + direction.y, 0, maxi(0, int(map.get("height", 1)) - 1)))
	if target == pos:
		return
	if _cell_has_other_token(map_id, float(target.x), float(target.y), token_id):
		notice_requested.emit("Cette case est déjà occupée.")
		return
	if _cell_blocked_by_building(map_id, float(target.x), float(target.y)):
		notice_requested.emit("Un mur ou un bâtiment bloque le passage.")
		return
	_on_token_moved(token_id, float(target.x), float(target.y))

## Vrai si une figurine est bloquée par un mur/bâtiment 3D à cette case.
func _cell_blocked_by_building(map_id: String, gx: float, gy: float) -> bool:
	var map := MapData.get_by_id(map_id)
	if map.is_empty():
		return false
	for mesh_variant in map.get("meshes", []):
		if not mesh_variant is Dictionary:
			continue
		var mesh: Dictionary = mesh_variant
		var path := str(mesh.get("asset", ""))
		if not path.contains("/buildings/"):
			continue
		var file_name := path.get_file().to_lower()
		if file_name.begins_with("toit") or file_name.begins_with("cheminee") \
				or file_name.begins_with("clocheton") or file_name.begins_with("porte_") \
				or file_name.begins_with("fenetre") or file_name.begins_with("auvent") \
				or file_name.begins_with("balcon") or file_name.begins_with("colombage") \
				or file_name.begins_with("escalier"):
			continue
		var width := float(mesh.get("w", 0.0))
		var depth := float(mesh.get("h", 0.0))
		if width <= 0.0 or depth <= 0.0:
			continue
		var display: Dictionary = mesh.get("display", {}) if mesh.get("display") is Dictionary else {}
		var rotation := deg_to_rad(float(display.get("rotation", 0.0)))
		var offset := Vector2(gx - float(mesh.get("x", 0.0)), gy - float(mesh.get("y", 0.0)))
		var along := Vector2(cos(rotation), sin(rotation))
		var front := Vector2(-sin(rotation), cos(rotation))
		var local_x := absf(offset.dot(along))
		var local_y := absf(offset.dot(front))
		if local_x <= width * 0.5 + 0.15 and local_y <= depth * 0.5 + 0.15:
			return true
	# Murs procéduraux : blocage le long du tracé, épaisseur comprise.
	for mesh_variant in map.get("meshes", []):
		if not mesh_variant is Dictionary:
			continue
		var mesh: Dictionary = mesh_variant
		var proc_asset := str(mesh.get("asset", ""))
		if proc_asset != "procedural://wall" and proc_asset != "procedural://fence":
			continue
		var points: Array = mesh.get("points", [])
		if points.size() < 2:
			continue
		var origin := Vector2(float(mesh.get("x", 0.0)), float(mesh.get("y", 0.0)))
		var radius := maxf(0.25, float(mesh.get("thickness", 0.7)) * 0.5 + 0.25) \
			if proc_asset == "procedural://wall" else 0.35
		for i in range(points.size() - 1):
			var a := origin + _mesh_point_to_vector(points[i])
			var b := origin + _mesh_point_to_vector(points[i + 1])
			if _distance_to_segment(Vector2(gx, gy), a, b) <= radius:
				return true
	return false

func _mesh_point_to_vector(value) -> Vector2:
	if value is Vector2:
		return value
	if value is Array and (value as Array).size() >= 2:
		return Vector2(float(value[0]), float(value[1]))
	return Vector2.ZERO

func _distance_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq < 0.000001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)

func _cell_has_other_token(map_id: String, gx: float, gy: float, exclude_id: String) -> bool:
	for tok_variant in GameData.get_map_play_tokens(map_id):
		if not tok_variant is Dictionary:
			continue
		var tok: Dictionary = tok_variant
		if str(tok.get("id", "")) == exclude_id or bool(tok.get("hidden", false)):
			continue
		if Vector2(float(tok.get("x", 0.0)), float(tok.get("y", 0.0))).distance_to(Vector2(gx, gy)) < 0.6:
			return true
	return false

## Petite réplique de PNJ au clic (façon Dofus) selon son rôle.
func _npc_line(label: String) -> String:
	var low := label.to_lower()
	if low.contains("marchand"):
		return "Des marchandises fraîches de Valbois ! Regardez, goûtez."
	if low.contains("garde"):
		return "Circulez, la place est sûre… pour l'instant."
	if low.contains("tavern") or low.contains("auberge"):
		return "Bienvenue à la Taverne du Corbeau, l'auberge est ouverte !"
	if low.contains("village"):
		return "On dit qu'une charrette bloque l'entrée nord. Méfiez-vous."
	if low.contains("forgeron"):
		return "Le fer chante encore sous le marteau, approchez !"
	return "Bienvenue à Valbois, voyageur."

## Fond noir progressif entre deux zones (courbe douce, durée asymétrique).
func _fade_to(alpha: float) -> void:
	if _fade == null:
		_fade = ColorRect.new()
		_fade.color = Color(0, 0, 0, 0)
		_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fade.visible = false
		get_tree().root.add_child(_fade)
		_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.visible = true
	var duration := FADE_IN_SECONDS if alpha > 0.5 else FADE_OUT_SECONDS
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_fade, "color:a", alpha, duration)
	await tween.finished
	if alpha <= 0.01:
		_fade.visible = false

## Pulsation de cadrage à l'arrivée sur une carte (léger « breathe » de zoom).
func _play_arrival_feedback() -> void:
	if stage != null and stage.has_method("play_arrival_pulse"):
		stage.play_arrival_pulse(ARRIVAL_PULSE_STRENGTH)

## Vrai pendant un fondu / voyage de zone (tests, captures, entrées à ignorer).
func is_transitioning() -> bool:
	return _transitioning

## Flèches du clavier : pas à pas du personnage sélectionné (outils Déplacer).
func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
		var dir := Vector2i.ZERO
		if key.keycode == KEY_LEFT:
			dir = Vector2i(-1, 0)
		elif key.keycode == KEY_RIGHT:
			dir = Vector2i(1, 0)
		elif key.keycode == KEY_UP:
			dir = Vector2i(0, -1)
		else:
			dir = Vector2i(0, 1)
		_tool = SessionToolRegistry.make(SessionToolRegistry.MOVE)
		_move_selected_step(dir)
		get_viewport().set_input_as_handled()
	elif key.keycode == KEY_D:
		_tool = SessionToolRegistry.make(SessionToolRegistry.MOVE)
		refresh()
		get_viewport().set_input_as_handled()

func _on_inspect_requested(info: Dictionary) -> void:
	var map_id := _current_map_id()
	var token_id := str(info.get("token_id", ""))
	if not map_id.is_empty() and not token_id.is_empty():
		GameData.set_selected_token_id(map_id, token_id)
	elif not map_id.is_empty() and str(info.get("kind", "")) == "":
		GameData.set_selected_token_id(map_id, "")
	_pending_nav = _pending_nav_from_inspect(info)
	_inspect_hint = _hint_for_inspect(info)
	_focus_speaker_from_inspect(info)
	if toolbar:
		toolbar.set_hint(_inspect_hint if not _inspect_hint.is_empty() else SessionToolRegistry.hint(str(_tool.get("mode", SessionToolRegistry.SELECT))))
	if _is_gm:
		_render_toolbar(GameData.active_game, GameData.get_session_display_map(_active_map_id).get("displayMap", {}))

func _on_token_moved(token_id: String, gx: float, gy: float) -> void:
	var map_id := _current_map_id()
	if map_id.is_empty():
		return
	if not GameData.can_session_move_token(map_id, token_id, _is_gm, _owned_member_id()):
		return
	GameData.submit_map_op(map_id, {
		"type": GameData.MAP_OP_MOVE_TOKEN, "tokenId": token_id, "x": gx, "y": gy,
	})
	GameData.save_map_view_state(map_id, stage.get_view_state())
	refresh()

func _on_prop_moved(prop_id: String, gx: float, gy: float) -> void:
	var map_id := _current_map_id()
	if map_id.is_empty() or not _is_gm:
		return
	if GameData.move_map_prop(map_id, prop_id, gx, gy):
		refresh()

func _on_fog_revealed(cells: Array) -> void:
	var map_id := _current_map_id()
	if map_id.is_empty():
		return
	GameData.submit_map_op(map_id, { "type": GameData.MAP_OP_FOG_REVEAL, "cells": cells })
	refresh()

func _on_fog_hidden(cells: Array) -> void:
	var map_id := _current_map_id()
	if map_id.is_empty():
		return
	GameData.submit_map_op(map_id, { "type": GameData.MAP_OP_FOG_HIDE, "cells": cells })
	refresh()

## Outil « Porte » : bascule l'état, recalcule la ligne de vue, sauvegarde/sync.
func _on_door_toggle_requested(door_id: String) -> void:
	var map_id := _current_map_id()
	if map_id.is_empty() or door_id.is_empty() or not _is_gm:
		return
	var target_open := not GameData.is_door_open(map_id, door_id)
	if not GameData.submit_map_op(map_id, {
		"type": GameData.MAP_OP_DOOR, "doorId": door_id, "open": target_open,
	}):
		notice_requested.emit("Impossible de basculer cette porte.")
		return
	notice_requested.emit("Porte %s." % ("ouverte" if target_open else "fermée"))
	refresh()

func _on_token_selected(token_id: String) -> void:
	var map_id := _current_map_id()
	GameData.set_selected_token_id(map_id, token_id)
	if token_id.is_empty():
		return
	var tok := GameData.find_map_token(map_id, token_id)
	if tok.is_empty():
		return
	if str(tok.get("kind", "")) == "npc":
		var npc_label := str(tok.get("label", "")).strip_edges()
		if not npc_label.is_empty():
			var line := str(tok.get("dialogue", "")).strip_edges()
			if line.is_empty():
				line = _npc_line(npc_label)
			stage.show_speech(npc_label, line,
				Vector2(float(tok.get("x", 0.0)), float(tok.get("y", 0.0))))
	_on_inspect_requested({
		"kind": str(tok.get("kind", "token")),
		"token_id": token_id,
		"label": str(tok.get("label", tok.get("name", ""))),
		"member_id": str(tok.get("memberId", "")),
		"marker_type": str(tok.get("markerType", "")),
		"role": str(tok.get("role", "")),
	})

func _on_effect_triggered(effect_id: String) -> void:
	if not _is_gm:
		return
	var map_id := _current_map_id()
	if map_id.is_empty():
		return
	GameData.submit_map_op(map_id, {
		"type": GameData.MAP_OP_EFFECT_TRIGGER, "effectId": effect_id, "triggered": true,
	})
	stage.play_effect(effect_id)
	refresh()

func _on_trigger_effects() -> void:
	if not _is_gm:
		return
	var map_id := _current_map_id()
	if map_id.is_empty():
		return
	var selected := GameData.get_selected_token_id(map_id)
	var targets: Array = []
	if selected.is_empty():
		for effect_variant in GameData.get_map_effects(map_id):
			targets.append(str((effect_variant as Dictionary).get("id", "")))
	else:
		targets.append(selected)
	for effect_id in targets:
		if str(effect_id).is_empty():
			continue
		GameData.submit_map_op(map_id, {
			"type": GameData.MAP_OP_EFFECT_TRIGGER, "effectId": str(effect_id), "triggered": true,
		})
		stage.play_effect(str(effect_id))
	for effect_variant in GameData.get_map_effects(map_id):
		var effect: Dictionary = effect_variant
		if bool(effect.get("triggered", false)):
			stage.play_effect(str(effect.get("id", "")))
	refresh()

func _on_area_clicked(area: Dictionary) -> void:
	if area.is_empty():
		return
	_pending_nav = _pending_nav_from_area(area)
	_inspect_hint = _hint_for_inspect({
		"kind": "area",
		"label": str(area.get("label", "")),
		"target_map_id": str(area.get("targetMapId", "")),
	})
	if toolbar:
		toolbar.set_hint(_inspect_hint)
	if _is_gm:
		_render_toolbar(GameData.active_game, GameData.get_session_display_map(_active_map_id).get("displayMap", {}))

func _on_area_activate_requested(area: Dictionary) -> void:
	_enter_area(area)

# ---------------------------------------------------------------------------
# Interactions de lieux (carte simple illustrée)
# ---------------------------------------------------------------------------
#
# Un clic simple sur un lieu portant une interaction déclenche celle-ci ; le
# double-clic et le bouton Entrer gardent la navigation (mode complexe inclus).

func _on_simple_area_activated(area: Dictionary) -> void:
	_run_area_interaction(area)

## Joue l'interaction d'un lieu. Vrai si une interaction a été reconnue.
func _run_area_interaction(area: Dictionary) -> bool:
	if area.is_empty() or _readonly or _player_preview:
		return false
	var map_id := _current_map_id()
	if map_id.is_empty():
		return false
	if not _area_is_activatable(area):
		return false
	var interaction := _area_interaction(area)
	var type := str(interaction.get("type", "none"))
	var effect := str(interaction.get("effect", ""))
	_last_interaction = {
		"areaId": str(area.get("id", "")),
		"type": type,
		"effect": effect,
	}
	match type:
		"message":
			_activate_area_message(area, interaction)
		"effect":
			_activate_area_effect(map_id, area, interaction, effect)
		_:
			return false
	refresh()
	return true

## Normalise une interaction de lieu, que les clés soient plates (document) ou
## déjà regroupées par `MapData.get_area_interaction`.
func _area_interaction(area: Dictionary) -> Dictionary:
	var source: Dictionary = area
	if MapData.has_method("get_area_interaction"):
		var normalized = MapData.get_area_interaction(area)
		if normalized is Dictionary and not (normalized as Dictionary).is_empty():
			source = normalized
	var type := str(source.get("type", source.get("interactionType", "none"))).strip_edges().to_lower()
	if type.is_empty():
		type = "none"
	var out := {
		"type": type,
		"text": str(source.get("text", source.get("interactionText", ""))),
		"speaker": str(source.get("speaker", source.get("interactionSpeaker", ""))),
		"effect": str(source.get("effect", source.get("interactionEffect", ""))).strip_edges().to_lower(),
		"data": {},
	}
	var raw_data = source.get("data", area.get("interactionData", {}))
	if raw_data is Dictionary:
		out["data"] = (raw_data as Dictionary).duplicate(true)
	return out

## Un lieu masqué ne s'active pas par l'API de test : le moteur ne le propose
## déjà pas au clic (`MapData.get_area_at` ignore `hidden`).
func _area_is_activatable(area: Dictionary) -> bool:
	if bool(area.get("hidden", false)):
		return false
	var interaction := _area_interaction(area)
	var type := str(interaction.get("type", "none"))
	if type.is_empty() or type == "none":
		return false
	if type == "effect":
		return not str(interaction.get("effect", "")).is_empty()
	return type == "message"

func _area_label(area: Dictionary) -> String:
	var label := str(area.get("label", "")).strip_edges()
	if label.is_empty():
		label = str(area.get("name", "")).strip_edges()
	return label if not label.is_empty() else "Lieu"

## Données d'effet d'une interaction normalisée (jamais nulles).
func _effect_data(interaction: Dictionary) -> Dictionary:
	var data = interaction.get("data", {})
	return (data as Dictionary) if data is Dictionary else {}

func _activate_area_message(area: Dictionary, interaction: Dictionary) -> void:
	var text := str(interaction.get("text", "")).strip_edges()
	if text.is_empty():
		notice_requested.emit("Interaction vide.")
		return
	var speaker := str(interaction.get("speaker", "")).strip_edges()
	if speaker.is_empty():
		speaker = _area_label(area)
	# Journal + bulle/cinématique : la coquille décide selon la longueur
	# (`_maybe_show_speech`). Type « npc » = canal des répliques de lieu.
	GameData.add_log_entry(speaker, "« %s »" % text, "npc")

func _activate_area_effect(map_id: String, area: Dictionary, interaction: Dictionary, effect: String) -> void:
	match effect:
		"reveal_fog":
			_activate_reveal_fog(map_id, area, interaction)
		"roll":
			_activate_area_roll(area, interaction)
		"show_object":
			_activate_show_object(area, interaction)
		_:
			notice_requested.emit("Effet de lieu inconnu.")

## Brouillard : le MJ (hôte) fait autorité, un client ne modifie que sa vue.
func _activate_reveal_fog(map_id: String, area: Dictionary, interaction: Dictionary) -> void:
	if MultiplayerManager.is_p2p_active() and not MultiplayerManager.is_p2p_host():
		notice_requested.emit("Seul le MJ peut révéler cette zone.")
		return
	var data := _effect_data(interaction)
	var radius := int(data.get("radius", 2))
	if radius <= 0:
		radius = 2
	var cells: Array = GameData.reveal_fog_around(
		map_id, float(area.get("x", 0.0)), float(area.get("y", 0.0)), radius
	)
	if cells.is_empty():
		notice_requested.emit("Rien à révéler ici.")
		return
	# Même chemin que `_on_fog_revealed` : une opération, sauvegarde + diffusion.
	GameData.submit_map_op(map_id, { "type": GameData.MAP_OP_FOG_REVEAL, "cells": cells })
	notice_requested.emit("Zone révélée.")

func _activate_area_roll(area: Dictionary, interaction: Dictionary) -> void:
	var data := _effect_data(interaction)
	var dice := str(data.get("dice", "")).strip_edges()
	if dice.is_empty():
		dice = "1d20"
	notice_requested.emit("%s — jet de %s." % [_area_label(area), dice])
	interaction_dice_requested.emit(dice)

func _activate_show_object(area: Dictionary, interaction: Dictionary) -> void:
	var data := _effect_data(interaction)
	var label := str(data.get("objectLabel", "")).strip_edges()
	if label.is_empty():
		label = _area_label(area)
	var card := {
		"label": label,
		"text": str(data.get("objectText", "")),
		"image": str(data.get("objectImage", "")),
	}
	_object_card_open = true
	object_card_requested.emit(card)
	# Trace légère dans le journal : le détail vit dans la carte objet.
	GameData.add_log_entry("Objet", label, "system")

func _on_enter_requested() -> void:
	if _pending_nav.is_empty():
		return
	if str(_pending_nav.get("action", "")) == "enter_area":
		_enter_area(_pending_nav.get("area", {}))
	elif str(_pending_nav.get("action", "")) == "enter_local":
		_on_navigation_requested("enter_local", _pending_nav.get("data", {}))
	elif str(_pending_nav.get("action", "")) == "exit_world":
		_on_navigation_requested("exit_world", {})

func _enter_area(area: Dictionary) -> void:
	# En P2P, seul le MJ change de lieu (sinon chaque client diverge).
	if MultiplayerManager.is_p2p_active() and not MultiplayerManager.is_p2p_host():
		notice_requested.emit("Seul le maître de jeu peut changer de lieu.")
		if toolbar:
			toolbar.set_hint("Seul le MJ peut entrer dans un lieu en réseau.")
		return
	var map_id := _current_map_id()
	var area_id := str(area.get("id", _pending_nav.get("area_id", "")))
	if map_id.is_empty() or area_id.is_empty():
		return
	if GameData.enter_area(map_id, area_id):
		_pending_nav = {}
		refresh()
	else:
		notice_requested.emit("Impossible d'entrer dans ce lieu.")

func _on_area_hovered(area: Dictionary) -> void:
	if area.is_empty():
		if not _inspect_hint.is_empty():
			toolbar.set_hint(_inspect_hint)
		else:
			toolbar.set_hint(SessionToolRegistry.hint(str(_tool.get("mode", SessionToolRegistry.SELECT))))
		return
	var label := str(area.get("label", "")).strip_edges()
	if label.is_empty() and (area.has("radius") or str(area.get("shape", "")) != ""):
		label = "Zone"
	if label.is_empty():
		return
	var linked := not str(area.get("targetMapId", "")).is_empty()
	toolbar.set_hint(("Lieu « %s » — double-clic ou Entrer pour y aller." % label) if linked else label)

func _on_navigation_requested(action: String, data: Dictionary) -> void:
	if action == "enter_local":
		GameData.enter_local_map(
			_active_map_id, int(data.get("x", 0)), int(data.get("y", 0)), str(data.get("targetMapId", ""))
		)
	elif action == "enter_area":
		GameData.enter_area(_current_map_id(), str(data.get("areaId", "")))
	elif action == "exit_world":
		GameData.exit_to_world_map()
	_pending_nav = {}
	refresh()

func _pending_nav_from_inspect(info: Dictionary) -> Dictionary:
	var marker_type := str(info.get("marker_type", ""))
	if marker_type == "exit":
		return {
			"action": "exit_world",
			"label": str(info.get("label", "Sortie")),
			"can_enter": true,
			"hint": "Sortie « %s » — double-clic ou Entrer pour quitter." % str(info.get("label", "Sortie")),
		}
	if str(info.get("kind", "")) == "area" and not str(info.get("target_map_id", "")).is_empty():
		return {
			"action": "enter_area",
			"area": { "id": str(info.get("area_id", "")), "label": str(info.get("label", "")), "targetMapId": str(info.get("target_map_id", "")) },
			"area_id": str(info.get("area_id", "")),
			"label": str(info.get("label", "Lieu")),
			"can_enter": true,
			"hint": "Lieu « %s » — double-clic ou Entrer pour y aller." % str(info.get("label", "Lieu")),
		}
	return {}

func _pending_nav_from_area(area: Dictionary) -> Dictionary:
	var label := str(area.get("label", "Lieu")).strip_edges()
	var target := str(area.get("targetMapId", ""))
	if target.is_empty():
		return {}
	return {
		"action": "enter_area",
		"area": area,
		"area_id": str(area.get("id", "")),
		"label": label,
		"can_enter": true,
		"hint": "Lieu « %s » — double-clic ou Entrer pour y aller." % label,
	}

func _hint_for_inspect(info: Dictionary) -> String:
	var label := str(info.get("label", "")).strip_edges()
	var kind := str(info.get("kind", ""))
	var marker_type := str(info.get("marker_type", ""))
	if kind == "member" or not str(info.get("member_id", "")).is_empty():
		return ("%s — sélectionné. Glisser pour déplacer." % label) if not label.is_empty() else "Personnage sélectionné."
	if kind == "npc" or marker_type == "npc":
		return ("%s — glisser pour déplacer, ou Faire parler dans la console." % label) if not label.is_empty() else "PNJ — glisser pour déplacer."
	if kind == "prop":
		return ("%s — glisser pour déplacer." % label) if not label.is_empty() else "Décor — glisser pour déplacer."
	if kind == "area":
		if str(info.get("target_map_id", "")).is_empty():
			return ("Lieu « %s »." % label) if not label.is_empty() else "Lieu."
		return "Lieu « %s » — double-clic ou Entrer pour y aller." % label
	if kind == "marker":
		if marker_type == "danger":
			return ("Repère Danger « %s » — sélectionné (ce n'est pas un combat)." % label) if not label.is_empty() else "Repère Danger — sélectionné (ce n'est pas un combat)."
		if marker_type == "exit":
			return "Sortie « %s » — double-clic ou Entrer pour quitter." % (label if not label.is_empty() else "Sortie")
		if marker_type == "party":
			return ("Repère de groupe « %s » — sélectionné." % label) if not label.is_empty() else "Repère de groupe — sélectionné."
		return ("Repère « %s » — sélectionné." % label) if not label.is_empty() else "Repère sélectionné."
	if kind.is_empty():
		return SessionToolRegistry.hint(str(_tool.get("mode", SessionToolRegistry.SELECT)))
	return ("%s — sélectionné." % label) if not label.is_empty() else ""

func _focus_speaker_from_inspect(info: Dictionary) -> void:
	if not _is_gm:
		return
	var kind := str(info.get("kind", ""))
	var marker_type := str(info.get("marker_type", ""))
	if kind != "npc" and marker_type != "npc":
		return
	var label := str(info.get("label", "")).strip_edges()
	if label.is_empty():
		return
	speaker_focus_requested.emit(label)

# ---------------------------------------------------------------------------
# Pilotage UI (simulateur / tests) — mêmes chemins que la souris
# ---------------------------------------------------------------------------

func ui_select_tool(tool: Dictionary) -> void:
	_on_tool_selected(tool)

func ui_select_select_tool() -> void:
	ui_select_tool(SessionToolRegistry.make(SessionToolRegistry.SELECT))

func ui_move_token(token_id: String, gx: float, gy: float) -> void:
	_on_token_moved(token_id, gx, gy)

## Active un lieu comme un clic simple : même chemin que le moteur (résolution
## du lieu par id dans la carte affichée, puis interaction).
func ui_activate_area(area_id: String) -> bool:
	var aid := area_id.strip_edges()
	if aid.is_empty():
		return false
	var map_id := _current_map_id()
	if map_id.is_empty():
		return false
	var area := MapData.get_area(MapData.get_by_id(map_id), aid)
	if area.is_empty():
		return false
	return _run_area_interaction(area)

## La coquille signale que la carte objet s'est fermée.
func notify_object_card_closed() -> void:
	_object_card_open = false

func is_object_card_open() -> bool:
	return _object_card_open

func ui_click_grid(gx: float, gy: float) -> void:
	_on_grid_clicked(gx, gy, _tool)

func ui_prepare_enter_area(area_id: String) -> bool:
	var map_id := _current_map_id()
	if map_id.is_empty() or area_id.is_empty():
		return false
	var area := MapData.get_area(MapData.get_by_id(map_id), area_id)
	if area.is_empty():
		return false
	_on_area_clicked(area)
	_render_toolbar(GameData.active_game, GameData.get_session_display_map(_active_map_id).get("displayMap", {}))
	return not _pending_nav.is_empty()

func ui_press_enter() -> void:
	_on_enter_requested()

func ui_press_back() -> void:
	if navigator != null:
		navigator.get_node("%BtnBack").pressed.emit()

func ui_press_toolbar_enter_button() -> bool:
	if toolbar == null:
		return false
	var row: Control = toolbar.get_node("%ToolRow")
	for child in row.get_children():
		if child is Button and str(child.text) == "Entrer":
			(child as Button).pressed.emit()
			return true
	ui_press_enter()
	return true

func current_display_map_id() -> String:
	return _current_map_id()
