extends RefCounted

## Console de noeuds de l'editeur de scenario — extrait de
## `scenario_editor.gd` (phase 3.6, composition `setup(editor)`).
##
## Responsabilites : cables des boutons de console, construction de la console
## (barre laterale, rail d'outils, vues), mode central, badge de validation,
## compteurs/sante du graphe, chrome du canevas et selection d'outil. Contient
## aussi `bootstrap()` (ex-corps de `_ready`, apres les `setup`) : l'ordre de
## construction de l'ecran est conserve a l'identique. Le controleur garde des
## wrappers d'une ligne (contrat de test fige).

const QuestNavigation := preload("res://scripts/quest_navigation.gd")
const GraphControllerScript := preload("res://scripts/scenario_editor/graph_controller.gd")
const SceneInspectorScript := preload("res://scripts/scenario_editor/scene_inspector.gd")
const DockHistoryScript := preload("res://scripts/scenario_editor/dock_history.gd")
const MODE_GRAPH := "graph"
const MODE_SCENARIO := "scenario"
const MODE_NPC := "npc"
const MODE_MAPS := "maps"
const MINIMAP_CAPTION := "Plan d'ensemble"
const MINIMAP_PANEL_SIZE := Vector2(220.0, 150.0)
const MINIMAP_MARGIN := Vector2(10.0, 62.0)
const TOOL_SELECT := GraphControllerScript.TOOL_SELECT
const TOOL_LINK := GraphControllerScript.TOOL_LINK
const TOOL_NOTE := GraphControllerScript.TOOL_NOTE
const TOOL_FRAME := GraphControllerScript.TOOL_FRAME
const DETAILS_TAB_SCENE := SceneInspectorScript.DETAILS_TAB_SCENE
const DETAILS_TAB_BRANCHES := SceneInspectorScript.DETAILS_TAB_BRANCHES
const DETAILS_TAB_META := SceneInspectorScript.DETAILS_TAB_META
const DOCK_TAB_ISSUES := DockHistoryScript.DOCK_TAB_ISSUES

## Editeur proprietaire (Control) — non type pour eviter le cycle de preload.
var _ed

func setup(editor) -> void:
	_ed = editor

func _run_initial_fit() -> void:
	if _ed._initial_fit_done:
		return
	await _ed.get_tree().process_frame
	for _i in range(60):
		if not _ed.is_inside_tree():
			return
		await _ed.get_tree().process_frame
		var nodes := 0
		for child in _ed.graph_edit.get_children():
			if child is GraphNode and is_instance_valid(child):
				nodes += 1
		if not _ed._rebuilding_graph and nodes > 0:
			break
	await _ed.get_tree().process_frame
	await _ed.get_tree().process_frame
	if not _ed.is_inside_tree():
		return
	_ed._on_fit_view_pressed()
	_ed._auto_select_start_scene()
	# Les tailles définitives des cartes (contenu, lignes tronquées) arrivent
	# après plusieurs frames : on recadre pendant ~0,7 s pour converger, sinon la
	# vue reste coupée en bas (zoom calculé sur des tailles provisoires).
	for _i in range(42):
		if not _ed.is_inside_tree():
			return
		await _ed.get_tree().process_frame
		_ed._on_fit_view_pressed()
	_ed._initial_fit_done = true

func _auto_select_start_scene() -> void:
	if not _ed._selected_scene_id.is_empty():
		return
	var start_id = str(_ed._scenario.get("startSceneId", ""))
	if start_id.is_empty() or _ed._scene_index_for_id(start_id) < 0:
		return
	_ed._selected_scene_id = start_id
	_ed._refresh_graph_node_chrome(start_id)
	_ed._refresh_graph_selection_styles()
	_ed._refresh_transitions_ui()
	_ed._refresh_scene_panel()

