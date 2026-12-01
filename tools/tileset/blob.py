"""Geometrie de l'autotile "blob" 47 variantes (contrat docs/CARTE_2D_CONTRAT_ATLAS.md, section 2.2).

Le masque de voisinage est un entier 8 bits :

    bit 0 : N   bit 1 : NE  bit 2 : E   bit 3 : SE
    bit 4 : S   bit 5 : SW  bit 6 : W   bit 7 : NW

Un bit vaut 1 si le voisin est du meme terrain (ou hors carte : les bords de
carte comptent comme "meme terrain").

47 variantes (et pas 256) : une diagonale ne change la forme que si ses DEUX
voisins cardinaux sont eux aussi du meme terrain ; sinon c'est le bord cardinal
qui definit la transition. On "reduit" donc le masque en effacant les diagonales
sans support, ce qui laisse exactement 47 configurations canoniques.

Ordre des variantes (deterministe, documente pour le moteur) :
les 47 masques canoniques tries par valeur croissante -> colonne 0..46.
`maskToVariant` du manifeste est calcule ici, le moteur ne devine rien.
"""

from __future__ import annotations

# --- Bits du masque -------------------------------------------------------
N, NE, E, SE, S, SW, W, NW = range(8)
NEIGHBOURS_8 = ((-1, -1), (0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0))

# (bit diagonale, bit cardinal a, bit cardinal b)
_DIAGONAL_SUPPORT = ((NE, N, E), (SE, E, S), (SW, S, W), (NW, W, N))


def reduce_mask(mask: int) -> int:
    """Efface les diagonales qui n'ont pas leurs deux cardinaux de support."""
    m = mask & 0xFF
    for diag, a, b in _DIAGONAL_SUPPORT:
        if not (m & (1 << a)) or not (m & (1 << b)):
            m &= ~(1 << diag)
    return m


CANONICAL_MASKS = tuple(m for m in range(256) if reduce_mask(m) == m)
CANONICAL_INDEX = {m: i for i, m in enumerate(CANONICAL_MASKS)}

assert len(CANONICAL_MASKS) == 47, "le blob doit comporter exactement 47 variantes"

#: Tableau du manifeste : masque 0..255 -> colonne 0..46.
MASK_TO_VARIANT = tuple(CANONICAL_INDEX[reduce_mask(m)] for m in range(256))


def mask_to_variant(mask: int) -> int:
    return MASK_TO_VARIANT[mask & 0xFF]


def variant_mask(variant: int) -> int:
    """Masque canonique porte par la colonne d'atlas `variant`."""
    return CANONICAL_MASKS[variant]


# --- Symetries (utilisees par les verifications automatiques) --------------
def rotate_cw(mask: int) -> int:
    return ((mask << 2) | (mask >> 6)) & 0xFF


def rotate_ccw(mask: int) -> int:
    return ((mask >> 2) | (mask << 6)) & 0xFF


def rotate_180(mask: int) -> int:
    return rotate_cw(rotate_cw(mask))


def mirror_x(mask: int) -> int:
    """Miroir horizontal (E <-> W) : bit i -> bit (-i mod 8)."""
    out = 0
    for i in range(8):
        if mask & (1 << i):
            out |= 1 << ((8 - i) % 8)
    return out


def mirror_y(mask: int) -> int:
    """Miroir vertical (N <-> S) : bit i -> bit (4 - i mod 8)."""
    out = 0
    for i in range(8):
        if mask & (1 << i):
            out |= 1 << ((4 - i) % 8)
    return out


#: Les 8 elements du groupe diedral D4, nommes pour les messages d'erreur.
SYMMETRIES = (
    ("identite", lambda m: m),
    ("rot90", rotate_cw),
    ("rot180", rotate_180),
    ("rot270", rotate_ccw),
    ("miroir_x", mirror_x),
    ("miroir_y", mirror_y),
    ("transpose", lambda m: mirror_x(rotate_cw(m))),
    ("antitranspose", lambda m: mirror_x(rotate_ccw(m))),
)


# --- Geometrie d'une tuile ------------------------------------------------
def open_sides(mask: int) -> dict:
    """Cotes ouverts (voisin != meme terrain), pour le masque reduit."""
    m = reduce_mask(mask)
    return {
        "N": not (m & (1 << N)),
        "E": not (m & (1 << E)),
        "S": not (m & (1 << S)),
        "W": not (m & (1 << W)),
    }


