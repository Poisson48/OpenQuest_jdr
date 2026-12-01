extends SceneTree

## Carte 2D simple — opérations de carte (deltas réseau) : pose, gomme, fog,
## porte, déclenchement d'effet, brouillard. Headless (ligne PASS, exit 0).

var _failed := false
var _map_id := ""

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var md: Node = get_root().get_node("MapData")
	var gd: Node = get_root().get_node("GameData")
	gd.reload_builtin_scenarios()

	var map: Dictionary = md.create_blank_map("Ops 2D", "general", "local")
	_map_id = str(map.get("id", ""))
	map["fogEnabled"] = true
	map["losEnabled"] = true
	map["walls"] = [
		{"id": "mur-test", "x": 8.0, "y": 1.0, "w": 6.0, "blocksSight": true, "display": {"rotation": 0.0}},
		{"id": "porte-test", "x": 12.0, "y": 6.0, "w": 2.0, "blocksSight": true, "isDoor": true, "open": false, "display": {"rotation": 90.0}},
	]
	md.update_map(map)

	gd.active_game = {
		"id": "test-map-ops",
		"status": "playing",
		"scenarioId": "",
		"mapIds": [_map_id],
		"party": [{ "id": "hero-1", "name": "Aria", "isPlayer": true, "isHuman": true }],
		"mapPlayState": {},
		"mapNavigation": { "view": "world", "localMapId": null, "areaStack": [] },
	}
	gd.ensure_map_play_state()

	# --- Pose par opération (delta) ----------------------------------------
	_assert("place_member", gd.apply_map_op(_map_id, {
		"type": gd.MAP_OP_PLACE, "x": 3.0, "y": 4.0,
		"tool": { "mode": "member", "memberId": "hero-1" },
	}))
	_assert("member_present", gd.member_token_on_map(_map_id, "hero-1"))

	_assert("place_marker", gd.apply_map_op(_map_id, {
		"type": gd.MAP_OP_PLACE, "x": 2.0, "y": 2.0,
		"tool": { "mode": "marker", "markerType": "exit" },
	}))
	var has_marker := false
	for tok_variant in gd.get_map_play_tokens(_map_id):
		var tok: Dictionary = tok_variant
		if str(tok.get("kind", "")) == "marker":
			has_marker = true
	_assert("marker_present", has_marker)

	_assert("place_effect", gd.apply_map_op(_map_id, {
		"type": gd.MAP_OP_PLACE, "x": 6.0, "y": 6.0,
		"tool": { "mode": "effect", "preset": "fire", "radius": 1.5, "label": "Feu MJ", "gmOnly": true },
	}))
	_assert("place_zone", gd.apply_map_op(_map_id, {
		"type": gd.MAP_OP_PLACE, "x": 9.0, "y": 7.0,
		"tool": { "mode": "zone", "shape": "rect", "radius": 2.0, "label": "Piège", "color": "#c9a227", "gmOnly": true },
	}))
	var effects: Array = gd.get_map_effects(_map_id)
	var zones: Array = gd.get_map_zones(_map_id)
	_assert("effect_count", effects.size() == 1)
	_assert("effect_gm_only", bool((effects[0] as Dictionary).get("gmOnly", false)))
	_assert("effect_label", str((effects[0] as Dictionary).get("label", "")) == "Feu MJ")
	_assert("zone_count", zones.size() == 1)
	_assert("zone_gm_only", bool((zones[0] as Dictionary).get("gmOnly", false)))
	_assert("zone_color", str((zones[0] as Dictionary).get("color", "")) == "#c9a227")

	# --- Brouillard par opération -----------------------------------------
	_assert("fog_reveal", gd.apply_map_op(_map_id, {
		"type": gd.MAP_OP_FOG_REVEAL, "cells": ["1,1", "2,2"],
	}))
	var revealed: Array = gd.get_map_play_entry(_map_id).get("fogRevealed", [])
	_assert("fog_revealed_present", revealed.has("1,1") and revealed.has("2,2"))
	_assert("fog_hide", gd.apply_map_op(_map_id, {
		"type": gd.MAP_OP_FOG_HIDE, "cells": ["1,1"],
	}))
	revealed = gd.get_map_play_entry(_map_id).get("fogRevealed", [])
	_assert("fog_hidden", not revealed.has("1,1") and revealed.has("2,2"))

	# --- Porte -------------------------------------------------------------
	_assert("door_open", gd.apply_map_op(_map_id, {
		"type": gd.MAP_OP_DOOR, "doorId": "porte-test", "open": true,
	}))
	_assert("door_state_saved", gd.is_door_open(_map_id, "porte-test"))
	_assert("door_close", gd.apply_map_op(_map_id, {
		"type": gd.MAP_OP_DOOR, "doorId": "porte-test", "open": false,
	}))
	_assert("door_closed", not gd.is_door_open(_map_id, "porte-test"))

	# --- Déclenchement d'effet --------------------------------------------
	var effect_id := str((effects[0] as Dictionary).get("id", ""))
	_assert("effect_trigger", gd.apply_map_op(_map_id, {
		"type": gd.MAP_OP_EFFECT_TRIGGER, "effectId": effect_id, "triggered": true,
	}))
	var triggered := false
	for eff_variant in gd.get_map_effects(_map_id):
		if str((eff_variant as Dictionary).get("id", "")) == effect_id:
			triggered = bool((eff_variant as Dictionary).get("triggered", false))
	_assert("effect_triggered", triggered)

	# --- Gomme par opération (priorité jeton > effet > zone) ---------------
	_assert("erase_effect", gd.apply_map_op(_map_id, { "type": gd.MAP_OP_ERASE, "x": 6.0, "y": 6.0 }))
	_assert("effect_removed", gd.get_map_effects(_map_id).is_empty())
	_assert("erase_zone", gd.apply_map_op(_map_id, { "type": gd.MAP_OP_ERASE, "x": 9.0, "y": 7.0 }))
	_assert("zone_removed", gd.get_map_zones(_map_id).is_empty())
	_assert("erase_token", gd.apply_map_op(_map_id, { "type": gd.MAP_OP_ERASE, "x": 3.0, "y": 4.0 }))
	_assert("member_removed", not gd.member_token_on_map(_map_id, "hero-1"))

	# --- Opérations invalides ---------------------------------------------
	_assert("invalid_type", not gd.apply_map_op(_map_id, { "type": "inconnu" }))
	_assert("invalid_token", not gd.apply_map_op(_map_id, { "type": gd.MAP_OP_MOVE_TOKEN, "tokenId": "nope", "x": 1.0, "y": 1.0 }))
	_assert("invalid_place", not gd.apply_map_op(_map_id, {
		"type": gd.MAP_OP_PLACE, "x": 1.0, "y": 1.0, "tool": { "mode": "select" },
	}))
	_assert("invalid_effect", not gd.apply_map_op(_map_id, { "type": gd.MAP_OP_EFFECT_TRIGGER, "effectId": "nope" }))

	# --- Submit solo (hors P2P) : applique et persiste ---------------------
	_assert("submit_place", gd.submit_map_op(_map_id, {
		"type": gd.MAP_OP_PLACE, "x": 4.0, "y": 3.0,
		"tool": { "mode": "marker", "markerType": "poi" },
	}))
	var marker_count := 0
	for tok_variant in gd.get_map_play_tokens(_map_id):
		if str((tok_variant as Dictionary).get("kind", "")) == "marker":
			marker_count += 1
	_assert("submit_applied", marker_count >= 1)

	# --- Legacy : apply_map_play_action toujours fonctionnel ----------------
	var before_effects: int = gd.get_map_effects(_map_id).size()
	gd.apply_map_play_action(_map_id, 5, 5, { "mode": "effect", "preset": "magic", "radius": 1.0 })
	_assert("legacy_apply", gd.get_map_effects(_map_id).size() == before_effects + 1)

	# Nettoyage de la carte de test.
	md.delete_map(_map_id)

	if _failed:
		print("simple_map_ops_test:FAIL")
		quit(1)
		return
	print("simple_map_ops_test:PASS")
	quit(0)

func _assert(label: String, ok: bool) -> void:
	print(("OK " if ok else "FAIL ") + label)
	if not ok:
		_failed = true
