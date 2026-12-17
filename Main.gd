extends Control

var layer_mgr := LayerManager.new()
var painter := CanvasPainter.new()
var transformer := TransformTools.new()
var ui := EditorUI.new()
var io := ProjectIO.new()
var filters := ImageFilters.new()
var history := HistoryManager.new()
var text_tool := TextTool.new()
var keybinds := Keybinds.new()

var is_panning := false
var is_drawing := false
var last_draw_pos := Vector2i(-1, -1)
var last_stroke_end := Vector2i(-1, -1)
var _smooth_pos := Vector2.ZERO
var brush_smoothness := 0.0
var zoom_level := 1.0
var _preview_backup: Image = null
var docs: Array[Dictionary] = []
var active_doc_idx := -1

func _ready() -> void:
	for mod in [layer_mgr, painter, transformer, ui, io, filters, history, text_tool, keybinds]:
		add_child(mod)
	ui.keybinds = keybinds
	ui.build(self, layer_mgr, painter, transformer)
	_connect_signals()
	_resize_canvas_ui(layer_mgr.canvas_size)

	var bg := Image.create(layer_mgr.canvas_size.x, layer_mgr.canvas_size.y, false, Image.FORMAT_RGBA8)
	bg.fill(Color.WHITE)
	layer_mgr.add_layer("Фон", bg)
	_register_new_doc("Без имени 1")
	_select_tool(CanvasPainter.Tool.BRUSH)

