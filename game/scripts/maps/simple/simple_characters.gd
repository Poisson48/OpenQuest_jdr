extends RefCounted
## Chargeur + peintre de la feuille de personnages pixel-art 16x32.
##
## Contrat de référence : `docs/CARTE_2D_CONTRAT_ATLAS.md` (section 3).
##   row = entrée * 4 + direction ; col = frame (0..2)
##   direction : down=0, left=1, right=2, up=3 ; frame 0 = repos.
##
## Tolérance : feuille/manifeste absent ou invalide → `is_available()` false et
## `InteractiveMap` retombe sur les PNG/portraits existants puis la pastille.
## Le cache est statique ; la lecture est retentée au plus une fois par seconde
## tant que les fichiers manquent.

const MANIFEST_PATH := "res://data/characters_simple.json"
const DEFAULT_FRAME_WIDTH := 16
const DEFAULT_FRAME_HEIGHT := 32
const DEFAULT_FRAMES := 3
const WALK_FPS := 8.0
const DIRECTIONS := { "down": 0, "left": 1, "right": 2, "up": 3 }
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
	var fw := int(data.get("frameWidth", 0))
	var fh := int(data.get("frameHeight", 0))
	if fw <= 0 or fh <= 0:
		_error = "frameWidth/frameHeight invalides"
		return
	var frames := maxi(1, int(data.get("frames", DEFAULT_FRAMES)))
	var directions: Dictionary = { "down": 0, "left": 1, "right": 2, "up": 3 }
	var raw_directions = data.get("directions", {})
	if raw_directions is Dictionary:
		for direction_name in (raw_directions as Dictionary).keys():
			directions[str(direction_name)] = int((raw_directions as Dictionary)[direction_name])
	var raw_entries = data.get("entries", [])
	if not raw_entries is Array or (raw_entries as Array).is_empty():
		_error = "entries absentes"
		return
	var entries: Array = []
	var max_row := 0
	for raw_entry in raw_entries:
		if not raw_entry is Dictionary:
			continue
		var entry: Dictionary = raw_entry
		var row := int(entry.get("row", -1))
		if row < 0:
			continue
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
			"id": str(entry.get("id", "")),
			"row": row,
			"match": keywords,
		})
		max_row = maxi(max_row, row)
	if entries.is_empty():
		_error = "aucune entrée valide"
		return
	_manifest = {
		"schema": int(data.get("schema", 1)),
		"image": image_path,
		"frameWidth": fw,
		"frameHeight": fh,
		"frames": frames,
		"directions": directions,
		"entries": entries,
		"maxRow": max_row,
	}
	# Le manifeste peut fournir `row` = index d'entrée (contrat) ou déjà la ligne
	# « down » de la feuille (row = entrée * 4). On détecte sans casser les deux.
	var row_mode := "atlas"
	var all_index := true
	var seen_rows := {}
	for entry_variant in entries:
		var row := int((entry_variant as Dictionary).get("row", -1))
		if row >= entries.size() or seen_rows.has(row):
			all_index = false
		seen_rows[row] = true
	if all_index:
		row_mode = "entry"
	var sheet_rows := entries.size() * 4
	if row_mode == "atlas":
		sheet_rows = max_row + 4
	_manifest["rowMode"] = row_mode
	_manifest["sheetRows"] = sheet_rows
	_manifest_ok = true

static func _load_texture() -> void:
	_texture = null
	var path := str(_manifest.get("image", "")).strip_edges()
	if path.is_empty():
		_error = "feuille: chemin vide"
		return
	var tex: Texture2D = null
	var abs_path := path
	if path.begins_with("res://") or path.begins_with("user://"):
		abs_path = ProjectSettings.globalize_path(path)
	# Lecture directe prioritaire : la feuille peut être régénérée en cours de
	# session (pipeline d'assets) et le cache d'import Godot peut être en retard.
	if FileAccess.file_exists(abs_path):
		var direct := Image.load_from_file(abs_path)
		if direct != null and not direct.is_empty():
			tex = ImageTexture.create_from_image(direct)
	if tex == null and ResourceLoader.exists(path):
		var res = load(path)
		if res is Texture2D:
			tex = res as Texture2D
	if tex == null:
		_error = "feuille illisible: " + path
		return
	var fw := int(_manifest.get("frameWidth", DEFAULT_FRAME_WIDTH))
	var fh := int(_manifest.get("frameHeight", DEFAULT_FRAME_HEIGHT))
	var frames := int(_manifest.get("frames", DEFAULT_FRAMES))
	var rows := int(_manifest.get("sheetRows", (int(_manifest.get("maxRow", 0)) + 1) * 4))
	if tex.get_width() < fw * frames or tex.get_height() < fh * rows:
		_error = "feuille trop petite (%dx%d)" % [tex.get_width(), tex.get_height()]
		return
	_texture = tex

# ---------------------------------------------------------------------------
# Lecture du manifeste & correspondance rôle/label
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

static func frame_size() -> Vector2i:
	_ensure_loaded()
	return Vector2i(
		int(_manifest.get("frameWidth", DEFAULT_FRAME_WIDTH)),
		int(_manifest.get("frameHeight", DEFAULT_FRAME_HEIGHT))
	)

