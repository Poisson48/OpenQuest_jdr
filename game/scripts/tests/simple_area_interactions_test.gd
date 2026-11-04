extends SceneTree

## Interactions des lieux d'une carte 2D SIMPLE illustrée, côté session (task-3).
##
## Lancement :
##   Godot_v4.7.2-stable_win64_console.exe --headless --path game \
##       --user-data-dir .test_userdata_session \
##       --script res://scripts/tests/simple_area_interactions_test.gd
##
## Couverture :
##   - relais `InteractiveMap.area_activated` → `MapStagePanel.simple_area_activated`
##     → `MapWorkspacePanel` (clic simple, sans toucher au mode complexe) ;
##   - interaction « message » : journal + bulle (type npc, auteur/orateur) ;
##   - interaction « objet » : signal `object_card_requested`, carte objet
##     ouverte/fermée, override MapObjectCard ;
##   - interaction « dé » : signal `interaction_dice_requested` puis `model.roll`
##     côté coquille (autorité hôte existante) ;
##   - interaction « brouillard » : révélation hôte + opération synchronisée ;
##   - lieux masqué / sans interaction / inconnu : aucun déclenchement ;
##   - lecture seule et aperçu joueur : interactions bloquées ;
##   - surface de test `describe().last_interaction` / `object_card_open`.

const WORKSPACE_PATH := "res://scenes/session/panels/map_workspace.tscn"
const CARD_PATH := "res://scenes/session/panels/map_object_card.tscn"
const SESSION_PATH := "res://scenes/session/session.tscn"

const MSG_TEXT := "L'eau murmure un nom oublié."
const OBJ_LABEL := "Coffre de chêne"
const OBJ_TEXT := "Un coffre bardé de fer, verrouillé depuis des lustres."
const OBJ_IMAGE := "res://data/props/objects/caisse.png"
const DICE := "2d6"

var _failed := false
var _checks := 0
var _map_id := ""

func _init() -> void:
	call_deferred("_run")
	call_deferred("_arm_watchdog")

func _arm_watchdog() -> void:
	create_timer(90.0).timeout.connect(func():
		print("[AREA INTERACTIONS] FAIL — délai dépassé")
		quit(1))

