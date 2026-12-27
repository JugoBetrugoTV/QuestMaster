// Run with node .github/art/tracker.mjs from the repository root.
// Plain 32-bit BGRA TGA, bottom-up. The outer quarter of a tile is its cap.
import { writeFileSync } from 'node:fs'
function paint(save) {
  function draw(name, width, height, fn) {
    const file = new Uint8Array(18 + width * height * 4)
    file.set([2], 2)
    file.set([width & 255, width >> 8, height & 255, height >> 8, 32, 8], 12)
    for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
      const col = [0, 0, 0, 0]
      for (let j = 0; j < 4; j++) for (let i = 0; i < 4; i++) {
        const c = fn(x + (i + .5) / 4, y + (j + .5) / 4)
        if (!c) continue
        for (let k = 0; k < 3; k++) col[2-k] += c[k] * c[3]
        col[3] += c[3]
      }
      if (!col[3]) continue
      for (let k = 0; k < 3; k++) col[k] /= col[3]
      col[3] /= 16
      file.set(col.map(Math.round), 18 + 4 * (x + (height - 1 - y) * width))
    }
    save('classic_' + name, file)
  }
  // Pixel coordinates on a supersampled grid. All surfaces are original.
  const clamp = x => Math.min(1, Math.max(0, x))
  const rgb = (r,g,b,a=255) => [r,g,b,a].map(c => clamp(c/255)*255)
  const grain = (x,y) => {
    const v = Math.sin(Math.floor(x)*12.9898 + Math.floor(y)*78.233) * 43758.5453
    return v - Math.floor(v) - .5
  }
  const noise = (x,y) => grain(x,y)*16 + grain(x/3,y/3)*7 + 4*Math.sin(x*.26+3*Math.sin(y*.14))
  const brass = (v, a) => rgb(v, v*.77 - 7, v*.44 - 5, a)
  function stud(x,y,r) {
    const d = Math.hypot(x,y) / r
    return d > 1 ? null : d > .79 ? brass(31) : brass(180 - 90*(x+y)/r - 52*d)
  }

  draw('hide',128,128,(x,y) => {
    const a = Math.min(x,128-x), b = Math.min(y,128-y)
    if (a+b<10) return
    const v = 26 + noise(x,y)*.56 + 2*Math.sin(x*.29+y*.53) + 2*Math.cos(y*.18)
    return rgb(v+3,v*.84,v*.65)
  })
  // Brass moulding over blackened steel, with four reinforced mitres.
  draw('frame',128,128,(x,y) => {
    const a = Math.min(x,128-x), b = Math.min(y,128-y)
    const d = Math.min(a,b,(a+b-10)*.707)
    if (d < 0 || d > 18) return
    const lit = (a < b ? x : y) < 64
    const n = noise(x,y)
    if (a+b < 37 && d>2) {
      const pin = stud(a-14,b-14,6)
      if (pin) return pin
      if (a+b>34) return brass(50)
      if (a+b>32) return brass(198+n)
      if (a+b<16) return brass(223+n)
      return brass(116 + n + 38*Math.sin((a+b)*.31))
    }
    if (d < 1.8) return brass(26)
    if (d < 4) return brass((lit ? 242 : 153)+n)
    if (d < 6) return brass((lit ? 136 : 90)+n)
    if (d < 7.8) return brass(33)
    if (d < 12.5) {
      const v = (lit ? 117 : 72) - 11*(d-8) + n
      return rgb(v+5,v+2,v-5)
    }
    if (d < 14) return brass(38)
    if (d < 16) return brass((lit ? 157 : 211)+n)
    return brass(25)
  })
  draw('title',128,64,(x,y) => {
    const d = Math.min(y,64-y)
    if (d<2) return brass(25)
    if (d<4) return brass(y<32 ? 196 : 139)
    const grainLine = Math.sin(.88*y + 2*Math.sin(x*.09+y*.35))
    const v = 76 - y*.73 + grainLine*6 + noise(x,y)
    return rgb(v*1.17,v*.48,v*.32)
  })
  draw('zone',128,32,(x,y) => {
    const edge = Math.min(x,128-x)
    if (edge < 3) return
    const a = 255*clamp((edge-2)/18)
    if (y<1.3 || y>30.8) return brass(y<16 ? 149 : 82,a)
    const v = 62 - y*.87 + noise(x,y)*.57
    return rgb(v*1.11,v*.85,v*.55,a)
  })
  // Worn edges and fibres in the inner quest sheet.
  draw('paper',128,128,(x,y) => {
    const u = Math.min(x,128-x), v = Math.min(y,128-y)
    const d = Math.min(u,v,(u+v-9)*.707)
    const n = noise(x,y)
    if (d<1) return
    if (d<4) return brass(56+n)
    if (d<6) return brass(198+n)
    if (d<7.7) return brass(102+n)
    const stain = 82*Math.exp(-(d-7)/9)
    const p = 231 + n + (Math.sin(x*.07 + y*.13)+Math.sin(y*.21))*4 - stain
    return rgb(p,p*.835-2,p*.57-6)
  })
  draw('button',128,64,(x,y) => {
    const u = Math.min(x,128-x), v = Math.min(y,64-y)
    const d = Math.min(u,v,(u+v-7)*.707)
    if (d<0) return
    const n = noise(x,y)
    const light = (u<v ? x<64 : y<32)
    if (d<2.5) return brass(24)
    if (d<5.7) return brass((light ? 241 : 130)+n)
    if (d<8.5) return brass((light ? 123 : 74)+n)
    if (d<11) return brass(32)
    if (d<13) return rgb(light ? 231 : 61,light ? 88 : 12,13)
    const red = 161 - y*1.1 + n
    return rgb(red, red*.19, red*.115)
  })
  // Enamel quest medallion. Also used beside the destination.
  draw('seal',64,64,(x,y) => {
    const d = Math.hypot(x-32,y-32)
    if (d>31) return
    const n = noise(x,y)
    if (d>29 || (d<25 && d>23)) return brass(33)
    if (d>25) return brass(199+55*Math.cos((x+y)*.09)+n)
    const stem = (y>11 && y<39 && Math.abs(x-32)<7-(y-11)*.157)
    if (stem || Math.hypot(x-32,y-46)<5) return rgb(255,235-y*.78,101-y*1.6)
    return rgb(161-d*3+n,40-d+n*.5,19)
  })
  draw('fold',64,64,(x,y) => {
    const d = Math.min(x,y,64-x,64-y)
    if (d<2) return
    if (d<5) return brass(29)
    if (d<11) return brass((x+y<64 ? 223 : 163)+noise(x,y))
    return rgb(44,29,18)
  })
  // Settings groups and edit fields. The inner lip faces the light on
  // recessed fields, while the raised panels catch light at the top.
  for (const recessed of [false,true]) {
    draw(recessed ? 'field' : 'panel',128,128,(x,y) => {
      const u = Math.min(x,128-x), v = Math.min(y,128-y)
      const d = Math.min(u,v,(u+v-9)*.707)
      if (d<0) return
      const n = noise(x,y)
      const lit = (u<v ? x : y) < 64
      if (d<3) return brass(20)
      if (d<7) return brass(((lit !== recessed) ? 177 : 101)+n)
      if (d<10) return brass(40+n)
      const t = (recessed ? 18 : 44) + n*.39 + 4*Math.sin(y*.08)
      return rgb(t+4,t*.84,t*.64)
    })
  }
  draw('check',64,64,(x,y) => {
    const d = Math.min(Math.hypot(x-22,y-45),
      Math.abs(1.33*(x-22)-y+45)/1.66)
    const first = x>=6 && x<=26 && d<5
    const second = x>=18 && x<=59 && Math.abs((x-22)*1.12+y-45)<8-(x-22)*.13
    if (first || second) return rgb(255,255-y*1.4,148-y*2)
  })
  draw('thumb',64,64,(x,y) => {
    const r = Math.abs(x-32)+Math.abs(y-32)
    if (r>31) return
    if (r>27) return brass(22)
    if (r>16) return brass(249-y*2+noise(x,y))
    if (r>13) return brass(64)
    return rgb(252-y*2,74-y,56-y*.6)
  })
  draw('ribbon',32,64,(x,y) => {
    if (x<2 || x>30 || y>47+Math.abs(x-16)) return
    if (y<6 || Math.min(x,32-x)<5 || y>43+Math.abs(x-16)) return brass(221-y*.8)
    const gem = stud(x-16,y-14,6)
    return gem || rgb(115+noise(x,y)+x,18,14)
  })
}
paint((name, data) => writeFileSync('Media/Astral/' + name + '.tga', data))
