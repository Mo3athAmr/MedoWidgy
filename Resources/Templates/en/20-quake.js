/*{"id":"quake","name":"Seismograph","summary":"The day's strongest earthquakes on seismograph paper","symbol":"waveform.path.ecg","category":"طبيعة","sizes":["small","medium","large","extraLarge"],"hosts":["earthquake.usgs.gov"],"refresh":30,"step":0,"options":[]}*/
function load(ctx) {
  const f = http.getJSON('https://earthquake.usgs.gov/earthquakes/feed/v1.0/summary/4.5_day.geojson').features.map(x => ({ m: x.properties.mag, at: x.properties.time, place: String(x.properties.place || '').replace(/^.* of /, '') }));
  return { count: f.length, top: f.slice().sort((a, b) => b.m - a.m)[0] || null, list: f.slice(0, 14).map(x => [x.at, x.m]), rows: f.slice().sort((a, b) => b.m - a.m).slice(1, 6) };
}
function sample(ctx) { return { count: 11, top: { m: 6.1, at: ctx.now - 5 * 3600000, place: 'Kushiro, Japan' }, list: [[2, 4.6], [5, 6.1], [8, 4.9], [11, 5.2], [16, 4.7], [20, 5.6]].map(([k, m]) => [ctx.now - k * 3600000, m]), rows: [[5.6, 20, 'Tonga'], [5.2, 11, 'Valparaíso, Chile'], [4.9, 8, 'Banda Sea'], [4.7, 16, 'Kermadec Islands'], [4.6, 2, 'Crete, Greece']].map(([m, k, place]) => ({ m, at: ctx.now - k * 3600000, place })) }; }
function render(ctx) {
  const d = ctx.data, w = ctx.width, h = ctx.height, ink = '#1D2B4F', red = '#D4322C', tall = ctx.family === 'extraLarge', big = tall || ctx.family === 'large', mid = h * (tall ? 0.36 : big ? 0.47 : ctx.family === 'small' ? 0.53 : 0.62), g = 11;
  const grid = (s) => { let p = ''; for (let x = 0; x <= w; x += s) p += draw.line(x, 0, x, h); for (let y = 0; y <= h; y += s) p += draw.line(0, y, w, y); return p; };
  const r = random(23), pts = []; let flip = 1;
  for (let x = 0; x <= w; x += 1.6) { let a = 0.8 + r() * 1.4; if (d) for (const [t, m] of d.list) { const c = w * (1 - (ctx.now - t) / 86400000), k = x - c; if (k > -2 && k < 46) a += Math.pow(2, m - 4) * 5.4 * Math.exp(-k / 11) * (0.6 + r() * 0.4); } flip = -flip; pts.push([x, mid + flip * Math.min(a, h * (tall ? 0.12 : big ? 0.16 : ctx.family === 'small' ? 0.17 : 0.27))]); }
  const backdrop = ui.canvas(w, h, [{ d: grid(g), stroke: '#E58F86', lineWidth: 0.4, opacity: 0.55 }, { d: grid(g * 5), stroke: '#E58F86', lineWidth: 0.9, opacity: 0.6 }, { d: draw.poly(pts, false), stroke: ink, lineWidth: 1.1 }, { d: draw.circle(w - 4, mid, 4), fill: red }]);
  if (!d || !d.top) return { background: '#FBEFEA', backdrop, content: ui.text(d ? 'The Earth is quiet today' : 'Couldn\'t get the reading', 16, { font: 'Tajawal-Bold', color: ink }) };
  const ago = Math.max(0, Math.round((ctx.now - d.top.at) / 3600000)), when = ago === 0 ? 'Less than an hour ago' : plural(ago, ['hour', '2 hours', 'hours', 'hour']) + ' ago';
  const num = ui.text(d.top.m.toFixed(1), ctx.family === 'small' ? 44 : 54, { weight: 'heavy', design: 'mono', color: red });
  const place = ui.text(d.top.place, 12, { color: ink, weight: 'bold' });
  if (big) {
    const since = (t) => { const a = Math.max(0, Math.round((ctx.now - t) / 3600000)); return a === 0 ? 'Now' : plural(a, ['hour', '2 hours', 'hours', 'hour']) + ' ago'; };
    const row = (x) => ui.h([ui.text(x.m.toFixed(1), 18, { weight: 'heavy', design: 'mono', color: x.m >= 5.5 ? red : ink, width: 46 }), ui.text(x.place, 14, { color: ink, weight: 'semibold' }), ui.gap(), ui.text(since(x.at), 12, { color: ink, opacity: 0.75 })], { width: 'fill', height: tall ? 35 : 30, spacing: 8 });
    const rows = (d.rows || []).slice(0, tall ? 5 : 2).flatMap((x, i) => i ? [{ type: 'divider', color: ink + '26' }, row(x)] : [row(x)]);
    const head = ui.h([ui.text(d.top.m.toFixed(1), tall ? 84 : 68, { weight: 'heavy', design: 'mono', color: red }), ui.gap(), ui.v([ui.text(d.top.place, tall ? 17 : 15, { color: ink, weight: 'bold', lines: 2, align: 'trailing', maxWidth: 150 }), ui.text(when, 13, { color: ink })], { align: 'trailing', spacing: 2, padding: { top: 14 } })], { width: 'fill', align: 'top' });
    const list = ui.v([ui.h([ui.text('Today\'s strongest quakes', 14, { font: 'Tajawal-Bold', color: ink }), ui.gap(), ui.text(d.count + ' above 4.5', 12, { color: ink, opacity: 0.75 })], { width: 'fill', height: 26 }), ...rows], { width: 'fill', background: '#FBEFEAF2', radius: 14, padding: { h: 12, v: 6 } });
    return { background: '#FBEFEA', backdrop, padding: { top: 10, h: 16, bottom: 16 }, content: ui.v([head, ui.gap(), list], { height: 'fill', width: 'fill' }) };
  }
  if (ctx.family === 'small') return { background: '#FBEFEA', backdrop, padding: { top: 8, h: 14, bottom: 11 }, content: ui.v([num, ui.gap(), place, ui.text(when, 11, { color: ink, opacity: 0.8 })], { height: 'fill' }) };
  return { background: '#FBEFEA', backdrop, padding: { top: 8, h: 18, bottom: 12 }, content: ui.v([ui.h([num, ui.gap(), ui.v([place, ui.text(when, 12, { color: ink })], { align: 'trailing', spacing: 2 })], { width: 'fill' }), ui.gap(), ui.text('Quakes above 4.5 in a day: ' + d.count, 12, { color: ink, weight: 'semibold', background: '#FBEFEA', padding: { h: 4 } })], { height: 'fill' }) };
}
