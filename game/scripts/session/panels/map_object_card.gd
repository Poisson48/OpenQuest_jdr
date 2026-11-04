extends Control
class_name MapObjectCard

## Carte « objet » de la session : un lieu interactif peut révéler un objet
## (nom + description + image) sans quitter la carte.
## Structure dans `scenes/session/panels/map_object_card.tscn`.
##
## Même parti pris que `CharacterSheet` : un voile cliquable, un panneau centré,
## Échap ferme. Le z_index de la scène (85) le place au-dessus du HUD joueur
## immersif (40/45/50) et de la fiche (80).

signal closed

const PLACEHOLDER := "Aucune illustration."

@onready var _dim: ColorRect = %Dim
@onready var _title: Label = %LblTitle
@onready var _art: TextureRect = %Art
@onready var _no_art: Label = %LblNoArt
@onready var _body: RichTextLabel = %LblBody

var _card: Dictionary = {}

func _ready() -> void:
	visible = false
	%BtnClose.pressed.connect(close)
	%BtnFooterClose.pressed.connect(close)
	_dim.gui_input.connect(_on_dim_input)

func open(card: Dictionary) -> void:
	if not is_node_ready():
		await ready
	_card = card.duplicate(true)
	var label := str(_card.get("label", "")).strip_edges()
	_title.text = label if not label.is_empty() else "Objet"
	var text := str(_card.get("text", "")).strip_edges()
	_body.text = text if not text.is_empty() else "Aucune description."
	_load_art(str(_card.get("image", "")).strip_edges())
	visible = true
	move_to_front()
	%BtnFooterClose.grab_focus()

func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()

func is_open() -> bool:
	return visible

## Charge l'illustration : texture importée si elle existe, sinon repli sur le
## découpage portrait (PNG hors import), sinon placeholder.
func _load_art(path: String) -> void:
	_art.texture = null
	_no_art.visible = true
	_no_art.text = PLACEHOLDER
	if path.is_empty():
		return
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		var res = load(path)
		if res is Texture2D:
			tex = res
	# Repli hors import (PNG copié dans user://) : on n'essaie de le lire que
	# s'il existe vraiment, pour ne pas polluer la sortie d'erreurs.
	if tex == null and MapData.has_method("load_token_portrait") \
			and (ResourceLoader.exists(path) or FileAccess.file_exists(path)):
		tex = MapData.load_token_portrait(path, Color(0.15, 0.12, 0.1), 512)
	if tex == null:
		_no_art.text = "Illustration introuvable."
		return
	_art.texture = tex
	_no_art.visible = false

func _on_dim_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		close()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()

# ---------------------------------------------------------------------------
# Introspection (tests de session)
# ---------------------------------------------------------------------------

func describe() -> Dictionary:
	return {
		"open": visible,
		"label": _title.text if _title != null else "",
		"text": _body.text if _body != null else "",
		"has_image": _art != null and _art.texture != null,
		"image_path": str(_card.get("image", "")),
	}
