# OpenQuest JDR

Client **Godot 4.7** + serveur **Node.js** (pooling WebSocket / matchmaking P2P).

Création de personnages, scénarios et cartes, puis session solo ou à plusieurs (MJ humain ou MJ IA). Persistance locale Godot (`user://`).

| Composant | Statut | Lancement (Windows) |
|-----------|--------|---------------------|
| **Client Godot** | Jouable (démos Valbois + Crypte, carte 2D pixel) | `.\scripts\play-godot.ps1` |
| **Serveur Node (pooling)** | Opérationnel (LAN) | `.\scripts\dev-server.sh` ou `cd server && npm run dev` |

> **État des lieux** : section [TODO](#todo--état-des-lieux) ci-dessous (source de vérité). Audits détaillés dans `docs/`.
>
> **Branche `feat/carte-2d-fonds-ia`** (depuis `feat/carte-2d-simple`) : **fonds de carte générés par IA + zones interactives** sur la carte 2D simple — voir [docs/CARTE_2D_FONDS_IA.md](docs/CARTE_2D_FONDS_IA.md). La branche `feat/carte-2d-simple` porte la refonte pixel-art (cible RPG Maker / Pokémon DS) — voir [docs/AUDIT_CARTE_2D_SIMPLE.md](docs/AUDIT_CARTE_2D_SIMPLE.md). Le chantier carte 2.5D reste sur `feat/carte-2.5d-editeur`.

---

## Ce qui marche aujourd’hui

- **Menus / hub / setup / session** — parcours solo et MJ humain
- **Cartes dual-mode** — simple (tuiles) + complexe 3D (`ComplexMapEngine3D`)
  - **Simple 2D pixel-art** (cible RPG Maker / Pokémon DS) : atlas 16 px autotilé
    (47 variantes, transitions douces, eau animée), personnages chibi 4 directions
    animés, 38 décors pixel substitués aux découpes peintes, tri Y + ombres,
    décors de sol semés — voir [docs/AUDIT_CARTE_2D_SIMPLE.md](docs/AUDIT_CARTE_2D_SIMPLE.md).
    Repli automatique sur l'ancien rendu peint si les assets manquent (`pixelArt: false` par carte).
  - **Fond de carte IA + zones interactives** : le MJ importe une image générée par son IA (PNG/JPG)
    à la place des tuiles, règle pixels/case et grille, trace des zones (rectangle, cercle, polygone)
    avec interaction simple (message, révéler le brouillard, lancer un dé, afficher un objet) —
    voir [docs/CARTE_2D_FONDS_IA.md](docs/CARTE_2D_FONDS_IA.md).
  - **Interface 2D « Atelier »** : refonte visuelle de l'éditeur 2D et du panneau carte de session —
    polices embarquées (Alegreya Sans + Cinzel), 113 icônes Lucide, thème enrichi (cartes, rails,
    boutons, onglets, tooltips), header/rail/stage/statut hiérarchisés, inspecteur en cartes de
    sections, biblio en vignettes, responsive 1024 px, fiche objet parchemin — voir
    [docs/UI_2D_CHARTE.md](docs/UI_2D_CHARTE.md).
  - Style **diorama** (défaut complexe) : fond illustré, tokens découpes, navigation lieux
  - Style **VTT** : battlemap tactique (murs, ombres, tokens cylindriques)
- **Valbois** — cartes illustrées HD (`valbois_village.png`, `place_du_marche.png`), zoom lieu → Place du Marché, personnage **Kael** (voleur + portrait)
- **HUD joueur immersif** — carte plein écran + overlay (`PlayerSessionHud`) ; vue MJ = panneau de session classique
- **Éditeur battlemap 3D** — Hub → Cartes → carte complexe → Modifier
- **Scénarios non linéaires** — graphe de scènes, navigation MJ
- **Serveur pooling** — salons + signalisation ; jeu P2P ENet en LAN (pas Internet)

---

## Démos

| Id | Titre | Carte |
|----|-------|-------|
| `demo-valbois` | Retour à Valbois | Complexe / diorama — village + Place du Marché, token Kael |
| `demo-crypte` | La Crypte Oubliée | Simple / pixel-art — Brumeval |
| `demo-village-simple` | Valbois — Bourg (2D simple) | **Carte vitrine** simple 36×24 : rivière, pont, place pavée, commerces, PNJ, lieux |
| `demo-valbois-monde` | Valbois — Carte du monde (2D simple) | **Monde** simple 36×24 : biomes autotilés, liens monde → bourg/Brumeval, brouillard de monde |
| `demo-auberge-simple` | Valbois — Auberge du Cerf (intérieur 2D) | **Intérieur** simple 16×12 relié au lieu « Auberge du Cerf » (murs, sol, mobilier, PNJ) |
| `demo-valbois-illustre` | Valbois — carte illustrée (fond IA) | **Fond IA** `valbois_table_map.png` 29×16 + lieux interactifs (messages, dé, objet, navigation) |

Raccourcis de lancement :

```powershell
.\scripts\play-godot.ps1                                              # menu, profil MJ
.\scripts\play-godot-player.ps1                                       # 2e instance, profil joueur
.\scripts\play-godot-mj-demo.ps1                                      # boot session MJ
.\scripts\play-godot.ps1 res://scenes/debug/valbois_demo_boot.tscn    # Valbois direct
.\scripts\play-godot.ps1 res://scenes/debug/valbois_player_demo_boot.tscn  # Valbois HUD joueur
```

---

## Structure

```
OpenQuest_jdr/
├── game/                 # Client Godot 4.7 (Forward+)
│   ├── assets/maps/      # Illustrations Valbois HD
│   ├── assets/tiles/simple/ # Atlas pixel-art 2D (terrains, personnages, décors) — généré
│   ├── assets/portraits/ # Portrait Kael
│   ├── data/scenarios/   # JSON scénarios (catalogue filtré à 2 scénarios)
│   ├── data/tileset_simple.json / characters_simple.json / props_simple.json # manifestes 2D pixel
│   ├── scenes/           # Menus, hub, session, boots debug
│   └── scripts/          # Autoloads, maps 3D, rendu 2D simple, UI, tests headless
├── server/               # Pooling WebSocket (TypeScript)
├── data/                 # Jeu de données partagé (scénarios historiques, bots, tiles)
├── docs/                 # Audits, architecture, cartes, multijoueur
├── tools/tileset/        # Générateurs Python des assets pixel-art + palette (idempotents)
└── scripts/              # play-godot*.ps1 / .sh, setup, captures
```

---

## Démarrage

### Prérequis

| Outil | Version |
|-------|---------|
| Godot | **4.7.x** (pas .NET) — `project.godot` → `config/features` = `4.7` |
| Node.js | ≥ 20 (serveur / MCP) |

### Client (Windows)

```powershell
cd D:\git\OpenQuest_jdr
.\scripts\play-godot.ps1
```

Le script cherche Godot (PATH / WinGet / Downloads) et utilise le profil utilisateur **`OpenQuest_MJ`** (`%APPDATA%\Godot\app_userdata\OpenQuest_MJ`).

Linux / Flatpak : `./scripts/play-godot.sh`  
Ou ouvrir `game/` dans l’éditeur Godot → F5 (`scenes/main_menu.tscn`).

### Serveur (multijoueur LAN)

```bash
./scripts/dev-server.sh
# ou : cd server && cp -n .env.example .env && npm install && npm run dev
```

Écoute `ws://0.0.0.0:8080`. Salon depuis le menu → **Salon multijoueur (P2P)**.

### Tests headless

```bash
# Runner complet (sans --quit : les tests async appellent quit() eux-mêmes)
$env:GODOT_BIN = "C:\...\Godot_v4.7.2-stable_win64_console.exe"
./scripts/run_tests.ps1

# Runs ciblés
godot --headless --path game -s res://scripts/tests/simple_pixel_render_test.gd
godot --headless --path game -s res://scripts/tests/map_mode_test.gd
godot --headless --path game -s res://scripts/tests/quest_navigation_test.gd
```

Suites utiles : `simple_*` (carte 2D pixel et carte illustrée), `ui_2d_*` (refonte interface 2D), `map_*`, `quest_navigation_test`, `scenario_editor_test`, `valbois_*`.

### Captures carte 2D (avant/après)

```powershell
# SANS --headless : produit docs/screenshots/<prefix>_{render,village,session,editeur}.png
godot --path game --user-data-dir .test_userdata `
  --script res://scripts/tests/simple_2d_shot_test.gd -- --prefix=carte_2d_final

# Captures carte illustrée (fond IA + zones interactives)
godot --path game --user-data-dir .test_userdata `
  --script res://scripts/tests/simple_ia_shot_test.gd

# Captures de la refonte UI 2D (éditeur, panneaux, prompt IA, session, 1024 px)
godot --path game --user-data-dir .test_userdata `
  --script res://scripts/tests/ui_2d_shot_test.gd
```

Échecs connus de la suite (pré-existants, hors carte 2D) : `map_camera_test`,
`map_props_test`, `valbois_diorama_setup`, `valbois_screenshot_test`,
`webrtc_pooling_e2e_test`, `webrtc_stun_test`, `table_poc_screenshot_test`
(hang en headless, test 3D prévu fenêtré).

---

## Architecture (bref)

```
Client Godot 4.7                    Serveur Node (pooling)
├── GameData / MapData (user://)    ├── Salons + codes
├── Session MJ | HUD joueur         └── Signalisation P2P
├── ComplexMapEngine3D / Simple
└── ENet (hôte = MJ)  ◄──────────►  clients (LAN)
```

Détails : [docs/STACK.md](docs/STACK.md), [docs/MULTIPLAYER.md](docs/MULTIPLAYER.md), [docs/INTERACTIVE_MAPS.md](docs/INTERACTIVE_MAPS.md).  
Note : `STACK.md` décrit encore en partie l’ancien modèle « serveur autoritaire » ; le runtime actuel est **P2P + pooling** (voir `MULTIPLAYER.md`).

---

## TODO / état des lieux

Priorisé. Le README reste la source de vérité ; les audits détaillent le « pourquoi ».

### Fait

- [x] Client Godot — menus, hub, persos, setup, session MJ / joueur
- [x] Catalogue réduit à **2 scénarios de démo** (`demo-valbois`, `demo-crypte`) + carte vitrine `demo-village-simple`
- [x] Moteur carte complexe 3D + style diorama / VTT
- [x] **Carte 2D simple pixel-art** — atlas 16 px autotilé, personnages chibi 4 dir. animés, 38 décors pixel, tri Y + ombres, carte vitrine (voir [AUDIT_CARTE_2D_SIMPLE](docs/AUDIT_CARTE_2D_SIMPLE.md) et [CARTE_2D_FONCTIONNEL](docs/CARTE_2D_FONCTIONNEL.md))
- [x] **Carte 2D simple — fonctionnel session/éditeur** : outil Token PJ/PNJ, brouillard local explorable, filtre vue joueur (gmOnly), notes MJ, outil Mesure, outils Voile ±, garde de sauvegarde
- [x] **Carte 2D simple — zones & effets** : outils éditeur (zone ronde/rect, effet feu/fumée/magie/pluie), rendu pixel animé, pose + déclenchement en session MJ
- [x] **Carte 2D simple — contenu & échanges** : import/export JSON de carte, import de décors dans la biblio simple, carte monde démo `demo-valbois-monde` (navigation monde ↔ local, brouillard de monde)
- [x] **Carte 2D simple — finition pixel & édition** : 26 variantes de décors, 11 marqueurs en sprites pixel, brume de brouillard avec lisière, sélection multiple / rectangle / déplacement de groupe / flèches / presse-papiers, gomme zones/effets en session, vue MJ sans brouillard, intérieur démo `demo-auberge-simple`
- [x] **Carte 2D simple — ligne de vue & blocs réutilisables** : LOS par token (murs + tuiles `wall`), 3 états brume/souvenir/visible, portes pixel ouvrables, groupes d'éléments (Ctrl+G) et templates (enregistrer/reposer une sélection)
- [x] **Carte 2D simple — liens, ambiance, réseau** : liens orientés entre éléments + overlay d'arêtes, ambiance jour/nuit (halos), rives d'eau organiques, marqueurs de bâtiments discrets, interactions de session en **deltas réseau** (opérations de carte) au lieu d'états complets
- [x] **Carte 2D simple — fonds IA & zones interactives** : import d'un fond généré par l'IA du MJ (PNG/JPG) à la place des tuiles, pixels/case + grille, zones rectangle/cercle/polygone, interactions simples (message, révéler le brouillard, lancer un dé, afficher un objet), aide au prompt, démo `demo-valbois-illustre` — voir [docs/CARTE_2D_FONDS_IA.md](docs/CARTE_2D_FONDS_IA.md)
- [x] **Interface 2D « Atelier »** — refonte visuelle éditeur 2D + panneau carte session : polices Alegreya Sans/Cinzel, 113 icônes Lucide, thème enrichi, header/rail/stage/statut, inspecteur en cartes, biblio en vignettes, responsive 1024, fiche objet parchemin — voir [docs/UI_2D_CHARTE.md](docs/UI_2D_CHARTE.md)
- [ ] **Carte 2D simple — finitions** : test multijoueur 2 PC réel, undo de la gomme de session, cartes monde 48×32 par défaut, animation de marche en déplacement, police/cadres pixel de l'UI
- [x] Éditeur battlemap 3D (outils, calques, undo, templates)
- [x] Cartes Valbois illustrées + navigation village → Place du Marché
- [x] Portrait / fiche Kael + boot démo Valbois
- [x] HUD joueur immersif (`player_session_hud.gd`)
- [x] Navigation narrative non linéaire (graphe + tests)
- [x] Serveur pooling + docs multijoueur LAN
- [x] Suite de tests cartes (dont `map_camera_test`) — voir aussi [docs/AUDIT_CARTES.md](docs/AUDIT_CARTES.md)

### En cours / WIP récent

- [ ] **Qualité cartes Valbois HD** — fond parfois soft / cache `user://map_assets` + import Godot (`*.import`, compression 3D) ; recharger les PNG `res://assets/maps/` proprement
- [ ] **Clarté UI / bugs visuels** — audit dédié : [docs/AUDIT_UI_CLARTE.md](docs/AUDIT_UI_CLARTE.md) *(disponible — base de travail pour AslanUsko)* ; s’appuyer aussi sur [docs/UI_UX.md](docs/UI_UX.md)
- [ ] **HUD joueur vs session MJ** — divergences de layout, marges carte sous le HUD, messages d’échelle / tooltips lieux
- [ ] **Token Kael** — échelle découpe (`scale` village / place), un seul token (dédoublonnage party ↔ `playDefaults` encore fragile)
- [ ] Correctifs caméra perspective / VTT orthographique restants ([AUDIT_CARTES](docs/AUDIT_CARTES.md) P1 — partie déjà traitée dans le moteur)

### À faire (priorité)

1. **Carte 2D simple** — finitions : test multijoueur 2 PC réel, animation de marche en déplacement, polish UI (police/cadres pixel) ; le cœur « tout faire » et la cible graphique RPG Maker/DS sont livrés
2. **Stabiliser le rendu Valbois** (qualité PNG, pas de cache périmé, cadrage village entier hors HUD)
3. **Passer l’audit clarté UI** et corriger les bugs bloquants listés dedans
4. **Calibrer Kael** — taille lisible, un token, portrait net en diorama
5. **Navigation joueur** — clic lieu en lecture seule / messages d’échelle (P2 audit cartes)
6. **Multijoueur** — test bout-en-bout 2 PC ; sync deltas carte / fog filtré joueur encore incomplet
7. **Tests & captures** — valider Valbois via `valbois_screenshot_test` / `valbois_player_hud_test` ; échecs pré-existants listés en §Tests
8. LOS / occlusion fog par vision token + portes
9. Import UVTT / bibliothèque de décors livrée avec assets
10. WebRTC (hors LAN) / sauvegardes cloud — plus tard

---

## Documentation

| Fichier | Contenu |
|---------|---------|
| [docs/AUDIT_CARTE_2D_SIMPLE.md](docs/AUDIT_CARTE_2D_SIMPLE.md) | **Carte 2D simple** — état des lieux, cible RPG Maker/DS, résultats, reste à faire |
| [docs/CARTE_2D_FONCTIONNEL.md](docs/CARTE_2D_FONCTIONNEL.md) | Audit fonctionnel vérifié du mode simple (76 fonctions, top manques) |
| [docs/CARTE_2D_CONTRAT_ATLAS.md](docs/CARTE_2D_CONTRAT_ATLAS.md) | Contrat technique assets pixel-art ↔ moteur (atlas, sprites, décors) |
| [docs/CARTE_2D_FONDS_IA.md](docs/CARTE_2D_FONDS_IA.md) | **Carte 2D illustrée** — fonds générés par IA, zones interactives, prompts, schéma, tests |
| [docs/UI_2D_CHARTE.md](docs/UI_2D_CHARTE.md) | **Interface 2D « Atelier »** — charte design, jetons, icônes/polices, maquettes, état livré |
| [docs/AUDIT_CARTES.md](docs/AUDIT_CARTES.md) | Audit moteur diorama / caméra / P1–P3 |
| [docs/AUDIT_UI_CLARTE.md](docs/AUDIT_UI_CLARTE.md) | Audit clarté UI *(disponible)* |
| [docs/MAP_DIORAMA_PLAN.md](docs/MAP_DIORAMA_PLAN.md) | Plan diorama 2.5D (appliqué) |
| [docs/INTERACTIVE_MAPS.md](docs/INTERACTIVE_MAPS.md) | Dual-mode simple / complexe |
| [docs/MAP_EDITOR.md](docs/MAP_EDITOR.md) | Éditeur battlemap 3D |
| [docs/QUEST_NAVIGATION.md](docs/QUEST_NAVIGATION.md) | Scénarios non linéaires |
| [docs/MULTIPLAYER.md](docs/MULTIPLAYER.md) | P2P + pooling, limites LAN |
| [docs/UI_UX.md](docs/UI_UX.md) | Parcours et conventions UI |
| [docs/COLLABORATION.md](docs/COLLABORATION.md) | Git à deux |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Contribution |

---

## Contributeurs

| Qui | GitHub | Rôle |
|-----|--------|------|
| **Poisson** | [@Poisson48](https://github.com/Poisson48) | Godot, serveur Node, infra |
| **AslanUsko** | [@AslanUsko](https://github.com/AslanUsko) | UI Godot, règles JDR, design, cartes |

```bash
git checkout -b game/ma-fonctionnalite   # ou server/..., docs/...
# … puis PR vers main
```

---

## Licence

À définir.
