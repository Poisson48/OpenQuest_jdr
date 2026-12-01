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

# --- Constantes partagées (définitions extraites, alias pour l'API) ---
const MAX_HISTORY := DocumentDefs.MAX_HISTORY
const D_ELEM_ADD := DocumentDefs.D_ELEM_ADD
const D_ELEM_DEL := DocumentDefs.D_ELEM_DEL
const D_ELEM_MOD := DocumentDefs.D_ELEM_MOD
const D_META := DocumentDefs.D_META
const D_TILES := DocumentDefs.D_TILES
const D_TERRAIN := DocumentDefs.D_TERRAIN
const D_TERRAIN_MATERIAL := DocumentDefs.D_TERRAIN_MATERIAL
const D_CARVE := DocumentDefs.D_CARVE
const D_SCULPT := DocumentDefs.D_SCULPT
const D_WATER_BODY := DocumentDefs.D_WATER_BODY
const D_FOG := DocumentDefs.D_FOG
const D_LIGHT_REVEAL := DocumentDefs.D_LIGHT_REVEAL
const D_ORDER := DocumentDefs.D_ORDER
const KIND_TOKEN := DocumentDefs.KIND_TOKEN
const KIND_MARKER := DocumentDefs.KIND_MARKER
const KIND_EFFECT := DocumentDefs.KIND_EFFECT
const KIND_ZONE := DocumentDefs.KIND_ZONE
const KIND_PLATFORM := DocumentDefs.KIND_PLATFORM
const KIND_OVERLAY := DocumentDefs.KIND_OVERLAY
const KIND_WALL := DocumentDefs.KIND_WALL
const KIND_NOTE := DocumentDefs.KIND_NOTE
const KIND_LIGHT := DocumentDefs.KIND_LIGHT
const KIND_LINK := DocumentDefs.KIND_LINK
const KIND_AREA := DocumentDefs.KIND_AREA
const KIND_PROP := DocumentDefs.KIND_PROP
const KIND_MESH := DocumentDefs.KIND_MESH
const ALL_KINDS := DocumentDefs.ALL_KINDS
const KIND_ICONS := DocumentDefs.KIND_ICONS
const KIND_LABELS := DocumentDefs.KIND_LABELS
const DEFAULT_DISPLAY := DocumentDefs.DEFAULT_DISPLAY
const META_KEYS := DocumentDefs.META_KEYS
const MATERIAL_GRASS := DocumentDefs.MATERIAL_GRASS
const MATERIAL_DIRT := DocumentDefs.MATERIAL_DIRT
const MATERIAL_STONE := DocumentDefs.MATERIAL_STONE
const MATERIAL_SNOW := DocumentDefs.MATERIAL_SNOW
const MATERIAL_SAND := DocumentDefs.MATERIAL_SAND

const TerrainCarveField := preload("res://scripts/maps/terrain/terrain_carve_field.gd")
const BridgeMesh := preload("res://scripts/maps/construction/procedural_bridge_mesh.gd")
const DirtyLayersScript := preload("res://scripts/core/maps/dirty_layers.gd")
const DocumentDefs := preload("res://scripts/maps/editor/document/document_defs.gd")
const SerializationScript := preload("res://scripts/maps/editor/document/serialization.gd")
const TransactionsScript := preload("res://scripts/maps/editor/document/transactions.gd")
const ElementStoreScript := preload("res://scripts/maps/editor/document/element_store.gd")
const LinksScript := preload("res://scripts/maps/editor/document/links.gd")
const MetaScript := preload("res://scripts/maps/editor/document/meta.gd")
const HistoryScript := preload("res://scripts/maps/editor/document/history.gd")
const SelectionScript := preload("res://scripts/maps/editor/document/selection.gd")
const TerrainModelScript := preload("res://scripts/maps/editor/document/terrain_model.gd")
const TerrainPaintScript := preload("res://scripts/maps/editor/document/terrain_paint.gd")
const SculptOpsScript := preload("res://scripts/maps/editor/document/sculpt_ops.gd")
const EnvironmentScript := preload("res://scripts/maps/editor/document/environment.gd")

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
var _notify_suspended: bool = false
var _suspended_layers: PackedStringArray = PackedStringArray()
var _suspended_reason: String = "modify"

