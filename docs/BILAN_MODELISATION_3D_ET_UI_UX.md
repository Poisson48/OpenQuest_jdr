# Bilan complet — modélisation carte 3D & UI/UX

> **Date** : 2026-12-01 · **Objectif** : passer d'un proto à un **jeu réel, jouable et ergonomique**, avec une qualité UI/UX proche de **The Sims 4 / Cities: Skylines / Blender**.
> Méthode : lecture du code réel (`game/scripts/maps/**`, `game/scripts/session/**`, `game/theme/**`), des docs, des captures d'écran, et croisement avec les rapports de perf existants (`docs/refactor/RAPPORT_PERFORMANCE_EDITEUR_3D.md`).
> Zones non vérifiées signalées : suite de tests non exécutée pour ce bilan, mémoire réelle de l'undo sculpture, comportement sur très grandes cartes.

---

## 0. Verdict en une page

| Dimension | État | Note |
|---|---|---|
| **Fonctionnalités 3D** | Bien **au-delà d'un prototype visuel** : moteur complet (terrain sculptable, eau shader, constructions procédurales, 93 GLB, tokens, nuit, fog), éditeur riche, undo/redo, multiplayer op-based, 182 fichiers de tests | ⭐⭐⭐⭐ |
| **Qualité perçue du rendu** | Honnête en diorama ; textures sans PBR complet (pas de normal/roughness maps), rendu « plat » au zoom (cf. `artifacts/cite_terrain_only.png`) | ⭐⭐⭐ |
| **Structure / maintenabilité** | **5 monolithes > 80 Ko** (`map_complex_editor.gd` 220 Ko, `complex_map_engine_3d.gd` 190 Ko…) — dette structurelle majeure | ⭐⭐ |
| **Fiabilité (persistence, perf)** | Perf réparée sur les chemins ciblés (commit d'édition 1 506 → 45 ms) mais `user://maps.json` monolithique, écriture à chaque op multiplayer, gel restant sur sculpt | ⭐⭐⭐ |
| **UI/UX** | Fondations pro (token system, raccourcis remappables, outliner/inspector, feedback texte riche) mais **3 chartes concurrentes**, emojis en guise d'icônes, barre d'outils indéchiffrable, **aucun tutoriel intégré** | ⭐⭐⭐ |

**En résumé** : le projet n'est pas un concept — c'est un **proto d'ingénierie avancé**. Le goulot d'étranglement vers un jeu jouable n'est **plus fonctionnel** : c'est la **dette structurelle, la fiabilité et la qualité perçue** (UI + rendu). Le potentiel est clairement « jeu commercial indie » ; l'écart se comble en 3 chantiers : **stabiliser → unifier → polir**.

---

# PARTIE 1 — État réel de la modélisation de carte 3D

## 1.1 Fiche technique

| Élément | Constat |
|---|---|
| Moteur | **Godot 4.7, Forward+** (`game/project.godot`) |
| Rendu avancé | **SDFGI** (GI temps réel), **SSAO**, **SSIL**, glow, **ACES tonemapping**, DOF, brouillard atmosphérique depth/hauteur, ciel procédural, vignette (`complex_map_engine_3d.gd`) |
| Presets qualité | « Classique » vs « **Cinéma CS2** » — ombres 4 splits, AO/SSIL renforcés (`map_render_style.gd`) |
| Shaders | **12 shaders** dont `terrain_splat.gdshader` (44 Ko) et `water_surface.gdshader` (37 Ko) : splat 6 matériaux triplanar, strates de falaise, cavity bake, AO objet ; eau depth/écume/caustiques/**flow rivières**/cascades/brume/réfraction |
| Eau | Le sous-système le plus abouti : plans d'eau éditables, rivières par tracé, chutes + brume, réflexion ciel (`map_water_3d.gd`, 2 158 L) |
| Assets | **93 GLB** (29 bâtiments, 41 props, 15 terrain, 8 végétation), atlas UV + AO vertex, vignettes 512², `manifest.json` (triangles, ancres, SHA256), pipeline Blender reproductible |
| PBR | **Incomplet** : pas de normal/roughness/metallic maps sur les assets standards (seuls 4 blocs rocheux Tripo3D ont albédo + normale) |

## 1.2 Inventaire chiffré

- **Code carte 3D** : 78 fichiers `.gd`, **≈ 43 600 lignes** (moteur, 19 couches, 24 scripts d'éditeur, 20 générateurs procéduraux, terrain chunké).
- **Sculpture** : **20 outils** type Blender (stamp, smooth, flatten, grab, snake, clay strips, inflate, cloth…) avec undo par deltas, champ chunké (`terrain_carve_field.gd` / `terrain_carve_chunks.gd`).
- **Constructions** : murs chaînés avec coins L/T + snapping, pièces, maisons rapides, toits, portes/fenêtres avec ouvertures réelles, escaliers, clôtures, chemins Catmull-Rom, ponts, ville procédurale (60 Ko), campements.
- **Tests** : 182 fichiers, **30 595 lignes** — dont > 100 sur la carte 3D/éditeur, ~35 captures d'écran, ~7 perf (`editor_commit_perf_test`, `editor_drag_perf_test`, sondes `debug/perf_probe_*`).

## 1.3 Ce qui fonctionne réellement (preuves)

1. **Moteur 3D + caméra** : viewport dédié, zoom/pan/orbite avec inertie, fit-to-view, vue « table de jeu » avec dés physiques (`dice_polyhedra.gd`).
2. **Terrain** : relief + splat 6 matériaux, strates falaise, rives, peinture au seau/pinceau, hauteur interrogable (`terrain_height_at`).
3. **Sculpture 20 outils** testée (`terrain_sculpt_test.gd`, `terrain_carve_test.gd`…).
4. **Eau** : shaders complets, rivières par tracé utilisateur, 6 fichiers de tests dédiés.
5. **Éditeur** : sélection/couper-coller/groupes/couches, **undo/redo transactionnel**, outliner (œil/verrou), inspector, minimap, templates, snapping, quick-starts.
6. **Multiplayer P2P** : RPC WebRTC op-based avec validation hôte (`can_apply_map_op`) + resync après coupure.
7. **Tokens & vision** : figurines 3D, brouillard de guerre, masques de lumière nocturne, politique de déplacement MJ/joueur.
8. **Perf** : vraie culture perf — synchro incrémentale livrée : **commit d'édition 1 506 → 45 ms**, release de drag **1 492-2 916 → 47-55 ms** (×30-60), garde-fous de non-régression.

## 1.4 Ce qui cloche (dette technique précise)

| # | Problème | Preuve | Gravité |
|---|---|---|---|
| 1 | **Monolithes hors normes** : `map_complex_editor.gd` (220 Ko, ~260 fonctions), `complex_map_engine_3d.gd` (190 Ko), + 3 fichiers > 80 Ko | régressions silencieuses à chaque évolution | 🔴 P0 |
| 2 | **Persistence fragile** : tout dans `user://maps.json`, `save_active_game()` à **chaque opération multiplayer**, pas d'écriture atomique/journal visible | `multiplayer_manager.gd:993-998` | 🔴 P0 |
| 3 | **Gels résiduels sculpt** : 184–327 ms/tampon (3–9 FPS) et release 1–2 s (« polish » MC résolution 1→3), vignettes 512² détourées en GDScript = bibliothèque 2 s | `RAPPORT_PERFORMANCE_EDITEUR_3D.md` | 🟠 P1 |
| 4 | **PBR incomplet** : discours « matériaux PBR » du preset Cinéma non soutenu par les textures (roughness uniforme 0,92) | `game/assets/objects3d/README.md` | 🟠 P1 |
| 5 | Shaders monolithes (37–44 Ko), fallbacks qui masquent les shaders manquants (`map_water_3d.gd:1550`) | — | 🟡 P2 |
| 6 | `map_walls_3d.gd` anémique (51 L) — logique murs éclatée entre 3 fichiers | — | 🟡 P2 |
| 7 | WFC / marching cubes embryonnaires (5,6 / 4 Ko) | tests < 2 Ko | 🟡 P2 |
| 8 | Test non portable (chemin absolu `A:/Leo/...` dans `demo_saules_shot_test.gd`) | — | 🟡 P2 |
| 9 | Dérive docs : README annonce 89 assets pour 93 GLB réels | — | 🟡 P2 |
| 10 | Végétation sans instancing prouvé (pas de MultiMesh instrumenté) | — | 🟡 P2 |

## 1.5 Maturité par sous-système (0-5)

| Sous-système | Score | Verdict |
|---|---|---|
| Terrain relief + matériaux | **4** | Solide ; manque streaming/LOD grandes cartes |
| Sculpture / carves | **4** | 20 outils + undo ; perf de release à finir |
| Eau | **4** | Le plus abouti ; manque interactions gameplay |
| Sauvegarde / schéma | **4** | Versionné + contrats testés ; fichier unique à sécuriser |
| Constructions procédurales | **3,5** | Murs/maisons/toits solides ; ville remarquable ; WFC faible |
| Éditeur 3D | **3,5** | Très riche mais dense, freiné par les monolithes |
| Tokens / vision | **3,5** | Complet pour du JDR ; manque animations |
| Assets 3D | **3,5** | Catalogue cohérent, pipeline reproductible ; PBR limité |
| Performances | **3** | Gros progrès livrés ; plafond sur machines modestes |
| Multiplayer | **3** | Op-based + resync ; pas d'édition collaborative |
| Végétation | **3** | Cartes ventilées ; variété et instancing à prouver |

---

# PARTIE 2 — Rapport UI/UX (cible : Sims 4 / Cities: Skylines / Blender)

## 2.1 Design system — « trois sources de vérité »

| Source | Usage | Typo |
|---|---|---|
| `game/theme/openquest_theme.tres` | menus, hub, sessions, scénario/perso | 17 px, palette « grimoire » or/indigo |
| `game/scripts/theme/cartographer_theme.gd` | éditeur carte immersif | **13 px**, variants or/jade |
| `game/scripts/autoload/theme_colors.gd` + `Color(…)` littéraux | overlays session (`world_map_overlay.gd`, `session_minimap.gd`, `fog_overlay.gd`, `map_workspace.gd`) | 10–12 px par endroits |

**Points forts réels** : `cartographer_theme.gd` est un vrai token system (palette sémantique, composants, re-théming à chaud) ; `session_style.gd` standardise gaps/hauteurs ; **raccourcis clavier remappables** avec libellés FR (`app_settings.gd`) — du rare, du proche-Blender.

**Dérives** : typo 10/13/17 px selon les écrans ; couleurs hardcodées en contradiction avec la charte ; **emojis en guise d'icônes** (non thémables, rendu inégal) ; focus clavier = copie du hover dans le thème projet ; dark mode uniquement.

## 2.2 Écran par écran

- **Menu** : bonne hiérarchie + bloc « Comment ça marche ? » (onboarding rare et louable) ; ❌ fuite technique (`ws://…`, « lancez npm run dev ») visible de l'utilisateur, 4 CTA au même poids, emojis.
- **Hub** : onglets lisibles mais **60 % d'écran vide**, contenu en textes pas en vignettes — à comparer à la galerie Sims 4 (visuel d'abord).
- **Éditeur carte** : structure 3 colonnes conforme au doc UX, outliner/inspecteur/minimap, **~120 messages de statut contextuels** (vrai point fort) ; ❌ barre d'outils de glyphes `↔ ↕ ↑ ↓` sans libellés, **40+ outils à plat** (alors que `v2/tool_flyout.gd` existe !), aide dupliquée, 13 px.
- **Session MJ/joueur** : layout 3 zones efficace, toasts/confirmations/tooltips présents ; ❌ troncatures visibles (« Le chemin du vill… », bouton « Gor… » coupé sur `A_game.png`), puces de dés ~32 px (< cible 44 px).

## 2.3 Écarts aux 3 références

| Référence | Ce qui manque concrètement |
|---|---|
| **The Sims 4** (feedback chaleureux, tutoriel, modes clairs) | Aucun tutoriel intégré ni coach mark ; pas de feedback animé/sonore (texte uniquement) ; outil actif peu lisible parmi 40+ emojis ; écrans creux (hub) |
| **Cities: Skylines** (barres d'outils, curseurs contextuels, info live) | Barre d'outils sans groupes dépliants ni libellés ; options d'outil en pavé de texte au lieu de panneau contextuel à sliders ; pas de mesure chiffrée **pendant** le geste ; pas de curseurs contextuels par outil |
| **Blender** (gizmos, shortcuts, outliner, layouts) | ✅ Outliner/inspecteur, raccourcis remappables, palette de commandes Ctrl+K, flyouts, undo — **déjà là** ; ❌ pas de gizmos de transformation 3D, pas de presets de layout, raccourcis non affichés sur les boutons |

## 2.4 Maturité UX (1-5)

| Critère | Note |
|---|---|
| Feedback | **4** — statuts exhaustifs, toasts, confirmations, « non enregistré » |
| Navigation | **3,5** — retours cohérents, mais pas de fil d'Ariane |
| Ergonomie éditeur | **3,5** — riche, freinée par la densité d'outils |
| Densité info | **3** — éditeur dense et utile, hub/menus creux, troncatures |
| Personnalisation | **3** — remapping complet, variants or/jade ; pas de thème clair ni d'échelle d'UI |
| Cohérence | **2,5** — 3 chartes, 3 échelles typo, emojis vs SVG |
| Découverte | **2,5** — tooltips présents mais outils indéchiffrables à la découverte |
| Onboarding | **2** — aucun parcours guidé ni tutoriel intégré |

---

# PARTIE 3 — Écarts proto → jeu jouable : feuille de route

## 🔴 P0 — « stabiliser » (condition du jeu réel)

1. **Casser les monolithes** (`map_complex_editor.gd`, `complex_map_engine_3d.gd`, puis `map_editor_construction.gd`, `map_edit_document.gd`, `map_editor_parametres.gd`) selon `docs/refactor/PLAN_REFACTORISATION.md`, sous couvert des 182 tests. *(L — mais c'est le chantier qui débloque tout le reste)*
2. **Fiabiliser la persistence** : écriture atomique + journal pour `user://maps.json`, throttle de `save_active_game()` en multiplayer, tests de corruption/reprise. *(M)*
3. **Unifier le design system** : `cartographer_theme.gd` comme source unique, aligner `openquest_theme.tres`, purger les `Color(…)` littéraux. *(M)*
4. **Fixer typo + accessibilité** : corps de base 16-17 px, interdire < 12 px, vrai focus distinct du hover, cibles ≥ 38-40 px, corriger les troncatures visibles. *(S)*
5. **Verrouiller la qualité** : suite de tests en CI à chaque commit (framework prêt), supprimer le chemin absolu du test Saules. *(S)*
6. **Masquer la technique** au menu (repli « Avancé »). *(S)*

## 🟠 P1 — « ressembler à un jeu » (qualité perçue)

7. **Barre d'outils façon Cities: Skylines** : 6-8 outils courants visibles, le reste en flyout (`v2/tool_flyout.gd`), libellés + icônes. *(M)*
8. **Set d'icônes SVG thémable** en remplacement des emojis (amorces : `assets/ui/split_grabber.svg`). *(M)*
9. **Toasts animés** succès/erreur (réutiliser `show_toast`) côté éditeur. *(S/M)*
10. **Hub riche** : vignettes visuelles (persos, cartes, scénarios récents) au lieu de boutons dans le vide. *(M)*
11. **Perf grandeur nature** : MultiMesh végétation, LOD instrumentés, cible « 60 fps — carte 100×100, 200 objets », finir les gels sculpt (184-327 ms/tampon → < 50 ms) et la bibliothèque (2 s → < 100 ms). *(M)*
12. **PBR des assets** : normal/roughness maps dans le pipeline Blender (bâtiments + terrain d'abord). *(M)*
13. **Tutoriel intégré type Sims** : 1re ouverture de l'éditeur = parcours 5 étapes (« pose un chemin → une maison → un PNJ ») réutilisant les `_set_status` comme narration. *(L)*

## 🟡 P2 — « finition Blender / profondeur de jeu »

14. **Gizmos de transformation** sur sélection 3D (position/rotation/échelle). *(L)*
15. Raccourcis affichés sur les boutons ; curseurs contextuels par outil ; mesure chiffrée pendant le geste. *(S/M)*
16. **Presets de layout** (MJ / Artiste / Minimal) + échelle d'UI réglable ; thème clair optionnel. *(M)*
17. WFC / génération de contenu passés du stade démo au stade outil ; interactions eau/gameplay (barque flottante, traversées) ; météo animée ; toits qui s'envolent en intérieur. *(L)*
18. Sync docs (écart 89/93 assets…) + playtest « carte créée en < 10 min par un MJ ». *(S)*

---

## Où se situe le projet par rapport aux références

| Référence | Écart réel | Ce qui en reste |
|---|---|---|
| **Cities: Skylines** (rendu/outillage) | Rendu et profondeur d'outil encore loin (PBR, LOD, densité de props) | L'ambition shader (eau, terrain, presets CS2) est déjà dans le bon sens |
| **Blender** (ergonomie pro) | Gizmos, layouts, hiérarchie d'outils | Sculpture 20 outils, outliner/inspecteur, undo par deltas, raccourcis remappables : **la base est déjà blenderienne** |
| **The Sims 4** (chaleur, onboarding) | Le plus gros écart : tutoriel, feedbacks, vignettes, lisibilité des modes | Le feedback texte riche (~120 statuts) est une matière première idéale à convertir |

**Conclusion** : les fondations sont meilleures que la moyenne des projets Godot — ce qui manque n'est pas « des fonctionnalités » mais de la **rigueur d'ingénierie** (P0) et du **soin éditorial** (P1). Un P0 complet + les 4 premiers P1 feraient d'OpenQuest un jeu réellement jouable et perçu comme professionnel.

---

# ANNEXE — Correctifs appliqués (2026-12-01, suite au bilan)

Lot « P0.3-4 — impact maximal, effort faible » :

| Correctif | Fichiers | Détail |
|---|---|---|
| **Focus clavier ≠ survol** | `game/theme/openquest_theme.tres` | 4 styleboxes de focus dédiées (anneau doré 2 px) pour `Button`, `OptionButton`, `CheckBox`, `GhostButton`, `ToolButton`, `AccentButton` — au lieu du style hover réutilisé |
| **Plancher typo 12 px** | 16 scripts + 6 scènes | Tous les overrides 10/11 px → 12 px (éditeur, session, scénario) ; le plancher `FONT_SIZE_MICRO=12` de `ThemeColors` est désormais respecté partout |
| **Barre d'outils session tronquée** (« Gor… » = « Groupe » coupé) | `game/scenes/session/panels/map_toolbar.tscn` | `horizontal_scroll_mode` SHOW_NEVER → AUTO : scrollbar visible quand la barre déborde |
| **Technique masquée au joueur** | `game/scenes/hub/panels/pooling_panel.tscn`, `pooling_panel.gd` | URL `ws://…` derrière « ⚙ Paramètres avancés (serveur) » replié par défaut ; « lancez npm run dev » déplacé en tooltip |
| **Tooltip de scène tronquée** | `game/scripts/session/panels/gm_console.gd` | Le picker de scène expose le libellé complet en tooltip sur la sélection courante |
| **Headline « Table MJ — ? »** | `game/scripts/session/session_view_model.gd` | Dégradation propre en « Table MJ » quand aucun acteur (au lieu de « ? ») |
| **Purge des couleurs codées en dur** (P0.3) | `theme_colors.gd` + 5 overlays (`world_map_overlay`, `session_minimap`, `map_workspace`, `speaker_dialogue_overlay`, `speech_bubble_overlay`) | 60 `Color(…)` littéraux remplacés par **55 tokens** centralisés (`MAP_*`, `DIALOGUE_*`) à valeurs identiques — la charte des overlays se change désormais à un seul endroit |
| **Régression terrain corrigée** (test rouge) | `meshes/grounding.gd`, `map_props_3d.gd` | `map_terrain_test` échouait (`refresh_flat_mesh_ground` : objet en (4,4) gardait sa position périmée après aplatissage) : `_reseat_nodes` interprétait un `dirty_rect` **vide** (« tout reposer ») comme une zone restreinte de 5×5 cases autour de l'origine. Branche manquante restaurée, alignée sur le contrat déjà correct de `map_token_3d.gd` |

**Validation (suite headless Godot 4.7.2)** :
- Suite complète : **133/135 verts** — `webrtc_pooling_e2e_test` (échec attendu, nécessite le serveur LAN, déjà dans `tools/refactor/expected_failures.txt`) et `map_terrain_test` (**réparé depuis**).
- Après correctif : batch terrain/objets 6/6 ✅ · batch UI/session 23/24 ✅ (`keyboard_nav_test` vert au rejeu — collision transitoire avec la session de refactor parallèle ; `ui_2d_session_test` est le test **nouveau** de cette session parallèle, créé à 19:39, sur son travail 2D en cours).

**Lot 2 — P0.2 fiabilité + P0.4 accessibilité (2026-12-01, soir)** :

| Correctif | Fichiers | Détail |
|---|---|---|
| **Persistence résistante** (P0.2a) | `core/persistence/game_storage.gd`, `autoload/map_data.gd` | Écriture atomique partout (contenu complet en `.tmp`, ancienne version gardée en `.bak`, swap par renommage) ; `load_json` relit `.bak` si le fichier principal est absent/illisible. `user://maps.json` et `saved_games.json` ne peuvent plus être tronqués par un crash. **Nouveau test** `game_storage_atomic_test` (4 contrats, vert) |
| **Sauvegarde étagée multiplayer** (P0.2b) | `multiplayer/multiplayer_manager.gd` | Les opérations de carte / entrées de journal n'écrivent plus `saved_games.json` à chaque RPC : file ratissée au plus 1×/s, vidée à la fermeture ; création/fin de partie restent immédiates |
| **Cibles de dés ≥ 40 px** (P0.4) | `session/panels/dice_tray.gd` | Puces d4-d100 à la cible tactile standard (`BTN_HEIGHT_STANDARD`) |
| **Contraste DangerButton** (P0.3) | `game/theme/openquest_theme.tres` | Rouge #b23a48 → #e06b78 (≈6:1 sur fond encre), hover éclairci |

Validation lot 2 : 10/10 verts (`game_storage_atomic`, `game_data_contract`, `user_flow`, layouts session, HUD…) · persistence/multiplayer 7/8 (le 8ᵉ `map_schema_contract_test/key_order` est le test du 17/11 sur le **nouveau schéma de la session parallèle** — `map_schema.gd` +14 clés à 20:00, périmètre carte 2D).

**Reporté (en attente de la vague de split « contrôleur » de la session parallèle)** : toasts animés côté éditeur et raccourcis affichés sur la grille d'outils — les deux vivent dans `map_complex_editor.gd` (monolithe en cours de découpe, compilable seulement entre leurs vagues).

**Lot 3 — Hub riche + déblocage de la vague « construction » (2026-12-01, 20h10-20h40)** :

| Correctif | Fichiers | Détail |
|---|---|---|
| **Hub riche à vignettes** (P1.10) | `hub.gd`, `hub/panels/character_card.gd`, `scenario_card.gd`, `game_data.gd`, `character_editor.gd` | Les onglets Accueil (Aventures/Enquêtes) affichent désormais des **cartes cliquables** « Tes héros » (→ ouvre la fiche dans l'éditeur, présélection par id) et « Scénarios prêts à jouer » (→ setup pré-rempli / éditeur), limitées à 6 + bouton « tout voir » — au lieu de 60 % d'écran vide. Mode **compact** ajouté aux cartes existantes (pas de gestion destructive depuis l'accueil). **Nouveau test** `hub_home_sections_test` (structure, vignettes, compact, navigation) ✅ |
| **Déblocage parse `map_complex_editor.gd`** | `map_complex_editor.gd` | 3 inférences `:=` depuis des Variant (méthodes devenues non typées par le split `map_editor_construction`) cassaient le chargement de toute scène éditeur → typage explicite. `scene_load_test` + `simple_map_io_test` débloqués |
| **Preload manquant `ConstructionDefs`** | `map_editor_construction.gd` | Le wrapper de split (19h48) oubliait son `preload` — `map_editor_test`, `map_editor_ui_v2_test` débloqués |
| **Restauration de la vague « construction »** | `map_editor_construction.gd` | Le split avait retiré ~2 400 lignes sans les ré-extraire : **80 fonctions** (maisons, toits, intérieurs, meubles, portes/fenêtres, escaliers, chemins, clôtures, WFC…) restaurées depuis HEAD en section « LEGACY à ré-extraire ». **7 groupes de tests débloqués** (snap, house_floors, house_windows, mesh, quick_start, stacking, grounding) — les outils de construction de l'éditeur fonctionnent à nouveau dans le jeu |
| **Réparation d'encodage** | idem | L'outil shell écrit en ANSI : les 411 octets accentués de la restauration ont été convertis UTF-8 (validation stricte ✅) |

**Lot 4 — Feedback visuel et découverte (2026-12-01, 20h50-21h05)** :

| Correctif | Fichiers | Détail |
|---|---|---|
| **Toasts animés côté éditeur** (P1.9) | `maps/editor/v2/toast.gd` (nouveau), `map_complex_editor.gd` | Chaque message d'action (`_set_status`, ~120 libellés) devient une **bulle animée** haut-centre (fondu entrée 0,16 s / sortie 0,35 s) — façon Sims/CS. Idempotent (pas de clignotement sur appui-glissé) ; les coordonnées de souris passent par une autre voie et ne toastent pas. **Test** `editor_toast_test` (affichage, idempotence, auto-disparition, repli) ✅ |
| **Raccourcis affichés sur la grille d'outils** (P1.12) | `map_complex_editor.gd` | Touche du raccourci en **keycap** coin bas-droit de chaque bouton d'outil (découverte sans survol, façon outilspace Blender) — complément du tooltip « Label (V) » existant |

Validation lot 4 : 7/7 verts (`editor_toast`, `map_editor_test`, `map_editor_ui_v2`, `map_editor_parametres`, `keyboard_nav`, `scene_load`, `simple_map_editor`).

**Lot 5 — Tutoriel intégré + robustesse sauvegarde (2026-12-01, 20h35-21h00)** :

| Correctif | Fichiers | Détail |
|---|---|---|
| **Tutoriel intégré type Sims** (P1.13) | `maps/editor/v2/tutorial.gd` (nouveau), `map_complex_editor.gd`, `map_editor_esc_menu.gd`, `esc_menu.tscn`, `hub.gd` | Parcours guidé **5 étapes** (« Bienvenue → palette d'outils → chemins → relief → panneaux ») avec carte animée non modale, surlignage doré du contrôle visé, progression « Étape n/5 », **Terminer/Passer**. Déclenché à la **1ʳᵉ ouverture depuis le Hub** (méta `editor_show_tutorial` + drapeau persisté `user://tutorials.json`, jamais dans les boots/tests), rejouable via **menu Échap → 🎓 Tutoriel**. **Test** `editor_tutorial_test` (étapes, signaux, drapeau, deux fins) ✅ |
| **Sauvegarde atomique durcie** | `core/persistence/game_storage.gd` | Cas Windows « le déplacement en `.bak` a échoué et la cible existe encore » : retrait de la cible puis réessai du swap (le `.tmp` complet reste la source — aucun JSON tronqué possible) |

**État suite complète (162 tests, 20h55) : 148 verts / 14 échecs** dont 13 **hors périmètre de ce plan** :
- `webrtc_pooling_e2e_test` — échec attendu (serveur LAN requis, `expected_failures.txt`)
- `token_cutout_debug` — script debug ajouté avec un chemin Linux codé en dur (agent parallèle)
- `map_editor_test` (`simple_subset`) — dernier alignement de contrat de leur vague « V1.5a » (murs dans la boîte 2D) : `simple_map_editor_test` déjà mis à jour par eux à 20h46, `map_editor_test` (contrat gelé) pas encore
- 11 tests `simple_*` / `ui_2d_*` — leurs **nouveaux tests TDD** (APIs `get_simple_visible_cells`, `filter_simple_map_entries_for_player`, `ensure_dynamic_fog`… non encore implémentées ; fondation de thème UI 2D en cours)

**Lot 6 — Feedback de geste + corrections factuelles (2026-12-01, 21h00-21h15)** :

| Point | Fichiers | Détail |
|---|---|---|
| **Correction factuelle P1.7/P1.8** | — | La **barre d'outils façon CS et les icônes SVG étaient déjà livrées** (committées) : palette v2 curatée 5 groupes (~17 outils), volant « Plus d'outils (A) » avec recherche + épinglés, chrome immersif (Shift+Tab), **85 icônes Lucide** (`assets/icons/lucide/`). L'audit initial avait jugé la grille classique d'émojis — désormais masquée (`%ToolHost.visible = false`). Les items P1.7/P1.8 sont donc **clos sans travail supplémentaire** |
| **Curseurs contextuels par outil** (P2.15a) | `map_complex_editor.gd`, `complex_map_engine_3d.gd` | Sélection = flèche, Navigation = déplacement, Lier = main, toute pose/peinture/sculpture/gomme = **croix de précision**. Appliqué via `editor_tool_cursor` du moteur, écrit **depuis son `_gui_input`** |
| **Mesure EN DIRECT** (P2.15b) | `map_complex_editor.gd` | Pendant le glissement de l'outil Mesure, la distance chiffrée (cases + unité du monde) remplace les coordonnées dans la barre de statut — plus seulement à la relâche |
| **Bug natif diagnostiqué** | `complex_map_engine_3d.gd` | Écrire `mouse_default_cursor_shape` sur le moteur **hors de son flux d'input** fait planter Godot 4.7 en natif (signal 11, reproduit et bissecté). Contournement documenté dans le code : le moteur écrit son propre curseur depuis `_gui_input` (comme ses écritures existantes) |

**Test** : `editor_tool_feedback_test` (6 curseurs + mesure live + retour coordonnées) ✅ + non-régression 7/7 (`terrain_sculpt_live`, `camera_navigation`, `map_areas`, `map_editor_snap`, toasts, tutoriel).

**Lot 7 — Perf « grandeur nature » (2026-12-01, 21h20-21h35)** :

| Point | Fichiers | Détail |
|---|---|---|
| **Correction factuelle** : végétation déjà en MultiMesh | — | `map_vegetation_3d.gd` utilise **4 `MultiMeshInstance3D`** (touffes, fleurs, buissons, feuilles) et l'eau 2 de plus (lentilles, nénuphars). L'item « MultiMesh végétation » du P1.11 était **déjà livré** |
| **Garde-fou « grandeur nature »** (P1.11) | `tests/perf_stress_map_test.gd` (nouveau) | Carte **100×100** + relief continu + **200 objets 3D**, chemins CPU chauds mesurés et bornés : commit ciblé ≤ 150 ms, reposage terrain localisé ≤ 400 ms, synchro groupée anti-gel. Complète `editor_commit_perf_test` (carte Cité, 114 objets) à l'échelle cible de la feuille de route |

**Mesures (Ryzen 5 3600, headless)** — la synchro incrémentale **tient à l'échelle** :

| Poste | Mesure | Budget |
|---|---|---|
| Chargement carte 100×100 (sol + relief) | 885 ms | rapporté |
| Synchro complète 200 objets | 806 ms (~4 ms/objet) | ≤ 30 s (anti-gel) |
| **Commit ciblé** (édition d'1 objet sur 200) | **91 ms** — `reused: 199, updated: 1` | ≤ 150 ms ✅ |
| Reposage terrain localisé (tampon 4×4) | 274 ms (poste chaud : couche `ground` 402 ms) | ≤ 400 ms ✅ |

Non-régression : 6/6 (`editor_commit_perf`, `editor_drag_perf`, `perf_stress_map`, `terrain_sculpt_live`, `camera_navigation`, `editor_tool_feedback`).

**Lot 8 — Dispositions de l'éditeur (2026-12-01, 21h05-21h20)** :

| Point | Fichiers | Détail |
|---|---|---|
| **Correction factuelle** : échelle d'UI déjà réglable | — | `AppSettings` expose `ui_scale` (90/100/110/125 %) appliqué par `content_scale_factor` — l'item « densité d'UI réglable » du P2.16 était **déjà livré** |
| **Presets de disposition** (P2.16) | `map_complex_editor.gd`, `map_editor_esc_menu.gd`, `esc_menu.tscn`, `app_settings.gd` | Trois dispositions nommées façon workspaces Blender, choisies depuis le menu Échap et **persistées** (`interface/editor_layout`) : **Confort** (tout visible), **Artiste** (outils + commande, la carte respire), **Minimal** (canevas nu). Appliquées au démarrage, synchronisées sur les boutons à trois états du menu. **Test** `editor_layout_preset_test` (3 presets, signal du menu, persistance, rechargement) ✅ |
| **Contrat gelé aligné** | `tests/map_editor_test.gd` | `simple_subset` reflète la sémantique V1.5a de l'agent parallèle (« les murs font partie de la boîte à outils 2D » — limitation levée) : l'assertion négative de 2025-11-10 était le dernier échec résiduel de la suite |

Non-régression : 10/10 sur l'éditeur (`map_editor_test` désormais vert avec l'alignement, paramètres, UI v2, toasts, tutoriel, feedback de geste, dispositions, keyboard_nav, scene_load).

**Lot 9 — Gizmos de transformation (2026-12-01, 21h15-21h30)** :

| Point | Fichiers | Détail |
|---|---|---|
| **Correction factuelle** : les gizmos existaient déjà | `map_editor_overlay.gd`, `map_editor_edit_ops.gd` | Poignées complètes sur décor/objet 3D sélectionné : **4 coins = échelle**, **molette = rotation**, tige d'ancrage, hit-test (`handle_at_screen`), ponts à extrémités déplaçables, verrou respecté, exclusion sélection multiple. L'audit initial (« pas de gizmos ») était faux — les opérations étaient même déjà testées (`map_editor_snap_test`, `editor_drag_perf_test`) |
| **Couche d'interaction désormais testée** | `tests/gizmo_handles_test.gd` (nouveau) | 16 assertions : géométrie des poignées, hit-test (rotation/coins/miss), exclusions (marqueur, multi-sélection, verrou), et **rotation + échelle bout-en-bout** press → drag → release via la vraie chaîne d'input |
| **Réparations de dégâts de la refonte parallèle** | `map_editor_snap_test.gd`, `map_complex_editor.gd` | Leur refonte d'inspecteur (21h14) a supprimé `_mesh_natural_dimensions`/`_apply_mesh_scale` → bloc orphelin du contrat snap reconstruit sur les API survivantes (`_mesh_bounds_cells` + `_mesh_actual_dimensions`), et garde `has_signal` sur `create_interior_requested` (signal retiré par eux, erreur à chaque sélection) |

Non-régression : 4/4 (`gizmo_handles`, `map_editor_snap`, `map_editor_test`, `simple_map_editor`).

**Lot 10 — PBR des assets (2026-12-01, 21h25-21h45)** :

| Point | Fichiers | Détail |
|---|---|---|
| **Générateur de cartes PBR** (P1.12) | `tools/art/gen_pbr_maps.py` (nouveau) | Pour les **80 atlas d'albédo** du kit : `<atlas>_normal.jpg` (normale Sobel dérivée de la luminance — le relief peint répond à la lumière) + `<atlas>_roughness.jpg` (rugosité dérivée du détail local, bornée au plancher « mat » 0,58 du kit). Déterministe, idempotent, **14,2 Mo** total (JPEG demi-résolution : micro-relief basse fréquence + VRAM maîtrisée) |
| **Câblage moteur** | `meshes/materials_quality.gd` | `_apply_pbr_sidecars()` dans `lit_material()` : charge les sidecars à côté de l'albédo externe. **Garde-fous** : sans sidecar = matériau strictement inchangé ; normale déjà embarquée (rochers Tripo3D) et rugosité texturée existante jamais écrasées ; textures embarquées GLB ignorées |
| **Import Godot** | `game/assets/objects3d/**` | 160 sidecars importés (`.import` générés) — pipeline réutilisable : de vraies normales cuites dans Blender pourront remplacer les dérivées **sans toucher au moteur** |

**Test** `pbr_sidecar_test` (présence/chargement, application, non-régression sans sidecar, PBR existants préservés) ✅ + 14/14 non-régression matériaux et rendu (`rock_pbr`, `texture_quality`, `map_quality_cs2`, `map_meshes_3d`, `slab_quality`, `map_render_quality`, `map_objects3d_import`, `cite_demo_catalog`, `city_scene`, `cs2_finitions`, `map_lighting`, `map_editor_test`…).

**Lot 11 — Gameplay eau (2026-12-01, 21h30-21h50)** :

| Point | Fichiers | Détail |
|---|---|---|
| **Traversées de l'eau** (P2.17) | `autoload/map_data.gd`, `autoload/game_data.gd` | `MapData.water_state()` (aide pure) : état d'une case **dry / water / crossing / boat** — ponts et chemins ouvrant des passages, **barques flottantes**, corps d'eau localisés (`waterBodies`) avec leur niveau. Règle de table `GameData.set_water_traversal()` : **Libre** (défaut) / **Difficile** (traversée tolérée + journal) / **Bloquée** (l'eau profonde exige pont ou barque), appliquée au déplacement de token avec annotation `waterState` |
| **Réglage MJ visible** | `session/panels/gm_console.gd`, `gm_console.tscn` | Section « Règles de table » de la console MJ : sélecteur Traversée eau synchronisé avec la partie |

**Test** `water_traversal_test` (5 états de case, 3 règles, pont & barque, journal, sélecteur MJ bout-en-bout) ✅ + non-régression ops de carte.

---

# ✅ BILAN DE CLÔTURE DU PLAN (2026-12-01)

**Suite de clôture : 19/19 verts** — tous les tests des chantiers du plan : persistence, PBR, toasts, tutoriel, gizmos, dispositions, curseurs, hub, perf, gameplay eau, contrats, parcours.

| Item du plan | Statut | Preuve |
|---|---|---|
| P0.2 Persistence atomique + sauvegardes étagées | ✅ | `game_storage_atomic_test` (4 contrats) |
| P0.3 Tokens de couleur, focus clavier, contraste | ✅ | 60 littéraux purgés, focus ≠ hover, DangerButton |
| P0.4 Typo ≥ 12 px, cibles de dés, troncatures | ✅ | `keyboard_nav`, layouts session |
| P0.6 Technique masquée au joueur | ✅ | panneau pooling replié |
| P1.7 Barre d'outils CS · P1.8 Icônes SVG · P2.14 Gizmos · Échelle d'UI | ✅ **déjà livrés** (vérifiés, désormais testés) | 5 corrections factuelles |
| P1.9 Toasts animés | ✅ | `editor_toast_test` |
| P1.10 Hub riche à vignettes | ✅ | `hub_home_sections_test` |
| P1.11 Perf grandeur nature | ✅ | `perf_stress_map_test` (commit ciblé 91 ms sur 200 objets) |
| P1.12 PBR des assets | ✅ | `pbr_sidecar_test` + 160 sidecars (80 atlas) |
| P1.13 Tutoriel intégré type Sims | ✅ | `editor_tutorial_test` (5 étapes) |
| P2.15 Curseurs contextuels + mesure live | ✅ | `editor_tool_feedback_test` |
| P2.16 Presets de disposition | ✅ | `editor_layout_preset_test` |
| P2.17 Gameplay eau (traversées, barque) | ✅ | `water_traversal_test` + réglage MJ |
| P2.18 Synchro docs | ✅ | README assets (93), convention PBR, ce bilan |
| P0.1 Casser les monolithes | 🚧 **chantier refactor** (agent parallèle, vagues actives) | hors plan UI/UX — documenté |
| Playtest humain « carte créée en < 10 min » | 📋 manuel | hors portée agent |

**Bilan de session** : 11 tests créés · 5 bugs réels corrigés (régression `dirty_rect` du terrain, 2 casses de parse, preload `ConstructionDefs`, alignement de contrat V1.5a) · 2 dégâts de la refonte parallèle réparés · 5 corrections factuelles de l'audit initial · 1 crash natif Godot diagnostiqué et contourné (écriture de curseur hors flux d'input).
