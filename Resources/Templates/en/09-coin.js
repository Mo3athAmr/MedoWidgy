/*{"id":"coin","name":"Market Ink","summary":"A crypto price with its last 7 days","symbol":"chart.line.uptrend.xyaxis","category":"مال","sizes":["small","medium","large","extraLarge"],"hosts":["api.coingecko.com"],"refresh":30,"step":0,"options":[{"key":"coin","label":"Currency","type":"choice","default":"Bitcoin","choices":["Bitcoin","Ethereum","Solana"]}]}*/
const COINS = { 'Bitcoin': 'bitcoin', 'Ethereum': 'ethereum', 'Solana': 'solana' };
function load(ctx) {
  const p = http.getJSON('https://api.coingecko.com/api/v3/coins/' + (COINS[ctx.options.coin] || 'bitcoin') + '/market_chart?vs_currency=usd&days=7').prices.map(x => x[1]);
  const step = Math.max(1, Math.floor(p.length / 48));
  let all = [];
  try { const r = http.getJSON('https://api.coingecko.com/api/v3/simple/price?ids=' + Object.values(COINS).join(',') + '&vs_currencies=usd&include_24hr_change=true'); all = Object.entries(COINS).map(([name, id]) => [name, r[id].usd, r[id].usd_24h_change]); } catch (e) { console.log(String(e)); }
  return { all, now: p[p.length - 1], v: p.filter((_, i) => i % step === 0).concat(p[p.length - 1]) };
}
function sample() { const v = Array.from({ length: 48 }, (_, i) => 88000 + i * 130 + 2600 * Math.sin(i / 4) + 1100 * Math.sin(i * 1.3)); return { now: v[47], v, all: [['Bitcoin', v[47], 1.8], ['Ethereum', 3412.6, -0.9], ['Solana', 188.4, 3.2]] }; }
function render(ctx) {
  const d = ctx.data, w = ctx.width, h = ctx.height, paper = '#EDE7DA', ink = '#131211';
  if (!d) return { background: paper, content: ui.text('The market didn\'t respond', 16, { color: ink }) };
  const lo = Math.min(...d.v), hi = Math.max(...d.v), y0 = h * 0.52, y1 = h * 0.86, up = d.now >= d.v[0], hot = up ? '#1E9E5A' : '#E0402F', edge = w - (ctx.family === 'small' ? 20 : 30);
  const pts = d.v.map((v, i) => [edge * i / (d.v.length - 1), y1 - (v - lo) / ((hi - lo) || 1) * (y1 - y0)]), end = pts[pts.length - 1];
  const hatch = Array.from({ length: Math.ceil((w - edge) / 5) }, (_, i) => draw.line(edge + i * 5, end[1], edge + i * 5, h)).join('');
  const backdrop = ui.canvas(w, h, [{ d: draw.poly(pts.concat([[edge, h], [0, h]])), fill: ink }, { d: hatch, stroke: ink, lineWidth: 1.2, opacity: 0.5 }, { d: draw.circle(end[0], end[1], 9), fill: paper }, { d: draw.circle(end[0], end[1], 6), fill: hot }]);
  const pct = (d.now / d.v[0] - 1) * 100, price = fmt.number(d.now, { maximumFractionDigits: d.now < 1000 ? 2 : 0 });
  const chg = ui.text((up ? '▲ ' : '▼ ') + Math.abs(pct).toFixed(1) + '%', 13, { weight: 'heavy', color: hot });
  if (ctx.family === 'large' || ctx.family === 'extraLarge') {
    const tall = ctx.family === 'extraLarge', a0 = h * (tall ? 0.32 : 0.4), a1 = h * (tall ? 0.53 : 0.68), e = w - 34;
    const q = d.v.map((v, i) => [e * i / (d.v.length - 1), a1 - (v - lo) / ((hi - lo) || 1) * (a1 - a0)]), last = q[q.length - 1], floor = a1 + 10;
    const lines = Array.from({ length: 8 }, (_, i) => draw.line(e + i * 5, last[1], e + i * 5, floor)).join('');
    const art = ui.canvas(w, h, [{ d: draw.poly(q.concat([[e, floor], [0, floor]])) + draw.rect(0, floor - 1, w, h - floor + 1), fill: ink }, { d: lines, stroke: ink, lineWidth: 1.2, opacity: 0.5 }, { d: draw.circle(last[0], last[1], 11), fill: paper }, { d: draw.circle(last[0], last[1], 7), fill: hot }]);
    const money = (n) => fmt.number(n, { maximumFractionDigits: n < 1000 ? 2 : 0 }), avg = d.v.reduce((x, y) => x + y, 0) / d.v.length;
    const stat = (t, v) => ui.v([ui.text(t, 12, { color: paper, opacity: 0.65 }), ui.text(money(v), tall ? 21 : 18, { weight: 'heavy', fontWidth: 'condensed', color: paper })], { align: 'center', width: 'fill', anchor: 'center' });
    const head = ui.v([ui.h([ui.text(ctx.options.coin, 18, { font: 'Tajawal-Bold', color: ink }), ui.gap(), ui.text((up ? '▲ ' : '▼ ') + Math.abs((d.now / d.v[0] - 1) * 100).toFixed(1) + '%', 17, { weight: 'heavy', color: hot })], { width: 'fill' }), ui.text(price, tall ? 92 : 74, { weight: 'black', fontWidth: 'compressed', color: ink, minScale: 0.5 }), ui.text('In dollars, last 7 days', 12, { color: ink, opacity: 0.6 })], { width: 'fill', spacing: tall ? -8 : -6 });
    const stats = ui.h([stat('High', hi), stat('Average', avg), stat('Low', lo)], { width: 'fill' });
    const row = ([name, usd, ch]) => ui.h([ui.text(name, 15, { font: 'Tajawal-Bold', color: paper }), ui.gap(), ui.text(money(usd), 16, { weight: 'bold', color: paper, monospacedDigit: true }), ui.text((ch >= 0 ? '+' : '') + Number(ch || 0).toFixed(1) + '%', 13, { weight: 'heavy', color: ch >= 0 ? '#45C983' : '#FF6B5C', width: 58, anchor: 'trailing', align: 'trailing' })], { width: 'fill', height: 36 });
    const list = tall ? (d.all || []).flatMap((x) => [{ type: 'divider', color: paper + '26' }, row(x)]) : [];
    return { background: paper, backdrop: art, padding: { top: 16, h: 20, bottom: tall ? 14 : 18 }, content: ui.v([head, ui.gap(), stats, list.length ? { type: 'shape', kind: 'rect', fill: 'clear', width: 1, height: 14 } : null, ...list], { height: 'fill', width: 'fill' }) };
  }
  if (ctx.family === 'small') return { background: paper, backdrop, padding: { top: 12, h: 14, bottom: 10 }, content: ui.v([ui.h([ui.text(ctx.options.coin, 13, { font: 'Tajawal-Bold', color: ink }), ui.gap(), chg], { width: 'fill' }), ui.text(price, 38, { weight: 'black', fontWidth: 'compressed', color: ink, minScale: 0.5 })], { spacing: -2, width: 'fill' }) };
  return { background: paper, backdrop, padding: { top: 12, h: 18, bottom: 12 }, content: ui.v([ui.h([ui.v([ui.text(ctx.options.coin, 14, { font: 'Tajawal-Bold', color: ink }), chg], { spacing: 0 }), ui.gap(), ui.text(price, 54, { weight: 'black', fontWidth: 'compressed', color: ink })], { width: 'fill', align: 'top' }), ui.gap(), ui.h([ui.gap(), ui.text('Last 7 days, in dollars', 11, { color: paper, opacity: 0.8 })], { width: 'fill' })], { height: 'fill' }) };
}
