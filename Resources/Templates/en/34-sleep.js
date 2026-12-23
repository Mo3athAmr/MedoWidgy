/*{"id":"sleep","name":"Sleep House","summary":"How long you slept as house lights going out, with a button to log sleep yourself","symbol":"moon.zzz.fill","category":"صحة","sizes":["small","medium","large","extraLarge"],"hosts":[],"device":["health"],"refresh":60,"step":30,"options":[{"key":"goal","label":"Sleep goal (hours)","type":"number","default":8}]}*/
const H = 3600000;
function load() { return device.maybe('health') || {}; }
function sample(ctx) { const [x, y] = fmt.date(ctx.now, { locale: 'en-GB', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).split(':').map(Number), day = ctx.now - (x + y / 60) * H; return { today: { sleep: 7.4 }, night: { from: day - 0.9 * H, to: day + 6.8 * H, deep: 1.2, rem: 1.9, core: 4.3, awake: 0.3 }, days: [6.2, 7.5, 8.1, 5.9, 7, 8.4, 7.4].map((s, i) => ({ at: ctx.now - (6 - i) * 24 * H, sleep: s })) }; }
function onAction(ctx) {
  const s = ctx.state, log = { ...(s.log || {}) };
  if (!s.from) return { log, from: ctx.now };
  const hours = (ctx.now - s.from) / H; if (hours > 0.3 && hours < 18) log[layout.day(ctx.now)] = { h: Math.round(hours * 100) / 100, from: s.from, to: ctx.now };
  return { log: Object.fromEntries(Object.entries(log).sort().slice(-14)) };
}
function render(ctx) {
  const d = ctx.data || {}, log = ctx.state.log || {}, mine = log[layout.day(ctx.now)], from = ctx.state.from, slept = (d.today && d.today.sleep) || (mine && mine.h), night = d.night || mine, goal = Math.max(1, +ctx.options.goal || 8), on = !!from;
  const hm = (x) => Math.floor(x) + ':' + String(Math.round(x % 1 * 60) % 60).padStart(2, '0'), ink = '#F4EEDC', sub = '#A9AEDB', gold = '#FFD27A';
  const art = (b, w, h) => {
    const r = random(4), X = b.x + b.w * 0.5, base = b.y + b.h * 0.94, s = Math.min(b.w * 0.5, b.h * 0.62), lit = on ? 0 : slept ? Math.round(4 * Math.min(1, slept / goal)) : 4, L = X - s / 2, top = base - s * 0.72;
    const win = [[0.16, 0.2], [0.62, 0.2], [0.16, 0.56], [0.62, 0.56]].map(([x, y], i) => ({ d: draw.rect(L + s * x, top + s * 0.72 * y, s * 0.22, s * 0.19, 2), fill: i < lit ? gold : '#23285E' })), mr = s * 0.24, mx = b.x + b.w * 0.18, my = b.y + b.h * 0.26;
    return [{ d: Array.from({ length: 34 }, () => draw.circle(r() * w, r() * base, 0.5 + r() * 0.9)).join(''), fill: 'white/0.7' }, { d: draw.circle(mx, my, mr), fill: '#FFF3CF' }, { d: draw.circle(mx + mr * 0.42, my - mr * 0.16, mr * 0.86), fill: '#20255A' }, { d: draw.smooth([[0, base - s * 0.2], [w * 0.3, base - s * 0.34], [w * 0.7, base - s * 0.14], [w, base - s * 0.3]], h), fill: '#2B3272' },
      { d: draw.rect(L, top, s, s * 0.74), fill: '#4A4FA3' }, { d: draw.poly([[L - s * 0.1, top + 2], [X, top - s * 0.4], [L + s * 1.1, top + 2]]), fill: '#E5677A' }, { d: draw.rect(L + s * 0.74, top - s * 0.36, s * 0.12, s * 0.26), fill: '#3A3F8C' }, ...win, { d: draw.rect(X - s * 0.09, base - s * 0.28, s * 0.18, s * 0.3, 3), fill: '#2B2F70' }, { d: draw.smooth([[0, base + 2], [w * 0.4, base - 4], [w, base + 3]], h), fill: '#171B47' }];
  };
  const bed = ui.tap('sleep', ui.h([ui.sym(on ? 'sun.max.fill' : 'bed.double.fill', 14, { color: '#20255A' }), ui.text(on ? 'I\'m up' : 'Off to bed', 13, { font: 'Tajawal-Bold', color: '#20255A' })], { spacing: 5, height: 36, padding: { h: 13 }, background: gold, radius: 18, align: 'center' }));
  const week = d.days && d.days.some(x => x.sleep) ? d.days.slice(-7).map(x => [x.at, x.sleep]) : Array.from({ length: 7 }, (_, i) => { const at = ctx.now - (6 - i) * 24 * H; return [at, (log[layout.day(at)] || {}).h]; });
  const time = night && night.from ? fmt.time(night.from) + ' to ' + fmt.time(night.to) : null;
  return layout.scene(ctx, { bg: { gradient: 'linear', colors: ['#20255A', '#3A3F8C'] }, ink, sub, accent: gold, place: ctx.family === 'medium' ? 'side' : 'bottom', art, smallAction: !slept || on,
    hero: on ? ui.live(from, 'timer', ctx.family === 'small' ? 24 : 40, { id: 'timer', weight: 'bold', color: ink, width: ctx.family === 'small' ? 80 : 150 }) : slept ? hm(slept) : null, heroSize: 0.86, label: on ? 'Sleep well' : slept ? 'Slept last night' : 'Log your sleep', note: ctx.family === 'small' ? null : time, action: ctx.family === 'medium' && slept && !on ? null : bed,
    stats: d.night && d.night.deep !== undefined && (d.night.deep || d.night.rem) ? [{ v: hm(d.night.deep), t: 'Deep' }, { v: hm(d.night.rem), t: 'Dreams' }, { v: hm(d.night.core), t: 'Light' }] : [],
    rowsTitle: 'Last nights', maxRows: 4, rows: week.slice(0, -1).reverse().filter(x => x[1]).map(([at, s]) => ({ t: fmt.weekday(at), node: ui.h([{ type: 'progress', value: Math.min(1, s / goal), color: s >= goal ? gold : '#8C93E8', track: 'white/0.14', thickness: 7, width: 104 }, ui.text(hm(s), 13, { color: ink, weight: 'bold', width: 38, anchor: 'trailing' })], { spacing: 8 }) })) });
}
