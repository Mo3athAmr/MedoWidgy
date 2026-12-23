/*{"id":"shelf","name":"Notion Shelf","summary":"The pages you edited last as books on a shelf, the newest pulled out","symbol":"books.vertical.fill","category":"خدمات","sizes":["small","medium","large","extraLarge"],"hosts":[],"services":["notion"],"refresh":60,"step":0,"options":[]}*/
function title(p) {
  const props = p.properties || {}, t = (Array.isArray(p.title) && p.title) || Object.values(props).find(x => x && x.type === 'title' && Array.isArray(x.title)) || props.title, list = Array.isArray(t) ? t : (t && t.title) || (typeof p.title === 'string' ? p.title : []);
  return (Array.isArray(list) ? list.map(x => x.plain_text || (x.text && x.text.content) || '').join('') : typeof list === 'string' ? list : '').trim();
}
function load(ctx) {
  const r = service.run('notion', ['NOTION_SEARCH_NOTION_PAGE', 'NOTION_FETCH_DATA', 'NOTION_SEARCH'], { query: '', page_size: 30, direction: 'descending', timestamp: 'last_edited_time' });
  return { list: service.list(r, 'results', 'values', 'items').map(p => ({ name: title(p).slice(0, 60), at: Date.parse(p.last_edited_time) || 0 })).filter(p => p.name).sort((a, b) => b.at - a.at).slice(0, 14) };
}
function sample(ctx) { return { list: ['Launch plan', 'Content ideas', '2027 budget', 'Meeting notes', 'Reading list', 'Lisbon trip', 'Design system', 'Mom\'s recipes', 'This year\'s goals', 'Interviews', 'Roadmap', 'Journal', 'Lessons', 'Dream house'].map((name, i) => ({ name, at: ctx.now - (i * i * 5 + 0.4) * 3600000 })) }; }
const COVERS = [['#C8503C', '#F7E3C8'], ['#1F4E5F', '#F4D9A0'], ['#E2A73B', '#3A2718'], ['#5B7F5A', '#F3ECD6'], ['#2B2D42', '#E9C9A1'], ['#D9CDB4', '#5A3726'], ['#8C3B4A', '#F5DCCB'], ['#3F6C8E', '#F6EEDC']];
const seed = (s) => [...s].reduce((n, c) => (n * 31 + c.charCodeAt(0)) >>> 0, 11);
/** صف كتب واقفة على رف. الأول من اليمين هو الأحدث وطالع شوي */
function shelf(list, w, floor, H, from, first) {
  const out = []; let x = w - 14, used = 0;
  for (const [i, p] of list.entries()) {
    const r = random(seed(p.name)), t = Math.round(H * (0.17 + r() * 0.07)), k = H * (0.8 + r() * 0.2), pull = first && i === 0, [c, f] = COVERS[(seed(p.name) >>> 3) % COVERS.length], W = pull ? t + 8 : t;
    if (x - W < 12) break;
    x -= W; used++;
    const top = floor - k - (pull ? 3 : 0), size = Math.min(W * 0.52, (k * 0.72) / Math.max(4, p.name.length * 0.5));
    out.push({ d: draw.rect(x + 0.7, top, W - 1.4, floor - top, 2.5), fill: c }, { d: draw.rect(x + 0.7, top + k * 0.07, W - 1.4, 2) + draw.rect(x + 0.7, floor - k * 0.09, W - 1.4, 2), fill: f, opacity: 0.8 }, { d: draw.rect(x + 1.6, top + 2, 1.6, floor - top - 4), fill: 'white/0.22' }, { text: p.name, x: x + W / 2, y: top + (floor - top) * 0.49, size, font: 'Tajawal-Bold', color: f, rotate: -90 });
  }
  // كتاب مايل يسد الفراغ
  if (x > H * 0.5) { const [c] = COVERS[(from + 3) % COVERS.length], a = H * 0.26, b = H * 0.8; out.push({ d: draw.poly([[x - 2, floor - b], [x - 2 - H * 0.15, floor - b * 1.02 + 6], [x - 2 - a - H * 0.15, floor], [x - 2 - a, floor]], true), fill: c }); }
  return { out, used };
}
function render(ctx) {
  const d = ctx.data, w = ctx.width, h = ctx.height, ink = '#F6E9D2', sub = '#D3B893', background = { gradient: 'linear', colors: ['#5A3A28', '#3E271B'] }, T = (v, s, o) => ui.text(v, s, { color: ink, ...o }), F = 'Tajawal-Bold';
  if (!d || !d.list.length) return { background, content: d ? ui.v([ui.gap(), T('The shelf is empty', 18, { font: F }), T('Share your pages with the connection in Notion', 12, { color: sub, lines: 2 }), ui.gap()], { height: 'fill' }) : service.off(ctx, 'notion', 'Notion Shelf', { ink, sub }) };
  const ago = (at) => { const m = Math.max(1, Math.round((ctx.now - at) / 60000)); return m < 60 ? plural(m, ['min', '2 minutes', 'min', 'min']) + ' ago' : m < 1440 ? plural(Math.round(m / 60), ['hour', '2 hours', 'hours', 'hour']) + ' ago' : plural(Math.round(m / 1440), ['day', '2 days', 'days', 'day']) + ' ago'; };
  const plank = (y) => [{ d: draw.rect(0, y, w, 9), fill: '#A8714A' }, { d: draw.rect(0, y + 9, w, 6), fill: '#2A1911', opacity: 0.55 }], fam = ctx.family, a = d.list[0];
  if (fam === 'small' || fam === 'medium') {
    const y = h - 54, s = shelf(d.list, w, y, y - 16, 0, true);
    return { background, padding: { bottom: 8, h: 16, top: 0 }, backdrop: ui.canvas(w, h, [...s.out, ...plank(y)]), content: ui.v([ui.gap(), fam === 'small' ? ui.v([T(a.name, 14, { id: 'name', font: F }), T(ago(a.at), 11, { id: 'ago', color: sub })], { width: 'fill' }) : ui.h([T(a.name, 16, { id: 'name', font: F, width: 'fill' }), T(ago(a.at), 12, { id: 'ago', color: sub })], { width: 'fill', height: 32 })], { width: 'fill', height: 'fill' }) };
  }
  const tall = fam === 'extraLarge', K = tall ? 142 : 118, y1 = K + 20, y2 = y1 + K + 26, s1 = shelf(d.list, w, y1, K, 0, true), rest = d.list.slice(s1.used), s2 = rest.length ? shelf(rest, w, y2, K, 2, false) : { out: [] };
  const rows = d.list.slice(0, tall ? 6 : 2).map((p, i) => ui.h([T(p.name, i ? 15 : 17, { id: 'name' + i, font: F, width: 'fill' }), T(ago(p.at), 12, { id: 'ago' + i, color: sub })], { width: 'fill', spacing: 8 }));
  return { background, padding: { top: y2 + 20, h: 20, bottom: 12 }, backdrop: ui.canvas(w, h, [...s1.out, ...plank(y1), ...s2.out, ...plank(y2)]), content: ui.v(rows.flatMap((r, i) => i ? [ui.gap(), r] : [r]), { width: 'fill', height: 'fill' }) };
}
