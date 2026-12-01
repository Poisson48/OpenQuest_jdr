extends Node

signal characters_updated
signal scenarios_updated
signal bots_updated
signal active_game_updated

const CHARACTERS_PATH = "user://characters.json"
const SCENARIOS_PATH = "user://scenarios.json"
const SCENARIOS_REMOVED_PATH = "user://scenarios_removed.json"
const BOTS_PATH = "user://bots.json"
const BOTS_REMOVED_PATH = "user://bots_removed.json"
const ACTIVE_GAME_PATH = "user://active_game.json"
const SAVED_GAMES_PATH = "user://saved_games.json"
const DEMO_SCENARIO_FILES := ["demo-valbois.json", "demo-crypte.json", "inv-demo-scenario-demo.json"]
const DEMO_SCENARIO_IDS := ["demo-valbois", "demo-crypte", "inv-demo-scenario-demo"]
## Chargés pour le boot MJ / parties déjà pointées, mais absents du catalogue Hub.
const EXTRA_SCENARIO_FILES := ["demo-kharak.json"]
const EXTRA_SCENARIO_IDS := ["demo-kharak"]

const QuestNavigation = preload("res://scripts/quest_navigation.gd")
const MapVision = preload("res://scripts/maps/map_vision.gd")
const DiceEngineScript = preload("res://scripts/core/rules/dice_engine.gd")
const SessionModel = preload("res://scripts/core/session/session_model.gd")
const GameStorage = preload("res://scripts/core/persistence/game_storage.gd")
const TurnFlow = preload("res://scripts/core/session/turn_flow.gd")
const Roster = preload("res://scripts/core/party/roster.gd")

var characters: Array = []
var scenarios: Array = []
var removed_scenario_ids: Array = []
var bots: Array = []
var removed_bot_ids: Array = []
var saved_games: Array = []
var active_game: Dictionary = {}
var editor_scenario_id: String = ""
## Pendant une opération de carte (delta réseau), on persiste mais on ne
## rediffuse pas l'état complet : l'appelant diffuse l'opération seule.
var _suppress_full_map_sync: bool = false

func _ready() -> void:
	load_all_data()

# ==============================================================================
# CHARGEMENT & SAUVEGARDE
# ==============================================================================

func load_all_data() -> void:
	load_characters()
	load_scenarios()
	load_bots()
	load_active_game()

func save_all_data() -> void:
	save_characters()
	save_scenarios()
	save_bots()
	save_active_game()

func _load_json_file(path: String) -> Variant:
	return GameStorage.load_json(path)

func _save_json_file(path: String, data: Variant) -> bool:
	return GameStorage.save_json(path, data)

# ==============================================================================
# PERSONNAGES
# ==============================================================================

func load_characters() -> void:
	var data = _load_json_file(CHARACTERS_PATH)
	if data is Array:
		characters = data
	else:
		characters = _create_seed_characters()
		save_characters()
	_ensure_kael_character()
	_ensure_seed_character("char-aria")
	_ensure_seed_character("char-thorin")
	characters_updated.emit()

func _ensure_seed_character(char_id: String) -> void:
	for c in characters:
		if str(c.get("id", "")) == char_id:
			# Complète portrait manquant.
			if str(c.get("portrait", "")).is_empty():
				for seed_c in _create_seed_characters():
					if str(seed_c.get("id", "")) == char_id:
						if seed_c.has("portrait"):
							c["portrait"] = seed_c["portrait"]
							c["image"] = seed_c.get("image", seed_c["portrait"])
							save_characters()
						break
			return
	for seed_c in _create_seed_characters():
		if str(seed_c.get("id", "")) == char_id:
			characters.append(normalize_character(seed_c))
			save_characters()
			return

func save_characters() -> void:
	_save_json_file(CHARACTERS_PATH, characters)
	characters_updated.emit()

func get_characters(roster: String = "") -> Array:
	return Roster.filter_characters_by_roster(characters, roster)

func is_character_valid_for_format(char: Dictionary, quest_format: String) -> bool:
	return Roster.is_character_valid_for_format(char, quest_format)

func is_bot_valid_for_format(bot: Dictionary, quest_format: String) -> bool:
	if bot.is_empty():
		return false
	return (quest_format == "investigation") == is_investigation_bot(bot)

func get_characters_for_quest_format(quest_format: String) -> Array:
	return Roster.characters_for_quest_format(characters, quest_format)

func is_scenario_valid_for_format(scenario: Dictionary, quest_format: String) -> bool:
	if scenario.is_empty():
		return false
	if quest_format == "investigation":
		return scenario.get("roster", "general") == "investigation"
	if scenario.get("roster", "general") == "investigation":
		return false
	if quest_format == "adventure":
		return true
	var qf: String = scenario.get("questFormat", "oneshot")
	if quest_format == "long":
		return qf == "long"
	if quest_format == "oneshot":
		return qf != "long"
	return true

func get_scenarios_for_quest_format(quest_format: String) -> Array:
	var result: Array = []
	for s in scenarios:
		if typeof(s) != TYPE_DICTIONARY:
			continue
		var scn_id: String = s.get("id", "")
		if scn_id.is_empty() or removed_scenario_ids.has(scn_id):
			continue
		if not is_catalog_scenario(s):
			continue
		if is_scenario_valid_for_format(s, quest_format):
			result.append(s)
	return result

func get_character_by_id(id: String) -> Dictionary:
	for c in characters:
		if c.get("id") == id:
			return c
	return {}

func save_character(char_dict: Dictionary) -> void:
	var data := normalize_character(char_dict)
	if not data.has("id") or str(data["id"]).is_empty():
		data["id"] = generate_id("char")
	var index := -1
	for i in range(characters.size()):
		if characters[i].get("id") == data["id"]:
			index = i
			break
	if index >= 0:
		characters[index] = data
	else:
		characters.append(data)
	save_characters()

func delete_character(id: String) -> void:
	for i in range(characters.size() - 1, -1, -1):
		if characters[i].get("id") == id:
			characters.remove_at(i)
	save_characters()

func get_ruleset_tier(entity: Dictionary) -> String:
	var tier := str(entity.get("rulesetTier", "medium"))
	if tier in ["simple", "medium", "complete"]:
		return tier
	return "medium"

func stat_modifier(stat_value: int) -> int:
	return int(floor((stat_value - 10) / 2.0))

func format_modifier(mod: int) -> String:
	if mod >= 0:
		return "+%d" % mod
	return str(mod)

func format_character_summary(entity: Dictionary) -> String:
	var tier := get_ruleset_tier(entity)
	var name_val := str(entity.get("name", "?"))
	var race_val := str(entity.get("race", "?"))
	var class_val := str(entity.get("class", "?"))
	var hp_val := int(entity.get("hp", 10))

	if tier == "simple":
		var simple: Dictionary = entity.get("simpleStats", {})
		var trait_val := str(entity.get("trait", "")).strip_edges()
		var trait_part := " · « %s »" % trait_val if not trait_val.is_empty() else ""
		return "%s — %s %s | PV %d | FOR %d RUSE %d ROB %d CHA %d%s" % [
			name_val, race_val, class_val, hp_val,
			int(simple.get("force", 10)), int(simple.get("ruse", 10)),
			int(simple.get("robustesse", 10)), int(simple.get("charisme", 10)),
			trait_part,
		]

	if tier == "complete":
		var stats: Dictionary = entity.get("stats", {})
		var level_val := int(entity.get("level", 1))
		var align_val := str(entity.get("alignment", "")).strip_edges()
		var align_part := " · %s" % align_val if not align_val.is_empty() else ""
		var spell_part := " · ✦ sorts" if entity.get("spellcasting", false) else ""
		return "%s — %s %s niv.%d | PV %d CA %d | FOR %s DEX %s CON %s%s%s" % [
			name_val, race_val, class_val, level_val, hp_val, int(entity.get("ac", 10)),
			format_modifier(stat_modifier(int(stats.get("str", 10)))),
			format_modifier(stat_modifier(int(stats.get("dex", 10)))),
			format_modifier(stat_modifier(int(stats.get("con", 10)))),
			align_part, spell_part,
		]

	var stats: Dictionary = entity.get("stats", {})
	var perso := str(entity.get("personality", "")).strip_edges()
	var perso_part := " · %s" % perso if not perso.is_empty() else ""
	return "%s — %s %s | PV %d CA %d | FOR %d DEX %d CON %d INT %d SAG %d CHA %d%s" % [
		name_val, race_val, class_val, hp_val, int(entity.get("ac", 10)),
		int(stats.get("str", 10)), int(stats.get("dex", 10)), int(stats.get("con", 10)),
		int(stats.get("int", 10)), int(stats.get("wis", 10)), int(stats.get("cha", 10)),
		perso_part,
	]

func normalize_character(entity: Dictionary) -> Dictionary:
	var normalized: Dictionary = entity.duplicate(true)
	if not normalized.has("rulesetTier"):
		normalized["rulesetTier"] = "medium"
	var tier := get_ruleset_tier(normalized)
	if tier == "simple":
		if not normalized.has("simpleStats"):
			normalized["simpleStats"] = {
				"force": 10, "ruse": 10, "robustesse": 10, "charisme": 10,
			}
		if not normalized.has("trait"):
			normalized["trait"] = ""
	else:
		if not normalized.has("stats"):
			normalized["stats"] = {
				"str": 10, "dex": 10, "con": 10, "int": 10, "wis": 10, "cha": 10,
			}
		if not normalized.has("ac"):
			normalized["ac"] = 10
		if tier == "medium":
			if not normalized.has("skills"):
				normalized["skills"] = ""
			if not normalized.has("personality"):
				normalized["personality"] = ""
		elif tier == "complete":
			if not normalized.has("level"):
				normalized["level"] = 1
			if not normalized.has("alignment"):
				normalized["alignment"] = ""
			if not normalized.has("proficiencies"):
				normalized["proficiencies"] = ""
			if not normalized.has("equipment"):
				normalized["equipment"] = ""
			if not normalized.has("ideals"):
				normalized["ideals"] = ""
			if not normalized.has("bonds"):
				normalized["bonds"] = ""
			if not normalized.has("flaws"):
				normalized["flaws"] = ""
			if not normalized.has("spellcasting"):
				normalized["spellcasting"] = false
			if not normalized.has("skills"):
				normalized["skills"] = ""
			if not normalized.has("personality"):
				normalized["personality"] = ""
	if not normalized.has("backstory"):
		normalized["backstory"] = ""
	if not normalized.has("hp"):
		normalized["hp"] = 10
	return normalized

func create_blank_character(
		roster: String = "general",
		tier: String = "medium",
		as_bot: bool = false,
	) -> Dictionary:
	var resolved_tier := tier if tier in ["simple", "medium", "complete"] else "medium"
	var blank := {
		"id": generate_id("bot" if as_bot else "char"),
		"name": "Nouveau Bot" if as_bot else "Nouveau Héros",
		"race": "Humain" if roster == "general" else "Citadin",
		"class": "Guerrier" if roster == "general" else "Détective",
		"roster": roster,
		"rulesetTier": resolved_tier,
		"hp": 10,
		"backstory": "",
	}
	if resolved_tier == "simple":
		blank["simpleStats"] = { "force": 12, "ruse": 10, "robustesse": 10, "charisme": 10 }
		blank["trait"] = ""
	else:
		blank["stats"] = {
			"str": 10, "dex": 10, "con": 10, "int": 10, "wis": 10, "cha": 10,
		}
		blank["ac"] = 10
		blank["skills"] = ""
		blank["personality"] = "diplomatic" if as_bot else ""
		if resolved_tier == "complete":
			blank["level"] = 1
			blank["alignment"] = ""
			blank["proficiencies"] = ""
			blank["equipment"] = ""
			blank["ideals"] = ""
			blank["bonds"] = ""
			blank["flaws"] = ""
			blank["spellcasting"] = false
	if as_bot:
		blank["traits"] = []
	return normalize_character(blank)

func _ensure_kael_character() -> void:
	var fresh := _make_kael_character()
	for i in range(characters.size()):
		if str(characters[i].get("id", "")) == "char-kael":
			var merged: Dictionary = characters[i].duplicate(true)
			for key in fresh.keys():
				merged[key] = fresh[key]
			characters[i] = normalize_character(merged)
			save_characters()
			return
	characters.append(fresh)
	save_characters()

func resolve_kael_portrait() -> String:
	var portrait_res := "res://assets/portraits/voleur_kael.png"
	var src := ProjectSettings.globalize_path(portrait_res)
	if FileAccess.file_exists(src):
		var dest: String = MapData.import_token_image(src)
		if not dest.is_empty():
			return dest
	return portrait_res

## Art locuteur pour dialogue cinématique (perso / PNJ / MJ).
func resolve_speaker_art(speaker_name: String, kind: String = "npc") -> String:
	var want := speaker_name.strip_edges().to_lower()
	if want.is_empty():
		return ""
	# 1) Membre du groupe
	for m in active_game.get("party", []):
		if typeof(m) != TYPE_DICTIONARY:
			continue
		var n := str(m.get("name", "")).to_lower()
		if n == want or n.contains(want) or want.contains(n):
			var p := str(m.get("portrait", m.get("image", ""))).strip_edges()
			if not p.is_empty():
				return p
			if n.contains("kael") or str(m.get("id", "")) == "char-kael":
				return resolve_kael_portrait()
	# 2) Token / PNJ de carte
	for map_id in ["demo-valbois-village", "demo-valbois-place"]:
		for tok in get_map_play_tokens(map_id):
			if typeof(tok) != TYPE_DICTIONARY:
				continue
			var label := str(tok.get("label", tok.get("name", ""))).to_lower()
			if label == want or label.contains(want) or want.contains(label):
				var img := str(tok.get("image", "")).strip_edges()
				if not img.is_empty():
					return img
	# 3) Sprite de rôle — pas de paysan générique (pire qu'aucun portrait).
	if kind == "gm":
		return ""
	var role_guess := speaker_name
	var sprite := MapData.get_character_sprite_path(role_guess, speaker_name)
	if not sprite.is_empty():
		return sprite
	return ""

func make_kael_party_member() -> Dictionary:
	_ensure_kael_character()
	var portrait := resolve_kael_portrait()
	var member := _make_kael_character()
	member["portrait"] = portrait
	member["image"] = portrait
	member["isPlayer"] = true
	member["isHuman"] = true
	member["isBot"] = false
	member["clientId"] = "joueur-demo"
	return member

func start_valbois_demo_session() -> bool:
	if MapData.get_by_id("demo-valbois-village").is_empty():
		push_error("[VALBOIS] Carte complexe introuvable.")
		return false
	var kael := make_kael_party_member()
	create_new_game("demo-valbois", "solo", "human", "oneshot", [kael], ["demo-valbois-village", "demo-valbois-place"])
	active_game["forcePlayerView"] = true
	active_game["gmName"] = "MJ Distant"
	if MultiplayerManager != null:
		MultiplayerManager.player_role = "player"
		MultiplayerManager.player_name = "Kael"
		MultiplayerManager.is_gm = false
	save_active_game()
	return true

func _make_kael_character() -> Dictionary:
	var portrait := "res://assets/portraits/voleur_kael.png"
	return normalize_character({
		"id": "char-kael",
		"name": "Kael",
		"race": "Humain",
		"class": "Voleur",
		"roster": "general",
		"hp": 11,
		"ac": 14,
		"isPlayer": true,
		"portrait": portrait,
		"image": portrait,
		"stats": {"str": 10, "dex": 16, "con": 12, "int": 11, "wis": 13, "cha": 9},
		"temperament": "Méfiant · Silencieux · Opportuniste",
		"stress": "Tendu",
		"quirk": "Compte les sorties d'une pièce avant d'y entrer.",
		"backstory": "Fils d'une couturière de Valbois, Kael a appris tôt que les riches paient mal et que les serrures parlent à qui sait les écouter. Chassé après un vol de bijoux au manoir du maire — un coup qu'il jure n'avoir jamais mené à terme — il a survécu dans les ruelles de la capitale, vendant secrets et silences. Aujourd'hui il revient à Valbois : non pour se racheter, mais parce qu'une dette ancienne y a laissé une piste. Il sourit rarement. Quand il le fait, quelqu'un perd quelque chose.",
		"barks": [
			"Les ombres mentent rarement. Les hommes, toujours.",
			"Un regard de trop… je disparais.",
			"La fortune favorise les doigts agiles.",
			"J'ai déjà vu cette serrure. Elle cédera.",
			"Trop de lumière ici. Ça sent le piège.",
			"Garde ton or. Garde surtout ta langue.",
			"Le bruit attire les dettes… et les lames.",
			"Je n'ai pas peur du noir. Le noir a peur de moi.",
		],
		"inventory": [
			{"id": "item-crochets", "name": "Crochets de serrure", "qty": 1},
			{"id": "item-cape", "name": "Cape sombre", "qty": 1},
		],
	})

func _create_seed_characters() -> Array:
	return [
		_make_kael_character(),
		{
			"id": "char-aria",
			"name": "Aria Sombrelame",
			"race": "Elfe",
			"class": "Rôdeuse",
			"roster": "general",
			"portrait": "res://assets/portraits/aria_sombrelame.png",
			"image": "res://assets/portraits/aria_sombrelame.png",
			"stats": { "str": 12, "dex": 16, "con": 12, "int": 10, "wis": 14, "cha": 10 },
			"hp": 12,
			"ac": 14,
			"backstory": "Traqueuse émérite des Terres Sauvages.",
			"inventory": [
				{"id": "item-arc", "name": "Arc court", "qty": 1},
				{"id": "item-rations", "name": "Rations", "qty": 2},
			],
		},
		{
			"id": "char-thorin",
			"name": "Thorin",
			"race": "Nain",
			"class": "Guerrier",
			"roster": "general",
			"portrait": "res://assets/portraits/thorin.png",
			"image": "res://assets/portraits/thorin.png",
			"stats": { "str": 16, "dex": 10, "con": 16, "int": 8, "wis": 12, "cha": 8 },
			"hp": 14,
			"ac": 16,
			"backstory": "Vétéran des guerres souterraines de Karak.",
			"inventory": [
				{"id": "item-hache", "name": "Hache de guerre", "qty": 1},
				{"id": "item-bouclier", "name": "Bouclier", "qty": 1},
			],
		},
		{
			"id": "char-brom",
			"name": "Brom Poing-d'Acier",
			"race": "Nain",
			"class": "Guerrier",
			"roster": "general",
			"stats": { "str": 16, "dex": 10, "con": 16, "int": 8, "wis": 12, "cha": 8 },
			"hp": 15,
			"ac": 16,
			"backstory": "Vétéran des guerres souterraines de Karak."
		},
		{
			"id": "char-victor",
			"name": "Inspecteur Victor",
			"race": "Humain",
			"class": "Inspecteur",
			"roster": "investigation",
			"stats": { "str": 10, "dex": 12, "con": 10, "int": 16, "wis": 14, "cha": 12 },
			"hp": 10,
			"ac": 11,
			"backstory": "Esprit affûté ne laissant aucun détail au hasard."
		}
	]

# ==============================================================================
# SCENARIOS
# ==============================================================================

func reload_builtin_scenarios() -> void:
	scenarios = _load_default_scenarios()
	for i in range(scenarios.size()):
		if scenarios[i] is Dictionary:
			scenarios[i] = QuestNavigation.normalize_scenario(scenarios[i])
	save_scenarios()
	scenarios_updated.emit()

func load_scenarios() -> void:
	_load_removed_scenarios()
	# Les IDs démo ne doivent jamais rester dans la liste des suppressions.
	for demo_id in DEMO_SCENARIO_IDS:
		removed_scenario_ids.erase(demo_id)
	for extra_id in EXTRA_SCENARIO_IDS:
		removed_scenario_ids.erase(extra_id)
	_save_removed_scenarios()
	var builtins := _load_default_scenarios()
	var builtin_ids: Dictionary = {}
	for s in builtins:
		if typeof(s) != TYPE_DICTIONARY:
			continue
		var bid := str(s.get("id", ""))
		if not bid.is_empty():
			builtin_ids[bid] = true

	var merged: Array = []
	for s in builtins:
		if typeof(s) != TYPE_DICTIONARY:
			continue
		merged.append(QuestNavigation.normalize_scenario(s))

	var saved = _load_json_file(SCENARIOS_PATH)
	if saved is Array:
		for s in saved:
			if typeof(s) != TYPE_DICTIONARY:
				continue
			var sid := str(s.get("id", ""))
			if sid.is_empty() or builtin_ids.has(sid) or removed_scenario_ids.has(sid):
				continue
			var user_scn: Dictionary = QuestNavigation.normalize_scenario(s)
			if str(user_scn.get("status", "")).is_empty():
				user_scn["status"] = "draft"
			merged.append(user_scn)

	scenarios = merged
	save_scenarios()
	scenarios_updated.emit()

func is_catalog_scenario(scenario: Dictionary) -> bool:
	var sid := str(scenario.get("id", ""))
	if sid.is_empty() or removed_scenario_ids.has(sid):
		return false
	if DEMO_SCENARIO_IDS.has(sid):
		return true
	if EXTRA_SCENARIO_IDS.has(sid):
		return false
	return str(scenario.get("status", "")) == "published"

func is_draft_scenario(scenario: Dictionary) -> bool:
	var sid := str(scenario.get("id", ""))
	if sid.is_empty() or removed_scenario_ids.has(sid):
		return false
	if DEMO_SCENARIO_IDS.has(sid) or EXTRA_SCENARIO_IDS.has(sid):
		return false
	return str(scenario.get("status", "draft")) != "published"

func get_draft_scenarios(quest_format: String = "") -> Array:
	var result: Array = []
	for s in scenarios:
		if typeof(s) != TYPE_DICTIONARY:
			continue
		if not is_draft_scenario(s):
			continue
		if not quest_format.is_empty() and not is_scenario_valid_for_format(s, quest_format):
			continue
		result.append(s)
	return result

func publish_scenario(scenario_id: String) -> bool:
	if scenario_id.is_empty():
		return false
	for i in range(scenarios.size()):
		if typeof(scenarios[i]) != TYPE_DICTIONARY:
			continue
		if str(scenarios[i].get("id", "")) != scenario_id:
			continue
		if DEMO_SCENARIO_IDS.has(scenario_id) or EXTRA_SCENARIO_IDS.has(scenario_id):
			return false
		scenarios[i]["status"] = "published"
		save_scenarios()
		return true
	return false

func unpublish_scenario(scenario_id: String) -> bool:
	if scenario_id.is_empty():
		return false
	for i in range(scenarios.size()):
		if typeof(scenarios[i]) != TYPE_DICTIONARY:
			continue
		if str(scenarios[i].get("id", "")) != scenario_id:
			continue
		if DEMO_SCENARIO_IDS.has(scenario_id) or EXTRA_SCENARIO_IDS.has(scenario_id):
			return false
		scenarios[i]["status"] = "draft"
		save_scenarios()
		return true
	return false

func _load_removed_scenarios() -> void:
	var data = _load_json_file(SCENARIOS_REMOVED_PATH)
	if data is Array:
		removed_scenario_ids = data
	else:
		removed_scenario_ids = []

func _save_removed_scenarios() -> void:
	_save_json_file(SCENARIOS_REMOVED_PATH, removed_scenario_ids)

