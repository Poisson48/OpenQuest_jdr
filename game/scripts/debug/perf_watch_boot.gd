extends Node

## VEILLE PERF (debug) — lance la cité, journalise sur stdout les pics de frame,
## les changements d'outil/mode, les sélections, la caméra et les synchros, pour
## corréler une action utilisateur (« je tourne un objet », « je sélectionne
## plusieurs objets ») avec la cause exacte du ralentissement.
##
## Lancement :
##   godot --path game --scene <chemin>\game\scenes\debug\perf_watch_boot.tscn
##
## Sortie (lignes `[watch]`) :
##   [watch] t=12.3s press mode=rotate sel=1 ...
##   [watch] t=12.4s changed reason=commit sync_ms=41.0 layers=[meshes] targeted=["meshes"]
##   [watch] t=12.5s FRAME_SPIKE 412 ms — après changed(commit) +1 frame (mode=none sel=1)
##
## Aucun fichier de production modifié : ce boot ne sert qu'au diagnostic.

const CiteBoot := preload("res://scripts/debug/cite_eau_boot.gd")
const SPIKE_MS := 40.0

var _editor: Control
var _md: Node
var _ready_msec := 0
var _frame := 0
var _last_event := "ready"
var _last_event_frame := 0
var _last_stats := ""
var _press_msec := 0
var _press_mode := "?"
var _last_mode := ""
var _spike_count := 0
var _slow_frames := 0
var _heartbeat_frames := 0
var _fps_sum := 0.0
var _fps_n := 0


func _ready() -> void:
	_md = get_tree().root.get_node("MapData")
	var map: Dictionary = CiteBoot.build_map(_md)
	if map.is_empty():
		push_error("[watch] carte impossible")
		get_tree().quit(1)
		return
	DisplayServer.window_set_title("OpenQuest — VEILLE PERF (cité)")
	_editor = (load("res://scenes/map_editor/map_editor.tscn") as PackedScene).instantiate()
	_editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_editor)
	await get_tree().process_frame
	_editor.load_map(map)
	await get_tree().process_frame
	var engine = _editor._engine
	if engine != null:
		engine.editor_pointer_pressed.connect(_on_pointer_pressed)
		engine.editor_pointer_released.connect(_on_pointer_released)
	_editor.doc.changed.connect(_on_doc_changed)
	_editor.doc.layers_changed.connect(func(layers): _note("layers_changed=%s" % str(layers)))
	_editor.doc.selection_changed.connect(_on_selection_changed)
	_ready_msec = Time.get_ticks_msec()
	var meshes: int = 0
	for elem in _editor.doc.elements_sorted():
		if str((elem as Dictionary).get("kind", "")) == "mesh":
			meshes += 1
	print("[watch] READY elements=%d meshes=%d — bouge/rotate/sélectionne, je surveille." % [
		_editor.doc.elements_sorted().size(), meshes])


func _elapsed() -> float:
	return float(Time.get_ticks_msec() - _ready_msec) / 1000.0


func _note(event: String) -> void:
	_last_event = event
	_last_event_frame = _frame


func _sel_desc() -> String:
	if _editor == null or _editor.doc == null:
		return "?"
	var ids: Array = _editor.doc.selection()
	if ids.is_empty():
		return "0"
	var kinds: Array = []
	for id_variant in ids.slice(0, 3):
		var elem: Dictionary = _editor.doc.get_element(str(id_variant))
		kinds.append(str(elem.get("kind", "?")))
	return "%d[%s]" % [ids.size(), ",".join(kinds)]


func _on_pointer_pressed(grid: Vector2, _screen: Vector2, button: int, _mods: Dictionary) -> void:
	_press_msec = Time.get_ticks_msec()
	_press_mode = str(_editor._press_mode)
	_note("press(%s)" % ("right" if button == MOUSE_BUTTON_RIGHT else _press_mode))
	print("[watch] t=%.1fs press button=%s mode=%s sel=%s grid=(%.1f,%.1f)" % [
		_elapsed(), "right" if button == MOUSE_BUTTON_RIGHT else "left",
		_press_mode, _sel_desc(), grid.x, grid.y])


func _on_pointer_released(grid: Vector2, _screen: Vector2, button: int, _mods: Dictionary) -> void:
	var drag_ms := Time.get_ticks_msec() - _press_msec
	_note("release(%s,%dms)" % [_press_mode, drag_ms])
	print("[watch] t=%.1fs release button=%s mode_press=%s drag=%dms sel=%s grid=(%.1f,%.1f)" % [
		_elapsed(), "right" if button == MOUSE_BUTTON_RIGHT else "left",
		_press_mode, drag_ms, _sel_desc(), grid.x, grid.y])


func _on_selection_changed(_ids: Array) -> void:
	_note("selection_changed")
	print("[watch] t=%.1fs selection=%s" % [_elapsed(), _sel_desc()])


func _on_doc_changed(reason: String) -> void:
	_note("changed(%s)" % reason)
	call_deferred("_log_changed_stats", reason)


func _log_changed_stats(reason: String) -> void:
	if _editor == null or not is_instance_valid(_editor):
		return
	var st: Dictionary = _editor.get_last_rebuild_stats()
	var signature := "%s|%s|%s" % [str(reason), str(st.get("sync_ms", 0.0)),
		str(st.get("sync_layers_text", ""))]
	if signature == _last_stats:
		return
	_last_stats = signature
	print("[watch] t=%.1fs changed reason=%s sync_ms=%.1f layers=%s targeted=%s" % [
		_elapsed(), reason, float(st.get("sync_ms", 0.0)),
		str(st.get("sync_layers_text", "")), str(st.get("sync_targeted_layers", []))])


func _process(delta: float) -> void:
	_frame += 1
	_heartbeat_frames += 1
	_fps_sum += delta
	_fps_n += 1
	if _editor != null and is_instance_valid(_editor):
		var mode := str(_editor._press_mode)
		if mode != _last_mode:
			_last_mode = mode
			print("[watch] t=%.1fs mode -> %s (sel=%s)" % [_elapsed(), mode, _sel_desc()])
			_note("mode:%s" % mode)
	var ms := delta * 1000.0
	if ms >= SPIKE_MS:
		_spike_count += 1
		var frames_since := _frame - _last_event_frame
		var suffix := "même frame" if frames_since == 0 else "+%d frame(s)" % frames_since
		print("[watch] t=%.1fs FRAME_SPIKE #%d %.0f ms — après %s (%s, mode=%s sel=%s)" % [
			_elapsed(), _spike_count, ms, _last_event, suffix,
			str(_editor._press_mode) if _editor != null else "?", _sel_desc()])
	elif ms >= 20.0:
		_slow_frames += 1
	if _heartbeat_frames >= 300:
		var avg_ms := (_fps_sum / float(_fps_n)) * 1000.0
		print("[watch] t=%.1fs heartbeat frame_moy=%.1f ms · pics>=40ms=%d · frames>=20ms=%d" % [
			_elapsed(), avg_ms, _spike_count, _slow_frames])
		_heartbeat_frames = 0
		_fps_sum = 0.0
		_fps_n = 0
