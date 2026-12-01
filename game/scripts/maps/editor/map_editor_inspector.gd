extends VBoxContainer
class_name MapEditorInspector

const DocumentScript := preload("res://scripts/maps/editor/map_edit_document.gd")
const MapVisionScript := preload("res://scripts/maps/map_vision.gd")
const MapEffectPresetsScript := preload("res://scripts/maps/map_effect_presets.gd")
const MapAssetLibraryScript := preload("res://scripts/maps/map_asset_library.gd")
## Interaction des lieux (cartes 2D simples illustrées). Preload plutôt que
## `class_name` : évite toute dépendance à l'ordre de scan du projet.
const MapInteractionScript := preload("res://scripts/maps/map_interaction.gd")

## Inspecteur de l'élément (ou du lot) sélectionné : identité, transformation,
## effets visuels, propriétés spécifiques au type et liens sortants/entrants.
##
## Équivalent du couple caseConfigPanel + visualEffectPanel de Meownopoly.
##
## Refonte visuelle (charte docs/UI_2D_CHARTE.md §5) : en-tête typé + bouton de
## désélection, cartes de section, champs alignés, empty state. Toute la logique
## d'édition/undo reste inchangée : seules la structure et le style changent.

signal focus_requested(element_id: String)
signal unlink_requested(source_id: String, target_id: String)
signal link_mode_requested(source_id: String)
signal child_map_requested(area_id: String)
signal open_map_requested(map_id: String)

## Kind du document → icône Lucide (aucun emoji dans le chrome).
const KIND_LUCIDE := {
	"token": "user-round",
	"marker": "map-pin",
	"effect": "zap",
	"zone": "circle",
	"platform": "layers",
	"overlay": "image",
	"wall": "brick-wall",
	"note": "sticky-note",
	"light": "lightbulb",
	"link": "link-2",
	"area": "house",
	"prop": "image",
}

const LABEL_WIDTH := 84

var doc = null
var _suppress: bool = false
## Conteneur courant : le contenu de la carte de section en cours.
var _body: Container

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

func set_document(p_doc) -> void:
	doc = p_doc
	rebuild()

func rebuild() -> void:
	for child in get_children():
		child.queue_free()
	_body = self
	if doc == null:
		_add_placeholder("Le document de la carte n'est pas encore chargé.")
		return
	var selected: Array = doc.selection()
	if selected.is_empty():
		_add_placeholder("Cliquez un élément sur la carte, ou glissez dans le vide pour un rectangle de sélection.")
		return
	if selected.size() > 1:
		_build_multi(selected)
		return
	_build_single(doc.get_element(str(selected[0])))

# ===========================================================================
# Building blocks (cartes de section, en-tête, champs)
# ===========================================================================

## Carte de section : eyebrow (optionnel), titre Cinzel et pastille de résumé
## (optionnelle). Le contenu suivant est ajouté dans la carte courante.
func _section(title: String, eyebrow: String = "", pill_text: String = "", pill_tone: String = "neutral") -> void:
	var card := UiStyle2D.card(self)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", UiStyle2D.SP_SM)
	card.add_child(body)
	if not eyebrow.is_empty():
		var eyebrow_label := Label.new()
		eyebrow_label.theme_type_variation = &"EyebrowLabel"
		eyebrow_label.text = eyebrow.to_upper()
		body.add_child(eyebrow_label)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", UiStyle2D.SP_SM)
	body.add_child(head)
	var heading := Label.new()
	heading.theme_type_variation = &"HeadingLabel"
	heading.text = title
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.add_child(heading)
	if not pill_text.is_empty():
		head.add_child(UiStyle2D.status_pill(pill_text, pill_tone))
	_body = body

## En-tête d'élément : icône du type, eyebrow du type, libellé, désélection.
func _build_header(elem: Dictionary, kind: String) -> void:
	var card := UiStyle2D.card(self)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UiStyle2D.SP_MD)
	card.add_child(row)
	row.add_child(UiStyle2D.icon_rect(_kind_icon(kind), 24, UiStyle2D.GOLD_LIGHT))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var eyebrow := Label.new()
	eyebrow.theme_type_variation = &"EyebrowLabel"
	eyebrow.text = str(DocumentScript.KIND_LABELS.get(kind, kind)).to_upper()
	col.add_child(eyebrow)
	var title := Label.new()
	title.theme_type_variation = &"HeadingLabel"
	var label_text := str(elem.get("label", "")).strip_edges()
	title.text = label_text if not label_text.is_empty() else str(DocumentScript.KIND_LABELS.get(kind, kind))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(title)
	var close := UiStyle2D.icon_button("x", "Désélectionner", "Échap")
	close.pressed.connect(func():
		if doc != null:
			doc.clear_selection()
	)
	row.add_child(close)

func _build_multi_header(count: int) -> void:
	var card := UiStyle2D.card(self)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UiStyle2D.SP_MD)
	card.add_child(row)
	row.add_child(UiStyle2D.icon_rect("layers", 24, UiStyle2D.GOLD_LIGHT))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var eyebrow := Label.new()
	eyebrow.theme_type_variation = &"EyebrowLabel"
	eyebrow.text = "SÉLECTION MULTIPLE"
	col.add_child(eyebrow)
	var title := Label.new()
	title.theme_type_variation = &"HeadingLabel"
	title.text = "%d éléments" % count
	col.add_child(title)
	var close := UiStyle2D.icon_button("x", "Désélectionner", "Échap")
	close.pressed.connect(func():
		if doc != null:
			doc.clear_selection()
	)
	row.add_child(close)

func _kind_icon(kind: String) -> String:
	return str(KIND_LUCIDE.get(kind, "square"))

## Rangée libellé (FieldLabel aligné à droite) + contrôle extensible.
func _field(label_text: String, control: Control) -> HBoxContainer:
	var row := UiStyle2D.field_row(label_text, control, LABEL_WIDTH)
	_body.add_child(row)
	return row

