/*{"id":"gazette","name":"Yesterday's Paper","summary":"What happened on this day, on a newspaper page","symbol":"newspaper.fill","category":"ثقافة","sizes":["medium","large","extraLarge"],"hosts":["en.wikipedia.org"],"refresh":360,"step":0,"options":[]}*/
function load(ctx) {
  const [m, d] = fmt.date(ctx.now, { locale: 'en-US', month: '2-digit', day: '2-digit' }).split('/');
  const r = http.getJSON(`https://en.wikipedia.org/api/rest_v1/feed/onthisday/events/${m}/${d}`);
  const list = (r.events || []).map(e => ({ y: e.year, t: String(e.text).replace(/\s+/g, ' ').trim() })).filter(e => e.t.length > 25 && e.t.length < 170);
  if (!list.length) throw new Error('no events');
  const seed = +m * 31 + +d, pick = [0, 1, 2].map(i => list[(seed + i * Math.max(1, Math.floor(list.length / 3))) % list.length]);
  const more = list.filter(e => !pick.includes(e)), extra = [0, 1, 2].map(i => more[(seed + i * Math.max(1, Math.floor(more.length / 3))) % Math.max(1, more.length)]).filter((e, i, a) => e && a.indexOf(e) === i);
  return { list: pick.concat(extra) };
}
function sample() { return { list: [{ y: 1972, t: 'Survivors of a plane crash in the Andes are found 72 days after the accident' }, { y: 1895, t: 'Wilhelm Röntgen takes the first X-ray image, of his wife\'s hand' }, { y: 1989, t: 'Berlin\'s Brandenburg Gate reopens' }, { y: 1937, t: 'The Lincoln Tunnel opens to traffic in New York City' }, { y: 1808, t: 'Beethoven conducts the premiere of his Fifth Symphony in Vienna' }, { y: 2001, t: 'An interim government led by Hamid Karzai takes office in Afghanistan' }] }; }
function render(ctx) {
  const ink = '#1A1714', tall = ctx.family === 'extraLarge', big = tall || ctx.family === 'large', L = (ctx.data && ctx.data.list) || [], f = 'NotoNaskhArabic-Bold', w = ctx.width, h = ctx.height;
  const rule = (t) => ({ type: 'divider', color: ink, thickness: t });
  const mast = ui.h([ui.text('On this day', big ? 32 : 19, { font: f, color: ink }), ui.gap(), ui.v([ui.text(fmt.date(ctx.now, { day: 'numeric', month: 'long' }), 11, { weight: 'bold', color: ink }), big ? ui.text('No. ' + fmt.date(ctx.now, { locale: 'en-GB', day: '2-digit', month: '2-digit' }).replace('/', ''), 11, { color: ink, opacity: 0.7 }) : null], { align: 'trailing' })], { width: 'fill', height: big ? 46 : 27 });
  const r = random(3), fibers = Array.from({ length: 90 }, () => { const x = r() * w, y = r() * h; return draw.line(x, y, x + r() * 7, y + r() * 2 - 1); }).join('');
  const base = { background: '#EFE8D8', backdrop: ui.canvas(w, h, [{ d: fibers, stroke: '#9A8E74', lineWidth: 0.6, opacity: 0.35 }]) };
  if (!L.length) return { ...base, content: ui.v([mast, rule(2), ui.text('The press is down. Trying again soon', 16, { font: f, color: ink, lines: 2 })], { spacing: 6 }) };
  const year = (e, s) => ui.text(e.y, s, { weight: 'black', design: 'serif', color: '#9B2318', fontWidth: 'condensed' });
  if (!big) return { ...base, padding: { top: 7, h: 16, bottom: 10 }, content: ui.v([mast, rule(2), ui.gap(3), ui.h([ui.v([year(L[0], 40)], { width: 84 }), { type: 'divider', color: ink, width: 0.8, height: 74 }, ui.text(L[0].t, 17, { font: f, color: ink, lines: 3, minScale: 0.6, lineSpacing: -4, width: 'fill' })], { spacing: 10, width: 'fill' }), ui.gap()], { height: 'fill' }) };
  const col = (e) => ui.v([year(e, 26), ui.text(e.t, 13, { font: f, color: ink, lines: 4, minScale: 0.8, lineSpacing: -3 })], { width: 'fill', spacing: -2 });
  if (tall) {
    const brief = (e) => ui.h([ui.text(e.y, 19, { weight: 'black', design: 'serif', color: '#9B2318', fontWidth: 'condensed', width: 48 }), ui.text(e.t, 14, { font: f, color: ink, lines: 2, minScale: 0.75, lineSpacing: -4, width: 'fill' })], { width: 'fill', spacing: 8, align: 'center', height: 41 });
    return { ...base, padding: { top: 10, h: 20, bottom: 14 }, content: ui.v([mast, rule(3), ui.gap(2), rule(0.8), ui.gap(), year(L[0], 66), ui.text(L[0].t, 23, { font: f, color: ink, lines: 2, minScale: 0.6, lineSpacing: -7 }), ui.gap(), rule(0.8), ui.gap(4), ui.h([col(L[1]), { type: 'divider', color: ink, width: 0.8, height: 84 }, col(L[2])], { spacing: 12, align: 'top', width: 'fill' }), ui.gap(4), L.length > 3 ? rule(2) : null, L.length > 3 ? ui.text('Also on this day', 15, { font: f, color: ink, height: 28 }) : null, ...L.slice(3, 6).flatMap((e, i) => i ? [rule(0.5), brief(e)] : [brief(e)])], { height: 'fill', width: 'fill' }) };
  }
  return { ...base, padding: { top: 8, h: 18, bottom: 14 }, content: ui.v([mast, rule(3), ui.gap(2), rule(0.8), ui.gap(4), year(L[0], 52), ui.text(L[0].t, 22, { font: f, color: ink, lines: 2, minScale: 0.6, lineSpacing: -6 }), ui.gap(6), rule(0.8), ui.gap(4), ui.h([col(L[1]), { type: 'divider', color: ink, width: 0.8, height: 84 }, col(L[2])], { spacing: 12, align: 'top', width: 'fill' })], { height: 'fill' }) };
}