func _run() -> void:
	await process_frame
	var gd = get_root().get_node("GameData")
	var md = get_root().get_node("MapData")
	gd.reload_builtin_scenarios()

	var map: Dictionary = _build_map(md)
	_map_id = str(map.get("id", ""))
	_bind_map(gd)

	var mm = get_root().get_node("MultiplayerManager")
	mm.player_role = "gm"
	mm.is_gm = true

	var host := Control.new()
	host.size = Vector2(1200, 800)
	get_root().add_child(host)
	var workspace: Control = load(WORKSPACE_PATH).instantiate()
	host.add_child(workspace)
	await process_frame
	await process_frame
	workspace.refresh()
	for _i in range(6):
		await process_frame

	var stage: Control = workspace.get_node("%MapStage")
	var renderer: Control = stage.active_renderer()
	_assert("simple_mode", not MapMode.is_complex(str(workspace.describe().get("mode", ""))))

	# Relais du signal moteur : le stage expose `simple_area_activated`.
	var stage_activations: Array = []
	_assert("stage_simple_area_signal", stage.has_signal("simple_area_activated"))
	if stage.has_signal("simple_area_activated"):
		stage.simple_area_activated.connect(func(area: Dictionary): stage_activations.append(area))

	# --- 1. Message : clic moteur (même chemin que la souris) -----------------
	workspace.ui_select_select_tool()
	for _i in range(3):
		await process_frame
	var log_before := _log_size(gd)
	renderer.call("_handle_cell_click", 3, 3)
	for _i in range(3):
		await process_frame
	var entry := _last_log(gd)
	_assert("click_message_activates", _log_size(gd) == log_before + 1)
	_assert("click_message_stage_relay", stage_activations.size() == 1)
	_assert("click_message_type_npc", str(entry.get("type", "")) == "npc")
	_assert("click_message_speaker", str(entry.get("author", "")) == "La fontaine")
	_assert("click_message_text", str(entry.get("text", "")).contains(MSG_TEXT))
	var interaction: Dictionary = workspace.describe().get("last_interaction", {})
	_assert("click_message_last_interaction", str(interaction.get("areaId", "")) == "area-message" \
		and str(interaction.get("type", "")) == "message")

	# --- 2. Message : API de test (orateur par défaut = libellé) ---------------
	entry = {}
	log_before = _log_size(gd)
	_assert("ui_activate_message", workspace.ui_activate_area("area-message"))
	for _i in range(2):
		await process_frame
	entry = _last_log(gd)
	_assert("ui_activate_message_log", _log_size(gd) == log_before + 1 and str(entry.get("author", "")) == "La fontaine")

	# Message vide : signalé, pas de ligne de journal.
	log_before = _log_size(gd)
	_assert("ui_activate_empty_message", workspace.ui_activate_area("area-vide"))
	for _i in range(2):
		await process_frame
	_assert("ui_activate_empty_no_log", _log_size(gd) == log_before)

	# --- 3. Objet : signal + carte objet --------------------------------------
	var cards: Array = []
	workspace.object_card_requested.connect(func(card: Dictionary): cards.append(card))
	_assert("ui_activate_object", workspace.ui_activate_area("area-object"))
	for _i in range(2):
		await process_frame
	_assert("object_card_signal", cards.size() == 1)
	var card_payload: Dictionary = cards[0] if not cards.is_empty() else {}
	_assert("object_card_label", str(card_payload.get("label", "")) == OBJ_LABEL)
	_assert("object_card_text", str(card_payload.get("text", "")) == OBJ_TEXT)
	_assert("object_card_image", str(card_payload.get("image", "")) == OBJ_IMAGE)
	_assert("object_card_open_flag", bool(workspace.describe().get("object_card_open", false)))
	_assert("object_last_interaction", str(workspace.describe().get("last_interaction", {}).get("effect", "")) == "show_object")

	_assert("card_scene_loads", ResourceLoader.exists(CARD_PATH))
	if ResourceLoader.exists(CARD_PATH):
		var card: Control = load(CARD_PATH).instantiate()
		get_root().add_child(card)
		await process_frame
		_assert("card_closed_at_start", not bool(card.is_open()))
		var closed_count := [0]
		card.closed.connect(func(): closed_count[0] += 1)
		card.open(card_payload)
		await process_frame
		var card_report: Dictionary = card.describe()
		_assert("card_open", bool(card_report.get("open", false)))
		_assert("card_title", str(card_report.get("label", "")) == OBJ_LABEL)
		_assert("card_body", str(card_report.get("text", "")) == OBJ_TEXT)
		_assert("card_image_loaded", bool(card_report.get("has_image", false)))
		# Fermeture par le bouton (même chemin que la souris).
		card.get_node("%BtnFooterClose").pressed.emit()
		_assert("card_button_closes", not bool(card.is_open()) and closed_count[0] == 1)
		# Réouverture puis Échap.
		card.open(card_payload)
		await process_frame
		var esc := InputEventKey.new()
		esc.pressed = true
		esc.keycode = KEY_ESCAPE
		card.call("_unhandled_input", esc)
		_assert("card_escape_closes", not bool(card.is_open()) and closed_count[0] == 2)
		# Image absente : placeholder, pas de plantage.
		card.open({ "label": "Rien", "text": "", "image": "res://data/inexistant-objet.png" })
		await process_frame
		var empty_report: Dictionary = card.describe()
		_assert("card_placeholder", not bool(empty_report.get("has_image", true)))
		_assert("card_fallback_body", not str(empty_report.get("text", "")).is_empty())
		card.close()
		card.queue_free()
		await process_frame
	# La coquille prévient quand la carte se ferme.
	workspace.notify_object_card_closed()
	_assert("object_card_flag_reset", not bool(workspace.describe().get("object_card_open", true)))

	# --- 4. Dé : signal vers la coquille --------------------------------------
	var rolls: Array = []
	workspace.interaction_dice_requested.connect(func(formula: String): rolls.append(formula))
	_assert("ui_activate_roll", workspace.ui_activate_area("area-roll"))
	for _i in range(2):
		await process_frame
	_assert("roll_signal_formula", rolls == [DICE])
	_assert("roll_last_interaction", str(workspace.describe().get("last_interaction", {}).get("effect", "")) == "roll")

	# --- 5. Brouillard : révélation hôte + opération --------------------------
	var fog_before := (gd.get_fog_revealed_cells(_map_id) as Array).size()
	_assert("ui_activate_reveal", workspace.ui_activate_area("area-fog"))
	for _i in range(3):
		await process_frame
	var fog_after: Array = gd.get_fog_revealed_cells(_map_id)
	_assert("reveal_fog_grew", fog_after.size() > fog_before)
	_assert("reveal_fog_center", fog_after.has("3,9"))
	_assert("reveal_fog_radius", fog_after.has("1,9") and fog_after.has("3,11"))
	_assert("reveal_last_interaction", str(workspace.describe().get("last_interaction", {}).get("effect", "")) == "reveal_fog")

	# --- 6. Lieux silencieux --------------------------------------------------
	log_before = _log_size(gd)
	_assert("hidden_area_refused", not workspace.ui_activate_area("area-hidden"))
	_assert("no_interaction_refused", not workspace.ui_activate_area("area-none"))
	_assert("unknown_area_refused", not workspace.ui_activate_area("area-inconnue"))
	# Clic moteur sur le lieu masqué : aucune interaction (il reste invisible).
	renderer.call("_handle_cell_click", 12, 7)
	renderer.call("_handle_cell_click", 12, 9)
	for _i in range(2):
		await process_frame
	_assert("silent_areas_no_log", _log_size(gd) == log_before)

	# --- 7. Lecture seule / aperçu joueur -------------------------------------
	gd.active_game["status"] = "completed"
	workspace.refresh()
	for _i in range(3):
		await process_frame
	_assert("readonly_blocks_interaction", not workspace.ui_activate_area("area-message"))
	gd.active_game["status"] = "playing"
	workspace.refresh()
	for _i in range(3):
		await process_frame
	workspace.set_player_preview(true)
	for _i in range(3):
		await process_frame
	_assert("player_preview_blocks_interaction", not workspace.ui_activate_area("area-message"))
	workspace.set_player_preview(false)
	for _i in range(3):
		await process_frame

	workspace.queue_free()
	host.queue_free()
	await process_frame

	# --- 8. Coquille : câblage dé / objet / bulle ------------------------------
	change_scene_to_file(SESSION_PATH)
	for _i in range(20):
		await process_frame
	var shell: Node = current_scene
	_assert("shell_mounted", shell != null and shell.has_method("describe"))
	if shell == null or not shell.has_method("describe"):
		_finish()
		return
	var shell_map: Control = shell.get_panel("map")
	_assert("shell_map_simple", not MapMode.is_complex(str(shell_map.describe().get("mode", ""))))

	# Dé : l'interaction passe par `model.roll` (journal « dice »).
	log_before = _log_size(gd)
	_assert("shell_activate_roll", shell_map.ui_activate_area("area-roll"))
	for _i in range(3):
		await process_frame
	entry = _last_log(gd)
	_assert("shell_roll_logged", _log_size(gd) == log_before + 1 and str(entry.get("type", "")) == "dice")
	_assert("shell_roll_formula", str(entry.get("text", "")).contains(DICE))

	# Objet : la carte objet s'ouvre par-dessus la session, puis se ferme.
	_assert("shell_activate_object", shell_map.ui_activate_area("area-object"))
	for _i in range(3):
		await process_frame
	_assert("shell_object_card_open", bool(shell.describe().get("object_card_open", false)))
	_assert("shell_object_card_node", shell.get_object_card() != null)
	shell.ui_close_object_card()
	for _i in range(2):
		await process_frame
	_assert("shell_object_card_closed", not bool(shell.describe().get("object_card_open", true)))
	_assert("shell_workspace_flag_reset", not bool(shell_map.describe().get("object_card_open", true)))

	# Message : journal + bulle de dialogue sur la carte.
	_assert("shell_activate_message", shell_map.ui_activate_area("area-message"))
	for _i in range(3):
		await process_frame
	entry = _last_log(gd)
	_assert("shell_message_logged", str(entry.get("type", "")) == "npc" and str(entry.get("text", "")).contains(MSG_TEXT))
	var shell_report: Dictionary = shell.describe()
	_assert("shell_message_bubble", int(shell_report.get("map", {}).get("speech_bubbles", 0)) >= 1)

	# --- 9. Démo illustrée livrée avec le projet ------------------------------
	shell.queue_free()
	await process_frame
	_bind_demo(gd)
	var host2 := Control.new()
	host2.size = Vector2(1200, 800)
	get_root().add_child(host2)
	var demo_ws: Control = load(WORKSPACE_PATH).instantiate()
	host2.add_child(demo_ws)
	await process_frame
	await process_frame
	demo_ws.refresh()
	for _i in range(6):
		await process_frame
	var demo_report: Dictionary = demo_ws.describe()
	_assert("demo_simple_mode", not MapMode.is_complex(str(demo_report.get("mode", ""))))
	_assert("demo_illustrated_active",
		bool(demo_ws.get_node("%MapStage").active_renderer().call("is_illustrated_active")))
	var demo_cards: Array = []
	demo_ws.object_card_requested.connect(func(card: Dictionary): demo_cards.append(card))
	var demo_rolls: Array = []
	demo_ws.interaction_dice_requested.connect(func(formula: String): demo_rolls.append(formula))
	_assert("demo_message", demo_ws.ui_activate_area("area-temple-eliaudre"))
	var demo_entry := _last_log(gd)
	_assert("demo_message_log", str(demo_entry.get("type", "")) == "npc")
	_assert("demo_roll", demo_ws.ui_activate_area("area-fontaine"))
	_assert("demo_roll_formula", demo_rolls == ["1d20"])
	_assert("demo_object", demo_ws.ui_activate_area("area-forge"))
	_assert("demo_object_card", demo_cards.size() == 1)
	var demo_card: Dictionary = demo_cards[0] if not demo_cards.is_empty() else {}
	_assert("demo_object_label", str(demo_card.get("label", "")) == "Coffre de commande")
	_assert("demo_object_image_exists", ResourceLoader.exists(str(demo_card.get("image", ""))))
	_assert("demo_last_interaction", str(demo_ws.describe().get("last_interaction", {}).get("areaId", "")) == "area-forge")
	demo_ws.queue_free()
	host2.queue_free()
	await process_frame

	_finish()

