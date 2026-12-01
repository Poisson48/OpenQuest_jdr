"""Generateur reproductible du tileset pixel-art 16 px de la carte 2D simple.

Sorties (aucune retouche manuelle) :
    game/assets/tiles/simple/simple_tileset.png       atlas 47 variantes x terrains/frames
    game/data/tileset_simple.json                     manifeste (schema 1)
    docs/screenshots/carte_2d_tileset_preview.png     carte d'apercu 20x15 composee (x4 nearest)
    docs/screenshots/carte_2d_tileset_atlas.png       planche de toutes les variantes (x4 nearest)

Contrat : docs/CARTE_2D_CONTRAT_ATLAS.md (sections 2 et 4).
Palette : tools/tileset/quest_palette.py (source de verite, non modifiee ici).

Regeneration :
    C:\\Users\\Leo\\.dsh\\dsh-runtimes\\dsh-primary-runtime\\dependencies\\python\\python.exe ^
        tools/tileset/gen_simple_tileset.py

Le script est idempotent (memes octets a chaque execution) et echoue (AssertionError)
si une verification du contrat casse.
"""

from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import blob  # noqa: E402
import tile_art  # noqa: E402

ROOT = HERE.parents[1]
ATLAS_PATH = ROOT / "game" / "assets" / "tiles" / "simple" / "simple_tileset.png"
MANIFEST_PATH = ROOT / "game" / "data" / "tileset_simple.json"
PREVIEW_PATH = ROOT / "docs" / "screenshots" / "carte_2d_tileset_preview.png"
PLANCHE_PATH = ROOT / "docs" / "screenshots" / "carte_2d_tileset_atlas.png"
TILES_JSON_PATH = ROOT / "game" / "data" / "tiles.json"

TILE = tile_art.TILE
COLUMNS = 47
SCALE = 4
WATER_FRAME = 2  # frame fixe utilisee par l'apercu (anim 4 frames dans l'atlas)

#: Ordre des terrains et nombre de frames (>= 1). Chaque ligne d'atlas = 1 frame.
TERRAIN_LAYOUT = (
    ("grass", 1),
    ("floor", 1),
    ("road", 1),
    ("sand", 1),
    ("stone", 1),
    ("water", 4),
    ("ocean", 4),
    ("wall", 1),
    ("forest", 1),
    ("city", 1),
    ("coast", 1),
    ("plains", 1),
    ("hills", 1),
    ("mountain", 1),
    ("desert", 1),
    ("snow", 1),
    ("swamp", 1),
    ("street", 1),
    ("building", 1),
    ("office", 1),
    ("alley", 1),
)

#: Decors semes (pass 3 du contrat), lignes apres les terrains.
DECOR_LAYOUT = (
    {"terrain": "grass", "variants": [0, 1], "chance": 0.14},        # fleurs
    {"terrain": "grass", "variants": [0, 1, 2], "chance": 0.28},     # touffes / cailloux
    {"terrain": "forest", "variants": [0, 1], "chance": 0.18},       # buisson / fougere
    {"terrain": "grass", "variants": [0, 1], "chance": 0.10},        # champignons
)

#: Ordre de dessin des surcouches (plus bas -> plus haut). Les 7 premiers
#: respectent l'ordre donne en exemple par le contrat.
PRIORITY = (
    "grass", "floor", "road", "sand", "coast", "stone", "water", "ocean",
    "wall", "building", "forest", "plains", "hills", "mountain", "desert",
    "snow", "swamp", "city", "street", "office", "alley",
)

BASE_TERRAIN = "grass"
FLOOR_TERRAIN = "floor"
INTERIOR_TERRAINS = {"floor", "office"}


# --------------------------------------------------------------------------
# Outils de verification
# --------------------------------------------------------------------------
_CHECKS = []


def check(condition, message):
    if not condition:
        raise AssertionError(f"[ECHEC] {message}")
    _CHECKS.append(message)


def _tile_image(tile):
    return Image.frombytes("RGBA", (TILE, TILE), tile_art.tile_to_bytes(tile))


def _alpha_grid(tile):
    return [[tile[y][x][3] for x in range(TILE)] for y in range(TILE)]


def _rot_cw(grid):
    return [[grid[TILE - 1 - x][y] for x in range(TILE)] for y in range(TILE)]


def _rot_ccw(grid):
    return [[grid[x][TILE - 1 - y] for x in range(TILE)] for y in range(TILE)]


def _mirror_x(grid):
    return [[grid[y][TILE - 1 - x] for x in range(TILE)] for y in range(TILE)]


def _mirror_y(grid):
    return [[grid[TILE - 1 - y][x] for x in range(TILE)] for y in range(TILE)]


def _rot180(grid):
    return _rot_cw(_rot_cw(grid))


#: (nom, transformation du masque, transformation de la grille alpha).
#: La transformation de grille est la meme operation geometrique appliquee au
#: dessin (composition dans le meme ordre que celle du masque).
SYM_CASES = (
    ("identite", lambda m: m, lambda g: g),
    ("rot90", blob.rotate_cw, _rot_cw),
    ("rot180", blob.rotate_180, _rot180),
    ("rot270", blob.rotate_ccw, _rot_ccw),
    ("miroir_x", blob.mirror_x, _mirror_x),
    ("miroir_y", blob.mirror_y, _mirror_y),
    ("transpose", lambda m: blob.mirror_x(blob.rotate_cw(m)),
     lambda g: _mirror_x(_rot_cw(g))),
    ("antitranspose", lambda m: blob.mirror_x(blob.rotate_ccw(m)),
     lambda g: _mirror_x(_rot_ccw(g))),
)


