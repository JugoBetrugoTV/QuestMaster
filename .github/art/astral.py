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
<path d="M64 41L86 64 64 87 42 64Z" fill="#361c11"/>
<path d="M64 50L77 64 64 78 51 64Z" fill="#df4224"/>
"""
draw("logo", 128, 128, """
<circle cx="64" cy="64" r="52" fill="#301e14" stroke="#140c07" stroke-width="6"/>
<circle cx="64" cy="64" r="50" fill="none" stroke="#d8a45c" stroke-width="4"/>
<circle cx="64" cy="64" r="39" fill="none" stroke="#946836" stroke-width="2"/>
<g stroke="#ebcc91">""" + ticks(47, 32, 10, 4) + """</g>
<path d="M24 24L64 42 104 24 86 64 104 104 64 86 24 104 42 64Z" fill="#ac4a29"/>
""" + rose)
draw("star", 64, 64, '<path fill="white" d="M32 0L40 23 64 32 40 41 32 64 24 41 0 32 24 23Z"/>')
draw("dial", 128, 128, """
<defs><linearGradient id="brass" x2="0" y2="1">
 <stop stop-color="#ffe4a3"/><stop offset=".48" stop-color="#96612c"/>
 <stop offset=".74" stop-color="#51351c"/><stop offset="1" stop-color="#dda956"/>
</linearGradient></defs>
<circle cx="64" cy="64" r="61" stroke="#1b110d" stroke-width="5" fill="#1e1713"/>
<circle cx="64" cy="64" r="58" stroke="url(#brass)" stroke-width="6" fill="none"/>
<circle cx="64" cy="64" r="42" stroke="#815934" stroke-width="2" fill="#251e1a"/>
<g stroke="#ffe0a2">""" + ticks(53, 32, 9, 4) + """</g>
<path d="M25 25L64 49 103 25 79 64 103 103 64 79 25 103 49 64Z" fill="#61422b"/>
<path d="M64 16L74 54 112 64 74 74 64 112 54 74 16 64 54 54Z" fill="#926637"/>""")
draw("classic_disclosure", 32, 32, """
<path d="M8 3L26 16 8 29Z" fill="white" stroke="#38230d" stroke-width="1.5"/>""")
draw("classic_voice", 64, 64, """
<path d="M6 22H17L32 10V54L17 42H6Z" fill="white"/>
<path d="M41 23Q50 32 41 41M49 14Q66 32 49 50" fill="none" stroke="white" stroke-width="5" stroke-linecap="round"/>""")
draw("navarrow", 128, 128, """
<path fill="white" stroke="#121212" stroke-width="5" stroke-linejoin="round" d="M64 3L104 106 64 79 24 106Z"/>
<path fill="#aaa" d="M64 11V77L99 99Z"/>
<path fill="#202020" d="M64 33L80 74 64 65 48 74Z"/>
<path fill="white" d="M64 46L69 63 64 59 59 63Z M64 89L73 100 64 110 55 100Z"/>""")
draw("marker_pin", 64, 64, """
<path fill="white" stroke="#151515" stroke-width="2" fill-rule="evenodd"
 d="M32 1L56 8V28Q56 45 32 63Q8 45 8 28V8Z M32 9A17 17 0 1 0 32 43A17 17 0 1 0 32 9Z"/>
<path fill="#999" d="M32 59V46L43 43Z M12 13L32 3 19 13Z"/>""")
draw("marker_ground", 128, 64, """
<g fill="none" stroke="white"><ellipse cx="64" cy="32" rx="56" ry="25" stroke-width="3"/>
<ellipse cx="64" cy="32" rx="46" ry="20" stroke-dasharray="14 5" stroke-opacity=".8" stroke-width="2"/></g>
<path fill="white" d="M64 0L72 8 64 17 56 8Z M64 64L72 56 64 47 56 56Z M0 32L8 27 22 32 8 37Z M128 32L120 27 106 32 120 37Z"/>""")
# Straight edges cross the slice boundaries at 16 and 48.
shape = "M11 1H53L63 11V53L53 63H11L1 53V11Z"
draw("card", 64, 64, f'<path fill="white" d="{shape}"/>')
draw("border", 64, 64, f'<path stroke="white" stroke-width="2" fill="none" d="{shape}"/>')

sky = """
<defs>
<linearGradient id="sky" x2="0" y2="1">
 <stop stop-color="#281820"/><stop offset=".68" stop-color="#863922"/><stop offset="1" stop-color="#e7a34e"/>
