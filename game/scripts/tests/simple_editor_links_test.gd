extends SceneTree

## Éditeur 2D simple — liens entre éléments + overlay d'arêtes.
## Headless, sans --quit : vérifier la ligne PASS (exit 0).
##
## Couvre : outil Lier en local (2 clics source→cible) et en monde
## (locationLinks), annulation (Échap / clic vide), stockage + round-trip,
## suppression/déliaison (inspecteur), overlay (link_segments / link_pixels /
## dessin dans un SubViewport), visibilité des arêtes, reload, non-régression
## du flux monde → scène locale.

const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")
const OverlayScript := preload("res://scripts/maps/simple/simple_link_overlay.gd")

var DocScript: GDScript
var _failed := false
var _map_ids: Array = []

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	DocScript = load("res://scripts/maps/editor/map_edit_document.gd")
	var md = get_root().get_node("MapData")

	_test_tools()
	await _test_local_links(md)
	await _test_overlay(md)
	await _test_world_links(md)

	_cleanup_maps(md)
	if _failed:
		print("simple_editor_links_test:FAIL")
		quit(1)
		return
	print("simple_editor_links_test:PASS")
	quit(0)

# ===========================================================================
# Outil
# ===========================================================================

func _test_tools() -> void:
	_assert("link_is_simple_tool", ToolsScript.is_simple_tool(ToolsScript.LINK))
	_assert("link_shortcut", ToolsScript.tool_for_shortcut("L") == ToolsScript.LINK)
	_assert("link_hint_local", ToolsScript.hint(ToolsScript.LINK).contains("carte locale"))
	_assert("link_hint_world", ToolsScript.hint(ToolsScript.LINK).contains("carte monde"))

# ===========================================================================
# Liens locaux (éditeur)
# ===========================================================================

