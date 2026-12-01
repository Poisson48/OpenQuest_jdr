extends Control

const UiShortcuts := preload("res://scripts/shared/ui_shortcuts.gd")

const QuestNavigation = preload("res://scripts/quest_navigation.gd")
const GraphControllerScript := preload("res://scripts/scenario_editor/graph_controller.gd")
const SceneInspectorScript := preload("res://scripts/scenario_editor/scene_inspector.gd")
const DockHistoryScript := preload("res://scripts/scenario_editor/dock_history.gd")
const TransitionsPanelScript := preload("res://scripts/scenario_editor/transitions_panel.gd")
const EditorCommandsScript := preload("res://scripts/scenario_editor/editor_commands.gd")
const PaletteControllerScript := preload("res://scripts/scenario_editor/palette_controller.gd")
const NotesAnnotationsScript := preload("res://scripts/scenario_editor/notes_annotations.gd")
const MetaPanelScript := preload("res://scripts/scenario_editor/meta_panel.gd")
const ConsoleChromeScript := preload("res://scripts/scenario_editor/console_chrome.gd")
const ScenarioEditorStyle := preload("res://scripts/scenario_editor/scenario_editor_style.gd")

## Inspecteur de droite (≈ 390 px, style Atelier).
const INSPECTOR_WIDTH := 380.0
## Panneau flottant « Plan d'ensemble » (minimap) en bas-gauche du canevas.
const MINIMAP_CAPTION := ConsoleChromeScript.MINIMAP_CAPTION
const MINIMAP_PANEL_SIZE := ConsoleChromeScript.MINIMAP_PANEL_SIZE
const MINIMAP_MARGIN := ConsoleChromeScript.MINIMAP_MARGIN
## Onglets de l'inspecteur de droite (refonte 04).
const DETAILS_TAB_SCENE := SceneInspectorScript.DETAILS_TAB_SCENE
const DETAILS_TAB_BRANCHES := SceneInspectorScript.DETAILS_TAB_BRANCHES
const DETAILS_TAB_META := SceneInspectorScript.DETAILS_TAB_META
## Modes du centre (refonte 04 « Console de nœuds »).
const MODE_GRAPH := ConsoleChromeScript.MODE_GRAPH
const MODE_SCENARIO := ConsoleChromeScript.MODE_SCENARIO
const MODE_NPC := ConsoleChromeScript.MODE_NPC
const MODE_MAPS := ConsoleChromeScript.MODE_MAPS
## Outils de la sous-barre.
const TOOL_SELECT := GraphControllerScript.TOOL_SELECT
const TOOL_LINK := GraphControllerScript.TOOL_LINK
const TOOL_NOTE := GraphControllerScript.TOOL_NOTE
const TOOL_FRAME := GraphControllerScript.TOOL_FRAME
## Onglets du dock bas.
const DOCK_TAB_ISSUES := DockHistoryScript.DOCK_TAB_ISSUES
const DOCK_TAB_HISTORY := DockHistoryScript.DOCK_TAB_HISTORY
const DOCK_TAB_JOURNAL := DockHistoryScript.DOCK_TAB_JOURNAL

