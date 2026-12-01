"""Génère les personnages de la carte 2D simple (atlas + manifeste + aperçus).

Sorties (reproductibles, idempotentes) :

- ``game/assets/tiles/simple/simple_characters.png`` : atlas 48x(9*4*32) px,
  frames 16x32, ``row = entrée*4 + direction``, ``col = frame`` ;
- ``game/data/characters_simple.json`` : manifeste (contrat §3.2) ;
- ``docs/screenshots/carte_2d_characters_preview.png`` : planche 9 persos ;
- ``docs/screenshots/carte_2d_characters_walk.png`` : bande de marche agrandie.

Usage ::

    python tools/tileset/gen_simple_characters.py
    python tools/tileset/gen_simple_characters.py --check   # vérifie sans écrire

Toutes les vérifications sont des ``assert`` : le script échoue si le contrat
n'est pas respecté.
"""

from __future__ import annotations

import argparse
import io
import json
import os
import sys
import warnings

from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import chibi16  # noqa: E402
import quest_palette as qp  # noqa: E402
from chibi16 import DIRECTIONS, FRAMES, H, SPECS, W  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SHEET_PATH = os.path.join(ROOT, "game", "assets", "tiles", "simple",
                         "simple_characters.png")
MANIFEST_PATH = os.path.join(ROOT, "game", "data", "characters_simple.json")
PREVIEW_PATH = os.path.join(ROOT, "docs", "screenshots",
                            "carte_2d_characters_preview.png")
WALK_PATH = os.path.join(ROOT, "docs", "screenshots",
                         "carte_2d_characters_walk.png")

SHEET_W = W * FRAMES
ENTRY_ROWS = len(SPECS) * len(DIRECTIONS)
SHEET_H = H * ENTRY_ROWS

OUTLINE_RGB = qp.hex_to_rgb(qp.OUTLINE)
PARCHMENT_RGB = qp.hex_to_rgb(qp.PARCHMENT)
CHECK_A = qp.hex_to_rgb(qp.PARCHMENT)
CHECK_B = tuple(int(a + (b - a) * 0.16)
                for a, b in zip(qp.hex_to_rgb(qp.PARCHMENT),
                                qp.hex_to_rgb(qp.SAND_DARK)))
TEXT_RGB = qp.hex_to_rgb(qp.OUTLINE)

warnings.filterwarnings("ignore", category=DeprecationWarning)


# ---------------------------------------------------------------------------
# Construction des sorties
# ---------------------------------------------------------------------------
def build_sheet() -> Image.Image:
    img = Image.new("RGBA", (SHEET_W, SHEET_H), (0, 0, 0, 0))
    for index, spec in enumerate(SPECS):
        for direction, dir_index in DIRECTIONS_ORDER.items():
            for frame in range(FRAMES):
                tile = chibi16.render_frame(spec, direction, frame)
                img.paste(tile, (frame * W, (index * len(DIRECTIONS) + dir_index) * H))
    return img


DIRECTIONS_ORDER = {name: i for i, name in enumerate(DIRECTIONS)}


def build_manifest() -> dict:
    return {
        "schema": 1,
        "image": "res://assets/tiles/simple/simple_characters.png",
        "frameWidth": W,
        "frameHeight": H,
        "frames": FRAMES,
        "directions": dict(DIRECTIONS_ORDER),
        "entries": [
            {"id": spec.id, "row": index * len(DIRECTIONS),
             "match": list(spec.keywords)}
            for index, spec in enumerate(SPECS)
        ],
    }


def _frame(img: Image.Image, row: int, direction: str, frame: int) -> Image.Image:
    y = (row + DIRECTIONS_ORDER[direction]) * H
    return img.crop((frame * W, y, (frame + 1) * W, y + H))


