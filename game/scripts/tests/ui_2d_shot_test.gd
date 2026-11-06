extends SceneTree

## Captures de référence de la refonte UI 2D (« Atelier »).
## À lancer SANS `--headless` :
##
##   Godot_v4.7.2-stable_win64_console.exe --path game \
##       --user-data-dir .test_userdata_ui \
##       --script res://scripts/tests/ui_2d_shot_test.gd
##
## Produit dans docs/screenshots/ (1600x900, sauf mention) :
##   ui_2d_editor.png             — éditeur 2D, carte illustrée, mode édition
##   ui_2d_editor_calques.png     — panneau Calques
##   ui_2d_editor_biblio.png      — panneau Bibliothèque
##   ui_2d_editor_historique.png  — panneau Historique
##   ui_2d_editor_selection.png   — lieu sélectionné, inspecteur + interaction
##   ui_2d_editor_fond.png        — réglages « Fond de carte (IA) »
##   ui_2d_prompt.png             — dialogue d'aide au prompt IA
##   ui_2d_preview.png            — mode aperçu (sans chrome d'édition)
##   ui_2d_editor_1024.png        — éditeur en fenêtre logique 1024x700
##   ui_2d_prompt_1024.png        — dialogue prompt IA en 1024x700
##   ui_2d_session.png            — session MJ, carte illustrée
##   ui_2d_objet.png              — fiche objet d'interaction
##   ui_2d_session_1280.png       — session en 1280x720
##   ui_2d_regression_menu.png    — non-régression : menu principal
##   ui_2d_regression_hub.png     — non-régression : hub

const OUT_DOCS := "res://../docs/screenshots"
const MAP_ID := "demo-valbois-illustre"
const OBJECT_IMAGE := "res://data/props/furniture/coffre_fer.png"
const LOGICAL_SIZE := Vector2i(1600, 900)
const SMALL_SIZE := Vector2i(1024, 700)

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	_apply_logical_size(LOGICAL_SIZE)
	var gd = get_root().get_node("GameData")
	var md = get_root().get_node("MapData")
	gd.reload_builtin_scenarios()
	_assert("map_present", not md.get_by_id(MAP_ID).is_empty())

	await _shot_editor(md)
	await _shot_editor_small(md)
	await _shot_session(gd)
	await _shot_regressions()
	_finish()

func _apply_logical_size(target: Vector2i) -> void:
	var root := get_root()
	root.content_scale_size = target
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_size(target)

func _assert(label: String, ok: bool) -> void:
	print(("OK " if ok else "FAIL ") + label)
	if not ok:
		_failed = true

func _finish() -> void:
	if _failed:
		print("ui_2d_shot_test:FAIL")
		quit(1)
	else:
		print("ui_2d_shot_test:PASS")
		quit(0)

# ---------------------------------------------------------------------------
# 1. Éditeur 2D — édition, sélection, fond IA, prompt IA, aperçu, 1024 px
# ---------------------------------------------------------------------------

func _shot_editor(md) -> void:
	md.preview_map_id = MAP_ID
	md.editor_mode = "edit"
	change_scene_to_file("res://scenes/map_viewer.tscn")
	for _i in range(100):
		await process_frame
	var viewer: Node = current_scene
	_assert("editor_scene_loaded", viewer != null)
	if viewer == null:
		return
	var editor = viewer.get("_simple_editor")
	_assert("editor_simple_loaded", editor != null and editor.visible)
	if editor == null:
		return
	# Outils : les icônes Lucide doivent être posées sur les boutons.
	var tools: Dictionary = editor.get("_tool_buttons")
	var with_icons := 0
	for id in tools:
		var btn = tools[id]
		if btn is Button and (btn as Button).icon != null:
			with_icons += 1
	_assert("editor_tools_icons", with_icons >= maxi(3, tools.size() - 2))
	print("editor_tools=", tools.size(), " with_icons=", with_icons)
	_shot("ui_2d_editor", LOGICAL_SIZE)

	# Onglets du dock : Calques, Biblio, Historique (contrôle visuel des panneaux).
	var tabs = editor.get("_right_tabs")
	if tabs != null:
		var tab_names := ["_calques", "_biblio", "_historique"]
		var tab_index := [1, 3, 4]
		for i in range(tab_index.size()):
			tabs.current_tab = int(tab_index[i])
			for _i in range(12):
				await process_frame
			_shot("ui_2d_editor" + str(tab_names[i]), LOGICAL_SIZE)
		tabs.current_tab = 0
		for _i in range(8):
			await process_frame

	# Sélection d'un lieu interactif → inspecteur.
	var doc = editor.get("doc")
	if doc != null and doc.has_method("select_only"):
		doc.call("select_only", "area-forge")
		editor.call("_refresh_panels")
		if tabs != null:
			tabs.current_tab = 0
		for _i in range(14):
			await process_frame
		_shot("ui_2d_editor_selection", LOGICAL_SIZE)
		# Réglages « Fond de carte (IA) ».
		if editor.has_method("open_settings_section"):
			editor.call("open_settings_section", "background")
		for _i in range(12):
			await process_frame
		_shot("ui_2d_editor_fond", LOGICAL_SIZE)
		# Dialogue d'aide au prompt IA.
		var settings = editor.get("_settings")
		if settings != null and settings.has_method("open_prompt_dialog"):
			settings.call("open_prompt_dialog")
			for _i in range(16):
				await process_frame
			_shot("ui_2d_prompt", LOGICAL_SIZE)
			var dialog = settings.get("_prompt_dialog")
			if dialog != null and dialog is Window:
				(dialog as Window).hide()
			for _i in range(6):
				await process_frame

	# Mode aperçu : passe par le vrai bouton pour que l'état éditeur/aperçu soit
	# appliqué par le code (le simple changement de MapData.editor_mode ne suffit
	# pas une fois la scène chargée).
	var btn_preview: Button = viewer.get_node_or_null("%BtnPreview") as Button
	if btn_preview != null:
		btn_preview.pressed.emit()
		for _i in range(40):
			await process_frame
		_shot("ui_2d_preview", LOGICAL_SIZE)

