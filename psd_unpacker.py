import sys, os, json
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
    layers_info.append({
        "name": layer.name,
        "file": fname,
        "left": layer.left,
        "top": layer.top
    })

with open(os.path.join(out_dir, "info.json"), "w", encoding="utf-8") as f:
    json.dump({"width": psd.width, "height": psd.height, "layers": layers_info}, f)
