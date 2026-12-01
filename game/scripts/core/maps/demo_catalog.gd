extends RefCounted

## Cartes de démo (phase 2.8c du refactor) — **données pures**, extraites de
## `game/scripts/autoload/map_data.gd`.
##
## Contenu : catalogue des cartes de démonstration (Valbois village + place,
## cimetière de Brumeval, Cité des Saules) et leurs helpers de données (PNJ,
## lieux, décors, relief). Aucun autoload ni `Node` : les quelques helpers de
## `MapData` sont injectés dans le dictionnaire `deps`, et l'I/O (lecture des
## images, import vers `user://`, affectation de `MapData.maps`, sauvegarde)
## reste dans `MapData`.
##
## Les corps de fonctions sont copiés à l'identique depuis MapData : mêmes ids,
## mêmes clés, même ordre d'insertion, même comportement.
##
## Contrat de `deps` (rempli par `MapData._build_demo_catalog`) :
##   ensure_schema: Callable         -> MapData.ensure_map_schema
##   grid_config: Callable           -> MapData.get_grid_config
##   lighting_config: Callable       -> MapData.get_lighting_config
##   character_sprite_path: Callable -> MapData.get_character_sprite_path(role, label)
##   is_usable_sprite: Callable      -> MapData.is_usable_sprite(path)
##   build_plan: Callable            -> ProceduralCity.generate(w, h, seed, density)
##   build_elements: Callable        -> ProceduralCity.build_city_elements(plan, w, h)
##   schema_version: int             -> MapData.SCHEMA_VERSION
##   render_mode_complex: String     -> MapData.RENDER_MODE_COMPLEX
##   material_grass: int             -> MapData.MATERIAL_GRASS
##   material_sand: int              -> MapData.MATERIAL_SAND
##   material_sand: int              -> MapData.deps["material_sand"]

const MapSchema := preload("res://scripts/core/maps/map_schema.gd")

const DEMO_MAP_IDS := ["demo-valbois-village", "demo-valbois-place", "demo-crypte-brumeval",
	"demo-cite-skyline", "demo-village-simple", "demo-valbois-monde",
	"demo-auberge-simple", "demo-valbois-illustre"]
const VILLAGE_PNG := "res://assets/maps/valbois_village.png"
const PLACE_PNG := "res://assets/maps/place_du_marche.png"
const VILLAGE_NIGHT_PNG := "res://assets/maps/valbois_village_night.png"
const PLACE_NIGHT_PNG := "res://assets/maps/place_du_marche_night.png"

const CITE_DEMO_ID := "demo-cite-skyline"
const CITE_DEMO_SEED := 20261112
const CITE_DEMO_WIDTH := 44
const CITE_DEMO_HEIGHT := 32


# ---------------------------------------------------------------------------
# Cartes principales
# ---------------------------------------------------------------------------

## Cimetière de Brumeval — le schéma est normalisé par l'appelant (`MapData`),
## comme avant l'extraction.
static func brumeval_cemetery_map(deps: Dictionary) -> Dictionary:
	var w := 16
	var h := 12
	var tiles := brumeval_cemetery_tiles(w, h)
	var tokens: Array = []
	for npc in brumeval_on_map_npcs():
		var image: String = deps["character_sprite_path"].call(str(npc.role), str(npc.name))
		var tok := {
			"id": "tok-npc-%s" % str(npc.id),
			"x": float(npc.x),
			"y": float(npc.y),
			"kind": "npc",
			"markerType": "npc",
			"label": str(npc.name),
			"role": str(npc.role),
			"scale": 1.0,
		}
		if not image.is_empty():
			tok["image"] = image
		tokens.append(tok)
	var door := "res://data/props/objects/porte_bois.png"
	var props: Array = brumeval_cemetery_props(deps)
	if deps["is_usable_sprite"].call(door):
		props.append(map_prop("prop-porte", door, 1.0, 5.0, 1.15, 1.35))
	return {
		"id": "demo-crypte-brumeval",
		"title": "Brumeval — Cimetière",
		"description": "Cimetière villageois de la quête « La Crypte Oubliée ».",
		"scenarioId": "demo-crypte",
		"renderMode": MapSchema.RENDER_MODE_SIMPLE,
		"mapKind": "local",
		"roster": "general",
		"parentMapId": "",
		"width": w,
		"height": h,
		"tiles": tiles,
		"markers": [],
		"locationLinks": [],
		"props": props,
		"areas": [
			{
				"id": "area-exit-village",
				"x": 1.0, "y": 5.0, "w": 1.2, "h": 1.2,
				"label": "",
				"category": "exit",
				"icon": "",
				"showCallout": false,
				"targetMapId": "",
			},
			{
				"id": "area-crypte",
				"x": 10.5, "y": 3.0, "w": 2.4, "h": 2.2,
				"label": "",
				"category": "poi",
				"icon": "",
				"showCallout": false,
				"targetMapId": "",
			},
		],
		"fogEnabled": false,
		"playDefaults": {
			"tokens": tokens,
			"effects": [], "zones": [], "fogRevealed": [], "lightRevealed": [], "viewState": {},
		},
	}

## Village de Valbois (carte illustrée : lieux, tokens Kael + PNJ).
static func valbois_village(cells: Vector2i, deps: Dictionary) -> Dictionary:
	var village: Dictionary = deps["ensure_schema"].call({
		"id": "demo-valbois-village",
		"title": "Valbois — Village de l'Ouest",
		"description": "Carte complexe illustrée — cliquez la Place du Marché pour zoomer.",
		"roster": "general",
		"mapKind": "local",
		"renderMode": deps["render_mode_complex"],
		"renderStyle": "2.5d",
		"scenarioId": "demo-valbois",
		"width": cells.x,
		"height": cells.y,
		"tiles": [],
		"markers": [],
		"locationLinks": [],
		"areas": valbois_village_areas(cells),
		"fogEnabled": false,
		"parentMapId": "",
		"schemaVersion": deps["schema_version"],
	})
	var tiles_v: Array = []
	tiles_v.resize(cells.x * cells.y)
	tiles_v.fill("grass")
	village["tiles"] = tiles_v
	var grid_v: Dictionary = deps["grid_config"].call(village).duplicate(true)
	grid_v["show"] = false
	village["grid"] = grid_v
	village["atmosphere"] = {"enabled": false, "tint": "#1a1410", "opacity": 0.0, "vignette": 0.0}
	village["backgroundImage"] = VILLAGE_PNG
	village["backgroundImageNight"] = VILLAGE_NIGHT_PNG
	var village_light: Dictionary = deps["lighting_config"].call(village).duplicate(true)
	village_light["nightMode"] = false
	village_light["nightAmbient"] = 0.22
	village["lighting"] = village_light
	var village_tokens: Array = [{
		"id": "tok-kael",
		"x": float(cells.x) * 0.28,
		"y": float(cells.y) * 0.38,
		"kind": "member",
		"memberId": "char-kael",
		"label": "Kael",
		"scale": 1.0,
	}]
	for npc in valbois_village_npcs(cells):
		village_tokens.append(valbois_npc_token(deps, npc))
	village["playDefaults"] = {
		"tokens": village_tokens,
		"effects": [], "zones": [], "fogRevealed": [], "lightRevealed": [], "viewState": {},
	}
	return village

