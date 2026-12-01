extends SceneTree

## Import / export JSON de carte (éditeur 2D simple) + import de décors dans la
## bibliothèque simple. Les dialogues natifs ne sont pas testables en headless :
## on teste les méthodes publiques (export_map_to_path / import_map_from_path /
## apply_imported_map / export_current_map) et l'import de la biblio
## (MapAssetLibrary.import_asset + SimpleLibraryPanel.import_assets).

const AssetLibraryScript := preload("res://scripts/maps/map_asset_library.gd")
const TEST_FILES := [
	"user://io_test_map.json",
	"user://io_test_map_2.json",
	"user://io_test_current.json",
	"user://io_test_new.json",
	"user://io_bad.json",
	"user://io_array.json",
	"user://io_empty.json",
	"user://io_object.json",
	"user://io_test_prop.png",
	"user://io_test_prop.txt",
]

var _failed: bool = false
var _imported_map_ids: Array = []

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var md = get_root().get_node("MapData")

	await _test_export_import(md)
	await _test_invalid_imports(md)
	_test_decor_import()
	await _test_library_panel()

	_cleanup(md)
	if _failed:
		quit(1)
		return
	print("simple_map_io_test:PASS")
	quit(0)

# ===========================================================================
# Carte : export / import / round-trip
# ===========================================================================