func save_scenarios() -> void:
	_save_json_file(SCENARIOS_PATH, scenarios)
	scenarios_updated.emit()

func get_scenarios(quest_format: String = "", roster: String = "") -> Array:
	var result := []
	for s in scenarios:
		if typeof(s) != TYPE_DICTIONARY:
			continue
		var scn_id: String = s.get("id", "")
		if scn_id.is_empty() or removed_scenario_ids.has(scn_id):
			continue
		if not is_catalog_scenario(s):
			continue
		if not quest_format.is_empty() and s.get("questFormat", "") != quest_format:
			continue
		if not roster.is_empty() and s.get("roster", "general") != roster:
			continue
		result.append(s)
	return result

func get_scenario_by_id(id: String) -> Dictionary:
	for s in scenarios:
		if s.get("id") == id:
			return QuestNavigation.normalize_scenario(s)
	return {}

func sync_game_scenario_metadata(game: Dictionary) -> Dictionary:
	var scenario := get_scenario_by_id(str(game.get("scenarioId", "")))
	return GameStorage.apply_scenario_metadata(game, scenario)

func sync_active_game_scenario_metadata() -> void:
	if active_game.is_empty():
		return
	active_game = sync_game_scenario_metadata(active_game)
	_ensure_navigation_state()

func get_scenario_display_title(scenario_id: String = "") -> String:
	var scn_id := scenario_id
	if scn_id.is_empty() and not active_game.is_empty():
		scn_id = active_game.get("scenarioId", "")
	var scn := get_scenario_by_id(scn_id)
	if not scn.is_empty():
		return scn.get("title", "Aventure")
	if not active_game.is_empty():
		return active_game.get("scenarioTitle", "Aventure")
	return "Aventure"

func get_quest_format_for_scenario(scenario_id: String) -> String:
	var scn := get_scenario_by_id(scenario_id)
	if scn.is_empty():
		return "oneshot"
	if scn.get("roster", "general") == "investigation":
		return "investigation"
	if scn.get("questFormat", "oneshot") == "long":
		return "long"
	return "oneshot"

func go_to_game_setup(quest_format: String = "", scenario_id: String = "") -> void:
	var fmt := quest_format
	if fmt.is_empty() and not scenario_id.is_empty():
		fmt = get_quest_format_for_scenario(scenario_id)
	if not fmt.is_empty():
		get_tree().set_meta("preselected_quest_format", fmt)
	if not scenario_id.is_empty():
		get_tree().set_meta("preselected_scenario_id", scenario_id)
	get_tree().change_scene_to_file("res://scenes/game_setup.tscn")

func go_to_character_editor(roster: String = "", entity_type: String = "", character_id: String = "") -> void:
	if roster == "general" or roster == "investigation":
		get_tree().set_meta("preselected_roster", roster)
	if entity_type == "bot" or entity_type == "player":
		get_tree().set_meta("preselected_entity_type", entity_type)
	if not character_id.is_empty():
		get_tree().set_meta("preselected_character_id", character_id)
	get_tree().change_scene_to_file("res://scenes/character_editor.tscn")

func go_to_scenario_list(mode: String = "") -> void:
	if not mode.is_empty():
		get_tree().set_meta("preselected_scenario_mode", mode)
	get_tree().change_scene_to_file("res://scenes/scenario_list.tscn")

func go_to_hub(tab: String = "") -> void:
	if not tab.is_empty():
		get_tree().set_meta("hub_tab", tab)
	get_tree().change_scene_to_file("res://scenes/hub.tscn")

func go_to_scenario_editor(scenario_id: String = "", roster: String = "", quest_format: String = "") -> void:
	editor_scenario_id = scenario_id
	if not roster.is_empty():
		get_tree().set_meta("preselected_scenario_roster", roster)
	if not quest_format.is_empty():
		get_tree().set_meta("preselected_quest_format", quest_format)
	get_tree().change_scene_to_file("res://scenes/scenario_editor.tscn")

func create_blank_scenario(roster: String = "general", quest_format: String = "oneshot") -> Dictionary:
	var start_id := "scene-debut"
	var blank := {
		"id": generate_id("scn"),
		"title": "Nouveau scénario",
		"synopsis": "",
		"setting": "",
		"questFormat": quest_format,
		"roster": roster,
		"status": "draft",
		"startSceneId": start_id,
		"scenes": [{
			"id": start_id,
			"title": "Scène de départ",
			"content": "Décrivez le point d'entrée de l'aventure...",
			"tags": ["debut"],
			"transitions": [],
			"mapIds": [],
			"graphPos": { "x": 48, "y": 48 },
		}],
		"npcs": [],
	}
	if roster == "investigation":
		blank["mystery"] = "Quelle est l'énigme centrale ?"
	return QuestNavigation.normalize_scenario(blank)

func save_scenario(scenario_dict: Dictionary) -> void:
	if not scenario_dict.has("id") or scenario_dict["id"].is_empty():
		scenario_dict["id"] = generate_id("scn")
	if not scenario_dict.has("status") or str(scenario_dict.get("status", "")).is_empty():
		var sid := str(scenario_dict["id"])
		if DEMO_SCENARIO_IDS.has(sid):
			scenario_dict["status"] = "published"
		elif not EXTRA_SCENARIO_IDS.has(sid):
			scenario_dict["status"] = "draft"
	var index := -1
	for i in range(scenarios.size()):
		if scenarios[i].get("id") == scenario_dict["id"]:
			index = i
			break
	if index >= 0:
		scenarios[index] = scenario_dict
	else:
		scenarios.append(scenario_dict)
	save_scenarios()

func delete_scenario(id: String) -> bool:
	if id.is_empty() or removed_scenario_ids.has(id):
		return false
	# Les scénarios démo du catalogue ne sont pas supprimables.
	if DEMO_SCENARIO_IDS.has(id) or EXTRA_SCENARIO_IDS.has(id):
		return false
	for i in range(scenarios.size() - 1, -1, -1):
		if scenarios[i].get("id") == id:
			scenarios.remove_at(i)
			save_scenarios()
			break
	removed_scenario_ids.append(id)
	_save_removed_scenarios()
	scenarios_updated.emit()
	return true

func get_scenario_mode_label(scenario: Dictionary) -> String:
	if scenario.get("roster", "general") == "investigation":
		return "investigation"
	if scenario.get("questFormat", "oneshot") == "long":
		return "long"
	return "oneshot"

func _load_default_scenarios() -> Array:
	var list := []
	var dirs_to_check := ["res://data/scenarios/", "res://../data/scenarios/"]
	for dir_path in dirs_to_check:
		for file_name in DEMO_SCENARIO_FILES:
			var s_data = _load_json_file(dir_path + file_name)
			if s_data is Dictionary and s_data.has("id"):
				if not s_data.has("roster"):
					s_data["roster"] = "general"
				list.append(s_data)
		if not list.is_empty():
			for extra_name in EXTRA_SCENARIO_FILES:
				var extra = _load_json_file(dir_path + extra_name)
				if extra is Dictionary and extra.has("id"):
					if not extra.has("roster"):
						extra["roster"] = "general"
					list.append(extra)
			return list

	# Fallback si aucun fichier n'a pu être chargé
	return [
		{
			"id": "demo-crypte",
			"questFormat": "oneshot",
			"roster": "general",
			"title": "La Crypte des Oubliés",
			"synopsis": "Des bruits étranges résonnent sous le cimetière du village.",
			"setting": "Crypte humide et sombre, dalles usées.",
			"scenes": [
				{ "title": "L'entrée scellée", "content": "Une lourde porte de pierre aux symboles effacés." },
				{ "title": "La salle des sarcophages", "content": "Des murmures semblent s'échapper des tombes." }
			],
			"npcs": []
		}
	]

# ==============================================================================
# BOTS
# ==============================================================================

func load_bots() -> void:
	var data = _load_json_file(BOTS_PATH)
	if data is Array and not data.is_empty():
		bots = data
	else:
		bots = _load_default_bots()
		save_bots()
	_load_removed_bots()
	bots_updated.emit()

func _load_removed_bots() -> void:
	var data = _load_json_file(BOTS_REMOVED_PATH)
	if data is Array:
		removed_bot_ids = data
	else:
		removed_bot_ids = []

func _save_removed_bots() -> void:
	_save_json_file(BOTS_REMOVED_PATH, removed_bot_ids)

func save_bots() -> void:
	_save_json_file(BOTS_PATH, bots)
	bots_updated.emit()

func get_bots() -> Array:
	var result: Array = []
	for b in bots:
		var bot_id: String = b.get("id", "")
		if not bot_id.is_empty() and not removed_bot_ids.has(bot_id):
			result.append(b)
	for b in _get_builtin_investigation_bots():
		var bot_id: String = b.get("id", "")
		if not bot_id.is_empty() and not removed_bot_ids.has(bot_id):
			result.append(b)
	return result

func save_bot(bot_dict: Dictionary) -> void:
	var data := normalize_character(bot_dict)
	if not data.has("id") or str(data["id"]).is_empty():
		data["id"] = generate_id("bot")
	if not data.has("traits") or typeof(data["traits"]) != TYPE_ARRAY:
		data["traits"] = []
	var index := -1
	for i in range(bots.size()):
		if bots[i].get("id") == data["id"]:
			index = i
			break
	if index >= 0:
		bots[index] = data
	else:
		bots.append(data)
	save_bots()

func get_editable_bots(roster: String = "") -> Array:
	var result: Array = []
	for b in bots:
		var bot_id: String = b.get("id", "")
		if bot_id.is_empty() or removed_bot_ids.has(bot_id):
			continue
		if not roster.is_empty() and b.get("roster", "general") != roster:
			continue
		result.append(b)
	return result

func is_editable_bot(id: String) -> bool:
	for b in bots:
		if b.get("id") == id:
			return true
	return false

func get_bot_from_storage(id: String) -> Dictionary:
	for b in bots:
		if b.get("id") == id:
			return b
	return {}

func delete_bot(id: String) -> bool:
	if id.is_empty() or removed_bot_ids.has(id):
		return false
	for i in range(bots.size() - 1, -1, -1):
		if bots[i].get("id") == id:
			bots.remove_at(i)
			save_bots()
			break
	removed_bot_ids.append(id)
	_save_removed_bots()
	bots_updated.emit()
	return true

func is_investigation_bot(bot: Dictionary) -> bool:
	var bot_id: String = bot.get("id", "")
	return bot.get("roster", "") == "investigation" or bot_id.begins_with("bot-inv")

func get_bots_for_quest_format(quest_format: String) -> Array:
	var result: Array = []
	for b in get_bots():
		if is_bot_valid_for_format(b, quest_format):
			result.append(b)
	return result

func get_bot_by_id(id: String) -> Dictionary:
	for b in get_bots():
		if b.get("id") == id:
			return b
	return {}

func _get_builtin_investigation_bots() -> Array:
	return [
		{
			"id": "bot-inv-elise",
			"name": "Élise",
			"race": "Humaine",
			"class": "Inspectrice",
			"personality": "diplomatic",
			"roster": "investigation",
			"stats": { "str": 10, "dex": 12, "con": 10, "int": 16, "wis": 14, "cha": 12 },
			"hp": 10,
			"ac": 11,
			"traits": ["méthodique", "perspicace"]
		},
		{
			"id": "bot-inv-noah",
			"name": "Noah",
			"race": "Nain",
			"class": "Expert légiste",
			"personality": "curious",
			"roster": "investigation",
			"stats": { "str": 12, "dex": 10, "con": 14, "int": 16, "wis": 12, "cha": 8 },
			"hp": 12,
			"ac": 12,
			"traits": ["rigoureux", "patient"]
		},
		{
			"id": "bot-inv-jade",
			"name": "Jade",
			"race": "Tieffeline",
			"class": "Interrogatrice",
			"personality": "bold",
			"roster": "investigation",
			"stats": { "str": 8, "dex": 14, "con": 10, "int": 14, "wis": 12, "cha": 16 },
			"hp": 9,
			"ac": 12,
			"traits": ["charismatique", "tenace"]
		},
		{
			"id": "bot-inv-oscar",
			"name": "Oscar",
			"race": "Humain",
			"class": "Profiler",
			"personality": "mystic",
			"roster": "investigation",
			"stats": { "str": 10, "dex": 12, "con": 10, "int": 16, "wis": 16, "cha": 10 },
			"hp": 10,
			"ac": 11,
			"traits": ["analytique", "discret"]
		},
		{
			"id": "bot-inv-luna",
			"name": "Luna",
			"race": "Elfe",
			"class": "Photographe de scène",
			"personality": "cheerful",
			"roster": "investigation",
			"stats": { "str": 8, "dex": 16, "con": 10, "int": 12, "wis": 14, "cha": 12 },
			"hp": 9,
			"ac": 13,
			"traits": ["observatrice", "réactive"]
		},
	]

func _load_default_bots() -> Array:
	var data = _load_json_file("res://data/bots/archetypes.json")
	if data is Array and not data.is_empty():
		return data
	data = _load_json_file("res://../data/bots/archetypes.json")
	if data is Array and not data.is_empty():
		return data
	return [
		{
			"id": "bot-kael",
			"name": "Kael",
			"race": "Nain",
			"class": "Guerrier",
			"personality": "cautious",
			"stats": { "str": 16, "dex": 10, "con": 14, "int": 8, "wis": 12, "cha": 10 },
			"hp": 14,
			"ac": 16,
			"traits": ["protecteur", "méfiant"]
		},
		{
			"id": "bot-lyra",
			"name": "Lyra",
			"race": "Elfe",
			"class": "Mage",
			"personality": "curious",
			"stats": { "str": 8, "dex": 14, "con": 10, "int": 16, "wis": 12, "cha": 10 },
			"hp": 8,
			"ac": 12,
			"traits": ["curieuse", "analytique"]
		}
	]

# ==============================================================================
# SESSION DE JEU ACTIVE (registre multi-parties)
# ==============================================================================

func load_active_game() -> void:
	_migrate_legacy_active_game()
	var data = _load_json_file(SAVED_GAMES_PATH)
	var games: Array = data if data is Array else []
	saved_games = GameStorage.normalize_saved_games_list(games)
	active_game = {}
	active_game_updated.emit()

func _migrate_legacy_active_game() -> void:
	GameStorage.migrate_legacy_active_game(
		ACTIVE_GAME_PATH, saved_games, SAVED_GAMES_PATH,
		func() -> String: return generate_id("game"))

func _normalize_saved_games_list(games: Array) -> Array:
	return GameStorage.normalize_saved_games_list(games)

func _persist_saved_games() -> void:
	GameStorage.save_json(SAVED_GAMES_PATH, saved_games)

func _upsert_saved_game_entry(game: Dictionary, emit_signal: bool = true) -> void:
	if not GameStorage.upsert_game(saved_games, game):
		return
	_persist_saved_games()
	if emit_signal:
		active_game_updated.emit()

func save_active_game(state: Dictionary = {}) -> void:
	if not state.is_empty():
		active_game = state
	var decision := GameStorage.save_decision(active_game)
	if decision == GameStorage.SAVE_DELETE:
		delete_game(active_game.get("id", ""))
		return
	if decision == GameStorage.SAVE_UPSERT:
		sync_active_game_scenario_metadata()
		GameStorage.touch(active_game)
		_upsert_saved_game_entry(active_game.duplicate(true))
		return
	active_game_updated.emit()

func has_active_game() -> bool:
	return not active_game.is_empty() and active_game.get("status") == "playing"

func get_playing_games() -> Array:
	return GameStorage.playing_games(saved_games)

func load_game_by_id(game_id: String) -> bool:
	var stored := GameStorage.find_game(saved_games, game_id)
	if stored.is_empty():
		return false
	active_game = sync_game_scenario_metadata(stored.duplicate(true))
	_ensure_navigation_state()
	ensure_map_play_state()
	init_all_world_map_fog()
	_ensure_party_tokens_on_world_maps()
	active_game_updated.emit()
	return true

func delete_game(game_id: String) -> void:
	if game_id.is_empty():
		return
	GameStorage.remove_game(saved_games, game_id)
	_persist_saved_games()
	if active_game.get("id") == game_id:
		active_game = {}
	active_game_updated.emit()

func clear_active_game() -> void:
	delete_game(active_game.get("id", ""))

func clear_all_saved_games() -> void:
	saved_games.clear()
	active_game = {}
	_persist_saved_games()
	GameStorage.remove_file_if_exists(ACTIVE_GAME_PATH)
	active_game_updated.emit()

func get_game_party_summary(game: Dictionary) -> String:
	return Roster.party_summary(game)

## Une partie jouable exige au moins une carte existante.
## Si `map_ids` est vide et `allow_fallback` est vrai, reprend les cartes du scénario / démos liées.
func resolve_start_map_ids(
	scenario_id: String,
	quest_format: String,
	map_ids: Array = [],
	allow_fallback: bool = true
) -> Array:
	var resolved: Array = []
	if not map_ids.is_empty():
		for mid in map_ids:
			var id := str(mid).strip_edges()
			if not id.is_empty():
				resolved.append(id)
	elif allow_fallback:
		resolved = MapData.get_map_ids_for_scenario(scenario_id, quest_format)
	resolved = expand_map_ids_with_linked_locals(resolved)
	var valid: Array = []
	for mid in resolved:
		var id := str(mid)
		if MapData.get_by_id(id).is_empty():
			continue
		if valid.has(id):
			continue
		valid.append(id)
	return valid

func create_new_game(scenario_id: String, mode: String, gm_type: String, quest_format: String, party_members: Array, map_ids: Array = []) -> Dictionary:
	var scenario := get_scenario_by_id(scenario_id)
	var resolved_map_ids: Array = resolve_start_map_ids(scenario_id, quest_format, map_ids, true)
	var start_scene_id := str(scenario.get("startSceneId", ""))
	if start_scene_id.is_empty():
		start_scene_id = QuestNavigation.get_scene_id_at_index(scenario, 0)
	var start_scene := QuestNavigation.get_scene_by_id(scenario, start_scene_id)
	var start_map_ids := QuestNavigation.get_scene_map_ids(start_scene)
	for mid in start_map_ids:
		var id := str(mid)
		if id.is_empty() or MapData.get_by_id(id).is_empty():
			continue
		if not resolved_map_ids.has(id):
			resolved_map_ids.append(id)
	resolved_map_ids = expand_map_ids_with_linked_locals(resolved_map_ids)
	if resolved_map_ids.is_empty():
		push_warning("Impossible de créer une partie sans carte (scénario « %s »)." % scenario_id)
		return {}
	var start_index := QuestNavigation.get_scene_index(scenario, start_scene_id)
	var now := Time.get_unix_time_from_system()
	var initial_map_id := ""
	if not start_map_ids.is_empty() and resolved_map_ids.has(str(start_map_ids[0])):
		initial_map_id = str(start_map_ids[0])
	var new_game := {
		"id": generate_id("game"),
		"scenarioId": scenario_id,
		"scenarioTitle": scenario.get("title", "Aventure"),
		"questFormat": quest_format,
		"mode": mode, # "solo" ou "multi"
		"gmType": gm_type, # "ai" ou "human"
		"party": party_members,
		"mapIds": resolved_map_ids,
		"mapPlayState": {},
		"mapNavigation": { "view": "world", "worldMapId": null, "localMapId": null, "worldCell": null },
		"currentMapId": initial_map_id,
		"currentSceneId": start_scene_id,
		"currentSceneIndex": maxi(0, start_index),
		"visitedSceneIds": [start_scene_id] if not start_scene_id.is_empty() else [],
		"sceneHistory": [{
			"sceneId": start_scene_id,
			"enteredAt": now,
			"fromSceneId": "",
			"reason": "Début de l'aventure",
		}] if not start_scene_id.is_empty() else [],
		"turnIndex": 0,
		"waitingForGm": false,
		"gmName": "MJ",
		"log": [],
		"status": "playing",
		"startedAt": now
	}
	
	# Message d'accueil / introduction au journal
	var welcome_text := "Bienvenue dans l'aventure [b]%s[/b] !\n" % scenario.get("title", "Aventure")
	if not scenario.get("synopsis", "").is_empty():
		welcome_text += scenario.get("synopsis") + "\n\n"
	
	if not start_scene.is_empty():
		welcome_text += "[b]%s[/b]\n%s" % [start_scene.get("title", ""), start_scene.get("content", "")]
	
	new_game["log"].append({
		"author": "MJ" if gm_type == "human" else "MJ (IA)",
		"type": "gm",
		"text": welcome_text,
		"time": Time.get_time_string_from_system()
	})
	
	active_game = new_game
	ensure_map_play_state()
	init_all_world_map_fog()
	init_investigation_clues_for_game()
	_ensure_party_tokens_on_world_maps()
	_apply_valbois_demo()
	save_active_game()
	return active_game

func add_log_entry(author: String, text: String, type: String = "player") -> void:
	if active_game.is_empty():
		return
	var entry := {
		"author": author,
		"type": type,
		"text": text,
		"time": Time.get_time_string_from_system()
	}
	active_game["log"].append(entry)
	save_active_game()

# ---------------------------------------------------------------------------
# Traversée de l'eau (P2.17 — règle de table)
# ---------------------------------------------------------------------------

## Règle de table pour la traversée de l'eau : "free" (défaut, liberté du MJ) |
## "difficult" (traversée tolérée, signalée au journal) | "blocked" (l'eau
## profonde exige un pont ou une barque — flottaison).
func get_water_traversal() -> String:
	if active_game.is_empty():
		return "free"
	var rules: Dictionary = active_game.get("rules", {}) \
		if active_game.get("rules") is Dictionary else {}
	return str(rules.get("waterTraversal", "free"))

func set_water_traversal(mode: String) -> void:
	if active_game.is_empty() or mode not in ["free", "difficult", "blocked"]:
		return
	var rules: Dictionary = active_game.get("rules", {}) \
		if active_game.get("rules") is Dictionary else {}
	rules["waterTraversal"] = mode
	active_game["rules"] = rules

## Entrée « système » SANS sauvegarde (l'appelant, ex. `apply_map_op`, sauvegarde).
func _append_system_log(text: String) -> void:
	if active_game.is_empty():
		return
	active_game["log"].append({
		"author": "Système", "type": "system", "text": text,
		"time": Time.get_time_string_from_system(),
	})

func get_playable_members() -> Array:
	return Roster.playable_members(active_game)

func get_active_member() -> Dictionary:
	return Roster.active_member(active_game)

func next_turn() -> void:
	if TurnFlow.next_turn(active_game):
		save_active_game()

## Journalise l'action d'un joueur. N'avance pas le tour : le MJ décide
## ensuite s'il valide (Tour suivant) ou laisse rejouer le même personnage.
func apply_player_action(author: String, action: String) -> void:
	if active_game.is_empty():
		return
	add_log_entry(author, action, "player")
	try_auto_move_from_action(action)
	maybe_reveal_investigation_from_action(action)
	if str(active_game.get("gmType", "ai")) == "human":
		set_waiting_for_gm(true)

## Le MJ passe explicitement au joueur suivant. Diffuser / scène ne le font pas.
func advance_player_turn() -> void:
	if TurnFlow.advance_player_turn(active_game):
		save_active_game()

func set_waiting_for_gm(waiting: bool) -> void:
	if TurnFlow.set_waiting_for_gm(active_game, waiting):
		save_active_game()

