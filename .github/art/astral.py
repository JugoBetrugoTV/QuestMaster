"""Generate the Astral skin textures. Run from repo root with CairoSVG and Pillow."""
from io import BytesIO
from pathlib import Path
from random import Random

import cairosvg
from PIL import Image

out = Path("Media/Astral")
out.mkdir(parents=True, exist_ok=True)


art = {}


def draw(name, w, h, body):
    art[name] = body
    source = f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">{body}</svg>'
    png = cairosvg.svg2png(bytestring=source.encode(), scale=3)
    texture = Image.open(BytesIO(png)).convert("RGBA").resize((w, h), Image.Resampling.LANCZOS)
    texture.save(out / (name + ".tga"))


def ticks(radius, count, major, minor):
    return "".join(
        f'<path transform="rotate({360*i/count} 64 64)" d="M64 {64-radius}v{major if i%4==0 else minor}" stroke-width="2"/>'
        for i in range(count)
    )


rose = """
<path d="M64 1L75 51 126 64 75 77 64 127 53 77 2 64 53 51Z" fill="#ffda88"/>
<path d="M64 1V64L53 51ZM126 64H64L75 51ZM64 127V64L75 77ZM2 64H64L53 77Z" fill="#fff9db"/>
<path d="M64 41L86 64 64 87 42 64Z" fill="#072731"/>
<path d="M64 50L77 64 64 78 51 64Z" fill="#7af6e8"/>
"""
draw("logo", 128, 128, """
<circle cx="64" cy="64" r="52" fill="#06212c" stroke="#09202c" stroke-width="6"/>
<circle cx="64" cy="64" r="50" fill="none" stroke="#62d8d1" stroke-width="4"/>
<circle cx="64" cy="64" r="39" fill="none" stroke="#397682" stroke-width="2"/>
<g stroke="#ebcc91">""" + ticks(47, 32, 10, 4) + """</g>
<path d="M24 24L64 42 104 24 86 64 104 104 64 86 24 104 42 64Z" fill="#45a7a9"/>
""" + rose)
draw("star", 64, 64, '<path fill="white" d="M32 0L40 23 64 32 40 41 32 64 24 41 0 32 24 23Z"/>')
draw("dial", 128, 128, """
<circle cx="64" cy="64" r="59" stroke="#060e19" stroke-width="5" fill="#03151e" fill-opacity=".72"/>
<circle cx="64" cy="64" r="59" stroke="#bce9e5" stroke-width="2" fill="none"/>
<g stroke="#ffe0a2">""" + ticks(57, 32, 9, 4) + '</g>')
draw("navarrow", 128, 128, """
<path fill="white" stroke="#111" stroke-width="4" stroke-linejoin="round" d="M64 6L110 103 64 80 18 103Z"/>
<path fill="#aaa" d="M64 12V77L105 98Z"/>
<path fill="#333" d="M64 39L75 62 64 57 53 62Z"/>
<path fill="white" d="M64 90L73 100 64 110 55 100Z"/>""")
draw("marker_pin", 64, 64, """
<path fill="white" stroke="#151515" stroke-width="2" fill-rule="evenodd"
 d="M32 1L53 11 57 31 43 46 32 63 21 46 7 31 11 11Z M32 9A17 17 0 1 0 32 43A17 17 0 1 0 32 9Z"/>
<path fill="#999" d="M32 59V46L43 43Z M12 13L32 3 19 13Z"/>""")
draw("marker_ground", 128, 64, """
<g fill="none" stroke="white"><ellipse cx="64" cy="32" rx="56" ry="25" stroke-width="3"/>
<ellipse cx="64" cy="32" rx="46" ry="20" stroke-opacity=".7" stroke-width="2"/></g>
<path fill="white" d="M64 0L72 8 64 17 56 8Z M64 64L72 56 64 47 56 56Z M0 32L8 27 22 32 8 37Z M128 32L120 27 106 32 120 37Z"/>""")
# Straight edges cross the slice boundaries at 16 and 48.
shape = "M11 1H53L63 11V53L53 63H11L1 53V11Z"
draw("card", 64, 64, f'<path fill="white" d="{shape}"/>')
draw("border", 64, 64, f'<path stroke="white" stroke-width="2" fill="none" d="{shape}"/>')

