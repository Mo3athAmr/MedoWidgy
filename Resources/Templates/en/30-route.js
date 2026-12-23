/*{"id":"route","name":"Strava Route","summary":"Your Strava week as a glowing line on a mountain map","symbol":"figure.run","category":"خدمات","sizes":["small","medium","large","extraLarge"],"hosts":[],"services":["strava"],"refresh":60,"step":0,"options":[{"key":"goal","label":"Weekly goal (km)","type":"number","default":25}]}*/
const D = 86400000;
function load(ctx) {
  const all = service.list(service.run('strava', ['STRAVA_LIST_ATHLETE_ACTIVITIES', 'STRAVA_GET_LOGGED_IN_ATHLETE_ACTIVITIES'], { per_page: 100, page: 1, after: Math.floor((ctx.now - 62 * D) / 1000) }), 'activities', 'items', 'data');
  return { list: all.map(a => ({ name: String(a.name || 'Activity').slice(0, 50), km: (+a.distance || 0) / 1000, sec: +a.moving_time || 0, up: Math.round(+a.total_elevation_gain || 0), at: Date.parse(a.start_date) || 0, type: String(a.sport_type || a.type || '') })).filter(a => a.at).sort((a, b) => b.at - a.at).slice(0, 80) };
}
function sample(ctx) { return { list: [['Morning run', 6.2, 2040, 34, 0, 'Run'], ['Group ride', 18.4, 2900, 120, 2, 'Ride'], ['Easy run', 4.1, 1500, 12, 3, 'Run'], ['Walk', 3, 2100, 8, 5, 'Walk'], ['Long run', 11, 3900, 60, 8, 'Run'], ['Run', 5, 1700, 20, 10, 'Run']].map(x => ({ name: x[0], km: x[1], sec: x[2], up: x[3], at: ctx.now - x[4] * D - 3600000, type: x[5] })) }; }
function render(ctx) {
  const d = ctx.data, w = ctx.width, h = ctx.height, bg = '#0E2A2B', ink = '#F2FBF4', sub = '#9CC3BB', volt = '#C6FF4A';
  if (!d) return { background: bg, content: service.off(ctx, 'strava', 'Your workouts', { ink, sub }) };
  const mine = d.list.filter(a => ctx.now - a.at < 7 * D), km = mine.reduce((n, a) => n + a.km, 0), goal = Math.max(1, +ctx.options.goal || 25), p = Math.min(1, km / goal), sec = mine.reduce((n, a) => n + a.sec, 0), up = mine.reduce((n, a) => n + a.up, 0);
  const one = (n) => fmt.number(n, { maximumFractionDigits: 1 }), icon = (t) => /Ride|Cycl/.test(t) ? 'figure.outdoor.cycle' : /Walk|Hike/.test(t) ? 'figure.walk' : 'figure.run';
  // خطوط ارتفاع الجبل
  const back = (W, H) => [[0.24, 0.62, 1], [0.86, 0.2, 0.7]].map(([cx, cy, k]) => ({ d: Array.from({ length: 9 }, (_, r) => { const R = (14 + r * 15) * k * Math.max(1, H / 260); return draw.smooth(Array.from({ length: 25 }, (_, i) => { const a = i / 24 * Math.PI * 2, wob = 1 + 0.16 * Math.sin(a * 3 + cx * 9) + 0.08 * Math.sin(a * 5 + r * 0.35); return [W * cx + Math.cos(a) * R * 1.35 * wob, H * cy + Math.sin(a) * R * wob]; })); }).join(''), stroke: '#2F6660', lineWidth: 1, opacity: 0.75 }));
  const art = (b) => {
    const pts = [[0.1, 0.84], [0.2, 0.62], [0.16, 0.4], [0.34, 0.24], [0.5, 0.42], [0.46, 0.66], [0.64, 0.78], [0.8, 0.6], [0.74, 0.36], [0.9, 0.18]].map(([x, y]) => [b.x + x * b.w, b.y + y * b.h]), path = draw.smooth(pts), s = pts[0], e = pts[9];
    return [{ d: path, stroke: '#3E7D73', lineWidth: 5, cap: 'round' }, { d: path, stroke: volt + '40', lineWidth: 11, cap: 'round', trim: p }, { d: path, stroke: volt, lineWidth: 4.5, cap: 'round', trim: p }, { d: draw.circle(s[0], s[1], 5.5), fill: volt }, { d: draw.circle(s[0], s[1], 2.2), fill: bg }, { d: draw.line(e[0], e[1], e[0], e[1] - 19), stroke: ink, lineWidth: 2 }, { d: draw.poly([[e[0], e[1] - 19], [e[0] - 14, e[1] - 14], [e[0], e[1] - 9]]), fill: p >= 1 ? volt : '#FF6B5A' }];
  };
  return layout.scene(ctx, { bg, ink, sub, accent: volt, place: 'top', back, art, hero: { type: 'text', id: 'hero', spans: [{ value: one(km), size: ctx.family === 'small' ? 38 : ctx.family === 'medium' ? 42 : 58, weight: 'black', color: volt }, { value: ' km', size: 16, weight: 'bold', color: ink }] },
    label: p >= 1 ? 'Weekly goal reached' : 'of ' + one(goal) + ' this week', stats: [{ v: Math.floor(sec / 3600) + ':' + String(Math.floor(sec % 3600 / 60)).padStart(2, '0'), t: 'Time' }, { v: up + ' m', t: 'Climb' }, { v: mine.length, t: 'Workouts' }],
    rowsTitle: 'Latest workouts', rows: d.list.map(a => ({ icon: icon(a.type), t: a.name, v: a.km ? one(a.km) + ' km' : plural(Math.round(a.sec / 60), ['min', '2 minutes', 'min', 'min']) })) });
}
