/*{"id":"channel","name":"Channel TV","summary":"Your subscribers on an old TV, with your latest videos","symbol":"play.tv.fill","category":"خدمات","sizes":["small","medium","large","extraLarge"],"hosts":["i.ytimg.com"],"services":["youtube"],"refresh":120,"step":0,"options":[{"key":"channel","label":"Channel (optional), such as @name","type":"text","default":""}]}*/
const S = 'youtube';
function load(ctx) {
  const name = String(ctx.options.channel || '').trim(); let id = null, info = null;
  if (name) id = /^UC[\w-]{20,}$/.test(name) ? name : service.pick(service.run(S, ['YOUTUBE_GET_CHANNEL_ID_BY_HANDLE'], { channel_handle: name[0] === '@' ? name : '@' + name }), 'channelId', 'id');
  info = service.maybe(S, ['YOUTUBE_GET_CHANNEL_STATISTICS', 'YOUTUBE_LIST_CHANNELS'], id ? { id, part: 'snippet,statistics,contentDetails' } : { mine: true, part: 'snippet,statistics,contentDetails' });
  if (!info || service.pick(info, 'subscriberCount') === undefined) throw new Error('Enter your channel\'s name in the widget settings');
  id = id || (service.list(info, 'items')[0] || {}).id;
  const list = id ? service.list(service.maybe(S, ['YOUTUBE_LIST_CHANNEL_VIDEOS'], { channelId: id, maxResults: 5 }) || [], 'items') : [], subs = +service.pick(info, 'subscriberCount') || 0;
  const old = ctx.data && ctx.data.log || [], today = fmt.date(ctx.now, { locale: 'en-CA', year: 'numeric', month: '2-digit', day: '2-digit' });
  return { name: String(service.pick(service.list(info, 'items')[0] || info, 'title') || '').slice(0, 40), subs, views: +service.pick(info, 'viewCount') || 0, count: +service.pick(info, 'videoCount') || 0,
    log: [...old.filter(x => x[0] !== today), [today, subs]].slice(-30), videos: list.map(v => ({ title: String(service.pick(v, 'title') || '').slice(0, 80), at: Date.parse(service.pick(v, 'publishedAt')) || null, id: service.pick(v, 'videoId') })).filter(v => v.title).slice(0, 5) };
}
function sample(ctx) { const D = 86400000; return { name: 'My Channel', subs: 48213, views: 3921400, count: 126, log: Array.from({ length: 12 }, (_, i) => ['d' + i, 47100 + i * 101]), videos: [['How I built a widget app from scratch', 1], ['10 best iPhone widgets', 6], ['Live Activities explained', 13], ['My room after a tidy-up', 21]].map(([title, n]) => ({ title, at: ctx.now - n * D })) }; }
/** تلفزيون خشب: الشاشة على اليسار والأزرار يمين */
function tv(x, y, W, H) {
  const sx = x + W * 0.06, sy = y + H * 0.1, sw = W * 0.7, sh = H * 0.8, kx = x + W * 0.88, lines = [];
  for (let i = 0; i < 5; i++) lines.push(draw.rect(x + W * 0.81, y + H * 0.62 + i * H * 0.055, W * 0.14, 1.6, 0.8));
  return { sx, sy, sw, sh, items: [{ d: draw.line(x + W * 0.36, y - H * 0.2, x + W * 0.47, y + 2) + draw.line(x + W * 0.66, y - H * 0.24, x + W * 0.52, y + 2), stroke: '#3B2A22', lineWidth: 2.4, cap: 'round' }, { d: draw.circle(x + W * 0.36, y - H * 0.2, 3) + draw.circle(x + W * 0.66, y - H * 0.24, 3), fill: '#3B2A22' },
    { d: draw.poly([[x + W * 0.16, y + H - 3], [x + W * 0.24, y + H - 3], [x + W * 0.18, y + H * 1.12], [x + W * 0.13, y + H * 1.12]]) + draw.poly([[x + W * 0.76, y + H - 3], [x + W * 0.84, y + H - 3], [x + W * 0.87, y + H * 1.12], [x + W * 0.82, y + H * 1.12]]), fill: '#3B2A22' },
    { d: draw.rect(x, y, W, H, H * 0.14), fill: '#8A4B2D' }, { d: draw.rect(x + 4, y + 4, W - 8, H - 8, H * 0.11), fill: '#A9623C' }, { d: draw.rect(sx - 5, sy - 5, sw + 10, sh + 10, sh * 0.2), fill: '#2A1C17' }, { d: draw.rect(sx, sy, sw, sh, sh * 0.17), fill: { gradient: 'radial', colors: ['#FF5A4A', '#D3202B'], radius: sw * 0.62 } },
    { d: `M${sx + sw * 0.08} ${sy + sh * 0.3}Q${sx + sw * 0.08} ${sy + sh * 0.1} ${sx + sw * 0.24} ${sy + sh * 0.1}`, stroke: 'white/0.5', lineWidth: 2.5, cap: 'round' }, { d: draw.circle(kx, y + H * 0.24, H * 0.085) + draw.circle(kx, y + H * 0.46, H * 0.085), fill: '#F0D9A8' }, { d: draw.line(kx, y + H * 0.24, kx, y + H * 0.175) + draw.line(kx, y + H * 0.46, kx + H * 0.05, y + H * 0.42), stroke: '#3B2A22', lineWidth: 2 }, { d: lines.join(''), fill: '#5E3120' }] };
}
function render(ctx) {
  const d = ctx.data, w = ctx.width, h = ctx.height, ink = '#33241D', sub = '#7A5F4F', background = '#F2DFC0', T = (v, s, o) => ui.text(v, s, { color: ink, ...o }), F = 'Tajawal-Bold';
  if (!d) return { background, content: ctx.error && /settings/.test(ctx.error) ? ui.v([ui.gap(), T('Enter your channel\'s name', 17, { font: F }), T('In the widget\'s settings in the app', 12, { color: sub, lines: 2 }), ui.gap()], { height: 'fill' }) : service.off(ctx, S, 'Your channel', { ink, sub }) };
  const gain = d.log.length > 1 ? d.subs - d.log[0][1] : 0, floor = { d: draw.rect(0, h * 0.86, w, h * 0.14), fill: '#DDBE92' }, num = d.subs < 100000 ? fmt.number(d.subs) : fmt.compact(d.subs);
  const screen = (t, s) => [{ text: num, x: t.sx + t.sw / 2, y: t.sy + t.sh * 0.44, size: Math.min(s, t.sw / (num.length * 0.6)), weight: 'heavy', fontWidth: 'condensed', color: 'white' }, { text: 'subscribers', x: t.sx + t.sw / 2, y: t.sy + t.sh * 0.77, size: s * 0.36, font: F, color: 'white' }];
  if (ctx.family === 'small') { const t = tv(w * 0.09, h * 0.27, w * 0.82, h * 0.54); return { background, backdrop: ui.canvas(w, h, [floor, ...t.items, ...screen(t, 34)]), content: ui.gap() }; }
  const up = gain > 0 ? '+' + fmt.number(gain) : null, video = (v, i, s) => ui.h([ui.sym('play.fill', 10, { color: '#D3202B', width: 14 }), T(v.title, s, { id: 'v' + i, weight: 'semibold', width: 'fill', lines: 1 }), v.at ? T(fmt.dayDiff(v.at, ctx.now) === 0 ? 'Today' : plural(-fmt.dayDiff(v.at, ctx.now), ['day', '2 days', 'days', 'day']) + ' ago', 11, { id: 't' + i, color: sub }) : null], { spacing: 7, width: 'fill' });
  if (ctx.family === 'medium') {
    const H = h * 0.56, W = H * 1.62, t = tv(16, h * 0.26, W, H);
    return { background, padding: { v: 16, leading: 18, trailing: W + 32 }, backdrop: ui.canvas(w, h, [floor, ...t.items, ...screen(t, 34)]), content: ui.v([T(d.name, 17, { id: 'name', font: F, lines: 2 }), up ? T(up + ' new', 13, { id: 'gain', weight: 'bold', color: '#1F7A4D' }) : null, ui.gap(), d.videos[0] ? T(d.videos[0].title, 13, { id: 'v0', lines: 2, weight: 'semibold' }) : null, T(fmt.compact(d.views) + ' views', 12, { id: 'views', color: sub })], { width: 'fill', height: 'fill', spacing: 1 }) };
  }
  const tall = ctx.family === 'extraLarge', H = h * (tall ? 0.31 : 0.42), W = Math.min(w * 0.8, H * 1.6), y = h * (tall ? 0.1 : 0.12), t = tv((w - W) / 2, y, W, H), f = y + H * 1.1;
  const stat = (v, l, id) => ui.v([T(v, 21, { id, weight: 'bold' }), T(l, 12, { id: id + 't', color: sub })], { width: 'fill', align: 'center', anchor: 'center' });
  return { background, padding: { top: f + 14, h: 22, bottom: 18 }, backdrop: ui.canvas(w, h, [{ d: draw.rect(0, f - 8, w, h), fill: '#E8CDA2' }, ...t.items, ...screen(t, tall ? 58 : 50)]),
    content: ui.v([ui.h([T(d.name, 18, { id: 'name', font: F }), ui.gap(), up ? T(up + ' new', 14, { id: 'gain', weight: 'bold', color: '#1F7A4D' }) : null], { width: 'fill' }), ui.gap(), ...(tall ? [ui.h([stat(fmt.compact(d.views), 'Views', 'views'), stat(fmt.number(d.count), 'Videos', 'count')], { width: 'fill' }), ui.gap(), d.log.length > 3 ? { type: 'chart', values: d.log.map(x => x[1]), kind: 'area', color: '#D3202B', height: 54, width: 'fill' } : null, ui.gap()] : []), ui.v(d.videos.slice(0, tall ? 4 : 3).map((v, i) => video(v, i, 14)), { spacing: tall ? 10 : 7, width: 'fill' })], { width: 'fill', height: 'fill' }) };
}

const __draw = render;
render = (ctx) => { const t = __draw(ctx); if (t && t.backdrop && (false || ["medium"].includes(ctx.family))) t.backdrop.mirror = true; return t; };
