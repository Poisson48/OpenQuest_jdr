# Charte UI — interface carte 2D (« Atelier »)

> **Branche** : `feat/carte-2d-fonds-ia` (worktree `D:\git\OpenQuest_jdr_2d`) · **Round 8** : refonte visuelle « quali » de l'interface 2D.
>
> **Périmètre** : éditeur de carte 2D simple (`map_viewer` → `SimpleMapEditor`) et panneau carte de la session 2D
> (workspace, barre d'outils, navigateur, stage, fiche objet, bulles). Le mode complexe 3D garde son éditeur mais
> hérite du socle commun (thème, typographie, icônes) sans changement fonctionnel.
>
> **Objectif** : passer d'une UI Godot « par défaut » (emoji partout, textes 11-12 px, hiérarchie faible,
> contrôles collés) à une interface d'atelier cohérente, lisible et dense — niveau outil de création
> professionnel, dans l'identité parchemin/or du jeu.

---

## 1. Principes

1. **Cohérence avant tout** : une seule famille typographique, une seule famille d'icônes, un seul jeu d'espacements.
   Plus d'emoji dans le chrome de l'éditeur (les emoji restent réservés au contenu : marqueurs, catégories de lieux).
2. **Hiérarchie visible** : titre de carte > sections > libellés > valeurs. L'action primaire (« Enregistrer ») est
   unique et accentuée ; les actions secondaires sont discrètes.
3. **Densité maîtrisée** : 8 px de grille, 12-16 px de respiration dans les panneaux, 36-40 px de hauteur de contrôle.
4. **Le contenu d'abord** : la carte est le héros — la chrome encadre sans concurrencer.
5. **Accessibilité** : contraste texte ≥ 4.5:1, focus visible (liseré or), cibles ≥ 28×28, raccourcis affichés.
6. **Zéro régression** : aucune fonctionnalité/touche/test perdu, aucun nœud renommé (voir §8).

---

## 2. Jetons de design

### 2.1 Couleurs (ajouts à `ThemeColors`)

| Jeton | Valeur | Usage |
|---|---|---|
| `SURFACE_DEEP` | `#140f0b` | fond fenêtre / stage |
| `SURFACE_SUNKEN` | `#1a1410` | fonds de listes, inputs |
| `SURFACE_CARD` | `#241c14` | cartes de section |
| `SURFACE_RAISED` | `#2f2618` | carte survolée / hover |
| `HAIRLINE` | `#3a2f21` | séparateurs 1 px |
| `BORDER` | `#4a3c2a` | bordures de panneaux |
| `GOLD` / `GOLD_LIGHT` | `#c9a227` / `#e8c547` | accent, actif, focus |
| `GOLD_DIM` | `#8f7a3f` | eyebrows, ornements |
| `TEXT` / `TEXT_MUTED` | `#e8dcc8` / `#9a8870` | texte / secondaire |
| `TEXT_FAINT` | `#7a6a55` | hints, désactivé |
| `SUCCESS` / `WARNING` / `DANGER` | `#44aa99` / `#d9a441` / `#cc4444` | statuts |

Règles : aucun blanc pur ; survol = éclaircir la surface (jamais changer la couleur du texte arbitrairement) ;
le doré est réservé à l'action/état actif — pas aux libellés statiques.

### 2.2 Typographie (polices embarquées, licence OFL)

| Rôle | Police | Taille | Usage |
|---|---|---|---|
| Display | **Cinzel** (variable, wght 600-700) | 26 | titre de carte, en-tête de dialogue |
| Heading | **Cinzel** 600 | 18 | titres de panneaux |
| Eyebrow | **Alegreya Sans** Medium, MAJUSCULES | 11 | sur-titres de sections |
| Body | **Alegreya Sans** Regular | 16 | texte courant, champs |
| Body small | **Alegreya Sans** Regular | 14 | listes secondaires |
| Caption | **Alegreya Sans** Regular | 13 | aides, valeurs, statuts |
| Kbd | **Alegreya Sans** Medium | 11 | raccourcis |

