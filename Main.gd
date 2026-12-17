extends Control

var layer_mgr := LayerManager.new()
var painter := CanvasPainter.new()
var transformer := TransformTools.new()
var ui := EditorUI.new()
var io := ProjectIO.new()
var filters := ImageFilters.new()
var history := HistoryManager.new()
var text_tool := TextTool.new()

var is_panning := false
var is_drawing := false
var last_draw_pos := Vector2i(-1, -1)
var zoom_level := 1.0
var _preview_backup: Image = null

func _ready() -> void:
	for mod in [layer_mgr, painter, transformer, ui, io, filters, history, text_tool]:
		add_child(mod)
	ui.build(self, layer_mgr, painter, transformer)
	_connect_signals()
	_resize_canvas_ui(layer_mgr.canvas_size)

	var bg := Image.create(layer_mgr.canvas_size.x, layer_mgr.canvas_size.y, false, Image.FORMAT_RGBA8)
	bg.fill(Color.WHITE)
	layer_mgr.add_layer("Фон", bg)
	_select_tool(CanvasPainter.Tool.BRUSH)

func _connect_signals() -> void:
	layer_mgr.layers_changed.connect(_refresh_layers_ui)
	ui.tool_selected.connect(_select_tool)
	ui.color_changed.connect(func(c: Color): painter.brush_color = c)
	ui.brush_size_changed.connect(func(s: int): painter.brush_size = s; _sync_cursor())
	ui.brush_hardness_changed.connect(func(h: float): painter.brush_hardness = h; _sync_cursor())
	ui.brush_opacity_changed.connect(func(o: float): painter.brush_opacity = o)
	ui.brush_opacity_changed.connect(func(o: float): painter.brush_opacity = o)
	ui.brush_opacity_changed.connect(func(o: float): painter.brush_opacity = o)
	ui.new_doc_requested.connect(func(sz: Vector2i, transp: bool):
		history.record(layer_mgr)
		for l in layer_mgr.layers: l["node"].queue_free()
		layer_mgr.layers.clear(); layer_mgr.active_index = -1; layer_mgr.canvas_size = sz
		var img := Image.create(sz.x, sz.y, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0) if transp else Color.WHITE)
		layer_mgr.add_layer("Прозрачный фон" if transp else "Фон", img)
		_resize_canvas_ui(sz)
	)
	ui.resize_requested.connect(func(m: String, sz: Vector2i):
		history.record(layer_mgr); _resize_canvas_ui(layer_mgr.resize_canvas(sz) if m == "canvas" else layer_mgr.scale_image(sz)))
	ui.layer_selected.connect(func(idx: int):
		layer_mgr.active_index = layer_mgr.layers.size() - 1 - idx
		var l := layer_mgr.get_active_layer()
		if not l.is_empty():
			ui.opacity_slider.set_value_no_signal(l.get("opacity", 1.0))
			ui.opacity_label.text = "Прозр.: %d%%" % int(round(l.get("opacity", 1.0) * 100))
			ui.blend_opt.select(l.get("blend", 0))
	)
	ui.layer_action.connect(func(act: String):
		history.record(layer_mgr)
		if act == "add": layer_mgr.create_empty_layer()
		elif act == "dup": layer_mgr.duplicate_active_layer()
		elif act == "del": layer_mgr.delete_active_layer()
		elif act == "vis": layer_mgr.toggle_active_visibility()
		elif act == "up": layer_mgr.move_active_layer(1)
		elif act == "down": layer_mgr.move_active_layer(-1)
		elif act == "merge": layer_mgr.merge_down()
		elif act == "flip_h": layer_mgr.flip_active_layer(true)
		elif act == "flip_v": layer_mgr.flip_active_layer(false)
		elif act == "up": layer_mgr.move_active_layer(1)
		elif act == "down": layer_mgr.move_active_layer(-1)
		elif act == "merge": layer_mgr.merge_down()
		elif act == "flip_h": layer_mgr.flip_active_layer(true)
		elif act == "flip_v": layer_mgr.flip_active_layer(false)
		elif act == "up": layer_mgr.move_active_layer(1)
		elif act == "down": layer_mgr.move_active_layer(-1)
		elif act == "merge": layer_mgr.merge_down()
		elif act == "flip_h": layer_mgr.flip_active_layer(true)
		elif act == "flip_v": layer_mgr.flip_active_layer(false)
	)
	ui.layer_opacity_changed.connect(func(v: float):
		layer_mgr.set_active_opacity(v)
		_refresh_layers_ui())
	ui.layer_blend_changed.connect(func(idx: int):
		layer_mgr.set_active_blend_mode(idx)
	)
	ui.file_action.connect(_on_file_action)
	ui.filter_action.connect(_on_filter_action)
	ui.filter_preview.connect(_on_filter_preview)