func _connect_console_buttons() -> void:
	_ed.get_node("%BtnZoomOut").pressed.connect(_ed._on_zoom_out_pressed)
	_ed.get_node("%BtnZoomIn").pressed.connect(_ed._on_zoom_in_pressed)
	# Bouton de mode actif : ne jamais pouvoir le désactiver (aucune autre vue).
	_ed.mode_graph_btn.toggled.connect(func(on: bool):
		if not on:
			_ed.mode_graph_btn.button_pressed = true
	)
	_ed.details_btn_scene.pressed.connect(func(): _ed._set_details_tab(DETAILS_TAB_SCENE))
	_ed.details_btn_branches.pressed.connect(func(): _ed._set_details_tab(DETAILS_TAB_BRANCHES))
	_ed.details_btn_meta.pressed.connect(func(): _ed._set_details_tab(DETAILS_TAB_META))
	# Onglet « Problèmes » : déjà actif, on rafraîchit par confort (pas de vue morte).
	_ed.dock_issues_btn.toggled.connect(func(on: bool):
		if not on:
			_ed.dock_issues_btn.button_pressed = true
			return
		_ed._refresh_dock()
	)
	# --- Barre slim : recherche, résumé, validation, test, dock --------------
	_ed.search_btn.pressed.connect(_ed._open_palette)
	_ed.health_summary_btn.pressed.connect(_ed._open_palette)
	_ed.validation_btn.pressed.connect(_ed._on_validation_badge_pressed)
	_ed.test_btn.pressed.connect(_ed._on_test_pressed)
	_ed.problems_pill.pressed.connect(_ed._toggle_dock)
	_ed.dock_close_btn.pressed.connect(func(): _ed._set_dock_open(false))
	_ed.duplicate_scene_btn.pressed.connect(_ed._on_duplicate_scene_pressed)
	if _ed.graph_edit.has_signal("zoom_changed"):
		_ed.graph_edit.zoom_changed.connect(_ed._update_zoom_label)

func _property_exists(obj: Object, property_name: String) -> bool:
	if obj == null:
		return false
	for entry in obj.get_property_list():
		if typeof(entry) == TYPE_DICTIONARY and str(entry.get("name", "")) == property_name:
			return true
	return false

func _refresh_all() -> void:
	_ed._notify_links_changed()
	_ed._sync_meta_ui()
	_ed._rebuild_graph()
	_ed._refresh_npc_list()
	_ed._refresh_scene_panel()
	_ed._update_mystery_visibility()
	_ed._refresh_graph_health()

func _refresh_graph_health() -> void:
	var analysis = QuestNavigation.analyze_graph(_ed._scenario)
	_ed.graph_health_lbl.text = QuestNavigation.format_graph_health(analysis)
	if analysis.get("ok", false):
		_ed.graph_health_lbl.add_theme_color_override("font_color", ThemeColors.SUCCESS)
	else:
		_ed.graph_health_lbl.add_theme_color_override("font_color", ThemeColors.GOLD_LIGHT)
	_ed._update_scenario_header()
	_ed._update_graph_counters(analysis)
	_ed._refresh_dock(analysis)
	_ed._update_validation_badge()
	_ed._update_canvas_chrome()

func _update_graph_counters(analysis: Dictionary) -> void:
	if _ed.graph_count_lbl == null:
		return
	_ed.graph_count_lbl.text = "%d nœuds · %d liens" % [
		int(analysis.get("sceneCount", 0)),
		int(analysis.get("branchCount", 0)),
	]
	if _ed.health_summary_btn != null:
		var ok := bool(analysis.get("ok", false))
		var mark := "✓" if ok else "⚠"
		_ed.health_summary_btn.text = "%s %d scènes · %d branches" % [
			mark, int(analysis.get("sceneCount", 0)), int(analysis.get("branchCount", 0))]
		_ed.health_summary_btn.add_theme_color_override("font_color",
			ThemeColors.SUCCESS if ok else ThemeColors.GOLD_LIGHT)

