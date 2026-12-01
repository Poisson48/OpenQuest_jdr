extends RefCounted

## Sous-objets procÃ©duraux de la couche `MapMeshes3D`.
##
## Extrait de `map_meshes_3d.gd` (V2, round 8) : visuels procÃ©duraux gÃ©nÃ©rÃ©s par
## les scripts `MapConstruction/*` (rocher, mur de roche, toit poly, campement,
## tente, clÃ´ture, dallage, zone de fleurs, chemin, mur, toit en shader, pont),
## conformation des sommets sur le relief (chemins/clÃ´tures qui suivent la
## pente), rebake aprÃ¨s Ã©dition du relief, et scintillement des feux de camp.
##
## La couche `MapMeshes3D` possÃ¨de cette instance ; elle rÃ©fÃ©rence l'ancrage
## terrain (`_host._grounding`) et chemins/ponts (`_host._paths_bridges`).

const ProceduralWallMeshScript := preload("res://scripts/maps/construction/procedural_wall_mesh.gd")
const ProceduralRockWallMeshScript := preload("res://scripts/maps/construction/procedural_rock_wall_mesh.gd")
const ProceduralFlowerZoneScript := preload("res://scripts/maps/construction/procedural_flower_zone.gd")
const ProceduralWallShader := preload("res://shaders/procedural_wall.gdshader")
const ProceduralRoofMeshScript := preload("res://scripts/maps/construction/procedural_roof_mesh.gd")
const ProceduralRoofShader := preload("res://shaders/procedural_roof.gdshader")
const ProceduralFloorMeshScript := preload("res://scripts/maps/construction/procedural_floor_mesh.gd")
const ProceduralFenceMeshScript := preload("res://scripts/maps/construction/procedural_fence_mesh.gd")
const ProceduralPathMeshScript := preload("res://scripts/maps/construction/procedural_path_mesh.gd")
const ProceduralTentMeshScript := preload("res://scripts/maps/construction/procedural_tent_mesh.gd")
const ProceduralCampfireMeshScript := preload("res://scripts/maps/construction/procedural_campfire_mesh.gd")
const ProceduralPolyRoofScript := preload("res://scripts/maps/construction/procedural_poly_roof.gd")
const ProceduralRockMeshScript := preload("res://scripts/maps/construction/procedural_rock_mesh.gd")
const PathRibbonShader := preload("res://shaders/path_ribbon.gdshader")
const PathsBridgesScript := preload("res://scripts/maps/map_layers/meshes/paths_bridges.gd")

var _host = null
## LumiÃ¨res de feu de camp Ã  faire scintiller.
var _fire_lights: Array = []
var _fire_time: float = 0.0


func setup(host) -> void:
	_host = host


func clear() -> void:
	_fire_lights.clear()


## Purge les lumiÃ¨res de feu dont le nÅ“ud a Ã©tÃ© libÃ©rÃ© (sync/rebuild ciblÃ©s).
func purge_fire_lights() -> void:
	_fire_lights = _fire_lights.filter(func(light): return light != null and is_instance_valid(light))


## Fait scintiller les feux de camp (appelÃ© par `_process` de la couche).
func tick_fire(delta: float) -> void:
	if _fire_lights.is_empty():
		return
	_fire_time += delta
	for i in range(_fire_lights.size()):
		var light = _fire_lights[i]
		if light == null or not is_instance_valid(light):
			continue
		light.light_energy = 1.35 + 0.22 * sin(_fire_time * 8.0 + float(i) * 1.7)


