/*{"id":"match","name":"Match Day","summary":"The next match, and the score while it's played","symbol":"soccerball","category":"رياضة","sizes":["small","medium","large","extraLarge","live"],"hosts":["site.api.espn.com","a.espncdn.com"],"refresh":30,"step":0,"options":[{"key":"team","label":"Team","type":"choice","default":"Real Madrid","choices":["Real Madrid","Barcelona","Al Hilal","Al Nassr","Al Ittihad","Al Ahli"]}]}*/
const TEAMS = { 'Real Madrid': 86, 'Barcelona': 83, 'Al Hilal': 929, 'Al Nassr': 817, 'Al Ittihad': 2276, 'Al Ahli': 8346 };
// المصدر ما يرسل ألوان الفرق دائماً
const COLORS = { 86: '#F4F1E8', 83: '#A50044', 929: '#0B4EA2', 817: '#FFD200', 2276: '#F2B705', 8346: '#0B7A4B', 1068: '#C8102E', 244: '#0067B1', 243: '#D81E2C', 94: '#F18E00', 93: '#C8102E', 89: '#0067B1', 102: '#FFE14D' };
const SPARE = ['#1F3A5F', '#7A1F2B', '#1E6B52', '#5B2A6E', '#B4531A', '#20343C'];
const LEAGUES = { 'esp.1': 'La Liga', 'uefa.champions': 'Champions League', 'esp.copa_del_rey': 'Copa del Rey', 'esp.super_cup': 'Super Cup', 'ksa.1': 'Saudi Pro League', 'afc.champions': 'AFC Champions League', 'fifa.cwc': 'Club World Cup' };

const MIN = 60000, HOUR = 3600000;
const baseOf = (clock, now, old) => { const p = /^\d/.test(clock) ? clock.match(/\d+/g) : null; if (!p) return null; const est = now - (+p[0] + (+p[1] || 0) - 0.5) * MIN; return old && Math.abs(old - est) < 90000 ? old : est; };
const clockOf = (st) => /HALFTIME|HALF_TIME/.test((st.type || {}).name || '') ? 'Half-time' : /SHOOTOUT/.test((st.type || {}).name || '') ? 'Penalties' : st.displayClock || '';

// النشاط الحي: نحدث هذي المباراة لحالها
function follow(ctx) {
  const m = ctx.data.match;
  if (!m || !m.id || !m.league || m.state === 'post' || ctx.now < m.at - 20 * MIN) return null;
  const root = 'https://site.api.espn.com/apis/site/v2/sports/soccer/' + m.league + '/', d = (x) => new Date(x).toISOString().slice(0, 10).replace(/-/g, '');
  let c = null, box = null;
  try { const e = (http.getJSON(root + 'scoreboard?limit=200&dates=' + d(m.at - 24 * HOUR) + '-' + d(m.at + 24 * HOUR)).events || []).find(x => String(x.id) === String(m.id)); if (e) c = { ...e.competitions[0], status: e.competitions[0].status || e.status }; } catch (e) { console.log(String(e)); }
  const more = () => { const s = http.getJSON(root + 'summary?event=' + m.id); box = (s.boxscore || {}).teams || []; return s.header.competitions[0]; };
  if (!c) c = more();
  const st = c.status, state = (st.type || {}).state || m.state, clock = clockOf(st), of = (list, t) => (list || []).find(x => +((x.team || {}).id || x.id) === t.id);
  const read = (x, k) => { const v = ((x || {}).statistics || []).find(y => y.name === k); return v ? parseFloat(v.displayValue != null ? v.displayValue : v.value) : NaN; };
  let list = c.competitors;
  if (state !== 'pre' && isNaN(read(of(list, m.teams[0]), 'possessionPct'))) { try { if (!box) more(); list = box; } catch (e) { console.log(String(e)); } }
  const pair = (k) => { const v = m.teams.map(t => read(of(list, t), k)); return v.some(isNaN) ? null : v; };
  const stats = { ball: pair('possessionPct'), shots: pair('totalShots'), target: pair('shotsOnTarget') };
  const tally = (t) => { const x = of(c.competitors, t), s = x && x.score; return s == null ? t.score : typeof s === 'object' ? s.displayValue : s; };
  return { ...ctx.data, match: { ...m, state, clock, seen: ctx.now, base: state === 'in' ? baseOf(clock, ctx.now, m.base) : null, stats: stats.ball || stats.shots ? stats : m.stats, teams: m.teams.map(t => ({ ...t, score: tally(t) })) } };
}

