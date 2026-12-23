/*{"id":"vinyl","name":"Spotify Record","summary":"Your last song as a record with its cover, and your top artist","symbol":"opticaldisc.fill","category":"خدمات","sizes":["small","medium","large","extraLarge"],"hosts":["i.scdn.co"],"services":["spotify"],"refresh":15,"step":0,"options":[]}*/
function load(ctx) {
  const items = service.list(service.run('spotify', ['SPOTIFY_GET_RECENTLY_PLAYED_TRACKS'], { limit: 50 }), 'items').map(x => {
    const t = x.track || x, art = (t.album && t.album.images) || [];
    return { name: String(t.name || '').slice(0, 60), by: String(((t.artists || [])[0] || {}).name || '').slice(0, 40), art: ((art[1] || art[0]) || {}).url || null, at: Date.parse(x.played_at) || null, ms: +t.duration_ms || 0 };
  }).filter(t => t.name);
  const count = {}; items.forEach(t => { if (t.by) count[t.by] = (count[t.by] || 0) + 1; });
  const day = items.filter(t => t.at && fmt.dayDiff(t.at, ctx.now) === 0), seen = new Set();
  return { list: items.filter(t => !seen.has(t.name + t.by) && seen.add(t.name + t.by)).slice(0, 7), top: Object.entries(count).sort((a, b) => b[1] - a[1]).slice(0, 3), min: Math.round(day.reduce((n, t) => n + t.ms, 0) / 60000), full: day.length >= 50 };
}
function sample(ctx) { return { list: [['Quiet Night', 'The Range'], ['Desert Radio', 'North Line'], ['Sea Road', 'Selma'], ['Golden Hour', 'Maple'], ['Wave', 'The Range'], ['Slow Train', 'Harbor']].map(([name, by], i) => ({ name, by, art: null, at: ctx.now - i * 14 * 60000 })), top: [['The Range', 14], ['Selma', 9], ['Maple', 6]], min: 96 }; }
/** أسطوانة نصف قطرها R، وفتحة الغلاف في وسطها */
function disc(x, y, R) {
  const rings = []; for (let i = 0; i < 9; i++) rings.push(draw.circle(x, y, R * (0.47 + i * 0.057)));
  return [{ d: draw.circle(x, y, R), fill: '#14110F' }, { d: rings.join(''), stroke: 'white/0.09', lineWidth: 1 }, { d: draw.wedge(x, y, R * 0.97, 28, 52) + draw.wedge(x, y, R * 0.97, 208, 232), fill: 'white/0.1' }, { d: draw.circle(x, y, R * 0.42), fill: '#E8643C' }, { d: draw.circle(x, y, R * 0.3), stroke: '#F7D9A6', lineWidth: 1.4 }];
}
/** ذراع القراءة */
const arm = (x, y, R) => [{ d: `M${x + R * 1.02} ${y - R * 0.92}L${x + R * 0.86} ${y - R * 0.02}L${x + R * 0.58} ${y + R * 0.32}`, stroke: '#EDE6DA', lineWidth: Math.max(3, R * 0.05), cap: 'round' }, { d: draw.circle(x + R * 1.02, y - R * 0.92, R * 0.12), fill: '#B9AE9D' }, { d: draw.circle(x + R * 0.56, y + R * 0.34, R * 0.065), fill: '#EDE6DA' }];
function render(ctx) {
  const d = ctx.data, w = ctx.width, h = ctx.height, ink = '#FFF6E6', sub = '#CFE3D6', background = '#1E6B4C', T = (v, s, o) => ui.text(v, s, { color: ink, ...o }), F = 'Tajawal-Bold', a = d && d.list[0];
  if (!a) return { background, content: d ? ui.v([ui.gap(), T('Nothing played yet', 17, { font: F }), ui.gap()], { height: 'fill' }) : service.off(ctx, 'spotify', 'Your record', { ink, sub }) };
  // الصورة عقدة عادية فوق الرسم: x موجب يروح لليسار في العربي
  const cover = (x, y, R) => a.art ? { type: 'image', id: 'cover', url: a.art, mode: 'fill', width: R * 0.84, height: R * 0.84, radius: R * 0.42, x: w / 2 - x, y: y - h / 2 } : null;
  const scene = (x, y, R, extra) => ({ background, backdrop: ui.z([ui.canvas(w, h, [...(extra || []), ...disc(x, y, R)]), cover(x, y, R), ui.canvas(w, h, [{ d: draw.circle(x, y, R * 0.045), fill: '#1E6B4C' }, ...arm(x, y, R)])].filter(Boolean), { width: w, height: h, align: 'center' }) });
  if (ctx.family === 'small') return { ...scene(w * 0.44, h * 0.38, w * 0.33), padding: { h: 14, bottom: 11, top: 0 }, content: ui.v([ui.gap(), T(a.name, 14, { id: 'name', font: F }), T(a.by, 12, { id: 'by', color: sub })], { width: 'fill', height: 'fill' }) };
  if (ctx.family === 'medium') return { ...scene(w - h * 0.53, h * 0.52, h * 0.4), padding: { v: 18, leading: 20, trailing: h * 0.98 }, content: ui.v([T(a.name, 20, { id: 'name', font: F, lines: 2 }), T(a.by, 14, { id: 'by', color: sub }), ui.gap(), d.min ? T((d.full ? 'More than ' : '') + plural(d.min, ['min', '2 minutes', 'min', 'min']) + ' today', 13, { id: 'min', weight: 'semibold' }) : null], { width: 'fill', height: 'fill', spacing: 2 }) };
  const tall = ctx.family === 'extraLarge', R = w * (tall ? 0.36 : 0.28), y = R + (tall ? 26 : 22);
  const row = (t, i) => ui.h([ui.v([T(t.name, 15, { id: 'n' + i, font: F }), T(t.by, 12, { id: 'b' + i, color: sub })], { width: 'fill' }), t.at ? T(fmt.time(t.at), 12, { id: 'a' + i, color: sub }) : null], { width: 'fill', spacing: 8 });
  const max = d.top.length ? d.top[0][1] : 1, tops = d.top.map(([n, c], i) => ui.h([T(n, 13, { id: 'top' + i, width: 104 }), { type: 'progress', value: c / max, color: '#F2A65A', track: 'white/0.14', thickness: 7 }], { width: 'fill', spacing: 8 }));
  return { ...scene(w * 0.47, y, R), padding: { top: y + R + 12, h: 22, bottom: 16 }, content: ui.v([T(a.name, tall ? 24 : 20, { id: 'name', font: F }), T(a.by, 14, { id: 'by', color: sub }), ui.gap(), ...d.list.slice(1, tall ? 4 : 3).flatMap((t, i) => [row(t, i), ui.gap()]), ...(tall && tops.length ? [T('Most played', 13, { id: 'tt', font: F, color: '#F7C48D', padding: { bottom: 6 } }), ui.v(tops, { spacing: 7, width: 'fill' })] : [])], { width: 'fill', height: 'fill' }) };
}
