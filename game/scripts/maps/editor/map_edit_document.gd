extends RefCounted
class_name MapEditDocument

## Modèle d'édition de carte : éléments unifiés, historique undo/redo par deltas,
## transactions, sélection, presse-papiers, calques.
##
## Inspiré de l'architecture éditeur Meownopoly (EditDelta / Map::pushDelta /
## shadow copy ItemSnapable), transposée en GDScript pur : au lieu de snapshots
## complets, chaque action pousse un delta { before, after } et les deltas d'une
## même transaction sont annulés/refaits en une seule étape.

signal changed(reason: String)
## Couches 3D touchées par la mutation (fermetures déjà appliquées, cf.
## `core/maps/dirty_layers.gd`). Émis AVANT `changed` pour que la synchro
## déclenchée par ce dernier voie déjà les couches de la mutation courante.
signal layers_changed(layers: PackedStringArray)
signal selection_changed(ids: Array)
signal history_changed()
signal dirty_changed(is_dirty: bool)

const MAX_HISTORY := 120
## Creusements volumétriques (Voie B) — préchargement explicite (fiable en
## headless, indépendant du cache global `class_name`).
const TerrainCarveField := preload("res://scripts/maps/terrain/terrain_carve_field.gd")
const BridgeMesh := preload("res://scripts/maps/construction/procedural_bridge_mesh.gd")
## Table kind → couches 3D et fermetures de dépendances (module pur testé).
const DirtyLayersScript := preload("res://scripts/core/maps/dirty_layers.gd")

# --- Types de delta ---------------------------------------------------------
const D_ELEM_ADD := "elem_add"
const D_ELEM_DEL := "elem_del"
const D_ELEM_MOD := "elem_mod"
const D_META := "meta"
const D_TILES := "tiles"
const D_TERRAIN := "terrain"
const D_TERRAIN_MATERIAL := "terrain_material"
const D_CARVE := "carve"
const D_SCULPT := "sculpt"
const D_WATER_BODY := "water_body"
const D_FOG := "fog"
const D_LIGHT_REVEAL := "light_reveal"
const D_ORDER := "order"

# --- Types d'éléments -------------------------------------------------------
const KIND_TOKEN := "token"
const KIND_MARKER := "marker"
const KIND_EFFECT := "effect"
const KIND_ZONE := "zone"
const KIND_PLATFORM := "platform"
const KIND_OVERLAY := "overlay"
const KIND_WALL := "wall"
const KIND_NOTE := "note"
const KIND_LIGHT := "light"
const KIND_LINK := "link"
const KIND_AREA := "area"
const KIND_PROP := "prop"
const KIND_MESH := "mesh"

const ALL_KINDS := [
	KIND_TOKEN, KIND_MARKER, KIND_EFFECT, KIND_ZONE, KIND_PLATFORM,
	KIND_OVERLAY, KIND_WALL, KIND_NOTE, KIND_LIGHT, KIND_LINK, KIND_AREA,
	KIND_PROP, KIND_MESH,
]

const KIND_ICONS := {
	KIND_TOKEN: "🧍", KIND_MARKER: "📍", KIND_EFFECT: "✨", KIND_ZONE: "⭕",
	KIND_PLATFORM: "🟫", KIND_OVERLAY: "🖼", KIND_WALL: "🧱", KIND_NOTE: "📝",
	KIND_LIGHT: "💡", KIND_LINK: "🌀", KIND_AREA: "🏠", KIND_PROP: "🏚",
	KIND_MESH: "🧊",
}

const KIND_LABELS := {
	KIND_TOKEN: "Token", KIND_MARKER: "Marqueur", KIND_EFFECT: "Effet",
	KIND_ZONE: "Zone", KIND_PLATFORM: "Plateforme", KIND_OVERLAY: "Calque image",
	KIND_WALL: "Mur", KIND_NOTE: "Note MJ", KIND_LIGHT: "Lumière",
	KIND_LINK: "Passage", KIND_AREA: "Lieu", KIND_PROP: "Décor",
	KIND_MESH: "Objet 3D",
}

const DEFAULT_DISPLAY := {
	"rotation": 0.0,
	"mirrorH": false,
	"mirrorV": false,
	"scale": 1.0,
	"opacity": 1.0,
	"tint": "",
	"colorize": 0.0,
	"brightness": 0.0,
	"contrast": 0.0,
	"saturation": 0.0,
}

## Clés de `map_data` couvertes par les deltas `meta`.
const META_KEYS := [
	"title", "description", "width", "height", "grid", "fogEnabled",
	"perspective", "lighting", "atmosphere", "backgroundImage",
	"backgroundImageNight", "backgroundTransform", "scenarioId", "roster",
	"mapKind", "measure", "renderStyle", "status",
]

# --- État -------------------------------------------------------------------
var map_data: Dictionary = {}
var play_defaults: Dictionary = {}

var _elements: Dictionary = {}      # id -> element Dictionary
var _order: Array = []              # ids, ordre de création / empilement
var _shadow: Dictionary = {}        # id -> dernier état JSON validé (shadow copy)
var _selected: Array = []

var _undo_stack: Array = []         # Array[Array[delta]]
var _redo_stack: Array = []
var _pending: Array = []            # transaction ouverte
var _transaction_depth: int = 0
var _restoring: bool = false
var _dirty: bool = false
var _clipboard: Array = []
## Batching des notifications pendant une édition multi-sélection.
var _notify_suspended: bool = false
var _suspended_layers: PackedStringArray = PackedStringArray()
var _suspended_reason: String = "modify"

## Émet les couches sales puis `changed`.
##
## `layers` arrive déjà résolue (fermetures de `DirtyLayers`) : un abonné peut
## l'accumuler telle quelle. Toute mutation doit passer par ce helper (jamais
## `changed.emit` directement) pour qu'aucune couche ne soit oubliée.
## Une liste **vide** est une déclaration explicite « aucun calque 3D touché »
## (mutation 2D, commit sans delta…) : l'éditeur ne doit alors rien reconstruire.
func _notify(reason: String, layers: PackedStringArray) -> void:
	if _notify_suspended:
		_suspended_layers = DirtyLayersScript.union(_suspended_layers, layers)
		_suspended_reason = reason
		return
	layers_changed.emit(layers)
	changed.emit(reason)

## Suspend les notifications pendant une édition en lot (multi-sélection) :
## une seule synchro 3D et un seul rafraîchissement de panneaux à la fin, au
## lieu d'un par élément.
func _begin_notify_batch() -> void:
	_notify_suspended = true
	_suspended_layers = PackedStringArray()
	_suspended_reason = "modify"

func _end_notify_batch(reason: String = "") -> void:
	if not _notify_suspended:
		return
	_notify_suspended = false
	var layers := _suspended_layers
	_suspended_layers = PackedStringArray()
	var final_reason := reason if not reason.is_empty() else _suspended_reason
	layers_changed.emit(layers)
	changed.emit(final_reason)

# ===========================================================================
# Chargement / sérialisation
# ===========================================================================

func load_map(source: Dictionary) -> void:
	map_data = MapData.ensure_map_schema(source.duplicate(true))
	_ensure_editor_schema()
	play_defaults = MapData.ensure_play_defaults(map_data).duplicate(true)
	_elements.clear()
	_order.clear()
	_shadow.clear()
	_selected.clear()
	_undo_stack.clear()
	_redo_stack.clear()
	_pending.clear()
	_transaction_depth = 0
	_sculpt_field = null
	_deserialize()
	_commit_all_shadows()
	_set_dirty(false)
	history_changed.emit()
	selection_changed.emit([])
	_notify("load", DirtyLayersScript.all())

func _ensure_editor_schema() -> void:
	if not map_data.has("walls") or typeof(map_data["walls"]) != TYPE_ARRAY:
		map_data["walls"] = []
	if not map_data.has("notes") or typeof(map_data["notes"]) != TYPE_ARRAY:
		map_data["notes"] = []
	if not map_data.has("areas") or typeof(map_data["areas"]) != TYPE_ARRAY:
		map_data["areas"] = []
	if not map_data.has("props") or typeof(map_data["props"]) != TYPE_ARRAY:
		map_data["props"] = []
	if not map_data.has("meshes") or typeof(map_data["meshes"]) != TYPE_ARRAY:
		map_data["meshes"] = []
	if not map_data.has("terrainHeights") or typeof(map_data["terrainHeights"]) != TYPE_ARRAY:
		map_data["terrainHeights"] = []
	if not map_data.has("terrainMaterials") or typeof(map_data["terrainMaterials"]) != TYPE_ARRAY:
		map_data["terrainMaterials"] = []
	if not map_data.has("terrainCarves") or typeof(map_data["terrainCarves"]) != TYPE_ARRAY:
		map_data["terrainCarves"] = []
	if not map_data.has("terrainSculpt") or typeof(map_data["terrainSculpt"]) != TYPE_DICTIONARY:
		map_data["terrainSculpt"] = {}
	if not map_data.has("waterBodies") or typeof(map_data["waterBodies"]) != TYPE_ARRAY:
		map_data["waterBodies"] = []
	if not map_data.has("backgroundTransform") or typeof(map_data["backgroundTransform"]) != TYPE_DICTIONARY:
		map_data["backgroundTransform"] = {"offsetX": 0.0, "offsetY": 0.0, "scale": 1.0, "opacity": 1.0}
	if not map_data.has("measure") or typeof(map_data["measure"]) != TYPE_DICTIONARY:
		map_data["measure"] = {"unit": "m", "perCell": 1.5}
	if not map_data.has("layers") or typeof(map_data["layers"]) != TYPE_ARRAY:
		map_data["layers"] = default_layers()
	var lighting: Dictionary = MapData.get_lighting_config(map_data)
	if not lighting.has("sources") or typeof(lighting["sources"]) != TYPE_ARRAY:
		lighting["sources"] = []
	map_data["lighting"] = lighting

static func default_layers() -> Array:
	return [
		{"id": 0, "name": "Terrain", "visible": true, "locked": false},
		{"id": 1, "name": "Décor", "visible": true, "locked": false},
		{"id": 2, "name": "Structures", "visible": true, "locked": false},
		{"id": 3, "name": "Zones & effets", "visible": true, "locked": false},
		{"id": 4, "name": "Tokens", "visible": true, "locked": false},
		{"id": 5, "name": "Notes MJ", "visible": true, "locked": false},
	]

func _deserialize() -> void:
	for tok in play_defaults.get("tokens", []):
		if tok is Dictionary:
			var kind := KIND_MARKER if str(tok.get("kind", "")) == "marker" else KIND_TOKEN
			_ingest(tok, kind, 4 if kind == KIND_TOKEN else 3)
	_ingest_simple_markers()
	for eff in play_defaults.get("effects", []):
		if eff is Dictionary:
			_ingest(eff, KIND_EFFECT, 3)
	for zone in play_defaults.get("zones", []):
		if zone is Dictionary:
			_ingest(zone, KIND_ZONE, 3)
	for layer_def in map_data.get("elevationLayers", []):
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
			_ingest(elem, KIND_PLATFORM, 2)
		elif not str(layer_def.get("image", "")).is_empty():
			_ingest(layer_def.duplicate(true), KIND_OVERLAY, 1)
	for wall in map_data.get("walls", []):
		if wall is Dictionary:
			_ingest(wall, KIND_WALL, 2)
	for note in map_data.get("notes", []):
		if note is Dictionary:
			_ingest(note, KIND_NOTE, 5)
	var lighting: Dictionary = map_data.get("lighting", {})
	for src in lighting.get("sources", []):
		if src is Dictionary:
			_ingest(src, KIND_LIGHT, 2)
	for link in map_data.get("locationLinks", []):
		if link is Dictionary:
			_ingest(link, KIND_LINK, 5)
	for area in map_data.get("areas", []):
		if area is Dictionary:
			_ingest(area, KIND_AREA, 5)
	for prop in map_data.get("props", []):
		if prop is Dictionary:
			_ingest(prop, KIND_PROP, 1)
	for mesh in map_data.get("meshes", []):
		if mesh is Dictionary:
			_ingest(mesh, KIND_MESH, 1)

func _ingest_simple_markers() -> void:
	## Les cartes 2D historiques stockent les marqueurs dans `markers`,
	## pas dans `playDefaults.tokens`. On les adopte sans doublon.
	for mk_variant in map_data.get("markers", []):
		if not mk_variant is Dictionary:
			continue
		var mk: Dictionary = mk_variant
		var mid := str(mk.get("id", ""))
		if not mid.is_empty() and _elements.has(mid):
			continue
		var mx := int(round(float(mk.get("x", 0))))
		var my := int(round(float(mk.get("y", 0))))
		if _has_marker_at(mx, my):
			continue
		var raw := mk.duplicate(true)
		if str(raw.get("markerType", "")).is_empty():
			raw["markerType"] = str(raw.get("type", "npc"))
		_ingest(raw, KIND_MARKER, 3)

