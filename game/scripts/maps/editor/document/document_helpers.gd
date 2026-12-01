extends RefCounted

## Helpers statiques purs de MapEditDocument (V1) : normalisation
## element : normalisation, labels/dimensions par defaut, geometrie de hit-test,
## comparaisons de deltas et distances. Extraits de `map_edit_document.gd` ;
## la façade les réexpose en wrappers statiques.

const DocumentDefs := preload("res://scripts/maps/editor/document/document_defs.gd")

static func default_layers() -> Array:
	return [
		{"id": 0, "name": "Terrain", "visible": true, "locked": false},
		{"id": 1, "name": "Décor", "visible": true, "locked": false},
		{"id": 2, "name": "Structures", "visible": true, "locked": false},
		{"id": 3, "name": "Zones & effets", "visible": true, "locked": false},
		{"id": 4, "name": "Tokens", "visible": true, "locked": false},
		{"id": 5, "name": "Notes MJ", "visible": true, "locked": false},
	]


static func normalize_element(raw: Dictionary, kind: String, default_layer: int = 3) -> Dictionary:
	var elem: Dictionary = raw.duplicate(true)
	if kind == DocumentDefs.KIND_TOKEN:
		# Le format historique stocke le sous-type dans `kind` ("member").
		elem["tokenKind"] = str(elem.get("tokenKind", raw.get("kind", "member")))
		if elem["tokenKind"] == "marker":
			elem["tokenKind"] = "member"
	elem["kind"] = kind
	if str(elem.get("id", "")).is_empty():
		elem["id"] = MapData.generate_id(kind.substr(0, 3))
	elem["x"] = float(elem.get("x", 0.0))
	elem["y"] = float(elem.get("y", 0.0))
	elem["w"] = maxf(0.1, float(elem.get("w", _default_width(kind, elem))))
	elem["h"] = maxf(0.1, float(elem.get("h", _default_height(kind, elem))))
	elem["layer"] = int(elem.get("layer", default_layer))
	elem["zOrder"] = float(elem.get("zOrder", 0.0))
	elem["locked"] = bool(elem.get("locked", false))
	elem["hidden"] = bool(elem.get("hidden", false))
	elem["group"] = str(elem.get("group", ""))
	elem["notes"] = str(elem.get("notes", ""))
	if str(elem.get("label", "")).is_empty():
		elem["label"] = default_label(elem)
	var display: Dictionary = DocumentDefs.DEFAULT_DISPLAY.duplicate(true)
	if elem.get("display") is Dictionary:
		display.merge(elem["display"], true)
	elem["display"] = display
	var links: Dictionary = {"next": [], "prev": []}
	if elem.get("links") is Dictionary:
		var raw_links: Dictionary = elem["links"]
		links["next"] = (raw_links.get("next", []) as Array).duplicate() if raw_links.get("next") is Array else []
		links["prev"] = (raw_links.get("prev", []) as Array).duplicate() if raw_links.get("prev") is Array else []
	elem["links"] = links
	return elem


static func _default_width(kind: String, elem: Dictionary) -> float:
	match kind:
		DocumentDefs.KIND_ZONE:
			return float(elem.get("radius", 1.5)) * 2.0
		DocumentDefs.KIND_EFFECT:
			return float(elem.get("radius", 1.0)) * 2.0
		DocumentDefs.KIND_PLATFORM:
			return 3.0
		DocumentDefs.KIND_OVERLAY:
			return float(elem.get("mapWidth", 16))
		DocumentDefs.KIND_WALL:
			return 1.0
		DocumentDefs.KIND_AREA:
			return 3.0
		_:
			return 1.0


static func _default_height(kind: String, elem: Dictionary) -> float:
	match kind:
		DocumentDefs.KIND_ZONE:
			return float(elem.get("radius", 1.5)) * 2.0
		DocumentDefs.KIND_EFFECT:
			return float(elem.get("radius", 1.0)) * 2.0
		DocumentDefs.KIND_PLATFORM:
			return 3.0
		DocumentDefs.KIND_OVERLAY:
			return float(elem.get("mapHeight", 12))
		DocumentDefs.KIND_WALL:
			return 1.0
		DocumentDefs.KIND_AREA:
			return 3.0
		_:
			return 1.0


static func default_label(elem: Dictionary) -> String:
	var kind := str(elem.get("kind", DocumentDefs.KIND_TOKEN))
	match kind:
		DocumentDefs.KIND_MARKER:
			return MapData.get_marker_label(str(elem.get("markerType", "npc")))
		DocumentDefs.KIND_EFFECT:
			return str(elem.get("preset", "Effet")).capitalize()
		DocumentDefs.KIND_ZONE:
			return "Zone"
		DocumentDefs.KIND_PLATFORM:
			return "Plateforme"
		DocumentDefs.KIND_OVERLAY:
			return str(elem.get("image", "Calque")).get_file()
		DocumentDefs.KIND_WALL:
			return "Mur"
		DocumentDefs.KIND_NOTE:
			return "Note"
		DocumentDefs.KIND_LIGHT:
			return "Lumière"
		DocumentDefs.KIND_LINK:
			return str(elem.get("label", "Passage"))
		DocumentDefs.KIND_AREA:
			return "Lieu"
		DocumentDefs.KIND_PROP:
			return "Décor"
		DocumentDefs.KIND_MESH:
			return str(elem.get("asset", "")).get_file().get_basename().replace("_", " ").capitalize()
		_:
			return "Token"


static func element_contains(elem: Dictionary, gx: float, gy: float) -> bool:
	var kind := str(elem.get("kind", ""))
	var x := float(elem.get("x", 0.0))
	var y := float(elem.get("y", 0.0))
	var w := float(elem.get("w", 1.0))
	var h := float(elem.get("h", 1.0))
	match kind:
		DocumentDefs.KIND_AREA, DocumentDefs.KIND_PROP, DocumentDefs.KIND_ZONE:
			if str(elem.get("shape", "rect")) == "circle":
				return Vector2(gx - x, gy - y).length() <= maxf(w, h) * 0.5
			return absf(gx - x) <= w * 0.5 and absf(gy - y) <= h * 0.5
		_:
			return int(floor(gx)) == int(round(x)) and int(floor(gy)) == int(round(y))


static func default_layer_for_kind(kind: String) -> int:
	match kind:
		DocumentDefs.KIND_OVERLAY:
			return 1
		DocumentDefs.KIND_PROP, DocumentDefs.KIND_MESH:
			return 1
		DocumentDefs.KIND_PLATFORM, DocumentDefs.KIND_WALL, DocumentDefs.KIND_LIGHT:
			return 2
		DocumentDefs.KIND_TOKEN:
			return 4
		DocumentDefs.KIND_NOTE, DocumentDefs.KIND_LINK, DocumentDefs.KIND_AREA:
			return 5
		_:
			return 3


static func _states_equal(a: Dictionary, b: Dictionary) -> bool:
	return JSON.stringify(a) == JSON.stringify(b)


static func _distance_to_polyline(p: Vector2, points: Array) -> float:
	var best := INF
	for i in range(points.size() - 1):
		var a: Vector2 = points[i]
		var b: Vector2 = points[i + 1]
		var ab := b - a
		var len_sq := ab.length_squared()
		var t := 0.0
		if len_sq > 0.000001:
			t = clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best


static func _distance_point_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq < 0.000001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)