# --- Sculpture volumétrique (déplacement lissé, façon argile) ----------------
## Les brosses sculptent une grille de **déplacement** `G` (ajout/retrait lissé,
## accumulatif) — le vrai terraforming. `map_data["terrainSculpt"]` en est la
## forme JSON (chunks quantifiés) ; un `TerrainCarveField` sert de support de
## calcul éditable entre deux sérialisations.

var _sculpt_field: TerrainCarveField = null

var _serialization = SerializationScript.new()
var _transactions = TransactionsScript.new()
var _element_store = ElementStoreScript.new()
var _links = LinksScript.new()
var _meta = MetaScript.new()
var _history = HistoryScript.new()
var _selection = SelectionScript.new()
var _terrain_model = TerrainModelScript.new()
var _terrain_paint = TerrainPaintScript.new()
var _sculpt_ops = SculptOpsScript.new()
var _environment = EnvironmentScript.new()

func _init() -> void:
	_serialization._doc = self
	_transactions._doc = self
	_element_store._doc = self
	_links._doc = self
	_meta._doc = self
	_history._doc = self
	_selection._doc = self
	_terrain_model._doc = self
	_terrain_paint._doc = self
	_sculpt_ops._doc = self
	_environment._doc = self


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


const DocumentHelpers := preload("res://scripts/maps/editor/document/document_helpers.gd")

static func default_layers() -> Array:
	return DocumentHelpers.default_layers()

static func normalize_element(raw: Dictionary, kind: String, default_layer: int = 3) -> Dictionary:
	return DocumentHelpers.normalize_element(raw, kind, default_layer)

static func _default_width(kind: String, elem: Dictionary) -> float:
	return DocumentHelpers._default_width(kind, elem)

static func _default_height(kind: String, elem: Dictionary) -> float:
	return DocumentHelpers._default_height(kind, elem)

static func default_label(elem: Dictionary) -> String:
	return DocumentHelpers.default_label(elem)

static func element_contains(elem: Dictionary, gx: float, gy: float) -> bool:
	return DocumentHelpers.element_contains(elem, gx, gy)

static func polygon_contains(points: Array, gx: float, gy: float) -> bool:
	return DocumentHelpers.polygon_contains(points, gx, gy)

static func polygon_bounds(points: Array) -> Rect2:
	return DocumentHelpers.polygon_bounds(points)

static func polygon_serialize(points: Array) -> Array:
	return DocumentHelpers.polygon_serialize(points)

static func translate_polygon(points: Array, dx: float, dy: float) -> Array:
	return DocumentHelpers.translate_polygon(points, dx, dy)

static func default_layer_for_kind(kind: String) -> int:
	return DocumentHelpers.default_layer_for_kind(kind)

static func _states_equal(a: Dictionary, b: Dictionary) -> bool:
	return DocumentHelpers._states_equal(a, b)

static func _distance_to_polyline(p: Vector2, points: Array) -> float:
	return DocumentHelpers._distance_to_polyline(p, points)

static func _distance_point_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	return DocumentHelpers._distance_point_segment(p, a, b)

func load_map(source: Dictionary) -> void:
	_serialization.load_map(source)

func _ensure_editor_schema() -> void:
	_serialization._ensure_editor_schema()

func _deserialize() -> void:
	_serialization._deserialize()

func _ingest_simple_markers() -> void:
	_serialization._ingest_simple_markers()

func _has_marker_at(cx: int, cy: int) -> bool:
	return _serialization._has_marker_at(cx, cy)

func _ingest(raw: Dictionary, kind: String, default_layer: int) -> void:
	_serialization._ingest(raw, kind, default_layer)

func to_map_data() -> Dictionary:
	return _serialization.to_map_data()

func get_element(id: String) -> Dictionary:
	return _element_store.get_element(id)

func has_element(id: String) -> bool:
	return _element_store.has_element(id)

func element_ids() -> Array:
	return _element_store.element_ids()

func elements() -> Array:
	return _element_store.elements()

func layer_stack_index(layer_id: int) -> int:
	return _element_store.layer_stack_index(layer_id)

func elements_sorted() -> Array:
	return _element_store.elements_sorted()

func elements_of_kind(kind: String) -> Array:
	return _element_store.elements_of_kind(kind)

func count_of_kind(kind: String) -> int:
	return _element_store.count_of_kind(kind)

func is_layer_visible(layer_index: int) -> bool:
	return _element_store.is_layer_visible(layer_index)

func is_layer_locked(layer_index: int) -> bool:
	return _element_store.is_layer_locked(layer_index)

func is_element_visible(elem: Dictionary) -> bool:
	return _element_store.is_element_visible(elem)

