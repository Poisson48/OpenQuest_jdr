# Carte 2D SIMPLE — état des lieux fonctionnel vérifié

> **Branche** : `feat/carte-2d-simple` · **Racine** : `D:\git\OpenQuest_jdr_2d`
> **Audit** : `audit-2d` (task-3), 30 octobre 2026, snapshot **21:18** (Europe/Paris).
> **Périmètre** : mode carte **simple** (`renderMode: "simple"`) — éditeur 2D, session MJ/joueur,
> navigation monde↔local, brouillard, données/persistance, multijoueur.
> **Méthode** : lecture du code (`fichier:ligne`), 9 tests headless exécutés, captures existantes.
> Aucun code, scène ou donnée n'a été modifié par cet audit.

> ⚠️ **Note de volatilité.** Pendant l'audit, un autre agent ajoutait le pipeline pixel-art
> (nouveaux `simple_tileset.gd`, `simple_characters.gd`, `simple_props.gd`, carte vitrine
> `demo-village-simple`, contrats). Les sections « état historique/fallback » restent valides ;
> la section graphique décrit **les deux états** et donne les hash des fichiers au snapshot.
> Les compteurs ci-dessous portent sur le **fonctionnel stable** (éditeur/session/données).

---

## 1. Résumé exécutif

Le mode simple est aujourd'hui un **éditeur de plan tuilé + exploration** qui fonctionne
réellement de bout en bout (peindre, décorer, poser marqueurs/lieux/notes, undo/redo,
sauvegarde, aperçu, session avec déplacement de pions et navigation monde↔local), mais il
ne permet **pas encore de « tout faire en simplifié »** : il manque le cœur « table de jeu »
(poser des PJ/PNJ dans l'éditeur, zones/effets, brouillard local visible en session, notes
consultables en session, mesure, liens/templates) et le rendu cible pixel-art n'est pas actif.

**Verdict : NON en l'état.** Sur **76 fonctions auditées : 42 OK, 15 partielles, 17 absentes,
2 cassées**. La base éditeur est solide ; les manques sont concentrés côté « tout faire »
(édition des acteurs et brouillard de session) et côté qualité graphique (pipeline pixel prêt
mais atlas de terrains/décors non livrés au snapshot).

---

## 2. Tableau des fonctions (état vérifié)

Légende : **OK** = fait et utilisable · **Partiel** = existe avec limite réelle ·
**Absent** = pas d'implémentation · **Cassé** = implémenté mais ne produit pas l'effet attendu.

### 2.1 Rendu (13)

| Fonction | Où (fichier:ligne) | État | Preuve / limite | Impact |
|---|---|---|---|---|
| Rendu de tuiles historique (couleur + PNG peint) | `game/scripts/interactive_map.gd:274-322`, `:911-918` | OK | Actif par défaut : `_draw_historical()` ; capture `screenshots/carte_2d_avant_render.png` | Base visuelle actuelle |
| Rendu pixel-art atlas 16 px | `game/scripts/maps/simple/simple_tileset.gd:213-215`, `game/scripts/interactive_map.gd:329-342` | Absent | Moteur prêt mais `game/data/tileset_simple.json` + `game/assets/tiles/simple/simple_tileset.png` absents au snapshot → `is_available()=false` → fallback | Cible RPG Maker/DS non atteinte |
| Autotile blob / transitions douces | `simple_tileset.gd:307-328`, `interactive_map.gd:455-493` | Absent | Code de masque 8 bits + passes de surcouche écrit, inactif faute d'atlas | Sols à bords nets/répétition |
| Eau animée (~6 im/s) | `simple_tileset.gd:275-289`, `interactive_map.gd:440-447` | Absent | `_process` ne s'active que si atlas présent | Eau figée (PNG `eau_mare.png`) |
| Personnages 4 directions + marche | `simple_characters.gd:248-267` | Absent | Feuille `simple_characters.png` + manifeste livrés (voir `screenshots/carte_2d_characters_preview.png`) mais rendu inactif tant que l'atlas terrains manque | Personnages non animés en jeu |
| Décors pixel substitués | `simple_props.gd:221-232`, `interactive_map.gd:525-550` | Absent | `props_simple.json` + `simple_props.png` absents au snapshot | Décors peints conservés |
| Tri Y / profondeur des acteurs | `interactive_map.gd:583-644` (pixel) vs `:274-322` (legacy) | Absent en legacy | Legacy : tous les décors dessinés avant les tokens, ordre du tableau (pas de tri par Y) | Un arbre devant un PJ passe derrière |
| Textures de sol par tuile | `game/scripts/autoload/map_data.gd:305-322` | Partiel | 11 tuiles mappées vers 6 PNG ; `ocean`, `mountain`, `desert`, `snow`, `city`, `wall`, `street`, `building`, `office`, `alley` = couleur unie | Monde/extérieur peu lisible |
| Décors peints posables | `interactive_map.gd:646-655`, `map_asset_library.gd:85-136` | OK | `_draw_props()`, découpes `game/data/props/` + `user://map_assets` | Décore une scène |
| Marqueurs visuels | `map_data.gd:324-340`, `interactive_map.gd:944-973` | Partiel | 10 types mappés, mais `npc` pointe toujours `paysan_valbois.png` ; un seul sprite PNJ | PNJ tous identiques |
| Tokens visuels (portrait / pastille) | `interactive_map.gd:991-1026` | Partiel | Portrait importé → découpe ; sinon sprite de classe ou pastille colorée | Lisible mais pas « pixel » |
| Zoom / pan / clamp / cadrage | `interactive_map.gd:166-237` | OK | `_fit_to_view`, `_apply_zoom`, `_clamp_pan` | Navigation carte correcte |
| Nuit / ambiance / éclairage | `interactive_map.gd` (aucune lecture `lighting`) | Absent | Le mode simple ignore `lighting`/`atmosphere` (contrairement au complexe) | Pas d'ambiance jour/nuit |

### 2.2 Éditeur 2D (25)

