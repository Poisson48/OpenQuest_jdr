"""Décors pixel-art 16 px de la carte 2D simple (carte « OpenQuest JDR »).

Cible visuelle : RPG Maker / Pokémon DS. Chaque décor est dessiné
procéduralement pixel par pixel avec la palette canonique
``tools/tileset/quest_palette.py`` (lecture seule, source de vérité), puis un
contour 1 px sombre est ajouté autour de la silhouette. Aucune couleur hors
palette n'est utilisée, aucun dégradé lisse, aucun bruit aléatoire : les motifs
sont déterministes (hash de coordonnées quand il faut de la variation).

Le générateur ``gen_simple_props.py`` assemble la planche
``game/assets/tiles/simple/simple_props.png`` à partir de ce module, écrit le
manifeste ``game/data/props_simple.json`` et les aperçus de validation.

Convention de dessin : chaque sprite réserve 1 px de marge sur les côtés et en
haut ; la ligne du bas (``h - 1``) est atteinte par le contour, ce qui garantit
un ancrage au sol crédible (base large, pas de flottement). Aucune ombre n'est
incluse dans le sprite : le moteur dessine l'ellipse de contact.
"""

from __future__ import annotations

import os
import sys
from typing import Dict, List, Optional, Sequence, Tuple

from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import quest_palette as qp  # noqa: E402

RGB = Tuple[int, int, int]

#: Palette canonique : nom -> RGB.
COLORS: Dict[str, RGB] = {name: qp.hex_to_rgb(value)[:3] for name, value in qp.PALETTE.items()}
OUTLINE = COLORS["OUTLINE"]

ColorLike = object  # nom de palette (str) ou RGB


def col(value) -> RGB:
    """Nom de palette ou triplet -> RGB."""
    if isinstance(value, str):
        return COLORS[value]
    return value  # type: ignore[return-value]


def rgba(value, alpha: int = 255) -> Tuple[int, int, int, int]:
    c = col(value)
    return (c[0], c[1], c[2], alpha)


class Canvas:
    """Canevas RGBA avec primitives pixel art (aucun antialiasing)."""

    def __init__(self, w: int, h: int) -> None:
        self.w, self.h = w, h
        self.img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.img)

    # -- primitives -------------------------------------------------------
    def px(self, x: int, y: int, color) -> None:
        x, y = int(x), int(y)
        if 0 <= x < self.w and 0 <= y < self.h:
            self.img.putpixel((x, y), rgba(color))

    def get(self, x: int, y: int) -> Tuple[int, int, int, int]:
        if 0 <= x < self.w and 0 <= y < self.h:
            return self.img.getpixel((x, y))
        return (0, 0, 0, 0)

    def opaque(self, x: int, y: int) -> bool:
        return self.get(x, y)[3] > 0

    def hline(self, y: int, x0: int, x1: int, color) -> None:
        if x1 < x0:
            x0, x1 = x1, x0
        for x in range(int(x0), int(x1) + 1):
            self.px(x, y, color)

    def vline(self, x: int, y0: int, y1: int, color) -> None:
        if y1 < y0:
            y0, y1 = y1, y0
        for y in range(int(y0), int(y1) + 1):
            self.px(x, y, color)

    def rect(self, x0: int, y0: int, x1: int, y1: int, color) -> None:
        for y in range(int(y0), int(y1) + 1):
            self.hline(y, x0, x1, color)

    def ellipse(self, cx: float, cy: float, rx: float, ry: float, color) -> None:
        self.d.ellipse(
            [round(cx - rx), round(cy - ry), round(cx + rx), round(cy + ry)],
            fill=rgba(color),
        )

    def polygon(self, points: Sequence[Tuple[float, float]], color) -> None:
        self.d.polygon([(round(x), round(y)) for x, y in points], fill=rgba(color))

    def line(self, x0: int, y0: int, x1: int, y1: int, color, width: int = 1) -> None:
        self.d.line(
            [(int(x0), int(y0)), (int(x1), int(y1))],
            fill=rgba(color),
            width=width,
        )

    def dither(self, x0: int, y0: int, x1: int, y1: int, color, phase: int = 0) -> None:
        for y in range(int(y0), int(y1) + 1):
            for x in range(int(x0), int(x1) + 1):
                if (x + y + phase) % 2 == 0:
                    self.px(x, y, color)

    # -- finition ---------------------------------------------------------
    def outline(self, color=OUTLINE) -> None:
        """Ajoute un contour 1 px (4-voisinage) autour de la silhouette."""
        src = self.img.copy()
        filled = src.load()
        add = []
        for y in range(self.h):
            for x in range(self.w):
                if filled[x, y][3] > 0:
                    continue
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < self.w and 0 <= ny < self.h and filled[nx, ny][3] > 0:
                        add.append((x, y))
                        break
        for x, y in add:
            self.px(x, y, color)

    def colors_used(self) -> set:
        out = set()
        for y in range(self.h):
            for x in range(self.w):
                p = self.img.getpixel((x, y))
                if p[3] > 0:
                    out.add((p[0], p[1], p[2]))
        return out

    def opaque_count(self) -> int:
        return sum(1 for y in range(self.h) for x in range(self.w) if self.img.getpixel((x, y))[3] > 0)


# ---------------------------------------------------------------------------
# Primitives composées : boîtes, blobs, toits, textures de bâtiment
# ---------------------------------------------------------------------------
def box(c: Canvas, x0: int, y0: int, x1: int, y1: int,
        base, dark=None, light=None, outline=None) -> None:
    """Rectangle plein avec arête lumineuse (haut/gauche) et sombre (bas/droite)."""
    if outline:
        c.rect(x0 - 1, y0 - 1, x1 + 1, y1 + 1, outline)
    c.rect(x0, y0, x1, y1, base)
    if light:
        c.hline(y0, x0, x1, light)
        c.vline(x0, y0, y1, light)
    if dark:
        c.hline(y1, x0, x1, dark)
        c.vline(x1, y0, y1, dark)


def ell(c: Canvas, cx: float, cy: float, rx: float, ry: float,
        base, dark=None, light=None, outline=None) -> None:
    """Ellipse ombrée 3 valeurs (base, creux bas-droite, lumière haut-gauche)."""
    if outline:
        c.ellipse(cx, cy, rx + 1, ry + 1, outline)
    if dark:
        c.ellipse(cx, cy, rx, ry, dark)
        c.ellipse(cx - 1, cy - 1, rx - 1, ry - 1, base)
        if rx >= 4 and ry >= 4:
            c.ellipse(cx - 2, cy - 2, rx - 3, ry - 3, light or base)
            if light:
                c.ellipse(cx - 2, cy - 2, max(1, rx - 4), max(1, ry - 4), light)
    else:
        c.ellipse(cx, cy, rx, ry, base)
        if light:
            c.ellipse(cx - 1, cy - 1, rx - 2, ry - 2, light)


def stone_wall(c: Canvas, x0: int, y0: int, x1: int, y1: int,
               base="STONE_MID", mortar="STONE_DARK", light="STONE_LIGHT") -> None:
    """Mur de pierre : assises horizontales + joints décalés + éclats clairs."""
    c.rect(x0, y0, x1, y1, base)
    row = 0
    y = y0
    while y <= y1:
        c.hline(y, x0, x1, mortar)
        off = 0 if row % 2 == 0 else 3
        x = x0 + 2 + off
        while x < x1:
            c.vline(x, y, min(y + 2, y1), mortar)
            x += 6
        # éclat de lumière sur le dessus de l'assise
        if y + 1 <= y1:
            for xx in range(x0 + 1 + (2 if row % 2 else 0), x1, 6):
                c.px(xx, y + 1, light)
        y += 3
        row += 1


