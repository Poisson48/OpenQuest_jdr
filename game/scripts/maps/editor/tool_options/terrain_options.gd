extends RefCounted

## Panneau d'options d'outils — Terrain : relief classique et sculpture 3D, spline de relief, matières du sol, brouillard.
##
## Extrait de `map_editor_tool_options.gd` (V1) : mêmes contrôles, mêmes
## callbacks, même ordre. Reçoit l'éditeur (`_ed`) et le dispatcher
## (`_opts`, pour les helpers de widgets et la mémoire par outil).

const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")
const DocumentScript := preload("res://scripts/maps/editor/map_edit_document.gd")
const DirtyLayersScript := preload("res://scripts/core/maps/dirty_layers.gd")

var _ed
var _opts

func setup(editor, opts) -> void:
	_ed = editor
	_opts = opts

## Construit les réglages de la famille d'outils ; `false` si l'outil
## appartient à une autre famille (le dispatcher essaie le suivant).
func build(tool: String) -> bool:
	if tool == ToolsScript.TERRAIN_SPLINE:
		var spline_mode_opt := OptionButton.new()
		var spline_modes := [
			["ridge", "Crête"], ["valley", "Vallée"],
			["flatten", "Aplatir"], ["smooth", "Lisser"],
		]
		for i in range(spline_modes.size()):
			spline_mode_opt.add_item(str(spline_modes[i][1]), i)
			spline_mode_opt.set_item_metadata(i, str(spline_modes[i][0]))
			if str(spline_modes[i][0]) == _ed._terrain_spline_mode:
				spline_mode_opt.select(i)
		spline_mode_opt.item_selected.connect(func(index):
			_ed._terrain_spline_mode = str(spline_mode_opt.get_item_metadata(index))
		)
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Mode", spline_mode_opt)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Largeur", 0.5, 10.0, _ed._terrain_spline_width, 0.5, func(v): _ed._terrain_spline_width = v)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Force", 0.05, 2.0, _ed._terrain_spline_strength, 0.05, func(v): _ed._terrain_spline_strength = v)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Lissage", 1, 10, float(_ed._terrain_spline_smoothing), 1, func(v): _ed._terrain_spline_smoothing = int(v))
		_opts._option_note("Clic-glisser libre : déforme le terrain le long du tracé. Crête/vallée pour les collines, aplatir pour une plateforme, lisser pour adoucir.")
		return true
	if tool == ToolsScript.TERRAIN_HEIGHT:
		var mode_opt := OptionButton.new()
		var relief_modes := [
			["raise", "Monter"], ["lower", "Baisser"],
			["flatten", "Aplatir"], ["smooth", "Lisser"],
			["carve", "Creuser (3D)"], ["fill", "Remblayer (3D)"],
			["smooth3d", "Lisser (3D)"], ["flatten3d", "Aplatir (3D)"],
			["clay3d", "Argile (Clay)"], ["claystrips3d", "Bandes d'argile"],
			["scrape3d", "Raboter (Scrape)"], ["fillh3d", "Remplir (Fill)"],
			["pinch3d", "Crête / Pincer"], ["layer3d", "Couche (Layer)"],
			["grab3d", "Attraper (Grab)"], ["snake3d", "Serpent (Snake Hook)"],
			["thumb3d", "Pouce (Thumb)"], ["elastic3d", "Élastique"],
			["inflate3d", "Gonfler (Inflate)"], ["blob3d", "Boule (Blob)"],
			["sharp3d", "Dessin net (Draw Sharp)"], ["boundary3d", "Bords (Boundary)"],
			["simplify3d", "Simplifier (Simplify)"], ["pose3d", "Pivoter (Pose)"],
			["cloth3d", "Drapé (Cloth)"],
		]
		for i in range(relief_modes.size()):
			mode_opt.add_item(str(relief_modes[i][1]), i)
			mode_opt.set_item_metadata(i, str(relief_modes[i][0]))
			if str(relief_modes[i][0]) == _ed._relief_mode:
				mode_opt.select(i)
		mode_opt.item_selected.connect(func(index):
			_ed._relief_mode = str(mode_opt.get_item_metadata(index))
			# Les réglages changent de famille (classique ↔ 3D) : la barre est
			# reconstruite pour afficher/masquer les champs et boutons concernés.
			_ed._rebuild_tool_options()
		)
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Mode", mode_opt)
		var volumetric: bool = _ed._relief_mode in ["carve", "fill", "smooth3d",
			"flatten3d", "scrape3d", "fillh3d", "pinch3d", "layer3d",
			"clay3d", "claystrips3d", "grab3d", "snake3d", "thumb3d",
			"elastic3d", "inflate3d", "blob3d", "sharp3d", "boundary3d",
			"simplify3d", "pose3d", "cloth3d"]
		# Mémorisation par outil : pinceau/force (classique) et rayon/profondeur
		# (3D) se partagent les mêmes index — on ne restaure pas une valeur d'une
		# famille dans l'autre lors d'un changement de mode.
		if volumetric != _opts._relief_options_volumetric:
			_opts._saved_per_tool[_opts._options_tool_id] = {}
		_opts._relief_options_volumetric = volumetric
		if volumetric:
			_opts._sep(_ed._tool_options)
			# En-tête façon Blender : Rayon / Force en curseurs compacts +
			# bascules de symétrie X/Y/Z.
			_opts._slider_field(_ed._tool_options, "Rayon", 0.3, 6.0, _ed._carve_radius, 0.05, func(v):
				_ed._carve_radius = v
				_ed._refresh_ghost()
			)
			if _ed._relief_mode != "smooth3d":
				_opts._slider_field(_ed._tool_options, "Force", 0.05, 4.0, _ed._sculpt_strength, 0.01, func(v):
					_ed._sculpt_strength = v
				)
				# Dégradé (falloff) façon Blender + auto-lissage du pourtour.
				var falloff_opt := OptionButton.new()
				var falloffs := [
					["Doux", 0], ["Sphère", 1], ["Racine", 2],
					["Net", 3], ["Linéaire", 4], ["Constant", 5],
				]
				for fi in range(falloffs.size()):
					falloff_opt.add_item(str(falloffs[fi][0]), fi)
					falloff_opt.set_item_metadata(fi, int(falloffs[fi][1]))
					if int(falloffs[fi][1]) == _ed._brush_falloff:
						falloff_opt.select(fi)
				falloff_opt.item_selected.connect(func(index):
					_ed._brush_falloff = int(falloff_opt.get_item_metadata(index))
				)
				_opts._field_hbox(_ed._tool_options, "Dégradé", falloff_opt)
				_opts._slider_field(_ed._tool_options, "Auto-lissage", 0.0, 1.0, _ed._brush_auto_smooth, 0.05, func(v):
					_ed._brush_auto_smooth = v
				)
			_opts._sep(_ed._tool_options)
			var sym_row := HBoxContainer.new()
			var sym_label := Label.new()
			sym_label.text = "Symétrie"
			sym_label.custom_minimum_size = Vector2(84, 0)
			sym_row.add_child(sym_label)
			for axis in [["X", "_sym_x"], ["Y", "_sym_y"], ["Z", "_sym_z"]]:
				var btn := Button.new()
				btn.text = str(axis[0])
				btn.toggle_mode = true
				btn.button_pressed = bool(_ed.get(axis[1]))
				btn.tooltip_text = "Miroir %s : le geste est répété symétriquement (un seul undo)." % str(axis[0])
				btn.custom_minimum_size = Vector2(34, 0)
				var axis_name: String = str(axis[1])
				btn.toggled.connect(func(on: bool):
					_ed.set(axis_name, on)
					_ed._set_status("Symétrie %s : %s." % [str(axis[0]), "activée" if on else "désactivée"])
				)
				sym_row.add_child(btn)
			_ed._tool_options.add_child(sym_row)
			var clear_btn := Button.new()
			clear_btn.text = "Effacer la sculpture 3D"
			clear_btn.tooltip_text = "Remet à zéro la sculpture ET les creusements (grottes/tunnels) — annulable."
			clear_btn.add_theme_font_size_override("font_size", 12)
			clear_btn.pressed.connect(func():
				_ed.doc.clear_sculpt()
				_ed.doc.clear_carves()
				if _ed._engine != null and _ed._engine.has_method("refresh_terrain"):
					_ed._engine.call("refresh_terrain", _ed.doc.map_data)
				_ed._refresh_overlay()
				_ed._refresh_panels()
				_ed._set_status("Sculpture 3D effacée.")
			)
			_opts._sep(_ed._tool_options)
			_ed._tool_options.add_child(clear_btn)
			match _ed._relief_mode:
				"carve":
					_opts._option_note("Clic-glisser : retire la terre là où pointe le curseur — sol, flancs, parois, voûtes — en continu, comme une brosse d'argile. Undo par trait.")
				"fill":
					_opts._option_note("Clic-glisser : ajoute de la terre là où pointe le curseur (buttes, talus, surplombs), en continu. Undo par trait.")
				"smooth3d":
					_opts._option_note("Clic-glisser : lisse le relief sculpté (gomme les bosses et les creux). Undo par trait.")
				"clay3d":
					_opts._option_note("Argile (Clay de Blender) : pose de la terre par couches franches, profil en plateau. Undo par trait.")
				"claystrips3d":
					_opts._option_note("Bandes d'argile (Clay Strips) : pose rectangulaire orientée le long du trait — empilement typique de l'argile. Undo par trait.")
				"scrape3d":
					_opts._option_note("Raboter (Scrape) : n'abaisse que les points hauts vers le niveau de départ du trait — écrête une crête sans toucher les creux. Undo par trait.")
				"fillh3d":
					_opts._option_note("Remplir (Fill) : ne relève que les creux vers le niveau de départ du trait — comble les fissures sans écraser les reliefs. Undo par trait.")
				"pinch3d":
					_opts._option_note("Crête / Pincer : attire la surface vers la hauteur du point central — crée des crêtes nettes et des plis. Undo par trait.")
				"layer3d":
					_opts._option_note("Couche (Layer) : chaque trait monte d'une couche (la Force) et s'y arrête — empile des terrasses régulières. Undo par trait.")
				"grab3d":
					_opts._option_note("Attraper (Grab) : la matière suit ta souris — tire une bosse, une bosse la suit. Undo par trait.")
				"snake3d":
					_opts._option_note("Serpent (Snake Hook) : étire une langue de terre le long du geste (corniches, bras de falaise). Undo par trait.")
				"thumb3d":
					_opts._option_note("Pouce (Thumb) : pousse la matière dans la direction du geste, comme un pouce dans l'argile. Undo par trait.")
				"elastic3d":
					_opts._option_note("Élastique : tire la surface avec un dégradé large — le centre suit davantage que les bords. Undo par trait.")
				"inflate3d":
					_opts._option_note("Gonfler (Inflate) : dilate la matière autour du curseur. Maj : dégonfler. Undo par trait.")
				"blob3d":
					_opts._option_note("Boule (Blob) : le volume gonfle dans toutes les directions (le sommet monte et s'élargit). Undo par trait.")
				"sharp3d":
					_opts._option_note("Dessin net (Draw Sharp) : traits fins à parois raides — détails, craquelures, fissures. Undo par trait.")
				"boundary3d":
					_opts._option_note("Bords (Boundary) : lissage LATÉRAL — assouplit pourtours, parois et raccords sans toucher aux hauteurs. Undo par trait.")
				"simplify3d":
					_opts._option_note("Simplifier (Simplify) : réduit le détail du relief (micro-reliefs gommés, forme générale conservée). Undo par trait.")
				"pose3d":
					_opts._option_note("Pivoter (Pose) : fait tourner la matière autour du curseur — tord un relief, crée une spirale. Undo par trait.")
				"cloth3d":
					_opts._option_note("Drapé (Cloth) : la matière s'affaisse vers les creux — plis doux, tassement naturel. Undo par trait.")
				_:
					_opts._option_note("Clic-glisser : aplatit la terre vers le niveau du point de départ du trait — plateaux, terrasses, plages. Undo par trait.")
		else:
			_opts._sep(_ed._tool_options)
			_opts._slider_field(_ed._tool_options, "Rayon (cases)", 0.5, 8.0, _ed._relief_radius, 0.5, func(v):
				_ed._relief_radius = v
				_ed._refresh_ghost()
			)
			_opts._sep(_ed._tool_options)
			_opts._slider_field(_ed._tool_options, "Intensité", 0.05, 2.0, _ed._relief_strength, 0.05, func(v):
				_ed._relief_strength = v
			)
			var flatten_btn := Button.new()
			flatten_btn.text = "Niveler tout"
			flatten_btn.tooltip_text = "Remet toutes les hauteurs à zéro (annulable)."
			flatten_btn.add_theme_font_size_override("font_size", 12)
			flatten_btn.pressed.connect(func():
				_ed.doc.clear_all_terrain()
				_ed._refresh_terrain_live()
				_ed._set_status("Relief nivelé à zéro.")
			)
			_opts._sep(_ed._tool_options)
			_ed._tool_options.add_child(flatten_btn)
			var modes := HBoxContainer.new()
			modes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			for mode in [["raise", "Élever"], ["lower", "Abaisser"], ["smooth", "Lisser"]]:
				var mode_id: String = mode[0]
				var button := Button.new()
				button.text = mode[1]
				button.toggle_mode = true
				button.button_pressed = _ed._relief_mode == mode_id
				button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				button.pressed.connect(func():
					_ed._relief_mode = mode_id
					_ed._rebuild_tool_options()
				)
				modes.add_child(button)
			_ed._tool_options.add_child(modes)
			_opts._option_note("Les objets 3D posés s'adaptent à la hauteur du terrain. Le relief est enregistré avec la carte.")
		return true
	if tool == ToolsScript.GROUND_MATERIAL:
		var mat_opt := OptionButton.new()
		var materials := [
			[DocumentScript.MATERIAL_GRASS, "Herbe", "🌿"],
			[DocumentScript.MATERIAL_DIRT, "Terre / chemin", "🟫"],
			[DocumentScript.MATERIAL_STONE, "Pierre / pavé", "🪨"],
			[DocumentScript.MATERIAL_SNOW, "Neige", "❄️"],
			[DocumentScript.MATERIAL_SAND, "Sable", "🏖️"],
		]
		for i in range(materials.size()):
			mat_opt.add_item("%s %s" % [materials[i][2], materials[i][1]], int(materials[i][0]))
			mat_opt.set_item_metadata(i, int(materials[i][0]))
			if int(materials[i][0]) == _ed._material_id:
				mat_opt.select(i)
		mat_opt.item_selected.connect(func(index):
			_ed._material_id = int(mat_opt.get_item_metadata(index))
		)
		_opts._sep(_ed._tool_options)
		_opts._field_hbox(_ed._tool_options, "Matière", mat_opt)
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Pinceau (cases)", 0.5, 8.0, _ed._material_radius, 0.5, func(v):
			_ed._material_radius = v
			_ed._refresh_ghost()
		)
		var fill_mat_btn := Button.new()
		fill_mat_btn.text = "Remplir tout"
		fill_mat_btn.tooltip_text = "Applique la matière choisie à toute la carte (annulable)."
		fill_mat_btn.add_theme_font_size_override("font_size", 12)
		fill_mat_btn.pressed.connect(func():
			_ed.doc.fill_all_material(_ed._material_id)
			_ed._sync_engine(false, DirtyLayersScript.of("ground"))
			_ed._set_status("Sol entièrement repeint.")
		)
		_opts._sep(_ed._tool_options)
		_ed._tool_options.add_child(fill_mat_btn)
		_opts._option_note("Peint la matière du sol. La carte doit être en mode sol 3D (terrain3d). Matière enregistrée avec la carte.")
		return true
	if tool == ToolsScript.FOG_REVEAL or tool == ToolsScript.FOG_HIDE:
		_opts._sep(_ed._tool_options)
		_opts._spin_field(_ed._tool_options, "Pinceau", 0, 6, float(_ed._fog_brush), 1, func(v): _ed._fog_brush = int(v))
		return true
	return false
