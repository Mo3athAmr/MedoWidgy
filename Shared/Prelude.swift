import Foundation

/// مكتبة JavaScript صغيرة تنحمّل قبل سكربت كل ويدجت.
enum Prelude {
    static let source = #"""
globalThis.console = {
  log: (...a) => __log(a.map(x => typeof x === 'string' ? x : JSON.stringify(x)).join(' ')),
};
console.warn = console.error = console.info = console.log;

globalThis.http = (() => {
  const send = (method, url, opts) => {
    opts = opts || {};
    const body = opts.body === undefined ? null
      : (typeof opts.body === 'string' ? opts.body : JSON.stringify(opts.body));
    const res = JSON.parse(__http(String(url), JSON.stringify({ method, headers: opts.headers || {}, body })));
    let json = null;
    try { json = JSON.parse(res.body); } catch (e) {}
    if (res.error) throw new Error('http: ' + res.error);
    return { ok: res.status >= 200 && res.status < 300, status: res.status, text: res.body, type: res.type, json };
  };
  return {
    get: (url, opts) => send('GET', url, opts),
    post: (url, opts) => send('POST', url, opts),
    getJSON: (url, opts) => {
      const r = send('GET', url, opts);
      if (!r.ok) throw new Error('HTTP ' + r.status + ' from ' + String(url).split('?')[0]);
      if (r.json === null) throw new Error('Response is not JSON: ' + r.text.slice(0, 120));
      return r.json;
    },
    /** أي رابط بيانات: RSS أو CSV أو تقويم ICS أو XML. النوع ينعرف من الرد. */
    getData: (url, opts) => {
      const r = send('GET', url, opts);
      if (!r.ok) throw new Error('HTTP ' + r.status + ' from ' + String(url).split('?')[0]);
      const out = JSON.parse(__read(r.text, r.type || '', (opts && opts.format) || ''));
      if (out.error) throw new Error(out.error);
      return out.data;
    },
  };
})();

/**
 * تطبيقات المستخدم المربوطة، قراءة فقط وداخل load.
 * service.run('gmail', ['GMAIL_FETCH_EMAILS'], { query: 'is:unread' }) ترجع بيانات الأداة أو ترمي خطأ.
 */
globalThis.service = (() => {
  const plain = (s) => String(s).toLowerCase().replace(/[^a-z0-9]/g, '');
  const run = (app, tools, args) => {
    const res = JSON.parse(__service(String(app), JSON.stringify([].concat(tools)), JSON.stringify(args || {})));
    if (res.error) throw new Error(app + ': ' + res.error);
    return res.data;
  };
  /** يمشي على الرد بالعرض ويرجع أول قيمة يقبلها الشرط */
  const walk = (root, test) => {
    const queue = [[root, '']];
    for (let i = 0; i < queue.length && i < 4000; i++) {
      const [x, key] = queue[i];
      if (test(x, key)) return x;
      if (x && typeof x === 'object') for (const k of Object.keys(x)) queue.push([x[k], Array.isArray(x) ? key : k]);
    }
    return undefined;
  };
  return {
    run,
    /** مثل run لكن يرجع null إذا فشل، للأشياء الثانوية */
    maybe: (app, tools, args) => { try { return run(app, tools, args); } catch (e) { console.log(String(e.message)); return null; } },
    /** أول قائمة بهذا الاسم وين ما كانت، وإلا أول قائمة عناصرها كائنات */
    list: (data, ...names) => {
      const want = names.map(plain);
      return (Array.isArray(data) ? data : null) || walk(data, (x, k) => Array.isArray(x) && want.includes(plain(k))) || walk(data, (x) => Array.isArray(x) && x.length && typeof x[0] === 'object') || [];
    },
    /** أول قيمة بأحد هذي الأسماء، بترتيب الأسماء. الشرطات وحالة الحروف ما تفرق */
    pick: (data, ...names) => {
      for (const n of names) { const v = walk(data, (x, k) => plain(k) === plain(n) && x !== null && x !== undefined && x !== ''); if (v !== undefined) return v; }
      return undefined;
    },
    /** شكل موحد إذا التطبيق مو مربوط أو تعذر الاتصال */
    off: (ctx, app, title, color) => {
      const c = color || {}, tiny = ctx.family === 'small' || ctx.family === 'live', linked = ctx.error && !/not connected|not in the widget/.test(ctx.error);
      return ui.v([ui.gap(), { type: 'image', id: 'logo', url: 'logo:' + app, mode: 'fit', width: tiny ? 38 : 48, height: tiny ? 38 : 48, fallback: 'link' }, ui.text(title, tiny ? 15 : 18, { id: 'title', weight: 'bold', color: c.ink, padding: { top: 10 } }),
        ui.text(__ltr() ? (linked ? 'No connection, will retry' : 'Connect it in MedoWidgy settings') : linked ? 'تعذر الاتصال، بيحاول مرة ثانية' : 'اربطه من إعدادات MedoWidgy', 12, { id: 'hint', color: c.sub || c.ink, lines: 2, align: 'center', padding: { top: 2 } }), ui.gap()], { width: 'fill', height: 'fill', align: 'center' });
    },
  };
})();

/** لغة الويدجت نفسه. الإنجليزي من اليسار */
globalThis.__ltr = () => !String(globalThis.__locale || 'ar').startsWith('ar');

globalThis.fmt = {
  _loc: (l) => {
    const base = l || globalThis.__locale || 'ar';
    return base.startsWith('ar') ? base + '-u-ca-gregory-nu-latn' : base;
  },
  number: (n, o) => new Intl.NumberFormat(fmt._loc(o && o.locale), { maximumFractionDigits: 2, ...(o || {}) }).format(n),
  compact: (n, o) => new Intl.NumberFormat(fmt._loc(o && o.locale), { notation: 'compact', maximumFractionDigits: 1, ...(o || {}) }).format(n),
  percent: (n, o) => new Intl.NumberFormat(fmt._loc(o && o.locale), { style: 'percent', maximumFractionDigits: 1, ...(o || {}) }).format(n),
  date: (d, o) => new Intl.DateTimeFormat(fmt._loc(o && o.locale),
    { timeZone: globalThis.__tz, ...(o ? (({ locale, ...rest }) => rest)(o) : { day: 'numeric', month: 'short' }) }).format(new Date(d)),
  time: (d, o) => fmt.date(d, { hour: 'numeric', minute: '2-digit', ...(o || {}) }),
  weekday: (d, o) => fmt.date(d, { weekday: 'long', ...(o || {}) }),
  /** فرق الأيام حسب التقويم في منطقة المستخدم: 0 اليوم، 1 بكرة */
  dayDiff: (d, now) => {
    const key = (x) => {
      const p = new Intl.DateTimeFormat('en-CA', { timeZone: globalThis.__tz, year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date(x));
      return Date.parse(p + 'T00:00:00Z');
    };
    return Math.round((key(d) - key(now)) / 86400000);
  },
};

// اختصارات لبناء الشجرة
globalThis.ui = {
  text: (value, size, o) => ({ type: 'text', value: String(value), size, ...(o || {}) }),
  sym: (name, size, o) => ({ type: 'symbol', name, size, ...(o || {}) }),
  v: (children, o) => ({ type: 'vstack', spacing: 0, children: children.filter(Boolean), ...(o || {}) }),
  h: (children, o) => ({ type: 'hstack', spacing: 0, children: children.filter(Boolean), ...(o || {}) }),
  z: (children, o) => ({ type: 'zstack', children: children.filter(Boolean), ...(o || {}) }),
  gap: (min) => ({ type: 'spacer', min: min || 0 }),
  live: (ms, style, size, o) => ({ type: 'date', value: ms, style, size, ...(o || {}) }),
  tap: (action, child, payload) => ({ type: 'button', action, payload: payload === undefined ? null : payload, child }),
  canvas: (w, h, items, o) => ({ type: 'canvas', w, h, items: items.flat(3).filter(Boolean), ...(o || {}) }),
};

// مولدات مسارات SVG. الزوايا بالدرجات، صفر فوق، ومع عقارب الساعة.
globalThis.draw = (() => {
  const f = (n) => Math.round(n * 100) / 100;
  const at = (cx, cy, r, deg) => [cx + r * Math.sin(deg * Math.PI / 180), cy - r * Math.cos(deg * Math.PI / 180)];
  const poly = (pts, close) => pts.map((p, i) => (i ? 'L' : 'M') + f(p[0]) + ' ' + f(p[1])).join('') + (close === false ? '' : 'Z');
  const ellipse = (x, y, rx, ry) => `M${f(x - rx)} ${f(y)}A${f(rx)} ${f(ry)} 0 1 1 ${f(x + rx)} ${f(y)}A${f(rx)} ${f(ry)} 0 1 1 ${f(x - rx)} ${f(y)}Z`;
  const smooth = (pts, bottom) => {
    let d = `M${f(pts[0][0])} ${f(pts[0][1])}`;
    for (let i = 0; i < pts.length - 1; i++) {
      const p0 = pts[i - 1] || pts[i], p1 = pts[i], p2 = pts[i + 1], p3 = pts[i + 2] || p2;
      d += `C${f(p1[0] + (p2[0] - p0[0]) / 6)} ${f(p1[1] + (p2[1] - p0[1]) / 6)} ${f(p2[0] - (p3[0] - p1[0]) / 6)} ${f(p2[1] - (p3[1] - p1[1]) / 6)} ${f(p2[0])} ${f(p2[1])}`;
    }
    if (bottom !== undefined) d += `L${f(pts[pts.length - 1][0])} ${f(bottom)}L${f(pts[0][0])} ${f(bottom)}Z`;
    return d;
  };
  return {
    at, poly, ellipse, smooth,
    circle: (x, y, r) => ellipse(x, y, r, r),
    line: (x1, y1, x2, y2) => `M${f(x1)} ${f(y1)}L${f(x2)} ${f(y2)}`,
    rect: (x, y, w, h, r) => {
      r = Math.min(r || 0, w / 2, h / 2);
      if (!r) return `M${f(x)} ${f(y)}h${f(w)}v${f(h)}h${f(-w)}Z`;
      return `M${f(x + r)} ${f(y)}h${f(w - 2 * r)}a${r} ${r} 0 0 1 ${r} ${r}v${f(h - 2 * r)}a${r} ${r} 0 0 1 ${-r} ${r}h${f(2 * r - w)}a${r} ${r} 0 0 1 ${-r} ${-r}v${f(2 * r - h)}a${r} ${r} 0 0 1 ${r} ${-r}Z`;
    },
    arc: (cx, cy, r, from, to) => {
      const a = at(cx, cy, r, from), b = at(cx, cy, r, Math.min(to, from + 359.9));
      return `M${f(a[0])} ${f(a[1])}A${f(r)} ${f(r)} 0 ${to - from > 180 ? 1 : 0} 1 ${f(b[0])} ${f(b[1])}`;
    },
    wedge: (cx, cy, r, from, to) => {
      const a = at(cx, cy, r, from), b = at(cx, cy, r, Math.min(to, from + 359.9));
      return `M${f(cx)} ${f(cy)}L${f(a[0])} ${f(a[1])}A${f(r)} ${f(r)} 0 ${to - from > 180 ? 1 : 0} 1 ${f(b[0])} ${f(b[1])}Z`;
    },
    star: (cx, cy, outer, inner, n, turn) => poly(Array.from({ length: n * 2 }, (_, i) => at(cx, cy, i % 2 ? inner : outer, (turn || 0) + i * 180 / n))),
    wave: (w, y, amp, length, phase, bottom) => smooth(Array.from({ length: Math.ceil(w / 10) + 1 }, (_, i) => [Math.min(i * 10, w), y + amp * Math.sin((i * 10 / length + (phase || 0)) * 2 * Math.PI)]), bottom),
  };
})();

/** أرقام عشوائية ثابتة: نفس البذرة تعطي نفس الرسمة كل مرة */
globalThis.random = (seed) => {
  let s = (Math.abs(Math.floor(seed)) % 2147483646) + 1;
  return () => (s = s * 16807 % 2147483647) / 2147483647;
};
/** جمع عربي: plural(3, ['يوم','يومين','أيام','يوم']) = '3 أيام' */
globalThis.plural = (n, w) => __ltr() ? n + ' ' + (n === 1 ? w[0] : w[2]) : n === 1 ? w[0] : n === 2 ? w[1] : n >= 3 && n <= 10 ? n + ' ' + w[2] : n + ' ' + w[3];

/** بيانات الآيفون نفسه، بإذن المستخدم وداخل load فقط */
globalThis.device = (() => {
  const read = (name) => (args) => {
    const res = JSON.parse(__device(name, JSON.stringify(args || {})));
    if (res.error) throw new Error(name + ': ' + res.error);
    return res.data;
  };
  const all = Object.fromEntries(['health', 'calendar', 'reminders', 'location', 'battery'].map((n) => [n, read(n)]));
  const icons = { health: 'heart.fill', calendar: 'calendar', reminders: 'checklist', location: 'location.fill', battery: 'battery.75percent' };
  return {
    ...all,
    maybe: (name, args) => { try { return all[name](args); } catch (e) { console.log(String(e.message)); return null; } },
    off: (ctx, name, title, color) => {
      const c = color || {}, tiny = ctx.family === 'small' || ctx.family === 'live', known = ctx.error && !/not allowed|not in the widget/.test(ctx.error);
      return ui.v([ui.gap(), ui.sym(icons[name], tiny ? 28 : 38, { id: 'icon', color: c.ink }), ui.text(title, tiny ? 15 : 18, { id: 'title', weight: 'bold', color: c.ink, padding: { top: 10 } }),
        ui.text(__ltr() ? (known ? 'No reading yet, will retry' : 'Turn on iPhone data in MedoWidgy settings') : known ? 'ما وصلت قراءة، بيحاول مرة ثانية' : 'فعّل بيانات الآيفون من إعدادات MedoWidgy', 12, { id: 'hint', color: c.sub || c.ink, lines: 2, align: 'center', padding: { top: 2 } }), ui.gap()], { width: 'fill', height: 'fill', align: 'center' });
    },
  };
})();

/** تركيب واحد يطلع كل مقاسات الشاشة الرئيسية. الرسمة لك، والمحاذاة والمسافات منه. */
globalThis.layout = (() => {
  const scene = (ctx, o) => {
    const w = ctx.width, h = ctx.height, f = ctx.family, small = f === 'small', medium = f === 'medium', tall = f === 'extraLarge', big = f === 'large' || tall;
    const ink = o.ink || 'primary', sub = o.sub || ink, F = o.font || 'Tajawal-Bold', T = (v, s, x) => ui.text(v, s, { color: ink, ...(x || {}) }), top = o.place !== 'bottom', side = o.place === 'side', mid = o.place === 'center';
    const base = (o.heroSize || 1) * (small ? 40 : medium ? 44 : tall ? 72 : 58), center = mid ? { align: 'center' } : {}, textAlign = mid ? { align: 'center' } : {};
    const hero = o.hero === undefined || o.hero === null ? null : typeof o.hero === 'object' ? o.hero : T(o.hero, base, { id: 'hero', weight: 'heavy', design: o.design, font: o.heroFont, fontWidth: o.fontWidth, minScale: 0.6, lines: o.heroLines || 1, ...textAlign });
    const label = o.label ? T(o.label, small ? 13 : big ? 17 : 15, { id: 'label', font: F, lines: 1, ...textAlign }) : null, note = o.note ? T(o.note, big ? 14 : 12, { id: 'note', color: sub, lines: medium || big ? 2 : 1, ...textAlign }) : null;
    const stats = (o.stats || []).filter((s) => s && s.v !== null && s.v !== undefined);
    const lower = o.lowInk && (big || o.lowMedium), low = lower ? o.lowInk : ink, lowSub = lower ? o.lowSub || o.lowInk : sub;
    const stat = (s, i) => ui.v([T(s.v, tall ? 22 : big ? 19 : 16, { id: 'stat' + i, weight: 'bold', design: o.design, color: low }), T(s.t, big ? 12 : 11, { id: 'stat' + i + '-t', color: lowSub })], { width: 'fill', ...center });
    const statRow = (n) => stats.length ? ui.h(stats.slice(0, n).map(stat), { width: 'fill', spacing: 8 }) : null;
    const words = (extra) => ui.v([hero, label, ...(extra || [])], { spacing: o.tight === undefined ? 0 : o.tight, ...(mid ? { align: 'center', width: 'fill' } : {}) });
    const row = (r, i) => ui.h([r.dot ? { type: 'shape', kind: 'circle', fill: r.dot, width: 9, height: 9 } : null, r.icon ? ui.sym(r.icon, 15, { color: o.accent || ink, width: 22, anchor: 'center' }) : null,
      ui.v([T(r.t, 15, { id: 'row' + i, font: F, color: low, strikethrough: !!r.done }), r.s ? T(r.s, 12, { id: 'row' + i + '-s', color: lowSub }) : null], { width: 'fill' }), r.node || (r.v !== undefined && r.v !== null ? T(r.v, 14, { id: 'row' + i + '-v', weight: 'bold', color: r.color || low }) : null)], { width: 'fill', spacing: 9 });
    const box = small ? (side || mid ? { x: 0, y: 0, w, h } : top ? { x: 0, y: h * 0.46, w, h: h * 0.54 } : { x: 0, y: 0, w, h: h * 0.56 })
      : medium ? (mid ? { x: 0, y: 0, w, h } : { x: __ltr() ? w * 0.5 : 0, y: 0, w: w * 0.5, h })
      : { x: 0, y: top ? h * (tall ? 0.255 : 0.35) : 0, w, h: h * (tall ? (top ? 0.33 : 0.36) : top ? 0.4 : 0.5) };
    if (big && mid) Object.assign(box, { y: 0, h: h * (tall ? 0.46 : 0.58) });
    const backdrop = ui.canvas(w, h, [...(o.back ? o.back(w, h) : []), ...(o.art ? o.art(box, w, h) : [])]);
    const page = (content, padding) => ({ background: o.bg, backdrop, padding, content });
    if (small) {
      const act = o.action && o.smallAction !== false ? o.action : null;
      if (top && !mid) return page(ui.v([ui.h([words(), ui.gap(), act], { width: 'fill', align: 'top' }), ui.gap()], { width: 'fill', height: 'fill' }), { top: 12, h: 14, bottom: 10 });
      return page(ui.v([ui.gap(), mid ? words([act]) : ui.h([words(), ui.gap(), act], { width: 'fill', align: 'bottom' }), mid ? ui.gap() : null], { width: 'fill', height: 'fill', ...center }), { top: 10, h: 14, bottom: 12 });
    }
    if (medium) {
      if (mid) return page(ui.v([ui.gap(), words([note]), ui.gap(), o.action || null], { width: 'fill', height: 'fill', align: 'center' }), { v: 14, h: 18 });
      return page(ui.v([ui.h([words([note]), ui.gap(), o.action || null], { width: 'fill', align: 'top' }), ui.gap(), stats.length ? statRow(3) : null], { width: 'fill', height: 'fill' }), { v: 14, leading: 18, trailing: w * 0.5 + 4 });
    }
    const rows = (o.rows || []).slice(0, tall ? (o.maxRows || 5) : o.largeRows || (stats.length && (!top || mid) ? 1 : 2)).map(row), list = rows.length ? [o.rowsTitle && tall ? T(o.rowsTitle, 13, { id: 'rows-title', color: o.accent || lowSub, font: F }) : null, ...rows].filter(Boolean) : [];
    const head = ui.h([words([note]), ui.gap(), o.action || null], { width: 'fill', align: mid ? 'center' : 'top' }), below = [statRow(tall ? 4 : 3), ...list].filter(Boolean).flatMap((x, i) => i ? [ui.gap(6), x] : [x]);
    if (top && !mid) return page(ui.v([head, ui.gap(), ui.v(below, { width: 'fill', height: h * (tall ? 0.38 : 0.2) })], { width: 'fill', height: 'fill' }), { top: 16, h: 20, bottom: 16 });
    return page(ui.v([ui.v([], { height: box.h - 6 }), mid ? words([note, o.action]) : head, ui.gap(), ...below], { width: 'fill', height: 'fill', ...center }), { top: 0, h: 20, bottom: 16 });
  };
  /** مربع التشطيب المستخدم في القوائم */
  const check = (on, color, size) => ui.sym(on ? 'checkmark.circle.fill' : 'circle', size || 22, { color, width: 40, height: 31, anchor: 'center' });
  const round = (action, icon, bg, fg, size, payload) => ui.tap(action, ui.sym(icon, (size || 38) * 0.42, { weight: 'bold', color: fg, width: size || 38, height: size || 38, anchor: 'center', background: bg, radius: (size || 38) / 2 }), payload);
  /** مفتاح اليوم بتوقيت المستخدم، للحفظ في state */
  const day = (ms) => fmt.date(ms, { locale: 'en-CA', year: 'numeric', month: '2-digit', day: '2-digit' });
  return { scene, check, round, day };
})();

/** هياكل جاهزة للنشاط الحي، محاذاتها مضبوطة. التصميم (الخلفية والألوان والخط) يبقى من الويدجت نفسه. استخدمها مع padding: 0 */
globalThis.liveKit = (() => {
  const mid = { align: 'center', anchor: 'center' };
  const T = (v, n, o) => ui.text(v, n, { align: 'center', weight: 'bold', monospacedDigit: true, ...o });
  const pic = (x, n) => x.node || (x.image ? { type: 'image', url: x.image, mode: 'fit', width: n, height: n, fallback: x.icon || 'photo' } : ui.sym(x.icon || 'circle.fill', n * 0.62, { color: x.color, width: n, height: n, anchor: 'center' }));
  const value = (x, n, o) => x == null ? null : x.a !== undefined && x.b !== undefined ? ui.h([T(x.a, n, { ...o, weight: 'heavy' }), T('-', Math.max(11, n * 0.75), { ...o, opacity: 0.55 }), T(x.b, n, { ...o, weight: 'heavy' })], { spacing: n * 0.2, align: 'center' }) : x.timer !== undefined ? ui.live(x.timer, 'timer', n, { weight: 'bold', align: 'center', width: n * (x.hours === false ? 3.6 : 4.4), hours: x.hours, ...o }) : typeof x === 'object' && x.type ? x : T(x, n, o);
  /** مقارنات بشريط: [{name, a, b, unit}] بحد أقصى 3 */
  const compare = (list, w, c) => {
    list = (list || []).filter(x => x && isFinite(x.a) && isFinite(x.b)).slice(0, 3);
    if (!list.length) return null;
    const cw = (w - (list.length - 1) * 14) / list.length;
    return ui.h(list.map(x => {
      const nw = x.unit ? 29 : 21, bw = cw - nw * 2 - 6, sum = x.a + x.b, first = Math.max(4, Math.min(bw - 6, (bw - 2) * (sum ? x.a / sum : 0.5)));
      const num = (v, col) => T(Math.round(v) + (x.unit || ''), 12, { color: col, width: nw }), bar = (n, col, op) => ({ type: 'shape', kind: 'capsule', fill: col, width: n, height: 5, opacity: op });
      return ui.v([T(x.name, 11, { color: c.sub, weight: 'medium' }), ui.h([num(x.a, c.accent), bar(first, c.accent, 1), bar(bw - 2 - first, c.ink, 0.3), num(x.b, c.ink)], { align: 'center', spacing: 2 })], { ...mid, spacing: 3, width: cw });
    }), { spacing: 14, width: w, ...mid });
  };
  const box = (ctx, kids, act, c) => ui.z([ui.v(kids, { ...mid, width: ctx.width - 32, height: ctx.height - 24 }), act ? ui.h([ui.tap(act.action || 'refresh', ui.sym(act.icon || 'arrow.clockwise', 13, { color: c.sub, weight: 'bold', width: 36, height: 36 }))], { x: ctx.width / 2 - 21, y: 21 - ctx.height / 2, width: 36, height: 36, anchor: 'center' }) : null], { ...mid, width: ctx.width, height: ctx.height });
  return {
    compare,
    /** النتيجة تنكتب {a: 2, b: 1} عشان كل رقم يجي بجهة طرفه. طرفين ورقم بالوسط: مباراة، مقارنة، من وإلى. {a:{image|icon,name}, b, top, main, under, compare, foot, button, colors:{ink,sub,accent}} */
    versus: (ctx, o) => {
      const c = o.colors, side = (x) => ui.v([pic({ color: c.ink, ...x }, 48), T(x.name, 13, { color: c.ink, maxWidth: 104 })], { ...mid, spacing: 5, width: 106 });
      const foot = compare(o.compare, ctx.width - 36, c) || (o.foot ? T(o.foot, 12, { color: c.sub, weight: 'medium' }) : null);
      return box(ctx, [foot ? null : ui.gap(), ui.h([side(o.a), ui.v([o.top ? T(o.top, 11, { color: c.sub, maxWidth: 128 }) : null, value(o.main, 34, { color: c.ink }), value(o.under, 14, { color: c.accent })], { ...mid, spacing: 2, width: 128 }), side(o.b)], { align: 'center' }), ui.gap(), foot], o.button, c);
    },
    /** عنوان وعداد كبير وشريط يمشي لحاله. {icon|image, title, note, main:{timer}|نص, from, to, foot, footEnd, button:{action,text}, colors} */
    timer: (ctx, o) => {
      const c = o.colors, w = ctx.width - 36;
      const head = ui.h([o.icon || o.image ? pic({ color: c.accent, ...o }, 40) : null, ui.v([ui.text(o.title, 21, { color: c.ink, weight: 'bold', font: o.font }), o.note ? ui.text(o.note, 13, { color: c.sub, weight: 'medium' }) : null], { spacing: 2 }), ui.gap(), value(o.main, 34, { color: c.ink, align: 'trailing', width: undefined, maxWidth: 160 })], { width: w, spacing: 10, align: 'center' });
      const foot = ui.h([o.foot ? ui.text(o.foot, 13, { color: c.sub, weight: 'medium' }) : null, ui.gap(), o.button ? ui.tap(o.button.action, ui.text(o.button.text, 14, { color: c.onAccent || 'white', weight: 'bold', align: 'center', background: c.accent, radius: 17, width: 92, height: 34 })) : o.footEnd ? ui.text(o.footEnd, 13, { color: c.sub, weight: 'medium' }) : null], { width: w, align: 'center' });
      return box(ctx, [head, ui.gap(), o.from && o.to ? { type: 'progress', from: o.from, to: o.to, color: c.accent, thickness: 6, width: w } : null, o.from && o.to ? ui.gap() : null, foot], null, c);
    },
    /** رقم رئيسي وحوله إلى 3 أرقام. {icon|image, title, main, change, items:[{name,value}], button, colors} */
    metrics: (ctx, o) => {
      const c = o.colors, w = ctx.width - 36, items = (o.items || []).slice(0, 3);
      return box(ctx, [ui.h([o.icon || o.image ? pic({ color: c.accent, ...o }, 40) : null, ui.v([ui.text(o.title, 13, { color: c.sub, weight: 'medium' }), value(o.main, 32, { color: c.ink, align: 'leading' })], { spacing: 0 }), ui.gap(), o.change ? ui.text(o.change, 16, { color: c.accent, weight: 'bold', padding: { trailing: o.button ? 26 : 0 } }) : null], { width: w, spacing: 10, align: 'center' }), ui.gap(),
        items.length ? ui.h(items.map(x => ui.v([T(x.name, 11, { color: c.sub, weight: 'medium' }), value(x.value, 17, { color: c.ink })], { ...mid, spacing: 2, width: w / items.length })), { width: w, ...mid }) : null], o.button, c);
    },
    /** كل أجزاء الجزيرة من وصف واحد. {tint, a:{image|icon,name,value}, b:{image|icon,name,value}, main, under, compare, bottom} */
    island: (o) => {
      const W = 'white', c = { ink: W, sub: 'white/0.65', accent: o.tint }, a = o.a || {}, b = o.b || {}, has = (x) => x.image || x.icon || x.node;
      const small = (x, flip) => { const long = x.value && x.value.timer !== undefined, k = [has(x) && !long ? pic({ color: o.tint, ...x }, 22) : null, value(x.value, 14, { color: flip && x.value && x.value.timer !== undefined ? o.tint : W })]; return ui.h(flip ? k.reverse() : k, { spacing: 5, align: 'center' }); };
      const big = (x) => has(x) || x.name ? ui.v([has(x) ? pic({ color: o.tint, ...x }, 42) : null, x.name ? T(x.name, 12, { color: W, maxWidth: 86 }) : null], { ...mid, spacing: 4, width: 88 }) : null;
      return { tint: o.tint, compactLeading: small(a), compactTrailing: small(b.value === undefined && !has(b) ? { value: o.main } : b, true), minimal: o.minimal || (has(a) ? pic({ color: o.tint, ...a }, 22) : value(a.value, 12, { color: W })),
        expanded: Object.fromEntries(Object.entries({ leading: big(a), trailing: big(b), center: ui.v([value(o.main, 32, { color: W }), value(o.under, 14, { color: o.tint })], { ...mid, spacing: 2, width: 130 }), bottom: compare(o.compare, 322, c) || o.bottom || null }).filter(e => e[1])) };
    },
  };
})();

globalThis.__call = (kind) => {
  const ctx = JSON.parse(__ctx);
  globalThis.__locale = ctx.locale;
  globalThis.__tz = ctx.timeZone;
  let out;
  if (kind === 'load') out = (typeof load === 'function') ? load(ctx) : null;
  else if (kind === 'action') out = (typeof onAction === 'function') ? onAction(ctx) : ctx.state;
  else if (kind === 'live') out = (typeof live === 'function') ? live(ctx) : null;
  else if (kind === 'scenes') out = (typeof scenes === 'function') ? scenes(ctx) : null;
  else if (kind === 'alert') out = __alert(ctx);
  else if (kind === 'sample') out = (typeof sample === 'function') ? sample(ctx) : null;
  else {
    if (typeof render !== 'function') throw new Error('The script must define function render(ctx)');
    out = render(ctx);
  }
  if (out && typeof out.then === 'function') throw new Error(kind + '() must be synchronous. http.get returns its result directly: remove async/await.');
  return JSON.stringify(out === undefined ? null : out);
};
"""#
}
