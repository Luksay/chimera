class_name CanvasPainter
extends Node

enum Tool { MOVE, SELECT, CROP, BRUSH, ERASER, EYEDROPPER, FILL, TEXT }

var current_tool: Tool = Tool.BRUSH
var brush_color: Color = Color.BLACK
var brush_size: int = 12
var brush_hardness: float = 1.0
var brush_opacity: float = 1.0
var clip_rect := Rect2i()
var sym_x := false
var sym_y := false

func draw_stroke(img: Image, from: Vector2i, to: Vector2i, col: Color, is_eraser: bool = false) -> void:
	_stroke_single(img, from, to, col, is_eraser)
	var w := img.get_width(); var h := img.get_height()
	if sym_x:
		_stroke_single(img, Vector2i(w - 1 - from.x, from.y), Vector2i(w - 1 - to.x, to.y), col, is_eraser)
	if sym_y:
		_stroke_single(img, Vector2i(from.x, h - 1 - from.y), Vector2i(to.x, h - 1 - to.y), col, is_eraser)
	if sym_x and sym_y:
		_stroke_single(img, Vector2i(w - 1 - from.x, h - 1 - from.y), Vector2i(w - 1 - to.x, h - 1 - to.y), col, is_eraser)

func _stroke_single(img: Image, from: Vector2i, to: Vector2i, col: Color, is_eraser: bool) -> void:
	var r: int = 0 if brush_size == 1 else maxi(1, brush_size / 2)
	var dist: float = Vector2(from).distance_to(Vector2(to))
	var step_size: float = maxf(1.0, float(r) * 0.25) if (brush_hardness < 0.95 and r > 0) else 1.0
	var steps: int = maxi(1, int(dist / step_size))
	for i in range(steps + 1):
		var t: float = float(i) / float(steps)
		var p := Vector2i(Vector2(from).lerp(Vector2(to), t))
		_draw_dab(img, p, r, col, is_eraser)

func _draw_dab(img: Image, center: Vector2i, radius: int, col: Color, is_eraser: bool) -> void:
	var r_f := 0.5 if radius == 0 else float(radius)
	var min_x: int = maxi(0, center.x - radius)
	var max_x: int = mini(img.get_width() - 1, center.x + radius)
	var min_y: int = maxi(0, center.y - radius)
	var max_y: int = mini(img.get_height() - 1, center.y + radius)

	for y in range(min_y, max_y + 1):
		var dy := float(y - center.y)
		for x in range(min_x, max_x + 1):
			if clip_rect.size != Vector2i.ZERO and not clip_rect.has_point(Vector2i(x, y)):
				continue
			var dx := float(x - center.x)
			var dist := sqrt(dx * dx + dy * dy)
			if dist > r_f:
				continue
			var norm := dist / maxf(0.001, r_f)
			var falloff := 1.0
			if brush_hardness < 0.99 and norm > brush_hardness:
				falloff = 1.0 - (norm - brush_hardness) / maxf(0.001, 1.0 - brush_hardness)
				falloff = falloff * falloff * (3.0 - 2.0 * falloff)
			if is_eraser:
				var dst := img.get_pixel(x, y)
				dst.a = maxf(0.0, dst.a - falloff * brush_opacity)
				img.set_pixel(x, y, dst)
			elif brush_hardness >= 0.99 and col.a * brush_opacity >= 0.999:
				img.set_pixel(x, y, col)
			else:
				var src := Color(col.r, col.g, col.b, col.a * falloff * brush_opacity)
				img.set_pixel(x, y, img.get_pixel(x, y).blend(src))

func flood_fill(img: Image, start: Vector2i, fill_col: Color, ref_img: Image = null) -> void:
	var src: Image = ref_img if ref_img != null else img
	var target_col: Color = src.get_pixelv(start)
	if target_col.is_equal_approx(fill_col): return
	var w: int = img.get_width(); var h: int = img.get_height()
	var stack: Array[Vector2i] = [start]
	var visited := PackedByteArray(); visited.resize(w * h)
	while stack.size() > 0:
		var p: Vector2i = stack.pop_back()
		var idx: int = p.y * w + p.x
		if visited[idx] == 1: continue
		visited[idx] = 1
		if (clip_rect.size == Vector2i.ZERO or clip_rect.has_point(p)) and src.get_pixelv(p).is_equal_approx(target_col):
			img.set_pixelv(p, fill_col)
			if p.x > 0: stack.append(Vector2i(p.x - 1, p.y))
			if p.x < w - 1: stack.append(Vector2i(p.x + 1, p.y))
			if p.y > 0: stack.append(Vector2i(p.x, p.y - 1))
			if p.y < h - 1: stack.append(Vector2i(p.x, p.y + 1))