func is_element_selectable(elem: Dictionary) -> bool:
	return _element_store.is_element_selectable(elem)

func layer_name(layer_index: int) -> String:
	return _element_store.layer_name(layer_index)

func hit_element_at(gx: float, gy: float) -> String:
	return _element_store.hit_element_at(gx, gy)

func hit_stack_at(gx: float, gy: float) -> Array:
	return _element_store.hit_stack_at(gx, gy)

func _hit_kinds_at(gx: float, gy: float, kinds: Array) -> String:
	return _element_store._hit_kinds_at(gx, gy, kinds)

func begin_transaction() -> void:
	_transactions.begin_transaction()

func commit_transaction() -> void:
	_transactions.commit_transaction()

func abort_transaction() -> void:
	_transactions.abort_transaction()

func _push_delta(delta: Dictionary) -> void:
	_history._push_delta(delta)

func _push_step(step: Array) -> void:
	_history._push_step(step)

func can_undo() -> bool:
	return _history.can_undo()

func can_redo() -> bool:
	return _history.can_redo()

func undo_depth() -> int:
	return _history.undo_depth()

func undo_label() -> String:
	return _history.undo_label()

func redo_label() -> String:
	return _history.redo_label()

func history_labels() -> Array:
	return _history.history_labels()

func _step_label(step: Array) -> String:
	return _history._step_label(step)

func _delta_kind_label(delta: Dictionary, side: String) -> String:
	return _history._delta_kind_label(delta, side)

func undo() -> bool:
	return _history.undo()

func redo() -> bool:
	return _history.redo()

func _delta_layers(delta: Dictionary, use_before: bool) -> PackedStringArray:
	return _history._delta_layers(delta, use_before)

func _apply_delta(delta: Dictionary, use_before: bool) -> void:
	_history._apply_delta(delta, use_before)

func _raw_insert(elem: Dictionary, index: int) -> void:
	_history._raw_insert(elem, index)

func _raw_remove(id: String) -> void:
	_history._raw_remove(id)

func _prune_selection() -> void:
	_history._prune_selection()

func _commit_all_shadows() -> void:
	_history._commit_all_shadows()

func _commit_shadow(id: String) -> void:
	_history._commit_shadow(id)

func _shadow_state(id: String) -> Dictionary:
	return _history._shadow_state(id)

func add_element(elem: Dictionary, kind: String = "", note: String = "") -> String:
	return _element_store.add_element(elem, kind, note)

func remove_element(id: String) -> void:
	_element_store.remove_element(id)

func _restore_terrain_for_element(elem: Dictionary) -> void:
	_element_store._restore_terrain_for_element(elem)

func remove_elements(ids: Array) -> void:
	_element_store.remove_elements(ids)

func modify_element(id: String, mutations: Dictionary, note: String = "Modification") -> void:
	_element_store.modify_element(id, mutations, note)

func set_live_position(id: String, gx: float, gy: float) -> void:
	_element_store.set_live_position(id, gx, gy)

func set_live_fields(id: String, fields: Dictionary) -> void:
	_element_store.set_live_fields(id, fields)

func commit_live_edit(ids: Array, note: String = "Déplacement") -> void:
	_element_store.commit_live_edit(ids, note)

func revert_live_edit(ids: Array) -> void:
	_element_store.revert_live_edit(ids)

func modify_selection(mutations: Dictionary, note: String = "Modification") -> void:
	_element_store.modify_selection(mutations, note)

func move_elements_by(ids: Array, dx: float, dy: float, note: String = "Déplacement") -> void:
	_element_store.move_elements_by(ids, dx, dy, note)

func movable_selection_ids() -> Array:
	return _element_store.movable_selection_ids()

func set_meta_values(values: Dictionary, note: String = "Réglages") -> void:
	_meta.set_meta_values(values, note)

func _meta_layers(key: String, previous: Variant, next_value: Variant) -> PackedStringArray:
	return _meta._meta_layers(key, previous, next_value)

func set_meta_live(key: String, value: Variant) -> void:
	_meta.set_meta_live(key, value)

func paint_tiles(cells: Dictionary) -> void:
	_terrain_model.paint_tiles(cells)

func get_tile_at(cx: int, cy: int) -> String:
	return _terrain_model.get_tile_at(cx, cy)

func terrain_size() -> Vector2i:
	return _terrain_model.terrain_size()

func _terrain_buffer() -> Array:
	return _terrain_model._terrain_buffer()