func _update_canvas_chrome() -> void:
	if _ed.legend_health_lbl != null:
		var ok = QuestNavigation.validate_scenario_graph(_ed._scenario).is_empty()
		_ed.legend_health_lbl.text = "● graphe valide" if ok else "● graphe à vérifier"
		_ed.legend_health_lbl.add_theme_color_override("font_color",
			ThemeColors.SUCCESS if ok else ThemeColors.GOLD_LIGHT)
	if _ed.problems_pill != null:
		var problems := 0
		for issue in _ed._graph_issues:
			if str(issue.get("severity", "warn")) != "ok":
				problems += 1
		_ed.problems_pill.text = "⚠ Problèmes %d" % problems if problems > 0 else "✓ Problèmes 0"
		_ed.problems_pill.add_theme_color_override("font_color",
			ThemeColors.GOLD_LIGHT if problems > 0 else ThemeColors.SUCCESS)
		_ed.problems_pill.tooltip_text = "Ouvrir le panneau Problèmes / Historique / Journal" \
			if not _ed._dock_open else "Fermer le panneau"

# ---------------------------------------------------------------------------
# Dock « Problèmes » (refonte 04)
# ---------------------------------------------------------------------------

func _build_console_extras() -> void:
	_ed._graph_panel = _ed.graph_panel_node
	# --- Vues Scénario / PNJ / Cartes, sous les panneaux flottants -----------
	var canvas_host = _ed._graph_panel.get_parent() as Control
	if canvas_host != null:
		_ed._views_host = Control.new()
		_ed._views_host.name = "ViewsHost"
		_ed._views_host.mouse_filter = Control.MOUSE_FILTER_STOP
		_ed._views_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_ed._views_host.visible = false
		canvas_host.add_child(_ed._views_host)
		canvas_host.move_child(_ed._views_host, _ed._graph_panel.get_index() + 1)
		_ed._instantiate_views()
	# --- Minimap : panneau flottant « Plan d'ensemble » (bas-gauche) ---------
	var mini_script: Resource = null
	if ResourceLoader.exists("res://scripts/scenario_editor/panels/editor_minimap.gd"):
		mini_script = load("res://scripts/scenario_editor/panels/editor_minimap.gd")
	if mini_script is Script:
		_ed._minimap = (mini_script as Script).new() as Control
		if _ed._minimap != null:
			_ed.add_child(_ed._minimap)
			_ed._minimap.call("setup", _ed.graph_edit, func() -> Dictionary: return _ed._scenario)
			_ed._minimap.call("set_caption", MINIMAP_CAPTION)
			_ed._minimap.call("set_panel_size", MINIMAP_PANEL_SIZE)
			_ed._minimap.call("set_placement", "bottom_left", MINIMAP_MARGIN)
			_ed._minimap.call("set_enabled", true)
	# --- Palette de commandes (Ctrl+K) --------------------------------------
	var palette_script: Resource = null
	if ResourceLoader.exists("res://scripts/scenario_editor/panels/command_palette.gd"):
		palette_script = load("res://scripts/scenario_editor/panels/command_palette.gd")
	if palette_script is Script:
		_ed._palette = (palette_script as Script).new() as Control
		if _ed._palette != null:
			_ed.add_child(_ed._palette)
			_ed._palette.call("setup", _ed)
			_ed._palette.connect("action_chosen", _ed._on_palette_action)
	# --- Rail d'outils vertical flottant (canevas ouvert) --------------------
	_ed._build_tool_rail()
	# --- Dock : onglets Problèmes / Historique / Journal --------------------
	_ed._build_dock_tabs()
	_ed._set_dock_open(false)
	# --- Modes : activer les boutons Scénario / PNJ / Cartes ----------------
	var mode_defs: Array = [
		[MODE_GRAPH, _ed.get_node("%BtnModeGraph")],
		[MODE_SCENARIO, _ed.get_node("%BtnModeScenario")],
		[MODE_NPC, _ed.get_node("%BtnModeNpc")],
		[MODE_MAPS, _ed.get_node("%BtnModeMaps")],
	]
	for mode_variant in mode_defs:
		var mode_def: Array = mode_variant
		var mode_btn: Button = mode_def[1] as Button
		if mode_btn == null:
			continue
		var captured_mode := str(mode_def[0])
		_ed._mode_buttons[captured_mode] = mode_btn
		mode_btn.disabled = false
		mode_btn.tooltip_text = ""
		mode_btn.toggle_mode = true
		mode_btn.pressed.connect(func() -> void: _ed._set_mode(captured_mode))
	_ed._set_mode(MODE_GRAPH)
	_ed._journal_add("Console prête — scénario « %s »" % str(_ed._scenario.get("title", "")))
	_ed._history_add("Ouverture de l'éditeur")

