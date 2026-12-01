extends Node

# ---------------------------------------------------------------------------
# Palette « grimoire » — inspiration jeu de rôle sur table
# ---------------------------------------------------------------------------
# Encre indigo pour les fonds (parchemin encré), or antique pour l'accent
# principal, sceau de cire pour le danger, vert-de-gris pour la réussite,
# bleu arcanique pour l'enquête. Contraste plus marqué qu'une simple gamme
# brun/or, et chaque teinte a un rôle unique.

const BG_DARK: Color = Color("14111c")      # fond de page (encre)
const BG_CARD: Color = Color("221d2f")      # carte / panneau
const BG_INPUT: Color = Color("171320")     # champ de saisie
const BORDER: Color = Color("3c3252")       # bordure
const GOLD: Color = Color("c9a44c")         # or antique (accent)
const GOLD_LIGHT: Color = Color("f2d98a")   # or clair (titres)
const TEXT: Color = Color("f6eeda")         # parchemin
const TEXT_MUTED: Color = Color("c3b4a1")   # parchemin estompé
const DANGER: Color = Color("b23a48")       # sceau de cire
const SUCCESS: Color = Color("4e9e8a")      # vert-de-gris
const INVESTIGATION_ACCENT: Color = Color("8296d8")  # bleu arcanique
const ONESHOT_ACCENT: Color = Color("4e9e8a")
const BOT_ACCENT: Color = Color("8fd2ea")

# ---------------------------------------------------------------------------
# Jetons de session (console MJ)
# ---------------------------------------------------------------------------
# GOLD servait à la fois d'accent interactif et de signal « il faut agir ».
# Les deux rôles sont maintenant séparés : ACCENT pour la sélection et les
# éléments actifs, ALERT pour ce qui réclame l'attention du MJ.

const ACCENT: Color = GOLD
const ACCENT_LIGHT: Color = GOLD_LIGHT
const ALERT: Color = Color("d9743f")
const ALERT_SOFT: Color = Color("f0ae7a")

## Fonds : le parchemin sombre passe du plus profond (scène) au plus clair (carte).
const SURFACE_DEEP: Color = Color("0d0b12")
const SURFACE_DOCK: Color = Color("1b1726")
const SURFACE_RAISED: Color = Color("2b2440")
const HAIRLINE: Color = Color("2c2540")

# ---------------------------------------------------------------------------
# Typographie — 3 niveaux max pour les titres
# ---------------------------------------------------------------------------
const FONT_SIZE_H1: int = 24      # Titre de page
const FONT_SIZE_H2: int = 20      # Titre de section / panel
const FONT_SIZE_H3: int = 16      # Titre de sous-section
const FONT_SIZE_BODY: int = 16    # Texte courant
const FONT_SIZE_CAPTION: int = 14 # Légende, métadonnées
const FONT_SIZE_MICRO: int = 12   # Détails techniques

# ---------------------------------------------------------------------------
# Boutons — 3 hauteurs standard
# ---------------------------------------------------------------------------
const BTN_HEIGHT_CTA: int = 48       # Action principale (Lancer, Envoyer)
const BTN_HEIGHT_STANDARD: int = 40  # Action secondaire
const BTN_HEIGHT_COMPACT: int = 32   # Outil compact (dés, zoom)

# ---------------------------------------------------------------------------
# HUD joueur immersif — sorties du codage en dur des scènes
# ---------------------------------------------------------------------------
const HUD_TITLE: Color = Color("f6eeda")
const HUD_TURN: Color = Color("f2d98a")
const HUD_HERO_SUB: Color = Color("c3b4a1")
const HUD_HP: Color = Color("e06070")
const DANGER_SEP: Color = Color("5a2028")

## Couleurs d'auteur du journal — un rôle, une teinte.
const LOG_GM: Color = GOLD_LIGHT
const LOG_NPC: Color = Color("b9a0dc")
const LOG_PLAYER: Color = Color("8fcbb6")
const LOG_BOT: Color = BOT_ACCENT
const LOG_DICE: Color = ALERT_SOFT
const LOG_SYSTEM: Color = TEXT_MUTED

# ---------------------------------------------------------------------------
# Palette des overlays de carte (minimap, carte du monde, brouillard, dialogues)
# ---------------------------------------------------------------------------
# Historiquement codées en dur dans chaque overlay. Valeurs figées à l'identique
# lors de la tokenisation : toute la charte des overlays se change ICI.

## Panneaux et voiles
const MAP_PANEL_BG: Color = Color(0.04, 0.035, 0.03, 0.92)        # fond carte du monde
const MAP_PANEL_BG_SOFT: Color = Color(0.03, 0.03, 0.035, 0.62)   # panneau « Sorties »
const MAP_PANEL_BG_DEEP: Color = Color(0.03, 0.03, 0.045, 0.82)   # fond minimap
const MAP_HELP_BG: Color = Color(0.04, 0.04, 0.05, 0.94)          # pavé d'aide
const MAP_SCRIM: Color = Color(0.02, 0.02, 0.02, 0.45)            # voile derrière un bandeau
const MAP_FOOTER_BG: Color = Color(0.0, 0.0, 0.0, 0.45)           # bandeau pied de carte
const MAP_FADE_CLEAR: Color = Color(0, 0, 0, 0)                   # fondu transparent

