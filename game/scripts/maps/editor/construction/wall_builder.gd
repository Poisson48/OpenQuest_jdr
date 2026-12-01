extends RefCounted

## Murs 3D continus : aimantation réseau, plan de rangée, coins L, jonctions, chaîne de modules.
##
## Module extrait de `map_editor_construction.gd` (V3) : reçoit
## l'éditeur (`_ed`) via `setup` et opère comme l'ancien code.

const ConstructionDefs := preload("res://scripts/maps/editor/construction/construction_defs.gd")
const DocumentScript := preload("res://scripts/maps/editor/map_edit_document.gd")

var _ed

func setup(editor, _opts = null) -> void:
	_ed = editor

func _create_wall(from: Vector2, to: Vector2) -> void:
	var delta = to - from
	var length = delta.length()
	if length < 0.4:
		return
	var id: String = _ed.doc.add_element({
		"x": (from.x + to.x) * 0.5, "y": (from.y + to.y) * 0.5,
		"w": length, "h": 0.25,
		"height": 1.4,
		"color": "#4a423a",
		"blocksSight": true,
		"label": "Mur",
		"layer": 2,
		"display": {"rotation": rad_to_deg(delta.angle())},
	}, DocumentScript.KIND_WALL, "Mur")
	_ed.doc.select_only(id)


func _is_wall_mesh(elem: Dictionary) -> bool:
	if str(elem.get("kind", "")) != DocumentScript.KIND_MESH:
		return false
	return str(elem.get("asset", "")).ends_with("mur.glb")


func _wall_length(elem: Dictionary) -> float:
	var length = float(elem.get("sizeX", 0.0))
	if length > 0.0:
		return length
	return maxf(0.5, _ed._construction._mesh_bounds_cells(str(elem.get("asset", ConstructionDefs.WALL_ASSET)), 1.0).x)


func _wall_rotation_rad(elem: Dictionary) -> float:
	var display: Dictionary = elem.get("display", {}) if elem.get("display") is Dictionary else {}
	return deg_to_rad(float(display.get("rotation", 0.0)))


func _wall_endpoints(elem: Dictionary) -> Array:
	var center = Vector2(float(elem.get("x", 0.0)), float(elem.get("y", 0.0)))
	var rad = _wall_rotation_rad(elem)
	var along = Vector2(cos(rad), sin(rad))
	var half = _wall_length(elem) * 0.5
	return [center - along * half, center + along * half]


func _snap_wall_point(point: Vector2, exclude_ids: Array = []) -> Dictionary:
	var best = {
		"point": point, "kind": "free", "id": "",
		"wall": {}, "host_dir": Vector2.ZERO,
	}
	var best_distance = ConstructionDefs.WALL_SNAP_RADIUS
	for elem_variant in _ed.doc.elements_sorted():
		var elem: Dictionary = elem_variant
		if not _is_wall_mesh(elem):
			continue
		var elem_id = str(elem.get("id", ""))
		if exclude_ids.has(elem_id):
			continue
		var center = Vector2(float(elem.get("x", 0.0)), float(elem.get("y", 0.0)))
		var rad = _wall_rotation_rad(elem)
		var along = Vector2(cos(rad), sin(rad))
		# 1) Extrémité : prolongement (aligné) ou coin L (changement de direction).
		for endpoint_variant in _wall_endpoints(elem):
			var endpoint: Vector2 = endpoint_variant
			var distance = point.distance_to(endpoint)
			if distance < best_distance:
				best_distance = distance
				var host_dir = along if (center - endpoint).dot(along) >= 0.0 else -along
				best = {
					"point": endpoint, "kind": "endpoint", "id": elem_id,
					"wall": elem, "host_dir": host_dir,
				}
		# 2) Flanc : jonction en T (le point tombe sur la ligne médiane du mur).
		var half_length = _wall_length(elem) * 0.5
		var offset = point - center
		var along_offset = clampf(offset.dot(along), -half_length, half_length)
		var side_point = center + along * along_offset
		var side_distance = point.distance_to(side_point)
		if side_distance < best_distance:
			best_distance = side_distance
			best = {
				"point": side_point, "kind": "side", "id": elem_id,
				"wall": elem, "host_dir": along,
			}
	return best


func _snap_wall_endpoint(point: Vector2) -> Vector2:
	return _snap_wall_point(point).get("point", point)


func _wall_chain_plan(from: Vector2, to: Vector2) -> Dictionary:
	var snap_from = _snap_wall_point(from)
	var snap_to = _snap_wall_point(to)
	var a: Vector2 = snap_from.get("point", from)
	var b: Vector2 = snap_to.get("point", to)
	var delta = b - a
	var total = delta.length()
	var bounds = _ed._construction._mesh_bounds_cells(ConstructionDefs.WALL_ASSET, 1.0)
	var nominal = maxf(1.0, bounds.x)
	var plan = {
		"valid": total >= ConstructionDefs.WALL_MIN_LENGTH,
		"from": a, "to": b, "delta": delta, "total": total,
		"count": 1, "segment_len": total,
		"nominal_len": nominal, "depth": maxf(0.3, bounds.z),
		"rotation": rad_to_deg(atan2(delta.y, delta.x)),
		"start_snap": str(snap_from.get("kind", "free")),
		"end_snap": str(snap_to.get("kind", "free")),
		"start_wall": snap_from.get("wall", {}),
		"end_wall": snap_to.get("wall", {}),
		"start_host_dir": snap_from.get("host_dir", Vector2.ZERO),
		"end_host_dir": snap_to.get("host_dir", Vector2.ZERO),
	}
	if not bool(plan["valid"]):
		return plan
	var count = maxi(1, int(round(total / nominal)))
	plan["count"] = count
	plan["segment_len"] = total / float(count)
	return plan


