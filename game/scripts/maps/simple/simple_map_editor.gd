extends Control

## Éditeur 2D (mode Simple) : même flux que l'éditeur complexe
## (outils, inspecteur, calques, biblio, undo) sur InteractiveMap.

signal open_map_requested(map_id: String)
signal place_on_world_requested(world_id: String, local_id: String)
signal save_requested

const InteractiveMapScript := preload("res://scripts/interactive_map.gd")
const DocumentScript := preload("res://scripts/maps/editor/map_edit_document.gd")
const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")
const AssetLibraryScript := preload("res://scripts/maps/map_asset_library.gd")
const EffectPresetsScript := preload("res://scripts/maps/map_effect_presets.gd")
const TemplatesScript := preload("res://scripts/maps/editor/map_editor_templates.gd")
const LinkOverlayScript := preload("res://scripts/maps/simple/simple_link_overlay.gd")
## Interaction des lieux (cartes 2D simples illustrées) : preload plutôt que
## `class_name` pour ne pas dépendre de l'ordre de scan du projet.
const MapInteractionScript := preload("res://scripts/maps/map_interaction.gd")

## Filtres du dialogue d'import de fond de carte (mêmes familles que la biblio).
const BACKGROUND_IMAGE_FILTERS := [
	"*.png ; Images PNG",
	"*.jpg, *.jpeg ; Images JPEG",
	"*.webp ; Images WebP",
]

## Formes de l'outil Lieu : rectangle au glisser, cercle au glisser, polygone
## point par point (double-clic / Entrée pour fermer, Échap pour annuler).
const AREA_SHAPES := [
	{"id": "rect", "label": "▭ Rectangle"},
	{"id": "circle", "label": "⭕ Cercle"},
	{"id": "polygon", "label": "⬡ Polygone"},
]

var doc = DocumentScript.new()
var _editable: bool = true
var _tool: String = ToolsScript.PAINT
var _snap_mode: String = "cell"
var _paint_tile: String = "grass"
var _marker_type: String = "npc"
# --- Outil Token (PJ / PNJ) -------------------------------------------------
var _token_kind: String = "npc"        # "npc" (PNJ) ou "member" (PJ)
var _token_label: String = "PNJ"
var _token_role: String = ""
var _token_color: String = "#7fb0d9"
var _token_gm_only: bool = false
# --- Outils Zone / Effet ----------------------------------------------------
var _zone_label: String = "Zone"
var _zone_color: String = "#c9a227"
var _zone_radius: float = 1.5
var _zone_gm_only: bool = false
var _effect_preset: String = "fire"
var _effect_radius: float = 1.0
var _effect_label: String = ""
var _effect_gm_only: bool = false
var _area_label: String = ""
var _area_category: String = "building"
## Forme de l'outil Lieu : "rect", "circle" ou "polygon".
var _area_shape: String = "rect"
## Sommets du polygone en cours (coordonnées continues de grille).
var _area_points: Array = []
var _last_click_cell: Vector2i = Vector2i(-1, -1)
var _last_click_ms: int = 0
## Fond de carte illustré : dialogue d'import + dernière erreur d'E/S.
var _background_import_dialog: FileDialog
## Calibration d'échelle en cours (deux clics puis distance en cases).
var _calibrating := false
var _calib_points: Array[Vector2i] = []
## L'outil Mur pose des portes (isDoor) plutôt que des murs pleins.
var _wall_as_door := false
## Hôte du rail d'outils (reconstruit quand le mode de fond change).
var _rail_host: VBoxContainer
var _btn_calibrate_tool: Button

## Outils masqués sur carte illustrée (fond importé) : la peinture de tuiles et
## les décors pixel n'y ont pas de sens. Constante littérale (ids de
## MapEditorTools : "paint", "bucket", "prop", "template").
const ILLUSTRATED_HIDDEN_TOOLS := ["paint", "bucket", "prop", "template"]
var _last_io_error: String = ""
var _prop_asset: String = ""
var _prop_size: float = 2.0
var _brush_size: int = 0
var _link_target: String = ""
var _link_label: String = ""
## Lien générique en cours de création (carte locale) : id de la source.
var _link_source: String = ""
var _links_visible: bool = true
var _note_text: String = "Note MJ"
var _moving: bool = false
var _move_origin: Vector2 = Vector2.ZERO
var _move_start: Vector2 = Vector2.ZERO
# --- Templates (blocs réutilisables) ---------------------------------------
var _selected_template: String = ""
var _template_rotation: int = 0
var _template_dialog: AcceptDialog
var _template_name_input: LineEdit
## Sélection multiple : déplacement de groupe, rectangle de sélection, presse-papiers.
var _drag_elements: Array = []
var _drag_starts: Dictionary = {}
var _marquee_active: bool = false
var _marquee_additive: bool = false
var _rect_from: Vector2i = Vector2i(-1, -1)
var _preview_from: Vector2i = Vector2i(-1, -1)
var _preview_to: Vector2i = Vector2i(-1, -1)
var _paint_tx: bool = false

var _imap: Control
var _tool_buttons: Dictionary = {}
var _left_scroll: ScrollContainer
var _left_dock: VBoxContainer
var _right_tabs: TabContainer
var _tool_options: VBoxContainer
var _hint_lbl: Label
var _status_lbl: Label
var _status_icon: TextureRect
var _zoom_lbl: Label
var _undo_btn: Button
var _redo_btn: Button
## Chrome « Atelier » : metadata de carte, barre de statut, infos d'outil.
var _map_meta_lbl: Label
var _scale_lbl: Label
var _map_mode_lbl: Label
var _tool_name_lbl: Label
var _tool_help_lbl: Label
var _btn_toggle_rail: Button
## Barre d'action (undo/redo + nom d'outil) : édition uniquement.
var _action_bar: Control
## Bande de stage (pills hors canvas) : méta flottante masquée en aperçu.
var _meta_pill: PanelContainer
var _stage_footer: HBoxContainer
var _canvas_area: Control
var _rail_margin: MarginContainer
var _rail_heading: Label
var _rail_card: PanelContainer
var _tool_group_labels: Array = []
## Rail compact (icônes seules) sous 1180 px ; bascule manuelle du bouton.
var _rail_compact: bool = false
var _rail_auto_compact: bool = false
var _inspector
var _outliner
var _settings
var _library
var _history
var _esc
var _link_target_select: OptionButton
var _link_label_input: LineEdit
var _world_select: OptionButton
var _integration_status: Label
var _link_overlay: Control

func _ready() -> void:
	_bind_ui()
	doc.changed.connect(_on_doc_changed)
	doc.selection_changed.connect(_on_selection_changed)
	doc.history_changed.connect(_on_history_changed)
	resized.connect(_on_editor_resized)

## Responsive : sous 1180 px, le rail passe automatiquement en icônes seules
## (56-64 px) pour laisser ≥ 55-60 % de largeur à la carte.
func _on_editor_resized() -> void:
	var compact := size.x > 0.0 and size.x < 1180.0
	if compact == _rail_auto_compact:
		return
	_rail_auto_compact = compact
	set_rail_compact(compact)

## Rail compact (icônes + tooltips, 64 px) ou complet (libellés + options).
## Conserve les ids `_tool_buttons`, les noms de nœuds et le repli.
func set_rail_compact(compact: bool) -> void:
	_rail_compact = compact
	if _left_dock:
		_left_dock.custom_minimum_size = Vector2(64 if compact else 210, 0)
	var bottom_dock := get_node_or_null("%BottomDock")
	if bottom_dock:
		bottom_dock.visible = not compact
	if _rail_margin:
		var margin := 4 if compact else 10
		_rail_margin.add_theme_constant_override("margin_left", margin)
		_rail_margin.add_theme_constant_override("margin_right", margin)
	if _rail_card:
		if compact:
			# Rail en pastilles : on retire le padding de carte pour rester étroit.
			_rail_card.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		else:
			_rail_card.remove_theme_stylebox_override("panel")
	if _rail_heading:
		_rail_heading.visible = not compact
	for group_label in _tool_group_labels:
		if is_instance_valid(group_label):
			(group_label as Label).visible = not compact
	for key in _tool_buttons:
		var btn: Button = _tool_buttons[key]
		btn.text = "" if compact else ToolsScript.label(str(key))
		if compact:
			btn.theme_type_variation = &"IconButton"
			btn.custom_minimum_size = Vector2(34, 34)
		else:
			btn.theme_type_variation = &"RailButton"
			btn.custom_minimum_size = Vector2(0, 40)
		btn.alignment = HORIZONTAL_ALIGNMENT_CENTER if compact else HORIZONTAL_ALIGNMENT_LEFT
		btn.tooltip_text = ToolsScript.tooltip(str(key))
	if _right_tabs:
		_right_tabs.custom_minimum_size = Vector2(240 if compact else 280, 0)
	if _btn_toggle_rail:
		UiStyle2D.apply_icon(_btn_toggle_rail, "panel-right" if compact else "panel-left")
		_btn_toggle_rail.tooltip_text = ("Déplier le rail (libellés et options)"
			if compact else "Replier le rail (icônes seules)")

func set_editable(on: bool) -> void:
	_editable = on
	# Rail + options/aimantation épinglés forment un seul dock à masquer.
	if _left_dock:
		_left_dock.visible = on
	if _right_tabs:
		_right_tabs.visible = on
	# En aperçu, la méta d'édition n'a pas de sens : on dégage le canvas.
	if _meta_pill:
		_meta_pill.visible = on
	# La barre d'action (undo/redo, outils) ne sert qu'à l'édition : en aperçu
	# l'aide est déjà dans la bande basse du stage.
	if _action_bar:
		_action_bar.visible = on
	_update_hint()
	_sync_view()

func load_map(map_data: Dictionary) -> void:
	_link_source = ""
	_cancel_polygon(false)
	doc.load_map(map_data)
	_paint_tile = _default_tile()
	_marker_type = _default_marker()
	if _settings:
		_settings.sync_from(doc.map_data)
	_rebuild_library()
	_refresh_link_ui()
	_refresh_panels()
	sync_tool_availability()
	_sync_view(true)
	_update_hint()
	_on_history_changed()
	_set_status("Prêt — carte chargée.")

func apply_to_map_data() -> Dictionary:
	return doc.to_map_data()

func save_now() -> void:
	var snapshot := apply_to_map_data()
	MapData.update_map(snapshot)
	doc.mark_saved()
	_set_status("Carte enregistrée.")
	save_requested.emit()

func apply_title(title: String) -> void:
	if title.is_empty():
		title = "Carte sans titre"
	doc.map_data["title"] = title

func mark_saved() -> void:
	doc.mark_saved()

## Vrai si le document a des modifications non enregistrées (garde de sortie).
func has_unsaved_changes() -> bool:
	return doc != null and doc.is_dirty()

# ===========================================================================
# Fond de carte illustré (image générée par une IA externe)
# ===========================================================================

## Dernière erreur d'import/retrait du fond (chaîne vide si tout va bien).
func last_io_error() -> String:
	return _last_io_error

## Importe une image comme fond de carte simple illustrée, puis recharge le
## document et la vue. Renvoie le chemin copié dans `user://`, ou "" en échec
## (le message est alors disponible via `last_io_error()`).
func import_background_from_path(path: String) -> String:
	_last_io_error = ""
	var source := path.strip_edges()
	var map_id := str(doc.map_data.get("id", ""))
	if map_id.is_empty():
		return _background_error("Aucune carte ouverte.")
	if source.is_empty() or not FileAccess.file_exists(source):
		return _background_error("Image introuvable : « %s »." % source)
	if not MapData.has_method("set_simple_background"):
		return _background_error("Le moteur 2D ne prend pas en charge les fonds illustrés.")
	# Ne jamais perdre l'édition en cours : on la pousse dans MapData avant import.
	if doc.is_dirty():
		MapData.update_map(apply_to_map_data())
	var pixels := 0
	if _settings != null:
		pixels = _settings.background_cell_pixels()
	var result: Dictionary = MapData.set_simple_background(map_id, source, pixels)
	if not bool(result.get("ok", false)):
		return _background_error(str(result.get("error", "Import impossible.")))
	var dest := str(result.get("path", ""))
	var stored := MapData.get_by_id(map_id)
	if stored.is_empty():
		return _background_error("Carte introuvable après import.")
	doc.load_map(stored)
	if _settings:
		_settings.sync_from(doc.map_data)
	_refresh_panels()
	sync_tool_availability()
	_sync_view(true)
	var pixel_size := MapData.get_image_pixel_size(dest) if MapData.has_method("get_image_pixel_size") else Vector2i.ZERO
	var image_note := ""
	if pixel_size != Vector2i.ZERO:
		image_note = " · %d×%d px" % [pixel_size.x, pixel_size.y]
	_set_status("Fond importé : %s (%d×%d cases, %d px/case%s)" % [
		dest.get_file(), int(result.get("width", 0)), int(result.get("height", 0)),
		int(result.get("cellPixels", pixels)), image_note])
	return dest

