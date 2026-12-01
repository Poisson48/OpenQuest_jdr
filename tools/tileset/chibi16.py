"""Dessin procédural de personnages chibi 16x32 (carte 2D simple).

Cible visuelle : RPG Maker / Pokémon DS. Chaque sprite est construit pixel par
pixel (formes pleines), puis un contour 1 px sombre est ajouté automatiquement
autour de la silhouette. Les personnages sont dessinés en 4 directions :
``down`` (visage), ``up`` (dos), ``left`` et ``right`` (profils, ``right`` est
le miroir exact de ``left``).

Palette : ``quest_palette.py`` est la source de vérité. Les nuances d'ombre et
de lumière sont des **mélanges déterministes** de couleurs de la palette
(``darker`` / ``lighter``) : aucune couleur n'est codée en dur ici, et le
générateur vérifie que l'atlas ne contient que des couleurs de la palette ou de
ces dérivés documentés.
"""

from __future__ import annotations

import os
import sys
from dataclasses import dataclass
from typing import Dict, Optional, Tuple

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import quest_palette as qp  # noqa: E402

W, H = 16, 32
DIRECTIONS = ("down", "left", "right", "up")
FRAMES = 3

RGB = Tuple[int, int, int]

# ---------------------------------------------------------------------------
# Couleurs : palette + dérivés déterministes (mélanges documentés)
# ---------------------------------------------------------------------------
_DERIVED: set = set()


def hexc(value: str) -> RGB:
    r, g, b = qp.hex_to_rgb(value)[:3]
    return (r, g, b)


def mix(a: RGB, b: RGB, t: float) -> RGB:
    t = max(0.0, min(1.0, t))
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))  # type: ignore[return-value]


def darker(color: RGB, t: float = 0.32) -> RGB:
    out = mix(color, hexc(qp.OUTLINE), t)
    _DERIVED.add(out)
    return out


def lighter(color: RGB, t: float = 0.26) -> RGB:
    out = mix(color, hexc(qp.PARCHMENT), t)
    _DERIVED.add(out)
    return out


def derived_colors() -> set:
    """Couleurs dérivées utilisées (pour l'assertion de palette)."""
    return set(_DERIVED)


OUTLINE = hexc(qp.OUTLINE)
SKIN = hexc(qp.SKIN_BASE)
SKIN_L = hexc(qp.SKIN_LIGHT)
SKIN_D = hexc(qp.SKIN_DARK)
WHITE = hexc(qp.CLOTH_WHITE)
GOLD = hexc(qp.GOLD)
METAL = hexc(qp.METAL_BASE)
METAL_L = hexc(qp.METAL_LIGHT)
METAL_D = hexc(qp.METAL_DARK)
WOOD = hexc(qp.WOOD_MID)
WOOD_L = hexc(qp.WOOD_LIGHT)
WOOD_D = hexc(qp.WOOD_DARK)


def palette_base() -> set:
    """Couleurs de la palette canonique (valeurs hex -> RGB)."""
    return {hexc(v) for v in qp.PALETTE.values()}


# ---------------------------------------------------------------------------
# Géométrie du chibi (coordonnées locales à la frame 16x32)
# ---------------------------------------------------------------------------
#: tête de face / de dos : {ligne: (x0, x1)} (inclus)
HEAD_FRONT = ((3, 5, 10), (4, 4, 11), (5, 3, 12), (6, 3, 12), (7, 3, 12),
              (8, 3, 12), (9, 3, 12), (10, 3, 12), (11, 4, 11), (12, 5, 10))
#: tête de profil (tournée vers la gauche) : {ligne: (x0, x1)}
HEAD_SIDE = ((3, 6, 9), (4, 5, 10), (5, 4, 11), (6, 4, 12), (7, 4, 12),
             (8, 4, 12), (9, 4, 12), (10, 4, 12), (11, 4, 11), (12, 5, 11))

TORSO_TOP = 14
BELT_ROW = 20
FOOT_ROW = 30  # dernière ligne de bottes (le contour occupe la ligne 31)


class Canvas:
    """Petit canevas pixel RGBA (dict creux) avec contour automatique."""

    __slots__ = ("px",)

    def __init__(self) -> None:
        self.px: Dict[Tuple[int, int], RGB] = {}

    # -- primitives ---------------------------------------------------------
    def put(self, x: int, y: int, color: Optional[RGB]) -> None:
        if color is not None and 0 <= x < W and 0 <= y < H:
            self.px[(x, y)] = color

    def row(self, y: int, x0: int, x1: int, color: Optional[RGB]) -> None:
        for x in range(x0, x1 + 1):
            self.put(x, y, color)

    def col(self, x: int, y0: int, y1: int, color: Optional[RGB]) -> None:
        for y in range(y0, y1 + 1):
            self.put(x, y, color)

    def rect(self, x0: int, y0: int, x1: int, y1: int, color: Optional[RGB]) -> None:
        for y in range(y0, y1 + 1):
            self.row(y, x0, x1, color)

    def erase(self, x0: int, y0: int, x1: int, y1: int) -> None:
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                self.px.pop((x, y), None)

    # -- contour ------------------------------------------------------------
    def outline(self, color: RGB = OUTLINE) -> None:
        """Ajoute un contour 1 px (4-voisinage) autour de la silhouette."""
        filled = set(self.px)
        add = set()
        for x, y in filled:
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                q = (x + dx, y + dy)
                if q not in filled and 0 <= q[0] < W and 0 <= q[1] < H:
                    add.add(q)
        for q in add:
            self.px[q] = color

    # -- sortie -------------------------------------------------------------
    def to_image(self) -> Image.Image:
        img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        px = img.load()
        for (x, y), color in self.px.items():
            px[x, y] = (color[0], color[1], color[2], 255)
        return img


