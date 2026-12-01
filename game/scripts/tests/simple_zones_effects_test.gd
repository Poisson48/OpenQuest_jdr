extends SceneTree

## Zones et effets de la carte 2D SIMPLE (task-8) : outillage éditeur, rendu
## pixel, session MJ et déclenchement.
##
## Lancement :
##   Godot_v4.7.2-stable_win64_console.exe --headless --path game \
##       --user-data-dir .test_userdata --script res://scripts/tests/simple_zones_effects_test.gd
##
## Couverture :
##   - outils ZONE / ZONE_RECT / EFFECT dans `SIMPLE_IDS` (pose, glisser) ;
##   - document : pose, sérialisation `playDefaults.zones/effects`, round-trip,
##     undo/redo, gomme ;
##   - rendu `InteractiveMap` : zones au sol, effets pulsés/déclenchés, fog,
##     fallback historique, sans crash ;
##   - filtrage joueur des zones/effets `gmOnly` / `hidden` ;
##   - session : outils MJ, pose, état de session, déclenchement visuel.

const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")
const RegistryScript := preload("res://scripts/session/tools/session_tool_registry.gd")
const STAGE_PATH := "res://scenes/session/panels/map_stage.tscn"
const WORKSPACE_PATH := "res://scenes/session/panels/map_workspace.tscn"
const MAP_INTERACTIVE_PATH := "res://scripts/interactive_map.gd"
const OUT_DOCS := "res://../docs/screenshots"

var _failed: bool = false
var _checks: int = 0
var DocScript: GDScript

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var gd = get_root().get_node("GameData")
	var md = get_root().get_node("MapData")
	gd.reload_builtin_scenarios()

	DocScript = load("res://scripts/maps/editor/map_edit_document.gd")
	_test_tools()
	_test_registry()
	_test_document()
	var map_id: String = await _test_editor()
	await _test_render()
	await _test_world_fit()
	await _test_session_filter(gd, md)
	await _test_session_placement(gd, md)
	if DisplayServer.get_name() != "headless":
		await _capture_shot(gd, md, map_id)
	_finish()

# ---------------------------------------------------------------------------
# Infrastructure
# ---------------------------------------------------------------------------

func _assert(label: String, ok: bool) -> void:
	_checks += 1
	print(("OK " if ok else "FAIL ") + label)
	if not ok:
		_failed = true

func _finish() -> void:
	if _failed:
		print("simple_zones_effects_test:FAIL (%d checks)" % _checks)
		quit(1)
	else:
		print("simple_zones_effects_test:PASS (%d checks)" % _checks)
		quit(0)

func _party() -> Array:
	return [
		{"id": "hero-1", "name": "Aria", "hp": 12, "isPlayer": true, "isHuman": true},
		{"id": "hero-2", "name": "Thorin", "hp": 14, "isPlayer": true, "isHuman": true},
	]

func _bind_map(gd, map_id: String) -> void:
	gd.active_game = {
		"id": "test-simple-zones", "status": "playing", "scenarioId": "demo-crypte",
		"mapIds": [map_id], "gmType": "human", "questFormat": "oneshot",
		"party": _party(),
		"mapPlayState": {}, "mapNavigation": {"view": "world"}, "mapModeOverrides": {},
	}
	gd.ensure_map_play_state()

func _all_cells(map: Dictionary) -> Array:
	var cells: Array = []
	var w := int(map.get("width", 0))
	var h := int(map.get("height", 0))
	for y in range(h):
		for x in range(w):
			cells.append("%d,%d" % [x, y])
	return cells

func _find_option_with_metadata(root: Node, metadata: String) -> OptionButton:
	if root == null:
		return null
	for child in root.get_children(true):
		if child is OptionButton:
			var option := child as OptionButton
			for i in range(option.item_count):
				if str(option.get_item_metadata(i)) == metadata:
					return option
		var found := _find_option_with_metadata(child, metadata)
		if found != null:
			return found
	return null

func _find_button_containing(root: Node, text: String) -> Button:
	if root == null:
		return null
	for child in root.get_children(true):
		if child is Button and (child as Button).text.contains(text):
			return child as Button
		var found := _find_button_containing(child, text)
		if found != null:
			return found
	return null

# ---------------------------------------------------------------------------
# 1. Outils éditeur
# ---------------------------------------------------------------------------

