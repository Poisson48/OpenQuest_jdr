extends VBoxContainer
class_name MapEditorOutliner

const CartographerThemeScript := preload("res://scripts/theme/cartographer_theme.gd")

const DocumentScript := preload("res://scripts/maps/editor/map_edit_document.gd")
const EmptyStateScript := preload("res://scripts/maps/editor/v2/empty_state.gd")

## Arborescence des éléments de la carte, groupés par calque.
## Recherche, visibilité/verrou par calque et par élément, sélection croisée
## avec la vue 3D, recadrage au double-clic.

signal focus_requested(element_id: String)

var doc = null

var _search: LineEdit
var _tree_host: VBoxContainer
var _counter: Label
var _filter: String = ""
var _collapsed: Dictionary = {}
## id d'élément → bouton de ligne, pour rafraîchir la SÉLECTION sans reconstruire
## l'arbre (une sélection ne change ni les ids, ni les libellés, ni les calques).
var _rows: Dictionary = {}
## id → état visuel appliqué (0 = normal, 1 = sélectionné, 2 = masqué) et
## tooltip appliqué : on ne touche un bouton que si son état change réellement.
var _row_state: Dictionary = {}
var _row_tooltip: Dictionary = {}
var _built: bool = false
var _last_structure_key: int = 0

func _ready() -> void:
	_search = %Search
	_counter = %LblCounter
	_tree_host = %TreeHost
	_search.text_changed.connect(func(text):
		_filter = text.strip_edges().to_lower()
		rebuild()
	)
	%BtnAddLayer.pressed.connect(add_layer)

func set_document(p_doc) -> void:
	doc = p_doc
	rebuild()

## Crée un calque puis rafraîchit l'arborescence.
## Partagé par le bouton « ＋ Calque » et l'état vide « Aucun calque ».
func add_layer() -> void:
	if doc == null:
		return
	doc.add_layer()
	rebuild()

func rebuild() -> void:
	if _tree_host == null:
		return
	# Structure inchangée (sélection, transform, simple release) : rafraîchir les
	# lignes existantes au lieu de recréer ~700 contrôles (~0,4 s pour 114
	# objets). Un rebuild complet reste fait dès qu'un id, libellé, calque,
	# visibilité, verrou, filtre ou repli change.
	if doc != null:
		var key := _structure_key()
		if _built and key == _last_structure_key:
			refresh_selection()
			return
		_last_structure_key = key
	_built = true
	for child in _tree_host.get_children():
		child.queue_free()
	_rows.clear()
	_row_state.clear()
	_row_tooltip.clear()
	if doc == null:
		return

	var by_layer: Dictionary = {}
	var total := 0
	for elem_variant in doc.elements_sorted():
		var elem: Dictionary = elem_variant
		total += 1
		if not _matches(elem):
			continue
		var layer := int(elem.get("layer", 0))
		if not by_layer.has(layer):
			by_layer[layer] = []
		by_layer[layer].append(elem)

	var shown := 0
	for entry in by_layer.values():
		shown += (entry as Array).size()
	_counter.text = "%d élément(s)%s" % [total, "" if _filter.is_empty() else " · %d affiché(s)" % shown]

	var layers: Array = doc.map_data.get("layers", [])
	# Liste de calques vide : état vide avec création directe.
	if layers.is_empty():
		_add_layers_empty_state()
		return
	# Premier plan en haut de l'arborescence (comme Photoshop / GIMP).
	for i in range(layers.size() - 1, -1, -1):
		var layer_def: Dictionary = layers[i]
		var layer_id := int(layer_def.get("id", 0))
		var items: Array = by_layer.get(layer_id, [])
		if items.is_empty() and not _filter.is_empty():
			continue
		_add_layer_header(layer_def, items.size())
		if _collapsed.get(layer_id, false):
			continue
		# Éléments du calque : z-order décroissant (dessus en premier).
		for j in range(items.size() - 1, -1, -1):
			_add_element_row(items[j])

	# Éléments dont le calque n'existe plus.
	for layer_id in by_layer.keys():
		var known := false
		for layer_variant in layers:
			if int((layer_variant as Dictionary).get("id", -1)) == int(layer_id):
				known = true
				break
		if known:
			continue
		_add_orphan_header(int(layer_id))
		for elem_variant in by_layer[layer_id]:
			_add_element_row(elem_variant)

## État vide affiché quand la carte n'a aucun calque.
func _add_layers_empty_state() -> void:
	var empty_state := EmptyStateScript.new()
	empty_state.setup("▤", "Aucun calque", "Créez un calque pour organiser la carte.",
		"Nouveau calque", add_layer)
	_tree_host.add_child(empty_state)

