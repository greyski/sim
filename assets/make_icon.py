"""SIM's app icon: the critter mascot on a soft cream squircle.

Usage: python3 assets/make_icon.py  (needs assets/mascot/critter-clear.png;
regenerate that with assets/mascot/make_critter.py) -> assets/icon-1024.png
"""
from pathlib import Path
from PIL import Image, ImageDraw

S = 1024
here = Path(__file__).parent
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
margin, radius = 100, 185
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle([margin, margin, S - margin, S - margin], radius, fill=255)
grad = Image.new("RGBA", (S, S))
gd = ImageDraw.Draw(grad)
top, bottom = (0xFF, 0xF6, 0xEE), (0xFB, 0xE2, 0xD3)   # soft cream to peach
for y in range(S):
    t = y / S
    gd.line([(0, y), (S, y)], fill=tuple(int(a + (b - a) * t) for a, b in zip(top, bottom)) + (255,))
img.paste(grad, (0, 0), mask)

critter = Image.open(here / "mascot" / "critter-clear.png").convert("RGBA")
critter = critter.crop(critter.getbbox())
box = S - 2 * margin - 150
critter.thumbnail((box, box), Image.LANCZOS)
img.alpha_composite(critter, ((S - critter.width) // 2, (S - critter.height) // 2))
out = here / "icon-1024.png"
img.save(out)
print(out)