# ---------------------------------------------------------------------------
# Infrastructure
# ---------------------------------------------------------------------------

func _assert(label: String, ok: bool) -> void:
	_checks += 1
	print(("OK " if ok else "FAIL ") + label)
	if not ok:
		_failed = true

func _finish() -> void:
	if _failed:
		print("simple_area_interactions_test:FAIL (%d checks)" % _checks)
		quit(1)
	else:
		print("simple_area_interactions_test:PASS (%d checks)" % _checks)
		quit(0)

func _party() -> Array:
	return [
		{"id": "hero-1", "name": "Aria", "hp": 12, "isPlayer": true, "isHuman": true},
		{"id": "hero-2", "name": "Thorin", "hp": 14, "isPlayer": true, "isHuman": true},
	]

func _bind_map(gd) -> void:
	gd.active_game = {
		"id": "test-simple-area-interactions", "status": "playing", "scenarioId": "demo-crypte",
		"mapIds": [_map_id], "gmType": "human", "questFormat": "oneshot",
		"party": _party(), "log": [],
		"mapPlayState": {}, "mapNavigation": {"view": "world"}, "mapModeOverrides": {},
	}
	gd.ensure_map_play_state()

## Bascule la partie de test sur la carte illustrée du catalogue (vitrine).
func _bind_demo(gd) -> void:
	gd.active_game = {
		"id": "test-simple-area-illustrated", "status": "playing", "scenarioId": "demo-valbois",
		"mapIds": ["demo-valbois-illustre"], "gmType": "human", "questFormat": "oneshot",
		"party": _party(), "log": [],
		"mapPlayState": {}, "mapNavigation": {"view": "world"}, "mapModeOverrides": {},
	}
	gd.ensure_map_play_state()