func is_waiting_for_gm() -> bool:
	return TurnFlow.is_waiting_for_gm(active_game)

func get_scenario_npcs() -> Array:
	if active_game.is_empty():
		return []
	var scenario := get_scenario_by_id(active_game.get("scenarioId", ""))
	return scenario.get("npcs", [])

## PNJ du scénario + jetons / marqueurs de carte, dédupliqués par nom.
func list_session_npcs() -> Array:
	var result: Array = []
	var seen: Dictionary = {}
	for npc_variant in get_scenario_npcs():
		if typeof(npc_variant) != TYPE_DICTIONARY:
			continue
		_append_session_npc(result, seen, npc_variant)
	if active_game.is_empty():
		return result
	for map_id_variant in active_game.get("mapIds", []):
		var map_id := str(map_id_variant)
		var map_def := MapData.get_by_id(map_id)
		for mk_variant in map_def.get("markers", []):
			if typeof(mk_variant) != TYPE_DICTIONARY:
				continue
			var mk: Dictionary = mk_variant
			if str(mk.get("type", "")) != "npc":
				continue
			_append_session_npc(result, seen, {
				"name": str(mk.get("label", mk.get("name", ""))),
				"role": str(mk.get("role", "PNJ")),
				"emoji": str(mk.get("emoji", "")),
				"x": mk.get("x", -1),
				"y": mk.get("y", -1),
			})
		for tok_variant in get_map_play_tokens(map_id):
			if typeof(tok_variant) != TYPE_DICTIONARY:
				continue
			var tok: Dictionary = tok_variant
			if not _token_is_npc_speaker(tok):
				continue
			_append_session_npc(result, seen, {
				"name": str(tok.get("label", tok.get("name", ""))),
				"role": str(tok.get("role", "PNJ")),
				"emoji": str(tok.get("emoji", "")),
				"x": tok.get("x", -1),
				"y": tok.get("y", -1),
			})
	return result

func find_speaker_grid(speaker_name: String) -> Vector2:
	var needle := speaker_name.strip_edges().to_lower()
	if needle.is_empty() or active_game.is_empty():
		return Vector2(-1, -1)
	for npc_variant in list_session_npcs():
		var npc: Dictionary = npc_variant
		var npc_name := str(npc.get("name", "")).strip_edges().to_lower()
		if npc_name.is_empty():
			continue
		if npc_name == needle or npc_name.begins_with(needle) or needle.begins_with(npc_name):
			if npc.has("x") and npc.has("y") and float(npc.get("x", -1)) >= 0.0:
				return Vector2(float(npc.get("x", 0)), float(npc.get("y", 0)))
	for map_id_variant in active_game.get("mapIds", []):
		var map_id := str(map_id_variant)
		for tok_variant in get_map_play_tokens(map_id):
			if typeof(tok_variant) != TYPE_DICTIONARY:
				continue
			var tok: Dictionary = tok_variant
			var label := str(tok.get("label", tok.get("name", ""))).strip_edges().to_lower()
			if label.is_empty():
				continue
			if label == needle or label.begins_with(needle) or needle.begins_with(label):
				return Vector2(float(tok.get("x", 0)), float(tok.get("y", 0)))
		var map_def := MapData.get_by_id(map_id)
		for mk_variant in map_def.get("markers", []):
			if typeof(mk_variant) != TYPE_DICTIONARY:
				continue
			var mk: Dictionary = mk_variant
			var label := str(mk.get("label", "")).strip_edges().to_lower()
			if label.is_empty():
				continue
			if label == needle or label.begins_with(needle) or needle.begins_with(label):
				return Vector2(float(mk.get("x", 0)), float(mk.get("y", 0)))
	return Vector2(-1, -1)

static func _token_is_npc_speaker(tok: Dictionary) -> bool:
	var kind := str(tok.get("kind", ""))
	if kind == "member":
		return false
	if kind == "npc":
		return true
	return str(tok.get("markerType", "")) == "npc"

static func _append_session_npc(result: Array, seen: Dictionary, npc: Dictionary) -> void:
	var npc_name := str(npc.get("name", "")).strip_edges()
	if npc_name.is_empty():
		return
	var key := npc_name.to_lower()
	if seen.has(key):
		return
	seen[key] = true
	var row := {
		"name": npc_name,
		"role": str(npc.get("role", "")),
		"emoji": str(npc.get("emoji", "")),
	}
	if npc.has("x"):
		row["x"] = npc.get("x")
	if npc.has("y"):
		row["y"] = npc.get("y")
	result.append(row)

func can_member_act(client_id: String) -> bool:
	return TurnFlow.can_member_act(active_game, client_id)

func get_gm_display_name() -> String:
	return TurnFlow.gm_display_name(active_game)

func advance_scene() -> bool:
	if active_game.is_empty():
		return false
	var scenario := get_scenario_by_id(active_game.get("scenarioId", ""))
	var current_id := QuestNavigation.resolve_current_scene_id(active_game, scenario)
	var transitions := QuestNavigation.get_available_transitions(scenario, current_id)
	var default_transition := QuestNavigation.get_default_transition(transitions)
	if not default_transition.is_empty():
		return go_to_scene(str(default_transition.get("to", "")), str(default_transition.get("label", "Suite de l'aventure")))
	var cur: int = int(active_game.get("currentSceneIndex", 0))
	var scenes: Array = scenario.get("scenes", [])
	if cur + 1 < scenes.size():
		var next_id := QuestNavigation.get_scene_id_at_index(scenario, cur + 1)
		return go_to_scene(next_id, "Scène suivante")
	return complete_scenario()

func go_to_scene(scene_id: String, reason: String = "") -> bool:
	if active_game.is_empty() or active_game.get("status") == "completed":
		return false
	var scenario := get_scenario_by_id(active_game.get("scenarioId", ""))
	var target_id := str(scene_id).strip_edges()
	var target_scene := QuestNavigation.get_scene_by_id(scenario, target_id)
	if target_scene.is_empty():
		return false
	var current_id := QuestNavigation.resolve_current_scene_id(active_game, scenario)
	if current_id == target_id:
		return false

	_close_current_scene_history_entry()

	active_game["currentSceneId"] = target_id
	active_game["currentSceneIndex"] = maxi(0, QuestNavigation.get_scene_index(scenario, target_id))
	active_game["waitingForGm"] = false

	var visited: Array = active_game.get("visitedSceneIds", [])
	if typeof(visited) != TYPE_ARRAY:
		visited = []
	if not visited.has(target_id):
		visited.append(target_id)
	active_game["visitedSceneIds"] = visited

	var history: Array = active_game.get("sceneHistory", [])
	if typeof(history) != TYPE_ARRAY:
		history = []
	history.append({
		"sceneId": target_id,
		"enteredAt": Time.get_unix_time_from_system(),
		"fromSceneId": current_id,
		"reason": reason,
	})
	active_game["sceneHistory"] = history

	var gm_author := get_gm_display_name() if active_game.get("gmType", "ai") == "human" else "MJ"
	var transition_note := ""
	if not reason.is_empty():
		transition_note = "\n[i](%s)[/i]" % reason
	add_log_entry(
		gm_author,
		"[b]Nouvelle scène : %s[/b]%s\n%s" % [
			target_scene.get("title", ""),
			transition_note,
			target_scene.get("content", ""),
		],
		"gm"
	)
	_apply_scene_map_links(target_scene)
	_reveal_world_on_scene_advance()
	_reveal_investigation_on_scene_advance()
	save_active_game()
	return true

func _apply_scene_map_links(scene: Dictionary) -> void:
	if active_game.is_empty() or scene.is_empty():
		return
	var scene_maps := QuestNavigation.get_scene_map_ids(scene)
	if scene_maps.is_empty():
		return
	var map_ids: Array = active_game.get("mapIds", [])
	if typeof(map_ids) != TYPE_ARRAY:
		map_ids = []
	var changed := false
	for mid in scene_maps:
		var id := str(mid)
		if id.is_empty() or MapData.get_by_id(id).is_empty():
			continue
		if not map_ids.has(id):
			map_ids.append(id)
			changed = true
	if changed:
		active_game["mapIds"] = expand_map_ids_with_linked_locals(map_ids)
	var primary := str(scene_maps[0])
	if primary.is_empty() or MapData.get_by_id(primary).is_empty():
		return
	active_game["currentMapId"] = primary
	var map_data := MapData.get_by_id(primary)
	if MapData.is_world_map(map_data):
		active_game["mapNavigation"] = {
			"view": "world",
			"worldMapId": primary,
			"localMapId": null,
			"worldCell": null,
		}
	else:
		var world_id := ""
		for mid in active_game.get("mapIds", []):
			var candidate := MapData.get_by_id(str(mid))
			if not candidate.is_empty() and MapData.is_world_map(candidate):
				world_id = str(mid)
				break
		active_game["mapNavigation"] = {
			"view": "local",
			"worldMapId": world_id if not world_id.is_empty() else null,
			"localMapId": primary,
			"worldCell": null,
		}

func complete_scenario(reason: String = "") -> bool:
	if active_game.is_empty():
		return false
	_close_current_scene_history_entry()
	var suffix := ""
	if not reason.is_empty():
		suffix = " %s" % reason
	add_log_entry("Système", "[b]Fin du scénario atteinte ![/b]%s" % suffix, "system")
	TurnFlow.mark_completed(active_game)
	save_active_game()
	return true

func get_current_scene() -> Dictionary:
	if active_game.is_empty():
		return {}
	var scenario := get_scenario_by_id(active_game.get("scenarioId", ""))
	var current_id := QuestNavigation.resolve_current_scene_id(active_game, scenario)
	return QuestNavigation.get_scene_by_id(scenario, current_id)

# ---------------------------------------------------------------------------
# Notes du MJ (bloc-notes par scène)
# ---------------------------------------------------------------------------

func _current_scene_notes_key() -> String:
	var scene := get_current_scene()
	var scene_id := str(scene.get("id", ""))
	return scene_id if not scene_id.is_empty() else "__session__"

func get_scene_notes(scene_id: String = "") -> String:
	if active_game.is_empty():
		return ""
	var key := scene_id if not scene_id.is_empty() else _current_scene_notes_key()
	var notes: Dictionary = active_game.get("gmNotes", {})
	return str(notes.get(key, ""))

## Écrit le bloc-notes sans émettre `active_game_updated` : la frappe au clavier
## ne doit pas déclencher un rafraîchissement complet de l'interface.
func set_scene_notes(text: String, scene_id: String = "") -> void:
	if active_game.is_empty():
		return
	var key := scene_id if not scene_id.is_empty() else _current_scene_notes_key()
	var notes: Dictionary = active_game.get("gmNotes", {})
	if str(notes.get(key, "")) == text:
		return
	notes[key] = text
	active_game["gmNotes"] = notes
	active_game["updatedAt"] = Time.get_unix_time_from_system()
	_upsert_saved_game_entry(active_game.duplicate(true), false)

func get_scene_navigation_summary() -> Dictionary:
	if active_game.is_empty():
		return {}
	var scenario := get_scenario_by_id(active_game.get("scenarioId", ""))
	var current_id := QuestNavigation.resolve_current_scene_id(active_game, scenario)
	return {
		"currentSceneId": current_id,
		"currentScene": QuestNavigation.get_scene_by_id(scenario, current_id),
		"transitions": QuestNavigation.get_available_transitions(scenario, current_id),
		"visitedSceneIds": active_game.get("visitedSceneIds", []),
		"sceneHistory": active_game.get("sceneHistory", []),
		"progressLabel": QuestNavigation.format_progress_label(scenario, active_game),
		"isTerminal": QuestNavigation.is_terminal_scene(scenario, current_id),
	}

func _ensure_navigation_state() -> void:
	if active_game.is_empty():
		return
	var scenario := get_scenario_by_id(active_game.get("scenarioId", ""))
	if scenario.is_empty():
		return
	var current_id := QuestNavigation.resolve_current_scene_id(active_game, scenario)
	active_game["currentSceneId"] = current_id
	active_game["currentSceneIndex"] = maxi(0, QuestNavigation.get_scene_index(scenario, current_id))
	if not active_game.has("visitedSceneIds") or typeof(active_game["visitedSceneIds"]) != TYPE_ARRAY:
		active_game["visitedSceneIds"] = [current_id] if not current_id.is_empty() else []
	elif not current_id.is_empty() and not active_game["visitedSceneIds"].has(current_id):
		active_game["visitedSceneIds"].append(current_id)
	if not active_game.has("sceneHistory") or typeof(active_game["sceneHistory"]) != TYPE_ARRAY or active_game["sceneHistory"].is_empty():
		active_game["sceneHistory"] = [{
			"sceneId": current_id,
			"enteredAt": active_game.get("startedAt", Time.get_unix_time_from_system()),
			"fromSceneId": "",
			"reason": "Reprise de partie",
		}] if not current_id.is_empty() else []

func _close_current_scene_history_entry() -> void:
	var history: Array = active_game.get("sceneHistory", [])
	if typeof(history) != TYPE_ARRAY or history.is_empty():
		return
	var last_entry: Dictionary = history[history.size() - 1]
	if last_entry.has("exitedAt"):
		return
	last_entry["exitedAt"] = Time.get_unix_time_from_system()
	history[history.size() - 1] = last_entry
	active_game["sceneHistory"] = history

func apply_server_state(state: Dictionary) -> void:
	active_game = sync_game_scenario_metadata(state.duplicate(true))
	_ensure_navigation_state()
	if not active_game.has("mapIds") or active_game["mapIds"].is_empty():
		var scn_id: String = active_game.get("scenarioId", "")
		var qf: String = active_game.get("questFormat", "oneshot")
		active_game["mapIds"] = expand_map_ids_with_linked_locals(MapData.get_map_ids_for_scenario(scn_id, qf))
	if not active_game.has("mapPlayState"):
		active_game["mapPlayState"] = {}
	if not active_game.has("mapNavigation"):
		active_game["mapNavigation"] = { "view": "world", "worldMapId": null, "localMapId": null, "worldCell": null }
	if not active_game.has("waitingForGm"):
		active_game["waitingForGm"] = false
	if not active_game.has("gmName"):
		active_game["gmName"] = "MJ"
	ensure_map_play_state()
	init_all_world_map_fog()
	if active_game.get("questFormat", "") == "investigation":
		for map_id in active_game.get("mapIds", []):
			if get_revealed_markers(str(map_id)).is_empty():
				init_investigation_clues(str(map_id))
	active_game["status"] = "playing" if state.get("status", "playing") == "playing" else state.get("status", "playing")
	save_active_game()

# ==============================================================================
# CARTES INTERACTIVES
# ==============================================================================

func ensure_map_play_state() -> void:
	if active_game.is_empty():
		return
	if not active_game.has("mapPlayState") or typeof(active_game["mapPlayState"]) != TYPE_DICTIONARY:
		active_game["mapPlayState"] = {}
	if not active_game.has("mapIds") or typeof(active_game["mapIds"]) != TYPE_ARRAY:
		active_game["mapIds"] = []
	if not active_game.has("mapNavigation") or typeof(active_game["mapNavigation"]) != TYPE_DICTIONARY:
		active_game["mapNavigation"] = { "view": "world", "worldMapId": null, "localMapId": null, "worldCell": null }
	if not active_game.has("mapModeOverrides") or typeof(active_game["mapModeOverrides"]) != TYPE_DICTIONARY:
		active_game["mapModeOverrides"] = {}

func get_effective_render_mode(map_id: String) -> String:
	if active_game.is_empty():
		return MapData.RENDER_MODE_SIMPLE
	var overrides: Dictionary = active_game.get("mapModeOverrides", {})
	if overrides.has(map_id):
		return MapData.RENDER_MODE_COMPLEX if overrides[map_id] == MapData.RENDER_MODE_COMPLEX else MapData.RENDER_MODE_SIMPLE
	var map_data := MapData.get_by_id(map_id)
	return MapData.get_render_mode(map_data)

func set_map_render_mode_override(map_id: String, mode: String) -> void:
	ensure_map_play_state()
	var overrides: Dictionary = active_game.get("mapModeOverrides", {})
	overrides[map_id] = MapData.RENDER_MODE_COMPLEX if mode == MapData.RENDER_MODE_COMPLEX else MapData.RENDER_MODE_SIMPLE
	active_game["mapModeOverrides"] = overrides
	save_map_play_and_sync()

func save_map_play_and_sync() -> void:
	save_active_game()
	if _suppress_full_map_sync:
		return
	if MultiplayerManager.is_p2p_host() and MultiplayerManager.is_p2p_active():
		MultiplayerManager.broadcast_state()

func get_map_play_entry(map_id: String) -> Dictionary:
	ensure_map_play_state()
	var mps: Dictionary = active_game["mapPlayState"]
	if not mps.has(map_id):
		mps[map_id] = {
			"tokens": [], "explored": [], "exploreLevel": 0,
			"revealedMarkers": [], "revealedLinks": [],
			"fogRevealed": [], "effects": [], "zones": [],
			"viewState": {}, "selectedTokenId": "",
		}
	var entry: Dictionary = mps[map_id]
	if not entry.has("tokens") or typeof(entry["tokens"]) != TYPE_ARRAY:
		entry["tokens"] = []
	if not entry.has("explored") or typeof(entry["explored"]) != TYPE_ARRAY:
		entry["explored"] = []
	if not entry.has("exploreLevel"):
		entry["exploreLevel"] = 0
	if not entry.has("revealedMarkers") or typeof(entry["revealedMarkers"]) != TYPE_ARRAY:
		entry["revealedMarkers"] = []
	if not entry.has("revealedLinks") or typeof(entry["revealedLinks"]) != TYPE_ARRAY:
		entry["revealedLinks"] = []
	if not entry.has("fogRevealed") or typeof(entry["fogRevealed"]) != TYPE_ARRAY:
		entry["fogRevealed"] = []
	if not entry.has("effects") or typeof(entry["effects"]) != TYPE_ARRAY:
		entry["effects"] = []
	if not entry.has("zones") or typeof(entry["zones"]) != TYPE_ARRAY:
		entry["zones"] = []
	if not entry.has("viewState") or typeof(entry["viewState"]) != TYPE_DICTIONARY:
		entry["viewState"] = {}
	if not entry.has("selectedTokenId"):
		entry["selectedTokenId"] = ""
	if not entry.has("doorStates") or typeof(entry["doorStates"]) != TYPE_DICTIONARY:
		entry["doorStates"] = {}
	if not entry.has("visibleNow") or typeof(entry["visibleNow"]) != TYPE_ARRAY:
		entry["visibleNow"] = []
	if not entry.has("suppressedMarkers") or typeof(entry["suppressedMarkers"]) != TYPE_ARRAY:
		entry["suppressedMarkers"] = []
	if not entry.has("suppressedAreas") or typeof(entry["suppressedAreas"]) != TYPE_ARRAY:
		entry["suppressedAreas"] = []
	if not entry.has("suppressedLinks") or typeof(entry["suppressedLinks"]) != TYPE_ARRAY:
		entry["suppressedLinks"] = []
	if not entry.has("suppressedProps") or typeof(entry["suppressedProps"]) != TYPE_ARRAY:
		entry["suppressedProps"] = []
	_seed_play_defaults_from_map(map_id, entry)
	_dedupe_member_tokens(entry)
	return entry

func _dedupe_member_tokens(entry: Dictionary) -> void:
	var seen: Dictionary = {}
	var kept: Array = []
	for tok_variant in entry.get("tokens", []):
		if not tok_variant is Dictionary:
			continue
		var tok: Dictionary = tok_variant
		if str(tok.get("kind", "")) == "member":
			var mid := str(tok.get("memberId", ""))
			if not mid.is_empty():
				if seen.has(mid):
					continue
				seen[mid] = true
		kept.append(tok)
	entry["tokens"] = kept

func _seed_play_defaults_from_map(map_id: String, entry: Dictionary) -> void:
	if bool(entry.get("playDefaultsSeeded", false)):
		return
	var map_def := MapData.get_by_id(map_id)
	if map_def.is_empty():
		return
	var pd := MapData.ensure_play_defaults(map_def)
	entry["playDefaultsSeeded"] = true
	if entry["tokens"].is_empty() and pd.get("tokens", []).size() > 0:
		entry["tokens"] = pd["tokens"].duplicate(true)
	if entry["effects"].is_empty() and pd.get("effects", []).size() > 0:
		entry["effects"] = pd["effects"].duplicate(true)
	if entry["zones"].is_empty() and pd.get("zones", []).size() > 0:
		entry["zones"] = pd["zones"].duplicate(true)
	if entry["fogRevealed"].is_empty() and pd.get("fogRevealed", []).size() > 0:
		entry["fogRevealed"] = pd["fogRevealed"].duplicate(true)
	if entry["viewState"].is_empty() and not pd.get("viewState", {}).is_empty():
		entry["viewState"] = pd["viewState"].duplicate(true)
	_enrich_member_token_portraits(entry)

func _enrich_member_token_portraits(entry: Dictionary) -> void:
	for tok_variant in entry.get("tokens", []):
		if not tok_variant is Dictionary:
			continue
		var tok: Dictionary = tok_variant
		if str(tok.get("kind", "")) != "member":
			continue
		var mid := str(tok.get("memberId", ""))
		var member := _find_party_member(mid)
		if member.is_empty():
			member = get_character_by_id(mid)
		var portrait := str(member.get("portrait", member.get("image", ""))).strip_edges()
		if portrait.is_empty():
			continue
		tok["image"] = portrait
		if str(tok.get("label", "")).is_empty():
			tok["label"] = str(member.get("name", "Héros"))

func _apply_valbois_demo() -> void:
	if active_game.is_empty() or str(active_game.get("scenarioId", "")) != "demo-valbois":
		return
	var party: Array = active_game.get("party", [])
	var found := false
	for i in range(party.size()):
		if str(party[i].get("id", "")) == "char-kael" or str(party[i].get("name", "")) == "Kael":
			var kael := make_kael_party_member()
			for key in ["clientId", "isHuman", "isPlayer", "isBot", "inventory"]:
				if party[i].has(key):
					kael[key] = party[i][key]
			party[i] = kael
			found = true
			break
	# Solo : injecte Kael. Multi avec groupe déjà peuplé (LAN) : on n'ajoute pas.
	if not found and str(active_game.get("mode", "solo")) == "solo":
		party.insert(0, make_kael_party_member())
	active_game["party"] = party
	_ensure_party_inventories()
	if str(active_game.get("mode", "solo")) == "multi" and get_playable_members().size() >= 2:
		_seed_valbois_party_tokens()

	var village_id := "demo-valbois-village"
	var place_id := "demo-valbois-place"
	var ids: Array = active_game.get("mapIds", [])
	for extra in [village_id, place_id]:
		if not extra.is_empty() and not ids.has(extra) and not MapData.get_by_id(extra).is_empty():
			ids.append(extra)
	active_game["mapIds"] = ids

	var overrides: Dictionary = active_game.get("mapModeOverrides", {})
	if not MapData.get_by_id(village_id).is_empty():
		overrides[village_id] = MapData.RENDER_MODE_COMPLEX
	if not MapData.get_by_id(place_id).is_empty():
		overrides[place_id] = MapData.RENDER_MODE_COMPLEX
	active_game["mapModeOverrides"] = overrides
	active_game["waitingForGm"] = false
	if str(active_game.get("gmName", "")) == "MJ":
		active_game["gmName"] = "MJ Démo Valbois"
	active_game["mapNavigation"] = {
		"view": "local",
		"localMapId": village_id,
		"worldMapId": null,
		"worldCell": null,
		"areaStack": [],
	}

	add_log_entry("Système", "Démo Valbois — vous êtes au village. Cliquez la Place du Marché pour y entrer.", "system")

