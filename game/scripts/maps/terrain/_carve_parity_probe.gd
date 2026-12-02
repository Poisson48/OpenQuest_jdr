extends SceneTree

## SONDE TEMPORAIRE de parité (V3 — découpage de TerrainCarveField) — SUPPRIMÉE.
##
## Construit plusieurs champs de terrain volumétriques DÉTERMINISTES (cartes de
## référence + configurations synthétiques : créations, creusements, sculpture,
## brosses) puis imprime un HASH des données produites : échantillonnage du
## champ, surfaces, raycasts, sérialisations, régions, clusters Marching Cubes
## et maillages de clusters.
##
## Relancé À L'IDENTIQUE avant et après le découpage : tout hash différent est
## une régression de comportement.
##
##   godot --headless --path game --script res://scripts/maps/terrain/_carve_parity_probe.gd

const FIELD := preload("res://scripts/maps/terrain/terrain_carve_field.gd")
const CHUNKS := preload("res://scripts/maps/terrain/terrain_carve_chunks.gd")
const CITE := preload("res://scripts/debug/cite_eau_boot.gd")
const DEMO := preload("res://scripts/debug/carte_25d_boot.gd")


func _init() -> void:
	call_deferred("_run")


func _p(line: String) -> void:
	print("[parite] " + line)


func _hash(values: Array) -> String:
	var s := ""
	for v in values:
		s += "%.9f;" % float(v)
	return s.sha256_text()


func _hs(text: String) -> String:
	return text.sha256_text()


# ---------------------------------------------------------------------------
# Échantillonnage déterministe du champ
# ---------------------------------------------------------------------------
func _sample_points(w: int, h: int) -> Array:
	var pts: Array = []
	for y in range(-2, 16):
		for x in range(-2, w + 3):
			pts.append(Vector3(float(x) * 0.5 + 0.25, float(y) * 0.5 + 0.25,
				float((x * 7 + y * 13) % (h + 3)) * 0.5 + 0.25))
	return pts


func _field_hashes(label: String, field, w: int, h: int) -> void:
	var pts := _sample_points(w, h)
	# 1) échantillonnage (SDF, hauteurs, bilinéaire, surface, normale)
	var sample_v: Array = []
	var h_v: Array = []
	var vh_v: Array = []
	var ch_v: Array = []
	var cb_v: Array = []
	var top_v: Array = []
	var nrm_v: Array = []
	for p in pts:
		sample_v.append(field.sample(p))
		h_v.append(field.height_at(p.x, p.z))
		vh_v.append(field.vertex_height(int(floori(p.x)), int(floori(p.z))))
		ch_v.append(field.cell_height(int(floori(p.x)), int(floori(p.z))))
		cb_v.append(field.cell_bilinear(p.x, p.z))
		top_v.append(field.top_surface_at(p.x, p.z))
		var n: Vector3 = field.normal_at(p.x, p.z)
		nrm_v.append(n.x)
		nrm_v.append(n.y)
		nrm_v.append(n.z)
	_p("%s sample      %s" % [label, _hash(sample_v)])
	_p("%s height_at   %s" % [label, _hash(h_v)])
	_p("%s vertex_h    %s" % [label, _hash(vh_v)])
	_p("%s cell_height %s" % [label, _hash(ch_v)])
	_p("%s cell_bilin  %s" % [label, _hash(cb_v)])
	_p("%s top_surface %s" % [label, _hash(top_v)])
	_p("%s normal_at   %s" % [label, _hash(nrm_v)])

	# 2) raycasts déterministes (du dessus + obliques)
	var ray_v: Array = []
	for y in range(0, 9):
		var x := 1.0 + float(y) * 1.7
		var origins := [
			Vector3(x, 8.0, 3.0), Vector3(x, 6.0, 5.0),
			Vector3(x, 7.0, 2.0), Vector3(x, 5.5, 4.0),
		]
		var dirs := [Vector3(0, -1, 0), Vector3(0.2, -1, 0.1),
			Vector3(-0.1, -1, 0.3), Vector3(0, -1, 0)]
		for i in range(origins.size()):
			var hit = field.raycast(origins[i], dirs[i])
			if hit.is_empty():
				ray_v.append_array([-1.0, -1.0, -1.0, -1.0])
			else:
				var pos: Vector3 = hit["position"]
				var nrm: Vector3 = hit["normal"]
				ray_v.append_array([pos.x, pos.y, pos.z, float(hit["t"])])
				ray_v.append_array([nrm.x, nrm.y, nrm.z])
	_p("%s raycast     %s" % [label, _hash(ray_v)])

	# 3) sculpture : sérialisation + régions
	var sculpt: Dictionary = field.get_sculpt()
	_p("%s sculpt      %s" % [label, _hs(str(sculpt))])
	_p("%s has_sculpt  %s" % [label, _hs(str(field.has_sculpt()))])
	var regions: Array = field.sculpt_regions()
	var reg_txt := ""
	for r in regions:
		reg_txt += "%s;%.6f;%.6f;%.6f;%.6f;" % [
			str(r.keys()), float(r.get("x0", 0.0)), float(r.get("x1", 0.0)),
			float(r.get("z0", 0.0)), float(r.get("z1", 0.0))]
	_p("%s regions     %s" % [label, _hs(reg_txt)])

	# 4) clusters Marching Cubes + maillage de chaque cluster
	var carves: Array = field.get_carves()
	var clusters: Array = CHUNKS.compute_clusters(carves, regions)
	var cl_txt := ""
	var mesh_v: Array = []
	for cluster in clusters:
		cl_txt += "%s|%s|%s;%.4f;%.4f;" % [
			str(cluster.get("rect")), str(cluster.get("ids")), str(cluster.get("y0")),
			float(cluster.get("y0", 0.0)), float(cluster.get("y1", 0.0))]
		var mesh = CHUNKS.build_cluster_mesh(field, cluster, w, h, 2, 1.0,
			func(_hv: float, _n: Vector3, _i: int, _j: int) -> Color: return Color.WHITE,
			1)
		if mesh != null:
			for s in range(mesh.get_surface_count()):
				var arrays: Array = mesh.surface_get_arrays(s)
				for key in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_INDEX,
						Mesh.ARRAY_TEX_UV, Mesh.ARRAY_COLOR]:
					var arr = arrays[key]
					if arr == null:
						mesh_v.append(-777.0)
						continue
					if arr is PackedVector3Array:
						for v in arr:
							mesh_v.append(v.x)
							mesh_v.append(v.y)
							mesh_v.append(v.z)
					elif arr is PackedInt32Array:
						for v in arr:
							mesh_v.append(float(v))
					elif arr is PackedVector2Array:
						for v in arr:
							mesh_v.append(v.x)
							mesh_v.append(v.y)
					elif arr is PackedColorArray:
						for v in arr:
							mesh_v.append(v.a)
	_p("%s clusters    %s" % [label, _hs(cl_txt + "|" + _hash(mesh_v))])
	_p("%s carves_json %s" % [label, _hs(str(field.get_carves()))])


