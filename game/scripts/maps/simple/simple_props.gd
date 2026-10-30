extends RefCounted
## Chargeur + peintre de la planche de décors pixel-art (contrat §3 bis).
##
## Les cartes gardent leurs `asset` pointant vers les PNG peints : le moteur
## substitue un sprite pixel seulement quand `props_simple.json` fournit une
## correspondance (`match` sur le nom de fichier puis sur le label de carte).
## Sinon `InteractiveMap` conserve la découpe peinte historique.
##
## API publique (appelée en statique) :
##   is_available(), entries(), find_entry_for(asset, label),
##   has_sprite(asset, label), draw_prop(canvas, entry, anchor, cell_px),
##   shadow_radius(entry, cell_px), error_message()

const MANIFEST_PATH := "res://data/props_simple.json"
const DEFAULT_UNIT := 16
const RETRY_INTERVAL_MS := 1000

static var _manifest: Dictionary = {}
static var _texture: Texture2D = null
static var _manifest_ok := false
static var _error := ""
static var _last_attempt_ms := -1
static var _disabled := false

# ---------------------------------------------------------------------------
# Chargement tolérant
# ---------------------------------------------------------------------------

static func _ensure_loaded() -> void:
	if _disabled:
		return
	if _manifest_ok and _texture != null:
		return
	var now := Time.get_ticks_msec()
	if _last_attempt_ms >= 0 and now - _last_attempt_ms < RETRY_INTERVAL_MS:
		return
	_last_attempt_ms = now
	if not _manifest_ok:
		_load_manifest()
	if _manifest_ok and _texture == null:
		_load_texture()

static func _load_manifest() -> void:
	_manifest = {}
	_manifest_ok = false
	_error = ""
	if not FileAccess.file_exists(MANIFEST_PATH):
		_error = "manifeste absent: " + MANIFEST_PATH
		return
	var raw := FileAccess.get_file_as_string(MANIFEST_PATH)
	if raw.strip_edges().is_empty():
		_error = "manifeste vide"
		return
	var parsed = JSON.parse_string(raw)
	if not parsed is Dictionary:
		_error = "manifeste JSON invalide"
		return
	var data: Dictionary = parsed
	var image_path := str(data.get("image", "")).strip_edges()
	if image_path.is_empty():
		_error = "champ image vide"
		return
	var unit := maxi(1, int(data.get("unit", DEFAULT_UNIT)))
	var raw_entries = data.get("entries", [])
	if not raw_entries is Array or (raw_entries as Array).is_empty():
		_error = "entries absentes"
		return
	var entries: Array = []
	for raw_entry in raw_entries:
		if not raw_entry is Dictionary:
			continue
		var entry: Dictionary = raw_entry
		var entry_id := str(entry.get("id", "")).strip_edges()
		var raw_rect = entry.get("rect", [])
		if entry_id.is_empty() or not raw_rect is Array or (raw_rect as Array).size() < 4:
			continue
		var rect := Rect2(
			float(raw_rect[0]), float(raw_rect[1]),
			maxf(1.0, float(raw_rect[2])), maxf(1.0, float(raw_rect[3]))
		)
		var raw_cells = entry.get("cells", [1, 1])
		var cells := Vector2(1, 1)
		if raw_cells is Array and (raw_cells as Array).size() >= 2:
			cells = Vector2(maxf(0.25, float(raw_cells[0])), maxf(0.25, float(raw_cells[1])))
		var keywords: Array = []
		var raw_match = entry.get("match", [])
		if raw_match is Array:
			for keyword in raw_match:
				var word := _normalize(str(keyword))
				if not word.is_empty():
					keywords.append(word)
		if keywords.is_empty():
			continue
		entries.append({
			"id": entry_id,
			"rect": rect,
			"cells": cells,
			"anchor": str(entry.get("anchor", "bottom-center")),
			"shadow": clampf(float(entry.get("shadow", 0.0)), 0.0, 1.0),
			"match": keywords,
		})
	if entries.is_empty():
		_error = "aucune entrée valide"
		return
	_manifest = {
		"schema": int(data.get("schema", 1)),
		"image": image_path,
		"unit": unit,
		"entries": entries,
	}
	_manifest_ok = true

