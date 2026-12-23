/*{"id":"tearoff","name":"Wall Calendar","summary":"A tear-off page with Hijri and Gregorian dates","symbol":"calendar","category":"يومي","sizes":["small","medium","large","extraLarge"],"hosts":[],"refresh":180,"step":0,"options":[]}*/
const hijri = (ms, o) => new Intl.DateTimeFormat('en-u-ca-islamic-umalqura-nu-latn', { timeZone: ctxZone, ...o }).format(new Date(ms));
let ctxZone;
function render(ctx) {
  ctxZone = ctx.timeZone;
  const w = ctx.width, h = ctx.height, now = ctx.now, red = '#C8202F', ink = '#1B1512', tall = ctx.family === 'extraLarge', big = tall || ctx.family === 'large', P = tall ? 236 : big ? 160 : ctx.family === 'small' ? w - 26 : h - 14, ph = tall ? 246 : big ? 158 : h - 14, x0 = big ? (w - P) / 2 : w - P - 13, y0 = big ? 14 : 5;
  const curl = 24, page = `M${x0} ${y0}H${x0 + P}V${y0 + ph}H${x0 + curl}L${x0} ${y0 + ph - curl}Z`;
  const holes = [0.22, 0.4, 0.6, 0.78].map(k => draw.circle(x0 + P * k, y0 + 9, 3.2)).join('');
  const sheets = [6, 3].map(o => ({ d: draw.rect(x0 + 2, y0 + 8, P - 4, ph + o - 8, 3), fill: o === 6 ? '#CFC5B4' : '#E6DDCD' }));
  const backdrop = ui.canvas(w, h, [{ d: draw.rect(x0 - 3, y0 + 8, P + 9, ph, 6), fill: 'black/0.18' }, sheets, { d: page, fill: '#FDF9F0' }, { d: draw.rect(x0, y0, P, 34), fill: red }, { d: holes, fill: '#7D1019' }, { d: `M${x0 + curl} ${y0 + ph}L${x0} ${y0 + ph - curl}L${x0 + curl - 2} ${y0 + ph - curl + 2}Z`, fill: '#D9CFBD' },
    { text: fmt.date(now, { month: 'long' }), x: x0 + P / 2, y: y0 + 23, size: tall ? 16 : 13, font: 'Tajawal-Bold', color: 'white' }, { text: fmt.date(now, { day: 'numeric' }), x: x0 + P / 2, y: y0 + 34 + (ph - 34) * 0.32, size: P * 0.44, weight: 'black', color: ink, fontWidth: 'condensed' },
    { text: fmt.weekday(now), x: x0 + P / 2, y: y0 + ph - (tall ? 47 : 34), size: tall ? 22 : 14, font: 'Tajawal-Bold', color: red }, { text: hijri(now, { day: 'numeric', month: 'long' }), x: x0 + P / 2 + 4, y: y0 + ph - (tall ? 20 : 15), size: tall ? 16 : 12, font: 'Tajawal-Bold', color: ink }]);
  const wall = { gradient: 'linear', colors: ['#2F6B66', '#20514D'], from: 'top', to: 'bottom' };
  if (ctx.family === 'small') return { background: wall, backdrop, content: ui.gap() };
  const [y, m, d] = fmt.date(now, { locale: 'en-CA', year: 'numeric', month: '2-digit', day: '2-digit' }).split('-').map(Number), first = new Date(Date.UTC(y, m - 1, 1)).getUTCDay(), len = new Date(Date.UTC(y, m, 0)).getUTCDate();
  if (big) {
    const S = tall ? 25 : 20, gapX = (w - 44 - S * 7) / 6, wk = Math.ceil((Math.round((Date.UTC(y, m - 1, d) - Date.UTC(y, 0, 1)) / 86400000) + 1 + new Date(Date.UTC(y, 0, 1)).getUTCDay()) / 7);
    const cell = (t, o) => ui.text(t, tall ? 14 : 12, { width: S, height: tall ? S : 19, anchor: 'center', align: 'center', radius: S / 2, minScale: 0.5, ...o });
    const all = ['S', 'M', 'T', 'W', 'T', 'F', 'S'].map(t => cell(t, { color: '#BFDAD3', font: 'Tajawal-Bold' })).concat(Array.from({ length: first }, () => cell(' ')), Array.from({ length: len }, (_, i) => cell(i + 1, { color: i + 1 === d ? 'white' : (first + i) % 7 === 5 ? '#FFD9A0' : '#E9F2EC', weight: i + 1 === d ? 'heavy' : 'medium', background: i + 1 === d ? red : 'clear' })));
    const info = ui.h([ui.text('Week ' + wk, 14, { font: 'Tajawal-Bold', color: '#E9F2EC' }), ui.gap(), ui.text(len === d ? 'Last day of the month' : '' + plural(len - d, ['day', '2 days', 'days', 'day']) + ' to the end of the month', 13, { color: '#BFDAD3' })], { width: 'fill' });
    return { background: wall, backdrop, padding: { top: ph + (tall ? 38 : 26), h: 22, bottom: tall ? 20 : 8 }, content: ui.v([tall ? info : null, tall ? ui.gap() : null, { type: 'grid', columns: 7, spacing: gapX, rowSpacing: tall ? 3 : 0, children: all, width: 'fill' }], { width: 'fill', height: 'fill' }) };
  }
  const cells = ['S', 'M', 'T', 'W', 'T', 'F', 'S'].map(t => ui.text(t, 11, { color: '#BFDAD3', align: 'center', minScale: 0.5 })).concat(Array.from({ length: first }, () => ui.text(' ', 11)), Array.from({ length: len }, (_, i) => ui.text(i + 1, 12, { color: i + 1 === d ? 'white' : '#E9F2EC', weight: i + 1 === d ? 'heavy' : 'medium', background: i + 1 === d ? red : 'clear', radius: 9, width: 18, height: 18, anchor: 'center' })));
  return { background: wall, backdrop, padding: { v: 9, leading: 0, trailing: 12 }, align: 'trailing', content: ui.h([ui.gap(), { type: 'grid', columns: 7, spacing: 1, rowSpacing: 2, children: cells, width: w - P - 36 }], { width: w - 24 }) };
}

const __draw = render;
render = (ctx) => { const t = __draw(ctx); if (t && t.backdrop && (false || ["medium"].includes(ctx.family))) t.backdrop.mirror = true; return t; };
