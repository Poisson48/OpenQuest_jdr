"""Dessin des tuiles 16x16 du tileset simple (pixel art, palette partagee).

Chaque terrain est defini par :
- un "peintre" qui remplit une texture 16x16 opaque et raccordable (motifs
  places avec repli modulo 16 -> aucun raccord visible quand on pave) ;
- un style d'autotile :
    * "blob"  : bord transparent 2 px + liseré sombre + dithering, coins arrondis ;
    * "foam"  : bord eau / ecume (liseré clair 1 px + ecume + dithering) ;
    * "solid" : tuile pleine (mur / sol construit), liseré 1 px sur les cotes ouverts.

Aucune couleur n'est ecrite en dur : tout vient de quest_palette.py.
Pas de transparence partielle : l'alpha ne vaut que 0 ou 255.
"""

from __future__ import annotations

from quest_palette import PALETTE, hex_to_rgb

import blob

TILE = 16
TRANSPARENT = (0, 0, 0, 0)

#: nom logique -> (r,g,b,a) ; l'atlas est ecrit en RGBA opaque (alpha 255 partout
#: sauf decors et bords d'autotile, ou alpha = 0).
C = {}
for _name, _value in PALETTE.items():
    _rgb = hex_to_rgb(_value)
    C[_name] = _rgb if len(_rgb) == 4 and _name == "SHADOW" else (_rgb[0], _rgb[1], _rgb[2], 255)

#: Couleurs RGB (opaque) autorisees pour l'atlas.
PALETTE_RGB = {tuple(value[:3]) for value in C.values()}


# --------------------------------------------------------------------------
# Motifs de dithering structures, invariants par le groupe diedral D4 : ils
# gardent la symetrie rotation/miroir des variantes (verifiee par assertion).
# --------------------------------------------------------------------------
DITHER_50 = (
    (1, 0, 0, 1),
    (0, 1, 1, 0),
    (0, 1, 1, 0),
    (1, 0, 0, 1),
)
DITHER_25 = (
    (1, 0, 0, 1),
    (0, 0, 0, 0),
    (0, 0, 0, 0),
    (1, 0, 0, 1),
)
DITHER_75 = (
    (0, 1, 1, 0),
    (1, 1, 1, 1),
    (1, 1, 1, 1),
    (0, 1, 1, 0),
)


# --------------------------------------------------------------------------
# Primitives de dessin (coordonnees repliees modulo 16 -> motifs raccordables)
# --------------------------------------------------------------------------
def new_buffer(color=TRANSPARENT):
    return [[color for _ in range(TILE)] for _ in range(TILE)]


def put(buf, x, y, color):
    buf[y % TILE][x % TILE] = color


def get(buf, x, y):
    return buf[y % TILE][x % TILE]


def fill(buf, color):
    for y in range(TILE):
        row = buf[y]
        for x in range(TILE):
            row[x] = color


def rect(buf, x0, y0, x1, y1, color):
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            put(buf, x, y, color)


def hline(buf, x0, x1, y, color):
    for x in range(x0, x1 + 1):
        put(buf, x, y, color)


def vline(buf, x, y0, y1, color):
    for y in range(y0, y1 + 1):
        put(buf, x, y, color)


def disc(buf, cx, cy, radius, color):
    r2 = radius * radius
    for dy in range(-radius, radius + 1):
        for dx in range(-radius, radius + 1):
            if dx * dx + dy * dy <= r2:
                put(buf, cx + dx, cy + dy, color)


def dither_patch(buf, color, x0, y0, w, h, pattern=DITHER_50):
    for dy in range(h):
        for dx in range(w):
            if pattern[(y0 + dy) % 4][(x0 + dx) % 4]:
                put(buf, x0 + dx, y0 + dy, color)


def speckle(buf, color, seed, density):
    """Pixels semes par hash deterministe (evite le reseau regulier du Bayer)."""
    for y in range(TILE):
        for x in range(TILE):
            if hash01(x, y, seed) < density:
                put(buf, x, y, color)


def hash01(x, y, seed=0):
    """Hash deterministe 0..1 (motifs et decors ; pas de bruit par pixel)."""
    n = (x * 374761393 + y * 668265263 + seed * 1442695041 + 0x9E3779B97F4A7C15) & 0xFFFFFFFFFFFFFFFF
    n = (n ^ (n >> 13)) * 1274126177 & 0xFFFFFFFFFFFFFFFF
    n ^= n >> 16
    return (n & 0xFFFFFFFF) / 4294967296.0


