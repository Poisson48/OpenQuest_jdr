extends VBoxContainer

## Réglages 2D : taille de grille, brouillard, échelle, fond de carte illustré.
##
## La section « Fond de carte (IA) » permet d'importer une illustration
## générée à l'extérieur (l'application n'appelle aucune IA), de régler la
## taille d'une case en pixels de l'image (`cellPixels` / `grid.size`) et
## d'afficher une grille discrète (`showGrid`). Le bouton « Comment générer
## un fond ? » ouvre une aide avec un prompt pré-rempli et copiable.
##
## Refonte visuelle (charte docs/UI_2D_CHARTE.md §5) : cartes de section,
## statut en pastille, aperçu miniature du fond, icônes Lucide, dialogue IA
## stylé. Aucun changement d'API ni de comportement.

signal size_changed
signal fog_setting_changed
signal measure_changed
signal fog_hide_all_pressed
signal fog_reveal_all_pressed
signal background_import_requested
signal background_remove_requested
signal grid_changed
signal background_options_changed
signal calibrate_requested

const PresetsScript := preload("res://scripts/maps/simple/illustrated_presets.gd")

const CELL_PIXELS_MIN := 20
const CELL_PIXELS_MAX := 160
const DEFAULT_CELL_PIXELS := 70
const DEFAULT_STYLE := "illustration fantasy peinte, vue du dessus légèrement plongeante (3/4), lumière douce et homogène"
const PROMPT_STATUS_IDLE := ""

## Dernier état de carte reçu (pour l'état du fond et le prompt).
var _map_ref: Dictionary = {}
var _prompt_dialog: AcceptDialog
var _prompt_edit: TextEdit
var _style_edit: LineEdit
var _prompt_status: Label
## Chemin de la miniature affichée (évite de recharger à chaque sync).
var _preview_path: String = ""
## Voile assombri derrière le dialogue prompt IA.
var _prompt_dim: ColorRect
## Preset d'intention sélectionné ("" = prompt libre).
var _preset_select: OptionButton
var _btn_preset_prompt: Button
var _btn_preset_brief: Button
var _btn_calibrate: Button
var _brief_dialog: FileDialog

func _ready() -> void:
	%SpinWidth.value_changed.connect(func(_v): size_changed.emit())
	%SpinHeight.value_changed.connect(func(_v): size_changed.emit())
	%ChkFog.toggled.connect(func(_on): fog_setting_changed.emit())
	%SpinMeasure.value_changed.connect(func(_v): measure_changed.emit())
	%EditUnit.text_submitted.connect(func(_t): measure_changed.emit())
	%EditUnit.focus_exited.connect(func(): measure_changed.emit())
	%BtnFogHide.pressed.connect(func(): fog_hide_all_pressed.emit())
	%BtnFogReveal.pressed.connect(func(): fog_reveal_all_pressed.emit())
	%BtnBgImport.pressed.connect(func(): background_import_requested.emit())
	%BtnBgRemove.pressed.connect(func(): background_remove_requested.emit())
	%BtnBgPrompt.pressed.connect(open_prompt_dialog)
	%SpinCellPixels.value_changed.connect(func(_v):
		background_options_changed.emit()
		grid_changed.emit()
	)
	%ChkShowGrid.toggled.connect(func(_on): background_options_changed.emit())
	_build_preset_block()
	_style_controls()

## Icônes + variations de boutons (aucun emoji dans le chrome).
func _style_controls() -> void:
	var import_btn := %BtnBgImport as Button
	import_btn.theme_type_variation = &"AccentButton"
	import_btn.custom_minimum_size = Vector2(0, 36)
	UiStyle2D.apply_icon(import_btn, "image-plus")
	import_btn.tooltip_text = "Importer une image générée par une IA externe (PNG, JPG, WebP)"

	var remove_btn := %BtnBgRemove as Button
	remove_btn.theme_type_variation = &"GhostButton"
	remove_btn.custom_minimum_size = Vector2(0, 36)
	UiStyle2D.apply_icon(remove_btn, "trash-2")

	var prompt_btn := %BtnBgPrompt as Button
	prompt_btn.theme_type_variation = &"GhostButton"
	UiStyle2D.apply_icon(prompt_btn, "circle-help")

	var hide_btn := %BtnFogHide as Button
	UiStyle2D.apply_icon(hide_btn, "eye-off")
	var reveal_btn := %BtnFogReveal as Button
	UiStyle2D.apply_icon(reveal_btn, "eye")

	_apply_status_pill("neutral")

