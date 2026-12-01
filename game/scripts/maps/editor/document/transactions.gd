extends RefCounted

## Transactions multi-deltas (begin/commit/abort).
##
## Module pur extrait de `map_edit_document.gd` (V1) : reçoit le document
## (`_doc`) et opère sur son état, comme l'ancien code.

const DocumentDefs := preload("res://scripts/maps/editor/document/document_defs.gd")

var _doc

func _init(doc = null) -> void:
	_doc = doc

func begin_transaction() -> void:
	_doc._transaction_depth += 1
	if _doc._transaction_depth == 1:
		_doc._pending = []


func commit_transaction() -> void:
	if _doc._transaction_depth <= 0:
		return
	_doc._transaction_depth -= 1
	if _doc._transaction_depth > 0:
		return
	if not _doc._pending.is_empty():
		_doc._push_step(_doc._pending)
	_doc._pending = []


func abort_transaction() -> void:
	_doc._transaction_depth = 0
	_doc._pending = []