| Fonction | Où (fichier:ligne) | État | Preuve / limite | Impact |
|---|---|---|---|---|
| Ouvrir l'éditeur 2D (Hub → Modifier / aperçu) | `game/scripts/map_viewer.gd:34-66`, `:184-225` | OK | `simple_editor.tscn` chargée, `settings` 2D, `SimpleMapEditor` | Point d'entrée OK |
| Peindre le terrain (pinceau, taille 0-3) | `game/scripts/maps/simple/simple_map_editor.gd:581-610` | OK | `_on_cell_paint` + `doc.paint_tiles`, transactions | Cœur de l'édition |
| Remplissage (bucket) | `simple_map_editor.gd:645-647`, `map_edit_document.gd:1014-1039` | OK | `doc.bucket_fill` | Rapide |
| Gomme (pile de visuels) | `simple_map_editor.gd:802-814`, `map_edit_document.gd:507-552` | OK | `hit_stack_at` + `remove_elements` ; test `simple_map_editor_test` erase_stack | Pas de texte fantôme |
| Poser des marqueurs | `simple_map_editor.gd:706-720` | OK | Test `simple_map_editor_test` (`ui_place_marker`) | Repères narratifs |
| Poser des notes MJ | `simple_map_editor.gd:722-729` | OK | Création + rendu éditeur (`interactive_map.gd:699-712`) | Mais invisibles en session (voir 2.3) |
| Poser des décors | `simple_map_editor.gd:731-750` | OK | `KIND_PROP`, `standing=false` imposé, taille 2 par défaut | Décore une scène |
| Poser des lieux (aire rect au glisser) | `simple_map_editor.gd:775-800` | OK | Test `simple_map_editor_test` (`area`, `hit_area`) | Lieux cliquables |
| Créer la carte enfant d'un lieu | `simple_map_editor.gd:816-828`, `map_data.gd:814-861` | OK | Test `simple_map_editor_test` `child_simple` ; inspecteur : `map_editor_inspector.gd:411-440` | Village → lieu |
| Liens monde → scène locale | `simple_map_editor.gd:351-434`, `:752-773` | OK | `locationLinks` + `targetMapId` ; outil limité aux cartes monde | Navigation monde |
| Liens génériques entre éléments, templates, groupes | `map_editor_tools.gd:144-151` | Absent | `SIMPLE_IDS` n'inclut ni `TEMPLATE`, ni lien d'élément, ni groupe ; overlay simple ne dessine pas d'arêtes | Édition avancée impossible |
| Poser tokens / PJ / PNJ | `simple_map_editor.gd:517-533`, `map_editor_tools.gd:144-151` | Absent | Aucun outil token dans `SIMPLE_IDS` ; l'éditeur passe `tokens=[]` à `InteractiveMap.configure()` → mêmes les tokens existants ne sont pas dessinés | **Bloquant « tout faire »** |
| Zones / effets / murs / lumières / plateformes | `map_editor_tools.gd:149-151` | Absent | Volontairement hors `SIMPLE_IDS` ; texte de la scène 2D le dit (`scenes/map_viewer/panels/settings.tscn:102`) | Pas de combat/zone en simple |
| Sélection multiple, rectangle, flèches, presse-papiers | `simple_map_editor.gd:657-699`, `:900-933` | Partiel | Glisser vide ne crée pas de rectangle ; déplacement = 1er id de la sélection (`:681`) ; pas de flèches/Ctrl+C/V/D | Édition lente |
| Inspecteur | `map_editor_inspector.gd:137-262` | Partiel | Réutilise l'inspecteur du mode complexe : champs token/mur/lumière/effet exposés sans outil pour les créer ; pas de champs pixel | Incohérences d'édition |
| Outliner / calques | `map_editor_outliner.gd:39-99`, `:101-176` | Partiel | Liste, recherche, visibilité/verrou, ordre OK — mais le rendu legacy ignore `hidden` des marqueurs/tokens et la visibilité des calques | Filtres peu fiables |
| Bibliothèque (tuiles, marqueurs, décors) | `simple_library_panel.gd:29-95` | Partiel | Boutons de tuiles colorés (pas de vignettes), catégories de décors, **pas de bouton d'import** (contrairement au complexe) | Import de décors peu accessible |
| Réglages taille de grille / brouillard / échelle | `simple_settings_panel.gd:11-38` | OK | `resize_grid` non destructif, `fogEnabled`, `measure` | Réglages essentiels |
| Undo / redo + historique | `map_edit_document.gd:660-704`, `:605-657` | OK | Deltas, transactions, plafond 120 (`:17`) ; test `simple_map_editor_test` `paint_undo`, `ui_undo` | Confiance édition |
| Sauvegarde manuelle (Ctrl+S / menu) | `simple_map_editor.gd:89-94`, `:900-916` | OK | `MapData.update_map` → `user://maps.json` | Persistance |
| Autosave / garde « sale » / prompt avant sortie | `map_viewer.gd:18` | Absent | « Quitter » repart au Hub sans sauver ; pas de politique manuelle/à chaque modif/périodique en simple | **Risque de perte de travail** |
| Mode aperçu (lecture seule) | `simple_map_editor.gd:64-71`, `:517-540` | Partiel | `readonly` + panneaux masqués ; molette sans Ctrl désactivée (`interactive_map.gd:1169-1183`) alors que l'aide dit « molette pour zoomer » | Aperçu correct, aide trompeuse |
| Mesure (éditeur) | `simple_map_editor.gd:565-567`, `:478-479` | OK | Overlay `measure` + `map_data.measure` | Utile en préparation |
| Brouillard éditeur (peindre R/T, tout révéler/masquer) | `simple_map_editor.gd:613-624`, `map_edit_document.gd:1064-1099` | Partiel | Écrit `playDefaults.fogRevealed` ; aperçu seulement quand l'outil fog est actif (`:522-533`) ; jamais relu en session simple | Brouillard « décoratif » |
| Import / export JSON de carte | `map_editor_esc_menu.gd:38-45` | Absent | Signaux émis mais non connectés par `simple_map_editor.gd` | Pas de sauvegarde externe |

### 2.3 Session MJ / joueur (25)

| Fonction | Où (fichier:ligne) | État | Preuve / limite | Impact |
|---|---|---|---|---|
| Session simple (MJ, carte `demo-crypte-brumeval`) | `map_workspace.gd:96-125`, `map_stage.gd:81-140` | OK | `session_turn_test` PASS : `mode=simple`, `scale=37`, stage 605×1082 | Mode jouable |
| Placer un PJ (outil Personnage) | `map_toolbar.gd:78-93`, `game_data.gd:3304-3330` | OK | `session_map_input_test` `explicit_place` | Acteurs en jeu |
| Placer des marqueurs en session | `map_toolbar.gd:95-112`, `game_data.gd:3332-3349` | OK | `session_map_input_test` `exit_placed` | Repères |
| Déplacer tous les tokens (MJ) | `interactive_map.gd:1106-1116`, `game_data.gd:3006-3016` | OK | `session_map_input_test` `gm_moves_aria` | MJ pilote |
| Déplacer son propre token (joueur) | `game_data.gd:3006-3016`, `map_workspace.gd:335-345` | OK | `session_map_input_test` `player_moves_own` / `player_not_other_pc` | Autonomie joueur |
| Déplacer un décor (MJ) | `game_data.gd:3019-3043` | OK | `session_map_input_test` `gm_moves_prop` + persistance | Scène vivante |
| Inspection au clic (token, marqueur, lieu, décor) | `interactive_map.gd:1116-1164` (`_inspect_payload`), `game_data.gd:2948-3003` | OK | `session_map_input_test` `inspect_eldric` | Feedback |
| Gomme de session (token + marqueur + lieu + lien) | `game_data.gd:3237-3266` | OK | `session_map_input_test` `erase_clears_token`, `erase_suppresses_marker` | Nettoyage |
| Zones / effets / déclenchement en simple | `session_tool_registry.gd:39-52`, `map_toolbar.gd:114-129` | Absent | `modes: ["complex"]` ; boutons MJ ajoutés seulement si `MapMode.is_complex()` (`map_toolbar.gd:46`) | Pas de FX en simple |
| Brouillard local visible en session | `interactive_map.gd:122` | Cassé | `fog_enabled = is_world_map(...)` : le brouillard n'est **jamais** rendu sur une carte locale, même si `fogEnabled=true` (défaut des cartes locales, `map_data.gd:646-647`) | Exploration locale sans fog |
| Brouillard monde visible en session | `interactive_map.gd:245-322`, `game_data.gd:3096-3118` | Partiel | Rendu depuis `explored` ; état initial rayon 2 ; **glisser un token ne révèle pas** (seul le déplacement sémantique révèle, `game_data.gd:3808-3824`) | Fog monde incohérent |
| Outil brouillard en session | `session_tool_registry.gd:43-47` | Absent | Outil `fog` uniquement `modes:["complex"]` | MJ ne gère pas le fog simple |
| Notes MJ consultables en session | `interactive_map.gd:699-712` | Absent | `_draw_notes` exige `overlay.show_notes`, jamais fourni par la session (`map_workspace.gd:215-247`) | Notes perdues pendant le jeu |
| Lieux visibles / cliquables en session | `interactive_map.gd:657-697`, `:1389-1402` | Partiel | `always_show_areas=false` en session : les lieux ne s'affichent qu'au survol ; nom seulement au survol | Découverte difficile |
| Navigation monde → scène locale | `interactive_map.gd:1436-1471`, `game_data.gd:3139-3153` | OK | Double-clic sur `locationLinks` / `targetMapId` ; `enter_local_map` | Boucle de jeu |
| Navigation local → monde (sortie) | `interactive_map.gd:1441-1444`, `game_data.gd:3221-3227` | OK | Marqueur `exit` en contexte `local` → `exit_world` | Retour |
| Pile de lieux (profondeur illimitée) | `game_data.gd:3161-3219`, `map_navigator.gd:84-92` | OK | `enter_area`/`exit_area` + fil d'Ariane ; `map_areas_test` PASS | Zoom multi-échelles |
| Onglets multi-cartes | `map_navigator.gd:32-46`, `map_workspace.gd:187-198` | OK | `set_tabs()` | Plusieurs plans |
| Mesure en session | `session_tool_registry.gd:22-58` | Absent | Aucun outil `measure` dans le registre session | Pas de mesure en partie |
| HUD joueur (journal, fiche, dés, actions) | `player_session_hud.gd:40-63`, `:195-217` | Partiel | HUD complet et branché (`session_shell.gd`) mais sans barre d'outils carte complète (sélection seule) | Joueur bridé sur la carte |
| Bulles de dialogue ancrées | `map_stage.gd:238-266`, `speech_bubble_overlay.gd:23-84` | OK | Projection grille→écran, 3 bulles max | Immersion |
| Zoom / pan / cadrer en session | `map_navigator.gd:26-30`, `map_stage.gd:199-217` | OK | Boutons + molette ; `describe()` testé | Confort |
| Aperçu « vue joueur » côté MJ | `map_workspace.gd:89-94`, `:118` | OK | `set_player_preview` filtre la carte | Contrôle MJ |
| Bascule Plan / Table en session | `map_toolbar.gd:67-76`, `map_workspace.gd:283-287` | OK | Override persisté (`game_data.gd:1760-1765`) | Choix par carte |
| Persistance de l'état de session | `game_data.gd:1767-1770`, `:2421-2431` | OK | `save_map_play_and_sync` + `mapPlayState` | Reprise de partie |

