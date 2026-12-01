extends RefCounted

## Panneau meta / formats du scenario — extrait de `scenario_editor.gd`
## (phase 3.6, composition `setup(editor)`).
##
## Responsabilites : chargement du scenario, synchronisation des champs meta
## (titre, synopsis, cadre, format, roster, mystere, scene de depart), options de
## format, visibilite du mystere et en-tete du scenario. Aucun changement de
## comportement ; le controleur garde les wrappers (contrat de test fige).

const QuestNavigation := preload("res://scripts/quest_navigation.gd")

## Editeur proprietaire (Control) — non type pour eviter le cycle de preload.
var _ed

func setup(editor) -> void:
	_ed = editor

func _setup_option_buttons() -> void:
	_ed._rebuild_format_options_for_context()

	_ed.meta_roster.clear()
	_ed.meta_roster.add_item("Aventure", 0)
	_ed.meta_roster.set_item_metadata(0, "general")
	_ed.meta_roster.add_item("Enquête", 1)
	_ed.meta_roster.set_item_metadata(1, "investigation")

	_ed.meta_format.item_selected.connect(_ed._on_meta_changed)
	_ed.meta_roster.item_selected.connect(_ed._on_meta_changed)
	_ed.meta_title.text_changed.connect(func(_t): _ed._on_meta_changed())
	_ed.meta_synopsis.text_changed.connect(func(): _ed._on_meta_changed())
	_ed.meta_setting.text_changed.connect(func(): _ed._on_meta_changed())
	_ed.meta_mystery.text_changed.connect(func(): _ed._on_meta_changed())

func _rebuild_format_options_for_context() -> void:
	var previous := ""
	if _ed.meta_format.item_count > 0 and _ed.meta_format.selected >= 0:
		previous = str(_ed.meta_format.get_item_metadata(_ed.meta_format.selected))
	_ed.meta_format.clear()
	_ed.meta_format.add_item("One-shot", 0)
	_ed.meta_format.set_item_metadata(0, "oneshot")
	_ed.meta_format.add_item("Campagne longue", 1)
	_ed.meta_format.set_item_metadata(1, "long")
	# Pas d'option « Enquête » si on vient du hub Aventure (évite le mélange).
	var allow_inv = _ed._locked_roster.is_empty() and _ed._locked_format.is_empty()
	if allow_inv:
		_ed.meta_format.add_item("Enquête", 2)
		_ed.meta_format.set_item_metadata(2, "investigation")
	var select_idx := 0
	for i in range(_ed.meta_format.item_count):
		if str(_ed.meta_format.get_item_metadata(i)) == previous:
			select_idx = i
			break
	if _ed.meta_format.item_count > 0:
		_ed.meta_format.select(select_idx)

func _apply_entry_context() -> void:
	if _ed.get_tree().has_meta("preselected_scenario_roster"):
		_ed._locked_roster = str(_ed.get_tree().get_meta("preselected_scenario_roster"))
		_ed.get_tree().remove_meta("preselected_scenario_roster")
	if _ed.get_tree().has_meta("preselected_quest_format"):
		_ed._locked_format = str(_ed.get_tree().get_meta("preselected_quest_format"))
		_ed.get_tree().remove_meta("preselected_quest_format")
	_ed._rebuild_format_options_for_context()

func _load_scenario() -> void:
	var scenario_id := GameData.editor_scenario_id
	GameData.editor_scenario_id = ""
	if scenario_id.is_empty():
		var roster = _ed._locked_roster if not _ed._locked_roster.is_empty() else "general"
		var fmt = _ed._locked_format if not _ed._locked_format.is_empty() else "oneshot"
		if roster == "investigation":
			fmt = "investigation"
		_ed._scenario = GameData.create_blank_scenario(roster, fmt)
	else:
		var existing := GameData.get_scenario_by_id(scenario_id)
		if existing.is_empty():
			_ed._scenario = GameData.create_blank_scenario()
		else:
			_ed._scenario = existing.duplicate(true)
	_ed._scenario = QuestNavigation.ensure_graph_positions(_ed._scenario)
	_ed._dirty = false

func _sync_meta_ui() -> void:
	_ed.meta_title.text = str(_ed._scenario.get("title", ""))
	_ed.meta_synopsis.text = str(_ed._scenario.get("synopsis", ""))
	_ed.meta_setting.text = str(_ed._scenario.get("setting", ""))
	_ed.meta_mystery.text = str(_ed._scenario.get("mystery", ""))

	var fmt: String = str(_ed._scenario.get("questFormat", "oneshot"))
	for i in range(_ed.meta_format.item_count):
		if str(_ed.meta_format.get_item_metadata(i)) == fmt:
			_ed.meta_format.select(i)
			break
	if not _ed._locked_format.is_empty():
		_ed.meta_format.disabled = true

	var roster: String = str(_ed._scenario.get("roster", "general"))
	for i in range(_ed.meta_roster.item_count):
		if str(_ed.meta_roster.get_item_metadata(i)) == roster:
			_ed.meta_roster.select(i)
			break
	if not _ed._locked_roster.is_empty():
		_ed.meta_roster.disabled = true

	_ed._update_mode_dropdowns_visibility()
	_ed._refresh_start_scene_options()

