"""Map and navigation artwork. Built by astral.py with the tracker's metal and glyphs."""
from pathlib import Path
import cairosvg


def build(draw, metal, kinds):
    def circle(r, fill, edge, width=2):
        return f'<circle cx="32" cy="32" r="{r}" fill="{fill}" stroke="{edge}" stroke-width="{width}"/>'

    gold = "url(#gold14)"
    sun = "url(#sun14)"
    ruby = "url(#ruby14)"
    # The ring is a separate neutral metal layer. The addon tints only
    # this part, so a custom quest colour never obscures the inner symbol.
    ring = circle(30, "#20140d", "#120b06", 3) + circle(27, "none", "#fff", 6)
    ring += '<path d="M8 29A24 24 0 0 1 54 22" fill="none" stroke="#aaa" stroke-width="2"/>'
    ring += """<path d="M5 32A27 27 0 0 0 58 38" fill="none" stroke="#888" stroke-width="4"/>
        <path d="M7 25A26 26 0 0 1 43 7" fill="none" stroke="#fff" stroke-width="3"/>
        <path fill="#fff" d="M11 42L19 48 10 46ZM47 14L53 15 55 21Z"/>"""
    frame = ring + '<path d="M32 0L42 6 32 10 22 6Z M32 64L42 58 32 54 22 58Z" fill="#fff" stroke="#372311"/>'
    draw("atlas_ring", 64, 64, ring)
    draw("atlas_crest", 64, 64, frame)
    bang = """<path d="M24 13Q32 10 40 13L36 38 28 38Z M32 39L39 46 32 53 25 46Z"
        fill="url(#sun14)" stroke="#351203" stroke-width="2"/><path d="M27 15L30 32 31 14Z" fill="#ffffdf"/>"""
    ask = """<path d="M22 23C22 10 44 10 43 23Q43 29 36 32Q32 34 32 37"
        stroke="#21150b" stroke-width="12" stroke-linecap="round" fill="none"/>
        <path d="M22 23C22 10 44 10 43 23Q43 29 36 32Q32 34 32 37"
        stroke="url(#sun14)" stroke-width="8" stroke-linecap="round" fill="none"/>
        <path d="M32 40L39 47 32 54 25 47Z" fill="#ffdd6e" stroke="#24180a" stroke-width="2"/>"""
    icons = {"bang": (ruby, bang), "daily": ("#114b85", bang), "ask": ("#185638", ask)}
    for kind in ("kill", "collect", "use", "explore"):
        icons[kind] = ("#25140e", f'<g transform="translate(10 10) scale(.6875)">{kinds[kind]}</g>')
    icons["party"] = ("#14365e", """<path d="M12 43Q14 29 23 30T34 43 M30 43Q31 29 41 30T52 43"
        fill="#93dfff"/><circle cx="23" cy="23" r="7" fill="#fff"/><circle cx="41" cy="23" r="7" fill="#fff"/>""")
    samples = ""
    for i, (name, (bg, symbol)) in enumerate(icons.items()):
        inner = circle(23, bg, gold, 2.4) + symbol
        draw("atlas_" + name, 64, 64, metal + inner)
        rim = frame if i < 3 else ring
        colour = ["#ffda67", "#68bdff", "#ffda67", "#fc765b", "#ffc457", "#74cfff", "#9ae39c", "#87bcff"][i]
        badge = rim.replace("#fff", colour) + inner
        x = i * 87 + 122
        samples += f'<g transform="translate({x} 23)">{badge}</g><g transform="translate({x+22} 100) scale(.31)">{badge}</g>'

    crown = """<path d="M4 13L19 28 32 5 45 28 60 13 53 51H11Z" fill="url(#sun14)" stroke="#341806" stroke-width="5"/>
        <path d="M32 25L40 34 32 43 24 34Z" fill="#af160e"/>"""
    draw("mark_elite", 64, 64, metal + crown)
    draw("mark_rare", 64, 64, """<path d="M32 2L41 22 62 32 41 42 32 62 23 42 2 32 23 22Z" fill="#f3feff" stroke="#162639" stroke-width="4"/>
        <path d="M32 14L39 31 32 50 25 31Z" fill="#79b9f4"/>""")
    focus = "".join(f'''<g transform="rotate({a} 64 64)">
        <path d="M39 19Q64 6 89 19L77 20 64 31 51 20Z" fill="url(#gold14)" stroke="#331602" stroke-width="3"/>
        <path d="M64 5L72 15 64 25 56 15Z" fill="url(#ruby14)" stroke="#fff1aa" stroke-width="2"/></g>'''
                    for a in range(0, 360, 90))
    draw("atlas_focus", 128, 128, metal + focus)
    draw("atlas_trail", 32, 32, """<path d="M16 0L32 16 16 32 0 16Z" fill="#ddd"/>
        <path d="M16 1L16 16 1 16Z" fill="#fff"/><path d="M31 16L16 31 16 16Z" fill="#777"/><path d="M5 16L16 6 26 16 16 23Z" fill="white"/>""")
    draw("map_halo", 128, 128, """
<defs><radialGradient id="halo">
 <stop stop-color="white" stop-opacity="0"/><stop offset=".46" stop-color="white" stop-opacity=".08"/>
 <stop offset=".64" stop-color="white" stop-opacity=".82"/><stop offset="1" stop-color="white" stop-opacity="0"/>
</radialGradient></defs>
<circle cx="64" cy="64" r="64" fill="url(#halo)"/>
<circle cx="64" cy="64" r="43" fill="none" stroke="white" stroke-width="3" stroke-dasharray="27 7"/>""")
    draw("quest_area", 256, 256, """
<defs><radialGradient id="area"><stop stop-color="white" stop-opacity=".11"/>
<stop offset=".72" stop-color="white" stop-opacity=".36"/>
<stop offset=".9" stop-color="white" stop-opacity=".13"/>
<stop offset="1" stop-color="white" stop-opacity="0"/></radialGradient></defs>
<circle cx="128" cy="128" r="128" fill="url(#area)"/>
<g fill="none" stroke="white"><circle cx="128" cy="128" r="108" stroke-width="4" stroke-dasharray="20 5 4 5"/>
<circle cx="128" cy="128" r="100" stroke-width="2" opacity=".6"/></g>
<path d="M128 9L135 21 128 33 121 21Z M128 247L135 235 128 223 121 235Z
 M9 128L21 135 33 128 21 121Z M247 128L235 135 223 128 235 121Z" fill="white"/>""")

    # Open centre at (32,26) leaves the icon free to change with the objective.
    pin = """<path d="M32 2L40 9 59 6 54 20 61 24 49 37 44 51 32 63 20 51 15 37 3 24 10 20 5 6 24 9Z"
        fill="url(#gold14)" stroke="#200f05" stroke-width="2.4"/>
        <path d="M7 9L23 14 16 20ZM57 9L41 14 48 20Z" fill="#fff5a2"/>
        <path d="M16 33L32 59 48 33Z" fill="url(#ruby14)" stroke="#471e07" stroke-width="2"/>
        <circle cx="32" cy="26" r="20" fill="#31160a" stroke="#552108" stroke-width="2"/>
        <circle cx="32" cy="26" r="18" fill="#211109" stroke="url(#sun14)" stroke-width="2"/>
        <path d="M32 1L38 7 32 13 26 7Z" fill="url(#ruby14)" stroke="#ffe494" stroke-width="1.5"/>
        <path d="M32 43L36 47 32 55 28 47Z" fill="#ffe793"/>"""
    pin += """
        <path fill="#ffef9d" d="M4 24L12 21 14 33ZM60 24L52 21 50 33ZM32 45L33 48 32 54 29 47Z"/>
        <path fill="#f46a34" d="M27 7L32 2 32 7Z"/>
        <path d="M16 19A17 17 0 0 1 25 10" fill="none" stroke="#fff9cd" stroke-width="2"/>
        <path fill="#fff8d8" d="M19 7L20 12 26 13 20 14 19 20 18 14 12 13 18 12Z"/>"""
    draw("marker_pin", 64, 64, metal + pin)
    ground = """<g fill="none" stroke="white"><ellipse cx="64" cy="32" rx="56" ry="25" stroke-width="2.5"/>
<ellipse cx="64" cy="32" rx="46" ry="19" stroke-dasharray="16 5 3 5" stroke-width="3"/>
<ellipse cx="64" cy="32" rx="36" ry="14" stroke-opacity=".55" stroke-width="1.5"/></g>
<path fill="white" d="M64 0L73 8 64 19 55 8Z M64 64L73 56 64 45 55 56Z M0 32L9 25 26 32 9 39Z M128 32L119 25 102 32 119 39Z"/>"""
    ground += """<path fill="#776552" d="M64 4L68 9 64 14 60 9ZM64 50L68 55 64 60 60 55ZM6 32L11 29 18 32 11 35ZM122 32L117 29 110 32 117 35Z"/>"""
    draw("marker_ground", 128, 64, ground)
    draw("marker_beam", 64, 256, """
<defs><linearGradient id="shaft" x2="0" y2="1"><stop stop-color="white" stop-opacity=".1"/>
<stop offset=".46" stop-color="white" stop-opacity=".6"/><stop offset="1" stop-color="white"/></linearGradient></defs>
<path d="M2 0H62L36 256H28Z" fill="url(#shaft)" opacity=".16"/>
<path d="M28 0H36L34 256H30Z" fill="url(#shaft)"/>
<path d="M14 0Q52 125 32 256M50 0Q12 125 32 256" stroke="url(#shaft)" fill="none" stroke-width="2.5"/>
<path d="M32 177L39 195 32 213 25 195ZM20 94L24 105 20 116 16 105ZM44 52L48 62 44 72 40 62Z" fill="white" opacity=".8"/>""")
    draw("marker_flare", 128, 128, """
<defs><radialGradient id="ray"><stop stop-color="white" stop-opacity=".8"/>
<stop offset="1" stop-color="white" stop-opacity="0"/></radialGradient></defs>
<circle cx="64" cy="64" r="64" fill="url(#ray)"/>
<path d="M0 64L58 60 64 12 70 60 128 64 70 68 64 116 58 68Z" fill="white" opacity=".78"/>
<circle cx="64" cy="64" r="39" stroke="white" stroke-width="2" fill="none" stroke-dasharray="14 6" opacity=".56"/>""")
    launcher = (circle(31, "#221309", "#190b05") + circle(28, ruby, gold, 5) +
                circle(22, "#1a100e", "#fece64") + bang + "".join(
                    f'<circle cx="32" cy="7" r="3" fill="{sun}" transform="rotate({a} 32 32)"/>' for a in range(0,360,45)))
    launcher += """<path fill="none" stroke="#fff2b0" stroke-width="1.5" d="M4 26A29 29 0 0 1 27 4"/>
        <path fill="#fff7c0" d="M12 5L13 11 21 12 13 13 12 21 11 13 4 12 11 11Z"/>"""
    draw("launcher", 128, 128, metal + f'<g transform="scale(2)">{launcher}</g>')
    preview = f"""<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="144">
    {metal}<rect width="1024" height="144" fill="#21140f"/>
    <g transform="translate(12 27) scale(1.4)">{launcher}</g>{samples}
    <g transform="translate(813 15) scale(.86)">{focus}<g transform="translate(32 32)">{ring}{icons['kill'][1]}</g></g>
    <g transform="translate(929 84) scale(.64)">{ground}</g>
    <g transform="translate(935 14) scale(1.12)">{pin}<g transform="translate(19 13) scale(.4)">{kinds['explore']}</g></g></svg>"""
    cairosvg.svg2png(bytestring=preview.encode(), write_to=str(Path(__file__).with_name("atlas.png")))
