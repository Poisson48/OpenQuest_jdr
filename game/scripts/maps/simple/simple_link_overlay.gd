extends Control

## Overlay de dessin des liens orientés entre éléments de la carte 2D simple.
##
## Purement décoratif : il ne gère ni la souris ni les données. L'éditeur lui
## fournit le document (`set_document`) et le renderer (`set_renderer`, un
## `InteractiveMap`) ; les positions sont converties au vol pour suivre le
## pan et le zoom, et l'overlay se redessine tout seul quand la vue bouge.
##
## Sans renderer (tests headless), la conversion utilise une taille de case
## par défaut (`DEFAULT_CELL`) et un pan nul : `link_pixels()` reste donc
## déterministe et testable.

const DEFAULT_CELL := 16
const COLOR_LINK := Color(0.95, 0.78, 0.28, 0.92)
const COLOR_LINK_DARK := Color(0.12, 0.09, 0.05, 0.55)
const COLOR_SELECTED := Color(0.98, 0.94, 0.72, 1.0)
const COLOR_PENDING := Color(0.45, 0.85, 0.95, 0.95)
const LINE_WIDTH := 2.0
const ARROW_SIZE := 8.0

## Kinds dont `x`/`y` désignent le coin de la case (les autres sont centrés).
const CELL_KINDS := [
	"token", "marker", "note", "link", "zone", "effect",
]

var doc = null
var imap: Control = null
var show_links: bool = true

var _selected_ids: Array = []
var _pending_source_id: String = ""
var _draw_count: int = 0
var _last_cell_size: int = -1
var _last_pan: Vector2 = Vector2(INF, INF)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

# ===========================================================================
# Branchements
# ===========================================================================

func set_document(p_doc) -> void:
	doc = p_doc
	queue_redraw()

func set_renderer(p_imap: Control) -> void:
	imap = p_imap
	_last_cell_size = -1
	_last_pan = Vector2(INF, INF)
	queue_redraw()

func set_links_visible(on: bool) -> void:
	show_links = on
	queue_redraw()

func links_visible() -> bool:
	return show_links

func set_selected_ids(ids: Array) -> void:
	_selected_ids = ids.duplicate()
	queue_redraw()

func set_pending_source(element_id: String) -> void:
	_pending_source_id = element_id
	queue_redraw()

func pending_source_id() -> String:
	return _pending_source_id

func selected_ids() -> Array:
	return _selected_ids.duplicate()

func refresh() -> void:
	queue_redraw()

func get_draw_count() -> int:
	return _draw_count

# ===========================================================================
# Géométrie (testable)
# ===========================================================================

## Segments logiques du document (coordonnées en cases) :
## [{from, to, fromId, toId}] — délégué au document.
func link_segments() -> Array:
	if doc == null:
		return []
	return doc.link_segments()

## Segments convertis en pixels écran, prêts à dessiner.
func link_pixels() -> Array:
	var out: Array = []
	if doc == null:
		return out
	for segment_variant in link_segments():
		var segment: Dictionary = segment_variant
		var from_id := str(segment.get("fromId", ""))
		var to_id := str(segment.get("toId", ""))
		out.append({
			"from": element_screen_position(from_id, segment.get("from", Vector2.ZERO)),
			"to": element_screen_position(to_id, segment.get("to", Vector2.ZERO)),
			"fromId": from_id,
			"toId": to_id,
		})
	return out

## Centre écran d'un élément à partir de sa position grille.
func element_screen_position(element_id: String, grid_pos: Vector2) -> Vector2:
	var is_cell := _is_cell_kind(element_id)
	if imap != null and is_instance_valid(imap):
		if is_cell:
			return imap.grid_to_screen(grid_pos.x, grid_pos.y)
		var cs := float(imap.get_cell_size())
		return imap.pan_offset + grid_pos * cs
	if is_cell:
		return (grid_pos + Vector2(0.5, 0.5)) * float(DEFAULT_CELL)
	return grid_pos * float(DEFAULT_CELL)

func _is_cell_kind(element_id: String) -> bool:
	if doc == null:
		return true
	var elem: Dictionary = doc.get_element(element_id)
	return str(elem.get("kind", "")) in CELL_KINDS

## Vrai si l'élément fait partie de la sélection courante.
func is_selected(element_id: String) -> bool:
	return _selected_ids.has(element_id)

# ===========================================================================
# Dessin
# ===========================================================================

## Suit le pan / le zoom du renderer (pas de signal de pan côté InteractiveMap).
func _process(_delta: float) -> void:
	if imap == null or not is_instance_valid(imap) or not is_visible_in_tree():
		return
	var cs := int(imap.get_cell_size())
	var pan: Vector2 = imap.pan_offset
	if cs != _last_cell_size or not pan.is_equal_approx(_last_pan):
		_last_cell_size = cs
		_last_pan = pan
		queue_redraw()

func _draw() -> void:
	_draw_count += 1
	if not show_links or doc == null:
		return
	for pixel_variant in link_pixels():
		var pixel: Dictionary = pixel_variant
		var from: Vector2 = pixel.get("from", Vector2.ZERO)
		var to: Vector2 = pixel.get("to", Vector2.ZERO)
		var highlighted := is_selected(str(pixel.get("fromId", ""))) \
			or is_selected(str(pixel.get("toId", "")))
		_draw_arrow(from, to, highlighted)
	_draw_pending_source()

func _draw_arrow(from: Vector2, to: Vector2, highlighted: bool) -> void:
	var delta := to - from
	var length := delta.length()
	if length < 1.0:
		return
	var dir := delta / length
	var width := LINE_WIDTH + (1.0 if highlighted else 0.0)
	# Sous-couche sombre : lisible sur carte claire comme sombre.
	draw_line(from, to, COLOR_LINK_DARK, width + 2.0)
	draw_line(from, to, COLOR_SELECTED if highlighted else COLOR_LINK, width)

	var tip := to
	var back := to - dir * maxf(ARROW_SIZE, minf(ARROW_SIZE, length * 0.4))
	var side := Vector2(-dir.y, dir.x) * (ARROW_SIZE * 0.55)
	var color := COLOR_SELECTED if highlighted else COLOR_LINK
	draw_colored_polygon(PackedVector2Array([
		tip, back + side, back - side,
	]), color)
	# Petit point sur l'origine pour distinguer le sens source → cible.
	draw_circle(from, maxf(2.0, width), COLOR_SELECTED if highlighted else COLOR_LINK)

## Halo sur la source d'un lien en cours de création.
func _draw_pending_source() -> void:
	if _pending_source_id.is_empty() or doc == null:
		return
	var elem: Dictionary = doc.get_element(_pending_source_id)
	if elem.is_empty():
		return
	var pos := element_screen_position(_pending_source_id, Vector2(
		float(elem.get("x", 0.0)), float(elem.get("y", 0.0))))
	var radius := float(DEFAULT_CELL) * 0.5
	if imap != null and is_instance_valid(imap):
		radius = float(imap.get_cell_size()) * 0.6
	draw_arc(pos, radius, 0.0, TAU, 24, COLOR_PENDING, 2.0)
	draw_circle(pos, 3.0, COLOR_PENDING)
