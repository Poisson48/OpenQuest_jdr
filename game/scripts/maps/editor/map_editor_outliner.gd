extends VBoxContainer
class_name MapEditorOutliner

const DocumentScript := preload("res://scripts/maps/editor/map_edit_document.gd")

## Arborescence des éléments de la carte, groupés par calque.
## Recherche, visibilité/verrou par calque et par élément, sélection croisée
## avec la vue 3D, recadrage au double-clic.
##
## Refonte visuelle (charte docs/UI_2D_CHARTE.md §5) : barre de recherche avec
## icône, compteur, cartes de calques, lignes d'éléments avec icône de type et
## barre d'accent or sur la sélection, empty states. API et comportement
## inchangés.

signal focus_requested(element_id: String)

## Kind du document → icône Lucide (aucun emoji dans le chrome).
const KIND_LUCIDE := {
	"token": "user-round",
	"marker": "map-pin",
	"effect": "zap",
	"zone": "circle",
	"platform": "layers",
	"overlay": "image",
	"wall": "brick-wall",
	"note": "sticky-note",
	"light": "lightbulb",
	"link": "link-2",
	"area": "house",
	"prop": "image",
}

var doc = null

var _search: LineEdit
var _tree_host: VBoxContainer
var _counter: Label
var _filter: String = ""
var _collapsed: Dictionary = {}

func _ready() -> void:
	_search = %Search
	_counter = %LblCounter
	_tree_host = %TreeHost
	_style_header()
	_search.text_changed.connect(func(text):
		_filter = text.strip_edges().to_lower()
		rebuild()
	)
	%BtnAddLayer.pressed.connect(func():
		if doc == null:
			return
		doc.add_layer()
		rebuild()
	)
	rebuild()

## Icône de recherche + style du bouton « nouveau calque ».
func _style_header() -> void:
	var header := _search.get_parent()
	if header is HBoxContainer:
		var icon := UiStyle2D.icon_rect("search", 16, UiStyle2D.TEXT_MUTED)
		header.add_child(icon)
		header.move_child(icon, 0)
	var add_btn := %BtnAddLayer as Button
	add_btn.theme_type_variation = &"GhostButton"
	add_btn.custom_minimum_size = Vector2(0, 32)
	UiStyle2D.apply_icon(add_btn, "plus")

func set_document(p_doc) -> void:
	doc = p_doc
	rebuild()

## Rafraîchit l'arbre après un changement de sélection (appelé par l'éditeur
## 3D). La refonte Atelier reconstruit les lignes ; le rafraîchissement en
## place du mapping id→ligne reste une optimisation à re-porter.
func refresh_selection() -> void:
	rebuild()

func rebuild() -> void:
	if _tree_host == null:
		return
	for child in _tree_host.get_children():
		child.queue_free()
	if doc == null:
		_tree_host.add_child(UiStyle2D.empty_state("layers", "Aucun document",
			"Ouvrez une carte pour voir ses calques et ses éléments."))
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
	# Premier plan en haut de l'arborescence (comme Photoshop / GIMP).
	for i in range(layers.size() - 1, -1, -1):
		var layer_def: Dictionary = layers[i]
		var layer_id := int(layer_def.get("id", 0))
		var items: Array = by_layer.get(layer_id, [])
		if items.is_empty() and not _filter.is_empty():
			continue
		var box := _add_layer_header(layer_def, items.size())
		if _collapsed.get(layer_id, false):
			continue
		# Éléments du calque : z-order décroissant (dessus en premier).
		for j in range(items.size() - 1, -1, -1):
			_add_element_row(box, items[j])

	# Éléments dont le calque n'existe plus.
	for layer_id in by_layer.keys():
		var known := false
		for layer_variant in layers:
			if int((layer_variant as Dictionary).get("id", -1)) == int(layer_id):
				known = true
				break
		if known:
			continue
		var box := _add_orphan_header(int(layer_id))
		for elem_variant in by_layer[layer_id]:
			_add_element_row(box, elem_variant)

	if total == 0:
		_tree_host.add_child(UiStyle2D.empty_state("layers", "Aucun élément",
			"Posez un token, un marqueur ou un lieu sur la carte."))
	elif shown == 0 and not _filter.is_empty():
		_tree_host.add_child(UiStyle2D.empty_state("search", "Aucun résultat",
			"Aucun élément ne correspond à « %s »." % _search.text.strip_edges()))

func _matches(elem: Dictionary) -> bool:
	if _filter.is_empty():
		return true
	var haystack := "%s %s %s %s" % [
		elem.get("label", ""), elem.get("kind", ""),
		elem.get("markerType", ""), elem.get("notes", ""),
	]
	return haystack.to_lower().contains(_filter)

# ===========================================================================
# Calques
# ===========================================================================

