extends RefCounted

## Métadonnées de carte + modèle de calques (visibilité, verrou, ordre, ajout/suppression).
##
## Module pur extrait de `map_edit_document.gd` (V1) : reçoit le document
## (`_doc`) et opère sur son état, comme l'ancien code.

const DocumentDefs := preload("res://scripts/maps/editor/document/document_defs.gd")
const DirtyLayersScript := preload("res://scripts/core/maps/dirty_layers.gd")

var _doc

func _init(doc = null) -> void:
	_doc = doc

func set_meta_values(values: Dictionary, note: String = "Réglages") -> void:
	var before: Dictionary = {}
	var after: Dictionary = {}
	var touched = false
	var layers: PackedStringArray = PackedStringArray()
	for key in values.keys():
		var old_value = _doc.map_data.get(key)
		if typeof(old_value) == typeof(values[key]) and JSON.stringify(old_value) == JSON.stringify(values[key]):
			continue
		before[key] = old_value.duplicate(true) if old_value is Dictionary or old_value is Array else old_value
		after[key] = values[key]
		_doc.map_data[key] = values[key]
		layers = DirtyLayersScript.union(layers, _meta_layers(str(key), old_value, values[key]))
		touched = true
	if not touched:
		return
	_doc._push_delta({"type": DocumentDefs.D_META, "before": before, "after": after, "note": note})
	_doc._notify("meta", layers)


func _meta_layers(key: String, previous: Variant, next_value: Variant) -> PackedStringArray:
	match key:
		"measure", "losEnabled":
			# Réglages sans géométrie 3D (échelle, ligne de vue) : rien à refaire.
			return PackedStringArray()
		"fogEnabled":
			return DirtyLayersScript.of("fog")
		"grid":
			# La taille de grille change le repère monde entier (cell_size) :
			# opacité/couleur/visibilité ne rebâtissent que la couche grille.
			var prev_cfg: Dictionary = previous if previous is Dictionary else {}
			var next_cfg: Dictionary = next_value if next_value is Dictionary else {}
			if not is_equal_approx(float(prev_cfg.get("size", 70.0)), float(next_cfg.get("size", 70.0))):
				return DirtyLayersScript.all()
			return DirtyLayersScript.of("grid")
		_:
			return DirtyLayersScript.all()


func set_meta_live(key: String, value: Variant) -> void:
	_doc.map_data[key] = value
	_doc._notify("meta_live", DirtyLayersScript.all())


func set_layer_for_selection(layer_index: int) -> void:
	if _doc._selected.is_empty():
		return
	_doc.begin_transaction()
	for id in _doc._selected:
		_doc.modify_element(str(id), {"layer": layer_index}, "Calque")
	_doc.commit_transaction()


func set_layer_visible(layer_index: int, visible: bool) -> void:
	var layers: Array = (_doc.map_data.get("layers", []) as Array).duplicate(true)
	for layer_def in layers:
		if int(layer_def.get("id", -1)) == layer_index:
			layer_def["visible"] = visible
	set_meta_values({"layers": layers}, "Visibilité calque")


func set_layer_locked(layer_index: int, locked: bool) -> void:
	var layers: Array = (_doc.map_data.get("layers", []) as Array).duplicate(true)
	for layer_def in layers:
		if int(layer_def.get("id", -1)) == layer_index:
			layer_def["locked"] = locked
	set_meta_values({"layers": layers}, "Verrou calque")


func rename_layer(layer_index: int, name: String) -> void:
	var layers: Array = (_doc.map_data.get("layers", []) as Array).duplicate(true)
	for layer_def in layers:
		if int(layer_def.get("id", -1)) == layer_index:
			layer_def["name"] = name
	set_meta_values({"layers": layers}, "Nom calque")


func add_layer(display_name: String = "") -> int:
	var layers: Array = (_doc.map_data.get("layers", []) as Array).duplicate(true)
	var max_id = -1
	for layer_def in layers:
		max_id = maxi(max_id, int(layer_def.get("id", -1)))
	var new_id = max_id + 1
	var label = display_name.strip_edges()
	if label.is_empty():
		label = "Calque %d" % (layers.size() + 1)
	layers.append({"id": new_id, "name": label, "visible": true, "locked": false})
	set_meta_values({"layers": layers}, "Nouveau calque")
	return new_id


func remove_layer(layer_id: int, migrate_to: int = -1) -> bool:
	var layers: Array = (_doc.map_data.get("layers", []) as Array).duplicate(true)
	if layers.size() <= 1:
		return false
	var found = false
	var kept: Array = []
	for layer_def in layers:
		if int(layer_def.get("id", -1)) == layer_id:
			found = true
			continue
		kept.append(layer_def)
	if not found:
		return false
	var target = migrate_to
	if target < 0 or not _layer_exists_in(kept, target):
		target = int((kept[0] as Dictionary).get("id", 0))
	_doc.begin_transaction()
	set_meta_values({"layers": kept}, "Supprimer calque")
	for id_variant in _doc._order:
		var id = str(id_variant)
		var elem: Dictionary = _doc._elements[id]
		if int(elem.get("layer", -1)) == layer_id:
			_doc.modify_element(id, {"layer": target}, "Migration calque")
	_doc.commit_transaction()
	return true


func _layer_exists_in(layers: Array, layer_id: int) -> bool:
	for layer_def in layers:
		if int((layer_def as Dictionary).get("id", -1)) == layer_id:
			return true
	return false


func move_layer_up(layer_id: int) -> bool:
	return _swap_layer(layer_id, -1)


func move_layer_down(layer_id: int) -> bool:
	return _swap_layer(layer_id, 1)


func _swap_layer(layer_id: int, delta: int) -> bool:
	var layers: Array = (_doc.map_data.get("layers", []) as Array).duplicate(true)
	var idx = -1
	for i in range(layers.size()):
		if int((layers[i] as Dictionary).get("id", -1)) == layer_id:
			idx = i
			break
	if idx < 0:
		return false
	var target = idx + delta
	if target < 0 or target >= layers.size():
		return false
	var tmp = layers[idx]
	layers[idx] = layers[target]
	layers[target] = tmp
	set_meta_values({"layers": layers}, "Ordre calques")
	return true