## Construit en code le bloc « Modèle d'intention » (presets double-face) et le
## bouton de calibration, insérés dans la carte « Fond de carte (IA) ».
func _build_preset_block() -> void:
	if not has_node("%BtnBgImport"):
		return
	var actions: VBoxContainer = %BtnBgImport.get_parent()
	var body: VBoxContainer = actions.get_parent()

	# Preset : libellé + sélecteur.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var lbl := Label.new()
	lbl.text = "Modèle d'intention"
	lbl.theme_type_variation = &"FieldLabel"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	_preset_select = OptionButton.new()
	_preset_select.add_item("— Prompt libre —", 0)
	for item_variant in PresetsScript.menu_items():
		var item: Dictionary = item_variant
		_preset_select.add_item(str(item.get("label", "?")))
	_preset_select.tooltip_text = "Base du prompt : un modèle d'intention (village, donjon…) ou un prompt libre."
	_preset_select.custom_minimum_size = Vector2(0, 36)
	_preset_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preset_select.item_selected.connect(func(_idx):
		refresh_prompt()
	)
	row.add_child(_preset_select)
	body.add_child(row)
	body.move_child(row, actions.get_index())

	# Actions preset : copier le prompt IA / exporter le brief graphiste.
	var preset_actions := HBoxContainer.new()
	preset_actions.add_theme_constant_override("separation", 8)
	_btn_preset_prompt = Button.new()
	_btn_preset_prompt.text = "Prompt IA"
	_btn_preset_prompt.tooltip_text = "Copier le prompt (générateur d'images IA) dans le presse-papiers."
	_btn_preset_prompt.custom_minimum_size = Vector2(0, 36)
	_btn_preset_prompt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_preset_prompt.pressed.connect(_on_copy_preset_prompt)
	preset_actions.add_child(_btn_preset_prompt)
	_btn_preset_brief = Button.new()
	_btn_preset_brief.text = "Brief"
	_btn_preset_brief.tooltip_text = "Exporter le brief artistique (.md) pour un graphiste ou pour soi-même."
	_btn_preset_brief.custom_minimum_size = Vector2(0, 36)
	_btn_preset_brief.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_preset_brief.pressed.connect(_on_export_brief)
	preset_actions.add_child(_btn_preset_brief)
	body.add_child(preset_actions)
	body.move_child(preset_actions, actions.get_index() + 1)

	# Calibration d'échelle (deux clics sur la carte).
	_btn_calibrate = Button.new()
	_btn_calibrate.text = "Calibrer l'échelle (2 clics)"
	_btn_calibrate.tooltip_text = "Cliquez deux points de l'image dont vous connaissez la distance en cases (bords d'une porte…) pour caler l'échelle."
	_btn_calibrate.custom_minimum_size = Vector2(0, 36)
	_btn_calibrate.pressed.connect(func(): calibrate_requested.emit())
	actions.add_child(_btn_calibrate)

## Id du preset sélectionné ("" = prompt libre).
func selected_preset_id() -> String:
	if _preset_select == null or _preset_select.selected <= 0:
		return ""
	var items := PresetsScript.menu_items()
	var idx := _preset_select.selected - 1
	if idx < 0 or idx >= items.size():
		return ""
	return str((items[idx] as Dictionary).get("id", ""))

## Copie le prompt du preset (ou le prompt libre) dans le presse-papiers.
func _on_copy_preset_prompt() -> void:
	var text := copy_prompt()
	if text.is_empty() and _prompt_status != null:
		_prompt_status.text = "Prompt vide."

## Exporte le brief graphiste du preset sélectionné en Markdown.
func _on_export_brief() -> void:
	var preset_id := selected_preset_id()
	if preset_id.is_empty():
		if _prompt_status != null:
			_prompt_status.text = "Choisissez un modèle d'intention pour exporter un brief."
		return
	var dialog := _ensure_brief_dialog()
	dialog.current_file = "brief_%s.md" % preset_id
	dialog.popup_centered_ratio(0.5)