func _is_investigation_mode() -> bool:
	return str(_ed._scenario.get("roster", "")) == "investigation" \
		or str(_ed._scenario.get("questFormat", "")) == "investigation"

func _update_mode_dropdowns_visibility() -> void:
	# Mode verrouillé depuis le hub : un seul univers, pas de bascule Aventure ↔ Enquête.
	if not _ed._locked_roster.is_empty() or not _ed._locked_format.is_empty():
		_ed.meta_format.visible = _ed._locked_roster != "investigation" and _ed._locked_format != "investigation" \
			and str(_ed._scenario.get("roster", "")) != "investigation"
		# En aventure verrouillée, le format oneshot/long reste utile ; le roster est fixe.
		_ed.meta_roster.visible = false
		return
	# Enquête libre : un seul menu (roster).
	var is_inv = _ed._is_investigation_mode()
	_ed.meta_format.visible = not is_inv
	_ed.meta_roster.visible = true

func _refresh_start_scene_options() -> void:
	_ed.meta_start_scene.clear()
	var start_id = str(_ed._scenario.get("startSceneId", ""))
	var select_idx := 0
	for i in range(_ed._scenario.get("scenes", []).size()):
		var scene: Dictionary = _ed._scenario["scenes"][i]
		var sid := str(scene.get("id", ""))
		var label := "%s (%s)" % [scene.get("title", sid), sid]
		_ed.meta_start_scene.add_item(label, i)
		_ed.meta_start_scene.set_item_metadata(i, sid)
		if sid == start_id:
			select_idx = i
	if _ed.meta_start_scene.item_count > 0:
		_ed.meta_start_scene.select(select_idx)
	if not _ed.meta_start_scene.item_selected.is_connected(_ed._on_start_scene_selected):
		_ed.meta_start_scene.item_selected.connect(_ed._on_start_scene_selected)

func _on_start_scene_selected(_idx: int) -> void:
	if _ed.meta_start_scene.selected >= 0:
		_ed._scenario["startSceneId"] = str(_ed.meta_start_scene.get_item_metadata(_ed.meta_start_scene.selected))
		_ed._mark_dirty("Scène de départ mise à jour")
		_ed._rebuild_graph()

func _on_meta_changed(_arg = null) -> void:
	_ed._scenario["title"] = _ed.meta_title.text.strip_edges()
	_ed._scenario["synopsis"] = _ed.meta_synopsis.text.strip_edges()
	_ed._scenario["setting"] = _ed.meta_setting.text.strip_edges()
	_ed._scenario["mystery"] = _ed.meta_mystery.text.strip_edges()
	if _ed.meta_roster.selected >= 0:
		_ed._scenario["roster"] = str(_ed.meta_roster.get_item_metadata(_ed.meta_roster.selected))
	var roster = str(_ed._scenario.get("roster", "general"))
	if roster == "investigation":
		_ed._scenario["questFormat"] = "investigation"
	elif _ed.meta_format.visible and _ed.meta_format.selected >= 0:
		var fmt = str(_ed.meta_format.get_item_metadata(_ed.meta_format.selected))
		# Le format « Enquête » bascule tout le scénario en enquête.
		if fmt == "investigation":
			_ed._scenario["roster"] = "investigation"
			_ed._scenario["questFormat"] = "investigation"
		else:
			_ed._scenario["questFormat"] = fmt
	elif str(_ed._scenario.get("questFormat", "")) == "investigation":
		# On quitte l’enquête via le roster : format aventure par défaut.
		_ed._scenario["questFormat"] = "oneshot"
	_ed._update_mode_dropdowns_visibility()
	if _ed.meta_format.visible:
		var shown_fmt = str(_ed._scenario.get("questFormat", "oneshot"))
		for i in range(_ed.meta_format.item_count):
			if str(_ed.meta_format.get_item_metadata(i)) == shown_fmt:
				_ed.meta_format.select(i)
				break
	for i in range(_ed.meta_roster.item_count):
		if str(_ed.meta_roster.get_item_metadata(i)) == str(_ed._scenario.get("roster", "general")):
			_ed.meta_roster.select(i)
			break
	_ed._update_mystery_visibility()
	_ed._dirty = true
	_ed._refresh_graph_health()

func _update_mystery_visibility() -> void:
	var show: bool = _ed._is_investigation_mode()
	_ed.lbl_mystery.visible = show
	_ed.meta_mystery.visible = show

func _update_scenario_header() -> void:
	var title = str(_ed._scenario.get("title", "")).strip_edges()
	if title.is_empty():
		title = "Éditeur de scénario"
	if _ed.get_node("%TopBar").has_method("set_title"):
		_ed.get_node("%TopBar").set_title(title)
	var scenario_id = str(_ed._scenario.get("id", ""))
	_ed.scenario_badge_lbl.text = "Brouillon"
	_ed.scenario_badge_id_lbl.text = scenario_id
	_ed.scenario_badge_id_lbl.visible = not scenario_id.is_empty()
	_ed.scenario_badge_lbl.tooltip_text = "Statut et identifiant du scénario"
