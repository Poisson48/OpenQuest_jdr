extends SceneTree

## Parcours utilisateur E2E — API ACTUELLE (réécrit sur `MainMenu`/`Hub`/
## `GameSetup`/`Session`, déc. 2026). Remplace l'ancien test écrit sur l'API
## `%BtnPlay`/`session.get_panel("map")` d'avant la refonte du menu.
##
## Couverture (parcours réel, sans capture, entièrement headless) :
##   1. menu principal : accueil, page « Partie en cours », liste des sauvegardes ;
##   2. menu → Hub & Gestion : onglets, compteurs, bouton « Jouer » ;
##   3. Hub → configuration : scénario de démo `demo-valbois`, sélection des
##      cartes, MJ IA (le joueur incarne son héros), lancement ;
##   4. session : partie active sur les cartes Valbois, panneaux branchés,
##      rendu complexe, action joueur journalisée ;
##   5. sortie de session (confirmation) → Hub → menu, avec la partie
##      persistée et reprise possible depuis « Partie en cours ».
##
## Contraintes : < 20 s, watchdog (abandon explicite), et AUCUNE pollution
## `user://` : la partie créée est supprimée et `user://saved_games.json` est
## restauré octet pour octet (ou supprimé s'il n'existait pas au départ).
##
##   godot --headless --path game --script res://scripts/tests/user_flow_test.gd

const SAVED_GAMES_PATH := "user://saved_games.json"
## Abandon explicite (FAIL) si le parcours dépasse ce délai : le test ne doit
## jamais coûter le timeout du runner (180 s).
const WATCHDOG_MS := 25000
const HARD_WATCHDOG_SEC := 30.0
const MAX_FRAMES := 180

var _failed := false
var _finished := false
var _checks := 0
var _start_ms := 0
var _gd: Node
var _md: Node
var _created_game_id := ""
var _initial_playing_count := 0
var _saved_games_backup: Array = []
var _saved_games_file_existed := false
var _saved_games_file_before := ""


func _init() -> void:
	call_deferred("_run")
	call_deferred("_arm_watchdog")


## Filet de sécurité dur : si une étape bloque (chargement de scène, moteur),
## on sort en FAIL plutôt que de laisser le runner tuer le process.
func _arm_watchdog() -> void:
	create_timer(HARD_WATCHDOG_SEC).timeout.connect(func():
		if _finished:
			return
		_finished = true
		printerr("  FAIL watchdog_hard — délai de %.0f s dépassé" % HARD_WATCHDOG_SEC)
		print("user_flow_test:FAIL")
		quit(1))


func _run() -> void:
	_start_ms = Time.get_ticks_msec()
	# Taille de fenêtre « desktop » : les mises en page étroites replient/
	# reparentent des contrôles ; on reste dans la configuration nominale.
	DisplayServer.window_set_size(Vector2i(1280, 720))
	get_root().size = Vector2i(1280, 720)
	await process_frame
	_gd = get_root().get_node("GameData")
	_md = get_root().get_node("MapData")
	_assert("autoloads_present", _gd != null and _md != null)
	_snapshot_user_state()

	var ok := await _step_menu()
	if ok:
		ok = await _step_menu_to_hub()
	if ok:
		ok = await _step_hub_to_setup_and_start()
	if ok:
		ok = await _step_session()
	if ok:
		ok = await _step_session_to_hub_to_menu()

	var duration_ms := Time.get_ticks_msec() - _start_ms
	_assert("duration_under_20s", duration_ms < 20000, "%d ms" % duration_ms)
	await _cleanup()
	_assert("cleanup_no_user_pollution", _saved_games_restored())
	_assert("cleanup_created_game_removed",
		not _playing_game_ids().has(_created_game_id))

	_finished = true
	var verdict := "FAIL" if _failed else "PASS"
	print("user_flow_test:%s (%d vérifications, %d ms)" % [verdict, _checks, duration_ms])
	quit(1 if _failed else 0)