</linearGradient>
<radialGradient id="mist"><stop stop-color="#ffd68c" stop-opacity=".54"/><stop offset="1" stop-color="#ffbe69" stop-opacity="0"/></radialGradient>
</defs>
<rect width="1024" height="128" fill="url(#sky)"/>
<ellipse cx="716" cy="83" rx="280" ry="97" fill="url(#mist)"/>
<path fill="#ffeac1" d="M731 14A24 24 0 1 0 753 45A20 20 0 0 1 731 14"/>
"""
rng = Random(31)
for _ in range(135):
    sky += f'<circle cx="{rng.randrange(1024)}" cy="{rng.randrange(80)}" r="{rng.choice([0.6,1,1.5])}" fill="#f3faff" opacity="{rng.uniform(.24,.93):.2f}"/>'
for points in [[(52, 38), (133, 16), (198, 51), (252, 27)], [(436, 54), (480, 20), (532, 35), (603, 12)], [(798, 17), (848, 43), (916, 13)]]:
    sky += '<polyline fill="none" stroke="#ffdd9b" stroke-opacity=".44" points="' + ' '.join(f'{x},{y}' for x, y in points) + '"/>'
    for x, y in points:
        sky += f'<path fill="#ffefc2" d="M{x} {y-6}l2 5 5 1-5 1-2 5-2-5-5-1 5-1Z"/>'
for layer, color in enumerate(["#9d603d", "#693a27", "#3c2219", "#241713"]):
    points = []
    for x in range(0, 1025, 64):
        y = 52 + layer*19 + rng.randrange(-18, 19)
        points += [(x, y), (x+17, y+12), (x+23, y+9), (x+46, y+26)]
    sky += f'<polygon fill="{color}" points="0,128 ' + ' '.join(f'{x},{y}' for x, y in points) + ' 1024,128"/>'
for x in range(0, 1024, 6):
    h = rng.randint(8, 29)
    sky += f'<path fill="#100c0b" d="M{x} {128-h}l7 {h}h-14Z"/>'
draw("horizon", 1024, 128, sky)

# Map badges sit behind the original objective glyph. The centre stays open.
draw("medal_ring", 64, 64, """
<circle cx="32" cy="32" r="27" stroke="#111" stroke-width="8" fill="none"/>
<circle cx="32" cy="32" r="27" stroke="white" stroke-width="4" fill="none"/>
<path d="M32 0L37 5 32 10 27 5Z M32 54L37 59 32 64 27 59Z" fill="#ffe2a1" stroke="#452610"/>""")
draw("medal_crest", 64, 64, """
<path fill="white" fill-rule="evenodd" stroke="#111" stroke-width="2"
 d="M32 1L41 6 54 10 58 23 63 32 58 41 54 54 41 58 32 63 23 58 10 54 6 41 1 32 6 23 10 10 23 6Z
 M32 10A22 22 0 1 0 32 54A22 22 0 1 0 32 10Z"/>""")

# Render the PR artwork key from the same vector sources as the game textures.
preview = f"""
<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="128">
{sky}
<rect width="1024" height="128" fill="#200f08" opacity=".42"/>
<g transform="translate(22 9) scale(.86)">{art['logo']}</g>
<g fill="#ffebb9" font-family="DejaVu Serif">
 <text x="155" y="65" font-size="40" font-weight="bold">QuestMaster</text>
 <text x="158" y="97" font-size="17" letter-spacing="6" fill="#ffe4a3">CLASSIC  /  FOREVER</text>
</g>
<g transform="translate(815 12) scale(.80)">{art['dial']}{art['navarrow']}</g>
<g transform="translate(923 82) scale(.64)">{art['marker_ground']}</g>
<g transform="translate(926 24) scale(1.2)">{art['marker_pin']}</g>
</svg>"""
cairosvg.svg2png(bytestring=preview.encode(), write_to=str(Path(__file__).with_name("astral.png")))

