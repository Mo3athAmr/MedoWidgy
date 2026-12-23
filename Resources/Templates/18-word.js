/*{"id":"word","name":"كلمة بالإنجليزي","summary":"كلمة كل يوم، اضغطها ويطلع المعنى","symbol":"textformat.abc","category":"ثقافة","sizes":["small","medium","large","extraLarge"],"hosts":[],"refresh":180,"step":0,"options":[]}*/
const WORDS = [['Resilient', 'مرن، ينهض بعد العثرة', 'She stayed resilient.'], ['Glimpse', 'لمحة خاطفة', 'I caught a glimpse of the sea.'], ['Thrive', 'يزدهر', 'Plants thrive in the sun.'], ['Subtle', 'خفي، دقيق', 'A subtle change in tone.'], ['Wander', 'يتجول بلا هدف', 'We wandered the old city.'], ['Vivid', 'حي، زاهٍ', 'A vivid memory.'], ['Embrace', 'يحتضن، يتقبل', 'Embrace the challenge.'], ['Quaint', 'جذاب بطابع قديم', 'A quaint little café.'], ['Notion', 'فكرة، تصور', 'I like that notion.'], ['Humble', 'متواضع', 'He stayed humble.'], ['Keen', 'متحمس، حريص', 'She is keen to learn.'], ['Linger', 'يبقى، يتلكأ', 'The scent lingered.'], ['Bold', 'جريء', 'A bold decision.'], ['Odyssey', 'رحلة طويلة', 'A ten-year odyssey.']];
const day = (ctx) => Math.round(Date.parse(fmt.date(ctx.now, { locale: 'en-CA', year: 'numeric', month: '2-digit', day: '2-digit' })) / 86400000);
function onAction(ctx) { return { open: ctx.state.open === day(ctx) ? 0 : day(ctx) }; }
function render(ctx) {
  const d = day(ctx), [en, ar, ex] = WORDS[d % WORDS.length], open = ctx.state.open === d, w = ctx.width, h = ctx.height, wide = ctx.family === 'medium';
  const [bg, fg, sh] = [['#E63323', '#FFF4E3', '#C32517'], ['#FFCB1F', '#161616', '#F0B400'], ['#1D4ED8', '#F4F1E6', '#1A41B0'], ['#111111', '#F5F0E6', '#262626'], ['#F2EDE2', '#E63323', '#E2D9C6']][d % 5];
  // الحرف الأول ضخم ومقصوص من الحافة، مثل ملصق سويسري
  const backdrop = ui.canvas(w, h, [{ text: en[0], x: wide ? w * 0.86 : w * 0.72, y: h * 0.42, size: h * 1.5, weight: 'black', color: sh, fontWidth: 'expanded' }]);
  if (ctx.family === 'large' || ctx.family === 'extraLarge') {
    const tall = ctx.family === 'extraLarge', H = tall ? h * 0.6 : h;
    const art = ui.canvas(w, h, [{ text: en[0], x: w * 0.72, y: H * 0.4, size: H * 1.05, weight: 'black', color: sh, fontWidth: 'expanded' }, tall && { d: draw.rect(0, H, w, h - H), fill: fg }]);
    const top = ui.h([ui.text(fmt.date(ctx.now, { locale: 'en-GB', weekday: 'short', day: '2-digit', month: 'short' }), 14, { weight: 'bold', color: fg }), ui.gap(), ui.sym(open ? 'eye' : 'hand.tap', 17, { color: fg })], { width: 'fill' });
    const word = ui.v([ui.text(en, tall ? 66 : 62, { weight: 'heavy', color: fg, minScale: 0.45, tracking: -1 }), ui.text(ex, 17, { color: fg, opacity: 0.9, lines: 2 }), ui.text(open ? ar : 'tap for meaning', open ? 25 : 13, { font: open ? 'Tajawal-Bold' : undefined, color: fg, opacity: open ? 1 : 0.7, lines: 2, padding: { top: 6 } })], { width: 'fill', spacing: 4 });
    const card = ui.tap('flip', ui.v([top, ui.gap(), word], { width: 'fill', height: tall ? H - 36 : 'fill' }));
    const row = (k) => { const x = WORDS[(d - k + WORDS.length * 9) % WORDS.length]; return ui.h([ui.text(x[0], 18, { weight: 'heavy', color: bg }), ui.gap(), ui.text(x[1], 14, { font: 'Tajawal-Bold', color: bg, opacity: 0.85, maxWidth: 170 })], { width: 'fill', height: 37 }); };
    return { dir: 'ltr', background: bg, backdrop: art, padding: { top: 18, h: 20, bottom: tall ? 12 : 20 }, content: tall ? ui.v([card, ui.gap(), ui.text('Last days', 13, { weight: 'bold', color: bg, opacity: 0.6 }), ...[1, 2, 3, 4].flatMap(k => k > 1 ? [{ type: 'divider', color: bg + '33' }, row(k)] : [row(k)])], { width: 'fill', height: 'fill' }) : card };
  }
  const face = open ? ui.v([ui.text(ar, wide ? 26 : 20, { font: 'Tajawal-Bold', color: fg, lines: 3, width: 'fill', anchor: 'trailing', align: 'trailing' }), wide ? ui.text(ex, 14, { color: fg, opacity: 0.85, lines: 2 }) : null], { width: 'fill', spacing: 4 })
    : ui.v([ui.text(en, wide ? 52 : 34, { weight: 'heavy', color: fg, minScale: 0.45, tracking: -1 }), ui.text('tap for meaning', 11, { color: fg, opacity: 0.7, weight: 'medium' })], { width: 'fill' });
  return { dir: 'ltr', background: bg, backdrop, padding: { h: 15, v: 13 }, content: ui.tap('flip', ui.v([ui.text(open ? en : fmt.date(ctx.now, { locale: 'en-GB', day: '2-digit', month: 'short' }), 13, { weight: 'bold', color: fg }), ui.gap(), face], { height: 'fill', width: 'fill' })) };
}