func _has_marker_at(cx: int, cy: int) -> bool:
	for id in _order:
		var elem: Dictionary = _elements[id]
		if str(elem.get("kind", "")) != KIND_MARKER:
			continue
		if int(round(float(elem.get("x", 0)))) == cx and int(round(float(elem.get("y", 0)))) == cy:
			return true
	return false

func _ingest(raw: Dictionary, kind: String, default_layer: int) -> void:
	var elem := normalize_element(raw, kind, default_layer)
	var id: String = elem["id"]
	if _elements.has(id):
		return
	_elements[id] = elem
	_order.append(id)

static func normalize_element(raw: Dictionary, kind: String, default_layer: int = 3) -> Dictionary:
	var elem: Dictionary = raw.duplicate(true)
	if kind == KIND_TOKEN:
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
	var display: Dictionary = DEFAULT_DISPLAY.duplicate(true)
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
		KIND_ZONE:
			return float(elem.get("radius", 1.5)) * 2.0
		KIND_EFFECT:
			return float(elem.get("radius", 1.0)) * 2.0
		KIND_PLATFORM:
			return 3.0
		KIND_OVERLAY:
			return float(elem.get("mapWidth", 16))
		KIND_WALL:
			return 1.0
		KIND_AREA:
			return 3.0
		_:
			return 1.0

static func _default_height(kind: String, elem: Dictionary) -> float:
	match kind:
		KIND_ZONE:
			return float(elem.get("radius", 1.5)) * 2.0
		KIND_EFFECT:
			return float(elem.get("radius", 1.0)) * 2.0
		KIND_PLATFORM:
			return 3.0
		KIND_OVERLAY:
			return float(elem.get("mapHeight", 12))
		KIND_WALL:
			return 1.0
		KIND_AREA:
			return 3.0
		_:
			return 1.0

static func default_label(elem: Dictionary) -> String:
	var kind := str(elem.get("kind", KIND_TOKEN))
	match kind:
		KIND_MARKER:
			return MapData.get_marker_label(str(elem.get("markerType", "npc")))
		KIND_EFFECT:
			return str(elem.get("preset", "Effet")).capitalize()
		KIND_ZONE:
			return "Zone"
		KIND_PLATFORM:
			return "Plateforme"
		KIND_OVERLAY:
			return str(elem.get("image", "Calque")).get_file()
		KIND_WALL:
			return "Mur"
		KIND_NOTE:
			return "Note"
		KIND_LIGHT:
			return "Lumière"
		KIND_LINK:
			return str(elem.get("label", "Passage"))
		KIND_AREA:
			return "Lieu"
		KIND_PROP:
			return "Décor"
		KIND_MESH:
			return str(elem.get("asset", "")).get_file().get_basename().replace("_", " ").capitalize()
		_:
			return "Token"

## Reconstruit `map_data` + `playDefaults` à partir du modèle plat.
func to_map_data() -> Dictionary:
	var out: Dictionary = map_data.duplicate(true)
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
	for id in _order:
		var elem: Dictionary = _elements.get(id, {})
		if elem.is_empty():
			continue
		var payload: Dictionary = elem.duplicate(true)
		match str(elem.get("kind", "")):
			KIND_TOKEN:
				payload["kind"] = str(elem.get("tokenKind", "member"))
				tokens.append(payload)
			KIND_MARKER:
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
			KIND_EFFECT:
				effects.append(payload)
			KIND_ZONE:
				zones.append(payload)
			KIND_PLATFORM:
				payload["platform"] = {
					"x": int(round(elem.get("x", 0))),
					"y": int(round(elem.get("y", 0))),
					"w": int(round(elem.get("w", 3))),
					"h": int(round(elem.get("h", 3))),
				}
				elevations.append(payload)
			KIND_OVERLAY:
				elevations.append(payload)
			KIND_WALL:
				walls.append(payload)
			KIND_NOTE:
				notes.append(payload)
			KIND_LIGHT:
				lights.append(payload)
			KIND_LINK:
				payload["x"] = int(round(elem.get("x", 0)))
				payload["y"] = int(round(elem.get("y", 0)))
				links.append(payload)
			KIND_AREA:
				areas.append(payload)
			KIND_PROP:
				props.append(payload)
			KIND_MESH:
				meshes.append(payload)
	var pd: Dictionary = play_defaults.duplicate(true)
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
	out["terrainHeights"] = _terrain_buffer()
	out["terrainMaterials"] = _material_buffer()
	out["terrainCarves"] = TerrainCarveField.to_json_carves(terrain_carves())
	out["markers"] = simple_markers
	var lighting: Dictionary = out.get("lighting", {}).duplicate(true) if out.get("lighting") is Dictionary else {}
	lighting["sources"] = lights
	out["lighting"] = lighting
	out["schemaVersion"] = MapData.SCHEMA_VERSION
	return MapData.ensure_map_schema(out)

# ===========================================================================
# Lecture du modèle
# ===========================================================================

func get_element(id: String) -> Dictionary:
	return _elements.get(id, {})

func has_element(id: String) -> bool:
	return _elements.has(id)

func element_ids() -> Array:
	return _order.duplicate()

func elements() -> Array:
	var out: Array = []
	for id in _order:
		out.append(_elements[id])
	return out

## Rang d'empilement d'un calque dans `map_data.layers` (0 = bas de pile).
func layer_stack_index(layer_id: int) -> int:
	var layers: Array = map_data.get("layers", [])
	for i in range(layers.size()):
		if int((layers[i] as Dictionary).get("id", -1)) == layer_id:
			return i
	return layer_id

## Éléments triés pour l'affichage / le picking (arrière-plan → premier plan).
## Le dernier calque de la liste est au-dessus (Tokens au-dessus du Terrain).
func elements_sorted() -> Array:
	var out: Array = elements()
	out.sort_custom(func(a, b):
		var la := layer_stack_index(int(a.get("layer", 0)))
		var lb := layer_stack_index(int(b.get("layer", 0)))
		if la != lb:
			return la < lb
		return float(a.get("zOrder", 0.0)) < float(b.get("zOrder", 0.0))
	)
	return out

func elements_of_kind(kind: String) -> Array:
	var out: Array = []
	for id in _order:
		if str(_elements[id].get("kind", "")) == kind:
			out.append(_elements[id])
	return out

func count_of_kind(kind: String) -> int:
	return elements_of_kind(kind).size()

func is_layer_visible(layer_index: int) -> bool:
	for layer_def in map_data.get("layers", []):
		if int(layer_def.get("id", -1)) == layer_index:
			return bool(layer_def.get("visible", true))
	return true

func is_layer_locked(layer_index: int) -> bool:
	for layer_def in map_data.get("layers", []):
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
	for layer_def in map_data.get("layers", []):
		if int(layer_def.get("id", -1)) == layer_index:
			return str(layer_def.get("name", "Calque %d" % layer_index))
	return "Calque %d" % layer_index

## Picking 2D : marqueurs / notes / liens d'abord, puis décors, puis lieux.
func hit_element_at(gx: float, gy: float) -> String:
	var id := _hit_kinds_at(gx, gy, [KIND_NOTE, KIND_LINK, KIND_MARKER, KIND_TOKEN])
	if not id.is_empty():
		return id
	id = _hit_kinds_at(gx, gy, [KIND_PROP])
	if not id.is_empty():
		return id
	return _hit_kinds_at(gx, gy, [KIND_AREA])

## Tous les visuels empilés sur une case (gomme : plus de texte fantôme).
func hit_stack_at(gx: float, gy: float) -> Array:
	var ids: Array = []
	var seen: Dictionary = {}
	for kind_group in [
		[KIND_NOTE, KIND_LINK, KIND_MARKER, KIND_TOKEN, KIND_PROP],
		[KIND_AREA],
	]:
		var sorted: Array = elements_sorted()
		for i in range(sorted.size() - 1, -1, -1):
			var elem: Dictionary = sorted[i]
			var kind := str(elem.get("kind", ""))
			if not kind_group.has(kind):
				continue
			if not is_element_selectable(elem):
				continue
			if not element_contains(elem, gx, gy):
				continue
			if kind == KIND_AREA:
				var aw := maxf(0.5, float(elem.get("w", 2.0)))
				var ah := maxf(0.5, float(elem.get("h", 2.0)))
				var is_exit := str(elem.get("category", "")) == "exit" \
					or str(elem.get("markerType", elem.get("type", ""))) == "exit"
				if not is_exit and (aw > 2.2 or ah > 2.2):
					continue
			var id := str(elem.get("id", ""))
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
		if element_contains(elem, gx, gy):
			return str(elem.get("id", ""))
	return ""

static func element_contains(elem: Dictionary, gx: float, gy: float) -> bool:
	var kind := str(elem.get("kind", ""))
	var x := float(elem.get("x", 0.0))
	var y := float(elem.get("y", 0.0))
	var w := float(elem.get("w", 1.0))
	var h := float(elem.get("h", 1.0))
	match kind:
		KIND_AREA, KIND_PROP, KIND_ZONE:
			if str(elem.get("shape", "rect")) == "circle":
				return Vector2(gx - x, gy - y).length() <= maxf(w, h) * 0.5
			return absf(gx - x) <= w * 0.5 and absf(gy - y) <= h * 0.5
		_:
			return int(floor(gx)) == int(round(x)) and int(floor(gy)) == int(round(y))

# ===========================================================================
# Historique — deltas & transactions
# ===========================================================================

func begin_transaction() -> void:
	_transaction_depth += 1
	if _transaction_depth == 1:
		_pending = []

func commit_transaction() -> void:
	if _transaction_depth <= 0:
		return
	_transaction_depth -= 1
	if _transaction_depth > 0:
		return
	if not _pending.is_empty():
		_push_step(_pending)
	_pending = []

func abort_transaction() -> void:
	_transaction_depth = 0
	_pending = []

func _push_delta(delta: Dictionary) -> void:
	if _restoring:
		return
	if _transaction_depth > 0:
		_pending.append(delta)
	else:
		_push_step([delta])

func _push_step(step: Array) -> void:
	if step.is_empty():
		return
	_undo_stack.append(step)
	if _undo_stack.size() > MAX_HISTORY:
		_undo_stack.pop_front()
	_redo_stack.clear()
	_set_dirty(true)
	history_changed.emit()

func can_undo() -> bool:
	return not _undo_stack.is_empty()

func can_redo() -> bool:
	return not _redo_stack.is_empty()

func undo_depth() -> int:
	return _undo_stack.size()

func undo_label() -> String:
	if _undo_stack.is_empty():
		return ""
	return _step_label(_undo_stack[_undo_stack.size() - 1])

func redo_label() -> String:
	if _redo_stack.is_empty():
		return ""
	return _step_label(_redo_stack[_redo_stack.size() - 1])

func history_labels() -> Array:
	var out: Array = []
	for step in _undo_stack:
		out.append(_step_label(step))
	return out

func _step_label(step: Array) -> String:
	if step.is_empty():
		return "?"
	var first: Dictionary = step[0]
	var type := str(first.get("type", ""))
	var suffix := " ×%d" % step.size() if step.size() > 1 else ""
	match type:
		D_ELEM_ADD:
			return "Ajout %s%s" % [_delta_kind_label(first, "after"), suffix]
		D_ELEM_DEL:
			return "Suppression %s%s" % [_delta_kind_label(first, "before"), suffix]
		D_ELEM_MOD:
			return "%s %s%s" % [str(first.get("note", "Modification")), _delta_kind_label(first, "after"), suffix]
		D_META:
			return "Réglages carte"
		D_TILES:
			return "Peinture terrain%s" % suffix
		D_TERRAIN:
			return "Relief%s" % suffix
		D_TERRAIN_MATERIAL:
			return "Peinture du sol%s" % suffix
		D_CARVE:
			return "Creusement 3D%s" % suffix
		D_SCULPT:
			return "Sculpture 3D%s" % suffix
		D_WATER_BODY:
			return "Bassin d'eau%s" % suffix
		D_FOG:
			return "Brouillard"
		D_ORDER:
			return "Ordre des calques"
		_:
			return type

func _delta_kind_label(delta: Dictionary, side: String) -> String:
	var payload = delta.get(side, {})
	if payload is Dictionary:
		return str(KIND_LABELS.get(str(payload.get("kind", "")), "élément")).to_lower()
	return "élément"

func undo() -> bool:
	if _undo_stack.is_empty():
		return false
	var step: Array = _undo_stack.pop_back()
	_restoring = true
	var layers: PackedStringArray = PackedStringArray()
	for i in range(step.size() - 1, -1, -1):
		_apply_delta(step[i], true)
		layers = DirtyLayersScript.union(layers, _delta_layers(step[i], true))
	_restoring = false
	_redo_stack.append(step)
	_prune_selection()
	_set_dirty(true)
	history_changed.emit()
	_notify("undo", layers)
	return true

