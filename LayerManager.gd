class_name LayerManager
extends Node

signal layers_changed

var canvas_size := Vector2i(1280, 720)
var layers_root: Control
var layers: Array[Dictionary] = []
var active_index := -1


func create_empty_layer(custom_name: String = "") -> void:
	var img := Image.create(canvas_size.x, canvas_size.y, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var title := custom_name if custom_name != "" else "Слой %d" % (layers.size() + 1)
	add_layer(title, img)


func add_layer(layer_name: String, img: Image) -> void:
	if img.get_size() != canvas_size:
		var full_img := Image.create(canvas_size.x, canvas_size.y, false, Image.FORMAT_RGBA8)
		full_img.fill(Color(0, 0, 0, 0))
		full_img.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i.ZERO)
		img = full_img

	var tex := ImageTexture.create_from_image(img)
	var tex_rect := TextureRect.new()
	tex_rect.texture = tex
	tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	layers_root.add_child(tex_rect)

	layers.append({
		"name": layer_name,
		"image": img,
		"texture": tex,
		"node": tex_rect,
		"visible": true,
		"opacity": 1.0,
		"blend": 0
	})
	active_index = layers.size() - 1
	layers_changed.emit()


func delete_active_layer() -> void:
	if layers.size() <= 1 or active_index < 0:
		return
	layers[active_index]["node"].queue_free()
	layers.remove_at(active_index)
	active_index = clamp(active_index - 1, 0, layers.size() - 1)
	layers_changed.emit()


func duplicate_active_layer() -> void:
	if active_index < 0 or active_index >= layers.size():
		return
	var current := layers[active_index]
	add_layer(current["name"] + " копия", current["image"].duplicate())


func get_active_layer() -> Dictionary:
	if active_index >= 0 and active_index < layers.size():
		return layers[active_index]
	return {}


func pick_composite_color(pos: Vector2i) -> Color:
	var result := Color.WHITE
	for layer in layers:
		var img: Image = layer["image"]
		if pos.x >= 0 and pos.y >= 0 and pos.x < img.get_width() and pos.y < img.get_height():
			result = result.blend(img.get_pixelv(pos))
	return result



func move_active_layer(dir: int) -> void:
	var target := active_index + dir
	if active_index < 0 or target < 0 or target >= layers.size(): return
	var item := layers[active_index]
	layers.remove_at(active_index)
	layers.insert(target, item)
	layers_root.move_child(item["node"], target)
	active_index = target
	layers_changed.emit()

func merge_down() -> void:
	if active_index <= 0 or active_index >= layers.size(): return
	var top := layers[active_index]
	var bot := layers[active_index - 1]
	var src: Image = top["image"]
	var op: float = top.get("opacity", 1.0)
	if top.get("visible", true) and op > 0.0:
		if op < 0.999:
			src = src.duplicate()
			for y in range(src.get_height()):
				for x in range(src.get_width()):
					var c := src.get_pixel(x, y)
					if c.a > 0.0:
						c.a *= op
						src.set_pixel(x, y, c)
		bot["image"].blend_rect(src, Rect2i(Vector2i.ZERO, canvas_size), Vector2i.ZERO)
		bot["texture"].update(bot["image"])
	delete_active_layer()

func flip_active_layer(horizontal: bool) -> void:
	var l := get_active_layer()
	if l.is_empty(): return
	if horizontal: l["image"].flip_x()
	else: l["image"].flip_y()
	l["texture"].update(l["image"])

func set_active_blend_mode(mode_idx: int) -> void:
	var l := get_active_layer()
	if l.is_empty(): return
	l["blend"] = mode_idx
	var mat := CanvasItemMaterial.new()
	match mode_idx:
		0: mat.blend_mode = CanvasItemMaterial.BLEND_MODE_MIX
		1: mat.blend_mode = CanvasItemMaterial.BLEND_MODE_MUL
		2: mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		3: mat.blend_mode = CanvasItemMaterial.BLEND_MODE_SUB
	l["node"].material = mat if mode_idx > 0 else null
	layers_changed.emit()