## Retire le fond illustré et revient au rendu par tuiles.
func remove_background() -> void:
	_last_io_error = ""
	var map_id := str(doc.map_data.get("id", ""))
	if map_id.is_empty():
		_background_error("Aucune carte ouverte.")
		return
	if doc.is_dirty():
		MapData.update_map(apply_to_map_data())
	if MapData.has_method("clear_simple_background"):
		MapData.clear_simple_background(map_id)
	var stored := MapData.get_by_id(map_id)
	if not stored.is_empty():
		doc.load_map(stored)
	if _settings:
		_settings.sync_from(doc.map_data)
	_refresh_panels()
	sync_tool_availability()
	_sync_view(true)
	_set_status("Fond retiré — rendu par tuiles.")

## Règle « Pixels par case » (miroir `grid.size` / `cellPixels`) et l'affichage
## de la grille (`showGrid`) sur une carte illustrée.
func set_background_options(pixels_per_case: int, show_grid: bool) -> void:
	if doc.map_data.is_empty():
		return
	var pixels := clampi(pixels_per_case, 20, 160)
	var grid: Dictionary = doc.map_data.get("grid", {}) if doc.map_data.get("grid") is Dictionary else {}
	grid = grid.duplicate(true)
	grid["size"] = pixels
	doc.set_meta_values({
		"grid": grid,
		"cellPixels": pixels,
		"showGrid": show_grid,
	}, "Fond de carte")
	if _settings:
		_settings.sync_from(doc.map_data)
	_sync_view()

# ===========================================================================
# Calibration d'échelle (deux clics → cellPixels)
# ===========================================================================

## Démarre la calibration : deux clics sur la carte, puis la distance réelle
## en cases entre ces deux points déduit `cellPixels`. Annulable avec Échap.
func start_calibration() -> void:
	if doc.map_data.is_empty():
		_set_status("Calibration : aucune carte ouverte.")
		return
	if not MapData.is_illustrated_simple(doc.map_data):
		_set_status("Calibration : réservée aux cartes à fond illustré.")
		return
	if str(MapData.get_simple_background_path(doc.map_data)).is_empty():
		_set_status("Calibration : importez d'abord un fond de carte.")
		return
	_calibrating = true
	_calib_points.clear()
	_set_status("Calibration : cliquez deux points distants dont vous connaissez la distance (bords d'une porte…). Échap pour annuler.")

func _cancel_calibration(message: String = "") -> void:
	_calibrating = false
	_calib_points.clear()
	_set_status(message if not message.is_empty() else "Calibration annulée.")

func _calibration_click(cell: Vector2i) -> void:
	_calib_points.append(cell)
	if _calib_points.size() == 1:
		_set_status("Calibration : premier point en %s — cliquez le second." % str(cell))
		return
	var a := Vector2(_calib_points[0])
	var b := Vector2(_calib_points[1])
	var grid_dist := a.distance_to(b)
	if grid_dist < 0.5:
		_cancel_calibration("Calibration : les deux points sont trop proches — recommencez.")
		return
	_ask_calibration_cells(grid_dist)

func _ask_calibration_cells(grid_dist: float) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Calibrer l'échelle"
	dialog.dialog_text = "Distance mesurée : %.2f cases (grille actuelle).\nCombien de cases font réellement ces deux points ?" % grid_dist
	dialog.ok_button_text = "Calibrer"
	dialog.cancel_button_text = "Annuler"
	var spin := SpinBox.new()
	spin.min_value = 1.0
	spin.max_value = 200.0
	spin.step = 1.0
	spin.value = maxf(1.0, roundf(grid_dist))
	spin.custom_minimum_size = Vector2(160, 0)
	dialog.add_child(spin)
	dialog.confirmed.connect(func():
		_apply_calibration(grid_dist, int(spin.value))
		dialog.queue_free()
	)
	dialog.canceled.connect(func():
		_cancel_calibration()
		dialog.queue_free()
	)
	get_tree().root.add_child(dialog)
	dialog.popup_centered()

func _apply_calibration(grid_dist: float, real_cells: int) -> void:
	_calibrating = false
	_calib_points.clear()
	if real_cells <= 0:
		_set_status("Calibration annulée.")
		return
	var old_px := MapData.get_simple_cell_pixels(doc.map_data)
	var new_px := clampi(int(roundf(float(old_px) * grid_dist / float(real_cells))), 20, 160)
	var old_w := int(doc.map_data.get("width", 0))
	var old_h := int(doc.map_data.get("height", 0))
	if old_w <= 0 or old_h <= 0:
		_set_status("Calibration : dimensions de carte invalides.")
		return
	var new_w := clampi(int(roundf(float(old_w) * float(old_px) / float(new_px))), 1, 512)
	var new_h := clampi(int(roundf(float(old_h) * float(old_px) / float(new_px))), 1, 512)
	# Garde-fou : la grille change sous les éléments déjà posés.
	var element_count := 0
	if doc.has_method("element_ids"):
		element_count = doc.element_ids().size()
	if element_count > 0:
		var confirm := ConfirmationDialog.new()
		confirm.title = "Grille modifiée"
		confirm.dialog_text = "La nouvelle échelle passe la grille à %d×%d cases.\nLes %d éléments posés gardent leurs coordonnées en cases : ils bougeront visuellement sur l'image. Continuer ?" % [new_w, new_h, element_count]
		confirm.ok_button_text = "Recaler la grille"
		confirm.cancel_button_text = "Annuler"
		confirm.confirmed.connect(func():
			commit_calibration(new_px, new_w, new_h)
			confirm.queue_free()
		)
		confirm.canceled.connect(func():
			_cancel_calibration()
			confirm.queue_free()
		)
		get_tree().root.add_child(confirm)
		confirm.popup_centered()
		return
	commit_calibration(new_px, new_w, new_h)

## Applique la calibration (une seule étape d'annulation).
func commit_calibration(new_px: int, new_w: int, new_h: int) -> void:
	var grid: Dictionary = doc.map_data.get("grid", {}) if doc.map_data.get("grid") is Dictionary else {}
	grid = grid.duplicate(true)
	grid["size"] = new_px
	var show_grid := false
	if doc.map_data.has("showGrid"):
		show_grid = bool(doc.map_data.get("showGrid", false))
	doc.begin_transaction()
	if new_w != int(doc.map_data.get("width", 0)) or new_h != int(doc.map_data.get("height", 0)):
		doc.resize_grid(new_w, new_h)
	doc.set_meta_values({
		"grid": grid,
		"cellPixels": new_px,
		"showGrid": show_grid,
	}, "Calibration d'échelle")
	doc.commit_transaction()
	if _settings:
		_settings.sync_from(doc.map_data)
	_sync_view(true)
	_refresh_panels()
	_set_status("Calibré : 1 case = %d px — grille %d×%d." % [new_px, new_w, new_h])

## Ouvre l'onglet Réglages sur la section « Fond de carte (IA) » (Hub →
## « Carte illustrée »). `section_id` : "background" pour l'instant.
func open_settings_section(section_id: String) -> void:
	if _right_tabs == null:
		return
	_right_tabs.current_tab = 2
	if section_id == "background" and _settings != null and _settings.has_method("focus_background"):
		_settings.focus_background()
	_set_status("Importez un fond de carte généré par IA, puis tracez vos lieux interactifs.")

func _background_error(message: String) -> String:
	_last_io_error = message
	_set_status(message)
	return ""

func _open_background_import_dialog() -> void:
	if not _editable:
		_set_status("Passez en mode édition pour importer un fond.")
		return
	var dialog := _ensure_background_import_dialog()
	dialog.popup_centered(Vector2i(900, 560))

func _ensure_background_import_dialog() -> FileDialog:
	if _background_import_dialog != null:
		return _background_import_dialog
	_background_import_dialog = FileDialog.new()
	_background_import_dialog.title = "Importer un fond de carte (image IA)"
	_background_import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_background_import_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_background_import_dialog.filters = PackedStringArray(BACKGROUND_IMAGE_FILTERS)
	_background_import_dialog.file_selected.connect(func(path): import_background_from_path(path))
	add_child(_background_import_dialog)
	UiStyle2D.style_file_dialog(_background_import_dialog)
	return _background_import_dialog

func _on_background_options_changed() -> void:
	if _settings == null or doc.map_data.is_empty():
		return
	set_background_options(_settings.background_cell_pixels(), _settings.show_grid())

# ===========================================================================
# Lieux (outil AREA) : rectangle, cercle, polygone
# ===========================================================================

## Change la forme de l'outil Lieu. `shape_id` : "rect", "circle", "polygon".
func set_area_shape(shape_id: String) -> void:
	var normalized := shape_id
	if normalized not in ["rect", "circle", "polygon"]:
		normalized = "rect"
	if normalized == _area_shape:
		return
	_cancel_polygon(false)
	_area_shape = normalized
	if _tool == ToolsScript.AREA:
		_apply_interaction_mode()
		_rebuild_tool_options()
	_update_hint()
	_refresh_overlay()
	if normalized == "polygon":
		_set_status("Polygone : cliquez les sommets · double-clic ou Entrée pour fermer · Échap annule.")
	else:
		_set_status("Lieu « %s » — glissez sur la carte pour le tracer." % normalized)

## Sommets du polygone en cours de tracé (coordonnées continues de grille).
func polygon_points() -> Array:
	return _area_points.duplicate()

## Crée un lieu polygonal à partir de sommets (Vector2 / Vector2i / {x,y}).
## Les sommets sont convertis en coordonnées continues (centre de case + 0.5)
## et le lieu est positionné sur le centre de sa boîte englobante.
## Renvoie l'identifiant créé, ou "" si moins de 3 sommets.
func add_polygon_area(points: Array) -> String:
	var serialized: Array = []
	for value in points:
		if value is Vector2i:
			serialized.append(Vector2(float(value.x) + 0.5, float(value.y) + 0.5))
		else:
			serialized.append(value)
	if serialized.size() < 3:
		_set_status("Un polygone demande au moins 3 sommets.")
		return ""
	var bounds := DocumentScript.polygon_bounds(serialized)
	var label := _area_label.strip_edges()
	if label.is_empty():
		label = "Nouveau lieu"
	doc.begin_transaction()
	var id: String = doc.add_element({
		"x": bounds.get_center().x,
		"y": bounds.get_center().y,
		"w": maxf(0.5, bounds.size.x),
		"h": maxf(0.5, bounds.size.y),
		"shape": "polygon",
		"points": serialized,
		"category": _area_category,
		"label": label,
		"targetMapId": "",
		"showCallout": true,
		"layer": 5,
	}, DocumentScript.KIND_AREA, "Lieu polygone")
	doc.commit_transaction()
	doc.select_only(id)
	if _right_tabs:
		_right_tabs.current_tab = 0
	_sync_view()
	_refresh_panels()
	_set_status("Lieu polygonal « %s » créé (%d sommets)." % [label, serialized.size()])
	return id

## Ajoute un sommet au polygone en cours ; un double-clic sur le dernier
## sommet ferme le tracé.
func _add_polygon_point(cell: Vector2i) -> void:
	var now := Time.get_ticks_msec()
	var is_double := cell == _last_click_cell and now - _last_click_ms <= 400
	_last_click_cell = cell
	_last_click_ms = now
	if is_double and not _area_points.is_empty():
		_close_polygon()
		return
	var point := Vector2(float(cell.x) + 0.5, float(cell.y) + 0.5)
	if not _area_points.is_empty() and _area_points[_area_points.size() - 1] == point:
		_close_polygon()
		return
	_area_points.append(point)
	_set_status("Polygone : %d sommet(s) — double-clic ou Entrée pour fermer, Échap pour annuler." % _area_points.size())
	_refresh_overlay()

## Ferme le polygone en cours et crée le lieu (>= 3 sommets).
func _close_polygon() -> String:
	var points := _area_points.duplicate()
	_area_points.clear()
	if points.size() < 3:
		_refresh_overlay()
		if not points.is_empty():
			_set_status("Polygone annulé : il faut au moins 3 sommets.")
		return ""
	return add_polygon_area(points)

## Abandonne le tracé en cours. `notify` = false lors d'un changement d'outil.
func _cancel_polygon(notify: bool = true) -> void:
	if _area_points.is_empty():
		return
	_area_points.clear()
	_refresh_overlay()
	if notify:
		_set_status("Tracé du polygone annulé.")

# ===========================================================================
# UI
# ===========================================================================

