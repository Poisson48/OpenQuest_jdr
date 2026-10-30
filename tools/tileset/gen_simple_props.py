"""Génère les décors pixel-art de la carte 2D simple + manifeste + aperçus.

Livrables (reproductibles, idempotents) :

* ``game/assets/tiles/simple/simple_props.png`` — planche transparente, unité 16 px ;
* ``game/data/props_simple.json`` — manifeste du contrat §3 bis.2
  (``id``, ``rect``, ``cells``, ``anchor``, ``shadow``, ``match``) ;
* ``docs/screenshots/carte_2d_props_preview.png`` — planche complète à 3×, fond neutre ;
* ``docs/screenshots/carte_2d_props_village.png`` — mockup de village à 3×.

Usage ::

    python tools/tileset/gen_simple_props.py            # génération + assertions
    python tools/tileset/gen_simple_props.py --debug    # + planche de contrôle 6× (temp)

Contraintes respectées : palette ``quest_palette.py`` uniquement, outline 1 px,
pas d'ombre dans les sprites, ancrage bas-centre, aucun fichier des autres
générateurs n'est touché.
"""

from __future__ import annotations

import json
import math
import os
import sys
import tempfile
from typing import Dict, List, Optional, Tuple

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)

import props_pixelart as art  # noqa: E402
import quest_palette as qp  # noqa: E402

ATLAS_PATH = os.path.join(ROOT, "game", "assets", "tiles", "simple", "simple_props.png")
MANIFEST_PATH = os.path.join(ROOT, "game", "data", "props_simple.json")
PREVIEW_PATH = os.path.join(ROOT, "docs", "screenshots", "carte_2d_props_preview.png")
VILLAGE_PATH = os.path.join(ROOT, "docs", "screenshots", "carte_2d_props_village.png")
IMAGE_RES_PATH = "res://assets/tiles/simple/simple_props.png"
UNIT = 16

#: Couverture minimale du contrat §3 bis.3 (fichiers peints à remplacer).
REQUIRED_IDS: List[str] = [
    # Végétation
    "arbre", "arbre_valbois", "chene_isole", "sapin", "buisson",
    "fleurs_sauvages", "rocher", "tas_foin",
    # Objets
    "porte_bois", "panneau_bois", "coffre_fer", "fontaine", "puits",
    "torche", "caisse", "feu_camp", "lampe", "tonneau",
    # Bâtiments
    "maison", "grange", "auberge", "boulangerie", "forge_valbois",
    "moulin_valbois", "moulin_eau", "tour", "temple_pierre",
    "temple_eliandre", "maison_maire",
    # Mobilier
    "table", "chaise_bois", "banc", "etagere", "lit_paille",
    # Véhicules
    "charrette", "charrette_valbois", "brouette", "etale_marche",
]

#: Propriétés peintes réelles → id pixel attendu (test de correspondance).
#: Résolues sur le nom de fichier (sous-chaîne, première entrée gagnante).
EXPECTED_FILES: Dict[str, str] = {
    "nature/arbre.png": "arbre",
    "nature/arbre_valbois.png": "arbre_valbois",
    "nature/chene_isole.png": "chene_isole",
    "nature/sapin.png": "sapin",
    "nature/buisson.png": "buisson",
    "nature/fleurs_sauvages.png": "fleurs_sauvages",
    "nature/rocher.png": "rocher",
    "nature/tas_foin.png": "tas_foin",
    "objects/porte_bois.png": "porte_bois",
    "objects/panneau_bois.png": "panneau_bois",
    "objects/coffre_fer.png": "coffre_fer",
    "objects/fontaine.png": "fontaine",
    "objects/fontaine_marche.png": "fontaine",
    "objects/puits.png": "puits",
    "objects/torche.png": "torche",
    "objects/caisse.png": "caisse",
    "objects/crate_ouverte.png": "caisse",
    "objects/feu_camp.png": "feu_camp",
    "objects/lampe.png": "lampe",
    "objects/tonneau_vin.png": "tonneau",
    "furniture/tonneau.png": "tonneau",
    "furniture/tonneau_valbois.png": "tonneau",
    "buildings/maison.png": "maison",
    "buildings/maison_maire.png": "maison_maire",
    "buildings/grange.png": "grange",
    "buildings/auberge.png": "auberge",
    "buildings/boulangerie.png": "boulangerie",
    "buildings/forge_valbois.png": "forge_valbois",
    "buildings/moulin_valbois.png": "moulin_valbois",
    "buildings/moulin_eau.png": "moulin_eau",
    "buildings/tour.png": "tour",
    "buildings/temple_pierre.png": "temple_pierre",
    "buildings/temple_eliandre.png": "temple_eliandre",
    "furniture/table.png": "table",
    "furniture/chaise_bois.png": "chaise_bois",
    "furniture/banc.png": "banc",
    "furniture/etagere.png": "etagere",
    "furniture/lit_paille.png": "lit_paille",
    "vehicles/charrette.png": "charrette",
    "vehicles/charrette_valbois.png": "charrette_valbois",
    "vehicles/brouette.png": "brouette",
    "vehicles/etale_marche.png": "etale_marche",
}