func _connect_signals() -> void:
	layer_mgr.layers_changed.connect(_refresh_layers_ui)
	ui.tool_selected.connect(_select_tool)
	ui.color_changed.connect(func(c: Color): painter.brush_color = c)
	ui.brush_size_changed.connect(func(s: int): painter.brush_size = s; _sync_cursor())
	ui.brush_hardness_changed.connect(func(h: float): painter.brush_hardness = h; _sync_cursor())
	ui.brush_opacity_changed.connect(func(o: float): painter.brush_opacity = o)
	ui.brush_smoothness_changed.connect(func(s: float): brush_smoothness = s)
	ui.symmetry_changed.connect(func(sx: bool, sy: bool):
		painter.sym_x = sx; painter.sym_y = sy; transformer.sym_x = sx; transformer.sym_y = sy; ui.overlay_draw.queue_redraw())
	ui.layer_reordered.connect(func(f_ui: int, t_ui: int):
		history.record(layer_mgr)
		var n := layer_mgr.layers.size() - 1
		layer_mgr.move_layer_to(n - f_ui, n - t_ui))
	ui.brush_opacity_changed.connect(func(o: float): painter.brush_opacity = o)
	ui.brush_opacity_changed.connect(func(o: float): painter.brush_opacity = o)
	ui.new_doc_requested.connect(func(sz: Vector2i, transp: bool):
		_stash_current_doc()
		for l in layer_mgr.layers: l["node"].queue_free()
		layer_mgr.layers.clear(); layer_mgr.active_index = -1; layer_mgr.canvas_size = sz
		history.undo_stack.clear(); history.redo_stack.clear(); zoom_level = 1.0; ui.canvas_container.scale = Vector2.ONE
		var img := Image.create(sz.x, sz.y, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0) if transp else Color.WHITE)
		layer_mgr.add_layer("Прозрачный фон" if transp else "Фон", img)
		_register_new_doc("Документ %d" % (docs.size() + 1))
		_resize_canvas_ui(sz)
	)
	ui.tab_selected.connect(_switch_doc)
	ui.tab_closed.connect(_close_doc)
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
		elif act == "free_transform":
			if transformer.start_free_transform(layer_mgr.get_active_layer()): ui.overlay_draw.queue_redraw()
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
		"open_img":
			_stash_current_doc(); history.undo_stack.clear(); history.redo_stack.clear()
			zoom_level = 1.0; ui.canvas_container.scale = Vector2.ONE
			var sz := io.open_image_or_psd(path, layer_mgr)
			_register_new_doc(path.get_file()); _resize_canvas_ui(sz)
		"open_proj":
			_stash_current_doc(); history.undo_stack.clear(); history.redo_stack.clear()
			zoom_level = 1.0; ui.canvas_container.scale = Vector2.ONE
			var sz := io.load_project(path, layer_mgr)
			_register_new_doc(path.get_file()); _resize_canvas_ui(sz)
		"save_proj":
			if not path.to_lower().ends_with(".psd"): path += ".psd"
			io.save_psd(path, layer_mgr)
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
	var is_be := (t == CanvasPainter.Tool.BRUSH or t == CanvasPainter.Tool.ERASER)
	transformer.show_brush_cursor = is_be
	transformer.show_line_preview = is_be and not is_drawing and Input.is_key_pressed(KEY_SHIFT) and last_stroke_end.x >= 0
	transformer.line_preview_start = last_stroke_end
	transformer.cursor_radius = 0.5 if painter.brush_size == 1 else float(maxi(1, painter.brush_size / 2))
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
	if event is InputEventKey and event.physical_keycode == KEY_SHIFT:
		_sync_cursor()
	if event is InputEventKey and event.pressed and not event.echo and ui._listening_act == "":
		if keybinds.matches("redo", event) or (event.ctrl_pressed and event.physical_keycode == KEY_Y):
			_resize_canvas_ui(history.redo(layer_mgr)); ui.overlay_draw.queue_redraw()
		elif keybinds.matches("undo", event):
			_resize_canvas_ui(history.undo(layer_mgr)); ui.overlay_draw.queue_redraw()
		elif keybinds.matches("new_layer", event): history.record(layer_mgr); layer_mgr.create_empty_layer()
		elif keybinds.matches("copy", event):
			if not transformer.copy_selection(layer_mgr.get_active_layer(), false):
				var l := layer_mgr.get_active_layer()
				if not l.is_empty(): transformer.internal_clipboard = l["image"].duplicate()
		elif keybinds.matches("cut", event):
			if transformer.has_selection: history.record(layer_mgr); transformer.copy_selection(layer_mgr.get_active_layer(), true)
		elif keybinds.matches("paste", event): history.record(layer_mgr); _paste_clipboard()
		elif keybinds.matches("dup_layer", event):
			history.record(layer_mgr)
			if not transformer.copy_selection_to_new_layer(layer_mgr): layer_mgr.duplicate_active_layer()
		elif keybinds.matches("merge_down", event): history.record(layer_mgr); layer_mgr.merge_down()
		elif keybinds.matches("deselect", event): transformer.clear_selection(); ui.overlay_draw.queue_redraw()
		elif keybinds.matches("save_psd", event): ui._on_file_menu_id(2)
		elif keybinds.matches("transform", event):
			history.record(layer_mgr)
			if transformer.start_free_transform(layer_mgr.get_active_layer()): ui.overlay_draw.queue_redraw()
		elif keybinds.matches("del_sel", event):
			if transformer.has_selection: history.record(layer_mgr)
			transformer.delete_selection_pixels(layer_mgr.get_active_layer())
		elif keybinds.matches("tool_move", event): _select_tool(CanvasPainter.Tool.MOVE)
		elif keybinds.matches("tool_select", event): _select_tool(CanvasPainter.Tool.SELECT)
		elif keybinds.matches("tool_crop", event): _select_tool(CanvasPainter.Tool.CROP)
		elif keybinds.matches("tool_brush", event): _select_tool(CanvasPainter.Tool.BRUSH)
		elif keybinds.matches("tool_eraser", event): _select_tool(CanvasPainter.Tool.ERASER)
		elif keybinds.matches("tool_eyedropper", event): _select_tool(CanvasPainter.Tool.EYEDROPPER)
		elif keybinds.matches("tool_fill", event): _select_tool(CanvasPainter.Tool.FILL)
		elif keybinds.matches("tool_text", event): _select_tool(CanvasPainter.Tool.TEXT)
		elif event.physical_keycode == KEY_ESCAPE and transformer.tf_active:
			transformer.cancel_free_transform(); ui.overlay_draw.queue_redraw()
		elif (event.physical_keycode == KEY_ENTER or event.physical_keycode == KEY_KP_ENTER):
			if transformer.tf_active: transformer.commit_free_transform(); ui.overlay_draw.queue_redraw()
			elif painter.current_tool == CanvasPainter.Tool.CROP and transformer.has_selection:
				history.record(layer_mgr); _resize_canvas_ui(transformer.apply_crop(layer_mgr)); ui.overlay_draw.queue_redraw()

	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE or (event.button_index == MOUSE_BUTTON_LEFT and Input.is_key_pressed(KEY_SPACE)):
			is_panning = event.pressed
		elif event.pressed and (event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var dir := 1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1
			if event.ctrl_pressed:
				var cur := int(ui.size_slider.value)
				var step := 1 if cur < 10 else (2 if cur < 30 else (5 if cur < 100 else 15))
				ui.size_slider.value = clampi(cur + dir * step, 1, 5000)
			elif event.alt_pressed:
				_zoom(1.15 if dir > 0 else 1.0 / 1.15, event.position)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and ui.canvas_area.get_global_rect().has_point(event.position):
				is_drawing = true
				_smooth_pos = ui.canvas_container.get_local_mouse_position()
				last_draw_pos = Vector2i(_smooth_pos)
				_handle_pointer(last_draw_pos, true, true)
			elif not event.pressed and is_drawing:
				if brush_smoothness > 0.0 and (painter.current_tool == CanvasPainter.Tool.BRUSH or painter.current_tool == CanvasPainter.Tool.ERASER):
					var end_p := Vector2i(ui.canvas_container.get_local_mouse_position())
					if end_p != last_draw_pos:
						_handle_pointer(end_p, false, false)
				is_drawing = false; transformer.end_move(); transformer.tf_pointer_up(); transformer.end_rect(); ui.overlay_draw.queue_redraw()

	if event is InputEventMouseMotion:
		transformer.cursor_pos = ui.canvas_container.get_local_mouse_position()
		_sync_cursor()
		if is_panning: ui.canvas_container.position += event.relative
		elif is_drawing:
			var target := transformer.cursor_pos
			var use_smooth := brush_smoothness > 0.0 and (painter.current_tool == CanvasPainter.Tool.BRUSH or painter.current_tool == CanvasPainter.Tool.ERASER)
			_smooth_pos = _smooth_pos.lerp(target, 1.0 - brush_smoothness) if use_smooth else target
			var p := Vector2i(_smooth_pos)
			if not use_smooth or p != last_draw_pos:
				_handle_pointer(p, false, false); last_draw_pos = p

func _zoom(factor: float, g_mouse: Vector2) -> void:
	if not ui.canvas_area.get_global_rect().has_point(g_mouse): return
	var old := zoom_level
	zoom_level = clampf(zoom_level * factor, 0.1, 16.0)
	ui.canvas_container.scale = Vector2(zoom_level, zoom_level)
	var local_m := ui.canvas_area.get_local_mouse_position()
	ui.canvas_container.position = local_m - (local_m - ui.canvas_container.position) * (zoom_level / old)

func _handle_pointer(pos: Vector2i, is_down: bool, first_click: bool) -> void:
	if transformer.tf_active:
		if first_click: transformer.tf_pointer_down(transformer.cursor_pos)
		else: transformer.tf_pointer_move(transformer.cursor_pos, Input.is_key_pressed(KEY_SHIFT))
		ui.overlay_draw.queue_redraw(); return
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
			if first_click:
				history.record(layer_mgr)
				if Input.is_key_pressed(KEY_SHIFT) and last_stroke_end.x >= 0:
					last_draw_pos = last_stroke_end
			painter.clip_rect = transformer.selection_rect if transformer.has_selection else Rect2i()
			painter.draw_stroke(img, last_draw_pos, pos, painter.brush_color, tool == CanvasPainter.Tool.ERASER)
			last_stroke_end = pos
			layer["texture"].update(img)
		CanvasPainter.Tool.FILL:
			if first_click and Rect2i(Vector2i.ZERO, layer_mgr.canvas_size).has_point(pos):
				history.record(layer_mgr); painter.clip_rect = transformer.selection_rect if transformer.has_selection else Rect2i()
				var ref: Image = layer_mgr.get_composite_image() if ui.fill_all_layers_cb.button_pressed else null
				painter.flood_fill(img, pos, painter.brush_color, ref); layer["texture"].update(img)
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

func _register_new_doc(title: String) -> void:
	var d := {"title": title, "size": layer_mgr.canvas_size, "layers": layer_mgr.layers.duplicate(), "active": layer_mgr.active_index, "zoom": zoom_level, "pos": ui.canvas_container.position, "undo": history.undo_stack.duplicate(), "redo": history.redo_stack.duplicate()}
	docs.append(d); active_doc_idx = docs.size() - 1
	ui.doc_tabs.add_tab(title); ui.doc_tabs.current_tab = active_doc_idx

func _stash_current_doc() -> void:
	if active_doc_idx < 0 or active_doc_idx >= docs.size(): return
	if transformer.tf_active: transformer.commit_free_transform()
	transformer.clear_selection()
	var d := docs[active_doc_idx]
	d["size"] = layer_mgr.canvas_size; d["layers"] = layer_mgr.layers.duplicate(); d["active"] = layer_mgr.active_index
	d["zoom"] = zoom_level; d["pos"] = ui.canvas_container.position; d["undo"] = history.undo_stack.duplicate(); d["redo"] = history.redo_stack.duplicate()
	for l in layer_mgr.layers: l["node"].visible = false
	layer_mgr.layers.clear(); layer_mgr.active_index = -1

func _switch_doc(idx: int) -> void:
	if idx == active_doc_idx or idx < 0 or idx >= docs.size(): return
	_stash_current_doc(); active_doc_idx = idx
	var d := docs[idx]
	layer_mgr.canvas_size = d["size"]; layer_mgr.layers = d["layers"].duplicate(); layer_mgr.active_index = d["active"]
	for l in layer_mgr.layers: l["node"].visible = l.get("visible", true)
	zoom_level = d["zoom"]; ui.canvas_container.scale = Vector2(zoom_level, zoom_level)
	ui.canvas_container.size = d["size"]; ui.canvas_container.position = d["pos"]
	history.undo_stack = d["undo"].duplicate(); history.redo_stack = d["redo"].duplicate()
	layer_mgr.layers_changed.emit(); ui.overlay_draw.queue_redraw()

func _close_doc(idx: int) -> void:
	if docs.size() <= 1 or idx < 0 or idx >= docs.size(): return
	if idx == active_doc_idx:
		for l in layer_mgr.layers: l["node"].queue_free()
		layer_mgr.layers.clear(); active_doc_idx = -1
	else:
		for l in docs[idx]["layers"]: l["node"].queue_free()
	docs.remove_at(idx); ui.doc_tabs.remove_tab(idx)
	_switch_doc(mini(idx, docs.size() - 1)); ui.doc_tabs.current_tab = active_doc_idx