## Place du Marché (carte enfant du village de Valbois).
static func valbois_place(cells: Vector2i, deps: Dictionary) -> Dictionary:
	var place: Dictionary = deps["ensure_schema"].call({
		"id": "demo-valbois-place",
		"title": "Place du Marché",
		"description": "Détail de la Place du Marché — tokens, lieux, Kael.",
		"roster": "general",
		"mapKind": "local",
		"renderMode": deps["render_mode_complex"],
		"renderStyle": "2.5d",
		"scenarioId": "demo-valbois",
		"width": cells.x,
		"height": cells.y,
		"tiles": [],
		"markers": [],
		"locationLinks": [],
		"areas": valbois_place_areas(cells),
		"fogEnabled": false,
		"parentMapId": "demo-valbois-village",
		"schemaVersion": deps["schema_version"],
	})
	var tiles_p: Array = []
	tiles_p.resize(cells.x * cells.y)
	tiles_p.fill("floor")
	place["tiles"] = tiles_p
	var grid_p: Dictionary = deps["grid_config"].call(place).duplicate(true)
	grid_p["show"] = false
	place["grid"] = grid_p
	place["atmosphere"] = {"enabled": false, "tint": "#1a1410", "opacity": 0.0, "vignette": 0.0}
	place["backgroundImage"] = PLACE_PNG
	place["backgroundImageNight"] = PLACE_NIGHT_PNG
	var place_light: Dictionary = deps["lighting_config"].call(place).duplicate(true)
	place_light["nightMode"] = false
	place_light["nightAmbient"] = 0.22
	place["lighting"] = place_light
	var place_tokens: Array = [{
		"id": "tok-kael-place",
		"x": float(cells.x) * 0.50,
		"y": float(cells.y) * 0.55,
		"kind": "member",
		"memberId": "char-kael",
		"label": "Kael",
		"scale": 1.0,
	}]
	for npc in valbois_place_npcs(cells):
		place_tokens.append(valbois_npc_token(deps, npc))
	place["playDefaults"] = {
		"tokens": place_tokens,
		"effects": [], "zones": [], "fogRevealed": [], "lightRevealed": [], "viewState": {},
	}
	return place

## Carte vitrine « Cité des Saules » (matérialisée à la construction du catalogue,
## générée à graine fixe par le convertisseur pur de l'éditeur).
static func cite_skyline_map(deps: Dictionary) -> Dictionary:
	var plan: Dictionary = deps["build_plan"].call(CITE_DEMO_WIDTH,
		CITE_DEMO_HEIGHT, CITE_DEMO_SEED, 1.0)
	var built: Dictionary = deps["build_elements"].call(plan,
		CITE_DEMO_WIDTH, CITE_DEMO_HEIGHT)
	# --- Éléments 3D (mêmes champs qu'un document d'éditeur) ------------------
	# L'éditeur normalise les éléments à son chargement (`_ingest`), la session
	# 3D lit directement x/y/w/h/asset/display/elevation. On ne stocke donc que
	# les champs utiles + un id déterministe (le catalogue est reconstruit à
	# chaque démarrage, les ids doivent être stables).
	var meshes: Array = []
	var index := 0
	for entry_variant in built.get("elements", []):
		var entry: Dictionary = entry_variant
		var raw: Dictionary = (entry.get("elem", {}) as Dictionary).duplicate(true)
		if raw.is_empty():
			continue
		raw["id"] = "cite-%04d" % index
		raw["hidden"] = false
		index += 1
		meshes.append(raw)
	# --- Sols : matières peintes par le plan (rues pavées, place, approches) ---
	var terrain: Dictionary = built.get("terrain", {})
	var materials: Array = []
	materials.resize(CITE_DEMO_WIDTH * CITE_DEMO_HEIGHT)
	materials.fill(deps["material_grass"])
	for cell_variant in terrain.keys():
		var cell: Vector2i = cell_variant
		if cell.x < 0 or cell.y < 0 or cell.x >= CITE_DEMO_WIDTH \
				or cell.y >= CITE_DEMO_HEIGHT:
			continue
		materials[cell.y * CITE_DEMO_WIDTH + cell.x] = clampi(
			int(terrain[cell_variant]), deps["material_grass"], deps["material_sand"])
	var tiles: Array = []
	tiles.resize(CITE_DEMO_WIDTH * CITE_DEMO_HEIGHT)
	tiles.fill("floor")
	var map: Dictionary = deps["ensure_schema"].call({
		"id": CITE_DEMO_ID,
		"title": "Cité des Saules",
		"description": "Vitrine 2.5D « qualité CS2 » : cité composée de vrais assets 3D (bâtiments, toits, façades, marché, tours), générée à graine fixe. Modifiable dans l'éditeur.",
		"roster": "general",
		"mapKind": "local",
		"renderMode": deps["render_mode_complex"],
		"renderStyle": "2.5d",
		"scenarioId": "",
		"parentMapId": "",
		"width": CITE_DEMO_WIDTH,
		"height": CITE_DEMO_HEIGHT,
		"tiles": tiles,
		"markers": [],
		"locationLinks": [],
		"backgroundImage": "",
		"backgroundImageNight": "",
		"groundMode": MapSchema.GROUND_TERRAIN3D,
		"fogEnabled": false,
		"perspective": MapSchema.PERSPECTIVE_TOPDOWN,
		"elevationLayers": [],
		# Même éclairage que `cite_boot.gd` (correctif Lead : soleil jour + ombres
		# franches au lieu du preset pastel tiny_glade qui lavait la cité).
		"lighting": {"enabled": true, "preset": "jour", "direction": "nw",
			"intensity": 0.35, "sources": []},
		"qualityPreset": "cinema",
		# Brume fine de distance, composante hauteur neutralisée.
		"atmosphericFog": {"enabled": true, "density": 0.04, "heightDensity": 0.0},
		"atmosphere": {"enabled": false, "tint": "#1a1410", "opacity": 0.0,
			"vignette": 0.0},
		"terrainHeights": cite_relief_heights(),
		"terrainMaterials": materials,
		"meshes": meshes,
		"zoneX": 0,
		"zoneY": 0,
		"zoneW": CITE_DEMO_WIDTH,
		"zoneH": CITE_DEMO_HEIGHT,
		"schemaVersion": deps["schema_version"],
	})
	var grid: Dictionary = deps["grid_config"].call(map).duplicate(true)
	grid["show"] = false
	map["grid"] = grid
	return map