# ---------------------------------------------------------------------------
# Spécifications des personnages
# ---------------------------------------------------------------------------
@dataclass
class Character:
    id: str
    keywords: Tuple[str, ...]
    hair: RGB
    cloth: RGB
    trim: RGB
    pants: RGB
    boots: RGB
    hair_style: str = "short"            # short | long | ponytail
    hat: str = "none"                    # none|straw|cap|helmet|helm_full|hood
    hat_color: Optional[RGB] = None
    hat_accent: Optional[RGB] = None
    beard: bool = False
    apron: Optional[RGB] = None
    weapon: str = "none"                 # none|pitchfork|spear|staff|hammer|sword|dagger|basket
    back: str = "none"                   # none|cape|shield|backpack
    veil: bool = False
    mask: bool = False
    scarf: Optional[RGB] = None
    armor: bool = False
    cape_color: Optional[RGB] = None
    tunic_bottom: int = 21               # bas de tunique (21 = court, 23 = robe)
    skin: RGB = SKIN


def _palette(s: Character) -> Dict[str, RGB]:
    """Résout la rampe de couleurs d'un personnage (palette + dérivés)."""
    hat_c = s.hat_color or s.trim
    accent = s.hat_accent or s.trim
    pal: Dict[str, RGB] = {
        "outline": OUTLINE,
        "skin": s.skin,
        "skin_l": SKIN_L if s.skin == SKIN else lighter(s.skin, 0.22),
        "skin_d": SKIN_D if s.skin == SKIN else darker(s.skin, 0.28),
        "hair": s.hair,
        "hair_d": darker(s.hair, 0.34),
        "hair_l": lighter(s.hair, 0.26),
        "mouth": darker(s.skin, 0.42),
        "cloth": s.cloth,
        "cloth_d": darker(s.cloth, 0.30),
        "cloth_l": lighter(s.cloth, 0.28),
        "trim": s.trim,
        "trim_d": darker(s.trim, 0.34),
        "pants": s.pants,
        "pants_d": darker(s.pants, 0.30),
        "boots": s.boots,
        "boots_d": darker(s.boots, 0.28),
        "hat": hat_c,
        "hat_d": darker(hat_c, 0.30),
        "hat_l": lighter(hat_c, 0.28),
        "accent": accent,
        "accent_d": darker(accent, 0.28),
        "cape": s.cape_color or s.trim,
        "gold": GOLD,
        "white": WHITE,
        "metal": METAL,
        "metal_l": METAL_L,
        "metal_d": METAL_D,
        "wood": WOOD,
        "wood_l": WOOD_L,
        "wood_d": WOOD_D,
    }
    if s.apron is not None:
        pal["apron"] = s.apron
        pal["apron_d"] = darker(s.apron, 0.26)
    return pal


# ---------------------------------------------------------------------------
# Pièces du corps
# ---------------------------------------------------------------------------
def _torso_span(direction: str) -> Tuple[int, int]:
    return (4, 11) if direction in ("down", "up") else (4, 10)


def draw_legs(cv: Canvas, pal: Dict[str, RGB], s: Character, d: str, f: int) -> None:
    leg_top = s.tunic_bottom + 1
    if d in ("down", "up"):
        cv.row(leg_top, 4, 11, pal["pants"])
        if f == 0:
            legs = ((4, FOOT_ROW, 0), (9, FOOT_ROW, 0))
        elif f == 1:
            legs = ((4, FOOT_ROW - 2, -1), (9, FOOT_ROW, 0))
        else:
            legs = ((4, FOOT_ROW, 0), (9, FOOT_ROW - 2, 1))
        for x0, bottom, dx in legs:
            cv.rect(x0 + dx, leg_top + 1, x0 + 2 + dx, bottom - 3, pal["pants"])
            if x0 < 8:
                bx0, bx1 = x0 - 1 + dx, x0 + 2 + dx
            else:
                bx0, bx1 = x0 + dx, x0 + 3 + dx
            cv.rect(bx0, bottom - 2, bx1, bottom, pal["boots"])
            cv.row(bottom, bx0, bx1, pal["boots_d"])
    else:
        cv.row(leg_top, 4, 10, pal["pants"])
        if f == 0:
            far, near = (7, FOOT_ROW), (4, FOOT_ROW)
        elif f == 1:
            far, near = (7, FOOT_ROW - 1), (2, FOOT_ROW)
        else:
            far, near = (3, FOOT_ROW), (6, FOOT_ROW - 1)
        for (x0, bottom), is_far in ((far, True), (near, False)):
            cv.rect(x0, leg_top + 1, x0 + 2, bottom - 3,
                    pal["pants_d"] if is_far else pal["pants"])
            boot = pal["boots_d"] if is_far else pal["boots"]
            cv.rect(x0 - 1, bottom - 2, x0 + 2, bottom, boot)
            cv.row(bottom, x0 - 1, x0 + 2, darker(boot, 0.25))