func _test_tools() -> void:
	for tool_id in [ToolsScript.EFFECT, ToolsScript.ZONE, ToolsScript.ZONE_RECT]:
		_assert("simple_has_%s" % tool_id, ToolsScript.is_simple_tool(tool_id))
	_assert("effect_is_pose_tool", ToolsScript.is_pose_tool(ToolsScript.EFFECT))
	_assert("zone_is_pose_tool", ToolsScript.is_pose_tool(ToolsScript.ZONE))
	_assert("zone_rect_is_drag_tool", ToolsScript.is_drag_tool(ToolsScript.ZONE_RECT))
	var place_ids: Array = []
	for def_variant in ToolsScript.simple_defs_in_group("place"):
		place_ids.append(str((def_variant as Dictionary).get("id", "")))
	_assert("effect_in_place_group", place_ids.has(ToolsScript.EFFECT))
	_assert("zone_in_place_group", place_ids.has(ToolsScript.ZONE))
	_assert("zone_rect_in_place_group", place_ids.has(ToolsScript.ZONE_RECT))
	_assert("effect_shortcut", ToolsScript.tool_for_shortcut("3") == ToolsScript.EFFECT)
	_assert("zone_shortcut", ToolsScript.tool_for_shortcut("4") == ToolsScript.ZONE)
	_assert("zone_rect_shortcut", ToolsScript.tool_for_shortcut("5") == ToolsScript.ZONE_RECT)
	_assert("simple_defs_complete", ToolsScript.simple_defs().size() == ToolsScript.SIMPLE_IDS.size())

# ---------------------------------------------------------------------------
# 2. Registre de session
# ---------------------------------------------------------------------------

func _test_registry() -> void:
	_assert("registry_effect_simple_gm", RegistryScript.is_available(RegistryScript.EFFECT, "simple", true))
	_assert("registry_zone_simple_gm", RegistryScript.is_available(RegistryScript.ZONE, "simple", true))
	_assert("registry_effect_player_hidden", not RegistryScript.is_available(RegistryScript.EFFECT, "simple", false))
	_assert("registry_effect_is_place", RegistryScript.is_place_tool(RegistryScript.make(RegistryScript.EFFECT)))
	var fx_tool: Dictionary = RegistryScript.to_simple_tool(
		RegistryScript.make(RegistryScript.EFFECT, { "preset": "magic", "radius": 2.0 })
	)
	_assert("registry_effect_payload_mode", str(fx_tool.get("mode", "")) == "effect")
	_assert("registry_effect_payload_preset", str(fx_tool.get("preset", "")) == "magic")
	_assert("registry_effect_payload_radius", is_equal_approx(float(fx_tool.get("radius", 0.0)), 2.0))
	var zone_tool: Dictionary = RegistryScript.to_simple_tool(
		RegistryScript.make(RegistryScript.ZONE, { "radius": 2.5, "label": "Piège" })
	)
	_assert("registry_zone_payload_mode", str(zone_tool.get("mode", "")) == "zone")
	_assert("registry_zone_payload_radius", is_equal_approx(float(zone_tool.get("radius", 0.0)), 2.5))
	_assert("registry_zone_payload_label", str(zone_tool.get("label", "")) == "Piège")

# ---------------------------------------------------------------------------
# 3. Document : pose / sérialisation / round-trip / undo / gomme
# ---------------------------------------------------------------------------