Fichiers : `game/assets/fonts/` (+ `OFL.txt` par famille). `openquest_theme.tres` porte
`default_font = Alegreya Sans`, les variations `TitleLabel`/`HeadingLabel` en Cinzel.

### 2.3 Espacement & formes

- Grille : 4 / 8 / 12 / 16 / 24 / 32 px. Panneau : padding 16. Carte : padding 14, gap 12. Rangée de champ : gap 8.
- Rayons : carte 10, panneau 12, bouton/input 8, pastille 999.
- Hauteurs : bouton 36 (compact 30), input 36, onglet 40, barre d'outils 48, header 60.
- Ombres : `shadow_offset=(0,3)`, `shadow_size=10`, alpha 0.28 — uniquement sur cartes/dialogues.

### 2.4 Icônes (jeu Lucide, ligne 1.75 px, 20 px)

Jeu embarqué dans `game/assets/icons/ui/*.svg` (SVG blancs, recolorés par le thème via `icon_*_color`).
Correspondances sémantiques dans `UiStyle2D` (voir §4). **Aucun emoji** dans : outils, onglets, boutons de chrome,
en-têtes de section, effets, catégories d'UI. Les emoji de contenu (marqueurs posés, catégories de lieux dans le
monde) restent inchangés côté données.

---

## 3. Socle à livrer (prérequis de toutes les autres tâches)

1. Polices + licences dans `game/assets/fonts/`.
2. ~45 SVG d'icônes + licence dans `game/assets/icons/ui/`.
3. `openquest_theme.tres` enrichi **sans retirer** les variations existantes :
   - typographie (default_font, Title/Heading/Section/Caption/Badge) ;
   - nouvelles variations : `CardPanel`, `StagePanel`, `IconButton`, `RailButton`, `SegmentedButton`,
     `KbdLabel`, `EyebrowLabel`, `FieldLabel`, `StatusBar`, `TooltipPanel`/`TooltipLabel` ;
   - polish des contrôles : Button (36 px), LineEdit/SpinBox/OptionButton (36 px, focus or), CheckBox,
     TabContainer (onglets 40 px, sélection soulignée), ScrollBar (8 px), PopupMenu, FileDialog, AcceptDialog,
     tooltips.
4. `game/scripts/ui/ui_style_2d.gd` (`class_name UiStyle2D`) : helpers statiques (voir §4).
5. Test headless `ui_2d_foundation_test.gd` : polices chargées, variations présentes, toutes les icônes
   résolues, helpers instanciables en headless.

---

## 4. API `UiStyle2D` (contrat pour les autres tâches)

```gdscript
class_name UiStyle2D extends RefCounted

const SP_XS := 4
const SP_SM := 8
const SP_MD := 12
const SP_LG := 16
const SP_XL := 24

static func icon(name: String) -> Texture2D          # res://assets/icons/ui/<name>.svg (cache)
static func icon_rect(name: String, size: int = 18, color: Color = ThemeColors.TEXT) -> TextureRect
static func apply_icon(button: Button, name: String) -> void   # icône + couleurs normal/hover/pressed
static func icon_button(icon_name: String, tooltip: String, kbd: String = "") -> Button  # var IconButton
static func card(parent: Node = null) -> PanelContainer        # var CardPanel
static func section(parent: Container, title: String, eyebrow: String = "") -> VBoxContainer
static func divider(parent: Container = null) -> Control       # hairline 1 px
static func field_row(label_text: String, control: Control, label_width: int = 92) -> HBoxContainer
static func kbd(text: String) -> Label                          # var KbdLabel
static func status_pill(text: String, tone: String = "neutral") -> PanelContainer  # neutral/success/warning/danger
static func empty_state(icon_name: String, title: String, hint: String) -> VBoxContainer
static func style_dialog(dialog: AcceptDialog) -> void          # panel/title/margins/boutons
static func style_file_dialog(dialog: FileDialog) -> void
static func apply_tab_icons(tabs: TabContainer, icons: Array[String]) -> void
static func tool_icon(tool_id: String) -> String                # mapping outils éditeur
static func marker_icon(marker_type: String) -> String
static func effect_icon(preset_id: String) -> String
static func area_category_icon(category_id: String) -> String
```

