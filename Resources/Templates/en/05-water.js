/*{"id":"water","name":"Water Level","summary":"Each cup raises the waves. Resets every day","symbol":"drop.fill","category":"صحة","sizes":["small","medium","large","extraLarge","circular"],"hosts":[],"refresh":60,"step":0,"options":[{"key":"goal","label":"Daily goal in cups","type":"number","default":8}]}*/
const key = (ctx) => fmt.date(ctx.now, { locale: 'en-CA' , year: 'numeric', month: '2-digit', day: '2-digit' });
const cups = (ctx) => ctx.state.day === key(ctx) ? ctx.state.cups || 0 : 0;
function onAction(ctx) {
  const k = key(ctx), n = Math.max(0, Math.min(30, cups(ctx) + (ctx.action.name === 'add' ? 1 : -1)));
  const log = Object.fromEntries(Object.entries({ ...(ctx.state.log || {}), [k]: n }).sort().slice(-14));
  return { day: k, cups: n, log };
}

function render(ctx) {
  const n = ctx.sample ? 5 : cups(ctx), goal = Math.max(1, +ctx.options.goal || 8), w = ctx.width, h = ctx.height;
  if (ctx.family === 'circular') return { content: { type: 'ring', value: n / goal, lineWidth: 6, color: 'primary', children: [ui.v([ui.sym('drop.fill', 12), ui.text(n, 21, { weight: 'bold' })], { align: 'center' })] } };
  const level = h * (0.93 - 0.72 * Math.min(1, n / goal)), ink = '#073B5C';
  const bubbles = random(n + 3), b = Array.from({ length: Math.min(n * 2, 14) }, () => { const y = level + 26 + bubbles() * (h - level); return draw.circle(bubbles() * w, y, 1.5 + bubbles() * 3); }).join('');
  const backdrop = ui.canvas(w, h, [{ d: draw.wave(w, level - 7, 6, w * 0.8, 0.35, h), fill: '#C3ECF6' }, { d: draw.wave(w, level, 7, w * 0.62, 0, h), fill: '#93DAEF' }, { d: draw.wave(w, level + 16, 6, w * 0.9, 0.6, h), fill: '#66C7E6' }, { d: b, fill: 'white/0.55' }]);
  const btn = (name, icon, size) => ui.tap(name, ui.sym(icon, size * 0.4, { weight: 'bold', color: name === 'add' ? 'white' : ink, width: size, height: size, anchor: 'center', background: name === 'add' ? ink : 'white/0.55', radius: size / 2 }));
  const big = ui.text(n, 60, { weight: 'heavy', color: ink, design: 'rounded', monospacedDigit: true });
  const note = ui.text(n >= goal ? 'All done' : 'of ' + goal + ' cups', 13, { color: ink, weight: 'semibold' });
  const controls = ui.h([btn('add', 'plus', 42), btn('remove', 'minus', 34)], { spacing: 8 });
  if (ctx.family === 'large' || ctx.family === 'extraLarge') {
    const tall = ctx.family === 'extraLarge', left = Math.max(0, goal - n);
    const glass = (on) => ui.canvas(20, 26, [{ d: 'M2 1H18L15.6 23Q15.4 25 13.4 25H6.6Q4.6 25 4.4 23Z', fill: on ? '#2D8FC4' : 'white/0.5', stroke: ink, lineWidth: 1.3 }, on && { d: 'M3.2 8Q6.5 5.6 10 8T16.8 8', stroke: 'white/0.8', lineWidth: 1.4 }], { width: 20, height: 26 });
    const cupsRow = { type: 'grid', columns: Math.min(goal, 8), spacing: 6, rowSpacing: 8, children: Array.from({ length: Math.min(goal, tall ? 24 : 16) }, (_, i) => glass(i < n)) };
    const head = ui.h([ui.v([ui.text(n, tall ? 128 : 96, { weight: 'heavy', color: ink, design: 'rounded', monospacedDigit: true }), ui.text(n >= goal ? 'Done for today' : 'Left: ' + plural(left, ['cup', '2 cups', 'cups', 'cup']), tall ? 19 : 16, { color: ink, weight: 'bold' })], { spacing: tall ? -20 : -15 }), ui.gap(), ui.v([btn('add', 'plus', tall ? 66 : 56), btn('remove', 'minus', 40)], { spacing: 10, align: 'center' })], { width: 'fill', align: 'top' });
    if (!tall) return { background: '#E3F6FB', backdrop, padding: { top: 8, h: 20, bottom: 18 }, content: ui.v([head, ui.gap(), cupsRow], { height: 'fill', width: 'fill' }) };
    const log = ctx.sample ? {} : ctx.state.log || {}, D = 86400000, demo = [6, 8, 5, 9, 7, 8];
    const week = Array.from({ length: 7 }, (_, i) => { const at = ctx.now - (6 - i) * D, k = fmt.date(at, { locale: 'en-CA', year: 'numeric', month: '2-digit', day: '2-digit' }), v = i === 6 ? n : ctx.sample ? demo[i] : log[k] || 0, t = Math.max(6, 74 * Math.min(1, v / goal)); return ui.v([ui.text(v, 12, { weight: 'bold', color: ink }), ui.canvas(24, 74, [{ d: draw.rect(0, 0, 24, 74, 8), fill: 'white/0.35' }, { d: draw.rect(0, 74 - t, 24, t, 8), fill: v >= goal ? ink : '#2D8FC4' }], { width: 24, height: 74 }), ui.text(fmt.weekday(at, { weekday: 'narrow' }), 12, { color: ink, weight: i === 6 ? 'heavy' : 'medium' })], { align: 'center', spacing: 4, width: 'fill', anchor: 'center' }); });
    return { background: '#E3F6FB', backdrop, padding: { top: 12, h: 22, bottom: 20 }, content: ui.v([head, ui.gap(), cupsRow, ui.gap(), ui.text('Last week', 14, { font: 'Tajawal-Bold', color: ink, padding: { bottom: 6 } }), ui.h(week, { width: 'fill' })], { height: 'fill', width: 'fill' }) };
  }
  if (ctx.family === 'small') return { background: '#EEFAFD', backdrop, padding: { top: 6, h: 14, bottom: 12 }, content: ui.v([ui.v([big, note], { spacing: -8 }), ui.gap(), controls], { height: 'fill' }) };
  return { background: '#E3F6FB', backdrop, padding: { h: 20, v: 14 }, content: ui.h([ui.v([big, note], { spacing: -6 }), ui.gap(), controls], { width: 'fill', height: 'fill' }) };
}
