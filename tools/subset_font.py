"""Cut Noto Sans TC (OFL) down to the characters the game shows. Needs fonttools.
usage: subset_font.py <NotoSansTC[wght].ttf>   (from google/fonts, ofl/notosanstc)
Run again after adding text; it fails when the font lacks a character."""
from pathlib import Path
import sys
from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

ROOT = Path(__file__).resolve().parents[1]
chars = {chr(c) for c in range(32, 127)} | set("，。、：；！？「」（）·　×°±→←↑↓")
for f in (ROOT / "scripts").rglob("*.gd"):
    if not f.name.startswith("test_"):
        for line in f.read_text(encoding="utf8").splitlines():
            if not line.lstrip().startswith("#"):
                chars |= {c for c in line if ord(c) > 126}
font = instancer.instantiateVariableFont(TTFont(sys.argv[1]), {"wght": 450})
missing = sorted(c for c in chars if ord(c) not in font.getBestCmap())
print(len(chars), "characters; missing:", missing)
# The line height of the Windows font the menus were laid out with, not the taller Noto one.
units = font["head"].unitsPerEm
font["hhea"].ascent = font["OS/2"].sTypoAscender = font["OS/2"].usWinAscent = round(units * 1.02)
font["hhea"].descent = font["OS/2"].sTypoDescender = -round(units * 0.26)
font["OS/2"].usWinDescent = round(units * 0.26)
font["hhea"].lineGap = font["OS/2"].sTypoLineGap = 0
s = subset.Subsetter(subset.Options(layout_features=["*"]))
s.populate(unicodes=[ord(c) for c in chars])
s.subset(font)
out = ROOT / "art/font/NotoSansTC-game.ttf"
font.save(out)
print(out.stat().st_size, "bytes")
