/*{"id":"year","name":"Year Spiral","summary":"Every day of the year is a dot, and you are here","symbol":"circle.dotted","category":"يومي","sizes":["small","medium","large","extraLarge"],"hosts":[],"refresh":360,"step":0,"options":[]}*/
function render(ctx) {
  const y = +fmt.date(ctx.now, { locale: 'en', year: 'numeric' }), start = Date.UTC(y, 0, 1), total = (Date.UTC(y + 1, 0, 1) - start) / 86400000;
  const [m, d] = fmt.date(ctx.now, { locale: 'en-US', month: 'numeric', day: 'numeric' }).split('/').map(Number);
  const n = Math.round((Date.UTC(y, m - 1, d) - start) / 86400000) + 1;
  const ink = { light: '#2A2420', dark: '#F3E9DC' }, faint = { light: '#2A2420/0.17', dark: '#F3E9DC/0.2' }, hot = '#F0502E';
  const size = ctx.family === 'medium' ? ctx.height - 20 : ctx.family === 'small' ? ctx.width - 14 : ctx.family === 'extraLarge' ? ctx.width - 44 : ctx.height - 84, c = size / 2;
  // خطوات متساوية على حلزون من الخارج للداخل
  const turns = 5.2, r0 = c - 3, r1 = c * 0.36, dot = size / 100;
  const at = (i) => { const t = i / (total - 1), k = 1 - Math.sqrt(1 - t * (1 - (r1 / r0) ** 2)), r = r0 * Math.sqrt(1 - t * (1 - (r1 / r0) ** 2)); return draw.at(c, c, r, k / (1 - r1 / r0) * turns * 360); };
  const dots = (from, to) => Array.from({ length: Math.max(0, to - from) }, (_, i) => { const p = at(from + i); return draw.circle(p[0], p[1], dot); }).join('');
  const now = at(n - 1);
  const art = ui.canvas(size, size, [{ d: dots(n, total), fill: faint }, { d: dots(0, n - 1), fill: ink }, { d: draw.circle(now[0], now[1], dot * 3.4), fill: hot + '40' }, { d: draw.circle(now[0], now[1], dot * 1.9), fill: hot },
    { text: String(total - n), x: c, y: c - size * 0.02, size: size * 0.17, weight: 'heavy', color: ink, fontWidth: 'condensed' }, { text: 'Left', x: c, y: c + size * 0.105, size: Math.max(size * 0.065, 10), weight: 'medium', color: ink }], { width: size, height: size });
  const background = { light: '#F6EDE0', dark: '#1C1714' };
  if (ctx.family === 'small') return { background, padding: 0, align: 'center', content: art };
  const text = (big) => ui.v([ui.text(y, big, { weight: 'black', color: ink, fontWidth: 'compressed' }), ui.text(Math.round(n / total * 100) + '% done', 15, { color: hot, weight: 'bold' }), ui.text('Day ' + n + ' of ' + total, 12, { color: ink, opacity: 0.7 })], { spacing: 0 });
  if (ctx.family === 'medium') return { background, padding: { v: 10, h: 18 }, content: ui.h([text(56), ui.gap(), art], { width: 'fill', height: 'fill' }) };
  if (ctx.family === 'extraLarge') {
    // الشهور: كل عمود يمتلي مع أيام شهره
    const bars = Array.from({ length: 12 }, (_, i) => { const len = new Date(Date.UTC(y, i + 1, 0)).getUTCDate(), share = i + 1 < m ? 1 : i + 1 > m ? 0 : d / len, on = i + 1 === m; return ui.v([ui.canvas(10, 46, [{ d: draw.rect(0, 0, 10, 46, 5), fill: faint }, share && { d: draw.rect(0, 46 - Math.max(10, 46 * share), 10, Math.max(10, 46 * share), 5), fill: on ? hot : ink }], { width: 10, height: 46 }), ui.text(i + 1, 11, { color: on ? hot : ink, weight: on ? 'heavy' : 'medium' })], { align: 'center', spacing: 4, width: 'fill', anchor: 'center' }); });
    const stat = (v, t) => ui.v([ui.text(v, 26, { weight: 'heavy', color: ink, fontWidth: 'condensed' }), ui.text(t, 12, { color: ink, opacity: 0.7 })], { align: 'center', width: 'fill', anchor: 'center', spacing: -2 });
    return { background, padding: { top: 14, h: 20, bottom: 16 }, align: 'center', content: ui.v([ui.h([ui.text(y, 48, { weight: 'black', color: ink, fontWidth: 'compressed' }), ui.gap(), ui.text(Math.round(n / total * 100) + '% done', 17, { color: hot, weight: 'bold' })], { width: 'fill' }), ui.gap(), art, ui.gap(), ui.h([stat(n, 'days gone'), stat(Math.floor((total - n) / 7), 'weeks left'), stat(12 - m, 'full months left')], { width: 'fill' }), ui.gap(), ui.h(bars, { width: 'fill' })], { align: 'center', width: 'fill', height: 'fill' }) };
  }
  return { background, padding: { top: 12, h: 18, bottom: 10 }, align: 'center', content: ui.v([ui.h([ui.text(y, 40, { weight: 'black', color: ink, fontWidth: 'compressed' }), ui.gap(), ui.text(Math.round(n / total * 100) + '% done', 15, { color: hot, weight: 'bold' })], { width: 'fill' }), ui.gap(), art], { align: 'center', width: 'fill', height: 'fill' }) };
}
