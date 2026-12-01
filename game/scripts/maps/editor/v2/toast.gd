extends PanelContainer

## Toast d'éditeur — bandeau court animé au-dessus de la vue, feedback visuel
## des actions (P1 « toasts animés » du bilan 3D/UI-UX, façon Sims/CS : le
## message d'action devient une bulle qui apparaît puis s'efface).
##
## Idempotent : un texte identique déjà affiché ne relance pas l'animation
## (un appui-glissé qui met souvent à jour son statut fait vivre le bandeau
## sans clignoter). Le panneau ignore la souris.

const DURATION_DEFAULT := 2.2

var _label: Label
var _tween: Tween

func _init() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = ThemeColors.SURFACE_DOCK
	style.border_color = ThemeColors.GOLD
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 16.0
	style.content_margin_right = 16.0
	style.content_margin_top = 9.0
	style.content_margin_bottom = 9.0
	add_theme_stylebox_override("panel", style)

	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_color_override("font_color", ThemeColors.TEXT)
	add_child(_label)

	mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate.a = 0.0
	visible = false

## Affiche (ou remplace) le texte du toast avec un fondu.
## `false` si le texte affiché est déjà identique (pas de relance).
func show_text(text: String, duration: float = DURATION_DEFAULT) -> bool:
	var body := text.strip_edges()
	if body.is_empty():
		return false
	if visible and _label.text == body:
		return false
	_label.text = body
	visible = true
	if _tween != null and _tween.is_valid():
		_tween.kill()
	modulate.a = 0.0
	_tween = create_tween()
	_tween.tween_property(self, "modulate:a", 1.0, 0.16)
	_tween.tween_interval(maxf(0.1, duration))
	_tween.tween_property(self, "modulate:a", 0.0, 0.35)
	_tween.tween_callback(_hide_now)
	return true

## Coupe immédiatement le toast (fermeture d'éditeur, changement de contexte).
func hide_now() -> void:
	_hide_now()

func _hide_now() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	visible = false
	modulate.a = 0.0
