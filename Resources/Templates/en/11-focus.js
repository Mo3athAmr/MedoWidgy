/*{"id":"focus","name":"Focus Timer","summary":"A kitchen timer dial. Tap it to start","symbol":"timer","category":"إنتاجية","sizes":["small","medium","large","extraLarge","live"],"hosts":[],"refresh":15,"step":2,"options":[{"key":"minutes","label":"Focus length in minutes","type":"number","default":25}]}*/
function onAction(ctx) {
  const min = Math.max(1, Math.min(60, +ctx.options.minutes || 25)), s = ctx.state;
  if (ctx.action.name === 'stop') return { ...s, end: 0 };
  const day = fmt.date(ctx.now, { locale: 'en-CA', year: 'numeric', month: '2-digit', day: '2-digit' }), pick = Math.max(1, Math.min(60, +ctx.action.payload || min));
  return { ...s, start: ctx.now, end: ctx.now + pick * 60000, day, count: (s.day === day ? s.count || 0 : 0) + 1 };
}
function scenes(ctx) {
  const min = Math.max(1, Math.min(60, +ctx.options.minutes || 25)) * 60000, at = (name, done) => ({ name, state: { start: ctx.now - min * done, end: ctx.now + min * (1 - done), count: 2 } });
  return [at('Start', 0.02), at('Halfway', 0.5), at('Last stretch', 0.92), at('Full time', 1.002)];
}
function live(ctx) {
  const end = ctx.sample ? ctx.now + 17.4 * 60000 : ctx.state.end || 0, start = ctx.sample ? ctx.now - 7.6 * 60000 : ctx.state.start || end - 25 * 60000;
  if (!end || ctx.now > end + 600000) return [];
  const on = ctx.now < end, gold = '#F0B429', left = (n, o) => on ? ui.live(end, 'timer', n, { color: gold, weight: 'heavy', width: n * 3.6, align: 'trailing', ...o }) : ui.text('Finished', n, { color: gold, font: 'Tajawal-Bold' });
  return [{ key: 'f' + end, start, end, after: true, poll: 300, tint: gold, title: on ? 'Focus' : 'Session finished', line: 'Ends ' + fmt.time(end),
    compactLeading: ui.sym('timer', 16, { color: gold, weight: 'bold' }), compactTrailing: left(14, { width: 46 }), minimal: ui.sym('timer', 15, { color: gold, weight: 'bold' }),
    expanded: { leading: ui.v([ui.text(on ? 'Focus' : 'Well done', 22, { font: 'Tajawal-Bold', color: 'white' }), ui.text('Ends ' + fmt.time(end), 12, { color: 'white/0.65' })], { spacing: 0, padding: { leading: 6 } }), trailing: ui.h([left(34, { width: 104 })], { padding: { trailing: 6 } }),
      bottom: ui.v([on ? { type: 'progress', from: start, to: end, color: gold, thickness: 5, width: 'fill' } : null, ui.tap(on ? 'stop' : 'close', ui.text(on ? 'Stop' : 'Done', 14, { font: 'Tajawal-Bold', color: '#1C1C1E', background: gold, radius: 17, width: 110, height: 34, anchor: 'center' }))], { align: 'center', spacing: 8, width: 'fill', padding: { h: 6 } }) } }];
}
function render(ctx) {
  if (ctx.family === 'live') {
    const ink = '#1C1C1E', red = '#E5383B', w = ctx.width, h = ctx.height, end = ctx.sample ? ctx.now + 17.4 * 60000 : ctx.state.end || 0, start = ctx.sample ? ctx.now - 7.6 * 60000 : ctx.state.start || end - 25 * 60000, on = end > ctx.now;
    // نفس قرص المطبخ، كبير ومقصوص من الحافة
    const cx = 40, cy = h / 2, R = 104, ticks = (every, len) => Array.from({ length: 60 / every }, (_, i) => { const a = draw.at(cx, cy, R - 5, i * 6 * every), b = draw.at(cx, cy, R - 5 - len, i * 6 * every); return draw.line(a[0], a[1], b[0], b[1]); }).join('');
    const dial = ui.canvas(w, h, [{ d: draw.circle(cx, cy, R), fill: 'white' }, { d: ticks(1, 6), stroke: ink, lineWidth: 1 }, { d: ticks(5, 12), stroke: ink, lineWidth: 2.2 }]);
    const hub = ui.tap(on ? 'stop' : 'close', ui.z([{ type: 'shape', kind: 'circle', fill: on ? red : ink, width: 64, height: 64 }, ui.sym(on ? 'stop.fill' : 'checkmark', 22, { color: 'white', weight: 'bold' })], { align: 'center' }));
    const time = on ? ui.live(end, 'timer', 52, { weight: 'black', color: ink, width: 168, align: 'leading' }) : ui.text('Take a break', 34, { font: 'Tajawal-Bold', color: ink });
    return { background: '#F0B429', backdrop: dial, padding: { v: 16, leading: 20, trailing: 28 }, content: ui.h([ui.v([ui.text(on ? 'Focus' : 'Well done', 20, { font: 'Tajawal-Bold', color: ink }), time, on ? { type: 'progress', from: start, to: end, color: red, thickness: 6, width: 150 } : null, ui.text(on ? 'Ends ' + fmt.time(end) : 'Your session is over', 13, { color: ink, opacity: 0.75, weight: 'medium', padding: { top: 4 } })], { spacing: 0 }), ui.gap(), hub], { width: 'fill', height: 'fill', align: 'center' }) };
  }
  const min = Math.max(1, Math.min(60, +ctx.options.minutes || 25)), end = ctx.sample ? ctx.now + 17.4 * 60000 : ctx.state.end || 0;
  const on = end > ctx.now, left = on ? (end - ctx.now) / 60000 : min, h = ctx.height, red = '#E5383B', ink = '#1C1C1E', S = ctx.family === 'small' ? h - 12 : ctx.family === 'large' ? 224 : ctx.family === 'extraLarge' ? ctx.width - 44 : h - 16, c = S / 2;
  const ticks = (every, len) => Array.from({ length: 60 / every }, (_, i) => { const a = draw.at(c, c, c - 3, i * 6 * every), b = draw.at(c, c, c - 3 - len, i * 6 * every); return draw.line(a[0], a[1], b[0], b[1]); }).join('');
  const nums = [0, 10, 20, 30, 40, 50].map(n => { const p = draw.at(c, c, c - S * 0.145, n * 6); return { text: String(n), x: p[0], y: p[1], size: S * 0.075, weight: 'bold', color: ink }; });
  const dial = ui.canvas(S, S, [{ d: draw.circle(c, c, c), fill: 'white' }, { d: draw.wedge(c, c, c - S * 0.21, 0, left * 6), fill: red }, { d: ticks(1, S * 0.03), stroke: ink, lineWidth: 1 }, { d: ticks(5, S * 0.055), stroke: ink, lineWidth: 2.2 }, nums, { d: draw.circle(c, c, S * 0.135), fill: ink }], { width: S, height: S });
  const hub = ui.sym(on ? 'stop.fill' : 'play.fill', S * 0.1, { color: 'white' });
  const face = ui.tap(on ? 'stop' : 'start', ui.z([dial, hub], { align: 'center' }));
  if (ctx.family === 'small') return { background: '#F0B429', padding: 0, align: 'center', content: face };
  const done = !on && ctx.state.end > 0;
  if (ctx.family === 'large' || ctx.family === 'extraLarge') {
    const tall = ctx.family === 'extraLarge', say = ui.text(on ? 'Focus' : done ? 'Well done, take a break' : 'Ready?', tall ? 26 : 20, { font: 'Tajawal-Bold', color: ink });
    const clock = on ? ui.live(end, 'timer', tall ? 58 : 44, { weight: 'black', color: ink, width: tall ? 180 : 140, align: 'trailing' }) : ui.text(min + ':00', tall ? 58 : 44, { weight: 'black', color: ink, monospacedDigit: true });
    const head = ui.h([ui.v([say, ui.text(on ? 'Ends ' + fmt.time(end) : 'Tap the dial to start', 13, { color: ink, opacity: 0.75, weight: 'medium' })], { spacing: 0 }), ui.gap(), clock], { width: 'fill' });
    if (!tall) return { background: '#F0B429', align: 'center', padding: { top: 12, h: 22, bottom: 16 }, content: ui.v([head, ui.gap(), face], { align: 'center', width: 'fill', height: 'fill' }) };
    const today = fmt.date(ctx.now, { locale: 'en-CA', year: 'numeric', month: '2-digit', day: '2-digit' }), count = ctx.sample ? 3 : ctx.state.day === today ? ctx.state.count || 0 : 0;
    const quick = ui.h([5, 15, 25, 45].map(x => ui.tap('start', ui.v([ui.text(x, 19, { weight: 'heavy', color: ink }), ui.text('min', 11, { color: ink, opacity: 0.7 })], { align: 'center', width: 66, height: 52, anchor: 'center', background: 'white/0.4', radius: 14 }), x)), { spacing: 8 });
    const tomato = (full) => ui.canvas(22, 22, [{ d: draw.ellipse(11, 13, 9, 8), fill: full ? red : 'white/0.35' }, { d: 'M11 7L7 4M11 7L15 4M11 7V2.5', stroke: full ? '#2C7F47' : ink + '40', lineWidth: 2, cap: 'round' }], { width: 22, height: 22 });
    const tally = ui.h([ui.text('sessions today', 14, { font: 'Tajawal-Bold', color: ink }), ui.gap(), ...Array.from({ length: Math.max(4, Math.min(count, 7)) }, (_, i) => tomato(i < count))], { width: 'fill', spacing: 5 });
    return { background: '#F0B429', align: 'center', padding: { top: 16, h: 22, bottom: 18 }, content: ui.v([head, ui.gap(), face, ui.gap(), quick, ui.gap(), tally], { align: 'center', width: 'fill', height: 'fill' }) };
  }
  return { background: '#F0B429', padding: { v: 8, leading: 18, trailing: 12 }, content: ui.h([ui.v([ui.text(on ? 'Focus' : done ? 'Well done, take a break' : 'Ready?', 17, { font: 'Tajawal-Bold', color: ink }), on ? ui.live(end, 'timer', 42, { weight: 'black', color: ink, width: 130 }) : ui.text(min + ':00', 42, { weight: 'black', color: ink, monospacedDigit: true }), ui.text(on ? 'Ends ' + fmt.time(end) : 'Tap the dial to start', 12, { color: ink, opacity: 0.75, weight: 'medium' })], { spacing: -2 }), ui.gap(), face], { width: 'fill', height: 'fill' }) };
}

const __draw = render;
render = (ctx) => { const t = __draw(ctx); if (t && t.backdrop && (false || ["live"].includes(ctx.family))) t.backdrop.mirror = true; return t; };
