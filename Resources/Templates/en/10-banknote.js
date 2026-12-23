/*{"id":"banknote","name":"Exchange Note","summary":"An exchange rate engraved on a banknote","symbol":"banknote","category":"مال","sizes":["small","medium","large","extraLarge"],"hosts":["open.er-api.com"],"refresh":360,"step":0,"options":[{"key":"from","label":"From","type":"choice","default":"Euro","choices":["Euro","US dollar","British pound","Turkish lira","Egyptian pound","UAE dirham","Japanese yen"]},{"key":"to","label":"To","type":"choice","default":"Saudi riyal","choices":["Saudi riyal","US dollar","Euro","Egyptian pound","UAE dirham","Kuwaiti dinar"]}]}*/
const C = { 'Euro': ['EUR', '€'], 'US dollar': ['USD', '$'], 'British pound': ['GBP', '£'], 'Turkish lira': ['TRY', '₺'], 'Egyptian pound': ['EGP', 'E£'], 'UAE dirham': ['AED', 'AED'], 'Japanese yen': ['JPY', '¥'], 'Saudi riyal': ['SAR', 'SAR'], 'Kuwaiti dinar': ['KWD', 'KWD'] };
function load(ctx) { return { rate: http.getJSON('https://open.er-api.com/v6/latest/' + (C[ctx.options.from] || C['Euro'])[0]).rates[(C[ctx.options.to] || C['Saudi riyal'])[0]] }; }
function sample() { return { rate: 4.3821 }; }
function rosette(cx, cy, R, petals, turns, seed) {
  const out = [];
  for (let k = 0; k < turns; k++) { const pts = []; for (let i = 0; i <= 120; i++) { const a = i * 3; pts.push(draw.at(cx, cy, R * (0.62 + 0.3 * Math.sin((a * petals + k * 360 / turns) * Math.PI / 180) * Math.cos(seed)), a)); } out.push(draw.poly(pts)); }
  return out.join('');
}
function render(ctx) {
  const d = ctx.data, w = ctx.width, h = ctx.height, ink = '#1F4A3C', sym = (C[ctx.options.from] || C['Euro'])[1], small = ctx.family === 'small';
  if (ctx.family === 'large' || ctx.family === 'extraLarge') {
    const tall = ctx.family === 'extraLarge', paper = '#DCE8D3', rust = '#A8482F', X = w / 2, R = tall ? 104 : 82, Y = R + (tall ? 34 : 24);
    const wavy = Array.from({ length: Math.ceil(h / 13) }, (_, i) => draw.wave(w, 8 + i * 13, 5, w * 0.34, i * 0.07)).join('');
    const corner = (x, y) => rosette(x, y, 26, 8, 4, 0.2);
    const art = ui.canvas(w, h, [{ d: wavy, stroke: '#C98F5A', lineWidth: 0.7, opacity: 0.5 }, { d: rosette(X, Y, R, 9, 8, 0.2), stroke: ink, lineWidth: 0.7, opacity: 0.75 }, { d: rosette(X, Y, R * 0.64, 6, 7, 0.4), stroke: rust, lineWidth: 0.7, opacity: 0.8 }, { d: draw.circle(X, Y, R * 0.32), fill: paper }, { d: draw.circle(X, Y, R * 0.32), stroke: ink, lineWidth: 1.6 }, { text: sym, x: X, y: Y, size: sym.length > 1 ? R * 0.21 : R * 0.4, weight: 'heavy', design: 'serif', color: ink },
      { d: corner(34, 34) + corner(w - 34, 34), stroke: rust, lineWidth: 0.6, opacity: 0.7 }, { d: draw.rect(7, 7, w - 14, h - 14, 18), stroke: ink, lineWidth: 1.3 }, { d: draw.rect(11, 11, w - 22, h - 22, 15), stroke: ink, lineWidth: 0.6 }]);
    const n = (v) => fmt.number(v, { maximumFractionDigits: v < 10 ? 3 : v < 1000 ? 2 : 0 }), r = d ? d.rate : 0;
    const row = (x, from, to, v) => ui.h([ui.text(fmt.number(x) + ' ' + from, 15, { font: 'Tajawal-Bold', color: ink }), ui.gap(), ui.text(d ? n(v) : '--', 17, { weight: 'bold', design: 'serif', color: ink }), ui.text(to, 13, { color: rust, weight: 'semibold' })], { width: 'fill', height: tall ? 27 : 24, spacing: 5 });
    const table = (list) => ui.v(list, { width: 'fill', background: paper + 'E6', radius: 12, padding: { h: 12, v: 4 } }), A = ctx.options.from, B = ctx.options.to;
    const hero = ui.v([ui.text(d ? n(r) : '--', tall ? 60 : 46, { weight: 'bold', design: 'serif', color: ink, background: paper, padding: { h: 10 }, radius: 10 }), ui.text('1 ' + A + ' in ' + B, 14, { font: 'Tajawal-Bold', color: rust, background: paper, padding: { h: 10, v: 2 }, radius: 8 })], { align: 'center', spacing: -2 });
    return { background: paper, backdrop: art, align: 'center', padding: { top: Y + R + 2, h: 24, bottom: 24 }, content: ui.v([hero, ui.gap(), tall ? table([10, 50, 100, 500].map(x => row(x, A, B, x * r))) : table([50, 100].map(x => row(x, A, B, x * r))), tall ? ui.gap() : null, tall ? table([10, 100].map(x => row(x, B, A, r ? x / r : 0))) : null], { align: 'center', width: 'fill', height: 'fill' }) };
  }
  const cx = small ? w * 0.5 : h * 0.62, cy = small ? h * 0.38 : h * 0.5, R = small ? h * 0.42 : h * 0.6;
  const waves = Array.from({ length: 16 }, (_, i) => draw.wave(w, h * 0.04 + i * h * 0.062, 5, w * (small ? 0.7 : 0.34), i * 0.07)).join('');
  const backdrop = ui.canvas(w, h, [{ d: waves, stroke: '#C98F5A', lineWidth: 0.7, opacity: 0.55 }, { d: rosette(cx, cy, R, 9, 7, 0.2), stroke: ink, lineWidth: 0.6, opacity: 0.75 }, { d: rosette(cx, cy, R * 0.62, 6, 6, 0.4), stroke: '#A8482F', lineWidth: 0.6, opacity: 0.8 }, { d: draw.circle(cx, cy, R * 0.3), fill: '#DCE8D3' }, { d: draw.circle(cx, cy, R * 0.3), stroke: ink, lineWidth: 1.4 },
    { text: sym, x: cx, y: cy, size: sym.length > 1 ? R * 0.2 : R * 0.38, weight: 'heavy', design: 'serif', color: ink }, { d: draw.rect(6, 6, w - 12, h - 12, small ? 17 : 17), stroke: ink, lineWidth: 1.2 }]);
  const rate = d ? fmt.number(d.rate, { maximumFractionDigits: d.rate < 10 ? 3 : 2 }) : '--', from = '1 ' + ctx.options.from;
  if (small) return { background: '#DCE8D3', backdrop, padding: { h: 14, bottom: 12, top: 12 }, content: ui.v([ui.gap(), ui.text(rate, 34, { weight: 'bold', design: 'serif', color: ink, background: '#DCE8D3', padding: { h: 4 } }), ui.text(from + ' in ' + ctx.options.to, 11, { color: ink, weight: 'semibold', background: '#DCE8D3', padding: { h: 4 } })], { height: 'fill', spacing: -3 }) };
  return { background: '#DCE8D3', backdrop, padding: { h: 24, v: 18 }, content: ui.v([ui.text(from, 14, { font: 'Tajawal-Bold', color: ink, background: '#DCE8D3', padding: { h: 5 } }), ui.gap(), ui.text(rate, 52, { weight: 'bold', design: 'serif', color: ink, background: '#DCE8D3', padding: { h: 5 } }), ui.text(ctx.options.to, 15, { font: 'Tajawal-Bold', color: '#A8482F', background: '#DCE8D3', padding: { h: 5 } })], { height: 'fill', spacing: -2 }) };
}

const __draw = render;
render = (ctx) => { const t = __draw(ctx); if (t && t.backdrop && (false || ["medium"].includes(ctx.family))) t.backdrop.mirror = true; return t; };
