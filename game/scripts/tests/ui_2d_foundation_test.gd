extends SceneTree

## Test headless du SOCLE UI 2D (charte docs/UI_2D_CHARTE.md §3/§4/§9).
##
## Vérifie : polices OFL chargées, thème enrichi (variations + polish),
## icônes Lucide résolues, helpers UiStyle2D instanciables sans erreur,
## mappings sémantiques non vides.
##
## Commande :
##   godot --headless --path game --user-data-dir .test_userdata_ui \
##     --script res://scripts/tests/ui_2d_foundation_test.gd

const THEME_PATH := "res://theme/openquest_theme.tres"

const FONT_PATHS := [
	"res://assets/fonts/AlegreyaSans-Regular.ttf",
	"res://assets/fonts/AlegreyaSans-Medium.ttf",
	"res://assets/fonts/AlegreyaSans-Bold.ttf",
	"res://assets/fonts/Cinzel-Variable.ttf",
]

## Liste minimale demandée par la charte (§3) + icônes utilisées par les
## mappings sémantiques et les variations du thème.
const REQUIRED_ICONS := [
	"mouse-pointer-2", "hand", "paintbrush", "paint-bucket", "map-pin", "sticky-note",
	"image", "user-round", "users", "circle", "square", "pentagon", "zap", "link-2",
	"layout-template", "door-open", "eye", "eye-off", "ruler", "grid-3x3", "arrow-left",
	"arrow-right", "save", "download", "upload", "chevron-down", "chevron-right",
	"more-horizontal", "x", "check", "trash-2", "undo-2", "redo-2", "zoom-in",
	"zoom-out", "maximize", "minimize-2", "sliders-horizontal", "layers", "map",
	"book-open", "history", "info", "alert-triangle", "sparkles", "message-square",
	"dice-5", "package", "search", "plus", "copy", "external-link", "keyboard",
	"help-circle", "move", "mouse-pointer-click", "panel-left", "panel-right",
	"settings-2", "lock", "unlock", "feather", "route", "flame", "cloud", "snowflake",
	"sun", "moon", "crosshair",
	# Mappings & catégories
	"house", "store", "star", "trees", "lightbulb", "brick-wall", "crown", "gem",
	"building-2", "tent", "landmark", "scroll-text", "paperclip", "droplets",
	# Chrome de session / lecture
	"play",
]

const LABEL_VARIATIONS := {
	"TitleLabel": 26,
	"HeadingLabel": 18,
	"SectionLabel": 13,
	"CaptionLabel": 13,
	"BadgeLabel": 12,
	"Chip": 12,
	"EyebrowLabel": 11,
	"FieldLabel": 13,
	"KbdLabel": 11,
	"HeaderMedium": 15,
}

const PANEL_VARIATIONS := [
	"CardPanel", "StagePanel", "StatusBar", "TooltipPanel",
	"DockPanel", "InsetPanel", "AlertPanel", "ToolbarPanel",
	"PillPanel", "ParchmentPanel",
]

const BUTTON_VARIATIONS := [
	"IconButton", "RailButton", "SegmentedButton",
	"AccentButton", "GhostButton", "ToolButton",
]

const TOOL_IDS := [
	"select", "pan", "token", "marker", "effect", "zone", "zone_rect", "zone_poly",
	"platform", "wall", "note", "light", "prop", "area", "paint", "bucket",
	"fog", "fog_hide", "link", "measure", "template", "erase",
]

const MARKER_TYPES := [
	"party", "npc", "poi", "danger", "treasure", "exit", "capital", "city",
	"dungeon", "quest", "camp", "ruin", "detective", "suspect", "evidence",
	"witness", "crime",
]

const EFFECT_IDS := ["fire", "smoke", "magic", "rain"]
const AREA_CATEGORIES := ["building", "shop", "poi", "exit", "nature"]

