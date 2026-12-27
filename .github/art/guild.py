"""Original brass mounts and cloisonné badges for the small windows."""
from pathlib import Path
import cairosvg

METAL = '''<defs>
<linearGradient id="gold" x2=".28" y2="1">
<stop stop-color="#fff5be"/><stop offset=".18" stop-color="#f6b342"/><stop offset=".39" stop-color="#a44c14"/><stop offset=".56" stop-color="#ffdd70"/><stop offset=".86" stop-color="#b35c17"/><stop offset="1" stop-color="#ffe990"/></linearGradient>
<linearGradient id="light" x2="0" y2="1"><stop stop-color="#ffffea"/><stop offset=".56" stop-color="#ffda79"/><stop offset="1" stop-color="#d47425"/></linearGradient>
<linearGradient id="wood" x2="0" y2="1"><stop stop-color="#763120"/><stop offset=".18" stop-color="#451811"/><stop offset=".78" stop-color="#210a09"/><stop offset="1" stop-color="#5a2712"/></linearGradient>
<radialGradient id="hide" cx=".35" cy=".1" r=".92"><stop stop-color="#432920"/><stop offset=".67" stop-color="#251612"/><stop offset="1" stop-color="#120c0a"/></radialGradient>
</defs>'''
RUBY = '''<path d="M0 -7L6 0 0 7 -6 0Z" fill="#720c0a" stroke="#ffce59" stroke-width="2"/><path d="M-4 0L0 -5 3 0Z" fill="#ff7951"/><path d="M0 -5L-4 0H-1Z" fill="white"/>'''
CIRCLE = '''<g stroke="#1b0c06" stroke-width="2.5">
<circle cx="64" cy="65" r="60" fill="url(#gold)"/><circle cx="64" cy="64" r="54" fill="#653410"/>
<circle cx="64" cy="64" r="50" fill="url(#gold)"/><circle cx="64" cy="64" r="45" fill="url(#gem)"/></g>'''
STUDS = ''.join(f'<g transform="rotate({a} 64 64) translate(64 9)">{RUBY}</g>' for a in range(0, 360, 90))
BADGES = {
    'laurel': ('#c83c20', '#40070e', '''<path d="M42 35H86Q85 72 69 75V84L82 89V94H46V89L59 84V75Q43 72 42 35Z"/>
<path d="M43 43H30Q32 61 48 62M85 43H98Q96 61 80 62" fill="none" stroke="#ffce61" stroke-width="6"/>
<path d="M64 40L68 49 78 50 70 57 72 66 64 61 56 66 58 57 50 50 60 49Z" fill="#92330d" stroke="none"/>'''),
    'crypt': ('#9349d1','#200e3f','''<path fill-rule="evenodd" d="M30 90V50L64 26 98 50V90H77V66A13 13 0 0 0 51 66V90ZM31 63H44V60H31ZM84 63H97V60H84Z"/>
<path d="M64 33L72 44 64 53 56 44Z" fill="#c886ff"/><path d="M60 88L64 68 69 88Z" fill="#fff"/>'''),
    'hunt': ('#4984aa','#0d1728','''<path d="M30 32L51 44Q64 39 77 44L98 32 91 61 97 82 78 73 70 95H58L50 73 31 82 37 61Z"/>
<path d="M41 54L59 62 57 69 47 65ZM87 54L69 62 71 69 81 65ZM58 78H70L64 86Z" fill="#290e08"/>'''),
    'quill': ('#45938e','#07332e','''<path d="M30 99L49 69Q46 40 95 27L91 47 77 51 87 55 79 66 64 67 72 72 51 77Z"/>
<path d="M46 80L82 41" fill="none" stroke="#873d16" stroke-width="3"/><path d="M55 92H94V96H55Z"/>'''),
    'shield': ('#2f75b4','#0c1a42','''<path d="M64 26L96 39 93 71Q82 90 64 99Q46 90 35 71L32 39Z"/>
<path d="M64 35L88 45 85 69 64 89 43 69 40 45Z" fill="#175598"/><path d="M64 40L70 56 86 60 70 64 64 83 58 64 42 60 58 56Z"/>'''),
    'wing': ('#588bad','#142943','''<path d="M27 37Q64 26 99 40Q85 81 43 97L51 80 34 85 47 67 30 71 45 53Z"/>
<path d="M32 73L79 48M34 88L85 53" fill="none" stroke="#713513" stroke-width="4"/>'''),
    'hour': ('#347e73','#102a2a','''<path d="M39 31H89V39H39ZM39 89H89V97H39ZM44 40H84Q84 54 69 64Q84 73 84 88H44Q44 73 59 64Q44 54 44 40Z"/>
<path d="M52 48H76L64 61ZM52 83L64 72 76 83Z" fill="#b14b1a" stroke="none"/>'''),
    'voice': ('#a13539','#3b1126','''<path d="M29 56L42 56 62 36V92L42 73H29Z"/><path d="M72 48Q87 64 72 80M83 36Q109 64 83 92" fill="none" stroke="#ffe99d" stroke-width="8"/>'''),
    'road': ('#9b6823','#361c0b','''<path d="M58 31H70V97H58Z"/><path d="M32 37H85L99 48 85 57H32ZM28 74L42 64H93V84H42Z"/>'''),
    'satchel': ('#b05a2e','#43190a','''<path d="M46 51V36H82V51" stroke="#ffe5a0" stroke-width="7" fill="none"/><path d="M31 49H97V91H31Z"/><path d="M31 65L64 73 97 65" fill="none" stroke="#5b270c" stroke-width="5"/><path d="M58 62H70V78H58Z" fill="#bc441d"/>'''),
}


