extends RefCounted

## Constantes partagées de MapEditorConstruction (V3) : styles de toits,
## dallages, clôtures, mobilier, tracé organique, géométrie des murs.
##
## Extraites de `map_editor_construction.gd` ; la façade les réexpose en
## constantes/alias (`ConstructionScript.ROOF_STYLES`, …).

const ROOF_STYLES := [
	{"label": "Tuiles (2 pans)", "path": "res://assets/objects3d/buildings/toit_2pentes.glb"},
	{"label": "Chaume", "path": "res://assets/objects3d/buildings/toit_chaume.glb"},
	{"label": "Croupe", "path": "res://assets/objects3d/buildings/toit_croupe.glb"},
	{"label": "Appentis", "path": "res://assets/objects3d/buildings/toit_appentis.glb"},
]
const FLOOR_MATERIALS := [
	{"label": "Pierre", "id": 2}, {"label": "Terre", "id": 1},
	{"label": "Herbe", "id": 0}, {"label": "Sable", "id": 4}, {"label": "Neige", "id": 3},
]
const FENCE_STYLES := [
	{"label": "Barrière", "path": "res://assets/objects3d/props/barriere.glb"},
	{"label": "Clôture basse", "path": "res://assets/objects3d/props/cloture_basse.glb"},
	{"label": "Palissade", "path": "res://assets/objects3d/props/palissade.glb"},
]
const ORGANIC_STYLES := [
	{"label": "Mur 3D", "path": "res://assets/objects3d/buildings/mur.glb"},
	{"label": "Clôture basse", "path": "res://assets/objects3d/props/cloture_basse.glb"},
	{"label": "Palissade", "path": "res://assets/objects3d/props/palissade.glb"},
	{"label": "Barrière", "path": "res://assets/objects3d/props/barriere.glb"},
]
const FURNITURE_PRESETS := [	{"id": "salle", "label": "Salle commune", "items": [
		["table_tabourets", 0.0, 0.0, 0.0], ["banc", 1.9, 0.7, 90.0],
		["tonneau", -1.7, 0.8, 0.0], ["tapis", 0.0, 1.5, 0.0],
	]},
	{"id": "chambre", "label": "Chambre", "items": [
		["lit", 0.0, 0.0, 0.0], ["caisse", 1.6, 0.6, 0.0], ["tapis", -1.2, 1.0, 0.0],
	]},
	{"id": "comptoir", "label": "Comptoir", "items": [
		["comptoir", 0.0, 0.0, 0.0], ["tonneau", -1.5, 0.8, 0.0],
		["tonneau_couche", 1.5, 0.8, 20.0], ["banniere", 0.0, -1.4, 0.0],
	]},
	{"id": "campement", "label": "Campement", "items": [
		["botte_foin", 0.0, 0.0, 0.0], ["tas_de_bois", 1.4, 0.6, 0.0],
		["banc", -1.3, 0.7, 90.0], ["tonneau", 0.2, 1.5, 0.0],
	]},
]
const WALL_ASSET := "res://assets/objects3d/buildings/mur.glb"
const WALL_CORNER_ASSET := "res://assets/objects3d/buildings/mur_coin.glb"
const WALL_SNAP_RADIUS := 0.85
const WALL_JOIN_EPS := 0.4
const WALL_MIN_LENGTH := 0.5
const WALL_MIN_SEGMENT := 0.4
const STACK_EPSILON := 0.012
const WALL_MAX_SEGMENT := 120.0