function load(ctx) {
  if (ctx.live && ctx.data) { const now = follow(ctx); if (now) return now; }
  const id = TEAMS[ctx.options.team] || 86, root = 'https://site.api.espn.com/apis/site/v2/sports/soccer/all/teams/' + id + '/schedule';
  const events = [];
  for (const q of ['?fixture=true', '']) { try { events.push(...(http.getJSON(root + q).events || [])); } catch (e) { console.log(String(e)); } }
  if (!events.length) throw new Error('no fixtures');
  const side = (c) => ({ id: +c.team.id, name: c.team.shortDisplayName || c.team.displayName, logo: ((c.team.logos || [])[0] || {}).href || c.team.logo || null, color: c.team.color ? '#' + c.team.color : null, score: c.score ? (c.score.displayValue || c.score) : null });
  const list = events.map(e => { const c = e.competitions[0], st = (c.status || e.status).type;
    return { id: e.id, seen: ctx.now, at: Date.parse(e.date), state: st.state, clock: clockOf(c.status || e.status), league: (e.league || {}).slug || '', leagueName: (e.league || {}).name || '', teams: c.competitors.slice().sort((a, b) => (a.homeAway === 'home' ? -1 : 1)).map(side) }; }).sort((a, b) => a.at - b.at);
  const live = list.find(m => m.state === 'in'), last = list.filter(m => m.state === 'post').pop(), next = list.find(m => m.state === 'pre' && m.at > ctx.now - 7200000);
  // النتيجة تبقى 6 ساعات بعد المباراة، ثم ننتقل للي بعدها
  const m = live || (last && ctx.now - last.at < 8 * 3600000 ? last : null) || next || last;
  const was = (ctx.data || {}).match || {};
  if (m && m.state !== 'pre') { if (was.id === m.id) m.stats = was.stats; if (m.state === 'in') m.base = baseOf(m.clock, ctx.now, was.id === m.id ? was.base : null); }
  return { match: m, next: list.filter(x => x.state === 'pre' && x !== m && x.at > ctx.now).slice(0, 5), past: list.filter(x => x.state === 'post' && x !== m).slice(-3).reverse() };
}
function sample(ctx) { return { demo: { at: ctx.now - 71.4 * MIN, state: 'in', clock: "72'", base: ctx.now - 71.4 * MIN, seen: ctx.now, league: 'esp.1', stats: { ball: [54, 46], shots: [9, 12], target: [4, 5] }, teams: [{ name: 'Real Madrid', color: '#F4F1E8', score: 2 }, { name: 'Sevilla', color: '#C8102E', score: 2 }] }, match: { at: ctx.now + 29 * 3600000, state: 'pre', clock: '', league: 'esp.1', teams: [{ name: 'Real Madrid', color: '#F4F1E8' }, { name: 'Sevilla', color: '#C8102E' }] }, next: [['Girona', 5], ['Real Madrid', 9, 'Getafe'], ['Villarreal', 13]].map(([a, d, b]) => ({ at: ctx.now + d * 86400000, state: 'pre', league: 'esp.1', teams: [{ name: a }, { name: b || 'Real Madrid' }] })), past: [['Real Madrid', 3, 'Levante', 1], ['Betis', 1, 'Real Madrid', 2]].map(([a, x, b, y], i) => ({ at: ctx.now - (i * 4 + 3) * 86400000, state: 'post', league: 'esp.1', teams: [{ name: a, score: x }, { name: b, score: y }] })) }; }

function light(hex) { const n = parseInt((hex || '#222222').slice(1), 16); return ((n >> 16) * 299 + ((n >> 8) & 255) * 587 + (n & 255) * 114) / 1000 > 150; }

