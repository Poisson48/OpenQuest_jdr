# Objets 3D — carte 2.5D

Assets **procéduraux low‑poly** prêts à poser sur la grille de la carte 2.5D
(type League of Legends / Warhammer) : un mix de découpes 2D et de meshes 3D
posés sur une grille, avec un décor peint en fond. Les objets sont pensés pour
être **lisibles de dessus mais fondus dans l'illustration Valbois** : palette
terre/bois/pierre chaude et désaturée, matériaux mats, AO et détails projetés en
vertex colors, contour encre et raccord au sol.

Le kit est complété par les **textures de sol tuilables**
[`game/assets/terrain/`](../terrain/README.md) (herbe, terre/chemin, pavé).

Le kit v4 ajoute 8 bâtiments variés (forge, chapelle, grange, écurie, maison à
étage, manoir, tour de guet bois, marché couvert), 3 détails (toit à lucarne,
fontaine, puits couvert) et **3 figurines PNJ** (aventurier, marchand, garde).

Le kit v5 apporte l'**environnement** : falaise 2×2, gros rocher, arbre
majestueux, haie, bosquet, roseaux, ponton, barque, nénuphars, bannière,
clôture basse et tas de bois.

Le kit v6 apporte **10 figurines de personnages** (~1 case, socle rond, visages
peints) : 8 classes (aventurier, archère, mage, voleuse, prêtresse, garde,
marchand, villageois) et 2 créatures (gobelin, squelette), avec des tags
`class:...` / `creature:...` dans le manifeste pour les tokens de session.

Le kit v7 apporte **12 modules de toiture et de façade** pour enrichir les
bâtiments existants : toits 2 pentes, croupe, appentis, clocheton, chaume,
cheminée fumante ; panneau de colombage, porte à auvent, fenêtre à volets,
balcon, escalier extérieur et auvent d'étal. Ancre `roof` pour les modules de
toit, `wall` pour les éléments de façade.

Le kit v8 intègre **4 rochers Tripo3D retravaillés** (`bloc_rocheux_*`) comme
**rochers décoratifs / affleurements**, pas comme kit empilable : voir la
section « Rochers Tripo3D — usage décoratif » plus bas.

Le thème **Lac** inclut deux objets de rive disponibles dans la bibliothèque
3D, `terrain/galets_de_rive.glb` et `props/bois_flotte.glb`. Leurs volumes et
leurs matériaux ont été modelés dans Blender à partir de [références générées
sur fond transparent](../../../tools/blender/references/). Le pipeline
Blender exporte ensuite les GLB et rend les vignettes des modèles.

Chaque asset du catalogue possède une [référence PNG transparente](../../../tools/blender/references/).
Le pont, les galets de rive, le bois flotté, la chaîne, la lanterne et
le squelette sont modelés dans Blender d’après leur référence. Pour les
79 autres, le volume provient de l’intersection des silhouettes de face,
de droite et du dessus. Blender
simplifie le maillage et mélange les vues pour cuire la texture UV dans le
GLB. Le manifeste identifie l’image source de chaque modèle.

> Régénérer un volume avec `tools/blender/reference_hull.py`, puis
> `tools/blender/build_reference_volumes.py`. Ce dernier modélise aussi
> les pièces fines définies dans `reference_detail_models.py`. Le pont
> et les deux décors de rive sont exportés par `build_prototypes.py`.
> Voir [docs/BLENDER_PIPELINE.md](../../docs/BLENDER_PIPELINE.md) pour le
> workflow complet, la palette et les conventions.

---

## Conventions (identiques pour tous les assets)