static func frame_count() -> int:
	_ensure_loaded()
	return maxi(1, int(_manifest.get("frames", DEFAULT_FRAMES)))

## Répare un manifeste doublement encodé (UTF-8 relu en Latin-1) sans le modifier.
static func _repair_mojibake(text: String) -> String:
	if not (text.contains("Ã") or text.contains("Â")):
		return text
	var bytes := PackedByteArray()
	for i in range(text.length()):
		var code := text.unicode_at(i)
		if code > 255:
			return text
		bytes.append(code)
	var repaired := bytes.get_string_from_utf8()
	if repaired.is_empty() or repaired.contains("�"):
		return text
	return repaired

static func _normalize(text: String) -> String:
	var lowered := _repair_mojibake(text).to_lower().strip_edges()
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

## Première entrée dont un mot-clé est contenu dans « role + label » (minuscules).
static func entry_for(role: String, label: String = "") -> Dictionary:
	_ensure_loaded()
	if not _manifest_ok:
		return {}
	var hay := _normalize("%s %s" % [role, label])
	var list: Array = _manifest.get("entries", [])
	for entry_variant in list:
		var entry: Dictionary = entry_variant
		for keyword in entry.get("match", []):
			if not str(keyword).is_empty() and hay.contains(str(keyword)):
				return entry
	return {}

static func has_sprite(role: String, label: String = "") -> bool:
	return not entry_for(role, label).is_empty()

static func direction_index(direction: String = "down") -> int:
	_ensure_loaded()
	var directions: Dictionary = _manifest.get("directions", DIRECTIONS)
	return int(directions.get(direction.to_lower(), 0))

## Ligne de la feuille pour une entrée + direction (gère row=index ou row=atlas).
static func sheet_row_for(entry: Dictionary, direction: String = "down") -> int:
	_ensure_loaded()
	var dir_idx := direction_index(direction)
	var row := int(entry.get("row", 0))
	if str(_manifest.get("rowMode", "atlas")) == "entry":
		return row * 4 + dir_idx
	return row + dir_idx

## Région atlas (une par frame) pour une entrée + direction.
static func regions_for(entry: Dictionary, direction: String = "down") -> Array:
	_ensure_loaded()
	var fw := int(_manifest.get("frameWidth", DEFAULT_FRAME_WIDTH))
	var fh := int(_manifest.get("frameHeight", DEFAULT_FRAME_HEIGHT))
	var frames := frame_count()
	var row := sheet_row_for(entry, direction)
	var out: Array = []
	for frame in range(frames):
		out.append(Rect2(frame * fw, row * fh, fw, fh))
	return out

# ---------------------------------------------------------------------------
# Peinture
# ---------------------------------------------------------------------------

## Dessine le personnage ancré au centre-bas de sa case (pieds sur `feet_center`).
## Retourne false si aucun sprite ne correspond (l'appelant garde son fallback).
static func draw_character(canvas: CanvasItem, feet_center: Vector2, cell_px: int, role: String, label: String = "", time: float = 0.0, direction: String = "down") -> bool:
	if canvas == null or cell_px <= 0 or not is_available():
		return false
	var entry := entry_for(role, label)
	if entry.is_empty():
		return false
	return _draw_entry(canvas, entry, feet_center, cell_px, time, direction)

## Entrée générique (première du manifeste) : évite qu'un PNJ sans mot-clé
## retombe sur une découpe peinte minuscule, visuellement étrangère au pixel-art.
static func default_entry() -> Dictionary:
	_ensure_loaded()
	var list: Array = _manifest.get("entries", [])
	if list.is_empty():
		return {}
	return list[0]

## Dessine le sprite générique (fallback PNJ sans correspondance de rôle).
static func draw_default_character(canvas: CanvasItem, feet_center: Vector2, cell_px: int, time: float = 0.0, direction: String = "down") -> bool:
	if canvas == null or cell_px <= 0 or not is_available():
		return false
	var entry := default_entry()
	if entry.is_empty():
		return false
	return _draw_entry(canvas, entry, feet_center, cell_px, time, direction)

static func _draw_entry(canvas: CanvasItem, entry: Dictionary, feet_center: Vector2, cell_px: int, time: float, direction: String) -> bool:
	var fw := int(_manifest.get("frameWidth", DEFAULT_FRAME_WIDTH))
	var fh := int(_manifest.get("frameHeight", DEFAULT_FRAME_HEIGHT))
	var frames := frame_count()
	var frame := 0
	if frames > 1:
		frame = int(floor(maxf(time, 0.0) * WALK_FPS)) % frames
	var row := sheet_row_for(entry, direction)
	# Largeur = une case, hauteur proportionnelle à la frame (16x32 → 2 cases).
	var height := float(cell_px) * (float(fh) / maxf(float(fw), 1.0))
	var width := float(cell_px)
	var dest := Rect2(feet_center - Vector2(width * 0.5, height), Vector2(width, height))
	canvas.draw_texture_rect_region(_texture, dest, Rect2(frame * fw, row * fh, fw, fh))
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
