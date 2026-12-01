extends RefCounted

## Historique undo/redo par deltas + shadow copy (application/restauration).
##
## Module pur extrait de `map_edit_document.gd` (V1) : reçoit le document
## (`_doc`) et opère sur son état, comme l'ancien code.

const DocumentDefs := preload("res://scripts/maps/editor/document/document_defs.gd")
const DirtyLayersScript := preload("res://scripts/core/maps/dirty_layers.gd")

var _doc

func _init(doc = null) -> void:
	_doc = doc

func _push_delta(delta: Dictionary) -> void:
	if _doc._restoring:
		return
	if _doc._transaction_depth > 0:
		_doc._pending.append(delta)
	else:
		_push_step([delta])


func _push_step(step: Array) -> void:
	if step.is_empty():
		return
	_doc._undo_stack.append(step)
	if _doc._undo_stack.size() > DocumentDefs.MAX_HISTORY:
		_doc._undo_stack.pop_front()
	_doc._redo_stack.clear()
	_doc._set_dirty(true)
	_doc.history_changed.emit()


func can_undo() -> bool:
	return not _doc._undo_stack.is_empty()


func can_redo() -> bool:
	return not _doc._redo_stack.is_empty()


func undo_depth() -> int:
	return _doc._undo_stack.size()


func undo_label() -> String:
	if _doc._undo_stack.is_empty():
		return ""
	return _step_label(_doc._undo_stack[_doc._undo_stack.size() - 1])


func redo_label() -> String:
	if _doc._redo_stack.is_empty():
		return ""
	return _step_label(_doc._redo_stack[_doc._redo_stack.size() - 1])


func history_labels() -> Array:
	var out: Array = []
	for step in _doc._undo_stack:
		out.append(_step_label(step))
	return out


func _step_label(step: Array) -> String:
	if step.is_empty():
		return "?"
	var first: Dictionary = step[0]
	var type = str(first.get("type", ""))
	var suffix = " ×%d" % step.size() if step.size() > 1 else ""
	match type:
		DocumentDefs.D_ELEM_ADD:
			return "Ajout %s%s" % [_delta_kind_label(first, "after"), suffix]
		DocumentDefs.D_ELEM_DEL:
			return "Suppression %s%s" % [_delta_kind_label(first, "before"), suffix]
		DocumentDefs.D_ELEM_MOD:
			return "%s %s%s" % [str(first.get("note", "Modification")), _delta_kind_label(first, "after"), suffix]
		DocumentDefs.D_META:
			return "Réglages carte"
		DocumentDefs.D_TILES:
			return "Peinture terrain%s" % suffix
		DocumentDefs.D_TERRAIN:
			return "Relief%s" % suffix
		DocumentDefs.D_TERRAIN_MATERIAL:
			return "Peinture du sol%s" % suffix
		DocumentDefs.D_CARVE:
			return "Creusement 3D%s" % suffix
		DocumentDefs.D_SCULPT:
			return "Sculpture 3D%s" % suffix
		DocumentDefs.D_WATER_BODY:
			return "Bassin d'eau%s" % suffix
		DocumentDefs.D_FOG:
			return "Brouillard"
		DocumentDefs.D_ORDER:
			return "Ordre des calques"
		_:
			return type


func _delta_kind_label(delta: Dictionary, side: String) -> String:
	var payload = delta.get(side, {})
	if payload is Dictionary:
		return str(DocumentDefs.KIND_LABELS.get(str(payload.get("kind", "")), "élément")).to_lower()
	return "élément"


func undo() -> bool:
	if _doc._undo_stack.is_empty():
		return false
	var step: Array = _doc._undo_stack.pop_back()
	_doc._restoring = true
	var layers: PackedStringArray = PackedStringArray()
	for i in range(step.size() - 1, -1, -1):
		_apply_delta(step[i], true)
		layers = DirtyLayersScript.union(layers, _delta_layers(step[i], true))
	_doc._restoring = false
	_doc._redo_stack.append(step)
	_prune_selection()
	_doc._set_dirty(true)
	_doc.history_changed.emit()
	_doc._notify("undo", layers)
	return true