func _wall_chain_corner_specs(plan: Dictionary) -> Array:
	var specs: Array = []
	if not bool(plan.get("valid", false)):
		return specs
	var delta: Vector2 = plan.get("delta", Vector2.ZERO)
	if delta.length() < 0.001:
		return specs
	var axis = delta.normalized()
	if str(plan.get("start_snap", "")) == "endpoint" and not (plan.get("start_wall", {}) as Dictionary).is_empty():
		var start_dir: Vector2 = plan.get("start_host_dir", Vector2.ZERO)
		if start_dir.length() > 0.1 and absf(axis.dot(start_dir)) < 0.5:
			specs.append({"point": plan["from"], "dir_a": axis, "dir_b": start_dir})
	if str(plan.get("end_snap", "")) == "endpoint" and not (plan.get("end_wall", {}) as Dictionary).is_empty():
		var end_dir: Vector2 = plan.get("end_host_dir", Vector2.ZERO)
		if end_dir.length() > 0.1 and absf(axis.dot(end_dir)) < 0.5:
			specs.append({"point": plan["to"], "dir_a": -axis, "dir_b": end_dir})
	return specs


func _wall_corner_rotation(dir_a: Vector2, dir_b: Vector2) -> float:
	var candidates: Array = [0.0, 90.0, 180.0, 270.0]
	if dir_a.length() > 0.01:
		candidates.append(rad_to_deg(atan2(-dir_a.y, -dir_a.x)))
	if dir_b.length() > 0.01:
		candidates.append(rad_to_deg(atan2(-dir_b.y, -dir_b.x)))
	var best_rotation = 0.0
	var best_score = -10.0
	for candidate_variant in candidates:
		var rotation = float(candidate_variant)
		var rad = deg_to_rad(rotation)
		var arm_x = Vector2(-1.0, 0.0).rotated(rad)
		var arm_y = Vector2(0.0, -1.0).rotated(rad)
		var score = maxf(arm_x.dot(dir_a) + arm_y.dot(dir_b),
			arm_x.dot(dir_b) + arm_y.dot(dir_a))
		if score > best_score:
			best_score = score
			best_rotation = rotation
	return best_rotation


func _add_wall_junction_corner(point: Vector2, dir_a: Vector2, dir_b: Vector2,
		elevation: float = 0.0) -> String:
	for elem_variant in _ed.doc.elements_sorted():
		var elem: Dictionary = elem_variant
		if str(elem.get("kind", "")) != DocumentScript.KIND_MESH:
			continue
		if not str(elem.get("asset", "")).ends_with("mur_coin.glb"):
			continue
		var center = Vector2(float(elem.get("x", 0.0)), float(elem.get("y", 0.0)))
		if center.distance_to(point) <= 0.2 \
				and absf(float(elem.get("elevation", 0.0)) - elevation) <= 0.05:
			return str(elem.get("id", ""))
	var bounds = _ed._construction._mesh_bounds_cells(ConstructionDefs.WALL_CORNER_ASSET, 1.0)
	return _ed.doc.add_element({
		"x": point.x, "y": point.y,
		"w": bounds.x, "h": bounds.z,
		"sizeX": bounds.x, "sizeY": _ed._wall_height, "sizeZ": bounds.z,
		"asset": ConstructionDefs.WALL_CORNER_ASSET,
		"elevation": elevation, "followTerrain": true, "tiltToTerrain": false,
		"label": "Coin de mur 3D", "layer": 1,
		"display": {"rotation": _wall_corner_rotation(dir_a, dir_b), "scale": 1.0},
	}, DocumentScript.KIND_MESH, "Coin de mur 3D")


func _update_wall_draw_status(from: Vector2, to: Vector2) -> void:
	var plan = _wall_chain_plan(from, to)
	if not bool(plan.get("valid", false)):
		_ed._set_status("Mur 3D : tracé trop court (%.2f case)." % (to - from).length())
		return
	var snaps: Array = []
	if str(plan.get("start_snap", "free")) != "free":
		snaps.append("accroche départ")
	if str(plan.get("end_snap", "free")) != "free":
		snaps.append("accroche fin")
	var corners = _wall_chain_corner_specs(plan)
	var extra = ""
	if not snaps.is_empty():
		extra += " · " + ", ".join(snaps)
	if not corners.is_empty():
		extra += " · coin L"
	_ed._set_status("Mur 3D : %d segment(s) de %.2f · hauteur %.2f%s" % [
		int(plan["count"]), float(plan["segment_len"]), _ed._wall_height, extra])