func _test_document() -> void:
	var md = get_root().get_node("MapData")
	var blank: Dictionary = md.create_blank_map("Zones doc", "general", "local")
	var doc: Variant = DocScript.new()
	doc.load_map(blank)
	_assert("doc_clean_after_load", not doc.is_dirty())

	var zone_id: String = doc.add_element({
		"x": 4.0, "y": 3.0, "shape": "circle", "radius": 1.5,
		"w": 3.0, "h": 3.0, "label": "Aura", "color": "#3fa7d6",
	}, DocScript.KIND_ZONE, "Zone")
	var rect_id: String = doc.add_element({
		"x": 8.0, "y": 6.0, "shape": "rect", "w": 4.0, "h": 2.0,
		"radius": 2.0, "label": "Piège", "color": "#d64545",
	}, DocScript.KIND_ZONE, "Zone rect.")
	var effect_id: String = doc.add_element({
		"x": 6.0, "y": 5.0, "preset": "fire", "radius": 1.0,
		"w": 2.0, "h": 2.0, "triggered": false, "label": "Feu", "gmOnly": true,
	}, DocScript.KIND_EFFECT, "Effet")
	_assert("doc_zone_count", doc.count_of_kind(DocScript.KIND_ZONE) == 2)
	_assert("doc_effect_count", doc.count_of_kind(DocScript.KIND_EFFECT) == 1)
	_assert("doc_dirty_after_add", doc.is_dirty())

	var snapshot: Dictionary = doc.to_map_data()
	var pd: Dictionary = snapshot.get("playDefaults", {})
	var zones: Array = pd.get("zones", [])
	var effects: Array = pd.get("effects", [])
	_assert("ser_zones", zones.size() == 2)
	_assert("ser_effects", effects.size() == 1)
	var circle: Dictionary = {}
	for zone_variant in zones:
		if str((zone_variant as Dictionary).get("id", "")) == zone_id:
			circle = zone_variant
	_assert("ser_zone_shape", str(circle.get("shape", "")) == "circle")
	_assert("ser_zone_radius", is_equal_approx(float(circle.get("radius", 0.0)), 1.5))
	_assert("ser_zone_label", str(circle.get("label", "")) == "Aura")
	_assert("ser_zone_color", str(circle.get("color", "")) == "#3fa7d6")
	_assert("ser_zone_pos", is_equal_approx(float(circle.get("x", -1.0)), 4.0))
	_assert("ser_effect_preset", str((effects[0] as Dictionary).get("preset", "")) == "fire")
	_assert("ser_effect_gm_only", bool((effects[0] as Dictionary).get("gmOnly", false)))

	# Round-trip : rechargement sans doublon, ids conservés.
	var reloaded: Variant = DocScript.new()
	reloaded.load_map(snapshot)
	_assert("roundtrip_zones", reloaded.count_of_kind(DocScript.KIND_ZONE) == 2)
	_assert("roundtrip_effects", reloaded.count_of_kind(DocScript.KIND_EFFECT) == 1)
	_assert("roundtrip_zone_id", not reloaded.get_element(zone_id).is_empty())
	_assert("roundtrip_rect_id", not reloaded.get_element(rect_id).is_empty())
	_assert("roundtrip_effect_id", not reloaded.get_element(effect_id).is_empty())
	var again: Dictionary = reloaded.to_map_data()
	_assert("roundtrip_no_dup_zones", ((again.get("playDefaults", {}) as Dictionary).get("zones", []) as Array).size() == 2)
	_assert("roundtrip_no_dup_effects", ((again.get("playDefaults", {}) as Dictionary).get("effects", []) as Array).size() == 1)

	# Undo / redo.
	doc.undo()
	_assert("doc_undo_effect", doc.count_of_kind(DocScript.KIND_EFFECT) == 0)
	doc.undo()
	_assert("doc_undo_zone_rect", doc.count_of_kind(DocScript.KIND_ZONE) == 1)
	doc.redo()
	_assert("doc_redo_zone_rect", doc.count_of_kind(DocScript.KIND_ZONE) == 2)
	doc.redo()
	_assert("doc_redo_effect", doc.count_of_kind(DocScript.KIND_EFFECT) == 1)
	doc.remove_elements([zone_id, rect_id, effect_id])
	_assert("doc_remove_all", doc.count_of_kind(DocScript.KIND_ZONE) == 0 and doc.count_of_kind(DocScript.KIND_EFFECT) == 0)

	# Contrat de picking : zone circulaire sous le point, hors du disque sinon.
	var probe: Dictionary = DocScript.normalize_element({
		"x": 4.0, "y": 3.0, "shape": "circle", "radius": 1.5, "w": 3.0, "h": 3.0,
	}, DocScript.KIND_ZONE)
	_assert("doc_zone_contains_center", DocScript.element_contains(probe, 4.5, 3.5))
	_assert("doc_zone_contains_edge", DocScript.element_contains(probe, 5.4, 3.5))
	_assert("doc_zone_excludes_far", not DocScript.element_contains(probe, 9.0, 9.0))

# ---------------------------------------------------------------------------
# 4. Éditeur 2D : boutons, options, pose, rendu, gomme, round-trip
# ---------------------------------------------------------------------------

