extends RefCounted

## Définitions partagées de MapEditDocument (V1) : types de delta,
## kinds, visages/labels, clés de méta et matières de sol.
##
## Extraites de `map_edit_document.gd` ; la façade les réexpose en
## constantes (API `MapEditDocument.KIND_*` conservée).

const MAX_HISTORY := 120
const D_ELEM_ADD := "elem_add"
const D_ELEM_DEL := "elem_del"
const D_ELEM_MOD := "elem_mod"
const D_META := "meta"
const D_TILES := "tiles"
const D_TERRAIN := "terrain"
const D_TERRAIN_MATERIAL := "terrain_material"
const D_CARVE := "carve"
const D_SCULPT := "sculpt"
const D_WATER_BODY := "water_body"
const D_FOG := "fog"
const D_LIGHT_REVEAL := "light_reveal"
const D_ORDER := "order"
const KIND_TOKEN := "token"
const KIND_MARKER := "marker"
const KIND_EFFECT := "effect"
const KIND_ZONE := "zone"
const KIND_PLATFORM := "platform"
const KIND_OVERLAY := "overlay"
const KIND_WALL := "wall"
const KIND_NOTE := "note"
const KIND_LIGHT := "light"
const KIND_LINK := "link"
const KIND_AREA := "area"
const KIND_PROP := "prop"
const KIND_MESH := "mesh"
const ALL_KINDS := [
	KIND_TOKEN, KIND_MARKER, KIND_EFFECT, KIND_ZONE, KIND_PLATFORM,
	KIND_OVERLAY, KIND_WALL, KIND_NOTE, KIND_LIGHT, KIND_LINK, KIND_AREA,
	KIND_PROP, KIND_MESH,
]
const KIND_ICONS := {
	KIND_TOKEN: "🧍", KIND_MARKER: "📍", KIND_EFFECT: "✨", KIND_ZONE: "⭕",
	KIND_PLATFORM: "🟫", KIND_OVERLAY: "🖼", KIND_WALL: "🧱", KIND_NOTE: "📝",
	KIND_LIGHT: "💡", KIND_LINK: "🌀", KIND_AREA: "🏠", KIND_PROP: "🏚",
	KIND_MESH: "🧊",
}
const KIND_LABELS := {
	KIND_TOKEN: "Token", KIND_MARKER: "Marqueur", KIND_EFFECT: "Effet",
	KIND_ZONE: "Zone", KIND_PLATFORM: "Plateforme", KIND_OVERLAY: "Calque image",
	KIND_WALL: "Mur", KIND_NOTE: "Note MJ", KIND_LIGHT: "Lumière",
	KIND_LINK: "Passage", KIND_AREA: "Lieu", KIND_PROP: "Décor",
	KIND_MESH: "Objet 3D",
}
const DEFAULT_DISPLAY := {
	"rotation": 0.0,
	"mirrorH": false,
	"mirrorV": false,
	"scale": 1.0,
	"opacity": 1.0,
	"tint": "",
	"colorize": 0.0,
	"brightness": 0.0,
	"contrast": 0.0,
	"saturation": 0.0,
}
const META_KEYS := [
	"title", "description", "width", "height", "grid", "fogEnabled",
	"perspective", "lighting", "atmosphere", "backgroundImage",
	"backgroundImageNight", "backgroundTransform", "scenarioId", "roster",
	"mapKind", "measure", "renderStyle", "status",
]
const MATERIAL_GRASS := 0
const MATERIAL_DIRT := 1
const MATERIAL_STONE := 2
const MATERIAL_SNOW := 3
const MATERIAL_SAND := 4