# Tracker surfaces. The outer quarters stay fixed in the nine-slice renderer.
def gradient(top, bottom):
    return f'''<defs><linearGradient id="t" x2="0" y2="1">
    <stop stop-color="{top}"/><stop offset="1" stop-color="{bottom}"/>
    </linearGradient></defs>'''


draw("window_bg", 128, 128, gradient("#30251b", "#14100e") + """
<rect x="1" y="1" width="126" height="126" rx="9" fill="url(#t)"/>""")
draw("window_frame", 128, 128, """
<g fill="none" stroke="#cca563">
<rect x="2" y="2" width="124" height="124" rx="8" opacity=".48"/>
<path stroke-width="2" d="M3 25V10Q3 3 10 3H25M103 3H118Q125 3 125 10V25
 M3 103V118Q3 125 10 125H25M103 125H118Q125 125 125 118V103"/>
</g><path fill="#ffe5aa" d="M6 6h7l-7 7zM122 6h-7l7 7zM6 122h7l-7-7zM122 122h-7l7-7z"/>""")
draw("section_band", 128, 32, gradient("#583924", "#322219") + """
<rect x="1" y="1" width="126" height="30" rx="6" fill="url(#t)"/>
<path d="M5 2H123M5 30H123" stroke="#dfb16c" opacity=".36"/>
<path d="M3 8V24M125 8V24" stroke="#f3c777" stroke-width="3"/>""")
draw("quest_panel", 64, 64, gradient("#3b2a1e", "#201b16") + """
<rect x="1" y="1" width="62" height="62" rx="11" fill="url(#t)" stroke="#805331" stroke-width="2"/>
<path d="M11 2H53" stroke="#ffdeb2" opacity=".16"/>""")
draw("destination", 128, 64, gradient("#432c1d", "#1c1613") + """
<rect x="1" y="1" width="126" height="62" rx="7" stroke="#947141" fill="url(#t)"/>
<path d="M3 11V53" stroke="#efc882" stroke-width="3"/>
<path d="M10 2H118" stroke="#ffdf9a" opacity=".46"/>""")
draw("pill", 64, 32, gradient("#ffffff", "#d7c6ad") + """
<rect x="1" y="1" width="62" height="30" rx="10" stroke="white" fill="url(#t)" stroke-width="2"/>""")
draw("xp_trough", 256, 32, gradient("#160f09", "#36261d") + """
<rect x="1" y="1" width="254" height="30" rx="8" fill="url(#t)" stroke="#906332" stroke-width="2"/>
<path stroke="#120c08" stroke-width="3" d="M7 6H249"/>""")
draw("xp_fill", 64, 32, gradient("#ffffff", "#b8c5d6") + """
<path fill="url(#t)" d="M0 0H64V32H0Z"/>
<path fill="white" opacity=".28" d="M0 0H64V6H0ZM0 32L32 0H48L16 32Z"/>""")
draw("flare", 256, 32, """
<defs><radialGradient id="light"><stop stop-color="#fffadd"/><stop offset=".23" stop-color="#ffdd87" stop-opacity=".88"/>
<stop offset="1" stop-color="#ff9f3c" stop-opacity="0"/></radialGradient></defs>
<ellipse cx="128" cy="16" rx="128" ry="16" fill="url(#light)"/>
<path fill="white" d="M14 16L121 15 128 7 135 15 242 16 135 17 128 25 121 17Z"/>""")
draw("level_ring", 64, 64, """
<path fill="none" stroke="white" stroke-width="3" d="M32 2L55 12 62 32 55 52 32 62 9 52 2 32 9 12Z"/>
<circle cx="32" cy="32" r="25" stroke="white" opacity=".48" fill="none" stroke-width="2"/>""")
# 24-unit monoline symbols with generous spacing for 12-16 px labels.
icons = {
    "badge_kill": "M3 21L18 6M7 6L14 3 21 10 18 17 14 12 12 8Z",
    "badge_collect": "M4 8H20L22 21H2ZM8 9V6Q8 2 12 2T16 6V9M9 14H15",
    "badge_use": "M12 2L21 7V17L12 22 3 17V7ZM12 8A4 4 0 1 0 12 16A4 4 0 1 0 12 8",
    "navigate": "M3 11L21 3 13 21 10 14Z",
    "skip": "M4 5L11 12 4 19M13 5L20 12 13 19",
    "undo": "M9 4L3 10 9 16M4 10H14Q21 10 21 20",
    "flag": "M5 22V3M5 4Q9 1 13 4T21 4V14Q17 17 13 14T5 14",
    "quests": "M4 3H20V21H4ZM8 8H16M8 12H16M8 16H13",
    "note": "M10 4H4V20H20V14M9 15L10 11 19 2 22 5 13 14Z",
    "svc_book": "M12 6Q7 3 2 4V19Q7 18 12 21Q17 18 22 19V4Q17 3 12 6V21",
    "sort": "M3 6H21M6 12H18M9 18H15",
    "settings": "M3 6H8M13 6H21M3 17H13M18 17H21M8 3V9H13V3ZM13 14V20H18V14Z",
    "turnin": "M6 8C6 0 19 1 18 8Q18 11 12 13V15M12 20V21",
    "accept": "M12 3V14M12 19V21",
    "done": "M3 12L9 18 21 5",
    "time": "M12 2A10 10 0 1 0 12 22A10 10 0 1 0 12 2M12 6V12L16 15",
    "xp": "M12 2L15 9 22 12 15 15 12 22 9 15 2 12 9 9Z",
    "rested": "M20 16A10 10 0 0 1 8 3A10 10 0 1 0 20 16ZM17 3V9M14 6H20",
    "zone": "M2 5L9 2 15 5 22 2V19L15 22 9 19 2 22ZM9 2V19M15 5V22",
    "go": "M12 22Q4 14 4 10A8 8 0 1 1 20 10Q20 14 12 22ZM12 7A3 3 0 1 0 12 13A3 3 0 1 0 12 7",
    "type_talk": "M3 4H21V17H12L6 22V17H3ZM7 9H17M7 13H13",
    "party": "M9 3A4 4 0 1 0 9 11A4 4 0 1 0 9 3M2 21Q2 14 9 14T16 21M16 4Q22 7 16 11M18 14Q22 16 22 20",
    "focus_off": "M12 4A8 8 0 1 0 12 20A8 8 0 1 0 12 4M12 1V7M12 17V23M1 12H7M17 12H23",
    "minus": "M4 12H20", "plus": "M4 12H20M12 4V20",
    "grip": "M4 20L20 4M13 20L20 13",
}
icons["focus_on"] = icons["focus_off"] + "M11 12H13"
for name, path in icons.items():
    draw(name, 64, 64, f'<path transform="scale(2.66667)" d="{path}" stroke="white" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round" fill="none"/>')

