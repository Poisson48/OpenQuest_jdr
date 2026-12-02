extends SceneTree

## Captures du rapport de livraison (plan UI/UX + PBR + gameplay eau).
## Lancer SANS --headless (la fenêtre reste cachée via le runner) :
##   ./scripts/run_tests.ps1 -IncludeShots -Filter plan_report_shot
##
## Sortie : docs/screenshots/rapport/01…09_*.png

const OUT_DIR := "docs/screenshots/rapport"
const ASSET_MUR := "res://assets/objects3d/buildings/mur_mur_atlas.jpg"
const ASSET_MAISON := "res://assets/objects3d/buildings/maison.glb"
const ASSET_PONT := "res://assets/objects3d/props/pont.glb"
const ASSET_BARQUE := "res://assets/objects3d/props/barque.glb"

const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")
const MaterialsQuality := preload("res://scripts/maps/map_layers/meshes/materials_quality.gd")

var _failed := false
var _copy_dir := ""

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("  [SKIP] capture d'écran impossible en headless.")
		quit(0)
		return
	await process_frame
	var game_root := ProjectSettings.globalize_path("res://").rstrip("/")
	_copy_dir = game_root.get_base_dir().path_join(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(_copy_dir)

	DisplayServer.window_set_title("Rapport de livraison — captures")
	get_root().content_scale_factor = 1.0
	DisplayServer.window_set_size(Vector2i(1600, 1000))
	get_root().size = Vector2i(1600, 1000)

	await _shot_hub()
	await _shot_editor()
	await _shot_pbr()
	await _shot_eau()

	if _failed:
		printerr("plan_report_shot_test:FAIL")
		quit(1)
		return
	print("plan_report_shot_test:PASS")
	quit(0)

# ===========================================================================
# 1. Hub — vignettes cliquables (P1.10)
# ===========================================================================

func _shot_hub() -> void:
	var gd = get_root().get_node("GameData")
	gd.save_character({"id": "rapport-aria", "name": "Aria Sombrelame", "roster": "general",
		"race": "Humaine", "class": "Rôdeuse"})
	gd.save_character({"id": "rapport-thorin", "name": "Thorin", "roster": "general",
		"race": "Nain", "class": "Guerrier"})
	var hub = (load("res://scenes/hub.tscn") as PackedScene).instantiate()
	get_root().add_child(hub)
	await _wait(25)
	await _shot("01_hub_vignettes")
	hub.queue_free()
	await _wait(5)
	gd.delete_character("rapport-aria")
	gd.delete_character("rapport-thorin")

# ===========================================================================
# 2-6. Éditeur — tutoriel, toast + keycaps, dispositions, gizmos, mesure
# ===========================================================================

func _shot_editor() -> void:
	var md = get_root().get_node("MapData")
	var map: Dictionary = md.create_complex_map("Rapport livraison", "general", "local", 28, 20)
	var heights: Array = []
	heights.resize(28 * 20)
	for y in range(20):
		for x in range(28):
			heights[y * 28 + x] = 0.25 * sin(x * 0.35) * cos(y * 0.3)
	map["terrainHeights"] = heights
	var meshes: Array = []
	for i in range(6):
		meshes.append({
			"id": "rapport-m-%d" % i, "asset": ASSET_MAISON,
			"x": 5.0 + i * 3.5, "y": 6.0 + (i % 2) * 6.0,
			"w": 2.0, "h": 1.8, "sizeX": 1.95, "sizeY": 1.88, "sizeZ": 1.81,
			"elevation": 0.0, "followTerrain": true, "layer": 1,
			"display": {"rotation": float((i % 3) * 15.0)},
		})
	map["meshes"] = meshes
	md.update_map(map)

	var editor: Control = (load("res://scenes/map_editor/map_editor.tscn") as PackedScene).instantiate()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_root().add_child(editor)
	await _wait(5)
	editor.size = editor.get_viewport_rect().size
	editor.load_map(map)
	await _wait(20)
	if editor.has_method("_layout_force"):
		editor._layout_force = true
		editor._apply_responsive_layout()
	await _wait(10)

	# --- 02 Tutoriel (P1.13) : panneau d'étape + surlignage de la palette.
	editor._start_tutorial()
	await _wait(12)
	await _shot("02_editeur_tutoriel")
	if editor._tutorial != null:
		editor._tutorial.finish(true)

	# --- 03 Toast (P1.9) : message d'action en bulle + dock d'outils.
	editor._set_status("Mur 3D : 3 segments créés — raccourci W")
	await _wait(8)
	await _shot("03_editeur_toast_keycaps")

	# --- 04 Menu Échap : Tutoriel + dispositions (P1.13 / P2.16).
	editor._open_esc_menu()
	if editor._esc_menu != null:
		editor._esc_menu.size = Vector2i(400, 760)
	await _wait(8)
	await _shot("04_editeur_dispositions")
	if editor._esc_menu != null:
		editor._esc_menu.hide()

	# --- 05 Gizmos (P2.14) : poignées coins + rotation sur la sélection.
	editor._set_tool(ToolsScript.SELECT)
	editor.doc.select_only("rapport-m-2")
	editor._refresh_overlay()
	await _wait(6)
	await _shot("05_editeur_gizmos")

	# --- 06 Mesure en direct (P2.15) : distance chiffrée pendant le geste.
	editor._set_tool(ToolsScript.MEASURE)
	editor._overlay.drag_preview = {"mode": "line", "from": Vector2(3.0, 3.0), "to": Vector2(19.0, 14.0)}
	editor._update_status_position(Vector2(19.0, 14.0))
	editor._refresh_overlay()
	await _wait(6)
	await _shot("06_mesure_live")
	editor.queue_free()
	await _wait(5)

# ===========================================================================
# 7. PBR — avant/après sur le même albédo (P1.12)
# ===========================================================================

func _shot_pbr() -> void:
	var mq = MaterialsQuality.new()
	mq.apply_settings({})
	var root := Node3D.new()
	get_root().add_child(root)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-38.0, -28.0, 0.0)
	light.light_energy = 1.6
	root.add_child(light)
	var cam := Camera3D.new()
	cam.position = Vector3(0.0, 1.1, 3.2)
	cam.rotation_degrees = Vector3(-12.0, 0.0, 0.0)
	cam.fov = 55.0
	root.add_child(cam)
	var env := WorldEnvironment.new()
	var env_res := Environment.new()
	env_res.background_mode = Environment.BG_COLOR
	env_res.background_color = Color(0.09, 0.08, 0.11)
	env_res.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env_res.ambient_light_color = Color(0.35, 0.33, 0.4)
	env_res.ambient_light_energy = 0.6
	env.environment = env_res
	root.add_child(env)

	var atlas: Texture2D = load(ASSET_MUR)
	var plain := StandardMaterial3D.new()
	plain.albedo_texture = atlas
	plain.roughness = 0.92
	var lit: StandardMaterial3D = mq.lit_material(plain, Color(1, 1, 1, 1), 0.0)
	for spec in [
		{"x": -1.35, "mat": plain},
		{"x": 1.35, "mat": lit},
	]:
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(2.4, 2.4, 0.35)
		mi.mesh = box
		mi.material_override = spec["mat"]
		mi.position = Vector3(float(spec["x"]), 1.2, 0.0)
		root.add_child(mi)
	await _wait(25)
	await _shot("07_pbr_avant_apres")
	root.queue_free()
	await _wait(5)

