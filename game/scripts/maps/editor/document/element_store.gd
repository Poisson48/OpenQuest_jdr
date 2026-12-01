extends RefCounted

## Store des éléments : CRUD, édition live, requêtes, hit-test, ordre de calque.
##
## Module pur extrait de `map_edit_document.gd` (V1) : reçoit le document
## (`_doc`) et opère sur son état, comme l'ancien code.

const DocumentDefs := preload("res://scripts/maps/editor/document/document_defs.gd")
const DirtyLayersScript := preload("res://scripts/core/maps/dirty_layers.gd")
const BridgeMesh := preload("res://scripts/maps/construction/procedural_bridge_mesh.gd")
const DocumentHelpers := preload("res://scripts/maps/editor/document/document_helpers.gd")

var _doc

func _init(doc = null) -> void:
	_doc = doc

func get_element(id: String) -> Dictionary:
	return _doc._elements.get(id, {})


func has_element(id: String) -> bool:
	return _doc._elements.has(id)


func element_ids() -> Array:
	return _doc._order.duplicate()


func elements() -> Array:
	var out: Array = []
	for id in _doc._order:
		out.append(_doc._elements[id])
	return out


func layer_stack_index(layer_id: int) -> int:
	var layers: Array = _doc.map_data.get("layers", [])
	for i in range(layers.size()):
		if int((layers[i] as Dictionary).get("id", -1)) == layer_id:
			return i
	return layer_id


func elements_sorted() -> Array:
	var out: Array = elements()
	out.sort_custom(func(a, b):
		var la = layer_stack_index(int(a.get("layer", 0)))
		var lb = layer_stack_index(int(b.get("layer", 0)))
		if la != lb:
			return la < lb
		return float(a.get("zOrder", 0.0)) < float(b.get("zOrder", 0.0))
	)
	return out


func elements_of_kind(kind: String) -> Array:
	var out: Array = []
	for id in _doc._order:
		if str(_doc._elements[id].get("kind", "")) == kind:
			out.append(_doc._elements[id])
	return out


func count_of_kind(kind: String) -> int:
	return elements_of_kind(kind).size()


func is_layer_visible(layer_index: int) -> bool:
	for layer_def in _doc.map_data.get("layers", []):
		if int(layer_def.get("id", -1)) == layer_index:
			return bool(layer_def.get("visible", true))
	return true


func is_layer_locked(layer_index: int) -> bool:
	for layer_def in _doc.map_data.get("layers", []):
		if int(layer_def.get("id", -1)) == layer_index:
			return bool(layer_def.get("locked", false))
	return false


func is_element_visible(elem: Dictionary) -> bool:
	if bool(elem.get("hidden", false)):
		return false
	return is_layer_visible(int(elem.get("layer", 0)))


func is_element_selectable(elem: Dictionary) -> bool:
	if bool(elem.get("locked", false)):
		return false
	if is_layer_locked(int(elem.get("layer", 0))):
		return false
	return is_element_visible(elem)


func layer_name(layer_index: int) -> String:
	for layer_def in _doc.map_data.get("layers", []):
		if int(layer_def.get("id", -1)) == layer_index:
			return str(layer_def.get("name", "Calque %d" % layer_index))
	return "Calque %d" % layer_index


func hit_element_at(gx: float, gy: float) -> String:
	var id = _hit_kinds_at(gx, gy, [DocumentDefs.KIND_NOTE, DocumentDefs.KIND_LINK, DocumentDefs.KIND_MARKER, DocumentDefs.KIND_TOKEN])
	if not id.is_empty():
		return id
	id = _hit_kinds_at(gx, gy, [DocumentDefs.KIND_PROP])
	if not id.is_empty():
		return id
	return _hit_kinds_at(gx, gy, [DocumentDefs.KIND_AREA])


