extends SceneTree

## Toast d'éditeur (`maps/editor/v2/toast.gd`) — affichage animé, idempotence,
## disparition automatique (P1 « toasts animés » du bilan 3D/UI-UX).

const ToastScript := preload("res://scripts/maps/editor/v2/toast.gd")

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var toast = ToastScript.new()
	get_root().add_child(toast)
	await process_frame

	_assert("hidden_initially", not toast.visible)
	_assert("show_empty_rejected", not toast.show_text("   "))
	_assert("show_first", toast.show_text("Mur 3D : 3 segments créés"))
	_assert("visible_after_show", toast.visible)
	_assert("idempotent", not toast.show_text("Mur 3D : 3 segments créés"))
	_assert("replace_text", toast.show_text("Carte enregistrée"))
	await create_timer(0.3).timeout
	_assert("faded_in", toast.modulate.a > 0.5)

	# Durée courte → disparition automatique (fondu compris).
	_assert("show_short", toast.show_text("Bref", 0.25))
	await create_timer(1.2).timeout
	_assert("auto_hidden", not toast.visible and toast.modulate.a == 0.0)

	# Réaffichage après disparition, puis coupe immédiate.
	_assert("reshow", toast.show_text("Encore") and toast.visible)
	toast.hide_now()
	_assert("hide_now", not toast.visible)

	toast.queue_free()
	print("editor_toast_test:FAIL" if _failed else "editor_toast_test:PASS")
	quit(1 if _failed else 0)

func _assert(name: String, cond: bool) -> void:
	if not cond:
		_failed = true
		print("editor_toast_test:FAIL at ", name)
