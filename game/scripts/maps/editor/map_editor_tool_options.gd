extends RefCounted

const CartographerThemeScript := preload("res://scripts/theme/cartographer_theme.gd")

## Options d'outils de l'éditeur de carte — extrait de `map_complex_editor.gd`.
##
## Reconstruit la barre d'options contextuelle HORIZONTALE (_rebuild_tool_options)
## : une seule ligne compacte sous la barre supérieure, un réglage par outil
## (murs, pièce, toit, dallage, porte/fenêtre, meubles, organique, végétation,
## décors, objets 3D, lieux, terrain, relief, templates…). Chaque réglage est un
## HBox « Label 12px #A1AFB2 + champ 28px » (_field_hbox), séparé du suivant par
## un VSeparator 1×20 #414E54 (_sep). Le module reçoit une référence à l'éditeur
## (`setup`) ; la logique métier (callbacks, valeurs `_ed.*`, branches par outil)
## est inchangée.
const ConstructionScript := preload("res://scripts/maps/editor/map_editor_construction.gd")
const DocumentScript := preload("res://scripts/maps/editor/map_edit_document.gd")
const OrganicScatterScript := preload("res://scripts/maps/construction/organic_scatter.gd")
const ProceduralFlowerZoneScript := preload("res://scripts/maps/construction/procedural_flower_zone.gd")
const ProceduralSceneGeneratorScript := preload("res://scripts/maps/construction/procedural_scene_generator.gd")
const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")
const DirtyLayersScript := preload("res://scripts/core/maps/dirty_layers.gd")
const TerrainOptionsScript := preload("res://scripts/maps/editor/tool_options/terrain_options.gd")
const WaterOptionsScript := preload("res://scripts/maps/editor/tool_options/water_options.gd")
const BuildingsOptionsScript := preload("res://scripts/maps/editor/tool_options/buildings_options.gd")
const ProceduralOptionsScript := preload("res://scripts/maps/editor/tool_options/procedural_options.gd")
const NatureOptionsScript := preload("res://scripts/maps/editor/tool_options/nature_options.gd")
const ObjectsOptionsScript := preload("res://scripts/maps/editor/tool_options/objects_options.gd")
const MiscOptionsScript := preload("res://scripts/maps/editor/tool_options/misc_options.gd")

## Éditeur propriétaire (Control) — non typé pour éviter le cycle de preload.
var _ed

## Scrub des valeurs : vrai pendant qu'un glisser (clic gauche maintenu) est
## actif sur le label d'un champ numérique ; le suivi utilise `label.gui_input`
## et `event.relative` (px) sur la fenêtre (mouse focus conservé pendant le drag).
var _scrubbing := false

## Mémorisation par outil : `_saved_per_tool[tool_id][index du champ]` retient la
## valeur de chaque SpinBox d'un outil entre deux passages sur cet outil.
var _saved_per_tool := {}
## tool_id de la barre d'options actuellement affichée.
var _options_tool_id := ""
## Index du prochain champ numérique créé pendant le rebuild courant.
var _spin_field_index := 0
## Famille de champs affichée pour l'outil relief (true = modes creuser/remblayer
## 3D) : pinceau/force et rayon/profondeur n'ont pas le même sens, une valeur
## mémorisée d'une famille ne doit pas être restaurée dans l'autre.
var _relief_options_volumetric := false
var _terrainOptions = TerrainOptionsScript.new()
var _waterOptions = WaterOptionsScript.new()
var _buildingsOptions = BuildingsOptionsScript.new()
var _proceduralOptions = ProceduralOptionsScript.new()
var _natureOptions = NatureOptionsScript.new()
var _objectsOptions = ObjectsOptionsScript.new()
var _miscOptions = MiscOptionsScript.new()

func setup(editor) -> void:
	_ed = editor
	_terrainOptions.setup(editor, self)
	_waterOptions.setup(editor, self)
	_buildingsOptions.setup(editor, self)
	_proceduralOptions.setup(editor, self)
	_natureOptions.setup(editor, self)
	_objectsOptions.setup(editor, self)
	_miscOptions.setup(editor, self)


# ===========================================================================
# Barre d'options horizontale — widgets compacts
# ===========================================================================

func _field_hbox(parent: Control, label_text: String, control: Control) -> HBoxContainer:
	# Un réglage de la barre : HBox { Label 12px #A1AFB2 + champ 28px }.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", CartographerThemeScript.color("secondary"))
	row.add_child(lbl)
	control.custom_minimum_size.y = 28.0
	row.add_child(control)
	# Pair label (enfant 0) + SpinBox (enfant 1) : le label devient scrubbable.
	if control is SpinBox:
		_make_scrubbable(lbl, control as SpinBox)
	return row

