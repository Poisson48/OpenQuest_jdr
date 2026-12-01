extends SceneTree

## Cartes PBR dérivées (P1.12 du bilan 3D/UI-UX) : sidecars
## `<atlas>_normal.jpg` / `<atlas>_roughness.jpg` générés par
## `tools/art/gen_pbr_maps.py`, câblés par `materials_quality.lit_material`.
##
## Vérifie : présence/chargement des sidecars, application sur le matériau,
## non-régression (sans sidecar = inchangé, normales/rugosités existantes
## jamais écrasées).

const MaterialsQuality := preload("res://scripts/maps/map_layers/meshes/materials_quality.gd")

const ATLAS := "res://assets/objects3d/buildings/mur_mur_atlas.jpg"
const NO_SIDECAR := "res://assets/terrain/grass.png"

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame

	# --- 1) Sidecars présents et chargeables ------------------------------
	_assert("normal_sidecar_exists", ResourceLoader.exists(ATLAS.get_basename() + "_normal.jpg"))
	_assert("rough_sidecar_exists", ResourceLoader.exists(ATLAS.get_basename() + "_roughness.jpg"))
	var normal_tex: Texture2D = load(ATLAS.get_basename() + "_normal.jpg")
	var rough_tex: Texture2D = load(ATLAS.get_basename() + "_roughness.jpg")
	_assert("normal_loadable", normal_tex != null)
	_assert("rough_loadable", rough_tex != null)

	var mq = MaterialsQuality.new()
	mq.apply_settings({})

	# --- 2) Application sur un matériau sans PBR --------------------------
	var source := StandardMaterial3D.new()
	source.albedo_texture = load(ATLAS)
	source.roughness = 0.92
	var lit: StandardMaterial3D = mq.lit_material(source, Color(1, 1, 1, 1), 0.0)
	_assert("lit_normal_enabled", lit.normal_enabled)
	_assert("lit_normal_texture", lit.normal_texture != null)
	_assert("lit_roughness_texture", lit.roughness_texture != null)
	_assert("lit_roughness_full_scale", is_equal_approx(lit.roughness, 1.0))

	# --- 3) Sans sidecar : strictement inchangé --------------------------
	var plain := StandardMaterial3D.new()
	plain.albedo_texture = load(NO_SIDECAR)
	plain.roughness = 0.92
	var lit_plain: StandardMaterial3D = mq.lit_material(plain, Color(1, 1, 1, 1), 0.0)
	_assert("no_sidecar_no_normal", not lit_plain.normal_enabled)
	_assert("no_sidecar_no_rough_tex", lit_plain.roughness_texture == null)

	# --- 4) Les PBR existants ne sont jamais écrasés ---------------------
	var already := StandardMaterial3D.new()
	already.albedo_texture = load(ATLAS)
	already.normal_enabled = true
	already.normal_texture = rough_tex # texture témoin distincte
	already.roughness_texture = normal_tex
	var lit_already: StandardMaterial3D = mq.lit_material(already, Color(1, 1, 1, 1), 0.0)
	_assert("existing_normal_kept", lit_already.normal_texture == rough_tex)
	_assert("existing_rough_kept", lit_already.roughness_texture == normal_tex)

	print("pbr_sidecar_test:FAIL" if _failed else "pbr_sidecar_test:PASS")
	quit(1 if _failed else 0)

func _assert(name: String, cond: bool) -> void:
	if not cond:
		_failed = true
		print("pbr_sidecar_test:FAIL at ", name)