func _test_editor() -> String:
	var md = get_root().get_node("MapData")
	var blank: Dictionary = md.create_blank_map("Zones UI", "general", "local")
	var map_id := str(blank.get("id", ""))
	var editor: Control = load("res://scenes/map_viewer/simple_editor.tscn").instantiate()
	get_root().add_child(editor)
	editor.size = Vector2(1280, 800)
	await process_frame
	editor.load_map(blank)
	await process_frame

	# 1. Les trois outils sont présents et ouvrent leurs options.
	for tool_id in [ToolsScript.EFFECT, ToolsScript.ZONE, ToolsScript.ZONE_RECT]:
		_assert("ui_tool_button_%s" % tool_id, editor._tool_buttons.has(tool_id))
	editor._set_tool(ToolsScript.ZONE)
	await process_frame
	_assert("ui_zone_selected", editor._tool == ToolsScript.ZONE)
	_assert("ui_zone_label_field", _find_button_containing(editor._tool_options, "Caché") != null)
	var color_field := _find_node_of_type(editor._tool_options, "ColorPickerButton")
	_assert("ui_zone_color_field", color_field != null)
	editor._set_tool(ToolsScript.EFFECT)
	await process_frame
	_assert("ui_effect_options_presets", _find_button_containing(editor._tool_options, "Fumée") != null)
	editor._set_tool(ToolsScript.ZONE_RECT)
	await process_frame
	_assert("ui_zone_rect_hint", _find_label_containing(editor._tool_options, "rectangulaire") != null)

	# 2. Pose via l'API éditeur : zone ronde, zone rect, effet.
	editor._set_tool(ToolsScript.ZONE)
	editor._zone_label = "Aura de soin"
	editor._zone_color = "#3fa7d6"
	editor._zone_radius = 1.5
	editor._zone_gm_only = false
	editor._place_zone(4, 3)
	await process_frame
	_assert("ui_place_circle", editor.doc.count_of_kind(DocScript.KIND_ZONE) == 1)
	_assert("ui_circle_rendered", editor._imap.zones.size() == 1)
	_assert("ui_dirty_after_zone", editor.has_unsaved_changes())

	editor._set_tool(ToolsScript.ZONE_RECT)
	editor._zone_label = "Piège à ours"
	editor._create_zone_rect(Vector2i(7, 5), Vector2i(10, 6))
	await process_frame
	_assert("ui_place_rect", editor.doc.count_of_kind(DocScript.KIND_ZONE) == 2)
	_assert("ui_rect_rendered", editor._imap.zones.size() == 2)
	var rect_elem: Dictionary = {}
	for elem_variant in editor.doc.elements_of_kind(DocScript.KIND_ZONE):
		if str((elem_variant as Dictionary).get("shape", "")) == "rect":
			rect_elem = elem_variant
	_assert("ui_rect_shape", not rect_elem.is_empty())
	_assert("ui_rect_width", is_equal_approx(float(rect_elem.get("w", 0.0)), 4.0))
	_assert("ui_rect_height", is_equal_approx(float(rect_elem.get("h", 0.0)), 2.0))
	_assert("ui_rect_center", is_equal_approx(float(rect_elem.get("x", 0.0)), 8.5))

	editor._set_tool(ToolsScript.EFFECT)
	editor._effect_preset = "smoke"
	editor._effect_radius = 1.0
	editor._effect_label = "Fumée épaisse"
	editor._place_effect(6, 5)
	await process_frame
	_assert("ui_place_effect", editor.doc.count_of_kind(DocScript.KIND_EFFECT) == 1)
	_assert("ui_effect_rendered", editor._imap.effects.size() == 1)
	var effect_id := ""
	for elem_variant in editor.doc.elements_of_kind(DocScript.KIND_EFFECT):
		effect_id = str((elem_variant as Dictionary).get("id", ""))
	_assert("ui_effect_id", not effect_id.is_empty())

	# 3. Sérialisation de l'éditeur.
	var snapshot: Dictionary = editor.apply_to_map_data()
	_assert("ui_ser_zones", ((snapshot.get("playDefaults", {}) as Dictionary).get("zones", []) as Array).size() == 2)
	_assert("ui_ser_effects", ((snapshot.get("playDefaults", {}) as Dictionary).get("effects", []) as Array).size() == 1)

	# 4. Sélection / inspecteur / outliner.
	editor._set_tool(ToolsScript.SELECT)
	editor._on_drag_started(4, 3)
	editor._on_drag_ended(4, 3)
	await process_frame
	_assert("ui_select_zone", editor.doc.selection().size() == 1)
	var selected: Dictionary = editor.doc.get_element(str(editor.doc.selection()[0]))
	_assert("ui_selected_zone_kind", str(selected.get("kind", "")) == DocScript.KIND_ZONE)
	editor._refresh_panels()
	await process_frame
	_assert("ui_inspector_zone", _find_option_with_metadata(editor._inspector, "circle") != null)
	_assert("ui_outliner_zone", _find_button_containing(editor._outliner, "Aura de soin") != null)
	editor._set_tool(ToolsScript.SELECT)
	editor._on_drag_started(6, 5)
	editor._on_drag_ended(6, 5)
	await process_frame
	_assert("ui_select_effect", _find_option_with_metadata(editor._inspector, "smoke") != null)

	# 5. Rendu sans crash (pixel actif + au moins un dessin).
	_assert("ui_pixel_active", editor._imap._pixel_active)
	var draws_before := int(editor._imap.get_draw_count())
	for _i in range(4):
		await process_frame
	_assert("ui_draw_ran", int(editor._imap.get_draw_count()) >= draws_before)

	# 6. Gomme : l'effet au-dessus de la zone part d'abord, puis la zone.
	editor._set_tool(ToolsScript.ERASE)
	editor._on_cell_clicked(6, 5)
	await process_frame
	_assert("ui_erase_effect", editor.doc.count_of_kind(DocScript.KIND_EFFECT) == 0)
	editor.doc.undo()
	_assert("ui_erase_undo_effect", editor.doc.count_of_kind(DocScript.KIND_EFFECT) == 1)
	editor._on_cell_clicked(4, 3)
	await process_frame
	_assert("ui_erase_zone", editor.doc.count_of_kind(DocScript.KIND_ZONE) == 1)
	editor.doc.undo()
	_assert("ui_erase_undo_zone", editor.doc.count_of_kind(DocScript.KIND_ZONE) == 2)

	# 7. Round-trip éditeur : sauvegarde puis rechargement sans doublon.
	var saved: Dictionary = editor.apply_to_map_data()
	editor.load_map(saved)
	await process_frame
	_assert("ui_reload_zones", editor.doc.count_of_kind(DocScript.KIND_ZONE) == 2)
	_assert("ui_reload_effect", editor.doc.count_of_kind(DocScript.KIND_EFFECT) == 1)
	_assert("ui_reload_clean", not editor.has_unsaved_changes())

	# 8. Modification inspector-like puis undo.
	var zone_id := ""
	for elem_variant in editor.doc.elements_of_kind(DocScript.KIND_ZONE):
		if str((elem_variant as Dictionary).get("shape", "")) == "circle":
			zone_id = str((elem_variant as Dictionary).get("id", ""))
	editor.doc.modify_element(zone_id, { "label": "Aura renforcée", "radius": 2.5, "w": 5.0, "h": 5.0 }, "Édition zone")
	editor._sync_view()
	_assert("ui_modify_zone_label", str(editor.doc.get_element(zone_id).get("label", "")) == "Aura renforcée")
	_assert("ui_modify_zone_view", editor._imap.zones.size() == 2 \
		and is_equal_approx(float((editor._imap.zones[0] as Dictionary).get("radius", 0.0)), 2.5))
	editor.doc.undo()
	_assert("ui_modify_zone_undo", str(editor.doc.get_element(zone_id).get("label", "")) == "Aura de soin")
	editor.doc.redo()

	# 9. Persistance MapData (mêmes playDefaults que la session).
	var persisted: Dictionary = editor.apply_to_map_data()
	md.update_map(persisted)
	var stored: Dictionary = md.get_by_id(map_id)
	_assert("persist_play_defaults_effects",
		(md.ensure_play_defaults(stored).get("effects", []) as Array).size() == 1)
	_assert("persist_play_defaults_zones",
		(md.ensure_play_defaults(stored).get("zones", []) as Array).size() == 2)

	# 10. Ingestion : une carte existante qui sérialise déjà des zones/effets
	#     les affiche dans l'éditeur et dans le moteur.
	var seeded: Dictionary = md.create_blank_map("Zones existantes", "general", "local")
	var seeded_pd: Dictionary = md.ensure_play_defaults(seeded)
	seeded_pd["zones"] = [
		{ "id": "seed-zone", "shape": "circle", "x": 2.0, "y": 2.0, "radius": 1.5, "w": 3.0, "h": 3.0, "label": "Zone héritée" },
	]
	seeded_pd["effects"] = [
		{ "id": "seed-fx", "preset": "magic", "x": 3.0, "y": 3.0, "radius": 1.0, "label": "Magie héritée" },
	]
	seeded["playDefaults"] = seeded_pd
	md.update_map(seeded)
	editor.load_map(md.get_by_id(str(seeded.get("id", ""))))
	await process_frame
	_assert("ui_ingest_zones", editor.doc.count_of_kind(DocScript.KIND_ZONE) == 1)
	_assert("ui_ingest_effects", editor.doc.count_of_kind(DocScript.KIND_EFFECT) == 1)
	_assert("ui_ingest_zone_render", editor._imap.zones.size() == 1)
	_assert("ui_ingest_effect_render", editor._imap.effects.size() == 1)

	editor.queue_free()
	await process_frame
	return map_id