func hit_stack_at(gx: float, gy: float) -> Array:
	var ids: Array = []
	var seen: Dictionary = {}
	for kind_group in [
		[DocumentDefs.KIND_NOTE, DocumentDefs.KIND_LINK, DocumentDefs.KIND_MARKER, DocumentDefs.KIND_TOKEN, DocumentDefs.KIND_PROP],
		[DocumentDefs.KIND_AREA],
	]:
		var sorted: Array = elements_sorted()
		for i in range(sorted.size() - 1, -1, -1):
			var elem: Dictionary = sorted[i]
			var kind = str(elem.get("kind", ""))
			if not kind_group.has(kind):
				continue
			if not is_element_selectable(elem):
				continue
			if not DocumentHelpers.element_contains(elem, gx, gy):
				continue
			if kind == DocumentDefs.KIND_AREA:
				var aw = maxf(0.5, float(elem.get("w", 2.0)))
				var ah = maxf(0.5, float(elem.get("h", 2.0)))
				var is_exit = str(elem.get("category", "")) == "exit" \
					or str(elem.get("markerType", elem.get("type", ""))) == "exit"
				if not is_exit and (aw > 2.2 or ah > 2.2):
					continue
			var id = str(elem.get("id", ""))
			if id.is_empty() or seen.has(id):
				continue
			seen[id] = true
			ids.append(id)
	return ids


func _hit_kinds_at(gx: float, gy: float, kinds: Array) -> String:
	var sorted: Array = elements_sorted()
	for i in range(sorted.size() - 1, -1, -1):
		var elem: Dictionary = sorted[i]
		if not kinds.has(str(elem.get("kind", ""))):
			continue
		if not is_element_selectable(elem):
			continue
		if DocumentHelpers.element_contains(elem, gx, gy):
			return str(elem.get("id", ""))
	return ""


func add_element(elem: Dictionary, kind: String = "", note: String = "") -> String:
	var resolved_kind = kind if not kind.is_empty() else str(elem.get("kind", DocumentDefs.KIND_TOKEN))
	var normalized = DocumentHelpers.normalize_element(elem, resolved_kind, DocumentHelpers.default_layer_for_kind(resolved_kind))
	normalized["zOrder"] = float(_doc._order.size()) * 0.001
	var id: String = normalized["id"]
	_doc._elements[id] = normalized
	_doc._order.append(id)
	_doc._shadow[id] = normalized.duplicate(true)
	_doc._push_delta({
		"type": DocumentDefs.D_ELEM_ADD,
		"id": id,
		"index": _doc._order.size() - 1,
		"after": normalized.duplicate(true),
		"note": note,
	})
	_doc._notify("add", DirtyLayersScript.layers_for_kind(resolved_kind))
	return id


func remove_element(id: String) -> void:
	if not _doc._elements.has(id):
		return
	var index = _doc._order.find(id)
	var before: Dictionary = (_doc._elements[id] as Dictionary).duplicate(true)
	var was_light = str(before.get("kind", "")) == DocumentDefs.KIND_LIGHT
	_doc._unlink_all(id)
	_doc.begin_transaction()
	_doc._raw_remove(id)
	_doc._push_delta({"type": DocumentDefs.D_ELEM_DEL, "id": id, "index": index, "before": before})
	# Un chemin possède son creux : l'effacer remet le terrain comme avant.
	_restore_terrain_for_element(before)
	_doc.commit_transaction()
	_doc._selected.erase(id)
	_doc.selection_changed.emit(_doc._selected.duplicate())
	_doc._notify("remove", DirtyLayersScript.layers_for_kind(str(before.get("kind", ""))))
	# Hors transaction batch : recalculer le halo (pas d'ancien éclairage fantôme).
	if was_light and _doc._transaction_depth <= 0:
		_doc.rebuild_light_reveal_from_lights("Suppression lumière")