@onready var status_lbl: Label = %LblStatus
@onready var graph_edit: GraphEdit = %GraphEdit
@onready var graph_health_lbl: Label = %LblGraphHealth
@onready var meta_title: LineEdit = %MetaTitle
@onready var meta_synopsis: TextEdit = %MetaSynopsis
@onready var meta_setting: TextEdit = %MetaSetting
@onready var meta_format: OptionButton = %MetaFormat
@onready var meta_roster: OptionButton = %MetaRoster
@onready var meta_mystery: TextEdit = %MetaMystery
@onready var lbl_mystery: Label = %LblMystery
@onready var meta_start_scene: OptionButton = %MetaStartScene
@onready var npc_list: VBoxContainer = %NpcList
@onready var lbl_no_selection: Label = %LblNoSelection
@onready var scene_editor: VBoxContainer = %SceneEditor
@onready var lbl_scene_id: Label = %LblSceneId
@onready var scene_title: LineEdit = %SceneTitle
@onready var scene_tags: LineEdit = %SceneTags
@onready var scene_maps: ItemList = %SceneMaps
@onready var scene_content: TextEdit = %SceneContent
@onready var transitions_list: VBoxContainer = %TransitionsList
@onready var scene_badge_lbl: Label = %LblSceneBadge
# --- Console de nœuds (refonte 04) : barre slim, inspecteur, dock ---
@onready var scenario_badge_lbl: Label = %LblScenarioBadge
@onready var scenario_badge_id_lbl: Label = %LblScenarioBadgeId
@onready var graph_count_lbl: Label = %LblGraphCount
@onready var zoom_lbl: Label = %LblZoom
@onready var mode_graph_btn: Button = %BtnModeGraph
@onready var details_btn_scene: Button = %BtnDetailsScene
@onready var details_btn_branches: Button = %BtnDetailsBranches
@onready var details_btn_meta: Button = %BtnDetailsMeta
@onready var details_scene_tab: VBoxContainer = %DetailsSceneTab
@onready var details_branches_tab: VBoxContainer = %DetailsBranchesTab
@onready var details_meta_tab: VBoxContainer = %DetailsMetaTab
@onready var branches_hint_lbl: Label = %LblBranchesHint
@onready var dock_issues_list: VBoxContainer = %DockIssuesList
@onready var dock_issues_btn: Button = %BtnDockIssues
@onready var dock_issue_count_lbl: Label = %LblIssueCount
# --- Mix Atelier : barre slim, canevas ouvert, panneaux flottants ---
@onready var top_bar: HBoxContainer = %TopBar
@onready var search_btn: Button = %BtnTopSearch
@onready var health_summary_btn: Button = %BtnHealthSummary
@onready var validation_btn: Button = %BtnValidation
@onready var test_btn: Button = %BtnTest
@onready var problems_pill: Button = %BtnProblemsPill
@onready var dock_panel: PanelContainer = %DockPanel
@onready var dock_close_btn: Button = %BtnDockClose
@onready var graph_panel_node: PanelContainer = %GraphPanel
@onready var canvas_overlay: Control = %CanvasOverlay
@onready var tool_rail: PanelContainer = %ToolRail
@onready var legend_pill: PanelContainer = %LegendPill
@onready var zoom_pill: PanelContainer = %ZoomPill
@onready var hint_pill: PanelContainer = %HintPill
@onready var legend_health_lbl: Label = %LblLegendHealth
@onready var scene_badge_panel: PanelContainer = %ScenarioBadgePanel
@onready var scene_kicker_lbl: Label = %LblSceneKicker
@onready var scene_title_big: Label = %LblSceneTitleBig
@onready var scene_id_chip: PanelContainer = %SceneIdChip
@onready var scene_tag_chips: HFlowContainer = %SceneTagChips
@onready var scene_map_chips: HFlowContainer = %SceneMapChips
@onready var scene_npc_chips: HFlowContainer = %SceneNpcChips
@onready var scene_npc_col: VBoxContainer = %SceneNpcCol
@onready var duplicate_scene_btn: Button = %BtnDuplicateScene
@onready var scene_action_bar: VBoxContainer = %SceneActionBar
@onready var branches_count_lbl: Label = %LblTransitions
@onready var hints_lbl: Label = %LblHints

