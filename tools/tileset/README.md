# Tileset simple 16 px (carte 2D)

Generateur reproductible de l'atlas de terrains pixel-art de la carte 2D simple.
Contrat de reference : [`docs/CARTE_2D_CONTRAT_ATLAS.md`](../../docs/CARTE_2D_CONTRAT_ATLAS.md) (sections 2 et 4).
Palette source de verite : [`quest_palette.py`](quest_palette.py) (non modifiee par ce generateur).

## Regeneration

Depuis la racine du depot (`D:\git\OpenQuest_jdr_2d`) :

```powershell
& 'C:\Users\Leo\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' `
    tools/tileset/gen_simple_tileset.py
```

Le script est **idempotent** (memes octets a chaque execution) et **echoue**
(`AssertionError`, code de sortie non nul) si une verification du contrat casse.
Il n'ecrit jamais partiellement : les 4 fichiers ne sont sauvegardes qu'apres
toutes les assertions.

## Fichiers produits

| Fichier | Contenu |
|---|---|
| `game/assets/tiles/simple/simple_tileset.png` | atlas 752x496 px, tuiles 16x16, 47 colonnes (variantes blob) x 31 lignes |
| `game/data/tileset_simple.json` | manifeste schema 1 (`maskToVariant` 256 entiers, `terrains`, `priority`, `decor`) |
| `docs/screenshots/carte_2d_tileset_preview.png` | carte d'apercu 20x15 composee (algorithme du contrat §2.4), upscale nearest x4 (1280x960) |
| `docs/screenshots/carte_2d_tileset_atlas.png` | planche de toutes les variantes par terrain/frame, x4, libellee (variantes sur damier neutre) |

## Atlas

- Une ligne d'atlas = un terrain / une frame d'animation ; colonnes `0..46` = les 47
  variantes blob, toujours dans le meme ordre pour tous les terrains.
- Ordre des variantes : les 47 masques canoniques tries par valeur croissante.
  `blob.MASK_TO_VARIANT` (ecrit dans le manifeste) est la seule source de verite.
- Lignes 0..26 : terrains (21 ids de `game/data/tiles.json`) ; `water` et `ocean`
  occupent 4 lignes consecutives (4 frames). Lignes 27..30 : decors semes.
- Styles d'autotile :
  - `blob` : bord transparent 2 px + liseré sombre 1 px + dithering 1 px, coins
    arrondis (rayon 3 px) et encoches concaves ;
  - `foam` : bord d'eau = 2 px transparents + dithering + ecume claire sur 2-3 px,
    coins arrondis ; la variante interieure (masque 255) ne porte **aucune** ecume ;
  - `solid` : tuile pleine (murs / sols construits), liseré 1 px uniquement sur les
    cotes ouverts, motifs (paves, briques, planches) decales pour que le pavage
    reste continu d'une tuile a l'autre.
- Masque 8 bits : `bit0=N, bit1=NE, bit2=E, bit3=SE, bit4=S, bit5=SW, bit6=W, bit7=NW`.
  Une diagonale sans ses deux cardinaux de support est ignoree (reduction -> 47 cas).
- Aucune transparence partielle : alpha = 0 ou 255. Aucune couleur hors palette.

## Apercu (pilote Python, hors Godot)

L'apercu applique exactement le contrat §2.4 :
1. fond opaque : `baseTerrain` (grass) variant masque 255 sur toutes les cases ;
2. surcouches : terrain de chaque case != base, dans l'ordre de `priority`, avec
   `variants[maskToVariant[masque]]` (mask hors carte = meme terrain) ;
3. decors : seulement sur les cases `decor.terrain` de masque 255, si
   `hash(x, y) < chance`, avec variante choisie par le meme hash ;
4. eau : frame fixe (`WATER_FRAME = 2`).

## Verifications automatiques (13 400+ assertions)

- atlas 752x496 px, 47 variantes par ligne, 31 lignes toutes remplies ;
- `maskToVariant` : 256 entiers 0..46, coherent avec la reduction du masque,
  idempotent, et **commute avec les 8 symetries** du groupe diedral (D4) ;
- les 21 terrains de `game/data/tiles.json` couverts exactement, styles dans
  `blob|solid|foam`, frames >= 4 pour l'eau/ocean ;
- **pavage continu** : variante masque 255 = motif pur, 100 % opaque, sans liseré
  ni ecume de bord ; les cotes fermes d'une variante de bord ne portent pas de
  liseré ; coller une tuile en 2x2 ne cree ni cadre ni couture ;
- silhouette alpha symetrique (rotations/miroirs) pour les 47 variantes ;
- eau : 4 frames distinctes, silhouette identique entre frames ;
- palette respectee sur 100 % des pixels opaques, alpha uniquement 0/255 ;
- decors transparents + motif, dans la tuile ;
- manifeste JSON rechargeable, ordonne, serialisation deterministe ;
- apercu 1280x960 entierement opaque et varie.

## Fichiers du generateur

- `blob.py` : masque 8 bits -> 47 variantes, couverture/coins/encoches, symetries ;
- `tile_art.py` : textures des 21 terrains, styles d'autotile (blob/foam/solid),
  decors, palette importee depuis `quest_palette.py` ;
- `gen_simple_tileset.py` : layout de l'atlas, manifeste, apercu/vue planche,
  assertions, ecriture des fichiers.

---

# Decors (props) pixel-art 16 px + variantes

Generateur reproductible de la planche de decors (`game/data/props_simple.json`,
contrat §3 bis.2). Palette source : [`quest_palette.py`](quest_palette.py)
(lecture seule). Les cartes gardent leurs `asset` peints : le moteur substitue
un sprite pixel seulement quand le manifeste fournit une correspondance.

## Regeneration

```powershell
& 'C:\Users\Leo\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' `
    tools/tileset/gen_simple_props.py
```

