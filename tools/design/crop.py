import json, os, sys
from PIL import Image
src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
names = json.load(open(os.path.join(src, "refs.json")))
total = 0
for kind, cw, ch, cols in (("watch", 416, 496, 6), ("phone", 440, 956, 6)):
    sheet = Image.open(os.path.join(src, "preview", f"refs-{kind}.png")).convert("RGB")
    for i, n in enumerate(names[kind]):
        w, h = {"42": (374, 446), "46": (416, 496)}.get(n[-2:], (440, 956) if n.endswith("max") else (375, 812))
        x, y = (i % cols) * cw, (i // cols) * ch
        im = sheet.crop((x, y, x + w, y + h)).quantize(96, dither=Image.Dither.NONE)
        p = os.path.join(out, n + ".png"); im.save(p, optimize=True); total += os.path.getsize(p)
print(len(names["watch"]) + len(names["phone"]), "images,", total // 1024, "KB")