func _test_local_links(md) -> void:
	var editor: Control = await _make_editor(md, "Liens locaux")
	_assert("overlay_created", editor._link_overlay != null)
	_assert("overlay_renderer", editor._link_overlay.imap == editor._imap)
	_assert("overlay_visible_default", editor.links_visible() and editor._link_overlay.links_visible())
	_assert("overlay_empty", editor._link_overlay.link_segments().is_empty())

	var a: String = editor.doc.add_element({ "x": 2.0, "y": 2.0, "markerType": "poi", "type": "poi", "label": "A" }, "marker", "A")
	var b: String = editor.doc.add_element({ "x": 4.0, "y": 4.0, "markerType": "poi", "type": "poi", "label": "B" }, "marker", "B")
	var c: String = editor.doc.add_element({ "x": 6.0, "y": 2.0, "markerType": "poi", "type": "poi", "label": "C" }, "marker", "C")
	editor.doc.clear_selection()

	# 1. LINK est disponible en carte locale (avant : coercition vers PAINT).
	editor._set_tool(ToolsScript.LINK)
	_assert("local_link_tool", editor._tool == ToolsScript.LINK)
	_assert("local_link_button", editor._tool_buttons.has(ToolsScript.LINK) \
		and editor._tool_buttons[ToolsScript.LINK].visible)
	_assert("link_visibility_option", _find_checkbox(editor._tool_options, "Afficher les arêtes") != null)

	# Options de l'outil : la source en cours s'affiche, avec un bouton d'annulation.
	_assert("link_options_no_source", _find_button_containing(editor._tool_options, "Annuler le lien") == null)

	# 2. Premier clic = source (aucun lien créé).
	editor._place_link(2, 2)
	_assert("link_source_set", editor._link_source == a)
	_assert("link_source_status", editor._status_lbl.text.contains("Source"))
	_assert("link_source_overlay", editor._link_overlay.pending_source_id() == a)
	_assert("link_source_options_button", _find_button_containing(editor._tool_options, "Annuler le lien") != null)
	_assert("link_not_created_yet", editor.doc.get_element(a).get("links", {}).get("next", []).is_empty())

	# 3. Second clic = cible → lien orienté A → B.
	editor._place_link(4, 4)
	var links_a: Dictionary = editor.doc.get_element(a).get("links", {})
	var links_b: Dictionary = editor.doc.get_element(b).get("links", {})
	_assert("link_created_next", (links_a.get("next", []) as Array).has(b))
	_assert("link_created_prev", (links_b.get("prev", []) as Array).has(a))
	_assert("link_source_cleared", editor._link_source.is_empty())
	_assert("link_status_created", editor._status_lbl.text.contains("Lien créé"))

	# 4. Overlay : un segment, positions écran alignées sur le renderer.
	var segments: Array = editor._link_overlay.link_segments()
	_assert("overlay_segments_count", segments.size() == 1)
	var segment: Dictionary = segments[0]
	_assert("overlay_segment_ids", str(segment.get("fromId", "")) == a and str(segment.get("toId", "")) == b)
	_assert("overlay_segment_grid_from", (segment.get("from", Vector2.ZERO) as Vector2).is_equal_approx(Vector2(2, 2)))
	var pixels: Array = editor._link_overlay.link_pixels()
	_assert("overlay_pixels_count", pixels.size() == 1)
	var pixel: Dictionary = pixels[0]
	var expected_from: Vector2 = editor._imap.grid_to_screen(2.0, 2.0)
	var expected_to: Vector2 = editor._imap.grid_to_screen(4.0, 4.0)
	_assert("overlay_pixel_from", (pixel.get("from", Vector2.ZERO) as Vector2).is_equal_approx(expected_from))
	_assert("overlay_pixel_to", (pixel.get("to", Vector2.ZERO) as Vector2).is_equal_approx(expected_to))

	# 5. Doublon refusé proprement.
	editor._place_link(2, 2)
	editor._place_link(4, 4)
	_assert("link_duplicate_refused", editor._status_lbl.text.contains("déjà existant"))
	_assert("link_duplicate_count", (editor.doc.get_element(a).get("links", {}).get("next", []) as Array).size() == 1)

	# 6. Échap annule un lien en cours.
	editor._place_link(6, 2)
	_assert("link_cancel_source", editor._link_source == c)
	editor._unhandled_input(_key_event(KEY_ESCAPE))
	_assert("link_cancel_escape", editor._link_source.is_empty())
	_assert("link_cancel_escape_status", editor._status_lbl.text.contains("annulé"))

	# 7. Clic dans le vide annule aussi.
	editor._place_link(6, 2)
	editor._place_link(12, 12)
	_assert("link_cancel_empty_click", editor._link_source.is_empty())
	_assert("link_cancel_empty_count", (editor.doc.get_element(c).get("links", {}).get("next", []) as Array).is_empty())

	# 8. Changer d'outil annule la source en cours.
	editor._place_link(6, 2)
	editor._set_tool(ToolsScript.SELECT)
	_assert("link_cancel_tool_change", editor._link_source.is_empty())
	editor._set_tool(ToolsScript.LINK)

	# 9. Round-trip : les liens sont sérialisés/rechargés.
	var snapshot: Dictionary = editor.apply_to_map_data()
	var reloaded: Variant = DocScript.new()
	reloaded.load_map(snapshot)
	_assert("link_roundtrip_next", (reloaded.get_element(a).get("links", {}).get("next", []) as Array).has(b))
	_assert("link_roundtrip_prev", (reloaded.get_element(b).get("links", {}).get("prev", []) as Array).has(a))
	_assert("link_roundtrip_segments", reloaded.link_segments().size() == 1)

	# 10. Déliaison via le signal de l'inspecteur (bouton « Délier »).
	editor._inspector.unlink_requested.emit(a, b)
	_assert("unlink_inspector_next", (editor.doc.get_element(a).get("links", {}).get("next", []) as Array).is_empty())
	_assert("unlink_inspector_prev", (editor.doc.get_element(b).get("links", {}).get("prev", []) as Array).is_empty())
	_assert("unlink_inspector_status", editor._status_lbl.text.contains("Lien supprimé"))
	_assert("unlink_inspector_overlay", editor._link_overlay.link_segments().is_empty())

	# 11. Le bouton « Délier » existe dans l'inspecteur pour un élément lié.
	editor.doc.clear_selection()
	editor._set_tool(ToolsScript.LINK)
	editor._place_link(2, 2)
	editor._place_link(4, 4)
	editor.doc.select_only(a)
	editor._refresh_panels()
	await process_frame
	_assert("inspector_delink_button", _find_button_containing(editor._inspector, "Délier") != null)
	_assert("inspector_link_path", _find_button_containing(editor._inspector, "Lier vers") != null)

	# 11a. Cible d'un lien : le lien entrant est listé avec « Délier ».
	editor.doc.select_only(b)
	editor._refresh_panels()
	await process_frame
	_assert("inspector_delink_incoming", _find_button_containing(editor._inspector, "Délier") != null)

	# 11b. « Lier vers… » depuis l'inspecteur arme l'outil avec la source.
	editor._inspector.link_mode_requested.emit(a)
	_assert("inspector_link_mode_source", editor._link_source == a)
	_assert("inspector_link_mode_tool", editor._tool == ToolsScript.LINK)
	editor._cancel_link()

	# 12. Suppression d'un élément cible : la référence est nettoyée.
	editor.doc.remove_element(b)
	_assert("link_removed_with_element", (editor.doc.get_element(a).get("links", {}).get("next", []) as Array).is_empty())

	# 13. Masquage des arêtes (les données restent).
	editor.set_links_visible(false)
	_assert("links_hidden", not editor.links_visible() and not editor._link_overlay.links_visible())
	editor.set_links_visible(true)
	_assert("links_shown_again", editor.links_visible() and editor._link_overlay.links_visible())

	# 14. Aperçu (lecture seule) : arêtes toujours affichées, sans édition.
	editor._set_tool(ToolsScript.LINK)
	editor._place_link(2, 2)
	editor._place_link(6, 2)
	editor.set_editable(false)
	await process_frame
	_assert("preview_readonly_overlay", editor._link_overlay.link_segments().size() == 1)
	_assert("preview_overlay_visible", editor._link_overlay.visible and editor._link_overlay.links_visible())
	editor._on_cell_clicked(2, 2)
	_assert("preview_no_link_edit", editor._link_source.is_empty() \
		and editor._link_overlay.link_segments().size() == 1)
	editor.set_editable(true)

	editor.queue_free()
	await process_frame