func _bind_ui() -> void:
	_left_scroll = %LeftScroll
	_left_dock = %LeftDock
	_rail_margin = %LeftPanel.get_node_or_null("RailCard/RailMargin") as MarginContainer
	_rail_heading = %LeftPanel.get_node_or_null(
		"RailCard/RailMargin/RailBox/RailHeader/LblTools") as Label
	_rail_card = %LeftPanel.get_node_or_null("RailCard") as PanelContainer
	_right_tabs = %RightTabs
	_tool_options = %ToolOptions
	_hint_lbl = %SimpleStage.get_node("%LblHint")
	_inspector = %Inspector
	_outliner = %Outliner
	_settings = %Settings
	_library = %Library
	_history = %History
	_esc = %EscMenu
	_status_lbl = %LblStatus
	_scale_lbl = %LblScale
	_map_mode_lbl = %LblMapMode
	_map_meta_lbl = %SimpleStage.get_node("%LblMapMeta")
	# Icône de tonalité de la barre de statut (info/erreur/succès).
	var status_row := _status_lbl.get_parent()
	_status_icon = UiStyle2D.icon_rect("info", 14, UiStyle2D.TEXT_MUTED)
	status_row.add_child(_status_icon)
	status_row.move_child(_status_icon, _status_lbl.get_index())
	_apply_chrome_theme()

	_populate_tools(%ToolHost)
	_populate_snap(%SnapOption)

	var action := %ActionBar
	_action_bar = action
	_undo_btn = action.get_node("%BtnUndo")
	_redo_btn = action.get_node("%BtnRedo")
	_tool_name_lbl = action.get_node("%LblToolName")
	_tool_help_lbl = action.get_node("%LblToolHelp")
	_btn_toggle_rail = action.get_node("%BtnToggleRail")
	_btn_toggle_rail.pressed.connect(_toggle_rail)
	UiStyle2D.apply_icon(_btn_toggle_rail, "panel-left")
	_undo_btn.pressed.connect(func(): doc.undo())
	_redo_btn.pressed.connect(func(): doc.redo())
	action.get_node("%BtnMenu").pressed.connect(func(): _esc.open_centered())

	var stage := %SimpleStage
	_zoom_lbl = stage.get_node("%LblZoom")
	_meta_pill = stage.get_node("%MetaPill")
	_stage_footer = stage.get_node("%Footer")
	_canvas_area = stage.get_node("%CanvasArea")
	stage.get_node("%BtnZoomOut").pressed.connect(func(): _imap.zoom_out())
	stage.get_node("%BtnZoomIn").pressed.connect(func(): _imap.zoom_in())
	stage.get_node("%BtnZoomReset").pressed.connect(func(): _imap.reset_zoom())
	stage.get_node("%MapHeader").visible = false
	_imap = InteractiveMapScript.new()
	_imap.always_show_areas = true
	_imap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_imap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_imap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_imap.custom_minimum_size = Vector2(160, 120)
	_imap.suppress_navigation = true
	_imap.cell_clicked.connect(_on_cell_clicked)
	_imap.cell_paint.connect(_on_cell_paint)
	_imap.paint_drag_finished.connect(_on_paint_finished)
	_imap.cell_drag_started.connect(_on_drag_started)
	_imap.cell_dragged.connect(_on_dragged)
	_imap.cell_drag_ended.connect(_on_drag_ended)
	_imap.rect_preview.connect(_on_rect_preview)
	_imap.zoom_changed.connect(func(_z):
		_update_zoom_label()
		if _link_overlay:
			_link_overlay.refresh()
	)
	stage.get_node("%MapHost").add_child(_imap)

	# Overlay des arêtes de liens, au-dessus du renderer (n'intercepte pas la souris).
	_link_overlay = LinkOverlayScript.new()
	_link_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_link_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_link_overlay.clip_contents = true
	stage.get_node("%MapHost").add_child(_link_overlay)
	_link_overlay.set_document(doc)
	_link_overlay.set_renderer(_imap)
	_link_overlay.set_links_visible(_links_visible)

	_inspector.set_document(doc)
	_outliner.set_document(doc)
	_inspector.focus_requested.connect(func(id): doc.select_only(id))
	_inspector.child_map_requested.connect(_create_child_map)
	_inspector.open_map_requested.connect(func(map_id): open_map_requested.emit(map_id))
	_inspector.unlink_requested.connect(_on_inspector_unlink_requested)
	_inspector.link_mode_requested.connect(_on_inspector_link_mode_requested)
	_outliner.focus_requested.connect(func(id):
		_select_group_or_element(id)
		_focus_selection()
	)

	_settings.size_changed.connect(_on_size_changed)
	_settings.fog_setting_changed.connect(_on_fog_setting)
	_settings.measure_changed.connect(_on_measure_changed)
	_settings.fog_hide_all_pressed.connect(func():
		doc.set_fog_cells([], "Tout masquer")
		_sync_view()
	)
	_settings.fog_reveal_all_pressed.connect(func():
		doc.reveal_all_fog()
		_sync_view()
	)
	_settings.background_import_requested.connect(_open_background_import_dialog)
	_settings.background_remove_requested.connect(remove_background)
	_settings.grid_changed.connect(_on_background_options_changed)
	_settings.background_options_changed.connect(_on_background_options_changed)
	_settings.calibrate_requested.connect(start_calibration)

	_library.tile_picked.connect(func(tile_id):
		_paint_tile = tile_id
		_set_tool(ToolsScript.PAINT)
	)
	_library.marker_picked.connect(func(marker_id):
		_marker_type = marker_id
		_set_tool(ToolsScript.MARKER)
	)
	_library.prop_picked.connect(func(path, size):
		_prop_asset = path
		_prop_size = size
		_set_tool(ToolsScript.PROP)
		_set_status("Décor armé — cliquez la grille.")
	)
	_library.refresh_assets_pressed.connect(func(): _library.rebuild_props())
	_library.save_template_pressed.connect(_prompt_save_template)
	_library.template_picked.connect(func(template_name):
		_selected_template = template_name
		_template_rotation = 0
		_set_tool(ToolsScript.TEMPLATE)
		_set_status("Template « %s » armé — cliquez la grille." % template_name)
	)

	_history.undo_pressed.connect(func(): doc.undo())
	_history.redo_pressed.connect(func(): doc.redo())

	_esc.save_pressed.connect(save_now)
	_esc.undo_pressed.connect(func(): doc.undo())
	_esc.redo_pressed.connect(func(): doc.redo())
	_esc.fit_view_pressed.connect(func(): _imap.reset_zoom())
	_esc.clear_selection_pressed.connect(func(): doc.clear_selection())
	_set_tool(ToolsScript.PAINT)

func _populate_tools(host: VBoxContainer) -> void:
	_rail_host = host
	for child in host.get_children():
		child.queue_free()
	_tool_buttons.clear()
	_tool_group_labels.clear()
	var illustrated: bool = not doc.map_data.is_empty() and MapData.is_illustrated_simple(doc.map_data)
	var first_group := true
	for group in ToolsScript.GROUP_ORDER:
		var defs: Array = ToolsScript.simple_defs_in_group(group)
		if illustrated:
			var kept: Array = []
			for def_variant in defs:
				if not ILLUSTRATED_HIDDEN_TOOLS.has(str((def_variant as Dictionary).get("id", ""))):
					kept.append(def_variant)
			defs = kept
		if defs.is_empty():
			continue
		if not first_group:
			UiStyle2D.divider(host)
		first_group = false
		var lbl := Label.new()
		lbl.text = str(ToolsScript.GROUP_LABELS.get(group, group)).to_upper()
		lbl.theme_type_variation = &"EyebrowLabel"
		host.add_child(lbl)
		_tool_group_labels.append(lbl)
		for def_variant in defs:
			var def: Dictionary = def_variant
			var tool_id := str(def["id"])
			var btn := UiStyle2D.rail_button(
				str(def.get("label", tool_id)), UiStyle2D.tool_icon(tool_id))
			btn.toggle_mode = true
			btn.tooltip_text = ToolsScript.tooltip(tool_id)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.pressed.connect(func(): _set_tool(tool_id))
			host.add_child(btn)
			_tool_buttons[tool_id] = btn
	# Outil Calibrer (commande, pas un mode) : réservé au fond illustré.
	_btn_calibrate_tool = null
	if illustrated:
		UiStyle2D.divider(host)
		var calibrate := UiStyle2D.rail_button("Calibrer l'échelle", "ruler")
		calibrate.tooltip_text = "Deux clics sur l'image (bords d'une porte…) puis la distance en cases pour caler l'échelle."
		calibrate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		calibrate.pressed.connect(start_calibration)
		host.add_child(calibrate)
		_btn_calibrate_tool = calibrate
	# Reconstruit en mode compact : on réapplique l'état courant.
	if _rail_compact:
		set_rail_compact(true)

## Reconstruit le rail selon le mode de fond (tuiles ↔ illustré) et replie
## l'outil actif si il vient d'être masqué.
func sync_tool_availability() -> void:
	if _rail_host == null:
		return
	_populate_tools(_rail_host)
	if ILLUSTRATED_HIDDEN_TOOLS.has(_tool):
		_set_tool(ToolsScript.SELECT)
	else:
		_set_tool(_tool)

func _populate_snap(opt: OptionButton) -> void:
	opt.clear()
	var idx := 0
	for mode in ToolsScript.SNAP_MODES:
		opt.add_item(str(mode["label"]), idx)
		opt.set_item_metadata(idx, str(mode["id"]))
		if str(mode["id"]) == _snap_mode:
			opt.selected = idx
		idx += 1
	opt.item_selected.connect(func(i):
		_snap_mode = str(opt.get_item_metadata(i))
	)

func _rebuild_tool_options() -> void:
	for child in _tool_options.get_children():
		child.queue_free()
	_link_target_select = null
	_link_label_input = null
	_world_select = null
	_integration_status = null
	match _tool:
		ToolsScript.SELECT:
			var select_hint := Label.new()
			select_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			select_hint.theme_type_variation = &"CaptionLabel"
			select_hint.text = ("Clic : sélectionner un élément (un élément groupé sélectionne tout le groupe) · Ctrl/Maj+clic : ajouter/retirer · glisser dans le vide : rectangle de sélection · glisser un élément : déplacer toute la sélection · Ctrl+G / Ctrl+Maj+G : grouper / dégrouper · flèches : décaler (Maj = 1 case) · Ctrl+A/C/X/V/D.")
			_tool_options.add_child(select_hint)
		ToolsScript.PAINT, ToolsScript.BUCKET:
			_add_option_label("Tuile")
			_add_tile_buttons()
			if _tool == ToolsScript.PAINT:
				_add_brush_spin()
		ToolsScript.MARKER:
			_add_option_label("Type")
			_add_marker_buttons()
		ToolsScript.TOKEN:
			_build_token_options()
		ToolsScript.EFFECT:
			_build_effect_options()
		ToolsScript.ZONE:
			_build_zone_options()
		ToolsScript.ZONE_RECT:
			_build_zone_options()
		ToolsScript.WALL:
			_add_option_label("Mur / Porte")
			var door_chk := CheckBox.new()
			door_chk.text = "Poser des portes"
			door_chk.button_pressed = _wall_as_door
			door_chk.tooltip_text = "Les portes bloquent la ligne de vue tant qu'elles sont fermées ; la session peut les ouvrir (outil Porte)."
			door_chk.toggled.connect(func(on):
				_wall_as_door = on
			)
			_tool_options.add_child(door_chk)
			var wall_hint := Label.new()
			wall_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			wall_hint.theme_type_variation = &"CaptionLabel"
			wall_hint.text = "Glissez le long du mur à tracer (Maj : horizontal/vertical). Les murs bloquent la ligne de vue des tokens."
			_tool_options.add_child(wall_hint)
		ToolsScript.AREA:
			_add_option_label("Forme")
			var shape_opt := OptionButton.new()
			for shape_index in range(AREA_SHAPES.size()):
				var shape_def: Dictionary = AREA_SHAPES[shape_index]
				shape_opt.add_item(str(shape_def.get("label", shape_index)), shape_index)
				shape_opt.set_item_metadata(shape_index, str(shape_def.get("id", "rect")))
				if str(shape_def.get("id", "rect")) == _area_shape:
					shape_opt.select(shape_index)
			shape_opt.item_selected.connect(func(index):
				set_area_shape(str(shape_opt.get_item_metadata(index)))
			)
			_tool_options.add_child(shape_opt)
			if _area_shape == "polygon":
				var poly_hint := Label.new()
				poly_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				poly_hint.theme_type_variation = &"CaptionLabel"
				poly_hint.text = "Cliquez les sommets sur la carte · double-clic ou Entrée ferme · Échap annule."
				_tool_options.add_child(poly_hint)
			_add_option_label("Nom du lieu")
			var edit := LineEdit.new()
			edit.placeholder_text = "Taverne, place…"
			edit.text = _area_label
			edit.text_changed.connect(func(t): _area_label = t)
			_tool_options.add_child(edit)
			_add_option_label("Catégorie")
			var cat := OptionButton.new()
			var i := 0
			for entry in MapData.AREA_CATEGORIES:
				cat.add_item("%s %s" % [entry.get("icon", ""), entry.get("label", "")], i)
				cat.set_item_metadata(i, str(entry.get("id", "")))
				if str(entry.get("id", "")) == _area_category:
					cat.selected = i
				i += 1
			cat.item_selected.connect(func(idx):
				_area_category = str(cat.get_item_metadata(idx))
			)
			_tool_options.add_child(cat)
		ToolsScript.NOTE:
			var edit := LineEdit.new()
			edit.placeholder_text = "Texte de la note"
			edit.text = _note_text
			edit.text_changed.connect(func(t): _note_text = t)
			_tool_options.add_child(edit)
		ToolsScript.PROP:
			var hint := Label.new()
			hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			hint.theme_type_variation = &"CaptionLabel"
			hint.text = "Choisissez un décor dans l'onglet Biblio, puis cliquez la grille."
			_tool_options.add_child(hint)
		ToolsScript.LINK:
			if MapData.is_world_map(doc.map_data):
				_build_link_options()
			else:
				_build_element_link_options()
		ToolsScript.FOG_REVEAL, ToolsScript.FOG_HIDE:
			_add_brush_spin()
		ToolsScript.TEMPLATE:
			_build_template_options()
		_:
			if not MapData.is_world_map(doc.map_data) and _editable:
				_build_integration_options()

