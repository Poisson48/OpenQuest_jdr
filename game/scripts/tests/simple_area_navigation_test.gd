extends SceneTree

## Carte 2D simple — navigation par lieux (village → auberge → retour) et rendu
## de l'intérieur. Headless (ligne PASS, exit 0).

const VILLAGE_ID := "demo-village-simple"
const AUBERGE_ID := "demo-auberge-simple"
const AREA_AUBERGE := "area-auberge"
const AREA_SORTIE := "area-sortie-auberge"

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var md: Node = get_root().get_node("MapData")
	var gd: Node = get_root().get_node("GameData")
	gd.reload_builtin_scenarios()

	var village: Dictionary = md.get_by_id(VILLAGE_ID)
	var auberge: Dictionary = md.get_by_id(AUBERGE_ID)
	_assert("village_present", not village.is_empty())
	_assert("auberge_present", not auberge.is_empty())
	if auberge.is_empty() or village.is_empty():
		_finish()
		return
	_assert("auberge_local", str(auberge.get("mapKind", "")) == "local")
	_assert("auberge_simple", str(auberge.get("renderMode", "simple")) == "simple")
	_assert("auberge_parent", str(auberge.get("parentMapId", "")) == VILLAGE_ID)
	_assert("auberge_tiles", (auberge.get("tiles", []) as Array).size() == 16 * 12)
	_assert("auberge_has_wall", (auberge.get("tiles", []) as Array).has("wall"))
	_assert("auberge_has_floor", (auberge.get("tiles", []) as Array).has("floor"))
	_assert("auberge_props", (auberge.get("props", []) as Array).size() >= 15)
	_assert("auberge_los", bool(auberge.get("losEnabled", false)))
	_assert("auberge_fog", bool(auberge.get("fogEnabled", false)))
	_assert("auberge_walls", (auberge.get("walls", []) as Array).size() >= 6)
	var auberge_tokens: Array = (auberge.get("playDefaults", {}) as Dictionary).get("tokens", [])
	_assert("auberge_tokens", auberge_tokens.size() >= 3)
	var has_vision_token := false
	for tok_variant in auberge_tokens:
		var tok: Dictionary = tok_variant
		if str(tok.get("kind", "")) == "member" and not str(tok.get("memberId", "")).is_empty():
			has_vision_token = true
	_assert("auberge_vision_token", has_vision_token)

	var area: Dictionary = md.get_area(village, AREA_AUBERGE)
	_assert("village_area_auberge", not area.is_empty())
	_assert("village_area_target", str(area.get("targetMapId", "")) == AUBERGE_ID)
	var child_ids: Array = []
	for child in md.get_child_maps(VILLAGE_ID):
		child_ids.append(str((child as Dictionary).get("id", "")))
	_assert("child_maps_include_auberge", child_ids.has(AUBERGE_ID))
	_assert("auberge_exit_area", not md.get_area(auberge, AREA_SORTIE).is_empty())
	_assert("auberge_exit_target", str(md.get_area(auberge, AREA_SORTIE).get("targetMapId", "")) == VILLAGE_ID)

	# Navigation : village → auberge → retour village.
	gd.active_game = {
		"id": "test-area-nav",
		"status": "playing",
		"scenarioId": "demo-valbois",
		"mapIds": [VILLAGE_ID, AUBERGE_ID],
		"party": [{ "id": "hero-1", "name": "Aria", "isPlayer": true, "isHuman": true }],
		"mapPlayState": {},
		"mapNavigation": { "view": "world", "localMapId": null, "areaStack": [] },
	}
	gd.ensure_map_play_state()
	gd.clear_area_stack()
	_assert("enter_auberge", gd.enter_area(VILLAGE_ID, AREA_AUBERGE))
	var stack: Array = gd.get_area_stack()
	_assert("area_stack_size", stack.size() == 1)
	_assert("area_stack_map", str((stack[stack.size() - 1] as Dictionary).get("mapId", "")) == AUBERGE_ID)
	_assert("current_area_map", gd.get_current_area_map_id(VILLAGE_ID) == AUBERGE_ID)
	var display: Dictionary = gd.get_session_display_map(VILLAGE_ID)
	_assert("display_auberge", str((display.get("displayMap", {}) as Dictionary).get("id", "")) == AUBERGE_ID)
	_assert("exit_area_back", gd.exit_area())
	_assert("current_area_back", gd.get_current_area_map_id(VILLAGE_ID) == VILLAGE_ID)

	# Rendu pixel de l'intérieur (SubViewport headless).
	await _render_interior(auberge)

	_finish()

func _render_interior(auberge: Dictionary) -> void:
	var host := SubViewport.new()
	host.size = Vector2i(800, 600)
	host.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(host)
	var imap: Control = load("res://scripts/maps/simple_map_renderer.gd").new()
	host.add_child(imap)
	imap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var explored: Array = []
	var w := int(auberge.get("width", 0))
	var h := int(auberge.get("height", 0))
	for y in range(h):
		for x in range(w):
			explored.append("%d,%d" % [x, y])
	imap.configure(auberge, [], [], explored, "oneshot", false, {}, [], [], [], [], [], [])
	for _i in range(6):
		await process_frame
	_assert("interior_pixel_active", imap.is_pixel_art_active())
	_assert("interior_draw_ran", imap.get_draw_count() > 0)
	_assert("interior_cell_size", imap.get_cell_size() > 0)
	host.queue_free()
	await process_frame

func _assert(label: String, ok: bool) -> void:
	print(("OK " if ok else "FAIL ") + label)
	if not ok:
		_failed = true

func _finish() -> void:
	print("simple_area_navigation_test:", "FAIL" if _failed else "PASS")
	quit(1 if _failed else 0)
