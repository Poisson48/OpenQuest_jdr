extends SceneTree

## Garde-fou PERFORMANCE « grandeur nature » (P1.11 du bilan 3D/UI-UX) :
## une carte de 100×100 cases, un relief continu et 200 objets 3D doivent
## rester éditables sans gel : commit ciblé rapide, reposage terrain localisé,
## synchro groupée bornée. Complète `editor_commit_perf_test` (carte « Cité »,
## 114 objets) à l'échelle cible annoncée : « 60 fps sur carte 100×100 avec
## 200 objets » — les chemins CPU chauds de l'édition sont mesurés ici.
##
## PASS = `perf_stress_map_test:PASS`.

const ASSET := "res://assets/objects3d/buildings/maison.glb"
const MAP_W := 100
const MAP_H := 100
const MESH_COUNT := 200

const MAX_COMMIT_MS := 150.0      # contrat synchro incrémentale (éditeur)
const MAX_RESEAT_MS := 400.0      # reposage localisé (tampon de brosse)
const MAX_BULK_SYNC_MS := 30000.0 # marge anti-gel (le budget utile est le commit)

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var md = get_root().get_node("MapData")
	var map: Dictionary = md.create_complex_map("Perf stress 100x100", "general", "local", MAP_W, MAP_H)
	_assert("map_created", not map.is_empty())

	# Relief doux continu (contraint le reposage des objets sur tout le plateau).
	var heights: Array = []
	heights.resize(MAP_W * MAP_H)
	for y in range(MAP_H):
		for x in range(MAP_W):
			heights[y * MAP_W + x] = 0.4 * sin(x * 0.11) * cos(y * 0.09)
	map["terrainHeights"] = heights

	var editor: Control = (load("res://scenes/map_editor/map_editor.tscn") as PackedScene).instantiate()
	editor.size = Vector2(1280, 720)
	get_root().add_child(editor)
	await process_frame
	var t_load := Time.get_ticks_usec()
	editor.load_map(map)
	for _i in range(4):
		await process_frame
	var ms_load := _ms_since(t_load)
	print("  [perf] chargement carte 100x100 (sol + relief) : %.0f ms" % ms_load)

	var engine = editor._engine
	var doc = editor.doc
	_assert("engine_ready", engine != null and doc != null)
	if engine == null or doc == null:
		_finish()
		return
	var layer = engine._meshes_layer
	_assert("meshes_layer_ready", layer != null)

	# --- 1) Peuplement : 200 objets ajoutés SANS synchro par étape -----------
	var handler := Callable(editor, "_on_doc_changed")
	var reconnected := false
	if doc.changed.is_connected(handler):
		doc.changed.disconnect(handler)
		reconnected = true
	for i in range(MESH_COUNT):
		doc.add_element({
			"id": "stress-%d" % i,
			"x": 4.0 + (i % 20) * 4.5, "y": 4.0 + int(i / 20.0) * 8.0,
			"w": 2.0, "h": 1.8, "sizeX": 1.95, "sizeY": 1.88, "sizeZ": 1.81,
			"asset": ASSET,
			"elevation": 0.0, "followTerrain": true,
			"label": "stress-%d" % i, "layer": 1,
			"display": {"rotation": 0.0},
		}, "mesh", "Peuplement")
	if reconnected and not doc.changed.is_connected(handler):
		doc.changed.connect(handler)

	var t_bulk := Time.get_ticks_usec()
	editor._sync_engine(false, PackedStringArray(["all"]))
	var ms_bulk := _ms_since(t_bulk)
	print("  [perf] synchro complète %d objets : %.0f ms" % [MESH_COUNT, ms_bulk])
	_assert("bulk_sync_bounded", ms_bulk <= MAX_BULK_SYNC_MS,
		"%.0f ms > %.0f ms" % [ms_bulk, MAX_BULK_SYNC_MS])
	var nodes: Dictionary = layer.get("_nodes") if layer.get("_nodes") is Dictionary else {}
	_assert("all_meshes_present", nodes.size() == MESH_COUNT,
		"%d nœuds pour %d objets" % [nodes.size(), MESH_COUNT])

	# --- 2) Commit ciblé À L'ÉCHELLE : le contrat interactif tient ----------
	var t_mod := Time.get_ticks_usec()
	doc.modify_element("stress-3", {"x": 5.5, "y": 6.25}, "Test perf")
	var ms_mod := _ms_since(t_mod)
	print("  [perf] commit ciblé sur carte de %d objets : %.1f ms" % [MESH_COUNT, ms_mod])
	_assert("commit_fast_at_scale", ms_mod <= MAX_COMMIT_MS,
		"%.1f ms > %.0f ms" % [ms_mod, MAX_COMMIT_MS])
	_assert("commit_targeted_layers", _is_meshes_only(editor),
		str(editor.get_last_sync_layers()))
	var untouched = (layer.get("_nodes") as Dictionary).get("stress-100", null)
	_assert("other_node_kept", untouched != null and is_instance_valid(untouched))

	# --- 3) Reposage terrain LOCALISÉ (tampon de brosse) --------------------
	var t_reseat := Time.get_ticks_usec()
	engine.refresh_terrain(map, Rect2(50, 50, 4, 4))
	var ms_reseat := _ms_since(t_reseat)
	print("  [perf] reposage terrain localisé (4x4 cases) : %.0f ms" % ms_reseat)
	_assert("reseat_local_fast", ms_reseat <= MAX_RESEAT_MS,
		"%.0f ms > %.0f ms" % [ms_reseat, MAX_RESEAT_MS])
	_assert("reseat_keeps_nodes", ((layer.get("_nodes") as Dictionary)).size() == MESH_COUNT)

	# --- 4) Stats d'échelle exploitables ------------------------------------
	var stats: Dictionary = engine.get_last_rebuild_stats()
	print("  [perf] stats : ", stats.get("mesh_sync", {}), " layers=", stats.get("layers_ms", {}))
	_assert("stats_present", not stats.is_empty())

	_finish()

# ===========================================================================

func _is_meshes_only(editor: Control) -> bool:
	var layers: PackedStringArray = editor.get_last_sync_layers()
	return layers.size() == 1 and str(layers[0]) == "meshes"

func _ms_since(t0: int) -> float:
	return float(Time.get_ticks_usec() - t0) / 1000.0

func _assert(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		print("  [ok]   ", label)
		return
	_failed = true
	printerr("  FAIL   ", label, ("" if detail.is_empty() else " — " + detail))

func _finish() -> void:
	if _failed:
		print("perf_stress_map_test:FAIL")
		quit(1)
		return
	print("perf_stress_map_test:PASS")
	quit(0)