## Curseur compact façon Blender (label + HSlider + valeur éditable) pour la
## barre de sculpture : Rayon / Force.
func _slider_field(parent: Control, label_text: String, min_v: float,
		max_v: float, value: float, step: float, on_change: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(84, 0)
	row.add_child(lbl)
	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step
	slider.value = value
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(slider)
	var spin := SpinBox.new()
	spin.min_value = min_v
	spin.max_value = max_v
	spin.step = step
	spin.value = value
	spin.custom_minimum_size = Vector2(74, 0)
	row.add_child(spin)
	slider.value_changed.connect(func(v):
		if not is_equal_approx(spin.value, v):
			spin.value = v
		on_change.call(v)
	)
	spin.value_changed.connect(func(v):
		if not is_equal_approx(slider.value, v):
			slider.value = v
	)
	parent.add_child(row)
	return row

func _sep(parent: Control) -> void:
	# VSeparator 1×20 #414E54 entre deux réglages ; ignoré en tête de barre
	# (les enfants déjà queue_free() d'un rebuild ne comptent pas).
	for child in parent.get_children():
		if child.is_queued_for_deletion():
			continue
		var sep := VSeparator.new()
		sep.custom_minimum_size = Vector2(1, 20)
		sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var sep_bg := StyleBoxFlat.new()
		sep_bg.bg_color = CartographerThemeScript.color("border")
		sep.add_theme_stylebox_override("separator", sep_bg)
		parent.add_child(sep)
		return

func _spin_field(parent: Control, label_text: String, min_v: float, max_v: float, value: float, step: float, on_change: Callable) -> SpinBox:
	# Version horizontale de _ed._spin : label et champ groupés dans un HBox de
	# la barre. Valeurs et callbacks inchangés ; la valeur mémorisée pour l'outil
	# (si présente) est restaurée à la place de la valeur passée en paramètre.
	var spin := SpinBox.new()
	spin.min_value = min_v
	spin.max_value = max_v
	spin.step = step
	spin.value_changed.connect(func(v): on_change.call(v))
	if parent == _ed._tool_options:
		# Clé combinée tool_id + index du champ numérique.
		var saved: Dictionary = _saved_per_tool.get(_options_tool_id, {})
		if saved.has(_spin_field_index):
			# La restauration passe par `value` : value_changed déclenche le
			# callback métier, qui resynchronise la valeur `_ed.*` correspondante.
			spin.value = clampf(float(saved[_spin_field_index]), min_v, max_v)
		else:
			spin.set_value_no_signal(clampf(value, min_v, max_v))
		_spin_field_index += 1
	else:
		spin.set_value_no_signal(clampf(value, min_v, max_v))
	_field_hbox(parent, label_text, spin)
	return spin

func _make_scrubbable(label: Label, spin: SpinBox) -> void:
	# Scrub des valeurs : glisser horizontalement (clic gauche maintenu) sur le
	# label d'un champ numérique fait varier sa valeur proportionnellement au
	# déplacement souris — 1 px = 1 pas de `spin.step`, Maj = ×10, Alt = ÷10.
	# `spin.value` déclenche `value_changed` (et donc le callback métier déjà
	# connecté). Curseur horizontal au survol du label.
	label.mouse_filter = Control.MOUSE_FILTER_STOP
	label.mouse_default_cursor_shape = Control.CURSOR_HSIZE
	label.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				_scrubbing = mb.pressed
				if _scrubbing:
					label.accept_event()
		elif event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
				_scrubbing = false
				return
			if not _scrubbing:
				return
			var speed := spin.step
			if mm.shift_pressed:
				speed *= 10.0
			elif mm.alt_pressed:
				speed *= 0.1
			spin.value += mm.relative.x * speed
			label.accept_event()
	)

func _save_tool_spin_values() -> void:
	# Mémorisation par outil : sauvegarde les valeurs courantes des SpinBox
	# affichées pour l'outil précédemment reconstruit (_options_tool_id), avant
	# que ses widgets ne soient détruits. Les enfants déjà queue_free() d'un
	# rebuild antérieur du même frame ne comptent pas.
	if _options_tool_id.is_empty() or _ed._tool_options == null:
		return
	var saved := {}
	var index := 0
	for child in _ed._tool_options.get_children():
		if child.is_queued_for_deletion():
			continue
		if not (child is HBoxContainer) or child.get_child_count() < 2:
			continue
		var field: Node = child.get_child(1)
		if field is SpinBox:
			saved[index] = (field as SpinBox).value
			index += 1
	_saved_per_tool[_options_tool_id] = saved

func _line_field(parent: Control, label_text: String, value: String, on_change: Callable) -> LineEdit:
	# Version horizontale de _ed._line_row : label et champ groupés dans un HBox
	# de la barre. Callbacks inchangés.
	var edit := LineEdit.new()
	edit.text = value
	edit.text_submitted.connect(func(text): on_change.call(text))
	edit.focus_exited.connect(func(): on_change.call(edit.text))
	_field_hbox(parent, label_text, edit)
	return edit

func _rebuild_tool_options() -> void:
	if _ed._tool_options == null:
		return
	# Mémorisation par outil : sauvegarde les SpinBox de l'outil précédemment
	# affiché avant de reconstruire la barre pour le nouvel outil.
	_save_tool_spin_values()
	for child in _ed._tool_options.get_children():
		_ed._tool_options.remove_child(child)
		child.queue_free()
	_options_tool_id = str(_ed._tool)
	_spin_field_index = 0
	# Dispatcher : la famille d'outils construit ses réglages (mêmes contrôles,
	# mêmes callbacks, même ordre qu'avant le découpage).
	var tool := str(_ed._tool)
	if _terrainOptions.build(tool):
		return
	if _waterOptions.build(tool):
		return
	if _buildingsOptions.build(tool):
		return
	if _proceduralOptions.build(tool):
		return
	if _natureOptions.build(tool):
		return
	if _objectsOptions.build(tool):
		return
	if _miscOptions.build(tool):
		return
	_option_note(ToolsScript.hint(tool))


func _option_note(text: String) -> void:
	# Déduplication (§5) : la note d'aide ne crée plus de label redondant dans la
	# barre d'options ; elle descend dans la barre d'état.
	_ed._set_status(text)

# ===========================================================================
# Statut & aide
# ===========================================================================