func redo() -> bool:
	if _redo_stack.is_empty():
		return false
	var step: Array = _redo_stack.pop_back()
	_restoring = true
	var layers: PackedStringArray = PackedStringArray()
	for delta in step:
		_apply_delta(delta, false)
		layers = DirtyLayersScript.union(layers, _delta_layers(delta, false))
	_restoring = false
	_undo_stack.append(step)
	_prune_selection()
	_set_dirty(true)
	history_changed.emit()
	_notify("redo", layers)
	return true

## Couches 3D touchées par une étape d'undo/redo : évite le rebuild complet
## (~1,5–2,4 s) quand on annule un déplacement, une suppression ou un coup de
## pinceau. Un type inconnu retombe sur `all()` (repli sûr).
func _delta_layers(delta: Dictionary, use_before: bool) -> PackedStringArray:
	var type := str(delta.get("type", ""))
	match type:
		D_ELEM_ADD, D_ELEM_DEL:
			var payload = delta.get("before" if use_before else "after", {})
			if payload is Dictionary:
				return DirtyLayersScript.layers_for_kind(str((payload as Dictionary).get("kind", "")))
			return DirtyLayersScript.all()
		D_ELEM_MOD:
			var payload = delta.get("before" if use_before else "after", {})
			if payload is Dictionary:
				return DirtyLayersScript.layers_for_kind(str((payload as Dictionary).get("kind", "")))
			return DirtyLayersScript.all()
		D_META:
			return DirtyLayersScript.all()
		D_TILES:
			return DirtyLayersScript.of("tiles")
		D_TERRAIN, D_CARVE, D_SCULPT:
			# Hauteurs/creusements/sculpture : une passe de terrain suffit.
			return DirtyLayersScript.of("terrain")
		D_TERRAIN_MATERIAL:
			return DirtyLayersScript.of("ground")
		D_WATER_BODY:
			return DirtyLayersScript.of("water")
		D_FOG, D_LIGHT_REVEAL:
			return DirtyLayersScript.of("fog")
		D_ORDER:
			return DirtyLayersScript.all()
		_:
			return DirtyLayersScript.all()

func _apply_delta(delta: Dictionary, use_before: bool) -> void:
	var type := str(delta.get("type", ""))
	match type:
		D_ELEM_ADD:
			if use_before:
				_raw_remove(str(delta.get("id", "")))
			else:
				_raw_insert(delta.get("after", {}).duplicate(true), int(delta.get("index", -1)))
		D_ELEM_DEL:
			if use_before:
				_raw_insert(delta.get("before", {}).duplicate(true), int(delta.get("index", -1)))
			else:
				_raw_remove(str(delta.get("id", "")))
		D_ELEM_MOD:
			var state = delta.get("before" if use_before else "after", {})
			if state is Dictionary and not state.is_empty():
				var id := str(delta.get("id", ""))
				_elements[id] = (state as Dictionary).duplicate(true)
				_shadow[id] = (state as Dictionary).duplicate(true)
		D_META:
			var meta = delta.get("before" if use_before else "after", {})
			if meta is Dictionary:
				for key in (meta as Dictionary).keys():
					map_data[key] = (meta as Dictionary)[key]
		D_TILES:
			var cells = delta.get("before" if use_before else "after", {})
			if cells is Dictionary:
				var tiles: Array = map_data.get("tiles", [])
				for key in (cells as Dictionary).keys():
					var idx := int(key)
					if idx >= 0 and idx < tiles.size():
						tiles[idx] = (cells as Dictionary)[key]
				map_data["tiles"] = tiles
		D_TERRAIN:
			var heights_delta = delta.get("before" if use_before else "after", {})
			if heights_delta is Dictionary:
				var heights: Array = map_data.get("terrainHeights", [])
				for key in (heights_delta as Dictionary).keys():
					var hidx := int(key)
					if hidx >= 0 and hidx < heights.size():
						heights[hidx] = float((heights_delta as Dictionary)[key])
				map_data["terrainHeights"] = heights
		D_TERRAIN_MATERIAL:
			var materials_delta = delta.get("before" if use_before else "after", {})
			if materials_delta is Dictionary:
				var materials: Array = map_data.get("terrainMaterials", [])
				for key in (materials_delta as Dictionary).keys():
					var midx := int(key)
					if midx >= 0 and midx < materials.size():
						materials[midx] = int((materials_delta as Dictionary)[key])
				map_data["terrainMaterials"] = materials
		D_CARVE:
			var carves = delta.get("before" if use_before else "after", [])
			if carves is Array:
				map_data["terrainCarves"] = (carves as Array).duplicate(true)
		D_SCULPT:
			var payload = delta.get("before" if use_before else "after", {})
			if payload is Dictionary:
				var field := _sculpt_support()
				if str(payload.get("mode", "")) == "full":
					field.set_sculpt(payload.get("sculpt", {}))
				else:
					field.sculpt_apply_delta(payload.get("values", {}))
				map_data["terrainSculpt"] = field.get_sculpt()
		D_WATER_BODY:
			var bodies = delta.get("before" if use_before else "after", [])
			if bodies is Array:
				map_data["waterBodies"] = (bodies as Array).duplicate(true)
		D_FOG:
			var fog = delta.get("before" if use_before else "after", [])
			if fog is Array:
				play_defaults["fogRevealed"] = (fog as Array).duplicate()
		D_LIGHT_REVEAL:
			var lit = delta.get("before" if use_before else "after", [])
			if lit is Array:
				play_defaults["lightRevealed"] = (lit as Array).duplicate()
		D_ORDER:
			var order = delta.get("before" if use_before else "after", [])
			if order is Array:
				_order = (order as Array).duplicate()

func _raw_insert(elem: Dictionary, index: int) -> void:
	var id := str(elem.get("id", ""))
	if id.is_empty():
		return
	_elements[id] = elem
	_shadow[id] = elem.duplicate(true)
	if _order.has(id):
		return
	if index >= 0 and index <= _order.size():
		_order.insert(index, id)
	else:
		_order.append(id)

func _raw_remove(id: String) -> void:
	_elements.erase(id)
	_shadow.erase(id)
	_order.erase(id)

func _prune_selection() -> void:
	var before := _selected.size()
	_selected = _selected.filter(func(id): return _elements.has(id))
	if _selected.size() != before:
		selection_changed.emit(_selected.duplicate())

func _commit_all_shadows() -> void:
	for id in _elements:
		_shadow[id] = (_elements[id] as Dictionary).duplicate(true)

func _commit_shadow(id: String) -> void:
	if _elements.has(id):
		_shadow[id] = (_elements[id] as Dictionary).duplicate(true)

## Dernier état « validé » d'un élément (shadow copy façon ItemSnapable).
func _shadow_state(id: String) -> Dictionary:
	if _shadow.has(id):
		return (_shadow[id] as Dictionary).duplicate(true)
	if _elements.has(id):
		return (_elements[id] as Dictionary).duplicate(true)
	return {}

# ===========================================================================
# Mutations
# ===========================================================================

## Calque naturel d'un type d'élément, quand l'appelant n'en impose pas.
static func default_layer_for_kind(kind: String) -> int:
	match kind:
		KIND_OVERLAY:
			return 1
		KIND_PROP, KIND_MESH:
			return 1
		KIND_PLATFORM, KIND_WALL, KIND_LIGHT:
			return 2
		KIND_TOKEN:
			return 4
		KIND_NOTE, KIND_LINK, KIND_AREA:
			return 5
		_:
			return 3

func add_element(elem: Dictionary, kind: String = "", note: String = "") -> String:
	var resolved_kind := kind if not kind.is_empty() else str(elem.get("kind", KIND_TOKEN))
	var normalized := normalize_element(elem, resolved_kind, default_layer_for_kind(resolved_kind))
	normalized["zOrder"] = float(_order.size()) * 0.001
	var id: String = normalized["id"]
	_elements[id] = normalized
	_order.append(id)
	_shadow[id] = normalized.duplicate(true)
	_push_delta({
		"type": D_ELEM_ADD,
		"id": id,
		"index": _order.size() - 1,
		"after": normalized.duplicate(true),
		"note": note,
	})
	_notify("add", DirtyLayersScript.layers_for_kind(resolved_kind))
	return id

func remove_element(id: String) -> void:
	if not _elements.has(id):
		return
	var index := _order.find(id)
	var before: Dictionary = (_elements[id] as Dictionary).duplicate(true)
	var was_light := str(before.get("kind", "")) == KIND_LIGHT
	_unlink_all(id)
	begin_transaction()
	_raw_remove(id)
	_push_delta({"type": D_ELEM_DEL, "id": id, "index": index, "before": before})
	# Un chemin possède son creux : l'effacer remet le terrain comme avant.
	_restore_terrain_for_element(before)
	commit_transaction()
	_selected.erase(id)
	selection_changed.emit(_selected.duplicate())
	_notify("remove", DirtyLayersScript.layers_for_kind(str(before.get("kind", ""))))
	# Hors transaction batch : recalculer le halo (pas d'ancien éclairage fantôme).
	if was_light and _transaction_depth <= 0:
		rebuild_light_reveal_from_lights("Suppression lumière")

## Remet le terrain à son état d'avant la pose d'un élément qui a creusé le sol
## (chemin, dallage…) — l'inverse de `carve_path`, poussé comme delta annulable.
func _restore_terrain_for_element(elem: Dictionary) -> void:
	var restore: Dictionary = elem.get("terrain_restore", {})
	if not restore is Dictionary or restore.is_empty():
		return
	var heights: Array = map_data.get("terrainHeights", [])
	var before: Dictionary = {}
	var after: Dictionary = {}
	for key in restore.keys():
		var idx := int(key)
		if idx < 0 or idx >= heights.size():
			continue
		var original := float(restore[key])
		var current := float(heights[idx])
		if absf(current - original) < 0.0005:
			continue
		before[key] = current
		after[key] = original
		heights[idx] = original
	if after.is_empty():
		return
	map_data["terrainHeights"] = heights
	_push_delta({"type": D_TERRAIN, "before": before, "after": after, "note": "Effacer chemin"})
	_notify("terrain", DirtyLayersScript.of("terrain"))

func remove_elements(ids: Array) -> void:
	if ids.is_empty():
		return
	var had_light := false
	for id_variant in ids:
		var id := str(id_variant)
		if _elements.has(id) and str((_elements[id] as Dictionary).get("kind", "")) == KIND_LIGHT:
			had_light = true
			break
	begin_transaction()
	# Une seule synchro 3D pour toute la suppression (sinon un sync ciblé par
	# élément + un rebuild complet en fin de fonction).
	_begin_notify_batch()
	for id in ids.duplicate():
		remove_element(str(id))
	_end_notify_batch("remove")
	commit_transaction()
	if had_light:
		rebuild_light_reveal_from_lights("Suppression lumière")

## Applique des modifications à un élément et enregistre le delta.
func modify_element(id: String, mutations: Dictionary, note: String = "Modification") -> void:
	if not _elements.has(id):
		return
	var before: Dictionary = _shadow_state(id)
	var elem: Dictionary = _elements[id]
	if str(elem.get("asset", "")) == BridgeMesh.ASSET and (mutations.has("x") or mutations.has("y")) \
			and not mutations.has("start") and not mutations.has("end"):
		BridgeMesh.move_entry(elem, float(mutations.get("x", elem.get("x", 0.0))),
			float(mutations.get("y", elem.get("y", 0.0))))
	for key in mutations.keys():
		if key == "display" and mutations[key] is Dictionary:
			var display: Dictionary = (elem.get("display", {}) as Dictionary).duplicate(true)
			display.merge(mutations[key], true)
			elem["display"] = display
		else:
			elem[key] = mutations[key]
	_elements[id] = elem
	if _states_equal(before, elem):
		return  # Aucun changement réel : pas de delta parasite dans l'historique.
	_commit_shadow(id)
	_push_delta({
		"type": D_ELEM_MOD,
		"id": id,
		"before": before,
		"after": elem.duplicate(true),
		"note": note,
	})
	_notify("modify", DirtyLayersScript.layers_for_kind(str(elem.get("kind", ""))))

## Modifie sans historique (drag en cours). `commit_live_edit` clôt l'action.
func set_live_position(id: String, gx: float, gy: float) -> void:
	if not _elements.has(id):
		return
	var elem: Dictionary = _elements[id]
	BridgeMesh.move_entry(elem, gx, gy)
	_elements[id] = elem