def draw_torso(cv: Canvas, pal: Dict[str, RGB], s: Character, d: str, f: int) -> None:
    x0, x1 = _torso_span(d)
    tb = s.tunic_bottom
    for y in range(TORSO_TOP, tb + 1):
        cv.row(y, x0, x1, pal["cloth"])
    # ombre du côté arrière + éclaircissement du torse
    for y in range(TORSO_TOP + 2, tb + 1):
        cv.put(x1, y, pal["cloth_d"])
    if d == "down":
        cv.col(x0 + 1, TORSO_TOP + 1, TORSO_TOP + 4, pal["cloth_l"])
    # col
    cv.row(TORSO_TOP, x0 + 1, x1 - 1, pal["trim"])
    # ceinture + boucle
    if tb >= tb and tb >= 21:
        cv.row(BELT_ROW, x0, x1, pal["trim_d"])
        cv.rect(7, BELT_ROW, 8, BELT_ROW, pal["gold"])
    # ourlet
    cv.row(tb, x0, x1, pal["trim"])
    if s.armor:
        # tabard + emblème doré par-dessus l'armure
        if d in ("down", "up"):
            cv.rect(6, TORSO_TOP + 1, 9, tb - 1, pal["trim"])
            cv.rect(7, TORSO_TOP + 2, 8, TORSO_TOP + 3, pal["gold"])
            cv.col(6, TORSO_TOP + 1, tb - 1, pal["trim_d"])
        else:
            cv.rect(6, TORSO_TOP + 1, 8, tb - 1, pal["trim"])
            cv.rect(7, TORSO_TOP + 2, 7, TORSO_TOP + 3, pal["gold"])


def draw_apron(cv: Canvas, pal: Dict[str, RGB], s: Character, d: str, f: int) -> None:
    if s.apron is None:
        return
    color, dark = pal["apron"], pal["apron_d"]
    x0, x1 = _torso_span(d)
    tb = s.tunic_bottom
    top, bottom = TORSO_TOP + 1, tb - 1
    if d == "down":
        cv.rect(5, top, 10, bottom, color)
        cv.row(bottom, 5, 10, dark)
        cv.col(6, TORSO_TOP, top, pal["trim_d"])
        cv.col(9, TORSO_TOP, top, pal["trim_d"])
    elif d == "left":
        cv.rect(5, top, 8, bottom, color)
        cv.row(bottom, 5, 8, dark)
    else:  # dos : on voit les bretelles croisées
        cv.col(6, TORSO_TOP, TORSO_TOP + 3, pal["trim_d"])
        cv.col(9, TORSO_TOP, TORSO_TOP + 3, pal["trim_d"])


def draw_arms(cv: Canvas, pal: Dict[str, RGB], s: Character, d: str, f: int) -> None:
    if d in ("down", "up"):
        for x in (4, 11):  # séparation bras / torse
            cv.col(x, TORSO_TOP + 1, BELT_ROW, pal["outline"])

        def hand_bottom(side: int) -> int:
            if f == 1:
                return 19 if side < 0 else 21
            if f == 2:
                return 21 if side < 0 else 19
            return 20

        for side, x0 in ((-1, 2), (1, 12)):
            hb = hand_bottom(side)
            cv.rect(x0, TORSO_TOP + 1, x0 + 1, hb - 2, pal["cloth"])
            cv.rect(x0, hb - 1, x0 + 1, hb, pal["skin"])
            cv.row(hb - 2, x0, x0 + 1, pal["trim"])
        if s.armor:  # épaulières
            for x0 in (2, 12):
                cv.rect(x0, TORSO_TOP, x0 + 1, TORSO_TOP + 2, METAL)
                cv.row(TORSO_TOP, x0, x0 + 1, METAL_L)
                cv.row(TORSO_TOP + 3, x0, x0 + 1, METAL_D)
    else:
        arm_x = (4, 5, 3)[f]
        cv.rect(arm_x, TORSO_TOP + 1, arm_x + 1, TORSO_TOP + 4, pal["cloth"])
        cv.row(TORSO_TOP + 5, arm_x, arm_x + 1, pal["trim"])
        cv.rect(arm_x, TORSO_TOP + 6, arm_x + 1, BELT_ROW, pal["skin"])
        cv.col(arm_x + 2, TORSO_TOP + 1, BELT_ROW, pal["outline"])
        if s.armor:
            cv.rect(arm_x, TORSO_TOP, arm_x + 2, TORSO_TOP + 2, METAL)
            cv.row(TORSO_TOP, arm_x, arm_x + 2, METAL_L)
            cv.row(TORSO_TOP + 3, arm_x, arm_x + 2, METAL_D)