func redo() -> bool:
	if _doc._redo_stack.is_empty():
		return false
	var step: Array = _doc._redo_stack.pop_back()
	_doc._restoring = true
	var layers: PackedStringArray = PackedStringArray()
	for delta in step:
		_apply_delta(delta, false)
		layers = DirtyLayersScript.union(layers, _delta_layers(delta, false))
	_doc._restoring = false
	_doc._undo_stack.append(step)
	_prune_selection()
	_doc._set_dirty(true)
	_doc.history_changed.emit()
	_doc._notify("redo", layers)
	return true


func _delta_layers(delta: Dictionary, use_before: bool) -> PackedStringArray:
	var type = str(delta.get("type", ""))
	match type:
		DocumentDefs.D_ELEM_ADD, DocumentDefs.D_ELEM_DEL:
			var payload = delta.get("before" if use_before else "after", {})
			if payload is Dictionary:
				return DirtyLayersScript.layers_for_kind(str((payload as Dictionary).get("kind", "")))
			return DirtyLayersScript.all()
		DocumentDefs.D_ELEM_MOD:
			var payload = delta.get("before" if use_before else "after", {})
			if payload is Dictionary:
				return DirtyLayersScript.layers_for_kind(str((payload as Dictionary).get("kind", "")))
			return DirtyLayersScript.all()
		DocumentDefs.D_META:
			return DirtyLayersScript.all()
		DocumentDefs.D_TILES:
			return DirtyLayersScript.of("tiles")
		DocumentDefs.D_TERRAIN, DocumentDefs.D_CARVE, DocumentDefs.D_SCULPT:
			# Hauteurs/creusements/sculpture : une passe de terrain suffit.
			return DirtyLayersScript.of("terrain")
		DocumentDefs.D_TERRAIN_MATERIAL:
			return DirtyLayersScript.of("ground")
		DocumentDefs.D_WATER_BODY:
			return DirtyLayersScript.of("water")
		DocumentDefs.D_FOG, DocumentDefs.D_LIGHT_REVEAL:
			return DirtyLayersScript.of("fog")
		DocumentDefs.D_ORDER:
			return DirtyLayersScript.all()
		_:
			return DirtyLayersScript.all()


