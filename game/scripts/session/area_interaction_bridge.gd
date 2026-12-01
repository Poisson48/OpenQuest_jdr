extends RefCounted
class_name AreaInteractionBridge

## Diffusion réseau des interactions de lieux (V1.5b).
##
## Un clic sur un lieu interactif (carte illustrée) déclenche une action locale
## ET une opération `area_interaction` diffusée à toute la table via le canal
## `submit_map_op` (autorité hôte). Toutes les fonctions sont pures ou ne
## manipulent que des données : la session (`session_shell`) fait le câblage UI.

## Action locale à jouer pour une interaction, en un plan lisible par la session.
## `interaction` vient de `MapData.get_area_interaction(area)`.
static func plan_for(area: Dictionary, interaction: Dictionary) -> Dictionary:
	var kind := str(interaction.get("type", "none"))
	var data: Dictionary = interaction.get("data", {}) if interaction.get("data", {}) is Dictionary else {}
	var plan := {
		"kind": "none",
		"areaId": str(area.get("id", "")),
		"payload": {},
		"broadcast": false,
	}
	match kind:
		"message":
			plan["kind"] = "message"
			plan["payload"] = {
				"speaker": str(interaction.get("speaker", "")),
				"text": str(interaction.get("text", "")),
			}
			plan["broadcast"] = true
		"effect":
			var effect := str(interaction.get("effect", ""))
			match effect:
				"roll":
					plan["kind"] = "dice"
					plan["payload"] = {"formula": str(data.get("dice", "1d20"))}
					plan["broadcast"] = true
				"show_object":
					plan["kind"] = "object"
					plan["payload"] = {
						"label": str(data.get("objectLabel", "")),
						"text": str(data.get("objectText", "")),
						"image": str(data.get("objectImage", "")),
					}
					plan["broadcast"] = true
				"reveal_fog":
					plan["kind"] = "reveal_fog"
					plan["payload"] = {"radius": float(data.get("radius", 3.0))}
					# Révélation : effet de jeu hôte/solo, pas de carte à diffuser.
					plan["broadcast"] = false
	return plan

## Opération réseau correspondant à un plan (à passer à GameData.submit_map_op).
static func build_op(plan: Dictionary, sender_id: String = "") -> Dictionary:
	return {
		"type": "area_interaction",
		"id": "%s-%d-%s" % [str(plan.get("areaId", "")), Time.get_ticks_msec(), sender_id],
		"areaId": str(plan.get("areaId", "")),
		"kind": str(plan.get("kind", "")),
		"payload": plan.get("payload", {}) if plan.get("payload", {}) is Dictionary else {},
		"from": sender_id,
	}

## Événements jamais vus parmi `events` (curseur par identifiant d'événement).
## `seen_ids` est mis à jour en place (Dictionary id → true).
static func unseen(events: Array, seen_ids: Dictionary) -> Array:
	var out: Array = []
	for event_variant in events:
		if not event_variant is Dictionary:
			continue
		var event: Dictionary = event_variant
		var event_id := str(event.get("id", ""))
		if event_id.is_empty() or seen_ids.has(event_id):
			continue
		seen_ids[event_id] = true
		out.append(event)
	return out

## Libellé d'affichage d'un événement reçu (journal / carte objet).
static func describe_event(event: Dictionary) -> Dictionary:
	var payload: Dictionary = event.get("payload", {}) if event.get("payload", {}) is Dictionary else {}
	match str(event.get("kind", "")):
		"message":
			return {
				"type": "message",
				"speaker": str(payload.get("speaker", "")),
				"text": str(payload.get("text", "")),
			}
		"dice":
			return {"type": "dice", "formula": str(payload.get("formula", ""))}
		"object":
			return {
				"type": "object",
				"label": str(payload.get("label", "")),
				"text": str(payload.get("text", "")),
				"image": str(payload.get("image", "")),
			}
	return {"type": str(event.get("kind", ""))}