| Contrainte | Valeur |
|---|---|
| Échelle | **1 unité Blender = 1 case de carte** (dimensions réelles ci-dessous) |
| Origine | **centre de la base**, posée sur le sol (`y = 0` en glTF/Godot) |
| Axes glTF | `+Y` = haut, face avant de l'objet vers **`+Z`** |
| Transforms | rotation/scale à 1, location à 0 (bake dans le mesh) |
| Budget | **< 5 000 triangles** par asset (contour encre inclus) ; les 4 rochers Tripo3D `bloc_rocheux_*` respectent un budget renforcé **< 1 500 triangles** (sans contour) |
| Matériaux | mats (roughness 0,92, metallic 0, specular 0,15), palette Valbois, **aucune transparence, aucune texture alpha**, faces simples (backface culling) |
| Détail | Atlas UV opaque intégré au GLB et ombrage de contact en `COLOR_0` |
| Contour | coque inversée `*_outline` en encre sombre (double le nombre de triangles) |
| Sol extérieur | **jupe de raccord** herbe/terre très plate, débordant du bâti |
| Sol intérieur | **dalle plate** bois (taverne) ou pierre (donjon) sous le meuble |
| Objets d'eau | `ponton`, `barque`, `nenuphars` : **pas de jupe**, origine au niveau de l'eau (z=0) |
| Objets muraux | origine au **pied du mur** (z=0), géométrie suspendue au-dessus ; le côté `+Y` est le mur |
| Élément de toit | `toit_lucarne` : origine à la **base du toit** (z=0), sans dalle, à poser au sommet d'un bâtiment |
| Modules de toit | `anchor="roof"` : origine à la **base du toit** (z=0), centrée, sans dalle ; à empiler sur un bâtiment (`height_above_floor` = hauteur du module) |
| Figurines PNJ | **socle rond discret**, pas de jupe (utilisables en intérieur comme en extérieur) |
| Émission | seuls la lanterne (`lamp`) et la torche (`flame`/`flame_core`) sont émissives |
| Caméra/lumière | **jamais exportées** dans le GLB |
| Vignette | `<nom>_thumb.png` 512×512, fond transparent, cadrage 3/4 identique pour tous |

L'ombre de contact est gérée **côté moteur**, rien n'est cuit dans les assets.

---

## Catalogue

93 assets (GLB). Les dimensions et les budgets actuels figurent dans
`manifest.json`. Les tableaux ci-dessous donnent les dimensions
des prototypes qui ont servi de gabarits de placement.
Pour les objets muraux et les modules de toit, les dimensions listées sont
celles de l'AABB ; `height_above_floor` (manifeste) donne la hauteur de pose
depuis le pied du mur ou la base du toit.

> **Cartes PBR dérivées** (bilan 3D/UI-UX, P1.12) : chaque atlas d'albédo
> externe peut porter deux sidecars, chargés automatiquement par le moteur
> (`meshes/materials_quality.gd`) : `<atlas>_normal.jpg` (normale) et
> `<atlas>_roughness.jpg` (rugosité). Ils sont générés depuis l'atlas par
> `tools/art/gen_pbr_maps.py` et remplacés sans toucher au moteur par de
> vraies cuissons Blender si besoin.

### Bâtiments et structures — `buildings/`

| Asset | Dimensions (cases) | Tris (mesh+contour) | Usage |
|---|---|---|---|
| `maison_petite` | 1.60 × 1.49 × 1.54 | 1 856 (928+928) | Petite habitation, annexe, échoppe ; toit ardoise |
| `maison` | 1.95 × 1.81 × 1.88 | 1 928 (964+964) | Habitation de village standard ; toit terre cuite |
| `maison_grande` | 2.26 × 2.10 × 2.17 | 2 304 (1 152+1 152) | Auberge, maison bourgeoise, bâtiment public |
| `tour` | 1.47 × 1.33 × 2.37 | 1 088 (544+544) | Tour de guet, poste de garde |
| `tour_grande` | 1.71 × 1.54 × 2.74 | 1 144 (572+572) | Donjon secondaire, tour de siège |
| `mur` | 2.36 × 0.70 × 1.30 | 784 (392+392) | Enceinte, mur de soutènement (module 2 cases) |
| `mur_coin` | 2.10 × 1.69 × 1.29 | 1 336 (668+668) | Coin d'enceinte en L |
| `herse` | 2.22 × 0.44 × 2.44 | 1 152 (576+576) | Herse / grille en fer relevable du donjon |

### Décors extérieurs — `props/`

