extends SceneTree

## Persistance résistante (`core/persistence/game_storage.gd`) — écriture
## atomique `.tmp` + secours `.bak` (P0.2 du bilan 3D/UI-UX).
##
## Contrats vérifiés :
##   1. `save_json` écrit le contenu complet et ne laisse pas de `.tmp` ;
##   2. une seconde sauvegarde conserve la version précédente en `.bak` ;
##   3. un fichier principal corrompu ou absent → `load_json` relit `.bak` ;
##   4. sans `.bak`, un fichier corrompu reste `null` (contrat historique).

const GameStorage := preload("res://scripts/core/persistence/game_storage.gd")

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var path := "user://game_storage_atomic_test.json"
	var bak := path + GameStorage.BACKUP_SUFFIX
	var tmp := path + GameStorage.TEMP_SUFFIX
	_clean(path)

	# 1) Écriture simple : contenu présent, aucun `.tmp` résiduel.
	_assert("save_ok", GameStorage.save_json(path, {"v": 1}))
	_assert("save_no_tmp", not FileAccess.file_exists(tmp))
	_assert("save_content", _read_raw(path).contains("\"v\""))

	# 2) Seconde sauvegarde : `.bak` = version précédente, principal = nouvelle.
	_assert("save2_ok", GameStorage.save_json(path, {"v": 2}))
	_assert("save2_bak_kept", FileAccess.file_exists(bak))
	var first = GameStorage._read_json_file(bak)
	_assert("save2_bak_previous", first is Dictionary and first.get("v") == 1)
	var second = GameStorage.load_json(path)
	_assert("save2_main_current", second is Dictionary and second.get("v") == 2)

	# 3) Principal corrompu → repli sur `.bak` (perte au pire de la dernière
	#    sauvegarde, jamais du fichier entier).
	_write_raw(path, "{ tronqué")
	var recovered = GameStorage.load_json(path)
	_assert("corrupt_falls_back", recovered is Dictionary and recovered.get("v") == 1)

	# 3b) Principal absent → même repli.
	GameStorage.remove_file_if_exists(path)
	var recovered2 = GameStorage.load_json(path)
	_assert("missing_falls_back", recovered2 is Dictionary and recovered2.get("v") == 1)

	# 4) Sans `.bak`, corrompu → `null` (contrat historique inchangé).
	GameStorage.remove_file_if_exists(bak)
	_write_raw(path, "{ tronqué")
	_assert("corrupt_without_bak", GameStorage.load_json(path) == null)

	_clean(path)
	print("game_storage_atomic_test:FAIL" if _failed else "game_storage_atomic_test:PASS")
	quit(1 if _failed else 0)

func _read_raw(path: String) -> String:
	return FileAccess.get_file_as_string(path)

func _write_raw(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(text)

func _clean(path: String) -> void:
	for p in [path, path + GameStorage.BACKUP_SUFFIX, path + GameStorage.TEMP_SUFFIX]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)

func _assert(name: String, cond: bool) -> void:
	if not cond:
		_failed = true
		print("game_storage_atomic_test:FAIL at ", name)