var _scenario: Dictionary = {}
var _selected_scene_id: String = ""
var _rebuilding_graph: bool = false
var _locked_roster: String = ""
var _locked_format: String = ""
var _dirty: bool = false
var _pending_action: Callable = Callable()
var _graph_popup: PopupMenu
var _pending_focus_scene_id: String = ""
var _graph_panning: bool = false
var _graph_pan_last: Vector2 = Vector2.ZERO
var _refreshing_scene_maps: bool = false
var _rebuild_scheduled: bool = false
var _link_overlay: Control = null
var _details_tab: String = DETAILS_TAB_SCENE
var _graph_issues: Array = []
var _initial_fit_done: bool = false
# --- Console de nœuds : modes, outils, vues, palette, minimap, dock ---------
var _mode: String = MODE_GRAPH
var _tool: String = TOOL_SELECT
var _dock_tab: String = DOCK_TAB_ISSUES
var _dock_open: bool = false
var _link_source_id: String = ""
var _views: Control = null
var _palette: Control = null
var _minimap: Control = null
var _graph_panel: Control = null
var _views_host: Control = null
var _dock_issues_panel: Control = null
var _dock_history_panel: Control = null
var _dock_journal_panel: Control = null
var _validation_badge: Button = null
var _hints_lbl: Label = null
var _mode_buttons: Dictionary = {}
var _tool_buttons: Dictionary = {}
var _dock_buttons: Dictionary = {}
var _history_entries: Array = []
var _journal_entries: Array = []
var _frame_dragging: bool = false
var _frame_drag_start: Vector2 = Vector2.ZERO
var _note_dialog: ConfirmationDialog = null
var _note_edit: LineEdit = null
var _note_editing_id: String = ""
var _link_last_sid: String = ""
var _link_click_ms: int = 0
var _graph = GraphControllerScript.new()
var _scene_panel = SceneInspectorScript.new()
var _dock = DockHistoryScript.new()
var _transitions = TransitionsPanelScript.new()
var _commands = EditorCommandsScript.new()
var _palette_ctl = PaletteControllerScript.new()
var _notes_panel = NotesAnnotationsScript.new()
var _meta = MetaPanelScript.new()
var _chrome = ConsoleChromeScript.new()

func _ready() -> void:
	_scene_panel.setup(self)
	_dock.setup(self)
	_transitions.setup(self)
	_graph.setup(self)
	_chrome.setup(self)
	_meta.setup(self)
	_notes_panel.setup(self)
	_palette_ctl.setup(self)
	_commands.setup(self)
	_chrome.bootstrap()

## Cadrage initial : le graphe est reconstruit en différé et les tailles de cartes
## sont appliquées après coup. Cadrer trop tôt donnait un zoom minimal (35 %) et
## des cartes coupées. On attend la fin du rebuild + stabilisation du layout.
func _run_initial_fit() -> void:
	_chrome._run_initial_fit()

## Sélectionne la scène de départ à l'ouverture (sinon le panneau détails reste
## vide et le graphe n'a aucun nœud sélectionné).
func _auto_select_start_scene() -> void:
	_chrome._auto_select_start_scene()

## Barre haute compacte du mix Atelier : fil d'Ariane et titre resserrés, le
## badge scénario suit directement le titre, le champ de recherche occupe le
## centre et les actions restent à droite.
func _slim_top_bar() -> void:
	ScenarioEditorStyle.slim_top_bar(self)

## Fond de page façon Atelier : aplat très sombre + trame de points sur TOUTE la
## fenêtre, et canevas du graphe transparent (ni panneau opaque, ni grille
## GraphEdit) pour laisser respirer le « côté ouvert ». Aucun dégradé.
func _install_backdrop() -> void:
	ScenarioEditorStyle.install_backdrop(self)


## Branche les contrôles propres à la console (sous-barre, onglets, dock).
func _connect_console_buttons() -> void:
	_chrome._connect_console_buttons()

## Tailles compactes : l'autoload ButtonSizing impose 48 px de haut à tous les
## boutons ; la barre slim et les panneaux flottants ont besoin de contrôles de
## 26 à 34 px. `skip_button_sizing` empêche l'écrasement (posé avant le passage
## différé de l'autoload), `_enforce_compact_buttons` le re-applique ensuite.
func _style_compact_ui() -> void:
	ScenarioEditorStyle.style_compact_ui(self)


## Centre visuellement le champ de recherche dans la barre haute : les deux
## ressorts autour de lui reçoivent la place restante, recalculée à chaque
## redimensionnement (sinon il dérive vers la droite à cause des actions).
func _balance_top_bar() -> void:
	ScenarioEditorStyle.balance_top_bar(self)

## Re-applique les tailles compactes après le passage différé de ButtonSizing.
func _enforce_compact_buttons() -> void:
	ScenarioEditorStyle.enforce_compact_buttons(self)

