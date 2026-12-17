class_name ProjectIO
extends Node

const PY_SCRIPT := """import sys, os, json
from psd_tools import PSDImage

psd_path, out_dir = sys.argv[1], sys.argv[2]
os.makedirs(out_dir, exist_ok=True)
psd = PSDImage.open(psd_path)
layers_info = []

for i, layer in enumerate(psd):
	if layer.is_group():
		continue
	img = layer.composite()
	if img is None:
		continue
	fname = f"layer_{i}.png"
	img.save(os.path.join(out_dir, fname))
	layers_info.append({"name": layer.name, "file": fname, "left": layer.left, "top": layer.top})

with open(os.path.join(out_dir, "info.json"), "w", encoding="utf-8") as f:
	json.dump({"width": psd.width, "height": psd.height, "layers": layers_info}, f)
"""

func _ready() -> void:
	var f := FileAccess.open("user://psd_unpacker.py", FileAccess.WRITE)
	if f:
		f.store_string(PY_SCRIPT)

func save_project(path: String, layer_mgr: LayerManager) -> void:
	var writer := ZIPPacker.new()
	if writer.open(path) != OK: return
	var meta := {"width": layer_mgr.canvas_size.x, "height": layer_mgr.canvas_size.y, "layers": []}
	for i in range(layer_mgr.layers.size()):
		var l := layer_mgr.layers[i]
		var fname := "layer_%d.png" % i
		meta["layers"].append({"name": l["name"], "file": fname})
		writer.start_file(fname)
		writer.write_file(l["image"].save_png_to_buffer())
		writer.close_file()
	writer.start_file("manifest.json")
	writer.write_file(JSON.stringify(meta).to_utf8_buffer())
	writer.close_file()
	writer.close()

func load_project(path: String, layer_mgr: LayerManager) -> Vector2i:
	var reader := ZIPReader.new()
	if reader.open(path) != OK: return layer_mgr.canvas_size
	var meta: Dictionary = JSON.parse_string(reader.read_file("manifest.json").get_string_from_utf8())
	_clear_layers(layer_mgr)
	layer_mgr.canvas_size = Vector2i(meta["width"], meta["height"])
	for item in meta["layers"]:
		var img := Image.new()
		img.load_png_from_buffer(reader.read_file(item["file"]))
		img.convert(Image.FORMAT_RGBA8)
		layer_mgr.add_layer(item["name"], img)
	reader.close()
	return layer_mgr.canvas_size

func open_image_or_psd(path: String, layer_mgr: LayerManager) -> Vector2i:
	if path.to_lower().ends_with(".chimera"):
		return load_project(path, layer_mgr)
	if path.to_lower().ends_with(".psd"):
		return _import_psd(path, layer_mgr)
	var img := Image.load_from_file(path)
	if img == null or img.is_empty(): return layer_mgr.canvas_size
	img.convert(Image.FORMAT_RGBA8)
	_clear_layers(layer_mgr)
	layer_mgr.canvas_size = img.get_size()
	layer_mgr.add_layer(path.get_file().get_basename(), img)
	return layer_mgr.canvas_size


func _import_psd(psd_path: String, layer_mgr: LayerManager) -> Vector2i:
	var script_path := ProjectSettings.globalize_path("user://psd_unpacker.py")
	var temp_dir := ProjectSettings.globalize_path("user://psd_temp")
	var out := []
	OS.execute("python3", [script_path, psd_path, temp_dir], out, true)
	var json_file := temp_dir.path_join("info.json")
	if not FileAccess.file_exists(json_file):
		push_error("Ошибка PSD: " + str(out))
		return layer_mgr.canvas_size
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(json_file))
	_clear_layers(layer_mgr)
	layer_mgr.canvas_size = Vector2i(info["width"], info["height"])
	for item in info["layers"]:
		var raw := Image.load_from_file(temp_dir.path_join(item["file"]))
		raw.convert(Image.FORMAT_RGBA8)
		var full := Image.create(layer_mgr.canvas_size.x, layer_mgr.canvas_size.y, false, Image.FORMAT_RGBA8)
		full.fill(Color(0, 0, 0, 0))
		full.blit_rect(raw, Rect2i(Vector2i.ZERO, raw.get_size()), Vector2i(item["left"], item["top"]))
		layer_mgr.add_layer(item["name"], full)
	return layer_mgr.canvas_size

func _clear_layers(layer_mgr: LayerManager) -> void:
	for l in layer_mgr.layers: l["node"].queue_free()
	layer_mgr.layers.clear()
	layer_mgr.active_index = -1
