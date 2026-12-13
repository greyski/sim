"""SIM mascot, blob style: the same critter (wide rounded-rectangle body, four stubby legs, one arm
waving) drawn like Blobmoji: flat pastel shapes, no outline, two oval eyes.
Usage: python make_critter.py -> critter.svg, critter.png, critter-clear.png, banner.png
"""
from pathlib import Path

import cairosvg
from PIL import Image

BODY, EYE = "#F4A48C", "#2F2F2F"

# Body: a rounded rectangle centered at (cx, cy).
cx, cy, rx, ry = 512, 470, 250, 175


def blob(cx, cy, rx, ry, fill, extra=""):
    """A rounded, slightly squarish blob (superellipse-like) via four cubic curves."""
    k = 0.72  # higher = boxier
    return (f'<path d="M {cx},{cy-ry} '
            f'C {cx+rx*k},{cy-ry} {cx+rx},{cy-ry*k} {cx+rx},{cy} '
            f'C {cx+rx},{cy+ry*k} {cx+rx*k},{cy+ry} {cx},{cy+ry} '
            f'C {cx-rx*k},{cy+ry} {cx-rx},{cy+ry*k} {cx-rx},{cy} '
            f'C {cx-rx},{cy-ry*k} {cx-rx*k},{cy-ry} {cx},{cy-ry} Z" fill="{fill}" {extra}/>')


def nub(x, y, w, h, angle, fill):
    """A stubby rounded limb hanging from (x, y), tilted by `angle` degrees."""
    return (f'<rect x="{x - w/2}" y="{y}" width="{w}" height="{h}" rx="{w/2}" fill="{fill}" '
            f'transform="rotate({angle} {x} {y})"/>')


parts = []
# Legs and an arm reaching forward, the same color as the body: flat, no depth.
for x, ang in [(330, 22), (440, 8), (585, -8), (695, -22)]:
    parts.append(nub(x, cy + 90, 74, 150, ang, BODY))
parts.append(nub(cx + rx - 35, cy + 10, 70, 150, -105, BODY))
parts.append(f'<rect x="{cx-rx}" y="{cy-ry}" width="{2*rx}" height="{2*ry}" rx="80" fill="{BODY}"/>')
# Two plain oval eyes, looking slightly right.
for ex in (cx + 15, cx + 115):
    parts.append(f'<ellipse cx="{ex}" cy="{cy-25}" rx="26" ry="40" fill="{EYE}"/>')

svg = ('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">'
       '<rect width="1024" height="1024" fill="white"/>' + "".join(parts) + "</svg>")
here = Path(__file__).parent
(here / "critter.svg").write_text(svg)
cairosvg.svg2png(bytestring=svg.encode(), write_to=str(here / "critter.png"))
clear = svg.replace('<rect width="1024" height="1024" fill="white"/>', "")
cairosvg.svg2png(bytestring=clear.encode(), write_to=str(here / "critter-clear.png"))
# Banner: trimmed to its bounds, 256 px wide.
im = Image.open(here / "critter-clear.png").convert("RGBA")
im = im.crop(im.getbbox())
im.thumbnail((256, 256), Image.LANCZOS)
im.save(here / "banner.png")
print(here / "critter.png")
