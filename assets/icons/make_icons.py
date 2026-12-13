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


def laptop(x, y, w, h):
    """An open laptop: screen with a little chat on it, over a keyboard base."""
    sh = h * 0.72
    base = (f'M {x-w*0.08},{y+sh+8} L {x+w*1.08},{y+sh+8} L {x+w*1.0},{y+h} L {x},{y+h} Z')
    return (f'<rect x="{x}" y="{y}" width="{w}" height="{sh}" rx="26" fill="{STEEL2}"/>'
            f'<rect x="{x+24}" y="{y+24}" width="{w-48}" height="{sh-48}" rx="12" fill="{WHITE}"/>'
            f'<rect x="{x+w*0.14}" y="{y+sh*0.24}" width="{w*0.42}" height="{sh*0.16}" rx="{sh*0.08}" fill="{SKY}"/>'
            f'<rect x="{x+w*0.4}" y="{y+sh*0.5}" width="{w*0.46}" height="{sh*0.16}" rx="{sh*0.08}" fill="{BODY}"/>'
            f'<path d="{base}" fill="{STEEL}" stroke="{STEEL}" stroke-width="16" stroke-linejoin="round"/>')


def merge_badge(cx, cy, r):
    """Mint badge with two lines joining into one upward arrow."""
    w = r * 0.2
    j = cy + r * 0.24                                   # where the two lines meet
    d = (f"M {cx-r*0.38},{cy+r*0.6} L {cx},{j} L {cx+r*0.38},{cy+r*0.6} "
         f"M {cx},{j} L {cx},{cy-r*0.25}")
    head = f"M {cx-r*0.3},{cy-r*0.2} L {cx},{cy-r*0.62} L {cx+r*0.3},{cy-r*0.2} Z"
    return (f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{MINT}"/>'
            f'<path d="{d}" fill="none" stroke="{WHITE}" stroke-width="{w}" stroke-linecap="round" stroke-linejoin="round"/>'
            f'<path d="{head}" fill="{WHITE}" stroke="{WHITE}" stroke-width="{r*0.08}" stroke-linejoin="round"/>')


def id_card(cx, cy, w, h, ang):
    t = f'translate({cx},{cy}) rotate({ang})'
    return (f'<g transform="{t}"><rect x="{-w/2}" y="{-h/2}" width="{w}" height="{h}" rx="26" fill="{CREAM}"/>'
            f'<circle cx="{-w*0.22}" cy="{-h*0.06}" r="{h*0.2}" fill="{BODY}"/>'
            f'<rect x="{-w*0.36}" y="{h*0.2}" width="{w*0.28}" height="{h*0.14}" rx="{h*0.07}" fill="{BODY}"/>'
            f'<rect x="{w*0.04}" y="{-h*0.2}" width="{w*0.34}" height="{h*0.1}" rx="{h*0.05}" fill="{CREAM2}"/>'
            f'<rect x="{w*0.04}" y="{0}" width="{w*0.26}" height="{h*0.1}" rx="{h*0.05}" fill="{CREAM2}"/>'
            f'<rect x="{w*0.04}" y="{h*0.2}" width="{w*0.3}" height="{h*0.1}" rx="{h*0.05}" fill="{CREAM2}"/></g>')


def phone(cx, cy, w, h, ang):
    """A phone showing a little QR pattern."""
    t = f'translate({cx},{cy}) rotate({ang})'
    q = w * 0.17
    cells = [(0, 0), (2, 0), (0, 2), (1, 1), (2, 2)]
    qr = "".join(f'<rect x="{-q*1.5+i*q}" y="{-q*1.5+j*q}" width="{q*0.86}" height="{q*0.86}" rx="6" fill="{STEEL2}"/>'
                 for i, j in cells)
    return (f'<g transform="{t}"><rect x="{-w/2}" y="{-h/2}" width="{w}" height="{h}" rx="{w*0.2}" fill="{STEEL2}"/>'
            f'<rect x="{-w/2+18}" y="{-h/2+18}" width="{w-36}" height="{h-36}" rx="{w*0.14}" fill="{WHITE}"/>'
            + qr + '</g>')