## Relief doux des marges (identique à `cite_boot`) : le cœur de la cité reste
## plat pour que les bâtiments soient droits, les ceintures ondulent doucement.

# ---------------------------------------------------------------------------
# Helpers de données
# ---------------------------------------------------------------------------


static func brumeval_cemetery_tiles(w: int, h: int) -> Array:
	var tiles: Array = []
	tiles.resize(w * h)
	for y in range(h):
		for x in range(w):
			var id := "grass"
			if x == 0 or y == 0 or x == w - 1 or y == h - 1:
				id = "forest"
			elif y == 5 and x >= 1 and x <= 12:
				id = "road"
			elif x >= 3 and x <= 5 and y >= 2 and y <= 3:
				id = "water"
			elif x >= 9 and x <= 12 and y >= 2 and y <= 4:
				id = "stone"
			elif x >= 10 and x <= 12 and y >= 8 and y <= 9:
				id = "stone"
			tiles[y * w + x] = id
	return tiles

static func brumeval_cemetery_props(deps: Dictionary) -> Array:
	var chapel := "res://data/props/buildings/temple_eliandre.png"
	if not deps["is_usable_sprite"].call(chapel):
		chapel = "res://data/props/buildings/temple_pierre.png"
	return [
		map_prop("prop-chapelle", chapel, 10.6, 2.7, 3.0, 3.0),
		map_prop("prop-arbre-n", "res://data/props/nature/arbre_valbois.png", 4.2, 1.6, 2.2, 2.2),
		map_prop("prop-chene", "res://data/props/nature/chene_isole.png", 7.2, 8.6, 2.0, 2.2),
		map_prop("prop-sapin", "res://data/props/nature/sapin.png", 13.2, 6.4, 1.8, 2.4),
		map_prop("prop-arbre-s", "res://data/props/nature/arbre_valbois.png", 2.4, 9.2, 2.0, 2.0),
		map_prop("prop-fleurs", "res://data/props/nature/fleurs_sauvages.png", 6.4, 3.6, 1.4, 1.2),
		map_prop("prop-foin", "res://data/props/nature/tas_foin.png", 12.4, 8.6, 1.5, 1.3),
		map_prop("prop-panneau", "res://data/props/objects/panneau_bois.png", 2.3, 4.2, 1.0, 1.2),
		map_prop("prop-fontaine", "res://data/props/objects/fontaine.png", 7.6, 6.6, 1.4, 1.4),
		map_prop("prop-puits", "res://data/props/objects/puits.png", 5.4, 8.2, 1.3, 1.5),
		map_prop("prop-buisson", "res://data/props/nature/buisson.png", 8.6, 4.6, 1.2, 1.1),
		map_prop("prop-rocher", "res://data/props/nature/rocher.png", 4.8, 7.0, 1.1, 1.0),
		map_prop("prop-torche", "res://data/props/objects/torche.png", 9.2, 4.2, 0.7, 1.0),
	]

static func map_prop(id: String, asset: String, x: float, y: float, pw: float, ph: float) -> Dictionary:
	return {
		"id": id,
		"asset": asset,
		"x": x, "y": y, "w": pw, "h": ph,
		"hidden": false,
		"display": {"opacity": 1.0},
	}

## Personnages visibles sur la carte (le reste du casting reste dans le scénario).

static func brumeval_on_map_npcs() -> Array:
	return [
		{"id": "eldric", "name": "Eldric le fossoyeur", "role": "Informateur", "x": 3, "y": 5},
		{"id": "rhen", "name": "Capitaine Rhen", "role": "Garde", "x": 2, "y": 2},
		{"id": "myrrha", "name": "Sœur Myrrha", "role": "Prêtresse", "x": 10, "y": 2},
		{"id": "tomas", "name": "Tomas", "role": "Adjoint", "x": 6, "y": 5},
		{"id": "lila", "name": "Lila la veuve", "role": "Témoin", "x": 12, "y": 7},
	]

## Roster complet (console / dialogues) — plus posé sur la carte.

static func brumeval_crowd_npcs() -> Array:
	return [
		{"id": "eldric", "name": "Eldric le fossoyeur", "role": "Informateur", "emoji": "🪦", "x": 3, "y": 5},
		{"id": "myrrha", "name": "Sœur Myrrha", "role": "Prêtresse", "emoji": "⛪", "x": 10, "y": 2},
		{"id": "rhen", "name": "Capitaine Rhen", "role": "Garde", "emoji": "🛡️", "x": 2, "y": 2},
		{"id": "tomas", "name": "Tomas", "role": "Adjoint", "emoji": "🕯️", "x": 6, "y": 5},
		{"id": "lila", "name": "Lila la veuve", "role": "Témoin", "emoji": "🖤", "x": 12, "y": 7},
	]

static func valbois_npc_token(deps: Dictionary, npc: Dictionary) -> Dictionary:
	var image: String = deps["character_sprite_path"].call(str(npc.get("role", "")), str(npc.get("name", "")))
	var tok := {
		"id": "tok-npc-%s" % str(npc.get("id", "x")),
		"x": float(npc.get("x", 0)),
		"y": float(npc.get("y", 0)),
		"kind": "npc",
		"markerType": "npc",
		"label": str(npc.get("name", "PNJ")),
		"role": str(npc.get("role", "PNJ")),
		"scale": 1.0,
	}
	if not image.is_empty():
		tok["image"] = image
	return tok

static func valbois_village_npcs(cells: Vector2i) -> Array:
	var w := float(cells.x)
	var h := float(cells.y)
	return [
		{"id": "lyse", "name": "Lyse", "role": "Garde", "x": w * 0.22, "y": h * 0.40},
		{"id": "pere-alain", "name": "Père Alain", "role": "Prêtre", "x": w * 0.34, "y": h * 0.18},
		{"id": "gareth", "name": "Gareth", "role": "Forgeron", "x": w * 0.20, "y": h * 0.50},
		{"id": "renard", "name": "Renard", "role": "Tavernier", "x": w * 0.38, "y": h * 0.54},
		{"id": "hugo", "name": "Hugo", "role": "Palefrenier", "x": w * 0.74, "y": h * 0.66},
		{"id": "odo", "name": "Odo", "role": "Meunier", "x": w * 0.16, "y": h * 0.24},
		{"id": "elise", "name": "Dame Élise", "role": "Épouse du maire", "x": w * 0.68, "y": h * 0.46},
		{"id": "tom", "name": "Tom le gamin", "role": "Villageois", "x": w * 0.48, "y": h * 0.36},
	]