def coverage(mask: int, margin: float = 2.0, radius: float = 3.0,
             concave_radius: float = 2.6, size: int = 16) -> list:
    """Grille booleenne : pixel appartient-il au terrain (interieur) ?

    - cote cardinal ouvert : retrait de `margin` px (bord arrondi) ;
    - coin convexe (2 cotes adjacents ouverts) : arrondi de rayon `radius` ;
    - coin concave (2 cardinaux du meme terrain mais diagonale differente) :
      encoche en quart de disque de rayon `concave_radius`.
    """
    m = reduce_mask(mask)
    open_n = not (m & (1 << N))
    open_e = not (m & (1 << E))
    open_s = not (m & (1 << S))
    open_w = not (m & (1 << W))
    same_ne = bool(m & (1 << N)) and bool(m & (1 << E)) and not (m & (1 << NE))
    same_se = bool(m & (1 << E)) and bool(m & (1 << S)) and not (m & (1 << SE))
    same_sw = bool(m & (1 << S)) and bool(m & (1 << W)) and not (m & (1 << SW))
    same_nw = bool(m & (1 << W)) and bool(m & (1 << N)) and not (m & (1 << NW))

    grid = [[True] * size for _ in range(size)]
    r2 = radius * radius
    c2 = concave_radius * concave_radius
    for y in range(size):
        py = y + 0.5
        for x in range(size):
            px = x + 0.5
            if open_n and py < margin:
                grid[y][x] = False
                continue
            if open_s and (size - py) < margin:
                grid[y][x] = False
                continue
            if open_w and px < margin:
                grid[y][x] = False
                continue
            if open_e and (size - px) < margin:
                grid[y][x] = False
                continue
            # coins convexes arrondis (deux cotes cardinaux ouverts)
            if open_n and open_w:
                u = px - margin
                v = py - margin
                if u < radius and v < radius and (u - radius) ** 2 + (v - radius) ** 2 > r2:
                    grid[y][x] = False
                    continue
            if open_n and open_e:
                u = (size - px) - margin
                v = py - margin
                if u < radius and v < radius and (u - radius) ** 2 + (v - radius) ** 2 > r2:
                    grid[y][x] = False
                    continue
            if open_s and open_e:
                u = (size - px) - margin
                v = (size - py) - margin
                if u < radius and v < radius and (u - radius) ** 2 + (v - radius) ** 2 > r2:
                    grid[y][x] = False
                    continue
            if open_s and open_w:
                u = px - margin
                v = (size - py) - margin
                if u < radius and v < radius and (u - radius) ** 2 + (v - radius) ** 2 > r2:
                    grid[y][x] = False
                    continue
            # encoches concaves
            if same_ne:
                dx = size - px
                if dx * dx + py * py <= c2:
                    grid[y][x] = False
                    continue
            if same_se:
                dx = size - px
                dy = size - py
                if dx * dx + dy * dy <= c2:
                    grid[y][x] = False
                    continue
            if same_sw:
                dy = size - py
                if px * px + dy * dy <= c2:
                    grid[y][x] = False
                    continue
            if same_nw:
                if px * px + py * py <= c2:
                    grid[y][x] = False
                    continue
    return grid


def _layers_from_seed(seed: list, valid: list, size: int = 16) -> list:
    """Distance en pas (8-voisinage) depuis `seed` ; -1 hors de `valid`.

    La couche est affectee des la mise en file (sinon les cellules de frontiere
    seraient dupliquees par chaque voisin et la file exploserait).
    """
    layer = [[-1] * size for _ in range(size)]
    current = [(x, y) for y in range(size) for x in range(size)
               if seed[y][x] and valid[y][x]]
    for x, y in current:
        layer[y][x] = 0
    depth = 0
    while current:
        nxt = []
        for x, y in current:
            for dx, dy in NEIGHBOURS_8:
                nx, ny = x + dx, y + dy
                if 0 <= nx < size and 0 <= ny < size:
                    if valid[ny][nx] and layer[ny][nx] == -1:
                        layer[ny][nx] = depth + 1
                        nxt.append((nx, ny))
        current = nxt
        depth += 1
    return layer


def boundary_geometry(mask: int, margin: float, radius: float,
                      concave_radius: float = 2.6, size: int = 16):
    """Retourne (coverage, couches 0..n, anneau exterieur)."""
    cov = coverage(mask, margin=margin, radius=radius,
                   concave_radius=concave_radius, size=size)
    seed = [[False] * size for _ in range(size)]
    for y in range(size):
        for x in range(size):
            if not cov[y][x]:
                continue
            for dx, dy in NEIGHBOURS_8:
                nx, ny = x + dx, y + dy
                # Hors tuile : la couverture du masque fait deja foi (un cote
                # ouvert est deja exclu de `cov`), donc on ignore l'exterieur.
                if 0 <= nx < size and 0 <= ny < size and not cov[ny][nx]:
                    seed[y][x] = True
                    break
    layer = _layers_from_seed(seed, cov, size)
    outside = [[False] * size for _ in range(size)]
    for y in range(size):
        for x in range(size):
            if cov[y][x]:
                continue
            for dx, dy in NEIGHBOURS_8:
                nx, ny = x + dx, y + dy
                if 0 <= nx < size and 0 <= ny < size and cov[ny][nx]:
                    outside[y][x] = True
                    break
    return cov, layer, outside


def solid_rim_mask(mask: int, size: int = 16) -> list:
    """Bord 1 px dessine a l'interieur des cotes ouverts (style solid)."""
    m = reduce_mask(mask)
    open_n = not (m & (1 << N))
    open_e = not (m & (1 << E))
    open_s = not (m & (1 << S))
    open_w = not (m & (1 << W))
    rim = [[False] * size for _ in range(size)]
    for y in range(size):
        for x in range(size):
            rim[y][x] = (
                (y == 0 and open_n)
                or (y == size - 1 and open_s)
                or (x == 0 and open_w)
                or (x == size - 1 and open_e)
            )
    return rim


def solid_layers(mask: int, size: int = 16) -> list:
    rim = solid_rim_mask(mask, size)
    valid = [[True] * size for _ in range(size)]
    return _layers_from_seed(rim, valid, size)
