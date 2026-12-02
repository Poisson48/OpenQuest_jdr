# Spec produit — Les deux modes 2D : « Pixel » et « Illustré »

> **Date** : 1er décembre 2026 · **Statut** : spec de conception, arbitrages actés avec l'utilisateur.
> **Décisions** : (1) nommage **Pixel / Illustré** ; (2) génération **prompt type + import** (pas d'API en V1) ;
> (3) périmètre V1 = **prompts presets + calibration + zones/interactions** ;
> (4) **exigence custom** : chaque prompt preset est aussi un **brief exportable pour un graphiste** —
> le MJ peut générer lui-même (IA) **ou** faire faire par un artiste humain.
>
> Socle existant : branche `feat/carte-2d-fonds-ia` (worktree `D:\git\OpenQuest_jdr_2d`),
> `groundMode: "tiles" | "illustrated"` déjà implémenté (round 7). Voir
> [BILAN_ETAT_CARTE_2D.md](BILAN_ETAT_CARTE_2D.md).

---

## 1. Positionnement produit

Le jeu expose **trois types de carte**, deux moteurs :

| Mode (UI) | Moteur | Promesse | Préparation d'une carte |
|---|---|---|---|
| 🧱 **Pixel** | 2D (tuiles 16 px, autotile) | « Construis ta carte case par case » | 30 min – 2 h |
| 🖼 **Illustré** | 2D (fond importé + zones) | « Une image, des zones, on joue » | **5 – 15 min** |
| 🏔 **3D** | complexe (ex-« Complexe ») | « Modélise un diorama » | 1 h – plus |

**Règle d'or** : la séparation est **UX, pas technique**. Un seul moteur 2D partagé
(document, undo/redo, tokens, brouillard, LOS, zones, interactions, opérations
réseau, session, UI Atelier). Seuls **le fond** et **la boîte à outils d'auteur**
diffèrent entre Pixel et Illustré. Zéro duplication de logique de jeu.

---

## 2. Mode « Pixel » (ex-« RPG Maker »)

Reprend l'existant sans changement de périmètre — c'est le mode « construction » :

- Peinture de terrain (pinceau, remplissage), autotile blob 47 variantes,
  décors pixel semés, personnages chibi 4 directions, eau animée, tri Y.
- Outils : terrain, décor, token, marqueur, note, lieu, zone, effet, porte, lien,
  mesure, template.
- Aucune nouveauté requise en V1 des modes ; les correctifs connus restent au
  backlog (directions pilotées, idle/marche — voir bilan §2.2).

> **Nom** : « RPG Maker » est une marque déposée (Kadokawa) — ne jamais l'employer
> dans l'UI ni le marketing. « Style RPG Maker » reste acceptable en doc interne.

---

## 3. Mode « Illustré » — promesse et parcours cible

### 3.1 La promesse

> « Tu as une belle carte ? Mets-la sur la table. »
> Le MJ part d'une illustration (générée par IA ou dessinée par un artiste),
> la cale sur une grille, pose des zones interactives, et joue. **Aucune case à
> peindre, aucun asset à fabriquer.**

### 3.2 Parcours « en 10 minutes »

```
1. Hub → « 🖼 Nouvelle carte illustrée »
2. Choisir un PRESET d'intention (Village / Donjon / Forêt / Cité / Monde / Camp…)
3. Le preset affiche deux faces :
     [📋 Copier le prompt IA]   → Midjourney / DALL·é / SD…
     [📄 Exporter le brief]     → à donner à un graphiste (ou à soi-même)
4. Importer l'image obtenue (PNG/JPG)
5. CALIBRATION en deux clics : « cette porte fait 1 case » → cellPixels calculé
6. Outil Lieu : glisser rect / cercle / polygone → interaction
   (💬 Message · 🎲 Dé · ✨ Objet · 🔦 Révéler)
7. Tokens, brouillard, lien vers carte-fille si besoin
8. Enregistrer → session
```

### 3.3 Ce qui est déjà construit (à conserver)

| Brique | État | Preuve |
|---|---|---|
| `groundMode: "illustrated"` + `backgroundImage` + `cellPixels` + `showGrid` | ✅ | `simple_illustrated_map_test` (139 checks) |
| Fond plein cadre + repli tuiles si image absente + cache texture | ✅ | idem |
| Lieux rect / cercle / **polygone** (ray casting) + badges | ✅ | `simple_editor_illustrated_test` |
| Interactions 💬 Message / 🎲 Dé / ✨ Objet (fiche) / 🔦 Révéler brouillard | ✅ | `simple_area_interactions_test` (68 checks) |
| Bouton Hub « Carte illustrée (fond IA) » + démo `demo-valbois-illustre` (8 lieux) | ✅ | captures `carte_2d_ia_*.png` |
| Dialogue « 💡 Comment générer un fond ? » (prompt pré-rempli copiable) | ✅ embryon | `simple_settings_panel.gd` |

---

## 4. Le système de presets = prompts IA **et** briefs graphistes

C'est le cœur de la V1. Un preset n'est pas qu'un prompt : c'est une **fiche
d'intention réutilisable quel que soit le producteur de l'image** (MJ + IA,
graphiste freelance, artiste de la communauté).

### 4.1 Anatomie d'un preset

```jsonc
{
  "id": "village",
  "label": "Village médiéval-fantastique",
  // — Face 1 : prompt IA (collé dans un générateur d'images) —
  "prompt": "…",            // bloc unique copiable
  "negative": "text, letters, watermark, grid, UI, frame",
  // — Face 2 : brief graphiste (exportable .txt / .md) —
  "brief": {
    "intent": "…",          // ce que la carte doit raconter / permettre
    "viewpoint": "vue ¾ du dessus, léger plongé, pas de perspective forte",
    "style": "…",           // identité jeu : parchemin/fantasy tempérée, lisible
    "palette": "quest_palette.py (référence de teintes du jeu)",
    "deliverables": "PNG/JPG plein cadre, ≥ 2048 px de large, pas de texte, pas de grille, pas de cadre",
    "rights": "cession d'usage jeu vidéo (utilisation, modification, redistribution dans le jeu)"
  },
  // — Specs techniques partagées —
  "resolutionHint": "2048×1152 ou 4096×2304 (16:9)",
  "cellsHint": "≈ 30×17 cases à 64 px/case",
  "forbidden": ["texte", "grille", "UI", "cadre décoratif", "perspective isométrique forte"]
}
```

### 4.2 Catalogue V1 (6 presets)

| Preset | Intention de jeu | Spécificité du brief |
|---|---|---|
| 🏘 **Village** | plan de village avec lieux nommés | bâtiments distincts, places, chemins lisibles pour les zones |
| 🕳 **Donjon / intérieur** | exploration, pièces, portes | murs épais et nets (future LOS), lumières ponctuelles |
| 🌲 **Forêt / nature** | exploration extérieure | clairières = zones naturelles, sentiers |
| 🏙 **Cité** | plan urbain dense | quartiers, repères monumentaux |
| 🗺 **Monde** | carte régionale | côtes, routes, échelle « plusieurs jours de marche » |
| ⛺ **Camp / lieu unique** | scène courte | 3-5 points d'intérêt maximum |

Implémentation attendue : `game/data/illustrated_presets.json` + chargement
tolérant (repli sur le prompt générique actuel si absent), générable/vérifiable
par test headless (`illustrated_presets_test` : chaque preset a prompt + brief +
résolution + au moins un interdit).

### 4.3 UI du preset (section « Fond de carte » du panneau Réglages)

- Carte du preset actif : vignette, label, **[📋 Prompt IA]** **[📄 Brief]**.
- `Prompt IA` → copie le bloc `prompt` (+ négatif) dans le presse-papiers,
  toast « Prompt copié — collez-le dans votre générateur ».
- `Brief` → `FileDialog` d'export `.md` (le brief formaté, palette incluse),
  utilisable tel quel vers un graphiste ; version « copier » aussi.
- **Import de l'image** (existant) puis **calibration** (§5).
- Le dialogue « 💡 Comment générer un fond ? » devient le point d'entrée du
  sélecteur de presets.

---

## 5. Calibration en deux clics (point de vérité de l'échelle)

Aujourd'hui `cellPixels` se règle à la main ; c'est le point de rupture de la
promesse « plus qu'à faire des zones ».

- Outil **📏 Calibrer** : le MJ clique deux points de l'image (les deux bords
  d'une porte, la largeur d'une place…) puis saisit la distance en cases →
  `cellPixels` déduit, grille recentrée sous l'image.