func _build_tool_rail() -> void:
	var box = _ed.get_node("%RailBox") as VBoxContainer
	if box == null:
		return
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
	_ed._tool_buttons.clear()
	var tool_defs: Array = [
		[TOOL_SELECT, "◉", "Sélection (V)"],
		[TOOL_LINK, "⟜", "Créer un lien (L) : cliquez la source puis la cible"],
		[TOOL_NOTE, "✎", "Note (N) : cliquez le plan pour poser une note"],
		[TOOL_FRAME, "▭", "Cadre (C) : glissez pour encadrer un acte"],
	]
	for tool_variant in tool_defs:
		var tool_def: Array = tool_variant
		var tool_btn = _ed._make_console_button(str(tool_def[1]), str(tool_def[2]))
		tool_btn.toggle_mode = true
		tool_btn.name = "BtnTool%s" % str(tool_def[0]).capitalize()
		tool_btn.custom_minimum_size = Vector2(30, 28)
		tool_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		tool_btn.add_theme_font_size_override("font_size", 16)
		box.add_child(tool_btn)
		_ed._tool_buttons[str(tool_def[0])] = tool_btn
		var captured_tool := str(tool_def[0])
		tool_btn.pressed.connect(func() -> void: _ed._set_tool(captured_tool))
	var sep := HSeparator.new()
	sep.name = "RailSep"
	sep.custom_minimum_size = Vector2(22, 1)
	sep.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(sep)
	var rail_actions: Array = [
		["−", "Dézoomer le graphe", _ed._on_zoom_out_pressed],
		["+", "Zoomer le graphe", _ed._on_zoom_in_pressed],
		["⛶", "Cadrer tout le graphe (F)", _ed._on_fit_view_pressed],
	]
	for action_variant in rail_actions:
		var action: Array = action_variant
		var action_btn = _ed._make_console_button(str(action[0]), str(action[1]))
		action_btn.custom_minimum_size = Vector2(30, 28)
		action_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		action_btn.add_theme_font_size_override("font_size", 16)
		box.add_child(action_btn)
		action_btn.pressed.connect(action[2] as Callable)
	_ed._style_tool_buttons()

func _on_test_pressed() -> void:
	_ed._on_save_pressed()
	if _ed._dirty:
		return
	var scenario_id = str(_ed._scenario.get("id", ""))
	if scenario_id.is_empty():
		_ed._set_status("Erreur : scénario sans identifiant")
		return
	var setup_mode = "investigation" if _ed._is_investigation_mode() else "adventure"
	_ed._journal_add("Partie de test lancée sur « %s »" % scenario_id)
	GameData.go_to_game_setup(setup_mode, scenario_id)