# ===========================================================================
# Overlay : math pixels + dessin SubViewport
# ===========================================================================

func _test_overlay(md) -> void:
	var blank: Dictionary = md.create_blank_map("Overlay liens", "general", "local")
	_map_ids.append(str(blank.get("id", "")))
	var doc: Variant = DocScript.new()
	doc.load_map(blank)
	var marker_id: String = doc.add_element({ "x": 2.0, "y": 2.0, "markerType": "poi", "type": "poi", "label": "M" }, "marker", "M")
	var prop_id: String = doc.add_element({
		"x": 5.0, "y": 5.0, "w": 2.0, "h": 2.0, "asset": "", "label": "Décor P", "standing": false,
	}, "prop", "P")
	_assert("overlay_doc_link", doc.link_elements(marker_id, prop_id))

	var overlay: Control = OverlayScript.new()
	overlay.set_document(doc)
	_assert("overlay_segments", overlay.link_segments().size() == 1)
	var pixels: Array = overlay.link_pixels()
	_assert("overlay_pixels", pixels.size() == 1)
	var pixel: Dictionary = pixels[0]
	# Sans renderer : taille de case 16 par défaut, pan nul.
	# Marqueur (case) : centre = (x + 0.5) * 16 ; décor (centré) = x * 16.
	_assert("overlay_pixel_cell_kind", (pixel.get("from", Vector2.ZERO) as Vector2).is_equal_approx(Vector2(40, 40)))
	_assert("overlay_pixel_center_kind", (pixel.get("to", Vector2.ZERO) as Vector2).is_equal_approx(Vector2(80, 80)))
	_assert("overlay_pixel_ids", str(pixel.get("fromId", "")) == marker_id and str(pixel.get("toId", "")) == prop_id)

	# Dessin réel dans un SubViewport (le _draw ne doit pas planter).
	var viewport := SubViewport.new()
	viewport.size = Vector2i(320, 240)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(viewport)
	var drawn: Control = OverlayScript.new()
	viewport.add_child(drawn)
	drawn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	drawn.set_document(doc)
	for _i in range(6):
		await process_frame
	_assert("overlay_draw_ran", drawn.get_draw_count() > 0)

	# Masqué : le dessin existe mais rien n'est tracé (aucune crash).
	drawn.set_links_visible(false)
	for _i in range(4):
		await process_frame
	_assert("overlay_draw_hidden", drawn.get_draw_count() > 0 and not drawn.links_visible())

	# Source en attente : halo dessiné sans crash.
	drawn.set_links_visible(true)
	drawn.set_pending_source(marker_id)
	drawn.queue_redraw()
	for _i in range(4):
		await process_frame
	_assert("overlay_pending_draw", drawn.get_draw_count() > 0)

	drawn.queue_free()
	viewport.queue_free()
	overlay.free()
	await process_frame

