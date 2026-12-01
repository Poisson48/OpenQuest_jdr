class_name UiStyle2D
extends RefCounted

## Socle de style de l'interface 2D « Atelier » (charte docs/UI_2D_CHARTE.md).
##
## Toutes les fonctions sont statiques : les autres chantiers (éditeur 2D,
## panneaux, session) les appellent directement via `UiStyle2D.<helper>`.
## Aucune dépendance circulaire : ce script ne référence que des ressources
## (thème, polices, SVG) et les jetons de couleur recopiés ci-dessous.
##
## Jetons : miroir de docs/UI_2D_CHARTE.md §2.1. ThemeColors reste la source
## pour le reste du jeu ; ces constantes évitent un couplage autoload dans les
## helpers (utilisables en test headless et depuis n'importe quelle scène).

# --- Jetons de couleur (charte §2.1) ---------------------------------------
const SURFACE_DEEP := Color("140f0b")
const SURFACE_SUNKEN := Color("1a1410")
const SURFACE_CARD := Color("241c14")
const SURFACE_RAISED := Color("2f2618")
const HAIRLINE := Color("3a2f21")
const BORDER := Color("4a3c2a")
const GOLD := Color("c9a227")
const GOLD_LIGHT := Color("e8c547")
const GOLD_DIM := Color("8f7a3f")
const TEXT := Color("e8dcc8")
const TEXT_MUTED := Color("9a8870")
const TEXT_FAINT := Color("7a6a55")
const SUCCESS := Color("44aa99")
const WARNING := Color("d9a441")
const DANGER := Color("cc4444")
const ALERT := Color("e07a3f")

# --- Grille d'espacement (charte §2.3) -------------------------------------
const SP_XS := 4
const SP_SM := 8
const SP_MD := 12
const SP_LG := 16
const SP_XL := 24

const ICON_DIR := "res://assets/icons/ui/"
const FONT_REGULAR := "res://assets/fonts/AlegreyaSans-Regular.ttf"
const FONT_MEDIUM := "res://assets/fonts/AlegreyaSans-Medium.ttf"
const FONT_BOLD := "res://assets/fonts/AlegreyaSans-Bold.ttf"
const FONT_CINZEL := "res://assets/fonts/Cinzel-Variable.ttf"

const ICON_SIZE := 20

## Cache des textures d'icônes (clé = nom sans extension).
static var _icon_cache: Dictionary = {}
## Cache des polices chargées (clé = chemin res://).
static var _font_cache: Dictionary = {}

# ===========================================================================
# Icônes
# ===========================================================================

## Texture d'une icône Lucide embarquée (`res://assets/icons/ui/<name>.svg`).
## Renvoie null (et log un avertissement) si l'icône n'existe pas.
static func icon(icon_name: String) -> Texture2D:
	var key := icon_name.strip_edges()
	if _icon_cache.has(key):
		return _icon_cache[key]
	var path := ICON_DIR + key + ".svg"
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	if tex == null:
		push_warning("UiStyle2D : icône introuvable « %s »" % key)
		if key != "circle" and ResourceLoader.exists(ICON_DIR + "circle.svg"):
			tex = load(ICON_DIR + "circle.svg") as Texture2D
	_icon_cache[key] = tex
	return tex

## TextureRect prêt à l'emploi (taille logique `size`, teinté `color`).
static func icon_rect(icon_name: String, size: int = 18, color: Color = TEXT) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = icon(icon_name)
	rect.custom_minimum_size = Vector2(size, size)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.modulate = color
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return rect

## Applique icône + couleurs d'icône (normal / hover / pressed / disabled).
static func apply_icon(button: Button, icon_name: String) -> void:
	if button == null:
		return
	button.icon = icon(icon_name)
	button.add_theme_constant_override("icon_max_width", ICON_SIZE)
	button.add_theme_color_override("icon_normal_color", TEXT_MUTED)
	button.add_theme_color_override("icon_hover_color", GOLD_LIGHT)
	button.add_theme_color_override("icon_pressed_color", GOLD_LIGHT)
	button.add_theme_color_override("icon_disabled_color", TEXT_FAINT)
	button.add_theme_color_override("icon_focus_color", GOLD_LIGHT)