## Carte de calque : en-tête (repli, nom, compteur, visibilité, verrou) puis
## rangée d'ordre/suppression, puis les lignes d'éléments. Renvoie le
## conteneur des éléments.
func _add_layer_header(layer_def: Dictionary, count: int) -> VBoxContainer:
	var layer_id := int(layer_def.get("id", 0))
	var card := UiStyle2D.card(_tree_host)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	card.add_child(box)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 2)
	box.add_child(header)

	var collapsed := bool(_collapsed.get(layer_id, false))
	var toggle := _mini_button("chevron-right" if collapsed else "chevron-down",
		"Replier / déplier le calque")
	toggle.pressed.connect(func():
		_collapsed[layer_id] = not bool(_collapsed.get(layer_id, false))
		rebuild()
	)
	header.add_child(toggle)
	header.add_child(UiStyle2D.icon_rect("layers", 16, UiStyle2D.GOLD_DIM))

	var name_lbl := Label.new()
	name_lbl.text = str(layer_def.get("name", "Calque"))
	name_lbl.theme_type_variation = &"HeaderMedium"
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.clip_text = true
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(name_lbl)

	var count_lbl := Label.new()
	count_lbl.text = "%d" % count
	count_lbl.theme_type_variation = &"CaptionLabel"
	count_lbl.add_theme_color_override("font_color", UiStyle2D.TEXT_FAINT)
	count_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(count_lbl)

	var visible_btn := _mini_button("eye" if bool(layer_def.get("visible", true)) else "eye-off",
		"Afficher / masquer le calque")
	visible_btn.pressed.connect(func():
		doc.set_layer_visible(layer_id, not bool(layer_def.get("visible", true)))
	)
	header.add_child(visible_btn)

	var lock_btn := _mini_button("lock" if bool(layer_def.get("locked", false)) else "unlock",
		"Verrouiller le calque")
	lock_btn.pressed.connect(func():
		doc.set_layer_locked(layer_id, not bool(layer_def.get("locked", false)))
	)
	header.add_child(lock_btn)

	# Ordre et suppression, alignés à droite (cibles 28 px, charte §1).
	var order_row := HBoxContainer.new()
	order_row.add_theme_constant_override("separation", 2)
	order_row.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(order_row)

	if not bool(layer_def.get("visible", true)):
		order_row.add_child(UiStyle2D.status_pill("Masqué", "warning"))

	var up_btn := _mini_button("chevron-up", "Monter (premier plan)")
	up_btn.pressed.connect(func():
		# Liste inversée : monter dans l'UI = index plus grand dans layers.
		doc.move_layer_down(layer_id)
		rebuild()
	)
	order_row.add_child(up_btn)

	var down_btn := _mini_button("chevron-down", "Descendre (arrière-plan)")
	down_btn.pressed.connect(func():
		doc.move_layer_up(layer_id)
		rebuild()
	)
	order_row.add_child(down_btn)

	var del_btn := _mini_button("trash-2", "Supprimer le calque (éléments migrés)")
	del_btn.pressed.connect(func():
		doc.remove_layer(layer_id)
		rebuild()
	)
	order_row.add_child(del_btn)

	return box

func _add_orphan_header(layer_id: int) -> VBoxContainer:
	var card := UiStyle2D.card(_tree_host)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	card.add_child(box)
	var lbl := Label.new()
	lbl.text = "Calque %d (hors liste)" % layer_id
	lbl.theme_type_variation = &"EyebrowLabel"
	lbl.add_theme_color_override("font_color", UiStyle2D.WARNING)
	box.add_child(lbl)
	return box

## Bouton d'icône compact (28×28, icône 16) pour les actions de ligne.
func _mini_button(icon_name: String, tooltip: String) -> Button:
	var btn := UiStyle2D.icon_button(icon_name, tooltip)
	btn.custom_minimum_size = Vector2(28, 28)
	btn.add_theme_constant_override("icon_max_width", 16)
	return btn

# ===========================================================================
# Éléments
# ===========================================================================

func _add_element_row(parent: Container, elem: Dictionary) -> void:
	var id := str(elem.get("id", ""))
	var kind := str(elem.get("kind", ""))
	var selected: bool = doc.is_selected(id)
	var visible: bool = doc.is_element_visible(elem)

	var row_panel := PanelContainer.new()
	var row_style := StyleBoxFlat.new()
	row_style.set_corner_radius_all(6)
	row_style.content_margin_left = 4.0
	row_style.content_margin_right = 4.0
	row_style.content_margin_top = 2.0
	row_style.content_margin_bottom = 2.0
	if selected:
		row_style.bg_color = UiStyle2D.SURFACE_RAISED
		row_style.border_width_left = 3
		row_style.border_color = UiStyle2D.GOLD
	else:
		row_style.bg_color = Color(0, 0, 0, 0)
	row_panel.add_theme_stylebox_override("panel", row_style)
	parent.add_child(row_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.custom_minimum_size = Vector2(0, 28)
	row_panel.add_child(row)

	var glyph := UiStyle2D.icon_rect(str(KIND_LUCIDE.get(kind, "square")), 16,
		UiStyle2D.GOLD_LIGHT if selected else UiStyle2D.TEXT_MUTED)
	row.add_child(glyph)

	var btn := Button.new()
	btn.text = str(elem.get("label", id))
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.flat = true
	btn.clip_text = true
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 24)
	btn.add_theme_font_size_override("font_size", 14)
	btn.tooltip_text = "%s — (%.1f, %.1f)\nClic : sélectionner · Ctrl+clic : ajouter · Double-clic : recadrer" % [
		DocumentScript.KIND_LABELS.get(kind, "Élément"),
		float(elem.get("x", 0.0)), float(elem.get("y", 0.0)),
	]
	if selected:
		btn.add_theme_color_override("font_color", UiStyle2D.GOLD_LIGHT)
	elif not visible:
		btn.add_theme_color_override("font_color", UiStyle2D.TEXT_MUTED)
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

	var eye := _mini_button("eye" if visible else "eye-off", "Afficher / masquer")
	eye.pressed.connect(func():
		doc.modify_element(id, {"hidden": not bool(elem.get("hidden", false))}, "Visibilité")
	)
	row.add_child(eye)

	var lock := _mini_button("lock" if bool(elem.get("locked", false)) else "unlock", "Verrouiller")
	lock.pressed.connect(func():
		doc.modify_element(id, {"locked": not bool(elem.get("locked", false))}, "Verrou")
	)
	row.add_child(lock)

	var del := _mini_button("trash-2", "Supprimer")
	del.pressed.connect(func(): doc.remove_element(id))
	row.add_child(del)
