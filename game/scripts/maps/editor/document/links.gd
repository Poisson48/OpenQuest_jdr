extends RefCounted

## Liens entre éléments (passages) : link/unlink, segments.
##
## Module pur extrait de `map_edit_document.gd` (V1) : reçoit le document
## (`_doc`) et opère sur son état, comme l'ancien code.

const DocumentDefs := preload("res://scripts/maps/editor/document/document_defs.gd")

var _doc

func _init(doc = null) -> void:
	_doc = doc

func link_elements(source_id: String, target_id: String) -> bool:
	if source_id == target_id:
		return false
	if not _doc._elements.has(source_id) or not _doc._elements.has(target_id):
		return false
	var source: Dictionary = _doc._elements[source_id]
	var next: Array = (source.get("links", {}) as Dictionary).get("next", [])
	if next.has(target_id):
		return false
	_doc.begin_transaction()
	var source_links: Dictionary = (source.get("links", {}) as Dictionary).duplicate(true)
	source_links["next"] = (source_links.get("next", []) as Array).duplicate()
	source_links["next"].append(target_id)
	_doc.modify_element(source_id, {"links": source_links}, "Lien")
	var target: Dictionary = _doc._elements[target_id]
	var target_links: Dictionary = (target.get("links", {}) as Dictionary).duplicate(true)
	target_links["prev"] = (target_links.get("prev", []) as Array).duplicate()
	if not target_links["prev"].has(source_id):
		target_links["prev"].append(source_id)
	_doc.modify_element(target_id, {"links": target_links}, "Lien")
	_doc.commit_transaction()
	return true


func unlink_elements(source_id: String, target_id: String) -> void:
	if not _doc._elements.has(source_id) or not _doc._elements.has(target_id):
		return
	_doc.begin_transaction()
	var source_links: Dictionary = (_doc._elements[source_id].get("links", {}) as Dictionary).duplicate(true)
	source_links["next"] = (source_links.get("next", []) as Array).duplicate()
	source_links["next"].erase(target_id)
	_doc.modify_element(source_id, {"links": source_links}, "Lien")
	var target_links: Dictionary = (_doc._elements[target_id].get("links", {}) as Dictionary).duplicate(true)
	target_links["prev"] = (target_links.get("prev", []) as Array).duplicate()
	target_links["prev"].erase(source_id)
	_doc.modify_element(target_id, {"links": target_links}, "Lien")
	_doc.commit_transaction()


func _unlink_all(id: String) -> void:
	var elem: Dictionary = _doc._elements.get(id, {})
	if elem.is_empty():
		return
	var links: Dictionary = elem.get("links", {})
	for other_id in (links.get("next", []) as Array):
		_strip_link(str(other_id), "prev", id)
	for other_id in (links.get("prev", []) as Array):
		_strip_link(str(other_id), "next", id)


func _strip_link(other_id: String, key: String, id: String) -> void:
	if not _doc._elements.has(other_id):
		return
	var other: Dictionary = _doc._elements[other_id]
	var other_links: Dictionary = (other.get("links", {}) as Dictionary).duplicate(true)
	var list: Array = (other_links.get(key, []) as Array).duplicate()
	if not list.has(id):
		return
	list.erase(id)
	other_links[key] = list
	_doc.modify_element(other_id, {"links": other_links}, "Lien")


func link_segments() -> Array:
	var segments: Array = []
	for id in _doc._order:
		var elem: Dictionary = _doc._elements[id]
		if not _doc.is_element_visible(elem):
			continue
		for target_id in (elem.get("links", {}) as Dictionary).get("next", []):
			var target: Dictionary = _doc._elements.get(str(target_id), {})
			if target.is_empty() or not _doc.is_element_visible(target):
				continue
			segments.append({
				"from": Vector2(float(elem.get("x", 0)), float(elem.get("y", 0))),
				"to": Vector2(float(target.get("x", 0)), float(target.get("y", 0))),
				"fromId": id,
				"toId": str(target_id),
			})
	return segments