## Mutations live (taille / rotation d'un décor pendant les poignées).
func set_live_fields(id: String, fields: Dictionary) -> void:
	if not _elements.has(id) or fields.is_empty():
		return
	var elem: Dictionary = _elements[id]
	for key in fields.keys():
		if key == "display" and fields[key] is Dictionary:
			var display: Dictionary = (elem.get("display", {}) as Dictionary).duplicate(true)
			display.merge(fields[key], true)
			elem["display"] = display
		else:
			elem[key] = fields[key]
	_elements[id] = elem

func commit_live_edit(ids: Array, note: String = "Déplacement") -> void:
	if ids.is_empty():
		return
	var layers: PackedStringArray = PackedStringArray()
	begin_transaction()
	for id_variant in ids:
		var id := str(id_variant)
		if not _elements.has(id):
			continue
		var before: Dictionary = _shadow_state(id)
		var after: Dictionary = (_elements[id] as Dictionary).duplicate(true)
		if _states_equal(before, after):
			continue
		_commit_shadow(id)
		_push_delta({"type": D_ELEM_MOD, "id": id, "before": before, "after": after, "note": note})
		layers = DirtyLayersScript.union(layers,
			DirtyLayersScript.layers_for_kind(str(after.get("kind", ""))))
	commit_transaction()
	if layers.is_empty():
		# Drag sans changement réel (relâché sur place, retour au point de
		# départ, poignée lâchée sans déplacement) : aucune couche 3D n'a
		# bougé, les nœuds sont déjà à jour. Déclarer `all()` ici déclenchait
		# un rebuild complet inutile (~1,9 s sur une carte HD).
		_notify("commit", PackedStringArray())
	else:
		_notify("commit", layers)

func revert_live_edit(ids: Array) -> void:
	var layers: PackedStringArray = PackedStringArray()
	for id_variant in ids:
		var id := str(id_variant)
		if _shadow.has(id):
			_elements[id] = (_shadow[id] as Dictionary).duplicate(true)
			layers = DirtyLayersScript.union(layers,
				DirtyLayersScript.layers_for_kind(str((_shadow[id] as Dictionary).get("kind", ""))))
	_notify("revert", layers if not layers.is_empty() else DirtyLayersScript.all())

static func _states_equal(a: Dictionary, b: Dictionary) -> bool:
	return JSON.stringify(a) == JSON.stringify(b)

func modify_selection(mutations: Dictionary, note: String = "Modification") -> void:
	if _selected.is_empty():
		return
	begin_transaction()
	# Une seule synchro 3D pour toute la multi-sélection (sinon un rebuild
	# ciblé par élément : ~45 ms × N sur une carte HD).
	_begin_notify_batch()
	for id in _selected.duplicate():
		modify_element(str(id), mutations, note)
	_end_notify_batch("modify")
	commit_transaction()

func move_elements_by(ids: Array, dx: float, dy: float, note: String = "Déplacement") -> void:
	if ids.is_empty():
		return
	begin_transaction()
	_begin_notify_batch()
	for id_variant in ids:
		var id := str(id_variant)
		var elem: Dictionary = _elements.get(id, {})
		if elem.is_empty() or not is_element_selectable(elem):
			continue
		modify_element(id, {"x": float(elem.get("x", 0.0)) + dx, "y": float(elem.get("y", 0.0)) + dy}, note)
	_end_notify_batch("modify")
	commit_transaction()

## Identifiants de la sélection qui peuvent encore être déplacés.
func movable_selection_ids() -> Array:
	var out: Array = []
	for id_variant in _selected:
		var id := str(id_variant)
		var elem: Dictionary = _elements.get(id, {})
		if elem.is_empty():
			continue
		if is_element_selectable(elem):
			out.append(id)
	return out

# --- Métadonnées ------------------------------------------------------------

func set_meta_values(values: Dictionary, note: String = "Réglages") -> void:
	var before: Dictionary = {}
	var after: Dictionary = {}
	var touched := false
	var layers: PackedStringArray = PackedStringArray()
	for key in values.keys():
		var old_value = map_data.get(key)
		if typeof(old_value) == typeof(values[key]) and JSON.stringify(old_value) == JSON.stringify(values[key]):
			continue
		before[key] = old_value.duplicate(true) if old_value is Dictionary or old_value is Array else old_value
		after[key] = values[key]
		map_data[key] = values[key]
		layers = DirtyLayersScript.union(layers, _meta_layers(str(key), old_value, values[key]))
		touched = true
	if not touched:
		return
	_push_delta({"type": D_META, "before": before, "after": after, "note": note})
	_notify("meta", layers)

## Couches 3D réellement touchées par un réglage de carte (`meta`).
##
## La plupart des réglages (style de rendu, ambiance, lumière, dimensions…)
## imposent un rebuild complet. Mais certains ne touchent qu'une couche, ou
## aucune : les déclarer évite un `configure()` complet de ~1,5–2,4 s à chaque
## clic de réglage. Tout réglage inconnu reste `all()` (repli sûr).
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

## Applique un réglage sans historique (aperçu live d'un slider).
func set_meta_live(key: String, value: Variant) -> void:
	map_data[key] = value
	_notify("meta_live", DirtyLayersScript.all())

# --- Terrain ----------------------------------------------------------------

func paint_tiles(cells: Dictionary) -> void:
	if cells.is_empty():
		return
	var tiles: Array = map_data.get("tiles", [])
	var before: Dictionary = {}
	var after: Dictionary = {}
	for key in cells.keys():
		var idx := int(key)
		if idx < 0 or idx >= tiles.size():
			continue
		var new_value := str(cells[key])
		if str(tiles[idx]) == new_value:
			continue
		before[str(idx)] = tiles[idx]
		after[str(idx)] = new_value
		tiles[idx] = new_value
	if after.is_empty():
		return
	map_data["tiles"] = tiles
	_push_delta({"type": D_TILES, "before": before, "after": after})
	_notify("tiles", DirtyLayersScript.of("tiles"))

func get_tile_at(cx: int, cy: int) -> String:
	var w: int = int(map_data.get("width", 16))
	var h: int = int(map_data.get("height", 12))
	if cx < 0 or cy < 0 or cx >= w or cy >= h:
		return ""
	var tiles: Array = map_data.get("tiles", [])
	var idx := cy * w + cx
	if idx < 0 or idx >= tiles.size():
		return ""
	return str(tiles[idx])

# --- Relief / hauteurs de terrain -------------------------------------------

## Taille de la grille de relief (mêmes dimensions que la carte).
func terrain_size() -> Vector2i:
	return Vector2i(int(map_data.get("width", 16)), int(map_data.get("height", 12)))

## Tableau plat des hauteurs (une par case, en cases), toujours dimensionné.
func _terrain_buffer() -> Array:
	var size := terrain_size()
	var expected: int = size.x * size.y
	var heights: Array = map_data.get("terrainHeights", [])
	if typeof(heights) != TYPE_ARRAY:
		heights = []
	if heights.size() != expected:
		var resized: Array = []
		resized.resize(expected)
		resized.fill(0.0)
		for i in range(mini(heights.size(), expected)):
			resized[i] = float(heights[i])
		heights = resized
		map_data["terrainHeights"] = heights
	return heights

func terrain_heights() -> Array:
	return _terrain_buffer().duplicate()

func has_terrain_relief() -> bool:
	for value in _terrain_buffer():
		if absf(float(value)) > 0.001:
			return true
	return false

## Hauteur d'une case (0 hors carte / sans relief), en cases.
func terrain_height(cx: int, cy: int) -> float:
	var size := terrain_size()
	if cx < 0 or cy < 0 or cx >= size.x or cy >= size.y:
		return 0.0
	var heights := _terrain_buffer()
	var idx: int = cy * size.x + cx
	return float(heights[idx]) if idx < heights.size() else 0.0

## Applique une hauteur à une case (delta annulable).
func set_terrain_height(cx: int, cy: int, value: float, note: String = "Relief") -> void:
	var size := terrain_size()
	if cx < 0 or cy < 0 or cx >= size.x or cy >= size.y:
		return
	var heights := _terrain_buffer()
	var idx: int = cy * size.x + cx
	var clamped := clampf(value, -2.0, 12.0)
	if is_equal_approx(float(heights[idx]), clamped):
		return
	_push_delta({
		"type": D_TERRAIN,
		"before": {str(idx): heights[idx]},
		"after": {str(idx): clamped},
		"note": note,
	})
	heights[idx] = clamped
	map_data["terrainHeights"] = heights
	_notify("terrain", DirtyLayersScript.of("terrain"))

## Applique un profil de relief calculé avant la modification du terrain.
func apply_terrain_heights(targets: Dictionary, note: String) -> void:
	var heights := _terrain_buffer()
	var before: Dictionary = {}
	var after: Dictionary = {}
	for key in targets:
		var idx := int(key)
		var current := float(heights[idx])
		var next := clampf(float(targets[key]), -2.0, 12.0)
		if absf(next - current) < 0.001:
			continue
		before[str(idx)] = current
		after[str(idx)] = next
		heights[idx] = next
	if after.is_empty():
		return
	_push_delta({"type": D_TERRAIN, "before": before, "after": after, "note": note})
	_notify("terrain", DirtyLayersScript.of("terrain"))

## Pinceau de relief : monte, baisse, aplatit ou lisse les hauteurs autour d'un point.
## `mode` ∈ {raise, lower, flatten, smooth}. Une seule étape d'undo par appel :
## l'éditeur regroupe un trait complet dans une transaction.
func paint_terrain_brush(center: Vector2, radius: float, strength: float,
		mode: String = "raise", note: String = "Relief") -> void:
	var size := terrain_size()
	var heights := _terrain_buffer()
	var r := maxf(0.5, radius)
	var min_x := maxi(0, int(floor(center.x - r)))
	var max_x := mini(size.x - 1, int(ceil(center.x + r)))
	var min_y := maxi(0, int(floor(center.y - r)))
	var max_y := mini(size.y - 1, int(ceil(center.y + r)))
	if min_x > max_x or min_y > max_y:
		return
	var target := terrain_height(int(round(center.x)), int(round(center.y)))
	var before: Dictionary = {}
	var after: Dictionary = {}
	for cy in range(min_y, max_y + 1):
		for cx in range(min_x, max_x + 1):
			# Coordonnées grille centrées case : la case (cx,cy) est au point (cx,cy).
			var d := Vector2(cx, cy).distance_to(center)
			if d > r:
				continue
			var mask := clampf(1.0 - d / r, 0.0, 1.0)
			mask = mask * mask  # bord doux
			var idx: int = cy * size.x + cx
			var current := float(heights[idx])
			var next := current
			match mode:
				"lower":
					next = current - strength * mask
				"flatten":
					next = lerp(current, target, clampf(mask * 0.65, 0.0, 1.0))
				"smooth":
					next = lerp(current, _terrain_neighbor_average(heights, size, cx, cy), clampf(mask * 0.7, 0.0, 1.0))
				_:
					next = current + strength * mask
			next = clampf(next, -2.0, 12.0)
			if absf(next - current) < 0.001:
				continue
			before[str(idx)] = current
			after[str(idx)] = next
			heights[idx] = next
	if after.is_empty():
		return
	map_data["terrainHeights"] = heights
	_push_delta({"type": D_TERRAIN, "before": before, "after": after, "note": note})
	_notify("terrain", DirtyLayersScript.of("terrain"))

## Creuse légèrement le terrain sous un chemin et adoucit les bords.
## Une seule étape d'undo ; le chemin est ensuite posé sur ces nouvelles hauteurs.
## Renvoie le dictionnaire `before` (index de case → hauteur d'origine) pour que
## l'élément chemin puisse, à l'effacement, remettre le terrain comme avant.
func carve_path(points: Array, width: float, depth: float = 0.055,
		note: String = "Chemin") -> Dictionary:
	if points.size() < 2:
		return {}
	var size := terrain_size()
	var heights := _terrain_buffer()
	var half := maxf(0.3, width * 0.5)
	var feather := clampf(width * 0.28, 0.2, 0.8)
	var d := clampf(depth, 0.0, 0.25)
	if d <= 0.0:
		return {}
	var min_x := size.x
	var max_x := 0
	var min_y := size.y
	var max_y := 0
	for p_variant in points:
		var p: Vector2 = p_variant
		min_x = mini(min_x, int(floor(p.x - half - feather)))
		max_x = maxi(max_x, int(ceil(p.x + half + feather)))
		min_y = mini(min_y, int(floor(p.y - half - feather)))
		max_y = maxi(max_y, int(ceil(p.y + half + feather)))
	min_x = maxi(0, min_x)
	min_y = maxi(0, min_y)
	max_x = mini(size.x - 1, max_x)
	max_y = mini(size.y - 1, max_y)
	var before: Dictionary = {}
	var after: Dictionary = {}
	for cy in range(min_y, max_y + 1):
		for cx in range(min_x, max_x + 1):
			var p := Vector2(cx, cy)
			var dist := _distance_to_polyline(p, points)
			if dist > half + feather:
				continue
			var falloff := 1.0
			if dist > half:
				falloff = 1.0 - smoothstep(0.0, feather, dist - half)
			var idx: int = cy * size.x + cx
			var current := float(heights[idx])
			var next := clampf(current - d * falloff, -2.0, 12.0)
			if absf(next - current) < 0.0005:
				continue
			before[str(idx)] = current
			after[str(idx)] = next
			heights[idx] = next
	if after.is_empty():
		return before
	map_data["terrainHeights"] = heights
	_push_delta({"type": D_TERRAIN, "before": before, "after": after, "note": note})
	_notify("terrain", DirtyLayersScript.of("terrain"))
	return before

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