# ===========================================================================
# 8-9. Eau — pont/barque + règle de table MJ (P2.17)
# ===========================================================================

func _shot_eau() -> void:
	var md = get_root().get_node("MapData")
	var map: Dictionary = md.create_complex_map("Rapport eau", "general", "local", 24, 16)
	var heights: Array = []
	heights.resize(24 * 16)
	heights.fill(0.7)
	for y in range(3, 13):
		for x in range(3, 21):
			heights[y * 24 + x] = -0.5
	map["terrainHeights"] = heights
	map["waterLevel"] = 0.35
	map["meshes"] = [
		{"id": "rapport-pont", "asset": ASSET_PONT, "x": 10.0, "y": 8.0,
			"w": 2.0, "h": 1.2, "elevation": 0.0, "followTerrain": true, "layer": 1,
			"display": {"rotation": 0.0}},
		{"id": "rapport-barque", "asset": ASSET_BARQUE, "x": 16.0, "y": 9.0,
			"w": 1.0, "h": 1.0, "elevation": 0.0, "followTerrain": true, "layer": 1,
			"display": {"rotation": 25.0}},
	]
	md.update_map(map)

	var editor: Control = (load("res://scenes/map_editor/map_editor.tscn") as PackedScene).instantiate()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_root().add_child(editor)
	await _wait(5)
	editor.size = editor.get_viewport_rect().size
	editor.load_map(map)
	await _wait(25)
	await _shot("08_eau_pont_barque")
	editor.queue_free()
	await _wait(5)

	# --- 09 Console MJ : règle de table « Traversée eau » (P2.17).
	var console = (load("res://scenes/session/panels/gm_console.tscn") as PackedScene).instantiate()
	get_root().add_child(console)
	console.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	console.custom_minimum_size = Vector2(520, 700)
	await _wait(12)
	# La section « Règles de table » vit en bas du scroll : on l'atteint.
	var scroll := console.get_node_or_null("Col/Scroll") as ScrollContainer
	if scroll != null:
		scroll.scroll_vertical = 4000
	await _wait(6)
	await _shot("09_console_regles_eau")
	console.queue_free()

# ===========================================================================

func _shot(file_name: String) -> void:
	await _wait(4)
	var img: Image = get_root().get_texture().get_image()
	if img == null:
		_failed = true
		printerr("  FAIL capture impossible : ", file_name)
		return
	var out := _copy_dir.path_join(file_name + ".png")
	var err := img.save_png(out)
	if err != OK:
		_failed = true
		printerr("  FAIL écriture : ", out, " err=", err,
			" size=", img.get_size(), " fmt=", img.get_format())
		return
	print("  capture: ", out)

func _wait(n: int) -> void:
	for _i in range(n):
		await process_frame
