# Carte 2D simple — état des lieux et cible « RPG Maker / Pokémon DS »

> **Branche** : `feat/carte-2d-simple` (depuis `main` @ `bf6daa1`) · **Worktree** : `D:\git\OpenQuest_jdr_2d`
> **Date** : 30 octobre 2026
>
> **Objectif produit (demande utilisateur)** : « bosser sur la map 2D simple du jeu,
> ça doit permettre de tout faire mais de façon extrêmement simplifiée. Si on
> atteint du niveau graphique type RPG Maker ou Pokémon sur DS, on est bon. »
>
> **Documents liés** :
> - [CARTE_2D_CONTRAT_ATLAS.md](./CARTE_2D_CONTRAT_ATLAS.md) — contrat technique assets ↔ moteur
> - [CARTE_2D_FONCTIONNEL.md](./CARTE_2D_FONCTIONNEL.md) — inventaire fonctionnel vérifié (76 fonctions)
> - [INTERACTIVE_MAPS.md](./INTERACTIVE_MAPS.md) — architecture dual-mode simple/complexe
> - [MAP_EDITOR.md](./MAP_EDITOR.md) — éditeur de cartes
>
> **Captures de référence** : `docs/screenshots/carte_2d_final_*.png` (état final),
> `docs/screenshots/carte_2d_avant_*.png` (avant la refonte), aperçus assets
> `carte_2d_tileset_preview.png`, `carte_2d_characters_preview.png`, `carte_2d_props_preview.png`.

---

## 1. Résumé exécutif