func _on_file_action(act: String, path: String) -> void:
	match act:
		"open_img": _resize_canvas_ui(io.open_image_or_psd(path, layer_mgr))
		"open_proj": _resize_canvas_ui(io.load_project(path, layer_mgr))
		"save_proj":
			if not path.ends_with(".chimera"): path += ".chimera"
			io.save_project(path, layer_mgr)
		"export_png":
			if not path.ends_with(".png"): path += ".png"
			layer_mgr.export_to_png(path)

func _on_filter_action(act: String, params: Dictionary) -> void:
	var layer := layer_mgr.get_active_layer()
	if layer.is_empty(): return
	if act == "lab_denoise":
		history.record(layer_mgr)
		filters.denoise_lab_color(layer, 2)
	elif act == "stroke":
		history.record(layer_mgr)
		filters.apply_stroke(layer, params.get("thickness", 4), params.get("color", Color.BLACK))

func _on_filter_preview(state: String, act: String, vals: Array) -> void:
	var layer := layer_mgr.get_active_layer()
	if layer.is_empty(): return
	var img: Image = layer["image"]
	match state:
		"start":
			_preview_backup = img.duplicate()
		"update":
			if _preview_backup == null: return
			img.copy_from(_preview_backup)
			match act:
				"hue_sat": filters.adjust_hue_saturation(layer, vals[0], vals[1])
				"bc": filters.adjust_brightness_contrast(layer, vals[0], vals[1])
				"levels": filters.adjust_levels(layer, vals[0], vals[1], vals[2])
				"blur": filters.apply_blur(layer, int(vals[0]))
				"transform": transformer.transform_layer_preview(layer, _preview_backup, vals[0], vals[1], vals[2])
		"commit":
			if _preview_backup != null:
				var cur: Image = img.duplicate()
				img.copy_from(_preview_backup)
				history.record(layer_mgr)
				img.copy_from(cur)
				layer["texture"].update(img)
			_preview_backup = null
		"cancel":
			if _preview_backup != null:
				img.copy_from(_preview_backup)
				layer["texture"].update(img)
				_preview_backup = null

func _paste_clipboard() -> void:
	if transformer.internal_clipboard != null and not Input.is_key_pressed(KEY_SHIFT):
		layer_mgr.add_layer("Вставка слоя", transformer.internal_clipboard.duplicate())
		return
	if DisplayServer.clipboard_has_image():
		var img := DisplayServer.clipboard_get_image()
		if img and not img.is_empty():
			img.convert(Image.FORMAT_RGBA8)
			layer_mgr.add_layer("Вставка", img)
			return
	print("В буфере обмена нет растровой картинки!")

func _resize_canvas_ui(new_size: Vector2i) -> void:
	ui.canvas_container.size = new_size
	await get_tree().process_frame
	ui.canvas_container.position = (ui.canvas_area.size - Vector2(new_size) * zoom_level) / 2.0

func _sync_cursor() -> void:
	var t := CanvasPainter.Tool.EYEDROPPER if Input.is_key_pressed(KEY_ALT) else painter.current_tool
	transformer.show_brush_cursor = (t == CanvasPainter.Tool.BRUSH or t == CanvasPainter.Tool.ERASER)
	transformer.cursor_radius = 0.5 if painter.brush_size == 1 else float(painter.brush_size) * 0.5
	transformer.cursor_hardness = painter.brush_hardness
	ui.overlay_draw.queue_redraw()

func _select_tool(id: CanvasPainter.Tool) -> void:
	painter.current_tool = id
	for k in ui.tool_buttons: ui.tool_buttons[k].button_pressed = (k == id)
	_sync_cursor()