| Asset | Dimensions (cases) | Tris (mesh+contour) | Usage |
|---|---|---|---|
| `pont` | 2.56 × 1.24 × 0.84 | 2 328 (1 164+1 164) | Passerelle en bois, culées de pierre et extrémités ouvertes |
| `caisse` | 1.07 × 1.05 × 0.76 | 688 (344+344) | Marchandise, couverture, obstacle bas |
| `caisse_grande` | 1.34 × 1.32 × 0.95 | 720 (360+360) | Cargaison, entrepôt, couvert |
| `palissade` | 2.20 × 0.51 × 1.24 | 620 (310+310) | Clôture de camp, ligne défensive (module 2 cases) |
| `puits` | 1.20 × 1.02 × 1.44 | 816 (408+408) | Point d'eau, place de village |
| `barriere` | 2.10 × 0.44 × 0.94 | 496 (248+248) | Clôture basse de chemin ou pâture |
| `bois_flotte` | 2.12 × 0.97 × 0.61 | 1 464 (732+732) | Branche fourchue échouée sur la rive |
| `etal_marche` | 1.96 × 1.53 × 2.00 | 1 792 (896+896) | Étal de marché, auvent à rayures |
| `tonneau` | 0.92 × 0.91 × 0.84 | 648 (324+324) | Tonneau cerclé de métal |
| `lanterne` | 0.84 × 0.84 × 2.30 | 396 (198+198) | Lanterne sur poteau, fanal émissif |
| `banc` | 1.32 × 0.68 × 0.98 | 488 (244+244) | Banc de place / jardin |
| `panneau` | 0.87 × 0.78 × 2.01 | 344 (172+172) | Panneau indicateur, deux flèches |
| `charrette` | 1.61 × 1.74 × 0.94 | 1 208 (604+604) | Charrette à bras, roues et brancards |
| `botte_foin` | 1.10 × 0.85 × 0.67 | 548 (274+274) | Botte de foin liée |

### Kit intérieur v3 — taverne & donjon — `props/`

| Asset | Dimensions (cases) | Tris (mesh+contour) | Usage |
|---|---|---|---|
| `table_tabourets` | 1.74 × 1.76 × 1.29 | 1 400 (700+700) | Table ronde + 3 tabourets, chope et bouteille |
| `comptoir` | 2.34 × 1.28 × 1.87 | 2 536 (1 268+1 268) | Comptoir + arrière-bar à bouteilles |
| `tonneau_couche` | 1.18 × 0.98 × 0.75 | 784 (392+392) | Tonneau couché sur cales, robinet |
| `tapis` | 2.02 × 1.26 × 0.08 | 1 352 (676+676) | Tapis à motif losange (plaque plate opaque) |
| `lit` | 1.48 × 2.04 × 0.78 | 888 (444+444) | Lit de taverne (bois, matelas, couverture) |
| `torche_murale` | 0.22 × 0.51 × 0.89 · **h sol 2.39** | 308 (154+154) | Torche murale émissive (flamme) |
| `chaine_murale` | 0.29 × 0.19 × 1.64 · **h sol 1.73** | 1 144 (572+572) | Chaîne et anneau muraux |
| `sarcophage` | 1.44 × 0.96 × 1.02 | 760 (380+380) | Sarcophage de pierre avec gisant |
| `pile_os` | 1.32 × 1.06 × 0.41 | 984 (492+492) | Pile d'os et de crânes |
| `enseigne` | 1.04 × 1.00 × 1.08 · **h sol 2.53** | 1 080 (540+540) | Enseigne de taverne suspendue (potence + panneau peint) |

### Kit village v4 — bâtiments variés & figurines — `buildings/` / `props/`

| Asset | Catégorie | Dimensions (cases) | Tris (mesh+contour) | Usage |
|---|---|---|---|---|
| `forge` | buildings | 2.45 × 2.17 × 2.57 | 2 068 | Forge : pierre, grosse cheminée, enclume, tonnelet |
| `chapelle` | buildings | 2.58 × 2.62 × 3.40 | 1 648 | Chapelle de village : clocher, flèche, vitraux |
| `grange` | buildings | 2.93 × 3.18 × 2.48 | 2 488 | Grange à colombages, grandes portes |
| `ecurie` | buildings | 2.88 × 2.51 × 2.35 | 2 208 | Écurie ouverte : stalles, abreuvoir, foin |
| `maison_etage` | buildings | 2.24 × 2.05 × 3.17 | 2 128 | Maison à étage avec encorbellement |
| `manoir` | buildings | 3.94 × 3.13 × 3.66 | 3 036 | Manoir / petit château : tourelle, aile, porche |
| `tour_guet_bois` | buildings | 1.91 × 1.93 × 3.54 | 2 392 | Tour de guet en bois : plateforme, échelle |
| `marche_couvert` | buildings | 3.15 × 2.74 × 2.96 | 1 808 | Marché couvert : poteaux, toit, étals, lanternes |
| `toit_lucarne` | buildings | 1.53 × 1.13 × 0.87 | 372 | Élément de toit à lucarne + cheminée (posé sur un bâtiment) |
| `fontaine` | props | 2.10 × 2.29 × 1.41 | 1 064 | Fontaine de place : bassin, colonne, vasque |
| `puits_couvert` | props | 1.69 × 1.71 × 2.29 | 1 400 | Puits couvert : margelle, 4 poteaux, poulie |
| `pnj_aventurier` | props | 0.70 × 0.70 × 1.08 | 776 | Figurine PNJ aventurier (cape, épée, sacoche) |
| `pnj_marchand` | props | 0.74 × 0.70 × 1.21 | 944 | Figurine PNJ marchand (chapeau, bourse, ballot) |
| `pnj_garde` | props | 0.85 × 0.70 × 1.78 | 956 | Figurine PNJ garde (casque, lance, bouclier) |