func _find_node_of_type(root: Node, type_name: String) -> Node:
	if root == null:
		return null
	for child in root.get_children(true):
		if child.get_class() == type_name or child.is_class(type_name):
			return child
		var found := _find_node_of_type(child, type_name)
		if found != null:
			return found
	return null

func _find_label_containing(root: Node, text: String) -> Label:
	if root == null:
		return null
	for child in root.get_children(true):
		if child is Label and (child as Label).text.contains(text):
			return child as Label
		var found := _find_label_containing(child, text)
		if found != null:
			return found
	return null

# ---------------------------------------------------------------------------
# 5. Rendu InteractiveMap : zones, effets, fog, fallback
# ---------------------------------------------------------------------------

func _test_render() -> void:
	var md = get_root().get_node("MapData")
	var map: Dictionary = md.create_blank_map("Rendu zones", "general", "local")
	var w := int(map.get("width", 0))
	var h := int(map.get("height", 0))
	map["fogEnabled"] = false
	var zones := [
		{ "id": "z1", "shape": "circle", "x": 4.0, "y": 3.0, "radius": 1.5, "w": 3.0, "h": 3.0, "label": "Aura", "color": "#3fa7d6" },
		{ "id": "z2", "shape": "rect", "x": 9.0, "y": 6.0, "w": 4.0, "h": 2.0, "radius": 2.0, "label": "Piège", "color": "#d64545" },
	]
	var effects := [
		{ "id": "fx1", "preset": "fire", "x": 5.0, "y": 4.0, "radius": 1.0, "triggered": false, "label": "Feu" },
		{ "id": "fx2", "preset": "magic", "x": 8.0, "y": 5.0, "radius": 1.2, "triggered": true, "label": "Magie" },
	]
	var explored: Array = _all_cells(map)

	var viewport := SubViewport.new()
	viewport.size = Vector2i(800, 600)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(viewport)
	var imap: Control = load(MAP_INTERACTIVE_PATH).new()
	viewport.add_child(imap)
	imap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	imap.configure(map, [], [], explored, "oneshot", false, {}, [], [], [], [], [], [], effects, zones)
	for _i in range(6):
		await process_frame
	_assert("render_zones_loaded", imap.zones.size() == 2)
	_assert("render_effects_loaded", imap.effects.size() == 2)
	_assert("render_draw_ran", imap.get_draw_count() > 0)
	_assert("render_effect_pulse_process", imap.is_processing())

	# Déclenchement : flash visible + relance de l'animation.
	imap.trigger_effect("fx1")
	_assert("render_trigger_flash", imap._effect_flash.has("fx1"))
	_assert("render_trigger_process", imap.is_processing())
	imap.trigger_all_effects()
	_assert("render_trigger_all", imap._effect_flash.has("fx1") and imap._effect_flash.has("fx2"))

	# Fog : zones/effets sous case non révélée ne doivent pas planter, et le
	# rendu continue de produire des frames.
	var fog_explored: Array = explored.slice(0, 12)
	imap.configure(map, [], [], fog_explored, "oneshot", false, {}, [], [], [], [], [], [], effects, zones)
	imap.fog_enabled = true
	imap.queue_redraw()
	var fog_draws := int(imap.get_draw_count())
	for _i in range(4):
		await process_frame
	_assert("render_fog_draw_ran", int(imap.get_draw_count()) > fog_draws)
	var gx := int(floor(float((zones[0] as Dictionary).get("x", 0.0))))
	var gy := int(floor(float((zones[0] as Dictionary).get("y", 0.0))))
	_assert("render_fog_zone_hidden", not imap._zone_effect_visible_under_fog(zones[0], {}))
	_assert("render_fog_zone_visible_when_revealed",
		imap._zone_effect_visible_under_fog(zones[0], { "%d,%d" % [gx, gy]: true }))

	# Fallback historique : les zones/effets se dessinent aussi sans atlas.
	var legacy_map: Dictionary = map.duplicate(true)
	legacy_map["pixelArt"] = false
	imap.configure(legacy_map, [], [], explored, "oneshot", false, {}, [], [], [], [], [], [], effects, zones)
	for _i in range(3):
		await process_frame
	_assert("render_legacy_pixel_inactive", not imap.is_pixel_art_active())
	_assert("render_legacy_draw_ran", imap.get_draw_count() > 0)

	imap.queue_free()
	viewport.queue_free()
	await process_frame