# --------------------------------------------------------------------------
# Textures des terrains
# --------------------------------------------------------------------------
def paint_grass(buf, frame=0):
    fill(buf, C["GRASS_BASE"])
    speckle(buf, C["GRASS_MID"], seed=7, density=0.16)
    speckle(buf, C["GRASS_LIGHT"], seed=11, density=0.05)
    for index in range(3):
        x = int(hash01(index, 1, 31) * TILE)
        y = 3 + int(hash01(index, 2, 32) * 11)
        put(buf, x, y, C["GRASS_HILITE"])
        put(buf, x, y - 1, C["GRASS_HILITE"])
        put(buf, x + 1, y, C["GRASS_MID"])


def paint_forest(buf, frame=0):
    fill(buf, C["FOREST_BASE"])
    speckle(buf, C["FOREST_DARK"], seed=3, density=0.10)
    speckle(buf, C["FOREST_LIGHT"], seed=9, density=0.03)
    for index in range(4):
        x = int(hash01(index, 5, 41) * TILE)
        y = int(hash01(index, 6, 42) * TILE)
        dither_patch(buf, C["FOREST_DARK"], x, y, 2, 2, DITHER_25)
        dither_patch(buf, C["FOREST_LIGHT"], x + 1, y + 1, 2, 2, DITHER_25)


def paint_stone(buf, frame=0):
    """Pavement de pierre : dalles plates decalees (pas de cadre par tuile,
    pas de biseau fort : simple dithering clair/sombre)."""
    fill(buf, C["STONE_DARK"])
    for gy in (0, 8):
        for gx in (0, 8):
            sx = (gx + 3) % TILE
            sy = (gy + 2) % TILE
            rect(buf, sx, sy, sx + 6, sy + 6, C["STONE_BASE"])
            dither_patch(buf, C["STONE_LIGHT"], sx + 1, sy + 1, 3, 2, DITHER_25)
            dither_patch(buf, C["STONE_MID"], sx + 4, sy + 4, 2, 2, DITHER_25)


def paint_sand(buf, frame=0):
    fill(buf, C["SAND_BASE"])
    for bx, by in ((2, 3), (10, 1), (6, 8), (13, 11), (1, 12)):
        dither_patch(buf, C["SAND_LIGHT"], bx, by, 3, 3, DITHER_50)
    for x, y in ((2, 5), (10, 3), (6, 10), (13, 5), (4, 14)):
        hline(buf, x, x + 2, y, C["SAND_DARK"])
        put(buf, x + 1, y - 1, C["SAND_HILITE"])
    for x, y in ((8, 6), (15, 9), (1, 8)):
        put(buf, x, y, C["SAND_HILITE"])


def paint_road(buf, frame=0):
    fill(buf, C["DIRT_BASE"])
    for bx, by in ((1, 2), (8, 6), (12, 11), (4, 10)):
        dither_patch(buf, C["DIRT_LIGHT"], bx, by, 3, 3, DITHER_50)
    for bx, by in ((10, 2), (3, 13), (13, 5)):
        dither_patch(buf, C["DIRT_DARK"], bx, by, 2, 2, DITHER_25)
    for x, y in ((1, 4), (7, 7), (3, 11), (11, 14)):
        hline(buf, x, x + 3, y, C["DIRT_DARK"])
        put(buf, x + 1, y + 1, C["DIRT_LIGHT"])
    for x, y in ((6, 1), (13, 3), (12, 9), (5, 15)):
        put(buf, x, y, C["DIRT_HILITE"])
        put(buf, x + 1, y, C["DIRT_HILITE"])


def paint_water(buf, frame=0):
    fill(buf, C["WATER_BASE"])
    speckle(buf, C["WATER_DARK"], seed=13, density=0.07)
    speckle(buf, C["WATER_LIGHT"], seed=17, density=0.03)
    for i in range(6):
        wx = int(hash01(i, 1, 51) * TILE)
        wy = 1 + int(hash01(i, 2, 52) * 13)
        x = (wx + frame * 4 + i * 3) % TILE
        hline(buf, x, x + 2, wy, C["WATER_LIGHT"])
        put(buf, x + 3, wy, C["WATER_LIGHT"])
        put(buf, x, wy + 1, C["WATER_DARK"])
        if i % 2 == 0:
            put(buf, x + 1, wy - 1, C["WATER_FOAM"])


