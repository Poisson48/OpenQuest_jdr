# Rapport UI/UX — Éditeur de carte 2D vs référence éditeur 3D

> **Date** : 1er décembre 2026 · **Périmètre** : interface de l'éditeur de carte 2D
> (mode « simple ») et panneau carte de la session, comparés à la barre de qualité
> de l'éditeur de battlemap 3D (`map_complex_editor.gd`).
>
> **État de référence** : l'UI 2D récente est la refonte **« Atelier »** de la
> branche `feat/carte-2d-fonds-ia` (worktree `D:\git\OpenQuest_jdr_2d`, commits
> `8333c63`, `026471a`, `9767256`, `b4428f0`). Sur la branche courante
> `feat/carte-2.5d-editeur`, le même éditeur en est encore au squelette historique
> (956 lignes, UI Godot par défaut) — voir [BILAN_ETAT_CARTE_2D.md](BILAN_ETAT_CARTE_2D.md)
> §1 pour le problème d'intégration de branches.
>
> Charte de référence : [UI_2D_CHARTE.md](../D:/git/OpenQuest_jdr_2d/docs/UI_2D_CHARTE.md)
> (worktree 2D). Contributeurs : audit `audit-uiux-editeur`.

---

## 1. Synthèse exécutive

La refonte « Atelier » a comblé l'essentiel de l'écart avec l'éditeur 3D :
typographie, icônes, hiérarchie, densité, empty states, raccourcis, presse-papiers
et politiques de sauvegarde sont désormais au niveau — et **supérieurs** au 3D sur
la qualité perçue (92 % vs 72 %). L'écart global est passé d'environ **40 points à
~10 points** (2D ≈ 78 % vs 3D ≈ 88 %).