def plaster_wall(c: Canvas, x0: int, y0: int, x1: int, y1: int,
                 base="PARCHMENT", beam="WOOD_DARK", shade="SAND_LIGHT") -> None:
    """Mur à colombages : torchis clair, poutres sombres, base ombrée."""
    c.rect(x0, y0, x1, y1, base)
    c.dither(x0, y1 - 1, x1, y1, shade)
    # poutres
    c.hline(y0, x0, x1, beam)
    c.hline(y1, x0, x1, beam)
    step = max(6, (x1 - x0) // 3)
    for x in range(x0, x1 + 1, step):
        c.vline(x, y0, y1, beam)
    c.vline(x1, y0, y1, beam)


def roof(c: Canvas, x0: int, y0: int, x1: int, y1: int, inset: int,
         base, dark, light, tile: int = 3) -> None:
    """Toit à deux pans vu de face (trapèze) avec tuiles décalées."""
    c.polygon([(x0 + inset, y0), (x1 - inset, y0), (x1, y1), (x0, y1)], base)
    for y in range(y0 + 1, y1 + 1):
        t = (y - y0) / max(1.0, float(y1 - y0))
        left = int(round((x0 + inset) * (1.0 - t) + x0 * t))
        right = int(round((x1 - inset) * (1.0 - t) + x1 * t))
        if (y - y0) % tile == 0:
            c.hline(y, left + 1, right - 1, dark)
        elif (y - y0) % tile == 1:
            for xx in range(left + 2, right - 1, 4):
                c.px(xx, y, light)
    # arête faîtière + ombre de l'avant-toit
    c.hline(y0, x0 + inset, x1 - inset, light)
    c.hline(y1, x0 + 1, x1 - 1, dark)
    # bords obliques
    c.line(x0 + inset, y0, x0, y1, dark)
    c.line(x1 - inset, y0, x1, y1, dark)


def window(c: Canvas, x: int, y: int, w: int = 5, h: int = 6,
           glass="WATER_LIGHT", frame="WOOD_DARK", shutter=None) -> None:
    """Fenêtre à croisillons (et volets optionnels)."""
    if shutter:
        box(c, x - 2, y, x - 1, y + h - 1, shutter, dark="WOOD_DARK", light="WOOD_MID")
        box(c, x + w + 1, y, x + w + 2, y + h - 1, shutter, dark="WOOD_DARK", light="WOOD_MID")
    box(c, x - 1, y - 1, x + w, y + h, frame)
    c.rect(x, y, x + w - 1, y + h - 1, glass)
    c.hline(y + h - 1, x, x + w - 1, "WATER_BASE")
    c.vline(x + w // 2, y, y + h - 1, frame)
    c.hline(y + h // 2, x, x + w - 1, frame)
    c.px(x + 1, y + 1, "PARCHMENT")
    c.px(x + 2, y + 1, "WATER_FOAM")


def door(c: Canvas, x0: int, y0: int, x1: int, y1: int,
         wood="WOOD_BASE", frame="STONE_MID") -> None:
    """Porte en bois à cadre de pierre, planches verticales + ferrures."""
    box(c, x0 - 1, y0 - 1, x1 + 1, y1, frame, dark="STONE_DARK", light="STONE_LIGHT")
    c.rect(x0, y0, x1, y1, wood)
    for x in range(x0 + 1, x1, 2):
        c.vline(x, y0, y1, "WOOD_DARK")
    c.px(x0, y0, "WOOD_MID")
    for yy in (y0 + max(2, (y1 - y0) // 3), y0 + 2 * max(2, (y1 - y0) // 3)):
        if yy < y1:
            c.hline(yy, x0, x0 + 2, "METAL_DARK")
            c.hline(yy, x1 - 2, x1, "METAL_DARK")
    c.px(x1 - 1, (y0 + y1) // 2, "GOLD")
    c.hline(y1 + 1, x0 - 1, x1 + 1, "STONE_LIGHT")


def chimney(c: Canvas, x: int, y: int, w: int = 6, h: int = 10) -> None:
    """Cheminée de pierre avec chapeau sombre."""
    stone_wall(c, x, y + 2, x + w - 1, y + h, "STONE_BASE", "STONE_DARK", "STONE_LIGHT")
    c.rect(x - 1, y, x + w, y + 2, "STONE_MID")
    c.hline(y, x - 1, x + w, "STONE_DARK")
    c.hline(y + 2, x - 1, x + w, "STONE_DARK")
    c.px(x, y + 1, "STONE_HILITE")


def mill_sail(c: Canvas, cx: float, cy: float, length: float, angle_deg: float,
              width: float = 3.0) -> None:
    """Aile de moulin : cadre bois + toile claire, orientée en diagonale."""
    import math

    a = math.radians(angle_deg)
    ux, uy = math.cos(a), math.sin(a)
    px_, py_ = -uy, ux
    half = width / 2.0
    pts = [
        (cx + ux * 2 - px_ * half, cy + uy * 2 - py_ * half),
        (cx + ux * length - px_ * half, cy + uy * length - py_ * half),
        (cx + ux * length + px_ * half, cy + uy * length + py_ * half),
        (cx + ux * 2 + px_ * half, cy + uy * 2 + py_ * half),
    ]
    c.polygon(pts, "WOOD_DARK")
    inner_half = max(0.5, half - 1)
    ipts = [
        (cx + ux * 3 - px_ * inner_half, cy + uy * 3 - py_ * inner_half),
        (cx + ux * (length - 1) - px_ * inner_half, cy + uy * (length - 1) - py_ * inner_half),
        (cx + ux * (length - 1) + px_ * inner_half, cy + uy * (length - 1) + py_ * inner_half),
        (cx + ux * 3 + px_ * inner_half, cy + uy * 3 + py_ * inner_half),
    ]
    c.polygon(ipts, "PARCHMENT")
    # lattis du cadre
    for t in (0.35, 0.7):
        x0 = cx + ux * (length * t) - px_ * inner_half
        y0 = cy + uy * (length * t) - py_ * inner_half
        x1 = cx + ux * (length * t) + px_ * inner_half
        y1 = cy + uy * (length * t) + py_ * inner_half
        c.line(x0, y0, x1, y1, "WOOD_MID")
    c.line(cx + ux * 2, cy + uy * 2, cx + ux * length, cy + uy * length, "WOOD_MID")


def wheel(c: Canvas, cx: int, cy: int, r: int = 5, rim="WOOD_DARK",
          spoke="WOOD_LIGHT", hub="METAL_DARK") -> None:
    """Roue de charrette : jante cerclée, rayons en croix, moyeu métallique."""
    for yy in range(cy - r, cy + r + 1):
        for xx in range(cx - r, cx + r + 1):
            dx, dy = xx - cx, yy - cy
            d2 = dx * dx + dy * dy
            if d2 > r * r:
                continue
            if d2 > (r - 1) * (r - 1):
                # jante : lumière en haut-gauche, ombre en bas-droite
                if dx + dy <= -r:
                    color = "WOOD_MID"
                elif dx + dy >= r:
                    color = "WOOD_DARK"
                else:
                    color = rim
                c.px(xx, yy, color)
            elif d2 > (r - 2) * (r - 2) and r >= 3:
                # liseré sombre qui détache la jante du reste du sprite
                c.px(xx, yy, "OUTLINE")
            elif dx == 0 or dy == 0 or abs(dx) == abs(dy):
                if d2 > 1:
                    c.px(xx, yy, spoke if dx + dy < 0 else "WOOD_MID")
        # moyeu
    c.ellipse(cx, cy, 1, 1, hub)
    c.px(cx, cy - 1, "METAL_LIGHT")
    c.px(cx - 1, cy, "METAL_BASE")


# ---------------------------------------------------------------------------
# VÉGÉTATION
# ---------------------------------------------------------------------------
def draw_arbre(c: Canvas) -> None:
    # tronc + racines évasées
    box(c, 6, 18, 9, 30, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    for x in (5, 10):
        c.vline(x, 28, 30, "WOOD_BASE")
        c.px(x, 30, "WOOD_DARK")
    c.px(4, 30, "WOOD_BASE")
    c.px(11, 30, "WOOD_BASE")
    c.px(4, 29, "WOOD_DARK")
    c.px(11, 29, "WOOD_DARK")
    # houppier : lobes sombres + lumière
    ell(c, 8, 14, 6, 6, "FOREST_BASE", dark="FOREST_DARK", light="FOREST_LIGHT", outline="FOREST_DARK")
    ell(c, 4, 10, 4, 4, "FOREST_BASE", dark="FOREST_DARK", light="FOREST_LIGHT", outline="FOREST_DARK")
    ell(c, 12, 10, 4, 4, "FOREST_BASE", dark="FOREST_DARK", light="FOREST_LIGHT", outline="FOREST_DARK")
    ell(c, 8, 7, 5, 4, "FOREST_BASE", dark="FOREST_DARK", light="FOREST_LIGHT", outline="FOREST_DARK")
    # éclats de feuillage
    for x, y in ((5, 6), (6, 9), (9, 5), (10, 8), (4, 13), (12, 13)):
        c.px(x, y, "GRASS_LIGHT")
    for x, y in ((7, 3), (10, 4), (6, 16), (11, 16), (3, 9), (13, 9)):
        c.px(x, y, "FOREST_DARK")
    c.hline(16, 6, 9, "FOREST_DARK")


def draw_arbre_valbois(c: Canvas) -> None:
    # arbre du village : plus rond, vert plus clair, quelques fruits dorés
    box(c, 6, 19, 9, 30, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    for x in (5, 10):
        c.vline(x, 29, 30, "WOOD_BASE")
    c.px(4, 30, "WOOD_BASE")
    c.px(11, 30, "WOOD_BASE")
    ell(c, 8, 13, 6, 7, "GRASS_MID", dark="GRASS_DARK", light="GRASS_LIGHT", outline="GRASS_DARK")
    ell(c, 4, 9, 4, 4, "GRASS_MID", dark="GRASS_DARK", light="GRASS_LIGHT", outline="GRASS_DARK")
    ell(c, 12, 9, 4, 4, "GRASS_MID", dark="GRASS_DARK", light="GRASS_LIGHT", outline="GRASS_DARK")
    ell(c, 8, 6, 5, 4, "GRASS_MID", dark="GRASS_DARK", light="GRASS_LIGHT", outline="GRASS_DARK")
    for x, y in ((5, 5), (6, 8), (9, 4), (10, 7), (4, 12), (12, 12)):
        c.px(x, y, "GRASS_HILITE")
    for x, y in ((7, 2), (10, 3), (5, 15), (11, 15), (3, 8), (13, 8)):
        c.px(x, y, "GRASS_DARK")
    for x, y in ((3, 11), (12, 6), (7, 10), (10, 13), (5, 8)):
        c.px(x, y, "GOLD")
    c.hline(16, 6, 9, "GRASS_DARK")


def draw_chene_isole(c: Canvas) -> None:
    # vieux chêne large (2x2 cases visuelles)
    box(c, 13, 18, 18, 30, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    for x in (11, 12, 19, 20):
        c.vline(x, 28, 30, "WOOD_BASE")
        c.px(x, 30, "WOOD_DARK")
    for x in (9, 10, 21, 22):
        c.px(x, 30, "WOOD_DARK")
    ell(c, 16, 13, 13, 8, "FOREST_BASE", dark="FOREST_DARK", light="FOREST_LIGHT", outline="FOREST_DARK")
    ell(c, 7, 8, 4, 4, "FOREST_BASE", dark="FOREST_DARK", light="FOREST_LIGHT", outline="FOREST_DARK")
    ell(c, 25, 8, 4, 4, "FOREST_BASE", dark="FOREST_DARK", light="FOREST_LIGHT", outline="FOREST_DARK")
    ell(c, 16, 6, 6, 4, "FOREST_BASE", dark="FOREST_DARK", light="FOREST_LIGHT", outline="FOREST_DARK")
    ell(c, 8, 17, 5, 4, "FOREST_BASE", dark="FOREST_DARK", light="FOREST_LIGHT", outline="FOREST_DARK")
    ell(c, 24, 17, 5, 4, "FOREST_BASE", dark="FOREST_DARK", light="FOREST_LIGHT", outline="FOREST_DARK")
    for x, y in ((6, 5), (8, 9), (13, 4), (16, 8), (24, 5), (26, 9), (10, 14), (22, 14)):
        c.px(x, y, "GRASS_LIGHT")
    for x, y in ((5, 7), (15, 3), (20, 3), (27, 7), (4, 12), (28, 12), (12, 20), (20, 20)):
        c.px(x, y, "FOREST_DARK")
    c.hline(17, 13, 18, "FOREST_DARK")


def draw_sapin(c: Canvas) -> None:
    box(c, 7, 25, 9, 30, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    for x in (6, 10):
        c.px(x, 30, "WOOD_BASE")
    tiers = ((2, 12, 6), (8, 19, 7), (15, 27, 8))
    for i, (apex, basey, half) in enumerate(tiers):
        pts = [(8, apex), (8 - half, basey), (8 + half, basey)]
        c.polygon(pts, "FOREST_BASE")
        # ombre du pan droit et assise sombre
        c.line(8, apex, 8 + half, basey, "FOREST_DARK")
        c.hline(basey, 8 - half, 8 + half, "FOREST_DARK")
        # éclats de lumière côté gauche
        for t in range(0, 5):
            yy = apex + 2 + t * max(1, (basey - apex) // 5)
            xx = 8 - max(1, (half * (yy - apex)) // max(1, basey - apex)) + 1
            if 0 <= yy <= basey:
                c.px(xx, yy, "FOREST_LIGHT")
                c.px(xx, yy + 1, "FOREST_LIGHT")
    c.px(8, 1, "FOREST_DARK")
    c.px(7, 3, "GRASS_LIGHT")
    c.px(9, 6, "GRASS_LIGHT")
    c.px(6, 11, "GRASS_LIGHT")


def draw_buisson(c: Canvas) -> None:
    ell(c, 8, 11, 5, 4, "GRASS_BASE", dark="GRASS_DARK", light="GRASS_LIGHT", outline="GRASS_DARK")
    ell(c, 3, 12, 3, 2, "GRASS_BASE", dark="GRASS_DARK", light="GRASS_LIGHT", outline="GRASS_DARK")
    ell(c, 13, 12, 3, 2, "GRASS_BASE", dark="GRASS_DARK", light="GRASS_LIGHT", outline="GRASS_DARK")
    c.hline(14, 2, 13, "GRASS_DARK")
    for x, y in ((6, 10), (10, 9), (4, 11)):
        c.px(x, y, "GRASS_HILITE")
    c.px(5, 12, "ROOF_RED_LIGHT")
    c.px(10, 12, "ROOF_RED_LIGHT")
    c.px(3, 13, "ROOF_RED_LIGHT")


def draw_fleurs_sauvages(c: Canvas) -> None:
    c.hline(14, 2, 13, "GRASS_DARK")
    c.dither(2, 12, 13, 13, "GRASS_MID")
    # touffes d'herbe
    for x, h in ((2, 4), (7, 5), (13, 4)):
        c.line(x, 14, x, 14 - h, "GRASS_BASE")
        c.px(x + 1, 12, "GRASS_LIGHT")
    # tiges
    c.vline(4, 8, 14, "GRASS_DARK")
    c.vline(9, 6, 14, "GRASS_DARK")
    c.vline(12, 9, 14, "GRASS_DARK")
    c.px(5, 11, "GRASS_BASE")
    # fleurs (pétales + cœur doré)
    for cx, cy, petal in ((4, 7, "PARCHMENT"), (9, 5, "ROOF_RED_LIGHT"), (12, 8, "PARCHMENT")):
        c.px(cx, cy - 1, petal)
        c.px(cx, cy + 1, petal)
        c.px(cx - 1, cy, petal)
        c.px(cx + 1, cy, petal)
        c.px(cx, cy, "GOLD")
    c.px(2, 9, "CLOTH_PURPLE")
    c.px(1, 8, "CLOTH_PURPLE")


def draw_rocher(c: Canvas) -> None:
    ell(c, 8, 10, 5, 4, "STONE_MID", dark="STONE_DARK", light="STONE_LIGHT", outline="STONE_DARK")
    ell(c, 13, 12, 2, 2, "STONE_BASE", dark="STONE_DARK", light="STONE_MID", outline="STONE_DARK")
    ell(c, 3, 12, 2, 2, "STONE_BASE", dark="STONE_DARK", light="STONE_MID", outline="STONE_DARK")
    c.hline(14, 3, 12, "STONE_DARK")
    # fissures + mousse
    c.line(6, 7, 7, 9, "STONE_DARK")
    c.px(7, 10, "STONE_DARK")
    c.line(10, 8, 9, 10, "STONE_DARK")
    c.px(4, 9, "STONE_HILITE")
    c.px(5, 8, "STONE_HILITE")
    c.px(11, 12, "GRASS_MID")
    c.px(3, 11, "GRASS_MID")


def draw_tas_foin(c: Canvas) -> None:
    ell(c, 8, 9, 6, 5, "SAND_BASE", dark="SAND_DARK", light="SAND_LIGHT", outline="DIRT_DARK")
    c.hline(14, 2, 13, "DIRT_DARK")
    # brins de paille
    for x0, y0, x1, y1 in ((3, 6, 6, 3), (5, 9, 10, 5), (9, 8, 12, 6), (4, 11, 8, 8), (8, 12, 12, 10)):
        c.line(x0, y0, x1, y1, "SAND_HILITE")
    for x0, y0, x1, y1 in ((2, 9, 5, 7), (6, 11, 9, 9), (10, 12, 13, 10)):
        c.line(x0, y0, x1, y1, "SAND_DARK")
    # liens de la botte
    c.vline(5, 6, 13, "DIRT_DARK")
    c.vline(11, 6, 13, "DIRT_DARK")
    c.px(5, 9, "SAND_LIGHT")
    c.px(11, 9, "SAND_LIGHT")


# ---------------------------------------------------------------------------
# OBJETS
# ---------------------------------------------------------------------------
def draw_porte_bois(c: Canvas) -> None:
    box(c, 2, 2, 13, 22, "STONE_MID")
    stone_wall(c, 2, 2, 13, 22)
    stone_wall(c, 2, 2, 3, 22)
    stone_wall(c, 12, 2, 13, 22)
    # ouverture + porte
    box(c, 4, 4, 11, 21, "WOOD_BASE")
    for x in range(5, 11, 2):
        c.vline(x, 4, 21, "WOOD_DARK")
    c.vline(4, 4, 21, "WOOD_MID")
    c.hline(4, 4, 11, "WOOD_LIGHT")
    # pentures + anneau
    for yy in (8, 16):
        c.hline(yy, 4, 7, "METAL_DARK")
        c.px(7, yy, "METAL_LIGHT")
    c.px(10, 13, "GOLD")
    c.px(10, 14, "GOLD")
    c.hline(22, 2, 13, "STONE_LIGHT")
    c.px(2, 22, "STONE_DARK")
    c.px(13, 22, "STONE_DARK")


def draw_panneau_bois(c: Canvas) -> None:
    # poteau
    box(c, 7, 9, 8, 22, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    c.px(6, 22, "WOOD_BASE")
    c.px(9, 22, "WOOD_BASE")
    # panneau
    box(c, 1, 2, 14, 10, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    c.hline(3, 1, 14, "WOOD_DARK")
    # texte + flèche
    c.hline(5, 3, 8, "WOOD_DARK")
    c.hline(7, 3, 6, "WOOD_DARK")
    c.hline(7, 8, 12, "WOOD_DARK")
    c.px(13, 7, "WOOD_DARK")
    c.px(12, 6, "WOOD_DARK")
    c.px(12, 8, "WOOD_DARK")
    # clous
    c.px(2, 4, "METAL_DARK")
    c.px(13, 4, "METAL_DARK")
    c.px(2, 9, "METAL_DARK")
    c.px(13, 9, "METAL_DARK")


def draw_coffre_fer(c: Canvas) -> None:
    # caisse
    box(c, 2, 6, 13, 14, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    c.hline(7, 2, 13, "WOOD_MID")
    # couvercle bombé (coins chanfreinés)
    c.rect(4, 3, 11, 6, "WOOD_MID")
    c.hline(3, 3, 12, "WOOD_LIGHT")
    c.px(2, 4, "WOOD_MID")
    c.px(13, 4, "WOOD_MID")
    c.px(2, 5, "WOOD_MID")
    c.px(13, 5, "WOOD_MID")
    c.hline(6, 2, 13, "WOOD_DARK")
    # ferrures verticales + serrure
    for x in (4, 11):
        c.vline(x, 3, 14, "METAL_DARK")
        c.px(x, 3, "METAL_LIGHT")
        c.px(x, 14, "METAL_DARK")
    c.hline(9, 2, 13, "METAL_DARK")
    box(c, 7, 8, 9, 11, "METAL_BASE", dark="METAL_DARK", light="METAL_LIGHT")
    c.px(8, 10, "GOLD")
    # pieds
    c.px(2, 14, "METAL_DARK")
    c.px(13, 14, "METAL_DARK")


def draw_fontaine(c: Canvas) -> None:
    # --- vasque basse (pierre + eau) ---
    ell(c, 8, 20, 6, 3, "STONE_MID", dark="STONE_DARK", light="STONE_LIGHT")
    ell(c, 8, 19, 4, 2, "WATER_BASE", dark="WATER_DARK", light="WATER_LIGHT")
    c.px(6, 18, "WATER_FOAM")
    c.px(9, 19, "WATER_FOAM")
    c.px(10, 18, "WATER_FOAM")
    c.hline(22, 2, 13, "STONE_DARK")
    # margelle : pierres apparentes
    for x, y in ((3, 21), (5, 22), (11, 22), (13, 21)):
        c.px(x, y, "STONE_BASE")
    c.px(8, 22, "STONE_DARK")
    # --- colonne fine ---
    box(c, 7, 11, 8, 20, "STONE_LIGHT", dark="STONE_DARK", light="STONE_HILITE")
    c.px(6, 20, "STONE_MID")
    c.px(9, 20, "STONE_MID")
    # --- vasque haute ---
    ell(c, 8, 11, 4, 2, "STONE_MID", dark="STONE_DARK", light="STONE_LIGHT")
    c.hline(10, 5, 11, "STONE_HILITE")
    ell(c, 8, 10, 2, 1, "WATER_LIGHT")
    c.px(7, 9, "WATER_FOAM")
    # --- jets d'eau ---
    c.px(6, 12, "WATER_LIGHT")
    c.px(5, 14, "WATER_LIGHT")
    c.px(5, 16, "WATER_FOAM")
    c.px(10, 12, "WATER_LIGHT")
    c.px(11, 14, "WATER_LIGHT")
    c.px(11, 16, "WATER_FOAM")
    c.px(8, 8, "WATER_FOAM")
    c.px(8, 6, "WATER_LIGHT")


def draw_puits(c: Canvas) -> None:
    # margelle de pierre (assises visibles)
    ell(c, 8, 19, 6, 3, "STONE_MID", dark="STONE_DARK", light="STONE_LIGHT")
    for y in range(17, 22):
        for x in range(2, 15):
            if (x - 8) ** 2 / 36.0 + (y - 19) ** 2 / 9.0 <= 1.0:
                if (x + y) % 3 == 0:
                    c.px(x, y, "STONE_BASE")
    ell(c, 8, 18, 4, 2, "OUTLINE")
    c.px(6, 17, "STONE_DARK")
    c.px(8, 18, "WATER_DEEP")
    c.px(9, 18, "WATER_BASE")
    c.hline(22, 2, 13, "STONE_DARK")
    # montants
    box(c, 2, 6, 3, 18, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    box(c, 12, 6, 13, 18, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    # toit
    c.polygon([(1, 7), (15, 7), (12, 3), (4, 3)], "ROOF_RED_BASE")
    c.polygon([(2, 6), (14, 6), (12, 4), (4, 4)], "ROOF_RED_LIGHT")
    c.hline(7, 1, 15, "ROOF_RED_DARK")
    c.line(4, 3, 1, 7, "ROOF_RED_DARK")
    c.line(12, 3, 15, 7, "ROOF_RED_DARK")
    # axe, corde, seau
    c.hline(10, 2, 13, "WOOD_DARK")
    c.hline(11, 6, 9, "WOOD_DARK")
    c.vline(8, 11, 13, "PARCHMENT")
    box(c, 6, 13, 9, 16, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    c.px(6, 13, "METAL_DARK")
    c.px(9, 13, "METAL_DARK")
    c.hline(16, 6, 9, "WOOD_DARK")
    c.px(7, 14, "WOOD_LIGHT")


def draw_torche(c: Canvas) -> None:
    box(c, 7, 14, 8, 30, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    c.px(6, 29, "WOOD_DARK")
    c.px(9, 29, "WOOD_DARK")
    # panier métallique
    box(c, 5, 11, 10, 14, "METAL_DARK", dark="STONE_DARK", light="METAL_BASE")
    c.vline(6, 10, 15, "METAL_DARK")
    c.vline(9, 10, 15, "METAL_DARK")
    # flamme
    c.polygon([(8, 2), (4, 8), (6, 11), (10, 11), (12, 8)], "ROOF_RED_DARK")
    c.polygon([(8, 3), (5, 8), (7, 10), (10, 9), (11, 7)], "ROOF_RED_BASE")
    c.polygon([(8, 4), (6, 8), (8, 10), (9, 8)], "ROOF_RED_LIGHT")
    c.polygon([(8, 5), (7, 8), (8, 9)], "GOLD")
    c.px(8, 7, "PARCHMENT")
    c.px(4, 7, "GOLD")


def draw_caisse(c: Canvas) -> None:
    box(c, 2, 3, 13, 14, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    c.hline(6, 2, 13, "WOOD_DARK")
    c.hline(10, 2, 13, "WOOD_DARK")
    c.line(3, 4, 12, 13, "WOOD_LIGHT")
    c.line(12, 4, 3, 13, "WOOD_LIGHT")
    c.line(3, 5, 11, 13, "WOOD_BASE")
    c.line(12, 5, 4, 13, "WOOD_BASE")
    for x in (3, 12):
        for y in (4, 13):
            c.px(x, y, "METAL_DARK")
    c.px(2, 14, "WOOD_DARK")
    c.px(13, 14, "WOOD_DARK")


def draw_feu_camp(c: Canvas) -> None:
    # cercle de pierres au sol
    stones = ((2, 13), (4, 14), (7, 14), (10, 14), (13, 13), (14, 11), (1, 11))
    for x, y in stones:
        c.ellipse(x, y, 1, 1, "STONE_BASE")
        c.px(x, y, "STONE_MID")
        c.px(x - 1, y, "STONE_DARK")
        c.px(x, y - 1, "STONE_LIGHT")
    # bûches croisées
    c.line(2, 12, 13, 13, "WOOD_DARK", 2)
    c.line(3, 13, 12, 11, "WOOD_BASE", 2)
    c.line(2, 12, 13, 13, "WOOD_MID")
    c.line(12, 11, 13, 12, "WOOD_LIGHT")
    c.px(3, 13, "WOOD_LIGHT")
    # flammes
    c.polygon([(8, 2), (5, 7), (6, 10), (10, 10), (11, 7)], "ROOF_RED_DARK")
    c.polygon([(8, 3), (6, 7), (7, 10), (9, 9), (10, 7)], "ROOF_RED_BASE")
    c.polygon([(8, 4), (7, 8), (8, 10), (9, 7)], "ROOF_RED_LIGHT")
    c.polygon([(8, 5), (7, 8), (8, 9)], "GOLD")
    c.px(8, 7, "PARCHMENT")
    c.px(5, 5, "ROOF_RED_LIGHT")
    c.px(10, 4, "ROOF_RED_LIGHT")
    # braises
    c.px(6, 11, "GOLD")
    c.px(9, 12, "ROOF_RED_BASE")
    c.px(10, 11, "GOLD")


def draw_lampe(c: Canvas) -> None:
    # pied + mât
    box(c, 5, 28, 10, 30, "METAL_DARK", dark="STONE_DARK", light="METAL_BASE")
    box(c, 7, 12, 8, 28, "METAL_DARK", dark="STONE_DARK", light="METAL_BASE")
    c.px(6, 27, "METAL_BASE")
    # lanterne
    box(c, 4, 6, 11, 12, "METAL_DARK", dark="STONE_DARK", light="METAL_BASE")
    c.rect(6, 7, 9, 11, "SAND_LIGHT")
    c.rect(7, 8, 8, 10, "PARCHMENT")
    c.px(6, 7, "GOLD")
    c.px(9, 7, "GOLD")
    c.px(6, 11, "GOLD")
    c.px(9, 11, "GOLD")
    c.vline(5, 7, 11, "METAL_DARK")
    c.vline(10, 7, 11, "METAL_DARK")
    c.hline(7, 5, 10, "METAL_DARK")
    # chapeau
    c.polygon([(3, 6), (12, 6), (9, 3), (6, 3)], "METAL_DARK")
    c.px(8, 2, "METAL_LIGHT")
    c.px(3, 5, "METAL_BASE")
    c.px(6, 4, "METAL_BASE")
    c.px(9, 4, "METAL_BASE")


def draw_tonneau(c: Canvas) -> None:
    # fut : bombé, douves, cercles
    c.ellipse(8, 4, 5, 2, "WOOD_LIGHT")
    c.ellipse(8, 4, 4, 1, "WOOD_MID")
    box(c, 3, 4, 12, 14, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    c.px(3, 5, "WOOD_BASE")
    c.px(12, 5, "WOOD_BASE")
    for x in (5, 7, 10):
        c.vline(x, 5, 13, "WOOD_DARK")
    for y in (6, 10, 13):
        c.hline(y, 3, 12, "METAL_DARK")
    c.px(3, 6, "METAL_BASE")
    c.px(12, 10, "METAL_BASE")
    c.hline(14, 3, 12, "WOOD_DARK")


# ---------------------------------------------------------------------------
# BÂTIMENTS
# ---------------------------------------------------------------------------
def draw_maison(c: Canvas) -> None:
    # soubassement de pierre
    stone_wall(c, 2, 34, 45, 46, "STONE_MID", "STONE_DARK", "STONE_LIGHT")
    # murs à colombages
    plaster_wall(c, 2, 19, 45, 33, "PARCHMENT", "WOOD_DARK", "SAND_LIGHT")
    c.vline(15, 19, 33, "WOOD_DARK")
    c.vline(30, 19, 33, "WOOD_DARK")
    c.hline(26, 2, 45, "WOOD_DARK")
    # porte + marche
    door(c, 20, 25, 26, 41, "WOOD_BASE", "STONE_MID")
    c.hline(42, 18, 28, "STONE_LIGHT")
    c.hline(43, 17, 29, "STONE_MID")
    # fenêtres
    window(c, 6, 22, 5, 6, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 34, 22, 5, 6, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    # toit
    roof(c, 1, 3, 46, 20, 14, "ROOF_RED_BASE", "ROOF_RED_DARK", "ROOF_RED_LIGHT")
    # cheminée
    chimney(c, 34, 0, 6, 9)


def draw_grange(c: Canvas) -> None:
    # bardage bois vertical
    box(c, 2, 22, 45, 46, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    for x in range(4, 45, 3):
        c.vline(x, 22, 46, "WOOD_DARK")
    for x in range(5, 45, 6):
        c.vline(x, 23, 46, "WOOD_MID")
    # grandes portes
    box(c, 14, 28, 33, 46, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    c.vline(23, 28, 46, "WOOD_DARK")
    c.line(15, 29, 22, 45, "WOOD_LIGHT")
    c.line(23, 29, 32, 45, "WOOD_LIGHT")
    c.line(22, 29, 15, 45, "WOOD_DARK")
    c.line(32, 29, 24, 45, "WOOD_DARK")
    c.hline(34, 14, 33, "WOOD_DARK")
    c.hline(40, 14, 33, "WOOD_DARK")
    # lucarne de fenil
    box(c, 19, 14, 28, 21, "WOOD_DARK")
    c.rect(20, 15, 27, 20, "OUTLINE")
    c.px(21, 16, "PARCHMENT")
    c.px(22, 17, "SAND_LIGHT")
    # toit à croupes
    roof(c, 0, 4, 47, 23, 8, "ROOF_RED_DARK", "STONE_DARK", "ROOF_RED_BASE")
    c.hline(4, 8, 39, "ROOF_RED_BASE")
    # poutre faîtière
    c.hline(5, 9, 38, "WOOD_DARK")


def draw_auberge(c: Canvas) -> None:
    # rez-de-chaussée pierre
    stone_wall(c, 2, 44, 45, 62, "STONE_MID", "STONE_DARK", "STONE_LIGHT")
    # étage torchis
    plaster_wall(c, 2, 22, 45, 43, "PARCHMENT", "WOOD_DARK", "SAND_LIGHT")
    c.vline(15, 22, 43, "WOOD_DARK")
    c.vline(30, 22, 43, "WOOD_DARK")
    c.hline(32, 2, 45, "WOOD_DARK")
    # porte et fenêtres
    door(c, 20, 48, 26, 61, "WOOD_BASE", "STONE_MID")
    c.hline(61, 18, 28, "STONE_LIGHT")
    window(c, 5, 26, 5, 7, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 13, 26, 5, 7, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 29, 26, 5, 7, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 37, 26, 5, 7, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 5, 48, 5, 7, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 37, 48, 5, 7, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    # enseigne suspendue
    c.vline(39, 20, 26, "METAL_DARK")
    c.hline(20, 36, 41, "METAL_DARK")
    box(c, 36, 26, 41, 32, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    c.px(38, 28, "GOLD")
    c.px(39, 28, "GOLD")
    c.px(38, 29, "GOLD")
    c.px(39, 29, "GOLD")
    # toit
    roof(c, 1, 4, 46, 24, 12, "ROOF_BLUE_BASE", "ROOF_BLUE_DARK", "ROOF_BLUE_LIGHT")
    chimney(c, 8, 1, 5, 8)
    # auvents de fenêtres
    for x in (4, 28, 36):
        c.hline(25, x, x + 7, "ROOF_RED_BASE")
        c.px(x, 24, "ROOF_RED_DARK")


def draw_boulangerie(c: Canvas) -> None:
    stone_wall(c, 2, 34, 45, 46, "STONE_MID", "STONE_DARK", "STONE_LIGHT")
    plaster_wall(c, 2, 20, 45, 33, "PARCHMENT", "WOOD_DARK", "SAND_LIGHT")
    # vitrine + auvent rayé
    box(c, 5, 26, 19, 34, "WOOD_DARK")
    c.rect(6, 27, 18, 33, "WATER_LIGHT")
    c.hline(33, 6, 18, "WATER_BASE")
    c.vline(12, 27, 33, "WOOD_DARK")
    for x in range(6, 19, 4):
        c.px(x, 28, "PARCHMENT")
    for x in range(2, 21, 3):
        c.rect(x, 22, x + 1, 25, "ROOF_RED_BASE" if (x // 3) % 2 == 0 else "PARCHMENT")
    c.hline(22, 2, 21, "ROOF_RED_DARK")
    for x in range(2, 22, 3):
        c.px(x, 25, "ROOF_RED_DARK")
    # porte
    door(c, 27, 29, 33, 41, "WOOD_BASE", "STONE_MID")
    c.hline(42, 25, 35, "STONE_LIGHT")
    # fenêtre
    window(c, 37, 25, 5, 6, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    # toit + cheminée
    roof(c, 1, 5, 46, 21, 13, "ROOF_RED_BASE", "ROOF_RED_DARK", "ROOF_RED_LIGHT")
    chimney(c, 6, 2, 6, 9)
    # enseigne pain doré
    c.vline(23, 12, 18, "METAL_DARK")
    box(c, 23, 18, 30, 22, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    c.ellipse(26, 20, 2, 1, "SAND_LIGHT")
    c.px(26, 20, "SAND_BASE")


def draw_forge_valbois(c: Canvas) -> None:
    stone_wall(c, 2, 20, 45, 46, "STONE_BASE", "STONE_DARK", "STONE_MID")
    # grande porte cintrée
    c.ellipse(24, 34, 9, 8, "STONE_DARK")
    c.rect(15, 34, 33, 45, "STONE_DARK")
    c.ellipse(24, 34, 8, 7, "WOOD_DARK")
    c.rect(16, 34, 32, 44, "WOOD_DARK")
    for x in range(17, 32, 3):
        c.vline(x, 28, 44, "WOOD_BASE")
    for yy in (33, 38):
        c.hline(yy, 16, 32, "METAL_DARK")
    c.px(30, 37, "METAL_LIGHT")
    # fenêtre de forge (lueur)
    box(c, 34, 28, 42, 38, "STONE_DARK")
    c.rect(35, 29, 41, 37, "ROOF_RED_DARK")
    c.dither(35, 33, 41, 37, "ROOF_RED_LIGHT")
    c.dither(36, 35, 40, 37, "GOLD")
    c.vline(38, 29, 37, "STONE_DARK")
    # toit
    roof(c, 1, 4, 46, 21, 6, "STONE_MID", "STONE_DARK", "STONE_LIGHT")
    c.hline(5, 7, 40, "STONE_LIGHT")
    # grande cheminée
    chimney(c, 30, 1, 8, 12)
    c.hline(2, 38, 44, "GOLD")
    c.px(40, 3, "ROOF_RED_LIGHT")
    # enclume devant
    box(c, 4, 40, 11, 42, "METAL_DARK", dark="STONE_DARK", light="METAL_BASE")
    c.px(3, 41, "METAL_DARK")
    c.px(12, 41, "METAL_DARK")
    box(c, 6, 43, 9, 44, "METAL_DARK")
    c.hline(45, 5, 10, "STONE_DARK")


def draw_moulin_valbois(c: Canvas) -> None:
    # tour du moulin
    stone_wall(c, 10, 12, 37, 62, "STONE_MID", "STONE_DARK", "STONE_LIGHT")
    c.dither(10, 56, 37, 62, "STONE_DARK")
    # porte + fenêtres
    door(c, 20, 50, 26, 61, "WOOD_BASE", "STONE_MID")
    c.hline(61, 18, 28, "STONE_LIGHT")
    window(c, 18, 30, 5, 6, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 26, 38, 5, 6, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    # toit conique
    c.polygon([(23, 0), (8, 13), (38, 13)], "ROOF_RED_DARK")
    c.polygon([(23, 1), (10, 12), (36, 12)], "ROOF_RED_BASE")
    c.line(23, 1, 10, 12, "ROOF_RED_LIGHT")
    c.line(23, 1, 36, 12, "ROOF_RED_DARK")
    for y in range(3, 13, 3):
        t = (y - 1) / 11.0
        left = int(round(23 - 13 * t))
        right = int(round(23 + 13 * t))
        c.hline(y, left + 1, right - 1, "ROOF_RED_DARK")
    c.hline(12, 8, 38, "ROOF_RED_DARK")
    c.px(23, 0, "PARCHMENT")
    # ailes (4)
    mill_sail(c, 23, 22, 22, 45, 3.2)
    mill_sail(c, 23, 22, 22, 135, 3.2)
    mill_sail(c, 23, 22, 22, 225, 3.2)
    mill_sail(c, 23, 22, 22, 315, 3.2)
    c.ellipse(23, 22, 2, 2, "WOOD_DARK")
    c.px(23, 22, "GOLD")


def draw_moulin_eau(c: Canvas) -> None:
    # bâtiment en bois
    box(c, 12, 18, 45, 58, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    for x in range(14, 45, 5):
        c.vline(x, 19, 58, "WOOD_DARK")
    for y in range(22, 58, 6):
        c.hline(y, 13, 45, "WOOD_MID")
    # toit
    roof(c, 10, 4, 46, 19, 10, "ROOF_RED_BASE", "ROOF_RED_DARK", "ROOF_RED_LIGHT")
    # lucarne
    box(c, 25, 10, 31, 18, "WOOD_DARK")
    c.rect(26, 11, 30, 17, "OUTLINE")
    c.px(27, 12, "PARCHMENT")
    # porte + fenêtre
    door(c, 33, 40, 39, 57, "WOOD_BASE", "STONE_MID")
    c.hline(57, 31, 41, "STONE_LIGHT")
    window(c, 17, 30, 5, 6, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    # roue à aubes
    c.ellipse(15, 46, 13, 13, "WOOD_DARK")
    for yy in range(33, 60):
        for xx in range(2, 29):
            if (xx - 15) ** 2 + (yy - 46) ** 2 <= 12 * 12:
                c.img.putpixel((xx, yy), (0, 0, 0, 0))
    c.ellipse(15, 46, 13, 13, "WOOD_DARK")
    for yy in range(33, 60):
        for xx in range(2, 29):
            d2 = (xx - 15) ** 2 + (yy - 46) ** 2
            if 11 * 11 < d2 <= 13 * 13:
                c.px(xx, yy, "WOOD_DARK")
            elif 8 * 8 < d2 <= 9 * 9:
                c.px(xx, yy, "WOOD_MID")
    for k in range(-9, 10):
        c.px(15 + k, 46 + k, "WOOD_MID")
        c.px(15 + k, 46 - k, "WOOD_MID")
    c.px(15, 46, "METAL_DARK")
    # aubes
    for k in range(-12, 13, 4):
        c.vline(15 + k, 40, 52, "WOOD_BASE")
        c.hline(46 + k, 9, 21, "WOOD_BASE")
    # palettes de la roue (pales) pour la lecture « roue à aubes »
    import math

    for k in range(8):
        a = math.radians(k * 45 + 22)
        pxx = int(round(15 + 13 * math.cos(a)))
        pyy = int(round(46 + 13 * math.sin(a)))
        c.rect(pxx - 1, pyy - 1, pxx + 1, pyy + 1, "WOOD_BASE")
        c.px(pxx, pyy, "WOOD_DARK")
        c.px(pxx, pyy - 1, "WOOD_LIGHT")
    # eau + écume
    c.hline(59, 3, 27, "WATER_BASE")
    c.hline(60, 2, 30, "WATER_DARK")
    c.dither(2, 57, 30, 58, "WATER_LIGHT")
    c.px(8, 56, "WATER_FOAM")
    c.px(20, 57, "WATER_FOAM")
    c.px(4, 58, "WATER_FOAM")
    # berge et eau jusqu'au bas du sprite (ancrage)
    c.hline(61, 1, 46, "WATER_BASE")
    c.hline(62, 1, 46, "WATER_DARK")
    c.dither(2, 60, 45, 61, "WATER_LIGHT")
    c.px(6, 61, "WATER_FOAM")
    c.px(24, 61, "WATER_FOAM")
    c.px(33, 61, "WATER_FOAM")
    c.px(40, 60, "WATER_LIGHT")


def draw_tour(c: Canvas) -> None:
    # tour de pierre
    stone_wall(c, 3, 10, 28, 61, "STONE_MID", "STONE_DARK", "STONE_LIGHT")
    c.dither(3, 55, 28, 61, "STONE_DARK")
    # créneaux
    for x in (3, 7, 11, 15, 19, 23, 27):
        c.rect(x, 7, x + 2, 10, "STONE_MID")
        c.hline(7, x, x + 2, "STONE_LIGHT")
        c.px(x + 2, 8, "STONE_DARK")
        c.px(x + 1, 9, "STONE_DARK")
    c.hline(10, 3, 28, "STONE_DARK")
    c.vline(3, 11, 61, "STONE_LIGHT")
    c.vline(28, 11, 61, "STONE_DARK")
    # archères
    for y in (22, 38):
        c.rect(14, y, 16, y + 6, "OUTLINE")
        c.px(15, y + 6, "STONE_DARK")
    # porte cintrée
    c.ellipse(15, 52, 5, 4, "STONE_DARK")
    c.rect(10, 52, 20, 61, "STONE_DARK")
    c.ellipse(15, 52, 4, 3, "WOOD_BASE")
    c.rect(11, 52, 19, 60, "WOOD_BASE")
    for x in range(12, 19, 2):
        c.vline(x, 50, 60, "WOOD_DARK")
    c.px(18, 56, "GOLD")
    c.hline(61, 9, 21, "STONE_LIGHT")
    # base au sol jusqu'au bas du sprite (ancrage)
    c.hline(62, 7, 22, "STONE_DARK")
    c.px(6, 62, "STONE_BASE")
    c.px(23, 62, "STONE_BASE")
    # bannière
    c.vline(24, 12, 20, "METAL_DARK")
    c.polygon([(25, 13), (30, 13), (30, 20), (27, 18), (25, 20)], "CLOTH_RED")
    c.px(27, 15, "GOLD")


def draw_temple_pierre(c: Canvas) -> None:
    # marches
    box(c, 4, 56, 59, 62, "STONE_LIGHT", dark="STONE_DARK", light="STONE_HILITE")
    box(c, 7, 52, 56, 55, "STONE_MID", dark="STONE_DARK", light="STONE_LIGHT")
    c.dither(4, 61, 59, 62, "STONE_DARK")
    # colonnes
    for x in (9, 19, 29, 39, 49):
        box(c, x, 30, x + 4, 51, "STONE_LIGHT", dark="STONE_DARK", light="STONE_HILITE")
        c.vline(x + 1, 31, 51, "STONE_MID")
        c.px(x + 2, 31, "STONE_LIGHT")
        box(c, x - 1, 28, x + 5, 30, "STONE_MID", dark="STONE_DARK", light="STONE_LIGHT")
        box(c, x - 1, 51, x + 5, 52, "STONE_MID", dark="STONE_DARK", light="STONE_LIGHT")
    # porte centrale
    c.rect(26, 36, 37, 51, "STONE_DARK")
    c.ellipse(31, 36, 5, 5, "STONE_DARK")
    c.rect(27, 36, 36, 51, "WOOD_DARK")
    c.ellipse(31, 36, 4, 4, "WOOD_DARK")
    c.rect(28, 37, 35, 51, "WOOD_BASE")
    for x in range(29, 35, 2):
        c.vline(x, 37, 51, "WOOD_DARK")
    c.px(34, 44, "GOLD")
    # entablement
    box(c, 5, 22, 58, 27, "STONE_MID", dark="STONE_DARK", light="STONE_LIGHT")
    c.dither(6, 23, 57, 23, "STONE_HILITE")
    # fronton
    c.polygon([(31, 3), (3, 22), (60, 22)], "STONE_MID")
    c.polygon([(31, 5), (6, 21), (57, 21)], "STONE_LIGHT")
    c.line(31, 3, 3, 22, "STONE_DARK")
    c.line(31, 3, 60, 22, "STONE_DARK")
    c.hline(22, 3, 60, "STONE_DARK")
    c.hline(21, 6, 57, "STONE_BASE")
    # ornement doré
    c.vline(31, 8, 18, "GOLD")
    c.hline(12, 28, 34, "GOLD")
    c.px(31, 10, "GOLD")
    c.px(28, 14, "GOLD")
    c.px(34, 14, "GOLD")


def draw_temple_eliandre(c: Canvas) -> None:
    # socle
    box(c, 6, 56, 57, 62, "STONE_HILITE", dark="STONE_DARK", light="SNOW_LIGHT")
    c.dither(6, 61, 57, 62, "STONE_LIGHT")
    # nef élancée
    box(c, 14, 26, 49, 55, "STONE_LIGHT", dark="STONE_DARK", light="STONE_HILITE")
    stone_wall(c, 14, 26, 49, 55, "STONE_LIGHT", "STONE_MID", "SNOW_BASE")
    # arche d'entrée
    c.ellipse(31, 42, 8, 8, "STONE_MID")
    c.rect(23, 42, 40, 55, "STONE_MID")
    c.ellipse(31, 42, 6, 6, "WOOD_DARK")
    c.rect(25, 42, 38, 55, "WOOD_DARK")
    c.rect(26, 43, 37, 55, "WOOD_BASE")
    for x in range(27, 37, 3):
        c.vline(x, 41, 55, "WOOD_DARK")
    c.px(36, 49, "GOLD")
    # fenêtres hautes
    for x in (17, 43):
        box(c, x, 30, x + 3, 38, "STONE_MID")
        c.rect(x + 1, 31, x + 2, 37, "WATER_LIGHT")
        c.px(x + 1, 31, "PARCHMENT")
    # flèches latérales
    for x in (10, 50):
        box(c, x, 22, x + 4, 55, "STONE_LIGHT", dark="STONE_DARK", light="STONE_HILITE")
        c.polygon([(x + 2, 10), (x - 1, 23), (x + 5, 23)], "ROOF_BLUE_BASE")
        c.line(x + 2, 10, x - 1, 23, "ROOF_BLUE_DARK")
        c.line(x + 2, 10, x + 5, 23, "ROOF_BLUE_LIGHT")
        c.px(x + 2, 9, "GOLD")
    # toit principal bleu
    c.polygon([(31, 4), (12, 26), (51, 26)], "ROOF_BLUE_BASE")
    c.polygon([(31, 6), (15, 25), (48, 25)], "ROOF_BLUE_LIGHT")
    c.line(31, 4, 12, 26, "ROOF_BLUE_DARK")
    c.line(31, 4, 51, 26, "ROOF_BLUE_DARK")
    c.hline(26, 12, 51, "ROOF_BLUE_DARK")
    for y in range(10, 26, 4):
        t = (y - 6) / 19.0
        left = int(round(31 - 16 * t))
        right = int(round(31 + 16 * t))
        c.hline(y, left + 1, right - 1, "ROOF_BLUE_DARK")
    c.px(31, 3, "GOLD")
    c.vline(31, 7, 12, "GOLD")
    c.px(29, 11, "PARCHMENT")
    c.px(33, 11, "PARCHMENT")


def draw_maison_maire(c: Canvas) -> None:
    # soubassement
    stone_wall(c, 2, 46, 45, 62, "STONE_MID", "STONE_DARK", "STONE_LIGHT")
    # étage noble
    plaster_wall(c, 2, 24, 45, 45, "PARCHMENT", "WOOD_DARK", "SAND_LIGHT")
    c.vline(15, 24, 45, "WOOD_DARK")
    c.vline(30, 24, 45, "WOOD_DARK")
    c.hline(35, 2, 45, "WOOD_DARK")
    # balcon
    c.rect(12, 34, 35, 36, "STONE_LIGHT")
    for x in range(13, 35, 2):
        c.vline(x, 31, 33, "WOOD_DARK")
    c.hline(31, 12, 35, "WOOD_DARK")
    # porte + fenêtres
    door(c, 20, 49, 26, 61, "WOOD_BASE", "STONE_MID")
    c.hline(61, 18, 28, "STONE_LIGHT")
    for x in (5, 35):
        window(c, x, 26, 5, 7, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
        window(c, x, 40, 5, 7, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    # toit bleu
    roof(c, 1, 5, 46, 25, 12, "ROOF_BLUE_BASE", "ROOF_BLUE_DARK", "ROOF_BLUE_LIGHT")
    chimney(c, 34, 2, 5, 8)
    # lucarne d'horloge sur le toit
    c.polygon([(18, 12), (29, 12), (26, 9), (21, 9)], "ROOF_BLUE_DARK")
    box(c, 19, 12, 28, 21, "ROOF_BLUE_LIGHT", dark="ROOF_BLUE_DARK", light="ROOF_BLUE_BASE")
    c.ellipse(23.5, 17, 2.5, 2.5, "PARCHMENT")
    c.px(23, 16, "WOOD_DARK")
    c.px(23, 17, "WOOD_DARK")
    c.px(24, 17, "WOOD_DARK")
    c.px(26, 14, "ROOF_BLUE_DARK")
    # drapeau
    c.vline(24, 3, 8, "METAL_DARK")
    c.polygon([(25, 3), (30, 5), (25, 7)], "CLOTH_BLUE")
    c.px(26, 5, "GOLD")


# ---------------------------------------------------------------------------
# MOBILIER
# ---------------------------------------------------------------------------
def draw_table(c: Canvas) -> None:
    # plateau
    box(c, 1, 4, 14, 8, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    c.hline(5, 2, 13, "WOOD_LIGHT")
    c.hline(8, 1, 14, "WOOD_DARK")
    # pieds
    box(c, 3, 9, 4, 14, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    box(c, 11, 9, 12, 14, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    # assiette + chope
    c.ellipse(4, 6, 2, 1, "PARCHMENT")
    c.px(4, 6, "SAND_LIGHT")
    box(c, 10, 4, 12, 6, "GOLD", dark="SAND_DARK", light="SAND_LIGHT")
    c.px(9, 5, "GOLD")


def draw_chaise_bois(c: Canvas) -> None:
    # dossier
    box(c, 3, 2, 12, 8, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    c.hline(5, 4, 11, "WOOD_DARK")
    c.hline(7, 4, 11, "WOOD_DARK")
    c.vline(7, 2, 8, "WOOD_MID")
    # assise
    box(c, 2, 9, 13, 11, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    c.hline(9, 2, 13, "WOOD_LIGHT")
    # pieds
    box(c, 3, 12, 4, 14, "WOOD_DARK", dark="STONE_DARK", light="WOOD_BASE")
    box(c, 11, 12, 12, 14, "WOOD_DARK", dark="STONE_DARK", light="WOOD_BASE")


def draw_banc(c: Canvas) -> None:
    # dossier
    box(c, 1, 3, 14, 7, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    c.hline(5, 2, 13, "WOOD_DARK")
    # assise
    box(c, 1, 8, 14, 10, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    c.hline(8, 2, 13, "WOOD_LIGHT")
    # pieds
    for x in (3, 11):
        box(c, x, 11, x + 1, 14, "WOOD_DARK", dark="STONE_DARK", light="WOOD_BASE")
    c.vline(3, 3, 7, "WOOD_DARK")
    c.vline(11, 3, 7, "WOOD_DARK")


def draw_etagere(c: Canvas) -> None:
    # cadre
    box(c, 1, 1, 14, 14, "WOOD_DARK", dark="STONE_DARK", light="WOOD_BASE")
    c.rect(2, 2, 13, 13, "WOOD_BASE")
    # tablettes
    for y in (5, 9, 13):
        c.hline(y, 2, 13, "WOOD_DARK")
        c.hline(y + 1, 2, 13, "WOOD_MID")
    # livres
    books = ((2, 2, "CLOTH_RED"), (3, 2, "CLOTH_BLUE"), (4, 2, "CLOTH_GREEN"),
             (6, 2, "GOLD"), (7, 2, "CLOTH_PURPLE"), (9, 2, "CLOTH_RED"),
             (2, 6, "CLOTH_BLUE"), (3, 6, "GOLD"), (4, 6, "CLOTH_GREEN"),
             (7, 6, "PARCHMENT"), (8, 6, "CLOTH_RED"), (10, 6, "CLOTH_BLUE"),
             (2, 10, "CLOTH_GREEN"), (3, 10, "CLOTH_PURPLE"), (5, 10, "GOLD"),
             (9, 10, "CLOTH_RED"), (10, 10, "PARCHMENT"), (11, 10, "CLOTH_BLUE"))
    for x, y, color in books:
        c.vline(x, y, y + 2, color)
        c.px(x, y, "PARCHMENT")
    c.hline(14, 1, 14, "WOOD_DARK")


def draw_lit_paille(c: Canvas) -> None:
    # cadre
    box(c, 1, 3, 14, 14, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    # tête de lit
    box(c, 1, 2, 14, 5, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    # matelas de paille
    c.rect(2, 6, 13, 11, "SAND_BASE")
    c.dither(2, 6, 13, 11, "SAND_LIGHT")
    c.hline(11, 2, 13, "SAND_DARK")
    # oreiller
    box(c, 3, 6, 6, 9, "PARCHMENT", dark="SAND_DARK", light="SNOW_LIGHT")
    # couverture
    c.rect(7, 6, 13, 11, "CLOTH_RED")
    c.dither(7, 6, 10, 8, "CLOTH_BROWN")
    c.hline(11, 7, 13, "CLOTH_BROWN")
    c.vline(7, 6, 11, "CLOTH_BROWN")
    # pieds
    c.px(2, 14, "WOOD_DARK")
    c.px(13, 14, "WOOD_DARK")


# ---------------------------------------------------------------------------
# VÉHICULES
# ---------------------------------------------------------------------------
def draw_charrette(c: Canvas) -> None:
    # caisse
    box(c, 5, 8, 27, 14, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    for x in range(7, 27, 4):
        c.vline(x, 8, 14, "WOOD_DARK")
    c.hline(11, 5, 27, "WOOD_BASE")
    # ridelles
    c.rect(5, 6, 6, 14, "WOOD_BASE")
    c.rect(26, 6, 27, 14, "WOOD_BASE")
    c.hline(6, 5, 27, "WOOD_LIGHT")
    # timon
    c.hline(12, 0, 5, "WOOD_DARK")
    c.hline(11, 0, 5, "WOOD_BASE")
    c.px(1, 11, "WOOD_DARK")
    # roues
    wheel(c, 10, 17, 5)
    wheel(c, 22, 17, 5)
    c.hline(22, 9, 23, "METAL_DARK")


def draw_charrette_valbois(c: Canvas) -> None:
    # charrette chargée : foin + tonneau + liseré rouge
    draw_charrette(c)
    # cargaison
    c.ellipse(15, 6, 7, 3, "SAND_BASE")
    c.ellipse(14, 5, 5, 2, "SAND_LIGHT")
    c.line(9, 6, 12, 4, "SAND_HILITE")
    c.line(14, 4, 19, 6, "SAND_DARK")
    c.line(17, 4, 21, 6, "SAND_HILITE")
    box(c, 21, 3, 25, 7, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    c.hline(5, 21, 25, "METAL_DARK")
    # liseré rouge
    c.hline(14, 5, 27, "ROOF_RED_BASE")
    c.px(5, 13, "ROOF_RED_LIGHT")
    c.px(27, 13, "ROOF_RED_LIGHT")


def draw_brouette(c: Canvas) -> None:
    # roue avant (à gauche, sous l'avant de la cuve)
    wheel(c, 5, 12, 2, rim="METAL_DARK", spoke="METAL_BASE", hub="METAL_DARK")
    # cuve (trapèze)
    c.polygon([(6, 4), (14, 4), (13, 9), (7, 9)], "WOOD_MID")
    c.polygon([(7, 5), (13, 5), (12, 8), (8, 8)], "WOOD_BASE")
    c.hline(4, 6, 14, "WOOD_LIGHT")
    c.hline(9, 7, 13, "WOOD_DARK")
    c.line(6, 4, 7, 9, "WOOD_DARK")
    c.line(14, 4, 13, 9, "WOOD_DARK")
    c.px(9, 6, "WOOD_LIGHT")
    c.px(10, 7, "WOOD_LIGHT")
    # bras et poignée
    c.hline(8, 12, 14, "WOOD_DARK")
    c.hline(7, 12, 14, "WOOD_BASE")
    c.px(14, 7, "WOOD_LIGHT")
    # pied arrière
    c.vline(11, 9, 14, "WOOD_DARK")
    c.px(10, 14, "WOOD_DARK")
    c.px(12, 14, "WOOD_DARK")


def draw_etale_marche(c: Canvas) -> None:
    # poteaux
    for x in (3, 27):
        box(c, x, 14, x + 1, 30, "WOOD_DARK", dark="STONE_DARK", light="WOOD_BASE")
    # auvent rayé
    c.polygon([(1, 3), (30, 3), (29, 9), (2, 9)], "ROOF_RED_BASE")
    for x in range(2, 30, 4):
        c.rect(x, 3, x + 1, 8, "PARCHMENT")
    c.hline(9, 2, 29, "ROOF_RED_DARK")
    for x in range(2, 30, 4):
        c.px(x, 9, "WOOD_DARK")
    c.hline(3, 1, 30, "ROOF_RED_LIGHT")
    # comptoir
    box(c, 3, 16, 28, 24, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    c.hline(18, 4, 27, "WOOD_DARK")
    c.rect(4, 15, 27, 16, "WOOD_LIGHT")
    # marchandises : cagettes, pains, pommes, poteries
    box(c, 5, 11, 10, 15, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    c.px(6, 12, "ROOF_RED_LIGHT")
    c.px(8, 12, "ROOF_RED_LIGHT")
    c.px(7, 13, "ROOF_RED_LIGHT")
    c.ellipse(8, 10, 2, 1, "SAND_LIGHT")
    box(c, 12, 10, 17, 15, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    c.ellipse(14, 11, 1, 1, "GOLD")
    c.ellipse(15, 12, 1, 1, "GOLD")
    c.ellipse(13, 12, 1, 1, "SAND_LIGHT")
    # poteries
    c.ellipse(21, 12, 2, 2, "BUILDING_BASE")
    c.px(21, 11, "BUILDING_LIGHT")
    c.ellipse(25, 12, 1, 2, "ROOF_RED_BASE")
    c.px(25, 10, "ROOF_RED_LIGHT")
    # tablier du comptoir
    c.rect(3, 24, 28, 26, "WOOD_BASE")
    c.dither(3, 24, 28, 26, "WOOD_DARK")
    c.hline(26, 3, 28, "WOOD_DARK")
    # caisses au sol
    box(c, 2, 27, 7, 30, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    c.line(3, 28, 6, 30, "WOOD_DARK")
    box(c, 23, 27, 29, 30, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    c.line(24, 28, 28, 30, "WOOD_DARK")


# ---------------------------------------------------------------------------
# SPÉCIFICATIONS (ordre = priorité de correspondance `match`)
# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# VARIANTES (même taille / cells / anchor / shadow que le rect principal)
# ---------------------------------------------------------------------------
def _tree(c: Canvas, trunk: Tuple[int, int], trunk_top: int, lobes: Sequence,
          leaf: Tuple[str, str, str], roots: Sequence = (), fruits: Sequence = (),
          highlights: Sequence = (), darks: Sequence = ()) -> None:
    """Arbre feuillu paramétrable : tronc évasé + houppier multi-lobes + détails."""
    x0, x1 = trunk
    box(c, x0, trunk_top, x1, c.h - 2, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    for x in (x0 - 1, x1 + 1):
        c.vline(x, c.h - 4, c.h - 2, "WOOD_BASE")
        c.px(x, c.h - 2, "WOOD_DARK")
    for (x, y) in roots:
        c.px(x, y, "WOOD_BASE")
        c.px(x, y - 1, "WOOD_DARK")
    for (cx, cy, rx, ry) in lobes:
        ell(c, cx, cy, rx, ry, leaf[0], dark=leaf[1], light=leaf[2], outline=leaf[1])
    for (x, y) in highlights:
        c.px(x, y, leaf[2])
    for (x, y) in darks:
        c.px(x, y, leaf[1])
    for (x, y, color) in fruits:
        c.px(x, y, color)


def _fir(c: Canvas, tiers: Sequence, leaf: Tuple[str, str, str]) -> None:
    """Conifère paramétrable : étages triangulaires + tronc + éclats de lumière."""
    last_base = tiers[-1][1]
    box(c, 7, last_base - 3, 9, c.h - 2, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    for x in (6, 10):
        c.px(x, c.h - 2, "WOOD_BASE")
    for (apex, basey, half) in tiers:
        c.polygon([(8, apex), (8 - half, basey), (8 + half, basey)], leaf[0])
        c.line(8, apex, 8 + half, basey, leaf[1])
        c.hline(basey, 8 - half, 8 + half, leaf[1])
        span = max(1, basey - apex)
        for k in range(2, span - 1, 2):
            xx = 8 - max(1, (half * k) // span) + 1
            yy = apex + k
            c.px(xx, yy, leaf[2])
            if k % 4 == 0:
                c.px(xx + 1, yy, leaf[2])
    c.px(8, tiers[0][0] - 1, leaf[1])


def _bush(c: Canvas, lobes: Sequence, leaf: Tuple[str, str, str],
          berries: Sequence = (), flowers: Sequence = ()) -> None:
    """Buisson paramétrable (baies et/ou fleurs)."""
    for (cx, cy, rx, ry) in lobes:
        ell(c, cx, cy, rx, ry, leaf[0], dark=leaf[1], light=leaf[2], outline=leaf[1])
    c.hline(c.h - 2, 2, 13, leaf[1])
    for (x, y, color) in berries:
        c.px(x, y, color)
    for (x, y) in flowers:
        for dx, dy in ((0, -1), (0, 1), (-1, 0), (1, 0)):
            c.px(x + dx, y + dy, "PARCHMENT")
        c.px(x, y, "GOLD")


def _meadow(c: Canvas, flowers: Sequence) -> None:
    """Parterre de fleurs sauvages paramétrable."""
    c.hline(c.h - 2, 2, 13, "GRASS_DARK")
    c.dither(2, c.h - 4, 13, c.h - 3, "GRASS_MID")
    for x, h in ((2, 4), (7, 5), (13, 4)):
        c.line(x, c.h - 2, x, c.h - 2 - h, "GRASS_BASE")
        c.px(x + 1, c.h - 4, "GRASS_LIGHT")
    for (x, y, petal, center) in flowers:
        c.vline(x, y + 1, c.h - 3, "GRASS_DARK")
        c.px(x, y - 1, petal)
        c.px(x, y + 1, petal)
        c.px(x - 1, y, petal)
        c.px(x + 1, y, petal)
        c.px(x, y, center)
    c.px(6, c.h - 6, "GRASS_BASE")


def _mushroom(c: Canvas, x: int, base_y: int) -> None:
    """Petit champignon (capuchon rouge, pied clair)."""
    c.vline(x, base_y - 1, base_y, "PARCHMENT")
    c.px(x, base_y, "SAND_DARK")
    c.hline(base_y - 2, x - 1, x + 1, "ROOF_RED_LIGHT")
    c.px(x, base_y - 3, "ROOF_RED_LIGHT")
    c.px(x - 1, base_y - 3, "ROOF_RED_BASE")
    c.px(x + 1, base_y - 3, "ROOF_RED_BASE")
    c.px(x - 1, base_y - 2, "ROOF_RED_BASE")
    c.px(x + 1, base_y - 2, "ROOF_RED_BASE")


# --- Végétation : arbre_valbois (3 variantes) ------------------------------
def draw_arbre_valbois_v1(c: Canvas) -> None:
    """Variante haute et fruitée (houppier ovale, nombreux fruits dorés)."""
    _tree(c, (6, 9), 19, [(8, 12, 5, 8), (6, 6, 4, 4), (10, 6, 4, 4)],
          ("GRASS_MID", "GRASS_DARK", "GRASS_LIGHT"),
          highlights=[(5, 7), (6, 10), (9, 6), (10, 9), (4, 13), (12, 13)],
          darks=[(7, 2), (9, 15), (6, 17)],
          fruits=[(4, 8, "GOLD"), (11, 7, "GOLD"), (7, 13, "GOLD"), (12, 14, "GOLD"), (5, 15, "GOLD")])


def draw_arbre_valbois_v2(c: Canvas) -> None:
    """Variante large et plate (houppier étalé, sans fruits)."""
    _tree(c, (6, 9), 20, [(8, 14, 6, 4), (4, 10, 4, 3), (12, 10, 4, 3), (8, 8, 4, 3), (8, 16, 4, 2)],
          ("GRASS_MID", "GRASS_DARK", "GRASS_HILITE"),
          highlights=[(4, 8), (5, 11), (11, 7), (12, 11), (8, 6), (3, 13), (13, 13)],
          darks=[(7, 4), (9, 18), (5, 17)])


def draw_arbre_valbois_v3(c: Canvas) -> None:
    """Variante dense et sombre (feuillage forêt, baies rouges)."""
    _tree(c, (6, 9), 18, [(8, 12, 6, 6), (4, 8, 4, 4), (12, 8, 4, 4), (8, 5, 4, 3),
                           (6, 16, 3, 2), (10, 16, 3, 2)],
          ("FOREST_LIGHT", "FOREST_DARK", "GRASS_LIGHT"),
          highlights=[(5, 6), (9, 5), (4, 11), (12, 11), (7, 15)],
          darks=[(8, 2), (6, 10), (11, 15)],
          fruits=[(3, 13, "ROOF_RED_LIGHT"), (12, 7, "ROOF_RED_LIGHT"), (7, 9, "ROOF_RED_LIGHT")])


# --- Végétation : arbre (2 variantes) --------------------------------------
def draw_arbre_v1(c: Canvas) -> None:
    """Variante sombre et étroite, champignons au pied."""
    _tree(c, (6, 9), 18, [(8, 12, 5, 8), (8, 5, 4, 3)],
          ("FOREST_BASE", "FOREST_DARK", "FOREST_LIGHT"),
          highlights=[(6, 7), (9, 4), (5, 10), (11, 9), (7, 15)],
          darks=[(8, 2), (6, 16), (10, 16)])
    _mushroom(c, 4, c.h - 2)
    _mushroom(c, 11, c.h - 2)


def draw_arbre_v2(c: Canvas) -> None:
    """Variante large et claire, houppier en lobes multiples."""
    _tree(c, (6, 9), 17, [(8, 12, 7, 6), (3, 9, 4, 4), (13, 9, 4, 4), (8, 5, 4, 3)],
          ("FOREST_BASE", "FOREST_DARK", "GRASS_LIGHT"),
          highlights=[(4, 7), (6, 10), (11, 6), (12, 10), (8, 4), (3, 11), (14, 11)],
          darks=[(8, 17), (5, 16), (11, 16)])


# --- Végétation : chene_isole (2 variantes) -------------------------------
def draw_chene_isole_v1(c: Canvas) -> None:
    """Chêne massif et sombre, houppier très large."""
    _tree(c, (13, 18), 18,
          [(16, 12, 14, 9), (6, 7, 5, 4), (26, 7, 5, 4), (16, 4, 7, 4),
           (9, 18, 6, 4), (23, 18, 6, 4)],
          ("FOREST_BASE", "FOREST_DARK", "FOREST_LIGHT"),
          roots=[(10, 30), (9, 29), (21, 30), (22, 29)],
          highlights=[(6, 5), (8, 9), (13, 4), (17, 8), (24, 5), (26, 9), (10, 14), (22, 14)],
          darks=[(5, 7), (15, 3), (20, 3), (27, 7), (4, 12), (28, 12), (12, 20), (20, 20)])


def draw_chene_isole_v2(c: Canvas) -> None:
    """Chêne clair et noueux, racines apparentes et glands."""
    _tree(c, (13, 18), 19,
          [(16, 13, 12, 8), (7, 8, 5, 4), (25, 8, 5, 4), (16, 5, 6, 4),
           (11, 19, 5, 3), (21, 19, 5, 3)],
          ("GRASS_MID", "GRASS_DARK", "GRASS_HILITE"),
          roots=[(10, 31), (9, 30), (22, 31), (23, 30)],
          highlights=[(7, 6), (9, 10), (15, 4), (18, 9), (24, 6), (26, 10), (12, 15)],
          darks=[(16, 2), (10, 21), (22, 21)])
    for (x, y) in ((6, 16), (25, 15), (16, 20)):
        c.px(x, y, "SAND_LIGHT")
        c.px(x, y + 1, "GOLD")


# --- Végétation : sapin (3 variantes) -------------------------------------
def draw_sapin_v1(c: Canvas) -> None:
    """Sapin haut et étroit (4 étages)."""
    _fir(c, [(2, 10, 5), (8, 16, 6), (14, 22, 7), (20, 28, 8)],
         ("FOREST_BASE", "FOREST_DARK", "FOREST_LIGHT"))


def draw_sapin_v2(c: Canvas) -> None:
    """Sapin touffu et large (3 étages, pointes claires)."""
    _fir(c, [(3, 12, 7), (9, 20, 8), (17, 27, 8)],
         ("FOREST_BASE", "FOREST_DARK", "GRASS_LIGHT"))


def draw_sapin_v3(c: Canvas) -> None:
    """Sapin élancé vert clair (5 étages)."""
    _fir(c, [(2, 8, 4), (6, 13, 5), (11, 18, 6), (16, 23, 7), (21, 28, 8)],
         ("GRASS_MID", "GRASS_DARK", "GRASS_LIGHT"))


# --- Végétation : buisson (2 variantes) -----------------------------------
def draw_buisson_v1(c: Canvas) -> None:
    """Buisson fleuri (petites fleurs blanches à cœur doré)."""
    _bush(c, [(8, 11, 5, 4), (3, 12, 3, 2), (13, 12, 3, 2)],
          ("GRASS_MID", "GRASS_DARK", "GRASS_HILITE"),
          flowers=[(5, 8), (9, 6), (11, 10), (3, 10), (7, 11)])
    c.px(6, 12, "GRASS_HILITE")
    c.px(10, 9, "GRASS_HILITE")


def draw_buisson_v2(c: Canvas) -> None:
    """Buisson sombre couvert de baies."""
    _bush(c, [(8, 11, 6, 4), (4, 9, 3, 3), (12, 9, 3, 3)],
          ("FOREST_BASE", "FOREST_DARK", "FOREST_LIGHT"),
          berries=[(4, 10, "ROOF_RED_LIGHT"), (7, 9, "GOLD"), (10, 10, "ROOF_RED_LIGHT"),
                   (12, 11, "ROOF_RED_LIGHT"), (6, 12, "GOLD"), (9, 12, "ROOF_RED_LIGHT"),
                   (3, 12, "GOLD")])
    c.px(5, 8, "FOREST_LIGHT")
    c.px(11, 8, "FOREST_LIGHT")


# --- Végétation : fleurs_sauvages (2 variantes) ---------------------------
def draw_fleurs_sauvages_v1(c: Canvas) -> None:
    """Parterre haut, fleurs violettes et bleues."""
    _meadow(c, [(4, 6, "CLOTH_PURPLE", "GOLD"), (9, 4, "WATER_LIGHT", "GOLD"),
                (12, 7, "CLOTH_PURPLE", "GOLD"), (6, 10, "WATER_LIGHT", "PARCHMENT")])
    c.px(2, 9, "CLOTH_PURPLE")


def draw_fleurs_sauvages_v2(c: Canvas) -> None:
    """Parterre bas, fleurs dorées et blanches."""
    _meadow(c, [(3, 8, "GOLD", "PARCHMENT"), (7, 10, "PARCHMENT", "GOLD"),
                (10, 7, "GOLD", "PARCHMENT"), (13, 10, "PARCHMENT", "GOLD"),
                (5, 7, "PARCHMENT", "GOLD")])
    c.px(11, 12, "GOLD")


# --- Végétation : rocher (2 variantes) ------------------------------------
def draw_rocher_v1(c: Canvas) -> None:
    """Rocher moussu (taches de mousse sur le dessus)."""
    ell(c, 8, 10, 5, 4, "STONE_MID", dark="STONE_DARK", light="STONE_LIGHT", outline="STONE_DARK")
    ell(c, 13, 12, 2, 2, "STONE_BASE", dark="STONE_DARK", light="STONE_MID", outline="STONE_DARK")
    c.hline(14, 3, 12, "STONE_DARK")
    c.line(6, 8, 7, 10, "STONE_DARK")
    c.px(4, 9, "STONE_HILITE")
    c.px(5, 8, "STONE_HILITE")
    # mousse
    c.dither(3, 6, 8, 8, "GRASS_MID")
    for x, y in ((3, 7), (4, 6), (6, 6), (7, 7), (5, 9)):
        c.px(x, y, "GRASS_HILITE")
    c.px(9, 7, "GRASS_MID")
    c.px(11, 11, "GRASS_MID")


def draw_rocher_v2(c: Canvas) -> None:
    """Rocher fendu en deux blocs + cailloux."""
    c.polygon([(1, 13), (3, 7), (7, 5), (9, 8), (8, 10), (10, 13)], "STONE_MID")
    c.polygon([(3, 8), (7, 6), (8, 8), (6, 10), (4, 11)], "STONE_LIGHT")
    c.line(1, 13, 3, 7, "STONE_DARK")
    c.line(3, 7, 7, 5, "STONE_HILITE")
    c.line(7, 5, 9, 8, "STONE_DARK")
    c.line(9, 8, 8, 10, "STONE_DARK")
    c.line(8, 10, 10, 13, "STONE_DARK")
    c.hline(13, 1, 10, "STONE_DARK")
    # fissure
    c.line(6, 6, 5, 9, "STONE_DARK")
    c.line(5, 9, 7, 12, "STONE_DARK")
    # second bloc + cailloux
    ell(c, 12, 12, 3, 2, "STONE_BASE", dark="STONE_DARK", light="STONE_MID", outline="STONE_DARK")
    c.hline(14, 2, 13, "STONE_DARK")
    c.px(10, 13, "STONE_LIGHT")
    c.px(2, 14, "STONE_LIGHT")


# --- Végétation : tas_foin (2 variantes) ----------------------------------
def draw_tas_foin_v1(c: Canvas) -> None:
    """Meule haute avec fourche plantée."""
    ell(c, 7, 8, 5, 5, "SAND_BASE", dark="SAND_DARK", light="SAND_LIGHT", outline="DIRT_DARK")
    ell(c, 8, 13, 6, 2, "SAND_BASE", dark="SAND_DARK", light="SAND_LIGHT", outline="DIRT_DARK")
    for x0, y0, x1, y1 in ((3, 6, 5, 3), (4, 10, 8, 6), (7, 11, 10, 8), (3, 12, 6, 10)):
        c.line(x0, y0, x1, y1, "SAND_HILITE")
    for x0, y0, x1, y1 in ((2, 9, 4, 7), (5, 12, 8, 10)):
        c.line(x0, y0, x1, y1, "SAND_DARK")
    c.vline(5, 5, 13, "DIRT_DARK")
    # fourche
    c.vline(12, 3, 14, "WOOD_BASE")
    c.px(12, 2, "METAL_DARK")
    c.px(11, 2, "METAL_DARK")
    c.px(13, 2, "METAL_DARK")
    c.px(11, 3, "METAL_BASE")
    c.px(13, 3, "METAL_BASE")


def draw_tas_foin_v2(c: Canvas) -> None:
    """Botte de foin carrée cerclée de cordes."""
    c.rect(3, 5, 12, 14, "SAND_BASE")
    c.hline(5, 3, 12, "SAND_LIGHT")
    c.hline(6, 3, 12, "SAND_LIGHT")
    c.vline(3, 5, 14, "SAND_DARK")
    c.vline(12, 5, 14, "SAND_DARK")
    c.hline(14, 3, 12, "SAND_DARK")
    # brins
    for x0, y0, x1, y1 in ((4, 7, 7, 5), (6, 9, 9, 7), (8, 11, 11, 9), (4, 12, 7, 10), (8, 13, 11, 11)):
        c.line(x0, y0, x1, y1, "SAND_HILITE")
    # cordes
    for x in (5, 10):
        c.vline(x, 5, 14, "DIRT_DARK")
        c.px(x, 8, "SAND_LIGHT")
        c.px(x, 11, "SAND_LIGHT")
    c.px(3, 6, "SAND_HILITE")


# --- Objets : tonneau (2 variantes) ---------------------------------------
def draw_tonneau_v1(c: Canvas) -> None:
    """Tonneau couché (cercle de fond visible + robinet)."""
    c.ellipse(2, 10, 2, 4, "WOOD_LIGHT")
    c.ellipse(2, 10, 1, 3, "WOOD_MID")
    c.rect(3, 6, 14, 14, "WOOD_MID")
    c.ellipse(14, 10, 2, 4, "WOOD_BASE")
    c.hline(6, 3, 13, "WOOD_LIGHT")
    c.hline(14, 3, 13, "WOOD_DARK")
    for x in (5, 8, 11):
        c.vline(x, 6, 14, "METAL_DARK")
        c.px(x, 8, "METAL_BASE")
    c.px(13, 11, "METAL_DARK")
    c.px(14, 11, "GOLD")
    c.px(14, 12, "GOLD")
    # douves
    for x in (6, 9, 12):
        c.vline(x, 7, 13, "WOOD_BASE")
    c.px(3, 10, "WOOD_LIGHT")


def draw_tonneau_v2(c: Canvas) -> None:
    """Tonneau ouvert rempli de grain + louche."""
    box(c, 3, 5, 12, 14, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    # ouverture
    ell(c, 8, 5, 5, 2, "WOOD_LIGHT")
    c.dither(4, 4, 11, 5, "SAND_BASE")
    c.px(5, 5, "SAND_LIGHT")
    c.px(9, 4, "SAND_LIGHT")
    c.px(7, 4, "GOLD")
    c.px(10, 5, "GOLD")
    # cercles
    for y in (7, 10, 13):
        c.hline(y, 3, 12, "METAL_DARK")
        c.px(3, y, "METAL_BASE")
    for x in (5, 8, 11):
        c.vline(x, 6, 13, "WOOD_BASE")
    # louche
    c.line(12, 9, 9, 7, "WOOD_LIGHT")
    c.px(12, 9, "METAL_DARK")
    c.px(9, 6, "WOOD_LIGHT")


# --- Bâtiments : maison (2 variantes) ------------------------------------
def draw_maison_v1(c: Canvas) -> None:
    """Façade bleue, porte à droite, jardinières fleuries."""
    stone_wall(c, 2, 34, 45, 46, "STONE_MID", "STONE_DARK", "STONE_LIGHT")
    plaster_wall(c, 2, 19, 45, 33, "PARCHMENT", "WOOD_DARK", "SAND_LIGHT")
    c.vline(15, 19, 33, "WOOD_DARK")
    c.vline(30, 19, 33, "WOOD_DARK")
    c.hline(26, 2, 45, "WOOD_DARK")
    door(c, 32, 25, 38, 41, "WOOD_BASE", "STONE_MID")
    c.hline(42, 30, 40, "STONE_LIGHT")
    c.hline(43, 29, 41, "STONE_MID")
    window(c, 6, 22, 5, 6, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 20, 22, 5, 6, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 37, 30, 5, 5, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    roof(c, 1, 3, 46, 20, 14, "ROOF_BLUE_BASE", "ROOF_BLUE_DARK", "ROOF_BLUE_LIGHT")
    chimney(c, 8, 0, 6, 9)
    for x0 in (5, 19):
        c.hline(30, x0, x0 + 7, "WOOD_DARK")
        for x in range(x0 + 1, x0 + 7, 2):
            c.px(x, 29, "ROOF_RED_LIGHT")
            c.px(x + 1, 29, "GOLD")
    c.px(7, 29, "ROOF_RED_LIGHT")
    c.px(21, 29, "ROOF_RED_LIGHT")


def draw_maison_v2(c: Canvas) -> None:
    """Façade à colombages riches, toit d'ardoise, porte à gauche + auvent."""
    stone_wall(c, 2, 34, 45, 46, "STONE_BASE", "STONE_DARK", "STONE_MID")
    plaster_wall(c, 2, 19, 45, 33, "PARCHMENT", "WOOD_DARK", "SAND_LIGHT")
    c.vline(15, 19, 33, "WOOD_DARK")
    c.vline(30, 19, 33, "WOOD_DARK")
    c.vline(45, 19, 33, "WOOD_DARK")
    c.hline(26, 2, 45, "WOOD_DARK")
    # croisillons de colombage
    c.line(3, 20, 14, 25, "WOOD_DARK")
    c.line(14, 20, 3, 25, "WOOD_DARK")
    c.line(17, 27, 28, 32, "WOOD_DARK")
    c.line(28, 27, 17, 32, "WOOD_DARK")
    door(c, 8, 25, 14, 41, "WOOD_BASE", "STONE_MID")
    c.polygon([(5, 23), (17, 23), (16, 26), (6, 26)], "ROOF_RED_BASE")
    c.hline(23, 5, 17, "ROOF_RED_LIGHT")
    c.hline(26, 5, 17, "ROOF_RED_DARK")
    c.hline(42, 6, 16, "STONE_LIGHT")
    c.hline(43, 5, 17, "STONE_MID")
    window(c, 20, 21, 5, 6, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 34, 21, 5, 6, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 34, 29, 5, 5, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    roof(c, 1, 3, 46, 20, 10, "STONE_MID", "STONE_DARK", "STONE_LIGHT")
    c.hline(4, 11, 36, "STONE_HILITE")
    chimney(c, 34, 0, 6, 10)


# --- Bâtiments : auberge (2 variantes) -----------------------------------
def draw_auberge_v1(c: Canvas) -> None:
    """Auberge à toit rouge, balcon et enseigne à gauche."""
    stone_wall(c, 2, 44, 45, 62, "STONE_MID", "STONE_DARK", "STONE_LIGHT")
    plaster_wall(c, 2, 22, 45, 43, "PARCHMENT", "WOOD_DARK", "SAND_LIGHT")
    c.vline(15, 22, 43, "WOOD_DARK")
    c.vline(30, 22, 43, "WOOD_DARK")
    c.hline(32, 2, 45, "WOOD_DARK")
    door(c, 20, 48, 26, 61, "WOOD_BASE", "STONE_MID")
    c.hline(61, 18, 28, "STONE_LIGHT")
    window(c, 5, 25, 5, 7, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 13, 25, 5, 7, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 29, 25, 5, 7, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 37, 25, 5, 7, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 5, 48, 5, 7, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 37, 48, 5, 7, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    # balcon filant
    c.rect(4, 36, 43, 38, "WOOD_MID")
    c.hline(36, 4, 43, "WOOD_LIGHT")
    c.hline(38, 4, 43, "WOOD_DARK")
    for x in range(5, 43, 2):
        c.vline(x, 33, 35, "WOOD_DARK")
    c.hline(33, 4, 43, "WOOD_DARK")
    # enseigne à gauche
    c.vline(7, 20, 27, "METAL_DARK")
    c.hline(20, 4, 10, "METAL_DARK")
    box(c, 3, 27, 9, 33, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    c.px(6, 29, "GOLD")
    c.px(6, 30, "GOLD")
    c.px(6, 31, "GOLD")
    roof(c, 1, 4, 46, 24, 12, "ROOF_RED_BASE", "ROOF_RED_DARK", "ROOF_RED_LIGHT")
    chimney(c, 36, 1, 5, 8)
    for x in (4, 28):
        c.hline(24, x, x + 7, "ROOF_RED_DARK")
        for xx in range(x + 1, x + 7, 2):
            c.px(xx, 23, "ROOF_RED_LIGHT")


def draw_auberge_v2(c: Canvas) -> None:
    """Auberge à toit bleu sombre, lucarnes, pignon central et bannière."""
    stone_wall(c, 2, 44, 45, 62, "STONE_BASE", "STONE_DARK", "STONE_MID")
    plaster_wall(c, 2, 22, 45, 43, "SAND_LIGHT", "WOOD_DARK", "PARCHMENT")
    c.vline(15, 22, 43, "WOOD_DARK")
    c.vline(30, 22, 43, "WOOD_DARK")
    c.hline(32, 2, 45, "WOOD_DARK")
    door(c, 20, 48, 26, 61, "WOOD_MID", "STONE_LIGHT")
    c.hline(61, 18, 28, "STONE_LIGHT")
    window(c, 5, 26, 5, 6, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 13, 26, 5, 6, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 29, 26, 5, 6, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 37, 26, 5, 6, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 6, 48, 5, 6, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    window(c, 36, 48, 5, 6, "WATER_LIGHT", "WOOD_DARK", "WOOD_MID")
    # lucarnes sur le toit
    for lx in (10, 34):
        box(c, lx, 12, lx + 6, 20, "ROOF_BLUE_DARK")
        c.rect(lx + 1, 14, lx + 5, 19, "WATER_LIGHT")
        c.vline(lx + 3, 14, 19, "WOOD_DARK")
        c.polygon([(lx - 1, 12), (lx + 7, 12), (lx + 5, 9), (lx + 1, 9)], "ROOF_BLUE_DARK")
    # pignon central
    c.polygon([(24, 6), (14, 22), (34, 22)], "ROOF_BLUE_BASE")
    c.polygon([(24, 8), (16, 21), (32, 21)], "ROOF_BLUE_LIGHT")
    c.line(24, 6, 14, 22, "ROOF_BLUE_DARK")
    c.line(24, 6, 34, 22, "ROOF_BLUE_DARK")
    c.hline(22, 14, 34, "ROOF_BLUE_DARK")
    c.ellipse(24, 17, 2, 2, "PARCHMENT")
    c.px(24, 16, "WOOD_DARK")
    c.px(24, 17, "WOOD_DARK")
    roof(c, 1, 4, 46, 24, 10, "ROOF_BLUE_DARK", "STONE_DARK", "ROOF_BLUE_BASE")
    c.hline(5, 11, 36, "ROOF_BLUE_BASE")
    # bannière
    c.vline(42, 26, 36, "METAL_DARK")
    c.polygon([(42, 26), (46, 28), (42, 33)], "CLOTH_BLUE")
    c.px(43, 29, "GOLD")
    chimney(c, 6, 1, 5, 8)


# --- Bâtiments : grange (2 variantes) ------------------------------------
def draw_grange_v1(c: Canvas) -> None:
    """Grange portes ouvertes, foin visible à l'intérieur."""
    box(c, 2, 22, 45, 46, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    for x in range(4, 45, 3):
        c.vline(x, 22, 46, "WOOD_DARK")
    for x in range(5, 45, 6):
        c.vline(x, 23, 46, "WOOD_MID")
    # ouverture sombre + foin
    c.rect(13, 27, 34, 46, "OUTLINE")
    c.dither(14, 34, 33, 45, "SAND_DARK")
    for x, y in ((16, 31), (20, 28), (25, 30), (30, 28), (33, 33)):
        c.ellipse(x, y, 3, 2, "SAND_BASE")
        c.px(x, y - 1, "SAND_LIGHT")
    c.rect(13, 27, 34, 30, "WOOD_DARK")
    c.hline(27, 13, 34, "WOOD_LIGHT")
    # portes ouvertes plaquées contre la façade
    c.rect(8, 28, 12, 46, "WOOD_MID")
    c.rect(35, 28, 39, 46, "WOOD_MID")
    c.hline(28, 8, 12, "WOOD_LIGHT")
    c.hline(28, 35, 39, "WOOD_LIGHT")
    # lucarne de fenil ouverte
    box(c, 19, 13, 28, 21, "WOOD_DARK")
    c.rect(20, 14, 27, 20, "OUTLINE")
    c.px(22, 16, "SAND_LIGHT")
    c.px(24, 17, "SAND_BASE")
    roof(c, 0, 4, 47, 23, 8, "ROOF_RED_BASE", "ROOF_RED_DARK", "ROOF_RED_LIGHT")
    c.hline(4, 8, 39, "ROOF_RED_LIGHT")
    c.hline(5, 9, 38, "WOOD_DARK")


def draw_grange_v2(c: Canvas) -> None:
    """Grange pierre + bois, appentis latéral et grande porte cochère."""
    stone_wall(c, 2, 36, 45, 46, "STONE_MID", "STONE_DARK", "STONE_LIGHT")
    box(c, 2, 22, 45, 35, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    for x in range(5, 45, 5):
        c.vline(x, 22, 35, "WOOD_DARK")
    # appentis à droite
    c.polygon([(35, 30), (46, 30), (46, 38), (35, 38)], "WOOD_MID")
    c.hline(30, 35, 46, "ROOF_RED_DARK")
    for x in range(36, 46, 3):
        c.vline(x, 31, 37, "WOOD_DARK")
    # porte cochère
    box(c, 15, 27, 32, 46, "WOOD_MID", dark="WOOD_DARK", light="WOOD_LIGHT")
    c.vline(23, 27, 46, "WOOD_DARK")
    c.line(16, 28, 22, 45, "WOOD_LIGHT")
    c.line(23, 28, 31, 45, "WOOD_LIGHT")
    c.hline(34, 15, 32, "WOOD_DARK")
    c.hline(40, 15, 32, "WOOD_DARK")
    # lucarne
    box(c, 5, 14, 13, 21, "WOOD_DARK")
    c.rect(6, 15, 12, 20, "PARCHMENT")
    c.vline(9, 15, 20, "WOOD_DARK")
    roof(c, 0, 4, 47, 23, 6, "ROOF_RED_DARK", "STONE_DARK", "ROOF_RED_BASE")
    c.hline(5, 9, 38, "WOOD_DARK")
    c.px(42, 2, "ROOF_RED_LIGHT")


# --- Décors de marqueurs : crane / oriflamme -----------------------------
def draw_crane(c: Canvas) -> None:
    """Crâne 16x16 pour marqueur Danger (os croisés en fond)."""
    # os croisés
    c.line(2, 13, 13, 11, "PARCHMENT", 2)
    c.line(2, 11, 13, 13, "SNOW_BASE", 2)
    for x, y in ((2, 13), (13, 11), (2, 11), (13, 13)):
        c.px(x, y, "SNOW_DARK")
        c.px(x, y - 1, "PARCHMENT")
        c.px(x, y + 1, "SNOW_DARK")
    # crâne
    ell(c, 8, 6, 4, 4, "SNOW_BASE", dark="SNOW_DARK", light="SNOW_LIGHT", outline="SNOW_DARK")
    c.rect(5, 9, 10, 11, "SNOW_BASE")
    c.hline(9, 5, 10, "SNOW_DARK")
    c.rect(6, 11, 9, 13, "SNOW_BASE")
    c.hline(13, 6, 9, "SNOW_DARK")
    # orbites + nez
    c.rect(5, 5, 6, 6, "OUTLINE")
    c.rect(9, 5, 10, 6, "OUTLINE")
    c.px(5, 7, "SNOW_DARK")
    c.px(10, 7, "SNOW_DARK")
    c.px(8, 7, "OUTLINE")
    c.px(8, 8, "OUTLINE")
    c.px(7, 8, "SNOW_DARK")
    # dents
    for x in (6, 8, 10):
        c.px(x, 10, "SNOW_DARK")
        c.px(x, 12, "SNOW_DARK")
    # fissures
    c.line(9, 2, 10, 4, "SNOW_DARK")
    c.px(6, 4, "SNOW_DARK")
    c.px(4, 8, "SNOW_DARK")
    c.px(11, 8, "SNOW_DARK")


def draw_oriflamme(c: Canvas) -> None:
    """Bannière 16x16 sur hampe pour marqueur Quête."""
    # hampe + pointe
    box(c, 3, 2, 4, 14, "WOOD_BASE", dark="WOOD_DARK", light="WOOD_MID")
    c.px(3, 1, "METAL_BASE")
    c.px(4, 1, "METAL_LIGHT")
    c.px(3, 2, "GOLD")
    # socle
    c.hline(14, 2, 5, "STONE_DARK")
    c.px(1, 14, "STONE_MID")
    c.px(6, 14, "STONE_MID")
    # bannière ondulée
    c.polygon([(5, 2), (14, 2), (14, 5), (12, 4), (10, 6), (8, 4), (5, 6)], "CLOTH_RED")
    c.polygon([(5, 5), (14, 5), (14, 9), (12, 8), (10, 10), (8, 8), (5, 10)], "CLOTH_RED")
    c.polygon([(6, 5), (13, 5), (13, 8), (11, 7), (9, 9), (7, 7)], "ROOF_RED_BASE")
    # liseré doré + emblème
    c.hline(2, 5, 14, "GOLD")
    c.hline(9, 5, 13, "GOLD")
    c.px(9, 5, "GOLD")
    c.px(10, 6, "GOLD")
    c.px(9, 7, "GOLD")
    c.px(8, 6, "GOLD")
    c.px(9, 6, "PARCHMENT")
    # ondulations
    c.px(5, 3, "ROOF_RED_LIGHT")
    c.px(7, 4, "ROOF_RED_LIGHT")
    c.px(11, 6, "ROOF_RED_LIGHT")


SPECS: List[dict] = [
    # Végétation — les noms composés passent avant les noms génériques.
    dict(id="arbre_valbois", w=16, h=32, cells=(1, 1), shadow=0.6, draw=draw_arbre_valbois,
         match=["arbre_valbois"],
         variants=[draw_arbre_valbois_v1, draw_arbre_valbois_v2, draw_arbre_valbois_v3]),
    dict(id="chene_isole", w=32, h=32, cells=(2, 2), shadow=0.75, draw=draw_chene_isole,
         match=["chene_isole", "chene"],
         variants=[draw_chene_isole_v1, draw_chene_isole_v2]),
    dict(id="sapin", w=16, h=32, cells=(1, 1), shadow=0.6, draw=draw_sapin,
         match=["sapin"],
         variants=[draw_sapin_v1, draw_sapin_v2, draw_sapin_v3]),
    dict(id="arbre", w=16, h=32, cells=(1, 1), shadow=0.6, draw=draw_arbre,
         match=["arbre", "arbre_automne"],
         variants=[draw_arbre_v1, draw_arbre_v2]),
    dict(id="buisson", w=16, h=16, cells=(1, 1), shadow=0.4, draw=draw_buisson,
         match=["buisson"],
         variants=[draw_buisson_v1, draw_buisson_v2]),
    dict(id="fleurs_sauvages", w=16, h=16, cells=(1, 1), shadow=0.0, draw=draw_fleurs_sauvages,
         match=["fleurs_sauvages", "fleurs"],
         variants=[draw_fleurs_sauvages_v1, draw_fleurs_sauvages_v2]),
    dict(id="rocher", w=16, h=16, cells=(1, 1), shadow=0.45, draw=draw_rocher,
         match=["rocher"],
         variants=[draw_rocher_v1, draw_rocher_v2]),
    dict(id="tas_foin", w=16, h=16, cells=(1, 1), shadow=0.45, draw=draw_tas_foin,
         match=["tas_foin", "foin"],
         variants=[draw_tas_foin_v1, draw_tas_foin_v2]),
    # Objets
    dict(id="porte_bois", w=16, h=24, cells=(1, 1), shadow=0.35, draw=draw_porte_bois,
         match=["porte_bois", "porte"]),
    dict(id="panneau_bois", w=16, h=24, cells=(1, 1), shadow=0.3, draw=draw_panneau_bois,
         match=["panneau_bois", "panneau"]),
    dict(id="coffre_fer", w=16, h=16, cells=(1, 1), shadow=0.4, draw=draw_coffre_fer,
         match=["coffre_fer", "coffre"]),
    dict(id="fontaine", w=16, h=24, cells=(1, 1), shadow=0.4, draw=draw_fontaine,
         match=["fontaine"]),
    dict(id="puits", w=16, h=24, cells=(1, 1), shadow=0.4, draw=draw_puits,
         match=["puits"]),
    dict(id="torche", w=16, h=32, cells=(1, 1), shadow=0.25, draw=draw_torche,
         match=["torche"]),
    dict(id="caisse", w=16, h=16, cells=(1, 1), shadow=0.35, draw=draw_caisse,
         match=["caisse", "crate"]),
    dict(id="feu_camp", w=16, h=16, cells=(1, 1), shadow=0.5, draw=draw_feu_camp,
         match=["feu_camp", "feu"]),
    dict(id="lampe", w=16, h=32, cells=(1, 1), shadow=0.25, draw=draw_lampe,
         match=["lampe"]),
    dict(id="tonneau", w=16, h=16, cells=(1, 1), shadow=0.4, draw=draw_tonneau,
         match=["tonneau"],
         variants=[draw_tonneau_v1, draw_tonneau_v2]),
    # Bâtiments — maison_maire avant maison.
    dict(id="maison_maire", w=48, h=64, cells=(3, 3), shadow=0.9, draw=draw_maison_maire,
         match=["maison_maire", "mairie"]),
    dict(id="grange", w=48, h=48, cells=(3, 3), shadow=0.85, draw=draw_grange,
         match=["grange"],
         variants=[draw_grange_v1, draw_grange_v2]),
    dict(id="auberge", w=48, h=64, cells=(3, 3), shadow=0.85, draw=draw_auberge,
         match=["auberge"],
         variants=[draw_auberge_v1, draw_auberge_v2]),
    dict(id="boulangerie", w=48, h=48, cells=(3, 3), shadow=0.8, draw=draw_boulangerie,
         match=["boulangerie"]),
    dict(id="forge_valbois", w=48, h=48, cells=(3, 3), shadow=0.8, draw=draw_forge_valbois,
         match=["forge_valbois", "forge"]),
    dict(id="moulin_valbois", w=48, h=64, cells=(3, 3), shadow=0.8, draw=draw_moulin_valbois,
         match=["moulin_valbois"]),
    dict(id="moulin_eau", w=48, h=64, cells=(3, 3), shadow=0.8, draw=draw_moulin_eau,
         match=["moulin_eau"]),
    dict(id="tour", w=32, h=64, cells=(2, 2), shadow=0.7, draw=draw_tour,
         match=["tour"]),
    dict(id="temple_eliandre", w=64, h=64, cells=(4, 4), shadow=0.95, draw=draw_temple_eliandre,
         match=["temple_eliandre", "eliandre"]),
    dict(id="temple_pierre", w=64, h=64, cells=(4, 4), shadow=0.95, draw=draw_temple_pierre,
         match=["temple_pierre"]),
    dict(id="maison", w=48, h=48, cells=(3, 3), shadow=0.85, draw=draw_maison,
         match=["maison"],
         variants=[draw_maison_v1, draw_maison_v2]),
    # Mobilier
    dict(id="table", w=16, h=16, cells=(1, 1), shadow=0.4, draw=draw_table,
         match=["table"]),
    dict(id="chaise_bois", w=16, h=16, cells=(1, 1), shadow=0.35, draw=draw_chaise_bois,
         match=["chaise_bois", "chaise"]),
    dict(id="banc", w=16, h=16, cells=(1, 1), shadow=0.4, draw=draw_banc,
         match=["banc"]),
    dict(id="etagere", w=16, h=16, cells=(1, 1), shadow=0.3, draw=draw_etagere,
         match=["etagere", "étagère"]),
    dict(id="lit_paille", w=16, h=16, cells=(1, 1), shadow=0.45, draw=draw_lit_paille,
         match=["lit_paille", "lit"]),
    # Véhicules — charrette_valbois avant charrette.
    dict(id="charrette_valbois", w=32, h=24, cells=(2, 1), shadow=0.6, draw=draw_charrette_valbois,
         match=["charrette_valbois"]),
    dict(id="charrette", w=32, h=24, cells=(2, 1), shadow=0.6, draw=draw_charrette,
         match=["charrette", "chariot"]),
    dict(id="brouette", w=16, h=16, cells=(1, 1), shadow=0.35, draw=draw_brouette,
         match=["brouette"]),
    dict(id="etale_marche", w=32, h=32, cells=(2, 2), shadow=0.6, draw=draw_etale_marche,
         match=["etale_marche", "etale", "étale"]),
    # Décors utilitaires de marqueurs (session) — 16x16, sans conflit de match.
    dict(id="crane", w=16, h=16, cells=(1, 1), shadow=0.25, draw=draw_crane,
         match=["crane", "skull"]),
    dict(id="oriflamme", w=16, h=16, cells=(1, 1), shadow=0.2, draw=draw_oriflamme,
         match=["oriflamme", "banniere", "drapeau"]),
]


def render(spec: dict) -> Image.Image:
    """Dessine le décor principal d'une spec et renvoie son image RGBA avec contour."""
    return render_draw(spec["w"], spec["h"], spec["draw"])


def render_draw(w: int, h: int, draw) -> Image.Image:
    """Dessine une fonction de décoration à la taille donnée + contour."""
    c = Canvas(w, h)
    draw(c)
    c.outline()
    return c.img


def render_variants(spec: dict) -> List[Image.Image]:
    """Rend les variantes déclarées d'une spec (ordre du manifeste)."""
    return [render_draw(spec["w"], spec["h"], draw) for draw in spec.get("variants", [])]


def render_canvas(spec: dict) -> Canvas:
    c = Canvas(spec["w"], spec["h"])
    spec["draw"](c)
    c.outline()
    return c


if __name__ == "__main__":  # petit rendu de contrôle (non utilisé par le générateur)
    for s in SPECS:
        img = render(s)
        colors = set()
        for y in range(img.height):
            for x in range(img.width):
                p = img.getpixel((x, y))
                if p[3]:
                    colors.add(p[:3])
        print(f"{s['id']:<20} {img.width:>2}x{img.height:<2} colours={len(colors):>2} opaque={sum(1 for y in range(img.height) for x in range(img.width) if img.getpixel((x, y))[3])}")