func _refresh_layers_ui() -> void:
	ui.layers_list.clear()
	for i in range(layer_mgr.layers.size() - 1, -1, -1):
		var l := layer_mgr.layers[i]
		var tag := "" if l.get("visible", true) else "[скрыт] "
		var pct := "" if l.get("opacity", 1.0) >= 0.999 else " (%d%%)" % int(round(l.get("opacity", 1.0) * 100))
		ui.layers_list.add_item(tag + l["name"] + pct)
	if layer_mgr.active_index >= 0:
		ui.layers_list.select(layer_mgr.layers.size() - 1 - layer_mgr.active_index)

func _input(event: InputEvent) -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus is TextEdit or focus is LineEdit:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.ctrl_pressed:
			if event.physical_keycode == KEY_Z:
				var sz := history.redo(layer_mgr) if event.shift_pressed else history.undo(layer_mgr)
				_resize_canvas_ui(sz); ui.overlay_draw.queue_redraw()
			elif event.physical_keycode == KEY_Y:
				_resize_canvas_ui(history.redo(layer_mgr)); ui.overlay_draw.queue_redraw()
			elif event.physical_keycode == KEY_B:
				history.record(layer_mgr); layer_mgr.create_empty_layer()
			elif event.physical_keycode == KEY_C:
				if not transformer.copy_selection(layer_mgr.get_active_layer(), false):
					var l := layer_mgr.get_active_layer()
					if not l.is_empty(): transformer.internal_clipboard = l["image"].duplicate()
			elif event.physical_keycode == KEY_X:
				if transformer.has_selection:
					history.record(layer_mgr)
					transformer.copy_selection(layer_mgr.get_active_layer(), true)
			elif event.physical_keycode == KEY_V:
				history.record(layer_mgr); _paste_clipboard()
			elif event.physical_keycode == KEY_J:
				history.record(layer_mgr)
				if not transformer.copy_selection_to_new_layer(layer_mgr):
					layer_mgr.duplicate_active_layer()
			elif event.physical_keycode == KEY_E:
				history.record(layer_mgr); layer_mgr.merge_down()
			elif event.physical_keycode == KEY_E:
				history.record(layer_mgr); layer_mgr.merge_down()
			elif event.physical_keycode == KEY_E:
				history.record(layer_mgr); layer_mgr.merge_down()
			elif event.physical_keycode == KEY_D:
				transformer.clear_selection(); ui.overlay_draw.queue_redraw()
			elif event.physical_keycode == KEY_S:
				ui._on_file_menu_id(2)
			elif event.physical_keycode == KEY_T:
				ui._on_adj_menu_id(0) if false else ui._show_sliders_dialog("Свободная трансформация", "transform", [["Угол (°)", -180.0, 180.0, 0.0], ["Масштаб X (%)", 10.0, 300.0, 100.0], ["Масштаб Y (%)", 10.0, 300.0, 100.0]])
		elif not event.alt_pressed and not event.shift_pressed:
			match event.physical_keycode:
				KEY_V: _select_tool(CanvasPainter.Tool.MOVE)
				KEY_M: _select_tool(CanvasPainter.Tool.SELECT)
				KEY_C: _select_tool(CanvasPainter.Tool.CROP)
				KEY_B: _select_tool(CanvasPainter.Tool.BRUSH)
				KEY_E: _select_tool(CanvasPainter.Tool.ERASER)
				KEY_I: _select_tool(CanvasPainter.Tool.EYEDROPPER)
				KEY_G: _select_tool(CanvasPainter.Tool.FILL)
				KEY_T: _select_tool(CanvasPainter.Tool.TEXT)
				KEY_DELETE:
					if transformer.has_selection: history.record(layer_mgr)
					transformer.delete_selection_pixels(layer_mgr.get_active_layer())
				KEY_ENTER, KEY_KP_ENTER:
					if painter.current_tool == CanvasPainter.Tool.CROP and transformer.has_selection:
						history.record(layer_mgr); _resize_canvas_ui(transformer.apply_crop(layer_mgr)); ui.overlay_draw.queue_redraw()
				KEY_BRACKETLEFT: ui.size_slider.value = maxi(1, int(painter.brush_size * 0.85) - 1)
				KEY_BRACKETRIGHT: ui.size_slider.value = mini(5000, int(painter.brush_size * 1.15) + 1)

	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE or (event.button_index == MOUSE_BUTTON_LEFT and Input.is_key_pressed(KEY_SPACE)):
			is_panning = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed: _zoom(1.1, event.position)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed: _zoom(0.9, event.position)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and ui.canvas_area.get_global_rect().has_point(event.position):
				is_drawing = true
				last_draw_pos = Vector2i(ui.canvas_container.get_local_mouse_position())
				_handle_pointer(last_draw_pos, true, true)
			elif not event.pressed and is_drawing:
				is_drawing = false; transformer.end_move(); transformer.end_rect(); ui.overlay_draw.queue_redraw()

	if event is InputEventMouseMotion:
		transformer.cursor_pos = ui.canvas_container.get_local_mouse_position()
		_sync_cursor()
		if is_panning: ui.canvas_container.position += event.relative
		elif is_drawing:
			var p := Vector2i(transformer.cursor_pos)
			_handle_pointer(p, false, false); last_draw_pos = p