func _test_export_import(md) -> void:
	var source: Dictionary = md.create_blank_map("Carte IO", "general", "local")
	var source_id := str(source.get("id", ""))
	_imported_map_ids.append(source_id)
	var pd: Dictionary = md.ensure_play_defaults(source)
	pd["tokens"] = [{
		"id": "tok-io-1", "x": 2.0, "y": 3.0, "kind": "npc",
		"label": "Garde IO", "role": "Garde",
	}]
	source["playDefaults"] = pd
	source["areas"] = [{
		"id": "area-io", "x": 5.0, "y": 5.0, "w": 2.0, "h": 2.0,
		"label": "Place IO", "category": "poi",
	}]
	md.update_map(source)
	source = md.get_by_id(source_id)

	md.preview_map_id = source_id
	md.editor_mode = "edit"
	var viewer: Control = load("res://scenes/map_viewer.tscn").instantiate()
	get_root().add_child(viewer)
	await process_frame
	_assert("viewer_loaded", viewer._simple_editor != null and viewer._simple_editor.visible)

	# Boutons présents en édition, masqués en aperçu.
	_assert("ui_import_button", viewer.get_node_or_null("%BtnImportJson") != null)
	_assert("ui_export_button", viewer.get_node_or_null("%BtnExportJson") != null)
	_assert("ui_io_status", viewer.get_node_or_null("%LblIoStatus") != null)
	_assert("ui_buttons_visible_edit", viewer.get_node("%BtnImportJson").visible \
		and viewer.get_node("%BtnExportJson").visible)
	viewer._edit_mode = false
	viewer._sync_chrome()
	_assert("ui_buttons_hidden_preview", not viewer.get_node("%BtnImportJson").visible \
		and not viewer.get_node("%BtnExportJson").visible)
	# En aperçu, l'action est refusée avec un message clair (pas de dialogue).
	viewer._open_json_import_dialog()
	_assert("preview_import_refused", viewer._io_status_lbl.text.contains("mode édition"))
	viewer._open_json_export_dialog()
	_assert("preview_export_refused", viewer._io_status_lbl.text.contains("mode édition"))
	viewer._edit_mode = true
	viewer._sync_chrome()

	# Dialogues natifs configurés + menu Échap simple branché sur l'import/export.
	_assert("import_dialog_config", viewer._json_import_dialog.access == FileDialog.ACCESS_FILESYSTEM \
		and viewer._json_import_dialog.file_mode == FileDialog.FILE_MODE_OPEN_FILE \
		and viewer._json_import_dialog.filters.size() > 0)
	_assert("export_dialog_config", viewer._json_export_dialog.access == FileDialog.ACCESS_FILESYSTEM \
		and viewer._json_export_dialog.file_mode == FileDialog.FILE_MODE_SAVE_FILE)
	var esc: Node = viewer._simple_editor.get_node_or_null("EscMenu")
	_assert("esc_menu_wired", esc != null \
		and esc.is_connected("import_json_pressed", Callable(viewer, "_open_json_import_dialog")) \
		and esc.is_connected("export_json_pressed", Callable(viewer, "_open_json_export_dialog")))

	# 1. Export JSON.
	var export_path := "user://io_test_map.json"
	var err: int = viewer.export_map_to_path(source, export_path)
	_assert("export_ok", err == OK)
	_assert("export_file_exists", FileAccess.file_exists(export_path))
	var raw := FileAccess.get_file_as_string(export_path)
	var parsed = JSON.parse_string(raw)
	_assert("export_json_object", parsed is Dictionary)
	_assert("export_indented", raw.contains("\n\t"))
	var exported: Dictionary = parsed
	_assert("export_id", str(exported.get("id", "")) == source_id)
	_assert("export_keeps_tokens", (exported.get("playDefaults", {}).get("tokens", []) as Array).size() == 1)
	_assert("export_keeps_areas", (exported.get("areas", []) as Array).size() == 1)

	# 2. Import du même id : mise à jour, pas de doublon.
	var imported: Dictionary = viewer.import_map_from_path(export_path)
	_assert("import_returns_map", not imported.is_empty())
	_assert("import_same_id", str(imported.get("id", "")) == source_id)
	_assert("import_upsert_no_dup", _count_maps(md, source_id) == 1)
	_assert("import_keeps_tokens", (md.get_by_id(source_id).get("playDefaults", {}).get("tokens", []) as Array).size() == 1)

	# 3. Round-trip : ré-export et relecture équivalents.
	var path2 := "user://io_test_map_2.json"
	_assert("reexport_ok", viewer.export_map_to_path(imported, path2) == OK)
	var again: Dictionary = viewer.read_map_from_path(path2)
	_assert("roundtrip_title", str(again.get("title", "")) == str(source.get("title", "")))
	_assert("roundtrip_width_height", int(again.get("width", 0)) == int(source.get("width", 0)) \
		and int(again.get("height", 0)) == int(source.get("height", 0)))
	_assert("roundtrip_tokens_equal",
		JSON.stringify(again.get("playDefaults", {}).get("tokens", [])) \
		== JSON.stringify(exported.get("playDefaults", {}).get("tokens", [])))
	_assert("roundtrip_areas_equal",
		JSON.stringify(again.get("areas", [])) == JSON.stringify(exported.get("areas", [])))

	# 4. Import d'une NOUVELLE carte : ajout au catalogue.
	var new_map := _make_test_map("test-io-imported-map", "Carte importée IO", 1)
	var new_path := "user://io_test_new.json"
	_assert("export_new_ok", viewer.export_map_to_path(new_map, new_path) == OK)
	var new_imported: Dictionary = viewer.import_map_from_path(new_path)
	_assert("import_new_added", not new_imported.is_empty() and not md.get_by_id("test-io-imported-map").is_empty())
	_imported_map_ids.append("test-io-imported-map")
	_assert("import_new_no_dup", _count_maps(md, "test-io-imported-map") == 1)

	# 5. Ré-import du même id modifié : écrase, sans doublon.
	var changed := new_imported.duplicate(true)
	changed["title"] = "Carte importée IO v2"
	var changed_pd: Dictionary = md.ensure_play_defaults(changed)
	var changed_tokens: Array = (changed_pd.get("tokens", []) as Array).duplicate(true)
	changed_tokens.append({"id": "tok-new-2", "x": 3.0, "y": 2.0, "kind": "npc", "label": "Second"})
	changed_pd["tokens"] = changed_tokens
	changed["playDefaults"] = changed_pd
	_assert("export_changed_ok", viewer.export_map_to_path(changed, new_path) == OK)
	var changed_imported: Dictionary = viewer.import_map_from_path(new_path)
	_assert("import_overwrite_title", str(changed_imported.get("title", "")) == "Carte importée IO v2")
	_assert("import_overwrite_tokens", (md.get_by_id("test-io-imported-map").get("playDefaults", {}).get("tokens", []) as Array).size() == 2)
	_assert("import_overwrite_no_dup", _count_maps(md, "test-io-imported-map") == 1)

	# 6. Export de la carte courante : le titre de l'éditeur est pris en compte
	#    et la garde de sauvegarde n'est PAS désarmée par un export.
	viewer._title_input.text = "Titre export courant"
	var current_path := "user://io_test_current.json"
	_assert("export_current_ok", viewer.export_current_map(current_path) == OK)
	var current_exported = JSON.parse_string(FileAccess.get_file_as_string(current_path))
	_assert("export_current_title", str((current_exported as Dictionary).get("title", "")) == "Titre export courant")
	_assert("export_current_clean", not viewer._active_editor_has_unsaved_changes())

	viewer._simple_editor.doc.add_element({
		"x": 1.0, "y": 1.0, "kind": "npc", "tokenKind": "npc", "label": "Dirty",
	}, "token", "Token")
	_assert("dirty_after_edit", viewer._active_editor_has_unsaved_changes())
	_assert("export_dirty_ok", viewer.export_current_map(current_path) == OK)
	_assert("export_preserves_guard", viewer._active_editor_has_unsaved_changes())
	viewer._simple_editor.mark_saved()
	_assert("guard_cleared_after_save", not viewer._active_editor_has_unsaved_changes())

	# 7. Le dialogue de confirmation d'import existe (modifs non sauvegardées).
	var confirm: ConfirmationDialog = viewer._ensure_import_confirm_dialog()
	_assert("import_confirm_ok_label", confirm.get_ok_button().text == "Importer")
	_assert("import_confirm_cancel_label", confirm.get_cancel_button().text == "Annuler")

	# 8. Import via le chemin UI (carte propre) : recharge la vue sans crash.
	viewer._on_json_import_selected(export_path)
	await process_frame
	_assert("ui_import_reloads", str(viewer._map_data.get("id", "")) == source_id)
	_assert("ui_import_edit_mode", viewer._edit_mode)

	viewer.queue_free()
	await process_frame