## Rangée libellé + OptionButton (metadata conservées : c'est le contrat des tests).
func _option_field(label_text: String, option: OptionButton) -> OptionButton:
	# La largeur du dock est contrainte (charte §5 : 340 px) : la liste
	# déroulante ne doit pas imposer la largeur de son item le plus long.
	option.fit_to_longest_item = false
	option.clip_text = true
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_field(label_text, option)
	return option

func _option_add(option: OptionButton, text: String, metadata: String, icon_name: String = "") -> void:
	var index := option.item_count
	option.add_item(text, index)
	option.set_item_metadata(index, metadata)
	if not icon_name.is_empty():
		option.set_item_icon(index, UiStyle2D.icon(icon_name))

# ===========================================================================
# Construction
# ===========================================================================

func _build_single(elem: Dictionary) -> void:
	if elem.is_empty():
		return
	var kind := str(elem.get("kind", ""))
	_build_header(elem, kind)

	_section("Identité", "Propriétés")
	_line_edit("Nom", str(elem.get("label", "")), func(text): _apply({"label": text}, "Renommage"))

	_section("Position & taille", "Transformation")
	var pos_row := _row()
	_spin(pos_row, "X", -999.0, 999.0, float(elem.get("x", 0.0)), 0.25,
		func(v): _apply({"x": v}, "Position"))
	_spin(pos_row, "Y", -999.0, 999.0, float(elem.get("y", 0.0)), 0.25,
		func(v): _apply({"y": v}, "Position"))
	var size_row := _row()
	_spin(size_row, "Largeur", 0.25, 64.0, float(elem.get("w", 1.0)), 0.25,
		func(v): _apply({"w": v}, "Taille"))
	_spin(size_row, "Hauteur", 0.25, 64.0, float(elem.get("h", 1.0)), 0.25,
		func(v): _apply({"h": v}, "Taille"))

	var display: Dictionary = elem.get("display", {}) if elem.get("display") is Dictionary else {}
	_section("Apparence", "Transformation")
	var fx_row := _row()
	_spin(fx_row, "Rotation °", -180.0, 180.0, float(display.get("rotation", 0.0)), 5.0,
		func(v): _apply({"display": {"rotation": v}}, "Rotation"))
	_spin(fx_row, "Opacité", 0.0, 1.0, float(display.get("opacity", 1.0)), 0.05,
		func(v): _apply({"display": {"opacity": v}}, "Opacité"))
	var fx_row2 := _row()
	_spin(fx_row2, "Échelle", 0.25, 4.0, float(display.get("scale", 1.0)), 0.05,
		func(v): _apply({"display": {"scale": v}}, "Échelle"))
	_spin(fx_row2, "Luminosité", -1.0, 1.0, float(display.get("brightness", 0.0)), 0.05,
		func(v): _apply({"display": {"brightness": v}}, "Luminosité"))
	var mirror_row := _row()
	_check(mirror_row, "Miroir ↔", bool(display.get("mirrorH", false)),
		func(on): _apply({"display": {"mirrorH": on}}, "Miroir"))
	_check(mirror_row, "Miroir ↕", bool(display.get("mirrorV", false)),
		func(on): _apply({"display": {"mirrorV": on}}, "Miroir"))
	_color_field("Teinte", str(display.get("tint", "")),
		func(hex): _apply({"display": {"tint": hex}}, "Teinte"))

	_build_kind_fields(elem, kind)

	_section("Organisation", "Calques")
	_layer_selector(int(elem.get("layer", 3)))
	var flags_row := _row()
	_check(flags_row, "Verrouillé", bool(elem.get("locked", false)),
		func(on): _apply({"locked": on}, "Verrou"))
	_check(flags_row, "Masqué", bool(elem.get("hidden", false)),
		func(on): _apply({"hidden": on}, "Visibilité"))
	if not str(elem.get("group", "")).is_empty():
		_add_note("Membre d'un groupe (Ctrl+Maj+G pour dégrouper)")

	_section("Notes MJ")
	_multiline("", str(elem.get("notes", "")),
		func(text): _apply({"notes": text}, "Notes"))

	_build_links(elem)

func _build_multi(selected: Array) -> void:
	_build_multi_header(selected.size())
	var kinds: Dictionary = {}
	for id in selected:
		kinds[str(doc.get_element(str(id)).get("kind", "?"))] = true

	_section("Sélection", "Propriétés", "%d élément(s)" % selected.size(), "neutral")
	_add_note("Types : %s" % ", ".join(kinds.keys()))

	_section("Appliquer à toute la sélection", "Transformation")
	var fx_row := _row()
	_spin(fx_row, "Rotation °", -180.0, 180.0, 0.0, 5.0,
		func(v): _apply({"display": {"rotation": v}}, "Rotation"))
	_spin(fx_row, "Opacité", 0.0, 1.0, 1.0, 0.05,
		func(v): _apply({"display": {"opacity": v}}, "Opacité"))
	_color_field("Teinte", "", func(hex): _apply({"display": {"tint": hex}}, "Teinte"))
	_layer_selector(int(doc.get_element(str(selected[0])).get("layer", 3)))
	var flags_row := _row()
	_check(flags_row, "Verrouillé", false, func(on): _apply({"locked": on}, "Verrou"))
	_check(flags_row, "Masqué", false, func(on): _apply({"hidden": on}, "Visibilité"))

	_section("Éléments", "Sélection")
	for id_variant in selected:
		var id := str(id_variant)
		var elem: Dictionary = doc.get_element(id)
		var row := _row()
		row.add_child(UiStyle2D.icon_rect(_kind_icon(str(elem.get("kind", ""))), 16, UiStyle2D.TEXT_MUTED))
		var btn := Button.new()
		btn.text = str(elem.get("label", id))
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.clip_text = true
		btn.theme_type_variation = &"GhostButton"
		btn.tooltip_text = "Recadrer sur cet élément"
		btn.pressed.connect(func(): focus_requested.emit(id))
		row.add_child(btn)