## Démarre une table Valbois 3 joueurs + MJ humain (vue MJ, pas forcePlayerView).
func start_valbois_party_session() -> bool:
	if MapData.get_by_id("demo-valbois-village").is_empty():
		push_error("[VALBOIS] Carte complexe introuvable.")
		return false
	reload_builtin_scenarios()
	var party: Array = [
		{
			"id": "char-aria",
			"name": "Aria",
			"race": "Elfe",
			"class": "Rôdeuse",
			"hp": 12,
			"ac": 14,
			"isPlayer": true,
			"isHuman": true,
			"isBot": false,
			"clientId": "joueur-aria",
			"inventory": [
				{"id": "item-arc", "name": "Arc court", "qty": 1},
				{"id": "item-rations", "name": "Rations", "qty": 2},
			],
		},
		{
			"id": "char-thorin",
			"name": "Thorin",
			"race": "Nain",
			"class": "Guerrier",
			"hp": 14,
			"ac": 16,
			"isPlayer": true,
			"isHuman": true,
			"isBot": false,
			"clientId": "joueur-thorin",
			"inventory": [
				{"id": "item-hache", "name": "Hache de guerre", "qty": 1},
				{"id": "item-bouclier", "name": "Bouclier", "qty": 1},
			],
		},
		make_kael_party_member(),
	]
	party[2]["clientId"] = "joueur-kael"
	party[2]["inventory"] = [
		{"id": "item-crochets", "name": "Crochets de serrure", "qty": 1},
		{"id": "item-cape", "name": "Cape sombre", "qty": 1},
	]
	create_new_game(
		"demo-valbois",
		"multi",
		"human",
		"oneshot",
		party,
		["demo-valbois-village", "demo-valbois-place"]
	)
	if active_game.is_empty():
		return false
	active_game["forcePlayerView"] = false
	active_game["allowGmProxyActions"] = true
	active_game["gmName"] = "MJ Valbois"
	active_game["waitingForGm"] = false
	active_game["turnIndex"] = 0
	_ensure_party_inventories()
	_seed_valbois_party_tokens()
	if MultiplayerManager != null:
		MultiplayerManager.player_role = "gm"
		MultiplayerManager.player_name = "MJ Valbois"
		MultiplayerManager.is_gm = true
	save_active_game()
	return true

func _seed_valbois_party_tokens() -> void:
	var village_id := "demo-valbois-village"
	var place_id := "demo-valbois-place"
	var village := MapData.get_by_id(village_id)
	var place := MapData.get_by_id(place_id)
	if village.is_empty():
		return
	var vw := float(village.get("width", 24))
	var vh := float(village.get("height", 16))
	var members: Array = get_playable_members()
	if members.is_empty():
		members = active_game.get("party", [])
	var n := maxi(members.size(), 1)
	var i := 0
	for member_variant in members:
		if typeof(member_variant) != TYPE_DICTIONARY:
			continue
		var mid := str(member_variant.get("id", ""))
		if mid.is_empty():
			continue
		var ox := 0.24 + 0.04 * float(i)
		var oy := 0.36 + 0.03 * float(i % 3)
		place_complex_member_token(village_id, vw * ox, vh * oy, mid)
		if not place.is_empty():
			var pw := float(place.get("width", 20))
			var ph := float(place.get("height", 14))
			place_complex_member_token(
				place_id,
				pw * (0.44 + 0.04 * float(i)),
				ph * (0.52 + 0.03 * float(i % 2)),
				mid
			)
		i += 1
		if i >= n + 2:
			break
	save_map_play_and_sync()

# ---------------------------------------------------------------------------
# Inventaire de session
# ---------------------------------------------------------------------------

func _ensure_party_inventories() -> void:
	Roster.ensure_inventories(active_game)

func get_member_inventory(member_id: String) -> Array:
	return Roster.member_inventory(active_game, member_id)

func find_party_member_id_by_name(member_name: String) -> String:
	return Roster.find_member_id_by_name(active_game, member_name)

func give_item_to_member(member_id: String, item_id: String, item_name: String, qty: int = 1, silent: bool = false) -> bool:
	if active_game.is_empty() or member_id.is_empty() or item_id.is_empty() or qty <= 0:
		return false
	_ensure_party_inventories()
	var member := _find_party_member(member_id)
	if member.is_empty():
		return false
	var inv: Array = member.get("inventory", [])
	var found := false
	for it_variant in inv:
		if typeof(it_variant) != TYPE_DICTIONARY:
			continue
		var it: Dictionary = it_variant
		if str(it.get("id", "")) == item_id:
			it["qty"] = int(it.get("qty", 0)) + qty
			if not item_name.is_empty():
				it["name"] = item_name
			found = true
			break
	if not found:
		inv.append({"id": item_id, "name": item_name if not item_name.is_empty() else item_id, "qty": qty})
	member["inventory"] = inv
	if not silent:
		add_log_entry(
			"Système",
			"%s obtient [b]%s[/b] ×%d." % [str(member.get("name", "Héros")), item_name if not item_name.is_empty() else item_id, qty],
			"system"
		)
	save_active_game()
	# Lanterne en inventaire = source de lumière dès que la nuit est active.
	if _item_is_lantern(item_id, item_name) and is_session_night():
		save_map_play_and_sync()
	return true

# ---------------------------------------------------------------------------
# Atmosphère de session (nuit + lanternes portées)
# ---------------------------------------------------------------------------

func get_session_atmosphere() -> Dictionary:
	if active_game.is_empty():
		return {
			"nightMode": false,
			"nightAmbient": 0.22,
			"lanternRadius": 4.5,
			"lanternEnergy": 1.9,
			"lanternColor": "#ffb35c",
		}
	if not active_game.has("sessionAtmosphere") or typeof(active_game["sessionAtmosphere"]) != TYPE_DICTIONARY:
		active_game["sessionAtmosphere"] = {
			"nightMode": false,
			"nightAmbient": 0.22,
			"lanternRadius": 4.5,
			"lanternEnergy": 1.9,
			"lanternColor": "#ffb35c",
		}
	return active_game["sessionAtmosphere"]

func is_session_night() -> bool:
	return bool(get_session_atmosphere().get("nightMode", false))

func set_session_night(enabled: bool, ambient: float = -1.0) -> void:
	if active_game.is_empty():
		return
	var atm := get_session_atmosphere()
	atm["nightMode"] = enabled
	if ambient >= 0.0:
		atm["nightAmbient"] = clampf(ambient, 0.05, 0.6)
	elif enabled:
		atm["nightAmbient"] = maxf(float(atm.get("nightAmbient", 0.22)), 0.22)
	active_game["sessionAtmosphere"] = atm
	if enabled:
		add_log_entry("MJ", "La nuit tombe. Sans lanterne, vous êtes aveugle.", "gm")
	else:
		add_log_entry("MJ", "L'aube revient. Les lanternes s'éteignent.", "gm")
	save_map_play_and_sync()

func _item_is_lantern(item_id: String, item_name: String = "") -> bool:
	var blob := ("%s %s" % [item_id, item_name]).to_lower()
	return blob.contains("lantern") or blob.contains("torche") or blob.contains("torch")

func member_has_lantern(member_id: String) -> bool:
	if member_id.is_empty():
		return false
	for it_variant in get_member_inventory(member_id):
		if typeof(it_variant) != TYPE_DICTIONARY:
			continue
		var it: Dictionary = it_variant
		if int(it.get("qty", 0)) <= 0:
			continue
		if _item_is_lantern(str(it.get("id", "")), str(it.get("name", ""))):
			return true
	return false

func party_has_lantern() -> bool:
	for member_variant in active_game.get("party", []):
		if typeof(member_variant) != TYPE_DICTIONARY:
			continue
		if member_has_lantern(str(member_variant.get("id", ""))):
			return true
	return false

func local_member_is_night_blind() -> bool:
	if not is_session_night():
		return false
	var me: Dictionary = {}
	if MultiplayerManager != null and MultiplayerManager.has_method("get_my_party_member"):
		me = MultiplayerManager.get_my_party_member(active_game)
	if me.is_empty():
		return not party_has_lantern()
	return not member_has_lantern(str(me.get("id", "")))

func build_lantern_light_sources(map_id: String) -> Array:
	var sources: Array = []
	if not is_session_night() or map_id.is_empty():
		return sources
	var atm := get_session_atmosphere()
	var radius := float(atm.get("lanternRadius", 4.5))
	var energy := float(atm.get("lanternEnergy", 1.9))
	var color := str(atm.get("lanternColor", "#ffb35c"))
	for tok_variant in get_map_play_tokens(map_id):
		if typeof(tok_variant) != TYPE_DICTIONARY:
			continue
		var tok: Dictionary = tok_variant
		var mid := str(tok.get("memberId", ""))
		if mid.is_empty() or not member_has_lantern(mid):
			continue
		sources.append({
			"id": "lig-lantern-%s" % mid,
			"kind": "light",
			"x": float(tok.get("x", 0.0)),
			"y": float(tok.get("y", 0.0)),
			"w": 1.0,
			"h": 1.0,
			"radius": radius,
			"energy": energy,
			"color": color,
			"elevation": 0.55,
			"flicker": true,
			"shadows": false,
			"hidden": false,
			"revealsFog": false,
			"label": "Lanterne",
			"layer": 2,
		})
	return sources

## Duplique la carte catalogue et y injecte nuit/lanternes de session (sans muter MapData).
func apply_session_lighting_to_map(map_data: Dictionary) -> Dictionary:
	if map_data.is_empty():
		return map_data
	if not is_session_night():
		return map_data
	var out: Dictionary = map_data.duplicate(true)
	var light: Dictionary = MapData.get_lighting_config(out)
	light["nightMode"] = true
	light["nightAmbient"] = float(get_session_atmosphere().get("nightAmbient", 0.22))
	var kept: Array = []
	for src_variant in light.get("sources", []):
		if typeof(src_variant) != TYPE_DICTIONARY:
			continue
		var src: Dictionary = src_variant
		if str(src.get("id", "")).begins_with("lig-lantern-"):
			continue
		kept.append(src)
	kept.append_array(build_lantern_light_sources(str(out.get("id", ""))))
	light["sources"] = kept
	out["lighting"] = light
	return out

func take_item_from_member(member_id: String, item_id: String, qty: int = 1, silent: bool = false) -> bool:
	if active_game.is_empty() or member_id.is_empty() or item_id.is_empty() or qty <= 0:
		return false
	_ensure_party_inventories()
	var member := _find_party_member(member_id)
	if member.is_empty():
		return false
	var inv: Array = member.get("inventory", [])
	var kept: Array = []
	var removed := false
	var removed_name := item_id
	for it_variant in inv:
		if typeof(it_variant) != TYPE_DICTIONARY:
			continue
		var it: Dictionary = it_variant
		if str(it.get("id", "")) != item_id:
			kept.append(it)
			continue
		var have := int(it.get("qty", 0))
		if have < qty:
			return false
		removed = true
		removed_name = str(it.get("name", item_id))
		var left := have - qty
		if left > 0:
			it["qty"] = left
			kept.append(it)
	if not removed:
		return false
	member["inventory"] = kept
	if not silent:
		add_log_entry(
			"Système",
			"%s perd [b]%s[/b] ×%d." % [str(member.get("name", "Héros")), removed_name, qty],
			"system"
		)
	save_active_game()
	return true

func transfer_item(from_member_id: String, to_member_id: String, item_id: String, qty: int = 1) -> bool:
	var from_member := _find_party_member(from_member_id)
	if from_member.is_empty():
		return false
	var item_name := item_id
	for it_variant in from_member.get("inventory", []):
		if typeof(it_variant) != TYPE_DICTIONARY:
			continue
		var it: Dictionary = it_variant
		if str(it.get("id", "")) == item_id:
			item_name = str(it.get("name", item_id))
			break
	if not take_item_from_member(from_member_id, item_id, qty, true):
		return false
	if not give_item_to_member(to_member_id, item_id, item_name, qty, true):
		give_item_to_member(from_member_id, item_id, item_name, qty, true)
		return false
	var to_member := _find_party_member(to_member_id)
	add_log_entry(
		"Système",
		"%s donne [b]%s[/b] ×%d à %s." % [
			str(from_member.get("name", "?")),
			item_name,
			qty,
			str(to_member.get("name", "?")),
		],
		"system"
	)
	save_active_game()
	return true

func member_has_item(member_id: String, item_id: String, qty: int = 1) -> bool:
	for it_variant in get_member_inventory(member_id):
		if typeof(it_variant) != TYPE_DICTIONARY:
			continue
		var it: Dictionary = it_variant
		if str(it.get("id", "")) == item_id and int(it.get("qty", 0)) >= qty:
			return true
	return false

func find_member_token_id(map_id: String, member_id: String) -> String:
	for tok_variant in get_map_play_tokens(map_id):
		if typeof(tok_variant) != TYPE_DICTIONARY:
			continue
		var tok: Dictionary = tok_variant
		if str(tok.get("memberId", "")) == member_id:
			return str(tok.get("id", ""))
	return ""

func get_fog_revealed_cells(map_id: String) -> Array:
	return get_map_play_entry(map_id)["fogRevealed"]

func get_map_effects(map_id: String) -> Array:
	return get_map_play_entry(map_id)["effects"]

func get_map_zones(map_id: String) -> Array:
	return get_map_play_entry(map_id)["zones"]

func get_map_view_state(map_id: String) -> Dictionary:
	return get_map_play_entry(map_id)["viewState"]

func get_selected_token_id(map_id: String) -> String:
	return str(get_map_play_entry(map_id).get("selectedTokenId", ""))

func set_selected_token_id(map_id: String, token_id: String) -> void:
	get_map_play_entry(map_id)["selectedTokenId"] = token_id
	save_map_play_and_sync()

func reveal_fog_cells(map_id: String, cells: Array) -> void:
	var entry := get_map_play_entry(map_id)
	for key in cells:
		var k := str(key)
		if not entry["fogRevealed"].has(k):
			entry["fogRevealed"].append(k)
	save_map_play_and_sync()

func place_map_effect(map_id: String, preset: String, gx: float, gy: float, radius: float = 1.0, gm_only: bool = false, label: String = "") -> Dictionary:
	var entry := get_map_play_entry(map_id)
	var effect := {
		"id": generate_id("fx"),
		"type": "particles",
		"preset": preset,
		"x": gx, "y": gy,
		"radius": radius,
		"triggered": false,
		"label": label if not label.is_empty() else preset,
		"gmOnly": gm_only,
	}
	entry["effects"].append(effect)
	save_map_play_and_sync()
	return effect

func trigger_map_effect(map_id: String, effect_id: String) -> void:
	var entry := get_map_play_entry(map_id)
	for eff in entry["effects"]:
		if str(eff.get("id", "")) == effect_id:
			eff["triggered"] = true
			break
	save_map_play_and_sync()

func stop_map_effect(map_id: String, effect_id: String) -> void:
	var entry := get_map_play_entry(map_id)
	for eff in entry["effects"]:
		if str(eff.get("id", "")) == effect_id:
			eff["triggered"] = false
			break
	save_map_play_and_sync()

func place_map_zone(map_id: String, gx: float, gy: float, shape: String = "circle", radius: float = 1.5, label: String = "", color: String = "#c9a227", gm_only: bool = false) -> Dictionary:
	var entry := get_map_play_entry(map_id)
	var zone := {
		"id": generate_id("zone"),
		"shape": shape,
		"x": gx, "y": gy,
		"radius": radius,
		"width": radius * 2,
		"height": radius * 2,
		"w": radius * 2,
		"h": radius * 2,
		"label": label,
		"color": color,
		"gmOnly": gm_only,
	}
	entry["zones"].append(zone)
	save_map_play_and_sync()
	return zone

func move_complex_token(map_id: String, token_id: String, gx: float, gy: float) -> void:
	var entry := get_map_play_entry(map_id)
	for tok in entry["tokens"]:
		if str(tok.get("id", "")) == token_id:
			tok["x"] = gx
			tok["y"] = gy
			break
	if is_los_enabled(map_id):
		recompute_dynamic_fog(map_id)
	else:
		reveal_fog_around(map_id, gx, gy, SIMPLE_FOG_MOVE_RADIUS)
	save_map_play_and_sync()

# ===========================================================================
# Opérations de carte synchronisées
# ===========================================================================
#
# Plutôt que rediffuser tout `active_game` à chaque geste, les modifications de
# carte passent par de petites opérations. Le MJ fait autorité : un joueur
# soumet, le MJ valide, applique et rediffuse l'opération seule.

const MAP_OP_MOVE_TOKEN := "move_token"
const MAP_OP_PLACE := "place"
const MAP_OP_ERASE := "erase"
const MAP_OP_FOG_REVEAL := "fog_reveal"
const MAP_OP_FOG_HIDE := "fog_hide"
const MAP_OP_DOOR := "door"
const MAP_OP_EFFECT_TRIGGER := "effect_trigger"
const MAP_OP_SELECT := "select"
const MAP_OP_SET_BAR := "set_bar"
const MAP_OP_SET_AURA := "set_aura"
## Interaction de lieu (carte illustrée) : message / dé / fiche objet — jouée
## par un client, diffusée à toute la table (V1.5b).
const MAP_OP_AREA_INTERACTION := "area_interaction"

## Opérations qu'un joueur non-MJ peut demander de son propre chef.
const PLAYER_ALLOWED_OPS := [MAP_OP_MOVE_TOKEN, MAP_OP_DOOR, MAP_OP_SELECT, MAP_OP_SET_BAR, MAP_OP_AREA_INTERACTION]

## Point d'entrée unique de l'UI. En P2P côté joueur, l'opération part au MJ ;
## sinon elle est appliquée localement puis rediffusée si l'on est hôte.
func submit_map_op(map_id: String, op: Dictionary) -> bool:
	if MultiplayerManager.is_p2p_active() and not MultiplayerManager.is_p2p_host():
		MultiplayerManager.client_request_map_op(map_id, op)
		return true
	if not can_apply_map_op(map_id, op, MultiplayerManager.player_id):
		return false
	if not apply_map_op(map_id, op):
		return false
	save_active_game()
	MultiplayerManager.host_broadcast_map_op(map_id, op)
	return true

## Autorité : le MJ peut tout, un joueur ne touche qu'à son propre token
## (plus les portes et sa sélection).
func can_apply_map_op(map_id: String, op: Dictionary, player_id: String) -> bool:
	if not MultiplayerManager.is_p2p_active():
		return true
	if MultiplayerManager.is_gm_peer(player_id):
		return true
	var type := str(op.get("type", ""))
	if not PLAYER_ALLOWED_OPS.has(type):
		return false
	if type == MAP_OP_MOVE_TOKEN or type == MAP_OP_SET_BAR:
		return _player_owns_token(map_id, str(op.get("tokenId", "")), player_id)
	return true

func _player_owns_token(map_id: String, token_id: String, player_id: String) -> bool:
	if token_id.is_empty() or player_id.is_empty():
		return false
	var entry := get_map_play_entry(map_id)
	var member_id := ""
	for token_variant in entry["tokens"]:
		var token: Dictionary = token_variant
		if str(token.get("id", "")) == token_id:
			member_id = str(token.get("memberId", ""))
			break
	if member_id.is_empty():
		return false
	for member_variant in active_game.get("party", []):
		var member: Dictionary = member_variant
		if str(member.get("id", "")) == member_id:
			return str(member.get("clientId", "")) == player_id
	return false

## Applique une opération déjà autorisée. Ne diffuse rien : l'appelant décide.
## Les helpers internes (pose, brouillard, porte…) persistent mais ne
## rediffusent pas l'état complet grâce à `_suppress_full_map_sync`.
func apply_map_op(map_id: String, op: Dictionary) -> bool:
	if active_game.is_empty() or map_id.is_empty():
		return false
	var entry := get_map_play_entry(map_id)
	var previous := _suppress_full_map_sync
	_suppress_full_map_sync = true
	var ok := _apply_map_op_inner(map_id, op, entry)
	_suppress_full_map_sync = previous
	if ok and not previous:
		save_active_game()
	return ok

func _apply_map_op_inner(map_id: String, op: Dictionary, entry: Dictionary) -> bool:
	var map_def := MapData.get_by_id(map_id)
	var simple_map := not map_def.is_empty() and not MapData.is_complex_map(map_def)
	var type := str(op.get("type", ""))
	match type:
		MAP_OP_MOVE_TOKEN:
			var token_id := str(op.get("tokenId", ""))
			var target: Dictionary = {}
			for token_variant in entry["tokens"]:
				var token: Dictionary = token_variant
				if str(token.get("id", "")) == token_id:
					target = token
					break
			if target.is_empty():
				return false
			var dest_x := float(op.get("x", target.get("x", 0)))
			var dest_y := float(op.get("y", target.get("y", 0)))
			# --- Traversée de l'eau (P2.17) : règle de table ---------------
			# "free" (défaut, liberté du MJ) | "difficult" (tolérée + journal) |
			# "blocked" (l'eau profonde exige un pont ou une barque).
			var water_state := MapData.water_state(map_def, dest_x, dest_y)
			if water_state == "water":
				match get_water_traversal():
					"blocked":
						return false
					"difficult":
						_append_system_log(
							"Traversée difficile — %s entre dans l'eau." % str(
								target.get("label", target.get("name", token_id))))
			target["x"] = dest_x
			target["y"] = dest_y
			target["waterState"] = water_state
			dest_x = float(target["x"])
			dest_y = float(target["y"])
			if is_los_enabled(map_id):
				recompute_dynamic_fog(map_id)
			else:
				# Glisser/poser un pion révèle autour de la destination : brouillard
				# local simple comme mémoire d'exploration du monde.
				reveal_fog_around(map_id, dest_x, dest_y, SIMPLE_FOG_MOVE_RADIUS)
			return true
		MAP_OP_PLACE:
			var tool = op.get("tool", {})
			if not tool is Dictionary:
				return false
			var mode := str((tool as Dictionary).get("mode", ""))
			if mode.is_empty() or mode in ["select", "pan"]:
				return false
			if simple_map:
				apply_map_play_action(map_id, int(roundf(float(op.get("x", 0)))), int(roundf(float(op.get("y", 0)))), tool)
			else:
				apply_complex_map_click_local(map_id, float(op.get("x", 0)), float(op.get("y", 0)), tool)
			return true
		MAP_OP_ERASE:
			if simple_map:
				erase_session_element_at(map_id, int(roundf(float(op.get("x", 0)))), int(roundf(float(op.get("y", 0)))))
			else:
				erase_map_visuals_at(map_id, int(roundf(float(op.get("x", 0)))), int(roundf(float(op.get("y", 0)))))
				_remove_token_near(map_id, float(op.get("x", 0)), float(op.get("y", 0)))
			return true
		MAP_OP_FOG_REVEAL:
			var reveal_cells: Array = op.get("cells", [])
			reveal_fog_cells(map_id, reveal_cells)
			if not map_def.is_empty() and MapData.is_world_map(map_def):
				for key in reveal_cells:
					var k := str(key)
					if not entry["explored"].has(k):
						entry["explored"].append(k)
			return true
		MAP_OP_FOG_HIDE:
			for key in op.get("cells", []):
				var k := str(key)
				entry["fogRevealed"].erase(k)
				entry["explored"].erase(k)
			return true
		MAP_OP_DOOR:
			var door_id := str(op.get("doorId", ""))
			if door_id.is_empty():
				return false
			var states: Dictionary = entry.get("doorStates", {})
			states[door_id] = bool(op.get("open", not is_door_open(map_id, door_id)))
			entry["doorStates"] = states
			if is_los_enabled(map_id):
				recompute_dynamic_fog(map_id)
			return true
		MAP_OP_EFFECT_TRIGGER:
			var effect_id := str(op.get("effectId", ""))
			for effect_variant in entry["effects"]:
				var effect: Dictionary = effect_variant
				if str(effect.get("id", "")) == effect_id:
					effect["triggered"] = bool(op.get("triggered", true))
					return true
			return false
		MAP_OP_SELECT:
			entry["selectedTokenId"] = str(op.get("tokenId", ""))
		MAP_OP_SET_BAR:
			if not set_token_bar(
				map_id,
				str(op.get("tokenId", "")),
				str(op.get("barId", "")),
				int(op.get("value", 0)),
				int(op.get("max", -1)),
			):
				return false
		MAP_OP_SET_AURA:
			var aura_token := str(op.get("tokenId", ""))
			var aura_data = op.get("aura", {})
			if aura_data is Dictionary and not (aura_data as Dictionary).is_empty():
				if not set_token_aura(map_id, aura_token, aura_data):
					return false
			elif not clear_token_aura(map_id, aura_token):
				return false
		MAP_OP_AREA_INTERACTION:
			if not entry.get("areaInteractions") is Array:
				entry["areaInteractions"] = []
			var interaction_event := {
				"id": str(op.get("id", "")),
				"areaId": str(op.get("areaId", "")),
				"kind": str(op.get("kind", "")),
				"payload": op.get("payload", {}) if op.get("payload", {}) is Dictionary else {},
				"from": str(op.get("from", "")),
			}
			(entry["areaInteractions"] as Array).append(interaction_event)
			return true
		_:
			return false
	return true

