extends Control

## Tutoriel intégré de l'éditeur de carte (P1.13 du bilan 3D/UI-UX, façon
## The Sims : parcours guidé en 5 étapes, non modal).
##
## La carte d'étape vit en bas-centre ; l'overlay lui-même ne capture JAMAIS
## la souris (canevas et palettes restent utilisables pendant le parcours),
## seuls les boutons du tutoriel sont cliquables. Un surlignage doré peut
## cibler un contrôle de l'éditeur (`set_target`).
##
## Progression persistée dans `user://tutorials.json` (persistance atomique
## `core/persistence/game_storage.gd`).

const GameStorage := preload("res://scripts/core/persistence/game_storage.gd")

const FLAGS_PATH := "user://tutorials.json"
const EDITOR_KEY := "editorTourDone"

signal step_changed(index: int, total: int)
signal finished(skipped: bool)

const STEPS := [
	{
		"title": "🎓 Bienvenue dans l'éditeur de carte",
		"body": "Ce tour d'horizon prend 30 secondes. Tu pourras le rejouer à\ntout moment depuis le menu Échap (Échap ou bouton ☰).",
		"target": "",
	},
	{
		"title": "1 · La palette d'outils",
		"body": "À gauche : tous les outils de construction. Chaque bouton affiche\nson raccourci en coin — l'outil Sélection est sur la touche V.",
		"target": "tools",
	},
	{
		"title": "2 · Tracer un chemin",
		"body": "Choisis « Chemin procédural » (P) ou « Pinceau chemin », puis\nglisse sur le terrain : le tracé s'adapte au relief.",
		"target": "tools",
	},
	{
		"title": "3 · Sculpter le relief",
		"body": "L'outil « Relief » (U) soulève le terrain : garde le clic enfonce\net peins une colline, une cuvette, une falaise…",
		"target": "tools",
	},
	{
		"title": "4 · Les panneaux de droite",
		"body": "Inspecteur, Calques et Monde contrôlent les objets, la visibilite\net les zones. C'est fini — pose des murs, de l'eau, des toits…\nEnregistre avec Ctrl+S. Bonne création ! 🏰",
		"target": "panels",
	},
]

var _index := 0
var _card: PanelContainer
var _title_lbl: Label
var _body_lbl: Label
var _progress_lbl: Label
var _btn_next: Button
var _btn_skip: Button
var _target: Control = null

## Lit l'état d'avancement du tutoriel éditeur.
static func is_editor_done() -> bool:
	var flags = GameStorage.load_json(FLAGS_PATH)
	return bool((flags as Dictionary).get(EDITOR_KEY, false)) if flags is Dictionary else false

## Marque le tutoriel éditeur comme terminé (jamais rejoué automatiquement).
static func mark_editor_done() -> void:
	var flags: Dictionary = {}
	var loaded = GameStorage.load_json(FLAGS_PATH)
	if loaded is Dictionary:
		flags = loaded
	flags[EDITOR_KEY] = true
	GameStorage.save_json(FLAGS_PATH, flags)

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_card()
	show_step(0)

func _build_card() -> void:
	_card = PanelContainer.new()
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_card.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_card.offset_left = -300.0
	_card.offset_right = 300.0
	_card.offset_top = -176.0
	_card.offset_bottom = -18.0
	_card.z_index = 300
	var style := StyleBoxFlat.new()
	style.bg_color = ThemeColors.SURFACE_DOCK
	style.border_color = ThemeColors.GOLD
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_left = 20.0
	style.content_margin_right = 20.0
	style.content_margin_top = 14.0
	style.content_margin_bottom = 14.0
	_card.add_theme_stylebox_override("panel", style)
	add_child(_card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(col)

	_title_lbl = Label.new()
	_title_lbl.add_theme_color_override("font_color", ThemeColors.GOLD_LIGHT)
	_title_lbl.add_theme_font_size_override("font_size", 18)
	_title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_title_lbl)

	_body_lbl = Label.new()
	_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_lbl.add_theme_color_override("font_color", ThemeColors.TEXT)
	_body_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_body_lbl)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(row)

	_progress_lbl = Label.new()
	_progress_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_progress_lbl.add_theme_color_override("font_color", ThemeColors.TEXT_MUTED)
	_progress_lbl.add_theme_font_size_override("font_size", 12)
	_progress_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_progress_lbl)

	_btn_skip = Button.new()
	_btn_skip.text = "Passer"
	_btn_skip.theme_type_variation = &"GhostButton"
	_btn_skip.pressed.connect(func(): finish(true))
	row.add_child(_btn_skip)

	_btn_next = Button.new()
	_btn_next.text = "Suivant →"
	_btn_next.theme_type_variation = &"AccentButton"
	_btn_next.pressed.connect(_advance)
	row.add_child(_btn_next)

## Surlignage optionnel d'un contrôle de l'éditeur (bordure dorée animée).
func set_target(target: Control) -> void:
	_target = target if is_instance_valid(target) else null
	set_process(_target != null)
	queue_redraw()

func show_step(index: int) -> void:
	_index = clampi(index, 0, STEPS.size() - 1)
	var step: Dictionary = STEPS[_index]
	_title_lbl.text = str(step.get("title", ""))
	_body_lbl.text = str(step.get("body", ""))
	_progress_lbl.text = "Étape %d / %d" % [_index + 1, STEPS.size()]
	_btn_next.text = "Terminer ✓" if _index == STEPS.size() - 1 else "Suivant →"
	step_changed.emit(_index, STEPS.size())

func _advance() -> void:
	if _index >= STEPS.size() - 1:
		finish(false)
		return
	show_step(_index + 1)

## Termine le parcours (terminé ou passé) et masque la carte.
func finish(skipped: bool) -> void:
	mark_editor_done()
	visible = false
	finished.emit(skipped)

func _process(_delta: float) -> void:
	# Suit le contrôle surligné (déplacements de panneaux compris).
	if _target != null and not is_instance_valid(_target):
		_target = null
		set_process(false)
	queue_redraw()

func _draw() -> void:
	if _target == null or not is_instance_valid(_target):
		return
	var rect := _target.get_global_rect()
	var local := Rect2(rect.position - global_position, rect.size).grow(4.0)
	draw_style_box(_corner_box(), local)

func _corner_box() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0, 0, 0, 0)
	box.border_color = ThemeColors.GOLD
	box.set_border_width_all(2)
	box.set_corner_radius_all(8)
	return box
