extends PanelContainer
class_name MapToolbarPanel

## Barre d'outils carte. Se reconstruit à partir d'un contexte fourni ; elle
## n'interroge ni la partie ni la carte.
## Structure dans `scenes/session/panels/map_toolbar.tscn` — les boutons sont
## engendrés depuis les données (un par personnage, un par type de repère),
## donc seule la rangée existe dans la scène.
##
## Refonte UI 2D (round 8) : groupes séparés par des hairlines, icônes Lucide,
## état actif or, infobulles avec raccourcis, hint en pastille.
## Les boutons restent des enfants directs de `%ToolRow` (API/tests existants)
## et conservent leurs libellés historiques.

signal tool_selected(tool: Dictionary)
signal mode_selected(mode: String)
signal snap_toggled(enabled: bool)
signal trigger_requested
signal enter_requested

const MapEffectPresetsScript := preload("res://scripts/maps/map_effect_presets.gd")

## Icône Lucide d'un outil de session (le registre fournit l'id, la charte
## fournit le pictogramme).
const TOOL_ICONS := {
	"select": "mouse-pointer-2",
	"measure": "ruler",
	"member": "user-round",
	"marker": "map-pin",
	"effect": "zap",
	"fog": "eye",
	"fog_reveal": "eye",
	"fog_hide": "eye-off",
	"zone": "circle",
	"door": "door-open",
	"erase": "trash-2",
}

@onready var _row: HFlowContainer = %ToolRow
@onready var _hint: Label = %LblHint

func _ready() -> void:
	if %IconHint.texture == null:
		%IconHint.texture = UiStyle2D.icon("info")

func rebuild(context: Dictionary) -> void:
	if not is_node_ready():
		await ready
	for child in _row.get_children():
		_row.remove_child(child)
		child.queue_free()

	if bool(context.get("readonly", false)):
		visible = false
		return
	visible = true

	var mode := str(context.get("mode", MapMode.SIMPLE))
	var is_gm := bool(context.get("is_gm", false))
	var tool: Dictionary = context.get("tool", {})

	if bool(context.get("show_mode_toggle", false)):
		_add_mode_toggle(mode)
		_add_separator()

	_add_tool(SessionToolRegistry.SELECT, SessionToolRegistry.make(SessionToolRegistry.SELECT), tool)
	_add_tool(SessionToolRegistry.MEASURE, SessionToolRegistry.make(SessionToolRegistry.MEASURE), tool)
	if is_gm:
		_add_separator()
		_add_member_tools(context, tool)
		_add_separator()
		_add_marker_tools(context, tool)
		if MapMode.is_complex(mode) and not bool(context.get("explore_mode", false)):
			_add_separator()
			_add_gm_tools(context, tool)
		elif not MapMode.is_complex(mode):
			_add_separator()
			_add_simple_gm_tools(context, tool)
			_add_separator()
			_add_simple_fog_tools(tool)
		_add_separator()
		_add_tool(SessionToolRegistry.ERASE, SessionToolRegistry.make(SessionToolRegistry.ERASE), tool)
		_add_pending_enter(context)

	var pending: Dictionary = context.get("pending_nav", {})
	if not pending.is_empty():
		set_hint(str(pending.get("hint", SessionToolRegistry.hint(SessionToolRegistry.SELECT))))
	else:
		set_hint(SessionToolRegistry.hint(str(tool.get("mode", SessionToolRegistry.SELECT))))

func set_hint(text: String) -> void:
	if _hint != null:
		_hint.text = text

# ---------------------------------------------------------------------------
# Groupes de boutons
# ---------------------------------------------------------------------------

func _add_mode_toggle(mode: String) -> void:
	for entry in [
		{ "id": MapMode.SIMPLE, "label": "Plan", "tip": "Carte tuilée d'exploration", "icon": "map" },
		{ "id": MapMode.COMPLEX, "label": "Table", "tip": "Battlemap : tokens, brouillard, effets", "icon": "layout-grid" },
	]:
		var btn := UiStyle2D.segmented_button(
			str(entry["label"]), str(entry["icon"]), mode == entry["id"]
		)
		btn.custom_minimum_size = Vector2(0, 32)
		btn.tooltip_text = str(entry["tip"])
		var target := str(entry["id"])
		btn.pressed.connect(func(): mode_selected.emit(target))
		_row.add_child(btn)