func _zoom(factor: float, g_mouse: Vector2) -> void:
	if not ui.canvas_area.get_global_rect().has_point(g_mouse): return
	var old := zoom_level
	zoom_level = clampf(zoom_level * factor, 0.1, 16.0)
	ui.canvas_container.scale = Vector2(zoom_level, zoom_level)
	var local_m := ui.canvas_area.get_local_mouse_position()
	ui.canvas_container.position = local_m - (local_m - ui.canvas_container.position) * (zoom_level / old)

func _handle_pointer(pos: Vector2i, is_down: bool, first_click: bool) -> void:
	var layer := layer_mgr.get_active_layer()
	if layer.is_empty(): return
	var tool := CanvasPainter.Tool.EYEDROPPER if Input.is_key_pressed(KEY_ALT) else painter.current_tool
	var img: Image = layer["image"]
	match tool:
		CanvasPainter.Tool.MOVE:
			if is_down: history.record(layer_mgr); transformer.start_move(img, pos)
			else: transformer.update_move(layer, pos)
		CanvasPainter.Tool.SELECT, CanvasPainter.Tool.CROP:
			if is_down: transformer.start_rect(pos)
			else: transformer.update_rect(pos, layer_mgr.canvas_size)
			ui.overlay_draw.queue_redraw()
		CanvasPainter.Tool.EYEDROPPER:
			var c := layer_mgr.pick_composite_color(pos)
			painter.brush_color = c; ui.color_btn.color = c
		CanvasPainter.Tool.BRUSH, CanvasPainter.Tool.ERASER:
			if first_click: history.record(layer_mgr)
			painter.clip_rect = transformer.selection_rect if transformer.has_selection else Rect2i()
			painter.draw_stroke(img, last_draw_pos, pos, painter.brush_color, tool == CanvasPainter.Tool.ERASER); layer["texture"].update(img)
		CanvasPainter.Tool.FILL:
			if first_click and Rect2i(Vector2i.ZERO, layer_mgr.canvas_size).has_point(pos):
				history.record(layer_mgr); painter.clip_rect = transformer.selection_rect if transformer.has_selection else Rect2i()
				painter.flood_fill(img, pos, painter.brush_color); layer["texture"].update(img)
		CanvasPainter.Tool.TEXT:
			if is_down:
				is_drawing = false
				_open_text_dialog(pos)

func _open_text_dialog(pos: Vector2i) -> void:
	var dlg := AcceptDialog.new(); dlg.title = "Добавить текст"; dlg.add_cancel_button("Отмена")
	var vb := VBoxContainer.new(); vb.custom_minimum_size = Vector2(300, 140); dlg.add_child(vb)
	var te := TextEdit.new(); te.placeholder_text = "Введи текст (можно в несколько строк)..."; te.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var sb := SpinBox.new(); sb.min_value = 8; sb.max_value = 300; sb.value = 48; sb.prefix = "Размер шрифта: "; sb.suffix = " px"
	vb.add_child(te); vb.add_child(sb)
	dlg.confirmed.connect(func():
		history.record(layer_mgr)
		text_tool.render_text_to_layer(te.text, int(sb.value), painter.brush_color, pos, layer_mgr)
		dlg.queue_free()
	)
	dlg.canceled.connect(func(): dlg.queue_free())
	add_child(dlg); dlg.popup_centered(); te.grab_focus()
