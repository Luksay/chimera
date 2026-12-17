class_name TransformTools
extends Node

var selection_rect := Rect2i()
var has_selection := false
var is_dragging := false
var drag_start := Vector2i.ZERO
var _move_start_rect := Rect2i()
var _bg_without_sel: Image
var _sel_patch: Image
var internal_clipboard: Image
var cursor_pos := Vector2(-9999, -9999)
var show_brush_cursor := false
var cursor_radius := 6.0
var cursor_hardness := 1.0

func draw_overlay(canvas: Control) -> void:
	if has_selection and selection_rect.size.x > 0 and selection_rect.size.y > 0:
		var r := Rect2(selection_rect)
		canvas.draw_rect(r, Color(0.2, 0.6, 1.0, 0.15), true)
		canvas.draw_rect(r, Color.WHITE, false, 1.0)
	if show_brush_cursor and cursor_pos.x > -9000:
		if cursor_radius <= 0.6:
			var px := Vector2(floorf(cursor_pos.x), floorf(cursor_pos.y))
			canvas.draw_rect(Rect2(px - Vector2(0.15, 0.15), Vector2(1.3, 1.3)), Color(0.2, 0.6, 1.0, 0.9), false, -1.0)
			return
		canvas.draw_arc(cursor_pos, cursor_radius, 0.0, TAU, 48, Color(0, 0, 0, 0.75), 1.5, true)
		canvas.draw_arc(cursor_pos, maxf(0.5, cursor_radius - 1.0), 0.0, TAU, 48, Color(1, 1, 1, 0.85), 1.0, true)
		if cursor_hardness < 0.98 and cursor_radius > 4.0:
			canvas.draw_arc(cursor_pos, cursor_radius * cursor_hardness, 0.0, TAU, 36, Color(1, 1, 1, 0.35), 1.0, true)

func start_rect(pos: Vector2i) -> void:
	is_dragging = true
	drag_start = pos
	selection_rect = Rect2i(pos, Vector2i.ZERO)
	has_selection = true

func update_rect(pos: Vector2i, canvas_size: Vector2i) -> void:
	if not is_dragging: return
	var p1 := Vector2i(clampi(drag_start.x, 0, canvas_size.x), clampi(drag_start.y, 0, canvas_size.y))
	var p2 := Vector2i(clampi(pos.x, 0, canvas_size.x), clampi(pos.y, 0, canvas_size.y))
	selection_rect = Rect2i(Vector2i(mini(p1.x, p2.x), mini(p1.y, p2.y)), Vector2i(maxi(p1.x, p2.x) - mini(p1.x, p2.x), maxi(p1.y, p2.y) - mini(p1.y, p2.y)))

func end_rect() -> void:
	is_dragging = false
	if selection_rect.size.x < 2 or selection_rect.size.y < 2:
		clear_selection()

func clear_selection() -> void:
	has_selection = false
	selection_rect = Rect2i()

func start_move(img: Image, pos: Vector2i) -> void:
	is_dragging = true
	drag_start = pos
	if has_selection:
		_move_start_rect = selection_rect
		_sel_patch = img.get_region(selection_rect)
		_bg_without_sel = img.duplicate()
		_bg_without_sel.fill_rect(selection_rect, Color(0, 0, 0, 0))
	else:
		_sel_patch = null
		_bg_without_sel = img.duplicate()

func update_move(layer: Dictionary, pos: Vector2i) -> void:
	if not is_dragging or _bg_without_sel == null: return
	var offset: Vector2i = pos - drag_start
	var img: Image = layer["image"]
	if _sel_patch != null:
		img.copy_from(_bg_without_sel)
		var new_pos := _move_start_rect.position + offset
		img.blend_rect(_sel_patch, Rect2i(Vector2i.ZERO, _sel_patch.get_size()), new_pos)
		selection_rect.position = new_pos
	else:
		img.fill(Color(0, 0, 0, 0))
		img.blit_rect(_bg_without_sel, Rect2i(Vector2i.ZERO, img.get_size()), offset)
	layer["texture"].update(img)

func end_move() -> void:
	is_dragging = false
	_bg_without_sel = null
	_sel_patch = null

func copy_selection(layer: Dictionary, cut: bool = false) -> bool:
	if not has_selection or layer.is_empty(): return false
	var img: Image = layer["image"]
	internal_clipboard = Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8)
	internal_clipboard.fill(Color(0, 0, 0, 0))
	internal_clipboard.blit_rect(img, selection_rect, selection_rect.position)
	if cut:
		img.fill_rect(selection_rect, Color(0, 0, 0, 0))
		layer["texture"].update(img)
	return true

func copy_selection_to_new_layer(layer_mgr: LayerManager) -> bool:
	var active := layer_mgr.get_active_layer()
	if not copy_selection(active, false): return false
	layer_mgr.add_layer("Выделение (копия)", internal_clipboard.duplicate())
	return true

func delete_selection_pixels(layer: Dictionary) -> void:
	if not has_selection or layer.is_empty(): return
	var img: Image = layer["image"]
	img.fill_rect(selection_rect, Color(0, 0, 0, 0))
	layer["texture"].update(img)

func apply_crop(layer_mgr: LayerManager) -> Vector2i:
	if not has_selection or selection_rect.size.x < 4 or selection_rect.size.y < 4:
		return layer_mgr.canvas_size
	var new_size := selection_rect.size
	layer_mgr.canvas_size = new_size
	for layer in layer_mgr.layers:
		var cropped := Image.create(new_size.x, new_size.y, false, Image.FORMAT_RGBA8)
		cropped.fill(Color(0, 0, 0, 0))
		cropped.blit_rect(layer["image"], selection_rect, Vector2i.ZERO)
		layer["image"] = cropped
		var tex := ImageTexture.create_from_image(cropped)
		layer["texture"] = tex
		layer["node"].texture = tex
	clear_selection()
	return new_size

func transform_layer_preview(layer: Dictionary, backup: Image, angle_deg: float, scale_x_pct: float, scale_y_pct: float) -> void:
	if layer.is_empty() or backup == null: return
	var img: Image = layer["image"]
	var w := img.get_width(); var h := img.get_height()
	var sx_inv := 100.0 / maxf(5.0, scale_x_pct)
	var sy_inv := 100.0 / maxf(5.0, scale_y_pct)
	var rad := deg_to_rad(-angle_deg)
	var c := cos(rad); var s := sin(rad)
	var cx := w * 0.5; var cy := h * 0.5

	img.fill(Color(0, 0, 0, 0))
	for y in range(h):
		var dy := float(y) - cy
		for x in range(w):
			var dx := float(x) - cx
			var rx := (dx * c - dy * s) * sx_inv + cx
			var ry := (dx * s + dy * c) * sy_inv + cy
			var ix := int(round(rx)); var iy := int(round(ry))
			if ix >= 0 and ix < w and iy >= 0 and iy < h:
				img.set_pixel(x, y, backup.get_pixel(ix, iy))
	layer["texture"].update(img)
