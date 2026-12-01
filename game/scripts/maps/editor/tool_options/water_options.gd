extends RefCounted

## Panneau d'options d'outils — Eau : peinture/niveau, rivière, lac (bassins) + ponts.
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
	if tool == ToolsScript.BRIDGE:
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Largeur (cases)", 0.6, 5.0, _ed._bridge_width, 0.1, func(v):
			_ed._bridge_width = v
		)
		_opts._option_note("Tracez le pont d’une rive à l’autre. Le tablier suit les extrémités et porte les figurines.")
		return true
	if tool == ToolsScript.WATER_PAINT:
		var water_opt := OptionButton.new()
		var water_modes := [
			["paint", "Peindre (niveau)"],
			["river", "Rivière (tracé)"],
			["lake", "Lac / mare (rectangle)"],
		]
		for i in range(water_modes.size()):
			water_opt.add_item(str(water_modes[i][1]), i)
			water_opt.set_item_metadata(i, str(water_modes[i][0]))
			if str(water_modes[i][0]) == _ed._water_mode:
				water_opt.select(i)
		water_opt.item_selected.connect(func(index):
			_ed._water_mode = str(water_opt.get_item_metadata(index))
			# Le bouton actif de la palette suit le mode (Rivière / Lac / Peindre).
			_ed.refresh_water_tool_active()
		)
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Mode", water_opt)
		if _ed._water_mode != "paint":
			var clear_water := Button.new()
			clear_water.text = "Supprimer tous les bassins"
			clear_water.tooltip_text = "Retire lacs, mares et rivières créés (annulable). Le niveau d'eau historique n'est pas touché."
			clear_water.add_theme_font_size_override("font_size", 12)
			clear_water.pressed.connect(func():
				var ids: Array = []
				for b in _ed.doc.water_bodies():
					ids.append(str((b as Dictionary).get("id", "")))
				for body_id in ids:
					_ed.doc.remove_water_body(body_id)
				if _ed._engine != null and _ed._engine.has_method("refresh_terrain"):
					_ed._engine.call("refresh_terrain", _ed.doc.map_data)
				_ed._refresh_overlay()
				_ed._refresh_panels()
				_ed._set_status("Bassins d'eau supprimés (%d)." % ids.size())
			)
			_opts._sep(_ed._tool_options)
			_ed._tool_options.add_child(clear_water)
		match _ed._water_mode:
			"river":
				_opts._sep(_ed._tool_options)
				_opts._spin_field(_ed._tool_options, "Largeur (cases)", 0.5, 6.0, _ed._water_river_width, 0.1, func(v):
					_ed._water_river_width = v
				)
				_opts._sep(_ed._tool_options)
				_opts._spin_field(_ed._tool_options, "Vitesse du courant", 0.0, 1.5, _ed._water_flow_speed, 0.05, func(v):
					_ed._water_flow_speed = v
				)
				_opts._sep(_ed._tool_options)
				_opts._spin_field(_ed._tool_options, "Lit à creuser (cases)", 0.0, 0.8, _ed._water_river_bed, 0.02, func(v):
					_ed._water_river_bed = v
				)
				_opts._sep(_ed._tool_options)
				_opts._spin_field(_ed._tool_options, "Profondeur d'eau (cases)", 0.05, 1.0, _ed._water_river_depth, 0.05, func(v):
					_ed._water_river_depth = v
				)
				_opts._option_note("Clic-glisser : tracez la rivière — le sens du tracé devient le sens du courant, les dénivelés deviennent des cascades, et la rivière creuse son lit puis le remplit d'eau sur la Profondeur réglée.")
			"lake":
				_opts._sep(_ed._tool_options)
				_opts._spin_field(_ed._tool_options, "Niveau (cases)", -1.0, 12.0, _ed._water_lake_level, 0.05, func(v):
					_ed._water_lake_level = v
				)
				_opts._spin_field(_ed._tool_options, "Profondeur du bassin", 0.0, 2.0, _ed._water_lake_bed, 0.05, func(v):
					_ed._water_lake_bed = v
				)
				_opts._option_note("Glissez pour creuser un bassin aux berges progressives. Réglez la profondeur à 0 pour remplir les creux existants.")
			_:
				_opts._sep(_ed._tool_options)
				_opts._spin_field(_ed._tool_options, "Pinceau", 0, 6, float(_ed._water_brush), 1, func(v): _ed._water_brush = int(v))
				_opts._sep(_ed._tool_options)
				_opts._spin_field(_ed._tool_options, "Profondeur", 0.1, 2.0, _ed._water_depth, 0.1, func(v): _ed._water_depth = v)
				_opts._option_note("Peint de l'eau en creusant le sol sous le niveau d'eau. Maj : effacer l'eau (remonte le sol).")
		return true
	return false