static func valbois_place_npcs(cells: Vector2i) -> Array:
	var w := float(cells.x)
	var h := float(cells.y)
	return [
		{"id": "marta", "name": "Marta l'étalière", "role": "Marchande", "x": w * 0.36, "y": h * 0.40},
		{"id": "clara", "name": "Clara", "role": "Marchande", "x": w * 0.42, "y": h * 0.52},
		{"id": "nina", "name": "Nina", "role": "Boulangère", "x": w * 0.30, "y": h * 0.58},
		{"id": "sura", "name": "Sura", "role": "Herboriste", "x": w * 0.58, "y": h * 0.60},
		{"id": "capitaine", "name": "Capitaine Ord", "role": "Garde", "x": w * 0.62, "y": h * 0.36},
		{"id": "ombre", "name": "L'Homme hoodé", "role": "Informateur", "x": w * 0.70, "y": h * 0.48},
		{"id": "maire", "name": "Maire Corbin", "role": "Maire", "x": w * 0.78, "y": h * 0.42},
	]

## Lieux légendés Valbois (callouts) + Place liée + sorties village (P3-B).

static func valbois_village_areas(cells: Vector2i) -> Array:
	var w := float(cells.x)
	var h := float(cells.y)
	return [
		valbois_area("area-place-marche", w * 0.50, h * 0.42, 4.2, 3.2,
			"Place du Marché", "poi", "⭐", true, "demo-valbois-place"),
		valbois_area("area-moulin", w * 0.16, h * 0.22, 3.2, 2.8,
			"Moulin", "poi", "🌬️", true, ""),
		valbois_area("area-temple", w * 0.34, h * 0.16, 3.4, 2.8,
			"Temple d'Éliandre", "poi", "⛪", true, ""),
		valbois_area("area-forge", w * 0.20, h * 0.48, 3.0, 2.6,
			"Forge", "poi", "🔨", true, ""),
		valbois_area("area-taverne", w * 0.38, h * 0.52, 3.2, 2.6,
			"Taverne du Cerf", "poi", "🍺", true, ""),
		valbois_area("area-boulangerie", w * 0.44, h * 0.32, 2.8, 2.4,
			"Boulangerie", "poi", "🥖", true, ""),
		valbois_area("area-librairie", w * 0.58, h * 0.26, 2.8, 2.4,
			"Librairie", "poi", "📚", true, ""),
		valbois_area("area-maire", w * 0.68, h * 0.44, 3.4, 2.8,
			"Maison du Maire", "poi", "🏛️", true, ""),
		valbois_area("area-ecuries", w * 0.74, h * 0.64, 3.2, 2.6,
			"Écuries", "poi", "🐴", true, ""),
		valbois_area("area-epicerie", w * 0.56, h * 0.54, 2.6, 2.2,
			"Épicerie", "poi", "🧺", true, ""),
		valbois_area("area-pharmacie", w * 0.48, h * 0.62, 2.6, 2.2,
			"Pharmacie", "poi", "🌿", true, ""),
		valbois_area("area-exit-foret", w * 0.08, h * 0.72, 3.0, 2.2,
			"Chemin de la Forêt", "exit", "🚪", true, ""),
		valbois_area("area-exit-capitale", w * 0.92, h * 0.52, 3.0, 2.2,
			"Chemin de la Capitale", "exit", "🚪", true, ""),
	]

static func valbois_place_areas(cells: Vector2i) -> Array:
	var w := float(cells.x)
	var h := float(cells.y)
	return [
		valbois_area("area-fontaine", w * 0.50, h * 0.48, 2.4, 2.4,
			"Fontaine", "poi", "⛲", true, ""),
		valbois_area("area-etals", w * 0.38, h * 0.40, 3.0, 2.2,
			"Étals", "poi", "🛒", true, ""),
		valbois_area("area-halle", w * 0.62, h * 0.42, 2.8, 2.2,
			"Halle", "poi", "🏪", true, ""),
	]

static func valbois_area(id: String, x: float, y: float, aw: float, ah: float,
	label: String, category: String, icon: String,
	show_callout: bool, target_map_id: String) -> Dictionary:
	return {
		"id": id,
		"x": x, "y": y,
		"w": aw, "h": ah,
		"label": label,
		"category": category,
		"icon": icon,
		"showCallout": show_callout,
		"targetMapId": target_map_id,
		"labelOffset": {"x": 0.0, "y": -(ah * 0.5 + 0.7)},
	}

static func cite_relief_heights() -> Array:
	var heights: Array = []
	heights.resize(CITE_DEMO_WIDTH * CITE_DEMO_HEIGHT)
	for y in range(CITE_DEMO_HEIGHT):
		for x in range(CITE_DEMO_WIDTH):
			var in_city := x >= 2 and x <= CITE_DEMO_WIDTH - 3 \
				and y >= 2 and y <= CITE_DEMO_HEIGHT - 3
			var value := 0.0
			if not in_city:
				value = 0.16 * sin(float(x) * 0.52) * cos(float(y) * 0.44) \
					+ 0.06 * sin(float(x + y) * 0.85) + 0.04
			heights[y * CITE_DEMO_WIDTH + x] = value
	return heights

## Cimetière de Brumeval : sol texturé, décors PNG, quelques jetons — pas d'emojis.

# ===========================================================================
# Démo « Village 2D simple » — vitrine du rendu tuilé (cible RPG Maker/DS)
# ===========================================================================
#
# Une seule carte locale qui exerce tout le mode simple : rivière + berges,
# pont, place pavée, commerces, bâtiments, décors, PNJ, lieux cliquables et
# marqueurs. Elle sert de capture de référence et de terrain d'essai visuel.

const SHOWCASE_MAP_ID := "demo-village-simple"
const SHOWCASE_MAP_W := 36
const SHOWCASE_MAP_H := 24