func _matches(elem: Dictionary) -> bool:
	if _filter.is_empty():
		return true
	var haystack := "%s %s %s %s" % [
		elem.get("label", ""), elem.get("kind", ""),
		elem.get("markerType", ""), elem.get("notes", ""),
	]
	return haystack.to_lower().contains(_filter)

func _add_layer_header(layer_def: Dictionary, count: int) -> void:
	var layer_id := int(layer_def.get("id", 0))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	_tree_host.add_child(row)

	var toggle := Button.new()
	toggle.text = "▸" if _collapsed.get(layer_id, false) else "▾"
	toggle.flat = true
	toggle.custom_minimum_size = Vector2(20, 22)
	toggle.pressed.connect(func():
		_collapsed[layer_id] = not _collapsed.get(layer_id, false)
		rebuild()
	)
	row.add_child(toggle)

	var name_lbl := Label.new()
	name_lbl.text = "%s (%d)" % [layer_def.get("name", "Calque"), count]
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.add_theme_font_size_override("font_size", 12)
	name_lbl.add_theme_color_override("font_color", CartographerThemeScript.color("accent_light"))
	row.add_child(name_lbl)

	var visible_btn := Button.new()
	visible_btn.text = "👁" if bool(layer_def.get("visible", true)) else "🚫"
	visible_btn.flat = true
	visible_btn.tooltip_text = "Afficher / masquer le calque"
	visible_btn.custom_minimum_size = Vector2(26, 22)
	visible_btn.pressed.connect(func():
		doc.set_layer_visible(layer_id, not bool(layer_def.get("visible", true)))
	)
	row.add_child(visible_btn)

	var lock_btn := Button.new()
	lock_btn.text = "🔒" if bool(layer_def.get("locked", false)) else "🔓"
	lock_btn.flat = true
	lock_btn.tooltip_text = "Verrouiller le calque"
	lock_btn.custom_minimum_size = Vector2(26, 22)
	lock_btn.pressed.connect(func():
		doc.set_layer_locked(layer_id, not bool(layer_def.get("locked", false)))
	)
	row.add_child(lock_btn)

	var up_btn := Button.new()
	up_btn.text = "▲"
	up_btn.flat = true
	up_btn.tooltip_text = "Monter (premier plan)"
	up_btn.custom_minimum_size = Vector2(22, 22)
	up_btn.pressed.connect(func():
		# Liste inversée : monter dans l'UI = index plus grand dans layers.
		doc.move_layer_down(layer_id)
		rebuild()
	)
	row.add_child(up_btn)

	var down_btn := Button.new()
	down_btn.text = "▼"
	down_btn.flat = true
	down_btn.tooltip_text = "Descendre (arrière-plan)"
	down_btn.custom_minimum_size = Vector2(22, 22)
	down_btn.pressed.connect(func():
		doc.move_layer_up(layer_id)
		rebuild()
	)
	row.add_child(down_btn)

	var del_btn := Button.new()
	del_btn.text = "✕"
	del_btn.flat = true
	del_btn.tooltip_text = "Supprimer le calque (éléments migrés)"
	del_btn.custom_minimum_size = Vector2(22, 22)
	del_btn.pressed.connect(func():
		doc.remove_layer(layer_id)
		rebuild()
	)
	row.add_child(del_btn)

func _add_orphan_header(layer_id: int) -> void:
	var lbl := Label.new()
	lbl.text = "Calque %d (hors liste)" % layer_id
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", CartographerThemeScript.color("muted"))
	_tree_host.add_child(lbl)

