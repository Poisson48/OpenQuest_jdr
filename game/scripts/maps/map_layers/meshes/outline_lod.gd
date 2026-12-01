extends RefCounted

## Outline d'encre / LOD de distance de la couche `MapMeshes3D`.
##
## Extrait de `map_meshes_3d.gd` (V2, round 8) : la coque `*_outline` du
## pipeline Blender ne doit JAMAIS projeter d'ombre (elle assombrirait l'objet
## et le sol), et les petits décors (végétation, props) sont culled par
## distance sur les grandes cartes. Aucun état : helpers statiques.

## Fragments d'asset considérés comme occultables (murs/bâtiments entre la
## caméra et le personnage) — cf. l'estompage d'occlusion de la couche.
const OCCLUDABLE_FRAGMENTS: Array = [
	"mur", "maison", "tour", "forge", "chapelle", "grange", "ecurie", "manoir",
	"marche", "toit",
]


## Vrai pour la coque d'encre inversée du pipeline Blender (`<nom>_outline`) :
## elle ne doit JAMAIS projeter d'ombre.
static func is_outline_node(node: Node) -> bool:
	return str(node.name).to_lower().contains("outline")


## Culling de distance pour les grandes cartes (récursif sur la scène).
static func set_visibility_range(node: Node, distance: float) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).visibility_range_end = distance
		(node as GeometryInstance3D).visibility_range_end_margin = 5.0
	for child in node.get_children():
		set_visibility_range(child, distance)


static func is_occludable_asset(asset: String) -> bool:
	for fragment in OCCLUDABLE_FRAGMENTS:
		if asset.contains(fragment):
			return true
	return false