---

## 5. Éditeur 2D — maquette cible

```
┌ Header 60 ────────────────────────────────────────────────────────────────────┐
│ ←  CARTES / [Titre éditable]  ● modifié        [Simple|Complexe]  🖼 Aperçu  │
│                                                    ⇩ Import  ⇧ Export  [💾 Enregistrer]
├─────────────┬─────────────────────────────────────────────────┬───────────────┤
│ Outils 196  │ Barre d'action 48                                │ Dock 340      │
│ ▸ Sélection │ ↶ ↷ │ outil courant · aide contextuelle │ − 100% + ⤢ │ ⋯ │ [Inspecteur][Calques][Carte][Biblio][Historique]
│ ▸ Placer    │                                                 │               │
│ ▸ Zones     │   ┌──────────── Carte (StagePanel) ───────────┐  │  cartes de    │
│ ▸ Terrain   │   │  [pill dimensions · px/case · fond]        │  │  section,     │
│ ▸ Ambiance  │   │                                            │  │  champs sur   │
│ ▸ Mesure    │   │            canvas carte                    │  │  2 colonnes,  │
│             │   │                                            │  │  empty states │
│ Options     │   │  [hint outil]                [zoom pill]   │  │               │
│ Aimantation │   └────────────────────────────────────────────┘  │               │
├─────────────┴─────────────────────────────────────────────────┴───────────────┤
│ Statut 30 : ● enregistré · message IO/erreur          1 case = 1,5 m · 29×16    │
└───────────────────────────────────────────────────────────────────────────────┘
```

Détails obligatoires :

- **Header** : retour discret (icône + « Hub »), fil d'Ariane `CARTES /`, titre Cinzel éditable inline,
  indicateur d'état (● modifié / ✓ enregistré), sélecteur de mode segmenté avec icônes, aperçu Ghost,
  Import/Export en boutons-icônes avec infobulle, « Enregistrer » en AccentButton (icône + Ctrl+S).
  En aperçu : titre statique, boutons d'édition masqués (comportement actuel conservé).
- **Rail d'outils** : sections avec eyebrow + icône, boutons `RailButton` (icône 20, libellé 15, raccourci en
  infobulle), barre d'accent dorée à gauche du bouton actif, séparateurs hairline entre groupes.
  Options contextuelles juste en dessous, dans une carte.
- **Stage** : cadre `StagePanel` arrondi avec liseré, fond `SURFACE_DEEP`, marges internes 12 px ;
  pills flottantes : en haut à gauche état du fond / dimensions, en bas à gauche hint de l'outil,
  en bas à droite zoom compact. Aucune barre flottante sur le canvas sans fond propre.
- **Dock droit** : TabContainer restylé (icônes seules 20 px + infobulles, 40 px, sélection soulignée or — les
  5 onglets tiennent dans 280 px sans flèches ; chaque panneau porte son en-tête interne : LIEU/…, CALQUES,
  CARTE 2D, BIBLIOTHÈQUE, HISTORIQUE), en-tête « Propriétés » avec bouton de repli, contenu scrollable sur fond
  `SURFACE_SUNKEN`, cartes de section.
- **Barre de statut** : message (sauvegarde/IO/erreur) avec icône et tonalité, message par défaut
  « Prêt — carte chargée. », aide contextuelle, échelle, dimensions ; 30 px, hairline au-dessus.
- **Dialogues** : `EscMenu` (PopupPanel) restylé avec titre, sections, raccourcis ; `Quit`/`Import`/`Export`
  (FileDialog) et le dialogue prompt IA passent par `UiStyle2D.style_dialog`.
- **Empty states** : aucune sélection, historique vide, biblio vide → icône + titre + phrase d'aide.

---

## 6. Session 2D — maquette cible