func _add_element_row(elem: Dictionary) -> void:
	var id := str(elem.get("id", ""))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	_tree_host.add_child(row)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(14, 0)
	row.add_child(spacer)

	var btn := Button.new()
	var icon := str(DocumentScript.KIND_ICONS.get(str(elem.get("kind", "")), "•"))
	btn.text = "%s %s" % [icon, elem.get("label", id)]
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.flat = true
	btn.clip_text = true
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 22)
	btn.tooltip_text = _element_tooltip(elem)
	_apply_row_visual(id, btn, elem)
	btn.pressed.connect(func():
		if Input.is_key_pressed(KEY_CTRL):
			doc.toggle_selection(id)
		else:
			doc.select_only(id)
	)
	btn.gui_input.connect(func(event):
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.double_click and mb.button_index == MOUSE_BUTTON_LEFT:
				focus_requested.emit(id)
	)
	row.add_child(btn)
	_rows[id] = btn

	var eye := Button.new()
	eye.text = "👁" if not bool(elem.get("hidden", false)) else "🚫"
	eye.flat = true
	eye.custom_minimum_size = Vector2(24, 22)
	eye.tooltip_text = "Afficher / masquer"
	eye.pressed.connect(func():
		doc.modify_element(id, {"hidden": not bool(elem.get("hidden", false))}, "Visibilité")
	)
	row.add_child(eye)

	var lock := Button.new()
	lock.text = "🔒" if bool(elem.get("locked", false)) else "🔓"
	lock.flat = true
	lock.custom_minimum_size = Vector2(24, 22)
	lock.tooltip_text = "Verrouiller"
	lock.pressed.connect(func():
		doc.modify_element(id, {"locked": not bool(elem.get("locked", false))}, "Verrou")
	)
	row.add_child(lock)

	var del := Button.new()
	del.text = "✕"
	del.flat = true
	del.custom_minimum_size = Vector2(24, 22)
	del.tooltip_text = "Supprimer"
	del.pressed.connect(func(): doc.remove_element(id))
	row.add_child(del)


## Rafraîchit uniquement l'état visuel des lignes déjà construites (sélection,
## visibilité, tooltip de position). Aucun contrôle créé/libéré : quelques ms
## pour 114 objets, contre ~0,4 s pour un rebuild complet.
func refresh_selection() -> void:
	if not _built:
		rebuild()
		return
	if doc == null:
		return
	for id_variant in _rows.keys():
		var id := str(id_variant)
		var btn := _rows[id] as Button
		if btn == null or not is_instance_valid(btn):
			continue
		var elem: Dictionary = doc.get_element(id)
		if elem.is_empty():
			continue
		_apply_row_visual(id, btn, elem)


## Applique l'état visuel d'une ligne (sélection/masqué + tooltip de position)
## uniquement s'il a changé : `add_theme_color_override` et `tooltip_text`
## déclenchent sinon une notification de thème/layout par ligne (~0,3 ms × 114).
func _apply_row_visual(id: String, btn: Button, elem: Dictionary) -> void:
	var state := 1 if doc.is_selected(id) else (2 if not doc.is_element_visible(elem) else 0)
	if int(_row_state.get(id, -1)) != state:
		match state:
			1:
				btn.add_theme_color_override("font_color", CartographerThemeScript.color("accent_light"))
			2:
				btn.add_theme_color_override("font_color", CartographerThemeScript.color("muted"))
			_:
				btn.remove_theme_color_override("font_color")
		_row_state[id] = state
	var tip := _element_tooltip(elem)
	if str(_row_tooltip.get(id, "")) != tip:
		btn.tooltip_text = tip
		_row_tooltip[id] = tip


func _element_tooltip(elem: Dictionary) -> String:
	return "%s — (%.1f, %.1f)\nClic : sélectionner · Ctrl+clic : ajouter · Double-clic : recadrer" % [
		DocumentScript.KIND_LABELS.get(str(elem.get("kind", "")), "Élément"),
		float(elem.get("x", 0.0)), float(elem.get("y", 0.0)),
	]


## Empreinte bon marché de tout ce qui change la STRUCTURE de l'arbre (elle
## ignore la sélection et les transforms, qui ne changent pas les lignes).
func _structure_key() -> int:
	var acc := 0
	for elem_variant in doc.elements_sorted():
		var elem: Dictionary = elem_variant
		acc = _mix(acc, str(elem.get("id", "")))
		acc = _mix(acc, str(elem.get("label", "")))
		acc = _mix(acc, str(elem.get("kind", "")))
		acc = _mix(acc, str(int(elem.get("layer", 0))))
		acc = _mix(acc, "1" if bool(elem.get("hidden", false)) else "0")
		acc = _mix(acc, "1" if bool(elem.get("locked", false)) else "0")
	acc = _mix(acc, _filter)
	for layer_variant in doc.map_data.get("layers", []):
		var layer: Dictionary = layer_variant
		acc = _mix(acc, str(int(layer.get("id", 0))))
		acc = _mix(acc, str(layer.get("name", "")))
		acc = _mix(acc, "1" if bool(layer.get("visible", true)) else "0")
		acc = _mix(acc, "1" if bool(layer.get("locked", false)) else "0")
	for layer_id in _collapsed.keys():
		acc = _mix(acc, str(int(layer_id)))
		acc = _mix(acc, "1" if bool(_collapsed[layer_id]) else "0")
	return acc


func _mix(acc: int, value: String) -> int:
	return (acc * 16777619 + value.hash()) & 0x7FFFFFFF
