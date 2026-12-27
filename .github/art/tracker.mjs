// Run with node .github/art/tracker.mjs from the repository root.
// Plain 32-bit BGRA TGA, bottom-up. The outer quarter of a tile is its cap.
import { writeFileSync } from 'node:fs'
function paint(save) {
  function draw(name, fn) {
    const n = 64, file = new Uint8Array(18 + n * n * 4)
    file.set([2], 2)
    file.set([n, 0, n, 0, 32, 8], 12)
    for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) {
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
      file.set(col.map(Math.round), 18 + 4 * (x + (63 - y) * 64))
    }
    save('ios_' + name, file)
  }
  const white = [255, 255, 255, 255]
  for (const style of ['sheet', 'rim', 'focus', 'dock']) {
    draw(style, (x, y) => {
      const a = Math.max(0, Math.abs(x-32) - 16), b = Math.max(0, Math.abs(y-32) - 16)
      const d = 16 - (a ** 2.45 + b ** 2.45) ** (1 / 2.45)
      if (d < .5) return
      if (style === 'sheet') return white
      if (style === 'rim') return d < 1.65 ? [255,255,255,245 - 2*y] : null
      const t = 1 - y / 64
      if (style === 'dock') return d < 1.4 ? [147,154,175,125] : [37+21*t,38+21*t,44+23*t,239]
      return d < 1.5 ? [102,175,255,150] : [18+10*t,35+25*t,66+38*t,255]
    })
  }
  const stroke = (x, y, a, b, u, v, r = 2.7) => {
    const dx = u-a, dy = v-b
    const t = Math.max(0, Math.min(1, ((x-a)*dx+(y-b)*dy) / (dx*dx+dy*dy)))
    return Math.hypot(x-a-dx*t, y-b-dy*t) < r
  }
  draw('book', (x,y) => {
    const u = Math.abs(x-32), v = y + 5*(1-((u-15)/15)**2)
    return (u < 27 && v > 15 && v < 57 && (u < 2.5 || u > 22 || v < 20 || v > 52)) && white
  })
  draw('more', (x,y) => [-17,0,17].some(z => Math.hypot(x-32-z,y-32)<4.6) && white)
  draw('filters', (x,y) => [14,32,50].some((v,i) => {
    const d = Math.hypot(x-[22,43,27][i], y-v)
    return d >= 3.6 && (d < 8 || stroke(x,y,7,v,57,v,2.4))
  }) && white)
  draw('gear', (x,y) => {
    const d = Math.hypot(x-32,y-32), angle = Math.atan2(y-32,x-32)
    return ((d > 7 && d < 12) || (d > 17 && d < (Math.cos(8*angle) > .3 ? 28 : 22))) && white
  })
  draw('location', (x,y) => (x < 58 && y > 6 &&
    (stroke(x,y,9,27,54,10) || stroke(x,y,54,10,37,55) ||
     stroke(x,y,37,55,31,33) || stroke(x,y,31,33,9,27))) && white)
}
paint((name, data) => writeFileSync('Media/Astral/' + name + '.tga', data))