func _add_option_label(text: String) -> void:
	var lbl := Label.new()
	lbl.text = text.to_upper()
	lbl.theme_type_variation = &"EyebrowLabel"
	_tool_options.add_child(lbl)

func _add_tile_buttons() -> void:
	var box := HFlowContainer.new()
	box.add_theme_constant_override("h_separation", 4)
	box.add_theme_constant_override("v_separation", 4)
	_tool_options.add_child(box)
	var tiles: Dictionary = MapData.get_tile_palette(doc.map_data)
	for tile_id in tiles.keys():
		var def: Dictionary = tiles[tile_id]
		var btn := Button.new()
		btn.text = str(def.get("label", tile_id))
		btn.toggle_mode = true
		btn.button_pressed = tile_id == _paint_tile
		btn.custom_minimum_size = Vector2(0, 28)
		var tid := str(tile_id)
		btn.pressed.connect(func():
			_paint_tile = tid
			_rebuild_tool_options()
		)
		box.add_child(btn)

func _add_marker_buttons() -> void:
	var box := VBoxContainer.new()
	_tool_options.add_child(box)
	for marker_id in MapData.get_editor_marker_types(doc.map_data):
		var btn := Button.new()
		btn.text = "%s %s" % [MapData.get_marker_emoji(marker_id), MapData.get_marker_label(marker_id)]
		btn.toggle_mode = true
		btn.button_pressed = marker_id == _marker_type
		var mid := str(marker_id)
		btn.pressed.connect(func():
			_marker_type = mid
			_rebuild_tool_options()
		)
		box.add_child(btn)

func _build_token_options() -> void:
	var hint := Label.new()
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.theme_type_variation = &"CaptionLabel"
	hint.text = "Clic : poser le personnage. Le rôle pilote le sprite pixel ; nom + rôle suffisent à retrouver le bon chibi."
	_tool_options.add_child(hint)

	_add_option_label("Type")
	var type_row := HBoxContainer.new()
	type_row.add_theme_constant_override("separation", 4)
	_tool_options.add_child(type_row)
	var kinds := [
		{"id": "npc", "label": "🧍 PNJ"},
		{"id": "member", "label": "⭐ PJ"},
	]
	for kind_def in kinds:
		var kind_id := str(kind_def["id"])
		var btn := Button.new()
		btn.text = str(kind_def["label"])
		btn.toggle_mode = true
		btn.button_pressed = _token_kind == kind_id
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func(): _set_token_kind(kind_id))
		type_row.add_child(btn)

	_add_option_label("Nom")
	var name_edit := LineEdit.new()
	name_edit.placeholder_text = "Nom du personnage"
	name_edit.text = _token_label
	name_edit.text_changed.connect(func(text): _token_label = text)
	_tool_options.add_child(name_edit)

	_add_option_label("Rôle / classe")
	var role_edit := LineEdit.new()
	role_edit.placeholder_text = "Garde, marchande, aventurier…"
	role_edit.text = _token_role
	role_edit.text_changed.connect(func(text): _token_role = text)
	_tool_options.add_child(role_edit)

	_add_option_label("Couleur de pastille")
	var color_btn := ColorPickerButton.new()
	color_btn.color = Color.html(_token_color)
	color_btn.custom_minimum_size = Vector2(0, 26)
	color_btn.color_changed.connect(func(color): _token_color = color.to_html(false))
	_tool_options.add_child(color_btn)

	var gm_check := CheckBox.new()
	gm_check.text = "Caché aux joueurs (MJ)"
	gm_check.tooltip_text = "Le token reste visible dans l'éditeur et pour le MJ, mais il est filtré de la vue des joueurs."
	gm_check.button_pressed = _token_gm_only
	gm_check.toggled.connect(func(on): _token_gm_only = on)
	_tool_options.add_child(gm_check)

func _set_token_kind(kind_id: String) -> void:
	if kind_id == _token_kind:
		return
	_token_kind = kind_id
	# On ne remplace le nom que s'il est encore le libellé par défaut de l'autre type.
	if kind_id == "member":
		_token_color = "#e8c547"
		if _token_label.strip_edges().is_empty() or _token_label == "PNJ":
			_token_label = "PJ"
		# Rôle par défaut : sans correspondance, le PJ s'affiche en pastille.
		if _token_role.strip_edges().is_empty():
			_token_role = "Aventurier"
	else:
		_token_color = "#7fb0d9"
		if _token_label.strip_edges().is_empty() or _token_label == "PJ":
			_token_label = "PNJ"
	_rebuild_tool_options()

func _build_effect_options() -> void:
	var hint := Label.new()
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.theme_type_variation = &"CaptionLabel"
	hint.text = "Clic : poser un effet animé. Le preset pilote le glyphe pixel (flamme, volutes, éclats)."
	_tool_options.add_child(hint)

	_add_option_label("Preset")
	var preset_box := HFlowContainer.new()
	preset_box.add_theme_constant_override("h_separation", 4)
	preset_box.add_theme_constant_override("v_separation", 4)
	_tool_options.add_child(preset_box)
	for preset_id in EffectPresetsScript.PRESET_IDS:
		var preset: Dictionary = EffectPresetsScript.get_preset(str(preset_id))
		var btn := Button.new()
		btn.text = str(preset.get("label", preset_id))
		btn.toggle_mode = true
		btn.button_pressed = str(preset_id) == _effect_preset
		btn.custom_minimum_size = Vector2(0, 26)
		var pid := str(preset_id)
		btn.pressed.connect(func():
			_effect_preset = pid
			_effect_label = ""
			_rebuild_tool_options()
		)
		preset_box.add_child(btn)

	_add_option_label("Libellé (facultatif)")
	var label_edit := LineEdit.new()
	label_edit.placeholder_text = str(EffectPresetsScript.get_preset(_effect_preset).get("label", _effect_preset))
	label_edit.text = _effect_label
	label_edit.text_changed.connect(func(text): _effect_label = text)
	_tool_options.add_child(label_edit)

	_add_option_label("Rayon (cases)")
	var radius_spin := SpinBox.new()
	radius_spin.min_value = 0.25
	radius_spin.max_value = 8.0
	radius_spin.step = 0.25
	radius_spin.value = _effect_radius
	radius_spin.value_changed.connect(func(v): _effect_radius = float(v))
	_tool_options.add_child(radius_spin)

	var gm_check := CheckBox.new()
	gm_check.text = "Caché aux joueurs (MJ)"
	gm_check.tooltip_text = "L'effet reste visible dans l'éditeur et pour le MJ, mais filtré de la vue des joueurs."
	gm_check.button_pressed = _effect_gm_only
	gm_check.toggled.connect(func(on): _effect_gm_only = on)
	_tool_options.add_child(gm_check)

func _build_zone_options() -> void:
	var hint := Label.new()
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.theme_type_variation = &"CaptionLabel"
	if _tool == ToolsScript.ZONE_RECT:
		hint.text = "Clic-glisser : tracer une zone rectangulaire au sol (piège, terrain difficile, aire de sort)."
	else:
		hint.text = "Clic : poser une zone circulaire au sol (sort, piège, aura)."
	_tool_options.add_child(hint)

	_add_option_label("Nom")
	var label_edit := LineEdit.new()
	label_edit.placeholder_text = "Zone de sort, piège…"
	label_edit.text = _zone_label
	label_edit.text_changed.connect(func(text): _zone_label = text)
	_tool_options.add_child(label_edit)

	_add_option_label("Couleur")
	var color_btn := ColorPickerButton.new()
	color_btn.color = Color.html(_zone_color)
	color_btn.custom_minimum_size = Vector2(0, 26)
	color_btn.color_changed.connect(func(color): _zone_color = color.to_html(false))
	_tool_options.add_child(color_btn)

	if _tool == ToolsScript.ZONE:
		_add_option_label("Rayon (cases)")
		var radius_spin := SpinBox.new()
		radius_spin.min_value = 0.5
		radius_spin.max_value = 12.0
		radius_spin.step = 0.25
		radius_spin.value = _zone_radius
		radius_spin.value_changed.connect(func(v): _zone_radius = float(v))
		_tool_options.add_child(radius_spin)

	var gm_check := CheckBox.new()
	gm_check.text = "Caché aux joueurs (MJ)"
	gm_check.tooltip_text = "La zone reste visible dans l'éditeur et pour le MJ, mais filtrée de la vue des joueurs."
	gm_check.button_pressed = _zone_gm_only
	gm_check.toggled.connect(func(on): _zone_gm_only = on)
	_tool_options.add_child(gm_check)

func _add_brush_spin() -> void:
	_add_option_label("Taille de pinceau")
	var spin := SpinBox.new()
	spin.min_value = 0
	spin.max_value = 3
	spin.value = _brush_size
	spin.value_changed.connect(func(v): _brush_size = int(v))
	_tool_options.add_child(spin)

func _build_template_options() -> void:
	var hint := Label.new()
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.theme_type_variation = &"CaptionLabel"
	hint.text = "Choisissez un template dans l'onglet Biblio, puis cliquez la grille. Le bouton ⟳ pivote le bloc de 90°."
	_tool_options.add_child(hint)

	var name_lbl := Label.new()
	name_lbl.theme_type_variation = &"HeadingLabel"
	name_lbl.add_theme_font_size_override("font_size", 11)
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.text = "Template : %s" % (_selected_template if not _selected_template.is_empty() else "— aucun —")
	_tool_options.add_child(name_lbl)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	_tool_options.add_child(row)
	var rotate_btn := Button.new()
	rotate_btn.text = "⟳ Pivoter 90°"
	rotate_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rotate_btn.pressed.connect(func():
		_template_rotation = posmod(_template_rotation + 1, 4)
		_rebuild_tool_options()
		_set_status("Rotation du template : %d°" % (_template_rotation * 90))
	)
	row.add_child(rotate_btn)
	var biblio_btn := Button.new()
	biblio_btn.text = "🧩 Biblio"
	biblio_btn.tooltip_text = "Ouvrir l'onglet Biblio"
	biblio_btn.pressed.connect(func():
		if _right_tabs:
			_right_tabs.current_tab = 3
	)
	row.add_child(biblio_btn)


func _build_link_options() -> void:
	var hint := Label.new()
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.theme_type_variation = &"CaptionLabel"
	hint.text = "Relie une case du monde à une scène locale."
	_tool_options.add_child(hint)
	_link_target_select = OptionButton.new()
	_link_label_input = LineEdit.new()
	_link_label_input.placeholder_text = "Nom sur la carte"
	_tool_options.add_child(_link_target_select)
	_tool_options.add_child(_link_label_input)
	_refresh_link_ui()

## Options de l'outil Lier sur une carte LOCALE : liens orientés entre
## éléments (1er clic = source, 2e clic = cible).
func _build_element_link_options() -> void:
	var hint := Label.new()
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.theme_type_variation = &"CaptionLabel"
	hint.text = "1er clic : élément source · 2e clic : élément cible → lien orienté (patrouille, porte liée, indice). Échap ou clic dans le vide annule."
	_tool_options.add_child(hint)

	var source_lbl := Label.new()
	source_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	source_lbl.theme_type_variation = &"HeadingLabel"
	source_lbl.add_theme_font_size_override("font_size", 11)
	source_lbl.text = "Source : %s" % _element_label(_link_source) if not _link_source.is_empty() else "Source : — aucun (cliquez un élément)"
	_tool_options.add_child(source_lbl)

	if not _link_source.is_empty():
		var cancel_btn := Button.new()
		cancel_btn.text = "✕ Annuler le lien en cours"
		cancel_btn.pressed.connect(_cancel_link)
		_tool_options.add_child(cancel_btn)

	var links_check := CheckBox.new()
	links_check.text = "Afficher les arêtes de liens"
	links_check.tooltip_text = "Affiche les flèches entre éléments liés sur la carte (éditeur et aperçu)."
	links_check.button_pressed = _links_visible
	links_check.toggled.connect(func(on): set_links_visible(on))
	_tool_options.add_child(links_check)

	var count_lbl := Label.new()
	count_lbl.theme_type_variation = &"CaptionLabel"
	count_lbl.add_theme_font_size_override("font_size", 11)
	count_lbl.text = "%d lien(s) sur la carte." % doc.link_segments().size()
	_tool_options.add_child(count_lbl)

func _element_label(element_id: String) -> String:
	if element_id.is_empty():
		return "—"
	var elem: Dictionary = doc.get_element(element_id)
	if elem.is_empty():
		return "—"
	return str(elem.get("label", element_id))

