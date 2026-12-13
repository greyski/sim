"""SIM toolbar icons: the critter performing each action, drawn flat like
Blobmoji (pastel shapes, no outlines) to match assets/mascot/make_critter.py.
Usage: python make_icons.py -> <name>.png (256px) + sheet.png
"""
import math
from pathlib import Path
import cairosvg

BODY, BODY2, EYE = "#F4A48C", "#E2876F", "#2F2F2F"
WHITE = "#FFFFFF"
SKY, MINT, STEEL, STEEL2 = "#8DB8EA", "#7CCB9F", "#A9B3C2", "#8792A3"
CREAM, CREAM2, ROSE = "#FFE2A0", "#E3B65A", "#EE6F78"
WOOD, WOOD2 = "#E9CFA9", "#7B5B47"


def critter(x, y, s, lean=10, color=BODY, arm_angle=-20, legs=None, flip=False):
    """Critter whose body top-left sits near (x, y), scaled by s.
    Returns (svg, hand point in canvas coords)."""
    BW, BH, BR, LEG = 420, 280, 70, 62
    legs = legs or [(60, 25, 95), (155, 8, 95), (265, -8, 95), (360, -25, 95)]
    a = math.radians(arm_angle)
    sx, sy = BW - 20, 150
    hand = (sx + 105 * math.cos(a), sy + 105 * math.sin(a))

    def stroke(pts, w, c):
        d = "M " + " L ".join(f"{px:.1f},{py:.1f}" for px, py in pts)
        return f'<path d="{d}" stroke="{c}" stroke-width="{w}" stroke-linecap="round" fill="none"/>'

    def leg(hx, ang, ln):
        r = math.radians(ang)
        y0 = BH - 30
        return [(hx, y0), (hx - ln * math.sin(r), y0 + ln * math.cos(r))]

    parts = [stroke(leg(*l), LEG, color) for l in legs] + [stroke([(sx, sy), hand], LEG, color)]
    parts.append(f'<rect x="0" y="0" width="{BW}" height="{BH}" rx="{BR}" fill="{color}"/>')
    parts += [f'<ellipse cx="{ex}" cy="118" rx="22" ry="33" fill="{EYE}"/>' for ex in (232, 312)]
    cx, cy = BW / 2, BH / 2
    f = f" translate({BW},0) scale(-1,1)" if flip else ""
    g = f'<g transform="translate({x},{y}) scale({s}) rotate({lean} {cx} {cy}){f}">' + "".join(parts) + "</g>"
    hx, hy = (BW - hand[0], hand[1]) if flip else hand
    r = math.radians(lean)
    rx = cx + (hx - cx) * math.cos(r) - (hy - cy) * math.sin(r)
    ry = cy + (hx - cx) * math.sin(r) + (hy - cy) * math.cos(r)
    return g, (x + rx * s, y + ry * s)


def bubble(x, y, w, h):
    tail = f"M {x+w*0.16},{y+h-10} L {x+w*0.04},{y+h+h*0.42} L {x+w*0.42},{y+h-10} Z"
    dots = "".join(f'<circle cx="{x+w*(0.27+0.23*i)}" cy="{y+h/2}" r="{h*0.1}" fill="{WHITE}"/>' for i in range(3))
    return (f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{h*0.4}" fill="{SKY}"/>'
            f'<path d="{tail}" fill="{SKY}" stroke="{SKY}" stroke-width="16" stroke-linejoin="round"/>' + dots)


def plus_badge(cx, cy, r):
    return (f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{MINT}"/>'
            f'<rect x="{cx-r*0.55}" y="{cy-r*0.15}" width="{r*1.1}" height="{r*0.3}" rx="{r*0.15}" fill="{WHITE}"/>'
            f'<rect x="{cx-r*0.15}" y="{cy-r*0.55}" width="{r*0.3}" height="{r*1.1}" rx="{r*0.15}" fill="{WHITE}"/>')


