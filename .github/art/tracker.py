"""Original QuestMaster tracker artwork. Built by astral.py, no downloaded art."""
from pathlib import Path
from random import Random

import cairosvg


def gradient(name, colors):
    return f'<linearGradient id="{name}" x2="0" y2="1">' + ''.join(
        f'<stop offset="{i/(len(colors)-1):.3f}" stop-color="#{c}"/>'
        for i, c in enumerate(colors)) + '</linearGradient>'


def build(draw, metal, crest, kinds):
    rng = Random(341)
    defs = metal + '<defs>' + ''.join([
        gradient("brass", ["fff7c0", "db9a40", "67300f", "ffc86b", "8e4518", "351b0d"]),
        gradient("iron", ["566478", "273647", "152433", "111621", "26313d"]),
        gradient("dusk", ["210f21", "702331", "d4542b", "ffbc53", "ce6a2c"]),
        gradient("vellum", ["ba7a38", "eabe7b", "f9d99d", "f4cf90", "d49a54"]),
        gradient("wax", ["f04822", "a71e0c", "4f0e07"]),
        gradient("jade", ["387363", "18392e", "0e1e17"]),
        gradient("amber", ["64391a", "3e2715", "261a10"]),
    ]) + """
    <radialGradient id="sunset"><stop stop-color="#fff5a9"/><stop offset="1" stop-color="#ffad52" stop-opacity="0"/></radialGradient>
    <linearGradient id="shade"><stop stop-color="#160d12"/><stop offset=".49" stop-color="#270f14" stop-opacity=".88"/>
    <stop offset=".60" stop-color="#541b15" stop-opacity=".14"/><stop offset=".73" stop-color="#1b0c14" stop-opacity=".68"/>
    <stop offset="1" stop-color="#1c090e"/></linearGradient></defs>"""

    # The central keep stays on the horizon as the two sides are cropped.
    sky = """<rect width="1024" height="128" fill="url(#dusk)"/>
    <ellipse cx="650" cy="69" rx="206" ry="97" fill="url(#sunset)"/>
    <circle cx="652" cy="56" r="28" fill="#ffefac"/>"""
    for _ in range(90):
        x, y = rng.randrange(1024), rng.randrange(7, 45)
        sky += f'<circle cx="{x}" cy="{y}" r="{rng.choice([.6,1,1.4])}" fill="#ffedbd" opacity=".8"/>'
    for _ in range(25):
        x, y = rng.randrange(1024), rng.randrange(20, 72)
        sky += f'<path d="M{x} {y}l-62 3 35 -5 19 1 11 -3 55 5Z" fill="#ffbf83" opacity=".22"/>'
    for base, color in [(53, "9e4333"), (71, "612836"), (91, "321829")]:
        peaks = []
        for x in range(-32, 1100, 68):
            y = base + rng.randint(-27, 16)
            peaks.extend([(x,y), (x+12,y+11), (x+18,y+9), (x+42,y+32)])
        sky += '<polygon points="0,128 ' + ' '.join(f'{x},{y}' for x,y in peaks) + f' 1024,128" fill="#{color}"/>'
    sky += """<g transform="translate(100 0)"><path fill="#201224" d="M347 128L427 98 466 98 485 65 520 65 532 84 571 98 625 128Z"/>
    <path d="M494 31V6Q506 1 522 7L515 10 521 14 496 12V31Z" fill="#461623"/>
    <path d="M437 36q7 -2 12 4q4 -7 11 -7l-10 11ZM421 49l8 3 7 -6 -6 10Z" fill="#31152a"/>"""
    for x, y, w in [(494,15,12),(473,43,9),(516,36,9),(531,56,6)]:
        sky += f"""<g transform="translate({x} {y})"><path fill="#21131f" d="M0 0L{w+3} 25H{w}V63H{-w}V25H{-w-3}Z"/>
        <path fill="#79302a" d="M0 0L{w+3} 25H4Z"/>
        <path fill="#ed9849" d="M-4 30h2v7h-2ZM2 30h2v7H2ZM-1 44h3v5h-3Z"/></g>"""
    sky += "</g>"
    for x in range(0,1024,6):
        h = rng.randint(8, 34)
        sky += f'<path fill="#160f18" d="M{x} {128-h}l5 {h*.65}h-2l5 {h*.35}h-16l5 -{h*.35}h-2Z"/>'
    sky += """<rect width="1024" height="128" fill="url(#shade)"/>
    <path fill="#0c0709" d="M0 0H1024V8H0ZM0 118H1024V128H0Z"/>
    <path fill="#d29542" d="M0 2H1024V5H0ZM0 120H1024V123H0Z"/>
    <path fill="#ffdfa1" d="M417 121L501 119 512 112 523 119 607 121 522 123 512 128 502 123Z"/>"""
    draw("track_dusk",1024,128,defs+sky)

    # The filigree stays in the outer quarter of the nine-slice frame.
    corner = """<path d="M0 29V10L10 0H29V15L24 16 19 20 15 26V29Z" fill="url(#gold14)" stroke="#170904" stroke-width="2"/>
    <path d="M3 26V11L11 3H27V11L21 13 13 21 11 27H3Z" fill="#261818"/>
    <path d="M4 23Q12 20 10 11Q16 15 23 5L29 6Q22 12 16 16L7 28Z" fill="url(#sun14)"/>
    <path d="M5 10L11 4 18 10 11 18Z" fill="url(#ruby14)" stroke="#ffcd65" stroke-width="2"/>
    <path d="M7 10L11 6V10Z" fill="#fffdb7"/>"""
    frame = """<path d="M2 12L12 2H116L126 12V116L116 126H12L2 116Z" fill="none" stroke="#0f0909" stroke-width="4"/>
    <rect x="4" y="4" width="120" height="120" rx="10" fill="none" stroke="url(#gold14)" stroke-width="4"/>
    <rect x="9" y="9" width="110" height="110" rx="9" fill="none" stroke="url(#iron)" stroke-width="7"/>
    <rect x="13" y="13" width="102" height="102" rx="5" fill="none" stroke="#bf843d" stroke-width="2"/>"""
    frame += ''.join(f'<g transform="rotate({a} 64 64)">{corner}</g>' for a in range(0,360,90))
    draw("track_frame",128,128,defs+frame)
    chapter = """<path d="M1 13L13 1H243L255 13V51L243 63H13L1 51Z" fill="url(#iron)" stroke="#090809" stroke-width="2"/>
    <path fill="#ba8038" d="M2 13L13 2H243L254 13 242 5H14ZM2 51L14 59H242L254 51 243 62H13Z"/>
    <path fill="#a5a9b5" opacity=".18" d="M5 14L21 8H235L250 14 216 12H40Z"/>"""
    leaf = """<path fill="url(#gold14)" d="M1 13L14 1H53L28 5 15 9 10 19 13 32 10 45 15 55 28 59 53 63H14L1 51Z"/>
    <path d="M12 12L42 9 22 13 14 23ZM12 52L42 55 22 51 14 41Z" fill="#b7813f"/>"""
    chapter += leaf + '<g transform="translate(256 0) scale(-1 1)">' + leaf + '</g>'
    draw("track_chapter",256,64,defs+chapter)
    medal = """<path fill="url(#gold14)" stroke="#190e09" stroke-width="3" d="M3 14L32 3 61 14 56 48 32 62 8 48Z"/>
    <path fill="url(#ruby14)" stroke="#4a2108" stroke-width="3" d="M10 19L32 10 54 19 49 44 32 54 15 44Z"/>
    <path fill="#ffe997" d="M4 14L32 4 59 14 32 9ZM9 48L32 57 32 60Z"/>"""
    draw("track_medal",64,64,defs+medal)
    level = """<path d="M2 16L13 4H83L94 16V32L83 44H13L2 32Z" fill="#0d0a09" stroke="#995c28" stroke-width="3"/>
    <path d="M4 16L14 5H82L92 16 81 8H15Z" fill="#f3c377"/>
    <path d="M6 24L12 18 16 24 12 30ZM80 24L84 18 90 24 84 30Z" fill="#c59046"/>"""
    draw("track_level",128,64,defs+'<g transform="scale(1.33333)">'+level+'</g>')
    for name,color,edge in [('focus','amber','e6ab55'), ('ready','jade','72ad7c')]:
        face = f"""<path d="M3 14L14 3H114L125 14V114L114 125H14L3 114Z" fill="url(#{color})" stroke="#{edge}" stroke-width="3"/>
        <path d="M9 29V16L16 9H29L19 13 13 19ZM119 99V112L112 119H99L109 115 115 109Z" fill="#{edge}"/>"""
        if name == "focus":
            focus = face
        draw("track_"+name,128,128,defs+face)
    paper = """<path d="M2 10L10 2H118L126 10V118L118 126H10L2 118Z" fill="url(#vellum)" stroke="#622f0c" stroke-width="4"/>
    <rect x="8" y="8" width="112" height="112" rx="7" stroke="#8a481c" stroke-width="2" fill="none"/>
    <rect x="11" y="11" width="106" height="106" rx="6" stroke="#ffe8ae" stroke-width="2" fill="none"/>"""
    for angle in range(0,360,90):
        paper += f'<path transform="rotate({angle} 64 64)" d="M7 29L10 9 32 7 20 11 14 18 21 16 16 21 12 18Z" fill="#8f501f"/>'
    for _ in range(440):
        x,y = rng.randrange(5,123),rng.randrange(4,124)
        paper += f'<path d="M{x} {y}l{rng.randrange(1,6)} 1" stroke="#7b350e" opacity=".08"/>'
    draw("track_vellum",128,128,defs+paper)
    compass = """<g stroke="#613514" fill="none"><circle cx="64" cy="64" r="51" stroke-width="2"/>
    <circle cx="64" cy="64" r="45" stroke-width="5" stroke-dasharray="2 5"/></g>"""
    for i in range(8):
        compass += f'<g transform="rotate({45*i} 64 64)"><path fill="#84421a" d="M64 {4 if i%2==0 else 26}L76 49 64 64 52 49Z"/><path fill="#f8d897" d="M64 {10 if i%2==0 else 30}L73 49 64 60Z"/></g>'
    draw("track_rose",128,128,compass)
    groove = """<path d="M1 16L13 1H243L255 16 243 31H13Z" fill="url(#brass)"/>
    <path d="M7 16L15 5H241L249 16 241 27H15Z" fill="#120c0a"/>
    <path d="M14 8H242L240 10H16Z" fill="#925329"/>"""
    draw("track_groove",256,32,defs+groove)
    spark = """<ellipse cx="64" cy="32" rx="64" ry="32" fill="url(#sunset)"/>
    <path fill="#ffb332" d="M13 0L61 24 103 9 78 31 113 58 65 39 21 57 50 32Z"/>
    <path fill="#fffdd5" d="M0 33L57 27 64 1 72 27 128 33 71 38 64 63 58 38Z"/>
    <path fill="white" d="M90 10L93 15 103 17 93 19 90 25 88 19 78 17 88 15Z"/>"""
    draw("track_spark",128,64,defs+spark)

    # Static artwork proof at typical tracker proportions. The live layout,
    # fonts, translated strings and clickable controls are determined by Lua.
    def place(body, x, y, w, h, vw=64, vh=64):
        return f'<g transform="translate({x} {y}) scale({w/vw} {h/vh})">{body}</g>'

    def slices(body, x, y, w, h, cap, band=False, groove=False):
        vw, vh = (256,32 if groove else 64) if band else (128,128)
        def cuts(span, src):
            q = 24 if groove else src/4
            return [(0,cap,0,q),(cap,span-2*cap,q,src-2*q),(span-cap,cap,src-q,q)]
        rows = [(0,h,0,vh)] if band else cuts(h,vh)
        parts = []
        for i,a,u,c in cuts(w,vw):
            for j,b,v,d in rows:
                key = f"cut{x+i}_{y+j}"
                parts.append(f'<clipPath id="{key}"><rect x="{x+i}" y="{y+j}" width="{a}" height="{b}"/></clipPath>'
                             f'<g clip-path="url(#{key})"><g transform="translate({x+i} {y+j}) scale({a/c} {b/d}) translate({-u} {-v})">{body}</g></g>')
        return ''.join(parts)

    def label(x,y,text,size=13,color="f1e7cd",serif=False,anchor="start"):
        face = "DejaVu Serif" if serif else "DejaVu Sans"
        return f'<text x="{x}" y="{y}" text-anchor="{anchor}" font-family="{face}" font-size="{size}" fill="#{color}">{text}</text>'

    proof = '<rect width="540" height="366" fill="#171310"/>'
    proof += slices(frame,0,0,540,366,24)
    proof += '<clipPath id="crop"><rect x="12" y="12" width="516" height="46"/></clipPath>'
    proof += '<g clip-path="url(#crop)">'+place(sky,12,12,516,46,1024,128)+'</g>'
    proof += place(crest,16,16,74,37,256,128)
    proof += label(94,41,"QuestMaster",21,"ffe1a0",True)+label(251,40,"20/40",13)
    for i,k in enumerate(("explore","collect","talk","escort")):
        proof += place(kinds[k],404+30*i,23,21,21)
    proof += label(24,81,"Guide",15,"ffce65",True)+label(80,81,"1/12",11,"d9b78c")
    for x,t,c in [(230,"Abgeben 7","8fdc91"),(330,"In Arbeit 13","fbd670"),(429,"Annehmen 8","92c1ff")]:
        proof += f'<rect x="{x}" y="73" width="6" height="6" fill="#{c}"/>'+label(x+10,80,t,11)
    proof += slices(paper,19,91,502,64,15)
    proof += '<g opacity=".17">'+place(compass,242,95,56,56,128,128)+'</g>'
    proof += place(kinds["talk"],33,100,21,21)
    proof += label(60,116,"Aufseher Thelwater",16,"31190e",True)+label(304,116,"157 m",13,"673414")
    proof += label(60,137,"Kopf von Bazil Thredd",13,"431d09")
    proof += '<rect x="363" y="107" rx="4" width="138" height="31" fill="url(#wax)" stroke="#532306" stroke-width="3"/>'
    proof += label(432,128,"Navigieren",15,"fff3a4",True,"middle")
    proof += label(26,176,"Danach    Lesezimmer",12,"d9b78c")
    for y,zone,number,kind,lv,name,shade,dist in [(187,"Westfall",1,"kill",14,"Die Volksmiliz","80e677","1,8 km"),
            (249,"Sturmwind",3,"collect",15,"Ein bescheidener Anfang","8ce87e","1,9 km")]:
        proof += slices(chapter,17,y,506,26,12,True)
        proof += label(28,y+18,"−",14,"ffe89c")+label(47,y+18,zone,14,"ffda77",True)
        proof += place(medal,493,y+1,24,24)+label(505,y+17,str(number),12,"fff2b7",False,"middle")
        if y == 187:
            proof += slices(focus,18,y+28,504,31,9)
            proof += label(412,y+48,"2/15",12,"f3d9ac")
        proof += label(28,y+48,"›",16,"ffd579")+place(level,45,y+34,33,17,96,48)
        proof += label(61,y+47,str(lv),11,shade,False,"middle")+place(kinds[kind],83,y+33,19,19)
        proof += label(110,y+48,name,14,shade)+label(505,y+48,dist,12,"edbc80",False,"end")
    proof += label(25,327,"Stufe 20",14,"ffce65",True)+label(112,327,"94%     21,9k / 23,2k",13,"e8d7b6")
    proof += label(509,327,"Abgeben = Stufe 21!",13,"8adc87",False,"end")
    proof += slices(groove,20,335,500,12,9,True,True)
    proof += '<rect x="24" y="338" width="461" height="6" fill="#9460de"/><rect x="485" y="338" width="30" height="6" fill="#6abe75"/>'
    proof += ''.join(f'<path d="M{x} 338v6" stroke="#291430"/>' for x in range(72,512,49))
    proof += place(spark,467,331,36,19,128,64)
    svg = f'<svg xmlns="http://www.w3.org/2000/svg" width="540" height="366">{defs}{proof}</svg>'
    Path(__file__).with_suffix(".png").write_bytes(cairosvg.svg2png(bytestring=svg.encode(), scale=1.5))
