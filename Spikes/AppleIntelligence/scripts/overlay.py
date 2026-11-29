#!/usr/bin/env python3
"""Draw OCR boxes and the recognised text beside the page. usage: overlay.py <page image> <ocr json> <out jpg> [crop y0 y1 (0-1)]"""
import json, sys
from PIL import Image, ImageDraw, ImageFont
Image.MAX_IMAGE_PIXELS = None
img = Image.open(sys.argv[1]).convert('RGB'); r = json.load(open(sys.argv[2]))
y0, y1 = (float(sys.argv[4]), float(sys.argv[5])) if len(sys.argv) > 5 else (0, 1)
W, H = img.size
img = img.crop((0, int(y0 * H), W, int(y1 * H))); h = img.height
scale = 1100 / max(W, h); img = img.resize((int(W * scale), int(h * scale)))
font = ImageFont.truetype('/System/Library/Fonts/ヒラギノ角ゴシック W3.ttc', 15)
canvas = Image.new('RGB', (img.width + 430, img.height), 'white'); canvas.paste(img, (0, 0)); d = ImageDraw.Draw(canvas)
n = 0; ty = 8
for l in r['lines']:
    b = l['box']
    if b[3] < y0 or b[1] > y1: continue
    n += 1
    x0, x1 = b[0] * img.width, b[2] * img.width
    ya, yb = (b[1] - y0) / (y1 - y0) * img.height, (b[3] - y0) / (y1 - y0) * img.height
    d.rectangle([x0, ya, x1, yb], outline=(220, 30, 60), width=2)
    d.text((x0 - 2, max(0, ya - 15)), str(n), fill=(220, 30, 60), font=font)
    if ty < img.height - 18:
        d.text((img.width + 10, ty), f"{n}. {l['text']}  ({l['conf']:.1f})"[:44], fill='black', font=font); ty += 19
canvas.save(sys.argv[3], quality=78)
print(sys.argv[3], canvas.size, n, 'lines')