func _composite_layer_onto(dst: Image, layer: Dictionary) -> void:
	if not layer.get("visible", true): return
	var op: float = layer.get("opacity", 1.0)
	var mode: int = layer.get("blend", 0)
	if op <= 0.0: return
	var src: Image = layer["image"]
	if mode == 0 and op >= 0.999:
		dst.blend_rect(src, Rect2i(Vector2i.ZERO, canvas_size), Vector2i.ZERO)
		return
	for y in range(canvas_size.y):
		for x in range(canvas_size.x):
			var sc := src.get_pixel(x, y)
			var a := sc.a * op
			if a <= 0.0: continue
			var dc := dst.get_pixel(x, y)
			var rgb := Color(sc.r, sc.g, sc.b)
			if mode == 1: rgb = Color(dc.r * sc.r, dc.g * sc.g, dc.b * sc.b)
			elif mode == 2: rgb = Color(minf(1.0, dc.r + sc.r), minf(1.0, dc.g + sc.g), minf(1.0, dc.b + sc.b))
			elif mode == 3: rgb = Color(maxf(0.0, dc.r - sc.r), maxf(0.0, dc.g - sc.g), maxf(0.0, dc.b - sc.b))
			dst.set_pixel(x, y, dc.blend(Color(rgb.r, rgb.g, rgb.b, a)))

func toggle_active_visibility() -> void:
	var l := get_active_layer()
	if l.is_empty(): return
	l["visible"] = not l["visible"]
	l["node"].visible = l["visible"]
	layers_changed.emit()

func set_active_opacity(val: float) -> void:
	var l := get_active_layer()
	if l.is_empty(): return
	l["opacity"] = clampf(val, 0.0, 1.0)
	l["node"].modulate.a = l["opacity"]

func resize_canvas(new_size: Vector2i) -> Vector2i:
	if new_size.x < 1 or new_size.y < 1: return canvas_size
	var off := (new_size - canvas_size) / 2
	canvas_size = new_size
	for l in layers:
		var ni := Image.create(new_size.x, new_size.y, false, Image.FORMAT_RGBA8)
		ni.fill(Color(0, 0, 0, 0)); ni.blit_rect(l["image"], Rect2i(Vector2i.ZERO, l["image"].get_size()), off)
		l["image"] = ni; l["texture"] = ImageTexture.create_from_image(ni); l["node"].texture = l["texture"]
	return canvas_size

func scale_image(new_size: Vector2i) -> Vector2i:
	if new_size.x < 1 or new_size.y < 1: return canvas_size
	canvas_size = new_size
	for l in layers:
		l["image"].resize(new_size.x, new_size.y, Image.INTERPOLATE_LANCZOS)
		l["texture"] = ImageTexture.create_from_image(l["image"]); l["node"].texture = l["texture"]
	return canvas_size

func export_to_png(path: String) -> void:
	var final_img := Image.create(canvas_size.x, canvas_size.y, false, Image.FORMAT_RGBA8)
	final_img.fill(Color(0, 0, 0, 0))
	for layer in layers:
		_composite_layer_onto(final_img, layer)
	final_img.save_png(path)
	print("Сохранено: ", ProjectSettings.globalize_path(path))

func get_composite_image() -> Image:
	var res := Image.create(canvas_size.x, canvas_size.y, false, Image.FORMAT_RGBA8)
	res.fill(Color(0, 0, 0, 0))
	for l in layers:
		_composite_layer_onto(res, l)
	return res

func move_layer_to(from_idx: int, to_idx: int) -> void:
	if from_idx < 0 or from_idx >= layers.size() or to_idx < 0 or to_idx >= layers.size() or from_idx == to_idx: return
	var item := layers[from_idx]
	layers.remove_at(from_idx)
	layers.insert(to_idx, item)
	layers_root.move_child(item["node"], to_idx)
	active_index = to_idx
	layers_changed.emit()