def paint_ocean(buf, frame=0):
    fill(buf, C["OCEAN_BASE"])
    speckle(buf, C["OCEAN_DEEP"], seed=19, density=0.12)
    speckle(buf, C["OCEAN_LIGHT"], seed=23, density=0.05)
    for i in range(5):
        wx = int(hash01(i, 3, 61) * TILE)
        wy = 1 + int(hash01(i, 4, 62) * 13)
        x = (wx + frame * 3 + i * 3) % TILE
        hline(buf, x, x + 3, wy, C["OCEAN_LIGHT"])
        put(buf, x, wy + 1, C["WATER_DARK"])
        if i % 2 == 0:
            put(buf, x + 3, wy, C["WATER_FOAM"])


def paint_coast(buf, frame=0):
    fill(buf, C["SAND_BASE"])
    for bx, by in ((2, 2), (9, 6), (13, 11), (4, 12)):
        dither_patch(buf, C["SAND_LIGHT"], bx, by, 3, 3, DITHER_50)
    for bx, by in ((13, 2), (2, 8), (8, 13)):
        dither_patch(buf, C["SAND_DARK"], bx, by, 2, 2, DITHER_25)
    for x, y in ((4, 6), (10, 11), (7, 3)):
        put(buf, x, y, C["SAND_HILITE"])
        put(buf, x + 1, y + 1, C["WATER_LIGHT"])


def paint_plains(buf, frame=0):
    fill(buf, C["GRASS_BASE"])
    for bx, by in ((0, 1), (6, 0), (11, 4), (3, 7), (9, 9), (1, 12), (13, 13)):
        dither_patch(buf, C["GRASS_LIGHT"], bx, by, 3, 3, DITHER_50)
    for bx, by in ((7, 6), (12, 2)):
        dither_patch(buf, C["GRASS_HILITE"], bx, by, 2, 2, DITHER_25)
    for x, y in ((2, 3), (9, 7), (14, 12), (6, 14)):
        put(buf, x, y, C["GRASS_HILITE"])
        put(buf, x, y - 1, C["GRASS_HILITE"])


def paint_hills(buf, frame=0):
    fill(buf, C["HILL_BASE"])
    speckle(buf, C["HILL_LIGHT"], seed=25, density=0.10)
    speckle(buf, C["HILL_DARK"], seed=26, density=0.10)
    for x, y in ((1, 3), (8, 6), (4, 11), (12, 13)):
        hline(buf, x, x + 2, y, C["HILL_DARK"])
        put(buf, x + 1, y - 1, C["HILL_LIGHT"])
    for index in range(2):
        x = int(hash01(index, 7, 71) * TILE)
        y = int(hash01(index, 8, 72) * TILE)
        dither_patch(buf, C["HILL_LIGHT"], x, y, 2, 2, DITHER_25)


def paint_mountain(buf, frame=0):
    fill(buf, C["MOUNTAIN_BASE"])
    speckle(buf, C["MOUNTAIN_LIGHT"], seed=27, density=0.06)
    speckle(buf, C["MOUNTAIN_DARK"], seed=28, density=0.06)
    for x0, y0 in ((2, 5), (9, 3), (5, 12), (13, 10)):
        for k in range(4):
            put(buf, x0 + k, y0 - k, C["MOUNTAIN_LIGHT"])
            put(buf, x0 + k, y0 - k + 1, C["MOUNTAIN_DARK"])


def paint_desert(buf, frame=0):
    fill(buf, C["DESERT_BASE"])
    for bx, by in ((1, 2), (8, 6), (12, 1), (4, 11), (13, 12)):
        dither_patch(buf, C["DESERT_LIGHT"], bx, by, 3, 3, DITHER_50)
    for x, y in ((0, 4), (6, 6), (11, 3), (2, 9), (8, 13), (13, 9)):
        hline(buf, x, x + 3, y, C["DESERT_DARK"])
        put(buf, x + 1, y - 1, C["DESERT_LIGHT"])


