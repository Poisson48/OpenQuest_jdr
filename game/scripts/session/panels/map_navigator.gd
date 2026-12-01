extends PanelContainer
class_name MapNavigatorPanel

## Barre de navigation carte : où l'on est (onglets en pilules, fil d'Ariane)
## et à quelle échelle on la regarde.
## Structure dans `scenes/session/panels/map_navigator.tscn`.
##
## Refonte UI 2D (round 8) : onglets-pilules avec icône carte, bouton
## « Remonter » discret, échelle en pastille, zoom en boutons-icônes Lucide.
## APIs et signaux inchangés.

signal map_selected(map_id: String)
signal exit_area_requested
signal exit_to_world_requested
signal zoom_in_requested
signal zoom_out_requested
signal fit_requested
signal focus_party_requested
signal world_map_requested

## Taille de case de référence d'une table virtuelle : sert à traduire
## l'échelle mesurée en pourcentage compréhensible.
const REFERENCE_CELL_PX := 64.0

@onready var _back: Button = %BtnBack
@onready var _tabs: HBoxContainer = %TabRow
@onready var _crumb: Label = %LblCrumb
@onready var _scale: Label = %LblScale

var _back_action: String = ""

func _ready() -> void:
	_back.pressed.connect(_on_back_pressed)
	%BtnZoomOut.pressed.connect(func(): zoom_out_requested.emit())
	%BtnZoomIn.pressed.connect(func(): zoom_in_requested.emit())
	%BtnFit.pressed.connect(func(): fit_requested.emit())
	# Icônes Lucide (le texte du bouton reste le libellé d'action).
	UiStyle2D.apply_icon(_back, "chevron-left")
	UiStyle2D.apply_icon(%BtnZoomOut, "zoom-out")
	UiStyle2D.apply_icon(%BtnZoomIn, "zoom-in")
	UiStyle2D.apply_icon(%BtnFit, "maximize")
	# Boutons Groupe / Monde (branche courante) : recréés en code pour rester
	# compatibles avec le panneau de session qui consomme leurs signaux.
	var quick_row: Control = %BtnFit.get_parent()
	var group_btn := UiStyle2D.icon_button("users", "Cadrer sur le groupe")
	group_btn.pressed.connect(func(): focus_party_requested.emit())
	quick_row.add_child(group_btn)
	quick_row.move_child(group_btn, %BtnZoomOut.get_index())
	var world_btn := UiStyle2D.icon_button("map", "Vue carte monde")
	world_btn.pressed.connect(func(): world_map_requested.emit())
	quick_row.add_child(world_btn)
	quick_row.move_child(world_btn, %BtnZoomOut.get_index())

## Sélectionne un onglet de carte par index (raccourcis 1-9). Renvoie vrai si valide.
func select_map_index(index: int) -> bool:
	if index < 0 or index >= _tabs.get_child_count():
		return false
	var button := _tabs.get_child(index) as BaseButton
	if button == null:
		return false
	button.pressed.emit()
	return true

func set_tabs(maps: Array, active_id: String) -> void:
	for child in _tabs.get_children():
		_tabs.remove_child(child)
		child.queue_free()
	if maps.size() <= 1:
		return
	for map_variant in maps:
		var map_entry: Dictionary = map_variant
		var map_id := str(map_entry.get("id", ""))
		var btn := UiStyle2D.segmented_button(
			str(map_entry.get("title", map_id)), "map", map_id == active_id
		)
		btn.tooltip_text = "Basculer sur cette carte"
		_style_tab_pill(btn)
		btn.pressed.connect(func(): map_selected.emit(map_id))
		_tabs.add_child(btn)

## Style « pilule » des onglets de carte : fond transparent, bord hairline,
## actif or (le thème SegmentedButton sert de base, on précise les bords).
func _style_tab_pill(btn: Button) -> void:
	btn.add_theme_stylebox_override("normal", _pill_style(false, false))
	btn.add_theme_stylebox_override("hover", _pill_style(false, true))
	btn.add_theme_stylebox_override("pressed", _pill_style(true, false))
	btn.add_theme_stylebox_override("focus", _pill_style(false, true))
	btn.add_theme_color_override("font_color", UiStyle2D.TEXT_MUTED)
	btn.add_theme_color_override("font_hover_color", UiStyle2D.TEXT)
	btn.add_theme_color_override("font_pressed_color", UiStyle2D.GOLD_LIGHT)
	btn.add_theme_color_override("icon_normal_color", UiStyle2D.TEXT_MUTED)
	btn.add_theme_color_override("icon_pressed_color", UiStyle2D.GOLD_LIGHT)

func _pill_style(active: bool, hover: bool) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.set_corner_radius_all(10)
	box.content_margin_left = 10.0
	box.content_margin_right = 10.0
	box.content_margin_top = 5.0
	box.content_margin_bottom = 5.0
	box.bg_color = UiStyle2D.SURFACE_RAISED if (active or hover) else Color(0, 0, 0, 0)
	box.border_width_left = 1
	box.border_width_top = 1
	box.border_width_right = 1
	box.border_width_bottom = 1
	box.border_color = UiStyle2D.GOLD if active else (UiStyle2D.BORDER if hover else UiStyle2D.HAIRLINE)
	return box

## `nav` provient de `GameData.get_session_display_map().navContext`.
func set_breadcrumb(nav: Dictionary) -> void:
	_back_action = str(nav.get("mode", ""))
	match _back_action:
		"area":
			_back.visible = true
			_crumb.text = _area_crumb(nav)
		"local":
			_back.visible = true
			_crumb.text = "%s › %s" % [
				nav.get("worldMap", {}).get("title", "Monde"),
				nav.get("localMap", {}).get("title", "Scène"),
			]
		_:
			_back.visible = false
			_crumb.text = str(nav.get("title", ""))
	_crumb.tooltip_text = _crumb.text

## Affiche l'échelle mesurée à l'écran plutôt que le facteur interne du moteur,
## qui vaut 1 dès qu'on recadre et ne veut donc rien dire.
func set_effective_scale(pixels_per_cell: float) -> void:
	if pixels_per_cell <= 0.0:
		_scale.text = "—"
		_scale.tooltip_text = "Échelle inconnue"
		return
	_scale.text = "%d %%" % int(round(pixels_per_cell / REFERENCE_CELL_PX * 100.0))
	_scale.tooltip_text = "%d pixels par case (référence %d px) · molette pour zoomer" % [
		int(round(pixels_per_cell)), int(REFERENCE_CELL_PX)
	]

func _on_back_pressed() -> void:
	if _back_action == "area":
		exit_area_requested.emit()
	elif _back_action == "local":
		exit_to_world_requested.emit()

func _area_crumb(nav: Dictionary) -> String:
	var parts: PackedStringArray = []
	var root: Dictionary = nav.get("rootMap", {})
	if not root.is_empty():
		parts.append(str(root.get("title", "Carte")))
	for entry_variant in nav.get("areaStack", []):
		if entry_variant is Dictionary:
			parts.append(str((entry_variant as Dictionary).get("label", "Lieu")))
	return " › ".join(parts)