# ===========================================================================
# Carte monde : locationLinks restent le comportement
# ===========================================================================

func _test_world_links(md) -> void:
	var local: Dictionary = md.create_blank_map("Cible locale", "general", "local")
	_map_ids.append(str(local.get("id", "")))
	var world_blank: Dictionary = md.create_blank_map("Monde liens", "general", "world")
	_map_ids.append(str(world_blank.get("id", "")))
	_assert("world_map", md.is_world_map(world_blank))

	var editor: Control = await _make_editor_from(md, world_blank)
	# L'outil Lier en monde conserve les options « scène locale ».
	editor._link_target = str(local.get("id", ""))
	editor._set_tool(ToolsScript.LINK)
	_assert("world_link_tool", editor._tool == ToolsScript.LINK)
	_assert("world_link_options", editor._link_target_select != null)
	_assert("world_link_target_selected", _option_selected_metadata(editor._link_target_select) == str(local.get("id", "")))

	editor._place_link(3, 3)
	_assert("world_location_link_created", editor.doc.count_of_kind("link") == 1)
	var snapshot: Dictionary = editor.apply_to_map_data()
	_assert("world_location_links_ser", (snapshot.get("locationLinks", []) as Array).size() == 1)
	_assert("world_generic_links_absent", editor._link_overlay.link_segments().is_empty())

	var reloaded: Variant = DocScript.new()
	reloaded.load_map(snapshot)
	_assert("world_location_links_roundtrip", reloaded.count_of_kind("link") == 1)

	# Suppression du lien monde (Del) : comportement historique conservé.
	editor.doc.select_all()
	editor._unhandled_input(_key_event(KEY_DELETE))
	_assert("world_link_deleted", editor.doc.count_of_kind("link") == 0)

	editor.queue_free()
	await process_frame

# ===========================================================================
# Utilitaires
# ===========================================================================

func _make_editor(md, title: String) -> Control:
	var blank: Dictionary = md.create_blank_map(title, "general", "local")
	_map_ids.append(str(blank.get("id", "")))
	return await _make_editor_from(md, blank)

func _make_editor_from(_md, map_data: Dictionary) -> Control:
	var editor: Control = load("res://scenes/map_viewer/simple_editor.tscn").instantiate()
	get_root().add_child(editor)
	editor.size = Vector2(1280, 800)
	await process_frame
	editor.load_map(map_data)
	await process_frame
	return editor

func _key_event(keycode: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	return event

func _option_selected_metadata(option: OptionButton) -> String:
	if option == null or option.selected < 0:
		return ""
	return str(option.get_item_metadata(option.selected))

func _find_checkbox(root: Node, text: String) -> CheckBox:
	if root == null:
		return null
	for child in root.get_children(true):
		if child is CheckBox and (child as CheckBox).text.contains(text):
			return child as CheckBox
		var found := _find_checkbox(child, text)
		if found != null:
			return found
	return null

func _find_button_containing(root: Node, text: String) -> Button:
	if root == null:
		return null
	for child in root.get_children(true):
		if child is Button:
			var btn := child as Button
			if btn.text.contains(text) or btn.tooltip_text.contains(text):
				return btn
		var found := _find_button_containing(child, text)
		if found != null:
			return found
	return null

func _cleanup_maps(md) -> void:
	for map_id_variant in _map_ids:
		var map_id := str(map_id_variant)
		if not map_id.is_empty() and not md.get_by_id(map_id).is_empty():
			md.delete_map(map_id)

func _assert(name: String, cond: bool) -> void:
	if not cond:
		print("simple_editor_links_test:FAIL at ", name)
		_failed = true