Il reste **trois pièces manquantes structurelles** (minimap, panneaux flottants,
recherche dans la bibliothèque) et une faiblesse de **feedback de manipulation**
(survol d'élément, fantôme de pose, poignées visuelles). Une fois ces points
franchis, la 2D atteint ~88-90 % — avec un atout stratégique : le socle
`UiStyle2D` est la meilleure base disponible pour refondre à son tour le chrome
du 3D (encore émaillé d'emoji).

**Note de convergence importante** : sur deux axes, la 2D a déjà *dépassé* la
référence 3D — la qualité visuelle du chrome (charte + polices OFL + 113 icônes
Lucide + zéro emoji) et le parcours bout-en-bout (indicateur « modifié »,
politiques de sauvegarde, barre de statut IO). L'objectif « s'approcher de
l'éditeur 3D » doit donc se lire « rattraper sa richesse fonctionnelle »,
pas « copier son apparence ».

---

## 2. Verdict de maturité par axe

Notation rapportée à la barre de l'éditeur 3D (colonne « Réf. 3D »).

| Axe | 2D Atelier | Réf. 3D | Commentaire |
|---|---|---|---|
| Outils peinture / sélection / zones | **65 %** | 95 % | 18 outils (tokens, effets, zones rondes/rect/polygones, templates) — mais pas de poignées resize/rotate ni d'aimantation fine |
| Bibliothèque d'assets | **70 %** | 90 % | vignettes, import d'images, templates… **mais sans recherche/filtres/favoris** |
| Inspecteur de propriétés | **85 %** | 90 % | cartes de sections + liens d'éléments éditables — plus clair que le 3D |
| Undo / redo | **92 %** | 95 % | deltas + transactions + presse-papiers + timeline d'historique |
| Raccourcis clavier | **85 %** | 90 % | parité atteinte (Ctrl+A/C/X/V/D/G, flèches…) et **affichés** dans Échap |
| Zoom / pan / **minimap** | **55 %** | 95 % | zoom pills OK, **minimap absente** |
| Feedback visuel | **65 %** | 90 % | hints + pills, survol de lieux ; pas de survol d'élément (nom/verrou) ni de fantôme de pose |
| Panneaux flottants / repliables | **72 %** | 90 % | dock impeccable mais **fixe** ; le 3D a les palettes façon Blender |
| Aides & états vides | **82 %** | 85 % | empty states partout, aide prompt IA, raccourcis dans Échap ; pas de dialogue d'aide guidé |
| Templates / presets | **78 %** | 90 % | templates sélection→pose + fonds IA ; pas de génération 1 clic ni presets d'ambiance |
| Qualité perçue (thème / typo / icônes / a11y) | **92 %** | 72 % | **la 2D dépasse la 3D** : charte, polices OFL, 113 icônes Lucide, zéro emoji |
| Parcours bout-en-bout | **88 %** | 85 % | dirty indicator, politiques de sauvegarde, barre de statut IO — **la 2D dépasse la 3D** |
| **GLOBAL** | **≈ 78 %** | **≈ 88 %** | écart réduit à ~10 points |

---

## 3. Ce que le 3D a et que l'Atelier 2D n'a pas (à rattraper)

| Manque 2D | Preuve d'absence (2D) | Preuve 3D | Gravité |
|---|---|---|---|
| **Minimap** cliquable | aucun `minimap` dans `game/scripts/maps/simple/` (grep = 0) | `map_editor_minimap.gd` (217 l., survol, rect viewport, aperçu terrain :28-34,108-141) ; câblage `map_complex_editor.gd:673-687` + réglage `show_minimap` (`map_editor_parametres.gd:714`) | **Haute** |
| **Panneaux flottants / redimensionnables / repliables** | aucun `DraggablePalette`/`floating` (grep = 0) ; layout fixe header/rail/dock/statut (`UI_2D_CHARTE.md:132-149`) | `draggable_palette.gd:68-112` (drag barre de titre + poignée) ; palettes repliables aux raccourcis N/B/S (`map_complex_editor.gd:1444-1524`) | **Haute** |
| **Recherche + filtres dans la biblio** | `simple_library_panel.gd` : catégories (`:242-255`) mais aucun champ de recherche | `map_editor_library_panel.gd:25,35,104-124` (`asset_search`, filtres, reset, empty state « Aucun objet » :93-99) | **Haute** |
| **Volant d'outils + outils épinglés/récents** | rail fixe uniquement (`_populate_tools` `simple_map_editor.gd:632-664`) | `map_complex_editor.gd:1893-1994` (« Plus d'outils (A) », épinglage max 3, récents) | Moyenne |
| **Survol d'élément** (contour + nom + 🔒) | `interactive_map.gd:412-414` (case surlignée) + survol des lieux seulement | `map_editor_overlay.gd:164-189` (contour, étiquette nom, avertissement verrou) | Moyenne |
| **Aimantation fine** (extrémités de murs, modules) | modes case/seulement (`simple_map_editor.gd:665-677`) | `map_editor_construction.gd:202-230` (snapping extrémités, coins L/T) | Moyenne (contexte 3D) |
| **Dialogue d'aide guidé / onboarding** | raccourcis listés dans le menu Échap (`map_editor_esc_menu.gd:58`) + aide prompt IA | `_help_dialog` complet `map_complex_editor.gd:1644-1673`, bouton « ? » `:964`, `_open_help` `:4041` | Moyenne |
| **Fantôme de pose / aperçu avant clic** | pose directe (`_place_prop` `simple_map_editor.gd:1943`) | preview au drag + aimantation (`map_editor_overlay.gd:210`, `map_editor_edit_ops.gd:177-323`) | Moyenne |
| **i18n (`tr()`)** | aucun `tr()` dans `maps/` ni `ui/` (seulement `main_menu.gd`, `hub.gd`, pooling) | idem — **écart partagé par les deux** | Moyenne |
| **Vue joueur dans l'éditeur** | mode Aperçu readonly externe (`map_viewer.gd`) | bouton « 👁 Vue joueur » (`map_complex_editor.gd:956-961,5071-5087`) | Faible |
| **Duplication de shell** | `simple_map_editor.gd` réimplémente `_bind_ui`/`_populate_tools`/`_rebuild_tool_options`/`_unhandled_input` (`docs/refactor/AUDIT_EDITEUR_CARTE.md:302`) | — | Dette structurelle |

---

## 4. Ce que l'Atelier 2D a et que le 3D n'a pas (à préserver / rétroporter)

| Atout 2D | Preuves | Côté 3D |
|---|---|---|
| **Socle design complet** : jetons de couleur, typographie Cinzel/Alegreya Sans (OFL), 113 icônes Lucide (ISC), helpers `UiStyle2D` (icon/card/section/kbd/status_pill/empty_state/style_dialog…) | `ui_style_2d.gd:16-44` (jetons), `:59-337` (API), `UI_2D_CHARTE.md:28-76` | 3D : emojis dans les outils (`map_editor_tools.gd:78-295`), icônes SVG seulement pour la palette v2 |
| **Charte + non-régression visuelle** : critères d'acceptation (aucun emoji dans le chrome, aucun texte < 13 px, lisible en 1024×700), captures de contrôle, tests UI headless | `UI_2D_CHARTE.md:240-244`, `game/scripts/tests/ui_2d_shot_test.gd` (264 l.) | aucune charte équivalente pour le 3D |
| **Fond de carte IA** : import d'image de fond, prompt IA avec aide copiable, vignette 56 px, pixels/case + grille réglables | `simple_map_editor.gd:263-377`, `simple_settings_panel.gd:9,76,234` | absent (fond = image de basique `map_complex_editor.gd:5128`) |
| **Politiques de sauvegarde** : manuel / à chaque changement / intervalle | `map_editor_esc_menu.gd:15-19,46-57` | absent |
| **Indicateur « modifié » fonctionnel** + garde anti-perte | `has_unsaved_changes` → `doc.is_dirty()` (`simple_map_editor.gd:249-250,274,307`), label `%LblDirty` animé | pas de dirty indicator en 3D |
| **Barre de statut IO/erreur** dédiée | `last_io_error` `:257`, `_refresh_status_bar` `:1339` | `_set_status` seul |
| **Templates par sélection** avec remapping de groupes et alignement cellule | `simple_map_editor.gd:1504-1669` | templates simples (`map_editor_templates.gd`) |
| **Liens entre éléments** + overlay dédié (flèches orientées) + annulation contextuelle | `_place_element_link` `:1993`, `simple_link_overlay.gd`, Échap `:2335-2336` | liens zones→cartes seulement |
| **Session 2D soignée** : fiche objet parchemin 860×600, bulles parchemin/or, toolbar segmentée, pills d'état | `UI_2D_CHARTE.md:176-186,257` | session commune sans ce polish narratif |
| **Responsive assumé** : rail auto-compact 64 px sous 1180 px, dock ≥ 240 px | `set_rail_compact` `simple_map_editor.gd:157-195`, `UI_2D_CHARTE.md:264` | `_apply_responsive_layout` `map_complex_editor.gd:1216` — parité |

---

## 5. Parcours clés et points de friction

| Parcours | 2D Atelier | Points de friction restants |
|---|---|---|
| Créer une carte de zéro | header clair (fil d'Ariane, titre Cinzel, ● modifié), fond IA pour partir d'une illustration | pas de modèle de démarrage ni d'état vide « première carte » avec actions |
| Peupler | biblio : tuiles en pastilles, marqueurs en icônes, décors en vignettes importables, templates | **pas de recherche** dans les décors ; pas de favoris ; pas de fantôme avant pose |
| Éditer finement | inspecteur en cartes, liens, groupes, Ctrl+C/X/V/D, flèches | pas de poignées visuelles resize/rotate (inspecteur seulement) |
| Sauvegarder | Ctrl+S + bouton accent + politiques auto + statut IO | — (parfait) |
| Se repérer sur une grande carte | zoom pills, hint outil | **pas de minimap** |
| Session MJ / joueurs | toolbar segmentée, fiche objet, bulles, transitions | — (meilleure que la 3D) |

---

## 6. Roadmap priorisée

### Quick wins (1-2 h chacun)
1. **Recherche + filtre « Tous » dans la Biblio** : recopier le mécanisme `asset_search` de `map_editor_library_panel.gd:25,104-124` (le branchage `refresh_assets_pressed` est déjà prévu côté éditeur).
2. **Survol d'élément** dans `interactive_map.gd` (contour + nom + verrou), calquer `map_editor_overlay.gd:164-189` — `hover_cell` existe déjà (`interactive_map.gd:412-414`).
3. **Fantôme de pose** des décors/marqueurs avant clic (aperçu à la position du curseur).
4. **Tooltip undo « Annuler : %s »** façon `map_complex_editor.gd:4692` (le document expose déjà les libellés d'historique).

### Chantiers moyens (1-2 j chacun)
1. **Minimap 2D** : `map_editor_minimap.gd` est document-based et dessine déjà `prop/area/marker` (`:13-26`) — port quasi direct + réglage `show_minimap`.
2. **Palettes flottantes / repliables** : porter `draggable_palette.gd` et les raccourcis N/B/S (`map_complex_editor.gd:1444-1524`) sur le dock droit Atelier.
3. **Volant d'outils + épinglés/récents** : porter `_open_flyout`/`_on_flyout_pinned` (`map_complex_editor.gd:1893-1994`) en s'appuyant sur `UiStyle2D.tool_icon`.
4. **Aide guidée** : dialogue « ? » sur le modèle `map_complex_editor.gd:1644-1673`, adapté aux 18 outils 2D + fond IA.

### Refontes (structurelles)
1. **Unifier le shell éditeur** : extraire `editor_shell_shared.gd` (`docs/refactor/AUDIT_EDITEUR_CARTE.md:302` estime 400-500 l. factorisables) — le 3D hériterait alors automatiquement des acquis Atelier.
2. **Rétroporter le socle Atelier vers le 3D** : `UiStyle2D` + icônes + charte remplacent les emojis de `map_editor_tools.gd:78-295` ; le 3D gagnerait ~20 points sur l'axe qualité perçue.
3. **i18n des deux éditeurs** : `tr()` + catalogues FR/EN (`locale_settings.gd` est déjà branché) — seul axe commun encore à zéro.
4. **Édition fine sans inspecteur** : poignées visuelles resize/rotate 2D (port léger de `map_editor_edit_ops.gd:177-323`).

---

## 7. Conclusion

L'Atelier 2D n'est plus un prototype graphique : c'est une interface d'atelier
cohérente, dense et lisible, qui bat la référence 3D sur le soin visuel et le
parcours de sauvegarde. Les trois manques structurels (minimap, panneaux
flottants, recherche biblio) et le feedback de manipulation sont des chantiers
bornés et documentés — pas des inconnues. La trajectoire recommandée n'est donc
pas « rattraper le 3D » mais **converger** : finir les pièces manquantes 2D,
puis faire descendre le socle `UiStyle2D` dans le chrome du 3D pour un seul
langage visuel produit.