func _make_test_map(map_id: String, title: String, token_count: int) -> Dictionary:
	var tiles: Array = []
	tiles.resize(8 * 6)
	tiles.fill("grass")
	var tokens: Array = []
	for i in range(token_count):
		tokens.append({"id": "tok-new-%d" % i, "x": float(i + 1), "y": 1.0, "kind": "npc", "label": "PNJ %d" % i})
	return {
		"id": map_id,
		"title": title,
		"renderMode": "simple",
		"mapKind": "local",
		"roster": "general",
		"width": 8,
		"height": 6,
		"tiles": tiles,
		"markers": [],
		"locationLinks": [],
		"playDefaults": {
			"tokens": tokens,
			"effects": [], "zones": [], "fogRevealed": [], "lightRevealed": [], "viewState": {},
		},
	}

# ===========================================================================
# Carte : erreurs d'import/export
# ===========================================================================

func _test_invalid_imports(md) -> void:
	md.preview_map_id = ""
	var reader: Control = load("res://scenes/map_viewer.tscn").instantiate()
	get_root().add_child(reader)
	await process_frame
	_assert("invalid_viewer_methods", reader.has_method("import_map_from_path") \
		and reader.has_method("export_map_to_path"))

	var bad_path := "user://io_bad.json"
	_write_text(bad_path, "{ ceci n'est pas du JSON")
	_assert("bad_json_empty", reader.import_map_from_path(bad_path).is_empty())
	_assert("bad_json_error", reader.last_io_error().contains("JSON invalide"))

	var array_path := "user://io_array.json"
	_write_text(array_path, "[]")
	_assert("array_json_empty", reader.import_map_from_path(array_path).is_empty())
	_assert("array_json_error", not reader.last_io_error().is_empty())

	var missing := "user://io_missing_file.json"
	_assert("missing_file_empty", reader.import_map_from_path(missing).is_empty())
	_assert("missing_file_error", reader.last_io_error().contains("introuvable"))

	var empty_path := "user://io_empty.json"
	_write_text(empty_path, "")
	_assert("empty_file_empty", reader.import_map_from_path(empty_path).is_empty())
	_assert("empty_file_error", reader.last_io_error().contains("vide"))

	# Objet JSON valide mais sans dimensions : refusé proprement.
	var object_path := "user://io_object.json"
	_write_text(object_path, "{\"titre\": \"pas une carte\"}")
	_assert("no_dimensions_empty", reader.import_map_from_path(object_path).is_empty())
	_assert("no_dimensions_error", reader.last_io_error().contains("dimensions"))

	_assert("export_empty_map_fails", reader.export_map_to_path({}, "user://io_empty_export.json") != OK)
	_assert("export_empty_error", not reader.last_io_error().is_empty())
	_assert("export_empty_path_fails", reader.export_map_to_path({"id": "x"}, "") == ERR_INVALID_PARAMETER)

	# L'erreur d'import UI ne crash pas et laisse un message.
	reader._import_json_now(bad_path)
	_assert("ui_import_error_message", reader._io_status_lbl.text.contains("Import impossible"))

	reader.queue_free()
	await process_frame