## Style commun des panneaux flottants du canevas (pilules sombres arrondies).
func _style_floating_panels() -> void:
	ScenarioEditorStyle.style_floating_panels(self)


func _configure_graph_edit() -> void:
	_graph._configure_graph_edit()

## Vrai si l'objet expose la propriété donnée (compat. versions de Godot).
func _property_exists(obj: Object, property_name: String) -> bool:
	return _chrome._property_exists(obj, property_name)

## Overlay des branches, dessiné AU-DESSUS des cartes : GraphEdit trace ses
## liens sous les GraphNode (invisibles dès que deux scènes se chevauchent).
## L'overlay gère les peignes de séparation, les détours et les libellés.
func _setup_link_overlay() -> void:
	_graph._setup_link_overlay()

func _notify_links_changed() -> void:
	_graph._notify_links_changed()

## Suivi du survol (indispensable : l'overlay est traversant, donc sans souris)
## et suppression d'une branche au clic droit sur le lien *visible*.
func _input(event: InputEvent) -> void:
	_graph._input(event)

func _on_graph_gui_input(event: InputEvent) -> void:
	_graph._on_graph_gui_input(event)

func _is_pointer_over_graph_node() -> bool:
	return _graph._is_pointer_over_graph_node()

func _stop_graph_panning() -> void:
	_graph._stop_graph_panning()

func _setup_option_buttons() -> void:
	_meta._setup_option_buttons()

func _rebuild_format_options_for_context() -> void:
	_meta._rebuild_format_options_for_context()

func _apply_entry_context() -> void:
	_meta._apply_entry_context()

func _load_scenario() -> void:
	_meta._load_scenario()

func _setup_graph_popup() -> void:
	_graph._setup_graph_popup()

func _connect_graph_signals() -> void:
	_graph._connect_graph_signals()

func _refresh_all() -> void:
	_chrome._refresh_all()

func _sync_meta_ui() -> void:
	_meta._sync_meta_ui()

func _is_investigation_mode() -> bool:
	return _meta._is_investigation_mode()

func _update_mode_dropdowns_visibility() -> void:
	_meta._update_mode_dropdowns_visibility()

func _refresh_start_scene_options() -> void:
	_meta._refresh_start_scene_options()

func _on_start_scene_selected(_idx: int) -> void:
	_meta._on_start_scene_selected(_idx)

func _on_meta_changed(_arg = null) -> void:
	_meta._on_meta_changed(_arg)

func _update_mystery_visibility() -> void:
	_meta._update_mystery_visibility()

func _refresh_graph_health() -> void:
	_chrome._refresh_graph_health()

## En-tête : titre du scénario + badge d'identifiant (barre slim du mix Atelier).
func _update_scenario_header() -> void:
	_meta._update_scenario_header()

## Compteur « N nœuds · M liens » de la sous-barre.
func _update_graph_counters(analysis: Dictionary) -> void:
	_chrome._update_graph_counters(analysis)

## Pilule légende (santé du graphe) + pilule « Problèmes » du canevas ouvert.
func _update_canvas_chrome() -> void:
	_chrome._update_canvas_chrome()

## Reconstruit la liste des problèmes à partir de l'analyse du graphe.
## Heuristiques volontairement simples : erreurs bloquantes, accessibilité,
## scènes terminales sans carte, carrefours illisibles, branches MJ d'acte.
func _refresh_dock(analysis: Dictionary = {}) -> void:
	_dock._refresh_dock(analysis)

func _collect_graph_issues(analysis: Dictionary) -> Array:
	return _dock._collect_graph_issues(analysis)

func _create_dock_issue_row(issue: Dictionary) -> HBoxContainer:
	return _dock._create_dock_issue_row(issue)

func _issue_rank(issue: Dictionary) -> int:
	return _dock._issue_rank(issue)

## Numéro d'acte déduit des tags d'une scène (« acte-2 », « act-2 »), 0 sinon.
func _scene_act_number(scene: Dictionary) -> int:
	return _dock._scene_act_number(scene)

func _on_zoom_in_pressed() -> void:
	_graph._on_zoom_in_pressed()

func _on_zoom_out_pressed() -> void:
	_graph._on_zoom_out_pressed()