# Window furniture shared by the settings and diary pages.
draw("folio", 128, 128, gradient("#3b2a1e", "#191410") + """
<rect x="1" y="1" width="126" height="126" rx="14" fill="url(#t)" stroke="#88613a" stroke-width="2"/>
<path d="M14 3H114" stroke="#e7c282" opacity=".38"/>
<path d="M2 32V16Q2 2 16 2H31" stroke="#e0b267" stroke-width="2" fill="none"/>""")
draw("selection", 128, 64, gradient("#653a19", "#3a2515") + """
<rect x="1" y="1" width="126" height="62" rx="10" stroke="#906731" fill="url(#t)" stroke-width="2"/>
<path fill="#ffe0a2" d="M5 8L10 32 5 56 1 32Z"/>
<path d="M106 3H119L125 9" fill="none" stroke="#ffe0a2" stroke-width="2"/>""")
draw("control", 64, 64, gradient("#ffffff", "#d2bc9e") + """
<rect x="1" y="1" width="62" height="62" rx="12" fill="url(#t)" stroke="white" stroke-width="2"/>
<path d="M12 5H52" stroke="white" stroke-width="3"/>""")
draw("switch_track", 64, 32, gradient("#b0d5df", "#ffffff") + """
<rect x="1" y="1" width="62" height="30" rx="15" stroke="white" stroke-width="2" fill="url(#t)"/>""")
draw("knob", 64, 32, gradient("#ffffff", "#acddf2") + """
<rect x="1" y="1" width="62" height="30" rx="15" stroke="#ffffff" stroke-width="2" fill="url(#t)"/>""")
draw("chapter_rule", 256, 16, """
<path fill="#bc8d4a" d="M0 7H111L118 8 111 9H0ZM256 7H145L138 8 145 9H256Z"/>
<path fill="#ffdf94" d="M128 0L131 5 138 8 131 11 128 16 125 11 118 8 125 5Z"/>""")
draw("starmap", 512, 128, gradient("#623424", "#261a13") + """
<g fill="none" stroke="#c29156" opacity=".32">
<circle cx="417" cy="68" r="52"/><circle cx="417" cy="68" r="73"/>
<path d="M0 95L56 52 107 69 189 24 228 46 267 36 321 79 417 68 470 22 512 40M367 68H467M417 18V118"/>
</g>
<g fill="#f6c96c" opacity=".7">""" + "".join(
    f'<circle cx="{(i*131)%512}" cy="{(i*i*7+11*i)%127}" r="{.6+i%4*.25}"/>' for i in range(65)
) + """</g><path fill="#ffe1a1" d="M417 34L421 64 451 68 421 72 417 102 413 72 383 68 413 64Z"/>""")
for name, path in {
    "search": "M10 3A7 7 0 1 0 10 17A7 7 0 1 0 10 3M15 15L22 22",
    "brush": "M7 15L18 3Q22 1 21 6L10 17M10 17Q10 22 2 21Q4 19 4 17Q4 14 7 15Z",
    "rebuild": "M4 10Q7 0 17 5L21 9M21 3V9H15M20 14Q17 24 7 19L3 15M3 21V15H9",
    "play": "M6 3L21 12 6 21Z", "info": "M12 3A9 9 0 1 0 12 21A9 9 0 1 0 12 3M12 11V16M12 7V7.5",
    "close": "M5 5L19 19M5 19L19 5",
    "days": "M3 5H21V21H3ZM3 10H21M8 3V7M16 3V7M8 15H9M15 15H16",
    "seen": "M2 12Q12 -3 22 12Q12 27 2 12ZM12 9A3 3 0 1 0 12 15A3 3 0 1 0 12 9",
    "story": "M5 20V4H19V20ZM9 4V20M12 9H16M12 13H15",
    "bookmark": "M6 3H18V22L12 17 6 22Z",
}.items():
    draw(name, 64, 64, f'<path transform="scale(2.66667)" d="{path}" stroke="white" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" fill="none"/>')

