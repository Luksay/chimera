class_name EditorUI
extends Node

signal tool_selected(tool_id: CanvasPainter.Tool)
signal color_changed(color: Color)
signal brush_size_changed(new_size: int)
signal brush_hardness_changed(val: float)
signal brush_opacity_changed(val: float)
signal resize_requested(mode: String, new_size: Vector2i)
signal new_doc_requested(new_size: Vector2i, transparent: bool)
signal layer_selected(ui_index: int)
signal layer_action(action: String)
signal layer_opacity_changed(val: float)
signal layer_blend_changed(mode_idx: int)
signal file_action(action: String, path: String)
signal filter_action(action: String, params: Dictionary)
signal filter_preview(state: String, action: String, values: Array)

var canvas_area: Control
var canvas_container: Control
var overlay_draw: Control
var layers_list: ItemList
var color_btn: ColorPickerButton
var size_slider: HSlider
var opacity_slider: HSlider
var opacity_label: Label
var blend_opt: OptionButton
var file_dialog: FileDialog
var tool_buttons: Dictionary = {}
var _pending_file_action := ""
var _root: Control

func build(root: Control, layer_mgr: LayerManager, painter: CanvasPainter, transformer: TransformTools) -> void:
	_root = root
	if root.has_node("Background"): root.get_node("Background").color = Color("#1e1e1e")
	var main_vbox := VBoxContainer.new()
	main_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	main_vbox.add_theme_constant_override("separation", 0)
	root.add_child(main_vbox)

	var top_bar := PanelContainer.new(); main_vbox.add_child(top_bar)
	var menu_hbox := HBoxContainer.new(); top_bar.add_child(menu_hbox)

	var file_menu := MenuButton.new(); file_menu.text = "Файл"
	var fp := file_menu.get_popup()
	fp.add_item("Создать новый...", 4); fp.add_separator(); fp.add_item("Открыть картинку / PSD...", 0); fp.add_item("Открыть проект (.chimera)...", 1)
	fp.add_separator(); fp.add_item("Сохранить проект (.chimera)...", 2); fp.add_item("Экспорт в PNG...", 3)
	fp.id_pressed.connect(_on_file_menu_id); menu_hbox.add_child(file_menu)

	var im := MenuButton.new(); im.text = "Изображение"
	im.get_popup().add_item("Размер холста...", 0); im.get_popup().add_item("Размер изображения...", 1)
	im.get_popup().add_separator(); im.get_popup().add_item("Отразить слой по горизонтали", 2); im.get_popup().add_item("Отразить слой по вертикали", 3); im.get_popup().add_separator(); im.get_popup().add_item("Свободная трансформация (Ctrl+T)...", 4)
	im.get_popup().id_pressed.connect(_on_img_menu_id)
	menu_hbox.add_child(im)

	var adj_menu := MenuButton.new(); adj_menu.text = "Коррекция"
	var ap := adj_menu.get_popup()
	ap.add_item("Цветовой тон / Насыщенность...", 0); ap.add_item("Яркость / Контраст...", 1)
	ap.add_item("Уровни (Levels)...", 2); ap.add_separator(); ap.add_item("Убрать цветовой шум (Lab)", 3); ap.add_separator(); ap.add_item("Обводка слоя (Stroke)...", 4); ap.add_item("Размытие (Blur)...", 5)
	ap.id_pressed.connect(_on_adj_menu_id); menu_hbox.add_child(adj_menu)

	var hbox := HBoxContainer.new()
	hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override("separation", 0)
	main_vbox.add_child(hbox)
	var tools_panel := PanelContainer.new(); tools_panel.custom_minimum_size = Vector2(56, 0); hbox.add_child(tools_panel)
	var tools_vbox := VBoxContainer.new(); tools_panel.add_child(tools_vbox)
	for item in [
		["V", "move", "Перемещение (V)", CanvasPainter.Tool.MOVE], ["M", "select", "Выделение (M)", CanvasPainter.Tool.SELECT],
		["C", "crop", "Кадрирование (C -> Enter)", CanvasPainter.Tool.CROP], ["B", "brush", "Кисть (B)", CanvasPainter.Tool.BRUSH],
		["E", "eraser", "Ластик (E)", CanvasPainter.Tool.ERASER], ["I", "eyedropper", "Пипетка (I / Alt)", CanvasPainter.Tool.EYEDROPPER],
		["G", "fill", "Заливка (G)", CanvasPainter.Tool.FILL], ["T", "text", "Текст (T)", CanvasPainter.Tool.TEXT]
	]:
		var b := Button.new(); b.tooltip_text = item[2]; b.toggle_mode = true
		b.custom_minimum_size = Vector2(44, 44); b.expand_icon = true; b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var icon_path := ProjectSettings.globalize_path("res://icons/" + item[1] + ".png")
		if FileAccess.file_exists(icon_path):
			var img := Image.load_from_file(icon_path)
			if img and not img.is_empty(): b.icon = ImageTexture.create_from_image(img)
		if b.icon == null: b.text = item[0]
		var id: CanvasPainter.Tool = item[3]
		b.pressed.connect(func(): tool_selected.emit(id)); tools_vbox.add_child(b); tool_buttons[id] = b

	color_btn = ColorPickerButton.new(); color_btn.custom_minimum_size = Vector2(40, 40)
	color_btn.color = painter.brush_color; color_btn.color_changed.connect(func(c: Color): color_changed.emit(c))
	tools_vbox.add_child(color_btn)

	canvas_area = Control.new(); canvas_area.clip_contents = true
	canvas_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL; canvas_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_child(canvas_area)
	canvas_container = Control.new(); canvas_area.add_child(canvas_container)

	var checker := TextureRect.new(); checker.texture = _make_checker()
	checker.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED; checker.stretch_mode = TextureRect.STRETCH_TILE
	checker.set_anchors_preset(Control.PRESET_FULL_RECT); checker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas_container.add_child(checker)

	var layers_root := Control.new(); layers_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	layers_root.mouse_filter = Control.MOUSE_FILTER_IGNORE; canvas_container.add_child(layers_root)
	layer_mgr.layers_root = layers_root

	overlay_draw = Control.new(); overlay_draw.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay_draw.draw.connect(func(): transformer.draw_overlay(overlay_draw)); canvas_container.add_child(overlay_draw)
	var right_panel := PanelContainer.new(); right_panel.custom_minimum_size = Vector2(250, 0); hbox.add_child(right_panel)
	var right_vbox := VBoxContainer.new(); right_panel.add_child(right_vbox)

	var lbl := Label.new(); lbl.text = "Размер: 12 px"; right_vbox.add_child(lbl)
	size_slider = HSlider.new(); size_slider.min_value = 1; size_slider.max_value = 5000; size_slider.value = painter.brush_size
	size_slider.value_changed.connect(func(v: float): lbl.text = "Размер: %d px" % int(v); brush_size_changed.emit(int(v)))
	right_vbox.add_child(size_slider)

	var hl := Label.new(); hl.text = "Жёсткость: 100%"; right_vbox.add_child(hl)
	var hs := HSlider.new(); hs.min_value = 0.0; hs.max_value = 1.0; hs.step = 0.05; hs.value = 1.0
	hs.value_changed.connect(func(v: float): hl.text = "Жёсткость: %d%%" % int(round(v * 100)); brush_hardness_changed.emit(v))
	right_vbox.add_child(hs)

	var bl := Label.new(); bl.text = "Нажим кисти: 100%"; right_vbox.add_child(bl)
	var bs := HSlider.new(); bs.min_value = 0.05; bs.max_value = 1.0; bs.step = 0.05; bs.value = 1.0
	bs.value_changed.connect(func(v: float): bl.text = "Нажим кисти: %d%%" % int(round(v * 100)); brush_opacity_changed.emit(v))
	right_vbox.add_child(bs)

	var op_box := HBoxContainer.new(); right_vbox.add_child(op_box)
	opacity_label = Label.new(); opacity_label.text = "Прозр.: 100%"; op_box.add_child(opacity_label)
	var eye_btn := Button.new(); eye_btn.text = "👁 Видимость"; eye_btn.pressed.connect(func(): layer_action.emit("vis")); op_box.add_child(eye_btn)

	opacity_slider = HSlider.new(); opacity_slider.min_value = 0.0; opacity_slider.max_value = 1.0; opacity_slider.step = 0.01; opacity_slider.value = 1.0
	opacity_slider.value_changed.connect(func(v: float): opacity_label.text = "Прозр.: %d%%" % int(round(v * 100)); layer_opacity_changed.emit(v))
	right_vbox.add_child(opacity_slider)

	blend_opt = OptionButton.new()
	for m in ["Режим: Обычный", "Режим: Умножение (Multiply)", "Режим: Сложение (Add)", "Режим: Вычитание (Sub)"]:
		blend_opt.add_item(m)
	blend_opt.item_selected.connect(func(idx: int): layer_blend_changed.emit(idx))
	right_vbox.add_child(blend_opt)

	layers_list = ItemList.new(); layers_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layers_list.item_selected.connect(func(idx: int): layer_selected.emit(idx)); right_vbox.add_child(layers_list)

	var ob := HBoxContainer.new(); right_vbox.add_child(ob)
	for a in [["▲ Вверх", "up"], ["▼ Вниз", "down"], ["Склеить", "merge"]]:
		var b := Button.new(); b.text = a[0]; b.size_flags_horizontal = Control.SIZE_EXPAND_FILL; var c: String = a[1]; b.pressed.connect(func(): layer_action.emit(c)); ob.add_child(b)

	var btns := HBoxContainer.new(); right_vbox.add_child(btns)
	for act in [["+ Слой", "add"], ["Копия", "dup"], ["Удалить", "del"]]:
		var b := Button.new(); b.text = act[0]; b.size_flags_horizontal = Control.SIZE_EXPAND_FILL; var code: String = act[1]; b.pressed.connect(func(): layer_action.emit(code)); btns.add_child(b)

	file_dialog = FileDialog.new(); file_dialog.access = FileDialog.ACCESS_FILESYSTEM; file_dialog.use_native_dialog = true
	file_dialog.file_selected.connect(func(path: String): file_action.emit(_pending_file_action, path)); root.add_child(file_dialog)

