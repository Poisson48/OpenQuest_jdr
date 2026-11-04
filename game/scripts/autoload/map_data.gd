extends Node

signal maps_updated

const MAPS_PATH := "user://maps.json"
const MAP_ASSETS_DIR := "user://map_assets/"
const SCHEMA_VERSION := 4
const RENDER_MODE_SIMPLE := "simple"
const RENDER_MODE_COMPLEX := "complex"
const DEMO_MAP_IDS := ["demo-valbois-village", "demo-valbois-place", "demo-crypte-brumeval", "demo-village-simple", "demo-valbois-monde", "demo-auberge-simple", "demo-valbois-illustre"]
## Fond de carte simple : tuiles (défaut) ou image illustrée générée par une IA.
const GROUND_MODE_TILES := "tiles"
const GROUND_MODE_ILLUSTRATED := "illustrated"
## Nombre par défaut de pixels de l'image illustrée par case de grille.
const DEFAULT_CELL_PIXELS := 70
const MapInteractionScript := preload("res://scripts/maps/map_interaction.gd")
const DEFAULT_GRID_CONFIG := {
	"size": 70,
	"opacity": 0.22,
	"color": "#ffffff",
	"enabled": true,
}
const DEFAULT_LIGHTING_CONFIG := {
	"enabled": false,
	"direction": "nw",
	"intensity": 0.35,
	"ambient": "#121018",
	"sources": [],
	## Mode nuit façon brouillard : base = image nuit, lumières révèlent le jour.
	"nightMode": false,
	"nightAmbient": 0.22,
}
const DEFAULT_PLAY_DEFAULTS := {
	"tokens": [],
	"effects": [],
	"zones": [],
	"fogRevealed": [],
	## Cases illuminées persistantes (comme fogRevealed, mais pour le jour sous la nuit).
	"lightRevealed": [],
	"viewState": {},
}
## Catégories de lieux, reprises telles quelles dans la légende de la carte.
## Elles correspondent aux pictogrammes des cartes de village illustrées.
const AREA_CATEGORIES := [
	{"id": "building", "label": "Bâtiment", "icon": "🏠"},
	{"id": "shop", "label": "Commerce / Service", "icon": "💰"},
	{"id": "poi", "label": "Lieu d'intérêt", "icon": "⭐"},
	{"id": "exit", "label": "Sortie", "icon": "➡"},
	{"id": "nature", "label": "Nature", "icon": "🌲"},
]

## Échelle par défaut d'une case (1,5 m ≈ 5 pieds, standard des JDR sur grille).
const DEFAULT_MEASURE := {
	"unit": "m",
	"perCell": 1.5,
}
## Calques d'édition par défaut (ordre d'empilement du sol vers les notes MJ).
const DEFAULT_LAYERS := [
	{"id": 0, "name": "Terrain", "visible": true, "locked": false},
	{"id": 1, "name": "Décor", "visible": true, "locked": false},
	{"id": 2, "name": "Structures", "visible": true, "locked": false},
	{"id": 3, "name": "Zones & effets", "visible": true, "locked": false},
	{"id": 4, "name": "Tokens", "visible": true, "locked": false},
	{"id": 5, "name": "Notes MJ", "visible": true, "locked": false},
]
const PERSPECTIVE_TOPDOWN := "topdown"
const PERSPECTIVE_ISOMETRIC := "isometric"
const PERSPECTIVE_TILT := "perspective"
const MEMBER_COLOR_HEX := [
	"#e8c547", "#47a8e8", "#e86a47",
	"#47e88a", "#b847e8", "#e89247",
]
const MEMBER_PLAYER_EMOJIS_GENERAL := ["⚔️", "🛡️", "🏹", "🗡️", "🪄", "🦅"]
const MEMBER_PLAYER_EMOJIS_INVESTIGATION := ["🔍", "🕵️", "📋", "🧢", "👤", "🗝️"]

const MARKERS := {
	"party": "⚔️", "npc": "🎭", "poi": "📍", "danger": "⚠️", "treasure": "💎", "exit": "🚪",
	"capital": "👑", "city": "🏙️", "dungeon": "🏰", "quest": "❗", "camp": "⛺", "ruin": "🏛️",
	"detective": "🔍", "suspect": "🕵️", "evidence": "📎", "witness": "🗣️", "crime": "🩸",
}

var maps: Array = []
var preview_map_id: String = ""
var editor_mode: String = "preview"
var pending_link_target_id: String = ""
var _tile_defs: Dictionary = {}
## Cache des textures de fond illustrées, clé = chemin + date de modification.
var _background_texture_cache: Dictionary = {}

func _ready() -> void:
	_load_tile_defs()
	load_maps()

func _load_tile_defs() -> void:
	var raw := FileAccess.get_file_as_string("res://data/tiles.json")
	var data = JSON.parse_string(raw)
	if data is Dictionary:
		_tile_defs = data

func load_maps() -> void:
	var demos := _build_demo_catalog()
	var demo_ids: Dictionary = {}
	for m in demos:
		if typeof(m) != TYPE_DICTIONARY:
			continue
		var did := str(m.get("id", ""))
		if not did.is_empty():
			demo_ids[did] = true

	var merged: Array = []
	for m in demos:
		if typeof(m) != TYPE_DICTIONARY:
			continue
		var demo_map: Dictionary = ensure_map_schema((m as Dictionary).duplicate(true))
		demo_map["status"] = "published"
		merged.append(demo_map)

	var saved = _load_json(MAPS_PATH)
	if saved is Array:
		for entry in saved:
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var mid := str(entry.get("id", ""))
			if mid.is_empty() or demo_ids.has(mid):
				continue
			var user_map: Dictionary = ensure_map_schema((entry as Dictionary).duplicate(true))
			if str(user_map.get("status", "")).is_empty():
				user_map["status"] = "draft"
			merged.append(user_map)

	maps = merged
	save_maps()

func save_maps() -> void:
	_save_json(MAPS_PATH, maps)
	maps_updated.emit()

func is_demo_map_id(map_id: String) -> bool:
	return DEMO_MAP_IDS.has(map_id)

func is_catalog_map(map_data: Dictionary) -> bool:
	var mid := str(map_data.get("id", ""))
	if mid.is_empty():
		return false
	if is_demo_map_id(mid):
		return true
	return str(map_data.get("status", "")) == "published"

func is_draft_map(map_data: Dictionary) -> bool:
	var mid := str(map_data.get("id", ""))
	if mid.is_empty() or is_demo_map_id(mid):
		return false
	return str(map_data.get("status", "draft")) != "published"

func get_draft_maps() -> Array:
	var result: Array = []
	for m in maps:
		if typeof(m) != TYPE_DICTIONARY:
			continue
		if is_draft_map(m):
			result.append(m)
	return result

func publish_map(map_id: String) -> bool:
	if map_id.is_empty() or is_demo_map_id(map_id):
		return false
	for i in range(maps.size()):
		if str(maps[i].get("id", "")) != map_id:
			continue
		maps[i]["status"] = "published"
		save_maps()
		return true
	return false

func unpublish_map(map_id: String) -> bool:
	if map_id.is_empty() or is_demo_map_id(map_id):
		return false
	for i in range(maps.size()):
		if str(maps[i].get("id", "")) != map_id:
			continue
		maps[i]["status"] = "draft"
		save_maps()
		return true
	return false

func get_by_id(map_id: String) -> Dictionary:
	for m in maps:
		if m.get("id") == map_id:
			return m
	return {}

func list_for_scenario(scenario_id: String, roster: String = "") -> Array:
	var result: Array = []
	for m in maps:
		if not roster.is_empty() and m.get("roster", "general") != roster:
			continue
		if m.get("scenarioId", "") == scenario_id or scenario_id.is_empty():
			result.append(m)
	return result

## Cartes pouvant être liées à une scène : d'abord celles du scénario, puis les orphelines du roster.
func list_linkable_maps_for_scenario(scenario_id: String, roster: String = "general") -> Array:
	var linked: Array = []
	var orphans: Array = []
	for m in maps:
		if typeof(m) != TYPE_DICTIONARY:
			continue
		if not str(m.get("parentMapId", "")).is_empty():
			continue
		if not roster.is_empty() and str(m.get("roster", "general")) != roster:
			continue
		var sid := str(m.get("scenarioId", ""))
		if not scenario_id.is_empty() and sid == scenario_id:
			linked.append(m)
		elif sid.is_empty():
			orphans.append(m)
	var sorter := func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("title", "")).to_lower() < str(b.get("title", "")).to_lower()
	linked.sort_custom(sorter)
	orphans.sort_custom(sorter)
	linked.append_array(orphans)
	return linked

func get_map_ids_for_scenario(scenario_id: String, quest_format: String = "") -> Array:
	var ids: Array = []
	for m in maps:
		if m.get("scenarioId") == scenario_id:
			ids.append(m.get("id"))
	if ids.is_empty():
		if scenario_id == "demo-valbois":
			if get_by_id("demo-valbois-village").has("id"):
				ids.append("demo-valbois-village")
		elif scenario_id == "demo-crypte":
			if get_by_id("demo-crypte-brumeval").has("id"):
				ids.append("demo-crypte-brumeval")
		elif quest_format == "investigation" or scenario_id.begins_with("inv-"):
			if get_by_id("demo-quartier-serpent").has("id"):
				ids.append("demo-quartier-serpent")
		else:
			if get_by_id("demo-crypte-brumeval").has("id"):
				ids.append("demo-crypte-brumeval")
	# Les cartes enfants (Place du Marché) se jouent via les lieux, pas la liste.
	var filtered: Array = []
	for mid in ids:
		var m := get_by_id(str(mid))
		if m.is_empty():
			continue
		if not str(m.get("parentMapId", "")).is_empty():
			continue
		filtered.append(mid)
	return filtered

func get_setup_map_pool(scenario_id: String, quest_format: String) -> Array:
	var pool: Array = []
	var is_investigation := quest_format == "investigation" or scenario_id.begins_with("inv-")
	for m in maps:
		if typeof(m) != TYPE_DICTIONARY:
			continue
		if not is_catalog_map(m):
			continue
		if not str(m.get("parentMapId", "")).is_empty():
			continue
		if is_investigation:
			if m.get("roster", "general") != "investigation":
				continue
			if is_world_map(m):
				continue
		else:
			if m.get("roster", "") == "investigation":
				continue
			if quest_format == "oneshot" and is_world_map(m):
				continue
		var linked_id: String = str(m.get("scenarioId", ""))
		if not scenario_id.is_empty() and linked_id != scenario_id:
			continue
		pool.append(m)
	pool.sort_custom(func(a, b):
		var a_linked := 0 if a.get("scenarioId", "") == scenario_id and not scenario_id.is_empty() else 1
		var b_linked := 0 if b.get("scenarioId", "") == scenario_id and not scenario_id.is_empty() else 1
		if a_linked != b_linked:
			return a_linked < b_linked
		var a_world := 0 if is_world_map(a) else 1
		var b_world := 0 if is_world_map(b) else 1
		if a_world != b_world:
			return a_world < b_world
		return str(a.get("title", "")).to_lower() < str(b.get("title", "")).to_lower()
	)
	return pool

func get_default_selected_map_ids(scenario_id: String, quest_format: String) -> Array:
	var ids: Array = []
	for m in get_setup_map_pool(scenario_id, quest_format):
		if m.get("scenarioId", "") == scenario_id:
			ids.append(m.get("id", ""))
	if ids.is_empty():
		ids = get_map_ids_for_scenario(scenario_id, quest_format)
	return ids

func is_world_map(map_data: Dictionary) -> bool:
	return map_data.get("mapKind", "local") == "world"

func get_tile_color(map_data: Dictionary, tile_id: String) -> Color:
	var kind := "local"
	if map_data.get("roster") == "investigation":
		kind = "investigation"
	elif is_world_map(map_data):
		kind = "world"
	if _tile_defs.has(kind) and _tile_defs[kind].has(tile_id):
		return Color.html(_tile_defs[kind][tile_id].get("color", "#444444"))
	return Color.html("#333333")

## Texture de sol livrée — vide si le PNG est un placeholder trop léger.
func get_tile_texture_path(tile_id: String) -> String:
	var paths := {
		"grass": "res://data/props/ground/herbe.png",
		"forest": "res://data/props/ground/herbe.png",
		"road": "res://data/props/ground/sentier_boueux.png",
		"floor": "res://data/props/ground/dalles_pierre.png",
		"stone": "res://data/props/ground/dalles_pierre.png",
		"water": "res://data/props/ground/eau_mare.png",
		"sand": "res://data/props/ground/sentier_boueux.png",
		"plains": "res://data/props/ground/herbe.png",
		"hills": "res://data/props/ground/herbe.png",
		"swamp": "res://data/props/ground/eau_mare.png",
		"coast": "res://data/props/ground/sentier_boueux.png",
	}
	var path := str(paths.get(tile_id, ""))
	if path.is_empty():
		return ""
	return path if is_usable_sprite(path) else ""

func get_marker_sprite_path(marker_type: String) -> String:
	var paths := {
		"exit": "res://data/props/objects/porte_bois.png",
		"npc": "res://data/props/characters/paysan_valbois.png",
		"poi": "res://data/props/objects/panneau_bois.png",
		"treasure": "res://data/props/furniture/coffre_fer.png",
		"camp": "res://data/props/nature/tas_foin.png",
		"city": "res://data/props/buildings/maison_maire.png",
		"capital": "res://data/props/buildings/tour.png",
		"dungeon": "res://data/props/buildings/temple_pierre.png",
		"ruin": "res://data/props/buildings/tour.png",
		"quest": "res://data/props/objects/panneau_bois.png",
	}
	var path := str(paths.get(marker_type, ""))
	if path.is_empty():
		return ""
	return path if is_usable_sprite(path) else ""