# --------------------------------------------------------------------------
# Layout de l'atlas
# --------------------------------------------------------------------------
def terrain_rows():
    rows = {}
    row = 0
    for terrain_id, frames in TERRAIN_LAYOUT:
        rows[terrain_id] = {"row": row, "frames": frames,
                            "style": tile_art.TERRAIN_SPECS[terrain_id]["style"]}
        row += frames
    return rows, row


def decor_rows(first_row):
    entries = []
    for index, entry in enumerate(DECOR_LAYOUT):
        entries.append({
            "terrain": entry["terrain"],
            "row": first_row + index,
            "variants": list(entry["variants"]),
            "chance": entry["chance"],
        })
    return entries


# --------------------------------------------------------------------------
# Construction de l'atlas
# --------------------------------------------------------------------------
def build_atlas(terrains, decor, total_rows):
    image = Image.new("RGBA", (COLUMNS * TILE, total_rows * TILE), (0, 0, 0, 0))
    for terrain_id, info in terrains.items():
        for frame in range(info["frames"]):
            y = (info["row"] + frame) * TILE
            for column in range(COLUMNS):
                mask = blob.variant_mask(column)
                tile = tile_art.render_tile(terrain_id, mask, frame)
                image.paste(_tile_image(tile), (column * TILE, y))
    for entry in decor:
        painters = tile_art.DECOR_PAINTERS[entry["terrain"]]
        y = entry["row"] * TILE
        for column in range(COLUMNS):
            variant = column % len(painters)
            tile = tile_art.render_decor(entry["terrain"], variant)
            image.paste(_tile_image(tile), (column * TILE, y))
    return image


def build_manifest(terrains, decor, total_rows):
    ordered_terrains = {}
    for terrain_id, _frames in TERRAIN_LAYOUT:
        ordered_terrains[terrain_id] = terrains[terrain_id]
    return {
        "schema": 1,
        "tileSize": TILE,
        "image": "res://assets/tiles/simple/simple_tileset.png",
        "maskToVariant": list(blob.MASK_TO_VARIANT),
        "terrains": ordered_terrains,
        "baseTerrain": BASE_TERRAIN,
        "floorTerrain": FLOOR_TERRAIN,
        "priority": list(PRIORITY),
        "decor": decor,
    }


def manifest_json_text(manifest):
    """JSON lisible et stable (maskToVariant groupe 16 entiers par ligne)."""
    lines = ["{"]
    lines.append('  "schema": %d,' % manifest["schema"])
    lines.append('  "tileSize": %d,' % manifest["tileSize"])
    lines.append('  "image": %s,' % json.dumps(manifest["image"]))
    lines.append('  "maskToVariant": [')
    values = manifest["maskToVariant"]
    for start in range(0, len(values), 16):
        chunk = ", ".join(str(v) for v in values[start:start + 16])
        suffix = "," if start + 16 < len(values) else ""
        lines.append("    " + chunk + suffix)
    lines.append("  ],")
    lines.append('  "terrains": {')
    items = list(manifest["terrains"].items())
    for index, (terrain_id, info) in enumerate(items):
        suffix = "," if index + 1 < len(items) else ""
        lines.append(
            '    %s: {"row": %d, "frames": %d, "style": %s}%s'
            % (json.dumps(terrain_id), info["row"], info["frames"],
               json.dumps(info["style"]), suffix)
        )
    lines.append("  },")
    lines.append('  "baseTerrain": %s,' % json.dumps(manifest["baseTerrain"]))
    lines.append('  "floorTerrain": %s,' % json.dumps(manifest["floorTerrain"]))
    lines.append('  "priority": [%s],'
                 % ", ".join(json.dumps(t) for t in manifest["priority"]))
    lines.append('  "decor": [')
    for index, entry in enumerate(manifest["decor"]):
        suffix = "," if index + 1 < len(manifest["decor"]) else ""
        lines.append(
            '    {"terrain": %s, "row": %d, "variants": %s, "chance": %s}%s'
            % (json.dumps(entry["terrain"]), entry["row"],
               json.dumps(entry["variants"]), repr(entry["chance"]), suffix)
        )
    lines.append("  ]")
    lines.append("}")
    return "\n".join(lines) + "\n"


# --------------------------------------------------------------------------
# Apercu : carte 20x15 composee avec l'algorithme du contrat §2.4
# --------------------------------------------------------------------------
MAP_SYMBOLS = {
    "F": "forest",
    ".": "grass",
    "W": "water",
    "S": "sand",
    "T": "stone",
    "R": "road",
    "C": "city",
    "#": "wall",
    "f": "floor",
    "o": "office",
}

# Village (place + maison en coupe), riviere, chemin + pont, pierre, foret, interieur.
MAP_ROWS = (
    "FFFFFFFFFFFFFFFFFFFF",
    "F...............FFFF",
    "FCCCCCCCCCC..WW.FFFF",
    "FC#######CC..WW.FFFF",
    "FC#fooof#CC..WW.FFFF",
    "FC#fooff#CC..WW.FFFF",
    "FC#fffff#CC..WW.FFFF",
    "FC###f###CC..WW.FFFF",
    "FCCCCCCCCCC..WW.FFFF",
    "FRRRRRRRRRRRR##RRRRF",
    "F............WW....F",
    "F.SSSS.......WW....F",
    "F.TTTTT......WW....F",
    "F............WW....F",
    "FFFFFFFFFFFFFFFFFFFF",
)