# ---------------------------------------------------------------------------
# 5b. Cadrage des cartes monde en pixel-art (plafond relevé)
# ---------------------------------------------------------------------------

func _test_world_fit() -> void:
	var md = get_root().get_node("MapData")
	var world: Dictionary = md.get_by_id("demo-valbois-monde")
	if world.is_empty():
		_assert("world_map_available", false)
		return
	_assert("world_map_available", true)
	var explored: Array = _all_cells(world)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1600, 1100)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(viewport)
	var imap: Control = load(MAP_INTERACTIVE_PATH).new()
	viewport.add_child(imap)
	imap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	imap.configure(world, [], [], explored, "oneshot", false, {}, [], [], [], [], [], [], [], [])
	for _i in range(5):
		await process_frame
	_assert("world_pixel_active", imap.is_pixel_art_active())
	_assert("world_pixel_cell_32", imap.get_cell_size() == 32)
	_assert("world_pixel_cell_multiple_16", int(imap.get("_base_cell")) % 16 == 0)
	_assert("world_pixel_readable_scale", imap.get_effective_scale() >= 16.0)
	# Rendu historique (pixelArt:false) : l'ancien cadrage compact est conservé.
	var legacy: Dictionary = world.duplicate(true)
	legacy["pixelArt"] = false
	imap.configure(legacy, [], [], explored, "oneshot", false, {}, [], [], [], [], [], [], [], [])
	imap.reset_zoom()
	for _i in range(3):
		await process_frame
	_assert("world_legacy_cell_12", imap.get_cell_size() == 12)
	imap.queue_free()
	viewport.queue_free()
	await process_frame

# ---------------------------------------------------------------------------
# 6. Filtrage joueur des zones / effets
# ---------------------------------------------------------------------------

func _test_session_filter(gd, md) -> void:
	var map: Dictionary = md.create_blank_map("Filtre zones", "general", "local")
	map["fogEnabled"] = false
	var pd: Dictionary = md.ensure_play_defaults(map)
	pd["tokens"] = []
	pd["zones"] = [
		{ "id": "zone-visible", "shape": "circle", "x": 3.0, "y": 3.0, "radius": 1.5, "w": 3.0, "h": 3.0, "label": "Sort visible" },
		{ "id": "zone-gm", "shape": "circle", "x": 6.0, "y": 3.0, "radius": 1.5, "w": 3.0, "h": 3.0, "label": "Piège secret", "gmOnly": true },
		{ "id": "zone-hidden", "shape": "rect", "x": 9.0, "y": 6.0, "w": 2.0, "h": 2.0, "label": "Zone cachée", "hidden": true },
	]
	pd["effects"] = [
		{ "id": "fx-visible", "preset": "smoke", "x": 4.0, "y": 4.0, "radius": 1.0, "label": "Fumée" },
		{ "id": "fx-gm", "preset": "fire", "x": 7.0, "y": 4.0, "radius": 1.0, "label": "Feu secret", "gmOnly": true },
		{ "id": "fx-hidden", "preset": "magic", "x": 8.0, "y": 7.0, "radius": 1.0, "label": "Magie cachée", "hidden": true },
	]
	map["playDefaults"] = pd
	md.update_map(map)
	var map_id := str(map.get("id", ""))
	_bind_map(gd, map_id)

	_assert("filter_gm_effects", gd.filter_simple_map_entries_for_player(map_id, true).get("effects", []).size() == 3)
	_assert("filter_gm_zones", gd.filter_simple_map_entries_for_player(map_id, true).get("zones", []).size() == 3)
	var player_view: Dictionary = gd.filter_simple_map_entries_for_player(map_id, false)
	_assert("filter_player_effects", (player_view.get("effects", []) as Array).size() == 1)
	_assert("filter_player_zones", (player_view.get("zones", []) as Array).size() == 1)
	_assert("filter_player_effect_id", str(((player_view.get("effects", []) as Array)[0] as Dictionary).get("id", "")) == "fx-visible")
	_assert("filter_player_zone_id", str(((player_view.get("zones", []) as Array)[0] as Dictionary).get("id", "")) == "zone-visible")
	_assert("gd_map_effects_all", gd.get_map_effects(map_id).size() == 3)
	_assert("gd_map_zones_all", gd.get_map_zones(map_id).size() == 3)