# ---------------------------------------------------------------------------
# 1. Menu principal
# ---------------------------------------------------------------------------
func _step_menu() -> bool:
	print("[FLOW] 1. menu principal")
	if not _change_scene("res://scenes/main_menu.tscn"):
		_assert("menu_scene_change", false)
		return false
	if not await _wait_scene("MainMenu"):
		_assert("menu_scene_loaded", false)
		return false
	var menu = current_scene
	_assert("menu_scene_loaded", str(menu.name) == "MainMenu")
	_assert("menu_home_by_default",
		menu.get_node("%HomePage").visible and not menu.get_node("%OngoingPage").visible)
	_assert("menu_nodes_present",
		menu.has_node("%BtnDiscover") and menu.has_node("%BtnOngoing")
		and menu.has_node("%PlayStatusLabel") and menu.has_node("%SavedGamesList"))
	_assert("menu_play_new_button",
		menu.has_node("%BtnPlayNew") and menu.get_node("%BtnPlayNew") is Button)
	_assert("menu_saved_rows_match",
		menu.get_node("%SavedGamesList").get_child_count() == _initial_playing_count)

	# Page « Partie en cours » : état vide ou liste des sauvegardes réelles.
	menu.get_node("%BtnOngoing").pressed.emit()
	await _wait_frames(2)
	_assert("menu_ongoing_page_shown",
		menu.get_node("%OngoingPage").visible and not menu.get_node("%HomePage").visible)
	_assert("menu_play_status_text",
		not str(menu.get_node("%PlayStatusLabel").text).strip_edges().is_empty())
	_assert("menu_play_new_available", menu.get_node("%BtnPlayNew").visible)
	menu.get_node("%BtnBackHome").pressed.emit()
	await _wait_frames(2)
	_assert("menu_back_home",
		menu.get_node("%HomePage").visible and not menu.get_node("%OngoingPage").visible)
	return true


# ---------------------------------------------------------------------------
# 2. Menu → Hub & Gestion
# ---------------------------------------------------------------------------
func _step_menu_to_hub() -> bool:
	print("[FLOW] 2. menu → Hub & Gestion")
	current_scene.get_node("%BtnDiscover").pressed.emit()
	if not await _wait_scene("Hub"):
		_assert("hub_scene_loaded", false)
		return false
	var hub = current_scene
	_assert("hub_scene_loaded", str(hub.name) == "Hub")
	_assert("hub_tabs_present", hub.get_node("%TabContainer").get_tab_count() >= 4)
	_assert("hub_tab_nav", hub.get_node("%TabNav").get_child_count() >= 3)
	_assert("hub_adv_summary",
		not str(hub.get_node("%AdvSummaryLabel").text).strip_edges().is_empty())
	_assert("hub_adv_play_button",
		hub.has_node("%BtnAdvPlay") and hub.get_node("%BtnAdvPlay") is Button)
	_assert("hub_adv_play_enabled", not hub.get_node("%BtnAdvPlay").disabled)
	return true


