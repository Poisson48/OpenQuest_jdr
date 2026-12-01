extends SceneTree

## Carte 2D simple — démo monde `demo-valbois-monde` :
## données (liens monde ↔ local), navigation aller-retour, brouillard de monde
## et rendu pixel sans crash. Headless (ligne PASS, exit 0).

const WORLD_ID := "demo-valbois-monde"
const VILLAGE_ID := "demo-village-simple"
const BRUMEVAL_ID := "demo-crypte-brumeval"

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var md: Node = get_root().get_node("MapData")
	var gd: Node = get_root().get_node("GameData")
	gd.reload_builtin_scenarios()

	var world: Dictionary = md.get_by_id(WORLD_ID)
	_assert("world_present", not world.is_empty())
	if world.is_empty():
		_finish()
		return
	_assert("world_kind", str(world.get("mapKind", "")) == "world")
	_assert("world_simple", str(world.get("renderMode", "simple")) == "simple")
	_assert("world_size", int(world.get("width", 0)) == 36 and int(world.get("height", 0)) == 24)
	_assert("world_fog_enabled", bool(world.get("fogEnabled", false)))
	var tiles: Array = world.get("tiles", [])
	_assert("world_tiles", tiles.size() == 36 * 24)
	for terrain in ["ocean", "coast", "plains", "hills", "mountain", "snow", "swamp", "desert", "city"]:
		_assert("world_has_%s" % terrain, tiles.has(terrain))

	# --- Liens monde → local -------------------------------------------------
	var links: Array = world.get("locationLinks", [])
	_assert("world_links_count", links.size() >= 2)
	var targets: Dictionary = {}
	for link_variant in links:
		var link: Dictionary = link_variant
		targets[str(link.get("targetMapId", ""))] = true
		_assert("world_link_target_exists_%s" % str(link.get("targetMapId", "")), not md.get_by_id(str(link.get("targetMapId", ""))).is_empty())
	_assert("world_link_village", targets.has(VILLAGE_ID))
	_assert("world_link_brumeval", targets.has(BRUMEVAL_ID))

	var back_links: Array = md.get_world_links_to_map(VILLAGE_ID)
	var found := false
	for entry_variant in back_links:
		var entry: Dictionary = entry_variant
		if str(entry.get("worldMapId", "")) == WORLD_ID:
			found = true
	_assert("village_backlink_world", found)
	_assert("location_link_at", not md.get_location_link_at(world, 10, 10).is_empty())

	# --- Navigation monde → local → monde -----------------------------------
	gd.active_game = {
		"id": "test-world-nav",
		"status": "playing",
		"scenarioId": "demo-valbois",
		"mapIds": [WORLD_ID, VILLAGE_ID],
		"party": [{
			"id": "hero-1", "name": "Aria", "isPlayer": true, "isHuman": true,
		}],
		"mapPlayState": {},
		"mapNavigation": { "view": "world", "localMapId": null, "areaStack": [] },
	}
	gd.ensure_map_play_state()
	gd.init_all_world_map_fog()
	gd._ensure_party_tokens_on_world_maps()
	_assert("world_token_seeded", gd.get_member_token_position(WORLD_ID, "hero-1").x >= 0)

	var explored_before: int = gd.get_explored_cells(WORLD_ID).size()
	_assert("world_fog_seeded", explored_before > 0)
	gd.reveal_world_at(WORLD_ID, 20, 12, 2)
	_assert("world_fog_reveal", gd.get_explored_cells(WORLD_ID).size() > explored_before)

	gd.enter_local_map(WORLD_ID, 10, 10, VILLAGE_ID)
	var nav: Dictionary = gd.active_game.get("mapNavigation", {})
	_assert("nav_local_view", str(nav.get("view", "")) == "local")
	_assert("nav_local_map", str(nav.get("localMapId", "")) == VILLAGE_ID)
	_assert("nav_local_map_in_ids", (gd.active_game.get("mapIds", []) as Array).has(VILLAGE_ID))
	var display: Dictionary = gd.get_session_display_map(WORLD_ID)
	var display_map: Dictionary = display.get("displayMap", {})
	_assert("nav_display_village", str(display_map.get("id", "")) == VILLAGE_ID)

	gd.exit_to_world_map()
	nav = gd.active_game.get("mapNavigation", {})
	_assert("nav_world_view", str(nav.get("view", "")) == "world")
	var world_display: Dictionary = gd.get_session_display_map(WORLD_ID)
	_assert("nav_display_world", str((world_display.get("displayMap", {}) as Dictionary).get("id", "")) == WORLD_ID)

	# --- Rendu pixel de la carte monde (SubViewport headless) ----------------
	await _render_world(world)

	_finish()

func _render_world(world: Dictionary) -> void:
	var host := SubViewport.new()
	host.size = Vector2i(800, 600)
	host.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(host)
	var imap: Control = load("res://scripts/maps/simple_map_renderer.gd").new()
	host.add_child(imap)
	imap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var explored: Array = []
	var w := int(world.get("width", 0))
	var h := int(world.get("height", 0))
	for y in range(h):
		for x in range(w):
			explored.append("%d,%d" % [x, y])
	imap.configure(world, [], [], explored, "oneshot", false, {}, [], [], [], [], [], [])
	for _i in range(6):
		await process_frame
	_assert("world_pixel_active", imap.is_pixel_art_active())
	_assert("world_draw_ran", imap.get_draw_count() > 0)
	_assert("world_cell_size_positive", imap.get_cell_size() > 0)
	await process_frame
	host.queue_free()
	await process_frame

func _assert(label: String, ok: bool) -> void:
	print(("OK " if ok else "FAIL ") + label)
	if not ok:
		_failed = true

func _finish() -> void:
	print("simple_world_navigation_test:", "FAIL" if _failed else "PASS")
	quit(1 if _failed else 0)
