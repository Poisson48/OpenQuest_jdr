extends RefCounted

## Navigation de la zone carte de session.
##
## Extrait de `map_workspace.gd` (V3, round 9) : cadrage du groupe (G), carte du
## monde (M) et voyage rapide entre zones, fondus et titres d'arrivée, onglets
## du navigateur et échelle, mini-carte et boussole de sorties, focus d'un
## orateur. Aucun changement de comportement ni de raccourci.
##
## La façade `MapWorkspacePanel` garde l'état (`_active_map_id`,
## `_transitioning`) et les nœuds de chrome ; ce module lit/écrit via `_host`.

const WorldNavigationScript := preload("res://scripts/session/world_navigation.gd")

## Fondu de zone : durées et courbe (feedback doux façon Dofus).
const FADE_IN_SECONDS := 0.22
const FADE_OUT_SECONDS := 0.30
const ARRIVAL_PULSE_STRENGTH := 1.0

var _host = null


func setup(host) -> void:
	_host = host


## Recentre la caméra sur le groupe (touche G), ou sur la carte si vide.
func focus_party() -> void:
	var stage = _host.stage
	if stage == null:
		return
	var map_id: String = _host._current_map_id()
	var party_ids: Array = []
	for member_variant in GameData.active_game.get("party", []):
		if member_variant is Dictionary:
			party_ids.append(str((member_variant as Dictionary).get("id", "")))
	var points: Array = []
	for token_variant in GameData.get_map_play_tokens(map_id):
		if not token_variant is Dictionary:
			continue
		var token: Dictionary = token_variant
		if str(token.get("kind", "")) != "member":
			continue
		if not party_ids.is_empty() and not party_ids.has(str(token.get("memberId", ""))):
			continue
		points.append(Vector2(float(token.get("x", 0.0)), float(token.get("y", 0.0))))
	if points.is_empty():
		stage.fit()
		return
	var bounds := Rect2(points[0], Vector2.ZERO)
	for point_variant in points:
		var point: Vector2 = point_variant
		bounds = bounds.expand(point)
	var center := bounds.get_center()
	var half := maxf(3.0, maxf(bounds.size.x, bounds.size.y) * 0.5 + 3.0)
	var focus := Rect2(center - Vector2(half, half), Vector2(half, half) * 2.0)
	if stage.has_method("focus_grid_rect"):
		stage.focus_grid_rect(focus, 1.5)
	else:
		stage.fit()


func toggle_world_map() -> void:
	var world_map = _host._world_map
	if world_map == null:
		return
	world_map.visible = not world_map.visible
	if world_map.visible:
		world_map.refresh()
		world_map.fit_view()


func on_world_zone_selected(map_id: String) -> void:
	if map_id.is_empty() or _host._transitioning:
		return
	if _host._world_map != null:
		_host._world_map.visible = false
	travel_to_zone(map_id)


## Voyage rapide depuis la carte du monde, avec fondu noir.
func travel_to_zone(map_id: String) -> void:
	_host._transitioning = true
	await fade_to(1.0)
	var was_known := GameData.get_discovered_world_zones().has(map_id)
	if GameData.enter_world_zone(map_id):
		_host._active_map_id = map_id
		_host.refresh()
		var title := str(MapData.get_by_id(map_id).get("title", "Zone"))
		_host.notice_requested.emit("Voyage vers %s" % title)
		await flash_zone_title(title, not was_known)
	await fade_to(0.0)
	play_arrival_feedback()
	_host._transitioning = false


## Affiche le nom de la zone au centre pendant le fondu (écran noir).
func flash_zone_title(title: String, is_new: bool = false) -> void:
	var title_lbl = _host._zone_title_lbl
	var new_lbl = _host._zone_new_lbl
	if title_lbl == null:
		return
	title_lbl.text = title
	title_lbl.visible = true
	title_lbl.modulate.a = 0.0
	if new_lbl != null:
		new_lbl.text = "Nouvelle zone découverte" if is_new else ""
		new_lbl.visible = is_new
		new_lbl.modulate.a = 0.0
	var tween_in: Tween = _host.create_tween()
	tween_in.tween_property(title_lbl, "modulate:a", 1.0, 0.18)
	if new_lbl != null and is_new:
		tween_in.parallel().tween_property(new_lbl, "modulate:a", 1.0, 0.18)
	await tween_in.finished
	await _host.get_tree().create_timer(0.55).timeout
	var tween_out: Tween = _host.create_tween()
	tween_out.tween_property(title_lbl, "modulate:a", 0.0, 0.25)
	if new_lbl != null and is_new:
		tween_out.parallel().tween_property(new_lbl, "modulate:a", 0.0, 0.25)
	await tween_out.finished
	title_lbl.visible = false
	if new_lbl != null:
		new_lbl.visible = false


## Fond noir progressif entre deux zones (courbe douce, durée asymétrique).
func fade_to(alpha: float) -> void:
	var fade = _host._fade
	if fade == null:
		return
	fade.visible = true
	var duration := FADE_IN_SECONDS if alpha > 0.5 else FADE_OUT_SECONDS
	var tween: Tween = _host.create_tween()
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(fade, "color:a", alpha, duration)
	await tween.finished
	if alpha <= 0.01:
		fade.visible = false


## Pulsation de cadrage à l'arrivée sur une carte (léger « breathe » de zoom).
func play_arrival_feedback() -> void:
	if _host.stage != null and _host.stage.has_method("play_arrival_pulse"):
		_host.stage.play_arrival_pulse(ARRIVAL_PULSE_STRENGTH)