# Chart symbols. Keep the outside 10 pixels clear for the quest-coloured
# ring. The dark keyline keeps unframed glyphs visible over light terrain.
chart = {
    "bang": "M12 3V13M12 19V20",
    "ask": icons["turnin"],
    "kill": icons["badge_kill"],
    "collect": icons["badge_collect"],
    "use": icons["badge_use"],
    "explore": "M12 2L15 9 22 12 15 15 12 22 9 15 2 12 9 9Z",
    "wing": "M3 19L6 7 22 3 19 9 10 11M16 14L9 16",
    "mug": "M4 5H16V21H4ZM16 8H21V16H16M9 10V16",
    "envelope": "M2 5H22V19H2ZM3 6L12 14 21 6",
    "anvil": "M2 6H22L18 12H14V16L18 19H6L10 16V12H7Z",
    "book": icons["svc_book"],
    "flask": "M9 3H15M10 3V10L4 20H20L14 10V3M8 15H16",
    "apple": "M12 8C1 1 1 20 9 21L12 20 15 21C23 20 23 1 12 8ZM12 8L16 2",
    "coin": "M12 2A10 10 0 1 0 12 22A10 10 0 1 0 12 2M12 8L15 12 12 16 9 12Z",
    "gavel": "M6 4L15 13 19 9 10 1ZM3 19L12 10M12 21H22",
    "horseshoe": "M3 4H8V13A4 4 0 1 0 16 13V4H21V13A9 9 0 1 1 3 13Z",
    "ankh": "M12 10C-2 -1 26 -1 12 10ZM4 11H20M12 10V22",
    "arrow": "M3 21L20 4M12 4H20V12M4 14V20H10",
    "crate": "M3 4H21V20H3ZM4 5L20 19M20 5L4 19",
    "sword": "M3 21L8 16M4 12L12 20M7 14L17 4 21 3 20 8 10 17",
    "stone": "M12 2L20 8 12 22 4 8ZM4 8H20",
    "door": "M4 21V10A8 8 0 0 1 20 10V21M10 21V11A2 2 0 0 1 14 11V21",
}
for name, path in chart.items():
    ink = {"kill": "#ff9986", "use": "#abdfff", "explore": "#efc882",
           "ask": "#ffeb91", "bang": "#ffe482"}.get(name, "#fff0ce")
    width = 4 if name == "bang" else 3.2 if name == "ask" else 2.45
    def glyph(scale, stroke, weight):
        return f'<path transform="translate(32 32) scale({scale}) translate(-12 -12)" d="{path}" fill="none" stroke="{stroke}" stroke-width="{weight}" stroke-linejoin="round" stroke-linecap="round"/>'
    draw("medal_" + name, 64, 64, gradient("#633322", "#1a100b") +
         '<circle cx="32" cy="32" r="23.5" fill="url(#t)" stroke="#170d09" stroke-width="2"/>' +
         glyph(1.86, ink, width))
    flat = {"kill": "mark_axe", "collect": "mark_bag", "use": "mark_gear",
            "bang": "quest_bang", "ask": "quest_ask"}.get(name)
    if flat:
        draw(flat, 64, 64, glyph(2.35, "#070707", width + 2.4) + glyph(2.35, "white", width))