La carte simple **existe déjà et elle est fonctionnellement riche** : éditeur 2D
complet (peinture de terrain, décors, marqueurs, lieux, notes, brouillard,
mesure, undo/redo, biblio d'assets), session MJ/joueur, navigation monde ↔
local, brouillard par cases, sauvegarde. Le détail vérifié est dans
[CARTE_2D_FONCTIONNEL.md](./CARTE_2D_FONCTIONNEL.md).

**Le problème n'était pas la fonctionnalité, c'était le rendu.** Avant cette
branche : sol en damier (aplats + textures peintes répétées, aucune transition),
PNJ immobiles toujours de face, aucune profondeur (pas de tri Y, pas d'ombres),
mélange de styles (découpes peintes IA + emojis + aplats).

**Résultat de la branche** : le mode simple rend désormais **un jeu de rôle 2D
tuilé de type RPG Maker / Pokémon DS** — atlas pixel-art 16 px autotilé (47
variantes par terrain, transitions douces, eau animée), feuille de personnages
chibi 16×32 (4 directions × 3 frames de marche), 38 décors pixel-art substitués
automatiquement aux découpes peintes, tri Y + ombres de contact, décors de sol
semés. Une **carte vitrine** 36×24 (`demo-village-simple`) exerce tout le mode :
rivière, pont, place pavée, commerces, PNJ, lieux et marqueurs.

**Round 2 (même branche)** : les manques fonctionnels majeurs de l'audit ont été
traités — **outil Token/PJ/PNJ dans l'éditeur** (pose, nom, rôle, caché MJ,
inspecteur, undo, sauvegarde), **brouillard local réellement rendu et
explorable** (révélé autour des pions à la pose/déplacement, fog peint en
éditeur repris en session), **filtre vue joueur** (tokens gmOnly/hidden non
envoyés au joueur), **notes MJ visibles du seul MJ**, **outil Mesure en
session**, **outils Voile+/Voile− (brouillard) pour le MJ**, **garde de
sauvegarde** avant de quitter l'éditeur.

**Round 3 (même branche)** : **zones et effets** arrivent dans le mode simple
(outils éditeur rond/rect/effet, rendu 2D pixel animé au sol et au-dessus des
acteurs, pose en session MJ, filtrage joueur, déclenchement visuel), l'**import/
export JSON de carte** et l'**import de décors dans la biblio simple** sont
livrés, une **carte monde démo** (`demo-valbois-monde`, 36×24, biomes + liens
monde → local + brouillard de monde) exerce la navigation entre échelles, et
les défauts de création de carte sont corrigés (plaines en monde, herbe/rue en
local, fog explicite). La barre d'outils session s'enroule proprement et les
marqueurs y deviennent des pictogrammes pour rester sur une rangée.

| Avant (début de branche) | Après (état final) |
|---|---|
| ![Avant](../docs/screenshots/carte_2d_avant_village_village.png) | ![Après](../docs/screenshots/carte_2d_final_village.png) |

Carte monde 2D simple (navigation monde ↔ local, biomes autotilés) :

![Carte monde](../docs/screenshots/carte_2d_final_monde.png)

Zones et effets en session simple (zone « Aura », piège rectangulaire, effets feu/magie) :

![Zones et effets](../docs/screenshots/carte_2d_zones_session.png)

État final du rendu du moteur (Brumeval, 48 px/case = 3× pixel-art) :

![Rendu final](../docs/screenshots/carte_2d_final_render.png)

Session MJ (HUD, panneaux, navigation — carte pixel, outils Mesure/Voile) :

![Session finale](../docs/screenshots/carte_2d_final_session.png)

Éditeur 2D (outils existants + nouvel outil Token — ici un PNJ posé) :

![Éditeur tokens](../docs/screenshots/carte_2d_final_editeur_tokens.png)

Brouillard local en session (exploration autour du pion, note MJ, mesure) :

![Fog session](../docs/screenshots/carte_2d_fog_session.png)

---

## 2. La cible, rendue mesurable

Barème de réussite (une carte simple est « au niveau » si **tout** est coché) :

| # | Critère | Cible RPG Maker / Pokémon DS | État final 30/10 | Priorité |
|---|---|---|---|---|
| 1 | **Sol tuilé** | tuiles 16 px, autotile blob 47 variantes, transitions herbe↔chemin↔eau↔pierre sans couture | ✅ atlas 21 terrains, 13 428 assertions, raccords vérifiés 2×2 | **P0 fait** |
| 2 | **Variation** | décors semés (touffes, fleurs, cailloux), pas de motif identique sur toute la carte | ✅ décors hashés par case, 4 familles, jamais sur les bords | **P0 fait** |
| 3 | **Palette** | palette unique et centralisée, 3–4 valeurs/tuile, pas d'outline sur les sols | ✅ `tools/tileset/quest_palette.py` source unique, générateurs bornés | **P0 fait** |
| 4 | **Personnages** | chibi 16×32, 4 directions, 3 frames de marche, ombre, silhouettes distinctes | ✅ 9 archétypes, marche animée 8 im/s, 4 directions prêtes (down par défaut) | **P0 fait** |
| 5 | **Profondeur** | tri Y (baseline), props debout vs sol, personnages derrière un arbre | ✅ tri Y props/PNJ/tokens + ombres elliptiques | **P0 fait** |
| 6 | **Eau / animations** | eau animée 4 frames, écume sur les berges | ✅ 4 frames à 6 im/s, écume sur côtés ouverts, intérieur pur | **P1 fait** |
| 7 | **Décors** | arbres, buissons, rochers, bâtiments pixel intégrés à l'échelle | ✅ 38 sprites, ancrage bas-centre, substitution par correspondance de noms | **P1 fait** |
| 8 | **Cadrage / lisibilité** | carte entière lisible, zoom crispe (nearest) | ✅ NEAREST, cadrage complet arrondi au multiple de 16 px ; zoom manuel libre (crénelage possible hors cadrage) | **P1 partiel** |
| 9 | **Tout faire en simplifié** | peindre, décorer, PNJ, lieux, notes, fog, tokens, zones/effets, import/export, navigation, mesure, undo — mêmes rendu session/édition | ✅ éditeur + session couverts (rounds 2–3) ; restent liens/templates, sélection multiple, LOS, deltas P2P — voir §6.1 | **P1 en cours** |
| 10 | **Non-régression** | cartes existantes et mode complexe 3D inchangés | ✅ fallback + `pixelArt:false`, tests existants verts (voir §7) | **P0 fait** |

---

## 3. Comment le rendu fonctionnait avant (pour mémoire)

`game/scripts/interactive_map.gd` (1 103 lignes) était le moteur unique du mode
simple — éditeur, session, aperçu. Son `_draw()` :

1. par case : `draw_rect(couleur du terrain)` puis `draw_texture_rect(texture)`
   (PNG peint étiré sur la case, sources 392–512 px) ;
2. découpes peintes (`game/data/props/`), sans tri ;
3. zones, brouillard, marqueurs (sprites/emoji), tokens (portraits) ;
4. overlay éditeur (sélection, rectangle, mesure, notes).

`game/data/tiles.json` ne contient que des couleurs pour 21 terrains, et
`MapData.get_tile_texture_path()` mappe ces identifiants vers **5 PNG** —
d'où la répétition, les coutures et l'absence de transitions.

---

## 4. Ce qui a été construit

### 4.1 Assets pixel-art générés par script (reproductibles)

| Livrable | Détail | Génération |
|---|---|---|
| `game/assets/tiles/simple/simple_tileset.png` | 752×496, 47 variantes × 31 lignes (21 terrains + décors), 16 px | `tools/tileset/gen_simple_tileset.py` |
| `game/data/tileset_simple.json` | schema 1, `maskToVariant` 256 entrées, styles blob/foam/solid, 4 frames d'eau, 21 terrains, priority, 4 décors | idem |
| `game/assets/tiles/simple/simple_characters.png` | 48×1152, 9 persos × 4 directions × 3 frames, 16×32 | `tools/tileset/gen_simple_characters.py` |
| `game/data/characters_simple.json` | 9 entrées, correspondances FR (`match`) | idem |
| `game/assets/tiles/simple/simple_props.png` | 512×168, 38 décors | `tools/tileset/gen_simple_props.py` |
| `game/data/props_simple.json` | 38 entrées {rect, cells, anchor, shadow, match} | idem |
| Aperçus | `carte_2d_tileset_preview/atlas.png`, `carte_2d_characters_preview/walk.png`, `carte_2d_props_preview/village.png` | scripts |

Tous les générateurs sont **idempotents** (relance → fichiers identiques octet
pour octet) et font échouer la génération si une assertion artistique casse
(13 428 assertions tileset, assertions personnages, 38/38 décors couverts).
Palette unique : `tools/tileset/quest_palette.py`.

### 4.2 Moteur de rendu

`game/scripts/maps/simple/simple_tileset.gd` (chargeur/peintre RefCounted,
cache, tolérant), `simple_characters.gd` (correspondance rôle/label, animation
8 im/s), `simple_props.gd` (décors pixel, ombre) — branchés dans
`game/scripts/interactive_map.gd` :

- **passe 1** fond opaque au terrain de base (intérieur/extérieur), **passe 2**
  surcouches ordonnées par `priority` avec masque 8 bits (hors-carte = même
  terrain), **passe 3** décors semés par hash déterministe (jamais sur les bords) ;
- **eau animée** 6 im/s, redraw throttlé et seulement si visible ;
- **tri Y** des props debout, PNJ et tokens par baseline + ombres elliptiques ;
- **personnages** : feuille animée prioritaire, fallback PNG/portrait/pastille ;
- **NEAREST** (pixel net), cadrage complet arrondi au multiple de 16 px ;
- **fallback total** : atlas absent/invalide → rendu historique ; une carte peut
  forcer l'ancien rendu avec `pixelArt: false` ;
- API éditeur/session (`get_cell_size`, `cell_rect`, `grid_to_screen`,
  `_pos_to_cell`, zoom/pan) inchangée.

### 4.3 Carte vitrine `demo-village-simple` (36×24)

Ajoutée au catalogue de démonstration (`map_data.gd`) : rivière + berges,
pont, place pavée, 6 bâtiments, étals, fontaine, puits, végétation, 8 PNJ,
7 lieux cliquables, 5 marqueurs. Elle sert de capture de référence et de
terrain d'essai pour toutes les fonctionnalités du mode simple.

### 4.4 Outillage de vérification

- `game/scripts/tests/simple_2d_shot_test.gd` : captures reproductibles
  avant/après (rendu moteur, village à 2×, session, éditeur, outil token) —
  `-- --prefix=carte_2d_avant` / `carte_2d_final` ;
- `game/scripts/tests/simple_pixel_render_test.gd` : 72 checks headless
  (manifestes, masques, base terrain, décors, 9 persos, fallback, fog,
  `pixelArt:false`, rendu sans crash) ;
- `game/scripts/tests/simple_editor_token_test.gd` : 24 checks (pose token,
  sérialisation `playDefaults.tokens`, rendu pixel, undo/redo, erase,
  round-trip, inspecteur/outliner, gmOnly, garde de sauvegarde) ;
- `game/scripts/tests/simple_fog_test.gd` : 83 checks (activation fog
  local/monde, union `explored`+`fogRevealed`, seed, révélation sur
  déplacement, filtre joueur, notes MJ, mesure) ;
- `game/scripts/tests/simple_zones_effects_test.gd` : 146 checks (outils
  zone/effet éditeur, sérialisation `playDefaults.zones/effects`, round-trip,
  undo/gomme, rendu canvas, déclenchement, filtre joueur, cadrage monde) ;
- `game/scripts/tests/simple_map_io_test.gd` : ~50 checks (export/import JSON
  de carte, upsert, erreurs, import de décors biblio) ;
- `game/scripts/tests/simple_world_navigation_test.gd` : carte monde démo
  (données, liens monde↔local, brouillard de monde, rendu pixel, aller-retour) ;
- `scripts/run_tests.ps1` corrigé : plus de `--quit` (il tronquait les tests
  asynchrones), timeout par test, détection des lignes `FAIL/SKIP` ;
- `semantic_move_test` réparé (charge sa fixture `data/maps/` au lieu de
  dépendre d'un catalogue obsolète).

---

## 5. Écarts au contrat et décisions

| Point | Décision |
|---|---|
| Styles de tuiles | `solid` étendu aux surfaces construites (route, place, sol, ville, intérieurs) pour garantir un pavage continu ; `blob`/`foam` gardent bords arrondis 2–3 px + dithering |
| Eau | 2 px transparents + dithering + écume 2–3 px sur les côtés ouverts ; intérieur pur (aucune écume), 4 frames à 6 im/s |
| Décors | chances de semis 0.14/0.28/0.18/0.10 (plus vivant que l'exemple du contrat) |
| `maskToVariant[1] = 1` | l'extrait `[0,0,0,1]` du contrat était illustratif ; le mapping réel est calculé et stocké (256 entrées) |
| Pixel-art vs peint | la carte **simple** passe au pixel-art (cible demandée) ; le mode **complexe 3D** reste peint ; les deux styles sont assumés |
| Assets générés | plutôt qu'un pack tiers : reproductibilité, licence maîtrisée, palette cohérente, itération rapide |
| Personnages | marche = cycle 3 frames en place (les tokens ne portent pas encore de direction) ; 4 directions prêtes |
| Zoom | cadrage complet verrouillé sur un multiple de 16 px ; zoom manuel libre (léger crénelage possible hors multiples) |

---

## 6. Ce qui reste à faire

### 6.1 Priorité 1 — « tout faire en simplifié » (audit fonctionnel)

L'audit [CARTE_2D_FONCTIONNEL.md](./CARTE_2D_FONCTIONNEL.md) chiffrait
**42 OK / 15 partiels / 17 absents** sur 76 fonctions au snapshot initial.
Le **round 2** a traité les manques bloquants n°1, 3, 4, 6 et 7 :

| Manque initial | État round 2 |
|---|---|
| Poser/voir les PJ-PNJ dans l'éditeur 2D | ✅ outil Token (type PNJ/PJ, nom, rôle/classe, caché MJ), rendu chibi dans l'éditeur et l'aperçu, inspecteur, outliner, undo/redo, sérialisation `playDefaults.tokens` |
| Brouillard local jamais rendu / fog éditeur ignoré / fog monde non révélé au glisser | ✅ fog local activé par `fogEnabled` + état d'exploration, union `explored`+`fogRevealed` seedée depuis le document, révélation rayon 2–3 à la pose/déplacement, outils Voile+/Voile− MJ en session |
| Notes MJ invisibles / mesure absente en session | ✅ notes visibles du seul MJ, outil Mesure MJ + joueur avec distance cases/mètres |
| Vue joueur non filtrée (tokens `gmOnly`/`hidden`) | ✅ filtre joueur dédié simple (tokens/effets/zones + cases sous brouillard) |
| Pas de garde de sauvegarde | ✅ dialogue « Sauvegarder avant de quitter ? » sur le retour au Hub (`has_unsaved_changes()`) |

Le **round 3** a traité les points suivants :

| Manque initial | État round 3 |
|---|---|
| Zones / effets / déclenchement absents du simple | ✅ outils Zone ronde / Zone rect / Effet dans l'éditeur (label, couleur, rayon, presets feu/fumée/magie/pluie, caché MJ), rendu 2D pixel (zones au sol, effets animés + flash de déclenchement), pose et déclenchement en session MJ, filtre joueur |
| Import/export JSON absent | ✅ export/import JSON depuis l'éditeur 2D (FileDialog, API testable, JSON indenté, upsert, erreurs gérées) + import de décors dans la biblio simple |
| Défauts de création de carte | ✅ monde rempli de plaines, local herbe (rue en enquête), `fogEnabled` explicite (monde oui, local non) |
| Pas de démo monde / navigation monde↔local à l'échelle pixel | ✅ carte monde `demo-valbois-monde` 36×24 (9 biomes, 2 liens monde→local, brouillard de monde, cadrage pixel 32) + test de navigation aller-retour |

Restent à traiter (priorité suivante) :

1. **Liens entre éléments / templates / groupes**, sélection multiple, presse-papiers.
2. **LOS / vision par token + portes** en mode simple (le fog est aujourd'hui une
   exploration par cases, pas une ligne de vue).
3. **Gomme de session** ne retire pas encore zones/effets ; fog MJ global
   (les zones/effets d'une case non révélée restent masqués aussi pour le MJ).
4. **Multijoueur** : sync par deltas et resynchronisation partielle encore
   incomplètes ; poses simple (dont zones/effets) rediffusent l'état complet.
5. **Éditeur** : sélection multiple/rectangle/flèches/presse-papiers, défauts de
   carte monde (taille 48×32), import d'un id de démo non persistant au redémarrage.

### 6.2 Priorité 2 — finition graphique

- **Décors pixel restants** : `barque`, `char_de_guerre` (fallback peint assumé) ;
  quelques props de la carte démo se chevauchent (données de carte, pas moteur).
- **Eau organique** : les berges suivent les cases (rectangles) ; un tracé de
  rivière irrégulier devient possible en donnant des formes aux variantes foam
  ou via des tuiles de rive dédiées.
- **Plus de variantes de bâtiments/arbres** (aujourd'hui 1 sprite par type) et
  variantes saisonnières/nuit.
- **Marqueurs PNJ** : les marqueurs `npc` utilisent encore le PNG peint ; les
  brancher sur la feuille chibi pixel comme les tokens.
- **Brouillard plus « jeu »** : texture de brume/vignette au lieu d'un noir
  plein, bord de révélation adouci.
- **Police pixel + cadres d'UI type RPG** (le thème dark fantasy actuel reste
  hors-sujet pour une carte « jeu ») — hors périmètre carte, mais visible.
- **Zoom pixel strict** : verrouiller aussi le zoom manuel sur les multiples de 16.
- **Ambiance** : le mode simple ignore `lighting`/`atmosphere` (jour/nuit).

---

## 7. Vérification (reproductible)

```powershell
cd D:\git\OpenQuest_jdr_2d

# Générateurs d'assets (idempotents, assertions intégrées)
& $python tools\tileset\gen_simple_tileset.py
& $python tools\tileset\gen_simple_characters.py
& $python tools\tileset\gen_simple_props.py

# Tests headless (runner corrigé : sans --quit, timeout + détection FAIL)
$env:GODOT_BIN = 'C:\...\Godot_v4.7.2-stable_win64_console.exe'
.\scripts\run_tests.ps1

# Captures avant/après — SANS --headless
& $godot --path game --user-data-dir .test_userdata `
    --script res://scripts/tests/simple_2d_shot_test.gd -- --prefix=carte_2d_final
```

**Résultat de la suite complète (30/10, après round 3)** : **40 tests,
7 échecs, tous pré-existants sur `main`** (vérifié sur un worktree `main`
propre) : `map_camera_test`, `map_props_test`, `valbois_diorama_setup`,
`valbois_screenshot_test` (chemins `/home`), `webrtc_pooling_e2e_test`,
`webrtc_stun_test` (WebRTC/hôte), `table_poc_screenshot_test` (hang headless :
test 3D prévu fenêtré). Les tests carte 2D sont verts : `simple_pixel_render_test`
(72 checks), `simple_editor_token_test` (24), `simple_fog_test` (83),
`simple_zones_effects_test` (146), `simple_map_io_test` (~50),
`simple_world_navigation_test` (34), `simple_map_editor_test`, `map_mode_test`,
`map_editor_test`, `map_areas_test`, `semantic_move_test` (réparé),
`session_map_input_test`, `session_halfscreen_layout_test`,
`simple_2d_shot_test` (headless et fenêtré).

---

## 8. Annexes — preuves

| Preuve | Fichier |
|---|---|
| Atlas final | `game/assets/tiles/simple/simple_tileset.png` (sha256 `f66e5749…`) |
| Manifeste terrains | `game/data/tileset_simple.json` (sha256 `079fd80e…`) |
| Planche atlas | `docs/screenshots/carte_2d_tileset_atlas.png` |
| Aperçu terrain composé | `docs/screenshots/carte_2d_tileset_preview.png` |
| Personnages | `docs/screenshots/carte_2d_characters_preview.png` + `_walk.png` |
| Décors | `docs/screenshots/carte_2d_props_preview.png` + `_village.png` |
| Rendu avant/après | `carte_2d_avant_*.png` / `carte_2d_final_*.png` |
| Audit fonctionnel | [CARTE_2D_FONCTIONNEL.md](./CARTE_2D_FONCTIONNEL.md) |

---

*OpenQuest JDR — état des lieux carte 2D simple, 30 octobre 2026.*