func _add_member_tools(context: Dictionary, current: Dictionary) -> void:
	for member_variant in context.get("party", []):
		var member: Dictionary = member_variant
		var member_id := str(member.get("id", ""))
		var member_name := str(member.get("name", "?"))
		var btn := _make_tool_button(member_name, "Placer %s sur la carte" % member_name, "user-round")
		var portrait := str(member.get("portrait", member.get("image", ""))).strip_edges()
		if not portrait.is_empty():
			var cutout := MapData.load_token_cutout(portrait, 64)
			if cutout != null:
				btn.icon = cutout
				btn.add_theme_constant_override("icon_max_width", 22)
		var tool := SessionToolRegistry.make(SessionToolRegistry.MEMBER, { "member_id": member_id })
		btn.set_pressed_no_signal(SessionToolRegistry.same_tool(current, tool))
		btn.pressed.connect(func(): tool_selected.emit(tool))
		_row.add_child(btn)

func _add_marker_tools(context: Dictionary, current: Dictionary) -> void:
	var types: Array = MapData.get_session_marker_types(
		str(context.get("quest_format", "oneshot")), context.get("display_map", {})
	)
	if types.is_empty():
		return
	for marker_type_variant in types:
		var marker_type := str(marker_type_variant)
		var label := MapData.get_marker_label(marker_type)
		# Compact : pictogramme seul (le libellé vit dans l'infobulle) pour que
		# la rangée tienne sans laisser un bouton orphelin en fin de ligne.
		var btn := _make_icon_tool_button(
			"Poser un repère « %s »" % label, UiStyle2D.marker_icon(marker_type)
		)
		var tool := SessionToolRegistry.make(SessionToolRegistry.MARKER, { "marker_type": marker_type })
		btn.set_pressed_no_signal(SessionToolRegistry.same_tool(current, tool))
		btn.pressed.connect(func(): tool_selected.emit(tool))
		_row.add_child(btn)

func _add_gm_tools(context: Dictionary, current: Dictionary) -> void:
	_add_effect_tools(current)
	_add_trigger_button()

	_add_tool(SessionToolRegistry.FOG, SessionToolRegistry.make(SessionToolRegistry.FOG), current)
	_add_tool(SessionToolRegistry.ZONE, SessionToolRegistry.make(SessionToolRegistry.ZONE), current)

	var snap := _make_tool_button("Grille", "Aimanter les tokens à la grille", "grid-3x3")
	snap.set_pressed_no_signal(bool(context.get("snap", true)))
	snap.toggled.connect(func(on: bool): snap_toggled.emit(on))
	_row.add_child(snap)

## Outils MJ du mode simple (plan 2D) : effets + zones + portes + déclenchement.
func _add_simple_gm_tools(context: Dictionary, current: Dictionary) -> void:
	_add_effect_tools(current)
	_add_trigger_button()
	_add_tool(SessionToolRegistry.ZONE, SessionToolRegistry.make(SessionToolRegistry.ZONE), current)
	var display_map: Dictionary = context.get("display_map", {})
	if _map_has_doors(display_map):
		_add_tool(SessionToolRegistry.DOOR, SessionToolRegistry.make(SessionToolRegistry.DOOR), current)

func _map_has_doors(display_map: Dictionary) -> bool:
	var walls = display_map.get("walls", [])
	if not walls is Array:
		return false
	for wall_variant in walls:
		if wall_variant is Dictionary and bool((wall_variant as Dictionary).get("isDoor", false)):
			return true
	return false

func _add_effect_tools(current: Dictionary) -> void:
	for preset_id in SessionToolRegistry.EFFECT_PRESETS:
		var preset := MapEffectPresetsScript.get_preset(preset_id)
		var label := str(preset.get("label", preset_id))
		var btn := _make_tool_button(
			label, "Poser un effet : %s" % label, UiStyle2D.effect_icon(preset_id)
		)
		var tool := SessionToolRegistry.make(SessionToolRegistry.EFFECT, { "preset": preset_id })
		btn.set_pressed_no_signal(SessionToolRegistry.same_tool(current, tool))
		btn.pressed.connect(func(): tool_selected.emit(tool))
		_row.add_child(btn)

