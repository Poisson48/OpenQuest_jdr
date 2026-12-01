extends RefCounted

## Panneau d'options d'outils — Construction procédurale : murs/clôtures/chemins freehand, tracé organique, toits 2 pans/croupe.
##
## Extrait de `map_editor_tool_options.gd` (V1) : mêmes contrôles, mêmes
## callbacks, même ordre. Reçoit l'éditeur (`_ed`) et le dispatcher
## (`_opts`, pour les helpers de widgets et la mémoire par outil).

const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")
const ConstructionScript := preload("res://scripts/maps/editor/map_editor_construction.gd")

var _ed
var _opts

func setup(editor, opts) -> void:
	_ed = editor
	_opts = opts

## Construit les réglages de la famille d'outils ; `false` si l'outil
## appartient à une autre famille (le dispatcher essaie le suivant).
func build(tool: String) -> bool:
	if tool == ToolsScript.PROC_WALL:
		var wall_style_opt := OptionButton.new()
		var wall_styles := [
			["#a89d88", "Pierre claire"],
			["#8f8674", "Pierre grise"],
			["#b8a98b", "Chaux"],
			["#7b5c3d", "Bois"],
		]
		for i in range(wall_styles.size()):
			wall_style_opt.add_item(str(wall_styles[i][1]), i)
			wall_style_opt.set_item_metadata(i, str(wall_styles[i][0]))
			if str(wall_styles[i][0]) == _ed._proc_wall_color:
				wall_style_opt.select(i)
		wall_style_opt.item_selected.connect(func(index: int): _ed._proc_wall_color = str(wall_style_opt.get_item_metadata(index)))
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Style", wall_style_opt)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Hauteur", 0.5, 5.0, _ed._wall_height, 0.1, func(v): _ed._wall_height = v)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Lissage", 1, 10, float(_ed._organic_smoothing), 1, func(v): _ed._organic_smoothing = int(v))
		_opts._option_note("Clic-glisser libre : génère un seul mesh de mur continu (mitres) à partir de la courbe. Style, hauteur et lissage réglables.")
		return true
	if tool == ToolsScript.PROC_FENCE:
		var fence_tone_opt := OptionButton.new()
		var fence_tones := [["bois", "Bois"], ["bois_clair", "Bois clair"], ["bois_fonce", "Bois foncé"], ["pierre", "Pierre"]]
		for i in range(fence_tones.size()):
			fence_tone_opt.add_item(str(fence_tones[i][1]), i)
			fence_tone_opt.set_item_metadata(i, str(fence_tones[i][0]))
			if str(fence_tones[i][0]) == _ed._proc_fence_tone:
				fence_tone_opt.select(i)
		fence_tone_opt.item_selected.connect(func(index: int): _ed._proc_fence_tone = str(fence_tone_opt.get_item_metadata(index)))
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Teinte", fence_tone_opt)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Hauteur", 0.3, 2.5, _ed._proc_fence_height, 0.1, func(v): _ed._proc_fence_height = v)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Espacement", 0.4, 4.0, _ed._proc_fence_spacing, 0.1, func(v): _ed._proc_fence_spacing = v)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Lissage", 1, 10, float(_ed._organic_smoothing), 1, func(v): _ed._organic_smoothing = int(v))
		_opts._option_note("Clic-glisser libre : poteaux + lisses en un seul mesh le long de la courbe. Matière, hauteur et espacement réglables.")
		return true
	if tool == ToolsScript.PROC_PATH or tool == ToolsScript.PATH_BRUSH:
		var path_color_opt := OptionButton.new()
		var path_colors := [
			["#8a7654", "Terre"],
			["#c9b47e", "Sable"],
			["#8d8a80", "Pierre"],
		]
		for i in range(path_colors.size()):
			path_color_opt.add_item(str(path_colors[i][1]), i)
			path_color_opt.set_item_metadata(i, str(path_colors[i][0]))
			if str(path_colors[i][0]) == _ed._proc_path_color:
				path_color_opt.select(i)
		path_color_opt.item_selected.connect(func(index: int): _ed._proc_path_color = str(path_color_opt.get_item_metadata(index)))
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Couleur", path_color_opt)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Largeur", 0.3, 4.0, _ed._proc_path_width, 0.1, func(v): _ed._proc_path_width = v)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Creux", 0.0, 0.2, _ed._proc_path_depth, 0.005, func(v): _ed._proc_path_depth = v)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Lissage", 1, 10, float(_ed._organic_smoothing), 1, func(v): _ed._organic_smoothing = int(v))
		_opts._option_note("Clic-glisser libre : chemin peint dans le terrain, légèrement creusé, qui suit pentes et creux. Les bords sont irréguliers et la matière se fond dans le sol.")
		return true
	if tool == ToolsScript.ORGANIC:
		var organic_opt := OptionButton.new()
		for i in range(ConstructionScript.ORGANIC_STYLES.size()):
			var organic_style: Dictionary = ConstructionScript.ORGANIC_STYLES[i]
			organic_opt.add_item(str(organic_style["label"]), i)
			organic_opt.set_item_metadata(i, str(organic_style["path"]))
			if str(organic_style["path"]) == _ed._organic_asset:
				organic_opt.select(i)
		organic_opt.item_selected.connect(func(index: int):
			_ed._organic_asset = str(organic_opt.get_item_metadata(index))
		)
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Style", organic_opt)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Hauteur", 0.5, 5.0, _ed._wall_height, 0.1, func(v): _ed._wall_height = v)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Lissage", 1, 10, float(_ed._organic_smoothing), 1, func(v): _ed._organic_smoothing = int(v))
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Espacement", 0.0, 6.0, _ed._organic_spacing, 0.1, func(v): _ed._organic_spacing = v)
		_opts._option_note("Clic-glisser libre : courbe lissée (Catmull-Rom), modules orientés sur la tangente, sans trou. Relâchez pour construire (un seul undo).")
		return true
	if tool == ToolsScript.PROC_POLY_ROOF:
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Élévation", 0.0, 8.0, _ed._roof_height, 0.1, func(v): _ed._roof_height = v)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Hauteur", 0.3, 3.0, _ed._proc_poly_roof_height, 0.1, func(v): _ed._proc_poly_roof_height = v)
		_opts._option_note("Clic-glisser libre : dessinez l'emprise, le toit est triangulé depuis un sommet central. Couvre les formes irrégulières (L, U, courbes).")
		return true
	if tool == ToolsScript.PROC_ROOF:
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Élévation", 0.0, 8.0, _ed._roof_height, 0.1, func(v):
			_ed._roof_height = v
		)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Hauteur du toit", 0.3, 3.0, _ed._proc_roof_height, 0.1, func(v): _ed._proc_roof_height = v)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Débord", 0.0, 1.5, _ed._proc_roof_overhang, 0.05, func(v): _ed._proc_roof_overhang = v)
		var roof_style_opt := OptionButton.new()
		roof_style_opt.add_item("Deux pans", 0)
		roof_style_opt.set_item_metadata(0, "gable")
		roof_style_opt.add_item("Croupe", 1)
		roof_style_opt.set_item_metadata(1, "hip")
		roof_style_opt.select(0 if _ed._proc_roof_style == "gable" else 1)
		roof_style_opt.item_selected.connect(func(index: int): _ed._proc_roof_style = str(roof_style_opt.get_item_metadata(index)))
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Forme", roof_style_opt)
		var roof_tone_opt := OptionButton.new()
		var roof_tones := [["tuiles", "Tuiles rouges"], ["ardoise", "Ardoise"], ["chaume", "Chaume"]]
		for i in range(roof_tones.size()):
			roof_tone_opt.add_item(str(roof_tones[i][1]), i)
			roof_tone_opt.set_item_metadata(i, str(roof_tones[i][0]))
			if str(roof_tones[i][0]) == _ed._proc_roof_tone:
				roof_tone_opt.select(i)
		roof_tone_opt.item_selected.connect(func(index: int): _ed._proc_roof_tone = str(roof_tone_opt.get_item_metadata(index)))
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Teinte", roof_tone_opt)
		_opts._option_note("Clic-glisser un rectangle : un seul mesh à deux pans ou à croupe (débord + pignons), avec teinte tuiles/ardoise/chaume.")
		return true
	return false
