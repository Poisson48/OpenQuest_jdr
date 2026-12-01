extends SceneTree

## Presets de fonds illustrés — catalogue double-face (prompt IA + brief graphiste).
## Headless (ligne PASS, exit 0).

const PresetsScript := preload("res://scripts/maps/simple/illustrated_presets.gd")

var _failed := false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame

	_assert("presets_loaded", PresetsScript.count() >= 6)
	var items: Array = PresetsScript.menu_items()
	_assert("menu_items_count", items.size() == PresetsScript.count())
	var ids: Array = []
	for item_variant in items:
		ids.append(str((item_variant as Dictionary).get("id", "")))
	for expected in ["village", "donjon", "foret", "cite", "monde", "camp"]:
		_assert("preset_present_%s" % expected, ids.has(expected))

	# Chaque preset : id, label, prompt non vide avec négatif, brief complet.
	for preset_variant in PresetsScript.all():
		var preset: Dictionary = preset_variant
		var pid := str(preset.get("id", ""))
		_assert("preset_%s_label" % pid, not str(preset.get("label", "")).is_empty())
		_assert("preset_%s_prompt" % pid, not str(preset.get("prompt", "")).is_empty())
		var prompt_text: String = PresetsScript.prompt_text(pid)
		_assert("preset_%s_prompt_text" % pid, prompt_text.length() > 80)
		_assert("preset_%s_negative" % pid, prompt_text.contains("Negative prompt:"))
		_assert("preset_%s_no_grid_prompt" % pid,
			str(preset.get("prompt", "")).to_lower().contains("no grid"))
		var brief: String = PresetsScript.brief_markdown(pid)
		_assert("preset_%s_brief_intent" % pid, brief.contains("## Intention de jeu"))
		_assert("preset_%s_brief_livrables" % pid, brief.contains("## Livrables"))
		_assert("preset_%s_brief_droits" % pid, brief.contains("## Droits"))
		_assert("preset_%s_brief_prompt" % pid, brief.contains("Negative prompt:"))
		var brief_dict = preset.get("brief", {})
		_assert("preset_%s_brief_fields" % pid, brief_dict is Dictionary
			and not str((brief_dict as Dictionary).get("intent", "")).is_empty()
			and not str((brief_dict as Dictionary).get("rights", "")).is_empty())
		_assert("preset_%s_forbidden" % pid,
			(preset.get("forbidden", []) as Array).size() >= 3)

	# Tolérance : id inconnu → chaînes vides, jamais de crash.
	_assert("unknown_prompt_empty", PresetsScript.prompt_text("introuvable-xyz") == "")
	_assert("unknown_brief_empty", PresetsScript.brief_markdown("introuvable-xyz") == "")

	# Reload identique.
	var before := PresetsScript.count()
	PresetsScript.reload()
	_assert("reload_stable", PresetsScript.count() == before)

	_finish()

func _assert(name: String, ok: bool) -> void:
	if ok:
		return
	_failed = true
	print("FAIL %s" % name)

func _finish() -> void:
	print("illustrated_presets_test:%s" % ("FAIL" if _failed else "PASS"))
	quit(1 if _failed else 0)
