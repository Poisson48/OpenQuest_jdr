extends RefCounted

## Chargement / sérialisation / normalisation du schéma éditeur (load_map, to_map_data, ingest).
##
## Module pur extrait de `map_edit_document.gd` (V1) : reçoit le document
## (`_doc`) et opère sur son état, comme l'ancien code.

const DocumentDefs := preload("res://scripts/maps/editor/document/document_defs.gd")
const DirtyLayersScript := preload("res://scripts/core/maps/dirty_layers.gd")
const TerrainCarveField := preload("res://scripts/maps/terrain/terrain_carve_field.gd")
const DocumentHelpers := preload("res://scripts/maps/editor/document/document_helpers.gd")

var _doc

func _init(doc = null) -> void:
	_doc = doc

func load_map(source: Dictionary) -> void:
	_doc.map_data = MapData.ensure_map_schema(source.duplicate(true))
	_ensure_editor_schema()
	_doc.play_defaults = MapData.ensure_play_defaults(_doc.map_data).duplicate(true)
	_doc._elements.clear()
	_doc._order.clear()
	_doc._shadow.clear()
	_doc._selected.clear()
	_doc._undo_stack.clear()
	_doc._redo_stack.clear()
	_doc._pending.clear()
	_doc._transaction_depth = 0
	_doc._sculpt_field = null
	_deserialize()
	_doc._commit_all_shadows()
	_doc._set_dirty(false)
	_doc.history_changed.emit()
	_doc.selection_changed.emit([])
	_doc._notify("load", DirtyLayersScript.all())


func _ensure_editor_schema() -> void:
	if not _doc.map_data.has("walls") or typeof(_doc.map_data["walls"]) != TYPE_ARRAY:
		_doc.map_data["walls"] = []
	if not _doc.map_data.has("notes") or typeof(_doc.map_data["notes"]) != TYPE_ARRAY:
		_doc.map_data["notes"] = []
	if not _doc.map_data.has("areas") or typeof(_doc.map_data["areas"]) != TYPE_ARRAY:
		_doc.map_data["areas"] = []
	if not _doc.map_data.has("props") or typeof(_doc.map_data["props"]) != TYPE_ARRAY:
		_doc.map_data["props"] = []
	if not _doc.map_data.has("meshes") or typeof(_doc.map_data["meshes"]) != TYPE_ARRAY:
		_doc.map_data["meshes"] = []
	if not _doc.map_data.has("terrainHeights") or typeof(_doc.map_data["terrainHeights"]) != TYPE_ARRAY:
		_doc.map_data["terrainHeights"] = []
	if not _doc.map_data.has("terrainMaterials") or typeof(_doc.map_data["terrainMaterials"]) != TYPE_ARRAY:
		_doc.map_data["terrainMaterials"] = []
	if not _doc.map_data.has("terrainCarves") or typeof(_doc.map_data["terrainCarves"]) != TYPE_ARRAY:
		_doc.map_data["terrainCarves"] = []
	if not _doc.map_data.has("terrainSculpt") or typeof(_doc.map_data["terrainSculpt"]) != TYPE_DICTIONARY:
		_doc.map_data["terrainSculpt"] = {}
	if not _doc.map_data.has("waterBodies") or typeof(_doc.map_data["waterBodies"]) != TYPE_ARRAY:
		_doc.map_data["waterBodies"] = []
	if not _doc.map_data.has("backgroundTransform") or typeof(_doc.map_data["backgroundTransform"]) != TYPE_DICTIONARY:
		_doc.map_data["backgroundTransform"] = {"offsetX": 0.0, "offsetY": 0.0, "scale": 1.0, "opacity": 1.0}
	if not _doc.map_data.has("measure") or typeof(_doc.map_data["measure"]) != TYPE_DICTIONARY:
		_doc.map_data["measure"] = {"unit": "m", "perCell": 1.5}
	if not _doc.map_data.has("layers") or typeof(_doc.map_data["layers"]) != TYPE_ARRAY:
		_doc.map_data["layers"] = DocumentHelpers.default_layers()
	var lighting: Dictionary = MapData.get_lighting_config(_doc.map_data)
	if not lighting.has("sources") or typeof(lighting["sources"]) != TYPE_ARRAY:
		lighting["sources"] = []
	_doc.map_data["lighting"] = lighting