func _wall_segment_overlaps(center: Vector2, rotation_deg: float, length: float,
		height: float = -1.0) -> bool:
	var rad = deg_to_rad(rotation_deg)
	var axis = Vector2(cos(rad), sin(rad))
	for elem_variant in _ed.doc.elements_sorted():
		var elem: Dictionary = elem_variant
		if not _is_wall_mesh(elem):
			continue
		if height >= 0.0 and absf(float(elem.get("sizeY", 0.0)) - height) > 0.05:
			continue
		var other_axis = Vector2(cos(_wall_rotation_rad(elem)), sin(_wall_rotation_rad(elem)))
		if absf(other_axis.dot(axis)) < 0.98:
			continue
		var other_center = Vector2(float(elem.get("x", 0.0)), float(elem.get("y", 0.0)))
		var offset = center - other_center
		var along = offset.dot(axis)
		var perpendicular = absf(offset.dot(Vector2(-axis.y, axis.x)))
		if perpendicular > 0.2:
			continue
		var other_length = _wall_length(elem)
		var overlap = minf(along + length * 0.5, other_length * 0.5) \
			- maxf(along - length * 0.5, -other_length * 0.5)
		if overlap > 0.2:
			return true
	return false


func _create_mesh_wall_smooth(from: Vector2, to: Vector2, elevation: float = 0.0) -> void:
	var plan = _wall_chain_plan(from, to)
	if not bool(plan.get("valid", false)):
		_ed._set_status("Tracé de mur trop court.")
		return
	var total = float(plan["total"])
	var depth = float(plan["depth"])
	var rotation = float(plan["rotation"])
	var start: Vector2 = plan["from"]
	var end: Vector2 = plan["to"]
	var center = (start + end) * 0.5
	_ed.doc.begin_transaction()
	var id: String = _ed.doc.add_element({
		"x": center.x, "y": center.y,
		"w": total, "h": depth,
		"sizeX": total, "sizeY": _ed._wall_height, "sizeZ": depth,
		"asset": ConstructionDefs.WALL_ASSET,
		"elevation": elevation, "followTerrain": true, "tiltToTerrain": false,
		"label": "Mur 3D", "layer": 1,
		"display": {"rotation": rotation, "scale": 1.0},
	}, DocumentScript.KIND_MESH, "Mur 3D")
	var ids: Array = [id]
	for corner_variant in _wall_chain_corner_specs(plan):
		var corner: Dictionary = corner_variant
		var corner_id = _add_wall_junction_corner(
			corner["point"], corner["dir_a"], corner["dir_b"], elevation)
		if not corner_id.is_empty() and not ids.has(corner_id):
			ids.append(corner_id)
	_ed.doc.set_selection(ids)
	_ed.doc.commit_transaction()
	_ed._set_status("Mur 3D lissé : %.2f case(s) · hauteur %.2f." % [total, _ed._wall_height])


func _create_mesh_wall_chain(from: Vector2, to: Vector2) -> void:
	var plan = _wall_chain_plan(from, to)
	if not bool(plan.get("valid", false)):
		_ed._set_status("Tracé de mur trop court.")
		return
	var segment_len = float(plan["segment_len"])
	var depth = float(plan["depth"])
	var rotation = float(plan["rotation"])
	var count = int(plan["count"])
	var start: Vector2 = plan["from"]
	var delta: Vector2 = plan["to"] - start
	var ids: Array = []
	var skipped = 0
	_ed.doc.begin_transaction()
	for index in range(count):
		var t = (float(index) + 0.5) / float(count)
		var pos = start + delta * t
		if _wall_segment_overlaps(pos, rotation, segment_len, _ed._wall_height):
			skipped += 1
			continue
		var id: String = _ed.doc.add_element({
			"x": pos.x, "y": pos.y,
			"w": segment_len, "h": depth,
			"sizeX": segment_len, "sizeY": _ed._wall_height, "sizeZ": depth,
			"asset": ConstructionDefs.WALL_ASSET,
			"elevation": 0.0, "followTerrain": true, "tiltToTerrain": false,
			"label": "Mur 3D", "layer": 1,
			"display": {"rotation": rotation, "scale": 1.0},
		}, DocumentScript.KIND_MESH, "Mur 3D")
		ids.append(id)
	var corner_specs = _wall_chain_corner_specs(plan)
	for corner_variant in corner_specs:
		var corner: Dictionary = corner_variant
		var corner_id = _add_wall_junction_corner(
			corner["point"], corner["dir_a"], corner["dir_b"])
		if not corner_id.is_empty() and not ids.has(corner_id):
			ids.append(corner_id)
	_ed.doc.set_selection(ids)
	_ed.doc.commit_transaction()
	var parts: Array = ["%d segment(s)" % (count - skipped)]
	if not corner_specs.is_empty():
		parts.append("%d coin(s) L" % corner_specs.size())
	if skipped > 0:
		parts.append("%d déjà posé(s)" % skipped)
	_ed._set_status("Mur 3D : %s · hauteur %.2f." % [" · ".join(parts), _ed._wall_height])