## Bouton carré 34 px, icône seule, infobulle (+ raccourci éventuel).
static func icon_button(icon_name: String, tooltip: String, kbd: String = "") -> Button:
	var button := Button.new()
	button.theme_type_variation = &"IconButton"
	button.custom_minimum_size = Vector2(34, 34)
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.tooltip_text = _tooltip(tooltip, kbd)
	apply_icon(button, icon_name)
	return button

## Bouton du rail d'outils : hauteur 40 px, contenu aligné à gauche.
## Note : l'alignement du texte n'est pas thémable dans Godot → il est posé ici.
static func rail_button(text: String, icon_name: String, shortcut: String = "") -> Button:
	var button := Button.new()
	button.theme_type_variation = &"RailButton"
	button.custom_minimum_size = Vector2(0, 40)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.text = text
	button.tooltip_text = _tooltip(text, shortcut)
	apply_icon(button, icon_name)
	return button

## Bouton segmenté (toggle) : à utiliser dans une HBox de segments.
static func segmented_button(text: String, icon_name: String = "", pressed: bool = false) -> Button:
	var button := Button.new()
	button.theme_type_variation = &"SegmentedButton"
	button.toggle_mode = true
	button.button_pressed = pressed
	button.custom_minimum_size = Vector2(0, 32)
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.text = text
	if not icon_name.is_empty():
		apply_icon(button, icon_name)
	return button

# ===========================================================================
# Conteneurs / cartes
# ===========================================================================

## Carte de section (`CardPanel`). Si `parent` est fourni, la carte y est ajoutée.
static func card(parent: Node = null) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"CardPanel"
	if parent != null:
		parent.add_child(panel)
	return panel

## Pastille autonome (`PillPanel`) : panneau arrondi hairline, padding 10×5.
## Utile pour les pills flottantes du stage (dimensions, zoom, hint d'outil).
static func pill_panel(parent: Node = null) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"PillPanel"
	if parent != null:
		parent.add_child(panel)
	return panel

## Parchemin (`ParchmentPanel`) : fond chaud + liseré or + ombre douce.
## Utile pour la fiche objet et les encarts narratifs.
static func parchment_panel(parent: Node = null) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"ParchmentPanel"
	if parent != null:
		parent.add_child(panel)
	return panel

## Section : eyebrow (MAJUSCULES, optionnel) + titre Cinzel, dans un VBox.
static func section(parent: Container, title: String, eyebrow: String = "") -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", SP_SM)
	if parent != null:
		parent.add_child(box)
	if not eyebrow.is_empty():
		var eyebrow_label := Label.new()
		eyebrow_label.theme_type_variation = &"EyebrowLabel"
		eyebrow_label.text = eyebrow.to_upper()
		box.add_child(eyebrow_label)
	var heading := Label.new()
	heading.theme_type_variation = &"HeadingLabel"
	heading.text = title
	box.add_child(heading)
	return box

## Séparateur hairline 1 px, extensible horizontalement.
static func divider(parent: Container = null) -> Control:
	var line := ColorRect.new()
	line.color = HAIRLINE
	line.custom_minimum_size = Vector2(0, 1)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent != null:
		parent.add_child(line)
	return line

## Rangée libellé (droite, muted) + contrôle extensible.
static func field_row(label_text: String, control: Control, label_width: int = 92) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", SP_SM)
	var label := Label.new()
	label.theme_type_variation = &"FieldLabel"
	label.text = label_text
	label.custom_minimum_size = Vector2(label_width, 0)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	if control != null:
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(control)
	return row

# ===========================================================================
# Petits éléments
# ===========================================================================

## Touche de raccourci (`KbdLabel` : pastille hairline, 11 px Medium).
static func kbd(text: String) -> Label:
	var label := Label.new()
	label.theme_type_variation = &"KbdLabel"
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return label