var _failures: Array[String] = []
var _passes := 0
var _theme: Theme

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	_check_fonts()
	_check_theme_typography()
	_check_theme_variations()
	_check_theme_polish()
	_check_icons()
	await _check_helpers()
	await _check_tab_icons_compact()
	_check_mappings()

	print("=== UI 2D FOUNDATION TEST ===")
	print("PASS=", _passes, " echecs=", _failures.size())
	print("ui_2d_foundation_test:%s" % ("FAIL" if not _failures.is_empty() else "PASS"))
	if _failures.is_empty():
		print("ALL_OK=true")
		quit(0)
	else:
		print("ALL_OK=false")
		for failure in _failures:
			print("  [FAIL] ", failure)
		quit(1)

# ===========================================================================
# Assertions
# ===========================================================================

func _expect(condition: bool, label: String) -> void:
	if condition:
		_passes += 1
		print("[PASS] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)

func _expect_gt(value: float, minimum: float, label: String) -> void:
	_expect(value > minimum, "%s (valeur=%s, min=%s)" % [label, value, minimum])

# ===========================================================================
# Polices
# ===========================================================================

func _check_fonts() -> void:
	for path in FONT_PATHS:
		_expect(FileAccess.file_exists(path), "police présente : " + path)
		var font: Font = load(path) as Font
		_expect(font != null, "police chargeable : " + path)
	_expect(FileAccess.file_exists("res://assets/fonts/OFL-Cinzel.txt"), "licence OFL Cinzel")
	_expect(FileAccess.file_exists("res://assets/fonts/OFL-AlegreyaSans.txt"), "licence OFL Alegreya Sans")
	_expect(FileAccess.file_exists("res://assets/icons/ui/LICENSE-LUCIDE.txt"), "licence ISC Lucide")

# ===========================================================================
# Thème
# ===========================================================================

func _check_theme_typography() -> void:
	_theme = load(THEME_PATH) as Theme
	_expect(_theme != null, "thème chargeable : " + THEME_PATH)
	if _theme == null:
		return
	_expect(_theme.default_font != null, "Theme.default_font non null")
	_expect(_theme.default_font_size == 16, "Theme.default_font_size = 16")
	_expect(_theme.default_font == load("res://assets/fonts/AlegreyaSans-Regular.ttf"),
		"default_font = Alegreya Sans Regular")
	for variation in LABEL_VARIATIONS.keys():
		var expected_size: int = int(LABEL_VARIATIONS[variation])
		_expect(_theme.has_font_size(&"font_size", StringName(variation)),
			"taille de police : %s" % variation)
		_expect(_theme.get_font_size(&"font_size", StringName(variation)) == expected_size,
			"%s font_size = %d" % [variation, expected_size])
		_expect(_theme.has_color(&"font_color", StringName(variation)),
			"couleur de texte : %s" % variation)
	# Titres en Cinzel (variable), Display 26 / Heading 18.
	for variation in ["TitleLabel", "HeadingLabel"]:
		var font: Font = _theme.get_font(&"font", StringName(variation))
		_expect(font is FontVariation, "%s utilise Cinzel (FontVariation)" % variation)
		if font is FontVariation:
			var base: Font = (font as FontVariation).base_font
			_expect(base != null and str(base.resource_path).ends_with("Cinzel-Variable.ttf"),
				"%s base = Cinzel-Variable.ttf" % variation)
			var variations: Dictionary = (font as FontVariation).variation_opentype
			_expect(variations.has("wght") or variations.has(2003265652),
				"%s graisse variable explicite" % variation)
	# Corps en Alegreya Sans.
	for variation in ["SectionLabel", "EyebrowLabel", "FieldLabel", "KbdLabel", "BadgeLabel"]:
		var font: Font = _theme.get_font(&"font", StringName(variation))
		_expect(font != null and str(font.resource_path).contains("AlegreyaSans"),
			"%s utilise Alegreya Sans" % variation)

func _check_theme_variations() -> void:
	if _theme == null:
		return
	for variation in PANEL_VARIATIONS:
		_expect(_theme.has_stylebox(&"panel", StringName(variation)),
			"variation panel : %s" % variation)
	for variation in BUTTON_VARIATIONS:
		_expect(_theme.has_stylebox(&"normal", StringName(variation)),
			"variation bouton normal : %s" % variation)
		_expect(_theme.has_stylebox(&"focus", StringName(variation)),
			"variation bouton focus : %s" % variation)
	# DangerButton garde ses couleurs (styles hérités de Button).
	_expect(_theme.has_color(&"font_color", &"DangerButton"), "variation DangerButton (couleur)")
	# Tooltip dédié.
	_expect(_theme.has_color(&"font_color", &"TooltipLabel"), "variation TooltipLabel")
	# Dialogues.
	_expect(_theme.has_stylebox(&"panel", &"AcceptDialog"), "AcceptDialog panneau stylé")
	_expect(_theme.has_stylebox(&"panel", &"ConfirmationDialog"), "ConfirmationDialog panneau stylé")
	_expect(_theme.has_stylebox(&"panel", &"FileDialog"), "FileDialog panneau stylé")
	_expect(_theme.has_stylebox(&"embedded_border", &"Window"), "Window bordure stylée")
	# Pastille autonome et parchemin (demandés par le chantier session 2D).
	var pill_panel := _theme.get_stylebox(&"panel", &"PillPanel") as StyleBoxFlat
	_expect(pill_panel != null, "variation panel : PillPanel")
	if pill_panel != null:
		_expect(pill_panel.corner_radius_top_left >= 9, "PillPanel rayon ≥ 9")
		_expect(pill_panel.content_margin_top >= 4.0, "PillPanel padding vertical")
		_expect(pill_panel.content_margin_left >= 8.0, "PillPanel padding horizontal")
		_expect(pill_panel.border_width_top >= 1, "PillPanel bord hairline")
	var parchment := _theme.get_stylebox(&"panel", &"ParchmentPanel") as StyleBoxFlat
	_expect(parchment != null, "variation panel : ParchmentPanel")
	if parchment != null:
		_expect(parchment.border_color.is_equal_approx(UiStyle2D.GOLD_DIM),
			"ParchmentPanel liseré GOLD_DIM")
		_expect(parchment.shadow_size > 0, "ParchmentPanel ombre douce")
		_expect(parchment.corner_radius_top_left >= 10, "ParchmentPanel rayon ≥ 10")

func _check_theme_polish() -> void:
	if _theme == null:
		return
	var button_normal := _theme.get_stylebox(&"normal", &"Button") as StyleBoxFlat
	_expect(button_normal != null, "Button styles/normal présent")
	if button_normal != null:
		_expect(button_normal.content_margin_left >= 12.0, "Button marge horizontale ≥ 12 px")
		_expect(button_normal.content_margin_top >= 7.0, "Button marge verticale ≥ 7 px (hauteur 36)")
		_expect(button_normal.corner_radius_top_left >= 8, "Button rayon ≥ 8")
	_expect(_theme.get_constant(&"icon_max_width", &"Button") == 20,
		"Button icon_max_width = 20")
	# Focus or sur les inputs.
	var focus := _theme.get_stylebox(&"focus", &"LineEdit") as StyleBoxFlat
	_expect(focus != null, "LineEdit focus présent")
	if focus != null:
		_expect(focus.border_color.is_equal_approx(UiStyle2D.GOLD_LIGHT), "LineEdit focus doré")
	# Onglets 40 px : marges verticales 10 + police 15.
	var tab_selected := _theme.get_stylebox(&"tab_selected", &"TabContainer") as StyleBoxFlat
	_expect(tab_selected != null, "TabContainer onglet sélectionné présent")
	if tab_selected != null:
		_expect(tab_selected.content_margin_top >= 10.0, "TabContainer onglet haut ≥ 10 px")
		_expect(tab_selected.content_margin_bottom >= 10.0, "TabContainer onglet bas ≥ 10 px")
		_expect(tab_selected.border_width_bottom >= 2, "TabContainer soulignement ≥ 2 px")
		_expect(tab_selected.border_color.is_equal_approx(UiStyle2D.GOLD), "TabContainer soulignement or")
	# Scrollbars 8 px : marges du grabber vertical.
	var grabber := _theme.get_stylebox(&"grabber", &"VScrollBar") as StyleBoxFlat
	_expect(grabber != null, "ScrollBar grabber présent")
	if grabber != null:
		_expect(grabber.content_margin_left + grabber.content_margin_right
			+ grabber.border_width_left + grabber.border_width_right >= 8.0,
			"ScrollBar épaisseur ≥ 8 px")
	# Boutons icône : couleurs d'icônes cohérentes.
	for theme_type in [&"IconButton", &"RailButton", &"Button"]:
		_expect(_theme.has_color(&"icon_normal_color", theme_type),
			"%s couleur icône normale" % theme_type)
	# Onglets : les icônes SVG natives (48 px) doivent être clampées à 20 px.
	# Godot 4.7 ne forward que `icon_max_width` du TabContainer vers sa TabBar
	# interne ; l'entrée TabBar couvre les TabBar autonomes.
	_expect(_theme.get_constant(&"icon_max_width", &"TabContainer") == 20,
		"TabContainer icon_max_width = 20")
	_expect(_theme.get_constant(&"icon_max_width", &"TabBar") == 20,
		"TabBar icon_max_width = 20")
	_expect(_theme.get_constant(&"h_separation", &"TabBar") >= 6,
		"TabBar h_separation ≥ 6")

## Onglets compacts : un TabContainer avec des icônes sources de 48 px doit
## rendre une barre d'onglets ≤ 44 px de haut et des onglets clampés à 20 px.
func _check_tab_icons_compact() -> void:
	var native_icon := UiStyle2D.icon("layers")
	_expect(native_icon != null and native_icon.get_width() == 48,
		"icône source d'onglet = 48 px (native)")
	var host := Control.new()
	get_root().add_child(host)
	var tabs := TabContainer.new()
	tabs.position = Vector2.ZERO
	tabs.size = Vector2(340, 300)
	var page := Control.new()
	page.name = "Calques"
	tabs.add_child(page)
	host.add_child(tabs)
	await process_frame
	await process_frame
	tabs.set_tab_icon(0, native_icon)
	await process_frame
	await process_frame
	var bar := tabs.get_tab_bar()
	_expect(bar.get_theme_constant(&"icon_max_width") == 20,
		"TabBar interne : icon_max_width hérité = 20")
	_expect(bar.size.y <= 44.0, "hauteur onglets ≤ 44 px (mesuré=%s)" % bar.size.y)
	var tab_rect := bar.get_tab_rect(0)
	# Sans clamp : 48 (icône) + 16 (padding) + ~40 (texte) ≈ 115 px.
	_expect(tab_rect.size.x <= 100.0,
		"onglet icône+« Calques » compact (largeur mesurée=%s)" % tab_rect.size.x)
	# 5 onglets libellés complets + icônes : largeur totale compacte (< 480 px).
	for n in ["Inspecteur", "Carte", "Biblio", "Historique"]:
		var extra := Control.new()
		extra.name = n
		tabs.add_child(extra)
	await process_frame
	await process_frame
	UiStyle2D.apply_tab_icons(tabs,
		["sliders-horizontal", "map", "package", "history"])
	await process_frame
	await process_frame
	var total := 0.0
	for i in range(tabs.get_tab_count()):
		total += bar.get_tab_rect(i).size.x
	_expect(total < 480.0, "5 onglets icône+libellé compacts (largeur totale=%s px)" % total)
	tabs.free()
	host.free()

# ===========================================================================
# Icônes
# ===========================================================================

func _check_icons() -> void:
	for icon_name in REQUIRED_ICONS:
		var path: String = UiStyle2D.ICON_DIR + icon_name + ".svg"
		if not FileAccess.file_exists(path):
			_expect(false, "icône présente : " + icon_name)
			continue
		var texture: Texture2D = load(path) as Texture2D
		_expect(texture != null, "icône importée : " + icon_name)
		if texture != null:
			_expect(texture.get_width() >= 24, "icône résolution ≥ 24 px : " + icon_name)
	# Le cache renvoie la même ressource.
	_expect(UiStyle2D.icon("eye") == UiStyle2D.icon("eye"), "cache d'icônes (même ressource)")
	_expect(UiStyle2D.icon("icone-inexistante-xyz") != null,
		"icône inconnue → repli non null")
	# Aucun emoji dans le chrome : les SVG sont blancs et recolorés.
	var svg := FileAccess.get_file_as_string(UiStyle2D.ICON_DIR + "eye.svg")
	_expect(svg.contains("stroke=\"#ffffff\""), "SVG normalisé stroke #ffffff")
	_expect(svg.contains("stroke-width=\"1.75\""), "SVG normalisé stroke-width 1.75")
	_expect(svg.contains("viewBox=\"0 0 24 24\""), "SVG normalisé viewBox 24")

# ===========================================================================
# Helpers UiStyle2D
# ===========================================================================

func _check_helpers() -> void:
	# Nœuds hors arbre créés par les helpers : libérés explicitement en fin de test.
	var temp_nodes: Array[Node] = []
	var texture := UiStyle2D.icon("save")
	_expect(texture != null, "UiStyle2D.icon('save')")
	var rect := UiStyle2D.icon_rect("save", 18, UiStyle2D.GOLD_LIGHT)
	temp_nodes.append(rect)
	_expect(rect is TextureRect, "UiStyle2D.icon_rect type TextureRect")
	_expect(rect.texture != null, "icon_rect.texture non null")
	_expect(rect.custom_minimum_size == Vector2(18, 18), "icon_rect taille 18")
	_expect(rect.modulate.is_equal_approx(UiStyle2D.GOLD_LIGHT), "icon_rect teinte demandée")

	# --- icon_button --------------------------------------------------------
	var ib := UiStyle2D.icon_button("settings-2", "Réglages", "Ctrl+,")
	temp_nodes.append(ib)
	_expect(ib is Button, "UiStyle2D.icon_button type Button")
	_expect(ib.theme_type_variation == &"IconButton", "icon_button variation IconButton")
	_expect(ib.icon != null, "icon_button icône posée")
	_expect(ib.custom_minimum_size == Vector2(34, 34), "icon_button 34×34")
	_expect(ib.tooltip_text.contains("Ctrl+,"), "icon_button infobulle + raccourci")

	# --- rail_button / segmented_button ------------------------------------
	var rb := UiStyle2D.rail_button("Sélection", "mouse-pointer-2", "V")
	temp_nodes.append(rb)
	_expect(rb.theme_type_variation == &"RailButton", "rail_button variation RailButton")
	_expect(rb.alignment == HORIZONTAL_ALIGNMENT_LEFT, "rail_button aligné à gauche")
	_expect(rb.custom_minimum_size.y == 40.0, "rail_button hauteur 40")
	var sb := UiStyle2D.segmented_button("Simple", "map", true)
	temp_nodes.append(sb)
	_expect(sb.theme_type_variation == &"SegmentedButton", "segmented_button variation")
	_expect(sb.toggle_mode and sb.button_pressed, "segmented_button toggle actif")

	# --- carte / section / divider / field_row -----------------------------
	var card := UiStyle2D.card()
	temp_nodes.append(card)
	_expect(card is PanelContainer, "UiStyle2D.card type PanelContainer")
	_expect(card.theme_type_variation == &"CardPanel", "card variation CardPanel")
	var pill_panel := UiStyle2D.pill_panel()
	temp_nodes.append(pill_panel)
	_expect(pill_panel is PanelContainer, "UiStyle2D.pill_panel type PanelContainer")
	_expect(pill_panel.theme_type_variation == &"PillPanel",
		"pill_panel variation PillPanel")
	var parchment := UiStyle2D.parchment_panel()
	temp_nodes.append(parchment)
	_expect(parchment is PanelContainer, "UiStyle2D.parchment_panel type PanelContainer")
	_expect(parchment.theme_type_variation == &"ParchmentPanel",
		"parchment_panel variation ParchmentPanel")
	var host := VBoxContainer.new()
	get_root().add_child(host)
	UiStyle2D.card(host)
	_expect(host.get_child_count() == 1, "card(parent) ajoutée au parent")
	UiStyle2D.pill_panel(host)
	UiStyle2D.parchment_panel(host)
	_expect(host.get_child_count() == 3, "pill_panel/parchment_panel(parent) ajoutés")
	var section := UiStyle2D.section(host, "Propriétés", "inspecteur")
	_expect(section is VBoxContainer, "UiStyle2D.section type VBoxContainer")
	_expect(section.get_child_count() == 2, "section eyebrow + titre")
	_expect((section.get_child(0) as Label).text == "INSPECTEUR", "eyebrow en MAJUSCULES")
	_expect((section.get_child(1) as Label).theme_type_variation == &"HeadingLabel",
		"section titre en HeadingLabel")
	var divider := UiStyle2D.divider(host)
	_expect(divider.custom_minimum_size.y == 1.0, "divider hairline 1 px")
	var spin := SpinBox.new()
	var row := UiStyle2D.field_row("Cellules", spin)
	temp_nodes.append(row)
	_expect(row is HBoxContainer, "field_row type HBoxContainer")
	_expect(row.get_child_count() == 2, "field_row libellé + contrôle")
	_expect((row.get_child(0) as Label).theme_type_variation == &"FieldLabel",
		"field_row libellé FieldLabel")
	_expect((row.get_child(0) as Label).horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT,
		"field_row libellé aligné à droite")
	_expect(spin.size_flags_horizontal == Control.SIZE_EXPAND_FILL, "field_row contrôle extensible")

	# --- kbd / pills / empty state -----------------------------------------
	var kbd := UiStyle2D.kbd("Ctrl+S")
	temp_nodes.append(kbd)
	_expect(kbd.theme_type_variation == &"KbdLabel", "kbd variation KbdLabel")
	for tone in ["neutral", "success", "warning", "danger"]:
		var pill := UiStyle2D.status_pill(tone.capitalize(), tone)
		temp_nodes.append(pill)
		_expect(pill is PanelContainer, "status_pill(%s) type PanelContainer" % tone)
		_expect(pill.get_theme_stylebox(&"panel") != null, "status_pill(%s) style propre" % tone)
		_expect(pill.get_child_count() == 1, "status_pill(%s) contient un libellé" % tone)
	var empty := UiStyle2D.empty_state("history", "Aucun historique", "Les actions apparaîtront ici.")
	temp_nodes.append(empty)
	_expect(empty is VBoxContainer, "empty_state type VBoxContainer")
	_expect(empty.get_child_count() == 3, "empty_state icône + titre + aide")

	# --- onglets ------------------------------------------------------------
	var tabs := TabContainer.new()
	var first := Control.new()
	first.name = "Onglet1"
	var second := Control.new()
	second.name = "Onglet2"
	tabs.add_child(first)
	tabs.add_child(second)
	get_root().add_child(tabs)
	await process_frame
	var icons: Array[String] = ["sliders-horizontal", "layers"]
	UiStyle2D.apply_tab_icons(tabs, icons)
	_expect(tabs.get_tab_icon(0) != null, "apply_tab_icons onglet 0")
	_expect(tabs.get_tab_icon(1) != null, "apply_tab_icons onglet 1")
	# Un Array non typé (cas d'un appelant qui construit sa liste) doit passer aussi.
	UiStyle2D.apply_tab_icons(tabs, ["map", "history"])
	_expect(tabs.get_tab_icon(1) != null, "apply_tab_icons Array non typé")

	# --- dialogues ----------------------------------------------------------
	var dialog := AcceptDialog.new()
	get_root().add_child(dialog)
	await process_frame
	UiStyle2D.style_dialog(dialog)
	_expect(dialog.get_theme_stylebox(&"panel") != null, "style_dialog panneau")
	_expect(dialog.get_ok_button() != null
		and dialog.get_ok_button().theme_type_variation == &"AccentButton",
		"style_dialog bouton OK accentué")
	var confirm := ConfirmationDialog.new()
	get_root().add_child(confirm)
	await process_frame
	UiStyle2D.style_dialog(confirm)
	_expect(confirm.get_cancel_button() != null
		and confirm.get_cancel_button().theme_type_variation == &"GhostButton",
		"style_dialog bouton Annuler ghost")
	var file_dialog := FileDialog.new()
	# FileDialog a besoin d'un parent pour exister sans erreur en headless.
	get_root().add_child(file_dialog)
	await process_frame
	UiStyle2D.style_file_dialog(file_dialog)
	_expect(file_dialog.get_theme_stylebox(&"panel") != null, "style_file_dialog panneau")
	_expect(file_dialog.get_ok_button() != null, "style_file_dialog bouton OK")

	# --- polices helpers ----------------------------------------------------
	_expect(UiStyle2D.font_regular() != null, "font_regular() non null")
	_expect(UiStyle2D.font_medium() != null, "font_medium() non null")
	_expect(UiStyle2D.font_bold() != null, "font_bold() non null")
	var cinzel := UiStyle2D.font_cinzel(700.0)
	_expect(cinzel != null and cinzel.base_font != null, "font_cinzel(700) non null")
	if cinzel != null:
		_expect(cinzel.variation_opentype.has("wght")
			or cinzel.variation_opentype.has(2003265652), "font_cinzel graisse variable")

	# Nettoyage immédiat (évite les fuites d'objets en fin de test).
	for node in temp_nodes:
		node.free()
	host.free()
	tabs.free()
	dialog.free()
	confirm.free()
	file_dialog.free()

# ===========================================================================
# Mappings sémantiques
# ===========================================================================

func _check_mappings() -> void:
	var seen := {}
	for tool_id in TOOL_IDS:
		var icon_name := UiStyle2D.tool_icon(tool_id)
		_expect(not icon_name.is_empty(), "tool_icon(%s) non vide" % tool_id)
		_expect(UiStyle2D.icon(icon_name) != null, "tool_icon(%s) résolue" % tool_id)
		seen[icon_name] = true
	_expect(UiStyle2D.tool_icon("outil-inconnu") == "mouse-pointer-2",
		"tool_icon repli sélection")
	for marker_type in MARKER_TYPES:
		var icon_name := UiStyle2D.marker_icon(marker_type)
		_expect(UiStyle2D.icon(icon_name) != null, "marker_icon(%s) résolue" % marker_type)
	for effect_id in EFFECT_IDS:
		var icon_name := UiStyle2D.effect_icon(effect_id)
		_expect(UiStyle2D.icon(icon_name) != null, "effect_icon(%s) résolue" % effect_id)
	for category_id in AREA_CATEGORIES:
		var icon_name := UiStyle2D.area_category_icon(category_id)
		_expect(UiStyle2D.icon(icon_name) != null, "area_category_icon(%s) résolue" % category_id)
	_expect(seen.size() >= 15, "mappings outils distincts (≥ 15 icônes)")