- Onglets de cartes (navigateur) : pilules avec icône carte, état actif or, bouton fermer discret.
- Barre d'outils carte regroupée en segments (Navigation | Acteurs | Outils MJ | Ambiance) avec séparateurs,
  icônes Lucide, infobulles + raccourcis ; état actif or ; bouton « Plan / Table » segmenté.
- Stage carte encadré (`StagePanel`), pill d'échelle/dimensions en bas à gauche, contrôles zoom en bas à droite.
- Fiche objet : carte parchemin centrée, image encadrée, nom en Cinzel, description Alegreya, bouton Fermer Ghost,
  hint « Échap ».
- Bulles de dialogue : fond parchemin, liseré or, ombre douce, pointe fine, nom en Cinzel.
- Bandeau de session (header) : conserver le layout existant, appliquer les nouveaux tokens uniquement.

---

## 7. États & micro-détails

| Composant | Normal | Hover | Actif | Focus | Disabled |
|---|---|---|---|---|---|
| RailButton | fond transparent, texte muted | fond `SURFACE_RAISED` | fond `SURFACE_RAISED` + barre or 3 px | liseré or 1 px | texte faint |
| IconButton | transparent | `SURFACE_RAISED` | `SURFACE_RAISED` + icône or | liseré or | faint |
| AccentButton | fond `#4a3a15`, bord or | éclairci | enfoncé | liseré or | atténué |
| Champ | fond `SURFACE_SUNKEN`, bord hairline | bord `BORDER` | — | bord or 1 px | atténué |
| Onglet | texte muted | texte TEXT | texte or + soulignement 2 px | liseré or | — |

Micro-détails : indicateur « modifié » animé (pulsation douce 1,2 s), transitions hover immédiates (thème),
tooltips avec action ET raccourci (`Ctrl+S` en `KbdLabel`), aucune animation qui rejoue en boucle hors dirty.

---

## 8. Contraintes de non-régression (IMPORTANT)

- **Ne renommer aucun nœud** ni `unique_name_in_owner`. Liste utilisée par les scripts/tests :
  `%BtnBack`, `%TitleInput`, `%MapTitle`, `%BtnSave`, `%BtnImportJson`, `%BtnExportJson`, `%BtnEdit`,
  `%BtnPreview`, `%ModeRow`, `%BtnModeSimple`, `%BtnModeComplex`, `%LblModeHint`, `%LblIoStatus`, `%LblHint`,
  `%EditorPanel`, `%SimpleEditor`, `%MapEditor`, `%LeftScroll`, `%LeftPanel`, `%ToolHost`, `%ToolOptions`,
  `%SnapOption`, `%ActionBar`, `%BtnUndo`, `%BtnRedo`, `%BtnZoomIn`, `%BtnZoomOut`, `%BtnZoomReset`,
  `%BtnMenu`, `%LblZoom`, `%LblStatus`, `%SimpleStage`, `%MapHost`, `%MapHeader`, `%RightTabs`, `%Inspector`,
  `%Outliner`, `%Settings`, `%Library`, `%History`, `%EscMenu`, `%BtnBgImport`, `%BtnBgRemove`,
  `%BtnBgPrompt`, `%SpinCellPixels`, `%ChkShowGrid`, `%LblBgStatus`.
- **Conserver les types** attendus : `%RightTabs` reste un `TabContainer` (ordre des onglets inchangé :
  0 Inspecteur, 1 Calques, 2 Carte, 3 Biblio, 4 Historique), `%ActionBar` un conteneur, boutons = `Button`.
- **Conserver les libellés vérifiés** : `%BtnBgImport` contient « Importer un fond », `%BtnBgPrompt` contient
  « Comment générer », dialogues OK = « Sauvegarder » / « Importer » / « Annuler ».
- **Conserver les APIs publiques** (`_tool_buttons`, `_set_tool`, `open_settings_section`, `has_unsaved_changes`,
  `_status_lbl`, `describe()`, `ui_*` session, etc.).
- Les tests headless existants doivent rester **PASS** (voir §9). Aucun changement de comportement fonctionnel :
  uniquement présentation, structure de conteneurs et style.

