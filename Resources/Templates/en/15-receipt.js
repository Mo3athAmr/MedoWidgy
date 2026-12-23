/*{"id":"receipt","name":"Task Receipt","summary":"Today's tasks on a receipt. Tick them off from the screen","symbol":"checklist","category":"إنتاجية","sizes":["medium","large","extraLarge"],"hosts":[],"refresh":60,"step":0,"options":[{"key":"tasks","label":"Tasks, one per line","type":"list","default":"Check email\n30-minute workout\nCall family\nRead 10 pages\nTidy the desk"}]}*/
const dayKey = (ms) => fmt.date(ms, { locale: 'en-CA', year: 'numeric', month: '2-digit', day: '2-digit' });
const doneOf = (ctx) => ctx.state.day === dayKey(ctx.now) ? ctx.state.done || [] : [];
function onAction(ctx) { const t = ctx.action.payload, d = doneOf(ctx); return { day: dayKey(ctx.now), done: d.includes(t) ? d.filter(x => x !== t) : d.concat(t) }; }
function render(ctx) {
  const w = ctx.width, h = ctx.height, tall = ctx.family === 'extraLarge', big = tall || ctx.family === 'large', tasks = String(ctx.options.tasks || '').split('\n').map(s => s.trim()).filter(Boolean), done = ctx.sample ? tasks.slice(0, 2) : doneOf(ctx), ink = '#26211C', paper = '#FFFDF6';
  const n = tasks.filter(t => done.includes(t)).length, px = 14, pw = w - 28, top = big ? 12 : -10, bot = h - (big ? 16 : 10), z = 7;
  const teeth = []; for (let x = px + pw; x >= px; x -= z) teeth.push([x, bot + (teeth.length % 2 ? 0 : z)]);
  const topTeeth = []; for (let x = px; x <= px + pw; x += z) topTeeth.push([x, top + (topTeeth.length % 2 ? z : 0)]);
  const bars = random(12), code = []; let bx = px + 16; while (bx < px + pw - 18) { const bw = 1 + Math.floor(bars() * 3); code.push(draw.rect(bx, bot - 34, bw, 24)); bx += bw + 1.6 + bars() * 2.4; }
  const sheet = draw.poly(topTeeth.concat(teeth));
  const backdrop = ui.canvas(w, h, [{ d: sheet, fill: 'black/0.16', y: 4 }, { d: sheet, fill: paper }, big && { d: code.join(''), fill: ink }]);
  const list0 = Math.min(9, tasks.length);
  // المهام غير المنجزة أولاً في الوسط لأن المساحة أقل
  const list = (big ? tasks : tasks.filter(t => !done.includes(t)).concat(tasks.filter(t => done.includes(t)))).slice(0, tall ? 9 : big ? 7 : 4), rh = tall ? Math.min(42, Math.floor(286 / Math.max(1, list0))) : big ? 29 : 24;
  const row = (t) => { const ok = done.includes(t); return ui.tap('toggle', ui.h([ui.sym(ok ? 'checkmark.square.fill' : 'square', 15, { color: ok ? '#C2452D' : ink }), ui.text(t, big ? 16 : 14, { font: 'Tajawal-Bold', color: ink, strikethrough: ok, opacity: ok ? 0.45 : 1 }), ui.gap()], { width: 'fill', spacing: 9, height: rh }), t); };
  const dash = ui.canvas(300, 2, [{ d: 'M0 1H300', stroke: ink, lineWidth: 1.2, dash: [4, 4] }], { height: 2, width: 'fill', mode: 'stretch' });
  const sum = ui.h([ui.text('Total', big ? 17 : 13, { font: 'Tajawal-Bold', color: ink }), ui.gap(), ui.text(n + ' of ' + tasks.length, big ? 22 : 14, { weight: 'heavy', design: 'mono', color: ink })], { width: 'fill' });
  if (!big) return { background: '#E4572E', backdrop, padding: { top: 9, h: 30, bottom: 14 }, content: ui.v([ui.v(list.map(row), { spacing: 1 }), ui.gap(), dash, sum], { height: 'fill', spacing: 2 }) };
  if (tall) {
    const pct = tasks.length ? n / tasks.length : 0, say = !tasks.length ? 'No tasks today' : n === tasks.length ? 'All done. Well done' : n === 0 ? 'Start with the easiest' : 'Left: ' + plural(tasks.length - n, ['task', '2 tasks', 'tasks', 'task']);
    return { background: '#E4572E', backdrop, padding: { top: 30, h: 34, bottom: 62 }, content: ui.v([ui.text('Today\'s tasks', 30, { font: 'Cairo-Black', color: ink, width: 'fill', anchor: 'center' }), ui.text(fmt.date(ctx.now, { weekday: 'long', day: 'numeric', month: 'long' }), 13, { color: ink, opacity: 0.7, width: 'fill', anchor: 'center' }), { ...dash, padding: { v: 8 }, height: 18 }, ui.v(list.map(row), { spacing: 1 }), ui.gap(), dash, { ...sum, height: 40 }, { type: 'progress', value: pct, color: '#C2452D', track: ink + '1F', thickness: 9 }, ui.text(say, 14, { font: 'Tajawal-Bold', color: '#C2452D', width: 'fill', anchor: 'center', padding: { top: 8 } })], { height: 'fill', spacing: 0 }) };
  }
  return { background: '#E4572E', backdrop, padding: { top: 28, h: 32, bottom: 58 }, content: ui.v([ui.text('Today\'s tasks', 24, { font: 'Cairo-Black', color: ink, width: 'fill', anchor: 'center' }), ui.text(fmt.date(ctx.now, { weekday: 'long', day: 'numeric', month: 'long' }), 12, { color: ink, opacity: 0.7, width: 'fill', anchor: 'center' }), { ...dash, padding: { v: 8 }, height: 18 }, ui.v(list.map(row), { spacing: 1 }), ui.gap(), dash, sum], { height: 'fill', spacing: 0 }) };
}