func _instantiate_views() -> void:
	if _ed._views_host == null:
		return
	var script: Resource = null
	var views_path := "res://scripts/scenario_editor/panels/editor_views.gd"
	if ResourceLoader.exists(views_path):
		script = load(views_path)
	if not (script is Script):
		return
	_ed._views = (script as Script).new() as Control
	if _ed._views == null:
		return
	_ed._views.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ed._views_host.add_child(_ed._views)
	_ed._views.call("setup", _ed._scenario,
		func() -> Array: return MapData.maps,
		func() -> String: return _ed._selected_scene_id)
	if _ed._views.has_signal("scene_selected"):
		_ed._views.connect("scene_selected", _ed._on_view_scene_selected)
	if _ed._views.has_signal("request_add_npc"):
		_ed._views.connect("request_add_npc", _ed._on_add_npc_pressed)
	if _ed._views.has_signal("npc_changed"):
		_ed._views.connect("npc_changed", func() -> void:
			_ed._refresh_npc_list()
			_ed._mark_dirty("PNJ modifié"))
	if _ed._views.has_signal("map_link_changed"):
		_ed._views.connect("map_link_changed", func() -> void:
			_ed._refresh_scene_panel()
			_ed._mark_dirty("Carte liée à une scène"))

func _set_mode(mode: String) -> void:
	if mode != MODE_GRAPH and mode != MODE_SCENARIO and mode != MODE_NPC and mode != MODE_MAPS:
		mode = MODE_GRAPH
	_ed._mode = mode
	_ed._commit_scene_editor()
	if _ed._graph_panel != null:
		_ed._graph_panel.visible = mode == MODE_GRAPH
	if _ed._views_host != null:
		_ed._views_host.visible = mode != MODE_GRAPH
	# Panneaux flottants du canevas : seulement en vue Graphe.
	if _ed.canvas_overlay != null:
		_ed.canvas_overlay.visible = mode == MODE_GRAPH
	if _ed._minimap != null and is_instance_valid(_ed._minimap):
		_ed._minimap.call("set_enabled", mode == MODE_GRAPH)
	if _ed._views != null and is_instance_valid(_ed._views) and mode != MODE_GRAPH:
		_ed._views.call("set_mode", mode)
		_ed._views.call("refresh")
	for mode_key in _ed._mode_buttons.keys():
		_ed._style_tab_button(_ed._mode_buttons[mode_key] as Button, str(mode_key) == mode)
	match mode:
		MODE_SCENARIO:
			_ed._set_status("Vue Scénario")
		MODE_NPC:
			_ed._set_status("Vue PNJ")
		MODE_MAPS:
			_ed._set_status("Vue Cartes")
		_:
			_ed._set_status("Prêt")

func _on_view_scene_selected(scene_id: String) -> void:
	_ed._open_scene_editor(scene_id, false)
	if _ed._views != null and is_instance_valid(_ed._views):
		_ed._views.call("refresh")

func _on_validation_badge_pressed() -> void:
	_ed._set_mode(MODE_GRAPH)
	_ed._set_dock_tab(DOCK_TAB_ISSUES)
	_ed._set_dock_open(true)

func _update_validation_badge() -> void:
	if _ed._validation_badge == null:
		return
	var errors = QuestNavigation.validate_scenario_graph(_ed._scenario).size()
	var suggestions = _ed._graph_issues.size()
	var text := "%d erreur%s" % [errors, "s" if errors > 1 else ""]
	if errors == 0:
		text = "✓ 0 erreur"
	if suggestions > 0:
		text += " · %d suggestion%s" % [suggestions, "s" if suggestions > 1 else ""]
	_ed._validation_badge.text = text
	var color: Color = ThemeColors.SUCCESS if errors == 0 else ThemeColors.DANGER
	_ed._validation_badge.add_theme_color_override("font_color", color)
	_ed._validation_badge.tooltip_text = "Voir les problèmes du graphe (%d)" % suggestions


# ---------------------------------------------------------------------------
# Historique et journal (dock)
# ---------------------------------------------------------------------------