# ---------------------------------------------------------------------------
# 3. Hub → configuration → lancement de la session de démo Valbois
# ---------------------------------------------------------------------------
func _step_hub_to_setup_and_start() -> bool:
	print("[FLOW] 3. Hub → configuration → lancement")
	current_scene.get_node("%BtnAdvPlay").pressed.emit()
	if not await _wait_scene("GameSetup"):
		_assert("setup_scene_loaded", false)
		return false
	var setup = current_scene
	_assert("setup_scene_loaded", str(setup.name) == "GameSetup")
	_assert("setup_controls_present",
		_find(setup, "OptScenario") != null and _find(setup, "OptGm") != null
		and _find(setup, "OptMode") != null and _find(setup, "BtnStartGame") != null
		and _find(setup, "ScenarioPreview") != null and _find(setup, "MapsContainer") != null)
	var opt_scn: OptionButton = _find(setup, "OptScenario")
	var opt_gm: OptionButton = _find(setup, "OptGm")
	var opt_fmt: OptionButton = _find(setup, "OptQuestFormat")
	_assert("setup_controls_resolved", opt_scn != null and opt_gm != null and opt_fmt != null)
	if opt_scn == null or opt_gm == null or opt_fmt == null:
		return false
	_assert("setup_format_adventure",
		str(opt_fmt.get_item_metadata(opt_fmt.selected)) == "adventure")

	# Le scénario de démo doit être proposé par le catalogue actuel.
	var scn_idx := _find_option(opt_scn, "demo-valbois")
	_assert("setup_demo_valbois_available", scn_idx >= 0,
		"options=" + _option_metadatas(opt_scn))
	if scn_idx < 0:
		scn_idx = 0
	opt_scn.select(scn_idx)
	opt_scn.item_selected.emit(scn_idx)
	await _wait_frames(3)
	_assert("setup_demo_valbois_selected",
		str(opt_scn.get_item_metadata(opt_scn.selected)) == "demo-valbois")
	var scenario: Dictionary = _gd.get_scenario_by_id("demo-valbois")
	var scn_title := str(scenario.get("title", "Valbois"))
	_assert("setup_scenario_preview",
		str(_find(setup, "ScenarioPreview").text).contains(scn_title),
		"attendu « %s »" % scn_title)

	# Cartes du scénario auto-sélectionnées : une partie sans carte est bloquée.
	var map_ids: Array = setup.selected_map_ids
	_assert("setup_maps_auto_selected", map_ids.size() > 0)
	_assert("setup_maps_rows", _find(setup, "MapsContainer").get_child_count() > 0)
	_assert("setup_start_enabled", not _find(setup, "BtnStartGame").disabled)

	# MJ IA (parcours solo le plus courant) : le joueur incarne son personnage.
	# En headless la fenêtre fait 0 px → mise en page « étroite » qui REPARENTE
	# les colonnes : les lookups `%Nom` dynamiques de `_apply_host_joiner_ui`
	# (game_setup.gd:308) échoueraient (bug prod indépendant de ce parcours).
	# On pose donc la sélection, et on ne rejoue l'UI que dans un viewport large ;
	# le lancement lit de toute façon `opt_gm.selected`.
	var opt_gm2: OptionButton = opt_gm
	var gm_idx := _find_option(opt_gm2, "ai")
	if gm_idx >= 0:
		opt_gm2.select(gm_idx)
		if not _is_narrow_viewport():
			opt_gm2.item_selected.emit(gm_idx)
		await _wait_frames(2)
	_assert("setup_gm_ai", str(opt_gm2.get_item_metadata(opt_gm2.selected)) == "ai")
	_assert("setup_main_char_available", _find(setup, "OptMainChar").item_count >= 1)

	_find(setup, "BtnStartGame").pressed.emit()
	if not await _wait_scene("Session"):
		_assert("session_scene_loaded", false)
		return false
	return true


# ---------------------------------------------------------------------------
# 4. Session de démo Valbois : état, panneaux, action joueur
# ---------------------------------------------------------------------------
func _step_session() -> bool:
	print("[FLOW] 4. session Valbois")
	var session = current_scene
	_created_game_id = str(_gd.active_game.get("id", ""))
	_assert("session_scene_loaded", str(session.name) == "Session")
	_assert("session_game_created", not _created_game_id.is_empty())
	_assert("session_game_active", _gd.has_active_game())
	_assert("session_scenario_demo",
		str(_gd.active_game.get("scenarioId", "")) == "demo-valbois")
	var map_ids: Array = _gd.active_game.get("mapIds", [])
	_assert("session_demo_maps",
		map_ids.has("demo-valbois-village") and map_ids.has("demo-valbois-place"))
	_assert("session_party", (_gd.active_game.get("party", []) as Array).size() >= 1)

	# Rendu complexe et carte active : attendre que le panneau carte soit prêt.
	var map_ready := await _wait_until(func():
		return not str((session.describe().get("map", {}) as Dictionary).get("map_id", "")).is_empty(), 120)
	_assert("session_map_ready", map_ready)
	_assert("session_panels_bound",
		session.has_method("get_panel")
		and session.get_panel("map") != null and session.get_panel("log") != null
		and session.get_panel("action") != null and session.get_panel("header") != null)
	_assert("session_header_present", _find(session, "SessionHeader") != null)
	var report: Dictionary = session.describe()
	_assert("session_role_solo", str(report.get("role", "")) == "solo")
	_assert("session_welcome_log", (_gd.active_game.get("log", []) as Array).size() > 0)
	var map_report: Dictionary = report.get("map", {})
	_assert("session_map_complex", str(map_report.get("mode", "")) == "complex")
	_assert("session_map_is_demo", str(map_report.get("map_id", "")) in map_ids)

	# Action du joueur via le pilotage UI officiel du shell (vrais contrôles).
	var log_before: int = (_gd.active_game.get("log", []) as Array).size()
	session.ui_fill_action("J'explore la place du village de Valbois.")
	session.ui_send_action()
	await _wait_frames(3)
	var log_after: Array = _gd.active_game.get("log", [])
	_assert("session_action_logged", log_after.size() > log_before,
		"%d → %d entrées" % [log_before, log_after.size()])
	var action_logged := false
	for entry_variant in log_after:
		var entry: Dictionary = entry_variant
		if str(entry.get("type", "")) == "player" \
				and str(entry.get("text", "")).contains("place du village"):
			action_logged = true
			break
	_assert("session_action_content", action_logged)
	var story_log = session.get_panel("log")
	_assert("session_log_panel_updated",
		story_log != null
		and str(story_log.latest_line()).contains("place du village"))
	return true


