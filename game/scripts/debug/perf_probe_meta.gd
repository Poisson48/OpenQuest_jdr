extends SceneTree

## Sonde (Lead) — réglages de carte (`set_meta_values`) : les réglages « légers »
## (grille hors taille, mesure, fogEnabled) ne doivent plus déclencher de rebuild
## complet (~1,5–2,4 s) mais une synchro ciblée (ou rien).
##
## Lancement :
##   godot --headless --path game --script res://scripts/debug/perf_probe_meta.gd

const MAP_BUILDER := preload("res://scripts/debug/cite_eau_boot.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	Engine.max_fps = 0
	await process_frame
	var md = get_root().get_node("MapData")
	var map: Dictionary = MAP_BUILDER.build_map(md)
	var editor: Control = (load("res://scenes/map_editor/map_editor.tscn") as PackedScene).instantiate()
	editor.size = Vector2(1280, 720)
	get_root().add_child(editor)
	await process_frame
	editor.load_map(map)
	for _i in range(4):
		await process_frame
	var doc = editor.doc

	# Référence : un rebuild complet.
	var t0 := Time.get_ticks_usec()
	editor._sync_engine(false, PackedStringArray(["all"]))
	print("[probe] rebuild complet (référence) : %.1f ms" % (float(Time.get_ticks_usec() - t0) / 1000.0))

	# Grille (opacité) : ciblé « grid ».
	var grid: Dictionary = md.get_grid_config(doc.map_data).duplicate(true)
	grid["opacity"] = clampf(float(grid.get("opacity", 0.22)) + 0.1, 0.0, 1.0)
	t0 = Time.get_ticks_usec()
	doc.set_meta_values({"grid": grid}, "Grille")
	var grid_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var st: Dictionary = editor.get_last_rebuild_stats()
	print("[probe] réglage grille (opacité) : %.1f ms · sync_ms=%s layers=%s" % [
		grid_ms, str(st.get("sync_ms", "?")), str(st.get("sync_layers_text", ""))])

	# Mesure (échelle) : aucun effet 3D, synchro nulle.
	t0 = Time.get_ticks_usec()
	doc.set_meta_values({"measure": {"perCell": 2.0, "unit": "m"}}, "Échelle")
	var measure_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	st = editor.get_last_rebuild_stats()
	print("[probe] réglage échelle : %.1f ms · sync_ms=%s layers=%s" % [
		measure_ms, str(st.get("sync_ms", "?")), str(st.get("sync_layers_text", ""))])

	# Réglage lourd (style de rendu) : rebuild complet attendu.
	t0 = Time.get_ticks_usec()
	doc.set_meta_values({"renderStyle": "2.5d"}, "Style")
	var style_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	st = editor.get_last_rebuild_stats()
	print("[probe] réglage style : %.1f ms · sync_ms=%s layers=%s" % [
		style_ms, str(st.get("sync_ms", "?")), str(st.get("sync_layers_text", ""))])

	editor.queue_free()
	await process_frame
	print("[probe] DONE")
	quit(0)
