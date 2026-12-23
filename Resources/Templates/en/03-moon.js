/*{"id":"moon","name":"Tonight's Moon","summary":"The real shape of tonight's moon and how much is lit","symbol":"moon.stars.fill","category":"طبيعة","sizes":["small","medium","large","extraLarge","circular"],"hosts":[],"refresh":180,"step":0,"options":[]}*/
const MONTH = 29.530588853;
const phase = (ms) => { const p = ((ms - Date.UTC(2000, 0, 6, 18, 14)) / 86400000 % MONTH) / MONTH; return p < 0 ? p + 1 : p; };
const title = (p) => p < 0.03 || p > 0.97 ? 'New moon' : p < 0.22 ? 'Waxing crescent' : p < 0.28 ? 'First quarter' : p < 0.47 ? 'Waxing gibbous' : p < 0.53 ? 'Full moon' : p < 0.72 ? 'Waning gibbous' : p < 0.78 ? 'Last quarter' : 'Waning crescent';

function lit(cx, cy, r, p) {
  const k = Math.cos(2 * Math.PI * p), wax = p < 0.5, side = wax ? 1 : 0;
  return `M${cx} ${cy - r}A${r} ${r} 0 0 ${side} ${cx} ${cy + r}A${Math.max(Math.abs(k) * r, 0.01)} ${r} 0 0 ${(k > 0) === wax ? 0 : 1} ${cx} ${cy - r}Z`;
}
function moon(cx, cy, r, p, detail) {
  const sea = [[-0.35, -0.3, 0.26], [0.1, -0.45, 0.17], [0.32, -0.12, 0.2], [-0.45, 0.18, 0.2], [0.05, 0.12, 0.12], [-0.1, 0.55, 0.13], [0.42, 0.4, 0.1]];
  return [{ d: draw.circle(cx, cy, r), fill: '#23262F' }, { d: lit(cx, cy, r, p), fill: '#EFE8D2' },
    detail && { d: sea.map(s => draw.circle(cx + s[0] * r, cy + s[1] * r, s[2] * r)).join(''), fill: '#7D7868/0.26' }];
}
function render(ctx) {
  const p = phase(ctx.now), light = (1 - Math.cos(2 * Math.PI * p)) / 2, w = ctx.width, h = ctx.height;
  if (ctx.family === 'circular') return { content: ui.canvas(100, 100, [{ d: draw.circle(50, 50, 46), stroke: 'primary', lineWidth: 3 }, { d: lit(50, 50, 42, p), fill: 'primary' }]) };
  const r = random(41), stars = Array.from({ length: 46 }, () => draw.circle(r() * w, r() * h, 0.4 + r() * 0.8)).join('');
  const full = Math.ceil(((0.5 - p + 1) % 1) * MONTH), label = full === 0 || (p > 0.47 && p < 0.53) ? 'Full moon tonight' : 'Full moon in ' + plural(full, ['day', '2 days', 'days', 'day']);
  const words = ui.v([ui.text(title(p), 17, { font: 'Tajawal-Bold', color: '#F5F0E1' }), ui.text(label, 12, { color: '#F5F0E1/0.7' })], { spacing: 2 });
  if (ctx.family === 'small') return { background: '#0A0C12', backdrop: ui.canvas(w, h, [{ d: stars, fill: 'white/0.55' }, moon(w * 0.67, h * 0.31, h * 0.38, p, true)]), content: ui.v([ui.gap(), words], { height: 'fill' }), padding: { h: 14, bottom: 13, top: 14 } };
  if (ctx.family === 'large' || ctx.family === 'extraLarge') {
    const tall = ctx.family === 'extraLarge', cream = '#F5F0E1', R = tall ? w * 0.31 : w * 0.3, cy = R + (tall ? 26 : 18), D = 86400000;
    const sky = ui.canvas(w, h, [{ d: stars, fill: 'white/0.55' }, { d: draw.circle(w / 2, cy, R * 1.12), fill: cream + '0D' }, moon(w / 2, cy, R, p, true)]);
    const mini = (ms, size) => ui.canvas(24, 24, moon(12, 12, 11, phase(ms)), { width: size, height: size });
    const info = ui.h([ui.v([ui.text(title(p), tall ? 26 : 21, { font: 'Tajawal-Bold', color: cream }), ui.text(label, 13, { color: cream + 'B3' })], { spacing: 1 }), ui.gap(), ui.text(Math.round(light * 100) + '%', tall ? 44 : 36, { color: cream, weight: 'light' })], { width: 'fill' });
    const base = { background: '#0A0C12', backdrop: sky, padding: { top: R * 2 + (tall ? 40 : 28), h: 20, bottom: tall ? 18 : 14 } };
    const week = ui.h([1, 2, 3, 4, 5, 6, 7].map(i => ui.v([mini(ctx.now + i * D, 26), ui.text(fmt.weekday(ctx.now + i * D, { weekday: 'narrow' }), 12, { color: cream + 'B3' })], { align: 'center', spacing: 5, width: 'fill', anchor: 'center' })), { width: 'fill' });
    if (!tall) return { ...base, content: ui.v([info, ui.gap(), week], { height: 'fill', width: 'fill' }) };
    const when = (target) => ctx.now + (((target - p + 1) % 1) || 1) * MONTH * D;
    const marks = [[0.5, 'Full moon'], [0.75, 'Last quarter'], [0, 'New moon'], [0.25, 'First quarter']].map(([k, name]) => ({ name, at: when(k) })).sort((a, b) => a.at - b.at).slice(0, 3);
    const next = ui.h(marks.map(x => ui.v([ui.text(x.name, 13, { font: 'Tajawal-Bold', color: cream }), ui.text(fmt.date(x.at), 12, { color: cream + 'B3' })], { align: 'center', width: 'fill', anchor: 'center', spacing: 1 })), { width: 'fill' });
    const month = { type: 'grid', columns: 7, spacing: 4, rowSpacing: 5, children: Array.from({ length: 21 }, (_, i) => ui.v([mini(ctx.now + (i + 1) * D, 22), ui.text(fmt.date(ctx.now + (i + 1) * D, { day: 'numeric' }), 11, { color: cream + '99' })], { align: 'center', spacing: 2 })) };
    return { ...base, content: ui.v([info, ui.gap(), next, ui.gap(), { type: 'divider', color: cream + '26' }, ui.gap(), month], { height: 'fill', width: 'fill' }) };
  }
  const days = [1, 2, 3, 4, 5].map(i => ui.v([ui.canvas(24, 24, moon(12, 12, 11, phase(ctx.now + i * 86400000)), { width: 24, height: 24 }), ui.text(fmt.weekday(ctx.now + i * 86400000, { weekday: 'narrow' }), 12, { color: '#F5F0E1/0.7' })], { align: 'center', spacing: 5, width: 'fill', anchor: 'center' }));
  return { background: '#0A0C12', backdrop: ui.canvas(w, h, [{ d: stars, fill: 'white/0.55' }, moon(w - h * 0.3, h * 0.5, h * 0.6, p, true)]),
    content: ui.h([ui.v([words, ui.text(Math.round(light * 100) + '%', 38, { color: '#F5F0E1', weight: 'light' }), ui.gap(), ui.h(days, { width: w * 0.5 })], { height: 'fill' }), ui.gap()], { width: 'fill', height: 'fill' }) };
}
