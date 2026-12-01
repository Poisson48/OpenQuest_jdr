extends SceneTree

## M3 — boîte à outils par mode (Pixel/Illustré) et bascule de fond.
## Headless (ligne PASS, exit 0).

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var md: Node = get_root().get_node("MapData")

	# ---- Bascule de fond : tuiles ↔ illustré, non destructive ----
	var demo: Dictionary = md.get_by_id("demo-valbois-illustre")
	_assert("demo_present", not demo.is_empty())
	if demo.is_empty():
		_finish()
		return
	var bg := str(demo.get("backgroundImage", ""))
	_assert("demo_has_background", not bg.is_empty())
	_assert("demo_is_illustrated", md.is_illustrated_simple(demo))

	_assert("switch_to_tiles", md.set_simple_ground_mode("demo-valbois-illustre", "tiles"))
	var as_tiles: Dictionary = md.get_by_id("demo-valbois-illustre")
	_assert("tiles_mode", str(as_tiles.get("groundMode", "")) == "tiles")
	_assert("tiles_not_illustrated", not md.is_illustrated_simple(as_tiles))
	_assert("background_preserved", str(as_tiles.get("backgroundImage", "")) == bg)

	_assert("switch_back_illustrated", md.set_simple_ground_mode("demo-valbois-illustre", "illustrated"))
	var back: Dictionary = md.get_by_id("demo-valbois-illustre")
	_assert("illustrated_again", md.is_illustrated_simple(back))
	_assert("background_still_there", str(back.get("backgroundImage", "")) == bg)

	# ---- Rail d'outils selon le mode ----
	var editor: Control = load("res://scenes/map_viewer/simple_editor.tscn").instantiate()
	get_root().add_child(editor)
	editor.size = Vector2(1280, 800)
	await process_frame

	editor.load_map(back.duplicate(true))
	await process_frame
	for hidden in ["paint", "bucket", "prop", "template"]:
		_assert("illustre_masque_%s" % hidden, not editor._tool_buttons.has(hidden))
	_assert("illustre_outil_lieu", editor._tool_buttons.has("area"))
	_assert("illustre_outil_token", editor._tool_buttons.has("token"))
	_assert("illustre_outil_mesure", editor._tool_buttons.has("measure"))
	_assert("illustre_bouton_calibrer", editor._btn_calibrate_tool != null)

	var blank: Dictionary = md.create_blank_map("mode-tools", "general", "local")
	editor.load_map(blank)
	await process_frame
	_assert("tuiles_outil_peinture", editor._tool_buttons.has("paint"))
	_assert("tuiles_outil_decor", editor._tool_buttons.has("prop"))
	_assert("tuiles_pas_calibrer", editor._btn_calibrate_tool == null)

	# Bascule en place : le rail se reconstruit sans recharger la carte.
	md.set_simple_ground_mode(str(blank.get("id", "")), "illustrated")
	editor.load_map(md.get_by_id(str(blank.get("id", ""))).duplicate(true))
	await process_frame
	_assert("apres_bascule_masque_peinture", not editor._tool_buttons.has("paint"))
	_assert("apres_bascule_calibrer", editor._btn_calibrate_tool != null)

	editor.queue_free()
	await process_frame
	_finish()

func _assert(name: String, ok: bool) -> void:
	if ok:
		return
	_failed = true
	print("FAIL %s" % name)

func _finish() -> void:
	print("simple_mode_tools_test:%s" % ("FAIL" if _failed else "PASS"))
	quit(1 if _failed else 0)