func _build_kind_fields(elem: Dictionary, kind: String) -> void:
	if kind == DocumentScript.KIND_TOKEN:
		_section("Token", "Contenu")
		_token_kind_selector(str(elem.get("tokenKind", "member")))
		_line_edit("Rôle / classe", str(elem.get("role", "")),
			func(text): _apply({"role": text}, "Rôle"))
		_portrait_field(str(elem.get("image", "")))
		var size_row := _row()
		_spin(size_row, "Vision (cases)", 0.0, 40.0, float(elem.get("visionRadius", MapVisionScript.DEFAULT_VISION_RADIUS)), 0.5,
			func(v): _apply({"visionRadius": v}, "Vision"))
		_check(size_row, "Porte la vue", bool(elem.get("providesVision", true)),
			func(on): _apply({"providesVision": on}, "Vision"))
		_color_field("Couleur", str(elem.get("color", "#e8c547")),
			func(hex): _apply({"color": hex}, "Couleur"))
		_line_edit("Emoji", str(elem.get("emoji", "")),
			func(text): _apply({"emoji": text}, "Emoji"))
		_line_edit("Identifiant membre", str(elem.get("memberId", "")),
			func(text): _apply({"memberId": text}, "Membre"))
		var gm_row := _row()
		_check(gm_row, "Caché aux joueurs", bool(elem.get("gmOnly", false)),
			func(on): _apply({"gmOnly": on}, "Visibilité joueurs"))
		_add_note("Le sprite pixel vient du rôle + du nom ; « image » vide laisse le chibi du manifeste s'afficher.")
	elif kind == DocumentScript.KIND_MARKER:
		_section("Marqueur", "Contenu")
		_marker_selector(str(elem.get("markerType", "npc")))
	elif kind == DocumentScript.KIND_EFFECT:
		_section("Effet", "Contenu")
		_preset_selector(str(elem.get("preset", "fire")))
		var row := _row()
		_spin(row, "Rayon", 0.25, 8.0, float(elem.get("radius", 1.0)), 0.25,
			func(v): _apply({"radius": v, "w": v * 2.0, "h": v * 2.0}, "Rayon"))
		_check(row, "Actif", bool(elem.get("triggered", false)),
			func(on): _apply({"triggered": on}, "Déclenchement"))
	elif kind == DocumentScript.KIND_ZONE:
		_section("Zone", "Contenu")
		_shape_selector(str(elem.get("shape", "circle")))
		_spin(_row(), "Rayon", 0.25, 12.0, float(elem.get("radius", 1.5)), 0.25,
			func(v): _apply({"radius": v, "w": v * 2.0, "h": v * 2.0}, "Rayon"))
		_color_field("Couleur", str(elem.get("color", "#c9a227")),
			func(hex): _apply({"color": hex}, "Couleur"))
	elif kind == DocumentScript.KIND_PLATFORM:
		_section("Plateforme", "Contenu")
		var row := _row()
		_spin(row, "Élévation", 0.1, 6.0, float(elem.get("elevation", 1.0)), 0.1,
			func(v): _apply({"elevation": v}, "Élévation"))
		_spin(row, "Opacité", 0.05, 1.0, float(elem.get("opacity", 0.38)), 0.05,
			func(v): _apply({"opacity": v}, "Opacité"))
		_color_field("Teinte", str(elem.get("tint", "#8a7a60")),
			func(hex): _apply({"tint": hex}, "Teinte"))
	elif kind == DocumentScript.KIND_OVERLAY:
		_section("Calque image", "Contenu")
		_add_note(str(elem.get("image", "")).get_file())
		var row := _row()
		_spin(row, "Élévation", 0.0, 6.0, float(elem.get("elevation", 0.18)), 0.02,
			func(v): _apply({"elevation": v}, "Élévation"))
		_spin(row, "Opacité", 0.05, 1.0, float(elem.get("opacity", 0.92)), 0.05,
			func(v): _apply({"opacity": v}, "Opacité"))
	elif kind == DocumentScript.KIND_WALL:
		_section("Mur", "Contenu")
		var row := _row()
		_spin(row, "Hauteur", 0.2, 6.0, float(elem.get("height", 1.4)), 0.1,
			func(v): _apply({"height": v}, "Hauteur"))
		_spin(row, "Épaisseur", 0.05, 2.0, float(elem.get("h", 0.25)), 0.05,
			func(v): _apply({"h": v}, "Épaisseur"))
		_color_field("Couleur", str(elem.get("color", "#4a423a")),
			func(hex): _apply({"color": hex}, "Couleur"))
		var sight_row := _row()
		_check(sight_row, "Bloque la vue", bool(elem.get("blocksSight", true)),
			func(on): _apply({"blocksSight": on}, "Occlusion"))
		_check(sight_row, "Porte", bool(elem.get("isDoor", false)),
			func(on): _apply({"isDoor": on}, "Porte"))
		if bool(elem.get("isDoor", false)):
			_check(_row(), "Ouverte au départ", bool(elem.get("open", false)),
				func(on): _apply({"open": on}, "Porte"))
			_add_note("Une porte ouverte ne bloque plus la ligne de vue. En session, le MJ l'ouvre et le brouillard se recalcule.")
	elif kind == DocumentScript.KIND_LIGHT:
		_section("Lumière", "Contenu")
		var row := _row()
		_spin(row, "Rayon", 0.5, 24.0, float(elem.get("radius", 3.0)), 0.5,
			func(v):
				_apply({"radius": v}, "Rayon")
				_stamp_light_selection()
		)
		_spin(row, "Intensité", 0.1, 6.0, float(elem.get("energy", 1.6)), 0.1,
			func(v): _apply({"energy": v}, "Intensité"))
		_color_field("Couleur", str(elem.get("color", "#ffb35c")),
			func(hex): _apply({"color": hex}, "Couleur"))
		var flags := _row()
		_check(flags, "Vacille", bool(elem.get("flicker", true)),
			func(on): _apply({"flicker": on}, "Vacillement"))
		_check(flags, "Ombres", bool(elem.get("shadows", false)),
			func(on): _apply({"shadows": on}, "Ombres"))
		_add_note("En mode nuit, le rayon révèle le jour (comme le brouillard révèle la carte).")
	elif kind == DocumentScript.KIND_NOTE:
		_section("Note MJ", "Contenu")
		_multiline("Texte", str(elem.get("text", "")),
			func(text): _apply({"text": text}, "Note"))
	elif kind == DocumentScript.KIND_PROP:
		_section("Décor", "Contenu")
		_prop_asset_preview(str(elem.get("asset", "")))
		var pose_row := _row()
		_check(pose_row, "Dressé", bool(elem.get("standing", true)),
			func(on): _apply({"standing": on, "billboard": on}, "Pose"))
		_check(pose_row, "Éclairé", bool(elem.get("lit", false)),
			func(on): _apply({"lit": on}, "Éclairage"))
		_spin(_row(), "Élévation", -2.0, 12.0, float(elem.get("elevation", 0.0)), 0.1,
			func(v): _apply({"elevation": v}, "Élévation"))
		_proportions_button(elem)
		_section("Plan rapide", "Calques")
		var plane_row := _row()
		_text_button(plane_row, "Arrière", func(): _apply({"layer": 1}, "Plan arrière"))
		_text_button(plane_row, "Médian", func(): _apply({"layer": 2}, "Plan médian"))
		_text_button(plane_row, "Avant", func(): _apply({"layer": 5}, "Plan avant"))
		_add_note("« Dressé » : pied au sol, face caméra. Alt+glisser pour dupliquer. Plan rapide = calque de profondeur.")
	elif kind == DocumentScript.KIND_AREA:
		_section("Lieu", "Contenu")
		_category_selector(str(elem.get("category", "building")))
		_line_edit("Icône", str(elem.get("icon", "")),
			func(text): _apply({"icon": text.strip_edges()}, "Icône"))
		_shape_selector(str(elem.get("shape", "rect")))
		_check(_row(), "Afficher le cartouche", bool(elem.get("showCallout", true)),
			func(on): _apply({"showCallout": on}, "Cartouche"))
		_build_interaction_section(elem)
		var offset: Dictionary = elem.get("labelOffset", {}) if elem.get("labelOffset") is Dictionary else {}
		_section("Cartouche", "Transformation")
		var offset_row := _row()
		_spin(offset_row, "Décalage X", -24.0, 24.0, float(offset.get("x", 0.0)), 0.25,
			func(v): _apply({"labelOffset": {"x": v, "y": float(offset.get("y", -2.0))}}, "Cartouche"))
		_spin(offset_row, "Décalage Y", -24.0, 24.0, float(offset.get("y", -2.0)), 0.25,
			func(v): _apply({"labelOffset": {"x": float(offset.get("x", 0.0)), "y": v}}, "Cartouche"))
		_build_child_map_section(elem)
	elif kind == DocumentScript.KIND_LINK:
		_section("Passage vers une scène", "Contenu")
		_target_map_selector(str(elem.get("targetMapId", "")))

