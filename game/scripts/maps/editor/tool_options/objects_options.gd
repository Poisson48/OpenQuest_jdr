extends RefCounted

## Panneau d'options d'outils — Objets & lieux : marqueur, effet, zones, décor PNG, objet 3D, lieu, template.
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
	if tool == ToolsScript.MARKER:
		_opts._option_note("Type : %s %s" % [MapData.get_marker_emoji(_ed._marker_type), MapData.get_marker_label(_ed._marker_type)])
		return true
	if tool == ToolsScript.EFFECT:
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Rayon", 0.25, 8.0, _ed._effect_radius, 0.25, func(v): _ed._effect_radius = v)
		_opts._option_note("Preset : %s" % _ed._effect_preset)
		return true
	if tool in [ToolsScript.ZONE, ToolsScript.ZONE_RECT, ToolsScript.ZONE_POLY]:
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Rayon", 0.25, 12.0, _ed._zone_radius, 0.25, func(v): _ed._zone_radius = v)
		_opts._sep(_ed._tool_options)
		_opts._line_field(_ed._tool_options, "Nom", _ed._zone_label, func(text): _ed._zone_label = text)
		return true
	if tool == ToolsScript.PROP:
		if _ed._prop_asset.is_empty():
			_opts._option_note("Aucun décor sélectionné. Ouvrez l'onglet Biblio pour en choisir un.")
		else:
			_opts._option_note("Décor : %s" % _ed._prop_asset.get_file())
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Taille (cases)", 0.25, 40.0, _ed._prop_size, 0.25, func(v):
			_ed._prop_size = v
			_ed._refresh_ghost()
		)
		_opts._sep(_ed._tool_options)
		_ed._checkbox(_ed._tool_options, "Dressé face caméra", _ed._prop_standing, func(on):
			_ed._prop_standing = on
			_ed._refresh_ghost()
		)
		_opts._option_note("Rotation : %d° (R pour pivoter)" % int(_ed._prop_rotation))
		return true
	if tool == ToolsScript.MESH:
		if _ed._mesh_asset.is_empty():
			_opts._option_note("Aucun objet 3D sélectionné. Ouvrez l'onglet Biblio → Objets 3D.")
		else:
			_opts._option_note("Objet 3D : %s" % _ed._mesh_asset.get_file())
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Échelle", 0.1, 10.0, _ed._mesh_scale, 0.1, func(v):
			_ed._mesh_scale = v
			_ed._refresh_ghost()
		)
		var snap_chk := CheckBox.new()
		snap_chk.text = "Aimantation aux bâtiments"
		snap_chk.button_pressed = _ed._mesh_snap_modules
		snap_chk.tooltip_text = "Toits et façades se posent automatiquement sur le bâtiment le plus proche."
		snap_chk.toggled.connect(func(on): _ed._mesh_snap_modules = on)
		_opts._sep(_ed._tool_options)
		_ed._tool_options.add_child(snap_chk)
		var stack_chk := CheckBox.new()
		stack_chk.text = "Empilement automatique"
		stack_chk.button_pressed = _ed._auto_stack
		stack_chk.tooltip_text = "Pose l'objet sur le dessus d'un objet existant qui recouvre son emprise."
		stack_chk.toggled.connect(func(on): _ed._auto_stack = on)
		_opts._sep(_ed._tool_options)
		_ed._tool_options.add_child(stack_chk)
		_opts._option_note("Rotation : %d° (R pour pivoter)" % int(_ed._mesh_rotation))
		return true
	if tool == ToolsScript.AREA:
		_opts._sep(_ed._tool_options)
		_opts._line_field(_ed._tool_options, "Nom du lieu", _ed._area_label, func(text): _ed._area_label = text)
		var cat := OptionButton.new()
		for i in range(MapData.AREA_CATEGORIES.size()):
			var category: Dictionary = MapData.AREA_CATEGORIES[i]
			cat.add_item("%s %s" % [category["icon"], category["label"]], i)
			cat.set_item_metadata(i, str(category["id"]))
			if str(category["id"]) == _ed._area_category:
				cat.select(i)
		cat.item_selected.connect(func(index): _ed._area_category = str(cat.get_item_metadata(index)))
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Catégorie", cat)
		_opts._option_note("Glissez pour délimiter le lieu, puis reliez-lui une carte depuis l'inspecteur.")
		return true
	if tool == ToolsScript.TEMPLATE:
		_opts._option_note("Template : %s (rotation %d°)" % [
			_ed._selected_template if not _ed._selected_template.is_empty() else "aucun",
			_ed._template_rotation * 90,
		])
		return true
	return false
