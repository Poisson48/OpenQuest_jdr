extends SceneTree

## Traversée de l'eau (P2.17 du bilan 3D/UI-UX) — profondeur de jeu :
##   - `MapData.water_state` : état d'une case (dry / water / crossing / boat),
##     ponts et chemins ouvrant des passages, barques flottantes ;
##   - règle de table `GameData.set_water_traversal` (free / difficult / blocked)
##     appliquée au déplacement de token, avec journal des traversées difficiles.

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var md = get_root().get_node("MapData")
	var gd = get_root().get_node("GameData")

	# Carte 8x6 : plateau sec (0.8) avec bassin immergé (-0.5 sous niveau 0.5).
	var map: Dictionary = md.create_complex_map("Test eau", "general", "local", 8, 6)
	var map_id: String = map.get("id", "")
	var heights: Array = []
	heights.resize(8 * 6)
	heights.fill(0.8)
	for y in range(1, 5):
		for x in range(1, 7):
			heights[y * 8 + x] = -0.5
	map["terrainHeights"] = heights
	map["waterLevel"] = 0.5
	map["meshes"] = [
		{"id": "pont", "asset": "res://assets/objects3d/terrain/pont_test.glb",
			"x": 2.0, "y": 2.0, "w": 1.0, "h": 1.0},
		{"id": "barque", "asset": "res://assets/objects3d/props/barque.glb",
			"x": 5.0, "y": 3.0, "w": 1.0, "h": 1.0},
	]
	md.update_map(map)

	# --- 1) États de case ------------------------------------------------
	_assert("dry_corner", md.water_state(map, 0.5, 0.5) == "dry")
	_assert("water_basin", md.water_state(map, 3.0, 3.0) == "water")
	_assert("crossing_bridge", md.water_state(map, 2.0, 2.0) == "crossing")
	_assert("boat_floats", md.water_state(map, 5.0, 3.0) == "boat")
	_assert("outside_dry", md.water_state(map, 40.0, 3.0) == "dry")

	# --- 2) Partie de test + tokens --------------------------------------
	gd.active_game = {
		"id": "test-water", "status": "playing", "scenarioId": "demo-crypte",
		"mapIds": [map_id], "gmType": "human", "log": [],
		"party": [{"id": "hero-1", "name": "Nageur", "hp": 10, "maxHp": 10,
			"isPlayer": true, "clientId": "p1"}],
		"mapPlayState": {}, "mapNavigation": {"view": "world"}, "mapModeOverrides": {},
	}
	gd.ensure_map_play_state()
	var entry: Dictionary = gd.get_map_play_entry(map_id)
	entry["tokens"] = [{"id": "tok", "x": 0.5, "y": 0.5, "kind": "member",
		"memberId": "hero-1", "label": "Nageur"}]

	# --- 3) Règle "free" (défaut) : liberté du MJ + annotation ------------
	_assert("default_free", gd.get_water_traversal() == "free")
	_assert("move_to_water_free", gd.apply_map_op(map_id,
		{"type": gd.MAP_OP_MOVE_TOKEN, "tokenId": "tok", "x": 3.0, "y": 3.0}))
	_assert("water_state_annotated",
		str((entry["tokens"][0] as Dictionary).get("waterState", "")) == "water")

	# --- 4) Règle "difficult" : tolérée + journalisée --------------------
	gd.set_water_traversal("difficult")
	_assert("mode_difficult_set", gd.get_water_traversal() == "difficult")
	var log_before: int = (gd.active_game["log"] as Array).size()
	_assert("move_to_water_difficult", gd.apply_map_op(map_id,
		{"type": gd.MAP_OP_MOVE_TOKEN, "tokenId": "tok", "x": 4.0, "y": 3.0}))
	var log: Array = gd.active_game["log"]
	_assert("difficult_logged", log.size() == log_before + 1
		and str((log.back() as Dictionary).get("text", "")).contains("Traversée difficile"))

	# --- 5) Règle "blocked" : l'eau exige pont ou barque -----------------
	gd.set_water_traversal("blocked")
	_assert("blocked_rejects_water", not gd.apply_map_op(map_id,
		{"type": gd.MAP_OP_MOVE_TOKEN, "tokenId": "tok", "x": 3.5, "y": 3.5}))
	_assert("blocked_keeps_position",
		is_equal_approx(float((entry["tokens"][0] as Dictionary).get("x", -1.0)), 4.0))
	_assert("blocked_allows_boat", gd.apply_map_op(map_id,
		{"type": gd.MAP_OP_MOVE_TOKEN, "tokenId": "tok", "x": 5.0, "y": 3.0}))
	_assert("boat_state", str((entry["tokens"][0] as Dictionary).get("waterState", "")) == "boat")
	_assert("blocked_allows_bridge", gd.apply_map_op(map_id,
		{"type": gd.MAP_OP_MOVE_TOKEN, "tokenId": "tok", "x": 2.0, "y": 2.0}))
	_assert("crossing_state", str((entry["tokens"][0] as Dictionary).get("waterState", "")) == "crossing")
	_assert("dry_move", gd.apply_map_op(map_id,
		{"type": gd.MAP_OP_MOVE_TOKEN, "tokenId": "tok", "x": 0.5, "y": 0.5}))
	_assert("dry_state", str((entry["tokens"][0] as Dictionary).get("waterState", "")) == "dry")

	# --- 6) Console MJ : le sélecteur suit la règle et la pilote ----------
	var console = (load("res://scenes/session/panels/gm_console.tscn") as PackedScene).instantiate()
	get_root().add_child(console)
	await process_frame
	var select: OptionButton = console.get_node("%WaterTraversalSelect")
	_assert("ui_three_modes", select != null and select.item_count == 3)
	gd.set_water_traversal("blocked")
	console.sync_water_traversal()
	_assert("ui_follows_rule", select.selected == 2)
	select.select(1)
	console._on_water_traversal_selected(1)
	_assert("ui_sets_rule", gd.get_water_traversal() == "difficult")
	console.queue_free()

	print("water_traversal_test:FAIL" if _failed else "water_traversal_test:PASS")
	quit(1 if _failed else 0)

func _assert(name: String, cond: bool) -> void:
	if not cond:
		_failed = true
		print("water_traversal_test:FAIL at ", name)