def paint_snow(buf, frame=0):
    fill(buf, C["SNOW_BASE"])
    for bx, by in ((1, 2), (8, 1), (5, 8), (12, 7), (3, 12), (12, 13)):
        dither_patch(buf, C["SNOW_DARK"], bx, by, 3, 3, DITHER_25)
    for x, y in ((6, 4), (11, 10), (14, 2), (2, 14)):
        put(buf, x, y, C["SNOW_LIGHT"])
        put(buf, x + 1, y, C["SNOW_LIGHT"])


def paint_swamp(buf, frame=0):
    fill(buf, C["SWAMP_BASE"])
    for cx, cy, r in ((4, 4, 2), (11, 9, 2), (14, 2, 1)):
        disc(buf, cx, cy, r, C["SWAMP_DARK"])
        put(buf, cx - 1, cy - 1, C["SWAMP_LIGHT"])
    for bx, by in ((7, 12), (1, 9), (12, 3)):
        dither_patch(buf, C["SWAMP_LIGHT"], bx, by, 2, 2, DITHER_25)
    for x, y in ((7, 2), (2, 13), (15, 7)):
        put(buf, x, y, C["SWAMP_LIGHT"])


def paint_city(buf, frame=0):
    """Place pavee : petits pavés 3x3 décalés (motif continu, sans cadre)."""
    fill(buf, C["CITY_DARK"])
    for row in range(4):
        gy = row * 4 + 1
        offset = 2 if row % 2 else 0
        for k in range(4):
            sx = offset + k * 4
            rect(buf, sx, gy, sx + 2, gy + 2, C["CITY_BASE"])
            hline(buf, sx, sx + 1, gy, C["CITY_LIGHT"])
            vline(buf, sx, gy, gy + 1, C["CITY_LIGHT"])
            if (k + row) % 3 == 0:
                put(buf, sx + 1, gy + 1, C["CITY_LIGHT"])
            elif (k + 2 * row) % 3 == 0:
                dither_patch(buf, C["CITY_LIGHT"], sx + 1, gy + 1, 2, 2, DITHER_25)


def paint_street(buf, frame=0):
    fill(buf, C["STREET_BASE"])
    for bx, by in ((1, 2), (8, 7), (12, 12)):
        dither_patch(buf, C["STREET_DARK"], bx, by, 3, 3, DITHER_50)
    for bx, by in ((10, 3), (3, 11)):
        dither_patch(buf, C["STREET_LIGHT"], bx, by, 2, 2, DITHER_25)
    for x, y in ((4, 4), (5, 5), (6, 6), (12, 9), (13, 9)):
        put(buf, x, y, C["STREET_DARK"])
    for x, y in ((2, 8), (9, 13), (14, 3)):
        put(buf, x, y, C["STREET_LIGHT"])


