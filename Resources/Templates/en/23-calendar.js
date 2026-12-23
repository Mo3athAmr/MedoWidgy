/*{"id":"metro","name":"Your Day's Metro","summary":"Calendar events as stations on a line, showing how far your day has come","symbol":"tram.fill","category":"خدمات","sizes":["small","medium","large","extraLarge","rectangular","live"],"hosts":[],"services":["googlecalendar"],"refresh":30,"step":15,"options":[]}*/
const H = 3600000, D = 24 * H, LINES = ['#E4572E', '#2E7D6B', '#3A66B1', '#D99A1C', '#8A4FA0'];
function load(ctx) {
  const r = service.run('googlecalendar', ['GOOGLECALENDAR_EVENTS_LIST', 'GOOGLECALENDAR_FIND_EVENT'], { calendarId: 'primary', timeMin: new Date(ctx.now - 12 * H).toISOString(), timeMax: new Date(ctx.now + 4 * D).toISOString(), singleEvents: true, orderBy: 'startTime', maxResults: 25 });
  const list = service.list(r, 'items', 'event_data', 'events').filter(e => e.status !== 'cancelled').map(e => {
    const s = e.start || {}, f = e.end || {}, day = !s.dateTime && !!s.date;
    return { id: String(e.id || e.summary).slice(0, 60), name: String(e.summary || 'Event').slice(0, 60), start: Date.parse(s.dateTime || s.date), end: Date.parse(f.dateTime || f.date || s.dateTime), day, place: String(e.location || (service.pick(e, 'hangoutLink') ? 'Online meeting' : '')).split(/[,،\n]/)[0].slice(0, 40) };
  }).filter(e => e.start > 0).sort((a, b) => a.start - b.start);
  return { list };
}
function sample(ctx) {
  const base = ctx.now - ctx.now % (30 * 60000), e = (n, h, len, place) => ({ id: n, name: n, start: base + h * H, end: base + (h + len) * H, place: place || '' });
  return { list: [e('Team breakfast', -3, 1, 'Café'), e('Design review', -0.5, 1, 'Online meeting'), e('Call with Sam', 1.5, 0.5), e('Client visit', 3, 1.5, 'City Tower'), e('Gym', 6, 1.5, 'Park district'), e('Family dinner', 26, 2, 'Parents\' house'), e('Dentist', 28, 1, 'Clinic')] };
}
const color = (e) => LINES[[...e.id].reduce((n, c) => (n * 31 + c.charCodeAt(0)) >>> 0, 7) % LINES.length];
const near = (ctx) => ((ctx.data && ctx.data.list) || []).filter(e => !e.day && e.end > ctx.now);
function live(ctx) {
  return near(ctx).filter(e => e.start - ctx.now < 7 * D).slice(0, 4).map(e => {
    const on = ctx.now >= e.start;
    return { key: e.id + e.start, start: e.start - 30 * 60000, end: e.end, title: e.name, line: on ? 'Started' : 'Starts ' + fmt.time(e.start), tint: '#FFB25E',
      ...liveKit.island({ tint: '#FFB25E', a: { icon: 'calendar', name: e.name }, main: { timer: on ? e.end : e.start }, under: on ? 'until the end' : 'until the start' }) };
  });
}
function scenes(ctx) {
  const m = 60000, e = (a, b) => ({ list: [{ id: 'demo', name: 'Client visit', start: ctx.now + a * m, end: ctx.now + b * m, place: 'City Tower' }] });
  return [{ name: 'In half an hour', data: e(30, 120) }, { name: 'Coming up', data: e(5, 95) }, { name: 'On now', data: e(-20, 70) }, { name: 'Last 15 minutes', data: e(-75, 15) }];
}
function render(ctx) {
  const d = ctx.data, w = ctx.width, h = ctx.height, ink = { light: '#1C2430', dark: '#F2F4F7' }, sub = { light: '#667080', dark: '#9AA5B4' }, bg = { light: '#F7F8FA', dark: '#151A21' };
  const T = (v, s, o) => ui.text(v, s, { color: ink, ...o }), F = 'Tajawal-Bold', all = near(ctx), next = all[0];
  if (ctx.family === 'live') {
    const e = next || { name: 'No events', start: ctx.now, end: ctx.now, id: 'x' }, on = ctx.now >= e.start, c = color(e);
    return { background: '#151A21', padding: 0, backdrop: ui.canvas(w, h, [{ d: draw.rect(0, h - 7, w, 7), fill: c }]),
      content: liveKit.timer(ctx, { icon: 'tram.fill', title: e.name, note: on ? 'On now' : 'Next stop', foot: e.place || 'From your calendar', footEnd: fmt.time(e.start) + ' to ' + fmt.time(e.end), main: { timer: on ? e.end : e.start }, from: on ? e.start : e.start - 30 * 60000, to: on ? e.end : e.start, colors: { ink: 'white', sub: '#A9B4C2', accent: c } }) };
  }
  if (ctx.family === 'rectangular') return { content: next ? ui.v([ui.text(next.name, 16, { id: 'name', weight: 'bold' }), ui.text(ctx.now >= next.start ? 'On until ' + fmt.time(next.end) : (fmt.dayDiff(next.start, ctx.now) ? fmt.weekday(next.start) + ' ' : '') + fmt.time(next.start), 14, { id: 'time' }), next.place ? ui.text(next.place, 12, { id: 'place', color: 'secondary' }) : null], { width: 'fill' }) : ui.text(d ? 'No events' : 'Connect your calendar', 15, { weight: 'semibold' }) };
  if (!d) return { background: bg, content: service.off(ctx, 'googlecalendar', 'Your events', { ink, sub }) };
  const when = (e) => fmt.dayDiff(e.start, ctx.now) === 0 ? fmt.time(e.start) : fmt.dayDiff(e.start, ctx.now) === 1 ? 'Tomorrow ' + fmt.time(e.start) : fmt.weekday(e.start) + ' ' + fmt.time(e.start);
  const free = ui.v([ui.gap(), T('Your day is free', 20, { id: 'free', font: F }), T('No stops ahead', 13, { id: 'free2', color: sub }), ui.gap()], { height: 'fill', width: 'fill' });
  if (ctx.family === 'small') {
    if (!next) return { background: bg, content: free };
    const on = ctx.now >= next.start, c = color(next), y = h - 30;
    const backdrop = ui.canvas(w, h, [{ d: draw.rect(0, y - 5, w, 10), fill: c }, { d: draw.circle(w - 32, y, 10), fill: bg, stroke: c, lineWidth: 5 }, all[1] && { d: draw.circle(30, y, 6), fill: 'white' }]);
    return { background: bg, backdrop, padding: { top: 14, h: 16, bottom: 48 }, content: ui.v([T(on ? 'Now' : when(next), 13, { id: 'time', weight: 'semibold', color: on ? c : sub }), T(next.name, 21, { id: 'name', font: F, lines: 2, minScale: 0.8 }), ui.gap(), next.place ? T(next.place, 12, { id: 'place', color: sub }) : null], { width: 'fill', height: 'fill' }) };
  }
  const big = ctx.family !== 'medium', tall = ctx.family === 'extraLarge';
  if (!big) {
    // خط أفقي من اليمين لليسار، والقطار عند الوقت الحالي
    const show = all.slice(0, 3); if (!show.length) return { background: bg, content: free };
    const y = 52, step = (w - 36) / 3, x = (i) => w - 18 - step * i - 11, items = [{ d: draw.line(w, y, x(0), y), stroke: color(show[0]), lineWidth: 9 }];
    show.forEach((e, i) => items.push({ d: draw.line(x(i), y, i < show.length - 1 ? x(i + 1) : 0, y), stroke: color(e), lineWidth: 9 }));
    show.forEach((e, i) => items.push({ d: draw.circle(x(i), y, i ? 8 : 11), fill: bg, stroke: color(e), lineWidth: i ? 4 : 5 }));
    if (ctx.now >= show[0].start) items.push({ d: draw.circle(x(0), y, 5), fill: color(show[0]) });
    return { background: bg, padding: { top: 14, h: 18, bottom: 14 }, backdrop: ui.canvas(w, h, items),
      content: ui.v([ui.h(show.map((e, i) => T(ctx.now >= e.start ? 'Now' : when(e), 12, { id: 'time' + i, width: 'fill', weight: 'semibold', color: i ? sub : ink })), { width: 'fill' }), ui.gap(), ui.h(show.map((e, i) => ui.v([T(e.name, i ? 14 : 16, { id: 'name' + i, font: F, lines: 2 }), T(e.place || ' ', 11, { id: 'place' + i, color: sub })], { width: 'fill', height: 60, anchor: 'topLeading', padding: { trailing: 8 } })), { width: 'fill', align: 'top' })], { width: 'fill', height: 'fill' }) };
  }
  const past = d.list.filter(e => !e.day && e.end <= ctx.now && fmt.dayDiff(e.start, ctx.now) === 0).slice(tall ? -2 : -1), show = [...past, ...all].slice(0, tall ? 7 : 5), X = w - 34;
  if (!show.length) return { background: bg, content: free };
  const top = tall ? 100 : 78, gap = (h - top - 14) / show.length, y = (i) => top + gap * i + 17, items = [];
  show.forEach((e, i) => { const off = e.end <= ctx.now, c = off ? { light: '#CDD3DB', dark: '#39424E' } : color(e); items.push({ d: draw.line(X, y(i), X, i < show.length - 1 ? y(i + 1) : h), stroke: c, lineWidth: 9 }); });
  items.unshift({ d: draw.line(X, 0, X, y(0)), stroke: past.length ? { light: '#CDD3DB', dark: '#39424E' } : color(show[0]), lineWidth: 9 });
  show.forEach((e, i) => { const on = ctx.now >= e.start && ctx.now < e.end, off = e.end <= ctx.now, c = off ? { light: '#CDD3DB', dark: '#39424E' } : color(e); items.push({ d: draw.circle(X, y(i), on ? 12 : 8.5), fill: on ? c : bg, stroke: c, lineWidth: 4.5 }); if (on) items.push({ d: draw.circle(X, y(i), 4.5), fill: 'white' }); });
  const rows = show.map((e, i) => { const on = ctx.now >= e.start && ctx.now < e.end, off = e.end <= ctx.now; return ui.h([ui.v([T(e.name, tall ? 18 : 16, { id: 'name' + i, font: F, opacity: off ? 0.45 : 1 }), T(on ? 'until ' + fmt.time(e.end) + (e.place ? ', ' + e.place : '') : e.place || plural(Math.round((e.end - e.start) / 60000), ['min', '2 minutes', 'min', 'min']), 12, { id: 'place' + i, color: on ? color(e) : sub, opacity: off ? 0.5 : 1 })], { width: 'fill', spacing: 1 }), T(on ? 'Now' : when(e), 13, { id: 'time' + i, weight: 'semibold', color: on ? color(e) : sub, opacity: off ? 0.5 : 1 })], { width: 'fill', height: gap, anchor: 'topLeading', align: 'top' }); });
  const left = all.filter(e => fmt.dayDiff(e.start, ctx.now) === 0).length;
  return { background: bg, padding: { top: 0, leading: 62, trailing: 20, bottom: 14 }, backdrop: ui.canvas(w, h, items),
    content: ui.v([ui.h([ui.v([T(fmt.weekday(ctx.now), tall ? 28 : 21, { id: 'day', font: 'NotoKufiArabic-Bold' }), T(left ? 'Left today: ' + plural(left, ['Event', '2 events', 'events', 'Event']) : 'All events done for today', 13, { id: 'left', color: sub })], { spacing: 0 }), ui.gap(), T(fmt.date(ctx.now, { day: 'numeric' }), tall ? 46 : 36, { id: 'date', weight: 'light' })], { width: 'fill', height: top - 10, anchor: 'leading' }), { type: 'spacer', height: 10 }, ...rows], { width: 'fill', height: 'fill' }) };
}

const __draw = render;
render = (ctx) => { const t = __draw(ctx); if (t && t.backdrop && (true || [].includes(ctx.family))) t.backdrop.mirror = true; return t; };
