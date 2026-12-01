extends RefCounted

## Sélection, presse-papiers, groupes, ordre z de la sélection, alignement/dispersion.
##
## Module pur extrait de `map_edit_document.gd` (V1) : reçoit le document
## (`_doc`) et opère sur son état, comme l'ancien code.

const DocumentDefs := preload("res://scripts/maps/editor/document/document_defs.gd")
const DirtyLayersScript := preload("res://scripts/core/maps/dirty_layers.gd")
const BridgeMesh := preload("res://scripts/maps/construction/procedural_bridge_mesh.gd")

var _doc

func _init(doc = null) -> void:
	_doc = doc

func selection() -> Array:
	return _doc._selected.duplicate()


func selection_size() -> int:
	return _doc._selected.size()


func is_selected(id: String) -> bool:
	return _doc._selected.has(id)


func set_selection(ids: Array) -> void:
	var filtered: Array = []
	for id_variant in ids:
		var id = str(id_variant)
		if _doc._elements.has(id) and not filtered.has(id):
			filtered.append(id)
	if JSON.stringify(filtered) == JSON.stringify(_doc._selected):
		return
	_doc._selected = filtered
	_doc.selection_changed.emit(_doc._selected.duplicate())


func select_only(id: String) -> void:
	set_selection([id] if not id.is_empty() else [])


func toggle_selection(id: String) -> void:
	var current = _doc._selected.duplicate()
	if current.has(id):
		current.erase(id)
	else:
		current.append(id)
	set_selection(current)


func add_to_selection(ids: Array) -> void:
	var current = _doc._selected.duplicate()
	for id in ids:
		if not current.has(str(id)):
			current.append(str(id))
	set_selection(current)


func clear_selection() -> void:
	set_selection([])


func select_all() -> void:
	var ids: Array = []
	for id in _doc._order:
		if _doc.is_element_selectable(_doc._elements[id]):
			ids.append(id)
	set_selection(ids)


func invert_selection() -> void:
	var ids: Array = []
	for id in _doc._order:
		if not _doc._selected.has(id) and _doc.is_element_selectable(_doc._elements[id]):
			ids.append(id)
	set_selection(ids)


func select_same_kind() -> void:
	if _doc._selected.is_empty():
		return
	var kind = str(_doc._elements[_doc._selected[0]].get("kind", ""))
	var ids: Array = []
	for id in _doc._order:
		if str(_doc._elements[id].get("kind", "")) == kind and _doc.is_element_selectable(_doc._elements[id]):
			ids.append(id)
	set_selection(ids)


func expand_selection_to_groups() -> void:
	var groups: Dictionary = {}
	for id in _doc._selected:
		var g = str(_doc._elements[id].get("group", ""))
		if not g.is_empty():
			groups[g] = true
	if groups.is_empty():
		return
	var ids = _doc._selected.duplicate()
	for id in _doc._order:
		var g = str(_doc._elements[id].get("group", ""))
		if not g.is_empty() and groups.has(g) and not ids.has(id):
			ids.append(id)
	set_selection(ids)


func selection_bounds() -> Rect2:
	if _doc._selected.is_empty():
		return Rect2()
	var min_p = Vector2(INF, INF)
	var max_p = Vector2(-INF, -INF)
	for id in _doc._selected:
		var elem: Dictionary = _doc._elements[id]
		var half = Vector2(float(elem.get("w", 1.0)), float(elem.get("h", 1.0))) * 0.5
		var pos = Vector2(float(elem.get("x", 0.0)), float(elem.get("y", 0.0)))
		min_p.x = minf(min_p.x, pos.x - half.x)
		min_p.y = minf(min_p.y, pos.y - half.y)
		max_p.x = maxf(max_p.x, pos.x + half.x)
		max_p.y = maxf(max_p.y, pos.y + half.y)
	return Rect2(min_p, max_p - min_p)


