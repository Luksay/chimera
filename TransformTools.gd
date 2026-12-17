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
var line_preview_start := Vector2i(-1, -1)
var show_line_preview := false
var sym_x := false
var sym_y := false
var tf_active := false
var tf_layer := {}
var tf_patch: Image
var tf_bg: Image
var tf_orig_size := Vector2.ZERO
var tf_center := Vector2.ZERO
var tf_scale := Vector2.ONE
var tf_angle := 0.0
var tf_mode := ""
var tf_drag_p0 := Vector2.ZERO
var tf_start_center := Vector2.ZERO
var tf_start_scale := Vector2.ONE
var tf_start_angle := 0.0

func draw_overlay(canvas: Control) -> void:
	var sz := canvas.size
	if sym_x:
		canvas.draw_dashed_line(Vector2(sz.x * 0.5, 0), Vector2(sz.x * 0.5, sz.y), Color(0.2, 0.85, 1.0, 0.8), 1.5, 6.0)
	if sym_y:
		canvas.draw_dashed_line(Vector2(0, sz.y * 0.5), Vector2(sz.x, sz.y * 0.5), Color(0.2, 0.85, 1.0, 0.8), 1.5, 6.0)
	if has_selection and selection_rect.size.x > 0 and selection_rect.size.y > 0:
		var r := Rect2(selection_rect)
		canvas.draw_rect(r, Color(0.2, 0.6, 1.0, 0.15), true)
		canvas.draw_rect(r, Color.WHITE, false, 1.0)
	if tf_active:
		var hs := tf_orig_size * tf_scale * 0.5
		var pts := [Vector2(-hs.x, -hs.y), Vector2(hs.x, -hs.y), Vector2(hs.x, hs.y), Vector2(-hs.x, hs.y)]
		var wpts: Array[Vector2] = []
		for pt in pts: wpts.append(tf_center + pt.rotated(tf_angle))
		for i in range(4):
			canvas.draw_line(wpts[i], wpts[(i + 1) % 4], Color(0.2, 0.7, 1.0, 0.95), 1.5, true)
		var mids := [
			(wpts[0] + wpts[1]) * 0.5, (wpts[1] + wpts[2]) * 0.5,
			(wpts[2] + wpts[3]) * 0.5, (wpts[3] + wpts[0]) * 0.5
		]
		for h in wpts + mids:
			canvas.draw_rect(Rect2(h - Vector2(4, 4), Vector2(8, 8)), Color.WHITE, true)
			canvas.draw_rect(Rect2(h - Vector2(4, 4), Vector2(8, 8)), Color(0.1, 0.5, 0.9), false, 1.5)
	if show_line_preview and line_preview_start.x >= 0 and cursor_pos.x > -9000:
		var p0 := Vector2(line_preview_start) + Vector2(0.5, 0.5)
		var p1 := Vector2(floorf(cursor_pos.x), floorf(cursor_pos.y)) + Vector2(0.5, 0.5)
		canvas.draw_line(p0, p1, Color(0, 0, 0, 0.75), 2.0, true)
		canvas.draw_dashed_line(p0, p1, Color(1, 1, 1, 0.95), 1.0, 4.0, true)
	if show_brush_cursor and cursor_pos.x > -9000:
		var snap := Vector2(floorf(cursor_pos.x), floorf(cursor_pos.y))
		if cursor_radius <= 0.6:
			canvas.draw_rect(Rect2(snap, Vector2.ONE), Color(0, 0, 0, 0.85), false, -1.0)
			canvas.draw_rect(Rect2(snap + Vector2(0.15, 0.15), Vector2(0.7, 0.7)), Color(1, 1, 1, 0.9), false, -1.0)
			return
		var center := snap + Vector2(0.5, 0.5)
		canvas.draw_arc(center, cursor_radius + 0.5, 0.0, TAU, 64, Color(0, 0, 0, 0.8), 1.5, true)
		canvas.draw_arc(center, maxf(0.5, cursor_radius - 0.5), 0.0, TAU, 64, Color(1, 1, 1, 0.9), 1.0, true)
		if cursor_hardness < 0.98 and cursor_radius > 4.0:
			canvas.draw_arc(center, cursor_radius * cursor_hardness, 0.0, TAU, 48, Color(1, 1, 1, 0.4), 1.0, true)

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

