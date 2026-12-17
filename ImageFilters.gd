class_name ImageFilters
extends Node

# 1. Яркость (-1..1) и Контраст (0..3)
func adjust_brightness_contrast(layer: Dictionary, brightness: float, contrast: float) -> void:
	if layer.is_empty(): return
	var img: Image = layer["image"]
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var c := img.get_pixel(x, y)
			if c.a == 0.0: continue
			c.r = clampf((c.r - 0.5) * contrast + 0.5 + brightness, 0.0, 1.0)
			c.g = clampf((c.g - 0.5) * contrast + 0.5 + brightness, 0.0, 1.0)
			c.b = clampf((c.b - 0.5) * contrast + 0.5 + brightness, 0.0, 1.0)
			img.set_pixel(x, y, c)
	layer["texture"].update(img)

# 2. Уровни (Levels): black_pt (0..1), white_pt (0..1), gamma (0.1..3.0)
func adjust_levels(layer: Dictionary, black_pt: float, white_pt: float, gamma: float) -> void:
	if layer.is_empty(): return
	var img: Image = layer["image"]
	var span := maxf(0.001, white_pt - black_pt)
	var inv_gamma := 1.0 / maxf(0.05, gamma)
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var c := img.get_pixel(x, y)
			if c.a == 0.0: continue
			c.r = pow(clampf((c.r - black_pt) / span, 0.0, 1.0), inv_gamma)
			c.g = pow(clampf((c.g - black_pt) / span, 0.0, 1.0), inv_gamma)
			c.b = pow(clampf((c.b - black_pt) / span, 0.0, 1.0), inv_gamma)
			img.set_pixel(x, y, c)
	layer["texture"].update(img)

# 3. Удаление цветового шума в пространстве CIE Lab (размытие каналов a и b)
func denoise_lab_color(layer: Dictionary, radius: int = 2) -> void:
	if layer.is_empty(): return
	var img: Image = layer["image"]
	var w := img.get_width()
	var h := img.get_height()
	var L := PackedFloat32Array(); L.resize(w * h)
	var A := PackedFloat32Array(); A.resize(w * h)
	var B := PackedFloat32Array(); B.resize(w * h)

	for y in range(h):
		for x in range(w):
			var idx := y * w + x
			var lab := _rgb_to_lab(img.get_pixel(x, y))
			L[idx] = lab.x; A[idx] = lab.y; B[idx] = lab.z

	for y in range(h):
		for x in range(w):
			var idx := y * w + x
			var c := img.get_pixel(x, y)
			if c.a == 0.0: continue
			var sum_a := 0.0; var sum_b := 0.0; var cnt := 0
			for dy in range(-radius, radius + 1):
				var ny := clampi(y + dy, 0, h - 1)
				for dx in range(-radius, radius + 1):
					var nx := clampi(x + dx, 0, w - 1)
					var nidx := ny * w + nx
					sum_a += A[nidx]; sum_b += B[nidx]; cnt += 1
			var rgb := _lab_to_rgb(Vector3(L[idx], sum_a / cnt, sum_b / cnt))
			img.set_pixel(x, y, Color(rgb.x, rgb.y, rgb.z, c.a))
	layer["texture"].update(img)
# 4. Цветовой тон (hue_shift: -0.5..0.5) и Насыщенность (sat_shift: -1.0..1.0)
func adjust_hue_saturation(layer: Dictionary, hue_shift: float, sat_shift: float) -> void:
	if layer.is_empty(): return
	var img: Image = layer["image"]
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var c := img.get_pixel(x, y)
			if c.a == 0.0: continue
			var h := fposmod(c.h + hue_shift, 1.0)
			var s := clampf(c.s + sat_shift, 0.0, 1.0)
			var out := Color.from_hsv(h, s, c.v, c.a)
			img.set_pixel(x, y, out)
	layer["texture"].update(img)