# ---------------------------------------------------------------------------
# 5. Sortie de session (confirmation) → Hub → menu, partie persistée
# ---------------------------------------------------------------------------
func _step_session_to_hub_to_menu() -> bool:
	print("[FLOW] 5. session → Hub → menu")
	var session = current_scene
	var header = _find(session, "SessionHeader")
	_assert("session_leave_button", header != null and _find(header, "BtnLeave") != null)
	_find(header, "BtnLeave").pressed.emit()
	await _wait_frames(2)
	var confirm: ConfirmationDialog = _find(session, "ConfirmDialog")
	_assert("session_leave_confirm_node", confirm != null)
	_assert("session_leave_confirm_shown", confirm != null and confirm.visible)
	session.ui_confirm_if_open()
	# Filet headless : une popup `Window` peut rester considérée non visible.
	if not await _wait_scene_frames("Hub", 15):
		if is_instance_valid(confirm):
			confirm.confirmed.emit()
	if not await _wait_scene("Hub"):
		_assert("return_hub_loaded", false)
		return false
	_assert("return_hub_loaded", str(current_scene.name) == "Hub")

	# La partie est enregistrée et rejouable depuis le menu.
	var saved := _find_playing_game(_created_game_id)
	_assert("return_game_saved", not saved.is_empty())
	if not saved.is_empty():
		_assert("return_game_scenario", str(saved.get("scenarioId", "")) == "demo-valbois")
		_assert("return_game_log_persisted", (saved.get("log", []) as Array).size() > 0)
	_assert("return_game_count", _gd.get_playing_games().size() == _initial_playing_count + 1)

	# Hub → menu (retour de la barre supérieure), puis page « Partie en cours ».
	current_scene.get_node("%TopBar").back_pressed.emit()
	if not await _wait_scene("MainMenu"):
		_assert("return_menu_loaded", false)
		return false
	_assert("return_menu_loaded", str(current_scene.name) == "MainMenu")
	current_scene.get_node("%BtnOngoing").pressed.emit()
	await _wait_frames(2)
	var list: VBoxContainer = current_scene.get_node("%SavedGamesList")
	_assert("return_menu_lists_saved_game",
		list.get_child_count() == _gd.get_playing_games().size()
		and list.get_child_count() >= 1,
		"%d ligne(s) / %d partie(s)" % [list.get_child_count(), _gd.get_playing_games().size()])
	return true


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
## Résout un nom unique : d'abord `%Nom` (cas normal), puis repli sur le nom
## littéral. Nécessaire car les mises en page « étroites » REPARENTENT des
## contrôles : en headless la fenêtre fait 0 px, `GameSetup` déplace ses colonnes
## dans un `StackVBox` créé à la volée, ce qui casse la résolution `%Nom` depuis
## l'extérieur de la scène (les `@onready` de la prod, eux, sont déjà résolus).
func _find(scene: Node, unique_name: String) -> Node:
	if scene == null:
		return null
	var node := scene.get_node_or_null("%" + unique_name)
	if node != null:
		return node
	return scene.find_child(unique_name, true, false)


## Mise en page « étroite » (headless : fenêtre 0 px) : les colonnes sont
## reparentées, ce qui casse certains lookups `%Nom` dynamiques de la prod.
func _is_narrow_viewport() -> bool:
	var ui_layout := get_root().get_node_or_null("UiLayout")
	if ui_layout == null:
		return false
	return bool(ui_layout.is_narrow_viewport())