func get_character_sprite_path(role: String, label: String = "") -> String:
	var hay := ("%s %s" % [role, label]).to_lower()
	var path := ""
	if hay.contains("garde") or hay.contains("milice") or hay.contains("sentinelle") \
			or hay.contains("capitaine") or hay.contains("veilleur"):
		path = "res://data/props/characters/garde_valbois.png"
	elif hay.contains("hallebarde"):
		path = "res://data/props/characters/garde_hallebarde.png"
	elif hay.contains("marchand") or hay.contains("herboriste"):
		path = "res://data/props/characters/marchande.png"
	elif hay.contains("forge"):
		path = "res://data/props/characters/forgeron.png"
	elif hay.contains("villageois") or hay.contains("paysan"):
		var villager := "res://data/props/characters/villageois.png"
		if is_usable_sprite(villager):
			path = villager
		else:
			path = "res://data/props/characters/paysan_valbois.png"
	# Inconnu : aucun sprite — mieux qu'un paysan générique.
	return path if (not path.is_empty() and is_usable_sprite(path)) else ""

## Ignore les PNG procéduraux minuscules (placeholders) au profit d'une couleur.
func is_usable_sprite(path: String) -> bool:
	if path.strip_edges().is_empty():
		return false
	var abs_path := path
	if path.begins_with("res://"):
		if ResourceLoader.exists(path):
			var res = load(path)
			if res is Texture2D:
				var tex := res as Texture2D
				return tex.get_width() >= 48 and tex.get_height() >= 48
		abs_path = ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(abs_path):
		return false
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return false
	var n := f.get_length()
	f.close()
	return n >= 2048

func get_marker_emoji(marker_type: String) -> String:
	return MARKERS.get(marker_type, "•")

func get_member_color(member_id: String, party: Array) -> Color:
	for i in range(party.size()):
		if party[i].get("id") == member_id:
			return Color.html(MEMBER_COLOR_HEX[i % MEMBER_COLOR_HEX.size()])
	return Color.html(MEMBER_COLOR_HEX[0])

func is_playable_member(member: Dictionary) -> bool:
	if member.get("isBot", false):
		return false
	return member.get("isPlayer", false) or member.get("isHuman", false)

func get_player_members(party: Array) -> Array:
	var result: Array = []
	for m in party:
		if is_playable_member(m):
			result.append(m)
	return result

func get_member_emoji(member_id: String, party: Array, quest_format: String = "oneshot") -> String:
	var member: Dictionary = {}
	for m in party:
		if m.get("id") == member_id:
			member = m
			break
	if member.is_empty():
		return "⚔️"
	if member.get("isBot", false):
		return "🤖"
	if not is_playable_member(member):
		return "🔍" if quest_format == "investigation" else "⚔️"
	var players := get_player_members(party)
	var index := 0
	for i in range(players.size()):
		if players[i].get("id") == member_id:
			index = i
			break
	var pool: Array = MEMBER_PLAYER_EMOJIS_INVESTIGATION if quest_format == "investigation" else MEMBER_PLAYER_EMOJIS_GENERAL
	return pool[index % pool.size()]

func get_linked_local_map_ids(world_map: Dictionary) -> Array:
	var ids: Array = []
	for link in world_map.get("locationLinks", []):
		var tid: String = link.get("targetMapId", "")
		if not tid.is_empty() and not ids.has(tid):
			ids.append(tid)
	return ids

func get_session_marker_types(quest_format: String, map_data: Dictionary) -> Array:
	if quest_format == "investigation":
		return ["detective", "suspect", "evidence", "witness", "crime", "poi", "danger"]
	if is_world_map(map_data):
		return ["capital", "city", "dungeon", "quest", "camp", "ruin", "danger"]
	return ["npc", "poi", "danger", "treasure", "exit"]

const INVESTIGATION_VISIBLE_MARKERS := ["detective", "party", "camp"]
const INVESTIGATION_HIDDEN_LOCAL := ["evidence", "witness", "suspect", "crime", "poi", "danger"]
const INVESTIGATION_HIDDEN_WORLD := ["city", "capital", "quest", "dungeon", "ruin"]

func is_investigation_map_context(map_data: Dictionary, quest_format: String) -> bool:
	return quest_format == "investigation" or map_data.get("roster", "") == "investigation"

func is_investigation_hidden_marker(marker_type: String, map_data: Dictionary, quest_format: String) -> bool:
	if not is_investigation_map_context(map_data, quest_format):
		return false
	if marker_type in INVESTIGATION_VISIBLE_MARKERS:
		return false
	if is_world_map(map_data):
		return marker_type in INVESTIGATION_HIDDEN_WORLD
	return marker_type in INVESTIGATION_HIDDEN_LOCAL

func is_investigation_hidden_link(map_data: Dictionary, quest_format: String) -> bool:
	return is_investigation_map_context(map_data, quest_format) and is_world_map(map_data)

func get_marker_label(marker_type: String) -> String:
	var labels := {
		"party": "Groupe", "npc": "PNJ", "poi": "Point d'intérêt", "danger": "Danger",
		"treasure": "Trésor", "exit": "Sortie", "capital": "Capitale", "city": "Ville",
		"dungeon": "Donjon", "quest": "Quête", "camp": "Campement", "ruin": "Ruine",
		"detective": "Détective", "suspect": "Suspect", "evidence": "Indice",
		"witness": "Témoin", "crime": "Scène de crime",
	}
	return labels.get(marker_type, marker_type.capitalize())

func get_maps_by_category(category: String, library_tab: String = "catalog") -> Array:
	var result: Array = []
	for m in maps:
		if typeof(m) != TYPE_DICTIONARY:
			continue
		if not str(m.get("parentMapId", "")).is_empty():
			continue
		if library_tab == "draft" and not is_draft_map(m):
			continue
		elif library_tab == "catalog" and not is_catalog_map(m):
			continue
		match category:
			"world":
				if is_world_map(m):
					result.append(m)
			"investigation":
				if not is_world_map(m) and m.get("roster", "") == "investigation":
					result.append(m)
			"adventure":
				if not is_world_map(m) and m.get("roster", "general") != "investigation":
					result.append(m)
	return result

func sort_maps(list: Array, sort_mode: String) -> Array:
	var copy: Array = list.duplicate()
	copy.sort_custom(func(a, b):
		match sort_mode:
			"title_desc":
				return str(a.get("title", "")).to_lower() > str(b.get("title", "")).to_lower()
			"size_desc":
				var area_a: int = int(a.get("width", 0)) * int(a.get("height", 0))
				var area_b: int = int(b.get("width", 0)) * int(b.get("height", 0))
				return area_a > area_b
			"scenario":
				var sa: String = str(a.get("scenarioId", ""))
				var sb: String = str(b.get("scenarioId", ""))
				if sa == sb:
					return str(a.get("title", "")).to_lower() < str(b.get("title", "")).to_lower()
				return sa < sb
			_:
				return str(a.get("title", "")).to_lower() < str(b.get("title", "")).to_lower()
	)
	return copy

func get_render_mode(map_data: Dictionary) -> String:
	var mode := str(map_data.get("renderMode", RENDER_MODE_SIMPLE))
	return RENDER_MODE_COMPLEX if mode == RENDER_MODE_COMPLEX else RENDER_MODE_SIMPLE

func set_render_mode(map_id: String, mode: String) -> void:
	if map_id.is_empty():
		return
	var normalized := RENDER_MODE_COMPLEX if mode == RENDER_MODE_COMPLEX else RENDER_MODE_SIMPLE
	for i in range(maps.size()):
		if maps[i].get("id") == map_id:
			maps[i] = ensure_map_schema(maps[i])
			maps[i]["renderMode"] = normalized
			save_maps()
			return

func is_complex_map(map_data: Dictionary) -> bool:
	return get_render_mode(map_data) == RENDER_MODE_COMPLEX

func get_grid_config(map_data: Dictionary) -> Dictionary:
	var cfg: Dictionary = DEFAULT_GRID_CONFIG.duplicate(true)
	if map_data.get("grid") is Dictionary:
		cfg.merge(map_data["grid"], true)
	return cfg

func get_lighting_config(map_data: Dictionary) -> Dictionary:
	var cfg: Dictionary = DEFAULT_LIGHTING_CONFIG.duplicate(true)
	if map_data.get("lighting") is Dictionary:
		cfg.merge(map_data["lighting"], true)
	if not cfg.has("sources") or typeof(cfg["sources"]) != TYPE_ARRAY:
		cfg["sources"] = []
	if not cfg.has("nightMode"):
		cfg["nightMode"] = false
	if not cfg.has("nightAmbient"):
		cfg["nightAmbient"] = 0.22
	return cfg

func is_night_mode(map_data: Dictionary) -> bool:
	return bool(get_lighting_config(map_data).get("nightMode", false))

## Chemin nuit explicite, sinon `<stem>_night.png` à côté du fond jour.
func resolve_night_image_path(map_data: Dictionary) -> String:
	var explicit := str(map_data.get("backgroundImageNight", "")).strip_edges()
	if not explicit.is_empty():
		return explicit
	var day := str(map_data.get("backgroundImage", "")).strip_edges()
	if day.is_empty():
		return ""
	var dot := day.rfind(".")
	if dot <= 0:
		return day + "_night.png"
	return day.substr(0, dot) + "_night" + day.substr(dot)

func night_image_exists(map_data: Dictionary) -> bool:
	var path := resolve_night_image_path(map_data)
	if path.is_empty():
		return false
	if path.begins_with("res://") or path.begins_with("user://"):
		return FileAccess.file_exists(path) or FileAccess.file_exists(ProjectSettings.globalize_path(path))
	return FileAccess.file_exists(path)

## Texture nuit : fichier dédié, sinon assombrissement procédural du jour.
func load_night_texture(map_data: Dictionary) -> Texture2D:
	var night_path := resolve_night_image_path(map_data)
	if not night_path.is_empty() and night_image_exists(map_data):
		var night_img := _load_rgba_image(night_path)
		if night_img != null:
			return ImageTexture.create_from_image(night_img)
	var day_path := str(map_data.get("backgroundImage", "")).strip_edges()
	if day_path.is_empty():
		return null
	var day_img := _load_rgba_image(day_path)
	if day_img == null:
		return null
	return ImageTexture.create_from_image(make_procedural_night_image(day_img))

## Assombrit / désature une image jour (fallback offline sans Gemini).
func make_procedural_night_image(day: Image) -> Image:
	var img := day.duplicate()
	img.convert(Image.FORMAT_RGBA8)
	var w: int = img.get_width()
	var h: int = img.get_height()
	for y in range(h):
		for x in range(w):
			var c: Color = img.get_pixel(x, y)
			var lum: float = c.r * 0.299 + c.g * 0.587 + c.b * 0.114
			var desat := Color(lum, lum, lum, c.a).lerp(c, 0.42)
			var cooled := Color(
				desat.r * 0.32 + 0.04,
				desat.g * 0.36 + 0.05,
				desat.b * 0.48 + 0.10,
				c.a
			)
			img.set_pixel(x, y, cooled)
	return img

## Cases dans le rayon d'une lumière (disque grille, pour stamp lightRevealed).
func light_reveal_cells(source: Dictionary, map_w: int = 0, map_h: int = 0) -> Array:
	var cx := int(roundf(float(source.get("x", 0.0))))
	var cy := int(roundf(float(source.get("y", 0.0))))
	var radius := maxf(0.5, float(source.get("radius", 3.0)))
	var r_i := int(ceil(radius))
	var cells: Array = []
	for dy in range(-r_i, r_i + 1):
		for dx in range(-r_i, r_i + 1):
			if float(dx * dx + dy * dy) > radius * radius + 0.01:
				continue
			var x := cx + dx
			var y := cy + dy
			if map_w > 0 and (x < 0 or x >= map_w):
				continue
			if map_h > 0 and (y < 0 or y >= map_h):
				continue
			cells.append("%d,%d" % [x, y])
	return cells

func get_perspective(map_data: Dictionary) -> String:
	var p := str(map_data.get("perspective", PERSPECTIVE_TOPDOWN))
	if p in [PERSPECTIVE_ISOMETRIC, PERSPECTIVE_TILT]:
		return p
	return PERSPECTIVE_TOPDOWN

func get_elevation_layers(map_data: Dictionary) -> Array:
	var layers = map_data.get("elevationLayers", [])
	return layers if layers is Array else []

func ensure_map_schema(map_data: Dictionary) -> Dictionary:
	if not map_data.has("schemaVersion"):
		map_data["schemaVersion"] = 1
	if not map_data.has("renderMode"):
		map_data["renderMode"] = RENDER_MODE_SIMPLE
	if not map_data.has("grid"):
		map_data["grid"] = DEFAULT_GRID_CONFIG.duplicate(true)
	if not map_data.has("fogEnabled"):
		map_data["fogEnabled"] = not is_world_map(map_data)
	if not map_data.has("perspective"):
		map_data["perspective"] = PERSPECTIVE_TOPDOWN
	if not map_data.has("elevationLayers"):
		map_data["elevationLayers"] = []
	if not map_data.has("lighting"):
		map_data["lighting"] = DEFAULT_LIGHTING_CONFIG.duplicate(true)
	else:
		var light: Dictionary = map_data["lighting"]
		if light is Dictionary:
			if not light.has("nightMode"):
				light["nightMode"] = false
			if not light.has("nightAmbient"):
				light["nightAmbient"] = 0.22
			if not light.has("sources") or typeof(light["sources"]) != TYPE_ARRAY:
				light["sources"] = []
			map_data["lighting"] = light
	if not map_data.has("backgroundImageNight"):
		map_data["backgroundImageNight"] = ""
	if not map_data.has("atmosphere"):
		map_data["atmosphere"] = {"enabled": false, "tint": "#1a1410", "opacity": 0.25, "vignette": 0.15}
	if not map_data.has("playDefaults"):
		map_data["playDefaults"] = DEFAULT_PLAY_DEFAULTS.duplicate(true)
	# Schéma 3 — éléments d'éditeur : murs, notes MJ, calques, échelle.
	if not map_data.has("walls") or typeof(map_data["walls"]) != TYPE_ARRAY:
		map_data["walls"] = []
	if not map_data.has("notes") or typeof(map_data["notes"]) != TYPE_ARRAY:
		map_data["notes"] = []
	if not map_data.has("measure") or typeof(map_data["measure"]) != TYPE_DICTIONARY:
		map_data["measure"] = DEFAULT_MEASURE.duplicate(true)
	if not map_data.has("losEnabled"):
		map_data["losEnabled"] = false
	# Schéma 4 — cartes illustrées à plusieurs échelles.
	if not map_data.has("areas") or typeof(map_data["areas"]) != TYPE_ARRAY:
		map_data["areas"] = []
	if not map_data.has("props") or typeof(map_data["props"]) != TYPE_ARRAY:
		map_data["props"] = []
	if not map_data.has("parentMapId"):
		map_data["parentMapId"] = ""
	if not map_data.has("status") or str(map_data.get("status", "")).is_empty():
		var mid := str(map_data.get("id", ""))
		map_data["status"] = "published" if is_demo_map_id(mid) else "draft"
	if not map_data.has("layers") or typeof(map_data["layers"]) != TYPE_ARRAY:
		map_data["layers"] = DEFAULT_LAYERS.duplicate(true)
	# Schéma 5 — style diorama 2.5D (défaut) ou VTT tactique.
	if not map_data.has("renderStyle"):
		map_data["renderStyle"] = "diorama"
	if str(map_data.get("renderStyle", "diorama")) == "diorama":
		# Grille masquée par défaut sur un village illustré.
		var grid: Dictionary = map_data.get("grid", {})
		if grid is Dictionary and not grid.has("show"):
			grid = grid.duplicate(true)
			grid["show"] = false
			map_data["grid"] = grid
	return map_data

