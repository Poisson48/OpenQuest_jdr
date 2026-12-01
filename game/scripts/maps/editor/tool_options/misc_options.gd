extends RefCounted

## Panneau d'options d'outils — Outils divers : token, peinture de tuile, sélection et gomme par calque.
##
## Extrait de `map_editor_tool_options.gd` (V1) : mêmes contrôles, mêmes
## callbacks, même ordre. Reçoit l'éditeur (`_ed`) et le dispatcher
## (`_opts`, pour les helpers de widgets et la mémoire par outil).

const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")

var _ed
var _opts

func setup(editor, opts) -> void:
	_ed = editor
	_opts = opts

## Construit les réglages de la famille d'outils ; `false` si l'outil
## appartient à une autre famille (le dispatcher essaie le suivant).
func build(tool: String) -> bool:
	if tool == ToolsScript.TOKEN:
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Taille", 0.5, 6.0, _ed._token_size, 0.5, func(v): _ed._token_size = v)
		_opts._sep(_ed._tool_options)
		_opts._line_field(_ed._tool_options, "Nom", _ed._token_label, func(text): _ed._token_label = text)
		var kind_opt := OptionButton.new()
		for kind_entry in [["member", "Joueur"], ["npc", "PNJ"], ["monster", "Monstre"]]:
			var idx := kind_opt.item_count
			kind_opt.add_item(str(kind_entry[1]), idx)
			kind_opt.set_item_metadata(idx, str(kind_entry[0]))
			if str(kind_entry[0]) == _ed._token_kind:
				kind_opt.select(idx)
		kind_opt.item_selected.connect(func(index: int):
			_ed._token_kind = str(kind_opt.get_item_metadata(index))
			_opts._rebuild_tool_options()
		)
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Type", kind_opt)
		if _ed._token_kind == "npc":
			_opts._sep(_ed._tool_options)
			_opts._line_field(_ed._tool_options, "Dialogue", _ed._token_dialogue, func(text): _ed._token_dialogue = text)
		return true
	if tool == ToolsScript.PAINT:
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Pinceau", 0, 6, float(_ed._brush_size), 1, func(v): _ed._brush_size = int(v))
		_opts._option_note("Tuile : %s" % _ed._paint_tile)
		return true
	if tool == ToolsScript.SELECT:
		var sel_opt := OptionButton.new()
		sel_opt.add_item("Tous les calques", -1)
		sel_opt.set_item_metadata(0, -1)
		var sel_index := 0
		var layers: Array = _ed.doc.map_data.get("layers", [])
		for i in range(layers.size()):
			var layer_def: Dictionary = layers[i]
			var layer_id := int(layer_def.get("id", -1))
			var layer_name := str(layer_def.get("name", "Calque %d" % layer_id))
			sel_opt.add_item(layer_name, layer_id)
			sel_opt.set_item_metadata(i + 1, layer_id)
			if layer_id == _ed._select_target:
				sel_index = i + 1
		sel_opt.select(sel_index)
		sel_opt.item_selected.connect(func(index):
			_ed._select_target = int(sel_opt.get_item_metadata(index))
			_ed._set_status("Sélection : %s." % sel_opt.get_item_text(index))
		)
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Calque", sel_opt)
		_opts._option_note("Cliquez un objet. Calque ciblé : ne sélectionne que ce calque. Plusieurs objets superposés : un menu propose lequel prendre.")
		return true
	if tool == ToolsScript.ERASE:
		var target_opt := OptionButton.new()
		target_opt.add_item("Tout effacer", -1)
		target_opt.set_item_metadata(0, -1)
		var selected_index := 0
		var layers: Array = _ed.doc.map_data.get("layers", [])
		for i in range(layers.size()):
			var layer_def: Dictionary = layers[i]
			var layer_id := int(layer_def.get("id", -1))
			var layer_name := str(layer_def.get("name", "Calque %d" % layer_id))
			target_opt.add_item(layer_name, layer_id)
			target_opt.set_item_metadata(i + 1, layer_id)
			if layer_id == _ed._erase_target:
				selected_index = i + 1
		target_opt.select(selected_index)
		target_opt.item_selected.connect(func(index):
			_ed._erase_target = int(target_opt.get_item_metadata(index))
			_ed._set_status("Gomme : %s." % target_opt.get_item_text(index))
		)
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Cible", target_opt)
		_opts._option_note("Efface l'élément sous le curseur. Ciblez un calque pour ne retirer que ce calque (ex. le chemin sans les fleurs). Effacer un chemin remet aussi le terrain comme avant.")
		return true
	return false