func _log_size(gd) -> int:
	return (gd.active_game.get("log", []) as Array).size()

func _last_log(gd) -> Dictionary:
	var entries: Array = gd.active_game.get("log", [])
	if entries.is_empty():
		return {}
	var last = entries[entries.size() - 1]
	return last if last is Dictionary else {}

## Carte locale simple avec six lieux : message, objet, dé, brouillard, vide,
## sans interaction, plus un lieu masqué.
func _build_map(md) -> Dictionary:
	var map: Dictionary = md.create_blank_map("Interactions lieux", "general", "local")
	map["fogEnabled"] = true
	map["areas"] = [
		{
			"id": "area-message", "x": 3.0, "y": 3.0, "w": 2.0, "h": 2.0,
			"shape": "rect", "label": "La fontaine",
			"interactionType": "message", "interactionText": MSG_TEXT,
			"interactionSpeaker": "La fontaine",
		},
		{
			"id": "area-object", "x": 8.0, "y": 3.0, "w": 2.0, "h": 2.0,
			"shape": "rect", "label": "Vieux coffre",
			"interactionType": "effect", "interactionEffect": "show_object",
			"interactionData": {
				"objectLabel": OBJ_LABEL, "objectText": OBJ_TEXT, "objectImage": OBJ_IMAGE,
			},
		},
		{
			"id": "area-roll", "x": 12.0, "y": 3.0, "w": 2.0, "h": 2.0,
			"shape": "rect", "label": "Autel",
			"interactionType": "effect", "interactionEffect": "roll",
			"interactionData": { "dice": DICE },
		},
		{
			"id": "area-fog", "x": 3.0, "y": 9.0, "w": 2.0, "h": 2.0,
			"shape": "rect", "label": "Passage secret",
			"interactionType": "effect", "interactionEffect": "reveal_fog",
			"interactionData": { "radius": 2 },
		},
		{
			"id": "area-vide", "x": 8.0, "y": 9.0, "w": 2.0, "h": 2.0,
			"shape": "rect", "label": "Mur",
			"interactionType": "message", "interactionText": "",
		},
		{
			"id": "area-none", "x": 12.0, "y": 9.0, "w": 2.0, "h": 2.0,
			"shape": "rect", "label": "Buisson",
		},
		{
			"id": "area-hidden", "x": 12.0, "y": 7.0, "w": 2.0, "h": 2.0,
			"shape": "rect", "label": "Trappe", "hidden": true,
			"interactionType": "message", "interactionText": "Ne devrait jamais s'afficher.",
		},
	]
	var pd: Dictionary = md.ensure_play_defaults(map)
	pd["tokens"] = []
	pd["effects"] = []
	pd["zones"] = []
	pd["fogRevealed"] = ["1,1", "1,2", "2,1"]
	map["playDefaults"] = pd
	md.update_map(map)
	return map
