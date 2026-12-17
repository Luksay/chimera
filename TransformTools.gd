class_name TransformTools
extends Node

var selection_rect := Rect2i()
var has_selection := false
var is_dragging := false
var drag_start := Vector2i.ZERO
var temp_layer_backup: Image

# Рисуем рамку выделения поверх холста
func draw_overlay(canvas: Control) -> void:
	if not has_selection or selection_rect.size.x <= 0 or selection_rect.size.y <= 0:
		return
	var r := Rect2(selection_rect)
	canvas.draw_rect(r, Color(0.2, 0.6, 1.0, 0.15), true)
	canvas.draw_rect(r, Color.WHITE, false, 1.0)

func start_rect(pos: Vector2i) -> void:
	is_dragging = true
	drag_start = pos
	selection_rect = Rect2i(pos, Vector2i.ZERO)
	has_selection = true

func update_rect(pos: Vector2i, canvas_size: Vector2i) -> void:
	if not is_dragging:
		return
	var p1 := Vector2i(clampi(drag_start.x, 0, canvas_size.x), clampi(drag_start.y, 0, canvas_size.y))
	var p2 := Vector2i(clampi(pos.x, 0, canvas_size.x), clampi(pos.y, 0, canvas_size.y))
	var top_left := Vector2i(mini(p1.x, p2.x), mini(p1.y, p2.y))
	var bot_right := Vector2i(maxi(p1.x, p2.x), maxi(p1.y, p2.y))
	selection_rect = Rect2i(top_left, bot_right - top_left)

func end_rect() -> void:
	is_dragging = false
	if selection_rect.size.x < 2 or selection_rect.size.y < 2:
		clear_selection()

func clear_selection() -> void:
	has_selection = false
	selection_rect = Rect2i()

# Начало перетаскивания слоя (инструмент V)
func start_move(img: Image, pos: Vector2i) -> void:
	is_dragging = true
	drag_start = pos
	temp_layer_backup = img.duplicate()

func update_move(layer: Dictionary, pos: Vector2i) -> void:
	if not is_dragging or temp_layer_backup == null:
		return
	var offset: Vector2i = pos - drag_start
	var img: Image = layer["image"]
	img.fill(Color(0, 0, 0, 0))
	img.blit_rect(temp_layer_backup, Rect2i(Vector2i.ZERO, img.get_size()), offset)
	layer["texture"].update(img)

func end_move() -> void:
	is_dragging = false
	temp_layer_backup = null

# Копировать выделенное на новый слой (Ctrl+J при активном выделении)
func copy_selection_to_new_layer(layer_mgr: LayerManager) -> bool:
	if not has_selection:
		return false
	var active := layer_mgr.get_active_layer()
	if active.is_empty():
		return false
	var src: Image = active["image"]
	var new_img := Image.create(layer_mgr.canvas_size.x, layer_mgr.canvas_size.y, false, Image.FORMAT_RGBA8)
	new_img.fill(Color(0, 0, 0, 0))
	new_img.blit_rect(src, selection_rect, selection_rect.position)
	layer_mgr.add_layer("Выделение (копия)", new_img)
	return true

# Удалить пиксели в выделении (Delete)
func delete_selection_pixels(layer: Dictionary) -> void:
	if not has_selection or layer.is_empty():
		return
	var img: Image = layer["image"]
	img.fill_rect(selection_rect, Color(0, 0, 0, 0))
	layer["texture"].update(img)

# Кадрировать весь холст по выделению (Enter в режиме Crop)
func apply_crop(layer_mgr: LayerManager) -> Vector2i:
	if not has_selection or selection_rect.size.x < 4 or selection_rect.size.y < 4:
		return layer_mgr.canvas_size
	var new_size: Vector2i = selection_rect.size
	layer_mgr.canvas_size = new_size
	for layer in layer_mgr.layers:
		var old_img: Image = layer["image"]
		var cropped := Image.create(new_size.x, new_size.y, false, Image.FORMAT_RGBA8)
		cropped.fill(Color(0, 0, 0, 0))
		cropped.blit_rect(old_img, selection_rect, Vector2i.ZERO)
		layer["image"] = cropped
		var new_tex := ImageTexture.create_from_image(cropped)
		layer["texture"] = new_tex
		layer["node"].texture = new_tex
	clear_selection()
	return new_size