static func _load_texture() -> void:
	_texture = null
	var path := str(_manifest.get("image", "")).strip_edges()
	if path.is_empty():
		_error = "planche: chemin vide"
		return
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		var res = load(path)
		if res is Texture2D:
			tex = res as Texture2D
	var abs_path := path
	if path.begins_with("res://") or path.begins_with("user://"):
		abs_path = ProjectSettings.globalize_path(path)
	if tex == null and FileAccess.file_exists(abs_path):
		var img := Image.load_from_file(abs_path)
		if img != null and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	if tex == null:
		_error = "planche illisible: " + path
		return
	_texture = tex

# ---------------------------------------------------------------------------
# Lecture & correspondance
# ---------------------------------------------------------------------------

static func is_available() -> bool:
	_ensure_loaded()
	return _manifest_ok and _texture != null and not _disabled

static func error_message() -> String:
	_ensure_loaded()
	return _error

static func manifest() -> Dictionary:
	_ensure_loaded()
	return _manifest

static func entries() -> Array:
	_ensure_loaded()
	return (_manifest.get("entries", []) as Array).duplicate(true)

static func _normalize(text: String) -> String:
	var lowered := text.to_lower().strip_edges()
	var out := ""
	for i in range(lowered.length()):
		var c := lowered[i]
		match c:
			"é", "è", "ê", "ë":
				out += "e"
			"à", "â", "ä", "á":
				out += "a"
			"î", "ï", "í":
				out += "i"
			"ô", "ö", "ó":
				out += "o"
			"ù", "û", "ü", "ú":
				out += "u"
			"ç":
				out += "c"
			"œ":
				out += "oe"
			"'", "’":
				out += " "
			_:
				out += c
	return out

## Correspondance : d'abord le nom de fichier de l'asset, puis le label carte.
## Première entrée gagnante (ordre du manifeste).
static func find_entry_for(asset_path: String, label: String = "") -> Dictionary:
	_ensure_loaded()
	if not _manifest_ok:
		return {}
	var filename := _normalize(str(asset_path).get_file().get_basename())
	var label_norm := _normalize(label)
	var list: Array = _manifest.get("entries", [])
	if not filename.is_empty():
		for entry_variant in list:
			var entry: Dictionary = entry_variant
			for keyword in entry.get("match", []):
				if filename.contains(str(keyword)):
					return entry
	if not label_norm.is_empty():
		for entry_variant in list:
			var entry: Dictionary = entry_variant
			for keyword in entry.get("match", []):
				if label_norm.contains(str(keyword)):
					return entry
	return {}

static func has_sprite(asset_path: String, label: String = "") -> bool:
	return not find_entry_for(asset_path, label).is_empty()

## Rayon de l'ellipse d'ombre au sol pour une entrée (0 si pas d'ombre).
static func shadow_radius(entry: Dictionary, cell_px: int) -> float:
	var shadow := float(entry.get("shadow", 0.0))
	if shadow <= 0.0:
		return 0.0
	var cells: Vector2 = entry.get("cells", Vector2(1, 1))
	return shadow * float(cell_px) * cells.x * 0.5

# ---------------------------------------------------------------------------
# Peinture
# ---------------------------------------------------------------------------

## `anchor` = bas-centre de l'empreinte au sol, en pixels écran.
static func draw_prop(canvas: CanvasItem, entry: Dictionary, anchor: Vector2, cell_px: int) -> bool:
	if canvas == null or cell_px <= 0 or not is_available() or entry.is_empty():
		return false
	var rect: Rect2 = entry.get("rect", Rect2())
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return false
	var cells: Vector2 = entry.get("cells", Vector2(1, 1))
	var width := float(cell_px) * cells.x
	var height := width * (rect.size.y / maxf(rect.size.x, 1.0))
	var dest := Rect2(anchor - Vector2(width * 0.5, height), Vector2(width, height))
	canvas.draw_texture_rect_region(_texture, dest, rect)
	return true

# ---------------------------------------------------------------------------
# Outils de test / debug
# ---------------------------------------------------------------------------

static func set_debug_disabled(value: bool) -> void:
	_disabled = value

static func reset_cache() -> void:
	_manifest = {}
	_texture = null
	_manifest_ok = false
	_error = ""
	_last_attempt_ms = -1
	_disabled = false
