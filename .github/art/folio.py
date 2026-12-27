"""Original 32-bit WoW textures for the settings window and diary. Run from repo root."""
from io import BytesIO
from pathlib import Path
import cairosvg
from PIL import Image

defs = """
<defs>
<linearGradient id="gold" x2=".28" y2="1">
 <stop stop-color="#fffaca"/><stop offset=".27" stop-color="#ffce65"/>
 <stop offset=".45" stop-color="#a44d11"/><stop offset=".60" stop-color="#ffe081"/>
 <stop offset=".82" stop-color="#be7527"/><stop offset="1" stop-color="#63290f"/>
</linearGradient>
<linearGradient id="sun" x2=".3" y2="1">
 <stop stop-color="#fffde1"/><stop offset=".45" stop-color="#ffdf79"/><stop offset="1" stop-color="#d37418"/>
</linearGradient>
<radialGradient id="ruby" cx=".35" cy=".18" r=".82">
 <stop stop-color="#ffb360"/><stop offset=".38" stop-color="#db3218"/>
 <stop offset=".8" stop-color="#82110b"/><stop offset="1" stop-color="#420607"/>
</radialGradient>
<linearGradient id="brass">
 <stop stop-color="#421804"/><stop offset=".13" stop-color="#b06729"/>
 <stop offset=".38" stop-color="#ffef9d"/><stop offset=".56" stop-color="#cb802b"/>
 <stop offset=".88" stop-color="#723209"/><stop offset="1" stop-color="#331807"/>
</linearGradient>
<linearGradient id="wine" x2="0" y2="1">
 <stop stop-color="#a23c1c"/><stop offset=".25" stop-color="#79150f"/>
 <stop offset=".85" stop-color="#410b09"/><stop offset="1" stop-color="#661f0c"/>
</linearGradient>
<linearGradient id="oak" x2="0" y2="1">
 <stop stop-color="#60381a"/><stop offset=".15" stop-color="#4a2d18"/>
 <stop offset=".85" stop-color="#21130d"/><stop offset="1" stop-color="#30190a"/>
</linearGradient>
<linearGradient id="jade" x2=".65" y2=".88">
 <stop stop-color="#b3ffea"/><stop offset=".38" stop-color="#4dcaba"/><stop offset="1" stop-color="#13516b"/>
</linearGradient>
</defs>"""


def render(w, h, svg, scale=1):
    source = f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}">{defs}{svg}</svg>'
    return cairosvg.svg2png(bytestring=source.encode(), scale=scale)


def texture(name, w, h, body):
    pixels = Image.open(BytesIO(render(w, h, body, 3))).convert("RGBA")
    pixels.resize((w, h), Image.Resampling.LANCZOS).save(Path("Media/Astral") / ("folio_" + name + ".tga"))


def path(d, fill="sun", edge="#281207", weight=2):
    colour = fill if fill.startswith("#") or fill == "none" else f"url(#{fill})"
    return f'<path d="{d}" fill="{colour}" stroke="{edge}" stroke-width="{weight}" stroke-linejoin="round" stroke-linecap="round"/>'


def line(d, colour="#5e2a0a", weight=3):
    return path(d, "none", colour, weight)


def disc(x, y, radius, fill):
    return f'<circle cx="{x}" cy="{y}" r="{radius}" fill="url(#{fill})" stroke="#351706" stroke-width="2"/>'


gem = path("M32 6L53 24 32 57 11 24Z", "gold") + path("M32 13L46 25 32 47 18 25Z", "ruby") + path("M20 24L32 14 29 24Z", "#ffedb3", "none")
book = (path("M5 8L47 4 57 14V54L15 60 5 53Z", "wine") +
        path("M6 48L48 43 57 52 15 57Z") + path("M6 8L48 4V43L6 48Z", "ruby") +
        line("M14 9V45M7 16L15 15M7 39L15 38", "#ffd66c", 4) +
        path("M31 11L36 20 45 23 36 28 31 37 26 28 17 24 26 20Z"))
quill = (path("M6 59L18 37Q18 7 59 4L54 21 41 25 49 27 35 38 23 40Z", "sun") +
         line("M8 57Q31 26 47 16", "#813c0c", 3))