func _on_file_menu_id(id: int) -> void:
	file_dialog.clear_filters()
	match id:
		0: _pending_file_action = "open_img"; file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE; file_dialog.add_filter("*.png, *.jpg, *.jpeg, *.webp, *.psd, *.chimera", "Изображения и проекты")
		1: _pending_file_action = "open_proj"; file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE; file_dialog.add_filter("*.chimera", "Проект Chimera")
		2: _pending_file_action = "save_proj"; file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE; file_dialog.add_filter("*.chimera", "Проект Chimera")
		4: _show_new_doc_dlg(); return
		3: _pending_file_action = "export_png"; file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE; file_dialog.add_filter("*.png", "PNG изображение")
	file_dialog.popup_centered(Vector2i(700, 500))

func _on_img_menu_id(id: int) -> void:
	if id < 2:
		_show_resize_dlg("canvas" if id == 0 else "scale")
	elif id == 4:
		_show_sliders_dialog("Свободная трансформация", "transform", [["Угол (°)", -180.0, 180.0, 0.0], ["Масштаб X (%)", 10.0, 300.0, 100.0], ["Масштаб Y (%)", 10.0, 300.0, 100.0]])
	else:
		layer_action.emit("flip_h" if id == 2 else "flip_v")

func _on_adj_menu_id(id: int) -> void:
	match id:
		0: _show_sliders_dialog("Цветовой тон / Насыщенность", "hue_sat", [["Тон (Hue)", -0.5, 0.5, 0.0], ["Насыщенность", -1.0, 1.0, 0.0]])
		1: _show_sliders_dialog("Яркость / Контраст", "bc", [["Яркость", -0.5, 0.5, 0.0], ["Контраст", 0.2, 2.5, 1.0]])
		2: _show_sliders_dialog("Уровни", "levels", [["Чёрный", 0.0, 0.9, 0.0], ["Белый", 0.1, 1.0, 1.0], ["Гамма", 0.2, 2.5, 1.0]])
		3: filter_action.emit("lab_denoise", {})
		4: _show_stroke_dialog()
		5: _show_sliders_dialog("Размытие (Blur)", "blur", [["Радиус (px)", 0.0, 40.0, 0.0]])

