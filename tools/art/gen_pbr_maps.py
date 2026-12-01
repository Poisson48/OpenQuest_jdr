#!/usr/bin/env python3
"""Génère les cartes PBR (normale + rugosité) dérivées des atlas d'albédo.

P1.12 du bilan 3D/UI-UX : les assets du kit n'embarquent ni normal map ni
roughness map (atlas UV + vertex AO, rugosité uniforme). Ce générateur dérive,
pour chaque atlas `*_atlas.jpg` et albédo autonome `*_0.png` :

  - ``<base>_normal.png``    : normale Sobel depuis la luminance — donne au
    relief peint (pierre, bois, chaume) une vraie réponse à la lumière.
  - ``<base>_roughness.png`` : rugosité dérivée du détail local (contraste
    fin ↘ rugosité), bornée au plancher « mat » du kit.

Déterministe, sans dépendance hors Pillow/numpy. Idempotent : les sidecars
existants ne sont régénérés qu'avec ``--force``. Chargés côté moteur par
``game/scripts/maps/map_layers/meshes/materials_quality.gd`` (``_apply_pbr_sidecars``).

Usage :
    python tools/art/gen_pbr_maps.py [--root game/assets/objects3d] [--force]
"""

import argparse
import sys
from pathlib import Path

import numpy as np
from PIL import Image

# Amplitude du relief dérivé (contraste de la normale).
NORMAL_STRENGTH = 2.4
# Plancher « mat » du kit : la rugosité dérivée reste dans [plancher ; 1.0].
ROUGH_MIN, ROUGH_MAX = 0.58, 1.0
# Rayon du flou grossier utilisé pour mesurer le détail local.
BLUR_RADIUS = 4


def luminance(img: Image.Image) -> np.ndarray:
    rgb = np.asarray(img.convert("RGB"), dtype=np.float32) / 255.0
    return 0.2126 * rgb[..., 0] + 0.7152 * rgb[..., 1] + 0.0722 * rgb[..., 2]


def box_blur(arr: np.ndarray, radius: int) -> np.ndarray:
    """Moyenne locale par image intégrale (O(n), sans scipy)."""
    pad = radius + 1
    padded = np.pad(arr, pad, mode="edge")
    integral = padded.cumsum(axis=0).cumsum(axis=1)
    integral = np.pad(integral, ((1, 0), (1, 0)))
    h, w = arr.shape
    s = 2 * radius + 1
    y0, x0 = pad - radius, pad - radius
    a = integral[y0 : y0 + h, x0 : x0 + w]
    b = integral[y0 + s : y0 + s + h, x0 : x0 + w]
    c = integral[y0 : y0 + h, x0 + s : x0 + s + w]
    d = integral[y0 + s : y0 + s + h, x0 + s : x0 + s + w]
    return (d - b - c + a) / float(s * s)


def normal_map(lum: np.ndarray, strength: float) -> np.ndarray:
    """Normale Sobel depuis la luminance (relief de surface dérivé)."""
    gx = np.zeros_like(lum)
    gy = np.zeros_like(lum)
    gx[:, 1:-1] = (lum[:, 2:] - lum[:, :-2]) * 0.5
    gy[1:-1, :] = (lum[2:, :] - lum[:-2, :]) * 0.5
    nx = -gx * strength
    ny = gy * strength
    nz = np.ones_like(lum)
    norm = np.sqrt(nx * nx + ny * ny + nz * nz)
    out = np.stack([nx / norm, ny / norm, nz / norm], axis=-1)
    return ((out * 0.5 + 0.5) * 255.0).clip(0, 255).astype(np.uint8)


def roughness_map(lum: np.ndarray) -> np.ndarray:
    """Rugosité dérivée du détail local : les zones à fort micro-contraste
    (gravures, joints, fibres) accrochent la lumière (rugosité plus basse)."""
    detail = np.abs(lum - box_blur(lum, BLUR_RADIUS))
    detail = detail / max(float(detail.max()), 1e-5)
    rough = ROUGH_MAX - (ROUGH_MAX - ROUGH_MIN) * np.sqrt(detail)
    return (rough * 255.0).clip(0, 255).astype(np.uint8)


def process(path: Path, force: bool) -> bool:
    base = path.with_name(path.stem)
    normal_path = base.with_name(base.name + "_normal.jpg")
    rough_path = base.with_name(base.name + "_roughness.jpg")
    if not force and normal_path.exists() and rough_path.exists():
        return False
    img = Image.open(path)
    # Demi-résolution : les sidecars sont des micro-reliefs à basse fréquence,
    # et la VRAM reste raisonnable (80 assets × 2 cartes).
    half = (max(1, img.width // 2), max(1, img.height // 2))
    lum = luminance(img.resize(half, Image.LANCZOS))
    Image.fromarray(normal_map(lum, NORMAL_STRENGTH), mode="RGB").save(
        normal_path, quality=92)
    Image.fromarray(roughness_map(lum), mode="L").save(
        rough_path, quality=88)
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", default="game/assets/objects3d")
    parser.add_argument("--force", action="store_true")
    args = parser.parse_args()

    root = Path(args.root)
    sources = sorted(root.rglob("*_atlas.jpg")) + sorted(root.rglob("*_0.png"))
    # Les `_0.png` déjà dérivés (`*_0_normal.png`) ne sont pas des sources.
    sources = [p for p in sources if not p.stem.endswith(("_normal", "_roughness"))]
    if not sources:
        print(f"[gen_pbr] aucune source sous {root}", file=sys.stderr)
        return 1

    written = 0
    for src in sources:
        if process(src, args.force):
            written += 1
    print(f"[gen_pbr] {written} atlas traités / {len(sources)} sources — "
          f"normal+roughness écrits à côté des albédos")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
