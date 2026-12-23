/*{"id":"sadu","name":"Habit Weave","summary":"Every day you keep it up completes the Sadu pattern","symbol":"square.grid.3x3.topleft.filled","category":"صحة","sizes":["small","medium","large","extraLarge"],"hosts":[],"refresh":120,"step":0,"options":[{"key":"habit","label":"Habit","type":"text","default":"Reading"}]}*/
const dayKey = (ms) => fmt.date(ms, { locale: 'en-CA', year: 'numeric', month: '2-digit', day: '2-digit' });
function onAction(ctx) {
  const k = dayKey(ctx.now), done = { ...(ctx.state.done || {}) };
  if (done[k]) delete done[k]; else done[k] = 1;
  const old = dayKey(ctx.now - 200 * 86400000);
  return { done: Object.fromEntries(Object.entries(done).filter(([d]) => d > old)) };
}
function render(ctx) {
  const done = ctx.sample ? Object.fromEntries(Array.from({ length: 80 }, (_, i) => i).filter(i => i > 0 && (i * 7) % 11 !== 3 && i % 13 !== 6).map(i => [dayKey(ctx.now - i * 86400000), 1])) : ctx.state.done || {};
  const w = ctx.width, h = ctx.height, tall = ctx.family === 'extraLarge', big = tall || ctx.family === 'large', rows = tall ? 9 : big ? 7 : 4, band = h * (tall ? 0.62 : big ? 0.68 : 0.56), cell = band / rows, cols = Math.ceil(w / cell), ink = '#F4E9D8', red = '#B3262A', black = '#17100E', gold = '#E2A33B';
  let streak = 0; for (let i = done[dayKey(ctx.now)] ? 0 : 1; done[dayKey(ctx.now - i * 86400000)]; i++) streak++;
  // كل خانة يوم: معيّن منسوج إذا التزمت، وخيط فاضي إذا لا. اليوم في أول خانة من اليسار فوق
  const full = [], core = [], empty = [], tri = [];
  for (let c = 0; c < cols; c++) for (let r = 0; r < rows; r++) {
    const i = c * rows + r, x = c * cell + cell / 2, y = r * cell + cell / 2, q = cell / 2 - 0.6, dia = (k) => draw.poly([[x, y - q * k], [x + q * k, y], [x, y + q * k], [x - q * k, y]]);
    if (done[dayKey(ctx.now - i * 86400000)]) { full.push(dia(1)); core.push(dia(0.42)); } else empty.push(dia(0.5));
  }
  for (let i = 0; i <= w / 9; i++) tri.push(draw.poly([[i * 9, band + 11], [i * 9 + 4.5, band + 3], [i * 9 + 9, band + 11]]));
  const backdrop = ui.canvas(w, h, [{ d: draw.rect(0, 0, w, band), fill: black }, { d: full.join(''), fill: red }, { d: core.join(''), fill: ink }, { d: empty.join(''), stroke: ink + '40', lineWidth: 1 }, { d: draw.rect(0, band, w, 14), fill: ink }, { d: tri.join(''), fill: black }, { d: draw.rect(0, band + 14, w, 3), fill: gold }]);
  const today = done[dayKey(ctx.now)];
  const btn = ui.tap('toggle', ui.sym(today ? 'checkmark' : 'plus', 15, { weight: 'heavy', color: today ? red : ink, width: 36, height: 36, anchor: 'center', background: today ? ink : 'white/0.16', radius: 18 }));
  if (big) {
    const D = 86400000, has = (i) => !!done[dayKey(ctx.now - i * D)], last = Array.from({ length: 30 }, (_, i) => has(i)).filter(Boolean).length;
    let best = 0, run = 0; for (let i = 199; i >= 0; i--) { run = has(i) ? run + 1 : 0; best = Math.max(best, run); }
    const words = ui.h([ui.v([ui.text(ctx.options.habit, tall ? 26 : 22, { font: 'NotoKufiArabic-Bold', color: ink, maxWidth: w - 110 }), ui.text(streak ? 'Streak ' + plural(streak, ['day', '2 days', 'days', 'day']) : 'Start today', 14, { color: ink, opacity: 0.85 })], { spacing: -6 }), ui.gap(), ui.tap('toggle', ui.sym(today ? 'checkmark' : 'plus', 21, { weight: 'heavy', color: today ? red : ink, width: 52, height: 52, anchor: 'center', background: today ? ink : 'white/0.16', radius: 26 }))], { width: 'fill' });
    if (!tall) return { background: '#7E1B1F', backdrop, padding: { h: 18, bottom: 14, top: band + 20 }, content: ui.v([ui.gap(), words, ui.gap()], { height: 'fill', width: 'fill' }) };
    const stat = (v, t) => ui.v([ui.text(v, 25, { weight: 'heavy', color: gold }), ui.text(t, 12, { color: ink, opacity: 0.85 })], { align: 'center', width: 'fill', anchor: 'center' });
    const week = ui.h(Array.from({ length: 7 }, (_, i) => { const k = 6 - i, on = has(k); return ui.v([ui.canvas(20, 20, [{ d: draw.poly([[10, 1], [19, 10], [10, 19], [1, 10]]), fill: on ? ink : 'clear', stroke: ink + (on ? '' : '66'), lineWidth: 1.2 }], { width: 20, height: 20 }), ui.text(fmt.weekday(ctx.now - k * D, { weekday: 'narrow' }), 11, { color: ink, opacity: 0.8 })], { align: 'center', spacing: 3, width: 'fill', anchor: 'center' }); }), { width: 'fill' });
    return { background: '#7E1B1F', backdrop, padding: { h: 20, bottom: 14, top: band + 20 }, content: ui.v([words, ui.gap(), ui.h([stat(streak, 'Streak now'), stat(best, 'Best streak'), stat(last, 'of the last 30 days')], { width: 'fill' }), ui.gap(), week], { height: 'fill', width: 'fill' }) };
  }
  return { background: '#7E1B1F', backdrop, padding: { h: 14, bottom: 8, top: 0 }, content: ui.v([ui.gap(), ui.h([ui.v([ui.text(ctx.options.habit, 15, { font: 'NotoKufiArabic-Bold', color: ink, maxWidth: ctx.family === 'small' ? 86 : 200 }), ui.text(streak ? 'Streak ' + plural(streak, ['day', '2 days', 'days', 'day']) : 'Start today', 11, { color: ink, opacity: 0.8 })], { spacing: -5 }), ui.gap(), btn], { width: 'fill' })], { height: 'fill' }) };
}