icons = {
    "general": path("M26 3H38L40 12 49 9 56 17 51 24 61 28V39L51 41 55 49 46 56 39 51 36 61H25L23 52 14 55 7 46 13 40 3 36V25L12 23 8 15 16 8 24 13Z", "gold") + disc(32,32,14,"oak") + disc(32,32,9,"ruby"),
    "appearance": path("M7 21L19 6H45L58 21 32 57Z", "jade") + path("M7 21L23 21 32 57Z","#26859a") + line("M8 21H56M18 7L24 21 32 7 42 21 46 7M24 21L32 55 42 21","#eeffec",3),
    "voice": path("M6 40Q29 36 41 6L56 40Q35 33 12 52Z","sun") + path("M38 10Q43 -6 55 18Q66 39 54 42Z","gold") + path("M46 15L55 34Q57 24 46 15Z","wine") + line("M20 48Q26 65 40 44","#eca841",6),
    "tracker": path("M7 6H48L55 16 48 53 15 59 7 46 14 15Z") + path("M8 46H46L52 57H15Z","gold") + line("M21 19H42M20 29H37","#69310e",4) + disc(44,40,12,"ruby") + line("M43 32V40M43 46V47","#fff699",4),
    "guide": disc(32,32,27,"gold") + disc(32,32,21,"oak") + path("M51 7L40 38 11 56 24 25Z","ruby") + path("M51 7L32 32 24 25Z") + path("M11 56L24 25 32 32Z","#d2e8ee") + disc(32,32,5,"sun"),
    "routes": path("M5 13L22 5 42 14 58 6V51L42 59 22 51 5 58Z") + line("M22 6V50M42 14V58","#9c571e",3) + line("M11 43L20 27 35 37 52 21","#aa2117",5) + disc(50,22,6,"ruby"),
    "auto": path("M35 3L8 37H28L20 61 57 23H36L48 3Z") + path("M36 8L17 32 32 28Z","#fffdeb","none"),
    "map": disc(32,32,28,"gold") + disc(32,32,23,"jade") + path("M14 19L23 11 37 14 30 24 36 32 24 36 21 27 13 27ZM30 39L44 33 49 39 34 52Z","sun","#75611a",1),
    "journal": book,
    "stats": path("M6 53V34H19V53H25V21H38V53H44V7H57V59H6Z","sun") + line("M7 24L23 9 23 17 35 6","#a3edb4",4),
    "advanced": path("M41 3L35 17 45 25 59 14Q63 34 41 37L18 59 5 50 29 25Q23 10 41 3Z","gold") + disc(16,49,5,"oak"),
    "story": quill,
    "days": disc(32,32,27,"gold") + disc(32,32,21,"oak") + line("M32 15V33L45 40","#ffe788",5) + disc(32,32,5,"ruby"),
    "people": disc(44,18,11,"jade") + path("M29 47Q31 25 45 31Q59 30 61 47Z","jade") + disc(23,21,14,"sun") + path("M3 56Q5 34 24 35Q43 34 45 56Z"),
    "seen": path("M2 32Q32 -8 62 32Q32 72 2 32Z") + disc(32,32,14,"jade") + disc(32,32,7,"oak") + disc(27,27,3,"sun"),
    "lens": line("M38 38L56 56","#301607",13) + line("M38 38L56 56","#f7bc5f",8) + disc(25,25,21,"gold") + disc(25,25,15,"jade") + line("M15 22L21 16","#fefff1",4),
    "gem": gem,
    "turn": path("M11 3L55 32 11 61 20 32Z","gold","#251307",4) + path("M18 12L47 32H27Z","sun","none"),
}
for name, art in icons.items():
    texture(name, 64, 64, art)

# The centre stretches with the window. Keep all metalwork inside the end caps.
def band(fill):
    return (path("M2 8L8 2H248L254 8V56L248 62H8L2 56Z","gold","#1c0c05",4) +
            path("M6 10L11 7H245L250 10V54L245 57H11L6 54Z",fill) +
            line("M10 11H246","#ffdd8e",1) + line("M11 53H245","#2f0f02",2) +
            disc(12,32,5,"sun") + disc(244,32,5,"sun"))


texture("tab", 256, 64, band("wine"))
texture("oak", 256, 64, band("oak"))
spine = path("M1 0H31V256H1Z","brass") + path("M7 0H25V256H7Z","wine")
for y in range(12,256,23):
    spine += line(f"M10 {y}l11 -5","#290c04",6) + line(f"M11 {y-2}l9 -4","#eead53",2)
texture("spine",32,256,spine)
flourish = line("M5 16H251","#773f15",3)
for mirror in ("", "translate(256 0) scale(-1 1)"):
    flourish += f'<g transform="{mirror}">' + path("M40 16Q81 -7 115 16Q93 2 63 16Q74 31 108 16Q86 39 40 16Z","gold","#754014",1) + "</g>"
flourish += path("M111 16L128 2 145 16 128 30Z","gold") + disc(128,16,7,"ruby")
texture("rule",256,32,flourish)
corner = path("M1 1H62L48 12H25L12 25V48L1 62Z","gold") + disc(11,11,7,"sun") + disc(11,11,4,"ruby")
texture("corner",64,64,corner)
# A transparent curl crossing the vellum on a page turn.
texture("curl", 128, 16, """
<defs><linearGradient id="curl">
 <stop stop-color="#592604" stop-opacity="0"/>
 <stop offset=".44" stop-color="#622e0a" stop-opacity=".28"/>
 <stop offset=".55" stop-color="#fff8d5" stop-opacity=".5"/>
 <stop offset="1" stop-color="#fff3cc" stop-opacity="0"/>
</linearGradient></defs>
<rect width="128" height="16" fill="url(#curl)"/>""")
# Artwork key for checking silhouettes before packaging.
samples = '<rect width="1000" height="200" fill="#21140f"/>'
for i, art in enumerate(icons.values()):
    samples += f'<g transform="translate({52 + (i%9)*104} {22 + (i//9)*86})">{art}</g>'
samples += f'<g transform="translate(436 178) scale(.5)">{flourish}</g>'
Path(__file__).with_name("folio.png").write_bytes(render(1000,200,samples))