## Variante locale de `apply_complex_map_click` sans diffusion d'état complet.
func apply_complex_map_click_local(map_id: String, gx: float, gy: float, tool: Dictionary) -> void:
	var mode: String = tool.get("mode", "")
	if mode.is_empty() or mode == "select" or mode == "pan":
		return
	match mode:
		"member":
			var mid := str(tool.get("memberId", ""))
			if member_token_on_map(map_id, mid):
				return
			place_complex_member_token(map_id, gx, gy, mid)
		"marker":
			place_complex_marker_token(map_id, gx, gy, tool.get("markerType", ""))
		"effect":
			place_map_effect(map_id, tool.get("preset", "fire"), gx, gy, float(tool.get("radius", 1.0)))
		"zone":
			place_map_zone(map_id, gx, gy, "circle", float(tool.get("radius", 1.5)), tool.get("label", ""))

# ===========================================================================
# Modèle de session (lot 4) : barres/aura, journal, ordre de tour, quickbar
# ===========================================================================
#
# Adapté des idées de table de Let's Role, réimplémenté pour notre jeu :
# - barres de token **liées à la fiche** (PV, mana…), aura 3D optionnelle ;
# - journal de campagne en dossiers/pages avec visibilité MJ/table ;
# - ordre de tour à valeur **optionnel** (le tour narratif reste le défaut) ;
# - quickbar de 10 emplacements par personnage.
# Tout vit dans `active_game` et suit la sauvegarde / la diffusion d'état.
#
# Depuis la phase 2.4 du refactor, la logique pure vit dans
# `core/session/session_model.gd` (`SessionModel`) ; ce bloc ne garde que des
# façades d'une ligne, pour conserver le contrat public des écrans et des tests.

## Miroirs de compatibilité des constantes de `SessionModel`.
const SESSION_BAR_MAX_COUNT := 3
const SESSION_QUICKBAR_SLOTS := 10
const SESSION_QUICKBAR_ACTIONS: Array = ["roll", "action", "note"]
const SESSION_VISIBILITIES: Array = ["table", "gm"]

## Initialise paresseusement les sous-structures de session.
func session_model() -> Dictionary:
	return SessionModel.ensure(active_game)

func _find_play_token(map_id: String, token_id: String) -> Dictionary:
	if map_id.is_empty() or token_id.is_empty() or active_game.is_empty():
		return {}
	for token_variant in get_map_play_entry(map_id).get("tokens", []):
		if not token_variant is Dictionary:
			continue
		var token: Dictionary = token_variant
		if str(token.get("id", "")) == token_id:
			return token
	return {}

# --- Barres et aura de token ------------------------------------------------

func get_token_bars(map_id: String, token_id: String) -> Array:
	return SessionModel.get_token_bars(_find_play_token(map_id, token_id))

func get_token_bar(map_id: String, token_id: String, bar_id: String) -> Dictionary:
	return SessionModel.get_token_bar(_find_play_token(map_id, token_id), bar_id)

## Fixe la valeur d'une barre (créée si absente). `max_value` < 0 conserve le max.
func set_token_bar(
	map_id: String,
	token_id: String,
	bar_id: String,
	value: int,
	max_value: int = -1
) -> bool:
	return SessionModel.set_token_bar(_find_play_token(map_id, token_id), bar_id, value, max_value)

func get_token_aura(map_id: String, token_id: String) -> Dictionary:
	return SessionModel.get_token_aura(_find_play_token(map_id, token_id))

## Pose une aura (halo d'effet) sur un token ; `{}` ou vide l'efface.
func set_token_aura(map_id: String, token_id: String, aura: Dictionary) -> bool:
	return SessionModel.set_token_aura(_find_play_token(map_id, token_id), aura)

func clear_token_aura(map_id: String, token_id: String) -> bool:
	return SessionModel.clear_token_aura(_find_play_token(map_id, token_id))

## Crée les barres PV des tokens rattachés à un membre du groupe (si absentes).
func sync_token_bars_from_party(map_id: String) -> int:
	if active_game.is_empty() or not active_game.get("mapPlayState") is Dictionary:
		return 0
	return SessionModel.sync_token_bars_from_party(active_game, get_map_play_entry(map_id))

# --- Journal de campagne (dossiers / pages) --------------------------------

func get_campaign_journal() -> Dictionary:
	return SessionModel.get_journal(session_model())

func create_journal_folder(title: String) -> String:
	return SessionModel.create_journal_folder(session_model(), title, generate_id("folder"))

func create_journal_page(
	folder_id: String,
	title: String,
	body: String = "",
	visibility: String = "table"
) -> String:
	return SessionModel.create_journal_page(
		session_model(), folder_id, title, body, visibility, generate_id("page"))

func find_journal_page(page_id: String) -> Dictionary:
	return SessionModel.find_journal_page(session_model(), page_id)

func update_journal_page(page_id: String, patch: Dictionary) -> bool:
	return SessionModel.update_journal_page(session_model(), page_id, patch)

func delete_journal_page(page_id: String) -> bool:
	return SessionModel.delete_journal_page(session_model(), page_id)

## Journal tel que le voit un joueur : les pages `gm` disparaissent.
func filter_journal_for_player(viewer_is_gm: bool) -> Dictionary:
	return SessionModel.filter_journal_for_player(session_model(), viewer_is_gm)

# --- Ordre de tour (initiative optionnelle) --------------------------------

func get_turn_order() -> Dictionary:
	return SessionModel.get_turn_order(session_model())

func set_turn_order_patch(patch: Dictionary) -> void:
	SessionModel.set_turn_order_patch(session_model(), patch)

func add_turn_order_item(
	name: String,
	value: int,
	member_id: String = "",
	color: String = ""
) -> String:
	return SessionModel.add_turn_order_item(
		session_model(), name, value, member_id, color, generate_id("turn"))

func remove_turn_order_item(item_id: String) -> bool:
	return SessionModel.remove_turn_order_item(session_model(), item_id)

## Trie les items dans le sens courant (direction 1 = décroissant).
func sort_turn_order() -> Array:
	return SessionModel.sort_turn_order(session_model())

func current_turn_order_item() -> Dictionary:
	return SessionModel.current_turn_order_item(session_model())

func next_turn_order_item() -> Dictionary:
	return SessionModel.next_turn_order_item(session_model())

# --- Quickbar par personnage ----------------------------------------------

func get_character_quickbar(character_id: String) -> Array:
	return SessionModel.get_character_quickbar(session_model(), character_id)

func _sanitize_quickbar_slot(slot: Dictionary) -> Dictionary:
	return SessionModel.sanitize_quickbar_slot(slot)

func set_character_quickbar(character_id: String, slots: Array) -> void:
	SessionModel.set_character_quickbar(session_model(), character_id, slots)

func set_quickbar_slot(character_id: String, index: int, slot: Dictionary) -> bool:
	return SessionModel.set_quickbar_slot(session_model(), character_id, index, slot)

func clear_quickbar_slot(character_id: String, index: int) -> bool:
	return SessionModel.clear_quickbar_slot(session_model(), character_id, index)

## Quickbar telle que la voit un joueur : les emplacements `gm` disparaissent.
func filter_quickbar_for_player(character_id: String, viewer_is_gm: bool) -> Array:
	return SessionModel.filter_quickbar_for_player(session_model(), character_id, viewer_is_gm)

# ===========================================================================
# Vue filtrée pour les joueurs
# ===========================================================================

## État de carte tel qu'un joueur a le droit de le voir.
##
## Le MJ reçoit tout. Un joueur ne reçoit ni les éléments marqués MJ, ni les
## tokens tapis dans une case que le groupe ne voit pas : le brouillard cesse
## d'être un simple calque graphique, l'information n'est plus là.
func filter_map_entry_for_player(map_id: String, viewer_is_gm: bool) -> Dictionary:
	var entry := get_map_play_entry(map_id)
	if viewer_is_gm:
		return entry.duplicate(true)
	var filtered: Dictionary = entry.duplicate(true)
	var map_def := MapData.get_by_id(map_id)
	var fog_on := bool(map_def.get("fogEnabled", true))
	var los_on := bool(map_def.get("losEnabled", false))
	var visible: Dictionary = {}
	if los_on:
		for key in entry.get("visibleNow", []):
			visible[str(key)] = true
	var revealed: Dictionary = {}
	for key in entry.get("fogRevealed", []):
		revealed[str(key)] = true

	filtered["tokens"] = (entry["tokens"] as Array).filter(func(token):
		if bool(token.get("gmOnly", false)) or bool(token.get("hidden", false)):
			return false
		if not fog_on:
			return true
		# Un token du groupe reste toujours visible pour ses joueurs.
		if not str(token.get("memberId", "")).is_empty():
			return true
		var key := "%d,%d" % [int(roundf(float(token.get("x", 0)))), int(roundf(float(token.get("y", 0))))]
		if los_on:
			return visible.has(key)
		return revealed.has(key)
	)
	filtered["effects"] = (entry["effects"] as Array).filter(func(effect):
		return not bool(effect.get("gmOnly", false)) and not bool(effect.get("hidden", false))
	)
	filtered["zones"] = (entry["zones"] as Array).filter(func(zone):
		return not bool(zone.get("gmOnly", false)) and not bool(zone.get("hidden", false))
	)
	return filtered

# ===========================================================================
# Brouillard des cartes locales (mode simple)
# ===========================================================================
#
# Une carte locale simple porte son brouillard dans le document (`fogEnabled`)
# et dans l'état de partie (`fogRevealed`, seedé depuis `playDefaults` par
# `_seed_play_defaults_from_map`). Les cases visitées du mode monde
# (`explored`) restent une seconde source : le rendu simple consomme l'union
# des deux, pour ne jamais perdre une révélation déjà acquise.

## Nombre de cases révélées autour d'un pion à sa pose.
const SIMPLE_FOG_PLACE_RADIUS := 3
## Nombre de cases révélées autour d'un pion déplacé.
const SIMPLE_FOG_MOVE_RADIUS := 2

## Le brouillard local n'existe que sur une carte non-monde dont le document
## l'active explicitement (`fogEnabled`).
func is_simple_fog_enabled(map_id: String) -> bool:
	var map_def := MapData.get_by_id(map_id)
	if map_def.is_empty() or MapData.is_world_map(map_def):
		return false
	return bool(map_def.get("fogEnabled", false))

## Cases visibles d'une carte locale simple : union `explored` + `fogRevealed`,
## complétée par un seed autour des pions s'il n'existe aucun état. Sans pion,
## la carte est rendue entièrement visible (pas de fog).
##
## Cartes monde : on renvoie `explored` tel quel (`get_explored_cells`), pour
## ne rien changer au rendu monde existant.
func get_simple_visible_cells(map_id: String) -> Array:
	var map_def := MapData.get_by_id(map_id)
	if map_def.is_empty():
		return []
	if MapData.is_world_map(map_def):
		return get_explored_cells(map_id)
	if not bool(map_def.get("fogEnabled", false)):
		return _all_map_cells(map_def)
	var entry := get_map_play_entry(map_id)
	var seen: Dictionary = {}
	var cells: Array = []
	for source in [entry.get("explored", []), entry.get("fogRevealed", [])]:
		if typeof(source) != TYPE_ARRAY:
			continue
		for key_variant in source:
			var key := str(key_variant)
			if seen.has(key):
				continue
			seen[key] = true
			cells.append(key)
	if cells.is_empty():
		cells = ensure_simple_fog_seed(map_id)
		if cells.is_empty():
			# Aucun pion à révéler : pas de brouillard, tout est visible.
			return _all_map_cells(map_def)
	return cells

## Seed initial du brouillard local : rayon 3 autour des pions du groupe
## (`kind: "member"`), persisté dans `fogRevealed`. Ne fait rien si un état
## d'exploration existe déjà. Renvoie les cases révélées.
func ensure_simple_fog_seed(map_id: String) -> Array:
	if not is_simple_fog_enabled(map_id):
		return []
	var map_def := MapData.get_by_id(map_id)
	var entry := get_map_play_entry(map_id)
	if not (entry.get("explored", []) as Array).is_empty() \
			or not (entry.get("fogRevealed", []) as Array).is_empty():
		return []
	var cells: Array = []
	var seen: Dictionary = {}
	for token_variant in entry.get("tokens", []):
		if typeof(token_variant) != TYPE_DICTIONARY:
			continue
		var token: Dictionary = token_variant
		if str(token.get("kind", "")) != "member":
			continue
		var anchor := Vector2i(int(roundf(float(token.get("x", 0)))), int(roundf(float(token.get("y", 0)))))
		for key in _cells_around_in_map(map_def, anchor.x, anchor.y, SIMPLE_FOG_PLACE_RADIUS):
			if seen.has(key):
				continue
			seen[key] = true
			cells.append(key)
	if cells.is_empty():
		return []
	var fog: Array = entry["fogRevealed"]
	for key in cells:
		if not fog.has(key):
			fog.append(key)
	entry["fogRevealed"] = fog
	save_map_play_and_sync()
	return cells

## Vrai si le brouillard local restreint réellement la vue (des cases restent
## cachées). Faux sur une carte sans fog ou entièrement révélée.
func is_simple_fog_active(map_id: String) -> bool:
	if not is_simple_fog_enabled(map_id):
		return false
	var map_def := MapData.get_by_id(map_id)
	var total := int(map_def.get("width", 0)) * int(map_def.get("height", 0))
	if total <= 0:
		return false
	return get_simple_visible_cells(map_id).size() < total

## Cases à fournir au moteur simple selon le spectateur.
##
## Le brouillard local est une vue **joueur** : le MJ voit toute la carte
## locale. Seule exception, la carte monde, dont l'état d'exploration est un
## progrès de campagne partagé par toute la table (MJ compris). Pour un joueur
## ou pour l'aperçu « Vue joueur » du MJ, on renvoie les cases filtrées.
func get_session_explored_cells(map_id: String, viewer_is_gm: bool) -> Array:
	var map_def := MapData.get_by_id(map_id)
	if map_def.is_empty():
		return []
	if viewer_is_gm and not MapData.is_world_map(map_def):
		return _all_map_cells(map_def)
	return get_simple_visible_cells(map_id)

## Toutes les cases d'une carte, sous forme de clés « x,y » (vue MJ).
func get_map_all_cells(map_id: String) -> Array:
	return _all_map_cells(MapData.get_by_id(map_id))

## Révèle un disque de cases autour d'un point, selon le type de carte :
## cartes monde → `explored` (comme le déplacement sémantique historique),
## cartes locales à fog → `fogRevealed`. N'enregistre pas : l'appelant décide.
func reveal_fog_around(map_id: String, gx: float, gy: float, radius: int) -> Array:
	var map_def := MapData.get_by_id(map_id)
	if map_def.is_empty():
		return []
	var cx := int(roundf(gx))
	var cy := int(roundf(gy))
	var cells := _cells_around_in_map(map_def, cx, cy, radius)
	if MapData.is_world_map(map_def):
		reveal_world_at(map_id, cx, cy, radius)
		return cells
	if not bool(map_def.get("fogEnabled", false)):
		return []
	var entry := get_map_play_entry(map_id)
	var fog: Array = entry["fogRevealed"]
	for key in cells:
		if not fog.has(key):
			fog.append(key)
	entry["fogRevealed"] = fog
	return cells

## État de carte filtré pour un joueur en mode simple : le MJ voit tout, un
## joueur ne reçoit ni les éléments `gmOnly`/`hidden`, ni les jetons posés
## dans une case que le brouillard lui cache. Sans état de brouillard, seul le
## masquage gmOnly/hidden s'applique (aucun masquage abusif).
func filter_simple_map_entries_for_player(map_id: String, viewer_is_gm: bool) -> Dictionary:
	var entry := get_map_play_entry(map_id)
	var filtered: Dictionary = entry.duplicate(true)
	if viewer_is_gm:
		return filtered
	var map_def := MapData.get_by_id(map_id)
	var visible: Dictionary = {}
	var fog_on := false
	if MapData.is_world_map(map_def):
		var explored := get_explored_cells(map_id)
		fog_on = not explored.is_empty()
		for key in explored:
			visible[str(key)] = true
	elif is_simple_fog_active(map_id):
		fog_on = true
		# Ligne de vue : un joueur ne voit les PNJ que dans les cases éclairées
		# à l'instant (pas dans le simple souvenir de brouillard).
		var seen_cells: Array = []
		if is_los_enabled(map_id):
			seen_cells = ensure_dynamic_fog(map_id)
		else:
			seen_cells = get_simple_visible_cells(map_id)
		for key in seen_cells:
			visible[str(key)] = true
	filtered["tokens"] = (entry.get("tokens", []) as Array).filter(func(token):
		if typeof(token) != TYPE_DICTIONARY:
			return false
		if bool(token.get("gmOnly", false)) or bool(token.get("hidden", false)):
			return false
		if not fog_on:
			return true
		# Un pion du groupe reste toujours visible pour ses joueurs.
		if not str(token.get("memberId", "")).is_empty():
			return true
		var key := cell_key(int(roundf(float(token.get("x", 0)))), int(roundf(float(token.get("y", 0)))))
		return visible.has(key)
	)
	filtered["effects"] = (entry.get("effects", []) as Array).filter(func(effect):
		return not bool(effect.get("gmOnly", false)) and not bool(effect.get("hidden", false))
	)
	filtered["zones"] = (entry.get("zones", []) as Array).filter(func(zone):
		return not bool(zone.get("gmOnly", false)) and not bool(zone.get("hidden", false))
	)
	return filtered

## Toutes les cases d'une carte, sous forme de clés « x,y ».
func _all_map_cells(map_def: Dictionary) -> Array:
	var cells: Array = []
	var w := int(map_def.get("width", 0))
	var h := int(map_def.get("height", 0))
	for y in range(h):
		for x in range(w):
			cells.append(cell_key(x, y))
	return cells

## Disque de cases (distance de Manhattan) rogné aux bords de la carte.
func _cells_around_in_map(map_def: Dictionary, cx: int, cy: int, radius: int) -> Array:
	var cells: Array = []
	var w := int(map_def.get("width", 0))
	var h := int(map_def.get("height", 0))
	for y in range(cy - radius, cy + radius + 1):
		for x in range(cx - radius, cx + radius + 1):
			if x < 0 or y < 0 or x >= w or y >= h:
				continue
			if absi(x - cx) + absi(y - cy) <= radius:
				cells.append(cell_key(x, y))
	return cells

# ===========================================================================
# Ligne de vue et brouillard dynamique
# ===========================================================================

## Carte de session avec l'état d'ouverture des portes appliqué.
## Les portes appartiennent à la carte, leur ouverture est un fait de partie.
func get_map_with_door_states(map_id: String) -> Dictionary:
	var map_def := MapData.get_by_id(map_id)
	if map_def.is_empty():
		return {}
	var entry := get_map_play_entry(map_id)
	var states: Dictionary = entry.get("doorStates", {})
	return MapVision.apply_door_states(map_def, states if states is Dictionary else {})

## États d'ouverture des portes (id → booléen) de la partie.
func get_map_door_states(map_id: String) -> Dictionary:
	var entry := get_map_play_entry(map_id)
	var states = entry.get("doorStates", {})
	return (states as Dictionary).duplicate() if states is Dictionary else {}

## Interactions de lieu diffusées (V1.5b), du plus ancien au plus récent.
## Chaque entrée : {id, areaId, kind, payload, from} — consommées une fois par
## la session (les clients gardent leur curseur de lecture).
func get_map_area_interactions(map_id: String) -> Array:
	var entry := get_map_play_entry(map_id)
	var events = entry.get("areaInteractions", [])
	return (events as Array).duplicate() if events is Array else []

## Une carte complexe garde sa ligne de vue historique (background 3D/illustré).
func _is_complex_map_def(map_def: Dictionary) -> bool:
	return str(map_def.get("renderMode", "simple")) == "complex"

## Murs implicites des tuiles de terrain `wall` (cartes simples uniquement).
## Le mode complexe ne change pas : ses murs sont ceux de `walls`.
##
## Les arêtes situées sous l'emprise d'une porte sont retirées : c'est le
## segment de porte (`walls`, bloquant ou non selon `open`) qui fait foi. Sinon
## une rangée de tuiles `wall` reboucherait la porte ouverte.
func get_los_tile_segments(map_id: String) -> Array:
	var map_def := MapData.get_by_id(map_id)
	if map_def.is_empty() or _is_complex_map_def(map_def):
		return []
	var segments: Array = MapVision.tile_wall_segments(map_def)
	var doors: Array = MapVision.doors(map_def)
	if doors.is_empty():
		return segments
	var filtered: Array = []
	for segment_variant in segments:
		var segment: Dictionary = segment_variant
		if _segment_under_door(segment, doors):
			continue
		filtered.append(segment)
	return filtered