# ===========================================================================
# Décors : import MapAssetLibrary
# ===========================================================================

func _test_decor_import() -> void:
	var source := _make_png("user://io_test_prop.png", 64, 64, Color(0.82, 0.34, 0.22, 1.0))
	_assert("decor_source_png", not source.is_empty())
	var entry: Dictionary = AssetLibraryScript.import_asset(source, "objects", "Décor IO", 1.5)
	_assert("decor_entry_created", not entry.is_empty())
	var asset_path := str(entry.get("path", ""))
	_assert("decor_copied", not asset_path.is_empty() and FileAccess.file_exists(asset_path))
	_assert("decor_in_user_assets", asset_path.begins_with("user://map_assets/props/objects/"))
	_assert("decor_category", str(entry.get("category", "")) == "objects")
	_assert("decor_name", str(entry.get("name", "")) == "Décor IO")
	_assert("decor_size", is_equal_approx(float(entry.get("size", 0.0)), 1.5))
	_assert("decor_ratio", float(entry.get("ratio", 0.0)) > 0.0)
	_assert("decor_listed", not _find_asset(asset_path).is_empty())

	# Fichier absent / extension refusée.
	_assert("decor_missing", (AssetLibraryScript.import_asset("user://absent.png", "objects") as Dictionary).is_empty())
	_assert("decor_empty_path", (AssetLibraryScript.import_asset("", "objects") as Dictionary).is_empty())
	var txt := "user://io_test_prop.txt"
	_write_text(txt, "pas une image")
	_assert("decor_bad_extension", (AssetLibraryScript.import_asset(txt, "objects") as Dictionary).is_empty())

	# Nettoyage de l'asset (index + fichier).
	_assert("decor_removed", AssetLibraryScript.remove_asset(asset_path))
	_assert("decor_removed_from_list", _find_asset(asset_path).is_empty())
	_assert("decor_removed_file", not FileAccess.file_exists(asset_path))

# ===========================================================================
# Biblio : panneau simple
# ===========================================================================