func _add_trigger_button() -> void:
	# Texte historique « ▶ » conservé (test de session) + icône Lucide play.
	var trigger := _make_tool_button("▶", "Déclencher les effets posés", "play")
	trigger.pressed.connect(func(): trigger_requested.emit())
	_row.add_child(trigger)

func _add_simple_fog_tools(current: Dictionary) -> void:
	_add_tool(SessionToolRegistry.FOG_REVEAL, SessionToolRegistry.make(SessionToolRegistry.FOG_REVEAL), current)
	_add_tool(SessionToolRegistry.FOG_HIDE, SessionToolRegistry.make(SessionToolRegistry.FOG_HIDE), current)

func _add_tool(tool_id: String, tool: Dictionary, current: Dictionary) -> void:
	var icon_name := str(TOOL_ICONS.get(tool_id, "mouse-pointer-2"))
	var tooltip := SessionToolRegistry.tooltip(tool_id)
	# Sélection / Gomme : pictogrammes parlants, libellé en infobulle — gain de
	# largeur pour que la rangée reste lisible sans changer l'ordre ni les ids.
	var btn: Button
	if tool_id == SessionToolRegistry.SELECT or tool_id == SessionToolRegistry.ERASE:
		btn = _make_icon_tool_button(tooltip, icon_name)
	else:
		btn = _make_tool_button(SessionToolRegistry.glyph(tool_id), tooltip, icon_name)
	btn.set_pressed_no_signal(SessionToolRegistry.same_tool(current, tool))
	btn.pressed.connect(func(): tool_selected.emit(tool))
	_row.add_child(btn)

func _add_pending_enter(context: Dictionary) -> void:
	var pending: Dictionary = context.get("pending_nav", {})
	var label := str(pending.get("label", "")).strip_edges()
	if label.is_empty() or not bool(pending.get("can_enter", false)):
		return
	_add_separator()
	var btn := SessionStyle.ghost_button("Entrer", "Entrer dans « %s »" % label)
	UiStyle2D.apply_icon(btn, "arrow-right")
	btn.custom_minimum_size = Vector2(0, 32)
	btn.pressed.connect(func(): enter_requested.emit())
	_row.add_child(btn)

## Bouton d'outil : libellé historique conservé (API/tests) + icône Lucide.
func _make_tool_button(text: String, tooltip: String, icon_name: String) -> Button:
	var btn := SessionStyle.tool_button(text, tooltip)
	btn.theme_type_variation = &"ToolButton"
	btn.focus_mode = Control.FOCUS_ALL
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.custom_minimum_size = Vector2(0, 32)
	UiStyle2D.apply_icon(btn, icon_name)
	return btn

## Bouton compact icône seule (libellé dans l'infobulle).
func _make_icon_tool_button(tooltip: String, icon_name: String) -> Button:
	var btn := SessionStyle.tool_button("", tooltip)
	btn.theme_type_variation = &"ToolButton"
	btn.focus_mode = Control.FOCUS_ALL
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.custom_minimum_size = Vector2(32, 32)
	UiStyle2D.apply_icon(btn, icon_name)
	return btn

## Séparateur : hairline vertical posé dans la rangée (elle s'enroule).
func _add_separator() -> void:
	if _row.get_child_count() == 0:
		return
	var line := ColorRect.new()
	line.color = UiStyle2D.HAIRLINE
	line.custom_minimum_size = Vector2(1, 20)
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_child(line)

# ---------------------------------------------------------------------------
# Introspection (refonte UI / tests)
# ---------------------------------------------------------------------------

func describe() -> Dictionary:
	var icon_count := 0
	var texts: Array = []
	for child in _row.get_children():
		if child is Button:
			var btn := child as Button
			texts.append(btn.text)
			if btn.icon != null:
				icon_count += 1
	return {
		"buttons": texts,
		"button_count": texts.size(),
		"icon_count": icon_count,
		"hint": _hint.text if _hint != null else "",
	}
