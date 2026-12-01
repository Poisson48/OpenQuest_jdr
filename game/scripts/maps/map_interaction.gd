extends RefCounted
class_name MapInteraction

## Interaction simple attachée à un lieu (area) d'une carte illustrée.
##
## Les champs sont stockés à plat dans le dictionnaire du lieu (comme les
## autres champs d'area, cf. `modify_element` qui n'écrase que `display`) :
##   interactionType, interactionText, interactionSpeaker,
##   interactionEffect, interactionData
##
## `sanitize()` normalise cet état plat vers une forme unique consommée par
## l'éditeur, la session et le rendu :
##   {"type", "text", "speaker", "effect", "data"}

const TYPE_NONE := "none"
const TYPE_MESSAGE := "message"
const TYPE_EFFECT := "effect"

const EFFECT_NONE := ""
const EFFECT_REVEAL_FOG := "reveal_fog"
const EFFECT_ROLL := "roll"
const EFFECT_SHOW_OBJECT := "show_object"

const EFFECTS := [EFFECT_REVEAL_FOG, EFFECT_ROLL, EFFECT_SHOW_OBJECT]
const TYPES := [TYPE_NONE, TYPE_MESSAGE, TYPE_EFFECT]

## Brouillard révélé par défaut autour de la case du lieu (rayon en cases).
const DEFAULT_REVEAL_RADIUS := 2
const DEFAULT_DICE := "1d20"

## Interaction vide au format normalisé.
static func default_interaction() -> Dictionary:
	return {
		"type": TYPE_NONE,
		"text": "",
		"speaker": "",
		"effect": "",
		"data": default_data(),
	}

## Données d'effet au format normalisé (toutes les clés toujours présentes).
static func default_data() -> Dictionary:
	return {
		"radius": DEFAULT_REVEAL_RADIUS,
		"dice": DEFAULT_DICE,
		"objectLabel": "",
		"objectText": "",
		"objectImage": "",
	}

## Normalise un lieu (clés plates `interaction*`) ou une interaction déjà
## normalisée. Tolérant : toute valeur absente / invalide retombe sur le défaut.
static func sanitize(area_or_interaction) -> Dictionary:
	var out := default_interaction()
	if not area_or_interaction is Dictionary:
		return out
	var source: Dictionary = area_or_interaction

	var type_id := str(source.get("type", source.get("interactionType", TYPE_NONE))).strip_edges().to_lower()
	if not TYPES.has(type_id):
		type_id = TYPE_NONE
	out["type"] = type_id
	out["text"] = str(source.get("text", source.get("interactionText", "")))
	out["speaker"] = str(source.get("speaker", source.get("interactionSpeaker", "")))

	var effect_id := str(source.get("effect", source.get("interactionEffect", EFFECT_NONE))).strip_edges().to_lower()
	if not EFFECTS.has(effect_id):
		effect_id = EFFECT_NONE
	out["effect"] = effect_id

	# Alias tolérés en entrée : `formula` (dé), `object` / `description` / `image`.
	var raw_data = source.get("data", source.get("interactionData", {}))
	var data := default_data()
	if raw_data is Dictionary:
		var src_data: Dictionary = raw_data
		data["radius"] = maxi(0, int(src_data.get("radius", DEFAULT_REVEAL_RADIUS)))
		var dice := str(src_data.get("dice", src_data.get("formula", DEFAULT_DICE))).strip_edges()
		data["dice"] = dice if not dice.is_empty() else DEFAULT_DICE
		data["objectLabel"] = str(src_data.get("objectLabel", src_data.get("object", "")))
		data["objectText"] = str(src_data.get("objectText", src_data.get("description", "")))
		data["objectImage"] = str(src_data.get("objectImage", src_data.get("image", "")))
	out["data"] = data
	return out

## Une interaction est active si un clic doit être intercepté : message posé,
## ou effet réellement configuré. `none` et effet vide ne sont pas actifs.
static func is_active(interaction) -> bool:
	var normalized := sanitize(interaction)
	var type_id := str(normalized.get("type", TYPE_NONE))
	if type_id == TYPE_MESSAGE:
		return true
	if type_id == TYPE_EFFECT:
		return EFFECTS.has(str(normalized.get("effect", "")))
	return false
