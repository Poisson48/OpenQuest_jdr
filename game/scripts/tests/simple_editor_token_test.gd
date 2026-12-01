extends SceneTree

## Éditeur 2D simple : outil Token (PJ / PNJ).
## Couvre la pose via l'API éditeur, la sérialisation `playDefaults.tokens`,
## l'affichage (`InteractiveMap.tokens`), l'inspecteur / l'outliner, l'undo/redo,
## la gomme, le round-trip et le drapeau « modifications non enregistrées ».

const ToolsScript := preload("res://scripts/maps/editor/map_editor_tools.gd")
const CharactersScript := preload("res://scripts/maps/simple/simple_characters.gd")
var DocScript: GDScript

var _failed: bool = false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var md = get_root().get_node("MapData")
	var gd = get_root().get_node_or_null("GameData")

	_test_tools()
	DocScript = load("res://scripts/maps/editor/map_edit_document.gd")
	_test_document_tokens(md)
	var map_id: String = await _test_editor_tool(md, gd)
	await _test_quit_guard(md, map_id)

	if _failed:
		quit(1)
		return
	print("simple_editor_token_test:PASS")
	quit(0)

func _test_tools() -> void:
	_assert("simple_has_token", ToolsScript.is_simple_tool(ToolsScript.TOKEN))
	_assert("token_is_pose_tool", ToolsScript.is_pose_tool(ToolsScript.TOKEN))
	var place_ids: Array = []
	for def_variant in ToolsScript.simple_defs_in_group("place"):
		place_ids.append(str((def_variant as Dictionary).get("id", "")))
	_assert("token_in_place_group", place_ids.has(ToolsScript.TOKEN))
	_assert("token_shortcut", ToolsScript.tool_for_shortcut("1") == ToolsScript.TOKEN)

func _test_document_tokens(md) -> void:
	var blank: Dictionary = md.create_blank_map("Tokens doc", "general", "local")
	var doc: Variant = DocScript.new()
	doc.load_map(blank)
	_assert("doc_clean_after_load", not doc.is_dirty())

	var npc_id: String = doc.add_element({
		"x": 3.0, "y": 2.0, "tokenKind": "npc", "kind": "npc",
		"label": "Lyse", "role": "Garde", "image": "", "color": "#7fb0d9",
	}, DocScript.KIND_TOKEN, "Token")
	_assert("doc_add_token", doc.count_of_kind(DocScript.KIND_TOKEN) == 1)
	_assert("doc_dirty_after_add", doc.is_dirty())

	var snapshot: Dictionary = doc.to_map_data()
	var tokens: Array = snapshot.get("playDefaults", {}).get("tokens", [])
	_assert("ser_tokens", tokens.size() == 1)
	var tok: Dictionary = tokens[0]
	_assert("ser_token_id_stable", str(tok.get("id", "")) == npc_id)
	_assert("ser_token_kind", str(tok.get("kind", "")) == "npc")
	_assert("ser_token_role", str(tok.get("role", "")) == "Garde")
	_assert("ser_token_label", str(tok.get("label", "")) == "Lyse")
	_assert("ser_token_pos", float(tok.get("x", -1)) == 3.0 and float(tok.get("y", -1)) == 2.0)
	_assert("ser_token_image_empty", str(tok.get("image", "x")).is_empty())

	# Round-trip : rechargement sans doublon, id conservé.
	var reloaded: Variant = DocScript.new()
	reloaded.load_map(snapshot)
	_assert("roundtrip_token", reloaded.count_of_kind(DocScript.KIND_TOKEN) == 1)
	_assert("roundtrip_same_id", not reloaded.get_element(npc_id).is_empty())
	var again: Dictionary = reloaded.to_map_data()
	_assert("roundtrip_no_dup", (again.get("playDefaults", {}).get("tokens", []) as Array).size() == 1)

	# Undo / redo de la pose.
	doc.undo()
	_assert("doc_undo_token", doc.count_of_kind(DocScript.KIND_TOKEN) == 0)
	doc.redo()
	_assert("doc_redo_token", doc.count_of_kind(DocScript.KIND_TOKEN) == 1)
	doc.mark_saved()
	_assert("doc_clean_after_mark_saved", not doc.is_dirty())
	doc.remove_element(npc_id)
	_assert("doc_remove_token", doc.count_of_kind(DocScript.KIND_TOKEN) == 0)
	_assert("doc_dirty_after_remove", doc.is_dirty())