func group_selection() -> void:
	if _doc._selected.size() < 2:
		return
	var group_id = MapData.generate_id("grp")
	_doc.begin_transaction()
	for id in _doc._selected:
		_doc.modify_element(str(id), {"group": group_id}, "Groupement")
	_doc.commit_transaction()


func ungroup_selection() -> void:
	if _doc._selected.is_empty():
		return
	_doc.begin_transaction()
	for id in _doc._selected:
		_doc.modify_element(str(id), {"group": ""}, "Dégroupement")
	_doc.commit_transaction()


func copy_selection() -> int:
	_doc._clipboard.clear()
	for id in _doc._selected:
		_doc._clipboard.append((_doc._elements[id] as Dictionary).duplicate(true))
	return _doc._clipboard.size()


func cut_selection() -> int:
	var count = copy_selection()
	_doc.remove_elements(_doc._selected.duplicate())
	return count


func clipboard_size() -> int:
	return _doc._clipboard.size()


func paste(gx: float = INF, gy: float = INF) -> Array:
	if _doc._clipboard.is_empty():
		return []
	var min_p = Vector2(INF, INF)
	for entry in _doc._clipboard:
		min_p.x = minf(min_p.x, float((entry as Dictionary).get("x", 0.0)))
		min_p.y = minf(min_p.y, float((entry as Dictionary).get("y", 0.0)))
	var offset = Vector2(1.0, 1.0)
	if gx != INF and gy != INF:
		offset = Vector2(gx, gy) - min_p
	var group_remap: Dictionary = {}
	var id_remap: Dictionary = {}
	var new_ids: Array = []
	_doc.begin_transaction()
	for elem_variant in _doc._clipboard:
		var elem: Dictionary = (elem_variant as Dictionary).duplicate(true)
		var old_id = str(elem.get("id", ""))
		BridgeMesh.move_entry(elem, float(elem.get("x", 0.0)) + offset.x,
			float(elem.get("y", 0.0)) + offset.y)
		# Lieu polygonal : translater aussi les sommets (coordonnées absolues),
		# sinon add_element redéfinit le centre depuis les sommets non déplacés.
		if elem.get("shape") == "polygon" and elem.get("points") is Array:
			elem["points"] = _doc.translate_polygon(elem["points"], offset.x, offset.y)
		elem["id"] = MapData.generate_id(str(elem.get("kind", "elem")).substr(0, 3))
		var group = str(elem.get("group", ""))
		if not group.is_empty():
			if not group_remap.has(group):
				group_remap[group] = MapData.generate_id("grp")
			elem["group"] = group_remap[group]
		elem["links"] = {"next": [], "prev": []}
		var new_id = _doc.add_element(elem, str(elem.get("kind", DocumentDefs.KIND_TOKEN)), "Collage")
		id_remap[old_id] = new_id
		new_ids.append(new_id)
	# Recrée les liens internes au lot collé.
	for source_variant in _doc._clipboard:
		var source: Dictionary = source_variant
		var source_old = str(source.get("id", ""))
		if not id_remap.has(source_old):
			continue
		for target_variant in (source.get("links", {}) as Dictionary).get("next", []):
			var target_old = str(target_variant)
			if id_remap.has(target_old):
				_doc.link_elements(str(id_remap[source_old]), str(id_remap[target_old]))
	_doc.commit_transaction()
	set_selection(new_ids)
	return new_ids


func duplicate_selection() -> Array:
	if _doc._selected.is_empty():
		return []
	var saved = _doc._clipboard.duplicate(true)
	copy_selection()
	var ids = paste()
	_doc._clipboard = saved
	return ids


func bring_to_front() -> void:
	_reorder_selection(true, true)


func send_to_back() -> void:
	_reorder_selection(false, true)


func bring_forward() -> void:
	_reorder_selection(true, false)


func send_backward() -> void:
	_reorder_selection(false, false)