def draw_neck(cv: Canvas, pal: Dict[str, RGB], d: str) -> None:
    if d in ("down", "up"):
        cv.rect(6, 13, 9, 13, pal["skin"])
        cv.row(13, 7, 8, pal["skin_d"])
    else:
        cv.rect(6, 13, 8, 13, pal["skin"])


# ---------------------------------------------------------------------------
# Tête, cheveux, visage
# ---------------------------------------------------------------------------
def draw_head(cv: Canvas, pal: Dict[str, RGB], s: Character, d: str, f: int) -> None:
    if d in ("down", "up"):
        for y, x0, x1 in HEAD_FRONT:
            cv.row(y, x0, x1, pal["skin"])
        if d == "down":
            if s.hair_style != "bald":
                for y, x0, x1 in ((3, 5, 10), (4, 4, 11), (5, 3, 12)):
                    cv.row(y, x0, x1, pal["hair"])
                cv.row(6, 3, 5, pal["hair"])
                cv.row(6, 10, 12, pal["hair"])
                cv.row(3, 6, 9, pal["hair_l"])
                if s.hair_style in ("long", "ponytail"):
                    cv.col(3, 7, 14, pal["hair"])
                    cv.col(12, 7, 14, pal["hair"])
                    cv.col(4, 12, 13, pal["hair_d"])
                    cv.col(11, 12, 13, pal["hair_d"])
                else:
                    cv.col(3, 7, 9, pal["hair"])
                    cv.col(12, 7, 9, pal["hair"])
            else:
                cv.put(3, 6, pal["hair_d"])
                cv.put(12, 6, pal["hair_d"])
        else:  # dos : toute la tête est couverte de cheveux
            for y, x0, x1 in HEAD_FRONT:
                cv.row(y, x0, x1, pal["hair"])
            cv.row(4, 6, 9, pal["hair_l"])
            cv.col(3, 6, 11, pal["hair_d"])
            cv.col(12, 6, 11, pal["hair_d"])
            cv.row(11, 4, 11, pal["hair_d"])
            cv.row(12, 5, 10, pal["hair_d"])
            if s.hair_style in ("long", "ponytail"):
                cv.rect(4, 13, 11, 15, pal["hair"])
                cv.row(15, 5, 10, pal["hair_d"])
                cv.col(4, 13, 15, pal["hair_d"])
                cv.col(11, 13, 15, pal["hair_d"])
                if s.hair_style == "ponytail":
                    cv.rect(6, 16, 9, 17, pal["hair_d"])
    else:  # profil gauche
        for y, x0, x1 in HEAD_SIDE:
            cv.row(y, x0, x1, pal["skin"])
        if s.hair_style != "bald":
            for y, x0, x1 in ((3, 6, 9), (4, 5, 10), (5, 4, 11)):
                cv.row(y, x0, x1, pal["hair"])
            cv.row(6, 6, 12, pal["hair"])
            for y in range(7, 13):
                cv.row(y, 7, 12, pal["hair"])
            cv.row(3, 7, 9, pal["hair_l"])
            cv.col(12, 7, 12, pal["hair_d"])
            if s.hair_style in ("long", "ponytail"):
                cv.col(11, 7, 15, pal["hair"])
                cv.col(12, 8, 15, pal["hair"])
                if s.hair_style == "ponytail":
                    cv.rect(12, 10, 13, 14, pal["hair"])
                    cv.put(13, 15, pal["hair_d"])
        else:
            cv.put(12, 7, pal["hair_d"])


def draw_face(cv: Canvas, pal: Dict[str, RGB], s: Character, d: str, f: int) -> None:
    if s.hair_style == "bald" and d in ("down", "left"):
        pass
    if d == "down":
        for ex in (4, 10):
            cv.rect(ex, 8, ex + 1, 9, pal["outline"])
            cv.put(ex, 8, pal["white"])
        cv.row(11, 7, 8, pal["mouth"])
    elif d == "left":
        cv.rect(5, 8, 5, 9, pal["outline"])
        cv.put(5, 8, pal["white"])
        cv.put(3, 9, pal["skin"])      # nez
        cv.put(3, 10, pal["skin_d"])   # narine
        cv.put(4, 11, pal["mouth"])    # bouche


def draw_beard(cv: Canvas, pal: Dict[str, RGB], d: str) -> None:
    hair, dark = pal["hair"], pal["hair_d"]
    if d == "down":
        cv.rect(5, 10, 10, 13, hair)
        cv.row(10, 6, 9, hair)
        cv.row(13, 6, 9, dark)
        cv.put(7, 11, dark)
    elif d == "left":
        cv.rect(4, 10, 7, 13, hair)
        cv.row(10, 4, 6, hair)
        cv.put(4, 13, dark)
    # dos : barbe invisible