func _restore_terrain_for_element(elem: Dictionary) -> void:
	var restore: Dictionary = elem.get("terrain_restore", {})
	if not restore is Dictionary or restore.is_empty():
		return
	var heights: Array = _doc.map_data.get("terrainHeights", [])
	var before: Dictionary = {}
	var after: Dictionary = {}
	for key in restore.keys():
		var idx = int(key)
		if idx < 0 or idx >= heights.size():
			continue
		var original = float(restore[key])
		var current = float(heights[idx])
		if absf(current - original) < 0.0005:
			continue
		before[key] = current
		after[key] = original
		heights[idx] = original
	if after.is_empty():
		return
	_doc.map_data["terrainHeights"] = heights
	_doc._push_delta({"type": DocumentDefs.D_TERRAIN, "before": before, "after": after, "note": "Effacer chemin"})
	_doc._notify("terrain", DirtyLayersScript.of("terrain"))


func remove_elements(ids: Array) -> void:
	if ids.is_empty():
		return
	var had_light = false
	for id_variant in ids:
		var id = str(id_variant)
		if _doc._elements.has(id) and str((_doc._elements[id] as Dictionary).get("kind", "")) == DocumentDefs.KIND_LIGHT:
			had_light = true
			break
	_doc.begin_transaction()
	# Une seule synchro 3D pour toute la suppression (sinon un sync ciblé par
	# élément + un rebuild complet en fin de fonction).
	_doc._begin_notify_batch()
	for id in ids.duplicate():
		remove_element(str(id))
	_doc._end_notify_batch("remove")
	_doc.commit_transaction()
	if had_light:
		_doc.rebuild_light_reveal_from_lights("Suppression lumière")


func modify_element(id: String, mutations: Dictionary, note: String = "Modification") -> void:
	if not _doc._elements.has(id):
		return
	var before: Dictionary = _doc._shadow_state(id)
	var elem: Dictionary = _doc._elements[id]
	if str(elem.get("asset", "")) == BridgeMesh.ASSET and (mutations.has("x") or mutations.has("y")) \
			and not mutations.has("start") and not mutations.has("end"):
		BridgeMesh.move_entry(elem, float(mutations.get("x", elem.get("x", 0.0))),
			float(mutations.get("y", elem.get("y", 0.0))))
	# Un lieu polygonal a ses sommets en coordonnées absolues : bouger son
	# centre (x/y) doit translater le tracé, sinon le hit-test se désaligne.
	var shifted_points: Array = []
	var polygon_drag: bool = (elem.get("shape") == "polygon" and elem.get("points") is Array
		and (mutations.has("x") or mutations.has("y")))
	if polygon_drag:
		var from := Vector2(float(elem.get("x", 0.0)), float(elem.get("y", 0.0)))
		var to := Vector2(
			float(mutations.get("x", from.x)),
			float(mutations.get("y", from.y))
		)
		shifted_points = DocumentHelpers.translate_polygon(elem["points"], to.x - from.x, to.y - from.y)
	for key in mutations.keys():
		if key == "display" and mutations[key] is Dictionary:
			var display: Dictionary = (elem.get("display", {}) as Dictionary).duplicate(true)
			display.merge(mutations[key], true)
			elem["display"] = display
		else:
			elem[key] = mutations[key]
	if polygon_drag:
		elem["points"] = shifted_points
	_doc._elements[id] = elem
	if DocumentHelpers._states_equal(before, elem):
		return  # Aucun changement réel : pas de delta parasite dans l'historique.
	_doc._commit_shadow(id)
	_doc._push_delta({
		"type": DocumentDefs.D_ELEM_MOD,
		"id": id,
		"before": before,
		"after": elem.duplicate(true),
		"note": note,
	})
	_doc._notify("modify", DirtyLayersScript.layers_for_kind(str(elem.get("kind", ""))))


func set_live_position(id: String, gx: float, gy: float) -> void:
	if not _doc._elements.has(id):
		return
	var elem: Dictionary = _doc._elements[id]
	# Polygone : le centre se déplace avec les sommets (coordonnées absolues).
	if elem.get("shape") == "polygon" and elem.get("points") is Array:
		var dx := gx - float(elem.get("x", 0.0))
		var dy := gy - float(elem.get("y", 0.0))
		if not is_zero_approx(dx) or not is_zero_approx(dy):
			elem["points"] = DocumentHelpers.translate_polygon(elem["points"], dx, dy)
	BridgeMesh.move_entry(elem, gx, gy)
	_doc._elements[id] = elem


