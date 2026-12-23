/*{"id":"zipper","name":"Project Zipper","summary":"The zipper closes as the deadline gets closer","symbol":"calendar.badge.clock","category":"إنتاجية","sizes":["small","medium","large","extraLarge"],"hosts":[],"refresh":180,"step":60,"options":[{"key":"name","label":"Project","type":"text","default":"App launch"},{"key":"from","label":"Start","type":"date","default":"2026-12-01T09:00:00+03:00"},{"key":"to","label":"Deadline","type":"date","default":"2027-01-20T18:00:00+03:00"},{"key":"steps","label":"Stages, one per line","type":"list","default":"Idea\nDesign\nCode\nTesting\nLaunch"}]}*/
function onAction(ctx) { return { done: Math.max(0, +ctx.action.payload) }; }
function render(ctx) {
  const o = ctx.options, a = Date.parse(o.from) || ctx.now, b = Math.max(a + 3600000, Date.parse(o.to) || ctx.now), p = Math.min(1, Math.max(0, (ctx.now - a) / (b - a))), left = fmt.dayDiff(b, ctx.now), steps = String(o.steps || '').split('\n').map(x => x.trim()).filter(Boolean), done = ctx.sample ? 2 : Math.min(steps.length, ctx.state.done || 0), ink = '#FFF6E8', sub = '#C9D3EE', f = ctx.family, small = f === 'small';
  // قماش جينز، وسحاب أفقي: المسكر يمين (اللي راح)، والمفتوح يسار
  const art = (box, w, h) => {
    const y = f === 'medium' ? h * 0.79 : box.y + box.h * 0.5, X = w * (1 - Math.max(0.04, Math.min(0.94, p))), open = small ? 18 : f === 'medium' ? 17 : 26, out = [], gapY = (x) => x >= X ? 0 : open * Math.sin(Math.min(1, (X - x) / (X * 0.9 + 1)) * Math.PI / 2), up = [], dn = [];
    for (let x = 0; x <= X; x += 6) { up.push([x, y - gapY(x)]); dn.push([x, y + gapY(x)]); }
    out.push({ d: draw.poly([...up, [X, y], ...dn.reverse()]), fill: '#F4A93B' });
    const T = [], g = 6; for (let x = 3, i = 0; x < w; x += g, i++) { const k = gapY(x), one = (yy, dir) => draw.rect(x - 2, yy - (dir > 0 ? 7 : 1.5), 4, 8.5, 1); if (x > X + 6) T.push(draw.rect(x - 2, i % 2 ? y - 7 : y - 2, 4, 9, 1)); else T.push(one(y - k, 1), draw.rect(x - 2, y + k - 1.5, 4, 8.5, 1)); }
    out.push({ d: draw.line(0, y - 10 - open, w, y - 10 - open) + draw.line(0, y + 10 + open, w, y + 10 + open), stroke: '#E9A23B', lineWidth: 1.6, dash: [7, 5] }, { d: T.join(''), fill: '#E7E2D2' }, { d: draw.rect(X - 11, y - 11, 25, 22, 6), fill: '#D9D3C0' }, { d: draw.rect(X - 6, y - 5, 12, 10, 3), fill: '#8E8973' }, { d: draw.rect(X - 38, y - 6, 30, 12, 6), fill: '#EFEAD9' }, { d: draw.circle(X - 32, y, 2.6), fill: '#8E8973' });
    return out;
  };
  const back = (w, h) => [{ d: Array.from({ length: Math.ceil((w + h) / 4) }, (_, i) => draw.line(i * 4, 0, i * 4 - h, h)).join(''), stroke: 'white/0.05', lineWidth: 1 }], word = left < 0 ? 'Deadline passed' : left === 0 ? 'Due today' : plural(left, ['days', '2 days', 'days', 'days']);
  const out = layout.scene(ctx, { bg: '#2E4A86', ink, sub, accent: '#F4A93B', place: 'top', back, art, hero: left > 0 ? left : left === 0 ? 'Today' : 'Overdue', label: left > 0 ? (left > 10 || left === 1 ? 'days' : left === 2 ? '2 days' : 'days') + ' to ' + o.name : o.name, note: small ? null : 'Used ' + Math.round(p * 100) + '% of the time', largeRows: 1, stats: f === 'medium' || f === 'extraLarge' ? [] : [{ v: fmt.date(b, { day: 'numeric', month: 'short' }), t: 'Deadline' }, { v: done + '/' + steps.length, t: 'Stages' }], rowsTitle: 'Stages. Tap the ones you finished', rows: steps.map((t, i) => ({ t, done: i < done, node: ui.tap('step', layout.check(i < done, i < done ? '#F4A93B' : '#8FA4D6'), i < done ? i : i + 1) })) });
  if (f === 'medium') out.padding = { v: 12, h: 18 };
  return out;
}