### Kit environnement v5 — relief, forêt, eau — `terrain/` / `vegetation/` / `props/`

| Asset | Catégorie | Dimensions (cases) | Tris (mesh+contour) | Usage |
|---|---|---|---|---|
| `falaise` | terrain | 2.32 × 2.31 × 2.00 | 1 552 | Module 2×2 de falaise : roche, dalles, plateau herbeux |
| `gros_rocher` | terrain | 2.12 × 1.88 × 1.36 | 620 | Gros rocher en trois blocs avec mousse |
| `arbre_majestueux` | vegetation | 2.52 × 2.29 × 4.43 | 1 580 | Grand arbre : racines, branches, large houppier |
| `haie` | vegetation | 2.47 × 0.90 × 0.95 | 520 | Haie taillée (module 2 cases) |
| `bosquet` | vegetation | 2.41 × 2.37 × 2.48 | 1 004 | Bosquet : trois jeunes arbres et sous-bois |
| `roseaux` | vegetation | 1.44 × 1.17 × 1.74 | 1 088 | Roseaux de berge : tiges, épis, feuilles |
| `ponton` | props | 2.26 × 0.92 × 1.28 | 984 | Ponton sur pilotis, planches, corde |
| `barque` | props | 1.88 × 0.98 × 0.50 | 952 | Barque creuse : coque, bancs, rames, corde |
| `nenuphars` | vegetation | 1.33 × 1.01 × 0.19 | 728 | Touffe de nénuphars flottants et fleurs |
| `banniere` | props | 1.34 × 0.89 × 2.97 | 712 | Bannière sur mât : emblème et fanion |
| `cloture_basse` | props | 2.21 × 0.41 × 0.68 | 624 | Clôture basse (module 2 cases) |
| `tas_de_bois` | props | 1.38 × 1.00 × 1.04 | 1 360 | Bûches empilées et hache plantée |

### Kit personnages v6 — figurines & créatures — `props/`

Toutes : socle rond discret (sans jupe), origine au pied, ~1 case de large,
visage peint, couleurs distinctes lisibles de dessus, tags `class:...` ou
`creature:...` dans `manifest.json`.

| Asset | Tags | Dimensions (cases) | Tris (mesh+contour) | Description |
|---|---|---|---|---|
| `pnj_aventurier` | class:aventurier | 0.86 × 0.70 × 1.14 | 1 016 | Épée, bouclier, cape, sac à dos |
| `pnj_archere` | class:archere | 0.70 × 0.70 × 1.24 | 1 072 | Arc, carquois et flèches, capuche |
| `pnj_mage` | class:mage | 0.83 × 0.70 × 1.80 | 1 284 | Robe, chapeau pointu, bâton à orbe, barbe |
| `pnj_voleuse` | class:voleuse | 0.70 × 0.70 × 1.00 | 792 | Capuche, écharpe, deux dagues |
| `pnj_pretresse` | class:pretresse | 0.70 × 0.70 × 1.39 | 1 232 | Robe longue, cape, symbole sacré, diadème |
| `pnj_garde` | class:garde | 0.85 × 0.70 × 2.01 | 900 | Armure, casque à plumet, hallebarde |
| `pnj_marchand` | class:marchand | 0.84 × 0.70 × 1.60 | 1 120 | Chapeau large, sac de marchandises, bâton |
| `pnj_villageois` | class:villageois | 0.81 × 0.70 × 1.05 | 1 016 | Tunique, tablier, seau |
| `pnj_gobelin` | creature:gobelin | 0.62 × 0.62 × 0.86 | 716 | Petit, vert, grandes oreilles, dague |
| `pnj_squelette` | creature:squelette | 0.68 × 0.66 × 1.19 | 1 096 | Ossature, crâne, épée rouillée |