def draw_hat(cv: Canvas, pal: Dict[str, RGB], s: Character, d: str, f: int) -> None:
    hc, hd, hl = pal["hat"], pal["hat_d"], pal["hat_l"]
    if s.hat == "straw":
        if d in ("down", "up"):
            cv.row(1, 6, 9, hc)
            cv.row(2, 5, 10, hc)
            cv.row(3, 5, 10, hd)
            cv.row(1, 7, 8, hl)
            cv.row(4, 2, 13, hl)
            cv.row(5, 3, 12, hl)
            cv.put(4, 5, hd)
            cv.put(11, 5, hd)
        else:
            cv.row(1, 6, 10, hc)
            cv.row(2, 5, 11, hc)
            cv.row(3, 6, 10, hd)
            cv.row(2, 7, 8, hl)
            cv.row(4, 2, 13, hl)
            cv.row(5, 4, 12, hl)
            cv.put(4, 5, hd)
    elif s.hat == "cap":
        if d == "down":
            cv.rect(4, 3, 11, 4, hc)
            cv.row(3, 5, 10, hl)
            cv.row(5, 3, 12, hd)
        elif d == "up":
            cv.rect(4, 3, 11, 4, hc)
            cv.row(5, 4, 11, hd)
        else:
            cv.rect(4, 3, 10, 4, hc)
            cv.row(3, 5, 9, hl)
            cv.row(5, 2, 11, hd)
    elif s.hat == "helmet":
        if d in ("down", "up"):
            cv.row(1, 7, 9, pal["accent"])
            cv.row(2, 6, 9, hc)
            cv.row(3, 4, 11, hc)
            cv.row(4, 3, 12, hc)
            cv.row(5, 3, 12, hc)
            cv.row(2, 7, 8, hl)
            if d == "down":
                cv.row(6, 5, 10, hd)
                cv.col(3, 6, 8, METAL_D)
                cv.col(12, 6, 8, METAL_D)
            else:
                cv.rect(4, 6, 11, 8, hc)
                cv.row(8, 4, 11, hd)
                cv.row(9, 4, 11, hd)
        else:
            cv.row(1, 7, 9, pal["accent"])
            cv.row(2, 7, 10, hc)
            cv.row(3, 5, 11, hc)
            cv.row(4, 3, 12, hc)
            cv.row(5, 3, 12, hc)
            cv.row(2, 7, 9, hl)
            cv.col(11, 6, 8, METAL_D)
            cv.col(12, 6, 8, METAL_D)
    elif s.hat == "helm_full":
        if d in ("down", "up"):
            cv.row(2, 6, 9, hc)
            cv.row(3, 4, 11, hc)
            for y in range(4, 12):
                cv.row(y, 3, 12, hc)
            cv.row(12, 5, 10, hd)
            cv.row(2, 6, 8, hl)
            cv.col(4, 8, 11, hl)
            cv.col(3, 8, 11, hd)
            cv.col(12, 8, 11, hd)
            if d == "down":
                cv.row(6, 3, 12, hd)                 # sourcil du heaume
                cv.rect(5, 8, 5, 9, pal["outline"])   # fentes des yeux
                cv.rect(10, 8, 10, 9, pal["outline"])
                cv.put(6, 11, pal["outline"])         # trous de respiration
                cv.put(8, 11, pal["outline"])
                cv.row(1, 7, 9, pal["accent"])        # plumet
                cv.row(2, 8, 10, pal["accent"])
                cv.put(9, 1, pal["accent_d"])
            else:
                cv.row(1, 7, 9, pal["accent"])
                cv.row(2, 7, 9, pal["accent_d"])
                cv.rect(4, 10, 11, 12, hd)            # garde-nuque
                cv.row(10, 5, 10, hc)
        else:
            for y, x0, x1 in HEAD_SIDE:
                cv.row(y, x0, x1, hc)
            cv.row(2, 5, 10, hc)
            cv.row(1, 6, 10, pal["accent"])
            cv.row(2, 7, 9, pal["accent_d"])
            cv.row(2, 6, 7, hl)
            cv.rect(4, 7, 6, 10, hd)                  # visière de profil
            cv.rect(5, 8, 5, 9, pal["outline"])
            cv.col(12, 6, 11, hd)
    elif s.hat == "hood":
        if d == "down":
            cv.row(1, 7, 8, hc)                       # pointe du capuchon
            for y, x0, x1 in ((3, 5, 10), (4, 4, 11), (5, 3, 12), (6, 3, 12)):
                cv.row(y, x0, x1, hc)
            cv.col(3, 7, 11, hc)
            cv.col(12, 7, 11, hc)
            cv.col(4, 7, 10, hd)
            cv.col(11, 7, 10, hd)
            cv.row(2, 6, 9, hc)
            cv.row(6, 3, 12, pal["trim"])             # bord du capuchon
        elif d == "up":
            for y, x0, x1 in HEAD_FRONT:
                cv.row(y, x0, x1, hc)
            cv.row(2, 6, 9, hc)
            cv.row(1, 7, 8, hd)                       # pointe vue de dos
            cv.row(3, 6, 9, hl)
            cv.col(3, 6, 11, hd)
            cv.col(12, 6, 11, hd)
            cv.row(12, 5, 10, hd)
            cv.row(13, 4, 11, hc)                     # capuchon sur la nuque
        else:
            for y, x0, x1 in ((3, 6, 9), (4, 5, 10), (5, 4, 11)):
                cv.row(y, x0, x1, hc)
            cv.row(6, 6, 12, hc)
            for y in range(7, 13):
                cv.row(y, 7, 12, hc)
            cv.col(12, 7, 12, hd)
            cv.row(2, 7, 10, hc)
            cv.row(1, 8, 9, hd)
            cv.row(6, 4, 12, pal["trim"])             # bord du capuchon

    if s.veil:
        if d == "left":
            cv.col(11, 12, 16, pal["white"])
            cv.col(12, 12, 16, pal["white"])
            cv.row(16, 11, 12, pal["trim"])
        elif d == "up":
            cv.rect(4, 13, 11, 20, pal["white"])
            cv.row(20, 4, 11, pal["trim"])
            cv.col(6, 14, 19, pal["hat_d"])
            cv.col(9, 14, 19, pal["hat_d"])
            cv.row(13, 5, 10, pal["hat_d"])


