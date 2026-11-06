extends VBoxContainer

## Bibliothèque 2D : tuiles, marqueurs, décors sprite, templates.
## Le bouton « Importer un décor… » copie les images choisies dans
## `user://map_assets/props/<catégorie>/` via `MapAssetLibrary`, puis rafraîchit
## la liste. Même flux que la bibliothèque du mode complexe.
## La section Templates enregistre/liste/pose des blocs réutilisables.
##
## Refonte visuelle (charte docs/UI_2D_CHARTE.md §5) : cartes de section,
## tuiles en pastilles de couleur, marqueurs et catégories en icônes Lucide,
## décors en grille de vignettes, empty states. API et signaux inchangés.

signal tile_picked(tile_id: String)
signal marker_picked(marker_id: String)
signal prop_picked(asset_path: String, size: float)
signal refresh_assets_pressed
signal assets_imported(count: int, category_id: String)
## Templates : l'éditeur (qui possède le document) gère l'enregistrement et la pose.
signal save_template_pressed
signal template_picked(template_name: String)

const AssetLibraryScript := preload("res://scripts/maps/map_asset_library.gd")
const TemplatesScript := preload("res://scripts/maps/editor/map_editor_templates.gd")
const IMAGE_FILTERS := [
	"*.png ; Images PNG (fond transparent)",
	"*.webp ; Images WebP",
	"*.jpg, *.jpeg ; Images JPEG",
]

## Correspondance catégorie de décor → icône Lucide (aucun emoji dans le chrome).
const CATEGORY_ICONS := {
	"buildings": "house",
	"vehicles": "route",
	"furniture": "layout-grid",
	"nature": "trees",
	"objects": "package",
	"characters": "users-round",
	"ground": "grid-3x3",
}

var _tile_host: Container
var _marker_host: Container
var _prop_host: GridContainer
var _prop_empty: VBoxContainer
var _category_row: HFlowContainer
var _import_hint: Label
var _import_size_spin: SpinBox
var _prop_category: String = "buildings"
var _import_dialog: FileDialog
var _template_list: VBoxContainer
var _template_hint: Label

func _ready() -> void:
	_tile_host = %TileBox
	_marker_host = %MarkerBox
	_prop_host = %PropGrid
	_prop_empty = %PropEmptyHost
	_category_row = %PropCategoryRow
	_import_hint = %LblImportHint
	_import_size_spin = %PropImportSize
	_template_list = %TemplateList
	_template_hint = %LblTemplateHint
	if _import_size_spin:
		_import_size_spin.value = AssetLibraryScript.category_default_size(_prop_category)
	_style_actions()
	%BtnRefreshProps.pressed.connect(func():
		refresh_assets_pressed.emit()
		rebuild_props()
	)
	%BtnImportProps.pressed.connect(_open_import_dialog)
	%BtnSaveTemplate.pressed.connect(func(): save_template_pressed.emit())
	%BtnRefreshTemplates.pressed.connect(rebuild_templates)
	_fill_categories()
	rebuild_templates()

## Icônes + variations des boutons d'action (aucun emoji dans le chrome).
func _style_actions() -> void:
	var import_btn := %BtnImportProps as Button
	import_btn.theme_type_variation = &"AccentButton"
	UiStyle2D.apply_icon(import_btn, "download")

	var refresh_props := %BtnRefreshProps as Button
	refresh_props.text = ""
	refresh_props.theme_type_variation = &"IconButton"
	refresh_props.custom_minimum_size = Vector2(34, 34)
	refresh_props.tooltip_text = "Rafraîchir la liste des décors"
	UiStyle2D.apply_icon(refresh_props, "undo-2")

	var save_template := %BtnSaveTemplate as Button
	save_template.theme_type_variation = &"GhostButton"
	UiStyle2D.apply_icon(save_template, "plus")

	var refresh_templates := %BtnRefreshTemplates as Button
	refresh_templates.text = ""
	refresh_templates.theme_type_variation = &"IconButton"
	refresh_templates.custom_minimum_size = Vector2(34, 34)
	refresh_templates.tooltip_text = "Rafraîchir la liste des templates"
	UiStyle2D.apply_icon(refresh_templates, "undo-2")