Les 3 noms historiques (`pnj_aventurier`, `pnj_marchand`, `pnj_garde`) sont
conservés pour ne pas casser le code de démo : ils ont simplement été enrichis
et re-taggés. Le choix par hash peut désormais piocher dans les 10 (filtrer
`tags` sur `class:` / `creature:`).

### Kit modules v7 — toitures & façades — `buildings/`

Modules à poser sur les bâtiments existants. `anchor="roof"` = origine à la base
du toit (z=0, centrée) ; `anchor="wall"` = origine au pied du mur (mur côté +Y) ;
`escalier_exterieur` est au sol (`anchor="base"`).

| Asset | Ancre | Dimensions (cases) | Hauteur de pose (cases) | Tris (mesh+contour) | Usage |
|---|---|---|---|---|---|
| `toit_2pentes` | roof | 2.16 × 2.12 × 0.95 | 0.94 | 760 | Toit 2 pentes 2×2, tuiles + faîtière |
| `toit_croupe` | roof | 2.21 × 2.11 × 0.94 | 0.94 | 496 | Toit à croupe 2×2 |
| `toit_appentis` | roof | 2.12 × 1.11 × 0.66 | 0.65 | 624 | Appentis 2×1, un pan |
| `toit_clocheton` | roof | 0.65 × 0.65 × 1.82 | 1.81 | 312 | Clocheton de faîtage |
| `toit_chaume` | roof | 2.14 × 2.15 × 1.07 | 1.06 | 1 064 | Toit en chaume 2×2 |
| `cheminee_fumante` | roof | 0.82 × 0.64 × 2.54 | 2.53 | 536 | Cheminée + fumée opaque stylisée |
| `colombage_panneau` | wall | 2.06 × 0.20 × 1.81 | 1.80 | 840 | Panneau de colombage 2×1 |
| `porte_auvent` | wall | 1.37 × 0.74 × 2.36 | 2.35 | 760 | Porte + auvent |
| `fenetre_volets` | wall | 1.58 × 0.24 × 1.04 | 1.70 | 552 | Fenêtre à volets ouverts |
| `balcon_bois` | wall | 1.08 × 0.57 × 0.91 | 1.62 | 632 | Balcon 1×1 avec garde-corps |
| `escalier_exterieur` | base | 1.06 × 2.06 × 1.97 | 1.97 | 680 | Escalier bois 1×2 |
| `auvent_etal` | wall | 2.09 × 1.40 × 0.60 | 2.60 | 1 064 | Auvent d'étal rayé 2×1 |

### Végétation — `vegetation/`

| Asset | Dimensions (cases) | Tris (mesh+contour) | Usage |
|---|---|---|---|
| `arbre` | 1.03 × 1.05 × 2.10 | 396 (198+198) | Forêt, bosquet, bord de chemin (feuillu) |
| `arbre_automne` | 1.03 × 1.05 × 2.10 | 396 (198+198) | Variante de teinte ocre (même géométrie) |
| `buisson` | 1.23 × 1.07 × 0.78 | 492 (246+246) | Buisson touffu avec fleurs |

### Terrain — `terrain/`

| Asset | Dimensions (cases) | Tris (mesh+contour) | Usage |
|---|---|---|---|
| `rocher` | 1.45 × 1.18 × 0.87 | 352 (176+176) | Obstacle, relief, décor minéral |
| `galets_de_rive` | 1.79 × 1.36 × 0.92 | 480 (240+240) | Trois galets moussus |
| `bloc_rocheux_socle` | 1.86 × 2.05 × 1.11 | 1 014 | Affleurement bas à deux assises (Tripo3D, décor) |
| `bloc_rocheux_bloc` | 1.71 × 1.95 × 0.63 | 973 | Dalle rocheuse compacte et fissurée (Tripo3D, décor) |
| `bloc_rocheux_coin` | 1.46 × 1.75 × 1.41 | 1 028 | Rocher incliné en arête (Tripo3D, décor) |
| `bloc_rocheux_couronne` | 1.53 × 2.00 × 0.47 | 1 036 | Dalle plate basse, pierre affleurante (Tripo3D, décor) |

