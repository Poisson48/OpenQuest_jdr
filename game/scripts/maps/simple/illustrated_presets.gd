extends RefCounted
class_name IllustratedPresets

## Catalogue de presets de fonds illustrés (mode « Illustré »).
##
## Un preset est double-face :
##   - `prompt`  : bloc copiable pour un générateur d'images IA (anglais) ;
##   - `brief`   : fiche exportable pour un graphiste humain (français).
## Les deux visent la même intention visuelle. Données dans
## `game/data/illustrated_presets.json` — tolérantes : fichier absent ou
## invalide → catalogue vide, jamais de crash (le dialogue d'aide affiche
## alors un prompt générique).

const PRESETS_PATH := "res://data/illustrated_presets.json"
const FALLBACK_NEGATIVE := "text, letters, watermark, grid, UI, frame, blurry"

static var _cache: Array = []
static var _loaded := false

## Tous les presets (ordre du fichier).
static func all() -> Array:
	_load()
	return _cache.duplicate(true)

static func count() -> int:
	_load()
	return _cache.size()

## Preset par id, ou {} si inconnu.
static func get_preset(preset_id: String) -> Dictionary:
	_load()
	for preset_variant in _cache:
		var preset: Dictionary = preset_variant
		if str(preset.get("id", "")) == preset_id:
			return preset
	return {}

## Ids + labels, pour un sélecteur d'UI : [{id, label, icon}].
static func menu_items() -> Array:
	_load()
	var out: Array = []
	for preset_variant in _cache:
		var preset: Dictionary = preset_variant
		out.append({
			"id": str(preset.get("id", "")),
			"label": str(preset.get("label", preset.get("id", "?"))),
			"icon": str(preset.get("icon", "image")),
		})
	return out

## Bloc « prompt IA » prêt à copier : le prompt, une ligne négative incluse.
static func prompt_text(preset_id: String) -> String:
	var preset := get_preset(preset_id)
	if preset.is_empty():
		return ""
	var prompt := str(preset.get("prompt", "")).strip_edges()
	var negative := str(preset.get("negative", FALLBACK_NEGATIVE)).strip_edges()
	if prompt.is_empty():
		return ""
	if negative.is_empty():
		return prompt
	return "%s\n\nNegative prompt: %s" % [prompt, negative]

## Brief graphiste formaté en Markdown, prêt à exporter vers un artiste.
static func brief_markdown(preset_id: String) -> String:
	var preset := get_preset(preset_id)
	if preset.is_empty():
		return ""
	var brief: Dictionary = preset.get("brief", {}) if preset.get("brief", {}) is Dictionary else {}
	var lines: Array = []
	lines.append("# Brief artistique — %s" % str(preset.get("label", preset_id)))
	lines.append("")
	lines.append("> Destinataire : graphiste / artiste. Objectif : produire une image")
	lines.append("> de fond de carte jouable pour le jeu **OpenQuest JDR**.")
	lines.append("")
	lines.append("## Intention de jeu")
	lines.append(str(brief.get("intent", "")).strip_edges())
	lines.append("")
	lines.append("## Cadrage")
	lines.append(str(brief.get("viewpoint", "")).strip_edges())
	lines.append("")
	lines.append("## Style")
	lines.append(str(brief.get("style", "")).strip_edges())
	lines.append("")
	lines.append("## Palette")
	lines.append(str(brief.get("palette", "")).strip_edges())
	lines.append("")
	lines.append("## Livrables")
	lines.append(str(brief.get("deliverables", "")).strip_edges())
	lines.append("")
	var resolution := str(preset.get("resolutionHint", "")).strip_edges()
	if not resolution.is_empty():
		lines.append("- Résolution recommandée : %s" % resolution)
	var cells := str(preset.get("cellsHint", "")).strip_edges()
	if not cells.is_empty():
		lines.append("- Échelle visée : %s" % cells)
	var forbidden: Array = preset.get("forbidden", []) if preset.get("forbidden", []) is Array else []
	if not forbidden.is_empty():
		lines.append("- À éviter absolument : %s" % ", ".join(PackedStringArray(forbidden)))
	lines.append("")
	lines.append("## Droits")
	lines.append(str(brief.get("rights", "")).strip_edges())
	lines.append("")
	lines.append("## Prompt de référence (si génération par IA)")
	lines.append("```")
	lines.append(prompt_text(preset_id))
	lines.append("```")
	lines.append("")
	return "\n".join(lines)

## Recharge le catalogue (tests / relecture après édition du JSON).
static func reload() -> void:
	_cache = []
	_loaded = false
	_load()

static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	_cache = []
	if not FileAccess.file_exists(PRESETS_PATH):
		push_warning("IllustratedPresets : catalogue absent (%s)." % PRESETS_PATH)
		return
	var text := FileAccess.get_file_as_string(PRESETS_PATH)
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_warning("IllustratedPresets : JSON invalide dans %s." % PRESETS_PATH)
		return
	var presets = (parsed as Dictionary).get("presets", [])
	if not (presets is Array):
		return
	for preset_variant in presets:
		if not (preset_variant is Dictionary):
			continue
		var preset: Dictionary = preset_variant
		if str(preset.get("id", "")).is_empty():
			continue
		_cache.append(preset)
