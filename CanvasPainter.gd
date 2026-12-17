class_name CanvasPainter
extends Node

enum Tool { MOVE, SELECT, CROP, BRUSH, ERASER, EYEDROPPER, FILL }

var current_tool: Tool = Tool.BRUSH
var brush_color: Color = Color.BLACK
var brush_size: int = 12
var clip_rect := Rect2i()


func draw_stroke(img: Image, from: Vector2i, to: Vector2i, col: Color) -> void:
	var r: int = maxi(1, brush_size / 2)
	var dist: float = Vector2(from).distance_to(Vector2(to))
	var steps: int = maxi(1, int(dist))
	for i in range(steps + 1):
		var t: float = float(i) / float(steps)
		var p := Vector2i(Vector2(from).lerp(Vector2(to), t))
		_draw_circle(img, p, r, col)


func _draw_circle(img: Image, center: Vector2i, radius: int, col: Color) -> void:
	var r_sq: int = radius * radius
	var min_x: int = maxi(0, center.x - radius)
	var max_x: int = mini(img.get_width() - 1, center.x + radius)
	var min_y: int = maxi(0, center.y - radius)
	var max_y: int = mini(img.get_height() - 1, center.y + radius)

	for y in range(min_y, max_y + 1):
		var dy: int = y - center.y
		for x in range(min_x, max_x + 1):
			var dx: int = x - center.x
			if dx * dx + dy * dy <= r_sq and (clip_rect.size == Vector2i.ZERO or clip_rect.has_point(Vector2i(x, y))):
				img.set_pixel(x, y, col)


func flood_fill(img: Image, start: Vector2i, fill_col: Color) -> void:
	var target_col: Color = img.get_pixelv(start)
	if target_col.is_equal_approx(fill_col):
		return
	var w: int = img.get_width()
	var h: int = img.get_height()
	var stack: Array[Vector2i] = [start]
	var visited := PackedByteArray()
	visited.resize(w * h)

	while stack.size() > 0:
		var p: Vector2i = stack.pop_back()
		var idx: int = p.y * w + p.x
		if visited[idx] == 1:
			continue
		visited[idx] = 1

		if (clip_rect.size == Vector2i.ZERO or clip_rect.has_point(p)) and img.get_pixelv(p).is_equal_approx(target_col):
			img.set_pixelv(p, fill_col)
			if p.x > 0: stack.append(Vector2i(p.x - 1, p.y))
			if p.x < w - 1: stack.append(Vector2i(p.x + 1, p.y))
			if p.y > 0: stack.append(Vector2i(p.x, p.y - 1))
			if p.y < h - 1: stack.append(Vector2i(p.x, p.y + 1))