func get_play_defaults(map_data: Dictionary) -> Dictionary:
	var m := ensure_map_schema(map_data)
	return m.get("playDefaults", DEFAULT_PLAY_DEFAULTS.duplicate(true)).duplicate(true)

func ensure_play_defaults(map_data: Dictionary) -> Dictionary:
	var m := ensure_map_schema(map_data)
	var pd: Dictionary = m.get("playDefaults", {})
	if typeof(pd) != TYPE_DICTIONARY:
		pd = DEFAULT_PLAY_DEFAULTS.duplicate(true)
		m["playDefaults"] = pd
	for key in ["tokens", "effects", "zones", "fogRevealed", "lightRevealed"]:
		if not pd.has(key) or typeof(pd[key]) != TYPE_ARRAY:
			pd[key] = []
	if not pd.has("viewState") or typeof(pd["viewState"]) != TYPE_DICTIONARY:
		pd["viewState"] = {}
	m["playDefaults"] = pd
	return pd

func generate_id(prefix: String) -> String:
	return "%s-%d-%s" % [prefix, Time.get_unix_time_from_system(), str(randi() % 90000 + 10000)]

func create_complex_map(title: String, roster: String, map_kind: String = "local", grid_cells_w: int = 20, grid_cells_h: int = 14) -> Dictionary:
	var tiles: Array = []
	tiles.resize(grid_cells_w * grid_cells_h)
	tiles.fill("floor")
	var map := ensure_map_schema({
		"id": generate_id("map"),
		"title": title,
		"description": "",
		"roster": roster,
		"mapKind": map_kind,
		"renderMode": RENDER_MODE_COMPLEX,
		"renderStyle": "diorama",
		"scenarioId": "",
		"status": "draft",
		"width": grid_cells_w,
		"height": grid_cells_h,
		"tiles": tiles,
		"markers": [],
		"locationLinks": [],
		"backgroundImage": "",
		"backgroundImageNight": "",
		"fogEnabled": true,
		"perspective": PERSPECTIVE_TOPDOWN,
		"elevationLayers": [],
		"lighting": DEFAULT_LIGHTING_CONFIG.duplicate(true),
		"atmosphere": {"enabled": true, "tint": "#141018", "opacity": 0.12, "vignette": 0.18},
		"schemaVersion": SCHEMA_VERSION,
	})
	maps.append(map)
	save_maps()
	return map

# ===========================================================================
# Cartes à plusieurs échelles
# ===========================================================================
#
# Une carte de village illustrée porte des « lieux » (areas). Chaque lieu peut
# ouvrir une carte enfant — la place du marché, l'intérieur d'une taverne — où
# l'on place réellement les personnages. La profondeur n'est pas limitée.

static func area_category(category_id: String) -> Dictionary:
	for category in AREA_CATEGORIES:
		if category["id"] == category_id:
			return category
	return AREA_CATEGORIES[0]

static func area_icon(area: Dictionary) -> String:
	var icon := str(area.get("icon", "")).strip_edges()
	if not icon.is_empty():
		return icon
	return str(area_category(str(area.get("category", "building"))).get("icon", "🏠"))

func get_areas(map_data: Dictionary) -> Array:
	var areas = map_data.get("areas", [])
	return areas if areas is Array else []

func get_area(map_data: Dictionary, area_id: String) -> Dictionary:
	for area_variant in get_areas(map_data):
		if str((area_variant as Dictionary).get("id", "")) == area_id:
			return area_variant
	return {}

## Point {x,y} ou Vector2 → Vector2 (coordonnées continues de grille).
static func _polygon_point(value) -> Vector2:
	if value is Vector2:
		return value
	if value is Vector2i:
		return Vector2(value)
	if value is Dictionary:
		return Vector2(float(value.get("x", 0.0)), float(value.get("y", 0.0)))
	return Vector2.ZERO

## Test d'appartenance d'un point à un polygone (ray casting, règle pair/impair).
## `points` : Array de {x,y} (ou Vector2) en coordonnées continues de grille.
static func polygon_contains(points: Array, gx: float, gy: float) -> bool:
	var count := points.size()
	if count < 3:
		return false
	var inside := false
	var j := count - 1
	for i in range(count):
		var pi := _polygon_point(points[i])
		var pj := _polygon_point(points[j])
		# Le test sur les ordonnées évite toute division par zéro (arête horizontale).
		if (pi.y > gy) != (pj.y > gy) \
				and gx < (pj.x - pi.x) * (gy - pi.y) / (pj.y - pi.y) + pi.x:
			inside = not inside
		j = i
	return inside