func build_procedural_visual(mesh: Dictionary) -> Node3D:
	var mesh_instance := MeshInstance3D.new()
	var asset := str(mesh.get("asset", ""))
	var material := StandardMaterial3D.new()
	if asset == "procedural://rock":
		mesh_instance.name = "ProceduralRock"
		mesh_instance.mesh = ProceduralRockMeshScript.build(
			int(mesh.get("seed", 1)), int(mesh.get("detail", 14))
		)
		material.albedo_color = Color("#7d7668")
		material.roughness = 0.98
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	elif asset == "procedural://rock_wall":
		mesh_instance.name = "ProceduralRockWall"
		mesh_instance.mesh = ProceduralRockWallMeshScript.build_from_element(mesh)
		material.vertex_color_use_as_albedo = true
		material.albedo_color = Color.WHITE
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.roughness = 1.0
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh_instance.material_override = material
		conform_procedural_mesh(mesh_instance, mesh)
		return mesh_instance
	elif asset == "procedural://poly_roof":
		mesh_instance.name = "ProceduralPolyRoof"
		mesh_instance.mesh = ProceduralPolyRoofScript.build_from_element(mesh)
		material.vertex_color_use_as_albedo = true
		material.albedo_color = Color.WHITE
		material.roughness = 0.85
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	elif asset == "procedural://campfire":
		mesh_instance.name = "ProceduralCampfire"
		mesh_instance.mesh = ProceduralCampfireMeshScript.build_from_element(mesh)
		material.vertex_color_use_as_albedo = true
		material.albedo_color = Color.WHITE
		material.roughness = 0.9
		material.emission_enabled = true
		material.emission = Color("#e07a2f")
		material.emission_energy_multiplier = 0.6
		var fire_light := OmniLight3D.new()
		fire_light.position = Vector3(0.0, 0.55, 0.0)
		fire_light.light_color = Color("#ff9a4a")
		fire_light.light_energy = 1.5
		fire_light.omni_range = 3.2
		fire_light.shadow_enabled = false
		mesh_instance.add_child(fire_light)
		_fire_lights.append(fire_light)
	elif asset == "procedural://tent":
		mesh_instance.name = "ProceduralTent"
		mesh_instance.mesh = ProceduralTentMeshScript.build_from_element(mesh)
		material.vertex_color_use_as_albedo = true
		material.albedo_color = Color.WHITE
		material.roughness = 0.95
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	elif asset == "procedural://path_texture":
		mesh_instance.name = "ProceduralPathTextured"
		mesh_instance.mesh = _host._paths_bridges.build_textured_path_mesh(mesh)
		mesh_instance.set_meta("terrain_baked", true)
		mesh_instance.set_meta("world_space", true)
		var path_mat := ShaderMaterial.new()
		path_mat.shader = PathRibbonShader
		path_mat.set_shader_parameter("albedo_tex",
			_host._paths_bridges.path_material_texture(int(mesh.get("material", 1))))
		path_mat.set_shader_parameter("tint",
			_host._paths_bridges.path_material_tint(int(mesh.get("material", 1))))
		path_mat.set_shader_parameter("tex_scale", 1.0)
		mesh_instance.material_override = path_mat
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return mesh_instance
	elif PathsBridgesScript.is_bridge(asset):
		mesh_instance.name = "ProceduralBridge"
		_host._paths_bridges.rebuild_bridge(mesh_instance, mesh)
		mesh_instance.set_meta("terrain_baked", true)
		mesh_instance.set_meta("world_space", true)
		material.vertex_color_use_as_albedo = true
		material.albedo_color = Color.WHITE
		material.roughness = 0.9
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if _host._materials.unshaded() else BaseMaterial3D.SHADING_MODE_PER_PIXEL
		mesh_instance.material_override = material
		return mesh_instance
	elif asset == "procedural://path":
		mesh_instance.name = "ProceduralPath"
		mesh_instance.mesh = ProceduralPathMeshScript.build_from_element(
			mesh, _host._paths_bridges.path_detail_for(mesh))
		material.albedo_color = Color.html(str(mesh.get("color", "#8a7654"))).darkened(0.12)
		material.roughness = 0.95
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	elif asset == "procedural://fence":
		mesh_instance.name = "ProceduralFence"
		mesh_instance.mesh = ProceduralFenceMeshScript.build_from_element(mesh)
		material.vertex_color_use_as_albedo = true
		material.albedo_color = Color.WHITE
		material.roughness = 0.9
	elif asset == "procedural://floor":
		mesh_instance.name = "ProceduralFloor"
		mesh_instance.mesh = ProceduralFloorMeshScript.build_from_element(mesh)
		material.vertex_color_use_as_albedo = true
		material.albedo_color = Color.WHITE
		material.roughness = 0.9
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	elif asset == "procedural://flower_zone":
		mesh_instance.name = "ProceduralFlowerZone"
		mesh_instance.mesh = ProceduralFlowerZoneScript.build_from_element(mesh)
		material.vertex_color_use_as_albedo = true
		material.albedo_color = Color.WHITE
		material.roughness = 0.9
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	elif asset == "procedural://roof":
		mesh_instance.name = "ProceduralRoof"
		mesh_instance.mesh = ProceduralRoofMeshScript.build_from_element(mesh)
		var roof_material := ShaderMaterial.new()
		roof_material.shader = ProceduralRoofShader
		mesh_instance.material_override = roof_material
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return mesh_instance
	else:
		mesh_instance.name = "ProceduralWall"
		mesh_instance.mesh = ProceduralWallMeshScript.build_from_element(mesh)
		var wall_material := ShaderMaterial.new()
		wall_material.shader = ProceduralWallShader
		wall_material.set_shader_parameter("base_color", Color.html(str(mesh.get("color", "#a89d88"))))
		mesh_instance.material_override = wall_material
		conform_procedural_mesh(mesh_instance, mesh)
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return mesh_instance
	mesh_instance.material_override = material
	conform_procedural_mesh(mesh_instance, mesh)
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Petits dÃ©cors procÃ©duraux : culling de distance pour les grandes cartes.
	if asset in ["procedural://flower_zone", "procedural://tent", "procedural://campfire"]:
		mesh_instance.visibility_range_end = 70.0
		mesh_instance.visibility_range_end_margin = 5.0
	return mesh_instance