#: direction (bit, dx, dy) du masque 8 bits, dans l'ordre du contrat §2.2.
MASK_DIRS = (
    (blob.N, 0, -1),
    (blob.NE, 1, -1),
    (blob.E, 1, 0),
    (blob.SE, 1, 1),
    (blob.S, 0, 1),
    (blob.SW, -1, 1),
    (blob.W, -1, 0),
    (blob.NW, -1, -1),
)


def map_terrain_grid():
    height = len(MAP_ROWS)
    width = len(MAP_ROWS[0])
    grid = [[MAP_SYMBOLS[ch] for ch in row] for row in MAP_ROWS]
    check(all(len(row) == width for row in MAP_ROWS), "toutes les lignes de la carte 20x15 ont la meme largeur")
    check((width, height) == (20, 15), "carte d'apercu 20x15")
    return grid


def compute_mask(grid, x, y, terrain_id):
    height = len(grid)
    width = len(grid[0])
    mask = 0
    for bit, dx, dy in MASK_DIRS:
        nx, ny = x + dx, y + dy
        if not (0 <= nx < width and 0 <= ny < height):
            mask |= 1 << bit  # hors carte = meme terrain (contrat §2.2)
        elif grid[ny][nx] == terrain_id:
            mask |= 1 << bit
    return mask


def pick_base_terrain(grid):
    cells = [cell for row in grid for cell in row]
    interior = sum(1 for cell in cells if cell in INTERIOR_TERRAINS)
    if interior * 2 > len(cells):
        return FLOOR_TERRAIN
    return BASE_TERRAIN


def build_preview(manifest):
    grid = map_terrain_grid()
    height = len(grid)
    width = len(grid[0])
    base = pick_base_terrain(grid)
    frames = {terrain_id: info["frames"] for terrain_id, info in manifest["terrains"].items()}
    masks = {
        (x, y): compute_mask(grid, x, y, grid[y][x])
        for y in range(height) for x in range(width)
    }

    image = Image.new("RGBA", (width * TILE, height * TILE), (0, 0, 0, 0))

    # Passe 1 - fond opaque (variante pleine = masque 255).
    base_tile = _tile_image(tile_art.render_tile(base, 0xFF))
    for y in range(height):
        for x in range(width):
            image.paste(base_tile, (x * TILE, y * TILE))

    # Passe 2 - surcouches dans l'ordre de priority.
    for terrain_id in manifest["priority"]:
        if terrain_id == base:
            continue
        frame = WATER_FRAME if frames[terrain_id] > 1 else 0
        for y in range(height):
            for x in range(width):
                if grid[y][x] != terrain_id:
                    continue
                tile = tile_art.render_tile(terrain_id, masks[(x, y)], frame)
                tile_image = _tile_image(tile)
                # l'alpha de la variante laisse voir le fond opaque dessous
                image.paste(tile_image, (x * TILE, y * TILE), tile_image)

    # Passe 3 - decors semes, uniquement sur les cases pleines (masque 255).
    decor_drawn = 0
    for index, entry in enumerate(manifest["decor"]):
        terrain_id = entry["terrain"]
        variants = entry["variants"]
        for y in range(height):
            for x in range(width):
                if grid[y][x] != terrain_id:
                    continue
                if masks[(x, y)] != 0xFF:
                    continue
                if tile_art.hash01(x, y, 1000 + index) >= entry["chance"]:
                    continue
                variant = variants[int(tile_art.hash01(x, y, 2000 + index) * len(variants)) % len(variants)]
                tile = tile_art.render_decor(terrain_id, variant)
                tile_image = _tile_image(tile)
                image.paste(tile_image, (x * TILE, y * TILE), tile_image)
                decor_drawn += 1
    check(decor_drawn > 0, "l'apercu contient au moins un decor seme")

    preview = image.resize((width * TILE * SCALE, height * TILE * SCALE), Image.NEAREST)
    return preview


# --------------------------------------------------------------------------
# Planche de l'atlas (toutes les variantes par terrain, composite decors)
# --------------------------------------------------------------------------
def _load_font(size):
    for candidate in ("arial.ttf", "C:/Windows/Fonts/arial.ttf",
                      "segoeui.ttf", "DejaVuSans.ttf"):
        try:
            return ImageFont.truetype(candidate, size)
        except Exception:
            continue
    try:
        return ImageFont.load_default(size)
    except TypeError:
        return ImageFont.load_default()


