extends PanelContainer
class_name PartyDockPanel

## Le groupe : portrait, points de vie, tour en cours. Clic = fiche complète.
## Structure dans `scenes/session/panels/party_dock.tscn`, une carte par membre
## instanciée depuis `party_member_card.tscn`.

signal member_activated(member: Dictionary)

@export var card_scene: PackedScene

@onready var _count: Label = %LblCount
@onready var _list: VBoxContainer = %MemberList
@onready var _scroll: ScrollContainer = %Scroll

var _local_client_id: String = ""
var _show_turn: bool = true

func set_context(local_client_id: String, show_turn: bool) -> void:
	_local_client_id = local_client_id
	_show_turn = show_turn

func set_party(members: Array, active_id: String) -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_count.text = str(members.size())
	if card_scene == null:
		return
	for member_variant in members:
		var member: Dictionary = member_variant
		var card: PartyMemberCard = card_scene.instantiate()
		_list.add_child(card)
		card.activated.connect(func(m: Dictionary): member_activated.emit(m))
		var is_active: bool = _show_turn and not active_id.is_empty() \
			and str(member.get("id", "")) == active_id
		card.setup(member, is_active, _local_client_id)

## Combien de cartes sont entièrement visibles dans la zone défilante ?
func fully_visible_card_count() -> int:
	var visible := 0
	var bottom := _scroll.get_global_rect().end.y
	for child in _list.get_children():
		if not (child is Control):
			continue
		var card := child as Control
		if card.get_global_rect().end.y <= bottom + 1.0:
			visible += 1
	return visible

## Introspection de la liste du groupe (tests de mise en page / QA visuelle).
func describe() -> Dictionary:
	var first_height := 0.0
	if _list.get_child_count() > 0 and _list.get_child(0) is Control:
		first_height = (_list.get_child(0) as Control).size.y
	return {
		"count": _list.get_child_count(),
		"scroll_height": _scroll.size.y,
		"list_height": _list.size.y,
		"card_height": first_height,
		"fully_visible": fully_visible_card_count(),
	}