func _set_tool(tool: String) -> void:
	if tool != TOOL_SELECT and tool != TOOL_LINK and tool != TOOL_NOTE and tool != TOOL_FRAME:
		tool = TOOL_SELECT
	_ed._tool = tool
	_ed._link_source_id = ""
	if tool == TOOL_NOTE or tool == TOOL_FRAME:
		_ed.graph_edit.mouse_default_cursor_shape = Control.CURSOR_CROSS
	else:
		_ed.graph_edit.mouse_default_cursor_shape = Control.CURSOR_ARROW
	if _ed._link_overlay != null and is_instance_valid(_ed._link_overlay):
		_ed._link_overlay.call("clear_tool_preview")
	_ed._style_tool_buttons()
	match tool:
		TOOL_LINK:
			_ed._set_status("Outil Lien")
		TOOL_NOTE:
			_ed._set_status("Outil Note")
		TOOL_FRAME:
			_ed._set_status("Outil Cadre")
		_:
			_ed._set_status("Sélection")

func _style_tool_buttons() -> void:
	for tool_key in _ed._tool_buttons.keys():
		_ed._style_tab_button(_ed._tool_buttons[tool_key] as Button, str(tool_key) == _ed._tool)

## Ex-corps de `_ready` (apres les `setup`) : ordre de construction identique.
func bootstrap() -> void:
	_ed.get_node("%TopBar").back_pressed.connect(_ed._on_back_pressed)
	_ed.get_node("%ConfirmDiscard").confirmed.connect(_ed._on_confirm_discard)
	_ed.get_node("%BtnSave").pressed.connect(_ed._on_save_pressed)
	_ed.get_node("%BtnAddScene").pressed.connect(_ed._on_add_scene_pressed)
	_ed.get_node("%BtnAddNpc").pressed.connect(_ed._on_add_npc_pressed)
	if _ed.has_node("%BtnAddNpcPanel"):
		_ed.get_node("%BtnAddNpcPanel").pressed.connect(_ed._on_add_npc_pressed)
	_ed.get_node("%BtnSetStart").pressed.connect(_ed._on_set_start_pressed)
	_ed.get_node("%BtnDeleteScene").pressed.connect(_ed._on_delete_scene_pressed)
	_ed.get_node("%BtnAddTransition").pressed.connect(_ed._on_add_transition_pressed)
	_ed.get_node("%BtnAutoLayout").pressed.connect(_ed._on_auto_layout_pressed)
	_ed.get_node("%BtnFitView").pressed.connect(_ed._on_fit_view_pressed)
	_ed.get_node("%BtnValidate").pressed.connect(_ed._on_validate_pressed)
	_ed.get_node("%ConfirmDeleteScene").confirmed.connect(_ed._on_confirm_delete_scene)
	_ed._validation_badge = _ed.validation_btn
	_ed._hints_lbl = _ed.hints_lbl
	_ed._connect_console_buttons()
	_ed._slim_top_bar()
	_ed._install_backdrop()
	_ed._style_compact_ui()
	_ed._style_floating_panels()
	_ed.scene_maps.multi_selected.connect(_ed._on_scene_maps_multi_selected)
	_ed.scene_maps.item_selected.connect(func(_idx): _ed._on_scene_maps_changed())

	_ed._configure_graph_edit()
	_ed._setup_graph_popup()
	_ed._setup_option_buttons()
	_ed._apply_entry_context()
	_ed._load_scenario()
	_ed._connect_graph_signals()
	_ed._refresh_all()
	_ed._set_details_tab(DETAILS_TAB_SCENE)
	_ed._style_tab_button(_ed.mode_graph_btn, true)
	for disabled_tab in [_ed.get_node("%BtnModeScenario"), _ed.get_node("%BtnModeNpc"), _ed.get_node("%BtnModeMaps"), _ed.get_node("%BtnDockHistory"), _ed.get_node("%BtnDockJournal")]:
		_ed._style_tab_button(disabled_tab, false)
	_ed._style_tab_button(_ed.dock_issues_btn, true)
	_ed._build_console_extras()
	_ed._update_zoom_label()
	_ed.call_deferred("_run_initial_fit")
	_ed.call_deferred("_enforce_compact_buttons")
	_ed.call_deferred("_balance_top_bar")
	if not _ed.top_bar.resized.is_connected(_ed._balance_top_bar):
		_ed.top_bar.resized.connect(_ed._balance_top_bar)
