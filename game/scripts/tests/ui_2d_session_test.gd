extends SceneTree

## Refonte UI 2D du panneau carte de session (round 8, task-7).
##
## Lancement :
##   Godot_v4.7.2-stable_win64_console.exe --headless --path game \
##       --user-data-dir .test_userdata_ui \
##       --script res://scripts/tests/ui_2d_session_test.gd
##
## Couverture :
##   - panneau carte monté en 1200×800 : entête (titre + pastilles d'état),
##     navigateur (pilules), stage (cadre StagePanel + pill d'info + zoom
##     flottant), barre d'outils (icônes Lucide, hairlines, hint en pastille) ;
##   - non-régression de l'API : `describe()` et toutes ses clés historiques,
##     `%MapStage`/`%MapToolbar`/`%MapNavigator`, outils/signaux, zoom, mode ;
##   - fiche objet (parchemin) : open/close/is_open/closed, image, Échap ;
##   - bulles parchemin : enqueue/clear, compteur, pointe ;
##   - chrome sans emoji ; entête masquée en immersif ; état vide.

const WORKSPACE_PATH := "res://scenes/session/panels/map_workspace.tscn"
const CARD_PATH := "res://scenes/session/panels/map_object_card.tscn"
const BUBBLE_PATH := "res://scripts/session/panels/speech_bubble_overlay.gd"

const MAP_A := "demo-valbois-illustre"
const MAP_B := "demo-village-simple"
const OBJ_IMAGE := "res://data/props/furniture/coffre_fer.png"

## Clés de `describe()` que les autres tests/panneaux consomment déjà.
const REQUIRED_DESCRIBE_KEYS := [
	"map_id", "mode", "is_gm", "tool", "pending_nav", "scale", "stage_size",
	"chrome_visible", "speech_bubbles", "fog_active", "visible_tokens",
	"visible_effects", "visible_zones", "explored_cells", "los_active",
	"simple_overlay", "last_interaction", "object_card_open",
]

var _failed := false
var _checks := 0

func _init() -> void:
	call_deferred("_run")
	call_deferred("_arm_watchdog")

func _arm_watchdog() -> void:
	create_timer(120.0).timeout.connect(func():
		print("[UI 2D SESSION] FAIL — délai dépassé")
		quit(1))

