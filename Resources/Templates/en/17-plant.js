/*{"id":"plant","name":"My Plant","summary":"Water it every day and it grows with you","symbol":"leaf.fill","category":"يومي","sizes":["small","medium","large","extraLarge"],"hosts":[],"refresh":120,"step":0,"options":[{"key":"name","label":"Plant's name","type":"text","default":"Basil"}]}*/
const dayKey = (ms) => fmt.date(ms, { locale: 'en-CA', year: 'numeric', month: '2-digit', day: '2-digit' });
function onAction(ctx) { const k = dayKey(ctx.now); return ctx.state.last === k ? ctx.state : { last: k, at: ctx.now, days: (ctx.state.days || 0) + 1 }; }
function render(ctx) {
  const days = ctx.sample ? 9 : ctx.state.days || 0, today = ctx.sample || ctx.state.last === dayKey(ctx.now), dry = !ctx.sample && ctx.state.at ? Math.max(0, fmt.dayDiff(ctx.now, 0) - fmt.dayDiff(ctx.state.at, 0) - 1) : 0;
  const w = ctx.width, h = ctx.height, wide = ctx.family === 'medium', full = ctx.family === 'extraLarge', big = full || ctx.family === 'large', Z = full ? 2 : big ? 1.55 : 1, foot = full ? 108 : big ? 14 : 0, cx = big ? w * 0.4 : wide ? w * 0.26 : w * 0.34, base = h - foot - 44 * Z, grow = Math.min(1, days / 14), tall = (base - (big ? h * 0.2 : 30)) * (0.22 + 0.78 * grow), lean = Math.min(dry, 4) * 9;
  const leafC = dry > 1 ? ['#B9A24A', '#94803A'] : ['#3FA35B', '#2C7F47'], pt = (k) => [cx + lean * k * k + Math.sin(k * 5) * 4, base - tall * k];
  const stem = draw.smooth([0, 0.2, 0.4, 0.6, 0.8, 1].map(pt)), n = 1 + Math.min(9, Math.round(days * 0.7)), leaves = [[], []];
  for (let i = 0; i < n; i++) { const k = n === 1 ? 1 : 0.22 + 0.78 * i / (n - 1), [x, y] = pt(k), s = i % 2 ? 1 : -1, L = Z * (30 - 13 * k) * (0.55 + 0.45 * grow), dy = dry > 1 ? 9 : -L * 0.55; leaves[i % 2].push(`M${x} ${y}C${x + s * L * 0.2} ${y + dy * 1.5} ${x + s * L * 0.8} ${y + dy * 1.6} ${x + s * L} ${y + dy}C${x + s * L * 0.9} ${y + dy * 0.1 + 5} ${x + s * L * 0.4} ${y + 5} ${x} ${y}Z`); }
  const top = pt(1), bloom = days >= 7 && dry < 2 ? [{ d: Array.from({ length: 6 }, (_, i) => { const p = draw.at(top[0], top[1] - 3, 7 * Z, i * 60); return draw.circle(p[0], p[1], 5.2 * Z); }).join(''), fill: '#FF7A6B' }, { d: draw.circle(top[0], top[1] - 3, 4.6 * Z), fill: '#FFD75E' }] : [];
  const low = h - foot, pot = `M${cx - 25 * Z} ${base + 4}H${cx + 25 * Z}L${cx + 19 * Z} ${low - 8}Q${cx + 18 * Z} ${low - 5} ${cx + 15 * Z} ${low - 5}H${cx - 15 * Z}Q${cx - 18 * Z} ${low - 5} ${cx - 19 * Z} ${low - 8}Z`;
  const backdrop = ui.canvas(w, h, [{ d: draw.circle(cx, big ? low * 0.55 : h * 0.46, big ? Math.min(w * 0.47, low * 0.42) : h * 0.4), fill: '#FFE3C7' }, { d: draw.rect(0, low - 12, w, 12 + foot), fill: '#E9B78F' }, { d: stem, stroke: leafC[1], lineWidth: 3.4 * Z, cap: 'round' }, { d: leaves[0].join(''), fill: leafC[0] }, { d: leaves[1].join(''), fill: leafC[1] }, bloom, { d: pot, fill: '#C65D3B' }, { d: draw.rect(cx - 29 * Z, base - 4, 58 * Z, 11 * Z, 3 * Z), fill: '#DB7450' }]);
  const ink = '#5A2A1B', mood = days === 0 ? 'Plant it' : dry > 1 ? 'Thirsty' : today ? 'Watered' : 'Waiting for water';
  const btn = ui.tap('water', ui.sym(today ? 'checkmark' : 'drop.fill', 17, { weight: 'bold', color: 'white', width: 40, height: 40, anchor: 'center', background: today ? '#3FA35B' : '#2D8FC4', radius: 20 }));
  const words = ui.v([ui.text(ctx.options.name, wide ? 24 : 15, { font: 'Tajawal-Bold', color: ink, maxWidth: wide ? 170 : 70 }), ui.text(mood, 12, { color: ink, opacity: 0.8 })]);
  if (big) {
    const age = days ? 'Age ' + plural(days, ['day', '2 days', 'days', 'day']) : 'First watering', drop = ui.tap('water', ui.sym(today ? 'checkmark' : 'drop.fill', 25, { weight: 'bold', color: 'white', width: 62, height: 62, anchor: 'center', background: today ? '#3FA35B' : '#2D8FC4', radius: 31 }));
    const head = ui.h([ui.v([ui.text(ctx.options.name, full ? 36 : 28, { font: 'Tajawal-Bold', color: ink, maxWidth: w - 120 }), ui.text(mood + ', ' + age, 15, { color: ink, opacity: 0.8 })], { spacing: 0 }), ui.gap(), drop], { width: 'fill', align: 'top' });
    if (!full) return { background: '#FBD1A9', backdrop, padding: { top: 18, h: 20, bottom: 24 }, content: ui.v([head, ui.gap()], { height: 'fill', width: 'fill' }) };
    const goals = [[1, 'Seed', 'circle.fill'], [4, 'Leaf', 'leaf.fill'], [7, 'Flower', 'camera.macro'], [14, 'Bush', 'tree.fill']], next = goals.find(g => days < g[0]);
    const step = ([d, name, icon]) => ui.v([ui.sym(icon, 17, { color: days >= d ? 'white' : ink + '80', width: 36, height: 36, anchor: 'center', background: days >= d ? '#3FA35B' : 'white/0.45', radius: 18 }), ui.text(name, 12, { font: 'Tajawal-Bold', color: ink, opacity: days >= d ? 1 : 0.65 })], { align: 'center', width: 'fill', anchor: 'center', spacing: 3 });
    return { background: '#FBD1A9', backdrop, padding: { top: 20, h: 22, bottom: 14 }, content: ui.v([head, ui.gap(), ui.text(next ? 'Left: ' + plural(next[0] - days, ['watering', '2 waterings', 'waterings', 'watering']) + ' until it becomes: ' + next[1] : 'Fully grown', 14, { font: 'Tajawal-Bold', color: ink, height: 24 }), ui.h(goals.map(step), { width: 'fill' })], { height: 'fill', width: 'fill' }) };
  }
  if (!wide) return { background: '#FBD1A9', backdrop, padding: { top: 13, h: 13, bottom: 20 }, content: ui.v([words, ui.gap(), btn], { height: 'fill' }) };
  return { background: '#FBD1A9', backdrop, padding: { top: 18, h: 20, bottom: 24 }, content: ui.v([words, ui.gap(), ui.h([btn, ui.text(days ? 'Age ' + plural(days, ['day', '2 days', 'days', 'day']) : 'First watering', 14, { weight: 'semibold', color: ink })], { spacing: 10 })], { height: 'fill' }) };
}

const __draw = render;
render = (ctx) => { const t = __draw(ctx); if (t && t.backdrop && (false || ["small","medium"].includes(ctx.family))) t.backdrop.mirror = true; return t; };
