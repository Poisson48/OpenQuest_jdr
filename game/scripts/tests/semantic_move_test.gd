extends SceneTree

## Déplacement sémantique en carte monde : un texte d'action libre doit bouger le
## pion du groupe vers une direction ou un lieu nommé.
##
## Fixture : `data/maps/demo-monde-couronne.json` (carte monde de démonstration,
## hors du catalogue par défaut). Elle est chargée explicitement dans `MapData`
## au début du test — le catalogue de démo ne contient plus ces cartes
## historiques, ce qui faisait échouer le test avant même la logique de
## déplacement. Si la fixture est absente (build exporté), le test est marqué
## SKIP et sort 0.

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var md: Node = get_root().get_node("MapData")
	var loaded := true
	for fixture_name in ["demo-monde-couronne", "demo-taverne"]:
		var fixture := _load_fixture_map(md, fixture_name)
		if fixture.is_empty():
			loaded = false
			continue
		if md.get_by_id(str(fixture.get("id", ""))).is_empty():
			md.maps.append(fixture)
	if not loaded:
		print("semantic_move_test:SKIP fixture data/maps introuvable (build exporté ?)")
		quit(0)
		return

	var ok := true
	var gd: Node = get_root().get_node("GameData")
	gd.active_game = {
		"id": "test-semantic",
		"status": "playing",
		"scenarioId": "demo-couronne-fracturee",
		"mapIds": ["demo-monde-couronne", "demo-taverne"],
		"party": [{
			"id": "hero-1", "name": "Aria", "isPlayer": true, "isHuman": true,
		}],
		"mapPlayState": {},
		"mapNavigation": { "view": "world", "localMapId": null },
	}
	gd.ensure_map_play_state()
	gd.init_all_world_map_fog()
	gd._ensure_party_tokens_on_world_maps()

	var map_id := "demo-monde-couronne"
	var pos: Vector2i = gd.get_member_token_position(map_id, "hero-1")
	ok = ok and pos.x == 22 and pos.y == 18

	var forest_action := "je vais vers la foret la plus proche"
	ok = ok and gd.try_auto_move_from_action(forest_action)
	var pos2: Vector2i = gd.get_member_token_position(map_id, "hero-1")
	ok = ok and (pos2.x != pos.x or pos2.y != pos.y)

	gd.place_member_token(map_id, 22, 18, "hero-1")
	var tavern_action := "jecoute les indications de torval et vais dans l auberge pres de la capital"
	ok = ok and gd.try_auto_move_from_action(tavern_action)
	var pos3: Vector2i = gd.get_member_token_position(map_id, "hero-1")
	ok = ok and (pos3.x != 22 or pos3.y != 18)

	print("semantic_move_test:", "PASS" if ok else "FAIL", " start=", pos, " forest=", pos2, " tavern=", pos3)
	quit(0 if ok else 1)

## Charge une carte de fixture depuis `data/maps/<nom>.json` (hors projet Godot,
## à la racine du dépôt), sans dépendre du catalogue de démonstration.
func _load_fixture_map(md: Node, fixture_name: String) -> Dictionary:
	var project_dir := ProjectSettings.globalize_path("res://").trim_suffix("/").trim_suffix("\\")
	var candidates := [
		project_dir.path_join("../data/maps/%s.json" % fixture_name),
		project_dir.path_join("data/maps/%s.json" % fixture_name),
	]
	for path in candidates:
		if not FileAccess.file_exists(path):
			continue
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			return md.ensure_map_schema(parsed)
	return {}
