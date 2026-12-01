extends RefCounted

## Constantes de rendu et de réglage du plan d'eau (`MapWater3D`).
##
## Module extrait pour que la façade et les modules de construction partagent
## EXACTEMENT les mêmes valeurs (couleurs, seuils, échelles de courant, densités
## de décor, seuils de chutes). Aucune valeur n'a été modifiée lors du découpage.

const WATER_SHADER := preload("res://shaders/water_surface.gdshader")
## Marge du plan d'eau de chaque côté de la carte, en cases.
const WATER_MARGIN_CELLS := 0.05
## Niveau par défaut : pas d'eau.
const NO_WATER_LEVEL := -1.0
## Seuil sous lequel une case est considérée à la surface (pas immergée).
const WATER_EPSILON := 0.001
## Couleurs (sRGB) et réglages par défaut du shader.
const SHALLOW_COLOR := Color(0.20, 0.47, 0.48)
const DEEP_COLOR := Color(0.05, 0.20, 0.28)
const FOAM_COLOR := Color(0.78, 0.88, 0.88)
const NIGHT_TINT := Color(0.28, 0.34, 0.46)
const BASE_ALPHA := 0.78
const ALPHA_DEPTH := 0.10
## Rivières : facteur appliqué au `flow_speed` des données de carte pour la
## DÉRIVE VISIBLE du motif. Le ruban est animé dans son propre repère (le long
## du tracé) en coordonnées monde normalisées ; sans ce facteur la texture
## « défile à toute vitesse » (le bruit de détail est à haute fréquence).
## 0 = eau figée, 1 = vitesse brute (rapide). 0,10 = courant lisible et calme.
const RIVER_FLOW_VISUAL_SCALE := 0.10
## Canaux : bassin polygonal AVEC `flow_dir` déclaré — le courant se lit, mais
## la dérive reste tempérée (0,18 du `flow_speed` des données).
const CANAL_FLOW_VISUAL_SCALE := 0.18
## Lacs : c'est un lac, l'eau doit à peine bouger. Dépendance du motif quasi
## nulle (0,025 du `flow_speed`) : un frémissement, pas un courant. La houle et
## les scintillements continuent d'animer la surface par ailleurs.
const LAKE_FLOW_VISUAL_SCALE := 0.025
## Décor de surface (lentilles d'eau + nénuphars), posé sur le plan d'eau.
## Densités (probabilité par case immergée) et bornes de performance.
const DUCKWEED_COLOR := Color(0.30, 0.54, 0.25)
const LILY_PAD_COLOR := Color(0.16, 0.42, 0.20)
const DUCKWEED_DENSITY := 0.26
const LILY_DENSITY := 0.05
const DUCKWEED_MAX := 2400
const LILY_MAX := 360
## Profondeur (en cases) en-deçà de laquelle un nénuphar peut pousser (rive).
const LILY_SHALLOW_DEPTH := 0.22
## Dénivelé (cases) à partir duquel un segment de rivière devient une cascade.
const FALL_MIN_DROP := 0.75
## Pente du sol visible (cases de dénivelé par case horizontale) à partir de
## laquelle le ressaut est une CHUTE : en deçà, c'est une simple pente douce
## que le ruban d'eau courante suffit à draper.
const FALL_MIN_SLOPE := 1.2
## Rayon (cases) de la fenêtre de lissage des directions latérales du ruban :
## la rotation d'un coude se répartit sur ±`SIDE_SMOOTH_RADIUS` cases, donc la
## silhouette du virage décrit un ARC au lieu de deux bords rectilignes qui se
## coupent en un coin marqué.
const SIDE_SMOOTH_RADIUS := 0.7
## Pas de sous-échantillonnage minimal (cases) dans les virages serrés : le
## ruban gagne des sommets aux fortes courbures (le tracé ne bouge pas, le
## masque de profondeur est inchangé).
const CURVE_STEP_MIN := 0.08
const WATER_FALL_SHADER_PATH := "res://shaders/water_fall.gdshader"
## Brume/écume volumétrique au pied des cascades (voile bas animé qui se
## dissipe avec la hauteur) — uniform `mist_enabled` du shader de brume.
const WATER_MIST_SHADER_PATH := "res://shaders/water_mist.gdshader"
## Budget BORNÉ de quads de brume par carte (2 quads par chute) : garde-fou
## de performance, aucun système de particules n'est alloué.
const MIST_MAX_QUADS := 64
## Hauteur du voile vertical, en cases : proportionnelle au ressaut mais
## bornée pour que la brume reste basse (elle ne monte pas la falaise).
const MIST_HEIGHT_MIN := 0.35
const MIST_HEIGHT_MAX := 1.2
## Élargissement du voile par rapport à la largeur du pied de chute : la brume
## déborde de la nappe.
const MIST_VEIL_WIDEN := 1.6
## Longueur de la nappe de brume horizontale (vers l'aval), en largeurs de lit.
const MIST_APRON_LEN := 1.2
## Éclairage double du lit réfracté (ambiance/diffusion, uniform
## `bed_ambient_lift` des shaders d'eau et de terrain). 1 = finition active.
const BED_AMBIENT_LIFT := 1.0
## Adoucissement des nez de ruban vus de très haut (uniform
## `tip_soften_distance` du shader d'eau ; masque de pointe en COLOR.b).
const TIP_SOFTEN_DISTANCE := 1.0
## Distance (cases) sur laquelle le masque de pointe s'éteint le long du ruban :
## au-delà, le chenal n'est plus considéré comme une pointe.
const TIP_MASK_RANGE := 4.5