func _build_links(elem: Dictionary) -> void:
	var id := str(elem.get("id", ""))
	var links: Dictionary = elem.get("links", {}) if elem.get("links") is Dictionary else {}
	var next_list: Array = links.get("next", [])
	var prev_list: Array = links.get("prev", [])
	_section("Liens", "Navigation", "%d" % (next_list.size() + prev_list.size()), "neutral")
	var btn_link := Button.new()
	btn_link.text = "Lier vers…"
	btn_link.theme_type_variation = &"GhostButton"
	btn_link.tooltip_text = "Puis cliquez l'élément cible sur la carte"
	UiStyle2D.apply_icon(btn_link, "link-2")
	btn_link.pressed.connect(func(): link_mode_requested.emit(id))
	_body.add_child(btn_link)
	if next_list.is_empty() and prev_list.is_empty():
		_add_note("Aucun lien. « Lier vers… » relie deux éléments de la carte.")
		return
	if not next_list.is_empty():
		_add_note("%d lien(s) sortant(s) — « Délier » retire l'arête sans supprimer les éléments." % next_list.size())
	for target_variant in next_list:
		var target_id := str(target_variant)
		_link_row(id, target_id, "→", true)
	for source_variant in prev_list:
		var source_id := str(source_variant)
		_link_row(source_id, id, "←", false)

func _link_row(source_id: String, target_id: String, arrow: String, outgoing: bool) -> void:
	var row := _row()
	var lbl := Label.new()
	lbl.text = "%s %s" % [arrow, doc.get_element(target_id if outgoing else source_id).get("label", target_id)]
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", UiStyle2D.TEXT if outgoing else UiStyle2D.TEXT_MUTED)
	lbl.clip_text = true
	row.add_child(lbl)
	var btn := Button.new()
	btn.text = "Délier"
	btn.theme_type_variation = &"GhostButton"
	btn.custom_minimum_size = Vector2(0, 30)
	btn.add_theme_font_size_override("font_size", 13)
	btn.tooltip_text = "Supprimer ce lien (les deux éléments restent)"
	UiStyle2D.apply_icon(btn, "x")
	if outgoing:
		btn.pressed.connect(func(): unlink_requested.emit(source_id, target_id))
	else:
		btn.pressed.connect(func(): unlink_requested.emit(source_id, target_id))
	row.add_child(btn)

# ===========================================================================
# Interaction des lieux (cartes 2D simples illustrées)
# ===========================================================================

## L'interaction n'est proposée que sur les cartes simples : le mode complexe
## 3D garde son inspecteur historique (pas de régression).
func _supports_area_interaction() -> bool:
	if doc == null or doc.map_data.is_empty():
		return false
	return not MapData.is_complex_map(doc.map_data)

## État d'interaction normalisé d'un lieu (clés plates → forme unique).
func _area_interaction_state(elem: Dictionary) -> Dictionary:
	return MapData.get_area_interaction(elem)

## Données d'effet éditables, copiées depuis l'état normalisé.
func _interaction_data(state: Dictionary) -> Dictionary:
	var raw = state.get("data", {})
	return (raw as Dictionary).duplicate(true) if raw is Dictionary else {}