func _apply_delta(delta: Dictionary, use_before: bool) -> void:
	var type = str(delta.get("type", ""))
	match type:
		DocumentDefs.D_ELEM_ADD:
			if use_before:
				_raw_remove(str(delta.get("id", "")))
			else:
				_raw_insert(delta.get("after", {}).duplicate(true), int(delta.get("index", -1)))
		DocumentDefs.D_ELEM_DEL:
			if use_before:
				_raw_insert(delta.get("before", {}).duplicate(true), int(delta.get("index", -1)))
			else:
				_raw_remove(str(delta.get("id", "")))
		DocumentDefs.D_ELEM_MOD:
			var state = delta.get("before" if use_before else "after", {})
			if state is Dictionary and not state.is_empty():
				var id = str(delta.get("id", ""))
				_doc._elements[id] = (state as Dictionary).duplicate(true)
				_doc._shadow[id] = (state as Dictionary).duplicate(true)
		DocumentDefs.D_META:
			var meta = delta.get("before" if use_before else "after", {})
			if meta is Dictionary:
				for key in (meta as Dictionary).keys():
					_doc.map_data[key] = (meta as Dictionary)[key]
		DocumentDefs.D_TILES:
			var cells = delta.get("before" if use_before else "after", {})
			if cells is Dictionary:
				var tiles: Array = _doc.map_data.get("tiles", [])
				for key in (cells as Dictionary).keys():
					var idx = int(key)
					if idx >= 0 and idx < tiles.size():
						tiles[idx] = (cells as Dictionary)[key]
				_doc.map_data["tiles"] = tiles
		DocumentDefs.D_TERRAIN:
			var heights_delta = delta.get("before" if use_before else "after", {})
			if heights_delta is Dictionary:
				var heights: Array = _doc.map_data.get("terrainHeights", [])
				for key in (heights_delta as Dictionary).keys():
					var hidx = int(key)
					if hidx >= 0 and hidx < heights.size():
						heights[hidx] = float((heights_delta as Dictionary)[key])
				_doc.map_data["terrainHeights"] = heights
		DocumentDefs.D_TERRAIN_MATERIAL:
			var materials_delta = delta.get("before" if use_before else "after", {})
			if materials_delta is Dictionary:
				var materials: Array = _doc.map_data.get("terrainMaterials", [])
				for key in (materials_delta as Dictionary).keys():
					var midx = int(key)
					if midx >= 0 and midx < materials.size():
						materials[midx] = int((materials_delta as Dictionary)[key])
				_doc.map_data["terrainMaterials"] = materials
		DocumentDefs.D_CARVE:
			var carves = delta.get("before" if use_before else "after", [])
			if carves is Array:
				_doc.map_data["terrainCarves"] = (carves as Array).duplicate(true)
		DocumentDefs.D_SCULPT:
			var payload = delta.get("before" if use_before else "after", {})
			if payload is Dictionary:
				var field = _doc._sculpt_support()
				if str(payload.get("mode", "")) == "full":
					field.set_sculpt(payload.get("sculpt", {}))
				else:
					field.sculpt_apply_delta(payload.get("values", {}))
				_doc.map_data["terrainSculpt"] = field.get_sculpt()
		DocumentDefs.D_WATER_BODY:
			var bodies = delta.get("before" if use_before else "after", [])
			if bodies is Array:
				_doc.map_data["waterBodies"] = (bodies as Array).duplicate(true)
		DocumentDefs.D_FOG:
			var fog = delta.get("before" if use_before else "after", [])
			if fog is Array:
				_doc.play_defaults["fogRevealed"] = (fog as Array).duplicate()
		DocumentDefs.D_LIGHT_REVEAL:
			var lit = delta.get("before" if use_before else "after", [])
			if lit is Array:
				_doc.play_defaults["lightRevealed"] = (lit as Array).duplicate()
		DocumentDefs.D_ORDER:
			var order = delta.get("before" if use_before else "after", [])
			if order is Array:
				_doc._order = (order as Array).duplicate()


func _raw_insert(elem: Dictionary, index: int) -> void:
	var id = str(elem.get("id", ""))
	if id.is_empty():
		return
	_doc._elements[id] = elem
	_doc._shadow[id] = elem.duplicate(true)
	if _doc._order.has(id):
		return
	if index >= 0 and index <= _doc._order.size():
		_doc._order.insert(index, id)
	else:
		_doc._order.append(id)


func _raw_remove(id: String) -> void:
	_doc._elements.erase(id)
	_doc._shadow.erase(id)
	_doc._order.erase(id)


func _prune_selection() -> void:
	var before = _doc._selected.size()
	_doc._selected = _doc._selected.filter(func(id): return _doc._elements.has(id))
	if _doc._selected.size() != before:
		_doc.selection_changed.emit(_doc._selected.duplicate())


func _commit_all_shadows() -> void:
	for id in _doc._elements:
		_doc._shadow[id] = (_doc._elements[id] as Dictionary).duplicate(true)


func _commit_shadow(id: String) -> void:
	if _doc._elements.has(id):
		_doc._shadow[id] = (_doc._elements[id] as Dictionary).duplicate(true)


func _shadow_state(id: String) -> Dictionary:
	if _doc._shadow.has(id):
		return (_doc._shadow[id] as Dictionary).duplicate(true)
	if _doc._elements.has(id):
		return (_doc._elements[id] as Dictionary).duplicate(true)
	return {}