## Peint une matière de chemin avec bords irréguliers et transition douce.
## Le tracé est un « splat » de terrain, pas un ruban posé dessus : il suit donc
## parfaitement pentes, creux et falaises.
func paint_path_material(points: Array, width: float, material: int,
		seed: int = 1, note: String = "Chemin") -> void:
	if points.size() < 2:
		return
	var size := terrain_size()
	var materials := _material_buffer()
	var half := maxf(0.3, width * 0.5)
	var feather := clampf(width * 0.45, 0.3, 1.2)
	var min_x := size.x
	var max_x := 0
	var min_y := size.y
	var max_y := 0
	for p_variant in points:
		var p: Vector2 = p_variant
		min_x = mini(min_x, int(floor(p.x - half - feather)))
		max_x = maxi(max_x, int(ceil(p.x + half + feather)))
		min_y = mini(min_y, int(floor(p.y - half - feather)))
		max_y = maxi(max_y, int(ceil(p.y + half + feather)))
	min_x = maxi(0, min_x)
	min_y = maxi(0, min_y)
	max_x = mini(size.x - 1, max_x)
	max_y = mini(size.y - 1, max_y)
	var before: Dictionary = {}
	var after: Dictionary = {}
	var target := clampi(material, MATERIAL_GRASS, MATERIAL_SAND)
	for cy in range(min_y, max_y + 1):
		for cx in range(min_x, max_x + 1):
			var p := Vector2(cx, cy)
			var dist := _distance_to_polyline(p, points)
			var wobble := 1.0 + 0.13 * sin(float(cx) * 1.7 + float(cy) * 0.9 + float(seed) * 0.37)
			var half_var := half * wobble
			if dist > half_var + feather:
				continue
			var edge := 1.0
			if dist > half_var:
				edge = 1.0 - smoothstep(0.0, feather, dist - half_var)
			# Bords déchiquetés : certaines cases de bordure restent herbe.
			var hash_noise := sin(float(cx) * 12.9898 + float(cy) * 78.233 + float(seed)) * 43758.5453
			hash_noise = hash_noise - floor(hash_noise)
			if edge < 0.55 and hash_noise > 0.55:
				continue
			var idx: int = cy * size.x + cx
			if int(materials[idx]) == target:
				continue
			before[str(idx)] = materials[idx]
			after[str(idx)] = target
			materials[idx] = target
	if after.is_empty():
		return
	map_data["terrainMaterials"] = materials
	_push_delta({"type": D_TERRAIN, "before": before, "after": after, "note": note})
	_notify("terrain", DirtyLayersScript.of("terrain"))
## lissage). Les points sont en cases, déjà lissés/ré-échantillonnés par
## l'éditeur. Le relief est modifié dans une seule étape d'undo.
func paint_terrain_spline(points: Array, width: float, strength: float,
		mode: String = "ridge", note: String = "Relief (tracé)") -> void:
	if points.size() < 2:
		return
	var size := terrain_size()
	var heights := _terrain_buffer()
	var w := maxf(0.5, width)
	var min_x := size.x - 1
	var max_x := 0
	var min_y := size.y - 1
	var max_y := 0
	for p_variant in points:
		var p: Vector2 = p_variant
		min_x = mini(min_x, int(floor(p.x - w)))
		max_x = maxi(max_x, int(ceil(p.x + w)))
		min_y = mini(min_y, int(floor(p.y - w)))
		max_y = maxi(max_y, int(ceil(p.y + w)))
	min_x = maxi(0, min_x)
	max_x = mini(size.x - 1, max_x)
	min_y = maxi(0, min_y)
	max_y = mini(size.y - 1, max_y)
	if min_x > max_x or min_y > max_y:
		return
	var target := 0.0
	for p_variant in points:
		var p: Vector2 = p_variant
		target += terrain_height(int(round(p.x)), int(round(p.y)))
	target /= float(points.size())
	var before: Dictionary = {}
	var after: Dictionary = {}
	for cy in range(min_y, max_y + 1):
		for cx in range(min_x, max_x + 1):
			var best := INF
			for i in range(points.size() - 1):
				var a: Vector2 = points[i]
				var b: Vector2 = points[i + 1]
				best = minf(best, _distance_point_segment(Vector2(cx, cy), a, b))
			if best > w:
				continue
			var mask := pow(clampf(1.0 - best / w, 0.0, 1.0), 2.0)
			var idx: int = cy * size.x + cx
			var current := float(heights[idx])
			var next := current
			match mode:
				"valley":
					next = current - strength * mask
				"flatten":
					next = lerpf(current, target, clampf(mask * 0.7, 0.0, 1.0))
				"smooth":
					next = lerpf(current, _terrain_neighbor_average(heights, size, cx, cy), clampf(mask * 0.75, 0.0, 1.0))
				_:
					next = current + strength * mask
			next = clampf(next, -2.0, 12.0)
			if absf(next - current) < 0.001:
				continue
			before[str(idx)] = current
			after[str(idx)] = next
			heights[idx] = next
	if after.is_empty():
		return
	map_data["terrainHeights"] = heights
	_push_delta({"type": D_TERRAIN, "before": before, "after": after, "note": note})
	_notify("terrain", DirtyLayersScript.of("terrain"))

static func _distance_point_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq < 0.000001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)

## Aplatit une emprise rectangulaire à une hauteur cible (une seule étape
## d'undo). Utilisé sous les pièces/maisons pour éviter un sol en pente.
func flatten_terrain_rect(rect: Rect2, target: float, note: String = "Emprise aplatie") -> void:
	var size := terrain_size()
	var heights := _terrain_buffer()
	var min_x := maxi(0, int(floor(rect.position.x)))
	var max_x := mini(size.x - 1, int(ceil(rect.end.x)) - 1)
	var min_y := maxi(0, int(floor(rect.position.y)))
	var max_y := mini(size.y - 1, int(ceil(rect.end.y)) - 1)
	if min_x > max_x or min_y > max_y:
		return
	var clamped := clampf(target, -2.0, 12.0)
	var before: Dictionary = {}
	var after: Dictionary = {}
	for cy in range(min_y, max_y + 1):
		for cx in range(min_x, max_x + 1):
			var idx: int = cy * size.x + cx
			var current := float(heights[idx])
			if absf(current - clamped) < 0.001:
				continue
			before[str(idx)] = current
			after[str(idx)] = clamped
			heights[idx] = clamped
	if after.is_empty():
		return
	map_data["terrainHeights"] = heights
	_push_delta({"type": D_TERRAIN, "before": before, "after": after, "note": note})
	_notify("terrain", DirtyLayersScript.of("terrain"))

## Nivelle tout le relief à zéro (une seule étape d'undo).
func clear_all_terrain(note: String = "Nivellement") -> void:
	var heights := _terrain_buffer()
	var before: Dictionary = {}
	var after: Dictionary = {}
	for i in range(heights.size()):
		var current := float(heights[i])
		if absf(current) < 0.001:
			continue
		before[str(i)] = current
		after[str(i)] = 0.0
		heights[i] = 0.0
	if after.is_empty():
		return
	map_data["terrainHeights"] = heights
	_push_delta({"type": D_TERRAIN, "before": before, "after": after, "note": note})
	_notify("terrain", DirtyLayersScript.of("terrain"))

# --- Creusements volumétriques (Voie B : trous / grottes / tunnels) --------
## Primitives SDF éditables stockées dans `map_data["terrainCarves"]` :
## `op = "subtract"` creuse (trou, grotte, tunnel), `op = "union"` remblaye.
## Coordonnées en cases (même repère que `terrainHeights`).

## Liste normalisée des primitives de creusement (forme JSON-sûre).
func terrain_carves() -> Array:
	var raw = map_data.get("terrainCarves", [])
	if typeof(raw) != TYPE_ARRAY:
		raw = []
		map_data["terrainCarves"] = raw
	return TerrainCarveField.to_json_carves(TerrainCarveField.normalize_carves(raw))

## Ajoute une primitive de creusement (entrée brute, normalisée en interne :
## sphere/capsule/box, `op` subtract|union). Une seule étape d'undo par appel ;
## l'éditeur regroupe un trait complet dans une transaction. Renvoie l'id.
func add_carve(entry: Dictionary, note: String = "Creusement 3D") -> String:
	var carve := TerrainCarveField.to_json_carve(TerrainCarveField.normalize_carve(entry))
	var before := TerrainCarveField.to_json_carves(terrain_carves())
	var after := before.duplicate(true)
	after.append(carve)
	map_data["terrainCarves"] = after
	_push_delta({"type": D_CARVE, "before": before, "after": after, "note": note})
	_notify("terrain", DirtyLayersScript.of("terrain"))
	return str(carve.get("id", ""))

## Retire toutes les primitives de creusement (une seule étape d'undo).
func clear_carves(note: String = "Creusement effacé") -> void:
	var before := TerrainCarveField.to_json_carves(terrain_carves())
	if before.is_empty():
		return
	map_data["terrainCarves"] = []
	_push_delta({"type": D_CARVE, "before": before, "after": [], "note": note})
	_notify("terrain", DirtyLayersScript.of("terrain"))

# --- Sculpture volumétrique (déplacement lissé, façon argile) ----------------
## Les brosses sculptent une grille de **déplacement** `G` (ajout/retrait lissé,
## accumulatif) — le vrai terraforming. `map_data["terrainSculpt"]` en est la
## forme JSON (chunks quantifiés) ; un `TerrainCarveField` sert de support de
## calcul éditable entre deux sérialisations.

var _sculpt_field: TerrainCarveField = null

func _sculpt_support() -> TerrainCarveField:
	var size := terrain_size()
	if _sculpt_field == null or _sculpt_field.size() != size:
		_sculpt_field = TerrainCarveField.new(
			_terrain_buffer(), size.x, size.y, [], map_data.get("terrainSculpt", {}))
	return _sculpt_field

## Tampon de sculpture (brosse « argile ») : `strength` > 0 ajoute de la terre
## (butte, talus), < 0 en retire (fosse, tranchée). Noyau doux — la surface se
## déforme en continu, sans « boules ». `kernel` : 0 = rond (Draw),
## 1 = plateau (Clay), 2 = rectangle orienté (Clay Strips). `falloff` : courbe
## du noyau (0 = doux, 1 = sphère, 2 = racine, 3 = net, 4 = linéaire,
## 5 = constant). `smooth_after` : auto-lissage léger, même undo. Un pas d'undo.
func sculpt_stamp(center: Vector3, radius: float, strength: float,
		note: String = "Sculpture 3D", kernel: int = 0,
		angle: float = 0.0, falloff: int = 0,
		smooth_after: float = 0.0) -> void:
	var field := _sculpt_support()
	var delta: Array = field.sculpt_stamp(center, radius, strength, kernel,
		angle, falloff, smooth_after)
	if delta.is_empty():
		return
	map_data["terrainSculpt"] = field.get_sculpt()
	_push_delta({
		"type": D_SCULPT,
		"before": {"mode": "voxels", "values": delta[0]},
		"after": {"mode": "voxels", "values": delta[1]},
		"note": note,
	})
	_notify("terrain", DirtyLayersScript.of("terrain"))

## Lissage local du relief sculpté (brosse « Lisser »). Une étape d'undo.
func sculpt_smooth(center: Vector3, radius: float,
		note: String = "Sculpture lissée") -> void:
	var field := _sculpt_support()
	var delta: Array = field.sculpt_smooth(center, radius)
	if delta.is_empty():
		return
	map_data["terrainSculpt"] = field.get_sculpt()
	_push_delta({
		"type": D_SCULPT,
		"before": {"mode": "voxels", "values": delta[0]},
		"after": {"mode": "voxels", "values": delta[1]},
		"note": note,
	})
	_notify("terrain", DirtyLayersScript.of("terrain"))

