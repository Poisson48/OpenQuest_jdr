# Bilan complet — état réel de la modélisation de carte 2D

> **Date** : 1er décembre 2026 · **Périmètre** : mode carte « simple » (2D pixel-art),
> de la modélisation des données au rendu, en passant par l'éditeur, la session et
> l'UI/UX. Objectif évalué : « un jeu réel et jouable et ergonomique », plus un
> concept ou un prototype.
>
> **Sources** : audits `audit-modele-2d`, `audit-jouabilite`, `audit-uiux-editeur`
> (déc. 2026) ; vérifications directes (topologie git, exécution de tests headless,
> captures d'écran) ; documentation de travail des deux branches
> (`CARTE_2D_FONCTIONNEL.md`, `CARTE_2D_CONTRAT_ATLAS.md`, `UI_2D_CHARTE.md`,
> `ARCHITECTURE.md`, `docs/refactor/HANDOVER.md`).
>
> Rapport UI/UX détaillé : [RAPPORT_UI_UX_EDITEUR_2D.md](RAPPORT_UI_UX_EDITEUR_2D.md).

---

## 0. Verdict exécutif

1. **Le jeu 2D n'est plus un concept — sur sa branche.** La cible « RPG Maker /
   Pokémon DS » est techniquement atteinte : atlas pixel 16 px avec autotile
   (47 variantes, masque 8 bits), personnages chibi animés, décors pixel avec
   tri Y et ombres, eau animée, brouillard explorable, ligne de vue avec portes,
   zones/effets, liens entre éléments, fonds illustrés IA, interface « Atelier »
   refaite de A à Z. Vérifié par exécution : `simple_pixel_render_test` (72
   checks), `session_map_input_test`, `simple_fog_test` (103 checks) → **PASS**.

2. **…mais ce travail n'est pas dans la branche de développement principale.**
   Il vit intégralement sur `feat/carte-2d-fonds-ia` (worktree
   `D:\git\OpenQuest_jdr_2d`, 13 commits non fusionnés). La branche courante de
   travail (`feat/carte-2.5d-editeur`, ce dépôt) a pris **466 commits** de son
   côté depuis le point de divergence du 2 octobre (refactor, éditeur 3D, perf,
   réseau). **Aujourd'hui, le « jeu livré » par la branche principale est
   l'ancien prototype 2D** (sols en aplat + 5 textures peintes répétées).

3. **Le n°1 n'est donc pas fonctionnel mais structurel : trancher et intégrer.**
   ~40 fichiers (scripts + scènes) ont été modifiés des deux côtés, dont le cœur
   (`interactive_map.gd` ~2 600 vs ~1 100 lignes, `game_data.gd`, `map_data.gd`,
   `map_workspace.gd`, `map_stage.gd`, `map_toolbar.gd`, `session_tool_registry.gd`).
   Un merge « git merge » ordinaire produira des conflits massifs ; il faut une
   décision d'architecture (quelle version du moteur 2D fait foi) et une fusion
   **par capacités**.

4. **Ce qui manque encore pour « un vrai jeu » est court mais réel** : règles de
   déplacement (collisions murs/portes, budget de déplacement, tours), directions
   des personnages pilotées (aujourd'hui toujours face caméra + marche sur place),
   validation multijoueur sur 2 PC réels, et au niveau du jeu hors-carte :
   initiative/combats, branche ruleset, persistance de partie robuste.

5. **L'UI/UX est déjà au niveau — voire au-dessus — de la référence 3D** sur la
   qualité perçue (charte Atelier, polices, 113 icônes, empty states). Il reste
   trois pièces manquantes structurelles : minimap, panneaux flottants, recherche
   dans la bibliothèque. Détail : [RAPPORT_UI_UX_EDITEUR_2D.md](RAPPORT_UI_UX_EDITEUR_2D.md).

**Maturité globale du produit 2D** : ≈ **80 %** sur sa branche (visuel et outillage
aboutis, couche « jeu » incomplète), ≈ **35 %** dans la branche principale
(l'ancien prototype). Ces deux chiffres sont la colonne vertébrale de ce bilan.

---

## 1. Le constat structurant : deux jeux en parallèle

### 1.1 Topologie réelle (vérifiée le 01/12/2026)

```
main ──┬─ bf6daa1 (02 oct. 2026, point de divergence)
       │
       ├─▶ feat/carte-2d-fonds-ia   (worktree OpenQuest_jdr_2d)  — 13 commits
       │     06be558 rendu pixel-art RPG Maker/DS (autotile, chibi, tri Y)
       │     6481fd8 fonctionnel session/éditeur (tokens, brouillard, mesure…)
       │     b6e2264 zones & effets, import/export JSON
       │     73ee4ba finition pixel, vue MJ, intérieur démo
       │     77aba06 LOS + portes, groupes, templates
       │     1d21085 liens, deltas réseau, ambiance nuit, rives organiques
       │     b721730 fonds de carte IA + zones interactives
       │     8333c63→b4428f0 refonte UI « Atelier » (thème, icônes, polices…)
       │
       └─▶ feat/carte-2.5d-editeur  (ce dépôt)                   — 466 commits
             refactor phases 0-6, éditeur 3D enrichi, perf éditeur (×30-60),
             contrat pooling v2, CI, schémas, purge du code mort…
```

- Diff entre les deux extrémités : **2 060 fichiers**, +44 344 / −143 159 lignes.
- **~40 fichiers modifiés des deux côtés** (21 scripts `.gd` + scènes `.tscn`),
  incluant `game_data.gd`, `map_data.gd`, `interactive_map.gd`,
  `map_edit_document.gd`, `simple_map_editor.gd`, `map_workspace.gd`,
  `map_stage.gd`, `map_toolbar.gd`, `session_tool_registry.gd`, `map_viewer.gd`…
- Aucune des deux branches n'est fusionnée dans `main`.

### 1.2 Pièges connus de l'intégration

| Piège | Détail | Conséquence |
|---|---|---|
| **Purge « code mort »** | La branche principale a supprimé `simple_tileset.gd` comme mort (417 l.) ; sur la branche 2D, un `simple_tileset.gd` vivant (435 l.) est le cœur de l'autotile | Un merge aveugle peut re-supprimer le moteur pixel |
| **Refactor divergent** | `map_data.gd` a été scindé en `core/maps/map_schema.gd` + `demo_catalog.gd` (phases 2.8b/c) côté principal ; la branche 2D y ajoute démos et schéma étendu | Les ajouts 2D doivent être **ré-appliqués dans les modules extraits**, pas mergés en l'état |
| **`interactive_map.gd`** | ~2 600 lignes (2D, quasi-réécriture pixel) vs ~1 100 (principal) | Choisir une version de référence et y re-porter les correctifs de l'autre |
| **Inventaire inversé** | `docs/CARTE_2D_FONCTIONNEL.md` affiche « Verdict : NON » daté du 30/10 — **périmé** par les rounds suivants (rounds 2 à 9) | Ne pas piloter sur ce verdict sans lire les post-scriptums |
| **Assets générés** | 9 générateurs Python (`tools/tileset/`) + PNG commités | Régénérer un fichier sans les autres casse le manifeste (le moteur retombe gracieusement en fallback) |

### 1.3 Recommandation de fusion (ordre par capacités)

1. **Base** : partir de `feat/carte-2.5d-editeur` et ré-appliquer par paquets la
   branche 2D (plutôt qu'un merge monolithique).
2. **(a) Assets + manifestes + générateurs** — `game/assets/tiles/simple/`,
   `game/data/*_simple.json`, `tools/tileset/` → aucun conflit.
3. **(b) Modules `maps/simple/`** complets (tileset, characters, props,
   link_overlay) — re-porter ensuite les rares changements 2.5d.
4. **(c) `interactive_map.gd`** : prendre la version 2D et y re-porter les
   correctifs du principal (netteté de textures, pan 1:1).
5. **(d) Ré-appliquer les ajouts 2D** de `map_data.gd` dans `map_schema.gd` /
   `demo_catalog.gd` (démos `demo-village-simple`, `demo-auberge-simple`,
   `demo-valbois-monde`, `demo-valbois-illustre`).
6. **(e) Session** : `map_stage` / `map_workspace` / `map_toolbar` /
   `session_tool_registry` — le canal `submit_map_op`/`apply_map_op` est commun
   aux deux branches, c'est le point de stabilité.
7. **(f)** Rejouer les 22 tests 2D + la suite existante (`verify.ps1`,
   `run_tests.ps1`).

---

## 2. Modélisation & rendu — état technique (sur la branche 2D)

### 2.1 Contrat atlas ↔ implémentation : **conforme**

Le contrat `CARTE_2D_CONTRAT_ATLAS.md` (atlas 16 px, autotile blob, manifestes
JSON, générateurs reproductibles) est réellement implémenté :

| Élément du contrat | État | Preuve |
|---|---|---|
| Masque 8 bits (ordre N,NE,E,SE,S,SW,W,NW) | ✅ | `simple_tileset.gd:32-41`, `:325-346` (hors-carte = même terrain, `:339-341`) |
| `maskToVariant` 256 entiers validés (0..46) | ✅ | `simple_tileset.gd:92-102` ; `tileset_simple.json` contient bien 256 valeurs |
| Passes 1-3 (fond opaque → surcouches par `priority` → décors) | ✅ | `interactive_map.gd:708-736` |
| Décors par hash déterministe, jamais sur les bords | ✅ | `simple_tileset.gd:383-396` |
| Eau animée 4 frames ~6 im/s, repeinte si visible | ✅ | `simple_tileset.gd:26,303-305` ; `interactive_map.gd:261-264` |
| Filtrage nearest (pixel-art) | ✅ | `interactive_map.gd:590` |
| Fallback tolérant + `pixelArt: false` par carte | ✅ | `simple_tileset.gd:54-66` ; `interactive_map.gd:569-583` |
| Couverture des terrains | ✅ 21/21 | 8 local + 9 monde + 4 enquête dans `tileset_simple.json:23-45` |
| Personnages 16×32, 4 dir × 3 frames, 9 rôles | ✅ | `characters_simple.json` ; matching rôle/label `simple_characters.gd:241-256` |
| Décors pixel + substitution des PNG peints | ✅ | `simple_props.gd`, `props_simple.json` (38 décors, 26 variantes par hash) |
| Générateurs Python reproductibles | ✅ | `tools/tileset/` (9 scripts, palette `quest_palette.py`) |

Éléments visuels confirmés par captures : transitions arrondies sans couture,
décors semés, chibi, ombres de contact, tri Y (`carte_2d_final_village.png`),
intérieur avec LOS et brume (`carte_2d_los_joueur.png`), nuit avec halos
(`carte_2d_nuit.png`), rives organiques (`carte_2d_rives.png`).

### 2.2 Ce qui reste « demi-fait » côté rendu/modélisation

| Point | État réel | Impact |
|---|---|---|
| **Directions des personnages** | La feuille et l'API gèrent 4 directions, mais les points d'appel ne passent jamais `direction` → toujours « down » (`interactive_map.gd:2079,2139`) ; aucune notion de `facing` | Les PNJ ne se retournent jamais |
| **Idle vs marche** | La boucle d'animation tourne en permanence → les PNJ « marchent sur place » immobiles (le contrat dit « frame 0 = repos ») | Détail mais visible |
| **Grandes cartes** | `_draw()` redessine toute la grille à chaque frame, plan pixel recalculé par signature ; pas de chunks ni de redraw partiel | OK < ~60×60, risqué au-delà |
| **Cartes vitrines** | Démos construites en dur dans `map_data.gd`, pas des fichiers de données | Édition/maintenance limitées |
| **Pipeline personnages** | Détection de format + réparation d'encodage UTF-8 dans le chargeur (`simple_characters.gd:200-238`) — symptôme d'un pipeline fragile | Robustesse à fiabiliser |

### 2.3 Modèle de données & persistance : **solide**

- Grille plate `tiles[y*w+x]` + `width`/`height`, props, areas, markers, tokens,
  walls, notes, measure, layers ; `schemaVersion` explicite.
- Rétrocompatibilité : `ensure_map_schema` complète toute carte ancienne,
  **idempotent**, ordre de champs figé par test de contrat
  (`map_schema_contract_test.gd`).
- Sauvegarde `user://maps.json`, import/export JSON, import de décors
  (testés : `simple_map_io_test`).
- État de jeu : `mapPlayState` (convention ADR-003), `playDefaults` (pré-placement
  tokens/effets/zones/fog), persistance testée par `simple_fog_test`
  (« l'état gommé est bien celui rechargé »).

---

## 3. Éditeur & session — ce qui est réellement jouable

### 3.1 Éditeur 2D (≈ 2 350 lignes sur la branche 2D)

| Domaine | Disponible |
|---|---|
| Terrain | peinture (pinceau 0-3), remplissage, gomme de pile, réglage grille non destructif |
| Acteurs | outil **Token** (PJ/PNJ, nom, rôle, couleur, caché MJ), sérialisé dans `playDefaults` |
| Scène | décors (import multi-images), marqueurs, notes MJ, lieux (rect/cercle/**polygone**), portes |
| Zones & effets | zones rondes/rect, effets (feu/fumée/magie/pluie) avec déclenchement |
| Sélection | rectangle, Ctrl/Maj+clic, groupe (Ctrl+G), déplacement de groupe, flèches, Ctrl+A/C/X/V/D |
| Structure | **liens entre éléments** (overlay de flèches), **templates** (sélection→bloc réutilisable), groupes, calques |
| Sécurité | undo/redo par deltas (plafond 120), **garde de sauvegarde** (dialogue à 3 issues), politiques auto, import/export JSON |
| Fond | **fond illustré IA** (`groundMode: illustrated`) avec aide au prompt, px/case, grille |
| Confort | raccourcis affichés, hints d'outil, empty states, mode aperçu, responsive 1024 px |

### 3.2 Session MJ / joueurs — la boucle est réelle, pas une démo

Vérifié par les audits et les tests : tout transite par l'état de partie réel
(`GameData` → `mapPlayState`) et les opérations de carte réseau, le panneau réel
`map_workspace.tscn` étant monté par les tests.

| Capacité | État | Preuve |
|---|---|---|
| Pose/drag/clic de tokens, gomme de session | ✅ | `MAP_OP_PLACE/ERASE` via `submit_map_op` ; `session_map_input_test` |
| **Brouillard explorable local + monde** | ✅ | source unique `get_simple_visible_cells`, outils MJ `Voile+/Voile−`, persistance testée (`simple_fog_test` 103 checks) |
| **Ligne de vue + portes** (ouvrir/fermer → recompute) | ✅ | `losEnabled` par carte, `MAP_OP_DOOR` ; `simple_los_test` (69 checks) |
| **Filtre vue joueur** (tokens `gmOnly`/cachés/hors visibilité retirés du payload) | ✅ | `filter_simple_map_entries_for_player` (`game_data.gd:2786-2819`) |
| **Mesure** (cases + mètres, MJ et joueur) | ✅ | registre session `MEASURE` + overlay |
| Notes MJ visibles en session (MJ seulement) | ✅ | overlay `show_notes` |
| **Zones/effets déclenchables** (▶ ou clic) | ✅ | `simple_zones_effects_test` (146 checks) |
| **Interactions de lieux** (message, dé, révélation, fiche objet) | ✅ local | `simple_area_interactions_test` (68 checks) — ⚠️ non diffusées réseau |
| Navigation monde ↔ local ↔ intérieurs, pile de lieux, onglets | ✅ | `simple_world_navigation_test`, `simple_area_navigation_test` |
| **Deltas réseau** (le MJ valide et rediffuse l'opération, pas l'état complet) | ✅ code | `simple_map_ops_test` — ⚠️ non validé sur 2 PC réels |
| Ambiance nuit + halos | ✅ rendu | `simple_ambience_test` — ⚠️ aucune commande MJ exposée dans l'UI |
| Vue joueur côté MJ, Plan/Table, bulles de dialogue, fiche objet parchemin | ✅ | captures `ui_2d_session.png` |

### 3.3 Ce qui manque encore pour « un jeu réel » (les vrais écarts)

**🔴 Bloquants (empêchent de dire « jeu jouable sans friction »)**

1. **Intégration des 13 commits dans la branche de travail** (§1) — sans cela,
   rien de tout ceci n'est livré.
2. **Règles de déplacement** : murs/portes ne bloquent pas le drag, aucun budget
   de déplacement par tour — on traverse les murs. Le matériau existe (`walls`
   sert déjà à la LOS).
3. **Directions + animation pilotée** : `facing` au déplacement, frame de repos
   quand immobile (les assets 4 directions sont prêts, la logique ne l'est pas).
4. **Déplacement encadré par les tours** : le tour d'actions existe côté session
   mais n'encadre pas le mouvement.
5. **Multijoueur validé sur 2 PC réels** (le code des deltas existe ; les tests
   e2e WebRTC sont les seuls rouges connus de la suite).

**🟠 Majeurs (le jeu « sonne » encore prototype)**

6. Interactions de lieux et révélation de brouillard **non diffusées réseau**
   (local au client qui clique ; révélation hôte/solo uniquement).
7. Commande **nuit** non exposée dans l'UI de session (API de test seulement).
8. Undo de la gomme de session ; marche animée pendant le déplacement.
9. Perf : redraw complet par frame — plafonner la taille des cartes ou découper
   en chunks.
10. Hors-carte mais compté dans « vrai jeu » : initiative/tours sans UI dédiée,
    pas de boucle de combat, quickbar/ruleset non branchés, persistance de partie
    mono-fichier non atomique, MJ IA fictif, pas de pings/annotations partagées.

**🟢 Confort**

11. Étages multi-niveaux dans une carte (aujourd'hui : carte-fille par lieu).
12. Décors semés sur les terrains monde ; style `foam` pour côtes/marais.
13. Police/cadres pixel pour l'UI de jeu ; i18n (`tr()`) — à zéro des deux côtés.

---

## 4. UI/UX — synthèse (détail dans le rapport dédié)

- L'UI **« Atelier »** (refonte complète de nov. 2026) place l'éditeur 2D à
  ≈ **78 %** de la barre 3D (≈ 88 %), l'écart étant passé de ~40 à ~10 points.
- **La 2D dépasse la 3D** sur la qualité perçue (92 % vs 72 % : charte, polices
  OFL, 113 icônes Lucide, zéro emoji) et le parcours de sauvegarde (88 % vs 85 %).
- **Trois pièces manquantes structurelles** : minimap, panneaux flottants,
  recherche/filtres dans la bibliothèque — tous trois ont une implémentation 3D
  directement portable (`map_editor_minimap.gd`, `draggable_palette.gd`,
  `asset_search` de `map_editor_library_panel.gd`).
- Manque transversal : le **feedback de manipulation** (survol d'élément avec
  nom/verrou, fantôme de pose, poignées visuelles resize/rotate).
- Opportunité stratégique : rétroporter le socle `UiStyle2D` dans le chrome du 3D
  pour un seul langage visuel produit.

→ **[RAPPORT_UI_UX_EDITEUR_2D.md](RAPPORT_UI_UX_EDITEUR_2D.md)** pour le tableau
comparatif par axe, les preuves fichier:ligne et la roadmap UI priorisée.

---

## 5. Feuille de route synthétique

| Priorité | Action | Pourquoi |
|---|---|---|
| **P0.1** | Décision d'architecture + **fusion par capacités** des 13 commits (§1.3) | Tout le reste est bloqué dessus |
| **P0.2** | **Règles de déplacement** : collisions murs/portes, budget par tour, lien `turn_flow` | C'est LA différence entre « plateau » et « jeu » |
| **P0.3** | Directions + idle/marche pilotés (assets prêts, ~une passe dans `interactive_map.gd`) | Rendu « vivant » du premier coup d'œil |
| **P0.4** | Campagne multijoueur : valider sur 2 PC (deltas `submit_map_op`), corriger les fuites restantes | Condition « jeu réel » |
| **P1.1** | UI : minimap + recherche biblio + survol/fantôme (voir rapport UI/UX) | Écart fonctionnel résiduel vs 3D |
| **P1.2** | Réseau : diffuser interactions de lieux + révélation de fog ; exposer la nuit en session | Cohérence multijoueur |
| **P1.3** | Finitions jeu : undo gomme session, marche animée au drag, plafond/chunks de carte | Polissage perçu |
| **P2** | Shell éditeur unifié (`editor_shell_shared.gd`), i18n, `UiStyle2D` → 3D, étages | Dette et convergence long terme |

---

## 6. Annexes

### 6.1 Tests exécutés pour ce bilan (01/12/2026, worktree 2D)

| Test | Résultat |
|---|---|
| `simple_pixel_render_test` | **PASS** (72 checks) |
| `session_map_input_test` | **PASS** |
| `simple_fog_test` | **PASS** (103 checks) |

Historique de la branche (relevé dans `CARTE_2D_FONCTIONNEL.md`, rounds 2-14) :
suite complète à 52 tests dont 6 échecs **pré-existants** sur `main` et hors
carte 2D (`map_camera_test`, `map_props_test`, captures fenêtrées, `webrtc_*`).

### 6.2 Repères documentaires

| Sujet | Document |
|---|---|
| Contrat atlas pixel-art | `docs/CARTE_2D_CONTRAT_ATLAS.md` |
| Inventaire fonctionnel vérifié (rounds 1-14) | worktree 2D : `docs/CARTE_2D_FONCTIONNEL.md` |
| Charte UI « Atelier » | worktree 2D : `docs/UI_2D_CHARTE.md` |
| Fonds illustrés IA | worktree 2D : `docs/CARTE_2D_FONDS_IA.md` |
| Éditeur 3D (référence qualité) | `docs/MAP_EDITOR.md`, `docs/UX_EDITEUR.md` |
| Architecture & refactor | `docs/ARCHITECTURE.md`, `docs/refactor/HANDOVER.md` |
| Rapport UI/UX de ce bilan | `docs/RAPPORT_UI_UX_EDITEUR_2D.md` |

### 6.3 Avertissement de lecture

- Le tableau de `CARTE_2D_FONCTIONNEL.md` §2 (« Verdict : NON », 30/10) est
  **périmé** : ses post-scriptums §7-14 décrivent les rounds suivants qui
  comblent la plupart de ses absences. Se fier aux post-scriptums.
- Les pourcentages de ce bilan évaluent **la branche 2D** sauf mention contraire ;
  la branche principale hérite de l'ancien prototype.
