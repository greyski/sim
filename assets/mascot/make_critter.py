"""SIM mascot base, take 2: blocky-creature anatomy (one wide block with two
square eyes, 4 short straight legs in a row underneath, 1 arm nub reaching
forward), posed mid-run with a forward lean. Brand orange, thick black outline.
Usage: python make_critter.py -> critter.svg + critter.png
"""
from pathlib import Path
import cairosvg

ORANGE, BLACK = "#D97757", "#111111"
OUT = 26                                     # outline width
LEG = 58                                     # leg thickness

# Block body (head and body in one).
BX, BY, BW, BH, BR = 300, 330, 420, 260, 46
# Legs: (hip x, angle in degrees from straight down; + = kicked back, - = forward), length.
# Front pair reaches forward, back pair pushes back: a galloping stride.
legs = [(345, 45, 105), (440, 20, 100), (560, -20, 100), (655, -45, 105)]
# One arm nub from the front edge, angled forward and up.
arm = [(BX + BW - 10, BY + 140), (BX + BW + 75, BY + 110)]
eyes = [(BX + 250, BY + 80, 34, 56), (BX + 330, BY + 80, 34, 56)]
LEAN = 10                                    # whole figure tilts forward (degrees)

import math
def leg_line(x, ang, length):
    y0 = BY + BH - 20
    a = math.radians(ang)
    return [(x, y0), (x - length * math.sin(a), y0 + length * math.cos(a))]

def stroke(pts, width, color):
    d = "M " + " L ".join(f"{x:.1f},{y:.1f}" for x, y in pts)
    return f'<path d="{d}" stroke="{color}" stroke-width="{width}" stroke-linecap="round" fill="none"/>'

def body(color, grow=0):
    return (f'<rect x="{BX-grow}" y="{BY-grow}" width="{BW+2*grow}" height="{BH+2*grow}" '
            f'rx="{BR+grow}" fill="{color}"/>')

limbs = [leg_line(*l) for l in legs] + [arm]
under = [stroke(l, LEG + 2 * OUT, BLACK) for l in limbs] + [body(BLACK, OUT)]
over = [stroke(l, LEG, ORANGE) for l in limbs] + [body(ORANGE)]
eye = [f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="{BLACK}"/>' for x, y, w, h in eyes]
cx, cy = BX + BW / 2, BY + BH / 2 + 60
svg = ('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">'
       '<rect width="1024" height="1024" fill="white"/>'
       f'<g transform="translate(-10,40) rotate({LEAN} {cx} {cy})">' + "".join(under + over + eye) + "</g></svg>")
here = Path(__file__).parent
(here / "critter.svg").write_text(svg)
cairosvg.svg2png(bytestring=svg.encode(), write_to=str(here / "critter.png"))
# Transparent version for the app (banner logo + icon).
clear = svg.replace('<rect width="1024" height="1024" fill="white"/>', "")
cairosvg.svg2png(bytestring=clear.encode(), write_to=str(here / "critter-clear.png"))
print(here / "critter.png")