## Annule un lien générique en cours de création.
func _cancel_link() -> void:
	if _link_source.is_empty():
		return
	_link_source = ""
	_set_status("Lien annulé.")
	if _tool == ToolsScript.LINK:
		_rebuild_tool_options()
	_refresh_overlay()

## Affiche / masque les arêtes de liens (les données ne sont pas modifiées).
func set_links_visible(on: bool) -> void:
	_links_visible = on
	if _link_overlay:
		_link_overlay.set_links_visible(on)
	_set_status("Arêtes de liens : %s." % ("affichées" if on else "masquées"))

func links_visible() -> bool:
	return _links_visible

func _on_inspector_unlink_requested(source_id: String, target_id: String) -> void:
	doc.unlink_elements(source_id, target_id)
	doc.select_only(source_id)
	_sync_view()
	_refresh_panels()
	_set_status("Lien supprimé.")

func _on_inspector_link_mode_requested(source_id: String) -> void:
	if source_id.is_empty():
		return
	_link_source = source_id
	_set_tool(ToolsScript.LINK)
	_set_status("Source « %s » — cliquez maintenant l'élément cible." % _element_label(source_id))

func _build_integration_options() -> void:
	var title := Label.new()
	title.text = "🌍 Carte monde"
	title.theme_type_variation = &"HeadingLabel"
	title.add_theme_font_size_override("font_size", 12)
	_tool_options.add_child(title)
	_integration_status = Label.new()
	_integration_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_integration_status.theme_type_variation = &"CaptionLabel"
	_tool_options.add_child(_integration_status)
	_world_select = OptionButton.new()
	_tool_options.add_child(_world_select)
	var btn := Button.new()
	btn.text = "Placer l'entrée sur le monde"
	btn.pressed.connect(_place_on_world)
	_tool_options.add_child(btn)
	_refresh_integration_ui()

func _refresh_link_ui() -> void:
	if _link_target_select == null:
		return
	_link_target_select.clear()
	_link_target_select.add_item("— Scène locale —", 0)
	_link_target_select.set_item_metadata(0, "")
	if not MapData.is_world_map(doc.map_data):
		_link_target_select.disabled = true
		return
	var roster: String = doc.map_data.get("roster", "general")
	var locals: Array = MapData.get_local_maps_for_linking(roster)
	var idx := 1
	for local_map in locals:
		_link_target_select.add_item(str(local_map.get("title", "")), idx)
		_link_target_select.set_item_metadata(idx, str(local_map.get("id", "")))
		idx += 1
	_link_target_select.disabled = locals.is_empty()
	if not _link_target.is_empty():
		for i in range(_link_target_select.item_count):
			if str(_link_target_select.get_item_metadata(i)) == _link_target:
				_link_target_select.selected = i
				break

func _refresh_integration_ui() -> void:
	if _world_select == null:
		return
	var map_id: String = str(doc.map_data.get("id", ""))
	var links: Array = MapData.get_world_links_to_map(map_id)
	if _integration_status:
		if links.is_empty():
			_integration_status.text = "Cette scène n'est pas encore accessible depuis une carte monde."
		else:
			_integration_status.text = "Accessible depuis %d entrée(s)." % links.size()
	_world_select.clear()
	_world_select.add_item("— Carte monde —", 0)
	_world_select.set_item_metadata(0, "")
	var worlds: Array = MapData.get_world_maps_for_roster(str(doc.map_data.get("roster", "general")))
	var idx := 1
	for world in worlds:
		_world_select.add_item(str(world.get("title", "")), idx)
		_world_select.set_item_metadata(idx, str(world.get("id", "")))
		idx += 1
	_world_select.disabled = worlds.is_empty()

func _place_on_world() -> void:
	if _world_select == null or _world_select.selected < 0:
		return
	var world_id := str(_world_select.get_item_metadata(_world_select.selected))
	if world_id.is_empty():
		_set_status("Choisissez une carte monde.")
		return
	save_now()
	place_on_world_requested.emit(world_id, str(doc.map_data.get("id", "")))

func _rebuild_library() -> void:
	if _library == null:
		return
	_library.rebuild_tiles(doc.map_data, _paint_tile)
	_library.rebuild_markers(doc.map_data, _marker_type)
	_library.rebuild_props()
	_library.rebuild_templates()

# ===========================================================================
# Outils
# ===========================================================================

func _set_tool(tool_id: String) -> void:
	if not ToolsScript.is_simple_tool(tool_id):
		tool_id = ToolsScript.PAINT
	if tool_id != ToolsScript.LINK and not _link_source.is_empty():
		_link_source = ""
	if tool_id != ToolsScript.AREA:
		_cancel_polygon(false)
	_tool = tool_id
	for key in _tool_buttons:
		_tool_buttons[key].button_pressed = key == tool_id
	# L'outil actif peut être hors du scroll du rail : on le ramène à l'écran.
	if _left_scroll and _tool_buttons.has(tool_id):
		_left_scroll.call_deferred("ensure_control_visible", _tool_buttons[tool_id])
	# LINK sert au monde (scènes) comme en local (liens entre éléments).
	_apply_interaction_mode()
	_rebuild_tool_options()
	_update_hint()
	_refresh_overlay()

func _apply_interaction_mode() -> void:
	if _imap == null:
		return
	if not _editable:
		_imap.set_interaction_mode(InteractiveMapScript.INTERACT_CLICK)
		_imap.readonly = true
		return
	_imap.readonly = false
	# InteractiveMap n'émet `cell_clicked` qu'en mode « pose ». L'éditeur 2D
	# n'a pas de session active : on déclare donc ce mode pour les outils qui
	# posent un élément au clic, sinon leurs clics seraient ignorés.
	_imap.set_session_tool(_editor_session_tool())
	match _tool:
		ToolsScript.PAN:
			_imap.set_interaction_mode(InteractiveMapScript.INTERACT_PAN)
		ToolsScript.PAINT, ToolsScript.ERASE, ToolsScript.FOG_REVEAL, ToolsScript.FOG_HIDE:
			_imap.set_interaction_mode(InteractiveMapScript.INTERACT_PAINT)
		ToolsScript.SELECT:
			_imap.set_interaction_mode(InteractiveMapScript.INTERACT_SELECT)
		ToolsScript.AREA:
			# Rectangle/cercle : tracé au glisser. Polygone : clics successifs.
			if _area_shape == "polygon":
				_imap.set_interaction_mode(InteractiveMapScript.INTERACT_CLICK)
			else:
				_imap.set_interaction_mode(InteractiveMapScript.INTERACT_RECT)
		ToolsScript.ZONE_RECT:
			_imap.set_interaction_mode(InteractiveMapScript.INTERACT_RECT)
		ToolsScript.MEASURE:
			_imap.set_interaction_mode(InteractiveMapScript.INTERACT_MEASURE)
		_:
			_imap.set_interaction_mode(InteractiveMapScript.INTERACT_CLICK)

## Mode « pose » à déclarer à InteractiveMap pour que `cell_clicked` soit émis.
## Hors session, seuls les outils qui posent ou cliquent un élément en ont besoin.
func _editor_session_tool() -> String:
	match _tool:
		ToolsScript.TOKEN, ToolsScript.MARKER, ToolsScript.NOTE, ToolsScript.PROP, \
		ToolsScript.EFFECT, ToolsScript.ZONE, ToolsScript.TEMPLATE:
			return "zone"
		ToolsScript.LINK, ToolsScript.BUCKET:
			return "zone"
		ToolsScript.AREA:
			return "zone" if _area_shape == "polygon" else "select"
	return "select"

func _default_tile() -> String:
	if MapData.is_world_map(doc.map_data):
		return "ocean"
	if str(doc.map_data.get("roster", "")) == "investigation":
		return "street"
	return "grass"

func _default_marker() -> String:
	if MapData.is_world_map(doc.map_data):
		return "camp"
	if str(doc.map_data.get("roster", "")) == "investigation":
		return "detective"
	return "npc"

func _update_hint() -> void:
	if _hint_lbl == null:
		return
	_update_tool_infos()
	if not _editable:
		_hint_lbl.text = "Aperçu 2D — molette pour zoomer, glisser pour déplacer."
		return
	if _tool == ToolsScript.AREA and _area_shape == "polygon":
		_hint_lbl.text = "Polygone : cliquez les sommets · double-clic ou Entrée ferme · Échap annule."
		return
	_hint_lbl.text = ToolsScript.hint(_tool)

## Icônes + typographie du chrome (aucun emoji, charte UI 2D).
func _apply_chrome_theme() -> void:
	var action := %ActionBar
	UiStyle2D.apply_icon(action.get_node("%BtnUndo"), "undo-2")
	UiStyle2D.apply_icon(action.get_node("%BtnRedo"), "redo-2")
	UiStyle2D.apply_icon(action.get_node("%BtnMenu"), "more-horizontal")
	if _btn_toggle_rail:
		UiStyle2D.apply_icon(_btn_toggle_rail, "panel-left")
	var stage := %SimpleStage
	UiStyle2D.apply_icon(stage.get_node("%BtnZoomOut"), "zoom-out")
	UiStyle2D.apply_icon(stage.get_node("%BtnZoomIn"), "zoom-in")
	UiStyle2D.apply_icon(stage.get_node("%BtnZoomReset"), "maximize")
	if _right_tabs:
		_apply_tab_style()
	# PopupPanel transparent : le menu Échap porte sa propre carte arrondie.
	_esc.add_theme_stylebox_override("panel", StyleBoxEmpty.new())

## Onglets du dock droit en icônes seules (5 tiennent dans 280 px).
## Titres vides + infobulles ; ordre et `current_tab` inchangés.
## Le clamp des icônes SVG (20 px) et la hauteur 40 px viennent du thème
## (`TabContainer/constants/icon_max_width` posé par le socle).
func _apply_tab_style() -> void:
	var icons := ["sliders-horizontal", "layers", "map", "book-open", "history"]
	var names := ["Inspecteur", "Calques", "Carte", "Biblio", "Historique"]
	var count := mini(_right_tabs.get_tab_count(), icons.size())
	for index in range(count):
		_right_tabs.set_tab_title(index, "")
		_right_tabs.set_tab_tooltip(index, names[index])
		_right_tabs.set_tab_icon(index, UiStyle2D.icon(icons[index]))

## Replie/déplie le rail : icônes seules (compact) ↔ libellés + options.
func _toggle_rail() -> void:
	if _left_dock == null:
		return
	set_rail_compact(not _rail_compact)

## Nom de l'outil courant + raccourci dans la barre d'action ; l'aide complète
## reste dans la pill du stage (pas de doublon).
func _update_tool_infos() -> void:
	if _tool_name_lbl:
		_tool_name_lbl.text = "%s %s" % [ToolsScript.label(_tool), _shape_suffix()]
	if _tool_help_lbl:
		var shortcut := str(ToolsScript.get_def(_tool).get("shortcut", ""))
		_tool_help_lbl.text = "Raccourci : %s" % shortcut if not shortcut.is_empty() else ""

func _shape_suffix() -> String:
	if _tool != ToolsScript.AREA:
		return ""
	match _area_shape:
		"circle":
			return "· cercle"
		"polygon":
			return "· polygone"
	return "· rectangle"

## Pastille de metadata du stage + barre de statut (dimensions, fond, échelle).
func _refresh_status_bar() -> void:
	if _map_meta_lbl:
		var w := int(doc.map_data.get("width", 0))
		var h := int(doc.map_data.get("height", 0))
		var pixels := int(doc.map_data.get("cellPixels", 0))
		if pixels <= 0:
			pixels = 70
		var ground := "Fond IA" if MapData.is_illustrated_simple(doc.map_data) else "Tuiles"
		if MapData.is_illustrated_simple(doc.map_data) \
				and MapData.get_simple_background_path(doc.map_data).is_empty():
			ground = "Fond IA à importer"
		var illustrated_note := " · %d px/case" % pixels if MapData.is_illustrated_simple(doc.map_data) else ""
		_map_meta_lbl.text = "%d × %d cases%s · %s" % [w, h, illustrated_note, ground]
	if _scale_lbl:
		var measure: Dictionary = doc.map_data.get("measure", {}) if doc.map_data.get("measure") is Dictionary else {}
		var per_cell := float(measure.get("perCell", 1.5))
		var unit := str(measure.get("unit", "m"))
		_scale_lbl.text = "1 case = %.2f %s" % [per_cell, unit]
	if _map_mode_lbl:
		var mode := "Illustré" if MapData.is_illustrated_simple(doc.map_data) else "Tuiles"
		var areas := (doc.map_data.get("areas", []) as Array).size() if doc.map_data.get("areas") is Array else 0
		_map_mode_lbl.text = "%s · %d lieu%s" % [mode, areas, "" if areas <= 1 else "x"]

