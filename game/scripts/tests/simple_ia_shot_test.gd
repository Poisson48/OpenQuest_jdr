extends SceneTree

## Captures de référence de la carte 2D ILLUSTRÉE (fond généré par IA + zones
## interactives). À lancer SANS `--headless` pour produire les PNG :
##
##   Godot_v4.7.2-stable_win64_console.exe --path game \
##       --user-data-dir .test_userdata \
##       --script res://scripts/tests/simple_ia_shot_test.gd
##
## Produit dans docs/screenshots/ :
##   carte_2d_ia_render.png    — rendu brut du fond IA (InteractiveMap, 960x600)
##   carte_2d_ia_zones.png     — lieux interactifs visibles (éditeur)
##   carte_2d_ia_session.png   — session MJ sur la carte illustrée
##   carte_2d_ia_objet.png     — fiche objet ouverte par une interaction
##   carte_2d_ia_editeur.png   — éditeur 2D : réglages « Fond de carte (IA) »
##   carte_2d_ia_editeur_inspecteur.png — section « Interaction » d'un lieu
##
## En `--headless` les captures sont sautées mais les vérifications de données
## et de scène restent exécutées : le script sort 0 si tout est OK.

const OUT_DOCS := "res://../docs/screenshots"
const MAP_ID := "demo-valbois-illustre"
const RENDER_SIZE := Vector2i(960, 600)
const OBJECT_IMAGE := "res://data/props/furniture/coffre_fer.png"

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var gd = get_root().get_node("GameData")
	var md = get_root().get_node("MapData")
	gd.reload_builtin_scenarios()
	var map: Dictionary = md.get_by_id(MAP_ID)
	_assert("map_present_%s" % MAP_ID, not map.is_empty())
	if map.is_empty():
		_finish()
		return
	_assert("map_illustrated", bool(md.is_illustrated_simple(map)))
	_assert("map_simple", str(map.get("renderMode", "simple")) == "simple")
	_assert("map_background_present", not str(map.get("backgroundImage", "")).is_empty())
	var areas: Array = map.get("areas", [])
	_assert("map_areas", areas.size() >= 6)
	var interactive := 0
	var has_nav := false
	for area_variant in areas:
		var area: Dictionary = area_variant
		if bool(md.area_interaction_active(area)):
			interactive += 1
		if not str(area.get("targetMapId", "")).is_empty():
			has_nav = true
	_assert("map_areas_interactive", interactive >= 5)
	_assert("map_area_navigation", has_nav)

	await _shot_render(map, "_render", false)
	await _shot_render(map, "_zones", true)
	await _shot_session(gd)
	await _shot_editor(md)
	_finish()

func _assert(label: String, ok: bool) -> void:
	print(("OK " if ok else "FAIL ") + label)
	if not ok:
		_failed = true

func _finish() -> void:
	if _failed:
		print("simple_ia_shot_test:FAIL")
		quit(1)
	else:
		print("simple_ia_shot_test:PASS")
		quit(0)

# ---------------------------------------------------------------------------
# 1. Rendu brut — fond IA seul, puis lieux interactifs visibles
# ---------------------------------------------------------------------------

func _shot_render(map: Dictionary, suffix: String, show_areas: bool) -> void:
	var host := SubViewport.new()
	host.size = RENDER_SIZE
	host.transparent_bg = false
	host.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(host)

	var imap: Control = load("res://scripts/maps/simple_map_renderer.gd").new()
	host.add_child(imap)
	imap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var explored: Array = []
	var w: int = int(map.get("width", 0))
	var h: int = int(map.get("height", 0))
	for y in range(h):
		for x in range(w):
			explored.append("%d,%d" % [x, y])
	imap.configure(map, [], [], explored, "oneshot", false, {}, [], [], [], [], [], [])
	imap.suppress_navigation = true
	imap.always_show_areas = show_areas
	for _i in range(10):
		await process_frame
	_assert("render_illustrated_%s" % suffix, bool(imap.is_illustrated_active()))
	print("render_draw_count=", int(imap.get_draw_count()), " map=", w, "x", h)
	_shot("carte_2d_ia" + suffix, host.get_texture())
	host.queue_free()
	await process_frame