func _assert(assert_name: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("  OK   ", assert_name)
	else:
		_failed = true
		printerr("  FAIL ", assert_name, "" if detail.is_empty() else " — " + detail)


func _change_scene(path: String) -> bool:
	var err := change_scene_to_file(path)
	if err != OK:
		printerr("  change_scene_to_file(%s) → erreur %d" % [path, err])
	return err == OK


func _wait_scene(root_name: String) -> bool:
	return await _wait_scene_frames(root_name, MAX_FRAMES)


## Attend le chargement d'une scène (variante bornée, pour les filets locaux).
func _wait_scene_frames(root_name: String, max_frames: int) -> bool:
	for _i in range(max_frames):
		if not _check_watchdog("wait_scene_" + root_name):
			return false
		await process_frame
		if current_scene != null and str(current_scene.name) == root_name:
			await process_frame
			return true
	return false


## Attend qu'un prédicat devienne vrai (chargement différé des panneaux).
func _wait_until(predicate: Callable, max_frames: int = 90) -> bool:
	for _i in range(max_frames):
		if bool(predicate.call()):
			return true
		if not _check_watchdog("wait_until"):
			return false
		await process_frame
	return false


func _wait_frames(count: int) -> void:
	for _i in range(count):
		await process_frame


func _check_watchdog(stage: String) -> bool:
	if Time.get_ticks_msec() - _start_ms <= WATCHDOG_MS:
		return true
	_assert("watchdog_" + stage, false, "délai > %d ms" % WATCHDOG_MS)
	return false


func _find_option(opt: OptionButton, wanted_metadata: String) -> int:
	for i in range(opt.item_count):
		if str(opt.get_item_metadata(i)) == wanted_metadata:
			return i
	return -1


func _option_metadatas(opt: OptionButton) -> String:
	var out: Array = []
	for i in range(opt.item_count):
		out.append(str(opt.get_item_metadata(i)))
	return "[" + ", ".join(out) + "]"


func _playing_game_ids() -> Array:
	var ids: Array = []
	for game_variant in _gd.get_playing_games():
		if game_variant is Dictionary:
			ids.append(str((game_variant as Dictionary).get("id", "")))
	return ids


func _find_playing_game(game_id: String) -> Dictionary:
	for game_variant in _gd.get_playing_games():
		if game_variant is Dictionary and str((game_variant as Dictionary).get("id", "")) == game_id:
			return game_variant
	return {}


# ---------------------------------------------------------------------------
# user:// : snapshot / restauration (aucune pollution)
# ---------------------------------------------------------------------------
func _snapshot_user_state() -> void:
	_initial_playing_count = _gd.get_playing_games().size()
	_saved_games_backup = (_gd.saved_games as Array).duplicate(true)
	_saved_games_file_existed = FileAccess.file_exists(SAVED_GAMES_PATH)
	if _saved_games_file_existed:
		_saved_games_file_before = FileAccess.get_file_as_string(SAVED_GAMES_PATH)


func _saved_games_restored() -> bool:
	if _saved_games_file_existed:
		if not FileAccess.file_exists(SAVED_GAMES_PATH):
			return false
		return FileAccess.get_file_as_string(SAVED_GAMES_PATH) == _saved_games_file_before
	return not FileAccess.file_exists(SAVED_GAMES_PATH)


## Supprime la partie créée par le test et restaure `user://saved_games.json`.
func _cleanup() -> void:
	# Quitte proprement la scène courante (session/éditeur) avant de supprimer
	# la partie : le shell de session réagit à `active_game_updated`.
	if current_scene != null and str(current_scene.name) != "MainMenu":
		change_scene_to_file("res://scenes/main_menu.tscn")
		for _i in range(30):
			await process_frame
			if current_scene != null and str(current_scene.name) == "MainMenu":
				break
	if not _created_game_id.is_empty():
		_gd.delete_game(_created_game_id)
	_gd.saved_games = _saved_games_backup.duplicate(true)
	_gd.active_game = {}
	_gd.active_game_updated.emit()
	if _saved_games_file_existed:
		var file := FileAccess.open(SAVED_GAMES_PATH, FileAccess.WRITE)
		if file != null:
			file.store_string(_saved_games_file_before)
			file.close()
	elif FileAccess.file_exists(SAVED_GAMES_PATH):
		DirAccess.remove_absolute(SAVED_GAMES_PATH)
