/*{"id":"pad","name":"Task Notebook","summary":"Your Todoist tasks handwritten on yellow paper, with late ones marked","symbol":"checklist","category":"خدمات","sizes":["small","medium","large","extraLarge"],"hosts":[],"services":["todoist"],"refresh":30,"step":0,"options":[]}*/
const key = (ms) => fmt.date(ms, { locale: 'en-CA', year: 'numeric', month: '2-digit', day: '2-digit' });
function load(ctx) {
  const r = service.run('todoist', ['TODOIST_GET_ALL_TASKS', 'TODOIST_LIST_TASKS', 'TODOIST_GET_TASKS'], {}), today = key(ctx.now);
  const all = service.list(r, 'tasks', 'results', 'items').filter(t => t.content && !t.is_completed && !t.checked).map(t => ({ text: String(t.content).replace(/\[([^\]]+)\]\([^)]*\)/g, '$1').replace(/[*_`]/g, '').slice(0, 80), due: t.due ? String(t.due.datetime || t.due.date || '').slice(0, 10) : null, p: +t.priority || 1 }));
  all.sort((a, b) => (a.due || '9') < (b.due || '9') ? -1 : (a.due || '9') > (b.due || '9') ? 1 : b.p - a.p);
  return { today: all.filter(t => t.due && t.due <= today).length, late: all.filter(t => t.due && t.due < today).length, total: all.length, list: all.slice(0, 12) };
}
function sample(ctx) {
  const d = (n) => key(ctx.now + n * 86400000), list = [['Send Adam the invoice', -1, 4], ['Review the company offer', 0, 4], ['Buy coffee', 0, 1], ['Call the contractor', 0, 2], ['Book train tickets', 1, 3], ['Renew the car papers', 2, 1], ['Gift for Daniel', 4, 1], ['Tidy the desk', null, 1], ['Read chapter three', null, 1]];
  return { today: 4, late: 1, total: 9, list: list.map(([text, n, p]) => ({ text, due: n === null ? null : d(n), p })) };
}
function render(ctx) {
  const d = ctx.data, w = ctx.width, h = ctx.height, ink = '#23314F', red = '#CF3F36', sub = '#77704A', background = '#FBE98F', F = 'NotoNaskhArabic-Bold', T = (v, s, o) => ui.text(v, s, { color: ink, ...o });
  const fam = ctx.family, tall = fam === 'extraLarge', big = tall || fam === 'large', step = big ? 38 : 29, head = tall ? 104 : big ? 78 : 28, mx = w - (big ? 46 : fam === 'small' ? 30 : 38), rules = [];
  for (let y = head + step; y < h; y += step) rules.push(draw.line(0, y, w, y));
  // حلقات السلك من فوق
  const holes = [], wire = []; for (let x = 13; x < w - 4; x += 18) { holes.push(draw.circle(x, 15, 3.6)); wire.push(`M${x - 2} -4C${x - 7} 4 ${x - 6} 14 ${x} 15`); }
  const base = [{ d: draw.rect(0, 0, w, 8), fill: '#E9D06A' }, { d: rules.join(''), stroke: '#A9BBD0', lineWidth: 1, opacity: 0.75 }, { d: draw.line(mx, 22, mx, h) + draw.line(mx + 3.5, 22, mx + 3.5, h), stroke: '#E08A80', lineWidth: 1, opacity: 0.8 }, { d: holes.join(''), fill: '#6B5A20' }, { d: wire.join(''), stroke: '#8D9299', lineWidth: 2.6, cap: 'round' }];
  if (!d) return { background, backdrop: ui.canvas(w, h, base), padding: { top: 26, h: 16, bottom: 10 }, content: service.off(ctx, 'todoist', 'Your tasks', { ink, sub }) };
  const today = key(ctx.now), late = (t) => t.due && t.due < today, n = big ? Math.floor((h - head - 8) / step) : fam === 'medium' ? 4 : 0, list = d.list.slice(0, n);
  if (!d.total) return { background, backdrop: ui.canvas(w, h, [...base, { d: `M${w / 2 - 26} ${h * 0.5}l18 18l36 -40`, stroke: red, lineWidth: 6, cap: 'round' }]), content: ui.v([ui.gap(), T('All done', 18, { id: 'done', font: F })], { width: 'fill', height: 'fill', align: 'center' }) };
  // مربع مرسوم باليد، والمستعجل عليه دائرة حمرا
  const box = (x, y, i, t) => { const r = random(i + 3), q = () => (r() - 0.5) * 2.2, s = 12; return [{ d: draw.poly([[x + q(), y + q()], [x + s + q(), y + q()], [x + s + q(), y + s + q()], [x + q(), y + s + q()]], true), stroke: late(t) ? red : ink, lineWidth: 1.7, cap: 'round' }, t.p >= 4 && { d: `M${x - 5} ${y + 7}C${x - 6} ${y - 8} ${x + 20} ${y - 9} ${x + 19} ${y + 7}C${x + 18} ${y + 21} ${x - 6} ${y + 20} ${x - 3} ${y + 2}`, stroke: red, lineWidth: 1.6, cap: 'round' }]; };
  if (fam === 'small') return { background, backdrop: ui.canvas(w, h, base), padding: { top: 24, leading: 40, trailing: 12, bottom: 12 }, content: ui.v([T(d.today, 58, { id: 'today', font: F, height: 66 }), T(d.today ? 'for today' : 'Nothing for today', 16, { id: 'label', font: F }), ui.gap(), d.late ? T('Late: ' + d.late, 14, { id: 'late', font: F, color: red }) : T('All: ' + d.total, 14, { id: 'all', font: F, color: sub })], { width: 'fill', height: 'fill', spacing: -4 }) };
  const label = (t) => !t.due ? '' : late(t) ? 'Late' : t.due === today ? 'Today' : fmt.weekday(Date.parse(t.due + 'T12:00:00Z')), S = big ? 17 : 15;
  const rows = list.map((t, i) => ui.h([T(t.text, S, { id: 'task' + i, font: F, width: 'fill', color: late(t) ? red : ink }), T(label(t), 12, { id: 'due' + i, font: 'Tajawal-Bold', color: late(t) ? red : sub })], { width: 'fill', height: step, spacing: 8 }));
  const marks = list.flatMap((t, i) => box(mx + (big ? 16 : 12), head + step * i + step / 2 - 6, i, t)).filter(Boolean);
  return { background, padding: { top: head, leading: w - mx + 10, trailing: 16, bottom: 0 }, backdrop: ui.canvas(w, h, [...base, ...marks]),
    content: ui.v([...rows, ui.gap()], { width: 'fill', height: 'fill' }), ...(big ? { content: ui.z([ui.v([...rows, ui.gap()], { width: 'fill', height: 'fill' }), ui.v([ui.h([T(d.today ? 'Today: ' + plural(d.today, ['task', '2 tasks', 'tasks', 'task']) : 'Nothing today', tall ? 28 : 22, { id: 'title', font: F }), ui.gap(), d.late ? T('Late: ' + d.late, 14, { id: 'late', font: F, color: red }) : null], { width: 'fill', y: tall ? -52 : -42 }), ui.gap()], { width: 'fill', height: 'fill' })], { width: 'fill', height: 'fill' }) } : {}) };
}

const __draw = render;
render = (ctx) => { const t = __draw(ctx); if (t && t.backdrop && (true || [].includes(ctx.family))) t.backdrop.mirror = true; return t; };
