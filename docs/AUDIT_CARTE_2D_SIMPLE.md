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

**Round 4 (même branche)** : **finition graphique** — les 11 types de
**marqueurs** utilisent désormais des sprites pixel (chibi, maison, tour,
temple, coffre, panneau, porte, crâne, oriflamme…) avec tri Y et ombres, le
**brouillard devient une brume** pixel à 3 tons (nappes, lisière halo/dither,
vignettage) au lieu d'un noir plein, et les **décors ont 26 variantes**
(arbres/sapins/buissons/rochers/maisons/auberges/granges…) choisies par hash
déterministe pour casser la répétition. Côté jeu : le **MJ voit toute la carte**
en session simple (le brouillard est une vue joueur), la **gomme de session**
retire aussi zones/effets, l'éditeur gagne la **sélection multiple, le
rectangle de sélection, le déplacement de groupe, les flèches et le
presse-papiers** (Ctrl+A/C/X/V/D), et une **carte intérieure démo**
(`demo-auberge-simple`) est reliée au lieu « Auberge du Cerf » du bourg
(navigation village → auberge → retour, testée).

**Round 5 (même branche)** : **ligne de vue (LOS) par token** en mode simple —
les murs (`walls` **et** cases de terrain `wall`) bloquent la vue, la session
affiche trois états (brume inexplorée / voile « souvenir » des cases déjà vues
mais plus visibles / zone visible nette), les **portes** sont dessinées en
pixel et **ouvrables** par un outil MJ (recalcul de la LOS) ; côté éditeur,
**groupes d'éléments** (Ctrl+G / Ctrl+Maj+G, sélection/déplacement de groupe)
et **templates** (enregistrer une sélection, la reposer, rotation, undo) sont
branchés. La démo `demo-auberge-simple` sert de terrain LOS/fog/portes.

Vue joueur LOS de l'auberge (visible net / mémoire assombrie / brume au-delà des murs, porte pixel) :

![Vue joueur LOS](../docs/screenshots/carte_2d_los_joueur.png)