# ---------------------------------------------------------------------------
# Accessoires (masque, écharpe, cape, armes)
# ---------------------------------------------------------------------------
def draw_mask(cv: Canvas, pal: Dict[str, RGB], d: str) -> None:
    col = pal["hat_d"]
    if d == "down":
        cv.rect(4, 10, 11, 12, col)
        cv.row(10, 4, 11, pal["hat"])
    elif d == "left":
        cv.rect(4, 10, 6, 12, col)
        cv.row(10, 4, 6, pal["hat"])


def draw_scarf(cv: Canvas, pal: Dict[str, RGB], d: str) -> None:
    col = pal["accent"]
    dark = darker(col, 0.25)
    if d == "down":
        cv.row(13, 5, 10, col)
        cv.col(4, 14, 16, col)
        cv.put(4, 17, dark)
    elif d == "left":
        cv.rect(5, 13, 8, 13, col)
        cv.rect(4, 14, 5, 16, col)
        cv.put(4, 17, dark)
    else:  # dos
        cv.row(13, 5, 10, col)
        cv.col(6, 14, 16, col)
        cv.put(6, 17, dark)


def draw_back_behind(cv: Canvas, pal: Dict[str, RGB], s: Character, d: str) -> None:
    """Éléments portés dans le dos, dessinés avant le corps (vues down/left)."""
    if s.back == "cape":
        col = pal["cape"]
        dark = darker(col, 0.30)
        if d == "left":
            cv.rect(8, 14, 13, 22, col)
            cv.row(22, 8, 13, dark)
            cv.col(13, 15, 21, dark)
        elif d == "down":
            cv.rect(2, 14, 13, 22, col)
            cv.row(22, 2, 13, dark)
    elif s.back == "backpack":
        if d == "left":
            cv.rect(9, 14, 13, 22, pal["wood"])
            cv.row(14, 9, 13, pal["wood_l"])
            cv.row(22, 9, 13, pal["wood_d"])
            cv.col(13, 15, 21, pal["wood_d"])
            cv.rect(11, 17, 12, 18, pal["gold"])
    elif s.back == "shield":
        if d == "left":
            cv.rect(9, 15, 13, 22, METAL_D)
            cv.rect(10, 16, 12, 21, METAL)
            cv.rect(11, 18, 12, 19, GOLD)


def draw_back_front(cv: Canvas, pal: Dict[str, RGB], s: Character, d: str) -> None:
    """Éléments du dos visibles de face (bretelles, col de cape)."""
    if d != "down":
        return
    if s.back == "cape":
        cv.row(14, 3, 12, pal["cape"])
        cv.row(15, 3, 12, darker(pal["cape"], 0.30))
    elif s.back == "backpack":
        cv.col(5, 14, 18, pal["wood_d"])
        cv.col(10, 14, 18, pal["wood_d"])
        cv.row(14, 5, 10, pal["wood"])
    elif s.back == "shield":
        cv.col(3, 15, 21, METAL_D)
        cv.col(12, 15, 21, METAL_D)


def draw_back_up(cv: Canvas, pal: Dict[str, RGB], s: Character, d: str) -> None:
    """Éléments du dos, dessinés après le corps (vue up uniquement)."""
    if d != "up":
        return
    if s.back == "cape":
        col = pal["cape"]
        cv.rect(4, 14, 11, 22, col)
        cv.row(22, 4, 11, darker(col, 0.30))
        cv.col(6, 15, 21, darker(col, 0.26))
        cv.col(9, 15, 21, darker(col, 0.26))
    elif s.back == "shield":
        cv.rect(4, 15, 11, 22, METAL_D)
        cv.rect(5, 16, 10, 21, METAL)
        cv.rect(7, 18, 8, 19, GOLD)
        cv.row(16, 6, 9, METAL_L)
    elif s.back == "backpack":
        cv.rect(4, 14, 11, 22, pal["wood"])
        cv.row(14, 4, 11, pal["wood_l"])
        cv.rect(4, 15, 11, 17, pal["wood_d"])
        cv.row(18, 4, 11, pal["wood_l"])
        cv.rect(7, 18, 8, 19, pal["gold"])
        cv.col(5, 14, 15, pal["trim_d"])
        cv.col(10, 14, 15, pal["trim_d"])