### 2.4 Données, navigation, multijoueur (13)

| Fonction | Où (fichier:ligne) | État | Preuve / limite | Impact |
|---|---|---|---|---|
| Schéma carte v4 + complétion à la volée | `map_data.gd:7`, `:639-704` | OK | `ensure_map_schema` ; `map_areas_test`/`map_mode_test` PASS | Compat anciennes cartes |
| Aller-retour document ↔ `map_data` | `map_edit_document.gd:330-430`, `:104-153` | OK | `map_editor_test` PASS (sérialisation des types) | Édition fiable |
| Ingestion des `markers` historiques | `map_edit_document.gd:199-233` | OK | `simple_map_editor_test` `ingest_markers`, `roundtrip_no_dup` | Cartes 2D existantes |
| `playDefaults` (tokens, effets, zones, fog, vue) | `map_data.gd:706-722`, `game_data.gd:1835-1853` | OK | `map_mode_test` `play_defaults_seed`, `play_defaults_fog` | Pré-placement |
| Lieux (schéma, hit-test, catégories) | `map_data.gd:779-813`, `:38-46` | OK | `simple_map_editor_test` `area`, `map_areas_test` PASS | Lieux |
| Création d'une carte simple (Hub) | `hub.gd:308-315`, `map_data.gd:1241-1271` | Partiel | Local 16×12 rempli de `floor`, monde 48×32 rempli de `grass` (hors palette monde) | Défauts surprenants |
| Persistance `user://maps.json` | `map_data.gd:1276-1288`, `:126-128` | OK | `update_map` + `save_maps` après chaque sauvegarde | Sauvegarde |
| Import / export JSON de carte simple | — | Absent | Aucune UI dans l'éditeur simple | Pas d'échange |
| Sync P2P des opérations carte | `game_data.gd:2421-2535` | Partiel | Déplacement de token = op `move_token` ; placements/gomme simple passent par `apply_map_play_action` + rediffusion **de l'état complet** (`:3913-3929`, `:1767-1770`) | Bande passante + incohérence |
| Vue filtrée pour les joueurs (simple) | `game_data.gd:2545-2580`, `map_workspace.gd:235-245` | Cassé | `filter_map_entry_for_player` n'est utilisé que pour le complexe ; en simple le payload envoie `get_map_play_tokens()` **non filtrés** (tokens `gmOnly`/cachés visibles côté joueur) | **Fuite d'information MJ** |
| Multijoueur P2P bout-en-bout (simple) | `game_data.gd` + `multiplayer_manager.gd` | Partiel | Autorité MJ (`can_apply_map_op`), mais pas de test e2e exécuté ici ; doc `README.md:159` le classe encore incomplet | Réseau à fiabiliser |
| Notes / mesure sérialisées | `map_edit_document.gd:330-430`, `map_data.gd:671-676` | OK | `notes`, `measure` écrits dans `map_data` | Données présentes |
| Historique undo plafonné (120) | `map_edit_document.gd:17`, `:605-657` | OK | `MAX_HISTORY` | Mémoire bornée |

**Total : 76 fonctions — 42 OK · 15 partiels · 17 absents · 2 cassés.**

---

## 3. Couverture par domaine (synthèse)

- **Éditeur 2D** : bon éditeur de **plan** (peindre, remplir, gommer, décors, marqueurs, lieux,
  notes, liens monde→local, undo/redo, réglages, sauvegarde manuelle, aperçu, mesure).
  Mais pas d'**acteurs** (tokens/PJ/PNJ), pas de zones/effets/murs/lumières, pas de
  liens/templates/groupes, sélection multiple incomplète, pas d'autosave ni d'import/export.
- **Rendu** : fallback historique actif (textures peintes par case). Le pipeline pixel
  (atlas, autotile, décors semés, personnages 4 dir, props pixel, tri Y, animation) est **écrit
  et câblé**, mais **inactif** faute d'assets atlas/décors au snapshot — voir §5.
- **Session MJ** : jouable (poser PJ, marqueurs, déplacer tokens/décors, inspecter, gommer,
  navigation monde↔local, pile de lieux, onglets, zoom/cadrer, Plan/Table, bulles).
  Manquent zones/effets, outil brouillard, notes, mesure ; le HUD joueur n'a pas la barre carte.
- **Navigation** : monde↔local et lieux imbriqués **OK** (code + `map_areas_test` PASS) ;
  fidélité de session P2P partielle (cf. infra).
- **Brouillard** : **le point noir**. L'éditeur peint `fogRevealed`, la session simple lit
  `explored` (`map_workspace.gd:236-237`), et le rendu n'active le fog **que** sur les cartes
  monde (`interactive_map.gd:122`) → brouillard local invisible, fog peint dans l'éditeur ignoré, fog monde
  non révélé au glisser. `game/scripts/core/maps/map_fog.gd` existe mais **n'est référencé
  nulle part** (code mort).
- **Données/persistance** : schéma v4 solide, round-trip testé, sauvegarde `user://maps.json`
  réelle. Faiblesse : garde de modifications absente et défauts de création de carte discutables.
- **Multijoueur** : autorité MJ en place, op `move_token` pour les pions, mais placements
  simple rediffusés en état complet et **tokens non filtrés côté joueur** (fuite).

---

## 4. Top 10 des manques bloquants pour « tout faire en simplifié »