func _show_stroke_dialog() -> void:
	var dlg := AcceptDialog.new(); dlg.title = "Обводка слоя (Stroke)"; dlg.add_cancel_button("Отмена")
	var vb := VBoxContainer.new(); vb.custom_minimum_size = Vector2(260, 0); dlg.add_child(vb)
	var sb := SpinBox.new(); sb.min_value = 1; sb.max_value = 60; sb.value = 4; sb.prefix = "Толщина: "; sb.suffix = " px"
	var cp := ColorPickerButton.new(); cp.custom_minimum_size = Vector2(0, 36); cp.color = Color.BLACK
	vb.add_child(sb); vb.add_child(cp)
	dlg.confirmed.connect(func():
		filter_action.emit("stroke", {"thickness": int(sb.value), "color": cp.color})
		dlg.queue_free()
	)
	dlg.canceled.connect(func(): dlg.queue_free())
	_root.add_child(dlg); dlg.popup_centered()

func _show_sliders_dialog(title: String, act: String, specs: Array) -> void:
	filter_preview.emit("start", act, [])
	var dlg := AcceptDialog.new(); dlg.title = title; dlg.add_cancel_button("Отмена")
	var vb := VBoxContainer.new(); vb.custom_minimum_size = Vector2(300, 0); dlg.add_child(vb)
	var sliders := []
	for s in specs:
		var l := Label.new(); l.text = "%s: %.2f" % [s[0], s[3]]
		var sl := HSlider.new(); sl.min_value = s[1]; sl.max_value = s[2]; sl.step = 0.01; sl.value = s[3]
		sl.value_changed.connect(func(v: float): l.text = "%s: %.2f" % [s[0], v]; filter_preview.emit("update", act, sliders.map(func(item): return item.value)))
		vb.add_child(l); vb.add_child(sl); sliders.append(sl)
	dlg.confirmed.connect(func(): filter_preview.emit("commit", act, []); dlg.queue_free())
	dlg.canceled.connect(func(): filter_preview.emit("cancel", act, []); dlg.queue_free())
	_root.add_child(dlg); dlg.popup_centered(Vector2i(320, 220))

