/*{"id":"peak","name":"Search Summit","summary":"Your site's Google clicks as a mountain, with a flag on the best day","symbol":"mountain.2.fill","category":"خدمات","sizes":["small","medium","large","extraLarge"],"hosts":[],"services":["google_search_console"],"refresh":360,"step":0,"options":[{"key":"site","label":"Your site (optional)","type":"text","default":""}]}*/
const A = 'google_search_console', D = 86400000, day = (ms) => new Date(ms).toISOString().slice(0, 10);
function load(ctx) {
  const sites = service.list(service.run(A, ['GOOGLE_SEARCH_CONSOLE_LIST_SITES'], {}), 'siteEntry', 'sites').map(s => String(s.siteUrl || s.site_url || s)), want = String(ctx.options.site || '').toLowerCase().replace(/^https?:\/\//, '').replace(/^www\./, '').replace(/\/$/, '');
  const site = sites.find(s => want && s.toLowerCase().includes(want)) || (want ? null : sites[0]);
  if (!site) throw new Error(want ? 'That site isn\'t in your account' : 'No sites in your account');
  const ask = (dims, from, to, n) => ({ site_url: site, start_date: day(ctx.now - from * D), end_date: day(ctx.now - to * D), dimensions: dims, row_limit: n }), Q = ['GOOGLE_SEARCH_CONSOLE_SEARCH_ANALYTICS_QUERY'];
  const rows = service.list(service.run(A, Q, ask(['date'], 58, 1, 60)), 'rows').map(r => [r.keys[0], +r.clicks || 0, +r.impressions || 0, +r.position || 0]).sort((a, b) => a[0] < b[0] ? -1 : 1);
  const top = (dim) => service.list(service.maybe(A, Q, ask([dim], 30, 1, 5)) || [], 'rows').map(r => [String(r.keys[0]).replace(/^https?:\/\/[^/]+/, '').slice(0, 60) || '/', +r.clicks || 0]);
  return { site: site.replace(/^sc-domain:|^https?:\/\//, '').replace(/\/$/, ''), rows: rows.slice(-56), words: top('query'), pages: top('page') };
}
function sample(ctx) {
  const r = random(4); return { site: 'widgety.app', rows: Array.from({ length: 56 }, (_, i) => [day(ctx.now - (58 - i) * D), Math.round(120 + i * 5 + Math.sin(i / 4) * 60 + r() * 70 + (i === 44 ? 170 : 0)), Math.round(3000 + i * 90 + r() * 900), 14 - i * 0.08]), words: [['iphone widget', 412], ['make a widget', 268], ['widgety', 190], ['real madrid widget', 133], ['ios themes', 90]], pages: [['/', 610], ['/templates', 344], ['/blog/widgets', 178]] };
}
function render(ctx) {
  const d = ctx.data, w = ctx.width, h = ctx.height, ink = '#17324A', sub = '#4D6A80', bg = { gradient: 'linear', colors: ['#F9D9B8', '#F8EBDD', '#CFE3EA'], stops: [0, 0.4, 1] };
  const T = (v, s, o) => ui.text(v, s, { color: ink, ...o });
  if (!d || !d.rows.length) return { background: bg, content: d ? ui.v([ui.gap(), T('No clicks yet', 18, { font: 'Tajawal-Bold' }), T(d.site, 13, { color: sub }), ui.gap()], { height: 'fill' }) : service.off(ctx, A, 'Search Summit', { ink, sub }) };
  const now = d.rows.slice(-28), old = d.rows.slice(-56, -28), sum = (l, i) => l.reduce((a, r) => a + r[i], 0), clicks = sum(now, 1), before = old.length >= 21 ? sum(old, 1) / old.length * now.length : 0, change = before ? (clicks - before) / before : null;
  const fam = ctx.family, tall = fam === 'extraLarge', n = fam === 'small' ? 14 : 28, v = d.rows.slice(-n).map(r => r[1]), max = Math.max(1, ...v), min = Math.min(...v), at = v.lastIndexOf(max);
  // الأقدم يسار والأحدث يمين، مثل أي رسم زمني
  const base = h * (tall ? 0.5 : fam === 'large' ? 0.62 : 0.97), high = h * (tall ? 0.2 : fam === 'large' ? 0.25 : fam === 'medium' ? 0.33 : 0.4), px = (i) => i / Math.max(1, v.length - 1) * w, py = (x) => base - high * (0.18 + 0.82 * (x - min) / Math.max(1, max - min));
  const line = v.map((x, i) => [px(i), py(x)]), X = Math.min(w - 26, Math.max(8, px(at))), Y = py(max), flat = h, back = line.map(([x, y], i) => [x, y + high * 0.05 - Math.abs(Math.sin(i * 1.1)) * high * 0.32]);
  const art = [{ d: draw.circle(w * 0.2, Y + high * 0.12, Math.min(w, h) * 0.13), fill: '#F6A66A', opacity: 0.75 }, { d: draw.smooth(back, flat), fill: '#A9C6D4' }, { d: draw.poly([...line, [w, flat], [0, flat]], true), fill: '#2F6F8F' }];
  const snow = line.slice(1, -1).map(([x, y], k) => v[k + 1] > v[k] && v[k + 1] >= v[k + 2] && v[k + 1] > min + (max - min) * 0.5 ? draw.poly([[x, y], [x + (w / (v.length - 1)) * 0.4, y + (line[k + 2][1] - y) * 0.4], [x, y + Math.max(line[k + 2][1] - y, line[k][1] - y) * 0.3], [x - (w / (v.length - 1)) * 0.4, y + (line[k][1] - y) * 0.4]]) : '').join('');
  art.push({ d: snow, fill: 'white' }, { d: draw.line(X, Y + 1, X, Y - 26), stroke: ink, lineWidth: 1.8 }, { d: draw.poly([[X, Y - 26], [X + 17, Y - 20.5], [X, Y - 15]]), fill: '#E4572E' }, { d: draw.smooth([[0, base + high * 0.02], [w * 0.3, base - high * 0.05], [w * 0.7, base + high * 0.06], [w, base - high * 0.02]], h), fill: tall || fam === 'large' ? '#17324A' : '#1F5570' });
  const trend = change === null ? null : ui.h([ui.sym(change >= 0 ? 'arrow.up.right' : 'arrow.down.right', 12, { weight: 'bold', color: change >= 0 ? '#1F7A4D' : '#B23A2B' }), T(fmt.percent(Math.abs(change)), 14, { id: 'change', weight: 'bold', color: change >= 0 ? '#1F7A4D' : '#B23A2B' })], { spacing: 4 });
  const hero = (s) => ui.v([T(fmt.compact(clicks), s, { id: 'clicks', weight: 'heavy' }), ui.h([T('clicks in 28 days', fam === 'small' ? 12 : 14, { id: 'label', font: 'Tajawal-Bold' }), fam === 'small' ? null : trend], { spacing: 10 })], { spacing: -2 });
  const backdrop = ui.canvas(w, h, art);
  if (fam === 'small') return { background: bg, backdrop, padding: { top: 10, h: 14, bottom: 10 }, content: ui.v([hero(38), ui.gap()], { height: 'fill', width: 'fill' }) };
  if (fam === 'medium') return { background: bg, backdrop, padding: { top: 10, h: 18, bottom: 10 }, content: ui.v([ui.h([hero(40), ui.gap(), T(d.site, 12, { id: 'site', color: sub, maxWidth: 130 })], { width: 'fill', align: 'top' }), ui.gap()], { height: 'fill', width: 'fill' }) };
  const W = (v, s, o) => T(v, s, { color: '#EAF3F6', ...o }), bar = ([t, n], i, m, id) => ui.h([W(t, 14, { id: id + i, width: 'fill' }), W(fmt.number(n), 14, { id: id + 'n' + i, weight: 'bold' })], { width: 'fill', spacing: 8 });
  const pos = sum(now, 3) / now.length, shows = sum(now, 2), stat = (v, t, id) => ui.v([W(v, 17, { id, weight: 'bold' }), W(t, 12, { id: id + 't', opacity: 0.7 })], { width: 'fill' });
  const words = [W('Top searches', 13, { id: 'wt', font: 'Tajawal-Bold', color: '#F6B98A' }), ...d.words.slice(0, tall ? 5 : 3).map((x, i) => bar(x, i, 0, 'w'))];
  return { background: bg, backdrop, padding: { top: 14, h: 20, bottom: 16 }, content: ui.v([ui.h([hero(tall ? 62 : 50), ui.gap(), T(d.site, 13, { id: 'site', color: sub, maxWidth: 130 })], { width: 'fill', align: 'top' }), ui.gap(),
    ...(tall ? [ui.h([stat(fmt.compact(shows), 'Impressions', 'shows'), stat(fmt.percent(clicks / Math.max(1, shows)), 'Click rate', 'ctr'), stat(fmt.number(pos, { maximumFractionDigits: 1 }), 'Average position', 'pos')], { width: 'fill', padding: { bottom: 12 } })] : []), ui.v(words, { spacing: tall ? 7 : 4, width: 'fill' })], { height: 'fill', width: 'fill' }) };
}
