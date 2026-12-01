extends RefCounted

## Panneau d'options d'outils — Végétation & décor procédural : dispersion, zones de fleurs, décor contextuel, générateur de scène.
##
## Extrait de `map_editor_tool_options.gd` (V1) : mêmes contrôles, mêmes
## callbacks, même ordre. Reçoit l'éditeur (`_ed`) et le dispatcher
## (`_opts`, pour les helpers de widgets et la mémoire par outil).

const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")
const OrganicScatterScript := preload("res://scripts/maps/construction/organic_scatter.gd")
const ProceduralFlowerZoneScript := preload("res://scripts/maps/construction/procedural_flower_zone.gd")
const ProceduralSceneGeneratorScript := preload("res://scripts/maps/construction/procedural_scene_generator.gd")

var _ed
var _opts

func setup(editor, opts) -> void:
	_ed = editor
	_opts = opts

## Construit les réglages de la famille d'outils ; `false` si l'outil
## appartient à une autre famille (le dispatcher essaie le suivant).
func build(tool: String) -> bool:
	if tool == ToolsScript.SCATTER:
		var scatter_opt := OptionButton.new()
		for i in range(OrganicScatterScript.MODE_ORDER.size()):
			var mode_id := str(OrganicScatterScript.MODE_ORDER[i])
			scatter_opt.add_item(OrganicScatterScript.mode_label(mode_id), i)
			scatter_opt.set_item_metadata(i, mode_id)
			if mode_id == _ed._scatter_mode:
				scatter_opt.select(i)
		scatter_opt.item_selected.connect(func(index: int):
			_ed._scatter_mode = str(scatter_opt.get_item_metadata(index))
		)
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Mode", scatter_opt)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Densité", 0.2, 4.0, _ed._scatter_density, 0.1, func(v): _ed._scatter_density = v)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Taille", 0.3, 3.0, _ed._scatter_size, 0.1, func(v): _ed._scatter_size = v)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Rayon", 0.3, 5.0, _ed._scatter_radius, 0.1, func(v): _ed._scatter_radius = v)
		_opts._sep(_ed._tool_options)
		_ed._checkbox(_ed._tool_options, "Remplir la zone (sinon bordure du tracé)", _ed._scatter_zone_mode,
			func(on): _ed._scatter_zone_mode = on)
		_opts._option_note("Clic-glisser : disperse %s autour du trait (rotations/échelles variées, sans doublon de case, eau évitée). Un seul undo par trait." % OrganicScatterScript.mode_label(_ed._scatter_mode).to_lower())
		return true
	if tool == ToolsScript.FLOWER_ZONE:
		var flower_opt := OptionButton.new()
		for i in range(ProceduralFlowerZoneScript.FLOWER_TYPES.size()):
			var entry: Dictionary = ProceduralFlowerZoneScript.FLOWER_TYPES[i]
			flower_opt.add_item(str(entry["label"]), i)
			flower_opt.set_item_metadata(i, str(entry["id"]))
			if str(entry["id"]) == _ed._flower_zone_type:
				flower_opt.select(i)
		flower_opt.item_selected.connect(func(index: int):
			_ed._flower_zone_type = str(flower_opt.get_item_metadata(index))
		)
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Fleur", flower_opt)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Densité", 0.5, 8.0, _ed._flower_zone_density, 0.5, func(v): _ed._flower_zone_density = v)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Taille", 0.08, 0.6, _ed._flower_zone_size, 0.02, func(v): _ed._flower_zone_size = v)
		_opts._option_note("Clic-glisser pour dessiner une zone fermée : les fleurs du type choisi apparaissent uniquement dedans. Aucune herbe automatique.")
		return true
	if tool == ToolsScript.CONTEXT_DECOR:
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Rayon", 0.5, 8.0, _ed._context_decor_radius, 0.5, func(v): _ed._context_decor_radius = v)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Densité", 0.1, 2.0, _ed._context_decor_density, 0.1, func(v): _ed._context_decor_density = v)
		var reseed_btn := Button.new()
		reseed_btn.text = "Nouvelle graine"
		reseed_btn.add_theme_font_size_override("font_size", 12)
		reseed_btn.pressed.connect(func():
			_ed._context_decor_seed += 1
			_ed._set_status("Décor contextuel : nouvelle graine.")
		)
		_opts._sep(_ed._tool_options)
		_ed._tool_options.add_child(reseed_btn)
		_opts._option_note("Cliquez près d'un mur : buissons, rochers et haies sont semés le long de ses abords. Un seul undo, variations déterministes.")
		return true
	if tool == ToolsScript.SCENE_GEN or tool == ToolsScript.SCENE_ZONE:
		var style_opt := OptionButton.new()
		for i in range(ProceduralSceneGeneratorScript.STYLES.size()):
			var style_id := str(ProceduralSceneGeneratorScript.STYLES[i])
			style_opt.add_item(ProceduralSceneGeneratorScript.style_label(style_id), i)
			style_opt.set_item_metadata(i, style_id)
			if style_id == _ed._scene_style:
				style_opt.select(i)
		style_opt.item_selected.connect(func(index: int):
			_ed._scene_style = str(style_opt.get_item_metadata(index))
		)
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Style", style_opt)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Graine", 1.0, 99999.0, float(_ed._scene_seed), 1.0, func(v): _ed._scene_seed = int(v))
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Densité", 0.3, 2.0, _ed._scene_density, 0.1, func(v): _ed._scene_density = v)
		var regen_btn := Button.new()
		regen_btn.text = "Nouvelle graine"
		regen_btn.add_theme_font_size_override("font_size", 12)
		regen_btn.pressed.connect(func():
			_ed._scene_seed += 1
			_ed._set_status("Scène : nouvelle graine %d." % _ed._scene_seed)
		)
		_opts._sep(_ed._tool_options)
		_ed._tool_options.add_child(regen_btn)
		_opts._option_note("Clic-glisser une zone : génère un %s uniquement dans cette zone. Les grandes lignes viennent du MJ, le procédural complète le reste." % ProceduralSceneGeneratorScript.style_label(_ed._scene_style).to_lower())
		return true
	return false