func _reorder_selection(forward: bool, extreme: bool) -> void:
	if _doc._selected.is_empty():
		return
	var before = _doc._order.duplicate()
	# Empilement respectant les calques : on ne croise pas un autre calque.
	for id_variant in _doc._selected:
		var id = str(id_variant)
		var idx = _doc._order.find(id)
		if idx < 0 or not _doc._elements.has(id):
			continue
		var layer = int(_doc._elements[id].get("layer", 0))
		var peers: Array = []
		for oid_variant in _doc._order:
			var oid = str(oid_variant)
			if _doc._elements.has(oid) and int(_doc._elements[oid].get("layer", 0)) == layer:
				peers.append(oid)
		var peer_idx = peers.find(id)
		if peer_idx < 0:
			continue
		peers.remove_at(peer_idx)
		var target_peer = peer_idx
		if extreme:
			target_peer = peers.size() if forward else 0
		else:
			target_peer = clampi(peer_idx + (1 if forward else -1), 0, peers.size())
		peers.insert(target_peer, id)
		# Réinjecte les peers dans _doc._order en conservant les autres ids.
		var peer_set: Dictionary = {}
		for p in peers:
			peer_set[str(p)] = true
		var rebuilt: Array = []
		var peers_placed = false
		for oid_variant in _doc._order:
			var oid = str(oid_variant)
			if peer_set.has(oid):
				if not peers_placed:
					rebuilt.append_array(peers)
					peers_placed = true
				continue
			rebuilt.append(oid)
		if not peers_placed:
			rebuilt.append_array(peers)
		_doc._order = rebuilt
	if JSON.stringify(before) == JSON.stringify(_doc._order):
		return
	_doc._push_delta({"type": DocumentDefs.D_ORDER, "before": before, "after": _doc._order.duplicate()})
	_resequence_z()
	_doc._notify("order", DirtyLayersScript.all())


func _resequence_z() -> void:
	for i in range(_doc._order.size()):
		var elem: Dictionary = _doc._elements[_doc._order[i]]
		elem["zOrder"] = float(i) * 0.001


func align_selection(mode: String) -> void:
	if _doc._selected.size() < 2:
		return
	var bounds = selection_bounds()
	_doc.begin_transaction()
	for id_variant in _doc._selected:
		var id = str(id_variant)
		var elem: Dictionary = _doc._elements[id]
		var half = Vector2(float(elem.get("w", 1.0)), float(elem.get("h", 1.0))) * 0.5
		var pos = Vector2(float(elem.get("x", 0.0)), float(elem.get("y", 0.0)))
		match mode:
			"left":
				pos.x = bounds.position.x + half.x
			"right":
				pos.x = bounds.end.x - half.x
			"top":
				pos.y = bounds.position.y + half.y
			"bottom":
				pos.y = bounds.end.y - half.y
			"center_h":
				pos.x = bounds.get_center().x
			"center_v":
				pos.y = bounds.get_center().y
		_doc.modify_element(id, {"x": pos.x, "y": pos.y}, "Alignement")
	_doc.commit_transaction()


func distribute_selection(horizontal: bool) -> void:
	if _doc._selected.size() < 3:
		return
	var axis = "x" if horizontal else "y"
	var ids = _doc._selected.duplicate()
	ids.sort_custom(func(a, b):
		return float(_doc._elements[a].get(axis, 0.0)) < float(_doc._elements[b].get(axis, 0.0))
	)
	var first = float(_doc._elements[ids[0]].get(axis, 0.0))
	var last = float(_doc._elements[ids[ids.size() - 1]].get(axis, 0.0))
	var step = (last - first) / float(ids.size() - 1)
	_doc.begin_transaction()
	for i in range(ids.size()):
		var mutation: Dictionary = {}
		mutation[axis] = first + step * float(i)
		_doc.modify_element(str(ids[i]), mutation, "Distribution")
	_doc.commit_transaction()

