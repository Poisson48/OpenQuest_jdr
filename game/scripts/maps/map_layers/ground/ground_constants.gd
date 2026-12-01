extends RefCounted

## Constantes de rendu du sol — extrait de `map_ground_3d.gd` (V2, round 8).
##
## Source UNIQUE des constantes de geometrie/materiau (valeurs inchangees).
## Les modules `ground/*` et la façade `MapGround3D` les aliasent : plus de
## copie locale, donc aucune derive possible entre maillage, falaise, socle et
## materiaux.

const NIGHT_SHADER := preload("res://shaders/map_night_reveal.gdshader")
const TERRAIN_SPLAT_SHADER := preload("res://shaders/terrain_splat.gdshader")
## Matériau du SOCLE DE DIORAMA (finitions CS2) : strates, arête herbeuse et
## raccord sol/paroi de la dalle qui remplace le rendu de la jupe.
const SLAB_BASE_SHADER := preload("res://shaders/slab_base.gdshader")
## Creusements volumétriques (Voie B) — préchargements explicites : fiables en
## headless, indépendantes du cache global `class_name`.
const TerrainCarveField := preload("res://scripts/maps/terrain/terrain_carve_field.gd")
const TerrainCarveChunks := preload("res://scripts/maps/terrain/terrain_carve_chunks.gd")
const TerrainSampler := preload("res://scripts/maps/terrain/terrain_sampler.gd")
## Dossier des textures de matières (tuilables, générées par le pipeline Blender).
const TERRAIN_TEXTURE_DIR := "res://assets/terrain/"
## Matières du sol (mêmes valeurs que le document / `MapData`).
const MATERIAL_GRASS := 0
const MATERIAL_DIRT := 1
const MATERIAL_STONE := 2
const MATERIAL_SNOW := 3
const MATERIAL_SAND := 4
const MASK_PX_PER_CELL := 8
const MAX_MASK_SIDE := 1024
## Modes de sol (mêmes valeurs que `MapData.GROUND_*`).
const GROUND_MODE_TERRAIN3D := "terrain3d"
const GROUND_MODE_ILLUSTRATED := "illustrated"
## Nombre de cases couvertes par une répétition de la texture de détail du sol.
## Taille d'une répétition de texture de sol, en cases. 1,75 (au lieu de 2) :
## ~14 % de densité de texels en plus sur le sol — avec les textures 1024 et le
## filtrage anisotrope, le sol reste net au plus près sans tirer sur la VRAM.
const TERRAIN_TILE_CELLS := 1.75
## Force du micro-détail procédural projeté (grain fin qui casse la répétition).
const TERRAIN_DETAIL_STRENGTH := 0.38
## Un tableau de hauteurs n'est « relief » que si une case dépasse ce seuil.
const TERRAIN_RELIEF_EPSILON := 0.001
## Force de l'auto-matériau par pente/altitude (méthode CS2) : 1 = actif,
## 0 = rendu historique (réversibilité). Les splats peints restent prioritaires.
const TERRAIN_AUTO_MATERIAL_STRENGTH := 1.0
## AMPLITUDE ABSOLUE de relief (unités monde) exigée pour que l'auto-matériau
## s'active (uniform `auto_min_relief`) : une carte de ville quasi plate
## (quelques buttes de bord < 0,5) ne doit pas voir de neige/terre automatiques.
## 0 = comportement historique exact (aucune porte). Plein effet à ×2,25.
const TERRAIN_AUTO_MIN_RELIEF := 0.8
## AO DE CUVETTES Cuite (méthode CS2) : 1 = occlusion par sommet active dans
## les vertex colors (canal alpha), 0 = rendu historique (réversibilité via le
## uniform `cavity_bake` du shader). Ne concerne que le chemin splat.
const TERRAIN_CAVITY_BAKE := 1.0
## ÉCLAIRAGE DOUBLE DU LIT (finition CS2) : au terme d'absorption s'ajoute une
## ambiance/diffusion d'eau qui éclaire le lit des hauts-fonds (uniform
## `bed_ambient_lift` du shader). 1 = finition active ; 0 = rendu exactement
## précédent (A/B réversible, captures off/on).
const TERRAIN_BED_AMBIENT_LIFT := 1.0
## --- FINITIONS TERRAIN CS2 (strates / macro / neige / ancrage objets) ------
## Strates géologiques obliques sur les pentes fortes (uniform `cliff_strata`).
## 1 = finition active ; 0 = roche lisse précédente (A/B réversible).
const TERRAIN_CLIFF_STRATA := 1.0
## Variation macro 3D non répétitive de la teinte (uniform `macro_variation`).
const TERRAIN_MACRO_VARIATION := 1.0
## Transition neige/roche/herbe adoucie + neige des creux (uniform
## `snow_transition`).
const TERRAIN_SNOW_TRANSITION := 1.0
## Ancrage des objets : AO de contact cuite sous les objets posés (uniform
## `terrain_object_ao`, 0 = terrain inchangé ; aucune donnée = aucun effet).
const TERRAIN_OBJECT_AO := 1.0
## Rayon par défaut (cases) d'une empreinte d'objet pour l'AO de contact.
const OBJECT_AO_RADIUS_CELLS := 0.85
## Force par défaut (0..1) d'une empreinte d'objet.
const OBJECT_AO_STRENGTH := 0.42
## Rayons d'exploration de la cavité, en cases (deux anneaux : 1 puis 2 cases).
const CAVITY_RING_RADII := [1, 2]
## Dénivelé de voisinage (en cases) qui sature l'effet de cavité.
const CAVITY_SCALE_CELLS := 0.45
## Assombrissement maximal des creux/valons (1 = noir).
const CAVITY_DARKEN := 0.32
## Éclaircissement maximal des crêtes (canal alpha > 1, plafonné côté shader).
const CAVITY_LIGHTEN := 0.06
## Palette du terrain 3D (couleurs sRGB).
const TERRAIN_GRASS := Color(0.36, 0.52, 0.27)
const TERRAIN_EARTH := Color(0.50, 0.39, 0.26)
const TERRAIN_ROCK := Color(0.55, 0.54, 0.50)
## Teinte d'albédo du terrain la nuit (le vertex color est multiplié).
const TERRAIN_NIGHT_TINT := Color(0.32, 0.36, 0.48)
## Amplitude de la variation de couleur par sommet (±).
const TERRAIN_VARIATION := 0.055
## Jupe de falaise autour des cartes `terrain3d` (îlot façon Dofus).
## Profondeur de la paroi sous le niveau local, en cases.
const CLIFF_DEPTH_CELLS := 2.5
## Décalage du sommet vers l'extérieur, en cases (anti z-fighting).
const CLIFF_OUTSET_CELLS := 0.02
## Couleur de base de la roche de falaise (brun-gris terreux).
const CLIFF_ROCK := Color(0.38, 0.34, 0.29)
## Roche éclaircie pour les strates.
const CLIFF_ROCK_LIGHT := Color(0.54, 0.49, 0.42)
## Éclaircissement des strates (maximum ajouté à la couleur de base).
const CLIFF_STRATA_GAIN := 0.16
## Rebord horizontal au sommet de la falaise (visible en vue de dessus).
## Largeur du rebord vers l'extérieur, en cases.
const CLIFF_LIP_CELLS := 0.45
## Roche du rebord, un peu plus claire que la paroi pour marquer le contour.
const CLIFF_LIP := Color(0.46, 0.41, 0.34)
## Variation douce de couleur du rebord (±).
const CLIFF_LIP_VARIATION := 0.04
## --- SOCLE DE DIORAMA (finitions « qualité CS2 ») --------------------------
## Flag MAÎTRE A/B : 1 = nouveau socle (strates, arête herbeuse adoucie,
## raccord terre/AO en pied) ; 0 = rendu EXACT de la jupe historique (le
## maillage et le matériau legacy restent construits et sont réaffichés).
const SLAB_FINITIONS := 1.0
## Option STRATES du shader de socle (0 = roche unie, A/B de l'option).
const SLAB_STRATA := 1.0
## Débord de l'arête herbeuse au-delà du bord de la carte, en cases.
const SLAB_LIP_CELLS := 0.55
## Descente du nez herbeux (arrondi/chamfrein visuel de l'arête), en cases.
const SLAB_EDGE_DROOP_CELLS := 0.24
## Nombre de subdivisions verticales de la paroi du socle.
const SLAB_WALL_ROWS := 4
## Extension horizontale du pied de paroi vers le fond, en cases (contact).
const SLAB_BASE_FLARE_CELLS := 0.85
## Descente du pied sous le bas de la paroi, en cases (rejoint le fond).
const SLAB_BASE_DROP_CELLS := 0.55
## Couleur de mousse des strates du socle.
const SLAB_MOSS := Color(0.28, 0.36, 0.20)