---

## 9. Vérification

```powershell
# suite complète (52 tests ; 6 échecs pré-existants hors 2D)
.\scripts\run_tests.ps1

# noyau UI 2D
.\scripts\run_tests.ps1 -Filter '^(ui_2d_|simple_|map_viewer|scene_load|user_flow|session_)'
```

Captures de contrôle (harnais `simple/simple_ia_shot_test.gd` étendu en `ui_2d_shot_test.gd`) :
`docs/screenshots/ui_2d_editor_{edition,selection,fond,preview}.png`, `ui_2d_prompt.png`,
`ui_2d_session.png`, `ui_2d_objet.png`, `ui_2d_editor_1024.png` (fenêtre 1024×700),
+ une capture de non-régression `ui_2d_regression_{menu,hub}.png`.

Critères d'acceptation :
- aucune capture avec emoji dans le chrome, aucun texte < 13 px dans l'éditeur ;
- header/rail/dock/stage/statut alignés sur la maquette §5 ;
- tous les tests existants inchangés/verts ; nouvelles API testées ;
- lisibilité en 1024×700 sans chevauchement ni bouton coupé.

---

## 10. État livré (round 8) — décisions et captures

Le socle et les trois chantiers sont livrés sur `feat/carte-2d-fonds-ia` :

| Chantier | Livré | Tests |
|---|---|---|
| Socle design | polices OFL (Alegreya Sans, Cinzel), **113 icônes Lucide** (ISC), thème additif (`load_steps=63`, 14 nouvelles variations + polish), `UiStyle2D` (API §4 + `pill_panel`/`parchment_panel`/`rail_button`/`segmented_button`/`font_*`), `ui_2d_foundation_test` | PASS 424 |
| Chrome éditeur | header 60 px (fil d'Ariane, titre Cinzel, `%LblDirty`, segmented mode, actions icônes, Enregistrer accent), rail en 2 zones (outils scrollables + Options/Aimantation épinglées), stage `StagePanel` avec bande basse dédiée hint/zoom et pill méta inset 8 px, barre de statut, menu Échap restylé, responsive 1024 (rail auto en icônes 64 px → canvas ~57 %) | `ui_2d_editor_test` PASS |
| Dock droit | inspecteur en cartes de sections (identité, transformation, apparence, interaction…), calques en cartes + icônes d'état, historique timeline + liste de raccourcis, réglages en cartes (Fond IA avec vignette 56 px, pastille de statut, prompt IA scrollable et centré), bibliothèque en tuiles colorées/vignettes, empty states | `ui_2d_panels_test` PASS (128) |
| Session carte | entête de panneau avec pastilles d'état, onglets de cartes en pilules, toolbar regroupée en segments + icônes, stage `StagePanel` + pills info/zoom, fiche objet parchemin 860×600 centrée, bulles parchemin/or, liste de groupe compactée (2 cartes visibles) | `ui_2d_session_test` PASS (114) |
| Canvas carte | badges de lieux en icônes Lucide (message-square/package/dice-5/cloud/zap) avec cache et repli glyphe | `simple_illustrated_map_test` PASS (159) |

Décisions prises pendant l'intégration :
- **Onglets du dock en icônes seules** : 5 onglets icône+libellé ne tiennent pas dans un dock de 280-340 px même avec une icône clampée à 20 px (mesure : 413 px). Les libellés vivent dans les infobulles + l'en-tête interne de chaque panneau ; `TabContainer` et l'ordre des onglets sont conservés pour les tests.
- **Clamp des icônes d'onglet** : la TabBar interne d'un `TabContainer` ne lit pas `TabBar/constants/icon_max_width` en Godot 4.7 ; il faut `TabContainer/constants/icon_max_width` (20), sinon les SVG 48 px débordent.
- **Bande basse du stage** : hint et zoom sont sortis du canvas (bande de 42 px) pour ne jamais recouvrir l'illustration ; la pill méta flottante est masquée en aperçu.
- **Responsive** : sous 1180 px, le rail passe automatiquement en icônes seules (64 px) et le dock reste ≥ 240 px, ce qui rend la carte majoritaire à 1024×700.

Captures de référence (harnais `game/scripts/tests/ui_2d_shot_test.gd`, 1600×900 sauf mention) :

| Capture | Contenu |
|---|---|
| `ui_2d_editor.png` | éditeur complet, carte illustrée, mode édition |
| `ui_2d_editor_selection.png` | lieu sélectionné + inspecteur |
| `ui_2d_editor_fond.png` | réglages « Fond de carte (IA) » |
| `ui_2d_editor_calques.png` / `_biblio.png` / `_historique.png` | panneaux du dock |
| `ui_2d_prompt.png` / `ui_2d_prompt_1024.png` | dialogue d'aide au prompt IA |
| `ui_2d_preview.png` | aperçu lecture seule (chrome d'édition masqué) |
| `ui_2d_editor_1024.png` | responsive 1024×700 (rail icônes) |
| `ui_2d_session.png` / `ui_2d_session_1280.png` | session MJ carte illustrée |
| `ui_2d_objet.png` | fiche objet parchemin |
| `ui_2d_regression_menu.png` / `_hub.png` | non-régression du thème global |

Comparaison avant/après : les captures `carte_2d_ia_*.png` (round 7) montrent l'état Godot par défaut ; `ui_2d_*.png` montrent la refonte.

**Avant / après (éditeur, même carte `demo-valbois-illustre`) :**

![Avant — éditeur Godot par défaut](../docs/screenshots/carte_2d_ia_editeur.png)
*Avant (round 7) : thème Godot par défaut, emojis, header plat, dock peu hiérarchisé.*

![Après — éditeur Atelier](../docs/screenshots/ui_2d_editor.png)
*Après (round 8) : header structuré, rail d'outils, stage encadré, statut, dock en cartes, icônes Lucide.*

**Galerie :**

![Panneau Calques](../docs/screenshots/ui_2d_editor_calques.png)
*Calques : recherche, cartes de calques, icônes d'état, empty states.*

![Panneau Bibliothèque](../docs/screenshots/ui_2d_editor_biblio.png)
*Biblio : tuiles en pastilles, marqueurs en icônes, décors en vignettes.*

![Réglages Fond de carte (IA)](../docs/screenshots/ui_2d_editor_fond.png)
*Réglages : carte « Fond de carte (IA) » avec vignette, statut et actions.*

![Inspecteur d'un lieu](../docs/screenshots/ui_2d_editor_selection.png)
*Inspecteur : sections en cartes, champs alignés, interaction éditable.*

![Aperçu lecture seule](../docs/screenshots/ui_2d_preview.png)
*Aperçu : chrome d'édition masqué, carte plein cadre.*

![Responsive 1024](../docs/screenshots/ui_2d_editor_1024.png)
*1024×700 : rail en icônes, carte majoritaire, aucun contrôle coupé.*

![Session MJ](../docs/screenshots/ui_2d_session.png)
*Session : entête + pastilles d'état, toolbar en segments, stage encadré.*

![Fiche objet](../docs/screenshots/ui_2d_objet.png)
*Fiche objet parchemin, image encadrée, description et pied « Échap/Fermer ».*

![Dialogue prompt IA](../docs/screenshots/ui_2d_prompt.png)
*Dialogue d'aide au prompt IA : prompt copiable + recommandations, scrollable.*

![Non-régression menu](../docs/screenshots/ui_2d_regression_menu.png)
*Non-régression : le thème global (polices/icônes) profite aussi au menu.*

Limites assumées : l'aperçu n'affiche pas les pills d'édition (volontaire) ; les emoji de **contenu** (marqueurs, catégories de lieux, icônes de hub) restent inchangés ; la taille du dialogue prompt est bornée à ≥ 1024 px de large (en dessous, il scrolle) ; les onglets du dock se découvrent par infobulle (pas de libellé permanent).

---

*OpenQuest JDR — charte UI carte 2D, round 8.*