func _run() -> void:
	await process_frame
	var gd = get_root().get_node("GameData")
	var md = get_root().get_node("MapData")
	gd.reload_builtin_scenarios()
	_assert("map_a_present", not md.get_by_id(MAP_A).is_empty())
	_assert("map_b_present", not md.get_by_id(MAP_B).is_empty())

	var mm = get_root().get_node("MultiplayerManager")
	mm.player_role = "gm"
	mm.player_name = "MJ"
	mm.is_gm = true
	_bind_game(gd)

	var host := Control.new()
	host.size = Vector2(1200, 800)
	get_root().add_child(host)
	var workspace: Control = load(WORKSPACE_PATH).instantiate()
	host.add_child(workspace)
	await process_frame
	await process_frame
	workspace.refresh()
	for _i in range(8):
		await process_frame

	# --- 1. Structure conservée (noms de nœuds et types) ----------------------
	_assert("node_map_stage", workspace.get_node_or_null("%MapStage") is PanelContainer)
	_assert("node_map_toolbar", workspace.get_node_or_null("%MapToolbar") is PanelContainer)
	_assert("node_map_navigator", workspace.get_node_or_null("%MapNavigator") is PanelContainer)
	_assert("node_map_header", workspace.get_node_or_null("%MapHeader") is HBoxContainer)
	_assert("node_map_title", workspace.get_node_or_null("%LblMapTitle") is Label)
	_assert("node_badges", workspace.get_node_or_null("%BadgeRow") is HBoxContainer)
	var toolbar_node: Control = workspace.get_node("%MapToolbar")
	_assert("node_tool_row", toolbar_node.get_node_or_null("%ToolRow") is HFlowContainer)
	_assert("node_hint", toolbar_node.get_node_or_null("%LblHint") is Label)
	_assert("node_empty_state", workspace.get_node_or_null("%EmptyState") is PanelContainer)
	_assert("node_btn_empty_hub", workspace.get_node_or_null("%BtnEmptyHub") is Button)

	# --- 2. describe() : clés historiques intactes + clés UI ------------------
	var report: Dictionary = workspace.describe()
	var missing: Array = []
	for key in REQUIRED_DESCRIBE_KEYS:
		if not report.has(key):
			missing.append(key)
	_assert("describe_keys", missing.is_empty())
	if not missing.is_empty():
		print("describe_missing=", missing)
	_assert("describe_mode_simple", not MapMode.is_complex(str(report.get("mode", ""))))
	_assert("describe_map_id", str(report.get("map_id", "")) == MAP_A)
	_assert("describe_is_gm", bool(report.get("is_gm", false)))
	_assert("describe_tool", str(report.get("tool", "")) == SessionToolRegistry.SELECT)

	# --- 3. Entête : titre + pastilles d'état ---------------------------------
	_assert("header_visible", bool(report.get("header_visible", false)))
	_assert("header_title", str(report.get("header_title", "")).contains("Valbois"))
	var badges: Array = report.get("badges", [])
	_assert("header_badge_illustrated", badges.has("Illustré"))
	_assert("header_no_player_badge_gm", not badges.has("Vue joueur"))
	workspace.set_player_preview(true)
	for _i in range(4):
		await process_frame
	var preview_report: Dictionary = workspace.describe()
	_assert("header_badge_player_preview", (preview_report.get("badges", []) as Array).has("Vue joueur"))
	_assert("preview_header_still_visible", bool(preview_report.get("header_visible", false)))
	workspace.set_player_preview(false)
	for _i in range(4):
		await process_frame

	# --- 4. Navigator : pilules avec icône carte ------------------------------
	var navigator: Control = workspace.get_node("%MapNavigator")
	var tab_row: Control = navigator.get_node("%TabRow")
	var tab_buttons: Array = []
	for child in tab_row.get_children():
		if child is Button:
			tab_buttons.append(child)
	_assert("navigator_tabs_present", tab_buttons.size() >= 2)
	var tabs_with_icon := 0
	for btn in tab_buttons:
		if (btn as Button).icon != null:
			tabs_with_icon += 1
	_assert("navigator_tabs_icons", tabs_with_icon == tab_buttons.size())
	_assert("navigator_zoom_icons",
		(navigator.get_node("%BtnZoomIn") as Button).icon != null
		and (navigator.get_node("%BtnZoomOut") as Button).icon != null
		and (navigator.get_node("%BtnFit") as Button).icon != null)
	_assert("navigator_crumb_caption", navigator.get_node("%LblCrumb") is Label)
	_assert("navigator_scale_pill", str(navigator.get_node("%LblScale").text) != "")

	# --- 5. Stage : cadre, pill d'info et zoom flottant -----------------------
	var stage: Control = workspace.get_node("%MapStage")
	_assert("stage_theme_variation", stage.theme_type_variation == &"StagePanel")
	var stage_info: Dictionary = stage.get_stage_info()
	_assert("stage_info_title", str(stage_info.get("title", "")).contains("Valbois"))
	_assert("stage_info_mode", str(stage_info.get("mode", "")) == "Illustré")
	_assert("stage_info_scale", str(stage_info.get("scale", "")).contains("%"))
	_assert("stage_chrome_visible", bool(stage_info.get("chrome_visible", false)))
	_assert("stage_zoom_buttons", bool(stage_info.get("zoom_buttons", false)))
	_assert("stage_pill_nodes",
		stage.get_node_or_null("%LblStageTitle") != null
		and stage.get_node_or_null("%LblStageMode") != null
		and stage.get_node_or_null("%LblStageScale") != null)
	var scale_before := str(stage.get_stage_info().get("scale", ""))
	(stage.get_node("%BtnStageZoomIn") as Button).pressed.emit()
	for _i in range(4):
		await process_frame
	_assert("stage_zoom_click_no_crash", str(stage.get_stage_info().get("scale", "")) != "")
	(stage.get_node("%BtnStageFit") as Button).pressed.emit()
	for _i in range(6):
		await process_frame
	_assert("stage_fit_no_crash", not str(stage.get_stage_info().get("scale", "")).is_empty())
	_assert("stage_scale_readable", scale_before != "")

	# --- 6. Toolbar : icônes Lucide, textes historiques, hint en pastille -----
	var toolbar: Control = workspace.get_node("%MapToolbar")
	var tool_row: Control = toolbar.get_node("%ToolRow")
	var tool_report: Dictionary = toolbar.describe()
	var texts: Array = tool_report.get("buttons", [])
	_assert("toolbar_buttons", int(tool_report.get("button_count", 0)) >= 8)
	_assert("toolbar_icons", int(tool_report.get("icon_count", 0)) == int(tool_report.get("button_count", -1)))
	_assert("toolbar_measure_label", texts.has("Mes"))
	_assert("toolbar_fog_label", texts.has("Voile+"))
	_assert("toolbar_zone_label", texts.has("Zone"))
	_assert("toolbar_effect_label", texts.has("Feu"))
	_assert("toolbar_trigger_label", texts.has("▶"))
	_assert("toolbar_hint_pill", tool_row.get_parent().get_node_or_null("HintPill") != null)
	_assert("toolbar_separator", _has_separator(tool_row))
	_assert("toolbar_no_emoji", not _has_emoji(texts))
	# Un outil se sélectionne comme avant (même signal, même état).
	var effect_btn := _find_button_text(tool_row, "Feu")
	_assert("toolbar_effect_button", effect_btn != null)
	if effect_btn != null:
		effect_btn.pressed.emit()
		for _i in range(4):
			await process_frame
		_assert("toolbar_effect_selected", str(workspace.describe().get("tool", "")) == SessionToolRegistry.EFFECT)
		workspace.ui_select_select_tool()
		for _i in range(3):
			await process_frame

	# --- 7. Chrome sans emoji (entête, pilules, hint, onglets) ----------------
	var fresh_tab_texts: Array = []
	for child in navigator.get_node("%TabRow").get_children():
		if child is Button:
			fresh_tab_texts.append((child as Button).text)
	var chrome_texts: Array = [str(report.get("header_title", "")), str(toolbar.describe().get("hint", ""))]
	chrome_texts.append_array(badges)
	chrome_texts.append_array(fresh_tab_texts)
	_assert("chrome_no_emoji", not _has_emoji(chrome_texts))

	# --- 8. Fiche objet : carte parchemin CENTRÉE et bornée -------------------
	var card_host := Control.new()
	card_host.size = Vector2(1600, 900)
	get_root().add_child(card_host)
	var card: Control = load(CARD_PATH).instantiate()
	card_host.add_child(card)
	await process_frame
	await process_frame
	_assert("card_closed_at_start", not bool(card.is_open()))
	var closed_count := [0]
	card.closed.connect(func(): closed_count[0] += 1)
	_assert("card_nodes",
		card.get_node_or_null("%LblTitle") is Label
		and card.get_node_or_null("%Art") is TextureRect
		and card.get_node_or_null("%LblBody") is RichTextLabel
		and card.get_node_or_null("%BtnFooterClose") is Button)
	_assert("card_dim", card.get_node_or_null("%Dim") is ColorRect)
	card.open({
		"label": "Coffre de commande",
		"text": "Un coffre de fer martelé : à l'intérieur, une commande gravée d'un sceau.",
		"image": OBJ_IMAGE,
	})
	for _i in range(3):
		await process_frame
	var card_report: Dictionary = card.describe()
	print("card_probe_1600x900=", card_report)
	_assert("card_open", bool(card_report.get("open", false)))
	_assert("card_title", str(card_report.get("label", "")) == "Coffre de commande")
	_assert("card_image", bool(card_report.get("has_image", false)))
	_assert("card_z_above_hud", card.z_index > 70)
	# 1600×900 : panneau ≤ 880×640, marges ≥ 60, image ≤ ~300, description bornée.
	var card_size: Vector2 = card_report.get("card_size", Vector2.ZERO)
	_assert("card_size_1600", card_size.x <= 880.0 and card_size.y <= 640.0)
	_assert("card_margins_1600",
		(1600.0 - card_size.x) * 0.5 >= 60.0 and (900.0 - card_size.y) * 0.5 >= 60.0)
	_assert("card_image_capped_1600", float(card_report.get("image_height", 0.0)) <= 305.0)
	var body_h := float(card_report.get("body_height", 0.0))
	_assert("card_body_bounded_1600", body_h >= 64.0 and body_h <= 125.0)
	# 1024×700 : panneau ≤ 860×600, marges ≥ 30, pas de débordement.
	card_host.size = Vector2(1024, 700)
	for _i in range(4):
		await process_frame
	var small_card: Dictionary = card.describe()
	var small_size: Vector2 = small_card.get("card_size", Vector2.ZERO)
	_assert("card_size_1024", small_size.x <= 860.0 and small_size.y <= 600.0)
	_assert("card_margins_1024",
		(1024.0 - small_size.x) * 0.5 >= 30.0 and (700.0 - small_size.y) * 0.5 >= 30.0)
	_assert("card_inside_window_1024", small_size.x <= 1024.0 and small_size.y <= 700.0)
	_assert("card_body_visible_1024", float(small_card.get("body_height", 0.0)) >= 64.0)
	_assert("card_image_capped_1024", float(small_card.get("image_height", 0.0)) <= 300.0)
	card.get_node("%BtnFooterClose").pressed.emit()
	_assert("card_close_button", not bool(card.is_open()) and closed_count[0] == 1)
	card.open({ "label": "Sans image", "text": "", "image": "" })
	await process_frame
	_assert("card_placeholder", not bool(card.describe().get("has_image", true)))
	var esc := InputEventKey.new()
	esc.pressed = true
	esc.keycode = KEY_ESCAPE
	card.call("_unhandled_input", esc)
	_assert("card_escape", not bool(card.is_open()) and closed_count[0] == 2)
	card.queue_free()
	card_host.queue_free()
	await process_frame

	# --- 9. Bulles parchemin : API et pointe ----------------------------------
	var bubble_host := Control.new()
	bubble_host.size = Vector2(800, 600)
	get_root().add_child(bubble_host)
	var bubbles: Control = load(BUBBLE_PATH).new()
	bubble_host.add_child(bubbles)
	bubbles.set_projector(func(_grid: Vector2) -> Vector2: return Vector2(300, 200))
	await process_frame
	bubbles.enqueue("Aria", "Je barre le passage.", Vector2(2, 2))
	for _i in range(3):
		await process_frame
	_assert("bubble_visible", int(bubbles.visible_count()) == 1)
	_assert("bubble_empty_queue", int(bubbles.queued_count()) == 0)
	_assert("bubble_tail_node", _find_node_named(bubbles, "Tail") != null)
	bubbles.enqueue("Thorin", "Reste derrière moi.", Vector2(4, 3))
	for _i in range(2):
		await process_frame
	_assert("bubble_max_visible", int(bubbles.visible_count()) == 2)
	bubbles.clear()
	await process_frame
	_assert("bubble_clear", int(bubbles.visible_count()) == 0)
	bubble_host.queue_free()
	await process_frame

	# --- 10. Immersif : entête masquée, stage plein ---------------------------
	workspace.set_immersive(true)
	for _i in range(6):
		await process_frame
	var immersive_report: Dictionary = workspace.describe()
	_assert("immersive_header_hidden", not bool(immersive_report.get("header_visible", true)))
	_assert("immersive_navigator_hidden", not bool((immersive_report.get("chrome_visible", true))))
	workspace.set_immersive(false)
	for _i in range(6):
		await process_frame
	_assert("immersive_restored", bool(workspace.describe().get("header_visible", false)))

	# --- 11. État vide --------------------------------------------------------
	gd.active_game["mapIds"] = []
	workspace.refresh()
	for _i in range(4):
		await process_frame
	var empty_report: Dictionary = workspace.describe()
	_assert("empty_state_visible", bool(workspace.get_node("%EmptyState").visible))
	_assert("empty_header_hidden", not bool(empty_report.get("header_visible", true)))
	_bind_game(gd)
	workspace.refresh()
	for _i in range(4):
		await process_frame
	_assert("empty_restored", bool(workspace.describe().get("header_visible", false)))

	# --- 12. Géométrie en 1024×700 : chrome contenue, aucune pill coupée ------
	host.size = Vector2(1024, 700)
	for _i in range(10):
		await process_frame
	var ws_rect: Rect2 = workspace.get_global_rect()
	var stage_rect: Rect2 = stage.get_global_rect()
	_assert("small_workspace_fits", ws_rect.size.x <= 1024.5 and ws_rect.size.y <= 700.5)
	_assert("small_stage_usable", stage_rect.size.x >= 400.0 and stage_rect.size.y >= 260.0)
	var zoom_rect: Rect2 = (stage.get_node("%BtnStageFit") as Control).get_global_rect()
	_assert("small_zoom_inside_stage", stage_rect.encloses(zoom_rect))
	var pill_rect: Rect2 = (stage.get_node("%LblStageTitle") as Control).get_global_rect()
	_assert("small_info_inside_stage", stage_rect.encloses(pill_rect))
	var toolbar_rect: Rect2 = toolbar.get_global_rect()
	_assert("small_toolbar_fits", ws_rect.encloses(toolbar_rect))
	_assert("small_toolbar_wraps", int(tool_row.size.y) >= 34)
	var header_rect: Rect2 = workspace.get_node("%MapHeader").get_global_rect()
	_assert("small_header_inside", ws_rect.encloses(header_rect))
	_assert("small_stage_after_resize", str(stage.get_stage_info().get("scale", "")).contains("%"))

	workspace.queue_free()
	host.queue_free()
	await process_frame

	# --- 13. Session complète : dock groupe (2 cartes visibles) + toolbar ------
	for size in [Vector2i(1600, 900), Vector2i(1280, 720), Vector2i(1024, 700)]:
		_bind_game(gd)
		var probe := await _probe_session(size)
		var tag := "%dx%d" % [size.x, size.y]
		print("session_probe_", tag, "=", probe)
		_assert("party_cards_compact_%s" % tag,
			float(probe.get("card_height", 0.0)) >= 58.0 and float(probe.get("card_height", 999.0)) <= 76.0)
		_assert("party_two_visible_%s" % tag, int(probe.get("fully_visible", 0)) >= 2)
		_assert("party_scroll_height_%s" % tag, float(probe.get("scroll_height", 0.0)) >= 120.0)
		_assert("toolbar_rows_%s" % tag, int(probe.get("toolbar_rows", 0)) >= 1)
		# Entête : titre complet en infobulle + ellipse (pas de coupe nette).
		_assert("header_title_tooltip_%s" % tag,
			str(probe.get("header_tooltip", "")) == str(probe.get("header_text", ""))
			and str(probe.get("header_text", "")).contains("Valbois"))
		_assert("header_title_ellipsis_%s" % tag, int(probe.get("header_overrun", -1)) == TextServer.OVERRUN_TRIM_ELLIPSIS)
		_assert("header_title_no_overflow_%s" % tag,
			float(probe.get("header_title_width", 0.0)) <= float(probe.get("header_avail_width", 0.0)) + 1.0)
		if size.x == 1600:
			_assert("toolbar_no_orphan_1600x900", int(probe.get("toolbar_last_row_count", 0)) >= 3)
	# Groupe de 4 membres : la zone défilante garde 2 cartes lisibles + scroll.
	_bind_four_game(gd)
	var four := await _probe_session(Vector2i(1280, 720))
	_assert("party_four_count", int(four.get("party_count", 0)) == 4)
	_assert("party_four_two_visible", int(four.get("fully_visible", 0)) >= 2)
	_assert("party_four_scrollable", float(four.get("list_height", 0.0)) > float(four.get("scroll_height", 0.0)))
	_finish()

