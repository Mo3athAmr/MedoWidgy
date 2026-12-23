/*{"id":"till","name":"Stripe Register","summary":"Today's sales on an old cash register, with recent payments on the tape","symbol":"storefront.fill","category":"خدمات","sizes":["small","medium","large","extraLarge"],"hosts":[],"services":["stripe"],"refresh":30,"step":0,"options":[]}*/
const D = 86400000, key = (ms) => fmt.date(ms, { locale: 'en-CA', year: 'numeric', month: '2-digit', day: '2-digit' });
const unit = (c) => ['jpy', 'krw', 'vnd', 'clp', 'xof', 'xaf'].includes(c) ? 1 : ['kwd', 'bhd', 'omr', 'jod', 'tnd'].includes(c) ? 1000 : 100;
const SIGN = { usd: '$', eur: '€', gbp: '£', sar: 'SAR', aed: 'AED', kwd: 'KWD', qar: 'QAR', bhd: 'BHD', omr: 'OMR' };
function load(ctx) {
  const from = Math.floor((ctx.now - 7 * D) / 1000); let all = [], after;
  for (let i = 0; i < 4; i++) {
    const page = service.list(service.run('stripe', ['STRIPE_LIST_CHARGES'], { limit: 100, created: { gte: from }, created_gte: from, starting_after: after }), 'data', 'charges');
    all = all.concat(page); if (page.length < 100 || page[page.length - 1].created < from) break; after = page[page.length - 1].id;
  }
  const good = all.filter(c => c.created >= from && c.status === 'succeeded'), money = {}; good.forEach(c => { money[c.currency] = (money[c.currency] || 0) + c.amount; });
  const cur = (Object.entries(money).sort((a, b) => b[1] - a[1])[0] || ['usd'])[0], mine = good.filter(c => c.currency === cur), days = {}, n = {};
  mine.forEach(c => { const k = key(c.created * 1000); days[k] = (days[k] || 0) + (c.amount - (c.amount_refunded || 0)) / unit(cur); n[k] = (n[k] || 0) + 1; });
  return { cur, days, n, last: mine.slice(0, 6).map(c => ({ v: c.amount / unit(cur), at: c.created * 1000, name: String(c.description || (c.billing_details && c.billing_details.name) || 'payment').slice(0, 40), back: !!c.refunded })) };
}
function sample(ctx) {
  const v = [1284, 960, 1430, 720, 1110, 845, 1320], days = {}, n = {}; v.forEach((x, i) => { days[key(ctx.now - i * D)] = x; n[key(ctx.now - i * D)] = Math.round(x / 58); });
  return { cur: 'usd', days, n, last: [['Yearly plan', 96, 12], ['Calendar template', 14, 41], ['Monthly plan', 9, 75], ['Team plan', 240, 130], ['Monthly plan', 9, 190], ['Calendar template', 14, 220]].map(([name, x, m]) => ({ name, v: x, at: ctx.now - m * 60000 })) };
}
function render(ctx) {
  const d = ctx.data, w = ctx.width, h = ctx.height, ink = '#2B1E3F', sub = '#6F5E86', background = '#E9DDF5', brass = '#E3B04B', body = '#5B3FA0', deep = '#432C7C', T = (v, s, o) => ui.text(v, s, { color: ink, ...o }), F = 'Tajawal-Bold';
  if (!d) return { background, content: service.off(ctx, 'stripe', 'Your sales', { ink, sub }) };
  const today = d.days[key(ctx.now)] || 0, count = d.n[key(ctx.now)] || 0, sign = SIGN[d.cur] || d.cur.toUpperCase(), cash = (v) => fmt.number(v, { maximumFractionDigits: v < 100 && v % 1 ? 2 : 0 }), total = cash(today);
  /** كاشير عرضه W: لوحات الرقم تطلع من فوقه */
  const till = (x, y, W) => {
    const u = W / 100, chars = sign.length === 1 ? [sign, ...total] : [...total, sign], cw = Math.min(13 * u, 74 * u / chars.length), start = x + 50 * u - chars.length * cw / 2, out = [], keys = [], dark = [];
    chars.forEach((c, i) => { const X = start + i * cw, small = c === sign || /[.,٫٬]/.test(c); out.push({ d: draw.rect(X + cw / 2 - 0.8 * u, y + 14 * u, 1.6 * u, 12 * u), fill: '#9A7426' }, { d: draw.rect(X + 0.5 * u, y - 3 * u, cw - u, 19 * u, 1.6 * u), fill: '#FFFDF7' }, { text: c, x: X + cw / 2, y: y + 6.5 * u, size: Math.min(14 * u, cw * 1.35) * (c.length > 1 ? 0.5 : 1), weight: 'heavy', color: small ? sub : ink }); });
    for (let r = 0; r < 3; r++) for (let c = 0; c < 5; c++) (c === 4 ? dark : keys).push(draw.circle(x + (27 + c * 11.5) * u + r * 0, y + (37 + r * 9) * u, 3.4 * u));
    out.push({ d: `M${x + 13 * u} ${y + 22 * u}H${x + 87 * u}L${x + 96 * u} ${y + 64 * u}H${x + 4 * u}Z`, fill: body }, { d: draw.rect(x + 13 * u, y + 21 * u, 74 * u, 6 * u, 2 * u), fill: brass }, { d: keys.join(''), fill: '#FFFDF7' }, { d: dark.join(''), fill: '#F0705A' }, { d: draw.rect(x, y + 63 * u, 100 * u, 20 * u, 2.5 * u), fill: deep }, { d: draw.rect(x + 5 * u, y + 67 * u, 90 * u, 12 * u, 1.5 * u), stroke: brass, lineWidth: 1.4 }, { d: draw.circle(x + 50 * u, y + 73 * u, 2.6 * u), fill: brass });
    return out;
  };
  const fam = ctx.family, note = T(count ? plural(count, ['payment', '2 payments', 'payments', 'payment']) + ' today' : 'No sales today', 13, { id: 'count', font: F });
  if (fam === 'small') return { background, padding: { bottom: 11, h: 12, top: 0 }, backdrop: ui.canvas(w, h, till(w * 0.1, h * 0.12, w * 0.8)), content: ui.v([ui.gap(), note], { width: 'fill', height: 'fill', align: 'center' }) };
  const week = Array.from({ length: 7 }, (_, i) => d.days[key(ctx.now - (6 - i) * D)] || 0), sum = week.reduce((a, b) => a + b, 0), item = (c, i) => ui.h([T(c.name, 14, { id: 'n' + i, width: 'fill', strikethrough: c.back }), T(cash(c.v), 14, { id: 'v' + i, weight: 'bold', monospacedDigit: true })], { width: 'fill', spacing: 8 });
  if (fam === 'medium') {
    const W = h * 1.06; return { background, padding: { v: 16, leading: 18, trailing: W + 26 }, backdrop: ui.canvas(w, h, till(w - 14 - W, h * 0.14, W)), content: ui.v([note, T('Week: ' + cash(sum), 13, { id: 'week', color: sub }), ui.gap(), ...d.last.slice(0, 3).map(item)], { width: 'fill', height: 'fill', spacing: 3 }) };
  }
  // الشريط الورقي يطلع من الكاشير بحافة مسننة
  const tall = fam === 'extraLarge', W = w * (tall ? 0.74 : 0.6), x = (w - W) / 2, y = tall ? 28 : 24, py = y + W * 0.84, pw = w - 44, teeth = []; for (let i = 0; i <= 26; i++) teeth.push([22 + pw * i / 26, h - (i % 2 ? 12 : 18)]);
  const paper = { d: draw.poly([[22, py], [22 + pw, py], ...teeth.reverse()], true), fill: '#FFFDF7' };
  const max = Math.max(1, ...week), bars = ui.h(week.map((v, i) => ui.v([ui.gap(), { type: 'shape', kind: 'rect', radius: 4, fill: i === 6 ? '#F0705A' : body, width: 'fill', height: Math.max(4, 58 * v / max) }, T(fmt.date(ctx.now - (6 - i) * D, { weekday: 'narrow' }), 12, { color: sub })], { width: 'fill', height: 82, align: 'center', spacing: 3 })), { width: 'fill', spacing: 8 });
  return { background, padding: { top: py + 12, h: 38, bottom: 28 }, backdrop: ui.canvas(w, h, [paper, ...till(x, y, W)]), content: ui.v([ui.h([note, ui.gap(), T('Week: ' + cash(sum), 13, { id: 'week', color: sub })], { width: 'fill' }), ui.gap(), ...(tall ? [bars, ui.gap()] : []), ...d.last.slice(0, tall ? 5 : 3).flatMap((c, i) => i ? [ui.gap(), item(c, i)] : [item(c, i)])], { width: 'fill', height: 'fill' }) };
}
