extends Node

## CAPTURES UI (debug) — lance l'éditeur sur la cité et sauvegarde 4 captures :
##   1) dock du bas (Eau + « Plus d'outils »), header sans « Commandes » ;
##   2) volant « Plus d'outils » complet (catégories) ;
##   3) palette d'outils Eau ouverte (rivière / lac / peindre) ;
##   4) outil Rivière armé + palette d'options.
##
## Lancement :
##   godot --path game --scene <chemin>\game\scenes\debug\ui_capture_boot.tscn
##
## Les PNG sont écrits dans le dossier `game/` (res://ui_capture_*.png).

const CiteBoot := preload("res://scripts/debug/cite_eau_boot.gd")
const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")


func _ready() -> void:
	var md = get_tree().root.get_node("MapData")
	var map: Dictionary = CiteBoot.build_map(md)
	var editor: Control = (load("res://scenes/map_editor/map_editor.tscn") as PackedScene).instantiate()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(editor)
	await get_tree().process_frame
	editor.load_map(map)
	for _i in range(4):
		await get_tree().process_frame

	await _shot("ui_capture_1_dock.png")

	# Volant « Plus d'outils » complet (bouton « + » du dock / touche A).
	var plus_btn: Button = null
	for candidate in editor._immersive_dock.find_children("*", "Button", true, false):
		if str((candidate as Button).text) == "+":
			plus_btn = candidate as Button
			break
	editor._open_flyout(plus_btn)
	for _i in range(4):
		await get_tree().process_frame
	await _shot("ui_capture_2_plus_outils.png")

	# Palette d'outils Eau (bouton « Eau » du dock).
	editor._flyout.hide()
	editor._on_dock_tool_pressed(ToolsScript.WATER_PAINT)
	for _i in range(4):
		await get_tree().process_frame
	await _shot("ui_capture_3_flyout_eau.png")

	# Outil Rivière + options.
	editor._flyout.hide()
	editor._set_tool(ToolsScript.WATER_RIVER)
	editor._set_palette("opts", true)
	for _i in range(4):
		await get_tree().process_frame
	await _shot("ui_capture_4_riviere_options.png")

	get_tree().quit(0)


func _shot(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://" + file_name)
	var err := img.save_png(path)
	print("[shot] %s -> %s (err=%d)" % [file_name, path, err])