func _set_status(text: String) -> void:
	if _status_lbl:
		_status_lbl.text = text
		if _status_icon:
			_status_icon.visible = not text.strip_edges().is_empty()
		if text.strip_edges().is_empty():
			return
		var lowered := text.to_lower()
		var color := UiStyle2D.TEXT_MUTED
		if lowered.contains("impossible") or lowered.contains("erreur") or lowered.contains("annulé"):
			color = UiStyle2D.DANGER
		elif lowered.contains("enregistrée") or lowered.contains("importé") \
				or lowered.contains("créé") or lowered.contains("posé") \
				or lowered.contains("retiré") or lowered.contains("prêt"):
			color = UiStyle2D.SUCCESS
		_status_lbl.add_theme_color_override("font_color", color)
		if _status_icon:
			_status_icon.modulate = color

func _update_zoom_label() -> void:
	if _zoom_lbl and _imap:
		_zoom_lbl.text = "%d%%" % int(round(_imap.zoom * 100.0))

# ===========================================================================
# Vue
# ===========================================================================

## Tokens du document à dessiner par InteractiveMap. Les marqueurs sont déjà
## rendus depuis `map_data.markers` : on ne leur superpose pas un second rendu.
func _view_tokens(snapshot: Dictionary) -> Array:
	var play_defaults = snapshot.get("playDefaults", {})
	if not play_defaults is Dictionary:
		return []
	var out: Array = []
	for token_variant in (play_defaults as Dictionary).get("tokens", []):
		if not token_variant is Dictionary:
			continue
		if str((token_variant as Dictionary).get("kind", "")) == "marker":
			continue
		out.append(token_variant)
	return out

## Zones et effets du document à dessiner par InteractiveMap (canvas pixel).
func _view_zone_effects(snapshot: Dictionary) -> Dictionary:
	var play_defaults = snapshot.get("playDefaults", {})
	if not play_defaults is Dictionary:
		return { "zones": [], "effects": [] }
	var pd: Dictionary = play_defaults
	return {
		"zones": (pd.get("zones", []) as Array).duplicate(),
		"effects": (pd.get("effects", []) as Array).duplicate(),
	}

func _sync_view(reset_view: bool = false) -> void:
	if _imap == null or doc.map_data.is_empty():
		return
	var snapshot := doc.to_map_data()
	var explored: Array = []
	var show_fog := _editable and bool(snapshot.get("fogEnabled", false)) and _tool in [ToolsScript.FOG_REVEAL, ToolsScript.FOG_HIDE]
	if show_fog:
		explored = doc.fog_cells().duplicate()
	else:
		var w: int = int(snapshot.get("width", 0))
		var h: int = int(snapshot.get("height", 0))
		for y in range(h):
			for x in range(w):
				explored.append("%d,%d" % [x, y])
	var zones_effects := _view_zone_effects(snapshot)
	_imap.configure(snapshot, _view_tokens(snapshot), [], explored, "oneshot", not _editable, {}, [], [], [], [], [], [], zones_effects.get("effects", []), zones_effects.get("zones", []))
	_imap.suppress_navigation = true
	_imap.fog_enabled = show_fog
	_apply_interaction_mode()
	_refresh_overlay()
	if reset_view:
		_imap.call_deferred("reset_zoom")
	else:
		_imap.queue_redraw()
	_refresh_status_bar()
	call_deferred("_update_zoom_label")

func _refresh_overlay() -> void:
	if _imap == null:
		return
	var rects: Array = []
	for id in doc.selection():
		var elem: Dictionary = doc.get_element(str(id))
		if elem.is_empty():
			continue
		var kind := str(elem.get("kind", ""))
		var center_x := float(elem.get("x", 0))
		var center_y := float(elem.get("y", 0))
		if kind == DocumentScript.KIND_ZONE or kind == DocumentScript.KIND_EFFECT:
			# Convention grille (centre de case x = x) → pixels (x + 0.5).
			center_x += 0.5
			center_y += 0.5
		var info := {
			"x": center_x,
			"y": center_y,
			"w": float(elem.get("w", 1)),
			"h": float(elem.get("h", 1)),
			"cell": kind in [DocumentScript.KIND_MARKER, DocumentScript.KIND_NOTE, DocumentScript.KIND_LINK, DocumentScript.KIND_TOKEN],
		}
		rects.append(info)
	var data := {
		"show_notes": _editable,
		"selected_rects": rects,
	}
	if _preview_from.x >= 0:
		data["preview_rect"] = {"from": _preview_from, "to": _preview_to}
	# Tracé du polygone en cours (mêmes coordonnées continues que les lieux).
	if not _area_points.is_empty():
		var preview_points: Array = []
		for point_variant in _area_points:
			var point: Vector2 = point_variant
			preview_points.append({"x": point.x, "y": point.y})
		data["polygon_preview"] = preview_points
	if _tool == ToolsScript.MEASURE and _preview_from.x >= 0:
		data["measure"] = {"from": _preview_from, "to": _preview_to}
	_imap.set_overlay(data)
	_refresh_link_overlay()

## Met à jour l'overlay des arêtes (sélection + source en cours de lien).
func _refresh_link_overlay() -> void:
	if _link_overlay == null:
		return
	_link_overlay.set_selected_ids(doc.selection())
	_link_overlay.set_pending_source(_link_source if _tool == ToolsScript.LINK else "")
	_link_overlay.refresh()

func _focus_selection() -> void:
	if doc.selection().is_empty() or _imap == null:
		return
	var elem: Dictionary = doc.get_element(str(doc.selection()[0]))
	# Recadrage léger : on ne reset pas le zoom, on redessine.
	_refresh_overlay()
	_imap.queue_redraw()

# ===========================================================================
# Templates (blocs réutilisables) & groupes
# ===========================================================================

## Boîte de dialogue « nom du template » (créée à la demande).
func _prompt_save_template() -> void:
	if doc.selection().is_empty():
		_set_status("Sélectionnez d'abord des éléments à enregistrer en template.")
		return
	var dialog := _ensure_template_dialog()
	_template_name_input.text = ""
	dialog.popup_centered(Vector2i(440, 170))

func _ensure_template_dialog() -> AcceptDialog:
	if _template_dialog != null:
		return _template_dialog
	_template_dialog = AcceptDialog.new()
	_template_dialog.title = "Enregistrer un template"
	_template_dialog.ok_button_text = "Enregistrer"
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var lbl := Label.new()
	lbl.text = "Nom du bloc réutilisable :"
	box.add_child(lbl)
	_template_name_input = LineEdit.new()
	_template_name_input.placeholder_text = "Ex. : trio de sapins, camp de bandits…"
	_template_name_input.custom_minimum_size = Vector2(320, 0)
	box.add_child(_template_name_input)
	_template_dialog.add_child(box)
	_template_dialog.confirmed.connect(_on_template_name_confirmed)
	add_child(_template_dialog)
	UiStyle2D.style_dialog(_template_dialog)
	return _template_dialog

func _on_template_name_confirmed() -> void:
	if _template_name_input == null:
		return
	save_selection_as_template(_template_name_input.text)

## Enregistre la sélection courante comme template réutilisable.
## Renvoie true si le fichier template a été écrit.
func save_selection_as_template(template_name: String) -> bool:
	var name := template_name.strip_edges()
	if name.is_empty():
		_set_status("Nom de template vide.")
		return false
	if doc.selection().is_empty():
		_set_status("Sélectionnez d'abord des éléments à enregistrer.")
		return false
	var elements: Array = []
	for id_variant in doc.selection():
		var elem: Dictionary = doc.get_element(str(id_variant))
		if not elem.is_empty():
			elements.append(elem)
	if not TemplatesScript.save_template(name, elements):
		_set_status("Échec de l'enregistrement du template.")
		return false
	if _library:
		_library.rebuild_templates()
	_set_status("Template « %s » enregistré (%d éléments)." % [name, elements.size()])
	return true

## Pose le template armé au clic (bounding box alignée sur la case cliquée).
func _place_template(x: int, y: int) -> void:
	if _selected_template.is_empty():
		_set_status("Choisissez un template dans l'onglet Biblio.")
		if _right_tabs:
			_right_tabs.current_tab = 3
		return
	var elements: Array = TemplatesScript.elements_for_placement(
		_selected_template, float(x), float(y), _template_rotation)
	if elements.is_empty():
		_set_status("Template introuvable ou vide : « %s »." % _selected_template)
		return
	_remap_template_groups(elements)
	_align_template_cell_elements(elements)
	doc.begin_transaction()
	var new_ids: Array = []
	for elem_variant in elements:
		var elem: Dictionary = elem_variant
		new_ids.append(doc.add_element(elem, str(elem.get("kind", DocumentScript.KIND_TOKEN)), "Template"))
	doc.commit_transaction()
	doc.set_selection(new_ids)
	_sync_view()
	_refresh_panels()
	_set_status("Template « %s » posé (%d éléments)." % [_selected_template, new_ids.size()])

## Chaque pose de template crée ses propres identifiants de groupe (sinon les
## blocs posés appartiendraient tous au même groupe).
func _remap_template_groups(elements: Array) -> void:
	var group_remap: Dictionary = {}
	for elem_variant in elements:
		var elem: Dictionary = elem_variant
		var group := str(elem.get("group", ""))
		if group.is_empty():
			continue
		if not group_remap.has(group):
			group_remap[group] = MapData.generate_id("grp")
		elem["group"] = group_remap[group]

## Les éléments posés à la case utilisent x/y = coin de case : le template
## travaille sur les centres de la bounding box, on réaligne donc sur la grille.
func _align_template_cell_elements(elements: Array) -> void:
	for elem_variant in elements:
		var elem: Dictionary = elem_variant
		var kind := str(elem.get("kind", ""))
		if kind in [DocumentScript.KIND_TOKEN, DocumentScript.KIND_MARKER,
				DocumentScript.KIND_NOTE, DocumentScript.KIND_LINK,
				DocumentScript.KIND_ZONE, DocumentScript.KIND_EFFECT]:
			elem["x"] = float(int(floor(float(elem.get("x", 0.0)))))
			elem["y"] = float(int(floor(float(elem.get("y", 0.0)))))

## Identifiants des membres sélectionnables du groupe d'un élément.
func _group_member_ids(element_id: String) -> Array:
	var elem: Dictionary = doc.get_element(element_id)
	if elem.is_empty():
		return []
	var group := str(elem.get("group", ""))
	if group.is_empty():
		return []
	var ids: Array = []
	for other_variant in doc.elements():
		var other: Dictionary = other_variant
		if str(other.get("group", "")) == group and doc.is_element_selectable(other):
			ids.append(str(other.get("id", "")))
	return ids

## Clic simple : un élément groupé sélectionne tout son groupe.
func _select_group_or_element(element_id: String) -> void:
	var ids := _group_member_ids(element_id)
	if ids.size() > 1:
		doc.set_selection(ids)
	else:
		doc.select_only(element_id)

## Ctrl/Maj+clic : ajoute ou retire le groupe entier quand l'élément en a un.
func _toggle_group_or_element(element_id: String) -> void:
	var ids := _group_member_ids(element_id)
	if ids.is_empty():
		ids = [element_id]
	var all_selected := true
	for id_variant in ids:
		if not doc.is_selected(str(id_variant)):
			all_selected = false
			break
	var current: Array = doc.selection()
	if all_selected:
		current = current.filter(func(id): return not ids.has(str(id)))
	else:
		for id_variant in ids:
			if not current.has(str(id_variant)):
				current.append(str(id_variant))
	doc.set_selection(current)

## Raccourci « fichier » commun aux groupes (Ctrl+G / Ctrl+Maj+G).
func _toggle_group_from_selection(ungroup: bool) -> void:
	if ungroup:
		if doc.selection().is_empty():
			_set_status("Aucun élément sélectionné à dégrouper.")
		else:
			doc.ungroup_selection()
			_set_status("Sélection dégroupée.")
	else:
		var count := doc.selection_size()
		if count < 2:
			_set_status("Sélectionnez au moins deux éléments pour créer un groupe.")
		else:
			doc.group_selection()
			_set_status("%d élément(s) groupés." % count)
	_sync_view()
	_refresh_panels()

# ===========================================================================
# Souris
# ===========================================================================