func _ensure_brief_dialog() -> FileDialog:
	if _brief_dialog != null:
		return _brief_dialog
	_brief_dialog = FileDialog.new()
	_brief_dialog.title = "Exporter le brief artistique"
	_brief_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_brief_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_brief_dialog.filters = PackedStringArray(["*.md ; Markdown"])
	_brief_dialog.file_selected.connect(func(path):
		var preset_id := selected_preset_id()
		var text := PresetsScript.brief_markdown(preset_id)
		if text.is_empty():
			return
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			if _prompt_status != null:
				_prompt_status.text = "Export impossible : %s" % path
			return
		file.store_string(text)
		file.close()
		if _prompt_status != null:
			_prompt_status.text = "Brief exporté : %s" % path.get_file()
	)
	add_child(_brief_dialog)
	UiStyle2D.style_file_dialog(_brief_dialog)
	return _brief_dialog

func sync_from(map_data: Dictionary) -> void:
	_map_ref = map_data
	%SpinWidth.set_value_no_signal(int(map_data.get("width", 16)))
	%SpinHeight.set_value_no_signal(int(map_data.get("height", 12)))
	%ChkFog.set_pressed_no_signal(bool(map_data.get("fogEnabled", false)))
	var measure: Dictionary = map_data.get("measure", {}) if map_data.get("measure") is Dictionary else {}
	%SpinMeasure.set_value_no_signal(float(measure.get("perCell", 1.5)))
	%EditUnit.text = str(measure.get("unit", "m"))
	_sync_background(map_data)

## Rafraîchit la section « Fond de carte (IA) » depuis la carte.
func _sync_background(map_data: Dictionary) -> void:
	if not has_node("%LblBgStatus"):
		return
	%LblBgStatus.text = background_status_text()
	%BtnBgRemove.disabled = not _is_illustrated(map_data)
	%SpinCellPixels.set_value_no_signal(float(cell_pixels(map_data)))
	%ChkShowGrid.set_pressed_no_signal(bool(map_data.get("showGrid", false)))
	_update_preview(map_data)
	_update_status_tone(map_data)

## Miniature du fond illustré (vignette cadrée 56×56 ; rien si aucun fond).
func _update_preview(map_data: Dictionary) -> void:
	var preview := %BgPreview as TextureRect
	var frame := %BgPreviewFrame as Control
	var path := _background_path(map_data) if _is_illustrated(map_data) else ""
	if path == _preview_path:
		return
	_preview_path = path
	if path.is_empty():
		preview.texture = null
		frame.visible = false
		return
	var texture := _load_preview_texture(path)
	preview.texture = texture
	frame.visible = texture != null

