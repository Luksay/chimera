class_name HistoryManager
extends Node

const MAX_STEPS := 20
var undo_stack: Array[Dictionary] = []
var redo_stack: Array[Dictionary] = []

func record(layer_mgr: LayerManager) -> void:
	var snap := _capture(layer_mgr)
	undo_stack.append(snap)
	if undo_stack.size() > MAX_STEPS:
		undo_stack.pop_front()
	redo_stack.clear()

func undo(layer_mgr: LayerManager) -> Vector2i:
	if undo_stack.is_empty():
		return layer_mgr.canvas_size
	redo_stack.append(_capture(layer_mgr))
	var prev: Dictionary = undo_stack.pop_back()
	_restore(prev, layer_mgr)
	return layer_mgr.canvas_size

func redo(layer_mgr: LayerManager) -> Vector2i:
	if redo_stack.is_empty():
		return layer_mgr.canvas_size
	undo_stack.append(_capture(layer_mgr))
	var nxt: Dictionary = redo_stack.pop_back()
	_restore(nxt, layer_mgr)
	return layer_mgr.canvas_size

func _capture(layer_mgr: LayerManager) -> Dictionary:
	var list := []
	for l in layer_mgr.layers:
		list.append({"name": l["name"], "image": l["image"].duplicate()})
	return {
		"size": layer_mgr.canvas_size,
		"active": layer_mgr.active_index,
		"layers": list
	}

func _restore(snap: Dictionary, layer_mgr: LayerManager) -> void:
	for l in layer_mgr.layers:
		l["node"].queue_free()
	layer_mgr.layers.clear()
	layer_mgr.canvas_size = snap["size"]
	for item in snap["layers"]:
		layer_mgr.add_layer(item["name"], item["image"].duplicate())
	layer_mgr.active_index = clampi(snap["active"], -1, layer_mgr.layers.size() - 1)
	layer_mgr.layers_changed.emit()
