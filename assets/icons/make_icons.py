"""SIM toolbar icons: the critter performing each action.
Full color (orange critter, white props, black outline) so they read on
light and dark windows. Usage: python make_icons.py -> <name>.png (256px) + sheet.png
"""
import math
from pathlib import Path
import cairosvg

ORANGE, ORANGE2, BLACK, WHITE = "#D97757", "#B95232", "#111111", "#F4F1EC"
OUT = 26          # outline width in critter units

def critter(x, y, s, lean=10, color=ORANGE, arm_angle=-20, legs=None, flip=False):
    """Critter whose body top-left sits near (x, y), scaled by s (1 = mascot size).
    Returns (svg, hand point in canvas coords)."""
    BX, BY, BW, BH, BR, LEG = 0, 0, 420, 260, 46, 58
    legs = legs or [(45, 45, 105), (140, 20, 100), (260, -20, 100), (355, -45, 105)]
    a = math.radians(arm_angle)
    sx, sy = BX + BW - 10, BY + 140
    hand = (sx + 95 * math.cos(a), sy + 95 * math.sin(a))
    def stroke(pts, w, c):
        d = "M " + " L ".join(f"{px:.1f},{py:.1f}" for px, py in pts)
        return f'<path d="{d}" stroke="{c}" stroke-width="{w}" stroke-linecap="round" fill="none"/>'
    def leg(hx, ang, ln):
        r = math.radians(ang); y0 = BY + BH - 20
        return [(hx, y0), (hx - ln * math.sin(r), y0 + ln * math.cos(r))]
    limbs = [leg(*l) for l in legs] + [[(sx, sy), hand]]
    body = lambda c, g=0: f'<rect x="{BX-g}" y="{BY-g}" width="{BW+2*g}" height="{BH+2*g}" rx="{BR+g}" fill="{c}"/>'
    parts = [stroke(l, LEG + 2 * OUT, BLACK) for l in limbs] + [body(BLACK, OUT)]
    parts += [stroke(l, LEG, color) for l in limbs] + [body(color)]
    parts += [f'<rect x="{ex}" y="80" width="34" height="56" fill="{BLACK}"/>' for ex in (250, 330)]
    cx, cy = BW / 2, BH / 2
    f = f" translate({BW},0) scale(-1,1)" if flip else ""
    g = f'<g transform="translate({x},{y}) scale({s}) rotate({lean} {cx} {cy}){f}">' + "".join(parts) + "</g>"
    # hand in canvas coords (approx: apply rotate+scale+translate)
    hx, hy = (BW - hand[0], hand[1]) if flip else hand
    r = math.radians(lean)
    rx = cx + (hx - cx) * math.cos(r) - (hy - cy) * math.sin(r)
    ry = cy + (hx - cx) * math.sin(r) + (hy - cy) * math.cos(r)
    return g, (x + rx * s, y + ry * s)

def outlined(shape_svg_fill, shape_svg_black):
    return shape_svg_black + shape_svg_fill

def bubble(x, y, w, h):
    tail = f"M {x+w*0.18},{y+h-4} L {x+w*0.05},{y+h+h*0.45} L {x+w*0.42},{y+h-4} Z"
    blk = (f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{h*0.32}" fill="{BLACK}" stroke="{BLACK}" stroke-width="44"/>'
           f'<path d="{tail}" fill="{BLACK}" stroke="{BLACK}" stroke-width="44" stroke-linejoin="round"/>')
    wht = (f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{h*0.32}" fill="{WHITE}"/>'
           f'<path d="{tail}" fill="{WHITE}"/>')
    dots = "".join(f'<circle cx="{x+w*(0.27+0.23*i)}" cy="{y+h/2}" r="{h*0.11}" fill="{BLACK}"/>' for i in range(3))
    return blk + wht + dots