func terrain_heights() -> Array:
	return _terrain_model.terrain_heights()

func has_terrain_relief() -> bool:
	return _terrain_model.has_terrain_relief()

func terrain_height(cx: int, cy: int) -> float:
	return _terrain_model.terrain_height(cx, cy)

func set_terrain_height(cx: int, cy: int, value: float, note: String = "Relief") -> void:
	_terrain_model.set_terrain_height(cx, cy, value, note)

func apply_terrain_heights(targets: Dictionary, note: String) -> void:
	_terrain_model.apply_terrain_heights(targets, note)

func paint_terrain_brush(center: Vector2, radius: float, strength: float,
		mode: String = "raise", note: String = "Relief") -> void:
	_terrain_model.paint_terrain_brush(center, radius, strength, mode, note)

func carve_path(points: Array, width: float, depth: float = 0.055,
		note: String = "Chemin") -> Dictionary:
	return _terrain_paint.carve_path(points, width, depth, note)

func paint_path_material(points: Array, width: float, material: int,
		seed: int = 1, note: String = "Chemin") -> void:
	_terrain_paint.paint_path_material(points, width, material, seed, note)

func paint_terrain_spline(points: Array, width: float, strength: float,
		mode: String = "ridge", note: String = "Relief (tracé)") -> void:
	_terrain_paint.paint_terrain_spline(points, width, strength, mode, note)

func flatten_terrain_rect(rect: Rect2, target: float, note: String = "Emprise aplatie") -> void:
	_terrain_model.flatten_terrain_rect(rect, target, note)

func clear_all_terrain(note: String = "Nivellement") -> void:
	_terrain_model.clear_all_terrain(note)

func terrain_carves() -> Array:
	return _sculpt_ops.terrain_carves()

func add_carve(entry: Dictionary, note: String = "Creusement 3D") -> String:
	return _sculpt_ops.add_carve(entry, note)

func clear_carves(note: String = "Creusement effacé") -> void:
	_sculpt_ops.clear_carves(note)

func _sculpt_support() -> TerrainCarveField:
	return _sculpt_ops._sculpt_support()

func sculpt_stamp(center: Vector3, radius: float, strength: float,
		note: String = "Sculpture 3D", kernel: int = 0,
		angle: float = 0.0, falloff: int = 0,
		smooth_after: float = 0.0) -> void:
	_sculpt_ops.sculpt_stamp(center, radius, strength, note, kernel, angle, falloff, smooth_after)

func sculpt_smooth(center: Vector3, radius: float,
		note: String = "Sculpture lissée") -> void:
	_sculpt_ops.sculpt_smooth(center, radius, note)

func sculpt_flatten(center: Vector3, radius: float, target_y: float,
		strength: float = 0.6, note: String = "Sculpture aplanie") -> void:
	_sculpt_ops.sculpt_flatten(center, radius, target_y, strength, note)

func clear_sculpt(note: String = "Sculpture effacée") -> void:
	_sculpt_ops.clear_sculpt(note)

func sculpt_scrape(center: Vector3, radius: float, target_y: float,
		strength: float = 0.6, note: String = "Sculpture rabotée") -> void:
	_sculpt_ops.sculpt_scrape(center, radius, target_y, strength, note)

func sculpt_fill(center: Vector3, radius: float, target_y: float,
		strength: float = 0.6, note: String = "Sculpture remplie") -> void:
	_sculpt_ops.sculpt_fill(center, radius, target_y, strength, note)

func sculpt_pinch(center: Vector3, radius: float,
		strength: float = 0.6, note: String = "Sculpture pincée") -> void:
	_sculpt_ops.sculpt_pinch(center, radius, strength, note)

func sculpt_layer(center: Vector3, radius: float, target_y: float,
		strength: float = 0.6, note: String = "Sculpture en couches") -> void:
	_sculpt_ops.sculpt_layer(center, radius, target_y, strength, note)

func sculpt_clay_strips(center: Vector3, radius: float, strength: float,
		angle: float = 0.0, note: String = "Bandes d'argile") -> void:
	_sculpt_ops.sculpt_clay_strips(center, radius, strength, angle, note)

func sculpt_grab(center: Vector3, radius: float, disp: Vector3,
		note: String = "Sculpture attrapée") -> void:
	_sculpt_ops.sculpt_grab(center, radius, disp, note)

