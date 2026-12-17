class_name ProjectIO
extends Node

const PY_SCRIPT := """import sys, os, json, shutil
from psd_tools import PSDImage

psd_path, out_dir = sys.argv[1], sys.argv[2]
if os.path.exists(out_dir):
	shutil.rmtree(out_dir)
os.makedirs(out_dir, exist_ok=True)
psd = PSDImage.open(psd_path)
layers_info = []
blend_map = {"multiply": 1, "linear_dodge": 2, "add": 2, "screen": 2, "subtract": 3}

for i, layer in enumerate(psd.descendants()):
	if layer.is_group():
		continue
	img = layer.composite()
	if img is None:
		continue
	img = img.convert("RGBA")
	fname = f"layer_{i}.png"
	img.save(os.path.join(out_dir, fname))
	b_str = str(layer.blend_mode).lower().split(".")[-1]
	layers_info.append({
		"name": layer.name, "file": fname, "left": layer.left, "top": layer.top,
		"visible": bool(layer.visible), "opacity": float(layer.opacity) / 255.0,
		"blend": blend_map.get(b_str, 0)
	})

with open(os.path.join(out_dir, "info.json"), "w", encoding="utf-8") as f:
	json.dump({"width": psd.width, "height": psd.height, "layers": layers_info}, f)
"""

const PY_PACKER := """import sys, os, json
from PIL import Image
from psd_tools import PSDImage
from psd_tools.api.layers import PixelLayer
from psd_tools.constants import BlendMode

in_dir, out_psd = sys.argv[1], sys.argv[2]
with open(os.path.join(in_dir, "manifest.json"), "r", encoding="utf-8") as f:
	meta = json.load(f)

psd = PSDImage.new(mode="RGBA", size=(meta["width"], meta["height"]), depth=8)
rev_blend = {0: BlendMode.NORMAL, 1: BlendMode.MULTIPLY, 2: BlendMode.LINEAR_DODGE, 3: BlendMode.SUBTRACT}

for item in meta["layers"]:
	img = Image.open(os.path.join(in_dir, item["file"])).convert("RGBA")
	layer = PixelLayer.frompil(img, psd, name=item["name"], top=0, left=0)
	layer.visible = item.get("visible", True)
	layer.opacity = int(round(item.get("opacity", 1.0) * 255))
	layer.blend_mode = rev_blend.get(item.get("blend", 0), BlendMode.NORMAL)
	psd.append(layer)

psd.save(out_psd)
"""

func _ready() -> void:
	var f := FileAccess.open("user://psd_unpacker.py", FileAccess.WRITE)
	if f:
		f.store_string(PY_SCRIPT)
	var f2 := FileAccess.open("user://psd_packer.py", FileAccess.WRITE)
	if f2: f2.store_string(PY_PACKER)

func save_psd(path: String, layer_mgr: LayerManager) -> void:
	var temp_dir := ProjectSettings.globalize_path("user://psd_export_temp")
	DirAccess.make_dir_recursive_absolute(temp_dir)
	var meta := {"width": layer_mgr.canvas_size.x, "height": layer_mgr.canvas_size.y, "layers": []}
	for i in range(layer_mgr.layers.size()):
		var l := layer_mgr.layers[i]
		var fname := "layer_%d.png" % i
		l["image"].save_png(temp_dir.path_join(fname))
		meta["layers"].append({"name": l["name"], "file": fname, "visible": l.get("visible", true), "opacity": l.get("opacity", 1.0), "blend": l.get("blend", 0)})
	var mf := FileAccess.open(temp_dir.path_join("manifest.json"), FileAccess.WRITE)
	mf.store_string(JSON.stringify(meta)); mf.close()
	var script_path := ProjectSettings.globalize_path("user://psd_packer.py")
	var out := []
	OS.execute("python3", [script_path, temp_dir, ProjectSettings.globalize_path(path)], out, true)
	if not out.is_empty() and str(out[0]).strip_edges() != "": print("PSD Export:", out)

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
		layer_mgr.set_active_opacity(item.get("opacity", 1.0))
		layer_mgr.set_active_blend_mode(int(item.get("blend", 0)))
		if not item.get("visible", true):
			layer_mgr.toggle_active_visibility()
	return layer_mgr.canvas_size

func _clear_layers(layer_mgr: LayerManager) -> void:
	for l in layer_mgr.layers: l["node"].queue_free()
	layer_mgr.layers.clear()
	layer_mgr.active_index = -1
