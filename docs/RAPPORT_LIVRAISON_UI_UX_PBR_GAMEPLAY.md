# Rapport de livraison — UI/UX, rendu PBR et gameplay eau

> **Date** : 2026-12-02 · **Auteur** : agent « lead » (plan UI/UX + fiabilité + qualité)
> **Contexte** : suite au [bilan complet](BILAN_MODELISATION_3D_ET_UI_UX.md) du 2026-12-01, ce rapport montre
> **en images** ce qui a été livré pendant les 11 lots du plan, avec les explications
> de chaque fonctionnalité. Toutes les captures proviennent du jeu réel
> (`game/scripts/tests/plan_report_shot_test.gd`, exécutable avec
> `./scripts/run_tests.ps1 -IncludeShots -Filter plan_report_shot`).

---

## 1. Ce que cherchait le plan

Le bilan initial visait trois références : **The Sims 4** (feedbacks chaleureux,
tutoriel intégré), **Cities: Skylines** (retour d'information pendant les gestes)
et **Blender** (ergonomie professionnelle). Le constat : les fonctionnalités
étaient pour l'essentiel déjà là, mais la **qualité perçue** — découverte,
feedback, onboarding, cohérence — faisait défaut. Le plan a donc ciblé cette
couche « ressenti », plus la fiabilité et deux touches de profondeur de jeu.

---

## 2. Interface et ergonomie

### 2.1 Le Hub qui vit — vignettes cliquables

![Hub : vignettes héros cliquables](screenshots/rapport/01_hub_vignettes.png)

**Avant** : l'onglet Aventures affichait un résumé textuel (« 6 héros créés · 2
scénarios ») et trois boutons — 60 % d'écran vide.

**Maintenant** : deux sections vivantes sous les boutons d'action —
« **Tes héros** » et « Scénarios prêts à jouer ». Chaque vignette résume le
personnage (badge de mode, classe, caractéristiques) et se termine par un bouton
**Modifier** qui ouvre directement la fiche dans l'éditeur (nouvelle présélection
par identifiant). Le bouton « Ouvrir l'éditeur (8) → » donne accès à la liste
complète. Les vignettes sont plafonnées à 6, avec un mode **compact** (pas de
suppression par mégarde depuis l'accueil).

### 2.2 Le tutoriel intégré — l'apport « Sims »

![Tutoriel intégré de l'éditeur](screenshots/rapport/02_editeur_tutoriel.png)

L'éditeur propose désormais un **parcours guidé en 5 étapes** (« Bienvenue → la
palette d'outils → tracer un chemin → sculpter le relief → les panneaux ») :

- la carte d'étape s'affiche en bas-centre, **sans bloquer le canevas** (on peut
  manipuler pendant le tutoriel) ;
- la progression « Étape 1 / 5 » et les boutons **Passer / Terminer** ;
- le parcours ne s'enclenche qu'à la **première ouverture depuis le Hub**
  (jamais dans les boots ni les tests), et reste **rejouable** via le menu Échap ;
- la progression est persistée dans `user://tutorials.json` (persistance
  atomique, voir §4).

### 2.3 Le feedback d'action — toasts et raccourcis

![Toast d'action et dock d'outils](screenshots/rapport/03_editeur_toast_keycaps.png)

Chaque message d'action de l'éditeur (« Mur 3D : 3 segments créés — raccourci
W »…) devient une **bulle animée** en haut-centre (fondu d'entrée, disparition
après ~2 s) façon Sims/Cities: Skylines, au lieu d'une simple ligne de statut
éphémère. Le mécanisme est **idempotent** : pendant un glissé qui met souvent à
jour son statut, la bulle se contente de vivre — aucun clignotement.

Le dock d'outils du bas (Sélection · Relief · Sol · Eau · Construction · Objets ·
＋) est la palette v2 curatée : 6-8 outils courants visibles, le reste dans le
volant « Plus d'outils » (A) avec recherche et outils épinglés.

### 2.4 Les dispositions de travail — esprit workspaces Blender

![Menu Échap : Tutoriel et dispositions](screenshots/rapport/04_editeur_dispositions.png)

Le menu Échap (☰) regroupe désormais les commandes d'édition, l'entrée
**🎓 Tutoriel** (rejeu du parcours) et une section **Disposition** à trois états,
persistés entre les sessions :

| Disposition | Rendu |
|---|---|
| **Confort** | Tout l'outillage visible (palettes, docks, bibliothèque) |
| **Artiste** | Outils + commande uniquement — la carte respire |
| **Minimal** | Canevas nu (Tab masque/réaffiche au vol) |

À cela s'ajoute l'**échelle d'UI** réglable (90 → 125 %) dans les Paramètres —
un réglage existant que le bilan a identifié comme déjà livré.

### 2.5 Les gizmos de transformation

![Gizmos de sélection](screenshots/rapport/05_editeur_gizmos.png)

Un objet sélectionné affiche ses **poignées de transformation** : les 4 coins
(drag = échelle uniforme), la molette au bout de la tige (drag = rotation), le
tout avec un hit-test précis. Les ponts offrent leurs deux extrémités
déplaçables. Le plan a surtout ajouté la **couche de test** qui manquait :
géométrie des poignées, hit-test, exclusions (verrou, multi-sélection, marqueurs)
et les deux transformations **bout-en-bout** press → drag → release, à travers la
vraie chaîne d'input (`gizmo_handles_test`, 16 assertions).

### 2.6 La mesure en direct — esprit Cities: Skylines

![Mesure en direct](screenshots/rapport/06_mesure_live.png)

Pendant un glissé de l'outil Mesure, la distance s'affiche **en continu**
(« 19.4 case(s) » sur la scène, et la valeur en cases + mètres dans la barre de
statut) — plus besoin d'attendre le relâchement. Les curseurs sont aussi
**contextuels** : flèche (Sélection), déplacement (Navigation), main (Lier),
croix de précision (toute pose/peinture/sculpture).

> 🐛 Au passage : l'implémentation initiale faisait **planter Godot en natif**
> (signal 11) — écrire `mouse_default_cursor_shape` sur le moteur hors de son
> flux d'input. Le problème a été bissecté, documenté dans le code, et le
> curseur est désormais appliqué par le moteur lui-même depuis son `_gui_input`.

---

## 3. Le rendu — cartes PBR dérivées

![Comparaison PBR avant/après](screenshots/rapport/07_pbr_avant_apres.png)

*(À gauche : le matériau historique — atlas peint, rugosité uniforme. À droite :
le même atlas avec les sidecars PBR — le relief de pierre répond à la lumière.)*

Les 80 atlas du kit n'embarquaient **ni normal map, ni roughness map** : le
rendu était « plat » sous éclairage rasant. Le livrable :

- `tools/art/gen_pbr_maps.py` — générateur déterministe qui dérive, pour chaque
  atlas d'albédo, une **normale** (Sobel depuis la luminance — le relief peint
  devient un vrai relief lumineux) et une **rugosité** (dérivée du détail local,
  bornée au plancher « mat » du kit) ;