func _deserialize() -> void:
	for tok in _doc.play_defaults.get("tokens", []):
		if tok is Dictionary:
			var kind = DocumentDefs.KIND_MARKER if str(tok.get("kind", "")) == "marker" else DocumentDefs.KIND_TOKEN
			_ingest(tok, kind, 4 if kind == DocumentDefs.KIND_TOKEN else 3)
	_ingest_simple_markers()
	for eff in _doc.play_defaults.get("effects", []):
		if eff is Dictionary:
			_ingest(eff, DocumentDefs.KIND_EFFECT, 3)
	for zone in _doc.play_defaults.get("zones", []):
		if zone is Dictionary:
			_ingest(zone, DocumentDefs.KIND_ZONE, 3)
	for layer_def in _doc.map_data.get("elevationLayers", []):
		if not layer_def is Dictionary:
			continue
		if layer_def.get("platform") is Dictionary:
			var plat: Dictionary = layer_def["platform"]
			var elem: Dictionary = (layer_def as Dictionary).duplicate(true)
			elem["x"] = float(plat.get("x", 0))
			elem["y"] = float(plat.get("y", 0))
			elem["w"] = float(plat.get("w", 2))
			elem["h"] = float(plat.get("h", 2))
			elem.erase("platform")
			_ingest(elem, DocumentDefs.KIND_PLATFORM, 2)
		elif not str(layer_def.get("image", "")).is_empty():
			_ingest(layer_def.duplicate(true), DocumentDefs.KIND_OVERLAY, 1)
	for wall in _doc.map_data.get("walls", []):
		if wall is Dictionary:
			_ingest(wall, DocumentDefs.KIND_WALL, 2)
	for note in _doc.map_data.get("notes", []):
		if note is Dictionary:
			_ingest(note, DocumentDefs.KIND_NOTE, 5)
	var lighting: Dictionary = _doc.map_data.get("lighting", {})
	for src in lighting.get("sources", []):
		if src is Dictionary:
			_ingest(src, DocumentDefs.KIND_LIGHT, 2)
	for link in _doc.map_data.get("locationLinks", []):
		if link is Dictionary:
			_ingest(link, DocumentDefs.KIND_LINK, 5)
	for area in _doc.map_data.get("areas", []):
		if area is Dictionary:
			_ingest(area, DocumentDefs.KIND_AREA, 5)
	for prop in _doc.map_data.get("props", []):
		if prop is Dictionary:
			_ingest(prop, DocumentDefs.KIND_PROP, 1)
	for mesh in _doc.map_data.get("meshes", []):
		if mesh is Dictionary:
			_ingest(mesh, DocumentDefs.KIND_MESH, 1)


func _ingest_simple_markers() -> void:
	## Les cartes 2D historiques stockent les marqueurs dans `markers`,
	## pas dans `playDefaults.tokens`. On les adopte sans doublon.
	for mk_variant in _doc.map_data.get("markers", []):
		if not mk_variant is Dictionary:
			continue
		var mk: Dictionary = mk_variant
		var mid = str(mk.get("id", ""))
		if not mid.is_empty() and _doc._elements.has(mid):
			continue
		var mx = int(round(float(mk.get("x", 0))))
		var my = int(round(float(mk.get("y", 0))))
		if _has_marker_at(mx, my):
			continue
		var raw = mk.duplicate(true)
		if str(raw.get("markerType", "")).is_empty():
			raw["markerType"] = str(raw.get("type", "npc"))
		_ingest(raw, DocumentDefs.KIND_MARKER, 3)


func _has_marker_at(cx: int, cy: int) -> bool:
	for id in _doc._order:
		var elem: Dictionary = _doc._elements[id]
		if str(elem.get("kind", "")) != DocumentDefs.KIND_MARKER:
			continue
		if int(round(float(elem.get("x", 0)))) == cx and int(round(float(elem.get("y", 0)))) == cy:
			return true
	return false