func set_live_fields(id: String, fields: Dictionary) -> void:
	if not _doc._elements.has(id) or fields.is_empty():
		return
	var elem: Dictionary = _doc._elements[id]
	for key in fields.keys():
		if key == "display" and fields[key] is Dictionary:
			var display: Dictionary = (elem.get("display", {}) as Dictionary).duplicate(true)
			display.merge(fields[key], true)
			elem["display"] = display
		else:
			elem[key] = fields[key]
	_doc._elements[id] = elem


func commit_live_edit(ids: Array, note: String = "Déplacement") -> void:
	if ids.is_empty():
		return
	var layers: PackedStringArray = PackedStringArray()
	_doc.begin_transaction()
	for id_variant in ids:
		var id = str(id_variant)
		if not _doc._elements.has(id):
			continue
		var before: Dictionary = _doc._shadow_state(id)
		var after: Dictionary = (_doc._elements[id] as Dictionary).duplicate(true)
		if DocumentHelpers._states_equal(before, after):
			continue
		_doc._commit_shadow(id)
		_doc._push_delta({"type": DocumentDefs.D_ELEM_MOD, "id": id, "before": before, "after": after, "note": note})
		layers = DirtyLayersScript.union(layers,
			DirtyLayersScript.layers_for_kind(str(after.get("kind", ""))))
	_doc.commit_transaction()
	if layers.is_empty():
		# Drag sans changement réel (relâché sur place, retour au point de
		# départ, poignée lâchée sans déplacement) : aucune couche 3D n'a
		# bougé, les nœuds sont déjà à jour. Déclarer `all()` ici déclenchait
		# un rebuild complet inutile (~1,9 s sur une carte HD).
		_doc._notify("commit", PackedStringArray())
	else:
		_doc._notify("commit", layers)


func revert_live_edit(ids: Array) -> void:
	var layers: PackedStringArray = PackedStringArray()
	for id_variant in ids:
		var id = str(id_variant)
		if _doc._shadow.has(id):
			_doc._elements[id] = (_doc._shadow[id] as Dictionary).duplicate(true)
			layers = DirtyLayersScript.union(layers,
				DirtyLayersScript.layers_for_kind(str((_doc._shadow[id] as Dictionary).get("kind", ""))))
	_doc._notify("revert", layers if not layers.is_empty() else DirtyLayersScript.all())


func modify_selection(mutations: Dictionary, note: String = "Modification") -> void:
	if _doc._selected.is_empty():
		return
	_doc.begin_transaction()
	# Une seule synchro 3D pour toute la multi-sélection (sinon un rebuild
	# ciblé par élément : ~45 ms × N sur une carte HD).
	_doc._begin_notify_batch()
	for id in _doc._selected.duplicate():
		modify_element(str(id), mutations, note)
	_doc._end_notify_batch("modify")
	_doc.commit_transaction()


func move_elements_by(ids: Array, dx: float, dy: float, note: String = "Déplacement") -> void:
	if ids.is_empty():
		return
	_doc.begin_transaction()
	_doc._begin_notify_batch()
	for id_variant in ids:
		var id = str(id_variant)
		var elem: Dictionary = _doc._elements.get(id, {})
		if elem.is_empty() or not is_element_selectable(elem):
			continue
		modify_element(id, {"x": float(elem.get("x", 0.0)) + dx, "y": float(elem.get("y", 0.0)) + dy}, note)
	_doc._end_notify_batch("modify")
	_doc.commit_transaction()


func movable_selection_ids() -> Array:
	var out: Array = []
	for id_variant in _doc._selected:
		var id = str(id_variant)
		var elem: Dictionary = _doc._elements.get(id, {})
		if elem.is_empty():
			continue
		if is_element_selectable(elem):
			out.append(id)
	return out