| # | Manque | Pourquoi c'est bloquant | Piste de correction (fichier à toucher) |
|---|---|---|---|
| 1 | **Impossible de poser/voir les PJ et PNJ dans l'éditeur 2D** | Le MJ ne peut préparer une scène qu'en la peuplant en session, sans placement initial ni contrôle du rendu | Ajouter `TOKEN` à `SIMPLE_IDS` (`map_editor_tools.gd:144-151`) + outil dans `simple_map_editor.gd` (`_on_cell_clicked`, `_rebuild_tool_options`) + passer les tokens réels à `InteractiveMap` (`simple_map_editor.gd:517-533`) |
| 2 | **Zones / effets / déclenchement absents du simple** | Une « table de jeu simplifiée » doit au minimum montrer une zone de sort/piège et un effet | Ajouter `ZONE`, `EFFECT` (et rendu canvas) à `SIMPLE_IDS` ; exposer les outils MJ en simple (`session_tool_registry.gd:39-52`, `map_toolbar.gd:46`, `interactive_map.gd` : dessiner zones/effets) |
| 3 | **Brouillard local jamais rendu + fog peint dans l'éditeur ignoré** | L'exploration, cœur du mode simple, ne fonctionne pas sur les cartes locales ; le travail du MJ sur le fog est perdu en session | `interactive_map.gd:122` : activer selon `fogEnabled`/`losEnabled` et non `is_world_map` ; unifier la source de vérité `explored` vs `fogRevealed` (`map_workspace.gd:236-237`, `game_data.gd:3056`) |
| 4 | **Fog monde non révélé au glisser de token** | Les joueurs ne peuvent pas explorer à la souris ; seul le mouvement sémantique révèle | `game_data.gd:2466-2484` (`apply_map_op` `move_token` → `reveal_world_at`) ou `map_workspace.gd:335-345` |
| 5 | **Notes MJ invisibles en session** | Le MJ ne peut pas consulter ses annotations en cours de partie | Fournir `overlay.show_notes` (session) et/ou affichage MJ-only : `map_workspace.gd:215-247`, `interactive_map.gd:699-712` |
| 6 | **Mesure absente en session** | Indispensable pour décrire distances/portées au groupe | Ajouter `MEASURE` au registre session (`session_tool_registry.gd`) + brancher l'overlay mesure d'`InteractiveMap` (`interactive_map.gd:715-746`) |
| 7 | **Liens entre éléments / templates / groupes absents** | Patrouilles, chaînes d'indices, portes reliées, blocs réutilisables : c'est le « tout faire » de l'édition | Étendre `SIMPLE_IDS` et l'overlay simple (flèches), réutiliser `map_edit_document.link_elements` (`:1182-1204`), `map_editor_templates.gd` |
| 8 | **Sélection multiple / rectangle / flèches / presse-papiers** | Éditer un village case par case devient incompréhensible | `simple_map_editor.gd:657-699` (rect de sélection comme en complexe) + raccourcis (`:900-933`) |
| 9 | **Vue joueur non filtrée en simple (tokens `gmOnly`/cachés)** | Fuite d'informations du scénario vers les clients P2P | Utiliser `filter_map_entry_for_player` aussi en simple : `map_workspace.gd:235-245` |
| 10 | **Aucune garde de sauvegarde** | Quitter l'éditeur peut perdre des heures de travail (aucun prompt, pas d'autosave) | `map_viewer.gd:18` (Bouton Quitter) + politique de sauvegarde du document (`map_edit_document.gd:1675-1681`) |

Mentions hors top 10 mais réelles : import de décors absent de la biblio simple
(`simple_library_panel.gd`), défauts de création de carte (tout `floor`/`grass`), marqueurs PNJ
mono-sprite, case « mur » sans rendu, mode nuit absent.

---

## 5. État graphique actuel vs cible RPG Maker / Pokémon DS

### 5.1 Ce qui est réellement rendu au snapshot (fallback historique)

![Rendu brut du moteur 2D simple](screenshots/carte_2d_avant_render.png)
*`carte_2d_avant_render.png` — rendu `InteractiveMap` (960×600), carte Brumeval, mode historique.*

- **Sols** : une couleur de `game/data/tiles.json` + un PNG peint étiré **par case**
  (`interactive_map.gd:911-918`). Textures sources de 392 à 512 px (`herbe.png` 512×398,
  `dalles_pierre.png` 392×394, `eau_mare.png` 395×403, `sentier_boueux.png` 446×436) :
  rendu « photo/peinture » redimensionné, pas du pixel art.