func _ingest(raw: Dictionary, kind: String, default_layer: int) -> void:
	var elem = DocumentHelpers.normalize_element(raw, kind, default_layer)
	var id: String = elem["id"]
	if _doc._elements.has(id):
		return
	_doc._elements[id] = elem
	_doc._order.append(id)


func to_map_data() -> Dictionary:
	var out: Dictionary = _doc.map_data.duplicate(true)
	var tokens: Array = []
	var effects: Array = []
	var zones: Array = []
	var elevations: Array = []
	var walls: Array = []
	var notes: Array = []
	var lights: Array = []
	var links: Array = []
	var areas: Array = []
	var props: Array = []
	var meshes: Array = []
	var simple_markers: Array = []
	for id in _doc._order:
		var elem: Dictionary = _doc._elements.get(id, {})
		if elem.is_empty():
			continue
		var payload: Dictionary = elem.duplicate(true)
		match str(elem.get("kind", "")):
			DocumentDefs.KIND_TOKEN:
				payload["kind"] = str(elem.get("tokenKind", "member"))
				tokens.append(payload)
			DocumentDefs.KIND_MARKER:
				payload["kind"] = "marker"
				if str(payload.get("markerType", "")).is_empty():
					payload["markerType"] = str(payload.get("type", "npc"))
				tokens.append(payload)
				simple_markers.append({
					"id": str(elem.get("id", "")),
					"x": int(round(float(elem.get("x", 0)))),
					"y": int(round(float(elem.get("y", 0)))),
					"type": str(payload.get("markerType", "npc")),
					"label": str(elem.get("label", "")),
				})
			DocumentDefs.KIND_EFFECT:
				effects.append(payload)
			DocumentDefs.KIND_ZONE:
				zones.append(payload)
			DocumentDefs.KIND_PLATFORM:
				payload["platform"] = {
					"x": int(round(elem.get("x", 0))),
					"y": int(round(elem.get("y", 0))),
					"w": int(round(elem.get("w", 3))),
					"h": int(round(elem.get("h", 3))),
				}
				elevations.append(payload)
			DocumentDefs.KIND_OVERLAY:
				elevations.append(payload)
			DocumentDefs.KIND_WALL:
				walls.append(payload)
			DocumentDefs.KIND_NOTE:
				notes.append(payload)
			DocumentDefs.KIND_LIGHT:
				lights.append(payload)
			DocumentDefs.KIND_LINK:
				payload["x"] = int(round(elem.get("x", 0)))
				payload["y"] = int(round(elem.get("y", 0)))
				links.append(payload)
			DocumentDefs.KIND_AREA:
				areas.append(payload)
			DocumentDefs.KIND_PROP:
				props.append(payload)
			DocumentDefs.KIND_MESH:
				meshes.append(payload)
	var pd: Dictionary = _doc.play_defaults.duplicate(true)
	pd["tokens"] = tokens
	pd["effects"] = effects
	pd["zones"] = zones
	if not pd.has("fogRevealed") or typeof(pd["fogRevealed"]) != TYPE_ARRAY:
		pd["fogRevealed"] = []
	if not pd.has("lightRevealed") or typeof(pd["lightRevealed"]) != TYPE_ARRAY:
		pd["lightRevealed"] = []
	if not pd.has("viewState") or typeof(pd["viewState"]) != TYPE_DICTIONARY:
		pd["viewState"] = {}
	out["playDefaults"] = pd
	out["elevationLayers"] = elevations
	out["walls"] = walls
	out["notes"] = notes
	out["locationLinks"] = links
	out["areas"] = areas
	out["props"] = props
	out["meshes"] = meshes
	out["terrainHeights"] = _doc._terrain_buffer()
	out["terrainMaterials"] = _doc._material_buffer()
	out["terrainCarves"] = TerrainCarveField.to_json_carves(_doc.terrain_carves())
	out["markers"] = simple_markers
	var lighting: Dictionary = out.get("lighting", {}).duplicate(true) if out.get("lighting") is Dictionary else {}
	lighting["sources"] = lights
	out["lighting"] = lighting
	out["schemaVersion"] = MapData.SCHEMA_VERSION
	return MapData.ensure_map_schema(out)