**Round 6 (même branche)** : **ambiance jour/nuit** (teinte d'atmosphère,
vignettage, assombrissement nocturne et halos de lumière autour des sources),
**rives d'eau organiques** (écume, cailloux, roseaux procéduraux le long des
berges) et **marqueurs de bâtiments discrets** (plafonnés à 2 cases) dans le
rendu pixel ; côté éditeur, **liens orientés entre éléments** (outil Lier en
2 clics, overlay d'arêtes, boutons Délier, persistance) ; côté réseau, les
**interactions de session simple passent par des opérations de carte (deltas)**
au lieu de rediffuser l'état complet (pose, gomme, brouillard, porte,
déclenchement d'effet, déplacement), avec persistance côté client.

Village de nuit (halos de lumière, ambiance) et rives organiques :

![Village de nuit](../docs/screenshots/carte_2d_nuit.png)
![Rives organiques](../docs/screenshots/carte_2d_rives.png)

Éditeur 2D (outils existants + outil Token — ici un PNJ posé) :

![Éditeur tokens](../docs/screenshots/carte_2d_final_editeur_tokens.png)

Brouillard « brume » en session joueur (halo de lisière, token gmOnly masqué) :

![Vue joueur](../docs/screenshots/carte_2d_vue_joueur.png)

Intérieur démo relié au bourg (`demo-auberge-simple`) :

![Auberge](../docs/screenshots/carte_2d_final_auberge.png)

Marqueurs pixel (tour, maison, temple, coffre, foin, panneau, porte, crâne, oriflamme) et brume :

![Marqueurs pixel](../docs/screenshots/carte_2d_pixel_marqueurs.png)
![Brume pixel](../docs/screenshots/carte_2d_pixel_brume.png)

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

---

## 2. La cible, rendue mesurable

Barème de réussite (une carte simple est « au niveau » si **tout** est coché) :

| # | Critère | Cible RPG Maker / Pokémon DS | État final 30/10 | Priorité |
|---|---|---|---|---|
| 1 | **Sol tuilé** | tuiles 16 px, autotile blob 47 variantes, transitions herbe↔chemin↔eau↔pierre sans couture | ✅ atlas 21 terrains, 13 428 assertions, raccords vérifiés 2×2 | **P0 fait** |
| 2 | **Variation** | décors semés, décors multiples, pas de motif identique partout | ✅ décors de sol hashés + **26 variantes de décors** (arbres, sapins, buissons, rochers, maisons, auberges, granges…) choisies par hash id+position | **P0 fait** |
| 3 | **Palette** | palette unique et centralisée, 3–4 valeurs/tuile, pas d'outline sur les sols | ✅ `tools/tileset/quest_palette.py` source unique, générateurs bornés | **P0 fait** |
| 4 | **Personnages** | chibi 16×32, 4 directions, 3 frames de marche, ombre, silhouettes distinctes | ✅ 9 archétypes, marche animée 8 im/s, 4 directions prêtes (down par défaut) | **P0 fait** |
| 5 | **Profondeur** | tri Y (baseline), props debout vs sol, personnages derrière un arbre | ✅ tri Y props/PNJ/tokens/marqueurs + ombres elliptiques | **P0 fait** |
| 6 | **Eau / animations** | eau animée 4 frames, écume sur les berges | ✅ 4 frames à 6 im/s, écume sur côtés ouverts, intérieur pur | **P1 fait** |
| 7 | **Décors & marqueurs** | arbres, buissons, rochers, bâtiments pixel ; marqueurs intégrés au style | ✅ 40 décors + 26 variantes ; **11 types de marqueurs en sprites pixel** (chibi, maison, tour, temple, coffre, panneau, porte, crâne, oriflamme), tri Y + ombre | **P1 fait** |
| 8 | **Brouillard** | brume de jeu lisible, pas un écran noir | ✅ brume pixel 3 tons, nappes déterministes, lisière halo + dithering, vignettage ; vue MJ sans fog, vue joueur brumée | **P1 fait** |
| 9 | **Ligne de vue / portes** | murs qui bloquent la vue, portes ouvrables, mémoire du brouillard | ✅ LOS par token (`walls` + tuiles `wall`), 3 états brume/souvenir/visible, portes pixel ouvrables en session MJ (recompute + save) | **P1 fait** |
| 10 | **Ambiance** | jour/nuit, halos de lumière, vignettage | ✅ atmosphere (teinte + vignettage) + nightMode (assombrissement + halos par source) en rendu pixel ; historique inchangé | **P1 fait** |
| 11 | **Cadrage / lisibilité** | carte entière lisible, zoom crispe (nearest) | ✅ NEAREST, cadrage complet arrondi au multiple de 16 px ; zoom manuel libre (crénelage possible hors cadrage) | **P1 partiel** |
| 12 | **Tout faire en simplifié** | peindre, décorer, PNJ, lieux, notes, fog/LOS, tokens, zones/effets, import/export, navigation, mesure, sélection/groupes/templates, liens, deltas, undo | ✅ éditeur + session couverts (rounds 2–6) ; restent des finitions (voir §6.1) | **P1 quasi complet** |
| 13 | **Non-régression** | cartes existantes et mode complexe 3D inchangés | ✅ fallback + `pixelArt:false`, tests existants verts (voir §7) | **P0 fait** |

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
| `game/assets/tiles/simple/simple_props.png` | 512×234, 40 décors + 26 variantes | `tools/tileset/gen_simple_props.py` |
| `game/data/props_simple.json` | 40 entrées {rect, variants?, cells, anchor, shadow, match} | idem |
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
- `game/scripts/tests/simple_area_navigation_test.gd` : lieux → cartes enfants
  (village ↔ auberge, pile de lieux, rendu de l'intérieur) ;
- `game/scripts/tests/simple_editor_selection_test.gd` : sélection multiple,
  rectangle de sélection, déplacement de groupe, flèches, presse-papiers,
  undo ;
- `game/scripts/tests/simple_pixel_visual_test.gd` : 69 checks (mapping des 11
  marqueurs pixel + replis, variantes de décors déterministes, brume, fallback
  historique) ;
- `game/scripts/tests/simple_los_test.gd` : 69 checks (segments/portes, murs en
  tuiles, `visibleNow`+mémoire, porte fermée/ouverte, toggle + save, filtre
  joueur LOS, payload session, 3 états de brouillard) ;
- `game/scripts/tests/simple_editor_groups_templates_test.gd` : ~40 checks
  (groupes doc/éditeur, undo/redo, reload, outliner, flèches, templates
  save/list/pose/rotation/round-trip/suppression) ;
- `game/scripts/tests/simple_editor_links_test.gd` : ~50 checks (outil Lier
  local/monde, création 2-clics, annulation, overlay/segments, unlink
  inspecteur, round-trip, aperçu) ;
- `game/scripts/tests/simple_ambience_test.gd` : 47 checks (atmosphère, nuit +
  halos, rives déterministes, marqueurs plafonnés, fallback historique) ;
- `game/scripts/tests/simple_map_ops_test.gd` : ~35 checks (opérations de carte :
  pose, gomme, fog, porte, effet, invalides, submit solo, legacy) ;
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

Le **round 4** a traité les points suivants :

| Manque initial | État round 4 |
|---|---|
| Sélection multiple / rectangle / flèches / presse-papiers | ✅ rectangle de sélection au glisser, Ctrl/Maj+clic additif, déplacement de groupe, flèches (Maj = 1 case), Ctrl+A/C/X/V/D, raccourcis documentés dans les options de l'outil |
| Gomme de session sans zones/effets + MJ sous brouillard | ✅ gomme session jeton/marqueur/lien > effet > zone ; **MJ voit toute la carte** en session simple, brouillard réservé au joueur/« Vue joueur » (monde conservé) |
| Lieux → cartes enfants sans démo intérieure | ✅ `demo-auberge-simple` (16×12, murs/sol, mobilier, PNJ) reliée au lieu « Auberge du Cerf », navigation village ↔ auberge testée |
| Répétition des décors / marqueurs peints / brouillard noir | ✅ 26 variantes de décors, 11 types de marqueurs en pixel, brume pixel à lisière douce |

Le **round 5** a traité les points suivants :

| Manque initial | État round 5 |
|---|---|
| LOS / vision par token + portes | ✅ LOS par token en mode simple : murs `walls` **et** cases de terrain `wall` bloquent la vue, 3 états (brume / voile souvenir / visible), portes dessinées en pixel et ouvrables par l'outil MJ « Porte » (recompute + save/sync), filtre joueur LOS-aware ; démo auberge |
| Liens génériques / templates / groupes | ✅ **groupes d'éléments** (Ctrl+G / Ctrl+Maj+G, clic sur un membre = tout le groupe, déplacement/flèches de groupe) et **templates** (enregistrer la sélection, liste biblio, pose au clic, rotation, undo/redo) ; **reste** : liens entre éléments |

Le **round 6** a traité les points suivants :

| Manque initial | État round 6 |
|---|---|
| Liens entre éléments | ✅ outil Lier en 2 clics sur carte locale, **overlay d'arêtes** orientées (flèches, surbrillance, suit pan/zoom, masquable), boutons « Délier » (sortants/entrants) dans l'inspecteur, persistance/round-trip, comportement monde→locationLinks conservé |
| Multijoueur par deltas | ✅ les interactions de session simple (pose, gomme, brouillard, porte, déclenchement d'effet, déplacement) passent par `submit_map_op`/`apply_map_op` : le MJ valide et rediffuse **l'opération seule**, plus l'état complet ; persistance côté client ; `apply_map_op` couvre désormais la pose/gomme simple (zones/effets incluses, gmOnly/couleur préservés), le fog (monde + local), les portes (recompute LOS) ; tests unitaires dédiés |
| Finition graphique | ✅ ambiance jour/nuit (atmosphère, vignettage, halos), rives d'eau organiques (écume/cailloux/roseaux procéduraux), marqueurs de bâtiments plafonnés à 2 cases |

Restent à traiter (finitions, hors cœur de l'objectif) :

1. **Test multijoueur 2 PC** bout-en-bout (le code de deltas est en place et
   testé unitairement ; le test réseau réel dépend d'un environnement 2 postes).
2. **Finitions éditeur** : cartes monde 48×32 par défaut, import d'un id de démo
   non persistant au redémarrage, undo de la gomme de session.
3. **Écarts connus** : marche affichée en cycle sur place (pas de direction
   animée en déplacement), brume non mémoïsée, halos de nuit simulés par cercles
   alpha, police/cadres pixel, thème UI « jeu ».

### 6.2 Priorité 2 — finition graphique (état round 6)

- ✅ **Rives organiques** : écume, cailloux et roseaux procéduraux le long des
  berges (round 6).
- ✅ **Ambiance jour/nuit** : atmosphère, vignettage, halos de lumière (round 6).
- ✅ **Marqueurs multi-cases** plafonnés à 2 cases (round 6).
- **Décors pixel restants** : `barque`, `char_de_guerre` (fallback peint assumé) ;
  quelques props de la carte démo se chevauchent (données de carte, pas moteur).
- **Variantes saisonnières / nuit** des décors (la variété de base est livrée).
- **Animation de marche** en déplacement (aujourd'hui cycle de marche sur place).
- **Police pixel + cadres d'UI type RPG** (le thème dark fantasy actuel reste
  hors-sujet pour une carte « jeu ») — hors périmètre carte, mais visible.
- **Zoom pixel strict** : verrouiller aussi le zoom manuel sur les multiples de 16.
- **Brume / halos** : prévoir une mémoïsation et un blend additif shader pour les
  halos de nuit (aujourd'hui cercles alpha canvas).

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

**Résultat de la suite complète (30/10, après round 6)** : **48 tests,
7 échecs, tous pré-existants sur `main`** (vérifié sur un worktree `main`
propre) : `map_camera_test`, `map_props_test`, `valbois_diorama_setup`,
`valbois_screenshot_test` (chemins `/home`), `webrtc_pooling_e2e_test`,
`webrtc_stun_test` (WebRTC/hôte), `table_poc_screenshot_test` (hang headless :
test 3D prévu fenêtré). Les tests carte 2D sont verts : `simple_pixel_render_test`
(72 checks), `simple_pixel_visual_test` (69), `simple_los_test` (69),
`simple_ambience_test` (47), `simple_editor_token_test` (24),
`simple_fog_test` (103), `simple_zones_effects_test` (146),
`simple_map_io_test` (~50), `simple_map_ops_test` (~35),
`simple_world_navigation_test` (34), `simple_area_navigation_test` (28),
`simple_editor_selection_test`, `simple_editor_groups_templates_test` (~40),
`simple_editor_links_test` (~50), `simple_map_editor_test`, `map_mode_test`,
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
| Décors | `docs/screenshots/carte_2d_props_preview.png` + `_village.png` (40 décors, 26 variantes) |
| Rendu avant/après | `carte_2d_avant_*.png` / `carte_2d_final_*.png` (dont `_monde`, `_auberge`) |
| Vue joueur / brume / marqueurs pixel | `carte_2d_vue_joueur.png`, `carte_2d_pixel_brume.png`, `carte_2d_pixel_marqueurs.png` |
| Ligne de vue + portes (joueur) | `carte_2d_los_joueur.png` |
| Ambiance nuit + rives | `carte_2d_nuit.png`, `carte_2d_rives.png` |
| Audit fonctionnel | [CARTE_2D_FONCTIONNEL.md](./CARTE_2D_FONCTIONNEL.md) |

---

## 9. Bilan de la branche (objectif utilisateur)

> Objectif : « bosser sur la map 2D simple du jeu, ça doit permettre de tout faire
> mais de façon extrêmement simplifiée ; si on atteint du niveau graphique type
> RPG Maker / Pokémon DS, on est bon. »

**État des lieux** : livré (ce document + [CARTE_2D_FONCTIONNEL.md](./CARTE_2D_FONCTIONNEL.md),
76 fonctions auditées, top manques priorisé) et tenu à jour à chaque round.

**« Tout faire en simplifié »** : le mode simple couvre désormais la boucle
complète d'une table de jeu légère — créer/peindre/décorer un plan, poser
tokens/PNJ/zones/effets/notes/marqueurs/lieux/liens, groupes et templates,
import/export JSON, undo et garde de sauvegarde ; en session : exploration avec
brouillard puis **ligne de vue et portes**, déplacement et deltas réseau,
mesure, notes MJ, effets déclenchables, navigation monde ↔ local ↔ intérieurs,
vue filtrée par rôle. Les manques restants sont des finitions (test 2 PC réel,
undo gomme session, thème UI « jeu »).

**Niveau graphique** : **atteint** pour la carte — pixel-art 16 px cohérent
(autotile 21 terrains, 9 personnages chibi 4 directions, 40 décors + 26
variantes, 11 marqueurs pixel), tri Y et ombres, brume de brouillard à 3 états,
rives organiques, ambiance jour/nuit, interface de session lisible. Les écarts
restants sont hors carte (police/cadres pixel de l'UI globale, animation de
marche en déplacement).

**Preuves** : 48 tests (dont 17 dédiés carte 2D, ~700 checks), 7 échecs
pré-existants sur `main` (hors carte 2D), captures avant/après et captures
dédiées, générateurs d'assets idempotents, contraction validée en headless et
en fenêtré.

---

*OpenQuest JDR — état des lieux carte 2D simple, 30 octobre 2026.*