# ---------------------------------------------------------------------------
# Infrastructure
# ---------------------------------------------------------------------------

func _assert(label: String, ok: bool) -> void:
	_checks += 1
	print(("OK " if ok else "FAIL ") + label)
	if not ok:
		_failed = true

func _finish() -> void:
	if _failed:
		print("ui_2d_session_test:FAIL (%d checks)" % _checks)
		quit(1)
	else:
		print("ui_2d_session_test:PASS (%d checks)" % _checks)
		quit(0)

## Monte une vraie session dans un SubViewport de la taille demandée et mesure
## la liste du groupe + la rangée d'outils (QA visuelle headless).
func _probe_session(sz: Vector2i) -> Dictionary:
	var host_vp := SubViewport.new()
	host_vp.size = sz
	host_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(host_vp)
	var shell: Node = load("res://scenes/session/session.tscn").instantiate()
	host_vp.add_child(shell)
	if shell is Control:
		(shell as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for _i in range(45):
		await process_frame
	var out: Dictionary = {}
	var party = shell.get_panel("party") if shell.has_method("get_panel") else null
	if party != null and party.has_method("describe"):
		var party_report: Dictionary = party.describe()
		out["card_height"] = float(party_report.get("card_height", 0.0))
		out["fully_visible"] = int(party_report.get("fully_visible", 0))
		out["scroll_height"] = float(party_report.get("scroll_height", 0.0))
		out["party_count"] = int(party_report.get("count", 0))
		out["list_height"] = float(party_report.get("list_height", 0.0))
	var map_panel = shell.get_panel("map") if shell.has_method("get_panel") else null
	if map_panel != null:
		var title_label: Label = map_panel.get_node_or_null("%LblMapTitle")
		if title_label != null:
			out["header_text"] = title_label.text
			out["header_tooltip"] = title_label.tooltip_text
			out["header_title_width"] = title_label.size.x
			out["header_avail_width"] = title_label.get_parent().size.x
			out["header_overrun"] = title_label.text_overrun_behavior
		var toolbar: Control = map_panel.get_node_or_null("%MapToolbar")
		if toolbar != null:
			var rows := _toolbar_rows(toolbar.get_node("%ToolRow"))
			out["toolbar_rows"] = rows.get("rows", 0)
			out["toolbar_last_row_count"] = rows.get("last_row_count", 0)
	host_vp.queue_free()
	for _i in range(3):
		await process_frame
	return out

## Compte les lignes de la rangée d'outils (HFlowContainer) et le nombre de
## boutons de la dernière ligne — détecte un bouton orphelin.
func _toolbar_rows(row: Node) -> Dictionary:
	var ys: Array = []
	for child in row.get_children():
		if child is Button:
			ys.append(int(round((child as Control).position.y)))
	var rows: Dictionary = {}
	for y in ys:
		rows[y] = int(rows.get(y, 0)) + 1
	if rows.is_empty():
		return { "rows": 0, "last_row_count": 0 }
	var keys := rows.keys()
	keys.sort()
	return { "rows": keys.size(), "last_row_count": int(rows[keys[keys.size() - 1]]) }

func _bind_game(gd) -> void:
	gd.active_game = {
		"id": "test-ui-2d-session", "status": "playing", "scenarioId": "demo-valbois",
		"mapIds": [MAP_A, MAP_B], "gmType": "human", "questFormat": "oneshot",
		"party": [
			{"id": "h1", "name": "Aria", "hp": 12, "ac": 14, "isPlayer": true, "isHuman": true},
			{"id": "h2", "name": "Thorin", "hp": 14, "ac": 16, "isPlayer": true, "isHuman": true},
		],
		"log": [],
		"mapPlayState": {}, "mapNavigation": {"view": "world", "worldMapId": null, "localMapId": null, "worldCell": null},
		"mapModeOverrides": {},
	}
	gd.ensure_map_play_state()

## Partie de test avec un groupe de 4 membres (dock défilant).
func _bind_four_game(gd) -> void:
	_bind_game(gd)
	gd.active_game["party"] = [
		{"id": "h1", "name": "Aria", "hp": 12, "ac": 14, "isPlayer": true, "isHuman": true},
		{"id": "h2", "name": "Thorin", "hp": 14, "ac": 16, "isPlayer": true, "isHuman": true},
		{"id": "h3", "name": "Kael", "hp": 11, "ac": 13, "isPlayer": true, "isHuman": true},
		{"id": "h4", "name": "Myrrha", "hp": 10, "ac": 12, "isPlayer": false, "isBot": true},
	]

func _find_button_text(row: Node, text: String) -> Button:
	for child in row.get_children():
		if child is Button and str((child as Button).text) == text:
			return child as Button
	return null

func _has_separator(row: Node) -> bool:
	for child in row.get_children():
		if child is ColorRect and (child as ColorRect).size.x <= 2.0:
			return true
	return false

func _find_node_named(root: Node, node_name: String) -> Node:
	if root.name == node_name:
		return root
	for child in root.get_children():
		var found := _find_node_named(child, node_name)
		if found != null:
			return found
	return null

## Détecte les emoji de la chrome (hors symboles typographiques < U+2600).
func _has_emoji(texts: Array) -> bool:
	for text_variant in texts:
		for char_index in range(str(text_variant).length()):
			var code := str(text_variant).unicode_at(char_index)
			if code >= 0x2600 and code <= 0x1FAFF:
				return true
	return false