func _run() -> void:
	await process_frame
	var md = get_root().get_node("MapData")
	var cite: Dictionary = CITE.build_map(md)
	var demo: Dictionary = DEMO.build_demo(md).get("map", {})
	for entry in [["cite", cite], ["demo25d", demo]]:
		var label: String = entry[0]
		var map: Dictionary = entry[1]
		var w := int(map.get("width", 16))
		var h := int(map.get("height", 12))
		var heights = map.get("terrainHeights", [])
		var carves = map.get("terrainCarves", [])
		var sculpt = map.get("terrainSculpt", {})
		var field = FIELD.new(heights, w, h, carves, sculpt)
		_field_hashes(label, field, w, h)

	# --- Champ synthétique : hauteurs + creusements + sculpture -------------
	var w2 := 20
	var h2 := 16
	var heights2: Array = []
	for y in range(h2):
		for x in range(w2):
			heights2.append(0.35 * sin(float(x) * 0.6) + 0.25 * cos(float(y) * 0.8))
	var carves2: Array = [
		{"op": "subtract", "shape": "sphere", "center": Vector3(5.0, 0.4, 5.0),
			"radius": 2.4, "smooth": 0.3},
		{"op": "subtract", "shape": "capsule", "a": Vector3(11.0, 0.2, 4.0),
			"b": Vector3(14.0, -0.6, 9.0), "radius": 1.1, "smooth": 0.6},
		{"op": "union", "shape": "box", "center": Vector3(16.0, 0.8, 12.0),
			"size": Vector3(2.5, 1.2, 2.0), "smooth": 0.2},
	]
	var sculpt2: Dictionary = {}
	var field2 = FIELD.new(heights2, w2, h2, carves2, sculpt2)
	# brosses : tampons + lissage + aplatissement + famille « formes »
	var ops := [
		["stamp", Vector3(6.0, 1.2, 6.0), 2.0, 0.8],
		["stamp", Vector3(7.0, 1.6, 7.0), 2.0, -0.5],
		["stamp", Vector3(12.0, 0.6, 7.0), 2.5, 1.0],
		["smooth", Vector3(7.0, 1.4, 7.0), 2.2, 0.0],
		["flatten", Vector3(12.5, 0.8, 7.5), 2.0, 0.9],
		["blob", Vector3(16.0, 1.4, 12.0), 1.8, 0.7],
		["inflate", Vector3(4.0, 0.8, 3.0), 1.6, 0.4],
	]
	for op in ops:
		match str(op[0]):
			"stamp":
				field2.sculpt_stamp(op[1], float(op[2]), float(op[3]))
			"smooth":
				field2.sculpt_smooth(op[1], float(op[2]))
			"flatten":
				field2.sculpt_flatten(op[1], float(op[2]), float(op[3]), 0.6)
			"blob":
				field2.sculpt_blob(op[1], float(op[2]), float(op[3]))
			"inflate":
				field2.sculpt_inflate(op[1], float(op[2]), float(op[3]))
	_field_hashes("synthese", field2, w2, h2)
	# aller-retour de sérialisation
	var back = FIELD.new(heights2, w2, h2, [], {})
	back.set_carves(carves2)
	back.set_sculpt(field2.get_sculpt())
	_field_hashes("aller-retour", back, w2, h2)

	# --- statique : normalisation / bornes / JSON ---------------------------
	var norm_txt := ""
	for primitive in carves2:
		var n = FIELD.normalize_carve(primitive)
		norm_txt += str(n) + ";"
		var b: Dictionary = FIELD.bounds_of(n)
		norm_txt += str(b) + ";"
	norm_txt += str(FIELD.to_json_carves(FIELD.normalize_carves(carves2)))
	_p("statique normalise %s" % _hs(norm_txt))
	_p("DONE")
	quit(0)
