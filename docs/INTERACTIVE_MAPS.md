# Cartes interactives OpenQuest — Architecture dual-mode

> Implémenté : septembre 2026 · Branche `gestion-mj`  
> Complète [INTERACTIVE_MAPS_STRATEGY.md](./INTERACTIVE_MAPS_STRATEGY.md)  
> Côté création, voir [MAP_EDITOR.md](./MAP_EDITOR.md) (outils, undo/redo, calques, templates)

---

## 1. Vue d'ensemble

OpenQuest propose **deux modes de carte** coexistent sans régression :

| Mode | Classe | Usage |
|------|--------|-------|
| **Simple** (`simple`) | `SimpleMapRenderer` → `InteractiveMap` | Cartes pixel/tuiles, monde, enquête, Naheulbeuk-style |
| **Complexe** (`complex`) | `ComplexMapEngine3D` | Battlemap : **diorama 2.5D** (défaut) ou **VTT 3D** tactique |

Le MJ choisit le mode **par carte** via le sélecteur session (persisté dans `active_game.mapModeOverrides`).

### Styles de rendu (cartes complexes)

| `renderStyle` | Défaut | Rendu |
|---------------|--------|--------|
| `diorama` | **oui** | Fond peint + découpes 2D dressées, caméra perspective ~52°, parallaxe, profondeur atmosphérique. Pas d'ombres portées ; murs invisibles (LOS seulement) ; grille masquée ; tokens en découpes. |
| `vtt` | non | Battlemap tactique : murs volumétriques, ombres, éclairage directionnel, tokens cylindriques. |

Navigation multi-échelles : cliquer un **lieu** (`areas`) avec `targetMapId` appelle `enter_area` ; le fil d'Ariane session propose **← Remonter** (`exit_area`).

---

## 2. Architecture moteur (mode complexe)

Vue d'une **scène Godot 3D** : en **diorama**, surtout pour disposer des images
(fond + découpes) avec parallaxe ; en **VTT**, pour une battlemap tactique
(murs, ombres, tokens cylindriques).

```
MapPanel (UI session)
├── SimpleMapRenderer     ← mode simple 2D (inchangé)
└── ComplexMapEngine3D    ← SubViewportContainer
        └── SubViewport (3D)
              ├── WorldEnvironment + Atmosphere / Vignette
              ├── DirectionalLight3D (VTT) / lumières douces (diorama)
              ├── Camera3D (perspective inclinée diorama, ou ortho/iso VTT)
              └── Scene (Node3D)
                    ├── MapGround3D         ← fond peint / tuiles
                    ├── MapProps3D          ← découpes dressées (ALPHA_DEPTH_PRE_PASS)
                    ├── Elevations          ← VTT seulement
                    ├── MapWalls3D          ← volumes VTT / collision LOS diorama
                    ├── MapZone3D / MapFog3D / MapLights3D
                    └── MapToken3D          ← découpe diorama ou cylindre VTT
```

### Tokens (`MapToken3D`)

- **Diorama** : découpe dressée + ombre elliptique peinte + anneau au sol
- **VTT** : CylinderMesh + portrait, ombres portées
- Drag par **raycast** sur le plan du sol (Y=0)

### Effets 3D (`MapEffect3D`)

- **GPUParticles3D** (feu, fumée, magie, pluie) via `MapEffectPresets.create_particles_3d()`
- **OmniLight3D** sur feu/magie (éclairage volumétrique simulé)

### Caméra & navigation

- **Orthographique** par défaut (`perspective: topdown`) — zoom = `Camera3D.size`
- `isometric` : rotation Y 45° + angle 58°
- `perspective` : caméra perspective FOV 38° (battlemaps pré-rendered)
- Pan = déplacement Camera3D sur XZ, molette = zoom ortho / dolly
- Inertie légère au relâchement

### Extensibilité

- **Effets** : presets JSON dans `MapEffectPresets` (`fire`, `smoke`, `magic`, `rain`) — ajouter une entrée + factory.
- **Zones** : `{ shape, x, y, radius, label, color }` dans `mapPlayState.zones`.
- **Triggers** : `effect.triggered` bool + bouton « ▶ Déclencher » (stub timeline future).
- **Plugins futurs** : brancher sur `EffectsLayer` / `ZonesLayer` sans toucher `SimpleMapRenderer`.

---

## 3. Schéma données

### Carte (`maps.json`)