def generate(draw):
    preview = []
    for i, (name, (light, dark, glyph)) in enumerate(BADGES.items()):
        shading = f'<defs><radialGradient id="gem" cx=".36" cy=".18" r=".85"><stop stop-color="{light}"/><stop offset="1" stop-color="{dark}"/></radialGradient></defs>'
        body = CIRCLE + STUDS + '<g fill="url(#light)" stroke="#391707" stroke-width="3" stroke-linejoin="round">' + glyph + '</g>'
        draw("guild_" + name, 128, 128, METAL + shading + body)
        preview.append(f'<g transform="translate({12+100*i} 12) scale(.71)">' + (shading + body).replace("gem", f"gem{i}") + '</g>')
    ring = '''<circle cx="64" cy="64" r="55" fill="none" stroke="#311205" stroke-width="13"/>
<circle cx="64" cy="64" r="55" fill="none" stroke="url(#gold)" stroke-width="9"/>
<circle cx="64" cy="64" r="55" fill="none" stroke="#7f4014" stroke-width="2"/>''' + STUDS
    draw("guild_portrait", 128, 128, METAL + ring)
    rim = '''<path d="M3 16L16 3H112L125 16V112L112 125H16L3 112Z" fill="none" stroke="#290f04" stroke-width="6"/>
<path d="M5 16L16 5H112L123 16V112L112 123H16L5 112Z" fill="none" stroke="url(#gold)" stroke-width="5"/>'''
    for a in range(0, 360, 90):
        rim += f'<g transform="rotate({a} 64 64)"><path d="M0 29V8L8 0H29L26 9 9 26Z" fill="url(#gold)" stroke="#2f1307" stroke-width="3"/><g transform="translate(11 11)">{RUBY}</g></g>'
    draw("guild_slot", 128, 128, METAL + rim)
    panel = '''<rect x="4" y="4" width="120" height="120" fill="url(#hide)"/>
<rect x="10" y="10" width="108" height="108" fill="none" stroke="#885133" stroke-width="1.5"/>''' + rim
    draw("guild_case", 128, 128, METAL + panel)
    band = '''<path d="M1 1H255V63H1Z" fill="url(#wood)" stroke="#32170a" stroke-width="2"/>
<path d="M0 5H256M0 59H256" stroke="url(#gold)" stroke-width="4"/>
<path d="M0 10H256M0 54H256" stroke="#965229" stroke-width="1.5"/>'''
    for x in (14, 242):
        band += f'<g transform="translate({x} 32) scale(1.6)">{RUBY}</g>'
    draw("guild_band", 256, 64, METAL + band)
    star = '<path fill="#fff4b1" d="M32 0L36 27 64 32 36 37 32 64 28 37 0 32 28 27Z"/><circle cx="32" cy="32" r="6" fill="white"/>'
    draw("guild_spark", 64, 64, star)
    draw("guild_warning", 64, 64, """<defs><linearGradient id="fade" x2="0" y2="1">
<stop stop-color="white"/><stop offset=".33" stop-color="white" stop-opacity=".69"/>
<stop offset="1" stop-color="white" stop-opacity="0"/></linearGradient></defs>
<rect width="64" height="64" fill="url(#fade)"/>""")
    sheet = '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="116"><rect width="1024" height="116" fill="#180f0a"/>' + METAL + ''.join(preview) + '</svg>'
    cairosvg.svg2png(bytestring=sheet.encode(), write_to=str(Path(__file__).with_name('guild.png')))