### Rochers Tripo3D — usage décoratif — `terrain/`

Les quatre `bloc_rocheux_*` viennent de modèles **générés par le service
Tripo3D** (`artifacts/tripo-review/rock-kit/`, modèle `P1-20260311`). Ils
avaient été produits pour un kit de mur empilable, mais leur face supérieure
est trop plate et leurs volumes ne s'emboîtent pas : ils ont donc été
**laissés hors du kit empilable** et sont désormais livrés comme **rochers
décoratifs / affleurements**. Le kit empilable reste celui du projet
(`rocher`, `gros_rocher`, `falaise`) et le planificateur
`procedural_rock_wall.gd`.

| Asset | Tripo3D source | Dimensions (cases) | Tris | Rôle décoratif |
|---|---|---|---|---|
| `bloc_rocheux_socle` | `rocher_socle` | 1.86 × 2.05 × 1.11 | 1 014 | Massif bas à deux assises, décor de bord de chemin |
| `bloc_rocheux_bloc` | `rocher_bloc` | 1.71 × 1.95 × 0.63 | 973 | Dalle fissurée affleurant du sol, obstacle bas |
| `bloc_rocheux_coin` | `rocher_coin` | 1.46 × 1.75 × 1.41 | 1 028 | Rocher incliné en arête, pierre levée / entrée de grotte |
| `bloc_rocheux_couronne` | `rocher_couronne` | 1.53 × 2.00 × 0.47 | 1 036 | Dalle plate, pierre affleurante / support de décor |

Ce qui les distingue du kit Valbois :

- **Pas de coque d'encre** (`*_outline`) : le budget renforcé de 1 500
  triangles ne permet pas de doubler le maillage ; le contour encre est donc
  absent, à réserver aux assets du kit historique.
- **Textures embarquées** : albédo et normale 512 JPEG (pierre chaude
  désaturée de la palette Valbois), matériau mat (`metallic 0`,
  `roughness 0,92`), aucune transparence. Les textures sont dans le GLB :
  l'asset est autonome.
- **Vertex colors** : `COLOR_0` porte l'AO, un mottling léger et une teinte de
  mousse sur les faces tournées vers le ciel ; c'est le même multiplie-color
  que le reste du kit (voir « Chargement côté Godot »).
- **Non empilables** : ce sont des décors posés au sol, pas des modules de mur.
  L'éditeur les pose à l'échelle ~1 case (ils font 1,5 à 2 cases de large) ;
  les tourner librement pour varier la silhouette. Ils se marient bien avec
  les cailloux `caillou_*` posés au pied.

Pour les régénérer : `tools/blender/build_tripo_rocks.py` (voir
« Régénérer les assets »). La revue avant/après est documentée dans
[`docs/RAPPORT_TRIPO_ROCKS.md`](../../../docs/RAPPORT_TRIPO_ROCKS.md).


Chaque asset est accompagné de sa vignette : `props/lit_thumb.png`, etc.
Le fichier `manifest.json` liste tout (nom, catégorie, dimensions, hauteur au
pied du mur éventuelle, ancre, triangles, description) — il est **informatif** :
l'éditeur peut scanner les dossiers.
`_planche_assets7.png` est la planche de contrôle courante (textures de sol +
80 objets). `_planche_assets.png` à `_planche_assets6.png` sont les planches
historiques des kits v1 à v6.

---

## Chargement côté Godot

```gdscript
const OBJECTS3D_DIR := "res://assets/objects3d"

func spawn_object(category: String, asset_name: String, cell: Vector2i) -> Node3D:
    var path := "%s/%s/%s.glb" % [OBJECTS3D_DIR, category, asset_name]
    var packed := load(path) as PackedScene
    if packed == null:
        push_error("Asset 3D introuvable : " + path)
        return null
    var node := packed.instantiate() as Node3D
    node.position = Vector3(cell.x, 0.0, cell.y)  # origine au pied
    # 1 unité = 1 case : scale = taille de case si la scène n'est pas déjà en cases
    _prepare_mesh_node(node)
    add_child(node)
    return node

func _prepare_mesh_node(root: Node) -> void:
    for child in root.get_children():
        if child is MeshInstance3D:
            # La coque d'encre ne doit pas projeter d'ombre (sinon elle
            # assombrit tout l'objet et le sol).
            if child.name.ends_with("_outline"):
                child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        _prepare_mesh_node(child)
```