## Vrai si le milieu d'un segment de tuile tombe sous l'emprise d'une porte.
func _segment_under_door(segment: Dictionary, doors: Array) -> bool:
	var mid: Vector2 = ((segment.get("a", Vector2.ZERO) as Vector2) + (segment.get("b", Vector2.ZERO) as Vector2)) * 0.5
	for door_variant in doors:
		var door: Dictionary = door_variant
		var door_segment := MapVision.segment_of(door)
		if door_segment.is_empty():
			continue
		var center: Vector2 = ((door_segment["a"] as Vector2) + (door_segment["b"] as Vector2)) * 0.5
		var half_length: float = (door_segment["a"] as Vector2).distance_to(door_segment["b"] as Vector2) * 0.5
		var direction: Vector2 = ((door_segment["b"] as Vector2) - (door_segment["a"] as Vector2)).normalized()
		var offset := mid - center
		var along := absf(offset.dot(direction))
		var perpendicular := absf(offset.dot(Vector2(-direction.y, direction.x)))
		if perpendicular <= 0.75 and along <= half_length + 0.6:
			return true
	return false

func is_los_enabled(map_id: String) -> bool:
	var map_def := MapData.get_by_id(map_id)
	if map_def.is_empty():
		return false
	return bool(map_def.get("losEnabled", false))

## Carte prête pour le calcul de vision : ouverture des portes appliquée et
## murs implicites en tuiles exposés pour les tests/outils.
func build_los_map(map_id: String) -> Dictionary:
	var map_def := get_map_with_door_states(map_id)
	if map_def.is_empty():
		return {}
	var copy: Dictionary = map_def
	var tile_segments := get_los_tile_segments(map_id)
	if not tile_segments.is_empty():
		copy = map_def.duplicate(true)
		copy["losTileSegments"] = tile_segments
	return copy

## Cases actuellement dans le champ de vision des tokens de la partie.
func get_visible_now_cells(map_id: String) -> Array:
	var entry := get_map_play_entry(map_id)
	var cells = entry.get("visibleNow", [])
	return cells if cells is Array else []

## Polygones de visibilité courants (un par source de vision), pour le rendu du
## brouillard lissé. Non persistés : recalculés à la demande, côté hôte.
func get_map_visibility_polygons(map_id: String) -> Array:
	var map_def := get_map_with_door_states(map_id)
	if map_def.is_empty():
		return []
	var entry := get_map_play_entry(map_id)
	var sources: Array = MapVision.vision_sources_from_tokens(entry.get("tokens", []))
	sources.append_array(MapVision.vision_sources_from_lights(map_def))
	return MapVision.visibility_polygons(map_def, sources)

## Recalcule la vision si elle n'a jamais été calculée (arrivée sur la carte,
## chargement de partie). Ne fait rien pour une carte sans LOS.
func ensure_dynamic_fog(map_id: String) -> Array:
	if not is_los_enabled(map_id):
		return []
	var cells := get_visible_now_cells(map_id)
	if cells.is_empty():
		return recompute_dynamic_fog(map_id)
	return cells

## Recalcule le champ de vision et l'ajoute au brouillard déjà révélé.
##
## `fogRevealed` est la **mémoire** de la partie : une case vue une fois le
## reste (exploration). `visibleNow` est ce qui est éclairé à l'instant t, pour
## que le rendu puisse assombrir le souvenir sans le masquer.
##
## Le calcul des cases révélées garde le test rayon-par-case (mesuré plus rapide
## que l'échantillonnage radial sur nos tailles de carte) ; les polygones de
## visibilité sont exposés séparément pour le rendu du brouillard lissé.
func recompute_dynamic_fog(map_id: String) -> Array:
	if not is_los_enabled(map_id):
		return []
	var map_def := get_map_with_door_states(map_id)
	if map_def.is_empty():
		return []
	var extra_segments := get_los_tile_segments(map_id)
	var entry := get_map_play_entry(map_id)
	var sources: Array = MapVision.vision_sources_from_tokens(entry.get("tokens", []))
	sources.append_array(MapVision.vision_sources_from_lights(map_def))
	var visible: Array = MapVision.visible_cells_multi(map_def, sources, extra_segments)
	entry["visibleNow"] = visible
	var fog: Array = entry["fogRevealed"]
	for key in visible:
		if not fog.has(key):
			fog.append(key)
	entry["fogRevealed"] = fog
	return visible

## Ouvre / ferme une porte et met à jour le champ de vision.
func toggle_map_door(map_id: String, door_id: String) -> bool:
	if door_id.is_empty():
		return false
	var entry := get_map_play_entry(map_id)
	var states: Dictionary = entry.get("doorStates", {})
	if not states is Dictionary:
		states = {}
	var map_def := MapData.get_by_id(map_id)
	var was_open := false
	for door_variant in MapVision.doors(map_def):
		var door: Dictionary = door_variant
		if str(door.get("id", "")) == door_id:
			was_open = bool(states.get(door_id, door.get("open", false)))
			break
	states[door_id] = not was_open
	entry["doorStates"] = states
	recompute_dynamic_fog(map_id)
	save_map_play_and_sync()
	return not was_open

func is_door_open(map_id: String, door_id: String) -> bool:
	var entry := get_map_play_entry(map_id)
	var states: Dictionary = entry.get("doorStates", {})
	if states is Dictionary and states.has(door_id):
		return bool(states[door_id])
	for door_variant in MapVision.doors(MapData.get_by_id(map_id)):
		var door: Dictionary = door_variant
		if str(door.get("id", "")) == door_id:
			return bool(door.get("open", false))
	return false

## Ligne de vue entre deux positions grille, portes de session comprises.
func has_line_of_sight(map_id: String, from: Vector2, to: Vector2) -> bool:
	var map_def := get_map_with_door_states(map_id)
	if map_def.is_empty():
		return true
	return MapVision.has_line_of_sight(map_def, from, to, get_los_tile_segments(map_id))

## Id de la porte la plus proche d'une case cliquée ("" si aucune).
## Tolère les deux conventions de coordonnées (case = coin ou centre).
func find_door_near_cell(map_id: String, cx: int, cy: int) -> String:
	var map_def := get_map_with_door_states(map_id)
	if map_def.is_empty():
		return ""
	var door := MapVision.door_near(map_def, Vector2(float(cx) + 0.5, float(cy) + 0.5), 1.4)
	if door.is_empty():
		door = MapVision.door_near(map_def, Vector2(float(cx), float(cy)), 1.4)
	return str(door.get("id", ""))

func apply_complex_map_click(map_id: String, gx: float, gy: float, tool: Dictionary) -> void:
	if active_game.is_empty() or active_game.get("status") == "completed":
		return
	var mode: String = tool.get("mode", "")
	if mode.is_empty() or mode == "select" or mode == "pan":
		return
	var ix := int(roundf(gx))
	var iy := int(roundf(gy))
	match mode:
		"erase":
			erase_map_visuals_at(map_id, ix, iy)
			_remove_token_near(map_id, gx, gy)
		"member":
			# Pose initiale en un clic ; ensuite déplacement = drag & drop uniquement.
			var mid := str(tool.get("memberId", ""))
			if member_token_on_map(map_id, mid):
				return
			place_complex_member_token(map_id, gx, gy, mid)
		"marker":
			place_complex_marker_token(map_id, gx, gy, tool.get("markerType", ""))
		"effect":
			place_map_effect(map_id, tool.get("preset", "fire"), gx, gy, float(tool.get("radius", 1.0)))
		"zone":
			place_map_zone(map_id, gx, gy, "circle", float(tool.get("radius", 1.5)), tool.get("label", ""))
	save_map_play_and_sync()

func member_token_on_map(map_id: String, member_id: String) -> bool:
	if member_id.is_empty():
		return false
	for t_variant in get_map_play_tokens(map_id):
		var t: Dictionary = t_variant
		if str(t.get("memberId", "")) == member_id:
			return true
	return false

func place_complex_member_token(map_id: String, gx: float, gy: float, member_id: String) -> void:
	if member_id.is_empty():
		return
	remove_member_tokens(map_id, member_id)
	var member := _find_party_member(member_id)
	if member.is_empty():
		return
	var entry := get_map_play_entry(map_id)
	var portrait := str(member.get("portrait", member.get("image", ""))).strip_edges()
	var tok := {
		"id": generate_id("tok"),
		"x": gx, "y": gy,
		"kind": "member",
		"memberId": member_id,
		"label": member.get("name", "Héros"),
		"hp": member.get("hp", 0),
		"maxHp": member.get("hp", 0),
	}
	if not portrait.is_empty():
		tok["image"] = portrait
	entry["tokens"].append(tok)
	if is_los_enabled(map_id):
		# Avec la ligne de vue, le brouillard découle des murs, pas d'un disque.
		recompute_dynamic_fog(map_id)
	elif is_gm_view_for_map(map_id):
		reveal_fog_around(map_id, gx, gy, SIMPLE_FOG_PLACE_RADIUS)

func place_complex_marker_token(map_id: String, gx: float, gy: float, marker_type: String) -> void:
	if marker_type.is_empty():
		return
	_remove_token_near(map_id, gx, gy)
	_clear_suppression_at(map_id, int(roundf(gx)), int(roundf(gy)))
	var entry := get_map_play_entry(map_id)
	var tok := {
		"id": generate_id("tok"),
		"x": gx, "y": gy,
		"kind": "marker",
		"markerType": marker_type,
		"label": "",
	}
	var sprite := MapData.get_marker_sprite_path(marker_type)
	if not sprite.is_empty():
		tok["image"] = sprite
	entry["tokens"].append(tok)

func _remove_token_near(map_id: String, gx: float, gy: float, threshold: float = 0.45) -> void:
	var entry := get_map_play_entry(map_id)
	entry["tokens"] = entry["tokens"].filter(func(t):
		var dx: float = abs(float(t.get("x", 0)) - gx)
		var dy: float = abs(float(t.get("y", 0)) - gy)
		return dx > threshold or dy > threshold
	)

func _cells_around(cx: int, cy: int, radius: int) -> Array:
	var cells: Array = []
	for y in range(cy - radius, cy + radius + 1):
		for x in range(cx - radius, cx + radius + 1):
			if abs(x - cx) + abs(y - cy) <= radius:
				cells.append("%d,%d" % [x, y])
	return cells

func is_gm_view_for_map(_map_id: String) -> bool:
	if active_game.get("gmType", "ai") != "human":
		return true
	if MultiplayerManager.is_p2p_active():
		return MultiplayerManager.is_p2p_host() and MultiplayerManager.is_mj()
	# Solo : le rôle local (MJ vs joueur) pilote le brouillard / outils MJ.
	return MultiplayerManager.is_mj() or MultiplayerManager.is_gm

func save_map_view_state(map_id: String, view_state: Dictionary) -> void:
	get_map_play_entry(map_id)["viewState"] = view_state.duplicate(true)
	save_map_play_and_sync()

func get_revealed_markers(map_id: String) -> Array:
	return get_map_play_entry(map_id)["revealedMarkers"]

func get_revealed_links(map_id: String) -> Array:
	return get_map_play_entry(map_id)["revealedLinks"]

func is_marker_revealed(map_id: String, x: int, y: int) -> bool:
	return get_revealed_markers(map_id).has(cell_key(x, y))

func is_link_revealed(map_id: String, x: int, y: int) -> bool:
	return get_revealed_links(map_id).has(cell_key(x, y))

func reveal_map_marker(map_id: String, x: int, y: int) -> bool:
	var key := cell_key(x, y)
	var entry := get_map_play_entry(map_id)
	if entry["revealedMarkers"].has(key):
		return false
	entry["revealedMarkers"].append(key)
	return true

func reveal_map_link(map_id: String, x: int, y: int) -> bool:
	var key := cell_key(x, y)
	var entry := get_map_play_entry(map_id)
	if entry["revealedLinks"].has(key):
		return false
	entry["revealedLinks"].append(key)
	return true

func init_investigation_clues_for_game() -> void:
	if active_game.is_empty():
		return
	if active_game.get("questFormat", "") != "investigation":
		return
	for map_id in active_game.get("mapIds", []):
		init_investigation_clues(str(map_id))

func init_investigation_clues(map_id: String) -> void:
	var map_data := MapData.get_by_id(map_id)
	if map_data.is_empty():
		return
	var quest_format: String = active_game.get("questFormat", "oneshot")
	if not MapData.is_investigation_map_context(map_data, quest_format):
		return
	var entry := get_map_play_entry(map_id)
	var revealed: Array = []
	for mk in map_data.get("markers", []):
		var mk_type: String = str(mk.get("type", ""))
		if MapData.is_investigation_hidden_marker(mk_type, map_data, quest_format):
			continue
		var key := cell_key(int(mk.get("x", 0)), int(mk.get("y", 0)))
		if not revealed.has(key):
			revealed.append(key)
	entry["revealedMarkers"] = revealed
	entry["revealedLinks"] = []

func reveal_investigation_near(map_id: String, cx: int, cy: int, radius: int = 1) -> int:
	var map_data := MapData.get_by_id(map_id)
	if map_data.is_empty() or active_game.is_empty():
		return 0
	var quest_format: String = active_game.get("questFormat", "oneshot")
	if not MapData.is_investigation_map_context(map_data, quest_format):
		return 0
	var count := 0
	for mk in map_data.get("markers", []):
		var mx: int = int(mk.get("x", 0))
		var my: int = int(mk.get("y", 0))
		var mk_type: String = str(mk.get("type", ""))
		if not MapData.is_investigation_hidden_marker(mk_type, map_data, quest_format):
			continue
		if abs(mx - cx) + abs(my - cy) > radius:
			continue
		if reveal_map_marker(map_id, mx, my):
			count += 1
	if MapData.is_world_map(map_data):
		for link in map_data.get("locationLinks", []):
			var lx: int = int(link.get("x", 0))
			var ly: int = int(link.get("y", 0))
			if abs(lx - cx) + abs(ly - cy) > radius:
				continue
			if reveal_map_link(map_id, lx, ly):
				count += 1
	return count

func reveal_next_investigation_clues(map_id: String, count: int = 1) -> int:
	var map_data := MapData.get_by_id(map_id)
	if map_data.is_empty() or active_game.is_empty():
		return 0
	var quest_format: String = active_game.get("questFormat", "oneshot")
	if not MapData.is_investigation_map_context(map_data, quest_format):
		return 0
	var hidden: Array = []
	for mk in map_data.get("markers", []):
		var mx: int = int(mk.get("x", 0))
		var my: int = int(mk.get("y", 0))
		var mk_type: String = str(mk.get("type", ""))
		if not MapData.is_investigation_hidden_marker(mk_type, map_data, quest_format):
			continue
		if is_marker_revealed(map_id, mx, my):
			continue
		hidden.append({ "x": mx, "y": my, "dist": _investigation_clue_distance(map_id, mx, my) })
	if MapData.is_world_map(map_data):
		for link in map_data.get("locationLinks", []):
			var lx: int = int(link.get("x", 0))
			var ly: int = int(link.get("y", 0))
			if is_link_revealed(map_id, lx, ly):
				continue
			hidden.append({ "x": lx, "y": ly, "dist": _investigation_clue_distance(map_id, lx, ly), "link": true })
	if hidden.is_empty():
		return 0
	hidden.sort_custom(func(a, b): return a.get("dist", 999) < b.get("dist", 999))
	var revealed := 0
	for i in range(mini(count, hidden.size())):
		var item: Dictionary = hidden[i]
		if item.get("link", false):
			if reveal_map_link(map_id, int(item["x"]), int(item["y"])):
				revealed += 1
		elif reveal_map_marker(map_id, int(item["x"]), int(item["y"])):
			revealed += 1
	return revealed

func _investigation_clue_distance(map_id: String, x: int, y: int) -> int:
	var best := 9999
	for tok in get_map_play_tokens(map_id):
		if tok.get("kind") != "member":
			continue
		best = mini(best, abs(int(tok.get("x", 0)) - x) + abs(int(tok.get("y", 0)) - y))
	if best < 9999:
		return best
	var map_data := MapData.get_by_id(map_id)
	if not map_data.is_empty():
		var start := get_world_map_start_point(map_data)
		return abs(start.x - x) + abs(start.y - y)
	return 9999

func maybe_reveal_investigation_from_action(action_text: String) -> void:
	if active_game.is_empty() or active_game.get("questFormat", "") != "investigation":
		return
	var text := _normalize_action_text(action_text)
	var investigative := [
		"fouill", "examin", "inspect", "explor", "cherch", "regard", "interroge",
		"parl", "question", "indice", "enquêt", "analys", "deduis", "recouvr",
	]
	var matched := false
	for kw in investigative:
		if text.contains(kw):
			matched = true
			break
	if not matched:
		return
	var map_id := get_active_play_map_id()
	if map_id.is_empty():
		return
	var member_id := ""
	for m in active_game.get("party", []):
		if m.get("isPlayer", false):
			member_id = str(m.get("id", ""))
			break
	var pos := get_member_token_position(map_id, member_id)
	if pos.x < 0:
		var map_data := MapData.get_by_id(map_id)
		if not map_data.is_empty():
			pos = get_world_map_start_point(map_data)
	reveal_investigation_near(map_id, pos.x, pos.y, 2)
	reveal_next_investigation_clues(map_id, 1)
	save_active_game()

func get_map_play_tokens(map_id: String) -> Array:
	return get_map_play_entry(map_id)["tokens"]

## Jeton / marqueur / lieu sous une case — pour inspecter sans rien déclencher.
func inspect_map_at(map_id: String, gx: float, gy: float) -> Dictionary:
	if map_id.is_empty():
		return {}
	var ix := int(roundf(gx))
	var iy := int(roundf(gy))
	for tok_variant in get_map_play_tokens(map_id):
		if typeof(tok_variant) != TYPE_DICTIONARY:
			continue
		var tok: Dictionary = tok_variant
		if int(roundf(float(tok.get("x", -999)))) != ix:
			continue
		if int(roundf(float(tok.get("y", -999)))) != iy:
			continue
		return {
			"kind": str(tok.get("kind", "token")),
			"token_id": str(tok.get("id", "")),
			"label": str(tok.get("label", tok.get("name", ""))),
			"member_id": str(tok.get("memberId", "")),
			"marker_type": str(tok.get("markerType", "")),
			"role": str(tok.get("role", "")),
			"x": float(tok.get("x", ix)),
			"y": float(tok.get("y", iy)),
		}
	var map_def := MapData.get_by_id(map_id)
	if map_def.is_empty():
		return {}
	if not is_marker_suppressed(map_id, ix, iy):
		for mk_variant in map_def.get("markers", []):
			if typeof(mk_variant) != TYPE_DICTIONARY:
				continue
			var mk: Dictionary = mk_variant
			if int(mk.get("x", -1)) != ix or int(mk.get("y", -1)) != iy:
				continue
			return {
				"kind": "marker",
				"token_id": "",
				"label": str(mk.get("label", mk.get("name", ""))),
				"marker_type": str(mk.get("type", "")),
				"role": str(mk.get("role", "")),
				"x": float(ix),
				"y": float(iy),
			}
	var area := MapData.get_area_at(map_def, gx, gy)
	if area.is_empty():
		return {}
	if get_suppressed_area_ids(map_id).has(str(area.get("id", ""))):
		return {}
	return {
		"kind": "area",
		"token_id": "",
		"label": str(area.get("label", "")),
		"area_id": str(area.get("id", "")),
		"target_map_id": str(area.get("targetMapId", "")),
		"x": float(area.get("x", gx)),
		"y": float(area.get("y", gy)),
	}

## MJ : n'importe quel jeton. Joueur : uniquement son propre personnage.
func can_session_move_token(map_id: String, token_id: String, acting_as_gm: bool, owned_member_id: String) -> bool:
	if token_id.is_empty():
		return false
	if acting_as_gm:
		return not find_map_token(map_id, token_id).is_empty()
	if owned_member_id.is_empty():
		return false
	var tok := find_map_token(map_id, token_id)
	if tok.is_empty():
		return false
	return str(tok.get("kind", "")) == "member" and str(tok.get("memberId", "")) == owned_member_id

## Déplace un décor de carte (MJ only). Persiste dans MapData.
func move_map_prop(map_id: String, prop_id: String, gx: float, gy: float) -> bool:
	if map_id.is_empty() or prop_id.is_empty():
		return false
	var map_def := MapData.get_by_id(map_id)
	if map_def.is_empty():
		return false
	var props: Array = map_def.get("props", [])
	var found := false
	for prop_variant in props:
		if typeof(prop_variant) != TYPE_DICTIONARY:
			continue
		var prop: Dictionary = prop_variant
		if str(prop.get("id", "")) != prop_id:
			continue
		prop["x"] = gx
		prop["y"] = gy
		found = true
		break
	if not found:
		return false
	map_def["props"] = props
	MapData.update_map(map_def)
	MapData.save_maps()
	save_active_game()
	return true

func find_map_token(map_id: String, token_id: String) -> Dictionary:
	if token_id.is_empty():
		return {}
	for tok_variant in get_map_play_tokens(map_id):
		if typeof(tok_variant) != TYPE_DICTIONARY:
			continue
		var tok: Dictionary = tok_variant
		if str(tok.get("id", "")) == token_id:
			return tok
	return {}

func get_explored_cells(map_id: String) -> Array:
	return get_map_play_entry(map_id)["explored"]

func cell_key(x: int, y: int) -> String:
	return "%d,%d" % [x, y]

func reveal_cell(map_id: String, x: int, y: int) -> void:
	var entry := get_map_play_entry(map_id)
	var key := cell_key(x, y)
	if not entry["explored"].has(key):
		entry["explored"].append(key)

func reveal_radius(map_id: String, map_data: Dictionary, cx: int, cy: int, radius: int) -> void:
	var w: int = map_data.get("width", 0)
	var h: int = map_data.get("height", 0)
	for y in range(cy - radius, cy + radius + 1):
		for x in range(cx - radius, cx + radius + 1):
			if x < 0 or x >= w or y < 0 or y >= h:
				continue
			if abs(x - cx) + abs(y - cy) <= radius:
				reveal_cell(map_id, x, y)

func get_world_map_ids() -> Array:
	var result: Array = []
	for map_id in active_game.get("mapIds", []):
		var m := MapData.get_by_id(map_id)
		if not m.is_empty() and MapData.is_world_map(m):
			result.append(map_id)
	return result

func get_world_map_start_point(map_data: Dictionary) -> Vector2i:
	for mk in map_data.get("markers", []):
		var t: String = mk.get("type", "")
		if t == "party" or t == "camp":
			return Vector2i(mk.get("x", 0), mk.get("y", 0))
	for tok in get_map_play_tokens(map_data.get("id", "")):
		if tok.get("kind") == "member":
			return Vector2i(tok.get("x", 0), tok.get("y", 0))
	return Vector2i(map_data.get("width", 16) / 2, map_data.get("height", 12) / 2)

func init_world_map_fog(map_id: String) -> void:
	var map_data := MapData.get_by_id(map_id)
	if map_data.is_empty() or not MapData.is_world_map(map_data):
		return
	var entry := get_map_play_entry(map_id)
	if not entry["explored"].is_empty():
		return
	var start := get_world_map_start_point(map_data)
	entry["exploreAnchor"] = { "x": start.x, "y": start.y }
	entry["exploreLevel"] = 0
	reveal_radius(map_id, map_data, start.x, start.y, 2)

