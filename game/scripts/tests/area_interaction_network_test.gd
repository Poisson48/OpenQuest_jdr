extends SceneTree

## V1.5b — diffusion réseau des interactions de lieux : plans (message / dé /
## fiche objet / révélation), opération `area_interaction` (autorité hôte,
## joueurs autorisés), journal dans l'état de jeu, affichage distant des
## fiches objet, pas de rejeu des événements locaux.
## Headless (ligne PASS, exit 0).

const Bridge := preload("res://scripts/session/area_interaction_bridge.gd")

var _failed := false

func _init() -> void:
	call_deferred("_run")
	call_deferred("_arm_watchdog")

func _arm_watchdog() -> void:
	create_timer(60.0).timeout.connect(func():
		print("area_interaction_network_test:FAIL — délai dépassé")
		quit(1))

func _run() -> void:
	await process_frame
	var gd = get_root().get_node("GameData")
	var mm = get_root().get_node("MultiplayerManager")

	# ---- Pont : plans et opérations (logique pure) ----
	var area := {"id": "area-epicerie"}
	var message := {"type": "message", "speaker": "Épicier Odo", "text": "Il ne reste qu'une lanterne."}
	var plan := Bridge.plan_for(area, message)
	_assert("plan_message_kind", str(plan.get("kind", "")) == "message")
	_assert("plan_message_broadcast", bool(plan.get("broadcast", false)))
	var dice_plan := Bridge.plan_for(area, {"type": "effect", "effect": "roll", "data": {"dice": "2d6+3"}})
	_assert("plan_dice_kind", str(dice_plan.get("kind", "")) == "dice")
	_assert("plan_dice_formula", str((dice_plan.get("payload", {}) as Dictionary).get("formula", "")) == "2d6+3")
	var obj_plan := Bridge.plan_for(area, {
		"type": "effect", "effect": "show_object",
		"data": {"objectLabel": "Coffre", "objectText": "Fer.", "objectImage": ""},
	})
	_assert("plan_object_kind", str(obj_plan.get("kind", "")) == "object")
	var reveal_plan := Bridge.plan_for(area, {"type": "effect", "effect": "reveal_fog", "data": {"radius": 4.0}})
	_assert("plan_reveal_kind", str(reveal_plan.get("kind", "")) == "reveal_fog")
	_assert("plan_reveal_no_broadcast", not bool(reveal_plan.get("broadcast", true)))

	var op := Bridge.build_op(obj_plan, "j1")
	_assert("op_type", str(op.get("type", "")) == "area_interaction")
	_assert("op_kind", str(op.get("kind", "")) == "object")
	_assert("op_from", str(op.get("from", "")) == "j1")
	_assert("player_allowed_op", (gd.PLAYER_ALLOWED_OPS as Array).has("area_interaction"))

	var seen := {}
	var unseen: Array = Bridge.unseen([{"id": "e1"}, {"id": "e2"}, {"id": "e1"}], seen)
	_assert("unseen_count", unseen.size() == 2)
	_assert("unseen_cursor", Bridge.unseen([{"id": "e1"}, {"id": "e2"}], seen).is_empty())
	_assert("describe_object",
		str(Bridge.describe_event({"kind": "object", "payload": {"label": "Coffre"}}).get("type", "")) == "object")

	# ---- Session réelle : journalisation locale + affichage distant ----
	var party: Array = [
		{"id": "h1", "name": "Aria", "race": "Elfe", "class": "Rôdeuse", "hp": 12, "ac": 14,
			"isPlayer": true, "isHuman": true, "clientId": "j1"},
	]
	gd.reload_builtin_scenarios()
	gd.create_new_game("demo-kharak", "multi", "human", "long", party)
	gd.active_game["gmName"] = "MJ"
	gd.active_game["waitingForGm"] = false
	gd.active_game["currentMapId"] = "demo-valbois-illustre"
	mm.player_role = "gm"
	mm.is_gm = true

	change_scene_to_file("res://scenes/session/session.tscn")
	await _settle(40)
	var shell: Node = current_scene
	if shell == null or not shell.has_method("describe"):
		print("area_interaction_network_test:FAIL — coquille introuvable")
		quit(1)
		return

	var map_id := "demo-valbois-illustre"
	_assert("journal_empty_start", gd.get_map_area_interactions(map_id).is_empty())

	# Message local : journal diffusé + log de la table.
	var log_before := (gd.active_game.get("log", []) as Array).size()
	shell._run_interaction_plan(plan, "j1")
	await _settle(8)
	_assert("message_in_log", (gd.active_game.get("log", []) as Array).size() > log_before)
	_assert("journal_message", gd.get_map_area_interactions(map_id).size() == 1)

	# Fiche objet locale : carte visible + journal ; pas de rejeu au sondage.
	shell._run_interaction_plan(obj_plan, "j1")
	await _settle(8)
	var card = shell.get_object_card()
	_assert("object_card_open", card != null and card.visible)
	_assert("journal_object", gd.get_map_area_interactions(map_id).size() == 2)
	shell._poll_area_interactions()
	_assert("local_not_replayed", gd.get_map_area_interactions(map_id).size() == 2)
	_assert("local_seen_cursor", (shell._seen_interactions as Dictionary).size() == 2)

	# Événement distant : appliqué par le canal opérations, affiché au sondage.
	_assert("remote_op_applied", gd.apply_map_op(map_id, {
		"type": "area_interaction", "id": "remote-1", "areaId": "area-forge",
		"kind": "object", "payload": {"label": "Coffre de commande", "text": "…", "image": ""},
		"from": "j2",
	}))
	_assert("journal_remote", gd.get_map_area_interactions(map_id).size() == 3)
	shell._poll_area_interactions()
	_assert("remote_seen", (shell._seen_interactions as Dictionary).has("remote-1"))
	var card_after = shell.get_object_card()
	_assert("remote_card_open", card_after != null and card_after.visible)

	# Le dés de l'interaction passe par l'autorité hébergeante (model.roll) :
	# vérifié indirectement par le journal (op de dé émise par le chemin typé).
	shell._on_area_dice_requested("1d20+2")
	await _settle(8)
	_assert("dice_journals_op", gd.get_map_area_interactions(map_id).size() == 4)

	if _failed:
		print("area_interaction_network_test:FAIL")
		quit(1)
	else:
		print("area_interaction_network_test:PASS")
		quit(0)

func _settle(frames: int) -> void:
	for _i in range(frames):
		await process_frame

func _assert(label: String, ok: bool) -> void:
	print(("  OK   " if ok else "  FAIL ") + label)
	if not ok:
		_failed = true