def paint_building(buf, frame=0):
    fill(buf, C["BUILDING_DARK"])
    brick_h, brick_w = 4, 8
    for row in range(TILE // brick_h):
        y0 = row * brick_h
        offset = 4 if row % 2 else 0
        for k in range(TILE // brick_w + 1):
            x0 = offset + k * brick_w
            for dy in range(brick_h - 1):
                for dx in range(brick_w - 1):
                    put(buf, x0 + dx, y0 + dy, C["BUILDING_BASE"])
            hline(buf, x0, x0 + brick_w - 2, y0, C["BUILDING_LIGHT"])
            hline(buf, x0, x0 + brick_w - 2, y0 + brick_h - 2, C["BUILDING_DARK"])


def paint_wall(buf, frame=0):
    fill(buf, C["STONE_DARK"])
    brick_h, brick_w = 4, 8
    for row in range(TILE // brick_h):
        y0 = row * brick_h
        offset = 4 if row % 2 else 0
        for k in range(TILE // brick_w + 1):
            x0 = offset + k * brick_w
            for dy in range(brick_h - 1):
                for dx in range(brick_w - 1):
                    put(buf, x0 + dx, y0 + dy, C["STONE_BASE"])
            hline(buf, x0, x0 + brick_w - 2, y0, C["STONE_LIGHT"])
            hline(buf, x0, x0 + brick_w - 2, y0 + brick_h - 2, C["STONE_MID"])
            put(buf, x0 + 2, y0 + 1, C["STONE_MID"])
            put(buf, x0 + 5, y0 + 2, C["STONE_LIGHT"])


def paint_floor(buf, frame=0):
    """Parquet : planches horizontales (lames larges, pas de quadrillage)."""
    fill(buf, C["FLOOR_BASE"])
    for row in range(4):
        y0 = (row * 4 + 2) % TILE
        hline(buf, 0, TILE - 1, y0, C["FLOOR_LIGHT"])
        hline(buf, 0, TILE - 1, (y0 + 3) % TILE, C["FLOOR_DARK"])
        cut = (row * 5 + 7) % TILE
        vline(buf, cut, y0, y0 + 2, C["FLOOR_DARK"])
        dither_patch(buf, C["FLOOR_DARK"], (row * 7 + 1) % TILE, y0 + 1, 4, 2, DITHER_25)
        if row % 2 == 0:
            put(buf, (cut + 3) % TILE, y0 + 1, C["FLOOR_LIGHT"])


def paint_office(buf, frame=0):
    """Sol interieur carrele : carreaux 4x4 plats, joints fins."""
    fill(buf, C["OFFICE_DARK"])
    for row in range(4):
        gy = row * 4 + 2
        offset = 2 if row % 2 else 0
        for k in range(4):
            sx = offset + k * 4
            rect(buf, sx, gy, sx + 2, gy + 2, C["OFFICE_BASE"])
            put(buf, sx + 1, gy + 1, C["OFFICE_LIGHT"])
            if (k + row) % 2 == 0:
                dither_patch(buf, C["OFFICE_LIGHT"], sx, gy, 3, 3, DITHER_25)


def paint_alley(buf, frame=0):
    fill(buf, C["ALLEY_DARK"])
    for gy in range(0, TILE, 4):
        for gx in range(0, TILE, 4):
            rect(buf, gx, gy, gx + 2, gy + 2, C["ALLEY_BASE"])
            hline(buf, gx, gx + 2, gy, C["ALLEY_LIGHT"])
            vline(buf, gx, gy, gy + 2, C["ALLEY_LIGHT"])
            if (gx // 4 + gy // 4) % 2 == 0:
                put(buf, gx + 1, gy + 1, C["ALLEY_LIGHT"])


# --------------------------------------------------------------------------
# Specs des terrains (styles autorises par le contrat : blob | solid | foam)
# --------------------------------------------------------------------------
def _spec(style, paint, rim, dither=None, band=None, shallow=None):
    return {
        "style": style,
        "paint": paint,
        "rim": rim,
        "dither": dither,
        "band": band,
        "shallow": shallow,
    }


TERRAIN_SPECS = {
    # nature (blob : bord transparent + dithering)
    "grass": _spec("blob", paint_grass, "GRASS_DARK", "GRASS_LIGHT"),
    "forest": _spec("blob", paint_forest, "FOREST_DARK", "FOREST_LIGHT"),
    "stone": _spec("blob", paint_stone, "STONE_DARK", "STONE_MID"),
    "sand": _spec("blob", paint_sand, "SAND_DARK", "SAND_LIGHT"),
    "coast": _spec("blob", paint_coast, "SAND_DARK", "SAND_HILITE"),
    "plains": _spec("blob", paint_plains, "GRASS_MID", "GRASS_HILITE"),
    "hills": _spec("blob", paint_hills, "HILL_DARK", "HILL_LIGHT"),
    "mountain": _spec("blob", paint_mountain, "MOUNTAIN_DARK", "MOUNTAIN_LIGHT"),
    "desert": _spec("blob", paint_desert, "DESERT_DARK", "DESERT_LIGHT"),
    "snow": _spec("blob", paint_snow, "SNOW_DARK", "SNOW_LIGHT"),
    "swamp": _spec("blob", paint_swamp, "SWAMP_DARK", "SWAMP_LIGHT"),
    # eau (foam : ecume claire sur le bord ouvert)
    "water": _spec("foam", paint_water, "WATER_WHITE", "WATER_FOAM",
                   band="WATER_FOAM", shallow="WATER_LIGHT"),
    "ocean": _spec("foam", paint_ocean, "WATER_FOAM", "WATER_LIGHT",
                   band="WATER_LIGHT", shallow="OCEAN_LIGHT"),
    # construit (solid : tuile pleine + liseré)
    "wall": _spec("solid", paint_wall, "STONE_DARK"),
    "road": _spec("solid", paint_road, "DIRT_DARK"),
    "floor": _spec("solid", paint_floor, "FLOOR_DARK"),
    "city": _spec("solid", paint_city, "CITY_DARK"),
    "street": _spec("solid", paint_street, "STREET_DARK"),
    "building": _spec("solid", paint_building, "BUILDING_DARK"),
    "office": _spec("solid", paint_office, "OFFICE_DARK"),
    "alley": _spec("solid", paint_alley, "ALLEY_DARK"),
}

#: Styles acceptes par le contrat.
STYLES = ("blob", "solid", "foam")


# --------------------------------------------------------------------------
# Rendu d'une tuile d'autotile
# --------------------------------------------------------------------------
def render_texture(terrain_id: str, frame: int = 0):
    """Texture 16x16 opaque du terrain (motif seul, sans traitement d'autotile)."""
    buf = new_buffer()
    TERRAIN_SPECS[terrain_id]["paint"](buf, frame)
    return buf


def render_tile(terrain_id: str, mask: int, frame: int = 0):
    """Retourne une tuile 16x16 (liste de lignes de tuples RGBA)."""
    spec = TERRAIN_SPECS[terrain_id]
    tex = render_texture(terrain_id, frame)
    if spec["style"] == "solid":
        return _render_solid(tex, mask, spec)
    return _render_soft(tex, mask, spec)


def _render_solid(tex, mask, spec):
    out = [row[:] for row in tex]
    rim_color = C[spec["rim"]]
    layers = blob.solid_layers(mask, TILE)
    for y in range(TILE):
        for x in range(TILE):
            layer = layers[y][x]
            if layer == 0:
                out[y][x] = rim_color
            elif layer == 1 and DITHER_50[y % 4][x % 4]:
                out[y][x] = rim_color
    return out


def _render_soft(tex, mask, spec):
    foam = spec["style"] == "foam"
    margin = 1.6 if foam else 2.0
    radius = 3.0
    cov, layers, outside = blob.boundary_geometry(
        mask, margin=margin, radius=radius, concave_radius=2.6, size=TILE
    )
    rim_color = C[spec["rim"]]
    band_color = C[spec["band"]] if spec["band"] else None
    shallow_color = C[spec["shallow"]] if spec["shallow"] else None
    dither_color = C[spec["dither"]]

    out = new_buffer()
    for y in range(TILE):
        for x in range(TILE):
            if cov[y][x]:
                layer = layers[y][x]
                if layer == 0:
                    out[y][x] = rim_color
                elif layer == 1:
                    if band_color is not None:
                        out[y][x] = band_color
                    elif DITHER_50[y % 4][x % 4]:
                        out[y][x] = rim_color
                    else:
                        out[y][x] = tex[y][x]
                elif layer == 2 and shallow_color is not None:
                    out[y][x] = shallow_color if DITHER_50[y % 4][x % 4] else tex[y][x]
                else:
                    out[y][x] = tex[y][x]
            elif outside[y][x] and DITHER_50[y % 4][x % 4]:
                out[y][x] = dither_color
    return out


# --------------------------------------------------------------------------
# Decors (tuiles transparentes posees par-dessus le terrain)
# --------------------------------------------------------------------------
def _decor_tuft(buf, frame=0):
    put(buf, 5, 12, C["GRASS_MID"])
    put(buf, 9, 12, C["GRASS_MID"])
    put(buf, 6, 11, C["GRASS_HILITE"])
    put(buf, 6, 10, C["GRASS_HILITE"])
    put(buf, 7, 11, C["GRASS_HILITE"])
    put(buf, 7, 9, C["GRASS_HILITE"])
    put(buf, 8, 12, C["GRASS_HILITE"])
    put(buf, 5, 11, C["GRASS_MID"])
    put(buf, 8, 11, C["GRASS_MID"])
    put(buf, 6, 12, C["GRASS_DARK"])
    put(buf, 7, 12, C["GRASS_DARK"])
    put(buf, 9, 11, C["GRASS_DARK"])


def _decor_flower(buf, frame=0):
    put(buf, 8, 13, C["GRASS_DARK"])
    put(buf, 8, 12, C["GRASS_DARK"])
    put(buf, 8, 11, C["GRASS_DARK"])
    put(buf, 8, 10, C["GOLD"])
    put(buf, 7, 10, C["PARCHMENT"])
    put(buf, 9, 10, C["PARCHMENT"])
    put(buf, 8, 9, C["PARCHMENT"])
    put(buf, 7, 11, C["PARCHMENT"])
    put(buf, 9, 11, C["PARCHMENT"])
    put(buf, 4, 7, C["PARCHMENT"])
    put(buf, 4, 8, C["GOLD"])
    put(buf, 3, 8, C["PARCHMENT"])
    put(buf, 5, 8, C["PARCHMENT"])
    put(buf, 4, 9, C["GRASS_DARK"])
    put(buf, 12, 12, C["PARCHMENT"])
    put(buf, 12, 11, C["GOLD"])
    put(buf, 12, 13, C["GRASS_DARK"])


def _decor_pebbles(buf, frame=0):
    put(buf, 5, 11, C["STONE_MID"])
    put(buf, 6, 11, C["STONE_LIGHT"])
    put(buf, 5, 12, C["STONE_DARK"])
    put(buf, 6, 12, C["STONE_MID"])
    put(buf, 10, 9, C["STONE_MID"])
    put(buf, 11, 9, C["STONE_LIGHT"])
    put(buf, 10, 10, C["STONE_DARK"])


def _decor_high_grass(buf, frame=0):
    for x in (5, 7, 9, 11):
        top = 8 if x % 2 else 9
        for y in range(top, 13):
            put(buf, x, y, C["GRASS_HILITE"] if y < top + 2 else C["GRASS_MID"])
        put(buf, x, top, C["GRASS_HILITE"])
        put(buf, x + 1, 12, C["GRASS_DARK"])


def _decor_mushrooms(buf, frame=0):
    put(buf, 6, 11, C["PARCHMENT"])
    put(buf, 6, 10, C["ROOF_RED_BASE"])
    put(buf, 5, 10, C["ROOF_RED_BASE"])
    put(buf, 7, 10, C["ROOF_RED_BASE"])
    put(buf, 6, 10, C["ROOF_RED_LIGHT"])
    put(buf, 10, 13, C["PARCHMENT"])
    put(buf, 10, 12, C["ROOF_RED_BASE"])
    put(buf, 9, 12, C["ROOF_RED_BASE"])
    put(buf, 11, 12, C["ROOF_RED_BASE"])


def _decor_bush(buf, frame=0):
    disc(buf, 8, 10, 2, C["FOREST_DARK"])
    disc(buf, 8, 9, 2, C["FOREST_LIGHT"])
    put(buf, 7, 8, C["FOREST_LIGHT"])
    put(buf, 9, 8, C["FOREST_LIGHT"])
    put(buf, 6, 11, C["FOREST_LIGHT"])
    put(buf, 10, 11, C["FOREST_LIGHT"])
    put(buf, 8, 11, C["FOREST_DARK"])


def _decor_fern(buf, frame=0):
    for k in range(4):
        put(buf, 6 + k, 11 - k, C["FOREST_LIGHT"])
        put(buf, 7 + k, 11 - k, C["FOREST_LIGHT"])
        put(buf, 9 - k, 11 - k, C["FOREST_LIGHT"])
        put(buf, 10 - k, 11 - k, C["FOREST_LIGHT"])
    put(buf, 8, 12, C["FOREST_DARK"])
    put(buf, 5, 12, C["FOREST_DARK"])
    put(buf, 11, 12, C["FOREST_DARK"])


DECOR_PAINTERS = {
    "grass": (_decor_tuft, _decor_flower, _decor_pebbles, _decor_high_grass, _decor_mushrooms),
    "forest": (_decor_bush, _decor_fern),
}


def render_decor(terrain_id: str, variant: int):
    painters = DECOR_PAINTERS[terrain_id]
    buf = new_buffer()
    painters[variant % len(painters)](buf)
    return buf


def tile_to_bytes(tile):
    raw = bytearray()
    for row in tile:
        for pixel in row:
            raw.extend(pixel)
    return bytes(raw)