func _show_new_doc_dlg() -> void:
	var d := AcceptDialog.new(); d.title = "Новый документ"; d.add_cancel_button("Отмена")
	var vb := VBoxContainer.new(); d.add_child(vb)
	var wb := SpinBox.new(); wb.min_value = 8; wb.max_value = 8192; wb.value = 64; wb.prefix = "W: "
	var hb := SpinBox.new(); hb.min_value = 8; hb.max_value = 8192; hb.value = 64; hb.prefix = "H: "
	var cb := CheckBox.new(); cb.text = "Прозрачный фон"; cb.button_pressed = true
	vb.add_child(wb); vb.add_child(hb); vb.add_child(cb)
	d.confirmed.connect(func(): new_doc_requested.emit(Vector2i(int(wb.value), int(hb.value)), cb.button_pressed); d.queue_free())
	d.canceled.connect(func(): d.queue_free()); _root.add_child(d); d.popup_centered()

func _show_resize_dlg(m: String) -> void:
	var d := AcceptDialog.new(); d.title = "Размер холста" if m == "canvas" else "Масштаб"; d.add_cancel_button("Отмена")
	var vb := VBoxContainer.new(); d.add_child(vb)
	var wb := SpinBox.new(); wb.min_value = 16; wb.max_value = 8192; wb.value = canvas_container.size.x; wb.prefix = "W: "
	var hb := SpinBox.new(); hb.min_value = 16; hb.max_value = 8192; hb.value = canvas_container.size.y; hb.prefix = "H: "
	vb.add_child(wb); vb.add_child(hb)
	d.confirmed.connect(func(): resize_requested.emit(m, Vector2i(int(wb.value), int(hb.value))); d.queue_free())
	d.canceled.connect(func(): d.queue_free()); _root.add_child(d); d.popup_centered()

func _make_checker() -> ImageTexture:
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	img.fill_rect(Rect2i(0, 0, 16, 16), Color("#cccccc")); img.fill_rect(Rect2i(16, 16, 16, 16), Color("#cccccc"))
	img.fill_rect(Rect2i(16, 0, 16, 16), Color("#999999")); img.fill_rect(Rect2i(0, 16, 16, 16), Color("#999999"))
	return ImageTexture.create_from_image(img)