```json
{
  "schemaVersion": 2,
  "renderMode": "simple | complex",
  "backgroundImage": "user://map_assets/map-xxx.png",
  "groundMode": "tiles | illustrated",
  "cellPixels": 70,
  "showGrid": false,
  "fogEnabled": true,
  "perspective": "topdown | isometric | perspective",
  "grid": { "size": 70, "opacity": 0.14, "color": "#ffffff", "enabled": true },
  "atmosphere": { "enabled": true, "tint": "#141018", "opacity": 0.12, "vignette": 0.18 },
  "lighting": {
    "enabled": true,
    "direction": "nw | ne | sw | se",
    "intensity": 0.35,
    "ambient": "#121018",
    "sources": [{ "x": 8, "y": 5, "radius": 4, "color": "#ffaa55", "intensity": 0.6 }]
  },
  "elevationLayers": [
    { "image": "user://map_assets/map-xxx-platform.png", "opacity": 0.92, "offset": { "x": 0, "y": 0 } },
    {
      "elevation": 1,
      "opacity": 0.35,
      "tint": "#8a7a60",
      "platform": { "x": 4, "y": 3, "w": 6, "h": 4 }
    }
  ],
  "playDefaults": {
    "tokens": [{ "id", "x", "y", "label", "kind", "memberId", "memberIndex", "emoji", "color" }],
    "effects": [{ "id", "type", "preset", "x", "y", "radius", "triggered", "label" }],
    "zones": [{ "id", "shape", "x", "y", "radius", "label", "color" }],
    "fogRevealed": ["3,4"],
    "viewState": { "zoom", "panX", "panY" }
  },
  "areas": [
    {
      "id": "area-taverne", "x": 8.1, "y": 5.3, "w": 4.0, "h": 3.0,
      "shape": "rect | circle | polygon", "points": [{ "x": 6.0, "y": 4.0 }],
      "label": "Taverne du Cerf", "category": "building", "targetMapId": "",
      "interactionType": "none | message | effect",
      "interactionText": "…", "interactionSpeaker": "…",
      "interactionEffect": "reveal_fog | roll | show_object",
      "interactionData": { "radius": 2, "dice": "1d20", "objectLabel": "…",
        "objectText": "…", "objectImage": "res://…" }
    }
  ]
}
```

> Cartes 2D simples illustrées (fond IA + lieux interactifs) : voir
> [CARTE_2D_FONDS_IA.md](./CARTE_2D_FONDS_IA.md) pour le détail des champs.

### Configuration via Gestion des cartes

1. **Mode complexe** — sélecteur « ⚙️ Complexe » en édition (persisté dans `maps.json`).
2. **Éditeur 3D intégré** — Hub → Cartes → Modifier une carte en mode complexe :
   - Import battlemap PNG (Dungeon Alchemist, Dungeondraft…) + **calques overlay** (ponts, étages)
   - **Auto-dimensionnement** de la grille depuis les pixels de l'image importée
   - Taille grille, réglages grille / brouillard (pinceau réglable)
   - Perspective (top-down / isométrique / perspective), atmosphère (teinte + opacité), éclairage directionnel
   - **Plateformes surélevées 3D** (tool 🟫) + rendu `MapElevations3D`
   - Outils : sélection 👆, tokens, marqueurs PNJ, effets 🔥💨✨🌧️, zones AOE, brouillard, gomme
   - Rayons effet/zone configurables, aimantation grille, test ▶ des effets particules
   - Liste des éléments placés avec suppression
   - Disposition par défaut (`playDefaults`) enregistrée dans la carte et copiée en session au premier accès
3. **Création rapide** — Hub → Cartes → **+ Battlemap 3D** (ou enquête 3D)
4. **Perspective** — champ JSON `perspective` ou sélecteur éditeur :
   - `topdown` : Camera3D orthographique ~52° (défaut)
   - `isometric` : ortho + rotation Y 45°
   - `perspective` : Camera3D perspective FOV 38° (maps Dungeon Alchemist / Dungeondraft)
5. **Éclairage** — `DirectionalLight3D` + bloc `lighting` JSON (`direction`, `intensity`).
6. **Élévation** — `elevationLayers` : PNG overlay sur PlaneMesh surélevé.
7. **Atmosphère** — `atmosphere.enabled` + teinte/vignette pour ambiance scène.

> L'éditeur 3D (`MapComplexEditor`) couvre l'essentiel de la configuration ; édition JSON directe dans `user://maps.json` reste possible pour champs avancés. pour l’instant ; UI dédiée roadmap Phase 3.

### État session (`mapPlayState[mapId]`)