## Section « Interaction » : Aucune / Message / Effet simple.
## Toutes les écritures passent par `_apply` avec des clés PLATES, comme le
## stockage sérialisé des lieux.
func _build_interaction_section(elem: Dictionary) -> void:
	if not _supports_area_interaction():
		return
	var state := _area_interaction_state(elem)
	var type_id := str(state.get("type", MapInteractionScript.TYPE_NONE))
	var pill := _interaction_pill(state, type_id)
	_section("Interaction", "Session", str(pill[0]), str(pill[1]))
	_add_note("Un clic sur ce lieu en session déclenche l'interaction. Facultatif : sans interaction, le lieu reste survolable (navigation éventuelle).")
	var type_option := OptionButton.new()
	_option_add(type_option, "— Aucune —", MapInteractionScript.TYPE_NONE, "minus")
	_option_add(type_option, "Message", MapInteractionScript.TYPE_MESSAGE, "message-square")
	_option_add(type_option, "Effet simple", MapInteractionScript.TYPE_EFFECT, "zap")
	for i in range(type_option.item_count):
		if str(type_option.get_item_metadata(i)) == type_id:
			type_option.select(i)
	type_option.item_selected.connect(func(index):
		var new_type := str(type_option.get_item_metadata(index))
		_apply({"interactionType": new_type}, "Interaction")
	)
	_option_field("Type", type_option)
	if type_id == MapInteractionScript.TYPE_MESSAGE:
		_build_interaction_message_fields(state)
	elif type_id == MapInteractionScript.TYPE_EFFECT:
		_build_interaction_effect_fields(state)

## Pastille de résumé de l'interaction (icône/tonalité dans l'en-tête).
func _interaction_pill(state: Dictionary, type_id: String) -> Array:
	if type_id == MapInteractionScript.TYPE_MESSAGE:
		return ["Message", "success"]
	if type_id == MapInteractionScript.TYPE_EFFECT:
		var effect_id := str(state.get("effect", MapInteractionScript.EFFECT_NONE))
		var labels := {
			MapInteractionScript.EFFECT_REVEAL_FOG: "Brouillard",
			MapInteractionScript.EFFECT_ROLL: "Dé",
			MapInteractionScript.EFFECT_SHOW_OBJECT: "Objet",
		}
		return ["Effet · %s" % str(labels.get(effect_id, "à définir")), "warning"]
	return ["Aucune", "neutral"]

func _build_interaction_message_fields(state: Dictionary) -> void:
	_multiline("Texte affiché", str(state.get("text", "")),
		func(text):
			_apply({"interactionType": MapInteractionScript.TYPE_MESSAGE, "interactionText": text}, "Interaction")
	)
	_line_edit("Orateur", str(state.get("speaker", "")),
		func(text): _apply({"interactionSpeaker": text}, "Interaction"))
	_add_note("L'orateur est optionnel ; à défaut, le nom du lieu est utilisé en session.")

func _build_interaction_effect_fields(state: Dictionary) -> void:
	var effect_option := OptionButton.new()
	_option_add(effect_option, "— Choisir —", MapInteractionScript.EFFECT_NONE, "minus")
	_option_add(effect_option, "Révéler le brouillard", MapInteractionScript.EFFECT_REVEAL_FOG, "eye")
	_option_add(effect_option, "Lancer un dé", MapInteractionScript.EFFECT_ROLL, "dice-5")
	_option_add(effect_option, "Afficher un objet", MapInteractionScript.EFFECT_SHOW_OBJECT, "package")
	var current_effect := str(state.get("effect", MapInteractionScript.EFFECT_NONE))
	for i in range(effect_option.item_count):
		if str(effect_option.get_item_metadata(i)) == current_effect:
			effect_option.select(i)
	effect_option.item_selected.connect(func(index):
		var effect_id := str(effect_option.get_item_metadata(index))
		_apply({
			"interactionType": MapInteractionScript.TYPE_EFFECT,
			"interactionEffect": effect_id,
			"interactionData": _interaction_data(state),
		}, "Interaction")
	)
	_option_field("Effet", effect_option)

	var effect_id := str(state.get("effect", MapInteractionScript.EFFECT_NONE))
	var data := _interaction_data(state)
	if effect_id == MapInteractionScript.EFFECT_REVEAL_FOG:
		_spin(_row(), "Rayon (cases)", 0.0, 20.0, float(data.get("radius", MapInteractionScript.DEFAULT_REVEAL_RADIUS)), 1.0,
			func(v):
				var new_data := _interaction_data(state)
				new_data["radius"] = int(round(v))
				_apply({
					"interactionType": MapInteractionScript.TYPE_EFFECT,
					"interactionEffect": MapInteractionScript.EFFECT_REVEAL_FOG,
					"interactionData": new_data,
				}, "Interaction")
		)
		_add_note("Révèle les cases autour du lieu au clic (appliqué par le MJ / l'hôte en session).")
	elif effect_id == MapInteractionScript.EFFECT_ROLL:
		_line_edit("Formule", str(data.get("dice", MapInteractionScript.DEFAULT_DICE)),
			func(text):
				var formula: String = str(text).strip_edges()
				if formula.is_empty():
					formula = MapInteractionScript.DEFAULT_DICE
				var new_data := _interaction_data(state)
				new_data["dice"] = formula
				_apply({
					"interactionType": MapInteractionScript.TYPE_EFFECT,
					"interactionEffect": MapInteractionScript.EFFECT_ROLL,
					"interactionData": new_data,
				}, "Interaction")
		)
		_add_note("Formules acceptées : 1d20, 2d6+1, 1d100…")
	elif effect_id == MapInteractionScript.EFFECT_SHOW_OBJECT:
		_line_edit("Nom de l'objet", str(data.get("objectLabel", "")),
			func(text):
				var new_data := _interaction_data(state)
				new_data["objectLabel"] = text
				_apply({
					"interactionType": MapInteractionScript.TYPE_EFFECT,
					"interactionEffect": MapInteractionScript.EFFECT_SHOW_OBJECT,
					"interactionData": new_data,
				}, "Interaction")
		)
		_multiline("Description de l'objet", str(data.get("objectText", "")),
			func(text):
				var new_data := _interaction_data(state)
				new_data["objectText"] = text
				_apply({
					"interactionType": MapInteractionScript.TYPE_EFFECT,
					"interactionEffect": MapInteractionScript.EFFECT_SHOW_OBJECT,
					"interactionData": new_data,
				}, "Interaction")
		)
		_object_image_field(state)