// المباراة الجارية أو اللي قربت، ثم الجاية بعدها
// كل رقم بجهة فريقه. نص واحد مثل ‎2 - 1 ينعكس داخل تصميم من اليمين لليسار
function goals(a, b, size, o) { return ui.h([a, null, b].map(t => t ? ui.text(t.score || 0, size, { color: 'white', weight: 'heavy', monospacedDigit: true, ...o }) : ui.text('-', Math.max(11, size * 0.8), { color: 'white/0.6', weight: 'bold' })), { spacing: size * 0.2, align: 'center' }); }
function live(ctx) {
  const D = ctx.data;
  if (!D) return [];
  const list = ctx.sample && D.demo ? [D.demo] : [D.match, ...(D.next || [])].filter(m => m && (m.state === 'in' || m.state === 'pre' && m.at > ctx.now - 3 * HOUR && m.at < ctx.now + 168 * HOUR || m.state === 'post' && ctx.now - m.at < 3 * HOUR)).slice(0, 3);
  return list.map(m => {
    const [a, b] = m.teams, pre = m.state === 'pre', on = m.state === 'in', began = pre && ctx.now >= m.at, green = '#5BE584';
    const crest = (t, n) => t.logo ? { type: 'image', url: t.logo, width: n, height: n, fallback: 'shield.fill' } : ui.sym('shield.fill', n * 0.8, { color: t.color || 'white' });
    const text = (v, n, o) => ui.text(v, n, { color: 'white', weight: 'bold', align: 'center', monospacedDigit: true, ...o });
    const clock = (n) => on ? (m.base ? ui.live(m.base, 'timer', n, { hours: false, color: green, weight: 'bold', align: 'center', width: n * 4 }) : text(m.clock || 'Live', n, { color: green })) : pre ? (began ? text('Started', n, { color: green }) : ui.live(m.at, 'timer', n, { color: green, weight: 'bold', align: 'center', width: n * 4 })) : text('Full time', n, { color: green });
    const side = (t) => ui.v([crest(t, 44), text(t.name, 12, { maxWidth: 84 })], { align: 'center', spacing: 4, width: 88, anchor: 'center' });
    return { key: 'm' + (m.id || m.at), start: m.at - 15 * MIN, end: pre ? m.at : on ? (m.seen || ctx.now) + 10 * MIN : m.at + 3 * HOUR, finished: m.state === 'post', after: pre || on, poll: on ? 20 : 60, tint: green, mark: pre ? null : (a.score || 0) + '-' + (b.score || 0),
      title: a.name + ' - ' + b.name, line: pre ? (began ? 'Kick-off' : 'Starting soon') : a.name + ' ' + (a.score || 0) + ', ' + b.name + ' ' + (b.score || 0) + '  ' + (on ? m.clock : 'Full time'),
      compactLeading: ui.h([crest(a, 23), pre ? null : text(a.score || 0, 16)], { spacing: 5 }), compactTrailing: pre ? clock(13) : ui.h([text(b.score || 0, 16), crest(b, 23)], { spacing: 5 }), minimal: pre ? crest(a, 22) : goals(a, b, 13),
      expanded: { leading: side(a), trailing: side(b), center: ui.v([pre ? text('VS', 22, { opacity: 0.6 }) : goals(a, b, 34), clock(15)], { align: 'center', width: 120, anchor: 'center' }), bottom: m.stats ? numbers(m.stats, 322) : text(LEAGUES[m.league] || m.leagueName || '', 12, { opacity: 0.65, width: 'fill', anchor: 'center', padding: { v: 6 } }) } };
  });
}
// مراحل تجريبية بنفس الفريقين
function scenes(ctx) {
  const g = (ctx.data && ctx.data.match) || sample(ctx).match;
  const at = (name, ago, state, x, y, clock, stats) => ({ name, data: { next: [], past: [], match: { ...g, id: 'demo', state, at: ctx.now - ago * MIN, seen: ctx.now, clock, base: /^\d/.test(clock) ? ctx.now - (parseInt(clock) - 0.5) * MIN : null, stats: stats ? { ball: stats[0], shots: stats[1], target: stats[2] } : null, teams: g.teams.map((t, i) => ({ ...t, score: i ? y : x })) } } });
  return [at('Before kick-off', -9, 'pre', 0, 0, ''), at('First half', 24, 'in', 0, 1, "24'", [[48, 52], [3, 5], [1, 3]]), at('Half-time', 50, 'in', 1, 1, 'Half-time', [[51, 49], [7, 6], [3, 3]]), at('Second half', 90, 'in', 2, 1, "72'", [[54, 46], [11, 9], [5, 4]]), at('Full time', 116, 'post', 3, 1, '', [[55, 45], [14, 10], [7, 4]])];
}
function numbers(S, w) {
  const cw = (w - 28) / 3, green = '#5BE584';
  const one = (p, name, pct) => {
    if (!p) return null;
    const sum = p[0] + p[1], bw = cw - (pct ? 58 : 40), first = Math.max(4, Math.min(bw - 6, (bw - 2) * (sum ? p[0] / sum : 0.5)));
    const bar = (n, c) => ({ type: 'shape', kind: 'capsule', fill: c, width: n, height: 5 }), num = (v) => ui.text(Math.round(v) + (pct ? '%' : ''), 12, { color: 'white', weight: 'bold', monospacedDigit: true, width: pct ? 27 : 18, align: 'center', anchor: 'center' });
    return ui.v([ui.text(name, 11, { color: 'white/0.65', weight: 'medium', align: 'center' }), ui.h([num(p[0]), bar(first, green), bar(bw - 2 - first, 'white/0.3'), num(p[1])], { align: 'center', spacing: 2 })], { align: 'center', spacing: 3, width: cw, anchor: 'center' });
  };
  return ui.h([one(S.ball, 'Possession', true), one(S.shots, 'Shots'), one(S.target, 'On target')], { spacing: 14, width: w, anchor: 'center', align: 'center' });
}