## Aplatit vers `target_y` dans la boule (brosse « Aplatir » façon Blender /
## Planet Zoo) : plateaux, terrasses, plages. Une étape d'undo par appel.
func sculpt_flatten(center: Vector3, radius: float, target_y: float,
		strength: float = 0.6, note: String = "Sculpture aplanie") -> void:
	var field := _sculpt_support()
	# Les hauteurs de base peuvent avoir bougé (relief classique) : on les
	# rafraîchit pour que la cible d'aplat soit juste.
	field.update_heights(_terrain_buffer())
	var delta: Array = field.sculpt_flatten(center, radius, target_y, strength)
	if delta.is_empty():
		return
	map_data["terrainSculpt"] = field.get_sculpt()
	_push_delta({
		"type": D_SCULPT,
		"before": {"mode": "voxels", "values": delta[0]},
		"after": {"mode": "voxels", "values": delta[1]},
		"note": note,
	})
	_notify("terrain", DirtyLayersScript.of("terrain"))

## Efface toute la sculpture (une seule étape d'undo).
func clear_sculpt(note: String = "Sculpture effacée") -> void:
	var field := _sculpt_support()
	if not field.has_sculpt():
		return
	var before: Dictionary = field.get_sculpt()
	map_data["terrainSculpt"] = {}
	_sculpt_field = null
	_push_delta({
		"type": D_SCULPT,
		"before": {"mode": "full", "sculpt": before},
		"after": {"mode": "full", "sculpt": {}},
		"note": note,
	})
	_notify("terrain", DirtyLayersScript.of("terrain"))

# --- Brosses de sculpture « façon Blender » --------------------------------
## Scrape/Raboter, Fill/Remplir, Pinch/Crête, Layer/Couche, Clay Strips —
## même contrat : un tampon = une étape d'undo.

## Raboter (Scrape) : n'abaisse que les points hauts vers `target_y`.
func sculpt_scrape(center: Vector3, radius: float, target_y: float,
		strength: float = 0.6, note: String = "Sculpture rabotée") -> void:
	var field := _sculpt_support()
	field.update_heights(_terrain_buffer())
	_push_sculpt_delta(field, field.sculpt_scrape(center, radius, target_y, strength), note)

## Remplir (Fill) : ne relève que les creux vers `target_y`.
func sculpt_fill(center: Vector3, radius: float, target_y: float,
		strength: float = 0.6, note: String = "Sculpture remplie") -> void:
	var field := _sculpt_support()
	field.update_heights(_terrain_buffer())
	_push_sculpt_delta(field, field.sculpt_fill(center, radius, target_y, strength), note)

## Pincer / Crête (Pinch) : attire la surface vers la hauteur du point central.
func sculpt_pinch(center: Vector3, radius: float,
		strength: float = 0.6, note: String = "Sculpture pincée") -> void:
	var field := _sculpt_support()
	field.update_heights(_terrain_buffer())
	_push_sculpt_delta(field, field.sculpt_pinch(center, radius, strength), note)

## Couche (Layer) : monte/descend jusqu'à la cible, jamais au-delà.
func sculpt_layer(center: Vector3, radius: float, target_y: float,
		strength: float = 0.6, note: String = "Sculpture en couches") -> void:
	var field := _sculpt_support()
	field.update_heights(_terrain_buffer())
	_push_sculpt_delta(field, field.sculpt_layer(center, radius, target_y, strength), note)

## Bandes d'argile (Clay Strips) : ajout à noyau rectangulaire orienté.
func sculpt_clay_strips(center: Vector3, radius: float, strength: float,
		angle: float = 0.0, note: String = "Bandes d'argile") -> void:
	var field := _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_clay_strips(center, radius, strength, angle), note)

# --- Brosses de déformation (Grab, Snake Hook, Thumb, Élastique…) -----------

## Attraper (Grab) : la matière suit le déplacement `disp` (le geste de souris).
func sculpt_grab(center: Vector3, radius: float, disp: Vector3,
		note: String = "Sculpture attrapée") -> void:
	var field := _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_warp(center, radius, disp, 0), note)

## Serpent (Snake Hook) : tire la matière le long du segment [anchor → centre].
func sculpt_snake(center: Vector3, radius: float, disp: Vector3,
		anchor: Vector3, note: String = "Sculpture serpent") -> void:
	var field := _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_snake(center, radius, disp, anchor), note)

## Pouce (Thumb) : pousse la matière dans la direction du geste.
func sculpt_thumb(center: Vector3, radius: float, disp: Vector3,
		note: String = "Sculpture pouce") -> void:
	var field := _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_warp(center, radius, disp, 0), note)

## Déformation élastique : tire avec un dégradé large (le centre suit davantage).
func sculpt_elastic(center: Vector3, radius: float, disp: Vector3,
		note: String = "Sculpture élastique") -> void:
	var field := _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_warp(center, radius, disp, 2), note)

## Gonfler / Dégonfler (Inflate / Deflate) : dilatation horizontale.
func sculpt_inflate(center: Vector3, radius: float, strength: float,
		note: String = "Sculpture gonflée") -> void:
	var field := _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_inflate(center, radius, strength), note)

## Boule (Blob) : dilatation 3D du volume.
func sculpt_blob(center: Vector3, radius: float, strength: float,
		note: String = "Sculpture boule") -> void:
	var field := _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_blob(center, radius, strength), note)

# --- Dernière famille : Bords, Simplifier, Pivoter, Drapé -------------------

## Dessin net (Draw Sharp) : dépôt à noyau étroit — traits fins, détails.
func sculpt_draw_sharp(center: Vector3, radius: float, strength: float,
		note: String = "Dessin net") -> void:
	var field := _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_stamp(center, radius, strength, 3), note)

## Bords (Boundary) : lissage latéral — assouplit pourtours et parois.
func sculpt_boundary(center: Vector3, radius: float,
		note: String = "Bords lissés") -> void:
	var field := _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_boundary(center, radius), note)

## Simplifier (Simplify) : réduit le détail du relief sculpté.
func sculpt_simplify(center: Vector3, radius: float,
		note: String = "Sculpture simplifiée") -> void:
	var field := _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_simplify(center, radius), note)

## Pivoter (équivalent terrain de Pose) : rotation de la matière autour de
## l'axe vertical du curseur.
func sculpt_pose(center: Vector3, radius: float, angle: float,
		note: String = "Sculpture pivotée") -> void:
	var field := _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_pose(center, radius, angle), note)

## Drapé (équivalent terrain de Cloth) : la matière s'affaisse vers les creux.
func sculpt_cloth(center: Vector3, radius: float, strength: float,
		note: String = "Sculpture drapée") -> void:
	var field := _sculpt_support()
	_push_sculpt_delta(field, field.sculpt_cloth(center, radius, strength), note)

## Pousse un delta de champ de sculpture (stockage JSON + undo).
func _push_sculpt_delta(field, delta: Array, note: String) -> void:
	if delta.is_empty():
		return
	map_data["terrainSculpt"] = field.get_sculpt()
	_push_delta({
		"type": D_SCULPT,
		"before": {"mode": "voxels", "values": delta[0]},
		"after": {"mode": "voxels", "values": delta[1]},
		"note": note,
	})
	_notify("terrain", DirtyLayersScript.of("terrain"))

# --- Bassins d'eau (lacs, mares, rivières, cascades) ------------------------
## Chaque bassin porte son propre niveau : lac/mares = `area` (polygone de
## cases) rempli jusqu'à `level` — l'eau suit les creux sculptés ; rivière =
## `path` ([[x, niveau, z], ...]) avec `width` et un sens d'écoulement déduit
## du tracé (les dénivelés deviennent des cascades).

## Liste des bassins (forme JSON-sûre).
func water_bodies() -> Array:
	var raw = map_data.get("waterBodies", [])
	if typeof(raw) != TYPE_ARRAY:
		raw = []
		map_data["waterBodies"] = raw
	return (raw as Array).duplicate(true)

## Ajoute un bassin d'eau. Renvoie son id.
func add_water_body(body: Dictionary, note: String = "Bassin d'eau") -> String:
	var before := water_bodies()
	var entry := body.duplicate(true)
	if str(entry.get("id", "")).strip_edges().is_empty():
		entry["id"] = "eau_%d_%d" % [Time.get_ticks_usec(), randi() % 100000]
	var after := before.duplicate(true)
	after.append(entry)
	map_data["waterBodies"] = after
	_push_delta({"type": D_WATER_BODY, "before": before, "after": after, "note": note})
	_notify("water_body", DirtyLayersScript.of("water"))
	return str(entry["id"])

## Applique un correctif à un bassin existant (niveau, largeur, vitesse…).
func update_water_body(body_id: String, patch: Dictionary,
		note: String = "Bassin modifié") -> void:
	var before := water_bodies()
	var after: Array = []
	var found := false
	for entry in before:
		var e: Dictionary = (entry as Dictionary).duplicate(true)
		if str(e.get("id", "")) == body_id:
			for key in patch.keys():
				e[key] = patch[key]
			found = true
		after.append(e)
	if not found:
		return
	map_data["waterBodies"] = after
	_push_delta({"type": D_WATER_BODY, "before": before, "after": after, "note": note})
	_notify("water_body", DirtyLayersScript.of("water"))

## Supprime un bassin (annulable).
func remove_water_body(body_id: String, note: String = "Bassin supprimé") -> void:
	var before := water_bodies()
	var after: Array = []
	for entry in before:
		if str((entry as Dictionary).get("id", "")) != body_id:
			after.append(entry)
	if after.size() == before.size():
		return
	map_data["waterBodies"] = after
	_push_delta({"type": D_WATER_BODY, "before": before, "after": after, "note": note})
	_notify("water_body", DirtyLayersScript.of("water"))

## Remplit toute la carte avec une matière (une seule étape d'undo).
func fill_all_material(value: int, note: String = "Remplissage du sol") -> void:
	var materials := _material_buffer()
	var target := clampi(value, MATERIAL_GRASS, MATERIAL_SAND)
	var before: Dictionary = {}
	var after: Dictionary = {}
	for i in range(materials.size()):
		var current := int(materials[i])
		if current == target:
			continue
		before[str(i)] = current
		after[str(i)] = target
		materials[i] = target
	if after.is_empty():
		return
	map_data["terrainMaterials"] = materials
	_push_delta({"type": D_TERRAIN_MATERIAL, "before": before, "after": after, "note": note})
	_notify("terrain_material", DirtyLayersScript.of("ground"))

func _terrain_neighbor_average(heights: Array, size: Vector2i, cx: int, cy: int) -> float:
	var total := 0.0
	var count := 0
	for oy in range(-1, 2):
		for ox in range(-1, 2):
			var x := cx + ox
			var y := cy + oy
			if x < 0 or y < 0 or x >= size.x or y >= size.y:
				continue
			var idx: int = y * size.x + x
			if idx >= 0 and idx < heights.size():
				total += float(heights[idx])
				count += 1
	return total / float(maxi(1, count))


## Matières du sol (mode terrain3d) : 0 = herbe, 1 = terre/chemin, 2 = pierre,
## 3 = neige, 4 = sable (mêmes IDs que `MapData.MATERIAL_*`).
const MATERIAL_GRASS := 0
const MATERIAL_DIRT := 1
const MATERIAL_STONE := 2
const MATERIAL_SNOW := 3
const MATERIAL_SAND := 4

## Tableau plat des matières du sol (une par case), toujours dimensionné.
func _material_buffer() -> Array:
	var size := terrain_size()
	var expected: int = size.x * size.y
	var materials: Array = map_data.get("terrainMaterials", [])
	if typeof(materials) != TYPE_ARRAY:
		materials = []
	if materials.size() != expected:
		var resized: Array = []
		resized.resize(expected)
		resized.fill(MATERIAL_GRASS)
		for i in range(mini(materials.size(), expected)):
			resized[i] = clampi(int(materials[i]), MATERIAL_GRASS, MATERIAL_SAND)
		materials = resized
		map_data["terrainMaterials"] = materials
	return materials

func terrain_materials() -> Array:
	return _material_buffer().duplicate()

func terrain_material(cx: int, cy: int) -> int:
	var size := terrain_size()
	if cx < 0 or cy < 0 or cx >= size.x or cy >= size.y:
		return MATERIAL_GRASS
	var materials := _material_buffer()
	var idx: int = cy * size.x + cx
	return int(materials[idx]) if idx < materials.size() else MATERIAL_GRASS

func set_terrain_material(cx: int, cy: int, value: int, note: String = "Peinture du sol") -> void:
	var size := terrain_size()
	if cx < 0 or cy < 0 or cx >= size.x or cy >= size.y:
		return
	var materials := _material_buffer()
	var idx: int = cy * size.x + cx
	var next := clampi(value, MATERIAL_GRASS, MATERIAL_SAND)
	if int(materials[idx]) == next:
		return
	_push_delta({
		"type": D_TERRAIN_MATERIAL,
		"before": {str(idx): int(materials[idx])},
		"after": {str(idx): next},
		"note": note,
	})
	materials[idx] = next
	map_data["terrainMaterials"] = materials
	_notify("terrain_material", DirtyLayersScript.of("ground"))