def wrench(cx, cy, ang, ln):
    """Open-end wrench centered at (cx, cy) rotated ang degrees: a handle with an
    open ring at each end, the top one's gap facing up."""
    def ring(y, r, w, gap):
        a0, a1 = math.radians(-90 + gap / 2), math.radians(270 - gap / 2)
        x0, y0 = r * math.cos(a0), y + r * math.sin(a0)
        x1, y1 = r * math.cos(a1), y + r * math.sin(a1)
        return (f'<path d="M {x0:.1f},{y0:.1f} A {r},{r} 0 1 1 {x1:.1f},{y1:.1f}" fill="none" '
                f'stroke="{STEEL}" stroke-width="{w}" stroke-linecap="round"/>')
    return (f'<g transform="translate({cx},{cy}) rotate({ang})">'
            f'<rect x="-40" y="{-ln/2}" width="80" height="{ln}" rx="40" fill="{STEEL}"/>'
            + ring(-ln / 2 - 40, 62, 56, 70) + f'<circle cx="0" cy="{ln/2}" r="50" fill="{STEEL}"/></g>')


def paperclip(cx, cy, ang, h, w=120):
    d = (f"M {w*0.25},{h*0.75} L {w*0.25},{-h*0.25} A {w*0.25},{w*0.25} 0 0 1 {w*0.75},{-h*0.25} "
         f"L {w*0.75},{h*0.85} A {w*0.5},{w*0.5} 0 0 1 {-w*0.25},{h*0.85} L {-w*0.25},{-h*0.45} "
         f"A {w*0.5},{w*0.5} 0 0 1 {w*0.75},{-h*0.45}")
    return (f'<path transform="translate({cx},{cy}) rotate({ang})" d="{d}" fill="none" stroke="{STEEL}" '
            f'stroke-width="48" stroke-linecap="round" stroke-linejoin="round"/>')


def envelope(cx, cy, w, h, ang):
    t = f'translate({cx},{cy}) rotate({ang})'
    return (f'<g transform="{t}"><rect x="{-w/2}" y="{-h/2}" width="{w}" height="{h}" rx="22" fill="{CREAM}"/>'
            f'<path d="M {-w/2+24},{-h/2+24} L 0,{h*0.12} L {w/2-24},{-h/2+24}" fill="none" stroke="{CREAM2}" '
            f'stroke-width="22" stroke-linecap="round" stroke-linejoin="round"/></g>')


def stop_sign(cx, cy, r, post=260):
    pts = " ".join(f"{cx + r*math.cos(math.radians(22.5+45*i)):.1f},{cy + r*math.sin(math.radians(22.5+45*i)):.1f}"
                   for i in range(8))
    return (f'<path d="M {cx},{cy+r*0.8} L {cx},{cy+r+post}" stroke="{STEEL}" stroke-width="44" stroke-linecap="round"/>'
            f'<polygon points="{pts}" fill="{ROSE}" stroke="{ROSE}" stroke-width="30" stroke-linejoin="round"/>'
            f'<rect x="{cx-r*0.5}" y="{cy-r*0.13}" width="{r}" height="{r*0.26}" rx="{r*0.13}" fill="{WHITE}"/>')


def plug(cx, cy, ang, cord):
    t = f'translate({cx},{cy}) rotate({ang})'
    d = f"M {cx},{cy+130} C {cx},{cy+260} {cord[0]-120},{cord[1]-20} {cord[0]},{cord[1]}"
    return (f'<path d="{d}" fill="none" stroke="{STEEL}" stroke-width="40" stroke-linecap="round"/>'
            f'<g transform="{t}"><rect x="-66" y="-250" width="40" height="150" rx="20" fill="{STEEL2}"/>'
            f'<rect x="26" y="-250" width="40" height="150" rx="20" fill="{STEEL2}"/>'
            f'<rect x="-105" y="-120" width="210" height="250" rx="54" fill="{STEEL}"/></g>')


def speed_lines(x, y, n=3, ln=170, gap=78):
    return "".join(f'<path d="M {x+(i%2)*40},{y+i*gap} L {x+ln},{y+i*gap}" stroke="{STEEL}" stroke-width="34" '
                   f'stroke-linecap="round"/>' for i in range(n))


