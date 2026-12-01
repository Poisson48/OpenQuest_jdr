extends RefCounted

## Bassins d'eau, brouillard et révélation lumière.
##
## Module pur extrait de `map_edit_document.gd` (V1) : reçoit le document
## (`_doc`) et opère sur son état, comme l'ancien code.

const DocumentDefs := preload("res://scripts/maps/editor/document/document_defs.gd")
const DirtyLayersScript := preload("res://scripts/core/maps/dirty_layers.gd")

var _doc

func _init(doc = null) -> void:
	_doc = doc

func water_bodies() -> Array:
	var raw = _doc.map_data.get("waterBodies", [])
	if typeof(raw) != TYPE_ARRAY:
		raw = []
		_doc.map_data["waterBodies"] = raw
	return (raw as Array).duplicate(true)


func add_water_body(body: Dictionary, note: String = "Bassin d'eau") -> String:
	var before = water_bodies()
	var entry = body.duplicate(true)
	if str(entry.get("id", "")).strip_edges().is_empty():
		entry["id"] = "eau_%d_%d" % [Time.get_ticks_usec(), randi() % 100000]
	var after = before.duplicate(true)
	after.append(entry)
	_doc.map_data["waterBodies"] = after
	_doc._push_delta({"type": DocumentDefs.D_WATER_BODY, "before": before, "after": after, "note": note})
	_doc._notify("water_body", DirtyLayersScript.of("water"))
	return str(entry["id"])


func update_water_body(body_id: String, patch: Dictionary,
		note: String = "Bassin modifié") -> void:
	var before = water_bodies()
	var after: Array = []
	var found = false
	for entry in before:
		var e: Dictionary = (entry as Dictionary).duplicate(true)
		if str(e.get("id", "")) == body_id:
			for key in patch.keys():
				e[key] = patch[key]
			found = true
		after.append(e)
	if not found:
		return
	_doc.map_data["waterBodies"] = after
	_doc._push_delta({"type": DocumentDefs.D_WATER_BODY, "before": before, "after": after, "note": note})
	_doc._notify("water_body", DirtyLayersScript.of("water"))


func remove_water_body(body_id: String, note: String = "Bassin supprimé") -> void:
	var before = water_bodies()
	var after: Array = []
	for entry in before:
		if str((entry as Dictionary).get("id", "")) != body_id:
			after.append(entry)
	if after.size() == before.size():
		return
	_doc.map_data["waterBodies"] = after
	_doc._push_delta({"type": DocumentDefs.D_WATER_BODY, "before": before, "after": after, "note": note})
	_doc._notify("water_body", DirtyLayersScript.of("water"))


func fog_cells() -> Array:
	var fog = _doc.play_defaults.get("fogRevealed", [])
	return fog if fog is Array else []


func set_fog_cells(cells: Array, note: String = "Brouillard") -> void:
	var before: Array = fog_cells().duplicate()
	var after: Array = cells.duplicate()
	if JSON.stringify(before) == JSON.stringify(after):
		return
	_doc.play_defaults["fogRevealed"] = after
	_doc._push_delta({"type": DocumentDefs.D_FOG, "before": before, "after": after, "note": note})
	_doc._notify("fog", DirtyLayersScript.of("fog"))


func reveal_fog(cells: Array) -> void:
	var fog: Array = fog_cells().duplicate()
	var touched = false
	for key in cells:
		var k = str(key)
		if not fog.has(k):
			fog.append(k)
			touched = true
	if touched:
		set_fog_cells(fog, "Révélation")


func hide_fog(cells: Array) -> void:
	var fog: Array = fog_cells().duplicate()
	var touched = false
	for key in cells:
		var k = str(key)
		if fog.has(k):
			fog.erase(k)
			touched = true
	if touched:
		set_fog_cells(fog, "Masquage")


func reveal_all_fog() -> void:
	var w: int = int(_doc.map_data.get("width", 16))
	var h: int = int(_doc.map_data.get("height", 12))
	var cells: Array = []
	for y in range(h):
		for x in range(w):
			cells.append("%d,%d" % [x, y])
	set_fog_cells(cells, "Tout révéler")


func light_revealed_cells() -> Array:
	var lit = _doc.play_defaults.get("lightRevealed", [])
	return lit if lit is Array else []


func set_light_revealed_cells(cells: Array, note: String = "Zones éclairées") -> void:
	var before: Array = light_revealed_cells().duplicate()
	var after: Array = cells.duplicate()
	if JSON.stringify(before) == JSON.stringify(after):
		return
	_doc.play_defaults["lightRevealed"] = after
	_doc._push_delta({"type": DocumentDefs.D_LIGHT_REVEAL, "before": before, "after": after, "note": note})
	_doc._notify("light_reveal", DirtyLayersScript.of("fog"))


func reveal_light_cells(cells: Array) -> void:
	var lit: Array = light_revealed_cells().duplicate()
	var touched = false
	for key in cells:
		var k = str(key)
		if not lit.has(k):
			lit.append(k)
			touched = true
	if touched:
		set_light_revealed_cells(lit, "Révélation lumière")


func hide_light_cells(cells: Array) -> void:
	var lit: Array = light_revealed_cells().duplicate()
	var touched = false
	for key in cells:
		var k = str(key)
		if lit.has(k):
			lit.erase(k)
			touched = true
	if touched:
		set_light_revealed_cells(lit, "Masquage lumière")


func clear_light_reveal() -> void:
	set_light_revealed_cells([], "Effacer zones éclairées")


func rebuild_light_reveal_from_lights(note: String = "Éclairage") -> void:
	var w: int = int(_doc.map_data.get("width", 0))
	var h: int = int(_doc.map_data.get("height", 0))
	var cells: Dictionary = {}
	for elem_variant in _doc.elements_of_kind(DocumentDefs.KIND_LIGHT):
		var elem: Dictionary = elem_variant
		if bool(elem.get("hidden", false)):
			continue
		for key in MapData.light_reveal_cells(elem, w, h):
			cells[str(key)] = true
	var out: Array = cells.keys()
	out.sort()
	set_light_revealed_cells(out, note)


func collect_light_sources() -> Array:
	var out: Array = []
	for elem_variant in _doc.elements_of_kind(DocumentDefs.KIND_LIGHT):
		var elem: Dictionary = elem_variant
		if bool(elem.get("hidden", false)):
			continue
		out.append(elem)
	return out


func stamp_light_reveal(_source: Dictionary = {}) -> void:
	rebuild_light_reveal_from_lights("Révélation lumière")

