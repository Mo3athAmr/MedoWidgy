/*{"id":"departures","name":"Departures Board","summary":"Your trip's countdown on a split-flap airport board","symbol":"airplane.departure","category":"سفر","sizes":["small","medium","large","extraLarge","live"],"hosts":[],"refresh":60,"step":0,"options":[{"key":"to","label":"Destination","type":"text","default":"Istanbul"},{"key":"date","label":"Flight time","type":"date","default":"2027-02-14T09:40:00+03:00"},{"key":"pack","label":"Packing list, one item per line","type":"list","default":"Passport\nCharger\nInsurance\nMedicine"}]}*/
function onAction(ctx) { const t = ctx.action.payload, d = ctx.state.packed || []; return { ...ctx.state, packed: d.includes(t) ? d.filter(x => x !== t) : d.concat(t) }; }
function scenes(ctx) {
  const at = (name, min) => ({ name, options: { date: new Date(ctx.now + min * 60000).toISOString() } });
  return [at('Before the flight', 215), at('Gate time', 38), at('Departed', -2)];
}
// يظهر قبل الإقلاع بأربع ساعات
const EARLY = 4 * 3600000;
function live(ctx) {
  const at = ctx.sample ? ctx.now + 98 * 60000 : Date.parse(ctx.options.date), amber = '#FFC62E';
  if (!isFinite(at) || ctx.now > at + 1800000) return [];
  const gone = ctx.now >= at, clock = fmt.date(at, { locale: 'en-GB', hour: '2-digit', minute: '2-digit' }), left = (n, w, o) => gone ? ui.text('Departed', n, { color: amber, font: 'Tajawal-Bold' }) : ui.live(at, 'timer', n, { color: amber, weight: 'bold', width: w, align: 'trailing', ...o });
  return [{ key: 't' + (ctx.sample ? 0 : at), start: at - EARLY, end: at, after: true, poll: 900, tint: amber, title: 'Your flight to ' + ctx.options.to, line: 'Departs ' + clock,
    compactLeading: ui.sym('airplane.departure', 15, { color: amber }), compactTrailing: left(13, 54), minimal: ui.sym('airplane', 15, { color: amber }),
    expanded: { leading: ui.v([ui.text(ctx.options.to, 22, { font: 'Tajawal-Bold', color: 'white' }), ui.text('Departs ' + clock, 12, { color: 'white/0.65' })], { padding: { leading: 6 } }), trailing: ui.sym('airplane.departure', 26, { color: amber, padding: { trailing: 8, top: 4 } }),
      bottom: ui.v([left(36, 150, { align: 'center' }), gone ? null : { type: 'progress', from: at - EARLY, to: at, color: amber, thickness: 4, width: 'fill' }], { align: 'center', width: 'fill', spacing: 5, padding: { h: 8, bottom: 4 } }) } }];
}
function render(ctx) {
  const at = Date.parse(ctx.options.date), days = Math.max(0, fmt.dayDiff(at, ctx.now)), hours = Math.max(0, Math.floor((at - ctx.now) / 3600000)), w = ctx.width, h = ctx.height, amber = '#FFC62E', wide = ctx.family === 'medium';
  if (ctx.family === 'live') {
    const go = ctx.sample ? ctx.now + 98 * 60000 : at, left = ctx.now >= go, tile = 34, y = 20, X = 18;
    let cx = w - X - 164;
    const board = fmt.date(go, { locale: 'en-GB', hour: '2-digit', minute: '2-digit' }).split('').map(c => { const cw = c === ':' ? 12 : tile, r = c === ':' ? [{ text: ':', x: cx + 6, y: y + 27, size: 30, weight: 'heavy', color: '#F7F4EA' }] : [{ d: draw.rect(cx, y, cw, 54, 5), fill: '#2B2B2E' }, { d: draw.rect(cx, y, cw, 27, 5), fill: '#36363A' }, { text: c, x: cx + cw / 2, y: y + 27, size: 42, weight: 'heavy', color: '#F7F4EA', fontWidth: 'condensed' }, { d: draw.rect(cx, y + 26, cw, 1.6), fill: '#101012' }]; cx += cw + 4; return r; });
    return { background: '#131315', backdrop: ui.canvas(w, h, board), padding: { top: 18, h: 18, bottom: 16 }, content: ui.v([ui.h([ui.v([ui.h([ui.sym('airplane.departure', 17, { color: amber }), ui.text(ctx.options.to, 25, { font: 'Tajawal-Bold', color: amber, maxWidth: 130 })], { spacing: 8 }), ui.text('Departs', 13, { color: 'white/0.65' })], { spacing: 2 }), ui.gap()], { width: 'fill', height: 56, align: 'top' }), ui.gap(),
      left ? ui.h([ui.text('Have a good flight', 24, { font: 'Tajawal-Bold', color: 'white' }), ui.gap(), ui.tap('close', ui.text('Done', 15, { font: 'Tajawal-Bold', color: '#131315', background: amber, radius: 18, width: 84, height: 36, anchor: 'center' }))], { width: 'fill' })
        : ui.v([ui.h([ui.text('Until departure', 14, { color: 'white', weight: 'semibold' }), ui.gap(), ui.live(go, 'timer', 28, { color: 'white', weight: 'bold', width: 128, align: 'trailing' })], { width: 'fill', align: 'center' }), { type: 'progress', from: go - EARLY, to: go, color: amber, thickness: 5, width: 'fill' }], { width: 'fill', spacing: 5 })], { width: 'fill', height: 'fill' }) };
  }
  const useHours = days < 2, digits = String(useHours ? hours : days).padStart(3, '0').split('');
  const fw = wide ? 40 : 36, fh = wide ? 58 : 54, gap = 5, total = fw * 3 + gap * 2, x0 = wide ? w - 18 - total : (w - total) / 2, y0 = wide ? h - fh - 30 : h * 0.33;
  const flap = (ch, x, y, a, b, size) => [{ d: draw.rect(x, y, a, b, 5), fill: '#2B2B2E' }, { d: draw.rect(x, y, a, b / 2, 5), fill: '#36363A' }, { text: ch, x: x + a / 2, y: y + b / 2, size, weight: 'heavy', color: '#F7F4EA', fontWidth: 'condensed' }, { d: draw.rect(x, y + b / 2 - 0.8, a, 1.6), fill: '#101012' }, { d: draw.rect(x - 1, y + b / 2 - 4, 2.5, 8) + draw.rect(x + a - 1.5, y + b / 2 - 4, 2.5, 8), fill: '#101012' }];
  const items = digits.map((c, i) => flap(c, x0 + i * (fw + gap), y0, fw, fh, fh * 0.78));
  const unit = useHours ? 'hour' : 'days', gone = at < ctx.now;
  if (ctx.family === 'large' || ctx.family === 'extraLarge') {
    const tall = ctx.family === 'extraLarge', X = 20, W = w - 40, Y = tall ? 92 : 84, fh2 = tall ? 122 : 98, g2 = 7, fw2 = (W - g2 * 2) / 3, board = digits.map((c, i) => flap(c, X + i * (fw2 + g2), Y, fw2, fh2, fh2 * 0.8));
    const ty = Y + fh2 + 46, clock = fmt.date(at, { locale: 'en-GB', hour: '2-digit', minute: '2-digit' }).split(''); let cx = w - X - 134;
    const time = clock.map(c => { const cw = c === ':' ? 10 : 27, r = c === ':' ? [{ text: ':', x: cx + 5, y: ty + 19, size: 24, weight: 'heavy', color: '#F7F4EA' }] : flap(c, cx, ty, cw, 38, 29); cx += cw + 4; return r; });
    const art = ui.canvas(w, h, [{ d: draw.rect(0, 0, w, 68), fill: '#1D1D20' }, { d: draw.line(0, 68, w, 68), stroke: amber, lineWidth: 2 }, board, time]);
    const head = ui.h([ui.sym('airplane.departure', 22, { color: amber }), ui.text(ctx.options.to, 28, { font: 'Tajawal-Bold', color: amber }), ui.gap(), ui.text('Departs', 13, { color: 'white/0.6' })], { spacing: 10, height: 52, width: 'fill' });
    const line = ui.h([ui.text(gone ? 'Have a good flight' : unit + ' to departure', 17, { color: 'white', weight: 'semibold' }), ui.gap()], { width: 'fill', height: 40 });
    const when = ui.h([ui.v([ui.text(fmt.weekday(at), 16, { font: 'Tajawal-Bold', color: 'white' }), ui.text(fmt.date(at, { day: 'numeric', month: 'long', year: 'numeric' }), 13, { color: 'white/0.65' })]), ui.gap()], { width: 'fill', height: 40 });
    const space = (n) => ({ type: 'shape', kind: 'rect', fill: 'clear', width: 1, height: n }), parts = [head, space(Y - 60 + fh2), line, when];
    if (tall) {
      const list = String(ctx.options.pack || '').split('\n').map(x => x.trim()).filter(Boolean).slice(0, 6), packed = ctx.sample ? list.slice(0, 1) : ctx.state.packed || [];
      const item = (t) => { const ok = packed.includes(t); return ui.tap('pack', ui.h([ui.sym(ok ? 'checkmark.square.fill' : 'square', 17, { color: ok ? amber : 'white/0.6' }), ui.text(t, 15, { font: 'Tajawal-Bold', color: 'white', strikethrough: ok, opacity: ok ? 0.5 : 1 }), ui.gap()], { width: 'fill', spacing: 8, height: 38, padding: { h: 10 }, background: '#1F1F23', radius: 9 }), t); };
      if (list.length) parts.push(ui.gap(), ui.h([ui.text('Pack your bag', 14, { font: 'Tajawal-Bold', color: amber }), ui.gap(), ui.text(list.filter(t => packed.includes(t)).length + ' of ' + list.length, 13, { color: 'white/0.65' })], { width: 'fill', height: 28 }), { type: 'grid', columns: 2, spacing: 7, rowSpacing: 7, children: list.map(item), width: 'fill' });
    } else parts.push(ui.gap());
    return { background: '#131315', backdrop: art, padding: { top: 8, h: 20, bottom: 18 }, content: ui.v(parts, { height: 'fill', width: 'fill' }) };
  }
  if (!wide) return { background: '#131315', backdrop: ui.canvas(w, h, items), padding: { v: 13, h: 15 }, content: ui.v([ui.h([ui.sym('airplane.departure', 13, { color: amber }), ui.text(ctx.options.to, 15, { font: 'Tajawal-Bold', color: amber })], { spacing: 6 }), ui.gap(), ui.text(gone ? 'Have a good flight' : unit + ' to departure', 12, { color: 'white/0.75' })], { height: 'fill', width: 'fill' }) };
  const time = fmt.date(at, { locale: 'en-GB', hour: '2-digit', minute: '2-digit' }).split('');
  let tx = x0; const small = time.map(c => { const cw = c === ':' ? 8 : 19, r = c === ':' ? [{ text: ':', x: tx + 4, y: 35, size: 18, weight: 'heavy', color: '#F7F4EA' }] : flap(c, tx, 21, cw, 28, 21); tx += cw + 3; return r; });
  const rows = Array.from({ length: 3 }, (_, i) => ({ d: draw.line(0, h * (0.36 + i * 0), w, h * 0.36), stroke: '#2B2B2E', lineWidth: 1 }));
  return { background: '#131315', backdrop: ui.canvas(w, h, [rows[0], small, items]), padding: { v: 16, h: 18 }, content: ui.v([ui.h([ui.sym('airplane.departure', 17, { color: amber }), ui.text(ctx.options.to, 22, { font: 'Tajawal-Bold', color: amber, maxWidth: 170 })], { spacing: 8, height: 34 }), ui.gap(), ui.text(gone ? 'Have a good flight' : unit + ' to departure', 15, { color: 'white', weight: 'semibold' }), ui.text(fmt.date(at, { weekday: 'long', day: 'numeric', month: 'long' }), 12, { color: 'white/0.65' }), ui.gap(14)], { height: 'fill', width: 'fill', spacing: 2 }) };
}