static func village_simple_map(deps: Dictionary) -> Dictionary:
	var w := SHOWCASE_MAP_W
	var h := SHOWCASE_MAP_H
	var tokens: Array = []
	for npc in village_simple_npcs():
		tokens.append(valbois_npc_token(deps, npc))
	return deps["ensure_schema"].call({
		"id": SHOWCASE_MAP_ID,
		"title": "Valbois — Bourg (2D simple)",
		"description": "Carte simple 2D : place pavée, rivière, pont, commerces et PNJ — vitrine du rendu tuilé.",
		"roster": "general",
		"mapKind": "local",
		"renderMode": MapSchema.RENDER_MODE_SIMPLE,
		"scenarioId": "demo-valbois",
		"width": w,
		"height": h,
		"tiles": village_simple_tiles(w, h),
		"markers": [
			{"x": 34, "y": 21, "type": "exit", "label": "Chemin de la forêt"},
			{"x": 18, "y": 12, "type": "poi", "label": "Fontaine"},
			{"x": 27, "y": 18, "type": "poi", "label": "Temple d'Éliandre"},
			{"x": 32, "y": 3, "type": "danger", "label": "Camp de bandits"},
			{"x": 10, "y": 4, "type": "treasure", "label": "Réserve du moulin"},
		],
		"locationLinks": [],
		"props": village_simple_props(),
		"areas": [
			{"id": "area-place", "x": 18.5, "y": 12.5, "w": 7.0, "h": 7.0, "shape": "rect", "category": "poi", "label": "Place du Bourg", "showCallout": true, "targetMapId": ""},
			{"id": "area-auberge", "x": 12.0, "y": 7.0, "w": 4.0, "h": 4.0, "shape": "rect", "category": "building", "label": "Auberge du Cerf", "showCallout": true, "targetMapId": "demo-auberge-simple"},
			{"id": "area-forge", "x": 26.0, "y": 7.0, "w": 3.5, "h": 3.5, "shape": "rect", "category": "shop", "label": "Forge de Valbois", "showCallout": true, "targetMapId": ""},
			{"id": "area-temple", "x": 27.0, "y": 18.5, "w": 4.5, "h": 4.5, "shape": "rect", "category": "building", "label": "Temple d'Éliandre", "showCallout": true, "targetMapId": ""},
			{"id": "area-moulin", "x": 10.5, "y": 4.5, "w": 3.0, "h": 3.0, "shape": "rect", "category": "building", "label": "Moulin de la Brume", "showCallout": true, "targetMapId": ""},
			{"id": "area-pont", "x": 6.5, "y": 12.5, "w": 4.0, "h": 2.0, "shape": "rect", "category": "nature", "label": "Pont sur la Brume", "showCallout": true, "targetMapId": ""},
			{"id": "area-sortie", "x": 34.0, "y": 21.5, "w": 2.0, "h": 3.0, "shape": "rect", "category": "exit", "label": "Chemin de la forêt", "showCallout": true, "targetMapId": ""},
		],
		"fogEnabled": false,
		"parentMapId": "",
		"playDefaults": {
			"tokens": tokens,
			"effects": [], "zones": [], "fogRevealed": [], "lightRevealed": [], "viewState": {},
		},
		"schemaVersion": deps["schema_version"],
	})

static func village_simple_tiles(w: int, h: int) -> Array:
	var tiles: Array = []
	tiles.resize(w * h)
	for y in range(h):
		for x in range(w):
			var id := "grass"
			# Lisière de forêt sur tout le pourtour + coins pleins.
			if x == 0 or y == 0 or x == w - 1 or y == h - 1:
				id = "forest"
			elif (x <= 3 and y <= 3) or (x >= w - 4 and y <= 4) \
					or (x <= 3 and y >= h - 4) or (x >= w - 4 and y >= h - 3):
				id = "forest"
			elif x >= 24 and x <= 30 and y >= 2 and y <= 5:
				id = "forest"  # bosquet où campe la bande de brigands
			# Rivière verticale et ses berges de sable.
			if x >= 5 and x <= 8:
				id = "water"
			if (x == 4 or x == 9) and y > 0 and y < h - 1:
				id = "sand"
			# Routes : grand axe est-ouest (pont sur la rivière) + axe nord-sud.
			if (y == 12 or y == 13) and x > 0 and x < w - 1:
				id = "road"
			if (x == 18 or x == 19) and y > 0 and y < h - 1:
				id = "road"
			# Place pavée au centre.
			if x >= 15 and x <= 22 and y >= 9 and y <= 16:
				id = "stone"
			tiles[y * w + x] = id
	return tiles

static func village_simple_props() -> Array:
	var nature := "res://data/props/nature/"
	var objects := "res://data/props/objects/"
	var buildings := "res://data/props/buildings/"
	var furniture := "res://data/props/furniture/"
	var vehicles := "res://data/props/vehicles/"
	return [
		# Bâtiments (centre de l'empreinte en cases).
		map_prop("prop-auberge", buildings + "auberge.png", 12.0, 7.0, 4.0, 4.0),
		map_prop("prop-forge", buildings + "forge_valbois.png", 26.0, 7.0, 3.5, 3.5),
		map_prop("prop-temple", buildings + "temple_eliandre.png", 27.0, 18.5, 4.5, 4.5),
		map_prop("prop-maison", buildings + "maison.png", 12.0, 18.0, 3.5, 3.5),
		map_prop("prop-grange", buildings + "grange.png", 31.5, 18.0, 4.0, 4.0),
		map_prop("prop-moulin", buildings + "moulin_valbois.png", 10.5, 4.5, 3.0, 3.0),
		# Place : fontaine, étals, charrettes.
		map_prop("prop-fontaine", objects + "fontaine.png", 18.5, 12.5, 1.4, 1.4),
		map_prop("prop-etale-1", vehicles + "etale_marche.png", 17.0, 10.5, 2.0, 1.5),
		map_prop("prop-etale-2", vehicles + "etale_marche.png", 21.0, 10.5, 2.0, 1.5),
		map_prop("prop-charrette", vehicles + "charrette_valbois.png", 20.5, 14.5, 2.0, 1.4),
		map_prop("prop-brouette", vehicles + "brouette.png", 19.2, 16.4, 1.2, 1.0),
		map_prop("prop-banc-1", furniture + "banc.png", 16.5, 15.8, 1.3, 0.7),
		map_prop("prop-banc-2", furniture + "banc.png", 20.5, 15.8, 1.3, 0.7),
		map_prop("prop-puits", objects + "puits.png", 14.5, 15.5, 1.4, 1.5),
		# Autour de l'auberge.
		map_prop("prop-tonneau-1", furniture + "tonneau.png", 14.4, 9.6, 0.9, 1.0),
		map_prop("prop-tonneau-2", furniture + "tonneau_valbois.png", 15.4, 9.6, 0.9, 1.0),
		map_prop("prop-caisse", objects + "caisse.png", 15.0, 8.4, 0.9, 0.9),
		map_prop("prop-panneau-1", objects + "panneau_bois.png", 14.6, 11.2, 1.0, 1.2),
		map_prop("prop-panneau-2", objects + "panneau_bois.png", 22.0, 8.6, 1.0, 1.2),
		# Temple et forgeron.
		map_prop("prop-torche-1", objects + "torche.png", 24.5, 15.8, 0.7, 1.0),
		map_prop("prop-torche-2", objects + "torche.png", 29.5, 15.8, 0.7, 1.0),
		map_prop("prop-coffre", furniture + "coffre_fer.png", 9.5, 16.8, 0.9, 0.9),
		map_prop("prop-feu", objects + "feu_camp.png", 31.5, 4.5, 1.3, 1.3),
		# Végétation.
		map_prop("prop-arbre-1", nature + "arbre_valbois.png", 2.6, 7.0, 2.2, 2.2),
		map_prop("prop-arbre-2", nature + "arbre_valbois.png", 2.6, 17.5, 2.2, 2.2),
		map_prop("prop-arbre-3", nature + "arbre_valbois.png", 16.0, 21.5, 2.2, 2.2),
		map_prop("prop-arbre-4", nature + "arbre_valbois.png", 14.0, 3.0, 2.2, 2.2),
		map_prop("prop-chene-1", nature + "chene_isole.png", 6.5, 19.5, 2.0, 2.2),
		map_prop("prop-chene-2", nature + "chene_isole.png", 23.0, 21.5, 2.0, 2.2),
		map_prop("prop-chene-3", nature + "chene_isole.png", 33.0, 12.5, 2.0, 2.2),
		map_prop("prop-sapin-1", nature + "sapin.png", 33.5, 21.5, 1.8, 2.4),
		map_prop("prop-sapin-2", nature + "sapin.png", 6.0, 2.5, 1.8, 2.4),
		map_prop("prop-sapin-3", nature + "sapin.png", 25.0, 2.5, 1.8, 2.4),
		map_prop("prop-sapin-4", nature + "sapin.png", 3.5, 12.0, 1.8, 2.4),
		map_prop("prop-buisson-1", nature + "buisson.png", 3.5, 9.5, 1.2, 1.1),
		map_prop("prop-buisson-2", nature + "buisson.png", 11.0, 8.8, 1.2, 1.1),
		map_prop("prop-buisson-3", nature + "buisson.png", 21.0, 18.5, 1.2, 1.1),
		map_prop("prop-buisson-4", nature + "buisson.png", 28.5, 8.5, 1.2, 1.1),
		map_prop("prop-buisson-5", nature + "buisson.png", 9.0, 7.5, 1.2, 1.1),
		map_prop("prop-fleurs-1", nature + "fleurs_sauvages.png", 13.5, 8.8, 1.4, 1.2),
		map_prop("prop-fleurs-2", nature + "fleurs_sauvages.png", 22.5, 18.2, 1.4, 1.2),
		map_prop("prop-fleurs-3", nature + "fleurs_sauvages.png", 9.5, 9.2, 1.4, 1.2),
		map_prop("prop-fleurs-4", nature + "fleurs_sauvages.png", 29.0, 12.5, 1.4, 1.2),
		map_prop("prop-fleurs-5", nature + "fleurs_sauvages.png", 16.5, 18.5, 1.4, 1.2),
		map_prop("prop-rocher-1", nature + "rocher.png", 4.5, 18.5, 1.1, 1.0),
		map_prop("prop-rocher-2", nature + "rocher.png", 8.5, 21.0, 1.1, 1.0),
		map_prop("prop-rocher-3", nature + "rocher.png", 31.0, 10.0, 1.1, 1.0),
		map_prop("prop-foin-1", nature + "tas_foin.png", 30.0, 14.5, 1.5, 1.3),
		map_prop("prop-foin-2", nature + "tas_foin.png", 28.5, 5.5, 1.5, 1.3),
	]