func _rgb_to_lab(c: Color) -> Vector3:
	var r := pow(c.r, 2.2); var g := pow(c.g, 2.2); var b := pow(c.b, 2.2)
	var x := (r * 0.4124 + g * 0.3576 + b * 0.1805) / 0.95047
	var y := (r * 0.2126 + g * 0.7152 + b * 0.0722) / 1.00000
	var z := (r * 0.0193 + g * 0.1192 + b * 0.9505) / 1.08883
	x = pow(x, 1.0/3.0) if x > 0.008856 else (7.787 * x + 16.0/116.0)
	y = pow(y, 1.0/3.0) if y > 0.008856 else (7.787 * y + 16.0/116.0)
	z = pow(z, 1.0/3.0) if z > 0.008856 else (7.787 * z + 16.0/116.0)
	return Vector3(116.0 * y - 16.0, 500.0 * (x - y), 200.0 * (y - z))

func _lab_to_rgb(lab: Vector3) -> Vector3:
	var y := (lab.x + 16.0) / 116.0
	var x := lab.y / 500.0 + y
	var z := y - lab.z / 200.0
	x = (pow(x, 3.0) if pow(x, 3.0) > 0.008856 else (x - 16.0/116.0) / 7.787) * 0.95047
	y = (pow(y, 3.0) if pow(y, 3.0) > 0.008856 else (y - 16.0/116.0) / 7.787) * 1.00000
	z = (pow(z, 3.0) if pow(z, 3.0) > 0.008856 else (z - 16.0/116.0) / 7.787) * 1.08883
	var r := clampf(x *  3.2406 + y * -1.5372 + z * -0.4986, 0.0, 1.0)
	var g := clampf(x * -0.9689 + y *  1.8758 + z *  0.0415, 0.0, 1.0)
	var b := clampf(x *  0.0557 + y * -0.2040 + z *  1.0570, 0.0, 1.0)
	return Vector3(pow(r, 1.0/2.2), pow(g, 1.0/2.2), pow(b, 1.0/2.2))

# 5. Обводка непрозрачных пикселей слоя (Stroke)
func apply_stroke(layer: Dictionary, thickness: int, stroke_col: Color) -> void:
	if layer.is_empty() or thickness < 1: return
	var img: Image = layer["image"]
	var w := img.get_width(); var h := img.get_height()
	var src: Image = img.duplicate()
	var r_sq := thickness * thickness

	for y in range(h):
		for x in range(w):
			var c := src.get_pixel(x, y)
			if c.a >= 0.99: continue
			var max_a := 0.0
			for dy in range(-thickness, thickness + 1):
				var ny := y + dy
				if ny < 0 or ny >= h: continue
				for dx in range(-thickness, thickness + 1):
					if dx * dx + dy * dy > r_sq: continue
					var nx := x + dx
					if nx < 0 or nx >= w: continue
					var na := src.get_pixel(nx, ny).a
					if na > max_a: max_a = na
					if max_a >= 1.0: break
				if max_a >= 1.0: break
			if max_a > 0.01:
				var outline := Color(stroke_col.r, stroke_col.g, stroke_col.b, stroke_col.a * max_a)
				img.set_pixel(x, y, outline.blend(c))
	layer["texture"].update(img)

# 6. Быстрое размытие по Гауссу (Separable Box/Gaussian Blur)
func apply_blur(layer: Dictionary, radius: int) -> void:
	if layer.is_empty() or radius < 1: return
	var img: Image = layer["image"]
	var w := img.get_width(); var h := img.get_height()
	var temp := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var span := float(radius * 2 + 1)

	for y in range(h):
		for x in range(w):
			var sum := Color(0, 0, 0, 0)
			for dx in range(-radius, radius + 1):
				sum += img.get_pixel(clampi(x + dx, 0, w - 1), y)
			temp.set_pixel(x, y, sum / span)

	for y in range(h):
		for x in range(w):
			var sum := Color(0, 0, 0, 0)
			for dy in range(-radius, radius + 1):
				sum += temp.get_pixel(x, clampi(y + dy, 0, h - 1))
			img.set_pixel(x, y, sum / span)
	layer["texture"].update(img)