func _test_editor_tool(md, gd) -> String:
	var blank: Dictionary = md.create_blank_map("Tokens UI", "general", "local")
	var map_id := str(blank.get("id", ""))
	var editor: Control = load("res://scenes/map_viewer/simple_editor.tscn").instantiate()
	get_root().add_child(editor)
	editor.size = Vector2(1280, 800)
	await process_frame
	editor.load_map(blank)
	await process_frame

	# 1. L'outil Token est présent dans la barre et ouvre ses options.
	_assert("ui_token_button", editor._tool_buttons.has(ToolsScript.TOKEN))
	editor._set_tool(ToolsScript.TOKEN)
	await process_frame
	_assert("ui_tool_selected", editor._tool == ToolsScript.TOKEN)
	_assert("ui_token_type_button", _find_button_containing(editor._tool_options, "PJ") != null)
	_assert("ui_token_options", editor._tool_options.get_child_count() >= 5)
	_assert("ui_clean_after_load", not editor.has_unsaved_changes())

	# Bascule PNJ → PJ : rôle par défaut compatible avec la feuille pixel.
	editor._token_kind = "npc"
	editor._token_label = "PNJ"
	editor._token_role = ""
	editor._set_token_kind("member")
	_assert("ui_pj_default_role", editor._token_role == "Aventurier")
	_assert("pj_sprite_match", CharactersScript.has_sprite(editor._token_role, editor._token_label))
	editor._set_token_kind("npc")
	_assert("ui_back_to_npc", editor._token_kind == "npc")

	# 2. Pose d'un PNJ via l'API éditeur (nom + rôle pour le chibi pixel).
	editor._token_kind = "npc"
	editor._token_label = "Lyse"
	editor._token_role = "Garde"
	editor._place_token(3, 2)
	await process_frame
	_assert("ui_place_token", editor.doc.count_of_kind(DocScript.KIND_TOKEN) == 1)
	_assert("ui_token_visible", editor._imap.tokens.size() == 1)
	_assert("ui_dirty_after_place", editor.has_unsaved_changes())
	_assert("pixel_atlas_active", editor._imap._pixel_active)
	_assert("pixel_sprite_match", CharactersScript.has_sprite("Garde", "Lyse"))

	var placed_id := ""
	for elem_variant in editor.doc.elements_of_kind(DocScript.KIND_TOKEN):
		placed_id = str((elem_variant as Dictionary).get("id", ""))
	var snapshot: Dictionary = editor.apply_to_map_data()
	var tokens: Array = snapshot.get("playDefaults", {}).get("tokens", [])
	_assert("ui_ser_one_token", tokens.size() == 1)
	_assert("ui_ser_kind_npc", str((tokens[0] as Dictionary).get("kind", "")) == "npc")
	_assert("ui_ser_label", str((tokens[0] as Dictionary).get("label", "")) == "Lyse")
	_assert("ui_ser_role", str((tokens[0] as Dictionary).get("role", "")) == "Garde")

	# 3. Clic sur un token existant : sélection, pas de doublon.
	editor._place_token(3, 2)
	await process_frame
	_assert("ui_click_selects", editor.doc.count_of_kind(DocScript.KIND_TOKEN) == 1)
	_assert("ui_click_selection", editor.doc.selection().has(placed_id))

	# 4. Inspecteur + outliner connaissent le token.
	editor._refresh_panels()
	await process_frame
	_assert("ui_inspector_token", editor._inspector.get_child_count() > 0)
	_assert("ui_inspector_kind_selector", _find_option_with_metadata(editor._inspector, "member") != null)
	_assert("ui_outliner_lists_token", _find_button_containing(editor._outliner, "Lyse") != null)

	# 5. Modification nom / rôle / type depuis le document (API inspecteur).
	editor.doc.modify_element(placed_id, {"label": "Marta", "role": "Marchande", "tokenKind": "member"}, "Édition token")
	editor._sync_view()
	_assert("ui_modify_label", str(editor.doc.get_element(placed_id).get("label", "")) == "Marta")
	_assert("ui_modify_kind", str(editor.doc.get_element(placed_id).get("tokenKind", "")) == "member")
	_assert("ui_modify_in_view", editor._imap.tokens.size() == 1 \
		and str((editor._imap.tokens[0] as Dictionary).get("label", "")) == "Marta")

	# 6. Undo / redo de la modification.
	editor.doc.undo()
	_assert("ui_modify_undo", str(editor.doc.get_element(placed_id).get("label", "")) == "Lyse")
	editor.doc.redo()
	_assert("ui_modify_redo", str(editor.doc.get_element(placed_id).get("label", "")) == "Marta")

	# 7. Second token puis gomme (outil ERASE) et undo.
	editor._token_kind = "npc"
	editor._token_label = "PNJ"
	editor._token_role = ""
	editor._place_token(5, 4)
	await process_frame
	_assert("ui_second_token", editor.doc.count_of_kind(DocScript.KIND_TOKEN) == 2)
	editor._set_tool(ToolsScript.ERASE)
	editor._on_cell_clicked(5, 4)
	await process_frame
	_assert("ui_erase_token", editor.doc.count_of_kind(DocScript.KIND_TOKEN) == 1)
	editor.doc.undo()
	_assert("ui_erase_undo", editor.doc.count_of_kind(DocScript.KIND_TOKEN) == 2)

	# 8. Les marqueurs restent dessinés par la carte, pas dupliqués en tokens.
	editor._set_tool(ToolsScript.MARKER)
	editor._place_marker(7, 6)
	await process_frame
	var with_marker: Dictionary = editor.apply_to_map_data()
	_assert("ui_marker_in_play_tokens", (with_marker.get("playDefaults", {}).get("tokens", []) as Array).size() == 3)
	_assert("ui_view_skips_markers", editor._imap.tokens.size() == 2)

	# 9. Sauvegarde puis rechargement (round-trip éditeur) sans doublon.
	var saved: Dictionary = editor.apply_to_map_data()
	editor.mark_saved()
	_assert("ui_clean_after_save", not editor.has_unsaved_changes())
	editor.load_map(saved)
	await process_frame
	var reloaded_tokens: Array = editor.apply_to_map_data().get("playDefaults", {}).get("tokens", [])
	_assert("ui_reload_tokens", reloaded_tokens.size() == 3)
	var npc_seen := 0
	var marker_seen := 0
	for token_variant in reloaded_tokens:
		var token: Dictionary = token_variant
		if str(token.get("kind", "")) == "marker":
			marker_seen += 1
		else:
			npc_seen += 1
	_assert("ui_reload_no_dup", npc_seen == 2 and marker_seen == 1)
	_assert("ui_clean_after_reload", not editor.has_unsaved_changes())

	# 10. Persistance MapData + visibilité en session simple (mêmes
	#     playDefaults.tokens que la session).
	md.update_map(saved)
	var stored: Dictionary = md.get_by_id(map_id)
	_assert("persist_tokens", (md.ensure_play_defaults(stored).get("tokens", []) as Array).size() == 3)
	# La session simple lit les mêmes `playDefaults.tokens` via GameData.
	if gd != null:
		gd.active_game = {
			"id": "test-simple-tokens", "status": "playing", "scenarioId": "demo-crypte",
			"mapIds": [map_id],
			"party": [{"id": "hero-1", "name": "Aria", "hp": 12, "isPlayer": true}],
			"mapPlayState": {}, "mapNavigation": {"view": "world"}, "mapModeOverrides": {},
		}
		gd.ensure_map_play_state()
		_assert("session_tokens", gd.get_map_play_tokens(map_id).size() == 3)
	else:
		print("simple_editor_token_test:SKIP session_tokens (GameData indisponible)")

	# 11. Caché aux joueurs : le drapeau suit la sérialisation.
	editor._set_tool(ToolsScript.TOKEN)
	editor._token_gm_only = true
	editor._place_token(9, 8)
	await process_frame
	var gm_snapshot: Dictionary = editor.apply_to_map_data()
	var gm_token: Dictionary = {}
	for token_variant in gm_snapshot.get("playDefaults", {}).get("tokens", []):
		var token: Dictionary = token_variant
		if bool(token.get("gmOnly", false)):
			gm_token = token
	_assert("gm_only_flag", not gm_token.is_empty() and not str(gm_token.get("id", "")).is_empty())
	editor.mark_saved()

	editor.queue_free()
	await process_frame
	return map_id

