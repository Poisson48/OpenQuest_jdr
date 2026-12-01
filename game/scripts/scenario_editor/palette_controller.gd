extends RefCounted

## Palette de commandes de l'editeur de scenario — extrait de
## `scenario_editor.gd` (phase 3.6, composition `setup(editor)`).
##
## Responsabilites : ouverture de la palette (raccourci Ctrl+K et boutons de la
## barre slim), construction des commandes proposees et execution de l'action
## choisie. Aucun changement de comportement ; wrappers cote controleur.

const GraphControllerScript := preload("res://scripts/scenario_editor/graph_controller.gd")
const ConsoleChromeScript := preload("res://scripts/scenario_editor/console_chrome.gd")
const MODE_GRAPH := ConsoleChromeScript.MODE_GRAPH
const MODE_SCENARIO := ConsoleChromeScript.MODE_SCENARIO
const MODE_NPC := ConsoleChromeScript.MODE_NPC
const MODE_MAPS := ConsoleChromeScript.MODE_MAPS
const TOOL_SELECT := GraphControllerScript.TOOL_SELECT
const TOOL_LINK := GraphControllerScript.TOOL_LINK
const TOOL_NOTE := GraphControllerScript.TOOL_NOTE
const TOOL_FRAME := GraphControllerScript.TOOL_FRAME

## Editeur proprietaire (Control) — non type pour eviter le cycle de preload.
var _ed

func setup(editor) -> void:
	_ed = editor

func _open_palette() -> void:
	if _ed._palette == null or not is_instance_valid(_ed._palette):
		return
	_ed._palette.call("open", _ed._palette_items())

func _palette_items() -> Array:
	var items: Array = []
	for scene_variant in _ed._scenario.get("scenes", []):
		if typeof(scene_variant) != TYPE_DICTIONARY:
			continue
		var scene: Dictionary = scene_variant
		var scene_id := str(scene.get("id", ""))
		items.append({
			"id": "scene:" + scene_id,
			"label": str(scene.get("title", scene_id)),
			"hint": scene_id,
			"category": "Scènes",
		})
	var tool_defs: Array = [
		[TOOL_SELECT, "Sélection"],
		[TOOL_LINK, "Créer un lien"],
		[TOOL_NOTE, "Poser une note"],
		[TOOL_FRAME, "Créer un cadre"],
	]
	for tool_variant in tool_defs:
		var tool_def: Array = tool_variant
		items.append({
			"id": "tool:" + str(tool_def[0]),
			"label": str(tool_def[1]),
			"hint": "Outil",
			"category": "Outils",
		})
	var mode_defs: Array = [
		[MODE_GRAPH, "Vue Graphe"],
		[MODE_SCENARIO, "Vue Scénario"],
		[MODE_NPC, "Vue PNJ"],
		[MODE_MAPS, "Vue Cartes"],
	]
	for mode_variant in mode_defs:
		var mode_def: Array = mode_variant
		items.append({
			"id": "mode:" + str(mode_def[0]),
			"label": str(mode_def[1]),
			"hint": "Mode",
			"category": "Navigation",
		})
	var actions: Array = [
		["autolayout", "Auto-layout du graphe"],
		["fit", "Cadrer le graphe"],
		["validate", "Valider le scénario"],
		["save", "Enregistrer"],
		["addscene", "Ajouter une scène"],
		["addnpc", "Ajouter un PNJ"],
		["addtransition", "Ajouter une branche à la scène"],
		["focus", "Cadrer la scène sélectionnée"],
	]
	for action_variant in actions:
		var action_def: Array = action_variant
		items.append({
			"id": "act:" + str(action_def[0]),
			"label": str(action_def[1]),
			"hint": "Commande",
			"category": "Actions",
		})
	return items

func _on_palette_action(id: String) -> void:
	if id.begins_with("scene:"):
		_ed._set_mode(MODE_GRAPH)
		_ed._select_and_focus_scene(id.substr(6))
		return
	if id.begins_with("tool:"):
		_ed._set_tool(id.substr(5))
		return
	if id.begins_with("mode:"):
		_ed._set_mode(id.substr(5))
		return
	if id.begins_with("act:"):
		match id.substr(4):
			"autolayout":
				_ed._on_auto_layout_pressed()
			"fit":
				_ed._on_fit_view_pressed()
			"validate":
				_ed._on_validate_pressed()
			"save":
				_ed._on_save_pressed()
			"addscene":
				_ed._on_add_scene_pressed()
			"addnpc":
				_ed._on_add_npc_pressed()
			"addtransition":
				_ed._on_add_transition_pressed()
			"focus":
				if not _ed._selected_scene_id.is_empty():
					_ed._select_and_focus_scene(_ed._selected_scene_id)

func _is_text_input_focused() -> bool:
	var focus = _ed.get_viewport().gui_get_focus_owner()
	if focus == null:
		return false
	return focus is LineEdit or focus is TextEdit