func sculpt_snake(center: Vector3, radius: float, disp: Vector3,
		anchor: Vector3, note: String = "Sculpture serpent") -> void:
	_sculpt_ops.sculpt_snake(center, radius, disp, anchor, note)

func sculpt_thumb(center: Vector3, radius: float, disp: Vector3,
		note: String = "Sculpture pouce") -> void:
	_sculpt_ops.sculpt_thumb(center, radius, disp, note)

func sculpt_elastic(center: Vector3, radius: float, disp: Vector3,
		note: String = "Sculpture élastique") -> void:
	_sculpt_ops.sculpt_elastic(center, radius, disp, note)

func sculpt_inflate(center: Vector3, radius: float, strength: float,
		note: String = "Sculpture gonflée") -> void:
	_sculpt_ops.sculpt_inflate(center, radius, strength, note)

func sculpt_blob(center: Vector3, radius: float, strength: float,
		note: String = "Sculpture boule") -> void:
	_sculpt_ops.sculpt_blob(center, radius, strength, note)

func sculpt_draw_sharp(center: Vector3, radius: float, strength: float,
		note: String = "Dessin net") -> void:
	_sculpt_ops.sculpt_draw_sharp(center, radius, strength, note)

func sculpt_boundary(center: Vector3, radius: float,
		note: String = "Bords lissés") -> void:
	_sculpt_ops.sculpt_boundary(center, radius, note)

func sculpt_simplify(center: Vector3, radius: float,
		note: String = "Sculpture simplifiée") -> void:
	_sculpt_ops.sculpt_simplify(center, radius, note)

func sculpt_pose(center: Vector3, radius: float, angle: float,
		note: String = "Sculpture pivotée") -> void:
	_sculpt_ops.sculpt_pose(center, radius, angle, note)

func sculpt_cloth(center: Vector3, radius: float, strength: float,
		note: String = "Sculpture drapée") -> void:
	_sculpt_ops.sculpt_cloth(center, radius, strength, note)

func _push_sculpt_delta(field, delta: Array, note: String) -> void:
	_sculpt_ops._push_sculpt_delta(field, delta, note)

func water_bodies() -> Array:
	return _environment.water_bodies()

func add_water_body(body: Dictionary, note: String = "Bassin d'eau") -> String:
	return _environment.add_water_body(body, note)

func update_water_body(body_id: String, patch: Dictionary,
		note: String = "Bassin modifié") -> void:
	_environment.update_water_body(body_id, patch, note)

func remove_water_body(body_id: String, note: String = "Bassin supprimé") -> void:
	_environment.remove_water_body(body_id, note)

func fill_all_material(value: int, note: String = "Remplissage du sol") -> void:
	_terrain_paint.fill_all_material(value, note)

func _terrain_neighbor_average(heights: Array, size: Vector2i, cx: int, cy: int) -> float:
	return _terrain_paint._terrain_neighbor_average(heights, size, cx, cy)

func _material_buffer() -> Array:
	return _terrain_paint._material_buffer()

func terrain_materials() -> Array:
	return _terrain_paint.terrain_materials()

func terrain_material(cx: int, cy: int) -> int:
	return _terrain_paint.terrain_material(cx, cy)

func set_terrain_material(cx: int, cy: int, value: int, note: String = "Peinture du sol") -> void:
	_terrain_paint.set_terrain_material(cx, cy, value, note)

func paint_terrain_material_brush(center: Vector2, radius: float, value: int,
		note: String = "Peinture du sol") -> void:
	_terrain_paint.paint_terrain_material_brush(center, radius, value, note)

func bucket_fill(cx: int, cy: int, tile_id: String) -> void:
	_terrain_paint.bucket_fill(cx, cy, tile_id)

func resize_grid(new_w: int, new_h: int) -> void:
	_terrain_model.resize_grid(new_w, new_h)

func fog_cells() -> Array:
	return _environment.fog_cells()

func set_fog_cells(cells: Array, note: String = "Brouillard") -> void:
	_environment.set_fog_cells(cells, note)

func reveal_fog(cells: Array) -> void:
	_environment.reveal_fog(cells)

func hide_fog(cells: Array) -> void:
	_environment.hide_fog(cells)

func reveal_all_fog() -> void:
	_environment.reveal_all_fog()

func light_revealed_cells() -> Array:
	return _environment.light_revealed_cells()

func set_light_revealed_cells(cells: Array, note: String = "Zones éclairées") -> void:
	_environment.set_light_revealed_cells(cells, note)