sky = """
<defs>
<linearGradient id="sky" x2="0" y2="1">
 <stop stop-color="#0b1c34"/><stop offset=".68" stop-color="#176677"/><stop offset="1" stop-color="#59aa9a"/>
</linearGradient>
<radialGradient id="mist"><stop stop-color="#a8fff0" stop-opacity=".54"/><stop offset="1" stop-color="#87ffe4" stop-opacity="0"/></radialGradient>
</defs>
<rect width="1024" height="128" fill="url(#sky)"/>
<ellipse cx="716" cy="83" rx="280" ry="97" fill="url(#mist)"/>
<path fill="#ffeac1" d="M731 14A24 24 0 1 0 753 45A20 20 0 0 1 731 14"/>
"""
rng = Random(31)
for _ in range(135):
    sky += f'<circle cx="{rng.randrange(1024)}" cy="{rng.randrange(80)}" r="{rng.choice([0.6,1,1.5])}" fill="#f3faff" opacity="{rng.uniform(.24,.93):.2f}"/>'
for points in [[(52, 38), (133, 16), (198, 51), (252, 27)], [(436, 54), (480, 20), (532, 35), (603, 12)], [(798, 17), (848, 43), (916, 13)]]:
    sky += '<polyline fill="none" stroke="#bbfaff" stroke-opacity=".44" points="' + ' '.join(f'{x},{y}' for x, y in points) + '"/>'
    for x, y in points:
        sky += f'<path fill="#ffefc2" d="M{x} {y-6}l2 5 5 1-5 1-2 5-2-5-5-1 5-1Z"/>'
for layer, color in enumerate(["#347786", "#1a5062", "#103346", "#081e2e"]):
    points = []
    for x in range(0, 1025, 64):
        y = 52 + layer*19 + rng.randrange(-18, 19)
        points += [(x, y), (x+17, y+12), (x+23, y+9), (x+46, y+26)]
    sky += f'<polygon fill="{color}" points="0,128 ' + ' '.join(f'{x},{y}' for x, y in points) + ' 1024,128"/>'
for x in range(0, 1024, 6):
    h = rng.randint(8, 29)
    sky += f'<path fill="#051923" d="M{x} {128-h}l7 {h}h-14Z"/>'
draw("horizon", 1024, 128, sky)

# Map badges sit behind the original objective glyph. The centre stays open.
draw("medal_ring", 64, 64, """
<circle cx="32" cy="32" r="27" stroke="#111" stroke-width="8" fill="none"/>
<circle cx="32" cy="32" r="27" stroke="white" stroke-width="5" fill="none"/>""")
draw("medal_crest", 64, 64, """
<path fill="white" fill-rule="evenodd" stroke="#111" stroke-width="2"
 d="M32 1L41 6 54 10 58 23 63 32 58 41 54 54 41 58 32 63 23 58 10 54 6 41 1 32 6 23 10 10 23 6Z
 M32 10A22 22 0 1 0 32 54A22 22 0 1 0 32 10Z"/>""")

# Render the PR artwork key from the same vector sources as the game textures.
preview = f"""
<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="128">
{sky}
<rect width="1024" height="128" fill="#041220" opacity=".42"/>
<g transform="translate(22 9) scale(.86)">{art['logo']}</g>
<g fill="#e1fff9" font-family="DejaVu Sans">
 <text x="155" y="65" font-size="40" font-weight="bold">QuestMaster</text>
 <text x="158" y="97" font-size="17" letter-spacing="6" fill="#ffe4a3">ASTRAL</text>
</g>
<g transform="translate(815 12) scale(.80)">{art['dial']}{art['navarrow']}</g>
<g transform="translate(923 82) scale(.64)">{art['marker_ground']}</g>
<g transform="translate(926 24) scale(1.2)">{art['marker_pin']}</g>
</svg>"""
cairosvg.svg2png(bytestring=preview.encode(), write_to=str(Path(__file__).with_name("astral.png")))