func _load_preview_texture(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		var resource = load(path)
		if resource is Texture2D:
			return resource as Texture2D
	var image := Image.new()
	if image.load(path) != OK:
		return null
	if image.is_empty():
		return null
	return ImageTexture.create_from_image(image)

## Tonalité de la pastille de statut (or = action active, pas ici).
func _update_status_tone(map_data: Dictionary) -> void:
	var tone := "neutral"
	if _is_illustrated(map_data):
		tone = "success" if not _background_path(map_data).is_empty() else "warning"
	_apply_status_pill(tone)

func _apply_status_pill(tone: String) -> void:
	if not has_node("%BgStatusPill"):
		return
	var pill := %BgStatusPill as PanelContainer
	var tone_color := UiStyle2D.TEXT_MUTED
	match tone:
		"success":
			tone_color = UiStyle2D.SUCCESS
		"warning":
			tone_color = UiStyle2D.WARNING
		"danger":
			tone_color = UiStyle2D.DANGER
		_:
			tone_color = UiStyle2D.TEXT_MUTED
	var style := StyleBoxFlat.new()
	var tint := tone_color
	tint.a = 0.12
	style.bg_color = tint if tone != "neutral" else UiStyle2D.SURFACE_SUNKEN
	style.set_corner_radius_all(8)
	style.content_margin_left = UiStyle2D.SP_SM
	style.content_margin_right = UiStyle2D.SP_SM
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	var border := tone_color
	border.a = 0.45 if tone != "neutral" else 1.0
	style.border_color = border if tone != "neutral" else UiStyle2D.HAIRLINE
	pill.add_theme_stylebox_override("panel", style)

# ===========================================================================
# Fond de carte illustré
# ===========================================================================

## Vrai si la carte affiche un fond illustré (mode simple, hors 3D).
func _is_illustrated(map_data: Dictionary) -> bool:
	if map_data.is_empty():
		return false
	if MapData.has_method("is_illustrated_simple"):
		return bool(MapData.is_illustrated_simple(map_data))
	return str(map_data.get("groundMode", "")).strip_edges().to_lower() == "illustrated"

func _background_path(map_data: Dictionary) -> String:
	if MapData.has_method("get_simple_background_path"):
		return str(MapData.get_simple_background_path(map_data)).strip_edges()
	return str(map_data.get("backgroundImage", "")).strip_edges()

## Pixels de l'image par case : `cellPixels`, sinon `grid.size`, sinon 70.
func cell_pixels(map_data: Dictionary = {}) -> int:
	var source := map_data if not map_data.is_empty() else _map_ref
	if MapData.has_method("get_simple_cell_pixels") and not source.is_empty():
		return int(MapData.get_simple_cell_pixels(source))
	var grid: Dictionary = source.get("grid", {}) if source.get("grid") is Dictionary else {}
	return int(grid.get("size", DEFAULT_CELL_PIXELS))

## État lisible du fond, affiché dans la section Réglages.
func background_status_text() -> String:
	var map_data := _map_ref
	if not _is_illustrated(map_data):
		return "Aucun fond — carte en tuiles"
	var path := _background_path(map_data)
	if path.is_empty():
		return "Fond illustré prêt — importez une image (PNG/JPG)"
	var pixels := MapData.get_image_pixel_size(path) if MapData.has_method("get_image_pixel_size") else Vector2i.ZERO
	var cells := "%d×%d cases" % [int(map_data.get("width", 0)), int(map_data.get("height", 0))]
	var per_case := cell_pixels(map_data)
	if pixels != Vector2i.ZERO:
		return "Fond : %s (%d×%d px · %s · %d px/case)" % [
			path.get_file(), pixels.x, pixels.y, cells, per_case]
	return "Fond : %s (%s · %d px/case)" % [path.get_file(), cells, per_case]

func background_configured() -> bool:
	return _is_illustrated(_map_ref) and not _background_path(_map_ref).is_empty()

func background_cell_pixels() -> int:
	return int(%SpinCellPixels.value)

func show_grid() -> bool:
	return %ChkShowGrid.button_pressed

## Met en avant la section Fond (ouverture depuis le Hub « Carte illustrée »).
func focus_background() -> void:
	if has_node("%BtnBgImport"):
		%BtnBgImport.grab_focus()
	if has_node("%LblBgStatus"):
		%LblBgStatus.add_theme_color_override("font_color", UiStyle2D.GOLD_LIGHT)

# ===========================================================================
# Dialogue « Comment générer un fond ? »
# ===========================================================================

## Ouvre l'aide « comment générer un fond avec une IA externe ».
func open_prompt_dialog() -> void:
	var dialog := _ensure_prompt_dialog()
	refresh_prompt()
	if _prompt_status:
		_prompt_status.text = PROMPT_STATUS_IDLE
	var available := Vector2(1280.0, 800.0)
	var viewport := get_viewport()
	if viewport != null:
		available = viewport.get_visible_rect().size
	var dialog_size := prompt_dialog_size(available)
	dialog.popup_centered(dialog_size)
	# Clamp : la barre de titre ne doit jamais passer sous le header de l'éditeur.
	dialog.position = prompt_dialog_position(available, dialog_size)

## Taille du dialogue bornée à l'écran : min(760, largeur-80) × min(620, hauteur-200).
func prompt_dialog_size(available: Vector2) -> Vector2i:
	var width := mini(760, maxi(420, int(available.x) - 80))
	var height := mini(620, maxi(320, int(available.y) - 200))
	return Vector2i(width, height)

## Position centrée puis clampée : haut (barre de titre incluse) ≥ 72 px,
## bas ≤ hauteur-24, gauche ≥ 24 px, droite ≤ largeur-24.
func prompt_dialog_position(available: Vector2, dialog_size: Vector2i) -> Vector2i:
	var vp := Vector2i(int(available.x), int(available.y))
	var centered := Vector2i((vp.x - dialog_size.x) / 2, (vp.y - dialog_size.y) / 2)
	var min_x := 24
	var min_y := 72
	var max_x := maxi(min_x, vp.x - dialog_size.x - 24)
	var max_y := maxi(min_y, vp.y - dialog_size.y - 24)
	return Vector2i(clampi(centered.x, min_x, max_x), clampi(centered.y, min_y, max_y))

## Fond assombri derrière le dialogue (lisibilité) : ColorRect plein cadre
## ajouté DANS la scène de l'éditeur (au-dessus de son contenu, sous les
## sous-fenêtres intégrées), avec blocage des clics.
func _show_prompt_dim() -> void:
	if not is_inside_tree():
		return
	if _prompt_dim != null and is_instance_valid(_prompt_dim):
		_prompt_dim.visible = true
		return
	var host := _editor_root()
	if host == null:
		return
	_prompt_dim = ColorRect.new()
	_prompt_dim.name = "PromptDim"
	_prompt_dim.color = Color(0.04, 0.03, 0.02, 0.55)
	_prompt_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(_prompt_dim)
	_prompt_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

## Racine de l'éditeur (dernier Control avant la fenêtre) : c'est là que le
## voile doit être posé pour assombrir tout l'éditeur.
func _editor_root() -> Control:
	var node: Node = self
	var last: Control = null
	while node != null:
		if node is Control:
			last = node as Control
		var parent := node.get_parent()
		if parent == null or not (parent is Control):
			break
		node = parent
	return last

func _hide_prompt_dim() -> void:
	if _prompt_dim != null and is_instance_valid(_prompt_dim):
		_prompt_dim.visible = false

func _exit_tree() -> void:
	_hide_prompt_dim()
	if _prompt_dim != null and is_instance_valid(_prompt_dim):
		_prompt_dim.queue_free()
		_prompt_dim = null

## Prompt IA proposé : le prompt du preset sélectionné, sinon le prompt libre
## recomposé depuis le titre, le roster et le style saisi.
func build_prompt() -> String:
	var preset_id := selected_preset_id()
	if not preset_id.is_empty():
		var preset_prompt := PresetsScript.prompt_text(preset_id)
		if not preset_prompt.is_empty():
			return preset_prompt
	var title := str(_map_ref.get("title", "")).strip_edges()
	if title.is_empty():
		title = "scène de jeu de rôle"
	var roster := str(_map_ref.get("roster", "general"))
	var universe := "enquête contemporaine" if roster == "investigation" else "fantasy médiévale"
	var style := DEFAULT_STYLE
	if _style_edit != null and not _style_edit.text.strip_edges().is_empty():
		style = _style_edit.text.strip_edges()
	return "\n".join([
		"Carte de jeu de rôle de haute qualité, vue du dessus légèrement plongeante (3/4), %s." % style,
		"Sujet : « %s » — %s." % [title, universe],
		"Éclairage doux et homogène, composition remplissant tout le cadre, bords cohérents.",
		"Aucun texte, aucune étiquette, aucune grille, aucun personnage, aucune interface, aucune ombre portée.",
	])

## Texte actuellement affiché dans la zone de prompt (généré si absente).
func prompt_text() -> String:
	if _prompt_edit != null:
		return _prompt_edit.text
	return build_prompt()

## Recharge la zone de prompt (changement de carte ou de style).
func refresh_prompt() -> void:
	if _prompt_edit != null:
		_prompt_edit.text = build_prompt()

## Copie le prompt dans le presse-papiers et renvoie le texte copié.
func copy_prompt() -> String:
	var text := prompt_text()
	if text.strip_edges().is_empty():
		return ""
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(text)
	if _prompt_status != null:
		_prompt_status.text = "Prompt copié dans le presse-papiers."
	return text

func _ensure_prompt_dialog() -> AcceptDialog:
	if _prompt_dialog != null:
		return _prompt_dialog
	_prompt_dialog = AcceptDialog.new()
	_prompt_dialog.title = "Générer un fond de carte avec une IA"
	_prompt_dialog.ok_button_text = "Fermer"
	_prompt_dialog.min_size = Vector2i(420, 320)
	# Titre lisible (Cinzel, or) : le thème Window reste commun au jeu.
	_prompt_dialog.add_theme_font_override("title_font", UiStyle2D.font_cinzel(600.0))
	_prompt_dialog.add_theme_font_size_override("title_font_size", 18)
	_prompt_dialog.add_theme_color_override("title_color", UiStyle2D.TEXT)
	_prompt_dialog.add_theme_constant_override("title_height", 44)
	# AcceptDialog étire son unique enfant Control : un seul VBox racine !
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prompt_dialog.add_child(root)

	# Zone scrollable : les libellés autowrap ne font pas grandir la fenêtre,
	# et le footer (Copier + feedback) reste toujours visible.
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 200)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)

	var intro := Label.new()
	intro.text = ("Le jeu n'appelle aucune IA : générez l'image dans l'outil de votre choix "
		+ "(ChatGPT, Midjourney, Stable Diffusion…), puis importez-la avec « Importer un fond… ».")
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.theme_type_variation = &"CaptionLabel"
	box.add_child(intro)

	var style_box := UiStyle2D.section(box, "Style / ambiance", "Prompt IA")
	_style_edit = LineEdit.new()
	_style_edit.text = DEFAULT_STYLE
	_style_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_edit.text_changed.connect(func(_t): refresh_prompt())
	style_box.add_child(_style_edit)

	var prompt_box := UiStyle2D.section(box, "Prompt prêt à copier", "Étape 1")
	_prompt_edit = TextEdit.new()
	_prompt_edit.custom_minimum_size = Vector2(0, 150)
	_prompt_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prompt_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	prompt_box.add_child(_prompt_edit)

	var advice_box := UiStyle2D.section(box, "Recommandations", "Étape 2")
	var advice := Label.new()
	advice.text = "\n".join([
		"• Résolution ≥ 1024 px de large (idéalement 1536–2048 px).",
		"• Vue du dessus ou 3/4 plongeante, orthographique, un seul point de vue.",
		"• Aucun texte, aucune UI, aucune grille, aucune boussole incrustés.",
		"• Lumière homogène, sans ombre portée de personnage.",
		"• Bords cohérents, composition plein cadre (ratios 4:3 ou 16:9).",
		"• Murs et contours lisibles ; zones d'intérêt dégagées pour tracer les lieux.",
	])
	advice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	advice.theme_type_variation = &"CaptionLabel"
	advice_box.add_child(advice)

	# Footer toujours visible, hors zone scrollable.
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	root.add_child(footer)
	var copy_btn := Button.new()
	copy_btn.text = "Copier le prompt"
	copy_btn.theme_type_variation = &"AccentButton"
	copy_btn.custom_minimum_size = Vector2(0, 34)
	UiStyle2D.apply_icon(copy_btn, "copy")
	copy_btn.pressed.connect(func(): copy_prompt())
	footer.add_child(copy_btn)
	_prompt_status = Label.new()
	_prompt_status.text = PROMPT_STATUS_IDLE
	_prompt_status.theme_type_variation = &"CaptionLabel"
	_prompt_status.add_theme_color_override("font_color", UiStyle2D.SUCCESS)
	_prompt_status.clip_text = true
	_prompt_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_prompt_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prompt_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	footer.add_child(_prompt_status)

	add_child(_prompt_dialog)
	UiStyle2D.style_dialog(_prompt_dialog)
	_prompt_dialog.about_to_popup.connect(_show_prompt_dim)
	_prompt_dialog.visibility_changed.connect(_on_prompt_visibility_changed)
	refresh_prompt()
	return _prompt_dialog

## Le voile suit la visibilité réelle du dialogue (Godot 4 n'a pas `popup_hide`).
func _on_prompt_visibility_changed() -> void:
	if _prompt_dialog != null and _prompt_dialog.visible:
		_show_prompt_dim()
	else:
		_hide_prompt_dim()

func grid_size() -> Vector2i:
	return Vector2i(int(%SpinWidth.value), int(%SpinHeight.value))

func fog_enabled() -> bool:
	return %ChkFog.button_pressed

func measure_values() -> Dictionary:
	return {
		"perCell": float(%SpinMeasure.value),
		"unit": %EditUnit.text.strip_edges() if not %EditUnit.text.strip_edges().is_empty() else "m",
	}