func start_free_transform(layer: Dictionary) -> bool:
	if layer.is_empty(): return false
	var img: Image = layer["image"]
	var rect := selection_rect if has_selection else img.get_used_rect()
	if rect.size.x < 1 or rect.size.y < 1: return false
	tf_active = true; tf_layer = layer
	tf_patch = img.get_region(rect)
	tf_bg = img.duplicate(); tf_bg.fill_rect(rect, Color(0, 0, 0, 0))
	tf_orig_size = Vector2(rect.size); tf_center = Vector2(rect.position) + tf_orig_size * 0.5
	tf_scale = Vector2.ONE; tf_angle = 0.0; tf_mode = ""
	if has_selection: clear_selection()
	_render_tf(); return true

func tf_pointer_down(pos: Vector2) -> void:
	tf_drag_p0 = pos; tf_start_center = tf_center; tf_start_scale = tf_scale; tf_start_angle = tf_angle
	var hs := tf_orig_size * tf_scale * 0.5
	var handles := {
		"tl": Vector2(-hs.x, -hs.y), "tr": Vector2(hs.x, -hs.y), "br": Vector2(hs.x, hs.y), "bl": Vector2(-hs.x, hs.y),
		"t": Vector2(0, -hs.y), "r": Vector2(hs.x, 0), "b": Vector2(0, hs.y), "l": Vector2(-hs.x, 0)
	}
	for k in handles:
		if pos.distance_to(tf_center + handles[k].rotated(tf_angle)) <= 12.0:
			tf_mode = k; return
	var lp := (pos - tf_center).rotated(-tf_angle)
	tf_mode = "move" if absf(lp.x) <= hs.x and absf(lp.y) <= hs.y else "rot"

func tf_pointer_move(pos: Vector2, keep_aspect: bool) -> void:
	if tf_mode == "": return
	if tf_mode == "move": tf_center = tf_start_center + (pos - tf_drag_p0)
	elif tf_mode == "rot":
		tf_angle = tf_start_angle + (pos - tf_center).angle() - (tf_drag_p0 - tf_center).angle()
	else:
		var lp := (pos - tf_center).rotated(-tf_angle)
		if "l" in tf_mode or "r" in tf_mode:
			tf_scale.x = clampf(absf(lp.x) * 2.0 / maxf(1.0, tf_orig_size.x), 0.05, 20.0)
		if "t" in tf_mode or "b" in tf_mode:
			tf_scale.y = clampf(absf(lp.y) * 2.0 / maxf(1.0, tf_orig_size.y), 0.05, 20.0)
		if keep_aspect and tf_mode.length() == 2:
			var u := maxf(tf_scale.x / maxf(0.01, tf_start_scale.x), tf_scale.y / maxf(0.01, tf_start_scale.y))
			tf_scale = tf_start_scale * u
	_render_tf()

func tf_pointer_up() -> void: tf_mode = ""

func commit_free_transform() -> void:
	tf_active = false; tf_patch = null; tf_bg = null; tf_layer = {}

func cancel_free_transform() -> void:
	if tf_active and not tf_layer.is_empty() and tf_bg != null:
		tf_layer["image"].copy_from(tf_bg)
		tf_layer["image"].blend_rect(tf_patch, Rect2i(Vector2i.ZERO, tf_patch.get_size()), Vector2i(tf_center - tf_orig_size * 0.5))
		tf_layer["texture"].update(tf_layer["image"])
	commit_free_transform()

func _render_tf() -> void:
	if not tf_active or tf_layer.is_empty(): return
	var img: Image = tf_layer["image"]; img.copy_from(tf_bg)
	var pw := tf_patch.get_width(); var ph := tf_patch.get_height()
	var c := cos(-tf_angle); var s := sin(-tf_angle)
	var rad := (tf_orig_size * tf_scale * 0.5).length() + 2.0
	var min_x := maxi(0, int(tf_center.x - rad)); var max_x := mini(img.get_width() - 1, int(tf_center.x + rad))
	var min_y := maxi(0, int(tf_center.y - rad)); var max_y := mini(img.get_height() - 1, int(tf_center.y + rad))
	for y in range(min_y, max_y + 1):
		var dy := float(y) - tf_center.y
		for x in range(min_x, max_x + 1):
			var dx := float(x) - tf_center.x
			var sx := (dx * c - dy * s) / maxf(0.01, tf_scale.x) + pw * 0.5
			var sy := (dx * s + dy * c) / maxf(0.01, tf_scale.y) + ph * 0.5
			var ix := int(floorf(sx)); var iy := int(floorf(sy))
			if ix >= 0 and ix < pw and iy >= 0 and iy < ph:
				var sc := tf_patch.get_pixel(ix, iy)
				if sc.a > 0.0: img.set_pixel(x, y, img.get_pixel(x, y).blend(sc))
	tf_layer["texture"].update(img)
