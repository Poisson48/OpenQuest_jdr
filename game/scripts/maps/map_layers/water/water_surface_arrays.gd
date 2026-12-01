extends RefCounted

## Module extrait de `MapWater3D` : assemblage des tableaux de surface (ruban d'eau, brume).
##
## Accès à l'état partagé et aux helpers de la façade via `_w` (référence au
## nœud `MapWater3D`). Aucune reformulation : le code est déplacé tel quel,
## seules les références aux membres sont qualifiées.

const WaterConfig := preload("res://scripts/maps/map_layers/water/water_config.gd")
const TerrainCarveField := preload("res://scripts/maps/terrain/terrain_carve_field.gd")

## Façade `MapWater3D` (état partagé, helpers non extraits).
var _w

func _init(layer) -> void:
	_w = layer


## Tableaux vides d'une surface (accumulateur des quads).
func _empty_surface_arrays() -> Dictionary:
	return {
		"verts": PackedVector3Array(), "normals": PackedVector3Array(),
		"uvs": PackedVector2Array(), "uv2s": PackedVector2Array(),
		"colors": PackedColorArray(), "indices": PackedInt32Array(),
	}


## Ajoute un quad (4 coins : centre + demi-largeur latérale) à une surface.
## `fades` porte l'OPACITÉ par sommet (canal R de la couleur de sommet, lue
## par le shader d'eau) : 1.0 partout sauf aux extrémités à fondre.
## `foam_fades` porte la MOUSSE DE RIVE par sommet (canal VERT) : 1.0 là où
## le terrain referme la nappe (berge, tranchée), atténué sur les bords
## libres (bandes pâles échelonnées sinon) — vide = 1.0 partout.
## `tip_fades` porte le MASQUE DE POINTE par sommet (canal BLEU, finition CS2) :
## 1.0 au nez effilé du ruban, 0.0 au cœur du chenal — le shader d'eau s'en
## sert pour éteindre l'alpha des pointes vues de très haut. Vide = 0 partout.
## NOTE Godot : un PackedArray sorti d'un Dictionary est **copié** par `as` ou
## par un `var` typé — on mutte donc toujours via `s["..."]` directement.
func _append_quad(s: Dictionary, centers: Array, sides: Array, uvs: Array,
		normal: Vector3, cell: float, inv_w: float, inv_h: float,
		fades: Array = [1.0, 1.0, 1.0, 1.0],
		foam_fades: Array = [],
		tip_fades: Array = []) -> void:
	var base: int = s["verts"].size()
	for k in range(4):
		var c: Vector3 = centers[k]
		var sd: Vector2 = sides[k]
		var v = Vector3((c.x + sd.x) * cell, c.y * cell, (c.z + sd.y) * cell)
		s["verts"].append(v)
		s["normals"].append(normal)
		s["uvs"].append(uvs[k])
		s["uv2s"].append(Vector2(v.x * inv_w, v.z * inv_h))
		var fade = clampf(float(fades[k]), 0.0, 1.0)
		var foam_gate = 1.0
		if k < foam_fades.size():
			foam_gate = clampf(float(foam_fades[k]), 0.0, 1.0)
		var tip = 0.0
		if k < tip_fades.size():
			tip = clampf(float(tip_fades[k]), 0.0, 1.0)
		s["colors"].append(Color(fade, foam_gate, tip, 1.0))
	s["indices"].append_array(PackedInt32Array([
		base, base + 2, base + 1, base + 1, base + 2, base + 3]))


func _finish_surface_arrays(s: Dictionary) -> Array:
	if s["indices"].is_empty():
		return []
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = s["verts"]
	arrays[Mesh.ARRAY_NORMAL] = s["normals"]
	arrays[Mesh.ARRAY_TEX_UV] = s["uvs"]
	arrays[Mesh.ARRAY_TEX_UV2] = s["uv2s"]
	arrays[Mesh.ARRAY_COLOR] = s["colors"]
	arrays[Mesh.ARRAY_INDEX] = s["indices"]
	return arrays


## Accumulateur d'une surface de brume (quads indépendants, unshaded).
func _empty_mist_surface() -> Dictionary:
	return {
		"verts": PackedVector3Array(), "normals": PackedVector3Array(),
		"uvs": PackedVector2Array(), "indices": PackedInt32Array(),
	}


## Ajoute un quad de BRUME (coins en CASES, multipliés par `cell`). L'ordre des
## coins suit celui des surfaces d'eau : [bas-gauche, bas-droite, haut-gauche,
## haut-droite] ; UV.v = 0 au contact (pied), 1 au sommet / au loin — c'est `v`
## qui porte la dissipation avec la hauteur dans le shader.
func _append_mist_quad(s: Dictionary, corners: Array, normal: Vector3,
		cell: float) -> void:
	if corners.size() < 4:
		return
	var uvs: Array = [
		Vector2(0.0, 0.0), Vector2(1.0, 0.0),
		Vector2(0.0, 1.0), Vector2(1.0, 1.0),
	]
	var base: int = s["verts"].size()
	for k in range(4):
		var c: Vector3 = corners[k]
		s["verts"].append(Vector3(c.x * cell, c.y * cell, c.z * cell))
		s["normals"].append(normal)
		s["uvs"].append(uvs[k])
	s["indices"].append_array(PackedInt32Array([
		base, base + 2, base + 1, base + 1, base + 2, base + 3]))


## Finalise un maillage de brume (null si aucune chute/quad).
func _finish_mist_surface(s: Dictionary) -> ArrayMesh:
	if s["indices"].is_empty():
		return null
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = s["verts"]
	arrays[Mesh.ARRAY_NORMAL] = s["normals"]
	arrays[Mesh.ARRAY_TEX_UV] = s["uvs"]
	arrays[Mesh.ARRAY_INDEX] = s["indices"]
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