function render(ctx) {
  const D0 = ctx.data, near = D0 && [D0.match, ...(D0.next || [])].filter(Boolean).find(x => x.state === 'in' || ctx.now >= x.at - 15 * MIN && ctx.now < x.at + 3 * HOUR);
  const m = D0 && (ctx.family === 'live' ? (ctx.sample && D0.demo) || near || D0.match : D0.match);
  if (!m) return { background: '#12351F', content: ui.text('Couldn\'t get the fixtures', 15, { color: 'white', lines: 2 }) };
  const w = ctx.width, h = ctx.height, [a, b] = m.teams;
  const shade = (t) => t.color || COLORS[t.id] || SPARE[(t.id || 0) % SPARE.length];
  let ca = shade(a), cb = shade(b);
  if (ca.toLowerCase() === cb.toLowerCase()) cb = '#1B1B1F';
  const ia = light(ca) ? '#15151A' : 'white', ib = light(cb) ? '#15151A' : 'white';
  // القطر يقسم الويدجت بين لون الفريقين، وشعار كل فريق مقصوص في زاويته
  const crest = (t, x, y, size, ink) => t.logo
    ? { type: 'image', url: t.logo, width: size, height: size, x, y }
    : ui.canvas(100, 100, [{ d: 'M50 4C66 14 82 16 94 14C98 56 82 84 50 97C18 84 2 56 6 14C18 16 34 14 50 4Z', stroke: ink, lineWidth: 5 }, { text: (t.name || '?')[0], x: 50, y: 50, size: 46, weight: 'black', color: ink }], { width: size, height: size, x, y });
  if (ctx.family === 'large' || ctx.family === 'extraLarge') {
    // ملصق المباراة فوق، ومفكرة المباريات تحت
    const tall = ctx.family === 'extraLarge', H = h * (tall ? 0.47 : 0.54), cut = 34, dark = '#101014', D = ctx.data, C = tall ? 96 : 84;
    const over = m.state !== 'pre', diff = fmt.dayDiff(m.at, ctx.now), when = diff === 0 ? 'Today' : diff === 1 ? 'Tomorrow' : fmt.date(m.at, { weekday: 'long', day: 'numeric', month: 'short' });
    const scene = ui.canvas(w, h, [{ d: draw.rect(0, 0, w, H), fill: cb }, { d: draw.poly([[w, 0], [w / 2 - cut, 0], [w / 2 + cut, H], [w, H]]), fill: ca }, { d: draw.line(w / 2 - cut, 0, w / 2 + cut, H), stroke: 'white', lineWidth: 3 }, { d: draw.rect(0, H, w, h - H), fill: dark }]);
    const big = (t, ink) => ui.v([crest(t, 0, 0, C, ink), ui.text(t.name, 16, { color: ink, weight: 'bold', align: 'center' })], { align: 'center', spacing: 8, width: 'fill', anchor: 'center' });
    const mid = ui.v(over ? [goals(a, b, 30, { fontWidth: 'condensed' }), ui.text(m.state === 'in' ? 'Live ' + m.clock : 'Full time', 12, { color: m.state === 'in' ? '#5BE584' : 'white/0.7', weight: 'semibold' })] : [ui.text(fmt.time(m.at), 21, { color: 'white', weight: 'bold' }), m.at - ctx.now < 86400000 ? ui.live(m.at, 'timer', 13, { color: '#5BE584', width: 64, align: 'center' }) : null], { align: 'center', background: dark, radius: 16, padding: { h: 12, v: 8 } });
    const poster = ui.v([ui.text((LEAGUES[m.league] || m.leagueName || '') + '  ·  ' + when, 12, { color: 'white', weight: 'semibold', background: dark, radius: 9, padding: { h: 10, v: 4 } }), ui.gap(), ui.h([big(a, ia), mid, big(b, ib)], { width: 'fill' }), ui.gap()], { align: 'center', width: 'fill', height: H - 14 });
    const row = (g) => ui.h([ui.text(g.teams[0].name, 13, { color: 'white', weight: 'medium', width: 'fill', anchor: 'leading' }), g.state === 'post' ? { ...goals(g.teams[0], g.teams[1], 13), width: 74, anchor: 'center' } : ui.text(fmt.date(g.at, { day: 'numeric', month: 'short' }), 12, { color: '#5BE584', weight: 'bold', width: 74, anchor: 'center', align: 'center' }), ui.text(g.teams[1].name, 13, { color: 'white', weight: 'medium', width: 'fill', anchor: 'trailing', align: 'trailing' })], { width: 'fill', height: tall ? 32 : 27 });
    const title = (t) => ui.text(t, 13, { font: 'Tajawal-Bold', color: 'white/0.6', width: 'fill', padding: { top: 2 } });
    const next = (D.next || []).slice(0, tall ? 5 : 3), past = (D.past || []).slice(0, 3);
    const notes = tall ? [title('Upcoming matches'), ...(next.length ? next.map(row) : [ui.text('No date announced yet', 13, { color: 'white/0.7' })]), ui.gap(), past.length ? { type: 'divider', color: 'white/0.14' } : null, past.length ? ui.gap() : null, past.length ? title('Latest results') : null, ...past.map(row)] : [title('After that'), ...next.map(row)];
    return { background: dark, backdrop: scene, padding: { top: 12, h: 0, bottom: 14 }, content: ui.v([poster, ui.v(notes, { width: 'fill', height: 'fill', padding: { h: 20, top: 14 }, spacing: 2 })], { width: 'fill', height: 'fill' }) };
  }
  if (ctx.family === 'live') {
    const dark = '#101014', green = '#5BE584', H = 106, cut = 20, on = m.state === 'in', pre = m.state === 'pre', began = pre && ctx.now >= m.at, old = on && ctx.now > (m.seen || ctx.now) + 10 * MIN - 1000;
    const scene = ui.canvas(w, h, [{ d: draw.rect(0, 0, w, h), fill: dark }, { d: draw.rect(0, 0, w, H), fill: cb }, { d: draw.poly([[w, 0], [w / 2 - cut, 0], [w / 2 + cut, H], [w, H]]), fill: ca }, { d: draw.line(w / 2 - cut, 0, w / 2 + cut, H), stroke: 'white', lineWidth: 2.5 }]);
    const t = (v, n, o) => ui.text(v, n, { color: 'white', weight: 'bold', align: 'center', monospacedDigit: true, ...o });
    const under = old ? t('Last update ' + fmt.time(m.seen), 11, { color: green }) : on ? (m.base ? ui.live(m.base, 'timer', 15, { hours: false, color: green, weight: 'bold', width: 60, align: 'center' }) : t(m.clock || 'Live', 14, { color: green })) : began ? t('Tap the arrow for the score', 11, { color: green }) : pre ? ui.live(m.at, 'timer', 15, { color: green, weight: 'bold', width: 70, align: 'center' }) : t('Full time', 13, { color: green });
    const chip = ui.v([pre ? t(began ? 'Started' : fmt.time(m.at), 22) : goals(a, b, 34), under], { align: 'center', background: dark, radius: 18, padding: { h: 14, v: 7 } });
    const side = (x, ink) => ui.v([crest(x, 0, 0, 54, ink), t(x.name, 13, { color: ink })], { align: 'center', spacing: 5, width: 'fill', anchor: 'center' });
    const again = ui.tap('refresh', ui.sym('arrow.clockwise', 13, { color: old || began ? green : 'white/0.7', weight: 'bold', width: 36, height: 40, anchor: 'center' }));
    const foot = m.stats && !pre ? numbers(m.stats, w - 66) : t((LEAGUES[m.league] || m.leagueName || '') + '  ·  ' + fmt.date(m.at, { weekday: 'long', day: 'numeric', month: 'long' }), 12, { color: 'white/0.75', width: 'fill', anchor: 'center' });
    return { background: dark, backdrop: scene, padding: 0, align: 'center', content: ui.v([ui.h([side(a, ia), chip, side(b, ib)], { width: 'fill', height: H, padding: { h: 8 }, align: 'center' }), ui.h([foot, again], { width: 'fill', height: h - H, padding: { leading: 14, trailing: 6 }, align: 'center' })], { width: 'fill', height: 'fill' }) };
  }
  const wide = ctx.family === 'medium', cut = wide ? 26 : 0;
  const split = ui.canvas(w, h, [{ d: wide ? draw.poly([[w, 0], [w / 2 - cut, 0], [w / 2 + cut, h], [w, h]]) : draw.poly([[w, 0], [0, 0], [w, h]]), fill: ca }, { d: wide ? draw.line(w / 2 - cut, 0, w / 2 + cut, h) : draw.line(0, 0, w, h), stroke: 'white', lineWidth: 2.5 }]);
  const day = fmt.dayDiff(m.at, ctx.now), when = day === 0 ? 'Today' : day === 1 ? 'Tomorrow' : day > 1 && day < 7 ? fmt.weekday(m.at) : fmt.date(m.at);
  const over = m.state !== 'pre', chip = (kids, o) => ui.v(kids, { align: 'center', background: '#101014', radius: 14, padding: { h: 12, v: 7 }, ...o });
  const mid = over
    ? chip([ui.h([ui.text(a.score || 0, 26), ui.text('-', 18, { opacity: 0.6 }), ui.text(b.score || 0, 26)].map(x => ({ ...x, weight: 'heavy', color: 'white', fontWidth: 'condensed' })), { spacing: 8 }), ui.text(m.state === 'in' ? 'Live ' + m.clock : 'Full time', 11, { color: m.state === 'in' ? '#5BE584' : 'white/0.7', weight: 'semibold' })])
    : chip([ui.text(when, 12, { color: 'white/0.8', weight: 'medium' }), ui.text(fmt.time(m.at), 19, { color: 'white', weight: 'bold' }), m.at - ctx.now < 86400000 ? ui.live(m.at, 'timer', 11, { color: '#5BE584', width: 56, align: 'center' }) : null]);
  if (!wide) return { background: cb, backdrop: split, padding: 0, align: 'center', content: ui.z([crest(a, -w * 0.29, -h * 0.29, 50, ia), crest(b, w * 0.29, h * 0.29, 50, ib), mid], { width: 'fill', height: 'fill', align: 'center', anchor: 'center' }) };
  const team = (t, ink) => ui.v([crest(t, 0, 0, 74, ink), ui.text(t.name, 13, { color: ink, weight: 'bold', align: 'center' })], { align: 'center', spacing: 8, width: 'fill', anchor: 'center' });
  return { background: cb, backdrop: split, padding: { h: 8, v: 14 }, align: 'center', content: ui.v([ui.text(LEAGUES[m.league] || m.leagueName || '', 11, { color: 'white', weight: 'semibold', background: '#101014', radius: 8, padding: { h: 8, v: 3 } }), ui.gap(), ui.h([team(a, ia), mid, team(b, ib)], { width: 'fill' }), ui.gap()], { align: 'center', width: 'fill', height: 'fill', anchor: 'center' }) };
}

const __draw = render;
render = (ctx) => { const t = __draw(ctx); if (t && t.backdrop && (true || [].includes(ctx.family))) t.backdrop.mirror = true; return t; };