## Pastille de statut. `tone` : neutral | success | warning | danger.
static func status_pill(text: String, tone: String = "neutral") -> PanelContainer:
	var pill := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.corner_radius_top_left = 8
	style.corner_radius_top_right = 8
	style.corner_radius_bottom_left = 8
	style.corner_radius_bottom_right = 8
	style.content_margin_left = SP_SM
	style.content_margin_right = SP_SM
	style.content_margin_top = 3.0
	style.content_margin_bottom = 3.0
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	var tone_color := TEXT_MUTED
	match tone:
		"success":
			tone_color = SUCCESS
		"warning":
			tone_color = WARNING
		"danger":
			tone_color = DANGER
		_:
			tone_color = TEXT_MUTED
	var tinted := tone_color
	tinted.a = 0.14
	style.bg_color = SURFACE_RAISED if tone == "neutral" else tinted
	var border_tinted := tone_color
	border_tinted.a = 0.45 if tone != "neutral" else 1.0
	style.border_color = HAIRLINE if tone == "neutral" else border_tinted
	pill.add_theme_stylebox_override("panel", style)
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := Label.new()
	label.name = "PillLabel"
	label.text = text
	label.add_theme_font_override("font", font_medium())
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", tone_color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(label)
	return pill

## Bloc « état vide » : icône + titre + phrase d'aide, centré.
static func empty_state(icon_name: String, title: String, hint: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", SP_SM)
	var glyph := icon_rect(icon_name, 32, GOLD_DIM)
	glyph.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(glyph)
	var title_label := Label.new()
	title_label.theme_type_variation = &"HeadingLabel"
	title_label.text = title
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title_label)
	if not hint.is_empty():
		var hint_label := Label.new()
		hint_label.theme_type_variation = &"CaptionLabel"
		hint_label.text = hint
		hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(hint_label)
	return box

# ===========================================================================
# Dialogues
# ===========================================================================

## Applique le style « Atelier » à un AcceptDialog (panneau, bouton OK accentué).
static func style_dialog(dialog: AcceptDialog) -> void:
	if dialog == null:
		return
	dialog.add_theme_stylebox_override("panel", _dialog_stylebox())
	dialog.add_theme_constant_override("buttons_separation", SP_SM)
	var message := dialog.get_label()
	if message != null:
		message.add_theme_color_override("font_color", TEXT)
		message.add_theme_font_size_override("font_size", 15)
		message.add_theme_font_override("font", font_regular())
	var ok := dialog.get_ok_button()
	if ok != null:
		ok.theme_type_variation = &"AccentButton"
		ok.custom_minimum_size = Vector2(0, 32)
		ok.add_theme_font_size_override("font_size", 15)
	if dialog is ConfirmationDialog:
		var cancel := (dialog as ConfirmationDialog).get_cancel_button()
		if cancel != null:
			cancel.theme_type_variation = &"GhostButton"
			cancel.custom_minimum_size = Vector2(0, 32)
			cancel.add_theme_font_size_override("font_size", 15)

## Style des FileDialog (import/export) : panneau sombre + boutons cohérents.
static func style_file_dialog(dialog: FileDialog) -> void:
	if dialog == null:
		return
	style_dialog(dialog)
	dialog.add_theme_font_size_override("font_size", 15)
	dialog.add_theme_color_override("font_color", TEXT)
	dialog.min_size = Vector2(maxf(dialog.min_size.x, 640.0), maxf(dialog.min_size.y, 420.0))

# ===========================================================================
# Onglets
# ===========================================================================

## Applique une icône Lucide à chaque onglet d'un TabContainer (dans l'ordre).
## `icons` est volontairement un Array simple : un Array[String] comme un
## Array littéral sont acceptés.
static func apply_tab_icons(tabs: TabContainer, icons: Array) -> void:
	if tabs == null:
		return
	var count := mini(tabs.get_tab_count(), icons.size())
	for index in range(count):
		var icon_name := str(icons[index])
		if not icon_name.is_empty():
			tabs.set_tab_icon(index, icon(icon_name))

# ===========================================================================
# Polices
# ===========================================================================

## Police Alegreya Sans Regular (chargée une fois).
static func font_regular() -> Font:
	return _font(FONT_REGULAR)

## Police Alegreya Sans Medium (eyebrows, pastilles, kbd).
static func font_medium() -> Font:
	return _font(FONT_MEDIUM)

