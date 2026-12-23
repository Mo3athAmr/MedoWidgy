/*{"id":"github","name":"Code City","summary":"Every day you write code puts up a building, along with review requests","symbol":"chevron.left.forwardslash.chevron.right","category":"خدمات","sizes":["small","medium","large","extraLarge"],"hosts":[],"services":["github"],"refresh":60,"step":0,"options":[]}*/
const D = 86400000, key = (ms) => fmt.date(ms, { locale: 'en-CA', year: 'numeric', month: '2-digit', day: '2-digit' });
const COMMITS = ['GITHUB_SEARCH_COMMITS', 'GITHUB_SEARCH_COMMITS_BY_AUTHOR'], ISSUES = ['GITHUB_SEARCH_ISSUES_AND_PULL_REQUESTS', 'GITHUB_SEARCH_ISSUES'];
function load(ctx) {
  const me = service.run('github', ['GITHUB_GET_THE_AUTHENTICATED_USER'], {}), login = service.pick(me, 'login');
  const days = {}, repos = {}; let last = null, oldest = null, full = false;
  for (let page = 1; page <= 3; page++) {
    const r = service[page === 1 ? 'run' : 'maybe']('github', COMMITS, { q: `author:${login} author-date:>=${key(ctx.now - 83 * D)}`, sort: 'author-date', order: 'desc', per_page: 100, page });
    const items = r ? service.list(r, 'items') : [];
    for (const c of items) {
      const at = Date.parse(service.pick(c.commit || c, 'date')); if (!at) continue;
      const k = key(at), repo = String(service.pick(c.repository || {}, 'name') || '');
      days[k] = (days[k] || 0) + 1; oldest = at; if (repo) repos[repo] = (repos[repo] || 0) + 1;
      if (!last) last = { repo, text: String(service.pick(c, 'message') || '').split('\n')[0].slice(0, 80), at };
    }
    full = items.length === 100; if (!full) break;
  }
  const count = (q) => { const r = service.maybe('github', ISSUES, { q, per_page: 1 }); return r ? +service.pick(r, 'total_count') || 0 : null; };
  return { login, days, last, oldest: full ? oldest : null, repos: Object.entries(repos).sort((a, b) => b[1] - a[1]).slice(0, 4),
    review: count('is:open is:pr review-requested:' + login), mine: count('is:open is:pr author:' + login), issues: count('is:open is:issue assignee:' + login) };
}
function sample(ctx) {
  const r = random(21), days = {};
  for (let i = 0; i < 84; i++) { const week = new Date(ctx.now - i * D).getDay(), v = r(); if (week !== 5 && v > 0.24) days[key(ctx.now - i * D)] = Math.ceil(v * v * 11); }
  days[key(ctx.now)] = 5;
  return { login: 'octocat', days, last: { repo: 'widgety', text: 'Add skyline template', at: ctx.now - 34 * 60000 }, repos: [['widgety', 96], ['api', 41], ['site', 23], ['tools', 9]], review: 3, mine: 2, issues: 6 };
}
/** مدينة بمنظور مايل: عمود لكل أسبوع وصف لكل يوم */
function city(d, ctx, X, Y, a, weeks, rise) {
  const out = [], b = a * 0.5, dow = +new Date(Date.parse(key(ctx.now) + 'T12:00:00Z')).getUTCDay(), max = Math.max(4, ...Object.values(d.days));
  const tone = [['#1B2A38', '#13202C', '#0F1A24'], ['#1F6B4A', '#175239', '#103D2A'], ['#2C9A62', '#21774B', '#175A38'], ['#46C97B', '#33A161', '#247D49'], ['#A6F2A8', '#6DD484', '#48AE66']];
  for (let s = 0; s < weeks + 6; s++) for (let r = Math.max(0, s - weeks + 1); r < 7 && r <= s; r++) {
    const c = s - r, back = (weeks - 1 - c) * 7 + (dow - r); if (back < 0) continue;
    const n = d.days[key(ctx.now - back * D)] || 0, q = n ? 3 + Math.min(1, n / max) * rise : 2, x = X + (c - r) * a, y = Y + (c + r) * b, t = tone[n ? Math.min(4, 1 + Math.floor(n / max * 3.99)) : 0], g = 0.9;
    out.push({ d: draw.poly([[x - a * g, y - q], [x, y + b * g - q], [x, y + b * g], [x - a * g, y]]), fill: t[2] }, { d: draw.poly([[x + a * g, y - q], [x, y + b * g - q], [x, y + b * g], [x + a * g, y]]), fill: t[1] }, { d: draw.poly([[x, y - b * g - q], [x + a * g, y - q], [x, y + b * g - q], [x - a * g, y - q]]), fill: t[0] });
    if (n && q > 13) { const win = []; for (let v = 5; v < q - 3; v += 6) win.push(draw.rect(x - a * 0.62, y - v + b * 0.2, a * 0.2, 2.2)); out.push({ d: win.join(''), fill: '#FFE9A8', opacity: 0.85 }); }
  }
  return out;
}
function render(ctx) {
  const d = ctx.data, w = ctx.width, h = ctx.height, sub = '#8FA6B8', sky = { gradient: 'linear', colors: ['#0A1420', '#13283A'] };
  const T = (v, s, o) => ui.text(v, s, { color: '#F1F7F4', ...o });
  if (!d) return { background: sky, content: service.off(ctx, 'github', 'Code City', { ink: '#F1F7F4', sub }) };
  const r = random(5), stars = { d: Array.from({ length: 26 }, () => draw.circle(r() * w, r() * h * 0.42, 0.4 + r() * 0.8)).join(''), fill: 'white/0.5' };
  const today = d.days[key(ctx.now)] || 0; let streak = 0; for (let i = today ? 0 : 1; d.days[key(ctx.now - i * D)]; i++) streak++;
  const week = Array.from({ length: 7 }, (_, i) => d.days[key(ctx.now - i * D)] || 0).reduce((x, y) => x + y, 0);
  const known = d.oldest ? Math.max(3, Math.floor((ctx.now - d.oldest) / D / 7)) : 12, logo = (s) => ({ type: 'image', id: 'logo', url: 'logo:github', mode: 'fit', width: s, height: s, fallback: 'chevron.left.forwardslash.chevron.right', background: 'white', radius: s / 2 });
  const hero = (s) => ui.v([T(streak, s, { id: 'streak', weight: 'heavy', design: 'rounded', color: '#A6F2A8' }), T(streak === 1 ? 'day streak' : streak === 2 ? 'day streak' : streak > 10 || !streak ? 'day streak' : 'day streak', s > 45 ? 15 : 12, { id: 'label', font: 'Tajawal-Bold' })], { spacing: s > 45 ? -6 : -3 });
  if (ctx.family === 'small') return { background: sky, padding: { top: 10, h: 14, bottom: 0 }, backdrop: ui.canvas(w, h, [stars, ...city(d, ctx, w * 0.53, h * 0.6, w * 0.07, Math.min(4, known), 26)]),
    content: ui.v([hero(38), ui.gap()], { height: 'fill', width: 'fill' }) };
  const wk = Math.min(known, 12), stat = (v, t, id) => ui.v([T(v === null ? '?' : v, 22, { id, weight: 'bold', design: 'rounded' }), T(t, 12, { id: id + '-t', color: sub })], { align: 'center', width: 'fill', anchor: 'center' });
  if (ctx.family === 'medium') return { background: sky, padding: { v: 14, h: 18 }, backdrop: ui.canvas(w, h, [stars, ...city(d, ctx, w * 0.25, h * 0.31, Math.min(w * 0.56 / (wk + 7), 12), wk, 30)]),
    content: ui.h([ui.v([hero(44), ui.gap(), T(d.review ? 'To review: ' + d.review : 'Today: ' + today, 13, { id: 'review', weight: 'semibold' }), T('This week: ' + week, 12, { id: 'week', color: sub })], { height: 'fill' }), ui.gap()], { width: 'fill', height: 'fill' }) };
  const tall = ctx.family === 'extraLarge', a = Math.min((w - 20) / (wk + 7), 21);
  const latest = d.last && ui.v([T(d.last.text, 14, { id: 'commit', weight: 'semibold', lines: 1 }), T(d.last.repo, 12, { id: 'repo', color: sub })], { width: 'fill', spacing: 1 });
  const row = ui.h([stat(d.review, 'To review', 'review'), stat(d.mine, 'My requests', 'mine'), stat(d.issues, 'issues', 'issues')], { width: 'fill' });
  const top = (tall ? d.repos : []).reduce((m, x) => Math.max(m, x[1]), 1);
  const list = tall ? d.repos.map(([name, n], i) => ui.h([T(name, 13, { id: 'r' + i, width: 92 }), { type: 'progress', value: n / top, color: '#46C97B', track: 'white/0.1', thickness: 6 }, T(n, 13, { id: 'n' + i, weight: 'bold', width: 30, anchor: 'trailing' })], { spacing: 8, width: 'fill' })) : [];
  return { background: sky, padding: { top: 16, h: 20, bottom: 16 }, backdrop: ui.canvas(w, h, [stars, ...city(d, ctx, 10 + 7 * a, h * (tall ? 0.25 : 0.34), a, wk, tall ? 66 : 46)]),
    content: ui.v([ui.h([hero(tall ? 72 : 56), ui.gap(), logo(tall ? 34 : 28)], { width: 'fill', align: 'top' }), ui.gap(), ...(tall ? [row, { type: 'divider', color: 'white/0.14', padding: { v: 10 } }, ui.v(list, { spacing: 8, width: 'fill' }), { type: 'divider', color: 'white/0.14', padding: { v: 10 } }, latest] : [row])], { width: 'fill', height: 'fill' }) };
}

const __draw = render;
render = (ctx) => { const t = __draw(ctx); if (t && t.backdrop && (false || ["medium"].includes(ctx.family))) t.backdrop.mirror = true; return t; };