func init_all_world_map_fog() -> void:
	for map_id in get_world_map_ids():
		init_world_map_fog(map_id)

func reveal_world_at(map_id: String, x: int, y: int, radius: int = 2) -> void:
	var map_data := MapData.get_by_id(map_id)
	if map_data.is_empty() or not MapData.is_world_map(map_data):
		return
	var entry := get_map_play_entry(map_id)
	entry["exploreAnchor"] = { "x": x, "y": y }
	reveal_radius(map_id, map_data, x, y, radius)

func expand_map_ids_with_linked_locals(map_ids: Array) -> Array:
	var expanded: Array = []
	for id in map_ids:
		if not id.is_empty() and not expanded.has(id):
			expanded.append(id)
	for id in map_ids:
		var m := MapData.get_by_id(id)
		if m.is_empty():
			continue
		if MapData.is_world_map(m):
			for linked in MapData.get_linked_local_map_ids(m):
				if not expanded.has(linked):
					expanded.append(linked)
		for child in MapData.get_child_maps(id):
			var cid := str(child.get("id", ""))
			if not cid.is_empty() and not expanded.has(cid):
				expanded.append(cid)
	return expanded

func enter_local_map(world_map_id: String, x: int, y: int, target_map_id: String) -> void:
	if target_map_id.is_empty():
		return
	ensure_map_play_state()
	var ids: Array = active_game["mapIds"]
	if not ids.has(target_map_id):
		ids.append(target_map_id)
	active_game["mapNavigation"] = {
		"view": "local",
		"worldMapId": world_map_id,
		"localMapId": target_map_id,
		"worldCell": { "x": x, "y": y },
	}
	save_active_game()

# ===========================================================================
# Navigation entre échelles de carte
# ===========================================================================
#
# Une carte de village porte des lieux ; entrer dans un lieu empile sa carte.
# La pile permet une profondeur libre : village → place du marché → taverne.

func get_area_stack() -> Array:
	ensure_map_play_state()
	var nav: Dictionary = active_game["mapNavigation"]
	var stack = nav.get("areaStack", [])
	if not stack is Array:
		stack = []
		nav["areaStack"] = stack
	return stack

## Carte réellement affichée compte tenu de la pile de lieux.
func get_current_area_map_id(root_map_id: String) -> String:
	var stack := get_area_stack()
	if stack.is_empty():
		return root_map_id
	var top: Dictionary = stack[stack.size() - 1]
	if str(top.get("rootMapId", "")) != root_map_id:
		return root_map_id
	return str(top.get("mapId", root_map_id))

## Entre dans le lieu `area_id` de `map_id` : sa carte devient la vue courante.
func enter_area(map_id: String, area_id: String) -> bool:
	var map_def := MapData.get_by_id(map_id)
	if map_def.is_empty():
		return false
	var area := MapData.get_area(map_def, area_id)
	var target_id := str(area.get("targetMapId", ""))
	if target_id.is_empty() or MapData.get_by_id(target_id).is_empty():
		return false
	ensure_map_play_state()
	var stack := get_area_stack()
	var root_id: String = str(stack[0].get("rootMapId", map_id)) if not stack.is_empty() else map_id
	stack.append({
		"rootMapId": root_id,
		"fromMapId": map_id,
		"areaId": area_id,
		"mapId": target_id,
		"label": str(area.get("label", "Lieu")),
	})
	active_game["mapNavigation"]["areaStack"] = stack
	var ids: Array = active_game["mapIds"]
	if not ids.has(target_id):
		ids.append(target_id)
	save_map_play_and_sync()
	return true

## Remonte d'un cran dans la pile de lieux.
func exit_area() -> bool:
	var stack := get_area_stack()
	if stack.is_empty():
		return false
	stack.pop_back()
	active_game["mapNavigation"]["areaStack"] = stack
	save_map_play_and_sync()
	return true

func clear_area_stack() -> void:
	ensure_map_play_state()
	active_game["mapNavigation"]["areaStack"] = []
	save_active_game()

func exit_to_world_map() -> void:
	ensure_map_play_state()
	var nav: Dictionary = active_game["mapNavigation"]
	nav["view"] = "world"
	nav["localMapId"] = null
	active_game["mapNavigation"] = nav
	save_active_game()

## Bascule la carte active à la suite du franchissement d'un bord de zone
## (monde façon Dofus). Le token est transféré de la carte courante vers la
## carte cible, à la position miroir calculée par `WorldNavigation`.
## MVP local/MJ : sauvegarde + diffusion d'état (le chemin joueur P2P passera
## par les demandes d'opération, comme les autres déplacements).
## Lance une session de test sur un monde de zones (depuis l'éditeur) : crée une
## partie avec deux héros, les zones fournies et place le groupe sur la carte
## courante. `auto_change = false` permet de tester sans changer de scène.
func start_world_playtest(map_ids: Array, current_map_id: String = "", auto_change: bool = true) -> bool:
	var ids: Array = []
	for map_id_variant in map_ids:
		var map_id := str(map_id_variant)
		if map_id.is_empty() or MapData.get_by_id(map_id).is_empty() or ids.has(map_id):
			continue
		ids.append(map_id)
	if ids.is_empty():
		return false
	var current := str(current_map_id)
	if not ids.has(current):
		current = str(ids[0])
	var raw_party := [
		{
			"id": "playtest-aria", "name": "Aria", "race": "Humaine",
			"class": "Aventurière", "roster": "general", "hp": 12, "ac": 14,
			"isPlayer": true, "portrait": "", "image": "", "stats": {},
		},
		{
			"id": "playtest-bran", "name": "Bran", "race": "Humain",
			"class": "Garde", "roster": "general", "hp": 15, "ac": 16,
			"isPlayer": true, "portrait": "", "image": "", "stats": {},
		},
	]
	var party: Array = []
	for member_variant in raw_party:
		var normalized := normalize_character(member_variant)
		if not normalized.is_empty():
			party.append(normalized)
	active_game = {
		"id": generate_id("game"),
		"scenarioId": "playtest-monde-25d",
		"scenarioTitle": "Test du monde 2.5D",
		"questFormat": "oneshot",
		"mode": "solo",
		"gmType": "human",
		"party": party,
		"mapIds": ids,
		"mapPlayState": {},
		"mapNavigation": {
			"view": "local", "worldMapId": null, "localMapId": current,
			"worldCell": null, "discoveredZones": ids.duplicate(),
		},
		"currentMapId": current,
		"mapModeOverrides": {},
		"status": "playing",
	}
	ensure_map_play_state()
	var current_map: Dictionary = MapData.get_by_id(current)
	var width := float(current_map.get("width", 12))
	var height := float(current_map.get("height", 9))
	var start_x := maxf(0.5, width * 0.5 - 0.5)
	var start_y := maxf(0.5, height * 0.5 - 0.5)
	for i in range(party.size()):
		place_complex_member_token(current, start_x + float(i) * 1.2, start_y, str((party[i] as Dictionary).get("id", "")))
	save_active_game()
	if auto_change:
		get_tree().call_deferred("change_scene_to_file", "res://scenes/session/session.tscn")
	return true

func transition_map_edge(target_map_id: String, token_id: String, position: Vector2) -> bool:
	if active_game.is_empty() or target_map_id.is_empty():
		return false
	var target_map := MapData.get_by_id(target_map_id)
	if target_map.is_empty():
		return false
	var current_id := get_active_play_map_id()
	if current_id.is_empty():
		return false
	ensure_map_play_state()
	if not token_id.is_empty():
		var tokens: Array = get_map_play_tokens(current_id)
		var index := -1
		for i in range(tokens.size()):
			if str((tokens[i] as Dictionary).get("id", "")) == token_id:
				index = i
				break
		if index < 0:
			return false
		var token: Dictionary = (tokens[index] as Dictionary).duplicate(true)
		tokens.remove_at(index)
		var target_w := maxf(0.0, float(target_map.get("width", 1)) - 1.0)
		var target_h := maxf(0.0, float(target_map.get("height", 1)) - 1.0)
		token["x"] = clampf(position.x, 0.0, target_w)
		token["y"] = clampf(position.y, 0.0, target_h)
		var target_entry := get_map_play_entry(target_map_id)
		(target_entry["tokens"] as Array).append(token)
	var ids: Array = active_game.get("mapIds", [])
	if not ids.has(target_map_id):
		ids.append(target_map_id)
	active_game["mapIds"] = ids
	active_game["currentMapId"] = target_map_id
	var nav: Dictionary = active_game.get("mapNavigation", {})
	nav["view"] = "local"
	nav["localMapId"] = target_map_id
	active_game["mapNavigation"] = nav
	save_map_play_and_sync()
	mark_world_zone_discovered(target_map_id)
	return true

## Marque une zone du monde comme découverte (carte du monde / découverte).
## Renvoie vrai si la zone vient d'être découverte (première visite).
func mark_world_zone_discovered(map_id: String) -> bool:
	if active_game.is_empty() or map_id.is_empty():
		return false
	ensure_map_play_state()
	var nav: Dictionary = active_game.get("mapNavigation", {})
	if not nav.has("discoveredZones") or typeof(nav["discoveredZones"]) != TYPE_ARRAY:
		nav["discoveredZones"] = []
	var discovered: Array = nav["discoveredZones"]
	if discovered.has(map_id):
		return false
	discovered.append(map_id)
	nav["discoveredZones"] = discovered
	active_game["mapNavigation"] = nav
	save_active_game()
	return true

## Zones découvertes du monde courant.
func get_discovered_world_zones() -> Array:
	if active_game.is_empty():
		return []
	var nav: Dictionary = active_game.get("mapNavigation", {})
	var discovered = nav.get("discoveredZones", [])
	return (discovered as Array).duplicate() if discovered is Array else []

## Bascule directe sur une zone du monde (carte du monde / voyage rapide).
## Ne déplace aucun token : la navigation change de carte active.
func enter_world_zone(map_id: String) -> bool:
	if active_game.is_empty() or map_id.is_empty():
		return false
	if MapData.get_by_id(map_id).is_empty():
		return false
	ensure_map_play_state()
	var ids: Array = active_game.get("mapIds", [])
	if not ids.has(map_id):
		ids.append(map_id)
	active_game["mapIds"] = ids
	active_game["currentMapId"] = map_id
	var nav: Dictionary = active_game.get("mapNavigation", {})
	nav["view"] = "local"
	nav["localMapId"] = map_id
	active_game["mapNavigation"] = nav
	save_map_play_and_sync()
	mark_world_zone_discovered(map_id)
	return true

func remove_map_token_at(map_id: String, x: int, y: int) -> void:
	var entry := get_map_play_entry(map_id)
	entry["tokens"] = entry["tokens"].filter(func(t):
		return int(round(float(t.get("x", -999)))) != x or int(round(float(t.get("y", -999)))) != y
	)

## Gomme session : retire le jeton ET le marqueur / lieu / lien qui laisserait
## un texte fantôme (« Sortie », « Ent… ») sur la case.
func erase_map_visuals_at(map_id: String, x: int, y: int) -> void:
	remove_map_token_at(map_id, x, y)
	var key := cell_key(x, y)
	var entry := get_map_play_entry(map_id)
	_append_unique(entry["suppressedMarkers"], key)
	_append_unique(entry["suppressedLinks"], key)
	var map_def := MapData.get_by_id(map_id)
	if map_def.is_empty():
		return
	for area_variant in map_def.get("areas", []):
		if typeof(area_variant) != TYPE_DICTIONARY:
			continue
		var area: Dictionary = area_variant
		if not _area_covers_cell(area, x, y):
			continue
		var aw := maxf(0.5, float(area.get("w", 2.0)))
		var ah := maxf(0.5, float(area.get("h", 2.0)))
		var is_exit := str(area.get("category", "")) == "exit"
		if is_exit or (aw <= 2.2 and ah <= 2.2):
			_append_unique(entry["suppressedAreas"], str(area.get("id", "")))
	for prop_variant in map_def.get("props", []):
		if typeof(prop_variant) != TYPE_DICTIONARY:
			continue
		var prop: Dictionary = prop_variant
		if int(round(float(prop.get("x", -999)))) != x:
			continue
		if int(round(float(prop.get("y", -999)))) != y:
			continue
		_append_unique(entry["suppressedProps"], str(prop.get("id", "")))

func _append_unique(list: Array, value: String) -> void:
	if value.is_empty() or list.has(value):
		return
	list.append(value)

func _area_covers_cell(area: Dictionary, x: int, y: int) -> bool:
	var ax := float(area.get("x", 0.0))
	var ay := float(area.get("y", 0.0))
	var aw := maxf(0.5, float(area.get("w", 2.0)))
	var ah := maxf(0.5, float(area.get("h", 2.0)))
	return absf(float(x) + 0.5 - ax) <= aw * 0.5 and absf(float(y) + 0.5 - ay) <= ah * 0.5

## Gomme de session simple : retire l'élément le plus « au-dessus » sous la
## case, dans l'ordre visuel — jeton / marqueur / lieu, puis effet, puis zone.
## Les zones et effets au sol passent avant les décors et lieux de fond.
## Renvoie le type retiré (« visual », « effect », « zone » ou "").
## N'enregistre pas : `apply_map_play_action` s'en charge après l'appel.
func erase_session_element_at(map_id: String, x: int, y: int) -> String:
	if active_game.is_empty() or map_id.is_empty():
		return ""
	var entry := get_map_play_entry(map_id)
	if _session_visual_at(map_id, entry, x, y):
		erase_map_visuals_at(map_id, x, y)
		return "visual"
	var effect := _session_effect_at(entry, x, y)
	if not effect.is_empty():
		_remove_session_element(entry, "effects", str(effect.get("id", "")))
		return "effect"
	var zone := _session_zone_at(entry, x, y)
	if not zone.is_empty():
		_remove_session_element(entry, "zones", str(zone.get("id", "")))
		return "zone"
	# Rien de reconnu au clic : on garde le comportement historique (jeton
	# absent, suppressions de repères/décors de secours).
	erase_map_visuals_at(map_id, x, y)
	return ""

## Un jeton, un repère cartographique ou un lien est-il posé sur la case ?
## (Les décors et lieux de fond ne comptent pas : ils passent après zones/effets.)
func _session_visual_at(map_id: String, entry: Dictionary, x: int, y: int) -> bool:
	for token_variant in entry.get("tokens", []):
		if typeof(token_variant) != TYPE_DICTIONARY:
			continue
		var token: Dictionary = token_variant
		if int(roundf(float(token.get("x", -999)))) == x and int(roundf(float(token.get("y", -999)))) == y:
			return true
	var map_def := MapData.get_by_id(map_id)
	for marker_variant in map_def.get("markers", []):
		if typeof(marker_variant) != TYPE_DICTIONARY:
			continue
		var marker: Dictionary = marker_variant
		if int(marker.get("x", -999)) == x and int(marker.get("y", -999)) == y:
			return true
	return not MapData.get_location_link_at(map_def, x, y).is_empty()

## Effet sous la case (son disque couvre le centre de la case). Le dernier posé
## est dessiné au-dessus : on le renvoie en priorité.
func _session_effect_at(entry: Dictionary, x: int, y: int) -> Dictionary:
	var effects: Array = entry.get("effects", [])
	for index in range(effects.size() - 1, -1, -1):
		var effect_variant = effects[index]
		if typeof(effect_variant) != TYPE_DICTIONARY:
			continue
		var effect: Dictionary = effect_variant
		var radius := maxf(0.5, float(effect.get("radius", 1.0)))
		var dist := Vector2(float(effect.get("x", 0.0)) - float(x), float(effect.get("y", 0.0)) - float(y)).length()
		if dist <= radius + 0.5:
			return effect
	return {}

## Zone sous la case (disque ou rectangle), la dernière posée d'abord.
func _session_zone_at(entry: Dictionary, x: int, y: int) -> Dictionary:
	var zones: Array = entry.get("zones", [])
	for index in range(zones.size() - 1, -1, -1):
		var zone_variant = zones[index]
		if typeof(zone_variant) != TYPE_DICTIONARY:
			continue
		var zone: Dictionary = zone_variant
		var zx := float(zone.get("x", 0.0))
		var zy := float(zone.get("y", 0.0))
		if str(zone.get("shape", "circle")) == "rect":
			var zw := maxf(0.5, float(zone.get("w", zone.get("width", float(zone.get("radius", 1.5)) * 2.0))))
			var zh := maxf(0.5, float(zone.get("h", zone.get("height", float(zone.get("radius", 1.5)) * 2.0))))
			if absf(float(x) - zx) <= zw * 0.5 and absf(float(y) - zy) <= zh * 0.5:
				return zone
		else:
			var radius := maxf(0.5, float(zone.get("radius", 1.5)))
			if Vector2(float(x) - zx, float(y) - zy).length() <= radius + 0.001:
				return zone
	return {}

## Retire un élément (effet / zone) de l'état de partie par son identifiant.
func _remove_session_element(entry: Dictionary, key: String, element_id: String) -> void:
	var kept: Array = []
	for element_variant in entry.get(key, []):
		if typeof(element_variant) == TYPE_DICTIONARY \
				and str((element_variant as Dictionary).get("id", "")) == element_id:
			continue
		kept.append(element_variant)
	entry[key] = kept

func get_suppressed_marker_keys(map_id: String) -> Array:
	return get_map_play_entry(map_id).get("suppressedMarkers", [])

func get_suppressed_area_ids(map_id: String) -> Array:
	return get_map_play_entry(map_id).get("suppressedAreas", [])

func get_suppressed_link_keys(map_id: String) -> Array:
	return get_map_play_entry(map_id).get("suppressedLinks", [])

func get_suppressed_prop_ids(map_id: String) -> Array:
	return get_map_play_entry(map_id).get("suppressedProps", [])

func is_marker_suppressed(map_id: String, x: int, y: int) -> bool:
	return get_suppressed_marker_keys(map_id).has(cell_key(x, y))

func _clear_suppression_at(map_id: String, x: int, y: int) -> void:
	var key := cell_key(x, y)
	var entry := get_map_play_entry(map_id)
	entry["suppressedMarkers"].erase(key)
	entry["suppressedLinks"].erase(key)

func remove_member_tokens(map_id: String, member_id: String) -> void:
	var entry := get_map_play_entry(map_id)
	entry["tokens"] = entry["tokens"].filter(func(t): return t.get("memberId") != member_id)

func place_member_token(map_id: String, x: int, y: int, member_id: String) -> void:
	if member_id.is_empty():
		return
	remove_member_tokens(map_id, member_id)
	remove_map_token_at(map_id, x, y)
	var member := _find_party_member(member_id)
	if member.is_empty():
		return
	var tokens: Array = get_map_play_tokens(map_id)
	var portrait := str(member.get("portrait", member.get("image", ""))).strip_edges()
	var tok := {
		"id": generate_id("tok"),
		"x": x, "y": y,
		"kind": "member",
		"memberId": member_id,
		"label": member.get("name", "Héros"),
	}
	if not portrait.is_empty():
		tok["image"] = portrait
	tokens.append(tok)
	var map_data := MapData.get_by_id(map_id)
	var quest_format: String = active_game.get("questFormat", "oneshot") if not active_game.is_empty() else "oneshot"
	if MapData.is_world_map(map_data):
		reveal_world_at(map_id, x, y, 2)
	elif MapData.is_investigation_map_context(map_data, quest_format):
		reveal_investigation_near(map_id, x, y, 1)
	elif is_simple_fog_enabled(map_id):
		reveal_fog_around(map_id, x, y, SIMPLE_FOG_PLACE_RADIUS)
	save_active_game()

func place_marker_token(map_id: String, x: int, y: int, marker_type: String) -> void:
	if marker_type.is_empty():
		return
	remove_map_token_at(map_id, x, y)
	_clear_suppression_at(map_id, x, y)
	var tokens: Array = get_map_play_tokens(map_id)
	var tok := {
		"id": generate_id("tok"),
		"x": x, "y": y,
		"kind": "marker",
		"markerType": marker_type,
		"label": "",
	}
	var sprite := MapData.get_marker_sprite_path(marker_type)
	if not sprite.is_empty():
		tok["image"] = sprite
	tokens.append(tok)
	save_active_game()

func get_active_play_map_id() -> String:
	if active_game.is_empty():
		return ""
	var map_ids: Array = active_game.get("mapIds", [])
	if map_ids.is_empty():
		return ""
	var current_map := str(active_game.get("currentMapId", "")).strip_edges()
	if not current_map.is_empty() and map_ids.has(current_map):
		return current_map
	var nav: Dictionary = active_game.get("mapNavigation", {})
	if nav.get("view") == "local":
		var local_id: String = nav.get("localMapId", "")
		if not local_id.is_empty():
			return local_id
	for map_id in map_ids:
		var map_data := MapData.get_by_id(map_id)
		if not map_data.is_empty() and MapData.is_world_map(map_data):
			return map_id
	return map_ids[0]

func get_member_token_position(map_id: String, member_id: String) -> Vector2i:
	for tok in get_map_play_tokens(map_id):
		if tok.get("kind") == "member" and tok.get("memberId") == member_id:
			return Vector2i(int(tok.get("x", 0)), int(tok.get("y", 0)))
	var map_data := MapData.get_by_id(map_id)
	if map_data.is_empty():
		return Vector2i(-1, -1)
	return get_world_map_start_point(map_data)

func _normalize_action_text(action_text: String) -> String:
	var text := action_text.strip_edges().to_lower()
	text = text.replace("à", "a").replace("â", "a").replace("ä", "a")
	text = text.replace("é", "e").replace("è", "e").replace("ê", "e").replace("ë", "e")
	text = text.replace("î", "i").replace("ï", "i")
	text = text.replace("ô", "o").replace("ö", "o")
	text = text.replace("ù", "u").replace("û", "u").replace("ü", "u")
	text = text.replace("ç", "c")
	text = text.replace("'", " ").replace("'", " ").replace("-", " ")
	for glued in ["jecoute", "jevais", "jemarche", "jeme", "jedirige", "jerends", "jsuis"]:
		if text.contains(glued):
			text = text.replace(glued, "j " + glued.substr(1))
	while text.contains("  "):
		text = text.replace("  ", " ")
	return text.strip_edges()

func _semantic_place_keywords() -> Array:
	return [
		"foret", "bois", "auberge", "taverne", "capitale", "capital", "ville",
		"port", "ruine", "donjon", "forteresse", "mine", "quete", "campement",
		"cave", "tavernier", "entree", "sortie", "hostellerie", "bosquet",
		"palais", "cite", "bourg", "ruines", "pics", "valdris",
	]

func _has_semantic_destination_intent(text: String) -> bool:
	for kw in _semantic_place_keywords():
		if text.contains(kw):
			return true
	for mk in _get_scenario_map_markers_for_active_game():
		var label := _normalize_action_text(mk.get("label", ""))
		if label.length() >= 3 and text.contains(label):
			return true
	return false

