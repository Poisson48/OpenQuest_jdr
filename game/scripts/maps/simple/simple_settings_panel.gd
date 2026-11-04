extends VBoxContainer

## Réglages 2D : taille de grille, brouillard, échelle, fond de carte illustré.
##
## La section « 🖼 Fond de carte (IA) » permet d'importer une illustration
## générée à l'extérieur (l'application n'appelle aucune IA), de régler la
## taille d'une case en pixels de l'image (`cellPixels` / `grid.size`) et
## d'afficher une grille discrète (`showGrid`). Le bouton « 💡 Comment générer
## un fond ? » ouvre une aide avec un prompt pré-rempli et copiable.

signal size_changed
signal fog_setting_changed
signal measure_changed
signal fog_hide_all_pressed
signal fog_reveal_all_pressed
signal background_import_requested
signal background_remove_requested
signal grid_changed
signal background_options_changed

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
		%LblBgStatus.add_theme_color_override("font_color", ThemeColors.GOLD_LIGHT)

## Ouvre l'aide « comment générer un fond avec une IA externe ».
func open_prompt_dialog() -> void:
	var dialog := _ensure_prompt_dialog()
	refresh_prompt()
	if _prompt_status:
		_prompt_status.text = PROMPT_STATUS_IDLE
	dialog.popup_centered(Vector2i(680, 620))

## Prompt IA proposé, recomposé depuis le titre, le roster et le style saisi.
func build_prompt() -> String:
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
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.custom_minimum_size = Vector2(640, 0)
	_prompt_dialog.add_child(box)

	var intro := Label.new()
	intro.text = ("Le jeu n'appelle aucune IA : générez l'image dans l'outil de votre choix "
		+ "(ChatGPT, Midjourney, Stable Diffusion…), puis importez-la avec « Importer un fond… ».")
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(intro)

	var style_lbl := Label.new()
	style_lbl.text = "Style / ambiance"
	style_lbl.add_theme_font_size_override("font_size", 11)
	style_lbl.add_theme_color_override("font_color", ThemeColors.TEXT_MUTED)
	box.add_child(style_lbl)
	_style_edit = LineEdit.new()
	_style_edit.text = DEFAULT_STYLE
	_style_edit.text_changed.connect(func(_t): refresh_prompt())
	box.add_child(_style_edit)

	var prompt_lbl := Label.new()
	prompt_lbl.text = "Prompt prêt à copier"
	prompt_lbl.add_theme_font_size_override("font_size", 11)
	prompt_lbl.add_theme_color_override("font_color", ThemeColors.TEXT_MUTED)
	box.add_child(prompt_lbl)
	_prompt_edit = TextEdit.new()
	_prompt_edit.custom_minimum_size = Vector2(0, 150)
	_prompt_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	box.add_child(_prompt_edit)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	box.add_child(actions)
	var copy_btn := Button.new()
	copy_btn.text = "Copier le prompt"
	copy_btn.pressed.connect(func(): copy_prompt())
	actions.add_child(copy_btn)
	_prompt_status = Label.new()
	_prompt_status.text = PROMPT_STATUS_IDLE
	_prompt_status.add_theme_color_override("font_color", ThemeColors.GOLD_LIGHT)
	actions.add_child(_prompt_status)

	var advice := Label.new()
	advice.text = "\n".join([
		"Recommandations pour une image exploitable :",
		"• Résolution ≥ 1024 px de large (idéalement 1536–2048 px).",
		"• Vue du dessus ou 3/4 plongeante, orthographique, un seul point de vue.",
		"• Aucun texte, aucune UI, aucune grille, aucune boussole incrustés.",
		"• Lumière homogène, sans ombre portée de personnage.",
		"• Bords cohérents, composition plein cadre (ratios 4:3 ou 16:9).",
		"• Murs et contours lisibles ; zones d'intérêt dégagées pour tracer les lieux.",
	])
	advice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	advice.add_theme_font_size_override("font_size", 11)
	advice.add_theme_color_override("font_color", ThemeColors.TEXT_MUTED)
	box.add_child(advice)

	add_child(_prompt_dialog)
	return _prompt_dialog

func grid_size() -> Vector2i:
	return Vector2i(int(%SpinWidth.value), int(%SpinHeight.value))

func fog_enabled() -> bool:
	return %ChkFog.button_pressed

func measure_values() -> Dictionary:
	return {
		"perCell": float(%SpinMeasure.value),
		"unit": %EditUnit.text.strip_edges() if not %EditUnit.text.strip_edges().is_empty() else "m",
	}