## Image de la fiche objet : liste des décors déjà importés (sinon chemin libre).
func _object_image_field(state: Dictionary) -> void:
	var data := _interaction_data(state)
	var current := str(data.get("objectImage", ""))
	var known: Array = MapAssetLibraryScript.list_assets()
	if known.is_empty():
		_line_edit("Chemin image", current,
			func(text):
				var new_data := _interaction_data(state)
				new_data["objectImage"] = text.strip_edges()
				_apply({
					"interactionType": MapInteractionScript.TYPE_EFFECT,
					"interactionEffect": MapInteractionScript.EFFECT_SHOW_OBJECT,
					"interactionData": new_data,
				}, "Interaction")
		)
		return
	var picker := OptionButton.new()
	_option_add(picker, "— Aucune —", "")
	for i in range(known.size()):
		var entry: Dictionary = known[i]
		var path := str(entry.get("path", ""))
		_option_add(picker, str(entry.get("name", path.get_file())), path)
		if path == current:
			picker.select(i + 1)
	picker.item_selected.connect(func(index):
		var new_data := _interaction_data(state)
		new_data["objectImage"] = str(picker.get_item_metadata(index))
		_apply({
			"interactionType": MapInteractionScript.TYPE_EFFECT,
			"interactionEffect": MapInteractionScript.EFFECT_SHOW_OBJECT,
			"interactionData": new_data,
		}, "Interaction")
	)
	_option_field("Image", picker)
	if not current.is_empty():
		_add_note(current.get_file())

# ===========================================================================
# Sélecteurs spécialisés
# ===========================================================================

func _layer_selector(current: int) -> void:
	var option := OptionButton.new()
	var layers: Array = doc.map_data.get("layers", [])
	for i in range(layers.size()):
		var layer_def: Dictionary = layers[i]
		_option_add(option, str(layer_def.get("name", "Calque")), str(int(layer_def.get("id", i))), "layers")
		if int(layer_def.get("id", i)) == current:
			option.select(i)
	option.item_selected.connect(func(index):
		_apply({"layer": int(option.get_item_metadata(index))}, "Calque")
	)
	_option_field("Calque", option)

func _marker_selector(current: String) -> void:
	var option := OptionButton.new()
	var types: Array = MapData.get_editor_marker_types(doc.map_data)
	for i in range(types.size()):
		var marker_id := str(types[i])
		_option_add(option, MapData.get_marker_label(marker_id), marker_id, UiStyle2D.marker_icon(marker_id))
		if marker_id == current:
			option.select(i)
	option.item_selected.connect(func(index):
		var marker_id := str(option.get_item_metadata(index))
		_apply({"markerType": marker_id, "label": MapData.get_marker_label(marker_id)}, "Type marqueur")
	)
	_option_field("Type", option)

func _token_kind_selector(current: String) -> void:
	var option := OptionButton.new()
	_option_add(option, "PNJ", "npc", "user-round")
	_option_add(option, "PJ (membre)", "member", "star")
	for i in range(option.item_count):
		if str(option.get_item_metadata(i)) == current:
			option.select(i)
	option.item_selected.connect(func(index):
		_apply({"tokenKind": str(option.get_item_metadata(index))}, "Type de token")
	)
	_option_field("Type", option)

func _preset_selector(current: String) -> void:
	var option := OptionButton.new()
	var presets: Array = MapEffectPresetsScript.PRESET_IDS
	for i in range(presets.size()):
		var preset_id := str(presets[i])
		var preset: Dictionary = MapEffectPresetsScript.get_preset(preset_id)
		_option_add(option, str(preset.get("label", preset_id)), preset_id,
			UiStyle2D.effect_icon(preset_id))
		if preset_id == current:
			option.select(i)
	option.item_selected.connect(func(index):
		_apply({"preset": str(option.get_item_metadata(index))}, "Preset")
	)
	_option_field("Preset", option)

## Aperçu de l'image du décor, avec son nom et ses dimensions réelles.
func _prop_asset_preview(asset_path: String) -> void:
	var row := _row()
	var frame := PanelContainer.new()
	frame.theme_type_variation = &"InsetPanel"
	frame.custom_minimum_size = Vector2(76, 76)
	row.add_child(frame)
	var preview := TextureRect.new()
	preview.custom_minimum_size = Vector2(64, 64)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.texture = MapAssetLibraryScript.load_thumbnail(asset_path)
	frame.add_child(preview)

	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 4)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(info)

	var name_lbl := Label.new()
	var entry: Dictionary = MapAssetLibraryScript.get_asset(asset_path)
	name_lbl.text = str(entry.get("name", asset_path.get_file()))
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.add_theme_font_size_override("font_size", 13)
	info.add_child(name_lbl)

	var pixels: Vector2i = MapAssetLibraryScript.image_size(asset_path)
	var size_lbl := Label.new()
	size_lbl.text = "%d × %d px" % [pixels.x, pixels.y] if pixels != Vector2i.ZERO else "image introuvable"
	size_lbl.theme_type_variation = &"CaptionLabel"
	info.add_child(size_lbl)

## Remet le décor à ses proportions d'origine, après un redimensionnement
## approximatif à la souris.
func _proportions_button(elem: Dictionary) -> void:
	var btn := Button.new()
	btn.text = "Rétablir les proportions"
	btn.theme_type_variation = &"GhostButton"
	btn.custom_minimum_size = Vector2(0, 30)
	btn.tooltip_text = "Recalcule la largeur depuis la hauteur et le ratio de l'image"
	UiStyle2D.apply_icon(btn, "maximize")
	btn.pressed.connect(func():
		var ratio: float = MapAssetLibraryScript.aspect_ratio(str(elem.get("asset", "")))
		var height := maxf(0.25, float(elem.get("h", 1.0)))
		_apply({"w": height * ratio, "h": height}, "Proportions")
	)
	_body.add_child(btn)