func _shot_editor_small(md) -> void:
	md.preview_map_id = MAP_ID
	md.editor_mode = "edit"
	_apply_logical_size(SMALL_SIZE)
	for _i in range(30):
		await process_frame
	change_scene_to_file("res://scenes/map_viewer.tscn")
	for _i in range(100):
		await process_frame
	_shot("ui_2d_editor_1024", SMALL_SIZE)
	# Dialogue prompt IA en 1024 : doit tenir dans l'écran.
	var small_viewer: Node = current_scene
	var small_editor = small_viewer.get("_simple_editor") if small_viewer != null else null
	var small_settings = small_editor.get("_settings") if small_editor != null else null
	if small_settings != null and small_settings.has_method("open_prompt_dialog"):
		small_settings.call("open_prompt_dialog")
		for _i in range(16):
			await process_frame
		_shot("ui_2d_prompt_1024", SMALL_SIZE)
		var small_dialog = small_settings.get("_prompt_dialog")
		if small_dialog != null and small_dialog is Window:
			(small_dialog as Window).hide()
		for _i in range(6):
			await process_frame
	_apply_logical_size(LOGICAL_SIZE)
	for _i in range(10):
		await process_frame

# ---------------------------------------------------------------------------
# 2. Session MJ — panneau carte illustrée + fiche objet
# ---------------------------------------------------------------------------

func _shot_session(gd) -> void:
	var mm = get_root().get_node("MultiplayerManager")
	var party: Array = [
		{"id": "h1", "name": "Aria", "race": "Elfe", "class": "Rôdeuse", "hp": 12, "ac": 14,
			"isPlayer": true, "isHuman": true, "clientId": "j1"},
		{"id": "h2", "name": "Thorin", "race": "Nain", "class": "Guerrier", "hp": 14, "ac": 16,
			"isPlayer": true, "isHuman": true, "clientId": "j2"},
	]
	gd.create_new_game("demo-valbois", "multi", "human", "oneshot", party, [MAP_ID])
	gd.active_game["mapIds"] = [MAP_ID]
	gd.active_game["currentMapId"] = MAP_ID
	gd.active_game["mapNavigation"] = {
		"view": "local", "worldMapId": null, "localMapId": MAP_ID, "worldCell": null,
	}
	mm.player_role = "gm"
	mm.player_name = "MJ"
	mm.is_gm = true

	change_scene_to_file("res://scenes/session/session.tscn")
	for _i in range(130):
		await process_frame
	var shell: Node = current_scene
	_assert("session_scene_loaded", shell != null)
	if shell != null and shell.has_method("describe"):
		var map_info: Dictionary = shell.describe().get("map", {})
		_assert("session_simple", str(map_info.get("mode", "")) == "simple")
	_shot("ui_2d_session", LOGICAL_SIZE)

	if shell != null and shell.has_method("ui_open_object_card"):
		shell.call("ui_open_object_card", {
			"label": "Coffre de commande",
			"text": "Un coffre de fer martelé : à l'intérieur, une commande gravée d'un sceau de la Capitale.",
			"image": OBJECT_IMAGE,
		})
		for _i in range(20):
			await process_frame
		_shot("ui_2d_objet", LOGICAL_SIZE)
		if shell.has_method("ui_close_object_card"):
			shell.call("ui_close_object_card")
			for _i in range(8):
				await process_frame

	# Contrôle de densité en 1280x720.
	_apply_logical_size(Vector2i(1280, 720))
	for _i in range(24):
		await process_frame
	_shot("ui_2d_session_1280", Vector2i(1280, 720))
	_apply_logical_size(LOGICAL_SIZE)
	for _i in range(10):
		await process_frame

# ---------------------------------------------------------------------------
# 3. Non-régression visuelle (thème global) — menu et hub
# ---------------------------------------------------------------------------

func _shot_regressions() -> void:
	change_scene_to_file("res://scenes/main_menu.tscn")
	for _i in range(70):
		await process_frame
	_shot("ui_2d_regression_menu", LOGICAL_SIZE)

	change_scene_to_file("res://scenes/hub.tscn")
	for _i in range(70):
		await process_frame
	_shot("ui_2d_regression_hub", LOGICAL_SIZE)

# ---------------------------------------------------------------------------

func _shot(name: String, target: Vector2i) -> void:
	if DisplayServer.get_name() == "headless":
		print("skip_shot_headless=", name)
		return
	var tex: Texture2D = get_root().get_texture()
	var img: Image = tex.get_image() if tex != null else null
	if img == null:
		_assert("shot_%s" % name, false)
		return
	if target.x > 0 and target.y > 0 and (img.get_width() != target.x or img.get_height() != target.y):
		img.resize(target.x, target.y, Image.INTERPOLATE_LANCZOS)
	var docs := ProjectSettings.globalize_path(OUT_DOCS)
	DirAccess.make_dir_recursive_absolute(docs)
	var path := "%s/%s.png" % [docs, name]
	var err := img.save_png(path)
	print("screenshot=", path, " size=", img.get_width(), "x", img.get_height(), " err=", err)
	_assert("shot_%s" % name, err == OK)