# ---------------------------------------------------------------------------
# 7. Session : pose MJ, état de session, déclenchement, vue joueur
# ---------------------------------------------------------------------------

func _test_session_placement(gd, md) -> void:
	var map: Dictionary = md.create_blank_map("Session zones", "general", "local")
	map["fogEnabled"] = false
	md.update_map(map)
	var map_id := str(map.get("id", ""))
	_bind_map(gd, map_id)

	var mm = get_root().get_node("MultiplayerManager")
	mm.player_role = "gm"
	mm.is_gm = true

	var host := Control.new()
	host.size = Vector2(1200, 800)
	get_root().add_child(host)
	var workspace: Control = load(WORKSPACE_PATH).instantiate()
	host.add_child(workspace)
	await process_frame
	await process_frame
	workspace.refresh()
	for _i in range(6):
		await process_frame

	var stage: Control = workspace.get_node("%MapStage")
	var renderer: Control = stage.active_renderer()
	_assert("session_renderer_simple", not MapMode.is_complex(str(workspace.describe().get("mode", ""))))

	# Barre d'outils MJ : effets, zone et déclencheur présents.
	var toolbar: Control = workspace.get_node("%MapToolbar")
	_assert("session_toolbar_effect", _has_button_text(toolbar, "Feu"))
	_assert("session_toolbar_zone", _has_button_text(toolbar, RegistryScript.glyph(RegistryScript.ZONE)))
	_assert("session_toolbar_trigger", _has_button_text(toolbar, "▶"))

	# Pose d'un effet depuis la session (même chemin que la souris).
	workspace.ui_select_tool(RegistryScript.make(RegistryScript.EFFECT, { "preset": "fire", "radius": 1.0 }))
	for _i in range(3):
		await process_frame
	workspace.call("_on_cell_clicked", 5, 4)
	for _i in range(4):
		await process_frame
	var session_effects: Array = gd.get_map_effects(map_id)
	_assert("session_place_effect", session_effects.size() == 1)
	var fx: Dictionary = session_effects[0]
	_assert("session_effect_preset", str(fx.get("preset", "")) == "fire")
	_assert("session_effect_pos", is_equal_approx(float(fx.get("x", -1.0)), 5.0) and is_equal_approx(float(fx.get("y", -1.0)), 4.0))
	_assert("session_effect_visible", int(workspace.describe().get("visible_effects", -1)) == 1)

	# Pose d'une zone.
	workspace.ui_select_tool(RegistryScript.make(RegistryScript.ZONE, { "radius": 2.0, "label": "Zone de sort" }))
	for _i in range(3):
		await process_frame
	workspace.call("_on_cell_clicked", 8, 6)
	for _i in range(4):
		await process_frame
	var session_zones: Array = gd.get_map_zones(map_id)
	_assert("session_place_zone", session_zones.size() == 1)
	var zone: Dictionary = session_zones[0]
	_assert("session_zone_label", str(zone.get("label", "")) == "Zone de sort")
	_assert("session_zone_radius", is_equal_approx(float(zone.get("radius", 0.0)), 2.0))
	_assert("session_zone_visible", int(workspace.describe().get("visible_zones", -1)) == 1)

	# Déclenchement : bouton ▶ → état de session + flash local du moteur.
	workspace.call("_on_trigger_effects")
	for _i in range(3):
		await process_frame
	_assert("session_effect_triggered", bool((gd.get_map_effects(map_id)[0] as Dictionary).get("triggered", false)))
	_assert("session_effect_flash", renderer._effect_flash.has(str(fx.get("id", ""))))

	# Déclenchement direct d'un effet + relais stage.play_effect.
	var direct: Dictionary = gd.place_map_effect(map_id, "magic", 3.0, 3.0, 1.0)
	stage.play_effect(str(direct.get("id", "")))
	_assert("session_stage_play_effect", renderer._effect_flash.has(str(direct.get("id", ""))))

	# Clic MJ sur un effet (outil Sélection) : signal → état + flash.
	var clickable: Dictionary = gd.place_map_effect(map_id, "smoke", 2.0, 2.0, 1.0)
	workspace.ui_select_select_tool()
	for _i in range(4):
		await process_frame
	var click_id := str(clickable.get("id", ""))
	_assert("session_click_effect_loaded", renderer.effects.size() >= 3)
	renderer.call("_handle_cell_click", 2, 2)
	for _i in range(3):
		await process_frame
	var clicked := {}
	for effect_variant in gd.get_map_effects(map_id):
		if str((effect_variant as Dictionary).get("id", "")) == click_id:
			clicked = effect_variant
	_assert("session_click_effect_triggered", bool(clicked.get("triggered", false)))
	_assert("session_click_effect_flash", renderer._effect_flash.has(click_id))

	# Vue joueur : les effets/zones gmOnly ne sont pas transmis.
	gd.place_map_effect(map_id, "fire", 12.0, 2.0, 1.0, true)
	gd.place_map_zone(map_id, 12.0, 8.0, "circle", 1.5, "Secret", "#c9a227", true)
	workspace.set_player_preview(true)
	for _i in range(6):
		await process_frame
	var player_report: Dictionary = workspace.describe()
	_assert("session_player_effect_filtered", int(player_report.get("visible_effects", -1)) == 3)
	_assert("session_player_zone_filtered", int(player_report.get("visible_zones", -1)) == 1)
	workspace.set_player_preview(false)
	for _i in range(6):
		await process_frame
	var gm_report: Dictionary = workspace.describe()
	_assert("session_gm_all_effects", int(gm_report.get("visible_effects", -1)) == 4)
	_assert("session_gm_all_zones", int(gm_report.get("visible_zones", -1)) == 2)

	# Outil Zone / Effet : mode sélection simple avec état d'outil propagé.
	workspace.ui_select_tool(RegistryScript.make(RegistryScript.ZONE))
	for _i in range(3):
		await process_frame
	_assert("session_zone_tool_selected", str(workspace.describe().get("tool", "")) == RegistryScript.ZONE)
	_assert("session_zone_tool_place", RegistryScript.is_place_tool(workspace._tool))

	mm.player_role = "player"
	mm.is_gm = false
	workspace.queue_free()
	host.queue_free()
	await process_frame