## Police Alegreya Sans Bold.
static func font_bold() -> Font:
	return _font(FONT_BOLD)

## Police Cinzel variable, graisse réglable (600 = Heading, 700 = Display).
static func font_cinzel(weight: float = 600.0) -> FontVariation:
	var variation := FontVariation.new()
	variation.base_font = _font(FONT_CINZEL)
	variation.variation_opentype = { "wght": weight }
	return variation

static func _font(path: String) -> Font:
	if _font_cache.has(path):
		return _font_cache[path]
	var font: Font = null
	if ResourceLoader.exists(path):
		font = load(path) as Font
	if font == null:
		push_warning("UiStyle2D : police introuvable « %s »" % path)
	_font_cache[path] = font
	return font

# ===========================================================================
# Mappings sémantiques (aucun emoji dans le chrome)
# ===========================================================================

const TOOL_ICONS := {
	"select": "mouse-pointer-2",
	"pan": "hand",
	"paint": "paintbrush",
	"bucket": "paint-bucket",
	"marker": "map-pin",
	"note": "sticky-note",
	"prop": "image",
	"token": "user-round",
	"zone": "circle",
	"zone_rect": "square",
	"zone_poly": "pentagon",
	"effect": "zap",
	"link": "link-2",
	"template": "layout-template",
	"door": "door-open",
	"fog": "eye",
	"fog_reveal": "eye",
	"fog_hide": "eye-off",
	"measure": "ruler",
	"erase": "trash-2",
	"area": "house",
	"wall": "brick-wall",
	"platform": "layers",
	"light": "lightbulb",
}

const MARKER_ICONS := {
	"party": "users",
	"npc": "user-round",
	"poi": "map-pin",
	"danger": "alert-triangle",
	"treasure": "gem",
	"exit": "door-open",
	"capital": "crown",
	"city": "building-2",
	"dungeon": "landmark",
	"quest": "scroll-text",
	"camp": "tent",
	"ruin": "landmark",
	"detective": "search",
	"suspect": "user-round",
	"evidence": "paperclip",
	"witness": "message-square",
	"crime": "flame",
}

const EFFECT_ICONS := {
	"fire": "flame",
	"smoke": "cloud",
	"magic": "sparkles",
	"rain": "droplets",
}

const AREA_CATEGORY_ICONS := {
	"building": "house",
	"shop": "store",
	"poi": "star",
	"exit": "arrow-right",
	"nature": "trees",
}

## Icône d'outil de l'éditeur (`MapEditorTools` ids).
static func tool_icon(tool_id: String) -> String:
	return str(TOOL_ICONS.get(tool_id, "mouse-pointer-2"))

## Icône d'un marqueur narratif (`MapData.MARKERS` ids).
static func marker_icon(marker_type: String) -> String:
	return str(MARKER_ICONS.get(marker_type, "map-pin"))

## Icône d'un preset d'effet (`MapEffectPresets` ids).
static func effect_icon(preset_id: String) -> String:
	return str(EFFECT_ICONS.get(preset_id, "zap"))

## Icône d'une catégorie de lieu (`MapData.AREA_CATEGORIES` ids).
static func area_category_icon(category_id: String) -> String:
	return str(AREA_CATEGORY_ICONS.get(category_id, "map-pin"))

# ===========================================================================
# Interne
# ===========================================================================

static func _tooltip(text: String, kbd_text: String) -> String:
	if kbd_text.is_empty():
		return text
	return "%s\n%s" % [text, kbd_text]

static func _dialog_stylebox() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(SURFACE_CARD, 0.98)
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = GOLD
	style.corner_radius_top_left = 12
	style.corner_radius_top_right = 12
	style.corner_radius_bottom_left = 12
	style.corner_radius_bottom_right = 12
	style.content_margin_left = 20.0
	style.content_margin_right = 20.0
	style.content_margin_top = 16.0
	style.content_margin_bottom = 16.0
	style.shadow_color = Color(0, 0, 0, 0.35)
	style.shadow_size = 10
	style.shadow_offset = Vector2(0, 3)
	return style
