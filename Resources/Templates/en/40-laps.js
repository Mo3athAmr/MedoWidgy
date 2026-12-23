/*{"id":"laps","name":"Pitch Laps","summary":"How many laps of a full football pitch you walked today","symbol":"sportscourt.fill","category":"رياضة","sizes":["small","medium","large","extraLarge"],"hosts":[],"device":["health"],"refresh":15,"step":0,"options":[]}*/
const LAP = 0.346; // محيط ملعب 105 × 68 متر
function load() { return device.health(); }
function sample(ctx) { const v = [3.1, 5.4, 4.2, 6.8, 2.2, 5, 3.9]; return { today: { km: 3.9, steps: 5210 }, days: v.map((km, i) => ({ at: ctx.now - (6 - i) * 86400000, km, steps: km * 1350 })) }; }
function render(ctx) {
  const d = ctx.data, ink = '#0C2B1C', sub = '#3D6B4F', bg = '#D9F2C4', km = d && d.today && d.today.km, f = ctx.family;
  if (km === undefined || km === null || !d) return { background: bg, content: device.off(ctx, 'health', 'Pitch laps', { ink, sub }) };
  const laps = km / LAP, week = (d.days || []).slice(-7).filter(x => x.km), best = Math.max(...week.map(x => x.km), km);
  const art = (b) => {
    const m = f === 'small' ? 15 : 20, W = b.w - m * 2, H = Math.min(b.h - m * 1.5, W * 0.62), x = b.x + m, y = b.y + (b.h - H) / 2, s = H, per = 2 * (W + H), q = (laps % 1) * per, pt = q < W ? [x + W - q, y] : q < W + H ? [x, y + q - W] : q < 2 * W + H ? [x + q - W - H, y + H] : [x + W, y + H - (q - 2 * W - H)], c = x + W / 2, stripes = Array.from({ length: 4 }, (_, i) => draw.rect(x + (i * 2 + 1) * W / 8, y, W / 8, H)).join('');
    return [{ d: draw.rect(x - 9, y - 9, W + 18, H + 18, 12), fill: '#E9574A' }, { d: draw.rect(x, y, W, H, 3), fill: '#39A35B' }, { d: stripes, fill: '#44B268' }, { d: draw.rect(x + 5, y + 5, W - 10, H - 10) + draw.line(c, y + 5, c, y + H - 5) + draw.circle(c, y + H / 2, s * 0.16) + draw.rect(x + 5, y + H * 0.26, W * 0.13, H * 0.48) + draw.rect(x + W - 5 - W * 0.13, y + H * 0.26, W * 0.13, H * 0.48), stroke: 'white/0.9', lineWidth: 1.6 }, { d: draw.rect(x - 4.5, y - 4.5, W + 9, H + 9, 8), stroke: 'white/0.5', lineWidth: 1, dash: [4, 5] }, { d: draw.circle(pt[0], pt[1], 9.5), fill: 'white' }, { d: draw.circle(pt[0], pt[1], 6.5), fill: '#FFC928' }];
  };
  const n = (x) => fmt.number(x, { maximumFractionDigits: x < 10 ? 1 : 0 });
  return layout.scene(ctx, { bg, ink, sub, accent: '#2E8B4B', place: 'bottom', art, hero: n(laps), design: 'rounded', heroSize: f === 'small' ? 0.8 : 0.9, label: 'Pitch Laps', note: n(km) + ' km today', stats: [{ v: n(km), t: 'km' }, { v: fmt.number(d.today.steps || 0, { maximumFractionDigits: 0 }), t: 'steps' }, { v: n(best / LAP), t: 'Best day' }], action: f === 'small' ? null : layout.round('refresh', 'arrow.clockwise', '#2E8B4B', 'white', 34),
    rowsTitle: 'Your days', maxRows: 4, rows: week.slice(0, -1).reverse().map(x => ({ t: fmt.weekday(x.at), v: n(x.km / LAP) + ' laps' })) });
}