def draw_weapon(cv: Canvas, pal: Dict[str, RGB], s: Character, d: str, f: int) -> None:
    if s.weapon == "none":
        return
    w = s.weapon
    wood, wood_l, wood_d = pal["wood"], pal["wood_l"], pal["wood_d"]
    metal, metal_l, metal_d = METAL, METAL_L, METAL_D

    if w == "basket":
        if d == "left":
            x0 = 1
            cv.col(3, 20, 20, wood_d)  # anse vers la main
        else:
            x0 = 12
            cv.rect(x0, 20, x0 + 2, 22, wood_l)
            cv.row(21, x0, x0 + 2, wood)
            cv.row(23, x0, x0 + 2, wood_d)
            cv.col(x0, 20, 20, wood_d)
            cv.col(x0 + 2, 20, 20, wood_d)
            cv.put(x0 + 1, 21, wood_d)
            return
        cv.rect(x0, 21, x0 + 2, 23, wood_l)
        cv.row(22, x0, x0 + 2, wood)
        cv.row(24, x0, x0 + 2, wood_d)
        cv.put(x0 + 1, 22, wood_d)
        return

    # armes de dos : colonne à l'extérieur de la silhouette
    if w == "pitchfork":
        # fourche à deux dents, manche centré sous la traverse
        x = 14
        cv.col(x - 2, 1, 2, metal)
        cv.col(x, 1, 2, metal_l)
        cv.row(3, x - 2, x, metal_d)
        cv.col(x - 1, 4, 28, wood)
        cv.col(x - 1, 20, 20, wood_l)
        return

    x = 13 if d == "left" else 14
    if w == "spear":
        cv.col(x, 5, 28, wood)
        cv.col(x, 20, 20, wood_l)
        cv.col(x, 1, 1, metal_l)
        cv.row(2, x - 1, x, metal_l)
        cv.row(3, x - 1, x, metal)
        cv.row(4, x - 1, x, metal_d)
    elif w == "staff":
        cv.col(x, 4, 28, wood)
        cv.col(x, 20, 20, wood_l)
        cv.rect(x - 1, 1, x, 2, GOLD)
        cv.put(x - 1, 1, WHITE)
        cv.put(x, 2, darker(GOLD, 0.30))
        cv.put(x, 1, lighter(GOLD, 0.20))
    elif w == "hammer":
        cv.col(x, 4, 26, wood)
        cv.col(x, 20, 20, wood_l)
        cv.rect(x - 2, 1, x, 2, metal)
        cv.row(1, x - 2, x - 1, metal_l)
        cv.row(3, x - 2, x, metal_d)
        cv.put(x - 1, 2, metal_d)
    elif w == "sword":
        cv.col(x, 5, 17, wood_d)          # fourreau
        cv.put(x, 18, metal_d)            # chape
        cv.row(4, x - 1, x, metal_l)      # garde
        cv.col(x, 2, 3, wood)             # poignée
        cv.put(x, 1, pal["gold"])         # pommeau
    elif w == "dagger":
        cv.col(x, 17, 20, metal)          # lame
        cv.put(x, 21, metal_l)
        cv.put(x, 22, metal_d)
        cv.row(16, x - 1, x, pal["gold"])  # garde
        cv.col(x, 14, 15, wood_d)          # poignée


# ---------------------------------------------------------------------------
# Rendu d'une frame
# ---------------------------------------------------------------------------
def _draw(cv: Canvas, s: Character, pal: Dict[str, RGB], d: str, f: int) -> None:
    draw_back_behind(cv, pal, s, d)
    draw_legs(cv, pal, s, d, f)
    draw_torso(cv, pal, s, d, f)
    if s.apron is not None:
        draw_apron(cv, pal, s, d, f)
    draw_arms(cv, pal, s, d, f)
    draw_back_front(cv, pal, s, d)
    if d == "up":
        draw_back_up(cv, pal, s, d)
    draw_neck(cv, pal, d)
    draw_head(cv, pal, s, d, f)
    draw_face(cv, pal, s, d, f)
    if s.hat != "none":
        draw_hat(cv, pal, s, d, f)
    if s.beard:
        draw_beard(cv, pal, d)
    if s.mask:
        draw_mask(cv, pal, d)
    if s.scarf is not None:
        draw_scarf(cv, pal, d)
    draw_weapon(cv, pal, s, d, f)
    cv.outline(pal["outline"])


def render_frame(spec: Character, direction: str, frame: int) -> Image.Image:
    """Rend une frame 16x32 RGBA pour un personnage / direction / frame."""
    if direction not in DIRECTIONS:
        raise ValueError("direction inconnue: %r" % (direction,))
    if not 0 <= frame < FRAMES:
        raise ValueError("frame hors plage: %r" % (frame,))
    pal = _palette(spec)
    draw_dir = "left" if direction == "right" else direction
    cv = Canvas()
    _draw(cv, spec, pal, draw_dir, frame)
    img = cv.to_image()
    if direction == "right":
        img = img.transpose(Image.FLIP_LEFT_RIGHT)
    return img