- Recalibrable à tout moment ; l'indicateur de la pill méta affiche
  « 1 case = X px · N×M cases ».
- Les presets pré-remplissent un `cellsHint` ; la calibration n'est qu'un ajustement.
- Garde-fou : si la calibration modifie la grille après pose de zones,
  proposer « conserver les zones en coordonnées image / les recentrer ».

---

## 6. Zones & interactions — V1 et extensions

**V1 (existant à consolider)** : rect / cercle / polygone ; interactions 💬 Message
(orateur), 🎲 Dé (formule, autorité hôte), ✨ Objet (nom/description/image),
🔦 Révéler le brouillard (rayon) ; badges d'icônes ; hit-test polygone.

**Extensions notées (V1.5+)** — ne pas les mélanger dans la V1 :

| Extension | Pourquoi | Quand |
|---|---|---|
| **Murs dessinables (segments) pour la LOS** | sur une carte illustrée, pas de cases « mur » ; nécessaire pour la vision des intérieurs (comme Foundry VTT) | V1.5 |
| Diffusion réseau des interactions (aujourd'hui local au client) | cohérence multijoueur | V1.5 |
| Types de zone « combat » / « transition » / triggers conditionnels | profondeur de jeu | V2 |
| Génération directe d'images (API/MCP) | confort maximal | V2, jamais bloquant pour V1 |

---

## 7. Architecture & données

### 7.1 Modèle (zéro migration)

- Garder `renderMode: "simple"` (schéma v4 intact, `ensure_map_schema` idempotent).
- `groundMode: "tiles" | "illustrated"` = **choix de mode produit**, exposé à la
  création et dans le header (au lieu d'un réglage enfoui).
- Nouveaux champs : `backgroundCalibration` (px/case + origine), `presets` hors
  carte (catalogue global, pas par carte).
- Session/réseau : inchangés — les deux modes consomment les mêmes
  `mapPlayState`, `submit_map_op`, filtre joueur, brouillard.

### 7.2 Éditeur : une coque, deux boîtes à outils

| | Mode Pixel | Mode Illustré |
|---|---|---|
| Rail d'outils | Navigation, Terrain, Décor, Token, Marqueur, Note, Lieu, Zone, Effet, Porte, Lien, Mesure, Template | Navigation, **Lieu (zone)**, Token, Marqueur, Note, Lien, Mesure, **📏 Calibrer**, **📐 Grille** |
| Panneau Réglages | grille, brouillard, échelle | **+ section Fond : preset, prompt/brief, import, calibrage, grille** |
| Masqué | import de fond (ou en option « fond sous tuiles ») | peinture terrain, décors pixel, templates de tuiles |

Implémentation : un simple filtre sur la définition des outils
(`map_editor_tools.gd` a déjà `SIMPLE_IDS` — ajouter `ILLUSTRATED_IDS`), pas de
fork de `simple_map_editor.gd`.

### 7.3 Header Atelier

Le sélecteur segmenté « Simple | Complexe » devient **« 🧱 Pixel | 🖼 Illustré |
🏔 3D »**. Basculer de mode sur une carte existante = conversion explicite avec
dialogue de confirmation (jamais automatique).

---

## 8. Roadmap de livraison

| Étape | Contenu | Dépend de |
|---|---|---|
| **M0** | Fusion des 13 commits 2D dans la branche de travail ([bilan §1.3](BILAN_ETAT_CARTE_2D.md)) | — |
| **M1** | Catalogue de 6 presets (prompt IA + brief graphiste) + UI presets + export brief `.md` | M0 |
| **M2** | Calibration deux clics + garde-fous de re-grillage | M1 |
| **M3** | Boîte à outils Illustré (filtrage des outils) + sélecteur de mode Pixel/Illustré/3D + conversions | M2 |
| **M4** | Finitions V1 : presets testés sur 3 générateurs (ex. Midjourney, DALL·é, SD), 2 fonds de démo validés, doc utilisateur | M3 |
| **V1.5** | Murs/LOS dessinables, diffusion réseau des interactions | V1 |
| **V2** | Génération directe (API/MCP), triggers conditionnels, types « combat » | V1.5 |

---

## 9. Critères d'acceptation de la V1

1. Un MJ qui n'a jamais ouvert l'éditeur produit une carte jouable **en moins de
   15 minutes** : preset → image → import → calibration → 3 zones → session.
2. Le brief exporté est **autonomes** : un graphiste qui n'a jamais vu le jeu
   peut produire une image calibrable sans question supplémentaire
   (intention, vue, style, palette, résolution, droits, interdits inclus).
3. Aucune régression : mode Pixel et 3D inchangés, suite de tests verte
   (`simple_illustrated_map_test`, `simple_area_interactions_test`,
   nouveaux `illustrated_presets_test`, `calibration_test`).
4. Le même scénario fonctionne en multijoueur local (hôte autoritaire) : les
   zones/interactions déclenchent côté MJ comme attendu.