## Garde de sauvegarde du bouton « Retour au Hub » (map_viewer) : dialogue à
## trois issues seulement quand l'éditeur a des modifications non enregistrées.
func _test_quit_guard(md, map_id: String) -> void:
	md.preview_map_id = map_id
	md.editor_mode = "edit"
	var viewer: Control = load("res://scenes/map_viewer.tscn").instantiate()
	get_root().add_child(viewer)
	await process_frame
	_assert("viewer_simple_editor", viewer._simple_editor != null and viewer._simple_editor.visible)
	_assert("viewer_clean_at_open", not viewer._active_editor_has_unsaved_changes())

	# Une édition non sauvegardée doit armer la garde.
	viewer._simple_editor._set_tool(ToolsScript.TOKEN)
	viewer._simple_editor._token_label = "Garde"
	viewer._simple_editor._token_role = "Garde"
	viewer._simple_editor._place_token(2, 9)
	await process_frame
	_assert("viewer_dirty_after_edit", viewer._active_editor_has_unsaved_changes())

	var dialog: ConfirmationDialog = viewer._ensure_quit_dialog()
	_assert("viewer_dialog_ok_label", dialog.get_ok_button().text == "Sauvegarder")
	_assert("viewer_dialog_cancel_label", dialog.get_cancel_button().text == "Annuler")
	_assert("viewer_dialog_third_choice", _find_button_containing(dialog, "Quitter sans sauver") != null)

	# Retour au Hub avec travail en cours : le dialogue s'ouvre (pas de sortie).
	viewer._request_back_to_hub()
	await process_frame
	_assert("viewer_dialog_shown", dialog.visible)
	dialog.hide()

	# Après sauvegarde, la garde retombe : plus de dialogue.
	viewer._save_map()
	_assert("viewer_clean_after_save", not viewer._active_editor_has_unsaved_changes())
	viewer.queue_free()
	await process_frame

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

func _assert(name: String, cond: bool) -> void:
	if not cond:
		print("simple_editor_token_test:FAIL at ", name)
		_failed = true