func _brush_cells(cx: int, cy: int) -> Array:
	var cells: Array = []
	var r := _brush_size
	var w: int = int(doc.map_data.get("width", 0))
	var h: int = int(doc.map_data.get("height", 0))
	for y in range(cy - r, cy + r + 1):
		for x in range(cx - r, cx + r + 1):
			if x < 0 or y < 0 or x >= w or y >= h:
				continue
			if (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r + 1:
				cells.append(Vector2i(x, y))
	if cells.is_empty():
		cells.append(Vector2i(cx, cy))
	return cells

func _on_cell_paint(x: int, y: int) -> void:
	if not _editable:
		return
	if not _paint_tx:
		doc.begin_transaction()
		_paint_tx = true
	match _tool:
		ToolsScript.PAINT:
			var batch: Dictionary = {}
			var w: int = int(doc.map_data.get("width", 0))
			for cell in _brush_cells(x, y):
				batch[str(cell.y * w + cell.x)] = _paint_tile
			doc.paint_tiles(batch)
			_imap.map_data = doc.to_map_data()
			_imap.queue_redraw()
		ToolsScript.ERASE:
			_erase_at(x, y, false)
		ToolsScript.FOG_REVEAL:
			var keys: Array = []
			for cell in _brush_cells(x, y):
				keys.append("%d,%d" % [cell.x, cell.y])
			doc.reveal_fog(keys)
			_sync_view()
		ToolsScript.FOG_HIDE:
			var keys: Array = []
			for cell in _brush_cells(x, y):
				keys.append("%d,%d" % [cell.x, cell.y])
			doc.hide_fog(keys)
			_sync_view()

func _on_paint_finished() -> void:
	if _paint_tx:
		doc.commit_transaction()
		_paint_tx = false
	_sync_view()
	_refresh_panels()

func _on_cell_clicked(x: int, y: int) -> void:
	if not _editable:
		return
	if _calibrating:
		_calibration_click(Vector2i(x, y))
		return
	match _tool:
		ToolsScript.TOKEN:
			_place_token(x, y)
		ToolsScript.MARKER:
			_place_marker(x, y)
		ToolsScript.NOTE:
			_place_note(x, y)
		ToolsScript.PROP:
			_place_prop(x, y)
		ToolsScript.EFFECT:
			_place_effect(x, y)
		ToolsScript.ZONE:
			_place_zone(x, y)
		ToolsScript.LINK:
			_place_link(x, y)
		ToolsScript.AREA:
			if _area_shape == "polygon":
				_add_polygon_point(Vector2i(x, y))
		ToolsScript.BUCKET:
			doc.bucket_fill(x, y, _paint_tile)
			_sync_view()
		ToolsScript.ERASE:
			_erase_at(x, y, true)
		ToolsScript.TEMPLATE:
			_place_template(x, y)
		ToolsScript.SELECT:
			var id: String = _pick_element_at(x, y)
			if id.is_empty():
				doc.clear_selection()
			else:
				_select_group_or_element(id)

func _on_drag_started(x: int, y: int) -> void:
	if not _editable:
		return
	_rect_from = Vector2i(x, y)
	_preview_from = Vector2i(x, y)
	_preview_to = Vector2i(x, y)
	if _tool == ToolsScript.SELECT:
		var additive := Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_SHIFT)
		var id: String = _pick_element_at(x, y)
		if id.is_empty():
			_moving = false
			_marquee_active = true
			_marquee_additive = additive
			if not additive:
				doc.clear_selection()
		elif additive:
			# Ctrl/Maj + clic : ajoute/retire l'élément (ou son groupe).
			_toggle_group_or_element(id)
			_moving = false
			_marquee_active = false
		else:
			var group_ids := _group_member_ids(id)
			if not doc.selection().has(id) or (group_ids.size() > 1 and doc.selection_size() <= 1):
				_select_group_or_element(id)
			_begin_move(Vector2i(x, y))
			_marquee_active = false
	_refresh_overlay()

## Prépare le déplacement de TOUTE la sélection (deltas calculés par id).
func _begin_move(origin: Vector2i) -> void:
	_moving = true
	_move_origin = Vector2(origin)
	_drag_elements = doc.selection().duplicate()
	_drag_starts.clear()
	for id_variant in _drag_elements:
		var id := str(id_variant)
		var elem: Dictionary = doc.get_element(id)
		if elem.is_empty():
			continue
		_drag_starts[id] = Vector2(float(elem.get("x", 0)), float(elem.get("y", 0)))
	_move_start = _drag_starts.get(str(_drag_elements[0]), Vector2.ZERO) if not _drag_elements.is_empty() else Vector2.ZERO

func _on_dragged(x: int, y: int) -> void:
	if not _editable:
		return
	_preview_to = Vector2i(x, y)
	if _tool == ToolsScript.SELECT and _moving and not _drag_elements.is_empty():
		for id_variant in _drag_elements:
			var id := str(id_variant)
			var start: Vector2 = _drag_starts.get(id, Vector2.ZERO)
			var nx := ToolsScript.apply_snap(start.x + (x - _move_origin.x), _snap_mode)
			var ny := ToolsScript.apply_snap(start.y + (y - _move_origin.y), _snap_mode)
			doc.set_live_position(id, nx, ny)
		_sync_view()
	_refresh_overlay()

func _on_drag_ended(x: int, y: int) -> void:
	if not _editable:
		return
	if _tool == ToolsScript.SELECT and _moving:
		var ids := _drag_elements.duplicate()
		doc.commit_live_edit(ids, "Déplacement")
		_moving = false
		_drag_elements = []
		_drag_starts.clear()
	elif _tool == ToolsScript.SELECT and _marquee_active:
		var ids := _elements_in_rect(_rect_from, Vector2i(x, y))
		if _marquee_additive:
			doc.add_to_selection(ids)
		else:
			doc.clear_selection()
			doc.add_to_selection(ids)
		# Un rectangle qui touche un membre de groupe prend tout le groupe.
		doc.expand_selection_to_groups()
		_marquee_active = false
		_set_status("%d élément(s) sélectionné(s)." % doc.selection_size())
	elif _tool == ToolsScript.AREA:
		if _area_shape != "polygon":
			_create_area(_rect_from, Vector2i(x, y))
	elif _tool == ToolsScript.ZONE_RECT:
		_create_zone_rect(_rect_from, Vector2i(x, y))
	elif _tool == ToolsScript.WALL:
		_create_wall(_rect_from, Vector2i(x, y))
	_preview_from = Vector2i(-1, -1)
	_preview_to = Vector2i(-1, -1)
	_refresh_overlay()
	_refresh_panels()

## Trace un mur (segment) au glisser : centre/longueur/rotation pour la LOS.
## Maj : contraint à l'horizontale ou la verticale. Option « Porte » : le mur
## devient une porte (isDoor) que la session peut ouvrir/fermer.
func _create_wall(from: Vector2i, to: Vector2i) -> void:
	var a := Vector2(from) + Vector2(0.5, 0.5)
	var b := Vector2(to) + Vector2(0.5, 0.5)
	if Input.is_key_pressed(KEY_SHIFT):
		if absf(b.x - a.x) >= absf(b.y - a.y):
			b.y = a.y
		else:
			b.x = a.x
	var length := a.distance_to(b)
	if length < 0.3:
		_set_status("Mur trop court — glissez sur au moins une case.")
		return
	var mid := (a + b) * 0.5
	var angle := rad_to_deg((b - a).angle())
	var is_door := _wall_as_door
	doc.begin_transaction()
	var id := doc.add_element({
		"kind": "wall",
		"x": mid.x,
		"y": mid.y,
		"w": length,
		"h": 0.25,
		"rotation": angle,
		"display": {"rotation": angle},
		"blocksSight": true,
		"isDoor": is_door,
		"open": false,
		"hidden": false,
		"label": "Porte" if is_door else "Mur",
	}, "wall", "Porte posée" if is_door else "Mur posé")
	doc.commit_transaction()
	doc.select_only(id)
	_sync_view()
	_set_status("%s posé — %.1f cases, %d°." % ["Porte" if is_door else "Mur", length, int(angle)])

## Éléments dont le centre tombe dans le rectangle de cases (bornes incluses).
func _elements_in_rect(from: Vector2i, to: Vector2i) -> Array:
	var min_x := float(mini(from.x, to.x))
	var min_y := float(mini(from.y, to.y))
	var max_x := float(maxi(from.x, to.x)) + 1.0
	var max_y := float(maxi(from.y, to.y)) + 1.0
	var ids: Array = []
	for elem_variant in doc.elements():
		var elem: Dictionary = elem_variant
		var kind := str(elem.get("kind", ""))
		var cx := float(elem.get("x", 0))
		var cy := float(elem.get("y", 0))
		# Cases posées au clic : x/y = coin de case → centre = +0.5.
		if kind in [DocumentScript.KIND_MARKER, DocumentScript.KIND_NOTE, DocumentScript.KIND_LINK,
				DocumentScript.KIND_TOKEN, DocumentScript.KIND_ZONE, DocumentScript.KIND_EFFECT]:
			cx += 0.5
			cy += 0.5
		if cx < min_x or cx > max_x or cy < min_y or cy > max_y:
			continue
		var id := str(elem.get("id", ""))
		if not id.is_empty():
			ids.append(id)
	return ids

## Flèches : décale la sélection (un membre de groupe déplace tout le groupe).
## Pas fin par défaut, 1 case avec Maj.
func nudge_selection(dx: float, dy: float) -> void:
	if doc.selection().is_empty():
		return
	doc.expand_selection_to_groups()
	doc.move_elements_by(doc.selection(), dx, dy, "Décalage")
	_sync_view()
	_refresh_panels()

func nudge_step(shift: bool) -> float:
	return 1.0 if shift else maxf(ToolsScript.snap_step(_snap_mode), 0.25)

func _on_rect_preview(from: Vector2i, to: Vector2i) -> void:
	_preview_from = from
	_preview_to = to
	_refresh_overlay()

## Pose un PJ / PNJ sur la case. Clic sur un token existant : le sélectionner
## pour l'éditer dans l'inspecteur (pas de doublon sur la même case).
func _place_token(x: int, y: int) -> void:
	var existing: String = doc.hit_element_at(float(x) + 0.5, float(y) + 0.5)
	if not existing.is_empty() and str(doc.get_element(existing).get("kind", "")) == DocumentScript.KIND_TOKEN:
		doc.select_only(existing)
		_refresh_panels()
		_set_status("Token sélectionné — modifiez nom, rôle et type dans l'inspecteur.")
		return
	var label := _token_label.strip_edges()
	if label.is_empty():
		label = "PJ" if _token_kind == "member" else "PNJ"
	var id: String = doc.add_element({
		"x": float(x), "y": float(y),
		"tokenKind": _token_kind,
		"kind": _token_kind,
		"label": label,
		"role": _token_role.strip_edges(),
		"color": _token_color,
		"image": "",
		"gmOnly": _token_gm_only,
		"scale": 1.0,
	}, DocumentScript.KIND_TOKEN, "Token")
	doc.select_only(id)
	_sync_view()
	_refresh_panels()
	_set_status("Token « %s » posé." % label)

func _place_marker(x: int, y: int) -> void:
	var existing := doc.hit_element_at(float(x) + 0.5, float(y) + 0.5)
	if not existing.is_empty() and str(doc.get_element(existing).get("kind", "")) == DocumentScript.KIND_MARKER:
		var cur: Dictionary = doc.get_element(existing)
		if str(cur.get("markerType", "")) != _marker_type:
			return
		doc.remove_element(existing)
	var id: String = doc.add_element({
		"x": float(x), "y": float(y),
		"markerType": _marker_type,
		"type": _marker_type,
		"label": MapData.get_marker_label(_marker_type),
	}, DocumentScript.KIND_MARKER, "Marqueur")
	doc.select_only(id)
	_sync_view()

func _place_note(x: int, y: int) -> void:
	var id: String = doc.add_element({
		"x": float(x), "y": float(y),
		"text": _note_text if not _note_text.is_empty() else "Note MJ",
		"label": "Note",
	}, DocumentScript.KIND_NOTE, "Note")
	doc.select_only(id)
	_sync_view()

func _place_prop(x: int, y: int) -> void:
	if _prop_asset.is_empty():
		_set_status("Choisissez un décor dans l'onglet Biblio.")
		if _right_tabs:
			_right_tabs.current_tab = 3
		return
	var ratio := AssetLibraryScript.aspect_ratio(_prop_asset)
	var height := maxf(0.5, _prop_size)
	var width := maxf(0.5, height * ratio)
	var asset := AssetLibraryScript.get_asset(_prop_asset)
	var id: String = doc.add_element({
		"x": float(x), "y": float(y),
		"w": width, "h": height,
		"asset": _prop_asset,
		"standing": false,
		"label": str(asset.get("name", _prop_asset.get_file().get_basename())),
		"layer": 1,
	}, DocumentScript.KIND_PROP, "Décor")
	doc.select_only(id)
	_sync_view()

func _place_link(x: int, y: int) -> void:
	if MapData.is_world_map(doc.map_data):
		_place_world_link(x, y)
		return
	_place_element_link(x, y)

## Carte MONDE : crée un lien « lieu → scène locale » (locationLinks).
func _place_world_link(x: int, y: int) -> void:
	var target := _link_target
	if _link_target_select and _link_target_select.selected >= 0:
		target = str(_link_target_select.get_item_metadata(_link_target_select.selected))
	if target.is_empty():
		_set_status("Choisissez d'abord une scène locale.")
		return
	var label := _link_label
	if _link_label_input:
		label = _link_label_input.text.strip_edges()
	if label.is_empty():
		var target_map := MapData.get_by_id(target)
		label = str(target_map.get("title", "Lieu"))
	var id: String = doc.add_element({
		"x": float(x), "y": float(y),
		"targetMapId": target,
		"label": label,
	}, DocumentScript.KIND_LINK, "Lien")
	doc.select_only(id)
	_sync_view()