Points d'intégration importants :

- **Origine au pied** : `position` = point au sol ; la face avant regarde `+Z`.
- **Objets muraux** (`torche_murale`, `chaine_murale`, `enseigne`) : l'origine
  est au pied du mur, la géométrie est suspendue au-dessus. Tourner l'objet
  pour que son côté `+Y` (le mur) soit contre le mur de la scène.
- **Élément de toit** (`toit_lucarne`) : à poser au sommet d'un bâtiment, origine
  à la base du toit ; pas de dalle de sol.
- **Figurines** : socle rond, origine au pied ; utilisables comme props ou
  tokens. 10 figurines v6 taguées `class:...` / `creature:...` dans le manifeste
  (échelle ~1 case, hauteurs 0,86 à 2,01).
- **Modules de toit** (`anchor="roof"`) : poser au sommet d'un bâtiment, origine
  à la base du toit ; `height_above_floor` donne la hauteur du module. Ne pas
  leur appliquer de dalle de sol.
- **Éléments de façade** (`anchor="wall"`) : tourner pour que le côté `+Y` soit
  contre le mur ; la fenêtre et le balcon sont livrés à leur hauteur de pose
  (origine au pied du mur).
- **Objets d'eau** (`ponton`, `barque`, `nenuphars`) : pas de jupe ; poser à la
  surface de l'eau (origine z=0 = niveau de l'eau), le moteur anime le plan d'eau.
- **Falaise** : module 2×2 à poser en bord de relief ; le plateau herbeux est
  au sommet, les faces rocheuses sur les côtés.
- **Contour** : le GLB contient deux meshes (`<nom>` et `<nom>_outline`).
  Mettre `cast_shadow = SHADOW_CASTING_SETTING_OFF` sur `*_outline`.
- **Vertex colors** : `COLOR_0` multiplie la couleur de base. Godot 4
  l'applique automatiquement à l'import glTF ; si un matériau semble plat,
  activer `Vertex Color > Use as Albedo` sur le `StandardMaterial3D`.
- **Faces simples** : `doubleSided: false` dans le GLB (indispensable au
  contour). Ne pas forcer le rendu double face côté moteur.
- **Émission** : `lamp` (lanterne) et `flame`/`flame_core` (torche) exportent
  un `emissiveFactor` ; utilisables comme lumière douce côté moteur.
- **Sol** : textures tuilables dans `game/assets/terrain/` (voir
  [`../terrain/README.md`](../terrain/README.md)).
- Dimensions en cases : voir les tableaux (ex. `pont` = 2,56 cases).
- La vignette `<nom>_thumb.png` est utilisable telle quelle dans la
  bibliothèque d'assets (fond transparent, même angle pour tous).

---

## Régénérer les assets

Pour reconstruire un modèle à partir de son image, utiliser Python avec
NumPy, Pillow, SciPy et scikit-image, puis Blender.

```powershell
$inputDir = Join-Path $env:TEMP 'openquest-volume-input'
$stageDir = Join-Path $env:TEMP 'openquest-volume-models'
$manifest = 'game/assets/objects3d/manifest.json'
$refs = 'tools/blender/references'
python tools/blender/reference_hull.py --manifest $manifest --references $refs --out $inputDir --only maison
& 'C:\Program Files\Blender Foundation\Blender 5.0\blender.exe' --background --python-exit-code 1 `
  --python tools/blender/build_reference_volumes.py -- --manifest $manifest `
  --references $refs --input $inputDir --out $stageDir --only maison
```

La sortie de Blender contient le GLB, sa vignette et le manifeste mis à jour.

### Preset HD (chantier C — bâti/décors)

Le pipeline est paramétrable : géométrie reconstruite sur une grille plus fine,
budget de triangles relevé, et surtout **texture par UV de projection continus**
(la planche de référence EST la texture ; plus de bake par îlots de 18 px qui
rendait les surfaces « bouillies »). Preset utilisé pour le kit HD :

