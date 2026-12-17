class_name Keybinds
extends Node

const SAVE_PATH := "user://keybinds.json"

var bindings := {
	"tool_move": [KEY_V, false, false, false],
	"tool_select": [KEY_M, false, false, false],
	"tool_crop": [KEY_C, false, false, false],
	"tool_brush": [KEY_B, false, false, false],
	"tool_eraser": [KEY_E, false, false, false],
	"tool_eyedropper": [KEY_I, false, false, false],
	"tool_fill": [KEY_G, false, false, false],
	"tool_text": [KEY_T, false, false, false],
	"undo": [KEY_Z, true, false, false],
	"redo": [KEY_Z, true, true, false],
	"new_layer": [KEY_B, true, false, false],
	"copy": [KEY_C, true, false, false],
	"cut": [KEY_X, true, false, false],
	"paste": [KEY_V, true, false, false],
	"dup_layer": [KEY_J, true, false, false],
	"merge_down": [KEY_E, true, false, false],
	"deselect": [KEY_D, true, false, false],
	"save_psd": [KEY_S, true, false, false],
	"transform": [KEY_T, true, false, false],
	"del_sel": [KEY_DELETE, false, false, false]
}

const LABELS := {
	"tool_move": "Перемещение", "tool_select": "Выделение", "tool_crop": "Кадрирование",
	"tool_brush": "Кисть", "tool_eraser": "Ластик", "tool_eyedropper": "Пипетка",
	"tool_fill": "Заливка", "tool_text": "Текст", "undo": "Отменить", "redo": "Повторить",
	"new_layer": "Новый слой", "copy": "Копировать", "cut": "Вырезать", "paste": "Вставить",
	"dup_layer": "Дубликат слоя / выделения", "merge_down": "Склеить вниз",
	"deselect": "Снять выделение", "save_psd": "Сохранить PSD",
	"transform": "Свободная трансформация", "del_sel": "Удалить выделенное"
}

func _ready() -> void: load_binds()

func load_binds() -> void:
	if not FileAccess.file_exists(SAVE_PATH): return
	var d = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if d is Dictionary:
		for k in d:
			if bindings.has(k) and d[k] is Array and d[k].size() == 4:
				bindings[k] = [int(d[k][0]), bool(d[k][1]), bool(d[k][2]), bool(d[k][3])]

func save_binds() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(bindings))

func matches(act: String, ev: InputEventKey) -> bool:
	if not bindings.has(act): return false
	var b: Array = bindings[act]
	return ev.physical_keycode == b[0] and ev.ctrl_pressed == b[1] and ev.shift_pressed == b[2] and ev.alt_pressed == b[3]

func get_text(act: String) -> String:
	if not bindings.has(act): return ""
	var b: Array = bindings[act]
	var parts: Array[String] = []
	if b[1]: parts.append("Ctrl")
	if b[2]: parts.append("Shift")
	if b[3]: parts.append("Alt")
	parts.append(OS.get_keycode_string(b[0]))
	return "+".join(parts)
