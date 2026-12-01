extends RefCounted

## Budget d'ombres par distance de la couche `MapMeshes3D` (preset cinÃ©ma).
##
## Extrait de `map_meshes_3d.gd` (V2, round 8) : sur une carte dense,
## `cast_shadow` sur tous les GLB double la passe de gÃ©omÃ©trie (ombres +
## couleur). Seuls les objets **proches du point visÃ©** projettent donc une
## ombre : `shadowDistance` cases (dÃ©faut 70). La bascule se fait sur les nÅ“uds
## vivants (aucune reconstruction) quand la camÃ©ra bouge, avec hystÃ©rÃ©sis pour
## Ã©viter tout clignotement. En `classique`, aucun objet ne projette et ce
## budget est inactif.
##
## La couche `MapMeshes3D` possÃ¨de cette instance et l'utilise pour ses API
## publiques (`update_shadow_budget`, `set_shadow_budget_cells`, getters).

const SHADOW_BUDGET_HYSTERESIS := 1.15

var _host = null
## Budget d'ombres en cases (`shadowDistance`, -1 = illimitÃ©) : seuls les objets
## proches du point visÃ© projettent une ombre.
var _shadow_budget_cells: float = -1.0
## Dernier point visÃ© (monde, xz) connu pour le budget d'ombres.
var _shadow_budget_focus: Vector2 = Vector2.INF
## id â†’ nÅ“uds `GeometryInstance3D` qui projettent une ombre (mesh + aucun
## contour), pour allumer/Ã©teindre le cast sans reconstruire les objets.
var _shadow_casters: Dictionary = {}
## Nombre d'objets projetant actuellement une ombre (tests/perf).
var _active_shadow_casters: int = 0


func setup(host) -> void:
	_host = host


## RÃ©initialise pour un `configure()` complet (budget lu dans le style).
func configure_from_style(style_cfg: Dictionary) -> void:
	# -1 (ou absent) = illimitÃ©, sinon distance en cases.
	_shadow_budget_cells = float(style_cfg.get("shadowDistance", -1.0))
	_shadow_budget_focus = Vector2.INF
	_active_shadow_casters = 0


func clear() -> void:
	_shadow_casters.clear()


## MÃ©morise les nÅ“uds capables de projeter une ombre pour un objet.
func register_casters(mesh_id: String, casters: Array) -> void:
	if not casters.is_empty():
		_shadow_casters[mesh_id] = casters


func erase(mesh_id: String) -> void:
	_shadow_casters.erase(mesh_id)


## Synchronise le compteur aprÃ¨s un rebuild (`configure`/`sync`).
func refresh_active_count() -> void:
	_active_shadow_casters = _shadow_casters.size()


## Allume/Ã©teint les ombres des objets selon la distance au point visÃ© (monde,
## xz). `budget_cells` vient du preset (`shadowDistance`) ; -1 = illimitÃ©.
## Renvoie le nombre d'objets projetant une ombre.
func update_shadow_budget(focus_world: Vector2) -> int:
	if not _host._materials.cinema_quality() or _shadow_budget_cells < 0.0:
		return _active_shadow_casters
	if not focus_world.is_finite():
		return _active_shadow_casters
	if _shadow_budget_focus.is_finite() and focus_world.distance_to(_shadow_budget_focus) < 0.01:
		return _active_shadow_casters
	_shadow_budget_focus = focus_world
	var budget_world: float = _shadow_budget_cells * float(_host._cell_size)
	var hysteresis: float = budget_world * SHADOW_BUDGET_HYSTERESIS
	var enabled := 0
	for id_variant in _shadow_casters.keys():
		var id := str(id_variant)
		var root: Node3D = _host._nodes.get(id) as Node3D
		var casters: Array = _shadow_casters[id]
		if root == null or not is_instance_valid(root) or casters.is_empty():
			_shadow_casters.erase(id)
			continue
		var distance := Vector2(root.position.x - focus_world.x,
			root.position.z - focus_world.y).length()
		var currently_on := (casters[0] as GeometryInstance3D).cast_shadow \
			== GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		var want_on := currently_on
		if currently_on and distance > hysteresis:
			want_on = false
		elif not currently_on and distance <= budget_world:
			want_on = true
		if want_on != currently_on:
			for caster in casters:
				(caster as GeometryInstance3D).cast_shadow = \
					GeometryInstance3D.SHADOW_CASTING_SETTING_ON if want_on \
					else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if want_on:
			enabled += 1
	_active_shadow_casters = enabled
	return enabled


## Force le budget d'ombres (cases ; -1 = illimitÃ©) sans reconstruire la carte.
## UtilisÃ© par les tests, les captures et la mesure de perf (A/B budget serrÃ©).
func set_shadow_budget_cells(cells: float) -> void:
	var previous := _shadow_budget_focus
	_shadow_budget_cells = cells
	_shadow_budget_focus = Vector2.INF
	if _shadow_budget_cells < 0.0:
		for id_variant in _shadow_casters.keys():
			for caster in _shadow_casters[id_variant]:
				(caster as GeometryInstance3D).cast_shadow = \
					GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_active_shadow_casters = _shadow_casters.size()
		_shadow_budget_focus = previous
		return
	# Budget serrÃ© : rÃ©applique autour du dernier point visÃ© connu (sinon on
	# laisse tous les objets allumÃ©s jusqu'au premier mouvement camÃ©ra).
	if previous.is_finite():
		update_shadow_budget(previous)
	else:
		_shadow_budget_focus = previous


## Budget d'ombres courant en cases (-1 = illimitÃ©).
func get_shadow_budget_cells() -> float:
	return _shadow_budget_cells


## Nombre d'objets projetant actuellement une ombre (budget appliquÃ©).
func get_active_shadow_casters() -> int:
	return _active_shadow_casters


## Nombre d'objets capables de projeter une ombre (preset cinÃ©ma).
func get_shadow_caster_count() -> int:
	return _shadow_casters.size()


## Collecte les `GeometryInstance3D` d'un objet qui projettent une ombre (le
## mesh principal, jamais la coque `*_outline` ni l'ombre de contact peinte).
static func collect_shadow_casters(node: Node, out: Array) -> void:
	if node is GeometryInstance3D and not node.has_meta("contact_shadow"):
		if (node as GeometryInstance3D).cast_shadow \
				== GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
			out.append(node)
	for child in node.get_children():
		collect_shadow_casters(child, out)