def plus_badge(cx, cy, r):
    return (f'<circle cx="{cx}" cy="{cy}" r="{r+18}" fill="{BLACK}"/><circle cx="{cx}" cy="{cy}" r="{r}" fill="{WHITE}"/>'
            f'<rect x="{cx-r*0.6}" y="{cy-r*0.17}" width="{r*1.2}" height="{r*0.34}" rx="8" fill="{BLACK}"/>'
            f'<rect x="{cx-r*0.17}" y="{cy-r*0.6}" width="{r*0.34}" height="{r*1.2}" rx="8" fill="{BLACK}"/>')

def wrench(cx, cy, ang, ln):
    """Open-end wrench centered at (cx, cy) rotated ang degrees."""
    head = (f'<circle cx="0" cy="{-ln/2}" r="88" />'
            f'<rect x="-40" y="{-ln/2}" width="80" height="{ln}" rx="40"/>'
            f'<circle cx="0" cy="{ln/2}" r="48"/>')
    jaw = f'<rect x="-26" y="{-ln/2-95}" width="52" height="90" fill="{WHITE}"/>'
    jawb = f'<rect x="-26" y="{-ln/2-95}" width="52" height="90" fill="none"/>'
    t = f'translate({cx},{cy}) rotate({ang})'
    return (f'<g transform="{t}" fill="{BLACK}" stroke="{BLACK}" stroke-width="44">{head}</g>'
            f'<g transform="{t}" fill="{WHITE}">{head}</g>'
            f'<g transform="{t}"><rect x="-24" y="{-ln/2-100}" width="48" height="85" fill="{BLACK}" opacity="0"/></g>'
            f'<g transform="{t}"><path d="M -26,{-ln/2-80} L -26,{-ln/2-20} L 26,{-ln/2-20} L 26,{-ln/2-80}" fill="none" stroke="{BLACK}" stroke-width="22"/></g>')

def paperclip(cx, cy, ang, h, w=120):
    """Classic paperclip as nested rounded loops."""
    d = (f"M {w*0.25},{h*0.75} L {w*0.25},{-h*0.25} A {w*0.25},{w*0.25} 0 0 1 {w*0.75},{-h*0.25} "
         f"L {w*0.75},{h*0.85} A {w*0.5},{w*0.5} 0 0 1 {-w*0.25},{h*0.85} L {-w*0.25},{-h*0.45} "
         f"A {w*0.5},{w*0.5} 0 0 1 {w*0.75},{-h*0.45}")
    t = f'translate({cx},{cy}) rotate({ang})'
    return (f'<path transform="{t}" d="{d}" fill="none" stroke="{BLACK}" stroke-width="80" stroke-linecap="round" stroke-linejoin="round"/>'
            f'<path transform="{t}" d="{d}" fill="none" stroke="{WHITE}" stroke-width="36" stroke-linecap="round" stroke-linejoin="round"/>')

def envelope(cx, cy, w, h, ang):
    t = f'translate({cx},{cy}) rotate({ang})'
    rect = f'<rect x="{-w/2}" y="{-h/2}" width="{w}" height="{h}" rx="14"/>'
    flap = f'<path d="M {-w/2+10},{-h/2+10} L 0,{h*0.1} L {w/2-10},{-h/2+10}" fill="none" stroke="{BLACK}" stroke-width="22" stroke-linejoin="round"/>'
    return (f'<g transform="{t}" fill="{BLACK}" stroke="{BLACK}" stroke-width="44">{rect}</g>'
            f'<g transform="{t}" fill="{WHITE}">{rect}</g><g transform="{t}">{flap}</g>')