func _category_selector(current: String) -> void:
	var option := OptionButton.new()
	for i in range(MapData.AREA_CATEGORIES.size()):
		var category: Dictionary = MapData.AREA_CATEGORIES[i]
		var category_id := str(category["id"])
		_option_add(option, str(category["label"]), category_id,
			UiStyle2D.area_category_icon(category_id))
		if category_id == current:
			option.select(i)
	option.item_selected.connect(func(index):
		_apply({"category": str(option.get_item_metadata(index))}, "Catégorie")
	)
	_option_field("Catégorie", option)

## Carte enfant d'un lieu : la créer, l'ouvrir, la délier.
## C'est le cœur du travail à plusieurs échelles — le village renvoie vers la
## place du marché, qui renvoie vers l'intérieur de la taverne.
func _build_child_map_section(elem: Dictionary) -> void:
	var area_id := str(elem.get("id", ""))
	var target_id := str(elem.get("targetMapId", ""))
	var target := MapData.get_by_id(target_id) if not target_id.is_empty() else {}

	if target.is_empty():
		_section("Carte de ce lieu", "Navigation")
		_add_note("Ce lieu n'a pas encore de carte. Créez-la pour pouvoir y placer les personnages.")
		var create_btn := Button.new()
		create_btn.text = "Créer la carte de ce lieu"
		create_btn.theme_type_variation = &"AccentButton"
		UiStyle2D.apply_icon(create_btn, "map")
		create_btn.pressed.connect(func(): child_map_requested.emit(area_id))
		_body.add_child(create_btn)
		_link_existing_map_selector(area_id)
		return

	_section("Carte de ce lieu", "Navigation", "Reliée", "success")
	_add_note("Reliée à « %s » (%d × %d cases)." % [
		target.get("title", "Carte"), int(target.get("width", 0)), int(target.get("height", 0)),
	])
	var open_btn := Button.new()
	open_btn.text = "Ouvrir cette carte"
	open_btn.theme_type_variation = &"GhostButton"
	UiStyle2D.apply_icon(open_btn, "arrow-up-right")
	open_btn.pressed.connect(func(): open_map_requested.emit(target_id))
	_body.add_child(open_btn)
	var unlink_btn := Button.new()
	unlink_btn.text = "Délier (la carte est conservée)"
	unlink_btn.theme_type_variation = &"GhostButton"
	UiStyle2D.apply_icon(unlink_btn, "x")
	unlink_btn.pressed.connect(func(): _apply({"targetMapId": ""}, "Carte du lieu"))
	_body.add_child(unlink_btn)

func _link_existing_map_selector(_area_id: String) -> void:
	var option := OptionButton.new()
	_option_add(option, "— Relier une carte —", "")
	var candidates: Array = MapData.get_local_maps_for_linking(str(doc.map_data.get("roster", "general")))
	var index := 1
	for candidate_variant in candidates:
		var candidate: Dictionary = candidate_variant
		if str(candidate.get("id", "")) == str(doc.map_data.get("id", "")):
			continue
		_option_add(option, str(candidate.get("title", "Carte")), str(candidate.get("id", "")), "map")
		index += 1
	option.item_selected.connect(func(selected):
		var map_id := str(option.get_item_metadata(selected))
		if not map_id.is_empty():
			_apply({"targetMapId": map_id}, "Carte du lieu")
	)
	_option_field("Carte", option)

func _shape_selector(current: String) -> void:
	var option := OptionButton.new()
	_option_add(option, "Cercle", "circle", "circle")
	_option_add(option, "Rectangle", "rect", "square")
	_option_add(option, "Polygone", "polygon", "pentagon")
	_option_add(option, "Cône", "cone", "")
	for i in range(option.item_count):
		if str(option.get_item_metadata(i)) == current:
			option.select(i)
	option.item_selected.connect(func(index):
		_apply({"shape": str(option.get_item_metadata(index))}, "Forme")
	)
	_option_field("Forme", option)

func _target_map_selector(current: String) -> void:
	var option := OptionButton.new()
	_option_add(option, "— Aucune —", "")
	var roster := str(doc.map_data.get("roster", "general"))
	var candidates: Array = MapData.get_local_maps_for_linking(roster)
	for i in range(candidates.size()):
		var candidate: Dictionary = candidates[i]
		var candidate_id := str(candidate.get("id", ""))
		_option_add(option, str(candidate.get("title", "Carte")), candidate_id, "map")
		if candidate_id == current:
			option.select(i + 1)
	option.item_selected.connect(func(index):
		_apply({"targetMapId": str(option.get_item_metadata(index))}, "Destination")
	)
	_option_field("Destination", option)

# ===========================================================================
# Fabrique de widgets
# ===========================================================================

func _apply(mutations: Dictionary, note: String) -> void:
	if _suppress or doc == null:
		return
	doc.modify_selection(mutations, note)

func _stamp_light_selection() -> void:
	if doc == null:
		return
	for id_variant in doc.selection():
		var elem: Dictionary = doc.get_element(str(id_variant))
		if str(elem.get("kind", "")) == DocumentScript.KIND_LIGHT:
			doc.stamp_light_reveal(elem)