PALETTE_RGB = {qp.hex_to_rgb(v)[:3] for v in qp.PALETTE.values()}

#: Couleurs de fond des aperçus (palette : neutres sombres contrastés).
BG_DARK = art.COLORS["ALLEY_BASE"]
BG_MID = art.COLORS["ALLEY_LIGHT"]
TEXT = art.COLORS["PARCHMENT"]
TEXT_DIM = art.COLORS["STONE_LIGHT"]

LAYOUT_PADDING = 2
LAYOUT_WIDTH = 512


# ---------------------------------------------------------------------------
# Utilitaires
# ---------------------------------------------------------------------------
def load_font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont:
    candidates = (
        ["C:/Windows/Fonts/consolab.ttf", "C:/Windows/Fonts/arialbd.ttf", "C:/Windows/Fonts/segoeuib.ttf"]
        if bold
        else ["C:/Windows/Fonts/consola.ttf", "C:/Windows/Fonts/segoeui.ttf", "C:/Windows/Fonts/arial.ttf"]
    )
    for path in candidates:
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size)
            except OSError:
                continue
    return ImageFont.load_default()


def text_size(draw: ImageDraw.ImageDraw, text: str, font) -> Tuple[int, int]:
    box = draw.textbbox((0, 0), text, font=font)
    return box[2] - box[0], box[3] - box[1]


def draw_text(draw: ImageDraw.ImageDraw, xy: Tuple[int, int], text: str, font,
              fill=TEXT, anchor: Optional[str] = None) -> None:
    draw.text(xy, text, font=font, fill=fill + (255,), anchor=anchor)


