"""Artwork for the two books. All coordinates are in the source TGA's units."""
from pathlib import Path
from random import Random

import cairosvg
from tracker import gradient, label, place, slices


def build(draw, metal, crest, art):
    defs = metal + '<defs>' + ''.join([
        gradient("night", ["100e19", "24203b", "55384c", "be623b", "3e2629"]),
        gradient("dawn", ["1c1118", "582432", "cc6536", "ffd37a", "49231e"]),
        gradient("slate", ["465467", "273949", "192836", "101622", "253244"]),
        gradient("hide", ["38281f", "291e19", "211916", "251c16"]),
        gradient("ink", ["100c0b", "151112", "201b19"]),
        gradient("red", ["ff7945", "b12911", "791209", "470f08", "9f2612"]),
        gradient("paper", ["bd8140", "edc588", "f7dca7", "f4d396", "c88e4b"]),
        gradient("steel", ["f2faff", "627183", "242c36", "74869b", "262333"]),
    ]) + """
    <linearGradient id="veil"><stop stop-color="#170c10"/><stop offset=".41" stop-color="#1b1015" stop-opacity=".85"/>
    <stop offset=".58" stop-color="#210d12" stop-opacity=".12"/><stop offset=".73" stop-color="#1a0e12" stop-opacity=".75"/>
    <stop offset="1" stop-color="#140c0a"/></linearGradient>
    <linearGradient id="curl"><stop stop-color="#c18138" stop-opacity="0"/>
    <stop offset=".33" stop-color="#9c5e22" stop-opacity=".13"/><stop offset=".46" stop-color="#552707" stop-opacity=".36"/>
    <stop offset=".51" stop-color="#fff9dc" stop-opacity=".86"/><stop offset=".68" stop-color="#ffd387" stop-opacity=".39"/>
    <stop offset="1" stop-color="#f8cb8e" stop-opacity="0"/></linearGradient></defs>"""

    def emit(name, w, h, body):
        draw("book_" + name, w, h, defs + body)
        return body

    # A lit forge on the pass and a moonlit viaduct, with quiet ends for labels.
    def vista(evening):
        rng = Random(82)
        sky = "night" if evening else "dawn"
        body = f'<clipPath id="crop{sky}"><rect width="1024" height="64"/></clipPath><g clip-path="url(#crop{sky})"><rect width="1024" height="64" fill="url(#{sky})"/>'
        for _ in range(120):
            x, y = rng.randrange(1024), rng.randrange(3,40)
            body += f'<circle cx="{x}" cy="{y}" r="{rng.choice([.4,.6,1])}" fill="#ffefae" opacity=".8"/>'
        body += '<circle cx="605" cy="24" r="15" fill="#ffefb5"/>'
        if evening:
            body += '<circle cx="612" cy="19" r="14" fill="#382943"/>'
        for k, color in enumerate(["743839", "442632", "281725"]):
            line = ""
            for x in range(-32,1080,57):
                y = 16 + k*11 + rng.randint(-11,11)
                line += f' {x},{y+17} {x+17},{y} {x+23},{y+6} {x+28},{y+4} {x+42},{y+19}'
            body += f'<polygon points="0,64{line} 1024,64" fill="#{color}"/>'
        if evening:
            for x in range(489,697,32):
                body += f'<path fill="#130f19" d="M{x} 63v-29h32v29h-4v-9a12 12 0 0 0-24 0v9Z"/>'
            body += '<path d="M483 32H689" stroke="#b87453" stroke-width="2"/>'
            for x in [506,538,570,602,634,666]:
                body += f'<path d="M{x} 27v8" stroke="#0f0b0c" stroke-width="2"/><circle cx="{x}" cy="27" r="1.8" fill="#ffde7f"/>'
        else:
            body += """<path d="M506 62V34L530 16 555 34V62ZM561 62V25H573V62Z" fill="#1c1114"/>
            <path d="M498 35L530 10 563 35 530 18Z" fill="#271119"/>
            <path d="M516 40h6v9h-6ZM529 40h6v9h-6ZM542 40h6v9h-6ZM557 25h20v3h-20Z" fill="#ffbd58"/>
            <path d="M567 23Q555 16 581 10L601 5Q585 10 566 13L571 19Z" fill="#db995c" opacity=".42"/>"""
        for x in range(330,780,6):
            h = rng.randint(4,17) + min(21, max(0, abs(x-588)-80)//4)
            body += f'<path d="M{x} {64-h}l5 {h*.65}h-2l5 {h*.35}h-16l5 -{h*.35}h-2Z" fill="#130e12"/>'
        body += """<rect width="1024" height="64" fill="url(#veil)"/>
        <path fill="#a16b34" d="M0 1H1024V3H0ZM0 61H1024V63H0Z"/>
        <path d="M390 62L499 60 512 55 525 60 634 62 512 64Z" fill="#f3c271"/>"""
        return body + '</g>'

    forge = emit("forge",1024,64,vista(False))
    crossing = emit("crossing",1024,64,vista(True))
    # Keep rivets out of the stretchable middle half of each nine-slice.
    for name, fill in [('case','hide'), ('field','ink')]:
        case = f"""<path d="M2 14L14 2H114L126 14V114L114 126H14L2 114Z" fill="url(#{fill})" stroke="#120a05" stroke-width="4"/>
        <path d="M5 15L15 5H113L123 15V113L113 123H15L5 113Z" fill="none" stroke="url(#gold14)" stroke-width="3"/>
        <path d="M10 19L19 10H109L118 19V109L109 118H19L10 109Z" fill="none" stroke="#926847" stroke-width="2" opacity=".57"/>"""
        if name == 'case':
            for a in range(0,360,90):
                case += f'<path transform="rotate({a} 64 64)" fill="url(#gold14)" d="M7 25L8 16 16 8 25 7 15 15Z"/>'
        emit(name,128,128,case)
    # A steel bookmark with a red cloth insert, using one-eighth caps.
    tab = emit('tab',256,64,"""
    <path d="M1 12L12 1H244L255 12V52L244 63H12L1 52Z" fill="url(#slate)" stroke="#120a09" stroke-width="2"/>
    <path d="M2 12L13 3H243L254 12 242 6H14ZM2 52L14 58H242L254 52 243 61H13Z" fill="#c5904a"/>
    <path d="M7 18L15 9H22V54H15L7 46Z" fill="url(#red)" stroke="#dfa955" stroke-width="2"/>
    <path d="M231 11L246 32 231 53 239 32Z" fill="#d2a15f" opacity=".65"/>""")
    button = emit('button',128,64,"""
    <path d="M2 12L12 2H116L126 12V52L116 62H12L2 52Z" fill="url(#gold14)" stroke="#1b0c08" stroke-width="4"/>
    <path d="M9 15L16 9H112L119 15V49L112 55H16L9 49Z" fill="url(#red)" stroke="#3b1309" stroke-width="4"/>
    <path d="M13 21L18 13H110L115 21 107 17H21Z" fill="#ffb074" opacity=".61"/>
    <path d="M4 20V12L12 4H23ZM105 60H116L124 52V44Z" fill="#fff5a8"/>""")
    box = emit('box',64,64,"""
    <path fill="url(#gold14)" stroke="#120909" stroke-width="3" d="M3 14L14 3H50L61 14V50L50 61H14L3 50Z"/>
    <path fill="url(#slate)" stroke="#220f05" stroke-width="4" d="M11 18L18 11H46L53 18V46L46 53H18L11 46Z"/>
    <path d="M5 28V15L15 5H28L16 9 9 16Z" fill="#fff7bf"/>""")
    check = emit('check',64,64,"""
    <path fill="url(#sun14)" stroke="#421804" stroke-width="3" d="M6 31L15 22 26 35 54 6 59 12 26 55Z"/>
    <path fill="#fffde1" d="M8 31L15 24 26 39 55 9 26 46Z"/>""")
    clasp = emit('clasp',64,64,"""
    <path fill="url(#gold14)" stroke="#170907" stroke-width="3" d="M32 2L58 17 58 47 32 62 6 47 6 17Z"/>
    <path fill="#331212" d="M32 9L51 21V43L32 55 13 43V21Z"/>
    <path fill="url(#ruby14)" d="M32 12L49 23 46 41 32 51 18 41 15 23Z"/>
    <path fill="#ff995f" d="M32 12L15 23 25 29ZM32 12L42 28 49 23Z"/>
    <path fill="#ffdd95" d="M23 17L25 22 31 23 25 25 23 31 21 25 16 23 21 22Z"/>""")
    ribbon = emit("ribbon",32,64,"""<path d="M2 1H30V62L16 49 2 62Z" fill="url(#red)" stroke="#4b210a" stroke-width="2"/>
    <path d="M5 2V55L16 45 27 55V2" fill="none" stroke="#fed079" stroke-width="2"/>"""
        + '<g transform="translate(4 7) scale(.375)">'+clasp+'</g>')
    emit("spine",32,256,"""<path fill="#22130e" d="M3 0H29V256H3Z"/>
    <path d="M5 0V256M27 0V256" stroke="url(#gold14)" stroke-width="5"/>
    <path d="M13 0V256M18 0V256" stroke="#915838" stroke-width="3"/>""" +
        ''.join(f'<path fill="url(#gold14)" stroke="#1d100b" stroke-width="2" d="M1 {y}h30v12H1Z"/>' for y in (5,22,121,222,239)))
    leaf = """<rect x="2" y="2" width="124" height="124" rx="8" fill="url(#paper)" stroke="#6b381b" stroke-width="4"/>
    <path d="M9 3V125M120 4V124M125 120H9" stroke="#97582d" stroke-width="2" opacity=".68"/>
    <path d="M12 5V121M118 6V121M10 117H118" stroke="#fff1b6" stroke-width="2" opacity=".7"/>"""
    rng = Random(220)
    for _ in range(950):
        x,y = rng.randrange(5,122),rng.randrange(4,124)
        leaf += f'<path stroke="#672c10" stroke-width=".34" opacity=".054" d="M{x} {y}l{rng.randrange(1,4)} .4"/>'
    for a in range(0,360,90):
        leaf += f'<path transform="rotate({a} 64 64)" fill="#84431a" d="M5 25L5 6 28 5 13 10 9 20 16 14 15 19Z"/>'
    emit("paper",128,128,leaf)
    emit("curl",128,128,'<path d="M0 0H128V128H0Z" fill="url(#curl)"/><path d="M62 0H64V128H62Z" fill="#ffedc5" opacity=".63"/>')
    rule = emit("rule",256,32,"""<path d="M1 16L100 13 128 4 156 13 255 16 156 19 128 28 100 19Z" fill="url(#gold14)" stroke="#462314" stroke-width="2"/>"""
        + '<g transform="translate(112 0) scale(.5)">'+clasp+'</g>')
    emit("corner",64,64,"""<path d="M2 2H62L34 11 22 22 11 34 2 62Z" fill="url(#gold14)" stroke="#341803" stroke-width="3"/>
    <path d="M6 6H39L18 12 6 39Z" fill="#fff2ae"/>""" + '<g transform="translate(3 3) scale(.32)">'+clasp+'</g>')

    # Static proof of the window furniture, independent of in-game fonts and scale.
    def source(name):
        return art[name].split("</defs>")[-1]

    # The tracker supplies the shared metal gradients as well as the frame.
    common = art["track_frame"].split("</defs>", 2)[1] + "</defs>"
    def window(x, scene, title):
        body = f'<rect x="{x}" width="524" height="336" fill="#171310"/>'
        body += slices(source("track_frame"),x,0,524,336,21)
        body += place(scene,x+10,10,504,39,1024,64)
        body += place(crest,x+16,14,62,31,256,128)
        body += label(x+84,36,title,18,"ffe0a2",True)
        body += place(button,x+480,19,24,22,128,64)+label(x+492,35,"×",16,"ffde86",False,"middle")
        body += place(source("book_spine"),x+154,54,8,267,32,256)
        return body

    proof = '<rect width="1064" height="336" fill="#0c0a08"/>'
    proof += window(0,forge,"Einstellungen") + window(540,crossing,"Tagebuch")
    for x,heading,items in [(0,"QUESTMASTER",["Allgemein","Darstellung","Tracker","Navigation","Karte","Tagebuch"]),
                            (540,"KAPITEL",["Geschichte","Tage","Menschen","Begegnungen"])]:
        proof += label(x+23,77,heading,10,"e8b968")
        for i,name in enumerate(items):
            y = 88 + 36*i
            active = (i == (2 if x == 0 else 1))
            if active:
                proof += slices(tab,x+15,y,137,32,12,True,edge=32)
                proof += place(ribbon,x+17,y+2,12,26,32,64)
            glyph = ["classic_explore","classic_use","classic_kill","classic_escort","classic_collect","classic_talk"][i]
            proof += place(source(glyph),x+31,y+5,22,22)
            proof += label(x+58,y+21,name,12,"ffdf88" if active else "e5d6bd")
    proof += slices(source("book_case"),171,61,335,211,12)
    proof += slices(source("track_chapter"),175,65,327,29,12,True)
    proof += place(clasp,185,69,20,20)+label(213,84,"Tracker",14,"ffdb76",True)
    proof += place(box,470,69,21,21)+label(480,84,"−",13,"ffe8a8",False,"middle")
    for i,name in enumerate(["Queststufe anzeigen","Entfernung anzeigen","Animationen"]):
        y = 105 + i*31
        proof += label(190,y+15,name,13)
        proof += place(box,468,y-2,23,23)+place(check,469,y-2,22,22)
    proof += label(190,219,"Schriftgröße",13)+label(486,219,"12",13,"ffda72",False,"end")
    proof += place(source("track_groove"),190,232,299,9,256,32)
    proof += '<rect x="194" y="235" width="147" height="3" fill="#ebab40"/>'
    proof += place(clasp,331,226,21,21)
    proof += place(button,377,282,128,28,128,64)+label(441,301,"Zurücksetzen",13,"ffdb78",True,"middle")
    proof += slices(leaf,711,61,335,250,16)
    proof += slices(source("track_chapter"),716,66,325,41,15,True)
    proof += place(source("classic_explore"),727,72,29,29)
    proof += label(765,91,"Westfall",17,"ffda72",True)
    proof += place(button,942,74,87,25,128,64)+label(985,91,"Notiz",13,"ffdf8a",True,"middle")
    proof += place(rule,812,101,132,14,256,32)
    proof += '<g opacity=".11">'+place(art["track_rose"],907,158,115,115,128,128)+'</g>'
    proof += label(739,143,"Ein Tag in Westfall",17,"562b13",True)
    for i,line in enumerate(["Heute führte mich der Weg von","Sturmwind bis zu den Feldern","von Westfall."]):
        proof += label(739,171+21*i,line,14,"3a1c0c",True)
    proof += label(739,248,"Meine Notiz",13,"723817",True)
    proof += label(879,292,"1 / 12",13,"562b13",True,"middle")
    for x,t in [(814,"‹"),(944,"›")]:
        proof += place(button,x-17,273,34,25,128,64)+label(x,291,t,21,"ffdb78",False,"middle")
    svg = f'<svg xmlns="http://www.w3.org/2000/svg" width="1064" height="336">{defs}{common}{proof}</svg>'
    Path(__file__).with_suffix(".png").write_bytes(cairosvg.svg2png(bytestring=svg.encode(), scale=1.25))
