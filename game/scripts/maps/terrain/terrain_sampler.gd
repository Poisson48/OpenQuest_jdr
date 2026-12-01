extends RefCounted
class_name TerrainSampler

## **Convention UNIQUE d'échantillonnage du heightfield** de terrain — module pur
## (aucune dépendance `Node`, `Control` ni autoload), testable en headless.
##
## Le projet avait quatre copies de ces formules (moteur, couche sol, couche
## objets 3D, champs de creusement). Elles sont désormais centralisées ici et les
## appelants délèguent : une seule vérité, donc plus de dérive possible entre le
## rendu du sol et la pose des objets.
##
## Deux conventions coexistent et NE DOIVENT PAS être confondues :
##
## 1. **Hauteur de CASE** (`cell_height`) : valeur brute du heightfield.
## 2. **Hauteur d'un SOMMET de grille** (`vertex_height`) : moyenne des cases
##    adjacentes. C'est la hauteur du maillage de terrain rendu (un sommet par
##    nœud), donc celle qui fait « poser » les chemins et clôtures sur les pentes.
## 3. **Bilinéaire entre CENTRES de cases** (`cell_bilinear` / `sample_centered`) :
##    convention historique de **pose des objets** (entier = centre de case).
## 4. **Bilinéaire sur les SOMMETS** (`vertex_bilinear`) : surface rendue
##    interpolée entre sommets (chemins, clôtures, rochers posés sur pente).
##
## Les formules sont reprises TELLES QUELLES des implementations historiques
## (parité vérifiée par hash sur cartes de référence, cf. phase 4f) : aucun
## arrondi, aucun clamp supplémentaire.

## Hauteur d'une **case** du heightfield (0 hors carte, hors données).
static func cell_height(heights: Array, w: int, h: int, cx: int, cy: int) -> float:
	if w <= 0 or h <= 0:
		return 0.0
	if cx < 0 or cy < 0 or cx >= w or cy >= h:
		return 0.0
	var idx := cy * w + cx
	if idx < 0 or idx >= heights.size():
		return 0.0
	return float(heights[idx])

## Hauteur d'un **sommet** de la grille : moyenne des cases adjacentes (jusqu'à
## 4) ; les cases hors carte sont ignorées, d'où une interpolation aux bords.
## Même formule que `MapGround3D._vertex_height` et
## `TerrainCarveField.vertex_height` (hash identiques avant mutualisation).
static func vertex_height(heights: Array, w: int, h: int, i: int, j: int) -> float:
	var total := 0.0
	var samples := 0
	for oy in range(-1, 1):
		var cy := j + oy
		if cy < 0 or cy >= h:
			continue
		for ox in range(-1, 1):
			var cx := i + ox
			if cx < 0 or cx >= w:
				continue
			total += cell_height(heights, w, h, cx, cy)
			samples += 1
	return total / float(maxi(1, samples))

## Interpolation **bilinéaire entre centres de cases**, SANS garde de domaine :
## hors carte, les coordonnées sont bornées puis les valeurs restent constantes
## (comportement historique de `TerrainCarveField.cell_bilinear`).
static func cell_bilinear(heights: Array, w: int, h: int, gx: float, gy: float) -> float:
	if w <= 0 or h <= 0 or heights.is_empty():
		return 0.0
	var x0 := floori(gx)
	var y0 := floori(gy)
	var x1 := mini(x0 + 1, w - 1)
	var y1 := mini(y0 + 1, h - 1)
	x0 = clampi(x0, 0, w - 1)
	y0 = clampi(y0, 0, h - 1)
	var fx := clampf(gx - float(x0), 0.0, 1.0)
	var fy := clampf(gy - float(y0), 0.0, 1.0)
	var h00 := cell_height(heights, w, h, x0, y0)
	var h10 := cell_height(heights, w, h, x1, y0)
	var h01 := cell_height(heights, w, h, x0, y1)
	var h11 := cell_height(heights, w, h, x1, y1)
	return lerpf(lerpf(h00, h10, fx), lerpf(h01, h11, fx), fy)

## Convention de **pose des objets** : bilinéaire centré case, avec la garde de
## domaine historique des calques (au-delà de ±0,5 case hors carte → 0).
## Reproduit à l'identique `MapMeshes3D`/`MapProps3D`/`MapToken3D`
## `._terrain_height_at` et `ComplexMapEngine3D.terrain_height_at`.
static func sample_centered(heights: Array, w: int, h: int, gx: float, gy: float) -> float:
	if w <= 0 or h <= 0 or heights.is_empty():
		return 0.0
	if gx < -0.5 or gy < -0.5 or gx > float(w) - 0.5 or gy > float(h) - 0.5:
		return 0.0
	return cell_bilinear(heights, w, h, gx, gy)

## Interpolation **bilinéaire sur les sommets** (hauteur de la surface rendue) :
## `gx/gy` en coordonnées grille fractionnaires. Même formule que
## `MapGround3D._vertex_height_at` et `MapMeshes3D._terrain_surface_height_at`.
static func vertex_bilinear(heights: Array, w: int, h: int, gx: float, gy: float) -> float:
	var x0 := floori(gx)
	var y0 := floori(gy)
	var fx := gx - float(x0)
	var fy := gy - float(y0)
	var h00 := vertex_height(heights, w, h, x0, y0)
	var h10 := vertex_height(heights, w, h, x0 + 1, y0)
	var h01 := vertex_height(heights, w, h, x0, y0 + 1)
	var h11 := vertex_height(heights, w, h, x0 + 1, y0 + 1)
	return lerpf(lerpf(h00, h10, fx), lerpf(h01, h11, fx), fy)

## Normale du terrain depuis le heightfield, par différences finies centrées
## (`step` en cases). Convention historique de `MapMeshes3D._terrain_normal_at` /
## `ComplexMapEngine3D.terrain_normal_at` (retour `Vector3.UP` si plat).
static func normal_at(heights: Array, w: int, h: int, gx: float, gy: float,
		step: float = 0.5, epsilon: float = 0.001) -> Vector3:
	var dhdx := (sample_centered(heights, w, h, gx + step, gy) \
		- sample_centered(heights, w, h, gx - step, gy)) / (2.0 * step)
	var dhdz := (sample_centered(heights, w, h, gx, gy + step) \
		- sample_centered(heights, w, h, gx, gy - step)) / (2.0 * step)
	if absf(dhdx) < epsilon and absf(dhdz) < epsilon:
		return Vector3.UP
	return Vector3(-dhdx, 1.0, -dhdz).normalized()