## Met à jour la mini-carte avec la zone et les pions courants.
func update_minimap(map_id: String) -> void:
	if _host._minimap == null:
		return
	var map := MapData.get_by_id(map_id)
	var tokens: Array = GameData.get_map_play_tokens(map_id)
	var selected := GameData.get_selected_token_id(map_id)
	_host._minimap.configure(map, tokens, selected)


## Boussole de sorties : zones voisines accessibles depuis la zone courante.
func update_exits_hint(display_map: Dictionary, map_id: String) -> void:
	var exits_lbl = _host._exits_lbl
	if exits_lbl == null:
		return
	exits_lbl.text = ""
	var btn_box = _host._exits_btn_box
	if btn_box != null:
		for child in btn_box.get_children():
			btn_box.remove_child(child)
			child.queue_free()
	var world_id := str(display_map.get("worldId", ""))
	if world_id.is_empty():
		return
	var zones: Array = WorldNavigationScript.zones_for_world(maps_for_world(map_id), world_id)
	var zone: Dictionary = {}
	for zone_variant in zones:
		if str((zone_variant as Dictionary).get("id", "")) == map_id:
			zone = zone_variant
			break
	if zone.is_empty():
		return
	var arrows := {"north": "↑ N", "east": "→ E", "south": "↓ S", "west": "← O"}
	var parts: PackedStringArray = PackedStringArray()
	for side in ["north", "east", "south", "west"]:
		var info: Dictionary = WorldNavigationScript.neighbor_on_side(zones, zone, side)
		var target := str(info.get("target", ""))
		if target.is_empty():
			continue
		var target_map: Dictionary = MapData.get_by_id(target)
		var title := str(target_map.get("title", target))
		parts.append("%s %s" % [arrows[side], title])
		if btn_box != null:
			var target_id := target
			var btn := Button.new()
			btn.text = "%s %s" % [arrows[side], title]
			btn.tooltip_text = "Aller à %s" % title
			btn.add_theme_font_size_override("font_size", 12)
			btn.pressed.connect(func(): travel_to_zone(target_id))
			btn_box.add_child(btn)
	if parts.is_empty():
		return
	exits_lbl.text = "🧭 Sorties · (M : carte du monde)"


## Cartes du monde courant (celles de la session + toutes les zones du même monde).
func maps_for_world(current_map_id: String) -> Array:
	var current: Dictionary = MapData.get_by_id(current_map_id)
	var world_id := str(current.get("worldId", ""))
	var out: Array = []
	var seen: Dictionary = {}
	for map_id_variant in GameData.active_game.get("mapIds", []):
		var map: Dictionary = MapData.get_by_id(str(map_id_variant))
		if map.is_empty() or seen.has(str(map.get("id", ""))):
			continue
		out.append(map)
		seen[str(map.get("id", ""))] = true
	if not world_id.is_empty():
		for map_variant in MapData.maps:
			if not map_variant is Dictionary:
				continue
			var map: Dictionary = map_variant
			if str(map.get("worldId", "")) != world_id:
				continue
			var map_id := str(map.get("id", ""))
			if map_id.is_empty() or seen.has(map_id):
				continue
			out.append(map)
			seen[map_id] = true
	return out


func render_navigator(ctx: Dictionary, map_ids: Array, active_id: String) -> void:
	var tabs: Array = []
	if not _host._explore_mode:
		for map_id_variant in map_ids:
			var entry := MapData.get_by_id(str(map_id_variant))
			if entry.is_empty() or not str(entry.get("parentMapId", "")).is_empty():
				continue
			tabs.append({ "id": str(entry.get("id", "")), "title": str(entry.get("title", "Carte")) })
	_host.navigator.set_tabs(tabs, active_id)
	var nav_ctx: Dictionary = ctx.get("navContext", {}).duplicate(true)
	nav_ctx["title"] = str(ctx.get("displayMap", {}).get("title", "Carte"))
	_host.navigator.set_breadcrumb(nav_ctx)


func sync_scale() -> void:
	_host.navigator.set_effective_scale(_host.stage.get_effective_scale())


func resolve_active_map_id(map_ids: Array) -> String:
	var play_id := GameData.get_active_play_map_id()
	if not play_id.is_empty() and map_ids.has(play_id):
		_host._active_map_id = play_id
		return play_id
	if not _host._active_map_id.is_empty() and map_ids.has(_host._active_map_id):
		if str(MapData.get_by_id(_host._active_map_id).get("parentMapId", "")).is_empty():
			return _host._active_map_id
	for map_id_variant in map_ids:
		var entry := MapData.get_by_id(str(map_id_variant))
		if not entry.is_empty() and str(entry.get("parentMapId", "")).is_empty():
			_host._active_map_id = str(map_id_variant)
			return _host._active_map_id
	_host._active_map_id = str(map_ids[0])
	return _host._active_map_id


func current_map_id() -> String:
	return str(GameData.get_session_display_map(_host._active_map_id)
		.get("displayMap", {}).get("id", ""))


func show_npc_speech(speaker: String, text: String) -> void:
	if _host.stage == null:
		return
	var grid := GameData.find_speaker_grid(speaker)
	_host.stage.show_speech(speaker, text, grid)


func focus_speaker(speaker: String) -> void:
	if _host.stage == null:
		return
	var grid := GameData.find_speaker_grid(speaker)
	if grid.x < 0.0:
		return
	if _host.stage.has_method("center_on_grid"):
		_host.stage.center_on_grid(grid.x, grid.y)