# ---------------------------------------------------------------------------
# Catalogue des 9 personnages (ordre = ordre des entrées du manifeste)
# ---------------------------------------------------------------------------
def c(name: str) -> RGB:
    return hexc(getattr(qp, name))


SPECS = (
    Character(
        id="paysan",
        keywords=("paysan", "paysanne", "villageois", "fermier", "fermière",
                  "témoin", "informateur", "bûcheron"),
        hair=c("HAIR_BROWN"), cloth=c("CLOTH_GREEN"), trim=c("CLOTH_BROWN"),
        pants=c("WOOD_BASE"), boots=c("WOOD_DARK"),
        hat="straw", hat_color=c("SAND_BASE"), hat_accent=c("SAND_DARK"),
        weapon="pitchfork",
    ),
    Character(
        id="villageoise",
        keywords=("villageoise", "aubergiste", "servante", "lavandière",
                  "couturière", "ménagère"),
        hair=c("HAIR_BLONDE"), cloth=c("CLOTH_RED"), trim=c("CLOTH_WHITE"),
        pants=c("CLOTH_RED"), boots=c("CLOTH_BROWN"),
        hair_style="long", apron=c("CLOTH_WHITE"), tunic_bottom=23,
        weapon="basket",
    ),
    Character(
        id="garde",
        keywords=("garde", "guarde", "capitaine", "milice", "soldat",
                  "sentinelle", "patrouille"),
        hair=c("HAIR_BROWN"), cloth=c("CLOTH_BLUE"), trim=c("CLOTH_GOLD"),
        pants=c("CLOTH_DARK"), boots=c("CLOTH_DARK"),
        hat="helmet", hat_color=c("METAL_BASE"), hat_accent=c("CLOTH_RED"),
        weapon="spear",
    ),
    Character(
        id="marchand",
        keywords=("marchand", "marchande", "herboriste", "boutiquier",
                  "colporteur", "commerçant", "commerçante"),
        hair=c("HAIR_BLACK"), cloth=c("CLOTH_PURPLE"), trim=c("CLOTH_GOLD"),
        pants=c("CLOTH_DARK"), boots=c("WOOD_DARK"),
        hat="cap", hat_color=c("CLOTH_RED"), hat_accent=c("CLOTH_GOLD"),
        back="backpack", tunic_bottom=23,
    ),
    Character(
        id="forgeron",
        keywords=("forgeron", "forgeronne", "forge", "armurier", "maréchal"),
        hair=c("HAIR_BLACK"), cloth=c("CLOTH_BROWN"), trim=c("WOOD_DARK"),
        pants=c("WOOD_DARK"), boots=c("WOOD_DARK"),
        beard=True, apron=c("WOOD_LIGHT"), weapon="hammer",
    ),
    Character(
        id="pretresse",
        keywords=("prêtre", "prêtresse", "pretresse", "soeur", "sœur",
                  "religieuse", "temple", "oracle", "prêtre-mage"),
        hair=c("HAIR_BLONDE"), cloth=c("CLOTH_WHITE"), trim=c("CLOTH_BLUE"),
        pants=c("CLOTH_WHITE"), boots=c("CLOTH_WHITE"),
        hat="hood", hat_color=c("CLOTH_WHITE"), hat_accent=c("CLOTH_BLUE"),
        veil=True, tunic_bottom=23, weapon="staff",
    ),
    Character(
        id="chevalier",
        keywords=("chevalier", "chevaleresse", "paladin", "templier",
                  "croisé", "chef de la garde"),
        hair=c("HAIR_BROWN"), cloth=c("METAL_BASE"), trim=c("CLOTH_RED"),
        pants=c("METAL_DARK"), boots=c("METAL_DARK"),
        hat="helm_full", hat_color=c("METAL_BASE"), hat_accent=c("CLOTH_RED"),
        back="shield", weapon="sword", armor=True,
    ),
    Character(
        id="aventurier",
        keywords=("aventurier", "aventurière", "chasseur", "chasseuse",
                  "rôdeur", "rôdeuse", "explorateur", "mercenaire", "guide"),
        hair=c("HAIR_BROWN"), cloth=c("CLOTH_GREEN"), trim=c("CLOTH_BROWN"),
        pants=c("WOOD_BASE"), boots=c("WOOD_DARK"),
        hair_style="short", hat="hood", hat_color=c("CLOTH_GREEN"),
        hat_accent=c("CLOTH_GOLD"), back="cape", cape_color=c("CLOTH_GREEN"),
        weapon="sword",
    ),
    Character(
        id="bandit",
        keywords=("bandit", "voleur", "voleuse", "brigand", "contrebandier",
                  "assassin", "coupe-jarret", "rôdeur des bois"),
        hair=c("HAIR_BLACK"), cloth=c("CLOTH_DARK"), trim=c("CLOTH_RED"),
        pants=c("CLOTH_DARK"), boots=c("WOOD_DARK"),
        hat="hood", hat_color=c("CLOTH_DARK"), hat_accent=c("CLOTH_RED"),
        mask=True, scarf=c("CLOTH_RED"), weapon="dagger",
    ),
)
