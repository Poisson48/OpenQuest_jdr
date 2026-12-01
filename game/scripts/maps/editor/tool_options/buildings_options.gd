extends RefCounted

## Panneau d'options d'outils — Bâtiments : murs, pièce, toit, dallage, maison rapide, porte/fenêtre, meubles, escalier, intérieur, clôture, chemin.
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
	if tool == ToolsScript.MESH_WALL:
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Hauteur", 0.5, 5.0, _ed._wall_height, 0.1, func(v): _ed._wall_height = v)
		_opts._option_note("Glissez le long du tracé : segments de mur 3D (mur.glb) orientés et alignés au terrain. Idéal pour fermer une cour ou un bâtiment.")
		return true
	if tool == ToolsScript.ROOM_3D:
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Hauteur", 0.5, 5.0, _ed._wall_height, 0.1, func(v): _ed._wall_height = v)
		var room_flatten := CheckBox.new()
		room_flatten.text = "Aplatir l'emprise"
		room_flatten.button_pressed = _ed._flatten_build_footprint
		room_flatten.tooltip_text = "Nivelle le sol sous la pièce (moyenne des hauteurs) avant de poser les murs."
		room_flatten.toggled.connect(func(on): _ed._flatten_build_footprint = on)
		_opts._sep(_ed._tool_options)
		_ed._tool_options.add_child(room_flatten)
		_opts._option_note("Glissez un rectangle : 4 murs pour une pièce fermée, sol aplati. Ajoutez ensuite dallage, portes, fenêtres et toit.")
		return true
	if tool == ToolsScript.ROOF_3D:
		var roof_opt := OptionButton.new()
		for i in range(ConstructionScript.ROOF_STYLES.size()):
			var roof_style: Dictionary = ConstructionScript.ROOF_STYLES[i]
			roof_opt.add_item(str(roof_style["label"]), i)
			roof_opt.set_item_metadata(i, str(roof_style["path"]))
			if str(roof_style["path"]) == _ed._roof_asset:
				roof_opt.select(i)
		roof_opt.item_selected.connect(func(index: int): _ed._roof_asset = str(roof_opt.get_item_metadata(index)))
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Style", roof_opt)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Hauteur", 0.2, 10.0, _ed._roof_height, 0.1, func(v): _ed._roof_height = v)
		_opts._option_note("Glissez un rectangle au-dessus d'une pièce : génère une grille de tuiles de toit 2 pans.")
		return true
	if tool == ToolsScript.FLOOR_3D:
		var floor_opt := OptionButton.new()
		for i in range(ConstructionScript.FLOOR_MATERIALS.size()):
			var floor_mat: Dictionary = ConstructionScript.FLOOR_MATERIALS[i]
			floor_opt.add_item(str(floor_mat["label"]), i)
			floor_opt.set_item_metadata(i, int(floor_mat["id"]))
			if int(floor_mat["id"]) == _ed._floor_material:
				floor_opt.select(i)
		floor_opt.item_selected.connect(func(index: int): _ed._floor_material = int(floor_opt.get_item_metadata(index)))
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Matière", floor_opt)
		var flatten_chk := CheckBox.new()
		flatten_chk.text = "Niveler le sol"
		flatten_chk.button_pressed = _ed._floor_flatten
		flatten_chk.toggled.connect(func(on): _ed._floor_flatten = on)
		_opts._sep(_ed._tool_options)
		_ed._tool_options.add_child(flatten_chk)
		_opts._option_note("Glissez un rectangle à l'intérieur d'une pièce : dallage de pierre (matière 2) et sol à plat.")
		return true
	if tool == ToolsScript.HOUSE_3D:
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Hauteur murs", 0.5, 5.0, _ed._wall_height, 0.1, func(v): _ed._wall_height = v)
		var house_flatten := CheckBox.new()
		house_flatten.text = "Aplatir l'emprise"
		house_flatten.button_pressed = _ed._flatten_build_footprint
		house_flatten.tooltip_text = "Nivelle le sol sous la maison avant murs, dallage et toit."
		house_flatten.toggled.connect(func(on): _ed._flatten_build_footprint = on)
		_opts._sep(_ed._tool_options)
		_ed._tool_options.add_child(house_flatten)
		var auto_interior := CheckBox.new()
		auto_interior.text = "Intérieur lié automatique"
		auto_interior.button_pressed = _ed._house_auto_interior
		auto_interior.tooltip_text = "Crée une carte intérieure liée derrière la porte, avec le mobilier de base."
		auto_interior.toggled.connect(func(on): _ed._house_auto_interior = on)
		_opts._sep(_ed._tool_options)
		_ed._tool_options.add_child(auto_interior)
		var auto_windows := CheckBox.new()
		auto_windows.text = "Fenêtres automatiques"
		auto_windows.button_pressed = _ed._house_auto_windows
		auto_windows.tooltip_text = "Pose une fenêtre sur chaque mur latéral (murs assez hauts requis)."
		auto_windows.toggled.connect(func(on): _ed._house_auto_windows = on)
		_opts._sep(_ed._tool_options)
		_ed._tool_options.add_child(auto_windows)
		var proc_roof_chk := CheckBox.new()
		proc_roof_chk.text = "Toit procédural"
		proc_roof_chk.button_pressed = _ed._house_proc_roof
		proc_roof_chk.tooltip_text = "Utilise un seul mesh de toit (tuiles/ardoise/chaume) au lieu des modules."
		proc_roof_chk.toggled.connect(func(on): _ed._house_proc_roof = on)
		_opts._sep(_ed._tool_options)
		_ed._tool_options.add_child(proc_roof_chk)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Étages", 1, 3, float(_ed._house_floors), 1, func(v): _ed._house_floors = int(v))
		_opts._option_note("Glissez un rectangle : murs + dallage + toit + porte au centre du mur avant, sol aplati, en une seule action.")
		return true
	if tool == ToolsScript.WINDOW_3D:
		_opts._option_note("Cliquez sur un mur 3D : fenêtre à volets sur la façade extérieure. Murs hauts recommandés.")
		return true
	if tool == ToolsScript.FURNISH_3D:
		var furnish_opt := OptionButton.new()
		for i in range(ConstructionScript.FURNITURE_PRESETS.size()):
			var furn: Dictionary = ConstructionScript.FURNITURE_PRESETS[i]
			furnish_opt.add_item(str(furn["label"]), i)
			furnish_opt.set_item_metadata(i, str(furn["id"]))
			if str(furn["id"]) == _ed._furnish_preset:
				furnish_opt.select(i)
		furnish_opt.item_selected.connect(func(index: int):
			_ed._furnish_preset = str(furnish_opt.get_item_metadata(index))
		)
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Mobilier", furnish_opt)
		_opts._option_note("Cliquez dans une pièce : l'ensemble de mobilier est posé autour du point, aligné au sol.")
		return true
	if tool == ToolsScript.STAIRS_3D:
		_opts._option_note("Cliquez près d'un mur : escalier extérieur adossé à la façade ; ailleurs, escalier libre.")
		return true
	if tool == ToolsScript.INTERIOR_3D:
		_opts._option_note("Cliquez sur une porte 3D : crée un lieu + une carte intérieure indépendante (12 × 9, pièce de départ), puis l'ouvre.")
		return true
	if tool == ToolsScript.FENCE_3D:
		var fence_opt := OptionButton.new()
		for i in range(ConstructionScript.FENCE_STYLES.size()):
			var fence_style: Dictionary = ConstructionScript.FENCE_STYLES[i]
			fence_opt.add_item(str(fence_style["label"]), i)
			fence_opt.set_item_metadata(i, str(fence_style["path"]))
			if str(fence_style["path"]) == _ed._fence_asset:
				fence_opt.select(i)
		fence_opt.item_selected.connect(func(index: int): _ed._fence_asset = str(fence_opt.get_item_metadata(index)))
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Style", fence_opt)
		_opts._option_note("Glissez le long d'une limite : clôture modulaire alignée au terrain.")
		return true
	if tool == ToolsScript.PATH_3D:
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Largeur", 1, 4, float(_ed._path_width), 1, func(v): _ed._path_width = int(v))
		var path_opt := OptionButton.new()
		for i in range(ConstructionScript.FLOOR_MATERIALS.size()):
			var path_mat: Dictionary = ConstructionScript.FLOOR_MATERIALS[i]
			path_opt.add_item(str(path_mat["label"]), i)
			path_opt.set_item_metadata(i, int(path_mat["id"]))
			if int(path_mat["id"]) == _ed._path_material:
				path_opt.select(i)
		path_opt.item_selected.connect(func(index: int): _ed._path_material = int(path_opt.get_item_metadata(index)))
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Matière", path_opt)
		_opts._option_note("Glissez un tracé : chemin peint au sol (terre par défaut), largeur réglable.")
		return true
	return false