static func village_simple_npcs() -> Array:
	return [
		{"id": "aubin", "name": "Père Aubin", "role": "Informateur", "x": 14, "y": 13},
		{"id": "berthold", "name": "Garde Berthold", "role": "Garde", "x": 20, "y": 8},
		{"id": "rosa", "name": "Marchande Rosa", "role": "Marchand", "x": 18, "y": 10},
		{"id": "gaspard", "name": "Forgeron Gaspard", "role": "Forgeron", "x": 25, "y": 9},
		{"id": "myrrha", "name": "Sœur Myrrha", "role": "Prêtresse", "x": 27, "y": 16},
		{"id": "lila", "name": "Lila", "role": "Villageoise", "x": 15, "y": 14},
		{"id": "rhen", "name": "Chevalier Rhen", "role": "Chevalier", "x": 7, "y": 13},
		{"id": "brigand", "name": "Brigand masqué", "role": "Bandit", "x": 31, "y": 3},
	]

# ===========================================================================
# Démo « Carte du monde 2D simple » — navigation monde ↔ local + fog
# ===========================================================================

const SHOWCASE_WORLD_ID := "demo-valbois-monde"
const SHOWCASE_WORLD_W := 36
const SHOWCASE_WORLD_H := 24

static func simple_world_map(deps: Dictionary) -> Dictionary:
	var w := SHOWCASE_WORLD_W
	var h := SHOWCASE_WORLD_H
	return deps["ensure_schema"].call({
		"id": SHOWCASE_WORLD_ID,
		"title": "Valbois — Carte du monde (2D simple)",
		"description": "Carte monde tuilée : océan, côtes, plaines, collines, montagnes, marais, désert — double-clic sur Valbois pour entrer dans le bourg.",
		"roster": "general",
		"mapKind": "world",
		"renderMode": MapSchema.RENDER_MODE_SIMPLE,
		"scenarioId": "demo-valbois",
		"width": w,
		"height": h,
		"tiles": simple_world_tiles(w, h),
		"markers": [
			{"x": 14, "y": 12, "type": "party", "label": "Groupe"},
			{"x": 10, "y": 10, "type": "city", "label": "Valbois"},
			{"x": 18, "y": 6, "type": "dungeon", "label": "Pics du Nord"},
			{"x": 27, "y": 6, "type": "camp", "label": "Camp des marais"},
			{"x": 9, "y": 17, "type": "ruin", "label": "Ruines du Lac"},
			{"x": 30, "y": 19, "type": "danger", "label": "Désert des Murmures"},
			{"x": 13, "y": 15, "type": "quest", "label": "Quête de la Couronne"},
		],
		"locationLinks": [
			{"x": 10, "y": 10, "targetMapId": "demo-village-simple", "label": "Valbois"},
			{"x": 30, "y": 18, "targetMapId": "demo-crypte-brumeval", "label": "Brumeval"},
		],
		"props": [],
		"areas": [],
		# Carte monde : le brouillard se découvre autour du groupe.
		"fogEnabled": true,
		"parentMapId": "",
		"playDefaults": {
			"tokens": [],
			"effects": [], "zones": [], "fogRevealed": [], "lightRevealed": [], "viewState": {},
		},
		"schemaVersion": deps["schema_version"],
	})

static func simple_world_tiles(w: int, h: int) -> Array:
	var tiles: Array = []
	tiles.resize(w * h)
	var lake := Vector2i(9, 17)
	for y in range(h):
		for x in range(w):
			var id := "plains"
			# Océan en bordure, anneau de côte juste à l'intérieur.
			if x < 2 or y < 2 or x >= w - 2 or y >= h - 2:
				id = "ocean"
			elif x < 3 or y < 3 or x >= w - 3 or y >= h - 3:
				id = "coast"
			# Lac des Ruines.
			var lake_dist := Vector2(x - lake.x, y - lake.y).length()
			if lake_dist <= 1.6:
				id = "ocean"
			elif lake_dist <= 2.6:
				id = "coast"
			# Collines de l'ouest et du sud-est.
			if (x >= 5 and x <= 12 and y >= 5 and y <= 9) \
					or (x >= 22 and x <= 31 and y >= 12 and y <= 16):
				id = "hills"
			# Chaîne de montagnes au nord, neiges au sommet.
			if x >= 15 and x <= 20 and y >= 3 and y <= 8:
				id = "mountain"
			if x >= 16 and x <= 19 and y >= 3 and y <= 4:
				id = "snow"
			# Marais de l'est.
			if x >= 26 and x <= 31 and y >= 4 and y <= 8:
				id = "swamp"
			# Désert du sud-est.
			if x >= 26 and x <= 32 and y >= 18 and y <= 20:
				id = "desert"
			# Bourg de Valbois (nœud de navigation).
			if x >= 9 and x <= 11 and y >= 9 and y <= 11:
				id = "city"
			tiles[y * w + x] = id
	return tiles