# ===========================================================================
# Import de décors
# ===========================================================================

func _open_import_dialog() -> void:
	if _import_dialog == null:
		_import_dialog = FileDialog.new()
		_import_dialog.title = "Importer des décors"
		_import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILES
		_import_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_import_dialog.filters = PackedStringArray(IMAGE_FILTERS)
		_import_dialog.files_selected.connect(_on_import_files_selected)
		add_child(_import_dialog)
		UiStyle2D.style_file_dialog(_import_dialog)
	_import_dialog.popup_centered(Vector2i(820, 560))

func _on_import_files_selected(paths: PackedStringArray) -> void:
	import_assets(paths, _prop_category, _import_size_value())

func _import_size_value() -> float:
	if _import_size_spin == null:
		return 0.0
	return maxf(0.25, float(_import_size_spin.value))

## Import pur (testable headless) : copie les images, les range dans la
## catégorie et rafraîchit la grille. Renvoie les entrées créées.
## `default_size` > 0 impose la taille en cases des décors importés.
func import_assets(paths: Array, category_id: String, default_size: float = 0.0) -> Array:
	var entries: Array = []
	for path_variant in paths:
		var path := str(path_variant)
		var entry := AssetLibraryScript.import_asset(path, category_id, "", default_size) as Dictionary
		if entry.is_empty():
			continue
		entries.append(entry)
	rebuild_props()
	if entries.is_empty():
		_set_import_hint("Aucun décor importé (formats acceptés : PNG, WebP, JPG).")
	else:
		refresh_assets_pressed.emit()
		assets_imported.emit(entries.size(), category_id)
		_set_import_hint("%d décor(s) importé(s) dans « %s »." % [
			entries.size(), str(AssetLibraryScript.category(category_id).get("label", category_id)),
		])
	return entries

func _set_import_hint(text: String) -> void:
	if _import_hint == null:
		return
	_import_hint.text = text

# ===========================================================================
# Listes
# ===========================================================================

func rebuild_tiles(map_data: Dictionary, selected: String) -> void:
	_clear(_tile_host)
	var tiles: Dictionary = MapData.get_tile_palette(map_data)
	for tile_id in tiles.keys():
		var def: Dictionary = tiles[tile_id]
		var color: Color = MapData.get_tile_color(map_data, str(tile_id))
		var btn := Button.new()
		btn.text = str(def.get("label", tile_id))
		btn.toggle_mode = true
		btn.button_pressed = tile_id == selected
		btn.custom_minimum_size = Vector2(0, 36)
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn.add_theme_font_size_override("font_size", 13)
		var text_color := Color("1a1410") if color.get_luminance() > 0.55 else UiStyle2D.TEXT
		btn.add_theme_color_override("font_color", text_color)
		btn.add_theme_color_override("font_hover_color", text_color)
		btn.add_theme_color_override("font_pressed_color", text_color)
		btn.add_theme_color_override("font_focus_color", text_color)
		btn.add_theme_stylebox_override("normal", _tile_style(color, color, false))
		btn.add_theme_stylebox_override("hover", _tile_style(color.lightened(0.12), color.lightened(0.12), false))
		btn.add_theme_stylebox_override("pressed", _tile_style(color, color, true))
		btn.add_theme_stylebox_override("focus", _tile_style(color, color, true))
		var tid := str(tile_id)
		btn.tooltip_text = "Peindre : %s" % btn.text
		btn.pressed.connect(func(): tile_picked.emit(tid))
		_tile_host.add_child(btn)

