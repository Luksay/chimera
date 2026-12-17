class_name TextTool
extends Node

func render_text_to_layer(txt: String, font_size: int, col: Color, pos: Vector2i, layer_mgr: LayerManager) -> void:
	if txt.strip_edges() == "":
		return
	var sz := layer_mgr.canvas_size
	var vp := SubViewport.new()
	vp.size = sz
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE

	var lbl := Label.new()
	lbl.text = txt
	lbl.position = Vector2(pos)
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", col)
	vp.add_child(lbl)

	add_child(vp)
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	vp.queue_free()

	var title := "Текст: " + txt.substr(0, 14).replace("\n", " ")
	layer_mgr.add_layer(title, img)
