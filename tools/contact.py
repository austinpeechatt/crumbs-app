"""Contact sheet of screenshots: python3 contact.py <out.png> <img>... (row of up to 4, scaled)."""
import sys
from PIL import Image

out, files = sys.argv[1], sys.argv[2:]
H = 1100
imgs = []
for f in files:
    im = Image.open(f).convert("RGB")
    w = int(im.width * H / im.height)
    imgs.append(im.resize((w, H), Image.LANCZOS))
pad = 20
W = sum(i.width for i in imgs) + pad * (len(imgs) + 1)
sheet = Image.new("RGB", (W, H + 2 * pad), (200, 200, 200))
x = pad
for im in imgs:
    sheet.paste(im, (x, pad))
    x += im.width + pad
sheet.save(out)
print(out)
