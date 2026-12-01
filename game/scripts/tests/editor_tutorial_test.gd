extends SceneTree

## Tutoriel intégré de l'éditeur (`maps/editor/v2/tutorial.gd`) — P1.13
## (parcours guidé 5 étapes façon Sims). Vérifie le défilement des étapes, les
## signaux, la persistance du drapeau et les deux fins (Terminer / Passer).

const TutorialScript := preload("res://scripts/maps/editor/v2/tutorial.gd")
const GameStorage := preload("res://scripts/core/persistence/game_storage.gd")

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	# État vierge : aucun drapeau de tutoriel (y compris les copies `.bak`/`.tmp`
	# de la persistance atomique).
	_clean_flags()
	_assert("flag_initially_clear", not TutorialScript.is_editor_done())

	var t = TutorialScript.new()
	get_root().add_child(t)
	await process_frame

	_assert("five_steps", TutorialScript.STEPS.size() == 5)
	_assert("starts_visible", t.visible)
	_assert("title_step0", t._title_lbl.text.contains("Bienvenue"))
	_assert("progress_step0", t._progress_lbl.text == "Étape 1 / 5")

	var steps_seen: Array = []
	t.step_changed.connect(func(i: int, total: int): steps_seen.append([i, total]))
	var fins: Array = []
	t.finished.connect(func(skipped: bool): fins.append(skipped))

	# Défilement jusqu'à la dernière étape.
	for i in range(TutorialScript.STEPS.size() - 1):
		t._advance()
	_assert("advanced_to_last", steps_seen.back() == [4, 5])
	_assert("last_is_finish", t._btn_next.text.contains("Terminer"))

	# Terminer → fin naturelle + drapeau persisté.
	t._advance()
	_assert("finished_clean", fins == [false])
	_assert("flag_set", TutorialScript.is_editor_done())
	_assert("hidden_after_finish", not t.visible)

	# Rejoue puis « Passer » → fin anticipée, drapeau inchangé.
	t.visible = true
	t.show_step(0)
	t._btn_skip.pressed.emit()
	_assert("finished_skipped", fins == [false, true])
	_assert("flag_still_set", TutorialScript.is_editor_done())

	_clean_flags()
	t.queue_free()
	print("editor_tutorial_test:FAIL" if _failed else "editor_tutorial_test:PASS")
	quit(1 if _failed else 0)

## Supprime le fichier de drapeaux ET ses copies `.bak`/`.tmp` (persistance
## atomique : un `.bak` résiduel ferait recharger le drapeau au test suivant).
func _clean_flags() -> void:
	for suffix in ["", GameStorage.BACKUP_SUFFIX, GameStorage.TEMP_SUFFIX]:
		GameStorage.remove_file_if_exists(TutorialScript.FLAGS_PATH + suffix)

func _assert(name: String, cond: bool) -> void:
	if not cond:
		_failed = true
		print("editor_tutorial_test:FAIL at ", name)