## Emprise d'un polygone en coordonnées de grille : position = min, size = étendue.
static func polygon_bounds(points: Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var min_point := Vector2(INF, INF)
	var max_point := Vector2(-INF, -INF)
	for value in points:
		var point := _polygon_point(value)
		min_point.x = minf(min_point.x, point.x)
		min_point.y = minf(min_point.y, point.y)
		max_point.x = maxf(max_point.x, point.x)
		max_point.y = maxf(max_point.y, point.y)
	return Rect2(min_point, max_point - min_point)

## Lieu dont l'emprise contient la position grille donnée (le plus petit gagne,
## pour qu'un lieu imbriqué l'emporte sur celui qui le contient). Gère rect,
## circle et polygon ; un polygone de moins de 3 points retombe sur son rect.
func get_area_at(map_data: Dictionary, gx: float, gy: float) -> Dictionary:
	var best: Dictionary = {}
	var best_size := INF
	for area_variant in get_areas(map_data):
		var area: Dictionary = area_variant
		if bool(area.get("hidden", false)):
			continue
		var half_w := float(area.get("w", 2.0)) * 0.5
		var half_h := float(area.get("h", 2.0)) * 0.5
		var cx := float(area.get("x", 0.0))
		var cy := float(area.get("y", 0.0))
		var shape := str(area.get("shape", "rect"))
		var inside := false
		var size := half_w * half_h
		if shape == "polygon":
			var points: Array = area.get("points", []) if typeof(area.get("points", [])) == TYPE_ARRAY else []
			if points.size() >= 3:
				inside = polygon_contains(points, gx, gy)
				var bounds := polygon_bounds(points)
				size = maxf(0.0, bounds.size.x) * maxf(0.0, bounds.size.y)
			else:
				inside = absf(gx - cx) <= half_w and absf(gy - cy) <= half_h
		elif shape == "circle":
			inside = Vector2(gx - cx, gy - cy).length() <= maxf(half_w, half_h)
		else:
			inside = absf(gx - cx) <= half_w and absf(gy - cy) <= half_h
		if not inside:
			continue
		if size < best_size:
			best_size = size
			best = area
	return best

## Crée la carte enfant d'un lieu et la relie dans les deux sens.
## Renvoie la carte créée (ou l'existante si le lieu en avait déjà une).
func create_child_map_for_area(parent_map_id: String, area_id: String, grid_w: int = 24, grid_h: int = 18, render_mode: String = "") -> Dictionary:
	var parent := get_by_id(parent_map_id)
	if parent.is_empty():
		return {}
	var area := get_area(parent, area_id)
	if area.is_empty():
		return {}
	var existing := str(area.get("targetMapId", ""))
	if not existing.is_empty():
		var already := get_by_id(existing)
		if not already.is_empty():
			return already
	var title := str(area.get("label", "Lieu")).strip_edges()
	if title.is_empty():
		title = "Lieu"
	if render_mode.is_empty():
		render_mode = get_render_mode(parent)
	var child: Dictionary
	if render_mode == RENDER_MODE_COMPLEX:
		child = create_complex_map(
			title,
			str(parent.get("roster", "general")),
			"local",
			grid_w, grid_h
		)
	else:
		child = create_blank_map(title, str(parent.get("roster", "general")), "local")
	child["parentMapId"] = parent_map_id
	child["scenarioId"] = str(parent.get("scenarioId", ""))
	update_map(child)
	# Le lieu pointe désormais vers sa carte.
	for i in range(maps.size()):
		if maps[i].get("id") != parent_map_id:
			continue
		var parent_map: Dictionary = ensure_map_schema(maps[i])
		var areas: Array = parent_map.get("areas", [])
		for area_entry_variant in areas:
			var area_entry: Dictionary = area_entry_variant
			if str(area_entry.get("id", "")) == area_id:
				area_entry["targetMapId"] = str(child.get("id", ""))
		parent_map["areas"] = areas
		maps[i] = parent_map
		save_maps()
		break
	return child

## Chaîne des cartes parentes, de la racine jusqu'à celle-ci (fil d'Ariane).
func get_map_breadcrumb(map_id: String) -> Array:
	var chain: Array = []
	var current := map_id
	var guard := 0
	while not current.is_empty() and guard < 16:
		var map_def := get_by_id(current)
		if map_def.is_empty():
			break
		chain.push_front({"id": current, "title": str(map_def.get("title", "Carte"))})
		current = str(map_def.get("parentMapId", ""))
		guard += 1
	return chain

func get_child_maps(map_id: String) -> Array:
	var out: Array = []
	for m in maps:
		if str(m.get("parentMapId", "")) == map_id:
			out.append(m)
	return out

func import_background_image(map_id: String, source_path: String) -> String:
	if map_id.is_empty() or source_path.is_empty():
		return ""
	if not FileAccess.file_exists(source_path):
		push_warning("Image introuvable : %s" % source_path)
		return ""
	DirAccess.make_dir_recursive_absolute(MAP_ASSETS_DIR)
	var ext := source_path.get_extension().to_lower()
	if ext.is_empty():
		ext = "png"
	var dest := "%s%s.%s" % [MAP_ASSETS_DIR, map_id, ext]
	var src := FileAccess.open(source_path, FileAccess.READ)
	if not src:
		return ""
	var dst := FileAccess.open(dest, FileAccess.WRITE)
	if not dst:
		return ""
	dst.store_buffer(src.get_buffer(src.get_length()))
	for i in range(maps.size()):
		if maps[i].get("id") == map_id:
			maps[i]["backgroundImage"] = dest
			maps[i]["renderMode"] = RENDER_MODE_COMPLEX
			maps[i]["schemaVersion"] = SCHEMA_VERSION
			save_maps()
			return dest
	return dest

const TOKEN_ASSETS_DIR := "user://map_assets/tokens/"

## Importe un portrait de token et renvoie son chemin dans `user://`.
## Les avatars sont partagés entre cartes : ils sont nommés d'après leur source.
func import_token_image(source_path: String) -> String:
	if source_path.is_empty() or not FileAccess.file_exists(source_path):
		return ""
	DirAccess.make_dir_recursive_absolute(TOKEN_ASSETS_DIR)
	var ext := source_path.get_extension().to_lower()
	if ext.is_empty():
		ext = "png"
	var base := source_path.get_file().get_basename().to_lower()
	var safe := ""
	for i in range(base.length()):
		var c := base[i]
		safe += c if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "-" else "_"
	if safe.is_empty():
		safe = "token"
	var dest := "%s%s-%d.%s" % [TOKEN_ASSETS_DIR, safe, Time.get_unix_time_from_system(), ext]
	var src := FileAccess.open(source_path, FileAccess.READ)
	if src == null:
		return ""
	var dst := FileAccess.open(dest, FileAccess.WRITE)
	if dst == null:
		return ""
	dst.store_buffer(src.get_buffer(src.get_length()))
	return dest

## Liste les portraits déjà importés, pour la bibliothèque de l'éditeur.
func list_token_images() -> Array:
	var out: Array = []
	var dir := DirAccess.open(TOKEN_ASSETS_DIR)
	if dir == null:
		return out
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while not file_name.is_empty():
		if not dir.current_is_dir() and file_name.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp"]:
			out.append(TOKEN_ASSETS_DIR + file_name)
		file_name = dir.get_next()
	dir.list_dir_end()
	out.sort()
	return out

## Charge un portrait et le découpe en disque, prêt à coiffer un token.
## `border` teinte l'anneau extérieur (couleur du personnage).
func load_token_portrait(path: String, border: Color = Color(0.15, 0.12, 0.1), size: int = 160) -> Texture2D:
	var img := _load_rgba_image(path)
	if img == null:
		return null
	# Cadre carré centré (meilleur pour les portraits en pied).
	var side := mini(img.get_width(), img.get_height())
	var ox := (img.get_width() - side) / 2
	var oy := maxi(0, (img.get_height() - side) / 5)  # un peu vers le haut (visage)
	img = img.get_region(Rect2i(ox, oy, side, side))
	img.resize(size, size, Image.INTERPOLATE_LANCZOS)
	var half := float(size) * 0.5
	for y in range(size):
		for x in range(size):
			var dx := (float(x) - half) / half
			var dy := (float(y) - half) / half
			var d := sqrt(dx * dx + dy * dy)
			if d > 1.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
			elif d > 0.86:
				img.set_pixel(x, y, border)
	return ImageTexture.create_from_image(img)

## Détourages déjà calculés, indexés par « chemin@hauteur ». Le découpage est
## une boucle par pixel : sans ce cache, chaque rendu de liste de groupe ou de
## journal le refaisait pour tous les portraits.
var _token_cutout_cache: Dictionary = {}

## Découpe en pied pour le diorama. Si le PNG a déjà de l'alpha, on le garde
## (évite de percer les habits sombres). Sinon détourage du fond depuis les bords.
func load_token_cutout(path: String, max_height: int = 256) -> Texture2D:
	var cache_key := "%s@%d" % [path, max_height]
	if _token_cutout_cache.has(cache_key):
		return _token_cutout_cache[cache_key]
	var tex := _build_token_cutout(path, max_height)
	_token_cutout_cache[cache_key] = tex
	return tex

func clear_token_cutout_cache() -> void:
	_token_cutout_cache.clear()

func _build_token_cutout(path: String, max_height: int) -> Texture2D:
	var img := _load_rgba_image(path)
	if img == null:
		return null
	var w := img.get_width()
	var h := img.get_height()
	var clear_n := 0
	for y in range(h):
		for x in range(w):
			if img.get_pixel(x, y).a < 0.05:
				clear_n += 1
	# Déjà détouré (fond transparent) → ne pas flood-fill les pixels sombres du perso.
	if clear_n < int(w * h * 0.05):
		_knockout_edge_background(img, 0.045)
	var scale := float(max_height) / float(maxi(1, h))
	var new_w := maxi(1, int(round(float(w) * scale)))
	var new_h := max_height
	img.resize(new_w, new_h, Image.INTERPOLATE_LANCZOS)
	_harden_cutout_alpha(img, 0.40)
	return ImageTexture.create_from_image(img)

## Opaque ou transparent — jamais semi-transparent (évite le fantôme sur la carte).
func _harden_cutout_alpha(img: Image, keep_threshold: float = 0.4) -> void:
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var c := img.get_pixel(x, y)
			if c.a >= keep_threshold:
				c.a = 1.0
				img.set_pixel(x, y, c)
			elif c.a > 0.02 and (c.r + c.g + c.b) > 0.08:
				# Anti-alias / trou sombre du perso → opaque, pas transparent.
				c.a = 1.0
				img.set_pixel(x, y, c)
			else:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	_fill_cutout_interior_holes(img)

## Bouche les trous intérieurs : tout transparent non relié aux bords = trou dans le perso.
func _fill_cutout_interior_holes(img: Image) -> void:
	var w := img.get_width()
	var h := img.get_height()
	if w < 3 or h < 3:
		return
	var outside := PackedByteArray()
	outside.resize(w * h)
	outside.fill(0)
	var queue: Array[Vector2i] = []
	for x in range(w):
		queue.append(Vector2i(x, 0))
		queue.append(Vector2i(x, h - 1))
	for y in range(h):
		queue.append(Vector2i(0, y))
		queue.append(Vector2i(w - 1, y))
	var head := 0
	while head < queue.size():
		var p: Vector2i = queue[head]
		head += 1
		if p.x < 0 or p.y < 0 or p.x >= w or p.y >= h:
			continue
		var idx := p.y * w + p.x
		if outside[idx] != 0:
			continue
		if img.get_pixel(p.x, p.y).a >= 0.5:
			continue
		outside[idx] = 1
		queue.append(Vector2i(p.x + 1, p.y))
		queue.append(Vector2i(p.x - 1, p.y))
		queue.append(Vector2i(p.x, p.y + 1))
		queue.append(Vector2i(p.x, p.y - 1))
	for y in range(h):
		for x in range(w):
			var idx := y * w + x
			if outside[idx] != 0:
				continue
			if img.get_pixel(x, y).a >= 0.5:
				continue
			# Trou intérieur : moyenne des voisins opaques.
			var op := 0
			var ar := 0.0
			var ag := 0.0
			var ab := 0.0
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					var nx := x + dx
					var ny := y + dy
					if nx < 0 or ny < 0 or nx >= w or ny >= h:
						continue
					var n := img.get_pixel(nx, ny)
					if n.a < 0.5:
						continue
					op += 1
					ar += n.r
					ag += n.g
					ab += n.b
			if op > 0:
				img.set_pixel(x, y, Color(ar / float(op), ag / float(op), ab / float(op), 1.0))
			else:
				img.set_pixel(x, y, Color(0.15, 0.12, 0.1, 1.0))

## Remplit en transparent uniquement le fond sombre relié aux bords de l'image.
func _knockout_edge_background(img: Image, threshold: float = 0.12) -> void:
	var w := img.get_width()
	var h := img.get_height()
	if w <= 0 or h <= 0:
		return
	var visited := PackedByteArray()
	visited.resize(w * h)
	visited.fill(0)
	var queue: Array[Vector2i] = []
	for x in range(w):
		queue.append(Vector2i(x, 0))
		queue.append(Vector2i(x, h - 1))
	for y in range(h):
		queue.append(Vector2i(0, y))
		queue.append(Vector2i(w - 1, y))
	var head := 0
	while head < queue.size():
		var p: Vector2i = queue[head]
		head += 1
		if p.x < 0 or p.y < 0 or p.x >= w or p.y >= h:
			continue
		var idx := p.y * w + p.x
		if visited[idx] != 0:
			continue
		visited[idx] = 1
		var c := img.get_pixel(p.x, p.y)
		if c.a < 0.05:
			continue
		if c.r > threshold or c.g > threshold or c.b > threshold:
			continue
		img.set_pixel(p.x, p.y, Color(0, 0, 0, 0))
		queue.append(Vector2i(p.x + 1, p.y))
		queue.append(Vector2i(p.x - 1, p.y))
		queue.append(Vector2i(p.x, p.y + 1))
		queue.append(Vector2i(p.x, p.y - 1))

func _load_rgba_image(path: String) -> Image:
	var raw := path.strip_edges()
	if raw.is_empty():
		return null
	var resolved := raw
	if raw.begins_with("res://") or raw.begins_with("user://"):
		resolved = ProjectSettings.globalize_path(raw)
	var img := Image.new()
	if img.load(resolved) != OK:
		# Dernier recours : fichier res:// via FileAccess (évite CompressedTexture2D).
		if raw.begins_with("res://") and FileAccess.file_exists(raw):
			var bytes := FileAccess.get_file_as_bytes(raw)
			if bytes.is_empty() or img.load_png_from_buffer(bytes) != OK:
				return null
		else:
			return null
	img.convert(Image.FORMAT_RGBA8)
	return img

func get_image_pixel_size(source_path: String) -> Vector2i:
	var img := _load_rgba_image(source_path)
	if img == null:
		return Vector2i.ZERO
	return Vector2i(img.get_width(), img.get_height())

func suggest_cells_from_image(source_path: String, grid_px: int = 70) -> Vector2i:
	var px := get_image_pixel_size(source_path)
	if px == Vector2i.ZERO:
		return Vector2i(20, 14)
	var gs := maxi(20, grid_px)
	return Vector2i(clampi(int(roundf(float(px.x) / float(gs))), 4, 96), clampi(int(roundf(float(px.y) / float(gs))), 4, 96))

func clear_background_image(map_id: String) -> void:
	for i in range(maps.size()):
		if maps[i].get("id") == map_id:
			maps[i]["backgroundImage"] = ""
			save_maps()
			return

func import_elevation_overlay(map_id: String, source_path: String) -> String:
	if map_id.is_empty() or source_path.is_empty():
		return ""
	if not FileAccess.file_exists(source_path):
		return ""
	DirAccess.make_dir_recursive_absolute(MAP_ASSETS_DIR)
	var ext := source_path.get_extension().to_lower()
	if ext.is_empty():
		ext = "png"
	var dest := "%s%s-elev-%d.%s" % [MAP_ASSETS_DIR, map_id, Time.get_unix_time_from_system(), ext]
	var src := FileAccess.open(source_path, FileAccess.READ)
	if not src:
		return ""
	var dst := FileAccess.open(dest, FileAccess.WRITE)
	if not dst:
		return ""
	dst.store_buffer(src.get_buffer(src.get_length()))
	for i in range(maps.size()):
		if maps[i].get("id") == map_id:
			var map: Dictionary = ensure_map_schema(maps[i])
			if not map.has("elevationLayers"):
				map["elevationLayers"] = []
			var layers: Array = map.get("elevationLayers", [])
			layers.append({
				"image": dest,
				"opacity": 0.92,
				"elevation": 0.18,
				"offset": {"x": 0, "y": 0},
				"mapWidth": int(map.get("width", 16)),
				"mapHeight": int(map.get("height", 12)),
			})
			map["elevationLayers"] = layers
			map["renderMode"] = RENDER_MODE_COMPLEX
			maps[i] = map
			save_maps()
			return dest
	return dest

func load_background_texture(map_data: Dictionary) -> Texture2D:
	var path: String = str(map_data.get("backgroundImage", "")).strip_edges()
	if path.is_empty():
		return null
	# Toujours le PNG source (user:// ou res://), jamais la CompressedTexture2D
	# importée — sinon detect_3d/compress peut dégrader l'illustration.
	var img := _load_rgba_image(path)
	if img == null:
		return null
	# Pas de mipmaps : un fond illustré upscalé devient flou avec les mips.
	return ImageTexture.create_from_image(img)

func generate_tile_texture(map_data: Dictionary, grid_cfg: Dictionary = {}) -> Texture2D:
	var cfg := grid_cfg if not grid_cfg.is_empty() else get_grid_config(map_data)
	var gs := int(cfg.get("size", 70))
	var w: int = maxi(1, int(map_data.get("width", 16)))
	var h: int = maxi(1, int(map_data.get("height", 12)))
	var img := Image.create(w * gs, h * gs, false, Image.FORMAT_RGBA8)
	for y in range(h):
		for x in range(w):
			var idx := y * w + x
			var tile_id: String = "floor"
			var tiles: Array = map_data.get("tiles", [])
			if idx < tiles.size():
				tile_id = str(tiles[idx])
			var col := get_tile_color(map_data, tile_id)
			for py in range(gs):
				for px in range(gs):
					img.set_pixel(x * gs + px, y * gs + py, col)
	return ImageTexture.create_from_image(img)

func get_effect_preset_list() -> Array:
	return ["fire", "smoke", "magic", "rain"]

func create_blank_map(title: String, roster: String, map_kind: String) -> Dictionary:
	var is_world := map_kind == "world"
	var w: int = 48 if is_world else 16
	var h: int = 32 if is_world else 12
	# Terrain de départ cohérent avec la palette : plaines pour le monde,
	# herbe pour un extérieur, rue pour l'enquête. (L'ancien défaut remplissait
	# le monde d'herbe — terrain local — et les intérieurs de « floor ».)
	var fill_tile := "plains"
	if not is_world:
		fill_tile = "street" if roster == "investigation" else "grass"
	var tiles: Array = []
	tiles.resize(w * h)
	tiles.fill(fill_tile)
	var map := ensure_map_schema({
		"id": generate_id("map"),
		"title": title,
		"description": "",
		"roster": roster,
		"mapKind": map_kind,
		"renderMode": RENDER_MODE_SIMPLE,
		"scenarioId": "",
		"status": "draft",
		"width": w,
		"height": h,
		"tiles": tiles,
		"markers": [],
		"locationLinks": [],
		# Une carte locale neuve n'est pas noircie par le brouillard par défaut ;
		# le monde, lui, se découvre (fog activé explicitement).
		"fogEnabled": is_world,
	})
	maps.append(map)
	save_maps()
	return map

# ===========================================================================
# Carte simple illustrée par image IA (fond plein cadre + lieux interactifs)
# ===========================================================================
#
# Une carte simple peut remplacer ses tuiles par une illustration générée par
# une IA externe (PNG/JPG importé). Compatibilité stricte : tant que
# `groundMode` n'est pas "illustrated", tout le rendu existant est conservé.
# Les lieux gardent leurs champs plats (interactionType, interactionText, ...).

func is_illustrated_simple(map_data: Dictionary) -> bool:
	if map_data.is_empty():
		return false
	if get_render_mode(map_data) == RENDER_MODE_COMPLEX:
		return false
	return str(map_data.get("groundMode", "")).strip_edges().to_lower() == GROUND_MODE_ILLUSTRATED

func get_simple_background_path(map_data: Dictionary) -> String:
	if not is_illustrated_simple(map_data):
		return ""
	return str(map_data.get("backgroundImage", "")).strip_edges()

## Pixels de l'image par case : `cellPixels`, sinon `grid.size`, sinon 70.
func get_simple_cell_pixels(map_data: Dictionary) -> int:
	var pixels := int(map_data.get("cellPixels", 0))
	if pixels <= 0:
		pixels = int(get_grid_config(map_data).get("size", DEFAULT_CELL_PIXELS))
	return maxi(20, pixels)

## Texture du fond illustré, décodée UNE fois puis mise en cache (chemin+mtime).
## Ne jamais appeler plusieurs fois par frame : le cache renvoie la même texture.
func get_background_texture(map_data: Dictionary) -> Texture2D:
	var path := str(map_data.get("backgroundImage", "")).strip_edges()
	if path.is_empty():
		return null
	var mtime := 0
	if FileAccess.file_exists(path):
		mtime = int(FileAccess.get_modified_time(path))
	var key := "%s|%d" % [path, mtime]
	if _background_texture_cache.has(key):
		return _background_texture_cache[key]
	var texture := load_background_texture(map_data)
	if texture == null:
		return null
	# Une seule entrée par chemin : purge des versions périmées (fichier réimporté).
	for old_key_variant in _background_texture_cache.keys():
		var old_key := str(old_key_variant)
		if old_key.begins_with(path + "|") and old_key != key:
			_background_texture_cache.erase(old_key)
	_background_texture_cache[key] = texture
	return texture

## Vide le cache des fonds (import/écrasement d'une image hors mtime).
func clear_background_texture_cache() -> void:
	_background_texture_cache.clear()

## Importe une image IA comme fond de carte simple illustrée.
## Copie le fichier vers user://map_assets/<map_id>-ia.<ext>, met à jour les
## dimensions de la grille (via suggest_cells_from_image) et redimensionne les
## tuiles sans détruire leur contenu. NE force PAS le mode complexe.
## Retour : {ok, path, width, height, cellPixels, error}.
func set_simple_background(map_id: String, source_path: String, cell_pixels: int = 0) -> Dictionary:
	var result := {
		"ok": false, "path": "", "width": 0, "height": 0,
		"cellPixels": int(cell_pixels), "error": "",
	}
	if map_id.is_empty():
		result["error"] = "map_id vide"
		return result
	if source_path.is_empty() or not FileAccess.file_exists(source_path):
		result["error"] = "image introuvable : %s" % source_path
		return result
	var map := get_by_id(map_id)
	if map.is_empty():
		result["error"] = "carte inconnue : %s" % map_id
		return result
	var pixels := int(cell_pixels)
	if pixels <= 0:
		pixels = get_simple_cell_pixels(map)
	DirAccess.make_dir_recursive_absolute(MAP_ASSETS_DIR)
	var ext := source_path.get_extension().to_lower()
	if ext.is_empty():
		ext = "png"
	var dest := "%s%s-ia.%s" % [MAP_ASSETS_DIR, map_id, ext]
	if not _copy_asset_file(source_path, dest):
		result["error"] = "copie impossible vers %s" % dest
		return result
	var cells := suggest_cells_from_image(dest, pixels)
	var old_w := int(map.get("width", 0))
	var old_h := int(map.get("height", 0))
	var old_tiles: Array = map.get("tiles", []) if typeof(map.get("tiles", [])) == TYPE_ARRAY else []
	var fill_tile := "plains" if is_world_map(map) else "grass"
	map["backgroundImage"] = dest
	map["groundMode"] = GROUND_MODE_ILLUSTRATED
	map["cellPixels"] = pixels
	map["width"] = cells.x
	map["height"] = cells.y
	map["tiles"] = _resize_tiles_preserving(old_tiles, old_w, old_h, cells.x, cells.y, fill_tile)
	var grid := get_grid_config(map).duplicate(true)
	grid["size"] = pixels
	if not grid.has("show"):
		grid["show"] = false
	map["grid"] = grid
	# Carte simple : renderMode reste inchangé (surtout pas "complex").
	update_map(map)
	clear_background_texture_cache()
	result["ok"] = true
	result["path"] = dest
	result["width"] = cells.x
	result["height"] = cells.y
	result["cellPixels"] = pixels
	return result

## Revient au fond tuilé (les dimensions et le contenu des tuiles sont gardés).
func clear_simple_background(map_id: String) -> void:
	var map := get_by_id(map_id)
	if map.is_empty():
		return
	map["groundMode"] = GROUND_MODE_TILES
	map["backgroundImage"] = ""
	update_map(map)
	clear_background_texture_cache()

## Nouvelle carte simple vide prête à recevoir un fond IA (éditeur/Hub).
func create_illustrated_map(title: String, roster: String, map_kind: String = "local") -> Dictionary:
	var is_world := map_kind == "world"
	var w: int = 48 if is_world else 20
	var h: int = 32 if is_world else 14
	var tiles: Array = []
	tiles.resize(w * h)
	tiles.fill("plains" if is_world else "grass")
	var grid := DEFAULT_GRID_CONFIG.duplicate(true)
	grid["size"] = DEFAULT_CELL_PIXELS
	grid["show"] = false
	var map := ensure_map_schema({
		"id": generate_id("map"),
		"title": title,
		"description": "",
		"roster": roster,
		"mapKind": map_kind,
		"renderMode": RENDER_MODE_SIMPLE,
		"scenarioId": "",
		"status": "draft",
		"width": w,
		"height": h,
		"tiles": tiles,
		"markers": [],
		"locationLinks": [],
		"props": [],
		"areas": [],
		"backgroundImage": "",
		"groundMode": GROUND_MODE_ILLUSTRATED,
		"cellPixels": DEFAULT_CELL_PIXELS,
		"showGrid": false,
		"fogEnabled": false,
		"parentMapId": "",
		"grid": grid,
		"playDefaults": DEFAULT_PLAY_DEFAULTS.duplicate(true),
		"schemaVersion": SCHEMA_VERSION,
	})
	maps.append(map)
	save_maps()
	return map

## Interaction d'un lieu au format normalisé (cf. MapInteraction.sanitize).
func get_area_interaction(area: Dictionary) -> Dictionary:
	return MapInteractionScript.sanitize(area)

## Vrai si un clic sur ce lieu doit déclencher une interaction.
func area_interaction_active(area: Dictionary) -> bool:
	if area.is_empty():
		return false
	return MapInteractionScript.is_active(get_area_interaction(area))

## Copie binaire d'un fichier (crée le dossier de destination au besoin).
func _copy_asset_file(source_path: String, dest_path: String) -> bool:
	var src := FileAccess.open(source_path, FileAccess.READ)
	if src == null:
		return false
	var bytes := src.get_buffer(src.get_length())
	src.close()
	var dst := FileAccess.open(dest_path, FileAccess.WRITE)
	if dst == null:
		return false
	dst.store_buffer(bytes)
	dst.close()
	return true

## Redimensionne un tableau de tuiles row-major en conservant les cases communes.
func _resize_tiles_preserving(tiles: Array, old_w: int, old_h: int, new_w: int, new_h: int, fill_tile: String) -> Array:
	var out: Array = []
	out.resize(new_w * new_h)
	out.fill(fill_tile)
	if old_w <= 0 or old_h <= 0:
		return out
	for y in range(mini(old_h, new_h)):
		for x in range(mini(old_w, new_w)):
			var old_idx := y * old_w + x
			if old_idx < tiles.size():
				out[y * new_w + x] = tiles[old_idx]
	return out

func delete_map(map_id: String) -> void:
	if map_id.is_empty() or is_demo_map_id(map_id):
		return
	maps = maps.filter(func(m): return m.get("id", "") != map_id)
	save_maps()

func update_map(map_data: Dictionary) -> void:
	var map_id: String = map_data.get("id", "")
	if map_id.is_empty():
		return
	map_data = ensure_map_schema(map_data)
	for i in range(maps.size()):
		if maps[i].get("id") == map_id:
			maps[i] = map_data
			save_maps()
			return

func get_tile_palette(map_data: Dictionary) -> Dictionary:
	var kind := "local"
	if map_data.get("roster") == "investigation":
		kind = "investigation"
	elif is_world_map(map_data):
		kind = "world"
	if _tile_defs.has(kind):
		return _tile_defs[kind]
	return {}

func get_editor_marker_types(map_data: Dictionary) -> Array:
	if is_world_map(map_data):
		return ["capital", "city", "dungeon", "quest", "camp", "ruin", "danger"]
	if map_data.get("roster") == "investigation":
		return ["detective", "suspect", "evidence", "witness", "crime", "poi", "danger"]
	return ["npc", "poi", "danger", "treasure", "exit"]

const MERGEABLE_MARKER_TYPES := ["city", "capital", "camp", "ruin", "dungeon"]

func is_mergeable_marker(marker_type: String) -> bool:
	return marker_type in MERGEABLE_MARKER_TYPES

func get_local_maps_for_linking(roster: String) -> Array:
	var result: Array = []
	for m in maps:
		if is_world_map(m):
			continue
		if roster == "investigation":
			if m.get("roster", "") != "investigation":
				continue
		elif m.get("roster", "") == "investigation":
			continue
		result.append(m)
	result.sort_custom(func(a, b): return str(a.get("title", "")).to_lower() < str(b.get("title", "")).to_lower())
	return result

func get_world_maps_for_roster(roster: String) -> Array:
	var result: Array = []
	for m in maps:
		if not is_world_map(m):
			continue
		if roster == "investigation":
			if m.get("roster", "") != "investigation":
				continue
		elif m.get("roster", "") == "investigation":
			continue
		result.append(m)
	result.sort_custom(func(a, b): return str(a.get("title", "")).to_lower() < str(b.get("title", "")).to_lower())
	return result

func get_world_links_to_map(local_map_id: String) -> Array:
	var result: Array = []
	if local_map_id.is_empty():
		return result
	for m in maps:
		if not is_world_map(m):
			continue
		for link in m.get("locationLinks", []):
			if link.get("targetMapId", "") == local_map_id:
				result.append({
					"worldMapId": m.get("id", ""),
					"worldTitle": m.get("title", "Carte monde"),
					"x": link.get("x", 0),
					"y": link.get("y", 0),
					"label": link.get("label", ""),
				})
	return result

func get_location_link_at(map_data: Dictionary, x: int, y: int) -> Dictionary:
	for link in map_data.get("locationLinks", []):
		if link.get("x") == x and link.get("y") == y:
			return link
	return {}

func _load_default_maps() -> Array:
	return _build_demo_catalog()

const VILLAGE_PNG := "res://assets/maps/valbois_village.png"
const PLACE_PNG := "res://assets/maps/place_du_marche.png"
const VILLAGE_NIGHT_PNG := "res://assets/maps/valbois_village_night.png"
const PLACE_NIGHT_PNG := "res://assets/maps/place_du_marche_night.png"

func _build_demo_catalog() -> Array:
	var list: Array = []
	list.append(ensure_map_schema(_brumeval_cemetery_map()))
	list.append(ensure_map_schema(_village_simple_demo_map()))
	list.append(ensure_map_schema(_simple_world_demo_map()))
	list.append(ensure_map_schema(_auberge_simple_demo_map()))
	list.append(ensure_map_schema(_valbois_illustrated_demo_map()))

	var village_src := ProjectSettings.globalize_path(VILLAGE_PNG)
	var place_src := ProjectSettings.globalize_path(PLACE_PNG)
	var cells_v := suggest_cells_from_image(village_src, 70) if FileAccess.file_exists(village_src) else Vector2i(24, 16)
	var cells_p := suggest_cells_from_image(place_src, 70) if FileAccess.file_exists(place_src) else Vector2i(20, 14)

	var village := ensure_map_schema({
		"id": "demo-valbois-village",
		"title": "Valbois — Village de l'Ouest",
		"description": "Carte complexe illustrée — cliquez la Place du Marché pour zoomer.",
		"roster": "general",
		"mapKind": "local",
		"renderMode": RENDER_MODE_COMPLEX,
		"renderStyle": "dd2_hybrid",
		"scenarioId": "demo-valbois",
		"width": cells_v.x,
		"height": cells_v.y,
		"tiles": [],
		"markers": [],
		"locationLinks": [],
		"areas": _valbois_village_areas(cells_v),
		"fogEnabled": false,
		"parentMapId": "",
		"schemaVersion": SCHEMA_VERSION,
	})
	var tiles_v: Array = []
	tiles_v.resize(cells_v.x * cells_v.y)
	tiles_v.fill("grass")
	village["tiles"] = tiles_v
	var grid_v: Dictionary = get_grid_config(village).duplicate(true)
	grid_v["show"] = false
	village["grid"] = grid_v
	village["atmosphere"] = {"enabled": false, "tint": "#1a1410", "opacity": 0.0, "vignette": 0.0}
	village["backgroundImage"] = VILLAGE_PNG
	village["backgroundImageNight"] = VILLAGE_NIGHT_PNG
	var village_light: Dictionary = get_lighting_config(village).duplicate(true)
	village_light["nightMode"] = false
	village_light["nightAmbient"] = 0.22
	village["lighting"] = village_light
	var village_tokens: Array = [{
		"id": "tok-kael",
		"x": float(cells_v.x) * 0.28,
		"y": float(cells_v.y) * 0.38,
		"kind": "member",
		"memberId": "char-kael",
		"label": "Kael",
		"scale": 1.0,
	}]
	for npc in _valbois_village_npcs(cells_v):
		village_tokens.append(_valbois_npc_token(npc))
	village["playDefaults"] = {
		"tokens": village_tokens,
		"effects": [], "zones": [], "fogRevealed": [], "lightRevealed": [], "viewState": {},
	}
	list.append(village)

	var place := ensure_map_schema({
		"id": "demo-valbois-place",
		"title": "Place du Marché",
		"description": "Détail de la Place du Marché — tokens, lieux, Kael.",
		"roster": "general",
		"mapKind": "local",
		"renderMode": RENDER_MODE_COMPLEX,
		"renderStyle": "dd2_hybrid",
		"scenarioId": "demo-valbois",
		"width": cells_p.x,
		"height": cells_p.y,
		"tiles": [],
		"markers": [],
		"locationLinks": [],
		"areas": _valbois_place_areas(cells_p),
		"fogEnabled": false,
		"parentMapId": "demo-valbois-village",
		"schemaVersion": SCHEMA_VERSION,
	})
	var tiles_p: Array = []
	tiles_p.resize(cells_p.x * cells_p.y)
	tiles_p.fill("floor")
	place["tiles"] = tiles_p
	var grid_p: Dictionary = get_grid_config(place).duplicate(true)
	grid_p["show"] = false
	place["grid"] = grid_p
	place["atmosphere"] = {"enabled": false, "tint": "#1a1410", "opacity": 0.0, "vignette": 0.0}
	place["backgroundImage"] = PLACE_PNG
	place["backgroundImageNight"] = PLACE_NIGHT_PNG
	var place_light: Dictionary = get_lighting_config(place).duplicate(true)
	place_light["nightMode"] = false
	place_light["nightAmbient"] = 0.22
	place["lighting"] = place_light
	var place_tokens: Array = [{
		"id": "tok-kael-place",
		"x": float(cells_p.x) * 0.50,
		"y": float(cells_p.y) * 0.55,
		"kind": "member",
		"memberId": "char-kael",
		"label": "Kael",
		"scale": 1.0,
	}]
	for npc in _valbois_place_npcs(cells_p):
		place_tokens.append(_valbois_npc_token(npc))
	place["playDefaults"] = {
		"tokens": place_tokens,
		"effects": [], "zones": [], "fogRevealed": [], "lightRevealed": [], "viewState": {},
	}
	list.append(place)

	maps = list
	var portrait_src := ProjectSettings.globalize_path("res://assets/portraits/voleur_kael.png")
	var portrait_dest := import_token_image(portrait_src) if FileAccess.file_exists(portrait_src) else ""
	if portrait_dest.is_empty():
		portrait_dest = "res://assets/portraits/voleur_kael.png"
	for m in maps:
		var pd: Dictionary = m.get("playDefaults", {})
		for tok_variant in pd.get("tokens", []):
			if tok_variant is Dictionary and str(tok_variant.get("memberId", "")) == "char-kael":
				tok_variant["image"] = portrait_dest
				tok_variant["label"] = "Kael"
	# Ré-importe systématiquement les PNG HD du projet → user:// (écrase un
	# vieux cache JPEG/basse résidu).
	if FileAccess.file_exists(village_src):
		import_background_image("demo-valbois-village", village_src)
	if FileAccess.file_exists(place_src):
		import_background_image("demo-valbois-place", place_src)
	return maps

## Cimetière de Brumeval : sol texturé, décors PNG, quelques jetons — pas d'emojis.
func _brumeval_cemetery_map() -> Dictionary:
	var w := 16
	var h := 12
	var tiles := _brumeval_cemetery_tiles(w, h)
	var tokens: Array = []
	for npc in _brumeval_on_map_npcs():
		var image := get_character_sprite_path(str(npc.role), str(npc.name))
		var tok := {
			"id": "tok-npc-%s" % str(npc.id),
			"x": float(npc.x),
			"y": float(npc.y),
			"kind": "npc",
			"markerType": "npc",
			"label": str(npc.name),
			"role": str(npc.role),
			"scale": 1.0,
		}
		if not image.is_empty():
			tok["image"] = image
		tokens.append(tok)
	var door := "res://data/props/objects/porte_bois.png"
	var props: Array = _brumeval_cemetery_props()
	if is_usable_sprite(door):
		props.append(_map_prop("prop-porte", door, 1.0, 5.0, 1.15, 1.35))
	return {
		"id": "demo-crypte-brumeval",
		"title": "Brumeval — Cimetière",
		"description": "Cimetière villageois de la quête « La Crypte Oubliée ».",
		"scenarioId": "demo-crypte",
		"renderMode": RENDER_MODE_SIMPLE,
		"mapKind": "local",
		"roster": "general",
		"parentMapId": "",
		"width": w,
		"height": h,
		"tiles": tiles,
		"markers": [],
		"locationLinks": [],
		"props": props,
		"areas": [
			{
				"id": "area-exit-village",
				"x": 1.0, "y": 5.0, "w": 1.2, "h": 1.2,
				"label": "",
				"category": "exit",
				"icon": "",
				"showCallout": false,
				"targetMapId": "",
			},
			{
				"id": "area-crypte",
				"x": 10.5, "y": 3.0, "w": 2.4, "h": 2.2,
				"label": "",
				"category": "poi",
				"icon": "",
				"showCallout": false,
				"targetMapId": "",
			},
		],
		"fogEnabled": false,
		"playDefaults": {
			"tokens": tokens,
			"effects": [], "zones": [], "fogRevealed": [], "lightRevealed": [], "viewState": {},
		},
	}

func _brumeval_cemetery_tiles(w: int, h: int) -> Array:
	var tiles: Array = []
	tiles.resize(w * h)
	for y in range(h):
		for x in range(w):
			var id := "grass"
			if x == 0 or y == 0 or x == w - 1 or y == h - 1:
				id = "forest"
			elif y == 5 and x >= 1 and x <= 12:
				id = "road"
			elif x >= 3 and x <= 5 and y >= 2 and y <= 3:
				id = "water"
			elif x >= 9 and x <= 12 and y >= 2 and y <= 4:
				id = "stone"
			elif x >= 10 and x <= 12 and y >= 8 and y <= 9:
				id = "stone"
			tiles[y * w + x] = id
	return tiles

func _brumeval_cemetery_props() -> Array:
	var chapel := "res://data/props/buildings/temple_eliandre.png"
	if not is_usable_sprite(chapel):
		chapel = "res://data/props/buildings/temple_pierre.png"
	return [
		_map_prop("prop-chapelle", chapel, 10.6, 2.7, 3.0, 3.0),
		_map_prop("prop-arbre-n", "res://data/props/nature/arbre_valbois.png", 4.2, 1.6, 2.2, 2.2),
		_map_prop("prop-chene", "res://data/props/nature/chene_isole.png", 7.2, 8.6, 2.0, 2.2),
		_map_prop("prop-sapin", "res://data/props/nature/sapin.png", 13.2, 6.4, 1.8, 2.4),
		_map_prop("prop-arbre-s", "res://data/props/nature/arbre_valbois.png", 2.4, 9.2, 2.0, 2.0),
		_map_prop("prop-fleurs", "res://data/props/nature/fleurs_sauvages.png", 6.4, 3.6, 1.4, 1.2),
		_map_prop("prop-foin", "res://data/props/nature/tas_foin.png", 12.4, 8.6, 1.5, 1.3),
		_map_prop("prop-panneau", "res://data/props/objects/panneau_bois.png", 2.3, 4.2, 1.0, 1.2),
		_map_prop("prop-fontaine", "res://data/props/objects/fontaine.png", 7.6, 6.6, 1.4, 1.4),
		_map_prop("prop-puits", "res://data/props/objects/puits.png", 5.4, 8.2, 1.3, 1.5),
		_map_prop("prop-buisson", "res://data/props/nature/buisson.png", 8.6, 4.6, 1.2, 1.1),
		_map_prop("prop-rocher", "res://data/props/nature/rocher.png", 4.8, 7.0, 1.1, 1.0),
		_map_prop("prop-torche", "res://data/props/objects/torche.png", 9.2, 4.2, 0.7, 1.0),
	]

func _map_prop(id: String, asset: String, x: float, y: float, pw: float, ph: float) -> Dictionary:
	return {
		"id": id,
		"asset": asset,
		"x": x, "y": y, "w": pw, "h": ph,
		"hidden": false,
		"display": {"opacity": 1.0},
	}

# ===========================================================================
# Démo « Village 2D simple » — vitrine du rendu tuilé (cible RPG Maker/DS)
# ===========================================================================
#
# Une seule carte locale qui exerce tout le mode simple : rivière + berges,
# pont, place pavée, commerces, bâtiments, décors, PNJ, lieux cliquables et
# marqueurs. Elle sert de capture de référence et de terrain d'essai visuel.

const SHOWCASE_MAP_ID := "demo-village-simple"
const SHOWCASE_MAP_W := 36
const SHOWCASE_MAP_H := 24

func _village_simple_demo_map() -> Dictionary:
	var w := SHOWCASE_MAP_W
	var h := SHOWCASE_MAP_H
	var tokens: Array = []
	for npc in _village_simple_demo_npcs():
		tokens.append(_valbois_npc_token(npc))
	return ensure_map_schema({
		"id": SHOWCASE_MAP_ID,
		"title": "Valbois — Bourg (2D simple)",
		"description": "Carte simple 2D : place pavée, rivière, pont, commerces et PNJ — vitrine du rendu tuilé.",
		"roster": "general",
		"mapKind": "local",
		"renderMode": RENDER_MODE_SIMPLE,
		"scenarioId": "demo-valbois",
		"width": w,
		"height": h,
		"tiles": _village_simple_demo_tiles(w, h),
		"markers": [
			{"x": 34, "y": 21, "type": "exit", "label": "Chemin de la forêt"},
			{"x": 18, "y": 12, "type": "poi", "label": "Fontaine"},
			{"x": 27, "y": 18, "type": "poi", "label": "Temple d'Éliandre"},
			{"x": 32, "y": 3, "type": "danger", "label": "Camp de bandits"},
			{"x": 10, "y": 4, "type": "treasure", "label": "Réserve du moulin"},
		],
		"locationLinks": [],
		"props": _village_simple_demo_props(),
		"areas": [
			{"id": "area-place", "x": 18.5, "y": 12.5, "w": 7.0, "h": 7.0, "shape": "rect", "category": "poi", "label": "Place du Bourg", "showCallout": true, "targetMapId": ""},
			{"id": "area-auberge", "x": 12.0, "y": 7.0, "w": 4.0, "h": 4.0, "shape": "rect", "category": "building", "label": "Auberge du Cerf", "showCallout": true, "targetMapId": "demo-auberge-simple"},
			{"id": "area-forge", "x": 26.0, "y": 7.0, "w": 3.5, "h": 3.5, "shape": "rect", "category": "shop", "label": "Forge de Valbois", "showCallout": true, "targetMapId": ""},
			{"id": "area-temple", "x": 27.0, "y": 18.5, "w": 4.5, "h": 4.5, "shape": "rect", "category": "building", "label": "Temple d'Éliandre", "showCallout": true, "targetMapId": ""},
			{"id": "area-moulin", "x": 10.5, "y": 4.5, "w": 3.0, "h": 3.0, "shape": "rect", "category": "building", "label": "Moulin de la Brume", "showCallout": true, "targetMapId": ""},
			{"id": "area-pont", "x": 6.5, "y": 12.5, "w": 4.0, "h": 2.0, "shape": "rect", "category": "nature", "label": "Pont sur la Brume", "showCallout": true, "targetMapId": ""},
			{"id": "area-sortie", "x": 34.0, "y": 21.5, "w": 2.0, "h": 3.0, "shape": "rect", "category": "exit", "label": "Chemin de la forêt", "showCallout": true, "targetMapId": ""},
		],
		"fogEnabled": false,
		"parentMapId": "",
		"playDefaults": {
			"tokens": tokens,
			"effects": [], "zones": [], "fogRevealed": [], "lightRevealed": [], "viewState": {},
		},
		"schemaVersion": SCHEMA_VERSION,
	})

func _village_simple_demo_tiles(w: int, h: int) -> Array:
	var tiles: Array = []
	tiles.resize(w * h)
	for y in range(h):
		for x in range(w):
			var id := "grass"
			# Lisière de forêt sur tout le pourtour + coins pleins.
			if x == 0 or y == 0 or x == w - 1 or y == h - 1:
				id = "forest"
			elif (x <= 3 and y <= 3) or (x >= w - 4 and y <= 4) \
					or (x <= 3 and y >= h - 4) or (x >= w - 4 and y >= h - 3):
				id = "forest"
			elif x >= 24 and x <= 30 and y >= 2 and y <= 5:
				id = "forest"  # bosquet où campe la bande de brigands
			# Rivière verticale et ses berges de sable.
			if x >= 5 and x <= 8:
				id = "water"
			if (x == 4 or x == 9) and y > 0 and y < h - 1:
				id = "sand"
			# Routes : grand axe est-ouest (pont sur la rivière) + axe nord-sud.
			if (y == 12 or y == 13) and x > 0 and x < w - 1:
				id = "road"
			if (x == 18 or x == 19) and y > 0 and y < h - 1:
				id = "road"
			# Place pavée au centre.
			if x >= 15 and x <= 22 and y >= 9 and y <= 16:
				id = "stone"
			tiles[y * w + x] = id
	return tiles

func _village_simple_demo_props() -> Array:
	var nature := "res://data/props/nature/"
	var objects := "res://data/props/objects/"
	var buildings := "res://data/props/buildings/"
	var furniture := "res://data/props/furniture/"
	var vehicles := "res://data/props/vehicles/"
	return [
		# Bâtiments (centre de l'empreinte en cases).
		_map_prop("prop-auberge", buildings + "auberge.png", 12.0, 7.0, 4.0, 4.0),
		_map_prop("prop-forge", buildings + "forge_valbois.png", 26.0, 7.0, 3.5, 3.5),
		_map_prop("prop-temple", buildings + "temple_eliandre.png", 27.0, 18.5, 4.5, 4.5),
		_map_prop("prop-maison", buildings + "maison.png", 12.0, 18.0, 3.5, 3.5),
		_map_prop("prop-grange", buildings + "grange.png", 31.5, 18.0, 4.0, 4.0),
		_map_prop("prop-moulin", buildings + "moulin_valbois.png", 10.5, 4.5, 3.0, 3.0),
		# Place : fontaine, étals, charrettes.
		_map_prop("prop-fontaine", objects + "fontaine.png", 18.5, 12.5, 1.4, 1.4),
		_map_prop("prop-etale-1", vehicles + "etale_marche.png", 17.0, 10.5, 2.0, 1.5),
		_map_prop("prop-etale-2", vehicles + "etale_marche.png", 21.0, 10.5, 2.0, 1.5),
		_map_prop("prop-charrette", vehicles + "charrette_valbois.png", 20.5, 14.5, 2.0, 1.4),
		_map_prop("prop-brouette", vehicles + "brouette.png", 19.2, 16.4, 1.2, 1.0),
		_map_prop("prop-banc-1", furniture + "banc.png", 16.5, 15.8, 1.3, 0.7),
		_map_prop("prop-banc-2", furniture + "banc.png", 20.5, 15.8, 1.3, 0.7),
		_map_prop("prop-puits", objects + "puits.png", 14.5, 15.5, 1.4, 1.5),
		# Autour de l'auberge.
		_map_prop("prop-tonneau-1", furniture + "tonneau.png", 14.4, 9.6, 0.9, 1.0),
		_map_prop("prop-tonneau-2", furniture + "tonneau_valbois.png", 15.4, 9.6, 0.9, 1.0),
		_map_prop("prop-caisse", objects + "caisse.png", 15.0, 8.4, 0.9, 0.9),
		_map_prop("prop-panneau-1", objects + "panneau_bois.png", 14.6, 11.2, 1.0, 1.2),
		_map_prop("prop-panneau-2", objects + "panneau_bois.png", 22.0, 8.6, 1.0, 1.2),
		# Temple et forgeron.
		_map_prop("prop-torche-1", objects + "torche.png", 24.5, 15.8, 0.7, 1.0),
		_map_prop("prop-torche-2", objects + "torche.png", 29.5, 15.8, 0.7, 1.0),
		_map_prop("prop-coffre", furniture + "coffre_fer.png", 9.5, 16.8, 0.9, 0.9),
		_map_prop("prop-feu", objects + "feu_camp.png", 31.5, 4.5, 1.3, 1.3),
		# Végétation.
		_map_prop("prop-arbre-1", nature + "arbre_valbois.png", 2.6, 7.0, 2.2, 2.2),
		_map_prop("prop-arbre-2", nature + "arbre_valbois.png", 2.6, 17.5, 2.2, 2.2),
		_map_prop("prop-arbre-3", nature + "arbre_valbois.png", 16.0, 21.5, 2.2, 2.2),
		_map_prop("prop-arbre-4", nature + "arbre_valbois.png", 14.0, 3.0, 2.2, 2.2),
		_map_prop("prop-chene-1", nature + "chene_isole.png", 6.5, 19.5, 2.0, 2.2),
		_map_prop("prop-chene-2", nature + "chene_isole.png", 23.0, 21.5, 2.0, 2.2),
		_map_prop("prop-chene-3", nature + "chene_isole.png", 33.0, 12.5, 2.0, 2.2),
		_map_prop("prop-sapin-1", nature + "sapin.png", 33.5, 21.5, 1.8, 2.4),
		_map_prop("prop-sapin-2", nature + "sapin.png", 6.0, 2.5, 1.8, 2.4),
		_map_prop("prop-sapin-3", nature + "sapin.png", 25.0, 2.5, 1.8, 2.4),
		_map_prop("prop-sapin-4", nature + "sapin.png", 3.5, 12.0, 1.8, 2.4),
		_map_prop("prop-buisson-1", nature + "buisson.png", 3.5, 9.5, 1.2, 1.1),
		_map_prop("prop-buisson-2", nature + "buisson.png", 11.0, 8.8, 1.2, 1.1),
		_map_prop("prop-buisson-3", nature + "buisson.png", 21.0, 18.5, 1.2, 1.1),
		_map_prop("prop-buisson-4", nature + "buisson.png", 28.5, 8.5, 1.2, 1.1),
		_map_prop("prop-buisson-5", nature + "buisson.png", 9.0, 7.5, 1.2, 1.1),
		_map_prop("prop-fleurs-1", nature + "fleurs_sauvages.png", 13.5, 8.8, 1.4, 1.2),
		_map_prop("prop-fleurs-2", nature + "fleurs_sauvages.png", 22.5, 18.2, 1.4, 1.2),
		_map_prop("prop-fleurs-3", nature + "fleurs_sauvages.png", 9.5, 9.2, 1.4, 1.2),
		_map_prop("prop-fleurs-4", nature + "fleurs_sauvages.png", 29.0, 12.5, 1.4, 1.2),
		_map_prop("prop-fleurs-5", nature + "fleurs_sauvages.png", 16.5, 18.5, 1.4, 1.2),
		_map_prop("prop-rocher-1", nature + "rocher.png", 4.5, 18.5, 1.1, 1.0),
		_map_prop("prop-rocher-2", nature + "rocher.png", 8.5, 21.0, 1.1, 1.0),
		_map_prop("prop-rocher-3", nature + "rocher.png", 31.0, 10.0, 1.1, 1.0),
		_map_prop("prop-foin-1", nature + "tas_foin.png", 30.0, 14.5, 1.5, 1.3),
		_map_prop("prop-foin-2", nature + "tas_foin.png", 28.5, 5.5, 1.5, 1.3),
	]

func _village_simple_demo_npcs() -> Array:
	return [
		{"id": "aubin", "name": "Père Aubin", "role": "Informateur", "x": 14, "y": 13},
		{"id": "berthold", "name": "Garde Berthold", "role": "Garde", "x": 20, "y": 8},
		{"id": "rosa", "name": "Marchande Rosa", "role": "Marchand", "x": 18, "y": 10},
		{"id": "gaspard", "name": "Forgeron Gaspard", "role": "Forgeron", "x": 25, "y": 9},
		{"id": "myrrha", "name": "Sœur Myrrha", "role": "Prêtresse", "x": 27, "y": 16},
		{"id": "lila", "name": "Lila", "role": "Villageoise", "x": 15, "y": 14},
		{"id": "rhen", "name": "Chevalier Rhen", "role": "Chevalier", "x": 7, "y": 13},
		{"id": "brigand", "name": "Brigand masqué", "role": "Bandit", "x": 31, "y": 3},
	]

# ===========================================================================
# Démo « Carte du monde 2D simple » — navigation monde ↔ local + fog
# ===========================================================================

const SHOWCASE_WORLD_ID := "demo-valbois-monde"
const SHOWCASE_WORLD_W := 36
const SHOWCASE_WORLD_H := 24

func _simple_world_demo_map() -> Dictionary:
	var w := SHOWCASE_WORLD_W
	var h := SHOWCASE_WORLD_H
	return ensure_map_schema({
		"id": SHOWCASE_WORLD_ID,
		"title": "Valbois — Carte du monde (2D simple)",
		"description": "Carte monde tuilée : océan, côtes, plaines, collines, montagnes, marais, désert — double-clic sur Valbois pour entrer dans le bourg.",
		"roster": "general",
		"mapKind": "world",
		"renderMode": RENDER_MODE_SIMPLE,
		"scenarioId": "demo-valbois",
		"width": w,
		"height": h,
		"tiles": _simple_world_demo_tiles(w, h),
		"markers": [
			{"x": 14, "y": 12, "type": "party", "label": "Groupe"},
			{"x": 10, "y": 10, "type": "city", "label": "Valbois"},
			{"x": 18, "y": 6, "type": "dungeon", "label": "Pics du Nord"},
			{"x": 27, "y": 6, "type": "camp", "label": "Camp des marais"},
			{"x": 9, "y": 17, "type": "ruin", "label": "Ruines du Lac"},
			{"x": 30, "y": 19, "type": "danger", "label": "Désert des Murmures"},
			{"x": 13, "y": 15, "type": "quest", "label": "Quête de la Couronne"},
		],
		"locationLinks": [
			{"x": 10, "y": 10, "targetMapId": "demo-village-simple", "label": "Valbois"},
			{"x": 30, "y": 18, "targetMapId": "demo-crypte-brumeval", "label": "Brumeval"},
		],
		"props": [],
		"areas": [],
		# Carte monde : le brouillard se découvre autour du groupe.
		"fogEnabled": true,
		"parentMapId": "",
		"playDefaults": {
			"tokens": [],
			"effects": [], "zones": [], "fogRevealed": [], "lightRevealed": [], "viewState": {},
		},
		"schemaVersion": SCHEMA_VERSION,
	})

func _simple_world_demo_tiles(w: int, h: int) -> Array:
	var tiles: Array = []
	tiles.resize(w * h)
	var lake := Vector2i(9, 17)
	for y in range(h):
		for x in range(w):
			var id := "plains"
			# Océan en bordure, anneau de côte juste à l'intérieur.
			if x < 2 or y < 2 or x >= w - 2 or y >= h - 2:
				id = "ocean"
			elif x < 3 or y < 3 or x >= w - 3 or y >= h - 3:
				id = "coast"
			# Lac des Ruines.
			var lake_dist := Vector2(x - lake.x, y - lake.y).length()
			if lake_dist <= 1.6:
				id = "ocean"
			elif lake_dist <= 2.6:
				id = "coast"
			# Collines de l'ouest et du sud-est.
			if (x >= 5 and x <= 12 and y >= 5 and y <= 9) \
					or (x >= 22 and x <= 31 and y >= 12 and y <= 16):
				id = "hills"
			# Chaîne de montagnes au nord, neiges au sommet.
			if x >= 15 and x <= 20 and y >= 3 and y <= 8:
				id = "mountain"
			if x >= 16 and x <= 19 and y >= 3 and y <= 4:
				id = "snow"
			# Marais de l'est.
			if x >= 26 and x <= 31 and y >= 4 and y <= 8:
				id = "swamp"
			# Désert du sud-est.
			if x >= 26 and x <= 32 and y >= 18 and y <= 20:
				id = "desert"
			# Bourg de Valbois (nœud de navigation).
			if x >= 9 and x <= 11 and y >= 9 and y <= 11:
				id = "city"
			tiles[y * w + x] = id
	return tiles

# ===========================================================================
# Démo « Auberge du Cerf » — intérieur 2D simple, navigation lieu ↔ village
# ===========================================================================

const AUBERGE_MAP_ID := "demo-auberge-simple"
const AUBERGE_W := 16
const AUBERGE_H := 12

func _auberge_simple_demo_map() -> Dictionary:
	var w := AUBERGE_W
	var h := AUBERGE_H
	var tokens: Array = []
	for npc in [
		{"id": "corbin", "name": "Maître Corbin", "role": "Aubergiste", "x": 4, "y": 4},
		{"id": "rosa", "name": "Marchande Rosa", "role": "Marchande", "x": 11, "y": 7},
	]:
		tokens.append(_valbois_npc_token(npc))
	# Jeton du groupe : fournit la source de vision pour la démo LOS (scénario Valbois).
	tokens.append({
		"id": "tok-kael", "x": 8.0, "y": 9.0, "kind": "member", "memberId": "char-kael",
		"label": "Kael", "scale": 1.0,
	})
	return ensure_map_schema({
		"id": AUBERGE_MAP_ID,
		"title": "Valbois — Auberge du Cerf (intérieur 2D)",
		"description": "Intérieur tuilé : murs, comptoir, tables, tonneaux, lit de paille — carte enfant du bourg, ouverte depuis le lieu « Auberge du Cerf ».",
		"roster": "general",
		"mapKind": "local",
		"renderMode": RENDER_MODE_SIMPLE,
		"scenarioId": "demo-valbois",
		"width": w,
		"height": h,
		"tiles": _auberge_simple_demo_tiles(w, h),
		"markers": [
			{"x": 7, "y": 10, "type": "exit", "label": "Sortie"},
		],
		"locationLinks": [],
		"props": _auberge_simple_demo_props(),
		"areas": [
			{"id": "area-sortie-auberge", "x": 8.0, "y": 10.4, "w": 2.0, "h": 1.8, "shape": "rect", "category": "exit", "label": "Sortie vers le village", "showCallout": true, "targetMapId": "demo-village-simple"},
			{"id": "area-comptoir", "x": 4.5, "y": 4.0, "w": 4.0, "h": 1.6, "shape": "rect", "category": "poi", "label": "Comptoir", "showCallout": true, "targetMapId": ""},
		],
		"fogEnabled": true,
		"losEnabled": true,
		# Murs de ligne de vue (contour de la salle + porte au seuil).
		"walls": [
			{"id": "mur-haut", "x": 7.5, "y": 0.5, "w": 16.0, "blocksSight": true, "display": {"rotation": 0.0}},
			{"id": "mur-bas-g", "x": 3.5, "y": 10.5, "w": 7.0, "blocksSight": true, "display": {"rotation": 0.0}},
			{"id": "mur-bas-d", "x": 12.5, "y": 10.5, "w": 7.0, "blocksSight": true, "display": {"rotation": 0.0}},
			{"id": "mur-gauche", "x": 0.5, "y": 5.5, "w": 11.0, "blocksSight": true, "display": {"rotation": 90.0}},
			{"id": "mur-droit", "x": 15.5, "y": 5.5, "w": 11.0, "blocksSight": true, "display": {"rotation": 90.0}},
			{"id": "porte-auberge", "x": 8.0, "y": 10.5, "w": 2.0, "blocksSight": true, "isDoor": true, "open": false, "display": {"rotation": 0.0}},
		],
		"parentMapId": "demo-village-simple",
		"playDefaults": {
			"tokens": tokens,
			"effects": [], "zones": [], "fogRevealed": [], "lightRevealed": [], "viewState": {},
		},
		"schemaVersion": SCHEMA_VERSION,
	})

func _auberge_simple_demo_tiles(w: int, h: int) -> Array:
	var tiles: Array = []
	tiles.resize(w * h)
	for y in range(h):
		for x in range(w):
			var id := "floor"
			if x == 0 or y == 0 or x == w - 1 or y == h - 1:
				id = "wall"
			# Seuil de la porte (bas de la carte).
			elif y >= h - 2 and x >= 7 and x <= 8:
				id = "stone"
			tiles[y * w + x] = id
	return tiles

func _auberge_simple_demo_props() -> Array:
	var furniture := "res://data/props/furniture/"
	var objects := "res://data/props/objects/"
	var nature := "res://data/props/nature/"
	return [
		# Comptoir et arrière-bar.
		_map_prop("prop-comptoir-1", furniture + "table.png", 3.5, 4.0, 1.0, 1.0),
		_map_prop("prop-comptoir-2", furniture + "table.png", 4.5, 4.0, 1.0, 1.0),
		_map_prop("prop-comptoir-3", furniture + "table.png", 5.5, 4.0, 1.0, 1.0),
		_map_prop("prop-bar-tonneau-1", furniture + "tonneau.png", 3.4, 2.8, 0.9, 1.0),
		_map_prop("prop-bar-tonneau-2", furniture + "tonneau_valbois.png", 5.6, 2.8, 0.9, 1.0),
		_map_prop("prop-etagere", furniture + "etagere.png", 2.6, 2.2, 1.2, 1.2),
		# Tables et sièges.
		_map_prop("prop-table-1", furniture + "table.png", 8.5, 6.5, 1.2, 1.0),
		_map_prop("prop-chaise-1", furniture + "chaise_bois.png", 7.4, 6.5, 0.8, 0.9),
		_map_prop("prop-chaise-2", furniture + "chaise_bois.png", 9.6, 6.5, 0.8, 0.9),
		_map_prop("prop-table-2", furniture + "table.png", 11.5, 8.6, 1.2, 1.0),
		_map_prop("prop-banc-1", furniture + "banc.png", 11.5, 9.8, 1.3, 0.7),
		# Coin nuit / réserve.
		_map_prop("prop-lit", furniture + "lit_paille.png", 13.6, 2.4, 1.3, 1.4),
		_map_prop("prop-coffre", furniture + "coffre_fer.png", 13.6, 4.4, 0.9, 0.9),
		_map_prop("prop-caisse", objects + "caisse.png", 2.4, 9.4, 0.9, 0.9),
		_map_prop("prop-foin", nature + "tas_foin.png", 5.0, 10.0, 1.4, 1.2),
		# Ambiance : âtre et torches.
		_map_prop("prop-feu", objects + "feu_camp.png", 2.4, 5.6, 1.2, 1.2),
		_map_prop("prop-torche-1", objects + "torche.png", 1.4, 7.5, 0.7, 1.0),
		_map_prop("prop-torche-2", objects + "torche.png", 14.6, 7.5, 0.7, 1.0),
		_map_prop("prop-porte", objects + "porte_bois.png", 7.5, 10.6, 1.1, 1.3),
	]

# ===========================================================================
# Démo « Valbois illustrée » — fond IA plein cadre + lieux interactifs
# ===========================================================================
#
# Illustration 2048x1103 générée par une IA externe, 70 px par case => grille
# 29x16. Chaque lieu porte une interaction simple à clés plates ; la taverne
# garde un `targetMapId` vers sa carte enfant (navigation au double-clic).

const ILLUSTRATED_MAP_ID := "demo-valbois-illustre"
const ILLUSTRATED_BG := "res://assets/maps/valbois_table_map.png"
const ILLUSTRATED_CELL_PX := 70
const ILLUSTRATED_W := 29
const ILLUSTRATED_H := 16

func _valbois_illustrated_demo_map() -> Dictionary:
	var w := ILLUSTRATED_W
	var h := ILLUSTRATED_H
	var tiles: Array = []
	tiles.resize(w * h)
	# Tuiles de secours : l'image couvre la carte, elles ne servent qu'au
	# repli si l'illustration est introuvable (fallback tolérant).
	tiles.fill("grass")
	return ensure_map_schema({
		"id": ILLUSTRATED_MAP_ID,
		"title": "Valbois — Village de l'Ouest (illustré IA)",
		"description": "Carte simple illustrée par une image générée par IA : lieux cliquables (message, dé, objet, brouillard), navigation vers la taverne.",
		"roster": "general",
		"mapKind": "local",
		"renderMode": RENDER_MODE_SIMPLE,
		"renderStyle": "diorama",
		"scenarioId": "demo-valbois",
		"width": w,
		"height": h,
		"tiles": tiles,
		"markers": [],
		"locationLinks": [],
		"props": [],
		"backgroundImage": ILLUSTRATED_BG,
		"groundMode": GROUND_MODE_ILLUSTRATED,
		"cellPixels": ILLUSTRATED_CELL_PX,
		"showGrid": false,
		"fogEnabled": false,
		"parentMapId": "",
		"grid": {
			"size": ILLUSTRATED_CELL_PX,
			"opacity": 0.22,
			"color": "#ffffff",
			"enabled": true,
			"show": false,
		},
		"areas": _valbois_illustrated_areas(),
		"playDefaults": {
			"tokens": [],
			"effects": [], "zones": [], "fogRevealed": [], "lightRevealed": [], "viewState": {},
		},
		"schemaVersion": SCHEMA_VERSION,
	})

## Lieux de la démo : coordonnées approx. déduites de l'image (centre en cases
## = pixels / 70), taille = bbox dessinée du bâtiment. La fontaine est un lieu
## imbriqué dans la place : le plus petit gagne au clic (priorité testée).
func _valbois_illustrated_areas() -> Array:
	return [
		_illustrated_area(
			"area-temple-eliaudre", 14.6, 3.4, 4.4, 3.6,
			"Temple d'Éliandre", "building", "⛪",
			{
				"interactionType": "message",
				"interactionSpeaker": "Sœur Myrrha",
				"interactionText": "Les portes du temple sont ouvertes. « La Brume monte du cimetière, mon enfant. Viens prier avant la nuit. »",
			}
		),
		_illustrated_area(
			"area-place-marche", 14.3, 7.9, 6.0, 4.0,
			"Place du Marché", "poi", "⭐",
			{
				"interactionType": "message",
				"interactionSpeaker": "Marchande Rosa",
				"interactionText": "Autour de la fontaine, les étals bruissent : « Pommes de Valbois, deux pièces de cuivre ! »",
			}
		),
		_illustrated_area(
			"area-taverne-cerf", 9.6, 6.5, 4.2, 3.2,
			"Taverne du Cerf", "building", "🍺",
			{
				"interactionType": "message",
				"interactionSpeaker": "Renard le tavernier",
				"interactionText": "« Bienvenue au Cerf ! » — double-cliquez pour entrer dans la taverne.",
				"targetMapId": "demo-auberge-simple",
			}
		),
		_illustrated_area(
			"area-forge", 19.3, 3.2, 3.6, 3.0,
			"Forge", "shop", "🔨",
			{
				"interactionType": "effect",
				"interactionEffect": "show_object",
				"interactionSpeaker": "Forgeron Gaspard",
				"interactionText": "Gaspard, le forgeron, soulève un coffre de commande couvert de suie.",
				"interactionData": {
					"objectLabel": "Coffre de commande",
					"objectText": "Un coffre de fer martelé : à l'intérieur, une commande gravée d'un sceau de la Capitale.",
					"objectImage": "res://data/props/furniture/coffre_fer.png",
				},
			}
		),
		_illustrated_area(
			"area-fontaine", 14.0, 7.8, 2.2, 2.2,
			"Fontaine", "poi", "⛲",
			{
				"interactionType": "effect",
				"interactionEffect": "roll",
				"interactionSpeaker": "",
				"interactionText": "L'eau de la fontaine est claire : tentez votre chance.",
				"interactionData": {"dice": "1d20"},
			}
		),
		_illustrated_area(
			"area-epicerie", 17.7, 6.4, 3.2, 2.8,
			"Épicerie", "shop", "🧺",
			{
				"interactionType": "message",
				"interactionSpeaker": "Épicier Odo",
				"interactionText": "« Des lanternes ? Il n'en reste qu'une. La Brume a vidé mes rayons. »",
			}
		),
		_illustrated_area(
			"area-maison-maire", 24.3, 10.5, 3.6, 3.0,
			"Maison du Maire", "building", "🏛️",
			{
				"interactionType": "message",
				"interactionSpeaker": "Maire Corbin",
				"interactionText": "« Valbois a besoin de bras. Le cimetière de Brumeval n'est plus sûr. »",
			}
		),
		_illustrated_area(
			"area-sortie-capitale", 14.7, 15.0, 3.2, 1.8,
			"Chemin de la Capitale", "exit", "🚪",
			{
				"interactionType": "message",
				"interactionSpeaker": "",
				"interactionText": "Le chemin de la Capitale quitte le village vers le sud. La route est longue.",
			}
		),
	]

## Lieu illustré : champs plats `interaction*` non imbriqués (cf. MapInteraction).
func _illustrated_area(
	id: String, x: float, y: float, w: float, h: float,
	label: String, category: String, icon: String, extra: Dictionary
) -> Dictionary:
	var area := {
		"id": id,
		"x": x, "y": y, "w": w, "h": h,
		"shape": "rect",
		"label": label,
		"category": category,
		"icon": icon,
		"showCallout": true,
		"targetMapId": "",
	}
	area.merge(extra, true)
	return area

## Personnages visibles sur la carte (le reste du casting reste dans le scénario).
func _brumeval_on_map_npcs() -> Array:
	return [
		{"id": "eldric", "name": "Eldric le fossoyeur", "role": "Informateur", "x": 3, "y": 5},
		{"id": "rhen", "name": "Capitaine Rhen", "role": "Garde", "x": 2, "y": 2},
		{"id": "myrrha", "name": "Sœur Myrrha", "role": "Prêtresse", "x": 10, "y": 2},
		{"id": "tomas", "name": "Tomas", "role": "Adjoint", "x": 6, "y": 5},
		{"id": "lila", "name": "Lila la veuve", "role": "Témoin", "x": 12, "y": 7},
	]

## Roster complet (console / dialogues) — plus posé sur la carte.
func _brumeval_crowd_npcs() -> Array:
	return [
		{"id": "eldric", "name": "Eldric le fossoyeur", "role": "Informateur", "emoji": "🪦", "x": 3, "y": 5},
		{"id": "myrrha", "name": "Sœur Myrrha", "role": "Prêtresse", "emoji": "⛪", "x": 10, "y": 2},
		{"id": "rhen", "name": "Capitaine Rhen", "role": "Garde", "emoji": "🛡️", "x": 2, "y": 2},
		{"id": "tomas", "name": "Tomas", "role": "Adjoint", "emoji": "🕯️", "x": 6, "y": 5},
		{"id": "lila", "name": "Lila la veuve", "role": "Témoin", "emoji": "🖤", "x": 12, "y": 7},
	]

func _valbois_npc_token(npc: Dictionary) -> Dictionary:
	var image := get_character_sprite_path(str(npc.get("role", "")), str(npc.get("name", "")))
	var tok := {
		"id": "tok-npc-%s" % str(npc.get("id", "x")),
		"x": float(npc.get("x", 0)),
		"y": float(npc.get("y", 0)),
		"kind": "npc",
		"markerType": "npc",
		"label": str(npc.get("name", "PNJ")),
		"role": str(npc.get("role", "PNJ")),
		"scale": 1.0,
	}
	if not image.is_empty():
		tok["image"] = image
	return tok

func _valbois_village_npcs(cells: Vector2i) -> Array:
	var w := float(cells.x)
	var h := float(cells.y)
	return [
		{"id": "lyse", "name": "Lyse", "role": "Garde", "x": w * 0.22, "y": h * 0.40},
		{"id": "pere-alain", "name": "Père Alain", "role": "Prêtre", "x": w * 0.34, "y": h * 0.18},
		{"id": "gareth", "name": "Gareth", "role": "Forgeron", "x": w * 0.20, "y": h * 0.50},
		{"id": "renard", "name": "Renard", "role": "Tavernier", "x": w * 0.38, "y": h * 0.54},
		{"id": "hugo", "name": "Hugo", "role": "Palefrenier", "x": w * 0.74, "y": h * 0.66},
		{"id": "odo", "name": "Odo", "role": "Meunier", "x": w * 0.16, "y": h * 0.24},
		{"id": "elise", "name": "Dame Élise", "role": "Épouse du maire", "x": w * 0.68, "y": h * 0.46},
		{"id": "tom", "name": "Tom le gamin", "role": "Villageois", "x": w * 0.48, "y": h * 0.36},
	]

func _valbois_place_npcs(cells: Vector2i) -> Array:
	var w := float(cells.x)
	var h := float(cells.y)
	return [
		{"id": "marta", "name": "Marta l'étalière", "role": "Marchande", "x": w * 0.36, "y": h * 0.40},
		{"id": "clara", "name": "Clara", "role": "Marchande", "x": w * 0.42, "y": h * 0.52},
		{"id": "nina", "name": "Nina", "role": "Boulangère", "x": w * 0.30, "y": h * 0.58},
		{"id": "sura", "name": "Sura", "role": "Herboriste", "x": w * 0.58, "y": h * 0.60},
		{"id": "capitaine", "name": "Capitaine Ord", "role": "Garde", "x": w * 0.62, "y": h * 0.36},
		{"id": "ombre", "name": "L'Homme hoodé", "role": "Informateur", "x": w * 0.70, "y": h * 0.48},
		{"id": "maire", "name": "Maire Corbin", "role": "Maire", "x": w * 0.78, "y": h * 0.42},
	]

## Lieux légendés Valbois (callouts) + Place liée + sorties village (P3-B).
func _valbois_village_areas(cells: Vector2i) -> Array:
	var w := float(cells.x)
	var h := float(cells.y)
	return [
		_valbois_area("area-place-marche", w * 0.50, h * 0.42, 4.2, 3.2,
			"Place du Marché", "poi", "⭐", true, "demo-valbois-place"),
		_valbois_area("area-moulin", w * 0.16, h * 0.22, 3.2, 2.8,
			"Moulin", "poi", "🌬️", true, ""),
		_valbois_area("area-temple", w * 0.34, h * 0.16, 3.4, 2.8,
			"Temple d'Éliandre", "poi", "⛪", true, ""),
		_valbois_area("area-forge", w * 0.20, h * 0.48, 3.0, 2.6,
			"Forge", "poi", "🔨", true, ""),
		_valbois_area("area-taverne", w * 0.38, h * 0.52, 3.2, 2.6,
			"Taverne du Cerf", "poi", "🍺", true, ""),
		_valbois_area("area-boulangerie", w * 0.44, h * 0.32, 2.8, 2.4,
			"Boulangerie", "poi", "🥖", true, ""),
		_valbois_area("area-librairie", w * 0.58, h * 0.26, 2.8, 2.4,
			"Librairie", "poi", "📚", true, ""),
		_valbois_area("area-maire", w * 0.68, h * 0.44, 3.4, 2.8,
			"Maison du Maire", "poi", "🏛️", true, ""),
		_valbois_area("area-ecuries", w * 0.74, h * 0.64, 3.2, 2.6,
			"Écuries", "poi", "🐴", true, ""),
		_valbois_area("area-epicerie", w * 0.56, h * 0.54, 2.6, 2.2,
			"Épicerie", "poi", "🧺", true, ""),
		_valbois_area("area-pharmacie", w * 0.48, h * 0.62, 2.6, 2.2,
			"Pharmacie", "poi", "🌿", true, ""),
		_valbois_area("area-exit-foret", w * 0.08, h * 0.72, 3.0, 2.2,
			"Chemin de la Forêt", "exit", "🚪", true, ""),
		_valbois_area("area-exit-capitale", w * 0.92, h * 0.52, 3.0, 2.2,
			"Chemin de la Capitale", "exit", "🚪", true, ""),
	]

func _valbois_place_areas(cells: Vector2i) -> Array:
	var w := float(cells.x)
	var h := float(cells.y)
	return [
		_valbois_area("area-fontaine", w * 0.50, h * 0.48, 2.4, 2.4,
			"Fontaine", "poi", "⛲", true, ""),
		_valbois_area("area-etals", w * 0.38, h * 0.40, 3.0, 2.2,
			"Étals", "poi", "🛒", true, ""),
		_valbois_area("area-halle", w * 0.62, h * 0.42, 2.8, 2.2,
			"Halle", "poi", "🏪", true, ""),
	]

func _valbois_area(
	id: String, x: float, y: float, aw: float, ah: float,
	label: String, category: String, icon: String,
	show_callout: bool, target_map_id: String
) -> Dictionary:
	return {
		"id": id,
		"x": x, "y": y,
		"w": aw, "h": ah,
		"label": label,
		"category": category,
		"icon": icon,
		"showCallout": show_callout,
		"targetMapId": target_map_id,
		"labelOffset": {"x": 0.0, "y": -(ah * 0.5 + 0.7)},
	}

func _load_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var text := FileAccess.get_file_as_string(path)
	if text.strip_edges().is_empty():
		# Fichier vide (ex. 1er boot, écriture interrompue) — pas une erreur.
		return null
	var json := JSON.new()
	if json.parse(text) != OK:
		push_warning("Erreur lecture JSON (%s) : %s" % [path, json.get_error_message()])
		return null
	return json.data

func _save_json(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "\t"))