func _test_library_panel() -> void:
	var panel: Control = load("res://scenes/map_viewer/panels/library.tscn").instantiate()
	get_root().add_child(panel)
	await process_frame
	_assert("library_import_button", panel.get_node_or_null("%BtnImportProps") != null)
	_assert("library_import_hint", panel.get_node_or_null("%LblImportHint") != null)
	_assert("library_refresh_button", panel.get_node_or_null("%BtnRefreshProps") != null)

	var refreshed := [false]
	panel.refresh_assets_pressed.connect(func(): refreshed[0] = true)
	var imported_flag := [false]
	panel.assets_imported.connect(func(_count, _cat): imported_flag[0] = true)

	var source := _make_png("user://io_test_prop.png", 96, 64, Color(0.2, 0.5, 0.3, 1.0))
	_assert("library_source_png", not source.is_empty())
	var entries: Array = panel.import_assets([source], "furniture", 2.5)
	_assert("library_import_entry", entries.size() == 1)
	var entry: Dictionary = entries[0]
	var asset_path := str(entry.get("path", ""))
	_assert("library_asset_copied", FileAccess.file_exists(asset_path))
	_assert("library_asset_category", str(entry.get("category", "")) == "furniture")
	_assert("library_asset_size", is_equal_approx(float(entry.get("size", 0.0)), 2.5))
	_assert("library_refresh_emitted", refreshed[0])
	_assert("library_assets_imported_signal", imported_flag[0])
	_assert("library_hint_text", panel.get_node("%LblImportHint").text.contains("importé"))

	await process_frame
	var grid := panel.get_node("%PropGrid")
	_assert("library_grid_rebuilt", _count_button_descendants(grid) >= 1)

	# Import invalide : aucun crash, message explicite.
	var none: Array = panel.import_assets(["user://absent.png"], "furniture", 0.0)
	_assert("library_import_invalid", none.is_empty())
	_assert("library_invalid_hint", panel.get_node("%LblImportHint").text.contains("Aucun décor importé"))

	# Chemin UI : la taille du panneau est appliquée aux décors importés.
	_assert("library_size_spin", panel.get_node_or_null("%PropImportSize") != null)
	panel._prop_category = "furniture"
	panel.get_node("%PropImportSize").value = 3.25
	panel._on_import_files_selected(PackedStringArray([source]))
	await process_frame
	var ui_entry: Dictionary = _find_asset_by_size("furniture", 3.25)
	_assert("library_ui_import_entry", not ui_entry.is_empty())
	var ui_asset_path := str(ui_entry.get("path", ""))
	if not ui_asset_path.is_empty():
		AssetLibraryScript.remove_asset(ui_asset_path)

	AssetLibraryScript.remove_asset(asset_path)
	panel.queue_free()
	await process_frame

# ===========================================================================
# Utilitaires
# ===========================================================================

func _count_maps(md, map_id: String) -> int:
	var count := 0
	for map_variant in md.maps:
		if str((map_variant as Dictionary).get("id", "")) == map_id:
			count += 1
	return count

func _find_asset(asset_path: String) -> Dictionary:
	for entry_variant in AssetLibraryScript.list_assets():
		if str((entry_variant as Dictionary).get("path", "")) == asset_path:
			return entry_variant
	return {}

func _find_asset_by_size(category_id: String, size: float) -> Dictionary:
	for entry_variant in AssetLibraryScript.list_assets(category_id):
		var entry: Dictionary = entry_variant
		if is_equal_approx(float(entry.get("size", 0.0)), size):
			return entry
	return {}

func _make_png(path: String, width: int, height: int, color: Color) -> String:
	var img := Image.create(width, height, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return path if img.save_png(path) == OK else ""

func _write_text(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(text)
		file = null

func _count_button_descendants(root: Node) -> int:
	var count := 0
	for child in root.get_children():
		if child is Button:
			count += 1
		count += _count_button_descendants(child)
	return count

func _cleanup(md) -> void:
	for entry_variant in AssetLibraryScript.load_index():
		var entry_path := str((entry_variant as Dictionary).get("path", ""))
		if entry_path.contains("io_test_prop"):
			AssetLibraryScript.remove_asset(entry_path)
	for path_variant in TEST_FILES:
		var path := str(path_variant)
		if not path.begins_with("user://"):
			continue
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	for map_id_variant in _imported_map_ids:
		var map_id := str(map_id_variant)
		if not map_id.is_empty() and not md.get_by_id(map_id).is_empty():
			md.delete_map(map_id)

func _assert(name: String, cond: bool) -> void:
	if not cond:
		print("simple_map_io_test:FAIL at ", name)
		_failed = true