## Fait suivre le relief aux meshes procÃ©duraux : chaque sommet est dÃ©calÃ© Ã  la
## hauteur du terrain sous sa position, en conservant sa hauteur relative.
func conform_procedural_mesh(mesh_instance: MeshInstance3D, mesh: Dictionary) -> void:
	if not _host._grounding.follows_terrain(mesh) or not _host._grounding.terrain_relief():
		return
	if mesh_instance.has_meta("world_space"):
		return
	var source: ArrayMesh = null
	if mesh_instance.has_meta("flat_mesh"):
		source = mesh_instance.get_meta("flat_mesh") as ArrayMesh
	if source == null:
		source = mesh_instance.mesh as ArrayMesh
	if source == null:
		return
	if not mesh_instance.has_meta("flat_mesh"):
		mesh_instance.set_meta("flat_mesh", source)
	var center := Vector2(float(mesh.get("x", 0.0)), float(mesh.get("y", 0.0)))
	var result := ArrayMesh.new()
	for s in range(source.get_surface_count()):
		var arrays: Array = source.surface_get_arrays(s)
		if arrays.is_empty():
			continue
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if vertices.is_empty():
			continue
		var colors: PackedColorArray
		if arrays[Mesh.ARRAY_COLOR] is PackedColorArray:
			colors = arrays[Mesh.ARRAY_COLOR]
		var indices: PackedInt32Array
		if arrays[Mesh.ARRAY_INDEX] is PackedInt32Array:
			indices = arrays[Mesh.ARRAY_INDEX]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var tri_count := indices.size() if not indices.is_empty() else vertices.size()
		for k in range(0, tri_count, 3):
			for n in range(3):
				var vi := indices[k + n] if not indices.is_empty() else k + n
				if vi < 0 or vi >= vertices.size():
					continue
				var v := vertices[vi]
				# La racine est posÃ©e au centre de case (+0.5) : on Ã©chantillonne
				# le terrain aux coordonnÃ©es grille rÃ©elles du sommet.
				var gx := center.x + 0.5 + v.x
				var gy := center.y + 0.5 + v.z
				# Hauteur absolue du terrain : la racine sera posÃ©e Ã  y=0.
				v.y = _host._grounding.terrain_surface_height_at(gx, gy) + v.y
				if vi < colors.size():
					st.set_color(colors[vi])
				else:
					st.set_color(Color.WHITE)
				st.add_vertex(v)
		st.generate_normals()
		st.commit(result)
	mesh_instance.mesh = result
	mesh_instance.set_meta("terrain_baked", true)


## AprÃ¨s un changement de relief, repart du mesh plat d'origine puis le
## reconforme aux nouvelles hauteurs (clÃ´ture qui reste posÃ©e sur la colline).
func rebake_procedural_visual(mesh_instance: MeshInstance3D, entry: Dictionary) -> void:
	if str(entry.get("asset", "")) == "procedural://path_texture":
		var rebuilt_texture: ArrayMesh = _host._paths_bridges.build_textured_path_mesh(entry)
		mesh_instance.mesh = rebuilt_texture
		mesh_instance.set_meta("flat_mesh", rebuilt_texture)
		mesh_instance.set_meta("terrain_baked", true)
		return
	if str(entry.get("asset", "")) == "procedural://path":
		var rebuilt: ArrayMesh = ProceduralPathMeshScript.build_from_element(
			entry, _host._paths_bridges.path_detail_for(entry))
		mesh_instance.mesh = rebuilt
		mesh_instance.set_meta("flat_mesh", rebuilt)
		mesh_instance.remove_meta("terrain_baked")
		if _host._grounding.terrain_relief() and _host._grounding.follows_terrain(entry):
			conform_procedural_mesh(mesh_instance, entry)
		return
	var flat := mesh_instance.get_meta("flat_mesh", null) as ArrayMesh
	if flat == null:
		return
	mesh_instance.mesh = flat
	mesh_instance.remove_meta("terrain_baked")
	if _host._grounding.terrain_relief() and _host._grounding.follows_terrain(entry):
		conform_procedural_mesh(mesh_instance, entry)