## Carte LOCALE : lien orienté entre deux éléments (1er clic source, 2e cible).
func _place_element_link(x: int, y: int) -> void:
	var id: String = _pick_element_at(x, y)
	if id.is_empty():
		if not _link_source.is_empty():
			_cancel_link()
		else:
			_set_status("Cliquez un élément source, puis l'élément cible.")
		return
	if _link_source.is_empty():
		_link_source = id
		doc.select_only(id)
		_set_status("Source « %s » — cliquez maintenant l'élément cible." % _element_label(id))
		_rebuild_tool_options()
		_refresh_overlay()
		return
	if id == _link_source:
		_cancel_link()
		_set_status("Lien annulé (même élément).")
		return
	var source_id := _link_source
	_link_source = ""
	if doc.link_elements(source_id, id):
		_set_status("Lien créé : « %s » → « %s »." % [_element_label(source_id), _element_label(id)])
	else:
		_set_status("Lien impossible (déjà existant ou élément invalide).")
	_sync_view()
	_refresh_panels()
	if _tool == ToolsScript.LINK:
		_rebuild_tool_options()

## Crée un lieu au glisser : rectangle ou cercle (le polygone se trace au clic).
func _create_area(from: Vector2i, to: Vector2i) -> void:
	var min_x := mini(from.x, to.x)
	var min_y := mini(from.y, to.y)
	var max_x := maxi(from.x, to.x)
	var max_y := maxi(from.y, to.y)
	var w := float(max_x - min_x + 1)
	var h := float(max_y - min_y + 1)
	if w < 1.0:
		w = 3.0
	if h < 1.0:
		h = 3.0
	var shape_id := "circle" if _area_shape == "circle" else "rect"
	var center_x := float(min_x) + w * 0.5
	var center_y := float(min_y) + h * 0.5
	if shape_id == "circle":
		# Cercle : diamètre = plus grand côté du glisser, centre de l'emprise.
		var diameter := maxf(w, h)
		w = diameter
		h = diameter
	var id: String = doc.add_element({
		"x": center_x,
		"y": center_y,
		"w": w, "h": h,
		"shape": shape_id,
		"category": _area_category,
		"label": _area_label if not _area_label.is_empty() else "Nouveau lieu",
		"targetMapId": "",
		"showCallout": true,
		"layer": 5,
	}, DocumentScript.KIND_AREA, "Lieu")
	doc.select_only(id)
	if _right_tabs:
		_right_tabs.current_tab = 0
	_sync_view()
	_refresh_panels()
	if shape_id == "circle":
		_set_status("Lieu circulaire créé — configurez son interaction dans l'inspecteur.")
	else:
		_set_status("Lieu créé — configurez son interaction dans l'inspecteur.")

## Pose un effet animé (KIND_EFFECT) à la case cliquée.
func _place_effect(x: int, y: int) -> void:
	var preset: Dictionary = EffectPresetsScript.get_preset(_effect_preset)
	var label := _effect_label.strip_edges()
	if label.is_empty():
		label = str(preset.get("label", _effect_preset))
	var id: String = doc.add_element({
		"x": float(x), "y": float(y),
		"w": _effect_radius * 2.0, "h": _effect_radius * 2.0,
		"type": "particles",
		"preset": _effect_preset,
		"radius": _effect_radius,
		"triggered": true,
		"color": "#" + (preset.get("color", Color.WHITE) as Color).to_html(false),
		"label": label,
		"gmOnly": _effect_gm_only,
		"layer": 3,
	}, DocumentScript.KIND_EFFECT, "Effet")
	doc.select_only(id)
	_sync_view()
	_refresh_panels()
	_set_status("Effet « %s » posé." % label)

## Pose une zone circulaire (KIND_ZONE) à la case cliquée.
func _place_zone(x: int, y: int) -> void:
	var label := _zone_label.strip_edges()
	if label.is_empty():
		label = "Zone"
	var id: String = doc.add_element({
		"x": float(x), "y": float(y),
		"shape": "circle",
		"radius": _zone_radius,
		"w": _zone_radius * 2.0, "h": _zone_radius * 2.0,
		"label": label,
		"color": _zone_color,
		"gmOnly": _zone_gm_only,
		"layer": 3,
	}, DocumentScript.KIND_ZONE, "Zone")
	doc.select_only(id)
	_sync_view()
	_refresh_panels()
	_set_status("Zone « %s » posée." % label)

## Trace une zone rectangulaire au glisser (KIND_ZONE, shape rect).
func _create_zone_rect(from: Vector2i, to: Vector2i) -> void:
	var min_x := mini(from.x, to.x)
	var min_y := mini(from.y, to.y)
	var max_x := maxi(from.x, to.x)
	var max_y := maxi(from.y, to.y)
	var w := float(max_x - min_x + 1)
	var h := float(max_y - min_y + 1)
	var label := _zone_label.strip_edges()
	if label.is_empty():
		label = "Zone"
	var id: String = doc.add_element({
		# Convention grille : le centre d'une case x est x (comme la 3D).
		"x": float(min_x) + w * 0.5 - 0.5,
		"y": float(min_y) + h * 0.5 - 0.5,
		"shape": "rect",
		"w": w, "h": h,
		"radius": maxf(w, h) * 0.5,
		"label": label,
		"color": _zone_color,
		"gmOnly": _zone_gm_only,
		"layer": 3,
	}, DocumentScript.KIND_ZONE, "Zone rect.")
	doc.select_only(id)
	_sync_view()
	_refresh_panels()
	_set_status("Zone rectangulaire « %s » posée." % label)

## Picking simple : les éléments « case » du document d'abord (tokens, notes,
## décors…), puis les zones et effets que `map_edit_document` ne picke pas.
func _pick_element_at(x: int, y: int) -> String:
	var id: String = doc.hit_element_at(float(x) + 0.5, float(y) + 0.5)
	if not id.is_empty():
		return id
	return _pick_zone_effect_at(x, y)

## Zone / effet le plus au premier plan sous la case (effets au-dessus du sol).
func _pick_zone_effect_at(x: int, y: int) -> String:
	var point := Vector2(float(x) + 0.5, float(y) + 0.5)
	var found := ""
	for elem_variant in doc.elements_sorted():
		var elem: Dictionary = elem_variant
		var kind := str(elem.get("kind", ""))
		if kind != DocumentScript.KIND_EFFECT and kind != DocumentScript.KIND_ZONE:
			continue
		if not doc.is_element_selectable(elem):
			continue
		if not DocumentScript.element_contains(elem, point.x, point.y):
			continue
		# Un effet passe devant une zone ; sinon l'ordre d'empilement décide.
		if kind == DocumentScript.KIND_EFFECT:
			return str(elem.get("id", ""))
		found = str(elem.get("id", ""))
	return found

func _erase_at(x: int, y: int, refresh: bool) -> void:
	var stack: Array = doc.hit_stack_at(float(x) + 0.5, float(y) + 0.5)
	if stack.is_empty():
		var extra := _pick_zone_effect_at(x, y)
		if not extra.is_empty():
			stack = [extra]
	if not stack.is_empty():
		doc.remove_elements(stack)
	else:
		var w: int = int(doc.map_data.get("width", 0))
		var batch := {str(y * w + x): _default_tile()}
		doc.paint_tiles(batch)
	if refresh:
		_sync_view()
	else:
		_imap.map_data = doc.to_map_data()
		_imap.queue_redraw()

func _create_child_map(area_id: String) -> void:
	save_now()
	var parent_id := str(doc.map_data.get("id", ""))
	var child := MapData.create_child_map_for_area(parent_id, area_id, 16, 12, MapData.RENDER_MODE_SIMPLE)
	if child.is_empty():
		_set_status("Impossible de créer la carte du lieu.")
		return
	# Recharger le parent pour récupérer le targetMapId.
	var parent := MapData.get_by_id(parent_id)
	if not parent.is_empty():
		doc.load_map(parent)
		_sync_view()
	open_map_requested.emit(str(child.get("id", "")))

# ===========================================================================
# Réglages / historique
# ===========================================================================

func _on_size_changed() -> void:
	if _settings == null:
		return
	var grid_size: Vector2i = _settings.grid_size()
	doc.resize_grid(grid_size.x, grid_size.y)
	_sync_view(true)

func _on_fog_setting() -> void:
	if _settings == null:
		return
	doc.set_meta_values({"fogEnabled": _settings.fog_enabled()}, "Brouillard")
	_sync_view()

func _on_measure_changed() -> void:
	if _settings == null:
		return
	doc.set_meta_values({"measure": _settings.measure_values()}, "Échelle")
	_refresh_status_bar()

func _refresh_panels() -> void:
	if _inspector:
		_inspector.rebuild()
	if _outliner:
		_outliner.rebuild()
	_refresh_history()

func _refresh_history() -> void:
	if _history == null or _history.history_list == null:
		return
	for child in _history.history_list.get_children():
		child.queue_free()
	var labels: Array = doc.history_labels()
	if labels.is_empty():
		var empty := Label.new()
		empty.text = "Aucune action enregistrée."
		empty.theme_type_variation = &"CaptionLabel"
		_history.history_list.add_child(empty)
		return
	for i in range(labels.size() - 1, -1, -1):
		var lbl := Label.new()
		lbl.text = "%d. %s" % [i + 1, labels[i]]
		lbl.add_theme_font_size_override("font_size", 11)
		_history.history_list.add_child(lbl)

func _on_doc_changed(reason: String) -> void:
	if reason in ["undo", "redo", "meta", "load"]:
		if _settings:
			_settings.sync_from(doc.map_data)
	if reason in ["add", "remove", "undo", "redo", "modify", "commit", "tiles", "fog", "meta"]:
		if not _moving:
			_refresh_panels()
		_sync_view()

func _on_selection_changed(_ids: Array) -> void:
	if not _moving and _inspector:
		_inspector.call_deferred("rebuild")
	if not _moving and _outliner:
		_outliner.call_deferred("rebuild")
	_refresh_overlay()

func _on_history_changed() -> void:
	if _undo_btn:
		_undo_btn.disabled = not doc.can_undo()
	if _redo_btn:
		_redo_btn.disabled = not doc.can_redo()
	_refresh_history()

func _unhandled_input(event: InputEvent) -> void:
	if not visible or not _editable:
		return
	var focus := get_viewport().gui_get_focus_owner() if get_viewport() else null
	if focus is LineEdit or focus is TextEdit or focus is SpinBox:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if key.ctrl_pressed and key.keycode == KEY_Z and not key.shift_pressed:
			doc.undo()
			accept_event()
		elif key.ctrl_pressed and (key.keycode == KEY_Y or (key.keycode == KEY_Z and key.shift_pressed)):
			doc.redo()
			accept_event()
		elif key.ctrl_pressed and key.keycode == KEY_S:
			save_now()
			accept_event()
		elif key.ctrl_pressed and key.keycode == KEY_A:
			doc.select_all()
			_refresh_panels()
			_refresh_overlay()
			accept_event()
		elif key.ctrl_pressed and key.keycode == KEY_C:
			doc.copy_selection()
			_set_status("%d élément(s) copié(s)." % doc.clipboard_size())
			accept_event()
		elif key.ctrl_pressed and key.keycode == KEY_X:
			doc.copy_selection()
			doc.remove_elements(doc.selection())
			_sync_view()
			_refresh_panels()
			accept_event()
		elif key.ctrl_pressed and key.keycode == KEY_V:
			doc.paste()
			_sync_view()
			_refresh_panels()
			accept_event()
		elif key.ctrl_pressed and key.keycode == KEY_D:
			doc.duplicate_selection()
			_sync_view()
			_refresh_panels()
			accept_event()
		elif key.ctrl_pressed and key.keycode == KEY_G:
			_toggle_group_from_selection(key.shift_pressed)
			accept_event()
		elif key.keycode in [KEY_DELETE, KEY_BACKSPACE] and not doc.selection().is_empty():
			doc.remove_elements(doc.selection())
			_sync_view()
			accept_event()
		elif key.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN] and not doc.selection().is_empty():
			var step := nudge_step(key.shift_pressed)
			var dx := 0.0
			var dy := 0.0
			match key.keycode:
				KEY_LEFT:
					dx = -step
				KEY_RIGHT:
					dx = step
				KEY_UP:
					dy = -step
				KEY_DOWN:
					dy = step
			nudge_selection(dx, dy)
			accept_event()
		elif key.keycode in [KEY_ENTER, KEY_KP_ENTER] and _tool == ToolsScript.AREA and not _area_points.is_empty():
			_close_polygon()
			accept_event()
		elif key.keycode == KEY_ESCAPE:
			if _calibrating:
				_cancel_calibration()
			elif not _area_points.is_empty():
				_cancel_polygon()
			elif not _link_source.is_empty():
				_cancel_link()
			elif not doc.selection().is_empty():
				doc.clear_selection()
			else:
				_esc.open_centered()
			accept_event()
		else:
			var mapped := ToolsScript.tool_for_shortcut(OS.get_keycode_string(key.keycode), true)
			if mapped.is_empty():
				mapped = ToolsScript.tool_for_shortcut(char(key.unicode), true)
			if ToolsScript.is_simple_tool(mapped):
				_set_tool(mapped)
				accept_event()