func reveal_light_cells(cells: Array) -> void:
	_environment.reveal_light_cells(cells)

func hide_light_cells(cells: Array) -> void:
	_environment.hide_light_cells(cells)

func clear_light_reveal() -> void:
	_environment.clear_light_reveal()

func rebuild_light_reveal_from_lights(note: String = "Éclairage") -> void:
	_environment.rebuild_light_reveal_from_lights(note)

func collect_light_sources() -> Array:
	return _environment.collect_light_sources()

func stamp_light_reveal(_source: Dictionary = {}) -> void:
	_environment.stamp_light_reveal(_source)

func link_elements(source_id: String, target_id: String) -> bool:
	return _links.link_elements(source_id, target_id)

func unlink_elements(source_id: String, target_id: String) -> void:
	_links.unlink_elements(source_id, target_id)

func _unlink_all(id: String) -> void:
	_links._unlink_all(id)

func _strip_link(other_id: String, key: String, id: String) -> void:
	_links._strip_link(other_id, key, id)

func link_segments() -> Array:
	return _links.link_segments()

func selection() -> Array:
	return _selection.selection()

func selection_size() -> int:
	return _selection.selection_size()

func is_selected(id: String) -> bool:
	return _selection.is_selected(id)

func set_selection(ids: Array) -> void:
	_selection.set_selection(ids)

func select_only(id: String) -> void:
	_selection.select_only(id)

func toggle_selection(id: String) -> void:
	_selection.toggle_selection(id)

func add_to_selection(ids: Array) -> void:
	_selection.add_to_selection(ids)

func clear_selection() -> void:
	_selection.clear_selection()

func select_all() -> void:
	_selection.select_all()

func invert_selection() -> void:
	_selection.invert_selection()

func select_same_kind() -> void:
	_selection.select_same_kind()

func expand_selection_to_groups() -> void:
	_selection.expand_selection_to_groups()

func selection_bounds() -> Rect2:
	return _selection.selection_bounds()

func group_selection() -> void:
	_selection.group_selection()

func ungroup_selection() -> void:
	_selection.ungroup_selection()

func copy_selection() -> int:
	return _selection.copy_selection()

func cut_selection() -> int:
	return _selection.cut_selection()

func clipboard_size() -> int:
	return _selection.clipboard_size()

func paste(gx: float = INF, gy: float = INF) -> Array:
	return _selection.paste(gx, gy)

func duplicate_selection() -> Array:
	return _selection.duplicate_selection()

func set_layer_for_selection(layer_index: int) -> void:
	_meta.set_layer_for_selection(layer_index)

func bring_to_front() -> void:
	_selection.bring_to_front()

func send_to_back() -> void:
	_selection.send_to_back()

func bring_forward() -> void:
	_selection.bring_forward()

func send_backward() -> void:
	_selection.send_backward()

func _reorder_selection(forward: bool, extreme: bool) -> void:
	_selection._reorder_selection(forward, extreme)

func _resequence_z() -> void:
	_selection._resequence_z()

func set_layer_visible(layer_index: int, visible: bool) -> void:
	_meta.set_layer_visible(layer_index, visible)

func set_layer_locked(layer_index: int, locked: bool) -> void:
	_meta.set_layer_locked(layer_index, locked)

func rename_layer(layer_index: int, name: String) -> void:
	_meta.rename_layer(layer_index, name)

func add_layer(display_name: String = "") -> int:
	return _meta.add_layer(display_name)

func remove_layer(layer_id: int, migrate_to: int = -1) -> bool:
	return _meta.remove_layer(layer_id, migrate_to)

func _layer_exists_in(layers: Array, layer_id: int) -> bool:
	return _meta._layer_exists_in(layers, layer_id)

func move_layer_up(layer_id: int) -> bool:
	return _meta.move_layer_up(layer_id)

func move_layer_down(layer_id: int) -> bool:
	return _meta.move_layer_down(layer_id)

func _swap_layer(layer_id: int, delta: int) -> bool:
	return _meta._swap_layer(layer_id, delta)

func align_selection(mode: String) -> void:
	_selection.align_selection(mode)

func distribute_selection(horizontal: bool) -> void:
	_selection.distribute_selection(horizontal)

func is_dirty() -> bool:
	return _dirty


func mark_saved() -> void:
	_set_dirty(false)


func _set_dirty(value: bool) -> void:
	if _dirty == value:
		return
	_dirty = value
	dirty_changed.emit(_dirty)

