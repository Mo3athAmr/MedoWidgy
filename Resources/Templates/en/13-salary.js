/*{"id":"salary","name":"Salary Tower","summary":"The coins rise as payday gets closer","symbol":"centsign.circle.fill","category":"مال","sizes":["small","medium","large","extraLarge"],"hosts":[],"refresh":360,"step":0,"options":[{"key":"day","label":"Payday of the month","type":"number","default":27}]}*/
function render(ctx) {
  const pay = Math.max(1, Math.min(31, +ctx.options.day || 27)), [y, m, d] = fmt.date(ctx.now, { locale: 'en-CA', year: 'numeric', month: '2-digit', day: '2-digit' }).split('-').map(Number);
  const on = (yy, mm) => Date.UTC(yy, mm, Math.min(pay, new Date(Date.UTC(yy, mm + 1, 0)).getUTCDate())), today = Date.UTC(y, m - 1, d);
  let next = on(y, m - 1), prev = on(y, m - 2); if (next < today) { prev = next; next = on(y, m); }
  const left = Math.round((next - today) / 86400000), k = 1 - left / Math.max(1, (next - prev) / 86400000), w = ctx.width, h = ctx.height, wide = ctx.family === 'medium';
  const tall = ctx.family === 'extraLarge', big = tall || ctx.family === 'large';
  const stacks = big ? [0.13, 0.31, 0.49, 0.67, 0.85] : wide ? [0.1, 0.24, 0.38, 0.52] : [0.17, 0.46, 0.75], rx = big ? 25 : wide ? 21 : 20, ry = rx * 0.32, step = big ? 9 : 7.6, max = Math.floor((h * (tall ? 0.42 : big ? 0.46 : wide ? 0.82 : 0.38)) / step), items = [];
  // كل عمود يكتمل قبل ما يبدأ اللي بعده، وآخر عمود هو الأقصر
  stacks.forEach((sx, s) => {
    const share = Math.min(1, Math.max(0, k * stacks.length - s)), n = Math.max(1, Math.round(share * max * (1 - s * 0.14))), x = w * sx + 6, base = h - 16 - (s % 2) * 7;
    const wob = random(s + 5);
    for (let i = 0; i < n; i++) { const cx = x + (wob() - 0.5) * 3.4, cy = base - i * step; items.push({ d: `M${cx - rx} ${cy}V${cy - step + 1.4}H${cx + rx}V${cy}A${rx} ${ry} 0 0 1 ${cx - rx} ${cy}Z`, fill: i % 2 ? '#D79A22' : '#C48512' }, { d: draw.ellipse(cx, cy - step + 1.4, rx, ry), fill: '#FFD15C' }, i === n - 1 && { d: draw.ellipse(cx, cy - step + 1.4, rx * 0.68, ry * 0.68), stroke: '#C48512', lineWidth: 1.3 }); }
  });
  const ink = '#FFF3D0', num = left === 0 ? ui.text('Paid!', 34, { font: 'Cairo-Black', color: '#FFD15C' }) : ui.text(left, wide ? 66 : 50, { weight: 'black', color: '#FFD15C', design: 'rounded' });
  const label = left === 0 ? 'Happy payday' : left === 1 ? 'day to payday' : left === 2 ? '2 days to payday' : (left <= 10 ? 'days' : 'days') + ' to payday';
  const words = ui.v([num, ui.text(label, 13, { font: 'Tajawal-Bold', color: ink })], { spacing: -6 });
  if (big) {
    const all = Math.round((next - prev) / 86400000), gone = all - left, wd = fmt.date(next, { weekday: 'long', day: 'numeric', month: 'long' });
    let fridays = 0; for (let t = today + 86400000; t <= next; t += 86400000) if (new Date(t).getUTCDay() === 5) fridays++;
    const hero = left === 0 ? ui.text('Paid!', tall ? 76 : 56, { font: 'Cairo-Black', color: '#FFD15C' }) : ui.text(left, tall ? 124 : 88, { weight: 'black', color: '#FFD15C', design: 'rounded' });
    const stat = (v, t) => ui.v([ui.text(v, 22, { weight: 'heavy', color: ink, design: 'rounded' }), ui.text(t, 12, { color: ink, opacity: 0.75 })], { align: 'trailing', spacing: -1 });
    const side = ui.v([stat(gone, 'days gone'), stat(fridays, fridays === 1 ? 'weekend left' : 'weekends left'), tall ? stat(Math.round(k * 100) + '%', 'of the cycle') : null], { align: 'trailing', spacing: tall ? 10 : 6, padding: { top: 10 } });
    return { background: '#0F3B2E', backdrop: ui.canvas(w, h, [{ d: draw.rect(0, h - 26, w, 26), fill: '#0A2A21' }, items]), padding: { top: 8, h: 22, bottom: 10 }, content: ui.v([ui.h([ui.v([hero, ui.v([ui.text(label, tall ? 20 : 17, { font: 'Tajawal-Bold', color: ink }), ui.text(wd, 13, { color: ink, opacity: 0.75 })], { spacing: 1 })], { spacing: tall ? -14 : -9 }), ui.gap(), side], { width: 'fill', align: 'top' }), tall ? { type: 'progress', value: k, color: '#FFD15C', track: 'white/0.14', thickness: 8, padding: { top: 18 } } : null, ui.gap()], { height: 'fill', width: 'fill' }) };
  }
  return { background: '#0F3B2E', backdrop: ui.canvas(w, h, [{ d: draw.rect(0, h - 20, w, 20), fill: '#0A2A21' }, items]), padding: { top: wide ? 16 : 6, h: wide ? 20 : 13, bottom: 10 }, content: ui.v([words, ui.gap()], { height: 'fill' }) };
}

const __draw = render;
render = (ctx) => { const t = __draw(ctx); if (t && t.backdrop && (false || ["medium"].includes(ctx.family))) t.backdrop.mirror = true; return t; };