Idempotent, **echoue** (code de sortie non nul) si une assertion casse. Les
ecritures sont **atomiques** (fichier `.tmp` puis renommage) car le manifeste et
la planche sont lus par le moteur/le renderer pendant la generation.

## Fichiers produits

| Fichier | Contenu |
|---|---|
| `game/assets/tiles/simple/simple_props.png` | planche transparente, unite 16 px, rect principal + variantes de chaque decor |
| `game/data/props_simple.json` | manifeste schema 1 : `id`, `rect`, `cells`, `anchor`, `shadow`, `match`, et `variants` optionnel |
| `docs/screenshots/carte_2d_props_preview.png` | planche complete a 3x (principal et variantes cote a cote, libelles v0/v1/...) |
| `docs/screenshots/carte_2d_props_village.png` | mockup de village a 3x : variantes d'arbres/batiments melangees, decors de marqueurs |

## Champ optionnel `variants` (retrocompatible)

Chaque entree du manifeste garde son `rect` principal (compatibilite totale).
Les decors repetes portent en plus :

```jsonc
{
  "id": "arbre",
  "rect": [72, 2, 16, 32],          // rect principal (fallback)
  "variants": [                     // 2 a 3 rects supplementaires, meme taille
    [90, 2, 16, 32],
    [108, 2, 16, 32]
  ],
  "cells": [1, 1], "anchor": "bottom-center", "shadow": 0.6,
  "match": ["arbre", "arbre_automne"]
}
```

Semantique :

- `variants` est **optionnel** : absent = une seule apparence (rect principal).
- chaque rect de `variants` a **la meme taille** que `rect` ; `cells`,
  `anchor` et `shadow` restent ceux de l'entree (l'empreinte au sol ne change pas) ;
- le moteur choisit une variante par **hash deterministe de l'id/position**
  (meme case = meme apparence d'une frame a l'autre), et retombe sur `rect`
  principal si le champ est absent ou invalide ;
- un lecteur qui ignore `variants` continue d'afficher le rect principal :
  aucune carte ni aucun rendu existant ne casse.

Variantes livrees (26) : `arbre_valbois` x3, `arbre` x2, `chene_isole` x2,
`sapin` x3, `buisson` x2, `fleurs_sauvages` x2, `rocher` x2, `tas_foin` x2,
`tonneau` x2, `maison` x2 facades, `auberge` x2, `grange` x2. Chaque variante
est visiblement distincte (forme/teinte/motif) tout en restant dans le meme
style et la meme palette.

## Decors de marqueurs (`crane`, `oriflamme`)

Deux decors 16x16 `cells [1,1]` pour les marqueurs de session :

- `crane` (Danger) : cranes/os, `match` `["crane", "skull"]` ;
- `oriflamme` (Quete) : banniere sur hampe, `match` `["oriflamme", "banniere", "drapeau"]`.

Leurs mots-cles ne correspondent a aucun fichier peint existant : ils ne
detournent pas les correspondances de decors historiques.

## Verifications automatiques

- 40 entrees = 38 du contrat §3 bis.3 + `crane` + `oriflamme` ; 26 variantes ;
- toutes les frames (principal + variantes) : rects dans la planche, sans
  chevauchement, couverture exacte, fond transparent, alpha 0/255 uniquement ;
- chaque variante : meme taille que le rect principal, sprite non vide, ancrage
  au sol (derniere ligne occupee), couleurs 100 % palette, au moins 3 valeurs ;
- variantes distinctes : signatures pixels uniques, ecart >= 10 % avec le
  principal et >= 8 % entre variantes ;
- JSON valide/rechargeable, `variants` = tableaux de 4 entiers, uniquement sur
  les ids concernes ; correspondances de noms de fichiers peints inchangees
  (42/42) ; asset inconnu -> aucun match ;
- rendu deterministe (second rendu identique) et apercus 3x generes.

## Fichiers du generateur props

- `props_pixelart.py` : boite a outils pixel-art (Canvas, outline automatique,
  primitives toits/fenetres/murs/roues), 40 decors + 26 variantes ;
- `gen_simple_props.py` : layout de la planche (groupes principal + variantes),
  manifeste, assertions, apercu planche, mockup village, ecritures atomiques.