func _set_graph_zoom(value: float) -> void:
	_graph._set_graph_zoom(value)

func _update_zoom_label() -> void:
	_graph._update_zoom_label()

## Bascule l'inspecteur de droite entre Scène / Branches / Métadonnées.
func _set_details_tab(tab: String) -> void:
	if tab != DETAILS_TAB_SCENE and tab != DETAILS_TAB_BRANCHES and tab != DETAILS_TAB_META:
		tab = DETAILS_TAB_SCENE
	_details_tab = tab
	details_scene_tab.visible = tab == DETAILS_TAB_SCENE
	details_branches_tab.visible = tab == DETAILS_TAB_BRANCHES
	details_meta_tab.visible = tab == DETAILS_TAB_META
	_style_tab_button(details_btn_scene, tab == DETAILS_TAB_SCENE)
	_style_tab_button(details_btn_branches, tab == DETAILS_TAB_BRANCHES)
	_style_tab_button(details_btn_meta, tab == DETAILS_TAB_META)
	# La rangée d'actions reste collée en bas de l'inspecteur (hors scroll).
	if scene_action_bar != null:
		scene_action_bar.visible = tab == DETAILS_TAB_SCENE and not _selected_scene_id.is_empty()
	if tab == DETAILS_TAB_BRANCHES:
		_refresh_transitions_ui()

## Style « toggle » des onglets : filet or + fond accentué sur l'onglet actif.
func _style_tab_button(btn: Button, active: bool) -> void:
	ScenarioEditorStyle.style_tab_button(btn, active)

func _rebuild_graph() -> void:
	_graph._rebuild_graph()

func _rebuild_graph_deferred() -> void:
	_graph._rebuild_graph_deferred()

func _sync_graph_layout_from_nodes() -> void:
	_graph._sync_graph_layout_from_nodes()

func _build_scene_graph_node(scene: Dictionary, sid: String, index: int, is_unreachable: bool) -> GraphNode:
	return _graph._build_scene_graph_node(scene, sid, index, is_unreachable)

func _apply_all_graph_connections() -> void:
	_graph._apply_all_graph_connections()

func _set_connection_activity_for_transition(from_name: StringName, to_name: StringName, transition: Dictionary) -> void:
	_graph._set_connection_activity_for_transition(from_name, to_name, transition)

func _connect_graph_edge(from_id: String, to_id: String, transition: Dictionary = {}) -> void:
	_graph._connect_graph_edge(from_id, to_id, transition)

func _disconnect_graph_edge(from_id: String, to_id: String) -> void:
	_graph._disconnect_graph_edge(from_id, to_id)

func _refresh_graph_node_chrome(scene_id: String = "") -> void:
	_graph._refresh_graph_node_chrome(scene_id)

func _scene_graph_pos(scene: Dictionary, index: int) -> Vector2:
	return _graph._scene_graph_pos(scene, index)

func _stable_graph_node_name(scene_id: String) -> String:
	return _graph._stable_graph_node_name(scene_id)

func _graph_node_name_for_id(scene_id: String) -> StringName:
	return _graph._graph_node_name_for_id(scene_id)

func _scene_index_for_id(scene_id: String) -> int:
	return _graph._scene_index_for_id(scene_id)

func _get_scene_dict(scene_id: String) -> Dictionary:
	return _graph._get_scene_dict(scene_id)

func _on_graph_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	_graph._on_graph_connection_request(from_node, from_port, to_node, to_port)

func _on_graph_disconnection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	_graph._on_graph_disconnection_request(from_node, from_port, to_node, to_port)

func _scene_id_from_graph_node(node_name: StringName) -> String:
	return _graph._scene_id_from_graph_node(node_name)

func _on_graph_node_selected(node: Node) -> void:
	_graph._on_graph_node_selected(node)

func _on_graph_scene_activated(scene_id: String) -> void:
	_graph._on_graph_scene_activated(scene_id)

func _on_graph_scene_focus_requested(scene_id: String) -> void:
	_graph._on_graph_scene_focus_requested(scene_id)

func _open_scene_editor(sid: String, focus_fields: bool = false) -> void:
	_scene_panel._open_scene_editor(sid, focus_fields)