def build_planche(atlas, manifest):
    """Planche x4 avec libelles. Les variantes de terrain sont compositees sur un
    damier neutre (lisibilite des bords) ; les decors sur leur terrain."""
    composed = atlas.copy()
    backdrop = Image.new("RGBA", (TILE, TILE), (0, 0, 0, 0))
    for by in range(TILE):
        for bx in range(TILE):
            shade = 52 if ((bx // 2 + by // 2) % 2 == 0) else 44
            backdrop.putpixel((bx, by), (shade, shade + 4, shade + 10, 255))
    for info in manifest["terrains"].values():
        for frame in range(info["frames"]):
            row = info["row"] + frame
            for column in range(COLUMNS):
                tile = atlas.crop((column * TILE, row * TILE,
                                   (column + 1) * TILE, (row + 1) * TILE))
                composed.paste(Image.alpha_composite(backdrop, tile),
                               (column * TILE, row * TILE))
    for entry in manifest["decor"]:
        base_row = manifest["terrains"][entry["terrain"]]["row"]
        decor_row = entry["row"]
        painters = tile_art.DECOR_PAINTERS[entry["terrain"]]
        # tuile pleine (masque 255 = derniere colonne) du terrain de base
        base_tile = atlas.crop((46 * TILE, base_row * TILE,
                               47 * TILE, (base_row + 1) * TILE))
        for column in range(COLUMNS):
            decor_tile = atlas.crop((column * TILE, decor_row * TILE,
                                     (column + 1) * TILE, (decor_row + 1) * TILE))
            composed.paste(Image.alpha_composite(base_tile, decor_tile),
                           (column * TILE, decor_row * TILE))

    scale = SCALE
    atlas_upscaled = composed.resize((atlas.width * scale, atlas.height * scale), Image.NEAREST)
    left, top, right, bottom = 264, 70, 16, 16
    canvas = Image.new("RGBA", (left + atlas_upscaled.width + right,
                                top + atlas_upscaled.height + bottom), (27, 29, 37, 255))
    canvas.paste(atlas_upscaled, (left, top))

    draw = ImageDraw.Draw(canvas)
    font_title = _load_font(22)
    font_label = _load_font(14)
    font_detail = _load_font(11)
    draw.text((16, 14), "OpenQuest - tileset simple 16 px - x%d nearest - 47 variantes blob"
              % scale, font=font_title, fill=(232, 235, 242))
    draw.text((16, 42), "colonnes 0..46 = variantes blob (masque 8 bits) ; une ligne = terrain/frame ; "
              "variantes sur damier neutre, lignes 27..30 = decors composes sur leur terrain",
              font=font_detail, fill=(150, 156, 170))

    # separations de lignes + fond alterné
    row_height = TILE * scale
    for row in range(31):
        y = top + row * row_height
        if row % 2 == 0:
            draw.rectangle((0, y, left - 1, y + row_height - 1), fill=(33, 36, 45, 255))
        draw.line((0, y, canvas.width, y), fill=(58, 62, 74, 255), width=1)
    # reperes de colonnes toutes les 8 variantes
    for column in range(0, COLUMNS + 1, 8):
        x = left + column * TILE * scale
        draw.line((x, top, x, top + 31 * row_height), fill=(58, 62, 74, 255), width=1)

    terrains = manifest["terrains"]
    decor_by_row = {entry["row"]: entry for entry in manifest["decor"]}
    row_to_terrain = {}
    for terrain_id, info in terrains.items():
        for frame in range(info["frames"]):
            row_to_terrain[info["row"] + frame] = (terrain_id, frame)
    for row in range(31):
        y = top + row * row_height
        if row in decor_by_row:
            entry = decor_by_row[row]
            label = "%02d  decor %s" % (row, entry["terrain"])
            detail = "variantes %s  p=%s" % (entry["variants"], entry["chance"])
        else:
            terrain_id, frame = row_to_terrain[row]
            info = terrains[terrain_id]
            label = "%02d  %s" % (row, terrain_id)
            if info["frames"] > 1:
                detail = "style %s  frame %d/%d" % (info["style"], frame + 1, info["frames"])
            else:
                detail = "style %s  x1 frame" % info["style"]
        draw.text((14, y + 6), label, font=font_label, fill=(228, 231, 238))
        draw.text((14, y + 24), detail, font=font_detail, fill=(148, 154, 168))
    return canvas


# --------------------------------------------------------------------------
# Verifications automatiques
# --------------------------------------------------------------------------
def check_mask_table():
    check(len(blob.CANONICAL_MASKS) == 47, "47 masques canoniques blob")
    check(list(blob.CANONICAL_MASKS) == sorted(blob.CANONICAL_MASKS), "variantes ordonnees par masque croissant")
    check(len(blob.MASK_TO_VARIANT) == 256, "maskToVariant contient 256 entrees")
    check(all(0 <= value <= 46 for value in blob.MASK_TO_VARIANT), "maskToVariant dans 0..46")
    check(set(blob.MASK_TO_VARIANT) == set(range(47)), "les 47 variantes sont atteignables")
    for mask in range(256):
        check(blob.reduce_mask(blob.reduce_mask(mask)) == blob.reduce_mask(mask),
              "reduction idempotente")
        check(blob.MASK_TO_VARIANT[mask] == blob.CANONICAL_INDEX[blob.reduce_mask(mask)],
              "maskToVariant indexe le masque reduit")
        check(blob.mask_to_variant(mask) == blob.mask_to_variant(blob.reduce_mask(mask)),
              "maskToVariant identique avant/apres reduction")
        for name, transform, _grid_transform in SYM_CASES:
            check(blob.reduce_mask(transform(mask)) == transform(blob.reduce_mask(mask)),
                  "la reduction commute avec %s" % name)
    for variant, mask in enumerate(blob.CANONICAL_MASKS):
        check(blob.mask_to_variant(mask) == variant, "variante -> masque -> variante coherent")


def check_atlas(atlas, manifest, tiles_json_ids):
    expected_rows = 31
    check(atlas.mode == "RGBA", "atlas en RGBA")
    check(atlas.size == (COLUMNS * TILE, expected_rows * TILE),
          "dimensions atlas %dx%d px (47 colonnes x 31 lignes)" % (atlas.width, atlas.height))
    check(atlas.width // TILE == 47, "47 variantes par ligne d'atlas")
    check(len(manifest["terrains"]) == len(tiles_json_ids),
          "un terrain par tuile de game/data/tiles.json")
    check(set(manifest["terrains"]) == tiles_json_ids,
          "toutes les tuiles de tiles.json sont couvertes (et seulement elles)")
    check(all(info["style"] in tile_art.STYLES
              for info in manifest["terrains"].values()),
          "styles dans blob|solid|foam")
    check(set(manifest["priority"]) == set(manifest["terrains"]),
          "priority contient exactement tous les terrains")
    check(manifest["baseTerrain"] in manifest["terrains"], "baseTerrain present")
    check(manifest["floorTerrain"] in manifest["terrains"], "floorTerrain present")

    # lignes : terrains 0..26, decors 27..30, pas de chevauchement
    used_rows = set()
    for terrain_id, info in manifest["terrains"].items():
        check(0 <= info["row"] and info["row"] + info["frames"] <= expected_rows,
              "lignes de %s dans l'atlas" % terrain_id)
        check(info["frames"] >= 1, "frames >= 1 pour %s" % terrain_id)
        if info["frames"] > 1:
            check(info["frames"] >= 4, "terrains animes >= 4 frames (%s)" % terrain_id)
        for frame in range(info["frames"]):
            row = info["row"] + frame
            check(row not in used_rows, "ligne %d utilisee une seule fois" % row)
            used_rows.add(row)
    decor_rows_used = set()
    for entry in manifest["decor"]:
        check(entry["row"] not in used_rows, "ligne decor non utilisee par un terrain")
        check(entry["row"] not in decor_rows_used, "ligne decor unique")
        decor_rows_used.add(entry["row"])
        check(entry["terrain"] in manifest["terrains"], "decor sur un terrain existant")
        check(0.0 < entry["chance"] <= 1.0, "chance dans 0..1")
        check(all(0 <= v < COLUMNS for v in entry["variants"]), "variantes decor dans 0..46")
        check(len(entry["variants"]) > 0, "variantes decor non vides")
        painters = tile_art.DECOR_PAINTERS[entry["terrain"]]
        check(all(v < len(painters) for v in entry["variants"]),
              "variantes decor dessinees pour %s" % entry["terrain"])
    check((used_rows | decor_rows_used) == set(range(expected_rows)),
          "toutes les lignes de l'atlas (0..30) sont remplies")

    # chaque ligne de terrain contient 47 tuiles non vides
    for terrain_id, info in manifest["terrains"].items():
        frame = 0
        row = info["row"] + frame
        for column in range(COLUMNS):
            box = (column * TILE, row * TILE, (column + 1) * TILE, (row + 1) * TILE)
            tile = atlas.crop(box)
            alpha = tile.getchannel("A")
            check(alpha.getextrema() != (0, 0),
                  "tuile non vide %s col %d" % (terrain_id, column))

    # tuile pleine (masque 255) entierement opaque pour chaque terrain/frame
    for terrain_id, info in manifest["terrains"].items():
        for frame in range(info["frames"]):
            row = info["row"] + frame
            box = ((COLUMNS - 1) * TILE, row * TILE, COLUMNS * TILE, (row + 1) * TILE)
            alpha = atlas.crop(box).getchannel("A")
            check(alpha.getextrema() == (255, 255),
                  "variante pleine opaque (masque 255) : %s frame %d" % (terrain_id, frame))

    # pas de transparence partielle
    alphas = set(atlas.getchannel("A").tobytes())
    check(alphas <= {0, 255}, "alpha uniquement 0 ou 255 (pas de transparence partielle)")

    # palette respectee sur tous les pixels opaques
    rgb = set()
    raw = atlas.tobytes()
    for index in range(0, len(raw), 4):
        if raw[index + 3]:
            rgb.add((raw[index], raw[index + 1], raw[index + 2]))
    check(rgb <= tile_art.PALETTE_RGB,
          "toutes les couleurs de l'atlas viennent de quest_palette.py")


def check_alpha_rules(atlas, manifest):
    cache = {}

    def alpha_grid_of(row, column):
        key = (row, column)
        if key not in cache:
            tile = atlas.crop((column * TILE, row * TILE,
                               (column + 1) * TILE, (row + 1) * TILE))
            cache[key] = [[tile.getpixel((x, y))[3] for x in range(TILE)] for y in range(TILE)]
        return cache[key]

    for terrain_id, info in manifest["terrains"].items():
        row = info["row"]
        full = alpha_grid_of(row, 46)
        check(all(all(px == 255 for px in line) for line in full),
              "variante pleine 255 opaque : %s" % terrain_id)
        # symetrie : la silhouette alpha suit les symetries du masque (D4)
        for variant, mask in enumerate(blob.CANONICAL_MASKS):
            grid = alpha_grid_of(row, variant)
            for name, mask_transform, grid_transform in SYM_CASES:
                other_mask = blob.reduce_mask(mask_transform(mask))
                expected = alpha_grid_of(row, blob.mask_to_variant(other_mask))
                check(grid_transform(grid) == expected,
                      "symetrie %s de la variante %d (%s)" % (name, variant, terrain_id))
        style = info["style"]
        if style == "solid":
            for variant in range(COLUMNS):
                grid = alpha_grid_of(row, variant)
                check(all(all(px == 255 for px in line) for line in grid),
                      "style solid entierement opaque : %s" % terrain_id)
            continue
        if style == "blob":
            isolated = alpha_grid_of(row, blob.mask_to_variant(0))
            for x in range(TILE):
                check(isolated[0][x] == 0,
                      "bord blob transparent (ligne 0) : %s" % terrain_id)
                check(isolated[TILE - 1][x] == 0,
                      "bord blob transparent (ligne 15) : %s" % terrain_id)
            for y in range(TILE):
                check(isolated[y][0] == 0,
                      "bord blob transparent (colonne 0) : %s" % terrain_id)
                check(isolated[y][TILE - 1] == 0,
                      "bord blob transparent (colonne 15) : %s" % terrain_id)
            for line in (isolated[1], isolated[TILE - 2]):
                dither_pixels = sum(1 for value in line if value == 255)
                check(1 <= dither_pixels <= 8,
                      "dithering exterieur 1 px present (bord blob) : %s" % terrain_id)
            check(isolated[8][8] == 255, "centre blob opaque : %s" % terrain_id)
        if style == "foam":
            # bord ouvert : ecume 2-3 px + dithering transparent + coins arrondis
            spec = tile_art.TERRAIN_SPECS[terrain_id]
            rim_rgb = tile_art.C[spec["rim"]][:3]
            band_rgb = tile_art.C[spec["band"]][:3]
            north_open_mask = blob.reduce_mask(1 << blob.S)
            column = blob.mask_to_variant(north_open_mask)
            tile = atlas.crop((column * TILE, row * TILE,
                               (column + 1) * TILE, (row + 1) * TILE))

            def color_at(x, y):
                return tile.getpixel((x, y))[:3]

            side_alpha = [tile.getpixel((x, 0))[3] for x in range(TILE)]
            check(all(a == 0 for a in side_alpha),
                  "eau : cote ouvert transparent (dithering) : %s" % terrain_id)
            dither_row = sum(1 for x in range(TILE) if tile.getpixel((x, 1))[3] == 255)
            check(1 <= dither_row <= 8,
                  "eau : dithering transparent sur le cote ouvert : %s" % terrain_id)
            check(color_at(8, 2) == rim_rgb,
                  "eau : ecume claire 1 px sur le cote ouvert : %s" % terrain_id)
            check(color_at(8, 3) == band_rgb,
                  "eau : ecume 2-3 px sur le cote ouvert : %s" % terrain_id)
            isolated = alpha_grid_of(row, blob.mask_to_variant(0))
            for x, y, x2, y2 in ((0, 0, 1, 1), (TILE - 2, 0, TILE - 1, 1),
                                 (0, TILE - 2, 1, TILE - 1),
                                 (TILE - 2, TILE - 2, TILE - 1, TILE - 1)):
                corner = (isolated[y][x], isolated[y][x2], isolated[y2][x], isolated[y2][x2])
                check(0 in corner, "coin d'eau arrondi (transparence) : %s" % terrain_id)
            check(isolated[8][8] == 255, "centre d'eau opaque : %s" % terrain_id)


def check_water_animation(atlas, manifest):
    for terrain_id in ("water", "ocean"):
        info = manifest["terrains"][terrain_id]
        check(info["frames"] >= 4, "%s : au moins 4 frames" % terrain_id)
        # variante pleine : l'animation est bien visible ; variante de bord :
        # silhouette identique entre frames mais quelques pixels bougent.
        for variant, min_diff in ((46, 8), (0, 1)):
            tiles = []
            for frame in range(info["frames"]):
                box = (variant * TILE, (info["row"] + frame) * TILE,
                       (variant + 1) * TILE, (info["row"] + frame + 1) * TILE)
                tiles.append(atlas.crop(box))
            silhouettes = [
                [[tile.getpixel((x, y))[3] for x in range(TILE)] for y in range(TILE)]
                for tile in tiles
            ]
            check(all(s == silhouettes[0] for s in silhouettes),
                  "silhouette d'eau identique entre les frames (%s var %d)" % (terrain_id, variant))
            for a in range(len(tiles)):
                for b in range(a + 1, len(tiles)):
                    diff = 0
                    for y in range(TILE):
                        for x in range(TILE):
                            pa = tiles[a].getpixel((x, y))
                            pb = tiles[b].getpixel((x, y))
                            if pa != pb:
                                diff += 1
                    check(diff >= min_diff, "frames d'eau distinctes %d/%d (%s var %d)"
                          % (a, b, terrain_id, variant))


def check_decor_tiles(atlas, manifest):
    for entry in manifest["decor"]:
        painters = tile_art.DECOR_PAINTERS[entry["terrain"]]
        for variant in entry["variants"]:
            tile = atlas.crop((variant * TILE, entry["row"] * TILE,
                               (variant + 1) * TILE, (entry["row"] + 1) * TILE))
            alpha = tile.getchannel("A")
            values = set(alpha.tobytes())
            check(0 in values and 255 in values,
                  "decor transparent + motif : %s variante %d" % (entry["terrain"], variant))
            bbox = alpha.getbbox()
            check(bbox is not None and bbox[0] >= 1 and bbox[1] >= 1
                  and bbox[2] <= TILE and bbox[3] <= TILE,
                  "motif decor a l'interieur de la tuile")


def check_manifest_json(text, manifest):
    reloaded = json.loads(text)
    check(reloaded == manifest, "manifeste JSON rechargeable et identique")
    check(reloaded["schema"] == 1, "schema 1")
    check(reloaded["tileSize"] == 16, "tileSize 16")
    check(reloaded["image"] == "res://assets/tiles/simple/simple_tileset.png", "chemin res:// de l'atlas")
    check(len(reloaded["maskToVariant"]) == 256, "maskToVariant 256 entiers")
    check(all(isinstance(v, int) for v in reloaded["maskToVariant"]), "maskToVariant entiers")
    check(list(reloaded["terrains"]) == [t for t, _ in TERRAIN_LAYOUT],
          "terrains ordonnes par ligne d'atlas")


def check_preview(preview):
    check(preview.size == (20 * TILE * SCALE, 15 * TILE * SCALE),
          "apercu 20x15 upscale nearest x4 (1280x960)")
    check(set(preview.getchannel("A").tobytes()) == {255},
          "apercu entierement opaque (passe 1 fond opaque)")
    raw = preview.tobytes()
    colors = {raw[index:index + 4] for index in range(0, len(raw), 4)}
    check(len(colors) > 24, "apercu suffisamment colore (variete de terrains)")


def check_planche(planche, atlas):
    check(planche.width > atlas.width * SCALE, "planche x4 avec marge de libelles")
    check(planche.height > atlas.height * SCALE, "planche x4 avec en-tete")


def _luma(rgb):
    return 0.299 * rgb[0] + 0.587 * rgb[1] + 0.114 * rgb[2]


def check_tiling_continuity(atlas, manifest):
    """La variante pleine (masque 255) doit pavet sans cadre ni couture.

    (a) 100 % opaque, (b) pas de liseré : les lignes de bord ne sont ni
    constantes-identiques entre bords opposes, ni nettement plus sombres que
    l'interieur, (c) pour l'eau : aucune ecume sur les cotes fermes / interieur.
    """
    def crop_tile(row, column):
        return atlas.crop((column * TILE, row * TILE,
                           (column + 1) * TILE, (row + 1) * TILE))

    for terrain_id, info in manifest["terrains"].items():
        style = info["style"]
        for frame in range(info["frames"]):
            row = info["row"] + frame
            tile = crop_tile(row, 46)
            pixels = [[tile.getpixel((x, y)) for x in range(TILE)] for y in range(TILE)]
            alpha = [[pixels[y][x][3] for x in range(TILE)] for y in range(TILE)]
            check(all(all(a == 255 for a in line) for line in alpha),
                  "pavage : masque 255 100%% opaque (%s frame %d)" % (terrain_id, frame))
            col0 = [pixels[y][0][:3] for y in range(TILE)]
            col15 = [pixels[y][TILE - 1][:3] for y in range(TILE)]
            row0 = [pixels[0][x][:3] for x in range(TILE)]
            row15 = [pixels[TILE - 1][x][:3] for x in range(TILE)]
            # reference : le motif seul, sans traitement d'autotile
            texture = tile_art.render_texture(terrain_id, frame)
            check([[pixels[y][x] for x in range(TILE)] for y in range(TILE)] == texture,
                  "pavage : masque 255 = motif pur, aucun liseré/ecume ajoute "
                  "(%s frame %d)" % (terrain_id, frame))
            # cote ferme (bit present) : bord = motif, pas de liseré ni d'ecume
            cardinals = (
                (blob.N, "row0", lambda grid, texture: grid[0][6:10] == texture[0][6:10]),
                (blob.S, "row15", lambda grid, texture: grid[TILE - 1][6:10] == texture[TILE - 1][6:10]),
                (blob.W, "col0", lambda grid, texture: [grid[y][0] for y in range(6, 10)]
                 == [texture[y][0] for y in range(6, 10)]),
                (blob.E, "col15", lambda grid, texture: [grid[y][TILE - 1] for y in range(6, 10)]
                 == [texture[y][TILE - 1] for y in range(6, 10)]),
            )
            for bit, side, compare in cardinals:
                closed_mask = 1 << bit
                # le masque n'a qu'un cardinal : les diagonales sont reduites
                column = blob.mask_to_variant(closed_mask)
                side_tile = crop_tile(row, column)
                side_grid = [[side_tile.getpixel((x, y)) for x in range(TILE)]
                             for y in range(TILE)]
                check(compare(side_grid, texture),
                      "pavage : cote ferme %s sans liseré (%s frame %d)"
                      % (side, terrain_id, frame))
            interior = [pixels[y][x][:3] for y in range(2, TILE - 2)
                        for x in range(2, TILE - 2)]
            interior_luma = sum(_luma(p) for p in interior) / len(interior)
            for name, line in (("col0", col0), ("col15", col15),
                               ("row0", row0), ("row15", row15)):
                line_luma = sum(_luma(p) for p in line) / TILE
                check(abs(line_luma - interior_luma) <= 60.0,
                      "pavage : pas de ligne plus sombre au bord %s (%s frame %d)"
                      % (name, terrain_id, frame))
            if style == "foam":
                white = tile_art.C["WATER_WHITE"][:3]
                foam_pixels = sum(1 for line in pixels for px in line if px[:3] == white)
                check(foam_pixels == 0,
                      "eau : ecume uniquement sur les cotes ouverts (aucune ecume "
                      "sur masque 255, %s frame %d)" % (terrain_id, frame))


def check_seams(atlas, manifest):
    """La tuile pleine se raccorde au pavage : sa transition de bord (colonne
    ou ligne 15 -> 0) ne doit pas etre plus dure qu'une transition interne.
    Les motifs sont dessines avec repli modulo 16, le raccord est donc continu.
    """
    def color_at(tile, x, y):
        return tile.getpixel((x, y))[:3]

    def diff(pa, pb):
        return sum(abs(a - b) for a, b in zip(pa, pb)) / 3.0

    for terrain_id, info in manifest["terrains"].items():
        row = info["row"]
        tile = atlas.crop(((COLUMNS - 1) * TILE, row * TILE,
                           COLUMNS * TILE, (row + 1) * TILE))
        # colonnes
        col_diffs = [
            sum(diff(color_at(tile, x, y), color_at(tile, x + 1, y))
                for y in range(TILE)) / TILE
            for x in range(TILE - 1)
        ]
        seam_col = sum(diff(color_at(tile, TILE - 1, y), color_at(tile, 0, y))
                       for y in range(TILE)) / TILE
        check(seam_col <= max(col_diffs) * 1.5 + 8.0,
              "texture %s raccordable en colonnes" % terrain_id)
        # lignes
        row_diffs = [
            sum(diff(color_at(tile, x, y), color_at(tile, x, y + 1))
                for x in range(TILE)) / TILE
            for y in range(TILE - 1)
        ]
        seam_row = sum(diff(color_at(tile, x, TILE - 1), color_at(tile, x, 0))
                       for x in range(TILE)) / TILE
        check(seam_row <= max(row_diffs) * 1.5 + 8.0,
              "texture %s raccordable en lignes" % terrain_id)


# --------------------------------------------------------------------------
# Main
# --------------------------------------------------------------------------
def main():
    tiles_json = json.loads(TILES_JSON_PATH.read_text(encoding="utf-8"))
    tiles_json_ids = set()
    for group in ("local", "world", "investigation"):
        tiles_json_ids |= set(tiles_json[group])
    check(len(tiles_json_ids) == 21, "21 identifiants de terrain dans tiles.json")

    terrains, first_decor_row = terrain_rows()
    decor = decor_rows(first_decor_row)
    total_rows = first_decor_row + len(decor)
    check(total_rows == 31, "atlas de 31 lignes (27 terrains/frames + 4 decors)")
    check(all(entry["terrain"] in terrains for entry in decor),
          "decors sur des terrains declares")

    # 1) table des masques
    check_mask_table()
    print("[1/5] table des masques OK", flush=True)

    # 2) atlas
    atlas = build_atlas(terrains, decor, total_rows)
    manifest = build_manifest(terrains, decor, total_rows)
    print("[2/5] atlas %dx%d construit" % (atlas.width, atlas.height), flush=True)
    check_atlas(atlas, manifest, tiles_json_ids)
    check_alpha_rules(atlas, manifest)
    check_tiling_continuity(atlas, manifest)
    check_water_animation(atlas, manifest)
    check_decor_tiles(atlas, manifest)
    check_seams(atlas, manifest)
    print("[3/5] verifications atlas OK", flush=True)

    # 3) manifeste JSON
    text = manifest_json_text(manifest)
    check_manifest_json(text, manifest)
    check(json.loads(text) == manifest and manifest_json_text(manifest) == text,
          "serialisation JSON deterministe")
    print("[4/5] manifeste JSON OK", flush=True)

    # 4) apercus
    preview = build_preview(manifest)
    check_preview(preview)
    planche = build_planche(atlas, manifest)
    check_planche(planche, atlas)
    print("[5/5] apercus OK", flush=True)

    # 5) ecriture (dossiers crees si besoin)
    for path in (ATLAS_PATH, MANIFEST_PATH, PREVIEW_PATH, PLANCHE_PATH):
        path.parent.mkdir(parents=True, exist_ok=True)
    atlas.save(ATLAS_PATH)
    MANIFEST_PATH.write_text(text, encoding="utf-8", newline="\n")
    preview.save(PREVIEW_PATH)
    planche.save(PLANCHE_PATH)

    digests = {}
    for path in (ATLAS_PATH, MANIFEST_PATH, PREVIEW_PATH, PLANCHE_PATH):
        digests[path.name] = hashlib.sha256(path.read_bytes()).hexdigest()

    print("=== tileset simple 16 px genere ===")
    print("atlas      : %s  (%dx%d px, %d lignes)" % (ATLAS_PATH, atlas.width, atlas.height, total_rows))
    print("manifeste  : %s  (%d terrains, %d decors)" % (MANIFEST_PATH, len(terrains), len(decor)))
    print("apercu     : %s  (%dx%d px)" % (PREVIEW_PATH, preview.width, preview.height))
    print("planche    : %s  (%dx%d px)" % (PLANCHE_PATH, planche.width, planche.height))
    print("assertions : %d OK" % len(_CHECKS))
    print("sha256     :")
    for name, digest in digests.items():
        print("  %s  %s" % (name, digest))


if __name__ == "__main__":
    main()