# ---------------------------------------------------------------------------
# 2. Session MJ — carte illustrée + fiche objet d'une interaction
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
	# La scène de départ du scénario ouvre le village complexe : on force la
	# carte illustrée comme carte courante de la session.
	gd.active_game["mapIds"] = [MAP_ID]
	gd.active_game["currentMapId"] = MAP_ID
	gd.active_game["mapNavigation"] = {
		"view": "local", "worldMapId": null, "localMapId": MAP_ID, "worldCell": null,
	}
	mm.player_role = "gm"
	mm.player_name = "MJ"
	mm.is_gm = true

	change_scene_to_file("res://scenes/session/session.tscn")
	for _i in range(120):
		await process_frame
	var shell: Node = current_scene
	_assert("session_scene_loaded", shell != null)
	if shell != null and shell.has_method("describe"):
		var desc: Dictionary = shell.describe()
		var map_info: Dictionary = desc.get("map", {})
		print("session_map_describe=", map_info)
		_assert("session_mode_simple", str(map_info.get("mode", "")) == "simple")
		_assert("session_map_id", str(map_info.get("map_id", "")) == MAP_ID)
		# Le moteur simple de la session doit bien afficher le fond illustré.
		var map_panel = shell.call("get_panel", "map")
		var stage = map_panel.get("stage") if map_panel != null else null
		var simple_renderer = stage.get("_simple") if stage != null else null
		if simple_renderer != null:
			_assert("session_illustrated", bool(simple_renderer.call("is_illustrated_active")))
	_shot("carte_2d_ia_session", get_root().get_texture())

	# Fiche objet : même overlay que l'interaction « afficher un objet ».
	if shell != null and shell.has_method("ui_open_object_card"):
		shell.call("ui_open_object_card", {
			"label": "Coffre de commande",
			"text": "Un coffre de fer martelé : à l'intérieur, une commande gravée d'un sceau de la Capitale.",
			"image": OBJECT_IMAGE,
		})
		for _i in range(20):
			await process_frame
		var obj_card = shell.call("get_object_card") if shell.has_method("get_object_card") else null
		_assert("session_object_card_open", obj_card != null and bool(obj_card.call("is_open")))
		_shot("carte_2d_ia_objet", get_root().get_texture())
		if obj_card != null:
			obj_card.call("close")
			for _i in range(8):
				await process_frame
			_assert("session_object_card_closed", not bool(obj_card.call("is_open")))

# ---------------------------------------------------------------------------
# 3. Éditeur 2D — carte illustrée ouverte en édition
# ---------------------------------------------------------------------------

func _shot_editor(md) -> void:
	md.preview_map_id = MAP_ID
	md.editor_mode = "edit"
	change_scene_to_file("res://scenes/map_viewer.tscn")
	for _i in range(90):
		await process_frame
	var viewer: Node = current_scene
	_assert("editor_scene_loaded", viewer != null)
	var editor = viewer.get("_simple_editor") if viewer != null else null
	if editor != null:
		var doc = editor.get("doc")
		_assert("editor_loaded_map", doc != null and not doc.map_data.is_empty())
		_assert("editor_illustrated", bool(md.is_illustrated_simple(doc.map_data)))
		if editor.has_method("open_settings_section"):
			editor.call("open_settings_section", "background")
		for _i in range(10):
			await process_frame
		_shot("carte_2d_ia_editeur", get_root().get_texture())
		# Deuxième capture : lieu « Forge » sélectionné → section Interaction.
		if doc != null and doc.has_method("select_only"):
			doc.call("select_only", "area-forge")
			editor.call("_refresh_panels")
			var tabs = editor.get("_right_tabs")
			if tabs != null:
				tabs.current_tab = 0  # Inspecteur
			for _i in range(12):
				await process_frame
			# Défilement jusqu'à la section « Interaction » de l'inspecteur.
			if tabs != null and tabs.get_child_count() > 0 and tabs.get_child(0) is ScrollContainer:
				var scroll: ScrollContainer = tabs.get_child(0)
				scroll.scroll_vertical = 100000
				for _i in range(6):
					await process_frame
				var vbar := scroll.get_v_scroll_bar()
				if vbar != null:
					scroll.scroll_vertical = int(vbar.max_value * 0.46)
				for _i in range(4):
					await process_frame
			_shot("carte_2d_ia_editeur_inspecteur", get_root().get_texture())

# ---------------------------------------------------------------------------

func _shot(name: String, tex: Texture2D) -> void:
	if DisplayServer.get_name() == "headless":
		print("skip_shot_headless=", name)
		return
	var img: Image = tex.get_image() if tex != null else null
	if img == null:
		_assert("shot_%s" % name, false)
		return
	var docs := ProjectSettings.globalize_path(OUT_DOCS)
	DirAccess.make_dir_recursive_absolute(docs)
	var path := "%s/%s.png" % [docs, name]
	var err := img.save_png(path)
	print("screenshot=", path, " err=", err)
	_assert("shot_%s" % name, err == OK)