draw("map_halo", 128, 128, """
<defs><radialGradient id="h"><stop stop-color="white" stop-opacity="0"/>
<stop offset=".4" stop-color="white" stop-opacity=".12"/>
<stop offset=".56" stop-color="white" stop-opacity=".89"/>
<stop offset="1" stop-color="white" stop-opacity="0"/></radialGradient></defs>
<circle cx="64" cy="64" r="64" fill="url(#h)"/>""")
draw("quest_area", 256, 256, """
<defs><radialGradient id="a"><stop stop-color="white" stop-opacity=".22"/>
<stop offset=".78" stop-color="white" stop-opacity=".55"/>
<stop offset=".94" stop-color="white" stop-opacity=".14"/>
<stop offset="1" stop-color="white" stop-opacity="0"/></radialGradient></defs>
<circle cx="128" cy="128" r="128" fill="url(#a)"/>
<circle cx="128" cy="128" r="108" fill="none" stroke="white" stroke-width="3" stroke-dasharray="24 5 3 5"/>""")
draw("marker_beam", 64, 256, """
<defs><linearGradient id="b" x2="0" y2="1"><stop stop-color="white" stop-opacity="0"/>
<stop offset=".7" stop-color="white" stop-opacity=".5"/><stop offset="1" stop-color="white"/></linearGradient></defs>
<path d="M2 0H62L36 256H28Z" fill="url(#b)" opacity=".23"/>
<path d="M26 0H38L34 256H30Z" fill="url(#b)"/>
<path d="M12 0L28 256M52 0L36 256" stroke="url(#b)" stroke-width="2"/>
<path d="M32 153L36 163 32 173 28 163Z M32 180L41 195 32 210 23 195Z" fill="white" opacity=".8"/>""")
draw("marker_flare", 128, 128, """
<defs><radialGradient id="a"><stop stop-color="white" stop-opacity=".65"/>
<stop offset="1" stop-color="white" stop-opacity="0"/></radialGradient></defs>
<circle cx="64" cy="64" r="64" fill="url(#a)"/>
<path d="M0 64L57 61 64 7 71 61 128 64 71 67 64 121 57 67Z" fill="white" opacity=".72"/>
<circle cx="64" cy="64" r="34" stroke="white" fill="none" stroke-dasharray="22 5" opacity=".58"/>""")
draw("bearing", 128, 128, """
<path d="M21 25Q64 -12 107 25" stroke="#211208" stroke-width="9" fill="none"/>
<path d="M21 25Q64 -12 107 25" stroke="#ffda83" stroke-width="4" fill="none"/>
<path d="M64 0L76 9 64 24 52 9Z" stroke="#422412" stroke-width="2" fill="#ffcb59"/>
<path d="M58 120L64 113 70 120 64 127Z" fill="#c98339"/>""")
draw("arrival", 128, 128, """
<circle cx="64" cy="64" r="49" fill="#23321a" stroke="#ddad5e" stroke-width="5"/>
<path d="M32 65L55 87 95 39" stroke="#f8e9ae" stroke-width="12" fill="none" stroke-linejoin="round" stroke-linecap="round"/>""")
draw("launcher", 128, 128, """
<circle cx="64" cy="64" r="62" fill="#251612" stroke="#e4b769" stroke-width="4"/>
<circle cx="64" cy="64" r="41" fill="#631f11" stroke="#e1ae61" stroke-width="3"/>
<g stroke="#ffde8a">""" + ticks(56, 16, 10, 5) + '</g>' + rose)