func _tile_style(bg: Color, _border: Color, selected: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.set_corner_radius_all(8)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	if selected:
		style.border_width_left = 2
		style.border_width_top = 2
		style.border_width_right = 2
		style.border_width_bottom = 2
		style.border_color = UiStyle2D.GOLD_LIGHT
	return style

func rebuild_markers(map_data: Dictionary, selected: String) -> void:
	_clear(_marker_host)
	for marker_id in MapData.get_editor_marker_types(map_data):
		var mid := str(marker_id)
		var btn := Button.new()
		btn.text = MapData.get_marker_label(mid)
		btn.toggle_mode = true
		btn.button_pressed = mid == selected
		btn.custom_minimum_size = Vector2(0, 34)
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn.add_theme_font_size_override("font_size", 13)
		btn.tooltip_text = "Poser : %s" % btn.text
		UiStyle2D.apply_icon(btn, UiStyle2D.marker_icon(mid))
		btn.pressed.connect(func(): marker_picked.emit(mid))
		_marker_host.add_child(btn)

func rebuild_props() -> void:
	_clear(_prop_host)
	if _prop_empty != null:
		_clear(_prop_empty)
	var assets: Array = AssetLibraryScript.list_assets(_prop_category)
	if assets.is_empty():
		var empty := UiStyle2D.empty_state("image", "Aucun décor",
			"Importez des images PNG, WebP ou JPG avec « Importer un décor… ».")
		if _prop_empty != null:
			_prop_empty.add_child(empty)
		return
	for asset_variant in assets:
		var asset: Dictionary = asset_variant
		var path := str(asset.get("path", ""))
		var size := float(asset.get("size", 2.0))
		var btn := Button.new()
		btn.text = str(asset.get("name", "Décor"))
		btn.tooltip_text = "%s\nCliquer : armer le décor" % path
		btn.custom_minimum_size = Vector2(0, 56)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.clip_text = true
		btn.add_theme_font_size_override("font_size", 13)
		btn.icon = AssetLibraryScript.load_thumbnail(path)
		btn.add_theme_constant_override("icon_max_width", 40)
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.pressed.connect(func(): prop_picked.emit(path, size))
		_prop_host.add_child(btn)

func _fill_categories() -> void:
	_clear(_category_row)
	for entry_variant in AssetLibraryScript.CATEGORIES:
		var entry: Dictionary = entry_variant
		var cid := str(entry.get("id", ""))
		var btn := Button.new()
		btn.text = str(entry.get("label", ""))
		btn.toggle_mode = true
		btn.button_pressed = cid == _prop_category
		btn.theme_type_variation = &"SegmentedButton"
		btn.custom_minimum_size = Vector2(0, 30)
		btn.add_theme_font_size_override("font_size", 13)
		btn.tooltip_text = "Décors : %s" % btn.text
		UiStyle2D.apply_icon(btn, str(CATEGORY_ICONS.get(cid, "package")))
		btn.pressed.connect(func():
			_prop_category = cid
			if _import_size_spin:
				_import_size_spin.value = AssetLibraryScript.category_default_size(cid)
			_fill_categories()
			rebuild_props()
		)
		_category_row.add_child(btn)

## Templates : liste des blocs réutilisables enregistrés par l'utilisateur.
func rebuild_templates() -> void:
	if _template_list == null:
		return
	_clear(_template_list)
	var templates: Array = TemplatesScript.list_templates()
	if _template_hint:
		_template_hint.text = "" if templates.is_empty() else \
			"%d template(s) — cliquez pour armer l'outil, puis cliquez la carte." % templates.size()
	if templates.is_empty():
		_template_list.add_child(UiStyle2D.empty_state("layout-template", "Aucun template",
			"Sélectionnez des éléments puis « Enregistrer la sélection… »."))
		return
	for entry_variant in templates:
		var entry: Dictionary = entry_variant
		var template_name := str(entry.get("name", ""))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		_template_list.add_child(row)

		var pick := Button.new()
		pick.text = "%s (%d)" % [template_name, int(entry.get("elementCount", 0))]
		pick.alignment = HORIZONTAL_ALIGNMENT_LEFT
		pick.clip_text = true
		pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pick.custom_minimum_size = Vector2(0, 32)
		pick.add_theme_font_size_override("font_size", 13)
		pick.tooltip_text = "Poser ce template (outil Template armé)"
		UiStyle2D.apply_icon(pick, "layout-template")
		pick.pressed.connect(func(): template_picked.emit(template_name))
		row.add_child(pick)

		var del := UiStyle2D.icon_button("trash-2", "Supprimer ce template")
		del.custom_minimum_size = Vector2(30, 30)
		del.pressed.connect(func():
			TemplatesScript.delete_template(template_name)
			rebuild_templates()
		)
		row.add_child(del)

func _clear(host: Node) -> void:
	if host == null:
		return
	for child in host.get_children():
		child.queue_free()
