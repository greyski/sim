"""SIM mascot sizes from mascot.png (the transparent cutout of the running blob).

Usage: python3 make_mascot.py -> mascot-clear.png (1024 square, centered) and
banner.png (trimmed, 256 px on its long side, for in-app banners).
Then run ../make_icon.py for the app icon.
"""
from pathlib import Path
from PIL import Image

here = Path(__file__).parent
src = Image.open(here / "mascot.png").convert("RGBA")
src = src.crop(src.getbbox())

S = 1024
clear = Image.new("RGBA", (S, S), (0, 0, 0, 0))
fit = src.copy()
scale = (S - 96) / max(fit.size)
fit = fit.resize((round(fit.width * scale), round(fit.height * scale)), Image.LANCZOS)
clear.alpha_composite(fit, ((S - fit.width) // 2, (S - fit.height) // 2))
clear.save(here / "mascot-clear.png")

banner = src.copy()
scale = 256 / max(banner.size)
banner = banner.resize((round(banner.width * scale), round(banner.height * scale)), Image.LANCZOS)
banner.save(here / "banner.png")
print("mascot-clear.png", clear.size, "banner.png", banner.size)