func _focus_scene_editor_fields() -> void:
	_scene_panel._focus_scene_editor_fields()

func _refresh_graph_selection_styles() -> void:
	_graph._refresh_graph_selection_styles()

func _on_graph_node_resize_request(node: GraphNode, new_minsize: Vector2) -> void:
	_graph._on_graph_node_resize_request(node, new_minsize)

func _store_scene_graph_size(sid: String, sz: Vector2) -> void:
	_graph._store_scene_graph_size(sid, sz)

func _on_graph_popup_request(at_position: Vector2) -> void:
	_graph._on_graph_popup_request(at_position)

func _on_graph_node_context_requested(scene_id: String, screen_pos: Vector2) -> void:
	_graph._on_graph_node_context_requested(scene_id, screen_pos)

func _show_graph_scene_popup(context_scene_id: String, screen_pos: Vector2) -> void:
	_graph._show_graph_scene_popup(context_scene_id, screen_pos)

func _on_graph_popup_index_pressed(index: int) -> void:
	_graph._on_graph_popup_index_pressed(index)

func _select_and_focus_scene(sid: String) -> void:
	_graph._select_and_focus_scene(sid)

func _focus_graph_on_scene(sid: String) -> void:
	_graph._focus_graph_on_scene(sid)

func _on_graph_node_dragged(node: Node) -> void:
	_graph._on_graph_node_dragged(node)

func _on_graph_end_node_move() -> void:
	_graph._on_graph_end_node_move()

func _persist_graph_node_layout(node: GraphNode) -> void:
	_graph._persist_graph_node_layout(node)

func _scene_graph_size(scene: Dictionary) -> Vector2:
	return _graph._scene_graph_size(scene)

func _refresh_scene_panel() -> void:
	_scene_panel._refresh_scene_panel()

## Chips de tags de la scène (sous le grand titre, façon Atelier).
func _refresh_tag_chips(tags: Array) -> void:
	_scene_panel._refresh_tag_chips(tags)

## Colonnes « Cartes liées » / « PNJ présents » : chips (masquées si vide).
func _refresh_scene_link_chips(scene: Dictionary) -> void:
	_scene_panel._refresh_scene_link_chips(scene)

## Chip compact (pilule teintée) pour l'inspecteur.
func _make_chip(text: String, color: Color) -> Control:
	return ScenarioEditorStyle.make_chip(text, color)

func _clear_chip_row(row: HFlowContainer) -> void:
	_scene_panel._clear_chip_row(row)

func _refresh_scene_maps_ui(scene: Dictionary) -> void:
	_scene_panel._refresh_scene_maps_ui(scene)

func _on_scene_maps_multi_selected(_index: int, _selected: bool) -> void:
	_scene_panel._on_scene_maps_multi_selected(_index, _selected)

func _on_scene_maps_changed() -> void:
	_scene_panel._on_scene_maps_changed()

func _commit_scene_maps_from_ui() -> void:
	_scene_panel._commit_scene_maps_from_ui()

func _ensure_map_linked_to_scenario(map_id: String) -> void:
	_scene_panel._ensure_map_linked_to_scenario(map_id)

func _commit_scene_editor() -> void:
	_scene_panel._commit_scene_editor()

func _refresh_transitions_ui() -> void:
	_transitions._refresh_transitions_ui()

## Carte de branche (style Atelier) : barre de couleur à gauche (or = défaut,
## bleu = branche, violet = MJ), nom sur la première ligne, cible en dessous,
## badge DÉFAUT / BRANCHE / MJ à droite.
func _create_transition_row(from_id: String, index: int, transition: Dictionary) -> PanelContainer:
	return _transitions._create_transition_row(from_id, index, transition)

## Met la carte de branche au format compact de l'inspecteur Atelier.
func _style_transition_row(row: PanelContainer, transition: Dictionary) -> void:
	ScenarioEditorStyle.style_transition_row(row, transition)

func _populate_target_options(opt: OptionButton, selected_id: String, exclude_id: String = "", transition_index: int = -1) -> void:
	_transitions._populate_target_options(opt, selected_id, exclude_id, transition_index)