- **160 sidecars** (`<atlas>_normal.jpg` / `<atlas>_roughness.jpg`), en JPEG
  demi-résolution : **14,2 Mo** au total pour 80 assets, VRAM maîtrisée ;
- le moteur les charge automatiquement dans le chemin d'éclairage
  (`materials_quality.gd`), avec des garde-fous : sans sidecar le matériau reste
  **strictement identique**, et les PBR déjà embarqués (rochers Tripo3D) ne sont
  **jamais écrasés**.

La convention est pensée pour durer : de vraies cuissons Blender pourront
remplacer les dérivées **sans toucher au moteur**.

---

## 4. Le gameplay — traversées de l'eau

![Carte d'eau : pont et barque](screenshots/rapport/08_eau_pont_barque.png)

Nouveau modèle de traversée (`MapData.water_state`) : chaque case est
**dry / water / crossing / boat** — les ponts et chemins ouvrent des passages,
les **barques flottent** (une case portant une barque est praticable), les corps
d'eau localisés ont leur propre niveau.

![Console MJ : règle de table](screenshots/rapport/09_console_regles_eau.png)

La règle se pilote depuis la console MJ (section **Règles de table**) :

| Règle | Effet sur les déplacements de pions |
|---|---|
| **Libre** (défaut) | Tout est permis — liberté du MJ, mais l'état est annoté (`waterState`) |
| **Difficile** | La traversée est tolérée et **journalisée** (« Traversée difficile — … ») |
| **Bloquée** | L'eau profonde **exige un pont ou une barque** |

---

## 5. Ce qu'on ne voit pas à l'écran — la fiabilité

- **Persistance atomique** : `maps.json` et `saved_games.json` s'écrivent via
  `.tmp` complet → `.bak` de l'ancienne version → swap. Un crash ne peut plus
  laisser un JSON tronqué ; le `.bak` est relu si le fichier principal est
  illisible. Testé par `game_storage_atomic_test` (4 contrats).
- **Sauvegardes étagées** : les opérations de carte et entrées de journal en
  multijoueur n'écrivent plus le snapshot à chaque RPC (ratissé au plus 1×/s,
  vidé à la fermeture).
- **Accessibilité** : focus clavier désormais **distinct du survol**, plancher
  typo 12 px, cibles de dés à 40 px, contraste du bouton danger revu,
  troncatures corrigées (barre d'outils scrollable, tooltips de sélection).
- **Technique masquée** : l'URL `ws://…` et « lancez npm run dev » sont repliés
  derrière « ⚙ Paramètres avancés (serveur) ».

---

## 6. Validation

**Suite de clôture : 19/19 verts** (persistence, PBR, eau, toasts, tutoriel,
gizmos, dispositions, hub, perf, contrats, parcours). Ce plan a ajouté
**11 tests** au corpus (le projet en compte plus de 180) et corrigé **5 bugs
réels**, dont une régression terrain diagnostiquée par sonde et un crash natif
Godot bissecté.

**Mesures de perf « grandeur nature »** (`perf_stress_map_test`, carte 100×100 +
200 objets) : commit d'édition ciblé **91 ms** (`reused: 199, updated: 1` — la
synchro incrémentale tient à l'échelle), synchro complète 806 ms, reposage
terrain localisé 274 ms.

**Bilan de la session** : 11 tests créés · 5 bugs corrigés · 2 dégâts de la
refonte parallèle réparés · 5 corrections factuelles de l'audit initial
(palette v2, icônes SVG, MultiMesh, gizmos et échelle d'UI étaient déjà livrés —
l'audit jugeait des éléments masqués ou des captures obsolètes).

## 7. Limites et suites

- Les captures du **tutoriel** montrent l'étape 1 ; le surlignage doré cible la
  palette d'outils aux étapes suivantes (visible en jeu).
- La comparaison **PBR** se voit surtout sous éclairage rasant ou en mouvement
  de caméra ; en lumière pleine, l'écart est subtil (volontaire : le style peint
  du kit est préservé).
- Le **playtest humain** (« créer une carte en < 10 min ») reste la validation
  manuelle du plan, et le chantier **monolithes** (split des fichiers de 200 Ko)
  est porté par la session de refactoring parallèle.