def stop_sign(cx, cy, r, post=260):
    """Red octagon with a white rim on a post, held up."""
    pts = " ".join(f"{cx + r*math.cos(math.radians(22.5+45*i)):.1f},{cy + r*math.sin(math.radians(22.5+45*i)):.1f}" for i in range(8))
    inner = " ".join(f"{cx + r*0.80*math.cos(math.radians(22.5+45*i)):.1f},{cy + r*0.80*math.sin(math.radians(22.5+45*i)):.1f}" for i in range(8))
    bar = f'<rect x="{cx-r*0.5}" y="{cy-r*0.13}" width="{r}" height="{r*0.26}" rx="10" fill="{WHITE}"/>'
    return (f'<path d="M {cx},{cy+r*0.8} L {cx},{cy+r+post}" stroke="{BLACK}" stroke-width="80" stroke-linecap="round"/>'
            f'<path d="M {cx},{cy+r*0.8} L {cx},{cy+r+post}" stroke="#BFBFBF" stroke-width="36" stroke-linecap="round"/>'
            f'<polygon points="{pts}" fill="{BLACK}" stroke="{BLACK}" stroke-width="44" stroke-linejoin="round"/>'
            f'<polygon points="{pts}" fill="{WHITE}"/>'
            f'<polygon points="{inner}" fill="#D7263D"/>' + bar)

def plug(cx, cy, ang, cord):
    """A power plug held prongs-up, its cord trailing off to the given end point."""
    body = '<rect x="-105" y="-120" width="210" height="250" rx="44"/>'
    prongs = '<rect x="-66" y="-250" width="38" height="150" rx="12"/><rect x="28" y="-250" width="38" height="150" rx="12"/>'
    t = f'translate({cx},{cy}) rotate({ang})'
    d = f"M {cx},{cy+130} C {cx},{cy+260} {cord[0]-120},{cord[1]-20} {cord[0]},{cord[1]}"
    return (f'<path d="{d}" fill="none" stroke="{BLACK}" stroke-width="70" stroke-linecap="round"/>'
            f'<path d="{d}" fill="none" stroke="{WHITE}" stroke-width="28" stroke-linecap="round"/>'
            f'<g transform="{t}" fill="{BLACK}" stroke="{BLACK}" stroke-width="44" stroke-linejoin="round">{body}{prongs}</g>'
            f'<g transform="{t}" fill="#BFBFBF">{prongs}</g><g transform="{t}" fill="{WHITE}">{body}</g>')

def speed_lines(x, y, n=3, ln=170, gap=78):
    seg = lambda i, c, w: f'<path d="M {x+(i%2)*40},{y+i*gap} L {x+ln},{y+i*gap}" stroke="{c}" stroke-width="{w}" stroke-linecap="round"/>'
    return "".join(seg(i, BLACK, 62) for i in range(n)) + "".join(seg(i, WHITE, 26) for i in range(n))

def door(x, y, w, h):
    """An open doorway: white frame, dark opening, door panel swung out."""
    frame = f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="16"/>'
    panel = f'M {x+w},{y+6} L {x+w+w*0.55},{y+h*0.12} L {x+w+w*0.55},{y+h*0.92} L {x+w},{y+h} Z'
    return (f'<g fill="{BLACK}" stroke="{BLACK}" stroke-width="44" stroke-linejoin="round">{frame}<path d="{panel}"/></g>'
            f'<g fill="{WHITE}">{frame}<path d="{panel}"/></g>'
            f'<rect x="{x+34}" y="{y+34}" width="{w-68}" height="{h-34}" fill="#3A2A22"/>'
            f'<circle cx="{x+w+w*0.42}" cy="{y+h*0.55}" r="20" fill="{BLACK}"/>')

def svg(body):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="1600" height="1600" viewBox="-300 -300 1600 1600">{body}</svg>'

icons = {}
# IM: critter talking, speech bubble up front.
c, _ = critter(70, 470, 1.25, lean=6, arm_angle=-35)
icons["im"] = svg(c + bubble(560, 110, 400, 240))
# Group: two critters, a smaller one behind, plus a "+" badge.
back, _ = critter(380, 300, 0.95, lean=4, color=ORANGE2, arm_angle=-30)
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
                  legs=[(45, 8, 105), (140, -4, 100), (260, 4, 100), (355, -8, 105)])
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