func _on_transition_target_changed(from_id: String, index: int, to_id: String) -> void:
	_transitions._on_transition_target_changed(from_id, index, to_id)

func _transition_to_at(from_id: String, index: int) -> String:
	return _transitions._transition_to_at(from_id, index)

func _refresh_outgoing_connection_styles(from_id: String) -> void:
	_graph._refresh_outgoing_connection_styles(from_id)

func _update_transition_field(from_id: String, index: int, field: String, value: Variant) -> void:
	_transitions._update_transition_field(from_id, index, field, value)

func _clear_default_transitions(from_id: String) -> void:
	_transitions._clear_default_transitions(from_id)

func _has_transition(from_id: String, to_id: String) -> bool:
	return _transitions._has_transition(from_id, to_id)

func _add_or_update_transition(from_id: String, to_id: String, label: String, default: bool, gm_only: bool) -> void:
	_transitions._add_or_update_transition(from_id, to_id, label, default, gm_only)

func _remove_transition(from_id: String, to_id: String) -> void:
	_transitions._remove_transition(from_id, to_id)

func _remove_transition_at(from_id: String, index: int) -> void:
	_transitions._remove_transition_at(from_id, index)

func _on_add_transition_pressed() -> void:
	_transitions._on_add_transition_pressed()

func _on_add_scene_pressed() -> void:
	_scene_panel._on_add_scene_pressed()

func _on_set_start_pressed() -> void:
	_scene_panel._on_set_start_pressed()

func _on_delete_scene_pressed() -> void:
	_scene_panel._on_delete_scene_pressed()

func _on_confirm_delete_scene() -> void:
	_scene_panel._on_confirm_delete_scene()

func _on_auto_layout_pressed() -> void:
	_graph._on_auto_layout_pressed()

## Cadre tout le graphe DANS L'ESPACE LIBRE du canevas : les marges réservées
## aux panneaux flottants (rail à gauche, pilules/minimap en bas) ne sont pas
## recouvertes par des cartes — c'est ce qui permet un canevas plein écran sans
## dock fixe tout en gardant les cartes lisibles.
func _on_fit_view_pressed() -> void:
	_graph._on_fit_view_pressed()

func _on_validate_pressed() -> void:
	_dock._on_validate_pressed()

func _refresh_npc_list() -> void:
	_scene_panel._refresh_npc_list()

func _create_npc_row(index: int, npc: Dictionary) -> PanelContainer:
	return _scene_panel._create_npc_row(index, npc)

func _on_add_npc_pressed() -> void:
	_scene_panel._on_add_npc_pressed()

func _on_save_pressed() -> void:
	_commands._on_save_pressed()

func _validate_scenario(scenario: Dictionary) -> String:
	return _dock._validate_scenario(scenario)

func _unhandled_input(event: InputEvent) -> void:
	_commands._unhandled_input(event)

func _on_back_pressed() -> void:
	_commands._on_back_pressed()

func _on_confirm_discard() -> void:
	_commands._on_confirm_discard()

func _go_back() -> void:
	_commands._go_back()

func _mark_dirty(status: String = "") -> void:
	_commands._mark_dirty(status)

func _set_status(text: String) -> void:
	_commands._set_status(text)

## Construit les éléments de la refonte qui ne sont pas dans la scène : vues
## Scénario / PNJ / Cartes, rail d'outils vertical, palette Ctrl+K, minimap
## flottante, onglets du dock et activation des modes.
func _build_console_extras() -> void:
	_chrome._build_console_extras()

## Rail vertical flottant : 4 outils + séparateur + zoom − / + / cadrer.
func _build_tool_rail() -> void:
	_chrome._build_tool_rail()

## Ouvre / ferme le dock flottant (masqué par défaut : côté ouvert d'Atelier).
func _set_dock_open(open: bool) -> void:
	_dock._set_dock_open(open)

func _toggle_dock() -> void:
	_dock._toggle_dock()

## Enregistre le scénario puis lance une partie de test (même logique que la
## liste de scénarios : GameData.go_to_game_setup avec le format courant).
func _on_test_pressed() -> void:
	_chrome._on_test_pressed()