func _has_explicit_cardinal_direction(text: String) -> bool:
	var explicit := [
		"nord-est", "nord est", "nord-ouest", "nord ouest",
		"sud-est", "sud est", "sud-ouest", "sud ouest",
		"vers le nord", "vers le sud", "vers l ouest", "vers l est",
		"au nord", "au sud", "a l ouest", "a l est",
		"direction nord", "direction sud", "direction ouest", "direction est",
		" vers nord", " vers sud", " vers ouest", " vers est",
		"cap au nord", "cap au sud", "cap a l est", "cap a l ouest",
	]
	for phrase in explicit:
		if text.contains(phrase):
			return true
	if text.ends_with(" nord") or text.ends_with(" sud") or text.ends_with(" ouest"):
		return true
	if text.ends_with(" est") and not text.ends_with(" forest") and not text.ends_with(" ouest"):
		return true
	return false

func _npc_location_keywords() -> Dictionary:
	return {
		"torval": ["fort", "brume", "dungeon", "donjon", "pics"],
		"elwen": ["garde", "muraille", "fortin"],
		"oldra": ["village", "hameau", "sans nom"],
		"thrain": ["keldorm", "nain", "mine"],
		"alaric": ["cathedrale", "cathédrale", "temple", "valdris", "capitale"],
		"sylka": ["nord", "brume"],
		"harald": ["guerre", "bataille", "cendre"],
	}

func _find_npc_mentioned_in_text(text: String) -> Dictionary:
	var scenario := get_scenario_by_id(active_game.get("scenarioId", ""))
	for npc in scenario.get("npcs", []):
		var full_name := _normalize_action_text(npc.get("name", ""))
		if full_name.length() >= 4 and text.contains(full_name):
			return npc
		for part in full_name.split(" ", false):
			if part.length() >= 4 and text.contains(part):
				return npc
	return {}

func _ensure_party_tokens_on_world_maps() -> void:
	if active_game.is_empty():
		return
	for map_id in get_world_map_ids():
		var map_data := MapData.get_by_id(map_id)
		if map_data.is_empty():
			continue
		var start := get_world_map_start_point(map_data)
		for member in active_game.get("party", []):
			if not (member.get("isHuman", false) or member.get("isPlayer", false)):
				continue
			var mid: String = member.get("id", "")
			if mid.is_empty():
				continue
			var has_token := false
			for tok in get_map_play_tokens(map_id):
				if tok.get("kind") == "member" and tok.get("memberId") == mid:
					has_token = true
					break
			if not has_token:
				place_member_token(map_id, start.x, start.y, mid)
		break

func _looks_like_movement_action(text: String) -> bool:
	var verbs := [
		"vais", "va ", " marche", "deplace", "deplac", "avance", "avancer",
		"cours", "direction", "vers le", "vers la", "vers un", "vers l",
		"me dirige", "me rends", "aller ", "chemin vers", "cap sur", "cap au", "cap a",
		"ecoute", "indications", "conseils", "suiv", "me rends",
		"dans l", "dans la", "dans le", "jusqu",
	]
	for verb in verbs:
		if text.contains(verb):
			return true
	if text.contains("nord") or text.contains("sud") or text.contains("ouest"):
		return true
	if text.contains("l'est") or text.contains("l est") or text.contains(" vers est"):
		return true
	var places := [
		"foret", "bois", "auberge", "taverne", "capitale", "capital", "ville",
		"port", "ruine", "donjon", "forteresse", "mine", "quete", "campement",
		"cave", "tavernier", "entree", "sortie",
	]
	for place in places:
		if text.contains(place):
			return true
	for mk in _get_scenario_map_markers_for_active_game():
		var label := _normalize_action_text(mk.get("label", ""))
		if label.length() >= 4 and text.contains(label):
			return true
	return false

func _get_scenario_map_markers_for_active_game() -> Array:
	var result: Array = []
	for map_id in active_game.get("mapIds", []):
		var map_data := MapData.get_by_id(map_id)
		for mk in map_data.get("markers", []):
			result.append(mk)
	return result

func _manhattan(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)

func _pick_nearest(from: Vector2i, candidates: Array) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_dist := 999999
	for c in candidates:
		if c is Vector2i:
			var d := _manhattan(from, c)
			if d < best_dist:
				best_dist = d
				best = c
	return best

func _step_towards(from: Vector2i, to: Vector2i) -> Vector2i:
	if from == to:
		return from
	var dx := clampi(signi(to.x - from.x), -1, 1)
	var dy := clampi(signi(to.y - from.y), -1, 1)
	return from + Vector2i(dx, dy)

func _get_tile_id_at(map_data: Dictionary, x: int, y: int) -> String:
	var w: int = map_data.get("width", 0)
	var tiles: Array = map_data.get("tiles", [])
	var idx := y * w + x
	if idx < 0 or idx >= tiles.size():
		return ""
	return str(tiles[idx])

func _find_forest_cells(map_data: Dictionary) -> Array:
	var result: Array = []
	var w: int = map_data.get("width", 0)
	var h: int = map_data.get("height", 0)
	for y in range(h):
		for x in range(w):
			var tile := _get_tile_id_at(map_data, x, y)
			if tile.contains("forest") or tile.contains("tree") or tile == "woods":
				result.append(Vector2i(x, y))
	return result

func _find_forest_cells_near_explored(map_id: String, map_data: Dictionary) -> Array:
	var result: Array = []
	var explored: Array = get_explored_cells(map_id)
	if explored.is_empty():
		return result
	var explored_set := {}
	for key in explored:
		explored_set[key] = true
	var w: int = map_data.get("width", 0)
	var h: int = map_data.get("height", 0)
	for y in range(h):
		for x in range(w):
			var tile := _get_tile_id_at(map_data, x, y)
			if not (tile.contains("forest") or tile.contains("tree") or tile == "woods"):
				continue
			var key := cell_key(x, y)
			if explored_set.has(key):
				result.append(Vector2i(x, y))
				continue
			for ox in [-1, 0, 1]:
				for oy in [-1, 0, 1]:
					if ox == 0 and oy == 0:
						continue
					if explored_set.has(cell_key(x + ox, y + oy)):
						result.append(Vector2i(x, y))
						break
	return result

func _is_tile_walkable(map_data: Dictionary, x: int, y: int) -> bool:
	var tile := _get_tile_id_at(map_data, x, y)
	if tile.is_empty():
		return false
	if tile.contains("ocean") or tile.contains("water") or tile == "wall" or tile.contains("mountain"):
		return false
	return true

func _is_cell_walkable_for_move(map_id: String, x: int, y: int) -> bool:
	if not _is_cell_accessible_for_move(map_id, x, y):
		return false
	var map_data := MapData.get_by_id(map_id)
	if map_data.is_empty():
		return false
	return _is_tile_walkable(map_data, x, y)

func _pick_best_step_towards(map_id: String, from: Vector2i, goal: Vector2i) -> Vector2i:
	if from == goal:
		return from
	var map_data := MapData.get_by_id(map_id)
	var ordered: Array = []
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			if dx == 0 and dy == 0:
				continue
			var n := from + Vector2i(dx, dy)
			if map_data.is_empty() or not _is_tile_walkable(map_data, n.x, n.y):
				continue
			ordered.append({ "pos": n, "dist": _manhattan(n, goal) })
	ordered.sort_custom(func(a, b): return a["dist"] < b["dist"])
	for item in ordered:
		var n: Vector2i = item["pos"]
		if _prepare_cell_for_move(map_id, n.x, n.y) and _is_cell_walkable_for_move(map_id, n.x, n.y):
			return n
	return Vector2i(-1, -1)

func _find_anchor_position(map_data: Dictionary, text: String) -> Vector2i:
	var proximity_prefixes := [
		"pres de la ", "pres du ", "pres de ", "proche de la ", "proche du ", "proche de ",
		"a cote de la ", "a cote du ", "a cote de ", "aux alentours de la ", "aux alentours du ",
		"autour de la ", "autour du ", "autour de ",
	]
	for prefix in proximity_prefixes:
		var idx := text.find(prefix)
		if idx >= 0:
			var rest: String = text.substr(idx + prefix.length()).strip_edges()
			for mk in map_data.get("markers", []):
				var label := _normalize_action_text(mk.get("label", ""))
				if label.length() >= 3 and (rest.begins_with(label) or rest.contains(" " + label)):
					return Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0)))
			if rest.begins_with("capitale") or rest.begins_with("capital") or rest.contains(" capitale"):
				for mk in map_data.get("markers", []):
					if mk.get("type") == "capital":
						return Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0)))
			if rest.begins_with("port") or rest.contains(" port"):
				for mk in map_data.get("markers", []):
					var label := _normalize_action_text(mk.get("label", ""))
					if label.contains("port"):
						return Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0)))
	if text.contains("capitale") or text.contains("capital") or text.contains("palais") or text.contains("valdris"):
		for mk in map_data.get("markers", []):
			if mk.get("type") == "capital":
				return Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0)))
			var label := _normalize_action_text(mk.get("label", ""))
			if label.contains("capitale"):
				return Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0)))
	if text.contains("port"):
		for mk in map_data.get("markers", []):
			var label := _normalize_action_text(mk.get("label", ""))
			if label.contains("port"):
				return Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0)))
		for link in map_data.get("locationLinks", []):
			var link_label := _normalize_action_text(link.get("label", ""))
			if link_label.contains("port"):
				return Vector2i(int(link.get("x", 0)), int(link.get("y", 0)))
	if text.contains("mine"):
		for mk in map_data.get("markers", []):
			var label := _normalize_action_text(mk.get("label", ""))
			if label.contains("mine"):
				return Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0)))
	return Vector2i(-1, -1)

func _map_title_matches_keywords(map_id: String, keywords: Array) -> bool:
	var title := _normalize_action_text(MapData.get_by_id(map_id).get("title", ""))
	for kw in keywords:
		if title.contains(kw):
			return true
	return false

func _collect_semantic_candidates(map_id: String, map_data: Dictionary, text: String) -> Array:
	var candidates: Array = []
	var anchor := _find_anchor_position(map_data, text)

	var wants_tavern := text.contains("auberge") or text.contains("taverne") or text.contains("hostellerie") or text.contains("tavernier")
	var wants_forest := text.contains("foret") or text.contains("bois") or text.contains("bosquet")
	var wants_capital := text.contains("capitale") or text.contains("capital") or text.contains("valdris")
	var wants_city := text.contains("ville") or text.contains("cite") or text.contains("bourg")
	var wants_ruin := text.contains("ruine")
	var wants_dungeon := text.contains("donjon") or text.contains("forteresse") or text.contains("chateau") or text.contains("pics")
	var wants_quest := text.contains("quete") or text.contains("mission")
	var wants_cave := text.contains("cave") or text.contains("cellier")
	var wants_exit := text.contains("sortie") or text.contains("exterieur")

	if wants_tavern:
		for link in map_data.get("locationLinks", []):
			var target_id: String = link.get("targetMapId", "")
			if _map_title_matches_keywords(target_id, ["taverne", "auberge", "hostellerie", "port"]):
				candidates.append(Vector2i(int(link.get("x", 0)), int(link.get("y", 0))))
		for mk in map_data.get("markers", []):
			var label := _normalize_action_text(mk.get("label", ""))
			if label.contains("tavernier") or label.contains("auberge") or label.contains("taverne"):
				candidates.append(Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0))))

	if wants_forest:
		var near_forest := _find_forest_cells_near_explored(map_id, map_data)
		if not near_forest.is_empty():
			for cell in near_forest:
				candidates.append(cell)
		else:
			for cell in _find_forest_cells(map_data):
				candidates.append(cell)

	if wants_capital and not wants_tavern:
		for mk in map_data.get("markers", []):
			if mk.get("type") == "capital":
				candidates.append(Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0))))

	if wants_city or (text.contains("port") and not wants_tavern):
		for mk in map_data.get("markers", []):
			if mk.get("type") == "city":
				candidates.append(Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0))))

	if wants_ruin:
		for mk in map_data.get("markers", []):
			if mk.get("type") == "ruin" or _normalize_action_text(mk.get("label", "")).contains("ruine"):
				candidates.append(Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0))))

	if wants_dungeon:
		for mk in map_data.get("markers", []):
			if mk.get("type") == "dungeon":
				candidates.append(Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0))))

	if wants_quest:
		for mk in map_data.get("markers", []):
			if mk.get("type") == "quest":
				candidates.append(Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0))))

	if wants_cave:
		for mk in map_data.get("markers", []):
			var label := _normalize_action_text(mk.get("label", ""))
			if label.contains("cave") or mk.get("type") == "poi" and label.contains("cave"):
				candidates.append(Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0))))

	if wants_exit:
		for mk in map_data.get("markers", []):
			if mk.get("type") == "exit":
				candidates.append(Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0))))

	for mk in map_data.get("markers", []):
		var label := _normalize_action_text(mk.get("label", ""))
		if label.length() >= 3 and text.contains(label):
			candidates.append(Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0))))

	for link in map_data.get("locationLinks", []):
		var link_label := _normalize_action_text(link.get("label", ""))
		if link_label.length() >= 3 and text.contains(link_label):
			candidates.append(Vector2i(int(link.get("x", 0)), int(link.get("y", 0))))

	var has_place_intent := wants_tavern or wants_forest or wants_capital or wants_city or wants_ruin or wants_dungeon or wants_quest or wants_cave or wants_exit
	if not has_place_intent:
		var npc := _find_npc_mentioned_in_text(text)
		if not npc.is_empty() and (text.contains("ecoute") or text.contains("indications") or text.contains("conseils") or text.contains("suiv")):
			var keywords: Dictionary = _npc_location_keywords()
			for part in _normalize_action_text(npc.get("name", "")).split(" ", false):
				if not keywords.has(part):
					continue
				for kw in keywords[part]:
					for mk in map_data.get("markers", []):
						var label := _normalize_action_text(mk.get("label", ""))
						var mtype: String = mk.get("type", "")
						if label.contains(kw) or mtype == kw or (kw == "donjon" and mtype == "dungeon"):
							candidates.append(Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0))))

	var unique: Array = []
	for c in candidates:
		if c not in unique:
			unique.append(c)
	candidates = unique

	if anchor.x >= 0 and not candidates.is_empty():
		if wants_tavern:
			var tavern_only: Array = []
			for link in map_data.get("locationLinks", []):
				var pos := Vector2i(int(link.get("x", 0)), int(link.get("y", 0)))
				if pos in candidates:
					tavern_only.append(pos)
			for mk in map_data.get("markers", []):
				var label := _normalize_action_text(mk.get("label", ""))
				if label.contains("tavernier") or label.contains("auberge") or label.contains("taverne"):
					var pos := Vector2i(int(mk.get("x", 0)), int(mk.get("y", 0)))
					if pos in candidates:
						tavern_only.append(pos)
			if not tavern_only.is_empty():
				return [_pick_nearest(anchor, tavern_only)]
		return [_pick_nearest(anchor, candidates)]

	return candidates

func resolve_semantic_destination(action_text: String, map_id: String, from_pos: Vector2i) -> Vector2i:
	var text := _normalize_action_text(action_text)
	if not _looks_like_movement_action(text):
		return Vector2i(-1, -1)
	var map_data := MapData.get_by_id(map_id)
	if map_data.is_empty():
		return Vector2i(-1, -1)

	var candidates := _collect_semantic_candidates(map_id, map_data, text)
	if candidates.is_empty():
		return Vector2i(-1, -1)

	if candidates.size() == 1 and candidates[0] is Vector2i:
		return candidates[0]

	return _pick_nearest(from_pos, candidates)

func _prepare_cell_for_move(map_id: String, x: int, y: int) -> bool:
	if _is_cell_accessible_for_move(map_id, x, y):
		return true
	var map_data := MapData.get_by_id(map_id)
	if map_data.is_empty() or not MapData.is_world_map(map_data):
		return false
	var explored: Array = get_explored_cells(map_id)
	for ox in [-1, 0, 1]:
		for oy in [-1, 0, 1]:
			if ox == 0 and oy == 0:
				continue
			var nk := cell_key(x + ox, y + oy)
			if explored.has(nk):
				reveal_cell(map_id, x, y)
				reveal_world_at(map_id, x, y, 1)
				return _is_cell_accessible_for_move(map_id, x, y)
	return false

func parse_movement_delta(action_text: String) -> Vector2i:
	var text := _normalize_action_text(action_text)
	if not _looks_like_movement_action(text):
		return Vector2i.ZERO
	if _has_semantic_destination_intent(text) and not _has_explicit_cardinal_direction(text):
		return Vector2i.ZERO

	if text.contains("nord-est") or text.contains("nord est"):
		return Vector2i(1, -1)
	if text.contains("nord-ouest") or text.contains("nord ouest"):
		return Vector2i(-1, -1)
	if text.contains("sud-est") or text.contains("sud est"):
		return Vector2i(1, 1)
	if text.contains("sud-ouest") or text.contains("sud ouest"):
		return Vector2i(-1, 1)
	if text.contains("nord") or text.contains("north"):
		return Vector2i(0, -1)
	if text.contains("sud") or text.contains("south"):
		return Vector2i(0, 1)
	if text.contains("ouest") or text.contains("west"):
		return Vector2i(-1, 0)
	if text.contains("l est") or text.contains(" vers est") or text.contains(" a l est") or text.contains(" au est") or text.contains(" east"):
		return Vector2i(1, 0)
	return Vector2i.ZERO

func _is_cell_accessible_for_move(map_id: String, x: int, y: int) -> bool:
	var map_data := MapData.get_by_id(map_id)
	if map_data.is_empty():
		return false
	if x < 0 or y < 0 or x >= map_data.get("width", 0) or y >= map_data.get("height", 0):
		return false
	if not MapData.is_world_map(map_data):
		return true
	var nav: Dictionary = active_game.get("mapNavigation", {})
	if nav.get("view") == "local":
		return true
	if active_game.get("status") == "completed":
		return true
	return get_explored_cells(map_id).has(cell_key(x, y))

func _get_active_human_member_id() -> String:
	for member in active_game.get("party", []):
		if member.get("isHuman", false) or member.get("isPlayer", false):
			return member.get("id", "")
	var party: Array = active_game.get("party", [])
	if not party.is_empty():
		return party[0].get("id", "")
	return ""

func try_auto_move_from_action(action_text: String, member_id: String = "") -> bool:
	if active_game.is_empty() or active_game.get("status") == "completed":
		return false
	var text := _normalize_action_text(action_text)
	if not _looks_like_movement_action(text):
		return false
	if member_id.is_empty():
		member_id = _get_active_human_member_id()
	if member_id.is_empty():
		return false

	var map_id := get_active_play_map_id()
	if map_id.is_empty():
		return false

	var pos := get_member_token_position(map_id, member_id)
	if pos.x < 0:
		return false

	var target := Vector2i(-1, -1)
	var delta := parse_movement_delta(action_text)
	if delta != Vector2i.ZERO:
		target = Vector2i(pos.x + delta.x, pos.y + delta.y)
		if not _prepare_cell_for_move(map_id, target.x, target.y):
			target = Vector2i(-1, -1)
		elif not _is_cell_walkable_for_move(map_id, target.x, target.y):
			target = Vector2i(-1, -1)
	else:
		var destination := resolve_semantic_destination(action_text, map_id, pos)
		if destination.x >= 0:
			target = _pick_best_step_towards(map_id, pos, destination)

	if target.x < 0 or target == pos:
		return false

	place_member_token(map_id, target.x, target.y, member_id)
	return true

func apply_map_play_action(map_id: String, x: int, y: int, tool: Dictionary) -> void:
	if active_game.is_empty() or active_game.get("status") == "completed":
		return
	var mode: String = tool.get("mode", "")
	if mode.is_empty() or mode == "select" or mode == "pan":
		return
	if mode == "erase":
		# Session simple : jeton/marqueur d'abord, puis effet, puis zone.
		erase_session_element_at(map_id, x, y)
	elif mode == "member":
		var mid := str(tool.get("memberId", ""))
		# Déjà sur la carte → pas de téléport au clic (drag only).
		if member_token_on_map(map_id, mid):
			return
		place_member_token(map_id, x, y, mid)
	elif mode == "marker":
		place_marker_token(map_id, x, y, tool.get("markerType", ""))
	elif mode == "effect":
		place_map_effect(
			map_id, str(tool.get("preset", "fire")), float(x), float(y),
			float(tool.get("radius", 1.0)), bool(tool.get("gmOnly", false)),
			str(tool.get("label", ""))
		)
	elif mode == "zone":
		place_map_zone(
			map_id, float(x), float(y), str(tool.get("shape", "circle")),
			float(tool.get("radius", 1.5)), str(tool.get("label", "")),
			str(tool.get("color", "#c9a227")), bool(tool.get("gmOnly", false))
		)
	save_map_play_and_sync()

func _find_party_member(member_id: String) -> Dictionary:
	return Roster.find_member(active_game, member_id)

func _reveal_investigation_on_scene_advance() -> void:
	if active_game.get("questFormat", "") != "investigation":
		return
	for map_id in active_game.get("mapIds", []):
		reveal_next_investigation_clues(str(map_id), 1)

func _reveal_world_on_scene_advance() -> void:
	for map_id in get_world_map_ids():
		var map_data := MapData.get_by_id(map_id)
		if map_data.is_empty():
			continue
		var entry := get_map_play_entry(map_id)
		entry["exploreLevel"] = int(entry.get("exploreLevel", 0)) + 2
		var anchor: Dictionary = entry.get("exploreAnchor", {})
		if anchor.is_empty():
			var start := get_world_map_start_point(map_data)
			anchor = { "x": start.x, "y": start.y }
		var radius := 2 + int(entry["exploreLevel"]) / 2
		reveal_radius(map_id, map_data, int(anchor.get("x", 0)), int(anchor.get("y", 0)), radius)

func get_session_display_map(active_map_id: String) -> Dictionary:
	var active_map := MapData.get_by_id(active_map_id)
	if active_map.is_empty():
		return { "displayMap": {}, "navContext": {} }
	var nav: Dictionary = active_game.get("mapNavigation", {})
	# La pile de lieux prime : elle décrit l'échelle à laquelle on joue.
	var area_map_id := get_current_area_map_id(active_map_id)
	if area_map_id != active_map_id:
		var area_map := MapData.get_by_id(area_map_id)
		if not area_map.is_empty():
			var stack := get_area_stack()
			return {
				"displayMap": apply_session_lighting_to_map(area_map),
				"navContext": {
					"mode": "area",
					"rootMap": active_map,
					"areaStack": stack,
					"areaLabel": str((stack[stack.size() - 1] as Dictionary).get("label", "")),
				},
			}
	if nav.get("view") == "local" and nav.get("worldMapId") == active_map_id:
		var local_map := MapData.get_by_id(nav.get("localMapId", ""))
		if not local_map.is_empty():
			return {
				"displayMap": apply_session_lighting_to_map(local_map),
				"navContext": {
					"mode": "local",
					"worldMap": active_map,
					"worldCell": nav.get("worldCell", {}),
					"localMap": local_map,
				},
			}
	return { "displayMap": apply_session_lighting_to_map(active_map), "navContext": {} }

# ==============================================================================
# MOTEUR DE DÉS
# ==============================================================================

func roll_dice(formula: String) -> Dictionary:
	return DiceEngineScript.roll(formula)

func format_dice_result(res: Dictionary) -> String:
	return DiceEngineScript.format(res)

# ==============================================================================
# UTILITAIRES
# ==============================================================================

func generate_id(prefix: String) -> String:
	return "%s-%d-%s" % [prefix, Time.get_unix_time_from_system(), str(randi() % 90000 + 10000)]
