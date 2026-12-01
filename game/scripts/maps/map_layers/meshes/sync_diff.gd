extends RefCounted

## Diff de synchro de la couche `MapMeshes3D` (phase 4b).
##
## Extrait de `map_meshes_3d.gd` (V2, round 8) : décide, entre l'état mémorisé
## d'un objet et la nouvelle entrée du document, si le nœud 3D peut être RÉUTILISÉ
## (simple repositionnement) ou s'il doit être reconstruit. La parité
## ciblé↔rebuild (`editor_commit_perf_test`) dépend de ces deux fonctions.
## Aucun état : helpers statiques.

## Champs dont un changement ne modifie QUE la pose de l'objet (transform,
## ombre de contact) : un nœud peut être réutilisé et seulement repositionné.
## Toute autre clé (asset, seed, dimensions, matériau, points de chemin…)
## exige une reconstruction du nœud.
const POSE_KEYS: Array = [
	"x", "y", "elevation", "display", "followTerrain", "tiltToTerrain",
	"zOrder", "note", "terrain_restore",
]


## Signature des champs de POSE (hors géométrie) : deux entrées de même signature
## se distinguent par la seule transform → simple repositionnement du nœud.
static func pose_signature(entry: Dictionary) -> String:
	var subset: Dictionary = {}
	for key in POSE_KEYS:
		subset[key] = entry.get(key)
	return JSON.stringify(subset)


## Un nœud est réutilisable si son asset est identique ET si toutes les clés
## modifiées sont des clés de pose. Sinon on reconstruit (parité avec
## `configure()`, qui repart de zéro).
static func can_reuse(previous: Dictionary, mesh: Dictionary) -> bool:
	if previous.is_empty():
		return false
	if str(previous.get("asset", "")) != str(mesh.get("asset", "")):
		return false
	var keys: Dictionary = {}
	for key in previous.keys():
		keys[key] = true
	for key in mesh.keys():
		keys[key] = true
	for key_variant in keys.keys():
		var key := str(key_variant)
		if key == "id" or key in POSE_KEYS:
			continue
		if previous.get(key) != mesh.get(key):
			return false
	return true
