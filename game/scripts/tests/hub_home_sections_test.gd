extends SceneTree

## Hub — vignettes cliquables des onglets Accueil (P1 « hub riche »).
##
## Vérifie que les sections « héros » et « scénarios » se construisent sous les
## boutons d'action, que les cartes sont bien générées (avec un personnage
## raccroci et les scénarios de démo du catalogue), et que les actions
## d'une carte déclenchent bien la navigation attendue.

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var gd = get_root().get_node("GameData")
	var scratch_id := "hub-home-test-char"
	gd.save_character({
		"id": scratch_id, "name": "Hub Test", "roster": "general",
		"race": "Humaine", "class": "Rôdeuse",
	})

	var hub = (load("res://scenes/hub.tscn") as PackedScene).instantiate()
	get_root().add_child(hub)
	await process_frame
	await process_frame

	# --- Onglet Aventures : sections + vignettes -------------------------
	var adv_home: VBoxContainer = _home_root(hub.get_node("%AdvSummaryLabel"))
	var adv_sections: VBoxContainer = null
	if adv_home != null:
		adv_sections = adv_home.get_node_or_null("HomeSections") as VBoxContainer
	_assert("adv_home_sections", adv_sections != null and adv_sections.get_child_count() == 2)
	if adv_sections != null and adv_sections.get_child_count() == 2:
		var hero_flow := _section_flow(adv_sections.get_child(0))
		var scn_flow := _section_flow(adv_sections.get_child(1))
		_assert("adv_hero_card", hero_flow != null and hero_flow.get_child_count() >= 1)
		_assert("adv_scenario_card", scn_flow != null and scn_flow.get_child_count() >= 1)
		_assert("adv_cards_capped",
			(hero_flow == null or hero_flow.get_child_count() <= 6)
			and (scn_flow == null or scn_flow.get_child_count() <= 6))

		# Compact : la carte héros n'a pas d'action « Supprimer ».
		if hero_flow != null and hero_flow.get_child_count() >= 1:
			var card = hero_flow.get_child(0)
			_assert("hero_compact_no_delete",
				not _card_has_action(card, "Supprimer") and _card_has_action(card, "Modifier"))

	# --- Onglet Enquêtes : les deux sections aussi -----------------------
	var inv_home: VBoxContainer = _home_root(hub.get_node("%InvSummaryLabel"))
	var inv_sections: VBoxContainer = null
	if inv_home != null:
		inv_sections = inv_home.get_node_or_null("HomeSections") as VBoxContainer
	_assert("inv_home_sections", inv_sections != null and inv_sections.get_child_count() == 2)

	# --- Navigation : « Modifier » un scénario ouvre l'éditeur ciblé ------
	# (en dernier : la navigation change de scène à la fin de la frame)
	if adv_sections != null and adv_sections.get_child_count() == 2:
		var scn_flow := _section_flow(adv_sections.get_child(1))
		if scn_flow != null and scn_flow.get_child_count() >= 1:
			var scn_card = scn_flow.get_child(0)
			var wanted := str((scn_card._scn if "_scn" in scn_card else {}).get("id", ""))
			if not wanted.is_empty():
				scn_card.edit_pressed.emit(wanted)
				_assert("scenario_edit_opens_editor", gd.editor_scenario_id == wanted)

	gd.delete_character(scratch_id)
	print("hub_home_sections_test:FAIL" if _failed else "hub_home_sections_test:PASS")
	quit(1 if _failed else 0)

## Le VBox d'accueil d'un onglet : `Label → HeroVBox → HeroCard → VBox`.
func _home_root(anchor: Node) -> VBoxContainer:
	if anchor == null:
		return null
	return anchor.get_parent().get_parent().get_parent() as VBoxContainer

## Flux de vignettes d'une section (2ᵉ enfant quand des entrées existent).
func _section_flow(section: Node) -> HFlowContainer:
	if section == null or section.get_child_count() < 2:
		return null
	return section.get_child(1) as HFlowContainer

## Une carte CardBase expose-t-elle une action libellée `label` ?
func _card_has_action(card: Node, label: String) -> bool:
	for child in card.find_children("*", "Button", true, false):
		if str((child as Button).text).contains(label):
			return true
	return false

func _assert(name: String, cond: bool) -> void:
	if not cond:
		_failed = true
		print("hub_home_sections_test:FAIL at ", name)