```json
{
  "tokens": [{ "id", "x", "y", "kind", "memberId", "label", "hp", "maxHp", "elevation" }],
  "fogRevealed": ["3,4", "4,4"],
  "effects": [{ "id", "type", "preset", "x", "y", "radius", "triggered", "label" }],
  "zones": [{ "id", "shape", "x", "y", "radius", "label", "color" }],
  "viewState": { "zoom", "panX", "panY" },
  "selectedTokenId": ""
}
```

---

## 4. Multijoueur

- `GameData.save_map_play_and_sync()` sauvegarde + `MultiplayerManager.broadcast_state()` si hôte MJ P2P.
- État complet `mapPlayState` inclus dans `active_game` synchronisé.
- **Gap restant :** deltas optimisés (`map_delta`), validation autorité MJ sur moves joueur, resync partiel à la reconnexion.

---

## 5. Tests

```powershell
D:\git\OpenQuest_jdr\scripts\play-godot.ps1 --headless --script res://scripts/tests/map_mode_test.gd
```

---

## 6. Test manuel

### Mode simple
1. Lancer Godot → nouvelle partie avec `demo-taverne`.
2. Vérifier grille tuiles, placement tokens, navigation monde (si applicable).
3. Badge **▦ Simple** affiché.

### Mode complexe (3D)
1. En session, sélecteur **⚙️ Complexe**.
2. Placer un token PJ — cylindre 3D + portrait billboard, **ombre portée réelle**.
3. Sélectionner : anneau émissif + lift vertical.
4. Effets 🔥 : **GPUParticles3D** + lumière ponctuelle ; **▶ Déclencher**.
5. Fog 🌫️ : dalles 3D (MJ voit tout).
6. Pan molette / glisser (inertie) / snap grille.
7. Battlemap PNG + `perspective` / `lighting` dans `maps.json`.

### Import PNG (Hub)
- `MapData.import_background_image(map_id, path)` — copie vers `user://map_assets/`.

---

## 7. Positionnement concurrentiel (honest)

### ✅ Implémenté (fondation crédible)

| Feature | Roll20 | Foundry | Owlbear | **OpenQuest** |
|---------|--------|---------|---------|---------------|
| Battlemap image | ✅ | ✅ | ✅ | ✅ (import PNG) |
| Grille configurable | ✅ | ✅ | ✅ | ✅ |
| Tokens 3D + ombres réelles | ✅ | ✅ | ✅ | ✅ (complex) |
| Particules GPUParticles3D | ⚠️ | ✅ | ❌ | ✅ |
| Éclairage DirectionalLight3D | ✅ | ✅ | ❌ | ✅ |
| Calques élévation 3D | ✅ | ✅ | ⚠️ | ✅ |
| Caméra top-down / isométrique | ⚠️ | ✅ | ⚠️ | ✅ (Camera3D) |
| Fog MJ/joueur | ✅ | ✅ | ✅ | ✅ (cellulaire) |
| Particules / FX | ⚠️ | ✅ | ❌ | ✅ (3 presets + trigger) |
| Zones AOE | ✅ | ✅ | ⚠️ | ✅ (foundation) |
| Carte monde campagne | ❌ | ⚠️ | ❌ | ✅★ (mode simple) |
| P2P sans serveur jeu | ❌ | ❌ | ❌ | ✅ (sync état complet) |
| Mode enquête | ❌ | ❌ | ❌ | ✅★ |

### ✅ Livré depuis (voir [MAP_EDITOR.md](./MAP_EDITOR.md))

- **Ligne de vue réelle** : murs bloquants, portes ouvrables en session,
  brouillard révélé automatiquement par ce que voient les tokens du groupe
  (`MapVision`, `GameData.recompute_dynamic_fog`)
- **Tokens image** : avatars PNG/JPEG/WebP découpés en disque
- **Deltas réseau + permission joueur** : opérations de carte validées par le MJ
  (`GameData.apply_map_op`, `MultiplayerManager.sync_map_op`), vue filtrée pour
  les joueurs (`filter_map_entry_for_player`)
- **Règle de mesure**, murs, notes MJ, lumières — côté éditeur

### ❌ Manquant (roadmap Phases 2–6)

- Import Universal VTT (.dd2vtt)
- Ping et dessin éphémère à la table (la mesure existe côté éditeur)
- Liaison token ↔ fiche de personnage / overlay d'initiative
- Marketplace / modules
- Hex grid, audio spatial, finition mobile

### 🎯 Différenciateur OpenQuest

Monde ↔ scènes + enquête progressive + intégration scénario/MJ IA + P2P — **unique** vs VTT generalistes. Le mode complexe ferme l'écart **battlemap** ; le mode simple préserve la force **campagne**.

---

*OpenQuest JDR — dual-mode cartes interactives.*
