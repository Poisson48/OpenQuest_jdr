# Carte 2D illustrée — fonds générés par IA et zones interactives

> **Branche** : `feat/carte-2d-fonds-ia` (depuis `feat/carte-2d-simple`) · **Date** : novembre 2026
>
> **Objectif produit (demande utilisateur)** : « que les MJ puissent générer leurs
> fonds de carte par IA de leur côté et en rajoutant des zones et des interactions
> très simples ».
>
> **Périmètre** : mode carte **simple** (`renderMode: "simple"`). Le mode complexe
> 3D (diorama / VTT) n'est pas modifié.
>
> Documents liés : [CARTE_2D_FONCTIONNEL.md](./CARTE_2D_FONCTIONNEL.md),
> [MAP_EDITOR.md](./MAP_EDITOR.md), [INTERACTIVE_MAPS.md](./INTERACTIVE_MAPS.md),
> [CARTE_2D_CONTRAT_ATLAS.md](./CARTE_2D_CONTRAT_ATLAS.md).

---

## 1. Le principe en une phrase

Une carte 2D simple peut afficher **une image de fond** (générée à l'extérieur avec
l'IA du MJ, puis importée) **au lieu des tuiles**, et le MJ pose par-dessus des
**zones cliquables** (« lieux ») qui déclenchent une **interaction simple** en session.

```text
Image IA (PNG/JPG)  →  Importer dans l'éditeur 2D  →  tracer des zones  →  configurer l'interaction  →  jouer
```

Pourquoi ce mode : il permet de préparer une carte de scène en quelques minutes sans
peindre une seule tuile, tout en gardant le brouillard, les tokens, les décors, les
notes et la navigation de la carte simple.

---

## 2. Étape 1 — Générer le fond avec son IA

Le jeu **n'appelle aucune API** et ne demande aucune clé : le MJ génère l'image dans
l'outil de son choix (ChatGPT/DALL·E, Midjourney, Stable Diffusion, Firefly…) puis
l'importe.

### 2.1 Cahier des charges de l'image

| Critère | Recommandation | Pourquoi |
|---|---|---|
| Résolution | **1024 px minimum**, idéalement 1536–2048 px de large | lisibilité au zoom (3–4×) |
| Cadrage | **vue du dessus / 3-4 vue plongeante**, orthographique | cohérence des déplacements sur grille |
| Ratio | 4:3 ou 16:9 (le jeu recadre en cases entières) | évite les bandes vides |
| Éclairage | homogène, **sans ombre portée de personnage** | les tokens/décors sont ajoutés par le jeu |
| Contenu | **aucun texte, aucune UI, aucune grille, aucune boussole** incrustés | les lieux sont gérés par le jeu (libellés éditables) |
| Cohérence | un seul point de vue, pas de collage ni de vignettes | le fond est utilisé d'un seul tenant |
| Sujet | murs et contours lisibles ; zones d'intérêt dégagées | faciliter le tracé des zones |

> Les images déjà présentes dans `game/assets/maps/` (`valbois_table_map.png`,
> `place_du_marche.png`, `valbois_village.png`) sont des exemples de fonds
> exploitables tels quels.

### 2.2 Prompts de départ

Générique (à adapter) :

```text
Carte de jeu de rôle de haute qualité, vue du dessus légèrement plongeante (3/4),
style illustration fantasy peinte, [LIEU : village médiéval / taverne / donjon /
clairière / place de marché], éclairage doux et homogène, palette [ambiance],
aucun texte, aucune étiquette, aucune grille, aucun personnage, aucune interface,
aucune ombre de personnage, composition remplissant tout le cadre, bords cohérents.
```

Midjourney :

```text
top-down fantasy RPG battlemap, [village médiéval au bord d'une rivière],
painterly illustration, soft even lighting, no text, no labels, no grid,
no characters, no UI, no drop shadows, full-bleed composition --ar 4:3 --v 6
```

Stable Diffusion (prompt + négatif) :

```text
positive : top-down view, fantasy village battlemap, painterly, even lighting,
high detail, full frame composition
negative : text, labels, watermark, grid, ui, characters, people, drop shadow,
perspective distortion, border, frame, collage
```

### 2.3 Aide intégrée à l'éditeur

Dans l'éditeur 2D : **Réglages → 🖼 Fond de carte (IA) → « 💡 Comment générer un
fond ? »** ouvre une fenêtre avec le prompt pré-rempli (titre de la carte + style
saisi), un bouton **Copier le prompt** et les recommandations ci-dessus.

---

## 3. Étape 2 — Importer le fond dans l'éditeur 2D

1. Hub → **Cartes** → **🖼 Carte illustrée (fond IA)** (crée une carte simple vide
   prête à recevoir un fond) — ou ouvrir une carte simple existante.
2. Éditeur 2D → panneau **Réglages** → section **🖼 Fond de carte (IA)**.
3. **Importer un fond…** : choisir le PNG/JPG. Le jeu copie le fichier dans
   `user://map_assets/`, calcule la taille de grille depuis l'image et affiche
   la résolution + le nombre de cases.4. Ajuster si besoin :
   - **Pixels par case** : taille d'une case en pixels de l'image (défaut 70).
     Plus la valeur est petite, plus la grille est fine (donc plus de zones
     possibles) ; plus elle est grande, plus la carte est « grosse maille ».
   - **Afficher la grille** : affichage discret des cases (utile pour caler les
     zones, à masquer pour la session).
5. **Retirer le fond** revient au rendu par tuiles (la carte reste utilisable).

Le fond suit l'image : redimensionner la grille de la carte étire l'image pour
occuper toute la carte. La correspondance cases ↔ pixels est donnée par
`cellPixels` (`grid.size`).

---

## 4. Étape 3 — Tracer les zones et leur interaction

Outil **Lieu** de l'éditeur 2D (comme sur une carte illustrée classique). L'option
**Forme** propose « ▭ Rectangle », « ⭕ Cercle » (au glisser) et « ⬡ Polygone »
(clics successifs ; double-clic sur la même case ou Entrée pour fermer, Échap pour
annuler). Le lieu créé est sélectionné et s'édite dans l'inspecteur.

Chaque zone porte :

| Champ | Contenu |
|---|---|
| **Nom** | libellé affiché au survol (ex. « Taverne du Cerf ») |
| **Catégorie** | Bâtiment / Commerce / Lieu d'intérêt / Sortie / Nature (icône) |
| **Carte liée** | optionnel : ouvrir une scène enfant au double-clic |
| **Interaction** | « Aucune », « Message » ou « Effet simple » |

### 4.1 Interaction « Message »

Une description affichée quand on clique la zone (bulle + journal). Champs :
texte (plusieurs lignes) et orateur optionnel (à défaut, le nom du lieu).

### 4.2 Interaction « Effet simple »

| Effet | Paramètres | Ce qui se passe au clic |
|---|---|---|
| **Révéler le brouillard** | rayon (cases) | révèle les cases autour de la zone ; synchronisé aux joueurs (côté MJ/hôte) |
| **Lancer un dé** | formule (`1d20`, `2d6+1`…) | lance le dé via le panneau de dés et journalise le résultat (autorité hôte) |
| **Afficher un objet** | nom, description, image (chemin) | ouvre une fiche d'objet (image + texte) par-dessus la carte |

> Les interactions sont **facultatives et répétables** : une zone sans interaction
> reste un simple lieu (survol + navigation).

### 4.3 En session

- Le MJ et les joueurs voient les zones au survol ; un **clic** déclenche
  l'interaction.
- Un badge discret indique les zones interactives (💬 message, ✨ effet) dans
  l'éditeur.
- Le mode **complexe 3D** et la navigation de lieux existante ne sont pas modifiés.

### 4.4 Limites connues (v1)

- Les messages et fiches d'objet s'affichent chez le client qui clique ; pour un
  texte partagé par toute la table, le MJ utilise la narration/journal.
- La révélation de brouillard est appliquée par l'hôte (ou en solo) ; un joueur
  non-hôte reçoit un message d'information à la place.
- Pas de condition, pas d'événement à retardement, pas de script : c'est
  volontairement « très simple ».

---

## 5. Schéma de données

Champs ajoutés à la carte simple (tous optionnels ; absents = comportement
historique par tuiles) :

```jsonc
{
  "renderMode": "simple",
  "groundMode": "illustrated",          // absent ou "tiles" = rendu tuiles
  "backgroundImage": "user://map_assets/<map_id>-ia.png",
  "cellPixels": 70,                     // px de l'image par case
  "showGrid": false,                    // grille discrète en édition/session
  "grid": { "size": 70, "opacity": 0.22, "color": "#ffffff", "enabled": true }
}
```

Champs ajoutés à un lieu (`areas[]`), **plats** pour rester compatibles avec
l'éditeur existant :

```jsonc
{
  "id": "area-taverne",
  "x": 8.1, "y": 5.3, "w": 4.0, "h": 3.0,   // centre + taille (cases)
  "shape": "rect",                            // "rect" | "circle" | "polygon"
  "points": [{"x": 6.0, "y": 4.0}],           // polygone uniquement (cases)
  "label": "Taverne du Cerf",
  "category": "building",
  "targetMapId": "demo-auberge-simple",       // navigation (facultatif)

  "interactionType": "effect",                // "none" | "message" | "effect"
  "interactionText": "L'odeur du ragoût...",  // message
  "interactionSpeaker": "Aubergiste",         // message (facultatif)
  "interactionEffect": "show_object",         // "reveal_fog" | "roll" | "show_object"
  "interactionData": {                        // paramètres de l'effet
    "radius": 3,
    "dice": "1d20",
    "objectLabel": "Épée rouillée",
    "objectText": "Une lame ancienne...",
    "objectImage": "res://data/props/..."
  }
}
```

API de lecture (autoload `MapData`) :

| Fonction | Rôle |
|---|---|
| `is_illustrated_simple(map)` | la carte simple affiche-t-elle un fond illustré ? |
| `get_simple_background_path(map)` | chemin du fond |
| `get_background_texture(map)` | texture décodée **avec cache** (jamais dans `_draw`) |
| `set_simple_background(map_id, path, cell_pixels)` | import + grille + sauvegarde |
| `clear_simple_background(map_id)` | retour aux tuiles |
| `create_illustrated_map(title, roster)` | carte simple prête pour un fond |
| `get_area_interaction(area)` | interaction normalisée |
| `area_interaction_active(area)` | interaction non vide ? |
| `polygon_contains(points, gx, gy)` | test d'appartenance (hit-test) |

Côté moteur (`InteractiveMap`) : signal `area_activated(area)` émis au clic d'une
zone interactive en session, `is_illustrated_active()`, rendu du fond avant les
passes habituelles (grille → brouillard → décors → lieux → zones → marqueurs/tokens
→ effets → notes → overlay), fallback tuiles si l'image est absente.

---

## 6. Rétrocompatibilité

- Une carte simple **sans** `backgroundImage` garde exactement le rendu actuel
  (pixel-art ou historique).
- Une carte **complexe** n'est pas concernée : `backgroundImage` y garde son sens
  diorama/VTT.
- L'import d'un fond depuis l'éditeur 2D **ne bascule plus** la carte en mode
  complexe (l'ancien `MapData.import_background_image` force `renderMode:
  "complex"` et reste réservé au mode 3D).
- Les lieux existants (rectangle, `targetMapId`) sont lus tels quels.

---

## 7. Démonstration livrée

`demo-valbois-illustre` — carte simple illustrée sur `valbois_table_map.png`
(2048×1103, 29×16 cases à 70 px), avec des lieux interactifs :

| Zone | Interaction |
|---|---|
| Place du Marché | message |
| Temple d'Éliandre | message |
| Taverne du Cerf | message + navigation vers `demo-auberge-simple` (double-clic) |
| Forge | afficher un objet (coffre de commande) |
| Fontaine | lancer un dé (`1d20`) |
| Épicerie / Maison du Maire / Sortie | messages |

Captures de référence (harnais `simple_ia_shot_test.gd`) :

![Rendu du fond IA](../docs/screenshots/carte_2d_ia_render.png)
*`carte_2d_ia_render.png` — le fond illustré remplace les tuiles (960×600).*

![Lieux interactifs](../docs/screenshots/carte_2d_ia_zones.png)
*`carte_2d_ia_zones.png` — lieux interactifs et badges 💬 / ✨.*

![Éditeur 2D — section Fond de carte (IA)](../docs/screenshots/carte_2d_ia_editeur.png)
*`carte_2d_ia_editeur.png` — Réglages → « 🖼 Fond de carte (IA) ».*

![Inspecteur — section Interaction](../docs/screenshots/carte_2d_ia_editeur_inspecteur.png)
*`carte_2d_ia_editeur_inspecteur.png` — interaction « afficher un objet » d'un lieu.*

![Session MJ sur la carte illustrée](../docs/screenshots/carte_2d_ia_session.png)
*`carte_2d_ia_session.png` — session MJ sur la carte illustrée.*

![Fiche objet](../docs/screenshots/carte_2d_ia_objet.png)
*`carte_2d_ia_objet.png` — fiche objet ouverte au clic d'une zone.*

```powershell
# tests
.\scripts\run_tests.ps1 -Filter '^(simple_illustrated_map|simple_editor_illustrated|simple_area_interactions|simple_2d_shot)'

# captures (SANS --headless)
& $godot --path game --user-data-dir .test_userdata `
    --script res://scripts/tests/simple_ia_shot_test.gd
```

---

## 8. Tests et garanties

| Test | Ce qu'il vérifie |
|---|---|
| `simple_illustrated_map_test` | import/copie, dimensions, cache texture, interactions normalisées, polygone (hit-test/bounds), rendu illustré sans crash, fallback tuiles, démo |
| `simple_editor_illustrated_test` | import depuis l'éditeur, réglages (pixels/case, grille), création des 3 formes, édition de l'interaction par l'inspecteur, round-trip/undo, factory Hub |
| `simple_area_interactions_test` | clic zone → journal/bulle, fiche objet, dé, révélation de brouillard, zones cachées/inerte, `describe()` |
| `simple_ia_shot_test` | captures de référence (rendu, éditeur, session, fiche objet) |

Non-régression : `simple_pixel_render_test`, `simple_fog_test`,
`simple_zones_effects_test`, `simple_los_test`, `simple_map_editor_test`,
`map_editor_test`, `map_areas_test`, `session_map_input_test`,
`simple_map_io_test`, `simple_2d_shot_test`.

---

*OpenQuest JDR — carte 2D illustrée (fond IA + zones interactives).*