## Bordures
const MAP_GOLD_BORDER: Color = Color(0.85, 0.72, 0.42, 0.8)
const MAP_GOLD_BORDER_SOFT: Color = Color(0.85, 0.72, 0.42, 0.7)
const MAP_BORDER_BASE: Color = Color(0.08, 0.07, 0.06, 0.9)
const MAP_BORDER_HOVER: Color = Color(0.85, 0.93, 1.0, 0.95)
const MAP_BORDER_CURRENT: Color = Color(1.0, 0.88, 0.45, 1.0)

## Textes
const MAP_TEXT_TITLE: Color = Color(0.98, 0.9, 0.66)
const MAP_TEXT_FOOT: Color = Color(1.0, 0.9, 0.62)
const MAP_TEXT_WARM: Color = Color(1.0, 0.93, 0.75, 0.95)
const MAP_TEXT_WARM_FLAT: Color = Color(1.0, 0.93, 0.75)
const MAP_TEXT_ZONE_TITLE: Color = Color(1.0, 0.9, 0.65)
const MAP_TEXT_ZONE_NEW: Color = Color(0.7, 0.88, 1.0)
const MAP_TEXT_BODY: Color = Color(0.9, 0.86, 0.72, 0.9)
const MAP_TEXT_BRIGHT: Color = Color(1.0, 0.95, 0.82)
const MAP_TEXT_COOL: Color = Color(0.85, 0.9, 1.0, 0.9)
const MAP_TEXT_HINT: Color = Color(0.9, 0.86, 0.74, 0.8)
const MAP_TEXT_MUTED: Color = Color(0.85, 0.8, 0.7, 0.8)
const MAP_TEXT_LEGEND: Color = Color(0.88, 0.85, 0.75)
const MAP_TEXT_LEGEND_DIM: Color = Color(0.7, 0.68, 0.62)
const MAP_TEXT_DIM: Color = Color(0.55, 0.52, 0.48)

## Zones, sols et eau (légendes, minimap, carte du monde)
const MAP_ZONE_UNKNOWN: Color = Color(0.12, 0.12, 0.14, 0.95)
const MAP_ZONE_UNKNOWN_FLAT: Color = Color(0.12, 0.12, 0.14)
const MAP_ZONE_KNOWN: Color = Color(0.28, 0.40, 0.24)
const MAP_GROUND_GRASS: Color = Color(0.33, 0.45, 0.25)
const MAP_GROUND_DIRT: Color = Color(0.46, 0.36, 0.25)
const MAP_GROUND_STONE: Color = Color(0.55, 0.52, 0.46)
const MAP_GROUND_SAND: Color = Color(0.86, 0.76, 0.56)
const MAP_GROUND_SNOW: Color = Color(0.88, 0.91, 0.96)
const MAP_WATER: Color = Color(0.20, 0.42, 0.60)

## Repères, liens et tokens
const MAP_PIN_GOLD: Color = Color(1.0, 0.9, 0.5)
const MAP_PIN_DARK: Color = Color(0.15, 0.12, 0.08)
const MAP_LINK: Color = Color(0.98, 0.82, 0.35, 0.8)
const MAP_LINK_SOFT: Color = Color(0.98, 0.82, 0.35, 0.4)
const MAP_MARKER_DARK: Color = Color(0.16, 0.12, 0.08, 0.95)
const MAP_MARKER_SHADOW: Color = Color(0.14, 0.10, 0.07, 0.9)
const MAP_TOKEN_GOLD: Color = Color(0.95, 0.82, 0.45)
const MAP_TOKEN_ENEMY: Color = Color(0.9, 0.35, 0.28)
const MAP_TOKEN_SHADOW: Color = Color(0.0, 0.0, 0.0, 0.7)
const MAP_TOKEN_RING: Color = Color(1.0, 1.0, 1.0, 0.9)
const MAP_WASH: Color = Color(1, 1, 1, 0.05)

## Ombres portées
const MAP_SHADOW: Color = Color(0, 0, 0, 0.45)
const MAP_SHADOW_SOFT: Color = Color(0, 0, 0, 0.55)
const MAP_SHADOW_STRONG: Color = Color(0, 0, 0, 0.85)
const MAP_SHADOW_DENSE: Color = Color(0, 0, 0, 0.9)

## Overlay de dialogue (portrait MJ/PNJ)
const DIALOGUE_DIM: Color = Color(0.05, 0.03, 0.02, 0.28)
const DIALOGUE_DIM_SOFT: Color = Color(0.05, 0.03, 0.02, 0.10)
const DIALOGUE_BOX_BG: Color = Color(0.14, 0.10, 0.07, 0.94)
const DIALOGUE_PLATE_BG: Color = Color(0.18, 0.13, 0.08, 1.0)

static func get_bbcode_color(c: Color) -> String:
	return c.to_html(false)

## Teinte de l'auteur d'une entrée de journal, par type.
static func log_color(entry_type: String) -> Color:
	match entry_type:
		"gm":
			return LOG_GM
		"npc":
			return LOG_NPC
		"bot":
			return LOG_BOT
		"dice":
			return LOG_DICE
		"system":
			return LOG_SYSTEM
		_:
			return LOG_PLAYER
