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
