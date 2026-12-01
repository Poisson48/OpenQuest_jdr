extends RefCounted

## Utilitaires polyligne (découpe, point à distance) partagés par les ouvertures.
##
## Module extrait de `map_editor_construction.gd` (V3) : reçoit
## l'éditeur (`_ed`) via `setup` et opère comme l'ancien code.

const ConstructionDefs := preload("res://scripts/maps/editor/construction/construction_defs.gd")

var _ed

func setup(editor, _opts = null) -> void:
	_ed = editor

func _slice_polyline(points: Array, start: float, end: float) -> Array:
	if end <= start:
		return []
	var out: Array = []
	var walked = 0.0
	for i in range(points.size() - 1):
		var a: Vector2 = points[i]
		var b: Vector2 = points[i + 1]
		var seg_len = a.distance_to(b)
		if seg_len < 0.0001:
			continue
		var s0 = walked
		var s1 = walked + seg_len
		var from = maxf(start, s0)
		var to = minf(end, s1)
		if to > from:
			var p0 = a.lerp(b, (from - s0) / seg_len)
			var p1 = a.lerp(b, (to - s0) / seg_len)
			if out.is_empty() or (out[out.size() - 1] as Vector2).distance_to(p0) > 0.001:
				out.append(p0)
			out.append(p1)
		walked = s1
	return out


func _point_on_polyline(points: Array, distance: float) -> Vector2:
	var walked = 0.0
	for i in range(points.size() - 1):
		var a: Vector2 = points[i]
		var b: Vector2 = points[i + 1]
		var seg_len = a.distance_to(b)
		if distance <= walked + seg_len:
			return a.lerp(b, clampf((distance - walked) / maxf(0.0001, seg_len), 0.0, 1.0))
		walked += seg_len
	return points[points.size() - 1]