# ===========================================================================
# Démo « Auberge du Cerf » — intérieur 2D simple, navigation lieu ↔ village
# ===========================================================================

const AUBERGE_MAP_ID := "demo-auberge-simple"
const AUBERGE_W := 16
const AUBERGE_H := 12

static func auberge_simple_map(deps: Dictionary) -> Dictionary:
	var w := AUBERGE_W
	var h := AUBERGE_H
	var tokens: Array = []
	for npc in [
		{"id": "corbin", "name": "Maître Corbin", "role": "Aubergiste", "x": 4, "y": 4},
		{"id": "rosa", "name": "Marchande Rosa", "role": "Marchande", "x": 11, "y": 7},
	]:
		tokens.append(valbois_npc_token(deps, npc))
	# Jeton du groupe : fournit la source de vision pour la démo LOS (scénario Valbois).
	tokens.append({
		"id": "tok-kael", "x": 8.0, "y": 9.0, "kind": "member", "memberId": "char-kael",
		"label": "Kael", "scale": 1.0,
	})
	return deps["ensure_schema"].call({
		"id": AUBERGE_MAP_ID,
		"title": "Valbois — Auberge du Cerf (intérieur 2D)",
		"description": "Intérieur tuilé : murs, comptoir, tables, tonneaux, lit de paille — carte enfant du bourg, ouverte depuis le lieu « Auberge du Cerf ».",
		"roster": "general",
		"mapKind": "local",
		"renderMode": MapSchema.RENDER_MODE_SIMPLE,
		"scenarioId": "demo-valbois",
		"width": w,
		"height": h,
		"tiles": auberge_simple_tiles(w, h),
		"markers": [
			{"x": 7, "y": 10, "type": "exit", "label": "Sortie"},
		],
		"locationLinks": [],
		"props": auberge_simple_props(),
		"areas": [
			{"id": "area-sortie-auberge", "x": 8.0, "y": 10.4, "w": 2.0, "h": 1.8, "shape": "rect", "category": "exit", "label": "Sortie vers le village", "showCallout": true, "targetMapId": "demo-village-simple"},
			{"id": "area-comptoir", "x": 4.5, "y": 4.0, "w": 4.0, "h": 1.6, "shape": "rect", "category": "poi", "label": "Comptoir", "showCallout": true, "targetMapId": ""},
		],
		"fogEnabled": true,
		"losEnabled": true,
		# Murs de ligne de vue (contour de la salle + porte au seuil).
		"walls": [
			{"id": "mur-haut", "x": 7.5, "y": 0.5, "w": 16.0, "blocksSight": true, "display": {"rotation": 0.0}},
			{"id": "mur-bas-g", "x": 3.5, "y": 10.5, "w": 7.0, "blocksSight": true, "display": {"rotation": 0.0}},
			{"id": "mur-bas-d", "x": 12.5, "y": 10.5, "w": 7.0, "blocksSight": true, "display": {"rotation": 0.0}},
			{"id": "mur-gauche", "x": 0.5, "y": 5.5, "w": 11.0, "blocksSight": true, "display": {"rotation": 90.0}},
			{"id": "mur-droit", "x": 15.5, "y": 5.5, "w": 11.0, "blocksSight": true, "display": {"rotation": 90.0}},
			{"id": "porte-auberge", "x": 8.0, "y": 10.5, "w": 2.0, "blocksSight": true, "isDoor": true, "open": false, "display": {"rotation": 0.0}},
		],
		"parentMapId": "demo-village-simple",
		"playDefaults": {
			"tokens": tokens,
			"effects": [], "zones": [], "fogRevealed": [], "lightRevealed": [], "viewState": {},
		},
		"schemaVersion": deps["schema_version"],
	})

static func auberge_simple_tiles(w: int, h: int) -> Array:
	var tiles: Array = []
	tiles.resize(w * h)
	for y in range(h):
		for x in range(w):
			var id := "floor"
			if x == 0 or y == 0 or x == w - 1 or y == h - 1:
				id = "wall"
			# Seuil de la porte (bas de la carte).
			elif y >= h - 2 and x >= 7 and x <= 8:
				id = "stone"
			tiles[y * w + x] = id
	return tiles

static func auberge_simple_props() -> Array:
	var furniture := "res://data/props/furniture/"
	var objects := "res://data/props/objects/"
	var nature := "res://data/props/nature/"
	return [
		# Comptoir et arrière-bar.
		map_prop("prop-comptoir-1", furniture + "table.png", 3.5, 4.0, 1.0, 1.0),
		map_prop("prop-comptoir-2", furniture + "table.png", 4.5, 4.0, 1.0, 1.0),
		map_prop("prop-comptoir-3", furniture + "table.png", 5.5, 4.0, 1.0, 1.0),
		map_prop("prop-bar-tonneau-1", furniture + "tonneau.png", 3.4, 2.8, 0.9, 1.0),
		map_prop("prop-bar-tonneau-2", furniture + "tonneau_valbois.png", 5.6, 2.8, 0.9, 1.0),
		map_prop("prop-etagere", furniture + "etagere.png", 2.6, 2.2, 1.2, 1.2),
		# Tables et sièges.
		map_prop("prop-table-1", furniture + "table.png", 8.5, 6.5, 1.2, 1.0),
		map_prop("prop-chaise-1", furniture + "chaise_bois.png", 7.4, 6.5, 0.8, 0.9),
		map_prop("prop-chaise-2", furniture + "chaise_bois.png", 9.6, 6.5, 0.8, 0.9),
		map_prop("prop-table-2", furniture + "table.png", 11.5, 8.6, 1.2, 1.0),
		map_prop("prop-banc-1", furniture + "banc.png", 11.5, 9.8, 1.3, 0.7),
		# Coin nuit / réserve.
		map_prop("prop-lit", furniture + "lit_paille.png", 13.6, 2.4, 1.3, 1.4),
		map_prop("prop-coffre", furniture + "coffre_fer.png", 13.6, 4.4, 0.9, 0.9),
		map_prop("prop-caisse", objects + "caisse.png", 2.4, 9.4, 0.9, 0.9),
		map_prop("prop-foin", nature + "tas_foin.png", 5.0, 10.0, 1.4, 1.2),
		# Ambiance : âtre et torches.
		map_prop("prop-feu", objects + "feu_camp.png", 2.4, 5.6, 1.2, 1.2),
		map_prop("prop-torche-1", objects + "torche.png", 1.4, 7.5, 0.7, 1.0),
		map_prop("prop-torche-2", objects + "torche.png", 14.6, 7.5, 0.7, 1.0),
		map_prop("prop-porte", objects + "porte_bois.png", 7.5, 10.6, 1.1, 1.3),
	]