```powershell
# 1) Reconstruction des volumes (Python : numpy/scipy/scikit-image)
python tools/blender/reference_hull.py --manifest game/assets/objects3d/manifest.json `
  --references tools/blender/references --out $inputDir `
  --hull-size 128 --atlas-tile 768 --only maison,forge

# 2) Export Blender (UV de projection + LOD générés à l'import Godot)
& "C:\Program Files\Blender Foundation\Blender 4.5\blender.exe" --background `
  --python-exit-code 1 --python tools/blender/build_reference_volumes.py -- `
  --manifest game/assets/objects3d/manifest.json --references tools/blender/references `
  --input $inputDir --out $stageDir --only maison,forge `
  --tris-budget 6000 --tri-scale 3 `
  --image-format JPEG --image-quality 88 --triangle-limit 14000
```

Repères : `--hull-size` 64 = historique, 128 = HD ; `--atlas-tile` 256 =
historique, 768 ≈ résolution native d'une vue (3×768 de large pour l'atlas) ;
`--tris-budget` plafonne le mesh de base, `--tri-scale` multiplie les triangles
du manifeste ; `--triangle-limit` relève le garde-fou global.
La végétation fine (roseaux, buissons, haies, nénuphars) n'utilise PAS ce
pipeline : voir `tools/blender/build_vegetation_cards.py` (cartouches alpha).

Les commandes suivantes concernent le kit de prototypes d’origine.

```powershell
# Tout : GLB + vignettes + contrôle + textures de sol + planche v3
.\tools\blender\run_build.ps1

# Uniquement certains objets (itération)
.\tools\blender\run_build.ps1 -Only maison,mur,lit

# Fallback si EEVEE ne rend pas sur la machine (Cycles CPU)
.\tools\blender\run_build.ps1 -Engine cycles -Samples 24

# Sans textures de sol (si Pillow absent)
.\tools\blender\run_build.ps1 -SkipTerrainTextures

# Textures de sol seules + planche de contrôle
python tools/blender/make_terrain_textures.py
python tools/blender/make_contact_sheet.py --out game/assets/objects3d/_planche_assets7.png --terrain
```

Appel direct sans le wrapper :

```powershell
& "C:\Program Files\Blender Foundation\Blender 4.5\blender.exe" `
    --background --python-exit-code 1 `
    --python tools/blender/build_prototypes.py -- --only lit,torche_murale
```

Exporter un `.blend` d'artiste (contour encre optionnel) :

```powershell
& "C:\Program Files\Blender Foundation\Blender 4.5\blender.exe" `
    --background --python-exit-code 1 `
    --python tools/blender/export_blend.py -- `
    --input "D:\3d\maison.blend" --name maison --category buildings --outline
```

Régénérer les 4 rochers Tripo3D (GLB + vignettes + manifeste + rapport de
mesures) :

```powershell
& "C:\Program Files\Blender Foundation\Blender 4.5\blender.exe" `
    --background --python-exit-code 1 `
    --python tools/blender/build_tripo_rocks.py
# variantes : --only bloc_rocheux_socle, --no-thumbs, --smooth, --no-moss
# reprise manifeste seule : --manifest-only
python tools/blender/verify_glb.py --only bloc_rocheux_socle ...  # via Blender
```

Les sources Tripo recolées sont lues dans
`artifacts/tripo-review/rock-kit/recolored_1024/` ; le rapport de build est
écrit dans `artifacts/tripo-review/rock-kit/build_report.json`.

---

## Ajouter un objet

1. **Objet procédural** (aucun asset externe) : ajouter une fonction
   `build_<nom>(mats)` dans `tools/blender/build_prototypes.py`, puis une entrée
   `AssetSpec` (catégorie, description, tags, variantes éventuelles, `anchor`).
   Le pipeline applique automatiquement subdivision, AO/mottling, contour et
   raccord au sol. Pour un objet mural, utiliser `anchor="wall"` et construire
   le mesh avec le mur en `+Y` et le sol en `z=0`.
2. **Objet modélisé à la main** : livrer un `.blend` propre (un mesh, transforms
   appliquées, origine au pied, face avant vers `-Y` dans Blender, pas de
   caméra/lumière), puis passer par `export_blend.py` (éventuellement
   `--apply-transforms --origin-base --outline`).
3. Régénérer : `.\tools\blender\run_build.ps1 -Only <nom>` puis vérifier le
   récapitulatif, la planche de vignettes et `verify_glb.py`.

Le nommage est en **minuscules ASCII snake_case** (`table_tabourets`,
`torche_murale`) ; les variantes utilisent un suffixe de taille/teinte.