def door(x, y, w, h):
    panel = f'M {x+w},{y+6} L {x+w+w*0.55},{y+h*0.12} L {x+w+w*0.55},{y+h*0.92} L {x+w},{y+h} Z'
    return (f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="24" fill="{WOOD}"/>'
            f'<rect x="{x+34}" y="{y+34}" width="{w-68}" height="{h-34}" rx="10" fill="{WOOD2}"/>'
            f'<path d="{panel}" fill="{WOOD}" stroke="{WOOD}" stroke-width="16" stroke-linejoin="round"/>'
            f'<circle cx="{x+w+w*0.42}" cy="{y+h*0.55}" r="18" fill="{WOOD2}"/>')


def svg(body):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="1600" height="1600" viewBox="-300 -300 1600 1600">{body}</svg>'


icons = {}
# IM: critter talking, speech bubble up front.
c, _ = critter(70, 470, 1.25, lean=6, arm_angle=-35)
icons["im"] = svg(c + bubble(560, 110, 400, 240))
# Group: two critters, a smaller one behind, plus a "+" badge.
back, _ = critter(380, 300, 0.95, lean=4, color=BODY2, arm_angle=-30)
front, _ = critter(40, 520, 1.1, lean=8, arm_angle=-25)
icons["group"] = svg(back + front + plus_badge(840, 190, 120))
# Setup: critter raising a wrench.
c, hand = critter(60, 500, 1.2, lean=4, arm_angle=-60)
icons["setup"] = svg(wrench(hand[0] + 70, hand[1] - 190, 35, 330) + c)
# Attach: critter hugging a big paperclip.
c, hand = critter(40, 520, 1.15, lean=6, arm_angle=-50)
icons["attach"] = svg(paperclip(hand[0] + 120, hand[1] - 250, 25, 300) + c)
# Send: critter dashing with an envelope held out front, speed lines behind.
c, hand = critter(230, 500, 1.1, lean=14, arm_angle=-30)
icons["send"] = svg(speed_lines(20, 560) + c + envelope(hand[0] + 90, hand[1] - 120, 300, 200, -12))

# Stop: critter planted, holding up a stop sign.
c, hand = critter(40, 560, 1.15, lean=-4, arm_angle=-75,
                  legs=[(60, 6, 95), (155, -2, 95), (265, 2, 95), (360, -6, 95)])
icons["stop"] = svg(stop_sign(hand[0] + 40, hand[1] - 330, 190) + c)

# Connections: critter holding up a power plug, cord trailing behind.
c, hand = critter(60, 520, 1.15, lean=4, arm_angle=-60)
icons["connect"] = svg(plug(hand[0] + 50, hand[1] - 175, 15, (860, 840)) + c)

# Sign On: critter running into an open doorway.
c, _ = critter(170, 560, 1.0, lean=12, arm_angle=-20)
icons["signon"] = svg(door(640, 120, 330, 640) + speed_lines(-60, 640) + c)

here = Path(__file__).parent
from PIL import Image
import io
for name, s in icons.items():
    (here / f"{name}.svg").write_text(s)
    big = Image.open(io.BytesIO(cairosvg.svg2png(bytestring=s.encode()))).convert("RGBA")
    big = big.crop(big.getbbox())                      # trim to the art
    side = int(max(big.size) * 1.06)                   # square with a small margin
    sq = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    sq.paste(big, ((side - big.width) // 2, (side - big.height) // 2))
    sq.resize((256, 256), Image.LANCZOS).save(here / f"{name}.png")

# Contact sheet: each icon at toolbar size (28pt @2x) and large, on dark and light.
sheet = Image.new("RGB", (len(icons) * 280, 2 * 300), "#1C1C1C")
light = Image.new("RGB", (len(icons) * 280, 300), "#ECECEC")
sheet.paste(light, (0, 300))
for i, name in enumerate(icons):
    im = Image.open(here / f"{name}.png").convert("RGBA")
    for row in (0, 1):
        big = im.resize((200, 200), Image.LANCZOS); small = im.resize((56, 56), Image.LANCZOS)
        sheet.paste(big, (i * 280 + 10, row * 300 + 10), big)
        sheet.paste(small, (i * 280 + 215, row * 300 + 230), small)
sheet.save(here / "sheet.png")
print(here / "sheet.png")