## Pinceau de matière du sol (herbe / terre / pierre), une étape d'undo par appel.
func paint_terrain_material_brush(center: Vector2, radius: float, value: int,
		note: String = "Peinture du sol") -> void:
	var size := terrain_size()
	var materials := _material_buffer()
	var r := maxf(0.5, radius)
	var next := clampi(value, MATERIAL_GRASS, MATERIAL_SAND)
	var min_x := maxi(0, int(floor(center.x - r)))
	var max_x := mini(size.x - 1, int(ceil(center.x + r)))
	var min_y := maxi(0, int(floor(center.y - r)))
	var max_y := mini(size.y - 1, int(ceil(center.y + r)))
	var before: Dictionary = {}
	var after: Dictionary = {}
	for cy in range(min_y, max_y + 1):
		for cx in range(min_x, max_x + 1):
			if Vector2(cx, cy).distance_to(center) > r:
				continue
			var idx: int = cy * size.x + cx
			if int(materials[idx]) == next:
				continue
			before[str(idx)] = int(materials[idx])
			after[str(idx)] = next
			materials[idx] = next
	if after.is_empty():
		return
	map_data["terrainMaterials"] = materials
	_push_delta({"type": D_TERRAIN_MATERIAL, "before": before, "after": after, "note": note})
	_notify("terrain_material", DirtyLayersScript.of("ground"))


## Remplissage par diffusion (bucket) à partir d'une case.
func bucket_fill(cx: int, cy: int, tile_id: String) -> void:
	var w: int = int(map_data.get("width", 16))
	var h: int = int(map_data.get("height", 12))
	var target := get_tile_at(cx, cy)
	if target.is_empty() or target == tile_id:
		return
	var cells: Dictionary = {}
	var queue: Array = [Vector2i(cx, cy)]
	var seen: Dictionary = {}
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_front()
		var key := "%d,%d" % [cell.x, cell.y]
		if seen.has(key):
			continue
		seen[key] = true
		if cell.x < 0 or cell.y < 0 or cell.x >= w or cell.y >= h:
			continue
		if get_tile_at(cell.x, cell.y) != target:
			continue
		cells[str(cell.y * w + cell.x)] = tile_id
		queue.append(Vector2i(cell.x + 1, cell.y))
		queue.append(Vector2i(cell.x - 1, cell.y))
		queue.append(Vector2i(cell.x, cell.y + 1))
		queue.append(Vector2i(cell.x, cell.y - 1))
	paint_tiles(cells)

## Redimensionne la grille en conservant le contenu existant.
func resize_grid(new_w: int, new_h: int) -> void:
	var old_w: int = int(map_data.get("width", 16))
	var old_h: int = int(map_data.get("height", 12))
	if new_w == old_w and new_h == old_h:
		return
	var old_tiles: Array = map_data.get("tiles", [])
	var fill := str(old_tiles[0]) if not old_tiles.is_empty() else "floor"
	var new_tiles: Array = []
	new_tiles.resize(new_w * new_h)
	for y in range(new_h):
		for x in range(new_w):
			var value := fill
			if x < old_w and y < old_h:
				var idx := y * old_w + x
				if idx < old_tiles.size():
					value = str(old_tiles[idx])
			new_tiles[y * new_w + x] = value
	# Le relief et les matières peintes suivent le redimensionnement (contenu
	# conservé en haut à gauche, nouvelles cases en herbe / hauteur 0).
	var old_heights: Array = map_data.get("terrainHeights", [])
	var new_heights: Array = []
	new_heights.resize(new_w * new_h)
	new_heights.fill(0.0)
	var old_materials: Array = map_data.get("terrainMaterials", [])
	var new_materials: Array = []
	new_materials.resize(new_w * new_h)
	new_materials.fill(MATERIAL_GRASS)
	for y in range(mini(new_h, old_h)):
		for x in range(mini(new_w, old_w)):
			var old_idx := y * old_w + x
			var new_idx := y * new_w + x
			if old_idx < old_heights.size():
				new_heights[new_idx] = float(old_heights[old_idx])
			if old_idx < old_materials.size():
				new_materials[new_idx] = clampi(int(old_materials[old_idx]), MATERIAL_GRASS, MATERIAL_SAND)
	begin_transaction()
	set_meta_values({
		"width": new_w, "height": new_h, "tiles": new_tiles,
		"terrainHeights": new_heights, "terrainMaterials": new_materials,
	}, "Redimensionnement")
	commit_transaction()

# --- Brouillard -------------------------------------------------------------

func fog_cells() -> Array:
	var fog = play_defaults.get("fogRevealed", [])
	return fog if fog is Array else []

func set_fog_cells(cells: Array, note: String = "Brouillard") -> void:
	var before: Array = fog_cells().duplicate()
	var after: Array = cells.duplicate()
	if JSON.stringify(before) == JSON.stringify(after):
		return
	play_defaults["fogRevealed"] = after
	_push_delta({"type": D_FOG, "before": before, "after": after, "note": note})
	_notify("fog", DirtyLayersScript.of("fog"))

func reveal_fog(cells: Array) -> void:
	var fog: Array = fog_cells().duplicate()
	var touched := false
	for key in cells:
		var k := str(key)
		if not fog.has(k):
			fog.append(k)
			touched = true
	if touched:
		set_fog_cells(fog, "Révélation")

func hide_fog(cells: Array) -> void:
	var fog: Array = fog_cells().duplicate()
	var touched := false
	for key in cells:
		var k := str(key)
		if fog.has(k):
			fog.erase(k)
			touched = true
	if touched:
		set_fog_cells(fog, "Masquage")

func reveal_all_fog() -> void:
	var w: int = int(map_data.get("width", 16))
	var h: int = int(map_data.get("height", 12))
	var cells: Array = []
	for y in range(h):
		for x in range(w):
			cells.append("%d,%d" % [x, y])
	set_fog_cells(cells, "Tout révéler")

# --- Révélation lumière (nuit → jour, miroir du brouillard) -----------------

func light_revealed_cells() -> Array:
	var lit = play_defaults.get("lightRevealed", [])
	return lit if lit is Array else []

func set_light_revealed_cells(cells: Array, note: String = "Zones éclairées") -> void:
	var before: Array = light_revealed_cells().duplicate()
	var after: Array = cells.duplicate()
	if JSON.stringify(before) == JSON.stringify(after):
		return
	play_defaults["lightRevealed"] = after
	_push_delta({"type": D_LIGHT_REVEAL, "before": before, "after": after, "note": note})
	_notify("light_reveal", DirtyLayersScript.of("fog"))

func reveal_light_cells(cells: Array) -> void:
	var lit: Array = light_revealed_cells().duplicate()
	var touched := false
	for key in cells:
		var k := str(key)
		if not lit.has(k):
			lit.append(k)
			touched = true
	if touched:
		set_light_revealed_cells(lit, "Révélation lumière")

func hide_light_cells(cells: Array) -> void:
	var lit: Array = light_revealed_cells().duplicate()
	var touched := false
	for key in cells:
		var k := str(key)
		if lit.has(k):
			lit.erase(k)
			touched = true
	if touched:
		set_light_revealed_cells(lit, "Masquage lumière")

func clear_light_reveal() -> void:
	set_light_revealed_cells([], "Effacer zones éclairées")

## Recalcule lightRevealed depuis la position actuelle de toutes les lumières
## (pas d'accumulation : déplacer une lumière déplace aussi son halo).
func rebuild_light_reveal_from_lights(note: String = "Éclairage") -> void:
	var w: int = int(map_data.get("width", 0))
	var h: int = int(map_data.get("height", 0))
	var cells: Dictionary = {}
	for elem_variant in elements_of_kind(KIND_LIGHT):
		var elem: Dictionary = elem_variant
		if bool(elem.get("hidden", false)):
			continue
		for key in MapData.light_reveal_cells(elem, w, h):
			cells[str(key)] = true
	var out: Array = cells.keys()
	out.sort()
	set_light_revealed_cells(out, note)

## Sources pour le masque nuit (éléments lumière du document, positions live).
func collect_light_sources() -> Array:
	var out: Array = []
	for elem_variant in elements_of_kind(KIND_LIGHT):
		var elem: Dictionary = elem_variant
		if bool(elem.get("hidden", false)):
			continue
		out.append(elem)
	return out

## Pose / met à jour : rebuild depuis toutes les lumières (suit les déplacements).
func stamp_light_reveal(_source: Dictionary = {}) -> void:
	rebuild_light_reveal_from_lights("Révélation lumière")

# ===========================================================================
# Liens entre éléments (bidirectionnels, façon SnapableElementConnections)
# ===========================================================================

func link_elements(source_id: String, target_id: String) -> bool:
	if source_id == target_id:
		return false
	if not _elements.has(source_id) or not _elements.has(target_id):
		return false
	var source: Dictionary = _elements[source_id]
	var next: Array = (source.get("links", {}) as Dictionary).get("next", [])
	if next.has(target_id):
		return false
	begin_transaction()
	var source_links: Dictionary = (source.get("links", {}) as Dictionary).duplicate(true)
	source_links["next"] = (source_links.get("next", []) as Array).duplicate()
	source_links["next"].append(target_id)
	modify_element(source_id, {"links": source_links}, "Lien")
	var target: Dictionary = _elements[target_id]
	var target_links: Dictionary = (target.get("links", {}) as Dictionary).duplicate(true)
	target_links["prev"] = (target_links.get("prev", []) as Array).duplicate()
	if not target_links["prev"].has(source_id):
		target_links["prev"].append(source_id)
	modify_element(target_id, {"links": target_links}, "Lien")
	commit_transaction()
	return true

func unlink_elements(source_id: String, target_id: String) -> void:
	if not _elements.has(source_id) or not _elements.has(target_id):
		return
	begin_transaction()
	var source_links: Dictionary = (_elements[source_id].get("links", {}) as Dictionary).duplicate(true)
	source_links["next"] = (source_links.get("next", []) as Array).duplicate()
	source_links["next"].erase(target_id)
	modify_element(source_id, {"links": source_links}, "Lien")
	var target_links: Dictionary = (_elements[target_id].get("links", {}) as Dictionary).duplicate(true)
	target_links["prev"] = (target_links.get("prev", []) as Array).duplicate()
	target_links["prev"].erase(source_id)
	modify_element(target_id, {"links": target_links}, "Lien")
	commit_transaction()

## Retire toutes les références vers `id` avant sa suppression.
func _unlink_all(id: String) -> void:
	var elem: Dictionary = _elements.get(id, {})
	if elem.is_empty():
		return
	var links: Dictionary = elem.get("links", {})
	for other_id in (links.get("next", []) as Array):
		_strip_link(str(other_id), "prev", id)
	for other_id in (links.get("prev", []) as Array):
		_strip_link(str(other_id), "next", id)

func _strip_link(other_id: String, key: String, id: String) -> void:
	if not _elements.has(other_id):
		return
	var other: Dictionary = _elements[other_id]
	var other_links: Dictionary = (other.get("links", {}) as Dictionary).duplicate(true)
	var list: Array = (other_links.get(key, []) as Array).duplicate()
	if not list.has(id):
		return
	list.erase(id)
	other_links[key] = list
	modify_element(other_id, {"links": other_links}, "Lien")

func link_segments() -> Array:
	var segments: Array = []
	for id in _order:
		var elem: Dictionary = _elements[id]
		if not is_element_visible(elem):
			continue
		for target_id in (elem.get("links", {}) as Dictionary).get("next", []):
			var target: Dictionary = _elements.get(str(target_id), {})
			if target.is_empty() or not is_element_visible(target):
				continue
			segments.append({
				"from": Vector2(float(elem.get("x", 0)), float(elem.get("y", 0))),
				"to": Vector2(float(target.get("x", 0)), float(target.get("y", 0))),
				"fromId": id,
				"toId": str(target_id),
			})
	return segments

# ===========================================================================
# Sélection
# ===========================================================================

func selection() -> Array:
	return _selected.duplicate()

func selection_size() -> int:
	return _selected.size()

func is_selected(id: String) -> bool:
	return _selected.has(id)

func set_selection(ids: Array) -> void:
	var filtered: Array = []
	for id_variant in ids:
		var id := str(id_variant)
		if _elements.has(id) and not filtered.has(id):
			filtered.append(id)
	if JSON.stringify(filtered) == JSON.stringify(_selected):
		return
	_selected = filtered
	selection_changed.emit(_selected.duplicate())