## Duplique la scène sélectionnée (titre, contenu, tags, cartes, branches).
func _on_duplicate_scene_pressed() -> void:
	_scene_panel._on_duplicate_scene_pressed()


## Instancie les vues Scénario / PNJ / Cartes (script séparé).
func _instantiate_views() -> void:
	_chrome._instantiate_views()


## Crée un bouton compact style console.
func _make_console_button(text: String, tooltip: String) -> Button:
	return ScenarioEditorStyle.make_console_button(text, tooltip)


## Change le mode central : Graphe ou vue Scénario / PNJ / Cartes.
func _set_mode(mode: String) -> void:
	_chrome._set_mode(mode)


func _on_view_scene_selected(scene_id: String) -> void:
	_chrome._on_view_scene_selected(scene_id)


## Construit les panneaux Historique / Journal du dock (en plus des Problèmes).
func _build_dock_tabs() -> void:
	_dock._build_dock_tabs()


func _set_dock_tab(tab: String) -> void:
	_dock._set_dock_tab(tab)


func _on_validation_badge_pressed() -> void:
	_chrome._on_validation_badge_pressed()


func _update_validation_badge() -> void:
	_chrome._update_validation_badge()

func _history_add(text: String) -> void:
	_dock._history_add(text)


func _journal_add(text: String) -> void:
	_dock._journal_add(text)


func _render_history() -> void:
	_dock._render_history()


func _render_journal() -> void:
	_dock._render_journal()


func _make_dock_row(time_text: String, text: String) -> Control:
	return _dock._make_dock_row(time_text, text)


func _make_dock_label(text: String, muted: bool) -> Label:
	return _dock._make_dock_label(text, muted)

func _set_tool(tool: String) -> void:
	_chrome._set_tool(tool)


func _style_tool_buttons() -> void:
	_chrome._style_tool_buttons()


## En mode Lien : premier clic = source, second = cible → crée la branche.
func _handle_link_click(scene_id: String) -> void:
	_commands._handle_link_click(scene_id)


func _scene_title(scene_id: String) -> String:
	return _scene_panel._scene_title(scene_id)

## Convertit une position écran en coordonnées graphe (position_offset).
func _graph_point_from_global(global_pos: Vector2) -> Vector2:
	return _graph._graph_point_from_global(global_pos)


## Gère les clics de souris quand un outil d'annotation est actif.
func _handle_annotation_input(event: InputEvent) -> bool:
	return _notes_panel._handle_annotation_input(event)


func _set_tool_preview_graph(rect: Rect2) -> void:
	_graph._set_tool_preview_graph(rect)


func _clear_tool_preview() -> void:
	_graph._clear_tool_preview()


## Notes du plan : stockées dans le scénario (`editorNotes`), dessinées par
## l'overlay ; clic = éditer, clic droit = supprimer.
func _notes() -> Array:
	return _notes_panel._notes()


func _create_note_at(point: Vector2) -> void:
	_notes_panel._create_note_at(point)


func _find_note_at(point: Vector2) -> Dictionary:
	return _notes_panel._find_note_at(point)


func _delete_note_at(point: Vector2) -> bool:
	return _notes_panel._delete_note_at(point)


func _ensure_note_dialog() -> void:
	_notes_panel._ensure_note_dialog()


func _open_note_dialog(note_id: String) -> void:
	_notes_panel._open_note_dialog(note_id)


func _on_note_dialog_confirmed() -> void:
	_notes_panel._on_note_dialog_confirmed()


## Cadres libres : stockés dans le scénario (`editorFrames`), dessinés SOUS les
## cartes avec les cadres d'actes.
func _create_frame(rect: Rect2) -> void:
	_notes_panel._create_frame(rect)

func _open_palette() -> void:
	_palette_ctl._open_palette()


func _palette_items() -> Array:
	return _palette_ctl._palette_items()


func _on_palette_action(id: String) -> void:
	_palette_ctl._on_palette_action(id)


func _is_text_input_focused() -> bool:
	return _palette_ctl._is_text_input_focused()