# ===========================================================================
# Démo « Valbois illustrée » — fond IA plein cadre + lieux interactifs
# ===========================================================================
#
# Illustration 2048x1103 générée par une IA externe, 70 px par case => grille
# 29x16. Chaque lieu porte une interaction simple à clés plates ; la taverne
# garde un `targetMapId` vers sa carte enfant (navigation au double-clic).

const ILLUSTRATED_MAP_ID := "demo-valbois-illustre"
const ILLUSTRATED_BG := "res://assets/maps/valbois_table_map.png"
const ILLUSTRATED_CELL_PX := 70
const ILLUSTRATED_W := 29
const ILLUSTRATED_H := 16

static func valbois_illustrated_map(deps: Dictionary) -> Dictionary:
	var w := ILLUSTRATED_W
	var h := ILLUSTRATED_H
	var tiles: Array = []
	tiles.resize(w * h)
	# Tuiles de secours : l'image couvre la carte, elles ne servent qu'au
	# repli si l'illustration est introuvable (fallback tolérant).
	tiles.fill("grass")
	return deps["ensure_schema"].call({
		"id": ILLUSTRATED_MAP_ID,
		"title": "Valbois — Village de l'Ouest (illustré IA)",
		"description": "Carte simple illustrée par une image générée par IA : lieux cliquables (message, dé, objet, brouillard), navigation vers la taverne.",
		"roster": "general",
		"mapKind": "local",
		"renderMode": MapSchema.RENDER_MODE_SIMPLE,
		"renderStyle": "diorama",
		"scenarioId": "demo-valbois",
		"width": w,
		"height": h,
		"tiles": tiles,
		"markers": [],
		"locationLinks": [],
		"props": [],
		"backgroundImage": ILLUSTRATED_BG,
		"groundMode": MapSchema.GROUND_ILLUSTRATED,
		"cellPixels": ILLUSTRATED_CELL_PX,
		"showGrid": false,
		"fogEnabled": false,
		"parentMapId": "",
		"grid": {
			"size": ILLUSTRATED_CELL_PX,
			"opacity": 0.22,
			"color": "#ffffff",
			"enabled": true,
			"show": false,
		},
		"areas": valbois_illustrated_areas(),
		"playDefaults": {
			"tokens": [],
			"effects": [], "zones": [], "fogRevealed": [], "lightRevealed": [], "viewState": {},
		},
		"schemaVersion": deps["schema_version"],
	})

## Lieux de la démo : coordonnées approx. déduites de l'image (centre en cases
## = pixels / 70), taille = bbox dessinée du bâtiment. La fontaine est un lieu
## imbriqué dans la place : le plus petit gagne au clic (priorité testée).
static func valbois_illustrated_areas() -> Array:
	return [
		illustrated_area(
			"area-temple-eliaudre", 14.6, 3.4, 4.4, 3.6,
			"Temple d'Éliandre", "building", "⛪",
			{
				"interactionType": "message",
				"interactionSpeaker": "Sœur Myrrha",
				"interactionText": "Les portes du temple sont ouvertes. « La Brume monte du cimetière, mon enfant. Viens prier avant la nuit. »",
			}
		),
		illustrated_area(
			"area-place-marche", 14.3, 7.9, 6.0, 4.0,
			"Place du Marché", "poi", "⭐",
			{
				"interactionType": "message",
				"interactionSpeaker": "Marchande Rosa",
				"interactionText": "Autour de la fontaine, les étals bruissent : « Pommes de Valbois, deux pièces de cuivre ! »",
			}
		),
		illustrated_area(
			"area-taverne-cerf", 9.6, 6.5, 4.2, 3.2,
			"Taverne du Cerf", "building", "🍺",
			{
				"interactionType": "message",
				"interactionSpeaker": "Renard le tavernier",
				"interactionText": "« Bienvenue au Cerf ! » — double-cliquez pour entrer dans la taverne.",
				"targetMapId": "demo-auberge-simple",
			}
		),
		illustrated_area(
			"area-forge", 19.3, 3.2, 3.6, 3.0,
			"Forge", "shop", "🔨",
			{
				"interactionType": "effect",
				"interactionEffect": "show_object",
				"interactionSpeaker": "Forgeron Gaspard",
				"interactionText": "Gaspard, le forgeron, soulève un coffre de commande couvert de suie.",
				"interactionData": {
					"objectLabel": "Coffre de commande",
					"objectText": "Un coffre de fer martelé : à l'intérieur, une commande gravée d'un sceau de la Capitale.",
					"objectImage": "res://data/props/furniture/coffre_fer.png",
				},
			}
		),
		illustrated_area(
			"area-fontaine", 14.0, 7.8, 2.2, 2.2,
			"Fontaine", "poi", "⛲",
			{
				"interactionType": "effect",
				"interactionEffect": "roll",
				"interactionSpeaker": "",
				"interactionText": "L'eau de la fontaine est claire : tentez votre chance.",
				"interactionData": {"dice": "1d20"},
			}
		),
		illustrated_area(
			"area-epicerie", 17.7, 6.4, 3.2, 2.8,
			"Épicerie", "shop", "🧺",
			{
				"interactionType": "message",
				"interactionSpeaker": "Épicier Odo",
				"interactionText": "« Des lanternes ? Il n'en reste qu'une. La Brume a vidé mes rayons. »",
			}
		),
		illustrated_area(
			"area-maison-maire", 24.3, 10.5, 3.6, 3.0,
			"Maison du Maire", "building", "🏛️",
			{
				"interactionType": "message",
				"interactionSpeaker": "Maire Corbin",
				"interactionText": "« Valbois a besoin de bras. Le cimetière de Brumeval n'est plus sûr. »",
			}
		),
		illustrated_area(
			"area-sortie-capitale", 14.7, 15.0, 3.2, 1.8,
			"Chemin de la Capitale", "exit", "🚪",
			{
				"interactionType": "message",
				"interactionSpeaker": "",
				"interactionText": "Le chemin de la Capitale quitte le village vers le sud. La route est longue.",
			}
		),
	]

## Lieu illustré : champs plats `interaction*` non imbriqués (cf. MapInteraction).
static func illustrated_area(
	id: String, x: float, y: float, w: float, h: float,
	label: String, category: String, icon: String, extra: Dictionary
) -> Dictionary:
	var area := {
		"id": id,
		"x": x, "y": y, "w": w, "h": h,
		"shape": "rect",
		"label": label,
		"category": category,
		"icon": icon,
		"showCallout": true,
		"targetMapId": "",
	}
	area.merge(extra, true)
	return area