- **Conséquences visibles** (captures `carte_2d_avant_render.png`,
  `carte_2d_avant_village_village.png`, `simple_brumeval_session_2d.png`) : motif répété et
  **coutures de grille** à chaque case, eau en bulles répétées, route en pointillés répétés,
  bords de terrain nets (pas d'autotile), pas de variation par case.
- **Décors** : découpes peintes IA (`game/data/props/...`, 11 bâtiments, 8 végétations, etc.)
  posées par-dessus le fond, **sans tri Y** en historique (`interactive_map.gd:274-322`) :
  un arbre au premier plan passe derrière un personnage.
- **Personnages/tokens** : découpes peintes hautes (ex. `paysan_valbois.png` 161×470,
  `garde_valbois.png` 292×463) ou pastilles colorées. **Aucune animation**, **aucune
  direction**, pas de marche. Tous les PNJ « npc » utilisent le même sprite
  (`map_data.gd:324-340`).
- **UI/texte** : police système, panneaux « dark fantasy » ; pas de police pixel ni de cadre
  type RPG Maker.
- **À noter** : les captures de référence de la session (`simple_brumeval_session_2d.png`,
  `carte_2d_avant_session.png`) montrent le **même** rendu peint — l'objectif pixel n'est pas
  encore visible à l'écran.

### 5.2 Ce qui existe déjà côté moteur pour la cible (intégration en cours pendant l'audit)

Trois chargeurs/peintres conformes au contrat `docs/CARTE_2D_CONTRAT_ATLAS.md` ont été ajoutés
pendant l'audit et sont **câblés** dans `InteractiveMap` :

- `game/scripts/maps/simple/simple_tileset.gd` — manifeste `tileset_simple.json`, masque 8
  bits, 47 variantes blob, `maskToVariant`, priorité de surcouche, décors par hash déterministe,
  animation eau 6 im/s, filtre **nearest** (activé via `interactive_map.gd:346-349`).
- `game/scripts/maps/simple/simple_characters.gd` — feuille 16×32, 4 directions × 3 frames,
  correspondance rôle/label, animation marche 8 im/s, ancre centre-bas.
- `game/scripts/maps/simple/simple_props.gd` — planche de décors pixel, ancrage bas-centre,
  ombre de contact, substitution tolérante des PNG peints.
- Rendu : passes fond opaque → surcouches par priorité → décors semés →
  **tri Y des acteurs** (`interactive_map.gd:455-493`, `:583-644`), animation ~8 im/s
  (`:440-447`).

**Preuves livrées** : `screenshots/carte_2d_characters_preview.png` (9 personnages chibi
16×32, 4 dir × 3 frames, outlines, palette cohérente), `screenshots/carte_2d_characters_walk.png`
et, livrés pendant la rédaction, `screenshots/carte_2d_props_preview.png` / `simple_props.png`.
Une carte vitrine `demo-village-simple` (36×24 : rivière, pont, place pavée, commerces, PNJ,
lieux) a aussi été ajoutée à `map_data.gd:1625` pour exercer tout le mode simple.

### 5.3 Ce qui manque encore pour atteindre la cible

| Élément cible | État au snapshot | Preuve |
|---|---|---|
| Atlas de terrains 16 px + manifeste | **Absent** (`game/assets/tiles/simple/simple_tileset.png` et `game/data/tileset_simple.json` inexistants) | listing assets 21:18 |
| Planche de décors pixel + manifeste | **Livrée pendant la rédaction** (`simple_props.png` + `props_simple.json`, 21:19) — rendu inactif car le gate reste l'atlas terrains | `screenshots/carte_2d_props_preview.png` |
| Autotile/bords doux, eau animée, décors semés, tri Y | **Écrit, inactif** (activé seulement si l'atlas existe : `interactive_map.gd:329-342`) | `simple_2d_shot_test` headless : `render_cell_size` OK, mais fallback |
| Personnages 4 dir + marche affichés en jeu | **Feuille livrée, non affichée** (gate atlas) | capture `carte_2d_characters_preview.png` vs captures de session |
| Cohérence palette moteur | **Partielle** : palette du contrat dans `tools/tileset/quest_palette.py` ; le rendu historique code des couleurs/PNG hors palette | `map_data.gd:294-322`, `tiles.json` |
| Lisibilité 3× / rendu « DS » | **Non** : grille et coutures visibles, motifs répétés, personnages peints non chibi | captures §5.1 |
| Police pixel, cadres, HUD « jeu » | **Absent** : thème UI sombre standard | `game/theme/openquest_theme.tres` |

**Verdict graphique** : la cible RPG Maker/Pokémon DS est **conceptuellement cadrée et
outillée** (contrat, générateurs, moteurs de rendu), et la feuille de personnages est
livrée ; mais **à l'écran, la carte simple reste le rendu peint historique** tant que l'atlas
de terrains et la planche de décors ne sont pas présents. Dès qu'ils le seront, le basculement
est automatique (`pixelArt` vrai par défaut) et vérifiable avec `simple_2d_shot_test` : aucune
carte existante ne casse (fallback tolérant).

**Post-scriptum (21:20, pendant la rédaction)** : la feuille de personnages
(`simple_characters.png` + manifeste) a été livrée à 21:18:30, la planche de décors
(`simple_props.png` + `props_simple.json`) à 21:19:18, et les captures vitrine ont été
régénérées à 21:19-21:20. L'**atlas de terrains reste absent à 21:20** : le rendu à l'écran
est donc toujours le fallback historique décrit en §5.1. Dès que `simple_tileset.png` +
`tileset_simple.json` arrivent, relancer `simple_2d_shot_test` (harnais déjà en place) pour
constater le passage au pixel.

---

## 6. Annexe — tests exécutés

Binaire : `C:\Users\Leo\AppData\Local\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.7.2-stable_win64_console.exe`
Racine : `D:\git\OpenQuest_jdr_2d\game`, user dir : `D:\git\OpenQuest_jdr_2d\.test_userdata`
**Date/heure** : 30/10/2026 · runs de **21:15:44 à 21:17:09** (Europe/Paris).

Commande exacte (sans `--quit`, voir note) :

```powershell
& $godot --headless --path D:\git\OpenQuest_jdr_2d\game `
    --user-data-dir D:\git\OpenQuest_jdr_2d\.test_userdata `
    --script res://scripts/tests/<nom>.gd
```

| # | Test | Résultat | Durée | Preuve / remarque |
|---|---|---|---|---|
| 1 | `map_mode_test` | **PASS** (exit 0) | 2,6 s | `map_mode_test:PASS` ; modes, overrides, playDefaults, fog seed |
| 2 | `simple_map_editor_test` | **PASS** (exit 0) | 4,8 s | `simple_map_editor_test:PASS` ; outils simple, marqueurs, undo, UI réelle |
| 3 | `map_editor_test` | **PASS** (exit 0) | 12,5 s | `map_editor_test:PASS` ; document/undo/templates/UI éditeur |
| 4 | `semantic_move_test` | **FAIL** (exit 1) | 1,1 s | `semantic_move_test:FAIL start=(-1, -1) forest=(-1, -1) tavern=(22, 18)` |
| 5 | `map_areas_test` | **PASS** (exit 0) | 4,3 s | lieux, cartes enfants, pile de lieux, navigation session |
| 6 | `quest_navigation_test` | **PASS** (exit 0) | 1,2 s | 10/10 étapes `"passed": true` |
| 7 | `session_map_input_test` | **PASS** (exit 0) | 1,2 s | `session_map_input_test:PASS` ; pose/déplacement/autorité/erase |
| 8 | `session_turn_test` | **PASS** (exit 0) | 9,9 s | `[SESSION TURN] PASS` ; `mode=simple`, `scale=37` |
| 9 | `simple_2d_shot_test` (bonus) | **PASS** (exit 0) | 33,5 s | scènes rendu/session/éditeur chargées ; captures sautées en headless ; `showcase_present_demo-village-simple` OK |

**Détail du FAIL #4** : le test construit sa partie avec `mapIds = ["demo-monde-couronne",
"demo-taverne"]` (`semantic_move_test.gd:14`). Le catalogue de cartes par défaut
(`map_data.gd:10` `DEMO_MAP_IDS`, `:1369` `_build_demo_catalog`) ne contient plus ces ids
(`game/data/maps/demo-monde-couronne.json` existe mais **n'est chargé par aucun chemin de code**).
`get_member_token_position` retourne `(-1,-1)` quand la carte est introuvable
(`game_data.gd:3371-3378`). C'est un **test obsolète**, pas une régression de l'éditeur 2D
simple ; il ne doit pas être compté comme échec fonctionnel de la carte simple, mais il
pollue `scripts/run_tests.ps1`.

**Note sur `--quit`** (important pour la CI) : la commande du brief avec `--quit` **tronque
les tests asynchrones**. Vérifié sur `simple_map_editor_test` : avec `--quit`, le process sort
0 **sans afficher `PASS`** (le `await process_frame` final n'est jamais exécuté) ; sans
`--quit`, il affiche `PASS`. Les résultats ci-dessus proviennent donc des runs **sans
`--quit`**, et les exit codes seuls ne suffisent pas : il faut vérifier la ligne `PASS`.

**Snapshot des fichiers au moment des tests** (hash SHA-256 tronqué) :

| Fichier | Hash | Remarque |
|---|---|---|
| `game/scripts/interactive_map.gd` | `F145A2161E` | rendu historique + pixel câblé (fallback) |
| `game/scripts/maps/simple/simple_tileset.gd` | `F8DCA361E2` | chargeur atlas (inactif) |
| `game/scripts/maps/simple/simple_characters.gd` | `56D7730769` | chargeur personnages (inactif) |
| `game/scripts/maps/simple/simple_props.gd` | `EA6B64C5E4` | chargeur décors pixel (inactif) |
| `game/scripts/autoload/map_data.gd` | `3F10A06709` | schéma v4 + carte vitrine |
| `game/scripts/maps/simple/simple_map_editor.gd` | `2906721E58` | inchangé pendant l'audit |

Assets au moment des tests (21:15-21:17) : `game/assets/tiles/simple/simple_characters.png` +
`game/data/characters_simple.json` **présents** ; `simple_tileset.png`, `tileset_simple.json`,
`simple_props.png`, `props_simple.json` **absents**. Depuis, la planche de décors a été livrée
(21:19:18) ; l'atlas de terrains restait absent à 21:20 (cf. post-scriptum §5.3).

**Limites de l'audit** : pas de session fenêtrée jouée manuellement (consigne), pas de test
P2P bout-en-bout à deux clients ; les constats « session » reposent sur le code + les tests
headless + `describe()` de session. Les fichiers graphiques bougeaient pendant l'audit ;
les compteurs fonctionnels portent sur le code stable listé ci-dessus.

---

## 7. Post-scriptum Lead (30/10/2026, fin de branche)

Depuis le snapshot d'audit (21:18), le rendu pixel est **actif** et les points
suivants ont été traités :

- **Atlas terrains livré** (`simple_tileset.png` + `tileset_simple.json`) et
  défaut « liserés/anneaux » corrigé → le rendu pixel est désormais celui de la
  session et de l'éditeur (voir `docs/screenshots/carte_2d_final_*.png`). Le
  fallback historique reste disponible (`pixelArt: false`, atlas absent).
- **Planche de décors pixel livrée** et intégrée : 38 décors substituent les
  découpes peintes quand le manifeste matche (`props_simple.json`).
- **Carte vitrine** `demo-village-simple` ajoutée au catalogue (rendu pixel).
- **`semantic_move_test` réparé** : le test charge désormais ses cartes de
  fixture depuis `data/maps/` au lieu de dépendre d'un catalogue obsolète
  (il PASS ; ce n'était pas une régression 2D).
- **`scripts/run_tests.ps1` corrigé** : plus de `--quit` (qui tronquait les
  tests asynchrones et produisait de faux PASS), timeout par test et détection
  des lignes `FAIL`/`SKIP`.
- **Échecs restants de la suite complète** : 7, tous pré-existants sur `main`
  (vérifié sur worktree propre) et hors carte 2D — `map_camera_test`,
  `map_props_test`, `valbois_diorama_setup`, `valbois_screenshot_test`,
  `table_poc_screenshot_test` (fenêtré), `webrtc_pooling_e2e_test`,
  `webrtc_stun_test`.

**Le top 10 fonctionnel de la §4 reste valable** : tokens dans l'éditeur,
brouillard local réellement rendu, zones/effets, notes/mesure en session,
filtre vue joueur, garde de sauvegarde. Ces manques relèvent du fonctionnel, pas
du rendu : la cible graphique RPG Maker/DS de la carte simple est atteinte au
niveau du rendu (autotile, personnages animés, décors, tri Y, ombres), les
prochaines itérations doivent porter sur ces fonctionnalités puis sur la
finition artistique (variantes, rives organiques, police/cadres pixel).

---

*Audit `audit-2d` — task-3 — document unique écrit : `docs/CARTE_2D_FONCTIONNEL.md`.
Post-scriptum ajouté par le Lead à la clôture de la branche.*

---

## 8. Post-scriptum Lead — round 2 : manques fonctionnels traités

Le round 2 a comblé les manques les plus bloquants du §4 (les tableaux du §2
restent le snapshot d'audit initial ; les lignes ci-dessous décrivent l'état
courant) :

| # top 10 §4 | Traitement round 2 | Preuve |
|---|---|---|
| 1. Impossible de poser/voir les PJ/PNJ dans l'éditeur 2D | **Fait** : outil Token (type PNJ/PJ, nom, rôle/classe, couleur, caché MJ), rendu pixel chibi dans l'éditeur et l'aperçu, sérialisation `playDefaults.tokens`, inspecteur/outliner/undo/erase/round-trip | `simple_editor_token_test` (24 checks), capture `carte_2d_final_editeur_tokens.png` |
| 3. Brouillard local jamais rendu + fog peint ignoré | **Fait** : fog active si carte monde ou locale `fogEnabled` avec état ; union `explored` + `fogRevealed` seedée depuis le document ; révélation rayon 2–3 à la pose/déplacement ; décors et lieux masqués sous brouillard | `simple_fog_test` (83 checks), capture `carte_2d_fog_session.png` |
| 4. Fog monde non révélé au glisser de token | **Fait** : `apply_map_op MOVE_TOKEN` (et `move_complex_token`) révèlent autour de la destination, avec save/sync | `simple_fog_test` |
| 5. Notes MJ invisibles en session | **Fait** : overlay `show_notes` pour le MJ uniquement (jamais côté joueur) | `simple_fog_test`, capture fog session |
| 6. Mesure absente en session | **Fait** : outil Mesure MJ **et** joueur, interaction + overlay distance cases/mètres, nettoyage au changement d'outil | `session_map_input_test` étendu, capture fog session |
| 7. Liens/templates/groupes, sélection multiple, presse-papiers | **Partiel** : liens monde→local et lieux OK ; liens génériques/templates/copie multiple restent absents | — |
| 8. Sélection multiple / rectangle / flèches / presse-papiers | **Non traité** ce round | — |
| 1 (suite). Vue joueur non filtrée | **Fait** : filtre dédié simple `gmOnly`/`hidden` + cases sous brouillard | `simple_fog_test`, `session_map_input_test` |
| 10. Aucune garde de sauvegarde | **Fait** : dialogue 3 issues sur « Retour au Hub », `has_unsaved_changes()` | `simple_editor_token_test` |

**Nouveaux outils session simple** : `Mesure`, `Voile+` (révéler), `Voile−`
(masquer) — registre session et barre d'outils.

**Reste (round suivant)** : zones/effets/déclenchement, liens génériques &
templates, sélection multiple/presse-papiers, import/export JSON, LOS réelle
par token, biblio simple (import décors), défauts de création de carte,
multijoueur par deltas, finition artistique.

**Tests concernés** (headless, sans `--quit`) : `simple_editor_token_test`,
`simple_map_editor_test`, `simple_fog_test`, `session_map_input_test`,
`simple_pixel_render_test`, `map_editor_test`, `map_mode_test`,
`map_vision_test`, `map_areas_test`, `session_turn_test`, `semantic_move_test`,
`scene_load_test` → **PASS** ; suite complète 37 tests / 7 échecs pré-existants
sur `main` (hors carte 2D).

---

## 9. Post-scriptum Lead — round 3 : zones/effets, import/export, carte monde

| Manque | Traitement round 3 | Preuve |
|---|---|---|
| Zones / effets / déclenchement (top 10 §4 #2) | **Fait** : outils Zone ronde / Zone rect / Effet dans l'éditeur 2D (label, couleur, rayon, presets feu/fumée/magie/pluie, caché MJ), rendu canvas pixel (zones au sol translucides + libellé, effets animés au-dessus avec pulsation/lueur, flash de déclenchement), pose + déclenchement en session MJ (bouton ▶ et clic sur l'effet), payload filtré pour les joueurs | `simple_zones_effects_test` (146 checks), capture `carte_2d_zones_session.png` |
| Import/export JSON de carte (§2.2) | **Fait** : boutons « Importer JSON… » / « Exporter JSON… » dans l'éditeur 2D (FileDialog, JSON indenté, upsert id existant, erreurs gérées), API testable `export_map_to_path` / `import_map_from_path` / `last_io_error` | `simple_map_io_test` (~50 checks) |
| Biblio simple sans import de décors | **Fait** : bouton « Importer un décor… » (multi-images, catégorie, taille), copie `user://map_assets/props/`, rafraîchissement + signaux ; correctif de suppression réelle des fichiers importés | `simple_map_io_test` |
| Défauts de création de carte | **Fait** : monde en `plains`, local en `grass` (rue en enquête), `fogEnabled` explicite (monde oui, local non) | `map_data.gd`, tests carte |
| Pas de démo monde pixel | **Fait** : `demo-valbois-monde` 36×24 (océan/côtes/plaines/collines/montagnes/neige/marais/désert/ville), 2 liens monde→local (Valbois, Brumeval), brouillard de monde, cadrage pixel monde 32 px ; navigation aller-retour testée | `simple_world_navigation_test` (34 checks), capture `carte_2d_final_monde.png` |

**Barre d'outils session** : la rangée s'enroule désormais (HFlowContainer) et
les marqueurs deviennent des pictogrammes en mode simple — plus de boutons
coupés, la carte garde son échelle de confort (75 %).

**Limites restantes** : liens génériques/templates/groupes, sélection
multiple/presse-papiers, LOS par token + portes, gomme de session pour
zones/effets, fog « MJ global », multijoueur par deltas, finition artistique
(marqueurs PNJ pixel, rives organiques, brume de brouillard, police/cadres).

**Tests** (headless, sans `--quit`) : `simple_zones_effects_test`,
`simple_map_io_test`, `simple_world_navigation_test`, `simple_fog_test`,
`simple_editor_token_test`, `simple_map_editor_test`,
`simple_pixel_render_test`, `session_map_input_test`, `session_turn_test`,
`scene_load_test`, `map_editor_test`, `map_mode_test`, `map_vision_test`,
`map_areas_test` → **PASS**. Suite complète : **40 tests / 7 échecs
pré-existants sur `main`** (hors carte 2D).

---

## 10. Post-scriptum Lead — round 4 : sélection, vue MJ, intérieurs, finition pixel

| Manque | Traitement round 4 | Preuve |
|---|---|---|
| Sélection multiple / rectangle / flèches / presse-papiers (§4 #8) | **Fait** : rectangle de sélection au glisser, Ctrl/Maj+clic additif, déplacement de groupe (toutes les positions suivent), flèches (pas fin / 1 case avec Maj), Ctrl+A / C / X / V / D, suppression multiple, undo ; hint dédié dans les options de l'outil Sélection | `simple_editor_selection_test` |
| Gomme de session sans zones/effets ; MJ sous brouillard | **Fait** : gomme session (jeton/marqueur/lien > effet > zone > décor/lieu), et **le MJ voit toute la carte** en session simple (le brouillard reste la vue joueur / « Vue joueur ») ; monde : exploration partagée conservée | `simple_fog_test` (103 checks), `session_map_input_test` |
| Lieux → cartes enfants sans démo intérieure | **Fait** : `demo-auberge-simple` 16×12 (murs, sol, comptoir, tables, lit, âtre, porte), reliée au lieu « Auberge du Cerf », navigation village ↔ auberge testée | `simple_area_navigation_test` |
| Répétition des décors / marqueurs peints / brouillard noir | **Fait** : 26 variantes de décors choisies par hash, 11 types de marqueurs en sprites pixel (tri Y/ombres), brume pixel 3 tons avec lisière halo/dither | `simple_pixel_visual_test` (69), captures `carte_2d_final_village.png`, `carte_2d_pixel_marqueurs.png`, `carte_2d_pixel_brume.png`, `carte_2d_vue_joueur.png` |

**Reste** : liens génériques/templates/groupes, LOS par token + portes,
multijoueur par deltas, finitions éditeur (cartes monde 48×32, undo gomme
session), marqueurs multi-cases à caler, rives d'eau organiques, police/cadres
pixel, ambiance jour/nuit.

**Tests** (headless, sans `--quit`) : `simple_editor_selection_test`,
`simple_area_navigation_test`, `simple_pixel_visual_test`, `simple_fog_test`
(103), `session_map_input_test`, `simple_pixel_render_test`, `simple_2d_shot_test`,
`simple_world_navigation_test`, `simple_zones_effects_test`, `scene_load_test` →
**PASS**. Suite complète : **43 tests / 7 échecs pré-existants sur `main`**
(hors carte 2D).

---

## 11. Post-scriptum Lead — round 5 : ligne de vue, portes, groupes, templates

| Manque | Traitement round 5 | Preuve |
|---|---|---|
| LOS / vision par token + portes (§4 #2) | **Fait** : `losEnabled` par carte → vision par token via `MapVision` (murs `walls` **et** cases de terrain `wall`), payload `visible_now` + mémoire `fogRevealed`, 3 états de rendu (brume / voile souvenir avec lisière dégradée / visible net), filtre joueur LOS-aware ; **portes** en sprite pixel avec outil MJ « Porte » (ouvrir/fermer → recompute + save/sync) ; MJ voit tout, « Vue joueur » = LOS + brouillard ; démo `demo-auberge-simple` (murs, porte, jeton de vision) | `simple_los_test` (69 checks), capture `carte_2d_los_joueur.png` |
| Groupes d'éléments | **Fait** : Ctrl+G / Ctrl+Maj+G (transaction unique, undo), clic sur un élément groupé = sélection du groupe, Ctrl/Maj+clic additif par groupe, déplacement/flèches/rectangle étendus aux groupes, reload conserve les groupes | `simple_editor_groups_templates_test` |
| Templates / blocs réutilisables | **Fait** : outil Template dans l'éditeur 2D, bibliothèque (enregistrer la sélection, liste, suppression, rotation), pose au clic avec transaction undo/redo, sélection après pose, remap des ids de groupe, alignement grille | `simple_editor_groups_templates_test` |

**Reste** : liens entre éléments (patrouilles, portes liées), multijoueur par
deltas, finitions éditeur (cartes monde 48×32, undo gomme session), marqueurs
multi-cases, rives organiques, police/cadres pixel, ambiance jour/nuit.

**Tests** (headless, sans `--quit`) : `simple_los_test`, `simple_fog_test`
(103), `simple_editor_groups_templates_test`, `simple_editor_selection_test`,
`session_map_input_test`, `map_vision_test`, `simple_pixel_render_test`,
`simple_pixel_visual_test`, `simple_zones_effects_test`, `session_turn_test`,
`scene_load_test` → **PASS**. Suite complète : **45 tests / 7 échecs
pré-existants sur `main`** (hors carte 2D).

---

## 12. Post-scriptum Lead — round 6 : liens, deltas réseau, ambiance

| Manque | Traitement round 6 | Preuve |
|---|---|---|
| Liens entre éléments (§4 #7) | **Fait** : outil Lier en 2 clics sur carte locale (source → cible), **overlay d'arêtes** orientées (flèches, surbrillance, suit pan/zoom, masquable), boutons « Délier » sortants/entrants dans l'inspecteur, persistance/round-trip ; comportement carte monde → `locationLinks` conservé | `simple_editor_links_test` (~50 checks) |
| Multijoueur par deltas | **Fait côté code** : pose, gomme, brouillard, porte, déclenchement d'effet et déplacement en session simple passent par `submit_map_op`/`apply_map_op` (le MJ valide et rediffuse l'opération seule, plus l'état complet), persistance côté client ; `apply_map_op` couvre la pose/gomme simple (zones/effets, gmOnly, couleur) et le fog monde+local | `simple_map_ops_test` (~35 checks), `session_map_input_test` |
| Ambiance / rives / marqueurs | **Fait** : atmosphère (teinte+vignettage), nuit (assombrissement + halos par source), rives organiques procédurales (écume/cailloux/roseaux), marqueurs de bâtiments plafonnés à 2 cases | `simple_ambience_test` (47 checks), captures `carte_2d_nuit.png`, `carte_2d_rives.png` |

**Reste (finitions)** : test multijoueur 2 PC réel, undo de la gomme de session,
cartes monde 48×32 par défaut, import d'un id de démo non persistant, marche
animée en déplacement, police/cadres pixel de l'UI globale.

**Tests** (headless, sans `--quit`) : `simple_editor_links_test`,
`simple_map_ops_test`, `simple_ambience_test`, `simple_los_test`,
`simple_fog_test` (103), `simple_pixel_render_test`, `simple_pixel_visual_test`,
`simple_zones_effects_test`, `session_map_input_test`, `session_turn_test`,
`map_vision_test`, `scene_load_test` → **PASS**. Suite complète : **48 tests /
7 échecs pré-existants sur `main`** (hors carte 2D).

---

## 13. Post-scriptum Lead — round 7 : fonds de carte générés par IA + zones interactives

Nouvelle brique produit : une carte **simple** peut afficher une **illustration
générée par l'IA du MJ** (importée, l'application n'appelle aucune API) à la place
des tuiles, avec des **lieux cliquables** portant une **interaction simple**.
Guide complet : [CARTE_2D_FONDS_IA.md](./CARTE_2D_FONDS_IA.md).

| Brique | Traitement round 7 | Preuve |
|---|---|---|
| Fond de carte IA (mode simple) | **Fait** : `groundMode: "illustrated"` + `backgroundImage` + `cellPixels`/`grid.size` + `showGrid` ; rendu du fond plein cadre (filtrage linéaire) avant brume/décors/lieux/tokens ; cache texture chemin+mtime ; repli tuiles si image absente ; `MapData.set_simple_background` ne force plus le mode complexe | `simple_illustrated_map_test` (139 checks), capture `carte_2d_ia_render.png` |
| Import + aide au prompt | **Fait** : section Réglages « 🖼 Fond de carte (IA) » (importer/retirer, pixels par case, afficher la grille), dialogue « 💡 Comment générer un fond ? » (prompt pré-rempli copiable, recommandations résolution/vue sans texte ni grille) | `simple_editor_illustrated_test`, capture `carte_2d_ia_editeur.png` |
| Zones : formes | **Fait** : outil Lieu avec formes « ▭ Rectangle » / « ⭕ Cercle » / « ⬡ Polygone » (clics successifs, double-clic/Entrée ferme, Échap annule, aperçu overlay) ; hit-test `MapData.get_area_at` polygone (ray casting), dessin rect/cercle/polygone, badges 💬/✨ | `simple_illustrated_map_test`, `simple_editor_illustrated_test`, capture `carte_2d_ia_zones.png` |
| Interactions simples | **Fait** : section « Interaction » de l'inspecteur = Aucune / 💬 Message (texte + orateur) / ✨ Effet simple (révéler le brouillard + rayon, lancer un dé + formule, afficher un objet + nom/description/image) ; stockage à clés plates ; session : clic lieu → journal/bulle, dé via autorité hôte, fiche objet `MapObjectCard` (z-index au-dessus du HUD), brouillard révélé côté hôte + opération synchronisée | `simple_area_interactions_test` (68 checks), captures `carte_2d_ia_session.png`, `carte_2d_ia_objet.png`, `carte_2d_ia_editeur_inspecteur.png` |
| Hub + démo | **Fait** : bouton Hub « 🖼 Carte illustrée (fond IA) » (création + ouverture directe sur la section Fond) ; démo `demo-valbois-illustre` (29×16) avec 8 lieux interactifs | `carte_2d_ia_*.png` |

**Limites v1** : messages/fiches d'objet locaux au client qui clique (pas de
diffusion réseau), révélation de brouillard réservée hôte/solo, pas de conditions
ni de délais, pas de polygone pixel-perfect (image étirée sur la grille).

**Tests** (headless) : `simple_illustrated_map_test` (139), `simple_editor_illustrated_test`,
`simple_area_interactions_test` (68), `simple_ia_shot_test`, `simple_pixel_render_test` (72),
`simple_fog_test` (103), `simple_zones_effects_test` (146), `simple_los_test` (69),
`simple_map_editor_test`, `map_editor_test`, `map_areas_test`, `map_mode_test`,
`session_map_input_test`, `scene_load_test` → **PASS**. Suite complète : **52 tests /
6 échecs pré-existants** (`map_camera_test`, `map_props_test`, captures
`table_poc_screenshot_test`/`valbois_screenshot_test`, `webrtc_*`), hors carte 2D.

---

## 14. Post-scriptum Lead — round 9 : refonte visuelle de l'interface 2D (« Atelier »)

Refonte UI/UX complète de l'éditeur 2D et du panneau carte de session ; guide et
captures : [UI_2D_CHARTE.md](./UI_2D_CHARTE.md). Aucun changement fonctionnel :
toutes les APIs, noms de nœuds, raccourcis et libellés vérifiés par les tests sont
conservés.

| Axe | Livré | Preuve |
|---|---|---|
| Socle design | polices OFL Alegreya Sans + Cinzel (thème `default_font`), **113 icônes Lucide** (ISC) blanches recolorées par le thème, 14 nouvelles variations (`CardPanel`, `StagePanel`, `IconButton`, `RailButton`, `SegmentedButton`, `PillPanel`, `ParchmentPanel`, `KbdLabel`, `EyebrowLabel`, `FieldLabel`, `StatusBar`, `Chip`, `HeaderMedium`, tooltips) + polish boutons/inputs/onglets/dialogues scrollbars ; helper `UiStyle2D` (icônes, cartes, sections, pills, dialogues, mappings) | `ui_2d_foundation_test` (424 checks), `scene_load_test` |
| Chrome éditeur | header 60 px (retour, fil d'Ariane, titre Cinzel éditable, `%LblDirty` animé, segmented Simple/Complexe, Aperçu, Import/Export icônes, Enregistrer accent) ; rail en 2 zones (outils scrollables + Options/Aimantation épinglées, outil actif toujours visible) ; stage `StagePanel` avec pill méta inset 8 px, bande basse hint/zoom hors canvas, panneaux de grille/aperçu ; barre de statut (message + échelle + mode) ; menu Échap restylé (sections, raccourcis Kbd) ; dialogues stylés | `ui_2d_editor_test`, captures `ui_2d_editor.png`, `ui_2d_preview.png`, `ui_2d_editor_1024.png` |
| Dock droit | Inspecteur en cartes de sections + empty state + raccourcis ; Calques en cartes de calques avec icônes d'état ; Historique timeline + liste de raccourcis ; Carte/Réglages en cartes (« Fond de carte (IA) » avec vignette 56 px, pastille, prompt IA scrollable centré) ; Biblio en tuiles colorées + vignettes de décors ; en-têtes internes, onglets en icônes seules + infobulles | `ui_2d_panels_test` (128 checks), captures `ui_2d_editor_{calques,biblio,historique,fond}.png` |
| Session carte | entête de panneau + pastilles d'état (Illustré / Vue joueur / Terminée), onglets de cartes en pilules, toolbar regroupée (segments, icônes Lucide, textes historiques conservés), stage `StagePanel` + pills info/zoom, fiche objet parchemin 860×600 centrée, bulles parchemin/or, cartes de groupe compactes (2 visibles, scroll) | `ui_2d_session_test` (114 checks), captures `ui_2d_session*.png`, `ui_2d_objet.png` |
| Canvas | badges de lieux en icônes Lucide (message-square / package / dice-5 / cloud / zap) avec cache et repli | `simple_illustrated_map_test` (159 checks) |
| Responsive | sous 1180 px, rail auto en icônes (64 px), canvas ≈ 57 % à 1024×700, titres ellipsés + infobulles, label MODE masqué, pills tronquées proprement | `ui_2d_editor_test`, `ui_2d_editor_1024.png`, `ui_2d_prompt_1024.png` |
| Non-régression | thème global appliqué à tout le jeu (menu/hub) ; variations existantes conservées ; tests 2D/session/3D inchangés | captures `ui_2d_regression_{menu,hub}.png`, suite complète |