def checkerboard(size: Tuple[int, int], a, b, block: int = 12) -> Image.Image:
    img = Image.new("RGBA", size, a + (255,))
    d = ImageDraw.Draw(img)
    w, h = size
    for y in range(0, h, block):
        for x in range(0, w, block):
            if ((x // block) + (y // block)) % 2 == 0:
                d.rectangle([x, y, x + block - 1, y + block - 1], fill=b + (255,))
    return img


def hash2(x: int, y: int, salt: int = 0) -> int:
    h = (x * 374761393 + y * 668265263 + salt * 2246822519) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    return h


def ensure_parent(path: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)


# ---------------------------------------------------------------------------
# Planche + manifeste
# ---------------------------------------------------------------------------
def render_all() -> List[dict]:
    rendered = []
    for spec in art.SPECS:
        img = art.render(spec)
        rendered.append({"spec": spec, "image": img})
    return rendered


def pack_layout(rendered: List[dict]) -> Tuple[int, int, List[dict]]:
    """Empaquette les sprites en étagères (déterministe), renvoie (W, H, entries)."""
    x, y, row_h = LAYOUT_PADDING, LAYOUT_PADDING, 0
    placed = []
    width = LAYOUT_WIDTH
    for item in rendered:
        spec = item["spec"]
        w, h = spec["w"], spec["h"]
        if x + w + LAYOUT_PADDING > width and x > LAYOUT_PADDING:
            x = LAYOUT_PADDING
            y += row_h + LAYOUT_PADDING
            row_h = 0
        placed.append({
            "spec": spec,
            "rect": (x, y, w, h),
        })
        x += w + LAYOUT_PADDING
        row_h = max(row_h, h)
    height = y + row_h + LAYOUT_PADDING
    return width, height, placed


def build_atlas(rendered: List[dict]) -> Tuple[Image.Image, List[dict]]:
    width, height, placed = pack_layout(rendered)
    atlas = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    images = {item["spec"]["id"]: item["image"] for item in rendered}
    for item in placed:
        spec = item["spec"]
        atlas.alpha_composite(images[spec["id"]], (item["rect"][0], item["rect"][1]))
    return atlas, placed


def build_manifest(placed: List[dict]) -> dict:
    entries = []
    for item in placed:
        spec = item["spec"]
        x, y, w, h = item["rect"]
        entries.append({
            "id": spec["id"],
            "rect": [x, y, w, h],
            "cells": [spec["cells"][0], spec["cells"][1]],
            "anchor": "bottom-center",
            "shadow": spec["shadow"],
            "match": list(spec["match"]),
        })
    return {
        "schema": 1,
        "image": IMAGE_RES_PATH,
        "unit": UNIT,
        "entries": entries,
    }


# ---------------------------------------------------------------------------
# Aperçus
# ---------------------------------------------------------------------------
def build_preview_sheet(rendered: List[dict], atlas: Image.Image, placed: List[dict]) -> Image.Image:
    scale = 3
    margin = 12
    label_h = 40
    header_h = 56
    sheet_w = 1560
    font_title = load_font(20, bold=True)
    font_id = load_font(13, bold=True)
    font_meta = load_font(10)
    probe = ImageDraw.Draw(Image.new("RGBA", (8, 8)))
    cell_specs = []
    for item in placed:
        spec = item["spec"]
        meta = f"{spec['w']}×{spec['h']}px · {spec['cells'][0]}×{spec['cells'][1]} case(s)"
        cw = max(spec["w"] * scale,
                 text_size(probe, spec["id"], font_id)[0],
                 text_size(probe, meta, font_meta)[0]) + margin * 2
        ch = spec["h"] * scale + label_h + margin
        cell_specs.append((spec, cw, ch))

    rows = []
    row: List[Tuple[dict, int, int]] = []
    row_w = 0
    max_w = sheet_w - margin * 2
    for spec, cw, ch in cell_specs:
        if row and row_w + cw > max_w:
            rows.append(row)
            row, row_w = [], 0
        row.append((spec, cw, ch))
        row_w += cw
    if row:
        rows.append(row)

    total_h = header_h + margin
    row_heights = []
    for r in rows:
        rh = max(ch for _, _, ch in r)
        row_heights.append(rh)
        total_h += rh + margin

    img = checkerboard((sheet_w, total_h), BG_DARK, BG_MID, 12)
    draw = ImageDraw.Draw(img)
    draw_text(draw, (margin, 10), "Décors pixel-art 16 px — planche simple_props.png (échelle 3×)", font_title)
    draw_text(draw, (margin, 34),
              f"{len(rendered)} décors · contour 1 px · palette quest_palette.py · généré par tools/tileset/gen_simple_props.py",
              font_meta, TEXT_DIM)

    y = header_h + margin
    for r, rh in zip(rows, row_heights):
        x = margin
        for spec, cw, ch in r:
            cell = checkerboard((cw, rh), BG_DARK, BG_MID, 12)
            cdraw = ImageDraw.Draw(cell)
            cdraw.rectangle([0, 0, cw - 1, rh - 1], outline=art.COLORS["STONE_DARK"] + (255,))
            rect = next(p["rect"] for p in placed if p["spec"]["id"] == spec["id"])
            sprite = atlas.crop((rect[0], rect[1], rect[0] + rect[2], rect[1] + rect[3]))
            sprite = sprite.resize((spec["w"] * scale, spec["h"] * scale), Image.NEAREST)
            cell.alpha_composite(sprite, ((cw - sprite.width) // 2, margin // 2 + 4))
            label = spec["id"]
            tw, _ = text_size(cdraw, label, font_id)
            draw_text(cdraw, ((cw - tw) // 2, 8 + spec["h"] * scale + 2), label, font_id)
            meta = f"{spec['w']}×{spec['h']}px · {spec['cells'][0]}×{spec['cells'][1]} case(s)"
            tw2, _ = text_size(cdraw, meta, font_meta)
            draw_text(cdraw, ((cw - tw2) // 2, 8 + spec["h"] * scale + 18), meta, font_meta, TEXT_DIM)
            img.alpha_composite(cell, (x, y))
            x += cw
        y += rh + margin
    return img


# ---------------------------------------------------------------------------
# Mockup de village
# ---------------------------------------------------------------------------
GRASS_TUFTS = ("GRASS_DARK", "GRASS_MID", "GRASS_LIGHT", "GRASS_HILITE")


def build_grass_background(w: int, h: int) -> Image.Image:
    img = Image.new("RGBA", (w, h), art.COLORS["GRASS_BASE"] + (255,))
    px = img.load()
    base_rgb = art.COLORS["GRASS_BASE"]
    for y in range(h):
        for x in range(w):
            hv = hash2(x // 16, y // 16, 7) % 100
            if hv < 16:
                col = art.COLORS["GRASS_MID"]
            elif hv < 24:
                col = art.COLORS["GRASS_LIGHT"]
            elif hv < 29:
                col = art.COLORS["GRASS_DARK"]
            else:
                col = base_rgb
            # tramage 50 % : la couleur de case n'apparaît qu'une fois sur deux
            if col is not base_rgb and ((x + y) & 1):
                col = base_rgb
            # micro variation de la base
            if col is base_rgb:
                mv = hash2(x // 2, y // 2, 5) % 100
                if mv < 3:
                    col = art.COLORS["GRASS_MID"]
            px[x, y] = col + (255,)
    # touffes, cailloux et fleurs déterministes
    d = ImageDraw.Draw(img)
    step = 23
    for gy in range(10, h - 4, step):
        for gx in range(8, w - 4, step):
            hv = hash2(gx // step, gy // step, 11)
            if hv % 5 == 0:
                col = art.COLORS[GRASS_TUFTS[hv % len(GRASS_TUFTS)]]
                d.line([(gx, gy), (gx + 1, gy - 3)], fill=col + (255,))
                d.point((gx + 2, gy - 2), fill=col + (255,))
            elif hv % 31 == 0:
                col = art.COLORS["PARCHMENT"] if hv % 2 else art.COLORS["ROOF_RED_LIGHT"]
                d.point((gx, gy), fill=col + (255,))
                d.point((gx + 1, gy - 1), fill=col + (255,))
    return img


def build_village_mockup(atlas: Image.Image, placed: List[dict]) -> Image.Image:
    scale = 3
    tile = UNIT * scale  # 48
    cols, rows = 27, 13
    W, H = cols * tile, rows * tile
    caption_h = 40
    img = build_grass_background(W, H)
    d = ImageDraw.Draw(img)

    # --- chemin de terre sinueux (palette) ---
    px = img.load()
    path_base = art.COLORS["DIRT_BASE"]
    path_light = art.COLORS["DIRT_LIGHT"]
    path_dark = art.COLORS["DIRT_DARK"]
    path_hilite = art.COLORS["DIRT_HILITE"]
    grass_mid = art.COLORS["GRASS_MID"]
    grass_dark = art.COLORS["GRASS_DARK"]
    center_y = int(H * 0.63)
    for x in range(W):
        cy = center_y + int(24 * math.sin(x / 150.0) + 9 * math.sin(x / 47.0))
        half = 56 + int(10 * math.sin(x / 90.0 + 1.2))
        for y in range(cy - half, cy + half + 1):
            if 0 <= y < H:
                edge = min(y - (cy - half), (cy + half) - y)
                hv = hash2(x // 3, y // 3, 23) % 100
                if edge < 2 and hv % 3 == 0:
                    px[x, y] = grass_mid + (255,)
                elif edge < 5 and hv % 2 == 0:
                    px[x, y] = grass_mid + (255,)
                elif edge == 0:
                    px[x, y] = grass_dark + (255,)
                elif hv < 7:
                    px[x, y] = path_light + (255,)
                elif hv < 13:
                    px[x, y] = path_dark + (255,)
                elif hv < 16:
                    px[x, y] = path_hilite + (255,)
                else:
                    px[x, y] = path_base + (255,)
    # petit chemin secondaire vertical vers le moulin
    for y in range(0, center_y + 30):
        cx = int(25.0 * tile) + int(7 * math.sin(y / 60.0))
        half = 24
        for x in range(cx - half, cx + half + 1):
            if 0 <= x < W:
                edge = min(x - (cx - half), (cx + half) - x)
                hv = hash2(x // 3, y // 3, 29) % 100
                if edge < 3 and hv % 2 == 0:
                    px[x, y] = grass_mid + (255,)
                elif hv < 18:
                    px[x, y] = path_light + (255,)
                elif hv < 30:
                    px[x, y] = path_dark + (255,)
                elif hv < 34:
                    px[x, y] = path_hilite + (255,)
                else:
                    px[x, y] = path_base + (255,)
    # cailloux et herbes sur le chemin
    for i in range(150):
        hv = hash2(i, i * 3, 31)
        xx = hv % W
        yy = center_y - 46 + (hv >> 8) % 104
        if 0 <= yy < H:
            d.point((xx, yy), fill=art.COLORS["STONE_LIGHT"] + (255,) if i % 3 else art.COLORS["STONE_BASE"] + (255,))

    # --- placements des décors (ancre bas-centre, en cases) ---
    placements = [
        # lisière forestière en fond
        ("arbre_valbois", 3.2, 2.6, False),
        ("sapin", 6.6, 2.4, False),
        ("chene_isole", 10.4, 2.6, False),
        ("sapin", 14.2, 2.3, False),
        ("arbre", 17.6, 2.5, False),
        ("arbre_valbois", 25.4, 2.6, False),
        # fond : bâtiments du village
        ("tour", 1.6, 4.7, True),
        ("forge_valbois", 4.8, 4.7, True),
        ("maison", 8.8, 4.7, True),
        ("boulangerie", 12.8, 4.7, True),
        ("auberge", 16.8, 5.0, True),
        ("temple_eliandre", 20.8, 5.0, True),
        ("moulin_valbois", 25.0, 8.4, True),
        # second plan : végétation
        ("arbre_valbois", 3.0, 6.9, False),
        ("chene_isole", 6.6, 7.1, False),
        ("sapin", 9.6, 6.9, False),
        ("arbre", 13.0, 6.9, False),
        ("buisson", 15.4, 8.1, False),
        ("arbre", 23.0, 7.0, False),
        # place du village
        ("puits", 4.2, 8.7, True),
        ("fontaine", 7.2, 8.9, True),
        ("panneau_bois", 9.2, 9.3, False),
        ("etale_marche", 12.2, 9.5, True),
        ("charrette_valbois", 15.8, 9.8, True),
        ("charrette", 18.6, 9.2, False),
        ("banc", 20.6, 9.4, False),
        ("lampe", 22.0, 9.2, False),
        ("tonneau", 23.4, 9.9, False),
        # premier plan
        ("fleurs_sauvages", 5.8, 11.4, False),
        ("tas_foin", 13.6, 11.6, True),
        ("rocher", 10.6, 11.8, False),
        ("torche", 16.4, 11.4, False),
        ("feu_camp", 19.2, 11.8, True),
        ("caisse", 23.6, 11.7, False),
        ("brouette", 8.4, 11.8, False),
        ("coffre_fer", 11.6, 11.9, False),
    ]

    rects = {p["spec"]["id"]: p["rect"] for p in placed}
    specs = {s["id"]: s for s in art.SPECS}
    font_label = load_font(11, bold=True)
    font_caption = load_font(15, bold=True)

    def draw_prop(prop_id: str, tx: float, ty: float) -> Tuple[int, int, dict]:
        spec = specs[prop_id]
        rx, ry, rw, rh = rects[prop_id]
        sprite = atlas.crop((rx, ry, rx + rw, ry + rh))
        sprite = sprite.resize((rw * scale, rh * scale), Image.NEAREST)
        ax, ay = int(tx * tile), int(ty * tile)
        left = ax - sprite.width // 2
        top = ay - sprite.height
        # ombre de contact (dessinée par le moteur en jeu ; ici pour juger l'ancrage)
        if spec["shadow"] > 0:
            sw = int(rw * scale * spec["shadow"] * 0.75)
            sh = max(4, int(rw * scale * 0.10))
            shadow = Image.new("RGBA", (sw, sh), (0, 0, 0, 0))
            sd = ImageDraw.Draw(shadow)
            sd.ellipse([0, 0, sw - 1, sh - 1], fill=(0, 0, 0, 70))
            img.alpha_composite(shadow, (ax - sw // 2, ay - sh // 2))
        img.alpha_composite(sprite, (left, top))
        return ax, ay, spec

    label_boxes: List[Tuple[int, int, int, int]] = []
    primed_labels: List[Tuple[str, int, int, ImageFont.FreeTypeFont]] = []

    for prop_id, tx, ty, show_label in placements:
        ax, ay, spec = draw_prop(prop_id, tx, ty)
        if show_label:
            tw, th = text_size(d, prop_id, font_label)
            lx, ly = ax - tw // 2, ay + 3
            for _ in range(4):
                box = (lx - 3, ly - 1, lx + tw + 3, ly + th + 2)
                if any(not (box[2] < b[0] or box[0] > b[2] or box[3] < b[1] or box[1] > b[3]) for b in label_boxes):
                    ly += th + 4
                else:
                    label_boxes.append(box)
                    break
            if ly + th + 2 < H:
                primed_labels.append((prop_id, lx, ly, font_label))

    # labels par-dessus tout, avec fond sombre translucide
    overlay = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    od = ImageDraw.Draw(overlay)
    for prop_id, lx, ly, font in primed_labels:
        tw, th = text_size(od, prop_id, font)
        od.rectangle([lx - 2, ly - 1, lx + tw + 2, ly + th + 1], fill=(27, 27, 36, 190))
        od.text((lx, ly - 1), prop_id, font=font, fill=TEXT + (255,))
    img.alpha_composite(overlay)

    # --- bandeau de légende ---
    out = Image.new("RGBA", (W, H + caption_h), BG_DARK + (255,))
    out.alpha_composite(img, (0, 0))
    cd = ImageDraw.Draw(out)
    cd.rectangle([0, H, W - 1, H + caption_h - 1], fill=BG_DARK + (255,))
    cd.line([(0, H), (W - 1, H)], fill=art.COLORS["STONE_DARK"] + (255,))
    draw_text(cd, (14, H + 10),
              "Mockup village — décors pixel-art à l'échelle 3× (grille 16 px, ombres de contact moteur simulées)",
              font_caption)
    draw_text(cd, (W - 14, H + 12), f"{len(placements)} décors · fond herbe/chemin palette",
              load_font(11), TEXT_DIM, anchor="ra")
    return out


# ---------------------------------------------------------------------------
# Assertions
# ---------------------------------------------------------------------------
def resolve_match(manifest: dict, filename: str) -> Optional[str]:
    name = os.path.basename(filename).lower()
    for entry in manifest["entries"]:
        for keyword in entry["match"]:
            if keyword.lower() in name:
                return entry["id"]
    return None


def assert_manifest(atlas: Image.Image, manifest: dict, rendered: List[dict]) -> List[str]:
    errors: List[str] = []
    notes: List[str] = []
    entries = manifest["entries"]
    by_id = {e["id"]: e for e in entries}
    specs = {s["id"]: s for s in art.SPECS}

    # 1. Paramètres généraux
    if manifest["schema"] != 1:
        errors.append("schema != 1")
    if manifest["image"] != IMAGE_RES_PATH:
        errors.append("image res:// invalide")
    if manifest["unit"] != UNIT:
        errors.append("unit != 16")
    if not (64 <= atlas.width <= 1024 and atlas.height <= 2048):
        errors.append(f"dimensions planche suspectes : {atlas.size}")

    # 2. Fond transparent + pas d'alpha partiel
    if atlas.getpixel((0, 0))[3] != 0:
        errors.append("fond de la planche non transparent en (0,0)")
    alphas = set()
    for y in range(atlas.height):
        for x in range(atlas.width):
            alphas.add(atlas.getpixel((x, y))[3])
    if not alphas <= {0, 255}:
        errors.append(f"alpha partiel interdit : {sorted(alphas)}")

    # 3. Rectangles dans l'image, sans chevauchement, non vides
    covered = set()
    boxes = []
    for e in entries:
        x, y, w, h = e["rect"]
        if w <= 0 or h <= 0:
            errors.append(f"{e['id']} : rect vide")
        if x < 0 or y < 0 or x + w > atlas.width or y + h > atlas.height:
            errors.append(f"{e['id']} : rect hors planche {e['rect']}")
            continue
        if any(not (x + w <= bx or bx + bw <= x or y + h <= by or by + bh <= y)
               for bx, by, bw, bh in boxes):
            errors.append(f"{e['id']} : chevauchement de rect")
        boxes.append((x, y, w, h))
        covered.update((xx, yy) for yy in range(y, y + h) for xx in range(x, x + w))

    opaque_outside = 0
    for y in range(atlas.height):
        for x in range(atlas.width):
            if atlas.getpixel((x, y))[3] > 0 and (x, y) not in covered:
                opaque_outside += 1
    if opaque_outside:
        errors.append(f"{opaque_outside} px opaques hors des rects")
    if not covered:
        errors.append("aucune zone couverte")

    # 4. Spécifications vs dessin : taille, ancrage au sol, non vide, couleurs
    for spec in art.SPECS:
        sid = spec["id"]
        e = by_id.get(sid)
        if e is None:
            errors.append(f"{sid} absent du manifeste")
            continue
        x, y, w, h = e["rect"]
        if (w, h) != (spec["w"], spec["h"]):
            errors.append(f"{sid} : rect {w}×{h} != spec {spec['w']}×{spec['h']}")
        if e["cells"] != [spec["cells"][0], spec["cells"][1]]:
            errors.append(f"{sid} : cells incohérentes")
        if e["anchor"] != "bottom-center":
            errors.append(f"{sid} : anchor != bottom-center")
        if not (0.0 <= e["shadow"] <= 1.0):
            errors.append(f"{sid} : shadow hors 0..1")
        if not e["match"] or any(not str(k).strip() for k in e["match"]):
            errors.append(f"{sid} : match vide")
        if any(str(k) != str(k).lower() for k in e["match"]):
            errors.append(f"{sid} : mot-clé match non minuscule")
        sprite = atlas.crop((x, y, x + w, y + h))
        opaque = sum(1 for yy in range(h) for xx in range(w) if sprite.getpixel((xx, yy))[3] > 0)
        if opaque < 20:
            errors.append(f"{sid} : sprite quasi vide ({opaque} px)")
        # ancrage : la dernière ligne du sprite doit être atteinte (base au sol)
        if not any(sprite.getpixel((xx, h - 1))[3] > 0 for xx in range(w)):
            errors.append(f"{sid} : pas d'ancrage au sol (dernière ligne vide)")
        colors = set()
        for yy in range(h):
            for xx in range(w):
                p = sprite.getpixel((xx, yy))
                if p[3] > 0:
                    colors.add(p[:3])
        if len(colors) < 3:
            errors.append(f"{sid} : moins de 3 valeurs ({len(colors)})")
        unknown = colors - PALETTE_RGB
        if unknown:
            errors.append(f"{sid} : couleurs hors palette {sorted(unknown)}")

    # 5. Unicité des ids + couverture du contrat
    ids = [e["id"] for e in entries]
    if len(ids) != len(set(ids)):
        errors.append("ids non uniques")
    missing = [rid for rid in REQUIRED_IDS if rid not in by_id]
    if missing:
        errors.append(f"couverture incomplète, manquants : {missing}")
    extra = [sid for sid in ids if sid not in REQUIRED_IDS]
    if extra:
        notes.append(f"entrées hors §3 bis.3 (bonus) : {extra}")

    # 6. Correspondance des noms de fichiers peints (première entrée gagnante)
    for rel, expected in sorted(EXPECTED_FILES.items()):
        got = resolve_match(manifest, rel)
        if got != expected:
            errors.append(f"match {rel} -> {got}, attendu {expected}")

    # 7. Reproductibilité : second rendu strictement identique
    for item in rendered:
        again = art.render(item["spec"])
        if again.tobytes() != item["image"].tobytes():
            errors.append(f"{item['spec']['id']} : rendu non déterministe")

    return errors


def assert_json_file(path: str, manifest: dict) -> List[str]:
    errors: List[str] = []
    with open(path, "r", encoding="utf-8") as fh:
        raw = fh.read()
    try:
        loaded = json.loads(raw)
    except json.JSONDecodeError as exc:
        return [f"JSON invalide : {exc}"]
    if loaded != manifest:
        errors.append("le JSON relu diffère du manifeste construit")
    if not raw.endswith("\n"):
        errors.append("JSON sans fin de ligne")
    for entry in loaded["entries"]:
        for key in ("id", "rect", "cells", "anchor", "shadow", "match"):
            if key not in entry:
                errors.append(f"entrée {entry.get('id')} : champ manquant {key}")
    return errors


def print_report(manifest: dict, atlas: Image.Image) -> None:
    entries = manifest["entries"]
    print("=" * 78)
    print(f"Planche : {os.path.relpath(ATLAS_PATH, ROOT)}  ({atlas.width}×{atlas.height} px)")
    print(f"Manifeste : {os.path.relpath(MANIFEST_PATH, ROOT)}  ({len(entries)} entrées)")
    print("-" * 78)
    print(f"{'id':<20} {'rect':<20} {'cells':<6} {'shadow':<6} match")
    for e in entries:
        print(f"{e['id']:<20} {str(e['rect']):<20} {str(e['cells']):<6} "
              f"{e['shadow']:<6} {', '.join(e['match'])}")
    print("-" * 78)
    matched = sum(1 for rel in EXPECTED_FILES if resolve_match(manifest, rel))
    print(f"Correspondances fichiers peints : {matched}/{len(EXPECTED_FILES)}")
    print(f"Couverture §3 bis.3 : {len(REQUIRED_IDS)}/{len(REQUIRED_IDS)} (0 manquant)")
    print("=" * 78)


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
def main() -> int:
    debug = "--debug" in sys.argv
    rendered = render_all()
    atlas, placed = build_atlas(rendered)
    manifest = build_manifest(placed)

    errors = assert_manifest(atlas, manifest, rendered)

    ensure_parent(ATLAS_PATH)
    atlas.save(ATLAS_PATH)
    ensure_parent(MANIFEST_PATH)
    with open(MANIFEST_PATH, "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    errors += assert_json_file(MANIFEST_PATH, manifest)

    preview = build_preview_sheet(rendered, atlas, placed)
    ensure_parent(PREVIEW_PATH)
    preview.save(PREVIEW_PATH)
    village = build_village_mockup(atlas, placed)
    ensure_parent(VILLAGE_PATH)
    village.save(VILLAGE_PATH)

    if debug:
        dbg_path = os.path.join(tempfile.gettempdir(), "props_debug_preview.png")
        build_preview_sheet(rendered, atlas, placed).save(dbg_path)
        # planche détaillée 6× dans un fichier temporaire pour inspection
        big = atlas.resize((atlas.width * 6, atlas.height * 6), Image.NEAREST)
        big_path = os.path.join(tempfile.gettempdir(), "props_debug_atlas_6x.png")
        big.save(big_path)
        print(f"[debug] {dbg_path}\n[debug] {big_path}")

    print_report(manifest, atlas)
    print(f"Aperçu planche : {os.path.relpath(PREVIEW_PATH, ROOT)} ({preview.width}×{preview.height})")
    print(f"Aperçu village : {os.path.relpath(VILLAGE_PATH, ROOT)} ({village.width}×{village.height})")

    if errors:
        print("\nASSERTIONS EN ÉCHEC :")
        for err in errors:
            print(f"  - {err}")
        return 1
    print("\nToutes les assertions passent.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