func select_only(id: String) -> void:
	set_selection([id] if not id.is_empty() else [])

func toggle_selection(id: String) -> void:
	var current := _selected.duplicate()
	if current.has(id):
		current.erase(id)
	else:
		current.append(id)
	set_selection(current)

func add_to_selection(ids: Array) -> void:
	var current := _selected.duplicate()
	for id in ids:
		if not current.has(str(id)):
			current.append(str(id))
	set_selection(current)

func clear_selection() -> void:
	set_selection([])

func select_all() -> void:
	var ids: Array = []
	for id in _order:
		if is_element_selectable(_elements[id]):
			ids.append(id)
	set_selection(ids)

func invert_selection() -> void:
	var ids: Array = []
	for id in _order:
		if not _selected.has(id) and is_element_selectable(_elements[id]):
			ids.append(id)
	set_selection(ids)

func select_same_kind() -> void:
	if _selected.is_empty():
		return
	var kind := str(_elements[_selected[0]].get("kind", ""))
	var ids: Array = []
	for id in _order:
		if str(_elements[id].get("kind", "")) == kind and is_element_selectable(_elements[id]):
			ids.append(id)
	set_selection(ids)

## Étend la sélection aux membres des mêmes groupes.
func expand_selection_to_groups() -> void:
	var groups: Dictionary = {}
	for id in _selected:
		var g := str(_elements[id].get("group", ""))
		if not g.is_empty():
			groups[g] = true
	if groups.is_empty():
		return
	var ids := _selected.duplicate()
	for id in _order:
		var g := str(_elements[id].get("group", ""))
		if not g.is_empty() and groups.has(g) and not ids.has(id):
			ids.append(id)
	set_selection(ids)

func selection_bounds() -> Rect2:
	if _selected.is_empty():
		return Rect2()
	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	for id in _selected:
		var elem: Dictionary = _elements[id]
		var half := Vector2(float(elem.get("w", 1.0)), float(elem.get("h", 1.0))) * 0.5
		var pos := Vector2(float(elem.get("x", 0.0)), float(elem.get("y", 0.0)))
		min_p.x = minf(min_p.x, pos.x - half.x)
		min_p.y = minf(min_p.y, pos.y - half.y)
		max_p.x = maxf(max_p.x, pos.x + half.x)
		max_p.y = maxf(max_p.y, pos.y + half.y)
	return Rect2(min_p, max_p - min_p)

# ===========================================================================
# Groupes
# ===========================================================================

func group_selection() -> void:
	if _selected.size() < 2:
		return
	var group_id := MapData.generate_id("grp")
	begin_transaction()
	for id in _selected:
		modify_element(str(id), {"group": group_id}, "Groupement")
	commit_transaction()

func ungroup_selection() -> void:
	if _selected.is_empty():
		return
	begin_transaction()
	for id in _selected:
		modify_element(str(id), {"group": ""}, "Dégroupement")
	commit_transaction()

# ===========================================================================
# Presse-papiers
# ===========================================================================

func copy_selection() -> int:
	_clipboard.clear()
	for id in _selected:
		_clipboard.append((_elements[id] as Dictionary).duplicate(true))
	return _clipboard.size()

func cut_selection() -> int:
	var count := copy_selection()
	remove_elements(_selected.duplicate())
	return count

func clipboard_size() -> int:
	return _clipboard.size()

## Colle le presse-papiers, centré sur (gx, gy) si fourni, sinon décalé d'une case.
func paste(gx: float = INF, gy: float = INF) -> Array:
	if _clipboard.is_empty():
		return []
	var min_p := Vector2(INF, INF)
	for entry in _clipboard:
		min_p.x = minf(min_p.x, float((entry as Dictionary).get("x", 0.0)))
		min_p.y = minf(min_p.y, float((entry as Dictionary).get("y", 0.0)))
	var offset := Vector2(1.0, 1.0)
	if gx != INF and gy != INF:
		offset = Vector2(gx, gy) - min_p
	var group_remap: Dictionary = {}
	var id_remap: Dictionary = {}
	var new_ids: Array = []
	begin_transaction()
	for elem_variant in _clipboard:
		var elem: Dictionary = (elem_variant as Dictionary).duplicate(true)
		var old_id := str(elem.get("id", ""))
		BridgeMesh.move_entry(elem, float(elem.get("x", 0.0)) + offset.x,
			float(elem.get("y", 0.0)) + offset.y)
		elem["id"] = MapData.generate_id(str(elem.get("kind", "elem")).substr(0, 3))
		var group := str(elem.get("group", ""))
		if not group.is_empty():
			if not group_remap.has(group):
				group_remap[group] = MapData.generate_id("grp")
			elem["group"] = group_remap[group]
		elem["links"] = {"next": [], "prev": []}
		var new_id := add_element(elem, str(elem.get("kind", KIND_TOKEN)), "Collage")
		id_remap[old_id] = new_id
		new_ids.append(new_id)
	# Recrée les liens internes au lot collé.
	for source_variant in _clipboard:
		var source: Dictionary = source_variant
		var source_old := str(source.get("id", ""))
		if not id_remap.has(source_old):
			continue
		for target_variant in (source.get("links", {}) as Dictionary).get("next", []):
			var target_old := str(target_variant)
			if id_remap.has(target_old):
				link_elements(str(id_remap[source_old]), str(id_remap[target_old]))
	commit_transaction()
	set_selection(new_ids)
	return new_ids

func duplicate_selection() -> Array:
	if _selected.is_empty():
		return []
	var saved := _clipboard.duplicate(true)
	copy_selection()
	var ids := paste()
	_clipboard = saved
	return ids

# ===========================================================================
# Ordre d'affichage / calques
# ===========================================================================

func set_layer_for_selection(layer_index: int) -> void:
	if _selected.is_empty():
		return
	begin_transaction()
	for id in _selected:
		modify_element(str(id), {"layer": layer_index}, "Calque")
	commit_transaction()

func bring_to_front() -> void:
	_reorder_selection(true, true)

func send_to_back() -> void:
	_reorder_selection(false, true)

func bring_forward() -> void:
	_reorder_selection(true, false)

func send_backward() -> void:
	_reorder_selection(false, false)

func _reorder_selection(forward: bool, extreme: bool) -> void:
	if _selected.is_empty():
		return
	var before := _order.duplicate()
	# Empilement respectant les calques : on ne croise pas un autre calque.
	for id_variant in _selected:
		var id := str(id_variant)
		var idx := _order.find(id)
		if idx < 0 or not _elements.has(id):
			continue
		var layer := int(_elements[id].get("layer", 0))
		var peers: Array = []
		for oid_variant in _order:
			var oid := str(oid_variant)
			if _elements.has(oid) and int(_elements[oid].get("layer", 0)) == layer:
				peers.append(oid)
		var peer_idx := peers.find(id)
		if peer_idx < 0:
			continue
		peers.remove_at(peer_idx)
		var target_peer := peer_idx
		if extreme:
			target_peer = peers.size() if forward else 0
		else:
			target_peer = clampi(peer_idx + (1 if forward else -1), 0, peers.size())
		peers.insert(target_peer, id)
		# Réinjecte les peers dans _order en conservant les autres ids.
		var peer_set: Dictionary = {}
		for p in peers:
			peer_set[str(p)] = true
		var rebuilt: Array = []
		var peers_placed := false
		for oid_variant in _order:
			var oid := str(oid_variant)
			if peer_set.has(oid):
				if not peers_placed:
					rebuilt.append_array(peers)
					peers_placed = true
				continue
			rebuilt.append(oid)
		if not peers_placed:
			rebuilt.append_array(peers)
		_order = rebuilt
	if JSON.stringify(before) == JSON.stringify(_order):
		return
	_push_delta({"type": D_ORDER, "before": before, "after": _order.duplicate()})
	_resequence_z()
	_notify("order", DirtyLayersScript.all())

func _resequence_z() -> void:
	for i in range(_order.size()):
		var elem: Dictionary = _elements[_order[i]]
		elem["zOrder"] = float(i) * 0.001

func set_layer_visible(layer_index: int, visible: bool) -> void:
	var layers: Array = (map_data.get("layers", []) as Array).duplicate(true)
	for layer_def in layers:
		if int(layer_def.get("id", -1)) == layer_index:
			layer_def["visible"] = visible
	set_meta_values({"layers": layers}, "Visibilité calque")

func set_layer_locked(layer_index: int, locked: bool) -> void:
	var layers: Array = (map_data.get("layers", []) as Array).duplicate(true)
	for layer_def in layers:
		if int(layer_def.get("id", -1)) == layer_index:
			layer_def["locked"] = locked
	set_meta_values({"layers": layers}, "Verrou calque")

func rename_layer(layer_index: int, name: String) -> void:
	var layers: Array = (map_data.get("layers", []) as Array).duplicate(true)
	for layer_def in layers:
		if int(layer_def.get("id", -1)) == layer_index:
			layer_def["name"] = name
	set_meta_values({"layers": layers}, "Nom calque")

## Crée un calque auteur. Renvoie son id, ou -1 en cas d'échec.
func add_layer(display_name: String = "") -> int:
	var layers: Array = (map_data.get("layers", []) as Array).duplicate(true)
	var max_id := -1
	for layer_def in layers:
		max_id = maxi(max_id, int(layer_def.get("id", -1)))
	var new_id := max_id + 1
	var label := display_name.strip_edges()
	if label.is_empty():
		label = "Calque %d" % (layers.size() + 1)
	layers.append({"id": new_id, "name": label, "visible": true, "locked": false})
	set_meta_values({"layers": layers}, "Nouveau calque")
	return new_id

## Supprime un calque. Les éléments sont migrés vers `migrate_to` (ou le premier
## calque restant). Refuse de supprimer le dernier calque.
func remove_layer(layer_id: int, migrate_to: int = -1) -> bool:
	var layers: Array = (map_data.get("layers", []) as Array).duplicate(true)
	if layers.size() <= 1:
		return false
	var found := false
	var kept: Array = []
	for layer_def in layers:
		if int(layer_def.get("id", -1)) == layer_id:
			found = true
			continue
		kept.append(layer_def)
	if not found:
		return false
	var target := migrate_to
	if target < 0 or not _layer_exists_in(kept, target):
		target = int((kept[0] as Dictionary).get("id", 0))
	begin_transaction()
	set_meta_values({"layers": kept}, "Supprimer calque")
	for id_variant in _order:
		var id := str(id_variant)
		var elem: Dictionary = _elements[id]
		if int(elem.get("layer", -1)) == layer_id:
			modify_element(id, {"layer": target}, "Migration calque")
	commit_transaction()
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
	var layers: Array = (map_data.get("layers", []) as Array).duplicate(true)
	var idx := -1
	for i in range(layers.size()):
		if int((layers[i] as Dictionary).get("id", -1)) == layer_id:
			idx = i
			break
	if idx < 0:
		return false
	var target := idx + delta
	if target < 0 or target >= layers.size():
		return false
	var tmp = layers[idx]
	layers[idx] = layers[target]
	layers[target] = tmp
	set_meta_values({"layers": layers}, "Ordre calques")
	return true

# ===========================================================================
# Alignement & distribution
# ===========================================================================

func align_selection(mode: String) -> void:
	if _selected.size() < 2:
		return
	var bounds := selection_bounds()
	begin_transaction()
	for id_variant in _selected:
		var id := str(id_variant)
		var elem: Dictionary = _elements[id]
		var half := Vector2(float(elem.get("w", 1.0)), float(elem.get("h", 1.0))) * 0.5
		var pos := Vector2(float(elem.get("x", 0.0)), float(elem.get("y", 0.0)))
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
		modify_element(id, {"x": pos.x, "y": pos.y}, "Alignement")
	commit_transaction()

func distribute_selection(horizontal: bool) -> void:
	if _selected.size() < 3:
		return
	var axis := "x" if horizontal else "y"
	var ids := _selected.duplicate()
	ids.sort_custom(func(a, b):
		return float(_elements[a].get(axis, 0.0)) < float(_elements[b].get(axis, 0.0))
	)
	var first := float(_elements[ids[0]].get(axis, 0.0))
	var last := float(_elements[ids[ids.size() - 1]].get(axis, 0.0))
	var step := (last - first) / float(ids.size() - 1)
	begin_transaction()
	for i in range(ids.size()):
		var mutation: Dictionary = {}
		mutation[axis] = first + step * float(i)
		modify_element(str(ids[i]), mutation, "Distribution")
	commit_transaction()

# ===========================================================================
# État « modifié »
# ===========================================================================

func is_dirty() -> bool:
	return _dirty

func mark_saved() -> void:
	_set_dirty(false)

func _set_dirty(value: bool) -> void:
	if _dirty == value:
		return
	_dirty = value
	dirty_changed.emit(_dirty)