# Wide tracker banner. Keep the left half dark for long destination names.
night = Random(31)
stars = "".join(
    f'<circle cx="{night.randrange(100, 1024)}" cy="{night.randrange(2, 112)}" '
    f'r="{night.choice([0.6, 1, 1.5])}" opacity="{night.uniform(.1,.55):.2f}" fill="#b9faf6"/>'
    for _ in range(125)
)
draw("pass", 1024, 128, """
<defs>
 <linearGradient id="sky" x2="1" y2=".17">
  <stop stop-color="#122235"/><stop offset=".62" stop-color="#1b3650"/><stop offset="1" stop-color="#262947"/>
 </linearGradient>
 <radialGradient id="light"><stop stop-color="#58dfdb" stop-opacity=".32"/><stop offset="1" stop-color="#477aed" stop-opacity="0"/></radialGradient>
 <linearGradient id="mist"><stop stop-color="#112337"/><stop offset=".4" stop-color="#112337" stop-opacity=".8"/><stop offset="1" stop-color="#112337" stop-opacity=".1"/></linearGradient>
 <clipPath id="frame"><rect width="1024" height="128" rx="14"/></clipPath>
</defs>
<g clip-path="url(#frame)">
<rect width="1024" height="128" fill="url(#sky)"/>
<ellipse cx="631" cy="68" rx="300" ry="134" fill="url(#light)"/>
""" + stars + """
<path d="M288 23Q460 110 615 39T1040 36" stroke="#74e1d8" fill="none" stroke-opacity=".21"/>
<path d="M413 5L485 25 547 17 621 39 682 12" stroke="#adf1f2" stroke-width="1.5" opacity=".36" fill="none"/>
<g fill="#c2fbf2"><circle cx="485" cy="25" r="2"/><circle cx="547" cy="17" r="3"/>
<path d="M621 27L623 37 632 39 623 41 621 51 619 41 610 39 619 37Z"/></g>
<path d="M306 128L395 83 428 88 465 66 492 79 541 48 610 95 690 62 720 70 805 40 847 60 897 49 976 83 1024 64V128Z" fill="#38607b"/>
<path d="M541 48L520 75 539 61 552 67 559 63 579 75Z M805 40L780 63 803 51 827 55Z" fill="#79bdc7"/>
<path d="M200 128L350 94 425 103 470 86 578 112 654 70 691 91 751 69 845 98 930 61 983 74 1024 55V128Z" fill="#1d354f"/>
<path d="M390 128L492 111 532 118 591 101 638 111 701 92 800 117 943 89 1024 97V128Z" fill="#102539"/>
<rect width="1024" height="128" fill="url(#mist)"/>
</g>""")
