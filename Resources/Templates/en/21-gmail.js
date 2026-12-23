/*{"id":"gmail","name":"Mail Envelope","summary":"Read and unread mail. The envelope opens when something new arrives","symbol":"envelope.fill","category":"خدمات","sizes":["small","medium","large","extraLarge","circular"],"hosts":[],"services":["gmail"],"refresh":15,"step":0,"options":[]}*/
const who = (s) => { const t = String(s || ''), m = t.match(/^\s*"?([^"<]*?)"?\s*<([^>]+)>/); return ((m && m[1]) || (m ? m[2] : t)).split('@')[0].trim().slice(0, 40) || 'No name'; };
const time = (v) => { const n = /^\d+$/.test(String(v)) ? +v : Date.parse(v); return n > 0 ? n : null; };
function load(ctx) {
  const box = service.run('gmail', ['GMAIL_FETCH_EMAILS'], { query: 'in:inbox', max_results: 12, user_id: 'me', include_payload: false });
  const list = service.list(box, 'messages').map(m => ({
    from: who(service.pick(m, 'sender', 'from')), subject: String(service.pick(m, 'subject') || 'No subject').slice(0, 90),
    at: time(service.pick(m, 'messageTimestamp', 'internalDate', 'date')), unread: (service.pick(m, 'labelIds') || []).includes('UNREAD') }));
  const fresh = service.maybe('gmail', ['GMAIL_FETCH_EMAILS'], { query: 'in:inbox is:unread', max_results: 50, user_id: 'me', include_payload: false, ids_only: true });
  const n = fresh ? service.list(fresh, 'messages').length : 0;
  return { unread: Math.max(n, list.filter(m => m.unread).length), more: n >= 50, list };
}
function sample(ctx) {
  const t = ctx.now, m = 60000;
  return { unread: 7, list: [['Nora Adams', 'The final proposal is ready for review', 6, 1], ['GitHub', 'Your pull request was approved', 32, 1], ['Sam', 'Let\'s meet Thursday instead of Wednesday', 74, 1], ['City Bookshop', 'Your order is on its way', 180, 0], ['Figma', 'New comments on Home', 260, 1], ['First Bank', 'Monthly statement', 420, 0], ['Lena', 'Photos from the trip', 1500, 0], ['Notion', 'Weekly digest', 1900, 1], ['Chris Miller', 'Re: Budget', 2700, 0], ['Apple', 'Your receipt from the App Store', 3200, 0]].map(x => ({ from: x[0], subject: x[1], at: t - x[2] * m, unread: !!x[3] })) };
}
const RED = '#D2473A', BLUE = '#2C58A3', INK = '#1E2B44', PAPER = '#FBF5E8';
/** إطار البريد الجوي: خطوط مايلة حمرا وزرقا على الحافة */
function airmail(w, h, t) {
  const red = [], blue = [], s = 13, k = t * 0.8;
  for (let i = -1; i * s < w; i++) { const x = i * s, p = (y) => draw.poly([[x + k, y], [x + k + s * 0.55, y], [x + s * 0.55, y + t], [x, y + t]]); (i % 2 ? red : blue).push(p(0), p(h - t)); }
  for (let i = 0; i * s < h - t; i++) { const y = t + i * s, p = (x) => draw.poly([[x, y + k], [x + t, y], [x + t, y + s * 0.55], [x, y + k + s * 0.55]]); (i % 2 ? red : blue).push(p(0), p(w - t)); }
  return [{ d: red.join(''), fill: RED }, { d: blue.join(''), fill: BLUE }];
}
/** ظرف عرضه s. مفتوح وتطلع منه رسالة، أو مقفول بختم شمع */
function envelope(x, y, s, open) {
  const H = s * 0.64, m = x + s / 2, out = [];
  if (open) out.push({ d: draw.poly([[x, y], [m, y - H * 0.62], [x + s, y]]), fill: '#C9B78F' }, { d: draw.rect(x + s * 0.09, y - H * 0.5, s * 0.82, H * 1.1, 4), fill: 'white' });
  if (!open) out.push({ d: draw.rect(x, y, s, H, 5), fill: '#EADBB8' });
  out.push({ d: `M${x} ${y}L${m} ${y + H * 0.56}L${x + s} ${y}V${y + H - 5}Q${x + s} ${y + H} ${x + s - 5} ${y + H}H${x + 5}Q${x} ${y + H} ${x} ${y + H - 5}Z`, fill: '#EADBB8' });
  out.push({ d: draw.poly([[x + 2, y + H - 1], [m, y + H * 0.44], [x + s - 2, y + H - 1]]), fill: '#F4E9CD' });
  if (!open) out.push({ d: `M${x} ${y + 3}Q${x} ${y} ${x + 4} ${y}H${x + s - 4}Q${x + s} ${y} ${x + s} ${y + 3}L${m} ${y + H * 0.6}Z`, fill: '#DCC99D' }, { d: draw.circle(m, y + H * 0.56, s * 0.085), fill: RED }, { d: draw.circle(m, y + H * 0.56, s * 0.05), stroke: 'white/0.55', lineWidth: 1.4 });
  return out;
}
function render(ctx) {
  const d = ctx.data, w = ctx.width, h = ctx.height;
  if (ctx.family === 'circular') return { content: ui.v([ui.sym(d && !d.unread ? 'envelope' : 'envelope.badge.fill', 19), ui.text(d ? d.unread : '?', 24, { id: 'count', weight: 'bold', design: 'rounded' })], { align: 'center' }) };
  const background = PAPER, T = (v, s, o) => ui.text(v, s, { color: INK, ...o });
  if (!d) return { background, backdrop: ui.canvas(w, h, airmail(w, h, 7)), content: service.off(ctx, 'gmail', 'Your mail', { ink: INK, sub: '#5E6A80' }) };
  const n = d.unread, num = d.more ? '+50' : String(n), when = (at) => !at ? '' : fmt.dayDiff(at, ctx.now) === 0 ? fmt.time(at) : fmt.dayDiff(at, ctx.now) === -1 ? 'Yesterday' : fmt.date(at, { day: 'numeric', month: 'short' });
  const status = n ? (n === 1 ? 'new message' : n === 2 ? '2 new messages' : 'unread') : 'All read';
  const row = (m, i, big) => ui.h([{ type: 'shape', kind: 'circle', fill: m.unread ? RED : 'clear', width: 8, height: 8 },
    ui.v([ui.h([T(m.from, big ? 15 : 14, { id: 'from' + i, weight: m.unread ? 'bold' : 'regular', opacity: m.unread ? 1 : 0.62 }), ui.gap(), T(when(m.at), 11, { id: 'time' + i, color: '#6C7488' })], { width: 'fill', spacing: 6 }), T(m.subject, big ? 13 : 12, { id: 'subject' + i, opacity: m.unread ? 0.85 : 0.55 })], { width: 'fill' })], { spacing: 9, width: 'fill' });
  if (ctx.family === 'small') {
    const s = w * 0.56, x = (w - s) / 2, y = h * 0.4;
    return { background, padding: 0, backdrop: ui.canvas(w, h, [...airmail(w, h, 7), ...envelope(x, y, s, n > 0), n > 0 && { text: num, x: w / 2, y: y - s * 0.055, size: s * 0.36, weight: 'heavy', color: RED }]),
      content: ui.v([ui.gap(), T(status, 13, { id: 'status', font: 'Tajawal-Bold' })], { width: 'fill', height: 'fill', align: 'center', padding: { bottom: 15 } }) };
  }
  if (ctx.family === 'medium') {
    const s = h * 0.62, y = h * 0.42;
    return { background, padding: { v: 17, trailing: s + 38, leading: 20 }, backdrop: ui.canvas(w, h, [...airmail(w, h, 7), ...envelope(22, y, s, n > 0), n > 0 && { text: num, x: 22 + s / 2, y: y - s * 0.055, size: s * 0.36, weight: 'heavy', color: RED }, { text: status, x: 22 + s / 2, y: y + s * 0.64 + 14, size: 12, font: 'Tajawal-Bold', color: INK }]),
      content: ui.v(d.list.length ? d.list.slice(0, 3).map((m, i) => [i ? ui.gap() : null, row(m, i)]).flat() : [ui.gap(), T('Inbox empty', 17, { id: 'empty', font: 'Tajawal-Bold' }), ui.gap()], { width: 'fill', height: 'fill' }) };
  }
  const tall = ctx.family === 'extraLarge', s = tall ? 132 : 104, y = tall ? 78 : 58, top = y + s * 0.64 + 14;
  const head = ui.h([ui.v([T(num, tall ? 72 : 54, { id: 'count', weight: 'heavy', color: n ? RED : INK, design: 'rounded' }), T(status, tall ? 18 : 15, { id: 'status', font: 'Tajawal-Bold' })], { spacing: -4 }), ui.gap()], { height: top - 24, width: 'fill' });
  let body;
  if (tall) {
    const a = d.list.filter(m => m.unread).slice(0, 4), b = d.list.filter(m => !m.unread).slice(0, 7 - a.length);
    const part = (t, list, k) => list.length ? [T(t, 13, { id: k, font: 'Tajawal-Bold', color: BLUE, padding: { top: 6 } }), ...list.map((m, i) => row(m, k + i, true))] : [];
    body = [...part('New', a, 'new'), a.length && b.length ? { type: 'divider', color: '#D9CBA9' } : null, ...part('Read', b, 'old')];
  } else body = d.list.slice(0, 5).map((m, i) => row(m, i));
  const spaced = body.filter(Boolean).flatMap((x, i) => i ? [ui.gap(), x] : [x]);
  return { background, padding: { top: 24, h: 22, bottom: 22 }, backdrop: ui.canvas(w, h, [...airmail(w, h, 8), ...envelope(26, y, s, n > 0)]),
    content: ui.v([head, ...(spaced.length ? spaced : [ui.gap(), T('Inbox empty', 18, { id: 'empty', font: 'Tajawal-Bold' }), ui.gap()])], { width: 'fill', height: 'fill' }) };
}

const __draw = render;
render = (ctx) => { const t = __draw(ctx); if (t && t.backdrop && (false || ["medium","large","extraLarge"].includes(ctx.family))) t.backdrop.mirror = true; return t; };