func _title(text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.theme_type_variation = &"HeadingLabel"
	add_child(lbl)

func _add_note(text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.theme_type_variation = &"CaptionLabel"
	_body.add_child(lbl)

## Petit libellé de champ (au-dessus d'un OptionButton, par exemple).
func _add_option_label(text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.theme_type_variation = &"FieldLabel"
	_body.add_child(lbl)

func _text_button(parent: Control, text: String, action: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 30)
	btn.add_theme_font_size_override("font_size", 13)
	btn.pressed.connect(action)
	parent.add_child(btn)
	return btn

func _add_placeholder(text: String) -> void:
	var empty_card := UiStyle2D.card(self)
	var empty := UiStyle2D.empty_state("mouse-pointer-2", "Aucune sélection", text)
	empty_card.add_child(empty)
	var shortcuts := UiStyle2D.card(self)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UiStyle2D.SP_SM)
	shortcuts.add_child(box)
	var eyebrow := Label.new()
	eyebrow.theme_type_variation = &"EyebrowLabel"
	eyebrow.text = "RACCOURCIS"
	box.add_child(eyebrow)
	_shortcut_row(box, "Ctrl+clic", "Ajouter un élément à la sélection")
	_shortcut_row(box, "Échap", "Tout désélectionner")
	_shortcut_row(box, "Suppr", "Supprimer la sélection")
	_shortcut_row(box, "Ctrl+Z", "Annuler la dernière action")

func _shortcut_row(parent: Container, keys: String, action: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UiStyle2D.SP_SM)
	parent.add_child(row)
	var key_label := UiStyle2D.kbd(keys)
	key_label.custom_minimum_size = Vector2(84, 0)
	row.add_child(key_label)
	var action_label := Label.new()
	action_label.text = action
	action_label.theme_type_variation = &"CaptionLabel"
	action_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	action_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(action_label)

func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UiStyle2D.SP_SM)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(row)
	return row

func _spin(parent: HBoxContainer, label_text: String, min_v: float, max_v: float, value: float, step: float, on_change: Callable) -> SpinBox:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(col)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.theme_type_variation = &"CaptionLabel"
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(lbl)
	var spin := SpinBox.new()
	spin.min_value = min_v
	spin.max_value = max_v
	spin.step = step
	spin.allow_greater = false
	spin.set_value_no_signal(clampf(value, min_v, max_v))
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.value_changed.connect(func(v): on_change.call(v))
	col.add_child(spin)
	return spin

func _check(parent: HBoxContainer, label_text: String, value: bool, on_change: Callable) -> CheckBox:
	var check := CheckBox.new()
	check.text = label_text
	check.set_pressed_no_signal(value)
	check.add_theme_font_size_override("font_size", 14)
	check.toggled.connect(func(on): on_change.call(on))
	parent.add_child(check)
	return check

func _line_edit(label_text: String, value: String, on_change: Callable) -> LineEdit:
	var edit := LineEdit.new()
	edit.text = value
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# On valide à la sortie du champ pour ne pas créer un delta par caractère.
	edit.text_submitted.connect(func(text): on_change.call(text))
	edit.focus_exited.connect(func(): on_change.call(edit.text))
	_field(label_text, edit)
	return edit

func _multiline(label_text: String, value: String, on_change: Callable) -> TextEdit:
	if not label_text.is_empty():
		var lbl := Label.new()
		lbl.text = label_text
		lbl.theme_type_variation = &"FieldLabel"
		_body.add_child(lbl)
	var edit := TextEdit.new()
	edit.text = value
	edit.custom_minimum_size = Vector2(0, 64)
	edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	edit.focus_exited.connect(func(): on_change.call(edit.text))
	_body.add_child(edit)
	return edit

## Avatar du token : aperçu, import depuis le disque, réutilisation des
## portraits déjà importés, retour au disque coloré par défaut.
func _portrait_field(current: String) -> void:
	var row := _row()
	var frame := PanelContainer.new()
	frame.theme_type_variation = &"InsetPanel"
	frame.custom_minimum_size = Vector2(56, 56)
	row.add_child(frame)
	var preview := TextureRect.new()
	preview.custom_minimum_size = Vector2(48, 48)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if not current.is_empty():
		preview.texture = MapData.load_token_portrait(current)
	frame.add_child(preview)

	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 4)
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(actions)

	var import_btn := Button.new()
	import_btn.text = "Importer une image…"
	import_btn.theme_type_variation = &"GhostButton"
	import_btn.custom_minimum_size = Vector2(0, 30)
	import_btn.add_theme_font_size_override("font_size", 13)
	UiStyle2D.apply_icon(import_btn, "image-plus")
	import_btn.pressed.connect(_open_portrait_dialog)
	actions.add_child(import_btn)

	var known: Array = MapData.list_token_images()
	if not known.is_empty():
		var picker := OptionButton.new()
		picker.fit_to_longest_item = false
		picker.clip_text = true
		_option_add(picker, "— Portraits importés —", "")
		for i in range(known.size()):
			_option_add(picker, str(known[i]).get_file(), str(known[i]))
			if str(known[i]) == current:
				picker.select(i + 1)
		picker.item_selected.connect(func(index):
			var path := str(picker.get_item_metadata(index))
			if not path.is_empty():
				_apply({"image": path}, "Portrait")
		)
		actions.add_child(picker)

	if not current.is_empty():
		var clear_btn := Button.new()
		clear_btn.text = "Retirer l'image"
		clear_btn.theme_type_variation = &"GhostButton"
		clear_btn.custom_minimum_size = Vector2(0, 30)
		clear_btn.add_theme_font_size_override("font_size", 13)
		UiStyle2D.apply_icon(clear_btn, "x")
		clear_btn.pressed.connect(func(): _apply({"image": ""}, "Portrait"))
		actions.add_child(clear_btn)

func _open_portrait_dialog() -> void:
	var dialog := FileDialog.new()
	dialog.title = "Portrait du token"
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray([
		"*.png ; Images PNG", "*.jpg, *.jpeg ; Images JPEG", "*.webp ; Images WebP",
	])
	dialog.file_selected.connect(func(path):
		var dest := MapData.import_token_image(path)
		if not dest.is_empty():
			_apply({"image": dest}, "Portrait")
		dialog.queue_free()
	)
	dialog.canceled.connect(func(): dialog.queue_free())
	add_child(dialog)
	UiStyle2D.style_file_dialog(dialog)
	dialog.popup_centered(Vector2i(760, 500))

func _color_field(label_text: String, value: String, on_change: Callable) -> void:
	var row := _row()
	var lbl := Label.new()
	lbl.text = label_text
	lbl.theme_type_variation = &"FieldLabel"
	lbl.custom_minimum_size = Vector2(LABEL_WIDTH, 0)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(lbl)
	var picker := ColorPickerButton.new()
	picker.custom_minimum_size = Vector2(52, 28)
	picker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	picker.edit_alpha = false
	if not value.is_empty():
		picker.color = Color.html(value)
	picker.color_changed.connect(func(color): on_change.call("#" + color.to_html(false)))
	row.add_child(picker)
	var edit := LineEdit.new()
	edit.text = value
	edit.placeholder_text = "#rrggbb"
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	edit.text_submitted.connect(func(text): on_change.call(text.strip_edges()))
	row.add_child(edit)