func _has_button_text(toolbar: Control, text: String) -> bool:
	if toolbar == null:
		return false
	var row: Node = toolbar.get_node_or_null("%ToolRow")
	if row == null:
		return false
	for child in row.get_children():
		if child is Button and str((child as Button).text) == text:
			return true
	return false

# ---------------------------------------------------------------------------
# 8. Capture fenêtrée (optionnelle) : session simple avec zone + effet
# ---------------------------------------------------------------------------

func _capture_shot(gd, md, _editor_map_id: String) -> void:
	var map: Dictionary = md.get_by_id("demo-village-simple")
	if map.is_empty():
		print("SKIP screenshot (carte vitrine absente)")
		return
	map = map.duplicate(true)
	map["fogEnabled"] = false
	var pd: Dictionary = md.ensure_play_defaults(map)
	var zones: Array = [
		{ "id": "shot-zone", "shape": "circle", "x": 18.0, "y": 12.0, "radius": 2.5, "w": 5.0, "h": 5.0, "label": "Aura de soin", "color": "#3fa7d6" },
		{ "id": "shot-zone-rect", "shape": "rect", "x": 24.0, "y": 15.0, "w": 4.0, "h": 2.0, "radius": 2.0, "label": "Piège", "color": "#d64545" },
	]
	var effects: Array = [
		{ "id": "shot-fx-fire", "preset": "fire", "x": 16.0, "y": 10.0, "radius": 1.0, "triggered": true, "label": "Feu" },
		{ "id": "shot-fx-magic", "preset": "magic", "x": 21.0, "y": 14.0, "radius": 1.2, "triggered": false, "label": "Magie" },
	]
	var tokens: Array = []
	for token_variant in pd.get("tokens", []):
		if token_variant is Dictionary:
			tokens.append((token_variant as Dictionary).duplicate(true))
	tokens.append({ "id": "tok-shot-zones", "x": 18.0, "y": 12.0, "kind": "member", "memberId": "hero-1", "label": "Aria" })

	var viewport := SubViewport.new()
	viewport.size = Vector2i(960, 600)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(viewport)
	var imap: Control = load(MAP_INTERACTIVE_PATH).new()
	viewport.add_child(imap)
	imap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	imap.configure(map, tokens, [], _all_cells(map), "oneshot", false, {}, [], [], [], [], [], [], effects, zones)
	imap.suppress_navigation = true
	imap.trigger_effect("shot-fx-fire")
	for _i in range(8):
		await process_frame
	var docs := ProjectSettings.globalize_path(OUT_DOCS)
	DirAccess.make_dir_recursive_absolute(docs)
	var path := "%s/carte_2d_zones_session.png" % docs
	var err := viewport.get_texture().get_image().save_png(path)
	print("screenshot=", path, " err=", err)
	_assert("shot_carte_2d_zones_session", err == OK)
	viewport.queue_free()
	await process_frame
