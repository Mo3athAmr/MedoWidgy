/*{"id":"poetry","name":"Verse of the Day","summary":"A classic line of Arabic poetry every day","symbol":"text.quote","category":"ثقافة","sizes":["medium","large","extraLarge"],"hosts":[],"refresh":360,"step":0,"options":[]}*/
const LINES = [
  ['على قدر أهل العزم تأتي العزائم', 'وتأتي على قدر الكرام المكارم', 'Al-Mutanabbi'],
  ['إذا غامرت في شرف مروم', 'فلا تقنع بما دون النجوم', 'Al-Mutanabbi'],
  ['ما كل ما يتمنى المرء يدركه', 'تجري الرياح بما لا تشتهي السفن', 'Al-Mutanabbi'],
  ['السيف أصدق أنباء من الكتب', 'في حده الحد بين الجد واللعب', 'Abu Tammam'],
  ['ستبدي لك الأيام ما كنت جاهلا', 'ويأتيك بالأخبار من لم تزود', 'Tarafa ibn al-Abd'],
  ['نعيب زماننا والعيب فينا', 'وما لزماننا عيب سوانا', 'Imam al-Shafi\'i'],
  ['ألا ليت الشباب يعود يوما', 'فأخبره بما فعل المشيب', 'Abu al-Atahiya'],
];
function render(ctx) {
  const day = Math.round(Date.parse(fmt.date(ctx.now, { locale: 'en-CA', year: 'numeric', month: '2-digit', day: '2-digit' })) / 86400000);
  const [a, b, who] = LINES[day % LINES.length], w = ctx.width, h = ctx.height, big = ctx.family === 'large';
  const ink = { light: '#143A36', dark: '#F0E3C4' }, line = { light: '#B07A2A', dark: '#C99A4B' };
  // نجمة ثمانية تتكرر حول مركز خارج الحافة، مثل زخرفة باب
  if (ctx.family === 'extraLarge') {
    const f = 'NotoNaskhArabic-Bold', X = w / 2, Y = h * 0.505, S = w * 0.36, rings = [];
    for (let k = 0; k < 6; k++) { const r = S * (1 - k * 0.1); rings.push(draw.star(X, Y, r, r * 0.765, 8, k * 22.5)); }
    for (let i = 0; i < 16; i++) { const p = draw.at(X, Y, S, i * 22.5), q = draw.at(X, Y, S * 0.52, i * 22.5); rings.push(draw.line(p[0], p[1], q[0], q[1])); }
    const rule = draw.line(24, Y, X - S - 10, Y) + draw.line(X + S + 10, Y, w - 24, Y), [c, e, by] = LINES[(day + 3) % LINES.length];
    const verse = (x, y, size) => ui.v([ui.text(x, size, { font: f, color: ink, minScale: 0.6 }), ui.text(y, size, { font: f, color: ink, minScale: 0.6 })], { align: 'center', spacing: 2, width: 'fill', anchor: 'center' });
    return { background: { light: '#F3E8D0', dark: '#0E2B28' }, padding: { h: 18, top: 16, bottom: 18 }, align: 'center',
      backdrop: ui.canvas(w, h, [{ d: rings.join(''), stroke: line, lineWidth: 1, opacity: 0.7 }, { d: draw.circle(X, Y, S * 0.44), fill: { light: '#F3E8D0', dark: '#0E2B28' } }, { d: draw.circle(X, Y, S * 0.44), stroke: line, lineWidth: 1.4 }, { d: rule, stroke: line, lineWidth: 1, opacity: 0.6 }]),
      content: ui.z([ui.text(who, 17, { font: 'Tajawal-Bold', color: line, lines: 2, align: 'center', width: S * 0.74, anchor: 'center', y: 5 }), ui.v([verse(a, b, 28), ui.gap(), verse(c, e, 19), ui.text(by, 13, { font: 'Tajawal-Bold', color: line })], { align: 'center', height: 'fill', width: 'fill' })], { align: 'center', width: 'fill', height: 'fill', anchor: 'center' }) };
  }
  const cx = big ? w * 0.5 : 0, cy = big ? h * 1.02 : h * 0.5, R = big ? w * 0.44 : h * 0.62, art = [];
  for (let k = 0; k < 6; k++) { const r = R * (1 - k * 0.155); art.push(draw.star(cx, cy, r, r * 0.765, 8, k * 22.5), draw.circle(cx, cy, r * 0.74)); }
  for (let i = 0; i < 16; i++) { const p = draw.at(cx, cy, R, i * 22.5), q = draw.at(cx, cy, R * 0.22, i * 22.5); art.push(draw.line(p[0], p[1], q[0], q[1])); }
  const backdrop = ui.canvas(w, h, [{ d: art.join(''), stroke: line, lineWidth: 1, opacity: 0.6 }]);
  const f = 'NotoNaskhArabic-Bold', size = big ? 27 : 20;
  const words = ui.v([ui.text(a, size, { font: f, color: ink, minScale: 0.6 }), ui.text(b, size, { font: f, color: ink, minScale: 0.6 }), ui.text(who, 13, { font: 'Tajawal-Bold', color: line, padding: { top: 6 } })], { spacing: big ? 6 : 0, align: big ? 'center' : 'leading' });
  const background = { light: '#F3E8D0', dark: '#0E2B28' };
  if (big) return { background, backdrop, padding: { top: 34, h: 18, bottom: 10 }, align: 'top', content: words };
  return { background, backdrop, padding: { h: 18, v: 10 }, content: ui.h([{ ...words, width: w - 36 - h * 0.44 }, ui.gap()], { width: 'fill', height: 'fill' }) };
}

const __draw = render;
render = (ctx) => { const t = __draw(ctx); if (t && t.backdrop && (false || ["medium"].includes(ctx.family))) t.backdrop.mirror = true; return t; };