def refresh_badge(cx, cy, r):
    """Mint badge with a clockwise circular arrow and a solid head."""
    rr, w = r * 0.5, r * 0.2
    a0, a1 = math.radians(-50), math.radians(200)    # arc runs clockwise from a0 to a1
    pt = lambda a, k=rr: (cx + k * math.cos(a), cy + k * math.sin(a))
    x0, y0 = pt(a0)
    x1, y1 = pt(a1)
    tx, ty = -math.sin(a1), math.cos(a1)               # direction of travel at the end
    hl, hw = r * 0.42, r * 0.34
    bx, by = x1 - tx * hl * 0.25, y1 - ty * hl * 0.25
    tip = (bx + tx * hl, by + ty * hl)
    o1, o2 = pt(a1, rr + hw), pt(a1, rr - hw)
    o1 = (o1[0] - tx * hl * 0.25, o1[1] - ty * hl * 0.25)
    o2 = (o2[0] - tx * hl * 0.25, o2[1] - ty * hl * 0.25)
    head = f"M {o1[0]:.1f},{o1[1]:.1f} L {tip[0]:.1f},{tip[1]:.1f} L {o2[0]:.1f},{o2[1]:.1f} Z"
    return (f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{MINT}"/>'
            f'<path d="M {x0:.1f},{y0:.1f} A {rr},{rr} 0 1 1 {x1:.1f},{y1:.1f}" fill="none" stroke="{WHITE}" '
            f'stroke-width="{w}" stroke-linecap="round"/>'
            f'<path d="{head}" fill="{WHITE}" stroke="{WHITE}" stroke-width="{r*0.07}" stroke-linejoin="round"/>')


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
# Send: critter holding an envelope up and out front.
c, hand = critter(40, 520, 1.15, lean=6, arm_angle=-50)
icons["send"] = svg(c + envelope(hand[0] + 90, hand[1] - 140, 300, 200, -14))

# Stop: critter planted, holding up a stop sign.
c, hand = critter(40, 560, 1.15, lean=-4, arm_angle=-75,
                  legs=[(60, 6, 95), (155, -2, 95), (265, 2, 95), (360, -6, 95)])
icons["stop"] = svg(stop_sign(hand[0] + 40, hand[1] - 330, 190) + c)

# Connections: critter holding up a power plug, cord trailing behind.
c, hand = critter(60, 520, 1.15, lean=4, arm_angle=-60)
icons["connect"] = svg(plug(hand[0] + 50, hand[1] - 175, 15, (860, 840)) + c)

# Sign On: critter heading into an open doorway.
c, _ = critter(60, 480, 1.2, lean=8, arm_angle=-20)
icons["signon"] = svg(door(600, 200, 250, 540) + c)

# Merge: two critters nose to nose, holding up a badge where two lines become one.
left, _ = critter(0, 560, 0.9, lean=8, arm_angle=-70)
right, _ = critter(400, 560, 0.9, lean=-8, color=BODY2, arm_angle=-70, flip=True)
icons["merge"] = svg(merge_badge(390, 330, 230) + left + right)

# Profile: critter holding up its ID card.
c, hand = critter(40, 540, 1.1, lean=4, arm_angle=-55)
icons["profile"] = svg(c + id_card(hand[0] + 110, hand[1] - 150, 360, 250, -10))

# Pair: critter holding up a phone with a code on it.
c, hand = critter(40, 540, 1.1, lean=4, arm_angle=-55)
icons["pair"] = svg(c + phone(hand[0] + 70, hand[1] - 190, 230, 400, 12))

# Computer: critter in front of a big open laptop, for the paired Mac.
c, _ = critter(20, 560, 1.05, lean=6, arm_angle=-40)
icons["computer"] = svg(laptop(330, 160, 600, 560) + c)

# Update: critter holding up a refresh badge.
c, hand = critter(40, 560, 1.15, lean=4, arm_angle=-55)
icons["update"] = svg(refresh_badge(hand[0] + 90, hand[1] - 200, 210) + c)

# Sign Off: critter heading out the doorway, the other way.
c, _ = critter(380, 480, 1.2, lean=-8, arm_angle=-20, flip=True)
icons["signoff"] = svg(door(-60, 200, 250, 540) + c)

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