# ---------------------------------------------------------------------------
# Vérifications automatiques (le script échoue si une règle casse)
# ---------------------------------------------------------------------------
def validate_sheet(img: Image.Image, manifest: dict) -> dict:
    report = {}
    assert img.mode == "RGBA", "l'atlas doit être RGBA, obtenu %r" % (img.mode,)
    assert img.size == (SHEET_W, SHEET_H), (
        "dimensions atlas %r != attendu %r" % (img.size, (SHEET_W, SHEET_H)))
    report["size"] = "%dx%d" % img.size

    entries = manifest["entries"]
    assert len(entries) == len(SPECS) == 9, "9 entrées attendues, %d" % len(entries)

    allowed = chibi16.palette_base() | chibi16.derived_colors()
    baseline_rows = set()
    total_opaque = 0

    for index, entry in enumerate(entries):
        assert entry["row"] == index * len(DIRECTIONS), "row = entrée*4 attendu"
        for direction in DIRECTIONS:
            for frame in range(FRAMES):
                tile = _frame(img, entry["row"], direction, frame)
                pixels = list(tile.getdata())
                opaque = [(i, p) for i, p in enumerate(pixels) if p[3] != 0]
                assert opaque, "frame vide: %s/%s/%d" % (entry["id"], direction, frame)
                assert len(opaque) >= 120, (
                    "frame trop pauvre: %s/%s/%d (%d px)"
                    % (entry["id"], direction, frame, len(opaque)))
                total_opaque += len(opaque)
                # alpha binaire + couleurs palette
                for _, color in opaque:
                    assert color[3] == 255, "alpha partiel interdit dans %s" % entry["id"]
                    assert color[:3] in allowed, (
                        "couleur hors palette dans %s: %r" % (entry["id"], color[:3]))
                # fond transparent : coins hauts + une part non négligeable de vide
                assert pixels[0][3] == 0, "fond non transparent (coin haut-gauche): %s" % entry["id"]
                assert pixels[W - 1][3] == 0, "fond non transparent (coin haut-droit): %s" % entry["id"]
                transparent = sum(1 for p in pixels if p[3] == 0)
                assert transparent >= 80, (
                    "fond trop chargé: %s/%s/%d (%d px transparents)"
                    % (entry["id"], direction, frame, transparent))
                # pieds alignés : dernière ligne opaque de la frame
                ys = [i // W for i, _ in opaque]
                low = max(ys)
                assert low == H - 1, (
                    "pieds non alignés: %s/%s/%d bas=%d" % (entry["id"], direction, frame, low))
                assert (H - 2) in ys, (
                    "ligne de pieds 30 absente: %s/%s/%d" % (entry["id"], direction, frame))
                row_bottom = [p for i, p in opaque if i // W == H - 1]
                assert all(p[:3] == OUTLINE_RGB for p in row_bottom), (
                    "le bas de frame doit être le contour 1 px: %s" % entry["id"])
                baseline_rows.add(low)
    assert baseline_rows == {H - 1}, "ligne de base hétérogène: %r" % (baseline_rows,)
    report["baseline"] = "row %d pour les 9x4x3 frames" % (H - 1)
    report["opaque_pixels"] = total_opaque

    # 4 directions reconnaissables : down != up, left != right, marche animée
    for index, entry in enumerate(entries):
        for frame in range(FRAMES):
            down = _frame(img, entry["row"], "down", frame).tobytes()
            up = _frame(img, entry["row"], "up", frame).tobytes()
            left = _frame(img, entry["row"], "left", frame).tobytes()
            right = _frame(img, entry["row"], "right", frame).tobytes()
            assert down != up, "down == up: %s" % entry["id"]
            assert left != right, "left == right: %s" % entry["id"]
        walk = [_frame(img, entry["row"], "down", f).tobytes() for f in range(FRAMES)]
        assert walk[0] != walk[1] and walk[0] != walk[2], (
            "frames de marche identiques à l'arrêt: %s" % entry["id"])
    report["directions"] = "down/up et left/right distincts, marche 3 frames distincte"

    # Pas de pixel contaminé entre entrées (les frames non utilisées du bas).
    assert img.size[1] == len(entries) * len(DIRECTIONS) * H
    return report


def validate_manifest(manifest: dict) -> dict:
    required = {"schema", "image", "frameWidth", "frameHeight", "frames",
                "directions", "entries"}
    assert set(manifest) == required, (
        "clés manifeste %r != attendu %r" % (set(manifest), required))
    assert manifest["schema"] == 1
    assert manifest["image"] == "res://assets/tiles/simple/simple_characters.png"
    assert manifest["frameWidth"] == 16 and manifest["frameHeight"] == 32
    assert manifest["frames"] == 3
    assert manifest["directions"] == {"down": 0, "left": 1, "right": 2, "up": 3}
    entries = manifest["entries"]
    assert len(entries) == 9, "9 entrées attendues"
    ids = [e["id"] for e in entries]
    assert len(set(ids)) == len(ids), "ids dupliqués"
    rows = [e["row"] for e in entries]
    assert rows == [i * 4 for i in range(len(entries))], "rows non conformes"
    for entry in entries:
        assert set(entry) == {"id", "row", "match"}, "clés entrée invalides"
        assert entry["id"] and entry["id"] == entry["id"].lower()
        assert isinstance(entry["match"], list) and entry["match"], "match vide"
        for kw in entry["match"]:
            assert isinstance(kw, str) and kw == kw.lower(), "mot-clé non minuscule: %r" % kw
            assert kw.strip() == kw and kw, "mot-clé vide/espacé: %r" % kw
    all_keywords = [kw for e in entries for kw in e["match"]]
    duplicates = {kw for kw in all_keywords if all_keywords.count(kw) > 1}
    assert not duplicates, "mots-clés partagés entre entrées: %r" % (duplicates,)
    return {
        "entries": len(entries),
        "keywords": len(all_keywords),
    }


# ---------------------------------------------------------------------------
# Aperçus (hors Godot) : planche + bande de marche
# ---------------------------------------------------------------------------
def _font(size: int) -> ImageFont.ImageFont:
    for path in ("C:/Windows/Fonts/segoeui.ttf", "C:/Windows/Fonts/arial.ttf",
                 "C:/Windows/Fonts/calibri.ttf"):
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size)
            except OSError:
                pass
    return ImageFont.load_default()


def _checker(draw: ImageDraw.ImageDraw, x0: int, y0: int, w: int, h: int,
             size: int = 10) -> None:
    for cy in range(y0, y0 + h, size):
        for cx in range(x0, x0 + w, size):
            color = CHECK_A if ((cx - x0) // size + (cy - y0) // size) % 2 == 0 else CHECK_B
            draw.rectangle((cx, cy, min(cx + size - 1, x0 + w - 1),
                            min(cy + size - 1, y0 + h - 1)), fill=color)


def _paste_frame(canvas: Image.Image, tile: Image.Image, x: int, y: int,
                 scale: int) -> tuple:
    fw, fh = W * scale, H * scale
    draw = ImageDraw.Draw(canvas)
    _checker(draw, x, y, fw, fh)
    big = tile.resize((fw, fh), Image.Resampling.NEAREST)
    canvas.paste(big, (x, y), big)
    draw.rectangle((x, y, x + fw - 1, y + fh - 1), outline=CHECK_B)
    return fw, fh


def build_preview(sheet: Image.Image) -> Image.Image:
    scale = 6
    fw, fh = W * scale, H * scale
    cols, rows = 3, 3
    margin, gap = 26, 22
    label_w, title_h, head_h = 54, 30, 20
    inner_gap = 8
    block_w = label_w + FRAMES * fw + (FRAMES - 1) * inner_gap
    block_h = title_h + head_h + len(DIRECTIONS) * fh + (len(DIRECTIONS) - 1) * 4
    width = margin * 2 + cols * block_w + (cols - 1) * gap
    height = margin * 2 + 46 + rows * block_h + (rows - 1) * gap

    canvas = Image.new("RGB", (width, height), PARCHMENT_RGB)
    draw = ImageDraw.Draw(canvas)
    draw.rectangle((0, 0, width, 46), fill=OUTLINE_RGB)
    title_font = _font(22)
    label_font = _font(14)
    small_font = _font(12)
    draw.text((margin, 12),
              "Carte 2D simple — personnages chibi 16×32 · 4 directions × 3 frames · ×%d" % scale,
              font=title_font, fill=PARCHMENT_RGB)
    draw.text((margin, 60),
              "Transparence = damier. row = entrée×4 + direction · col = frame (0 repos, 1 pas gauche, 2 pas droit).",
              font=small_font, fill=TEXT_RGB)

    for index, spec in enumerate(SPECS):
        col, row = index % cols, index // cols
        bx = margin + col * (block_w + gap)
        by = margin + 46 + row * (block_h + gap)
        draw.text((bx, by), "%d. %s" % (index + 1, spec.id), font=title_font,
                  fill=TEXT_RGB)
        draw.text((bx + 150, by + 6),
                  "row %d..%d" % (index * 4, index * 4 + 3), font=small_font,
                  fill=TEXT_RGB)
        frames_y = by + title_h + head_h
        for frame in range(FRAMES):
            x = bx + label_w + frame * (fw + inner_gap)
            draw.text((x + fw // 2 - 8, frames_y - head_h + 2),
                      "frame %d" % frame, font=small_font, fill=TEXT_RGB)
        for d_i, direction in enumerate(DIRECTIONS):
            y = frames_y + d_i * (fh + 4)
            draw.text((bx + 2, y + fh // 2 - 8), direction, font=label_font,
                      fill=TEXT_RGB)
            for frame in range(FRAMES):
                x = bx + label_w + frame * (fw + inner_gap)
                tile = _frame(sheet, index * 4, direction, frame)
                _paste_frame(canvas, tile, x, y, scale)
    return canvas


def build_walk_preview(sheet: Image.Image) -> Image.Image:
    scale = 8
    fw, fh = W * scale, H * scale
    picks = ["paysan", "chevalier", "villageoise"]
    indices = [next(i for i, s in enumerate(SPECS) if s.id == pid) for pid in picks]
    margin, gap = 26, 26
    label_w, title_h = 66, 30
    inner_gap = 8
    block_w = label_w + FRAMES * fw + (FRAMES - 1) * inner_gap
    cycle_scale = 6
    cfw, cfh = W * cycle_scale, H * cycle_scale
    cycle_frames = (0, 1, 2, 1)
    cycle_h = 24 + cfh
    block_h = title_h + len(DIRECTIONS) * (fh + 6) + cycle_h + 10

    width = margin * 2 + len(picks) * block_w + (len(picks) - 1) * gap
    height = margin * 2 + 58 + block_h
    canvas = Image.new("RGB", (width, height), PARCHMENT_RGB)
    draw = ImageDraw.Draw(canvas)
    draw.rectangle((0, 0, width, 46), fill=OUTLINE_RGB)
    title_font = _font(22)
    label_font = _font(14)
    small_font = _font(12)
    draw.text((margin, 12),
              "Carte 2D simple — marche chibi (×%d) · 3 personnages × 4 directions × 3 frames" % scale,
              font=title_font, fill=PARCHMENT_RGB)
    draw.text((margin, 60),
              "frame 0 = repos · 1 = pas gauche · 2 = pas droit (jambes et bras bougent) · bande « cycle » = 0-1-2-1.",
              font=small_font, fill=TEXT_RGB)

    for slot, index in enumerate(indices):
        spec = SPECS[index]
        bx = margin + slot * (block_w + gap)
        by = margin + 58
        draw.text((bx, by), spec.id, font=title_font, fill=TEXT_RGB)
        rows_y = by + title_h
        for d_i, direction in enumerate(DIRECTIONS):
            y = rows_y + d_i * (fh + 6)
            draw.text((bx + 2, y + fh // 2 - 8), direction, font=label_font,
                      fill=TEXT_RGB)
            for frame in range(FRAMES):
                x = bx + label_w + frame * (fw + inner_gap)
                tile = _frame(sheet, index * 4, direction, frame)
                _paste_frame(canvas, tile, x, y, scale)
                draw.text((x + fw // 2 - 4, y + fh - 16), str(frame),
                          font=small_font, fill=CHECK_A)
        cycle_y = rows_y + len(DIRECTIONS) * (fh + 6) + 6
        draw.text((bx + 2, cycle_y), "cycle down 0-1-2-1", font=small_font,
                  fill=TEXT_RGB)
        for slot_frame, frame in enumerate(cycle_frames):
            x = bx + label_w + slot_frame * (cfw + 6)
            tile = _frame(sheet, index * 4, "down", frame)
            _paste_frame(canvas, tile, x, cycle_y + 18, cycle_scale)
    return canvas


# ---------------------------------------------------------------------------
# Sérialisation
# ---------------------------------------------------------------------------
def render_outputs() -> dict:
    sheet = build_sheet()
    manifest = build_manifest()
    sheet_report = validate_sheet(sheet, manifest)
    manifest_report = validate_manifest(manifest)
    preview = build_preview(sheet)
    walk = build_walk_preview(sheet)
    report = dict(sheet_report)
    report.update(manifest_report)
    report["preview"] = "%dx%d" % preview.size
    report["walk"] = "%dx%d" % walk.size

    def png_bytes(image: Image.Image) -> bytes:
        buf = io.BytesIO()
        image.save(buf, format="PNG", optimize=False, compress_level=6)
        return buf.getvalue()

    outputs = {
        SHEET_PATH: png_bytes(sheet),
        MANIFEST_PATH: (json.dumps(manifest, indent=2, ensure_ascii=False) + "\n").encode("utf-8"),
        PREVIEW_PATH: png_bytes(preview),
        WALK_PATH: png_bytes(walk),
    }
    return {"outputs": outputs, "manifest": manifest, "report": report}


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true",
                        help="vérifie que les fichiers sur disque sont à jour (n'écrit rien)")
    args = parser.parse_args(argv)

    rendered = render_outputs()
    outputs = rendered["outputs"]
    report = rendered["report"]

    if args.check:
        failures = []
        for path, data in outputs.items():
            if not os.path.exists(path):
                failures.append("%s manquant" % os.path.relpath(path, ROOT))
                continue
            with open(path, "rb") as fh:
                if fh.read() != data:
                    failures.append("%s différent" % os.path.relpath(path, ROOT))
        if failures:
            print("ECHEC --check:", ", ".join(failures))
            return 1
        print("OK --check: 4 sorties reproductibles à l'identique.")
        return 0

    for path, data in outputs.items():
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as fh:
            fh.write(data)

    manifest = rendered["manifest"]
    print("Atlas     : %s  (%s, %d entrées × 4 directions × 3 frames)"
          % (os.path.relpath(SHEET_PATH, ROOT), report["size"], len(manifest["entries"])))
    print("Manifeste : %s  (%d entrées, %d mots-clés)"
          % (os.path.relpath(MANIFEST_PATH, ROOT), report["entries"], report["keywords"]))
    print("Aperçus   : %s (%s) · %s (%s)"
          % (os.path.relpath(PREVIEW_PATH, ROOT), report["preview"],
             os.path.relpath(WALK_PATH, ROOT), report["walk"]))
    print("Assertions OK : dimensions, fond transparent, palette, frames non vides,")
    print("                ligne de base %s, down!=up, left!=right, marche animée,"
          % report["baseline"])
    print("                JSON schema 1, ids uniques, match non vide.")
    print()
    print("%-12s %-5s %s" % ("id", "row", "match"))
    for entry in manifest["entries"]:
        print("%-12s %-5d %s" % (entry["id"], entry["row"], ", ".join(entry["match"])))
    return 0


if __name__ == "__main__":
    sys.exit(main())
