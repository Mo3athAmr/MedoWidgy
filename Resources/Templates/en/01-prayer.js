/*{"id":"prayer","name":"Prayer Horizon","summary":"The next prayer, with a sky that changes through the day","symbol":"moon.haze.fill","category":"يومي","sizes":["small","medium","large","extraLarge","rectangular","live"],"hosts":["api.aladhan.com"],"refresh":180,"step":15,"options":[{"key":"city","label":"City","type":"choice","default":"Riyadh","choices":["Riyadh","Makkah","City","Jeddah","Dammam","Abha","Tabuk","Kuwait","Dubai","Doha","Manama","Muscat","Cairo","Amman"]}]}*/
const CITIES = { 'Riyadh': [24.71, 46.68], 'Makkah': [21.42, 39.83], 'City': [24.47, 39.61], 'Jeddah': [21.54, 39.17], 'Dammam': [26.43, 50.10], 'Abha': [18.22, 42.50], 'Tabuk': [28.38, 36.57], 'Kuwait': [29.38, 47.99], 'Dubai': [25.20, 55.27], 'Doha': [25.29, 51.53], 'Manama': [26.23, 50.59], 'Muscat': [23.59, 58.41], 'Cairo': [30.04, 31.24], 'Amman': [31.95, 35.93] };
const NAMES = [['Fajr', 'Fajr'], ['Dhuhr', 'Dhuhr'], ['Asr', 'Asr'], ['Maghrib', 'Maghrib'], ['Isha', 'Isha']];

function load(ctx) {
  const [lat, lon] = CITIES[ctx.options.city] || CITIES['Riyadh'];
  const day = (offset) => {
    const p = fmt.date(ctx.now + offset * 86400000, { locale: 'en-GB', day: '2-digit', month: '2-digit', year: 'numeric' }).replace(/\//g, '-');
    const t = http.getJSON(`https://api.aladhan.com/v1/timings/${p}?latitude=${lat}&longitude=${lon}&method=4&iso8601=true`).data.timings;
    return { prayers: NAMES.map(([k, name]) => ({ name, at: Date.parse(t[k]) })), sunrise: Date.parse(t.Sunrise), sunset: Date.parse(t.Sunset) };
  };
  return { days: [day(0), day(1)] };
}

function sample(ctx) {
  const base = ctx.now - 60 * 60000, h = 3600000;
  const d = (o) => ({ prayers: [[-10.6, 'Fajr'], [-3.4, 'Dhuhr'], [-0.4, 'Asr'], [2.4, 'Maghrib'], [3.9, 'Isha']].map(([t, name]) => ({ name, at: base + (t + o * 24) * h })), sunrise: base + (-9.2 + o * 24) * h, sunset: base + (2.4 + o * 24) * h });
  return { days: [d(0), d(1)] };
}

function sky(now, d) {
  const m = 60000, rise = d.sunrise, set = d.sunset;
  if (now < rise - 70 * m || now > set + 70 * m) return { top: '#0B1437', low: '#2B3A78', ground: '#060B20', orb: '#F4EFD8', night: true };
  if (now < rise + 40 * m) return { top: '#31407F', low: '#F2A285', ground: '#1B1F42', orb: '#FFE2B0', night: false };
  if (now < set - 90 * m) return { top: '#2E7FB8', low: '#BFE3EA', ground: '#174A63', orb: '#FFF6D6', night: false };
  return { top: '#4A2C63', low: '#F58A55', ground: '#27132F', orb: '#FFD38A', night: false };
}

function skyline(w, h, wide, zoom) {
  const g = zoom ? h : wide ? h - 46 : h * 0.88, u = zoom || Math.min(h, 170) / 170;
  const dome = (x, r) => `M${x - r} ${g}V${g - r * 0.7}C${x - r * 1.12} ${g - r * 1.5} ${x - r * 0.35} ${g - r * 1.7} ${x} ${g - r * 2.25}C${x + r * 0.35} ${g - r * 1.7} ${x + r * 1.12} ${g - r * 1.5} ${x + r} ${g - r * 0.7}V${g}Z`;
  const minaret = (x, t) => draw.rect(x - 4 * u, g - t, 8 * u, t) + draw.rect(x - 6.5 * u, g - t * 0.72, 13 * u, 4 * u) + draw.rect(x - 6.5 * u, g - t, 13 * u, 4 * u) + `M${x - 4 * u} ${g - t}L${x} ${g - t - 15 * u}L${x + 4 * u} ${g - t}Z`;
  const c = zoom ? w * 0.3 : wide ? w * 0.26 : w * 0.36;
  return draw.rect(0, g - 1, w, h - g + 1) + dome(c, 21 * u) + dome(c - 33 * u, 10 * u) + dome(c + 33 * u, 10 * u) + draw.rect(c - 46 * u, g - 10 * u, 92 * u, 11 * u) + minaret(wide ? c + 54 * u : c - 46 * u, 50 * u) + (wide ? minaret(c - 56 * u, 52 * u) + dome(w * (zoom ? 0.72 : 0.62), 8 * u) + draw.rect(w * (zoom ? 0.66 : 0.57), g - 9 * u, 40 * u, 10 * u) : '');
}

// نحرّك أوقات اليوم كلها، فالسماء تطلع مثل وقت الصلاة الجاية فعلاً
function scenes(ctx) {
  const D = ctx.data || sample(ctx), next = D.days.flatMap(x => x.prayers).find(p => p.at > ctx.now) || D.days[0].prayers[3];
  const at = (name, left) => { const by = ctx.now + left * 1000 - next.at; return { name, data: { days: D.days.map(d => ({ prayers: d.prayers.map(p => ({ ...p, at: p.at + by })), sunrise: d.sunrise + by, sunset: d.sunset + by })) } }; };
  return [at('Before the adhan', 18 * 60), at('Soon', 95), at('Time for the adhan', -20)];
}
// يظهر قبل كل أذان بثلث ساعة
const BEFORE = 20 * 60000, STAY = 10 * 60000;
function live(ctx) {
  if (!ctx.data) return [];
  const list = ctx.data.days.flatMap(x => x.prayers), gold = '#FFD38A', t = (v, n, o) => ui.text(v, n, { font: 'Tajawal-Bold', color: 'white', ...o });
  return list.filter(p => p.at + STAY > ctx.now).slice(0, 5).map(p => {
    const now = ctx.now >= p.at, left = (n, o) => now ? t('Now', n, { color: gold }) : ui.live(p.at, 'timer', n, { color: gold, weight: 'semibold', width: n * 4, align: 'trailing', ...o });
    return { key: p.name + fmt.date(p.at, { locale: 'en-CA', year: 'numeric', month: '2-digit', day: '2-digit' }), start: p.at - BEFORE, end: p.at, after: true, tint: gold, title: 'Adhan ' + p.name, line: fmt.time(p.at),
      compactLeading: ui.h([ui.sym('moon.stars.fill', 13, { color: gold }), t(p.name, 13)], { spacing: 4 }), compactTrailing: left(13), minimal: ui.sym('moon.stars.fill', 14, { color: gold }),
      expanded: { leading: ui.v([t(p.name, 26), ui.text(fmt.time(p.at), 14, { color: 'white/0.7' })], { spacing: -2, padding: { leading: 6 } }), trailing: ui.v([ui.sym('moon.stars.fill', 20, { color: gold }), ui.text(ctx.options.city, 12, { color: 'white/0.7' })], { align: 'trailing', spacing: 4, padding: { trailing: 6 } }),
        bottom: ui.v([left(38, { align: 'center' }), now ? null : { type: 'progress', from: p.at - BEFORE, to: p.at, color: gold, thickness: 4, width: 'fill' }], { align: 'center', width: 'fill', spacing: 4, padding: { h: 8, bottom: 4 } }) } };
  });
}

function render(ctx) {
  const d = ctx.data;
  if (!d) return { background: '#0B1437', content: ui.text('Waiting for prayer times', 15, { color: 'white', lines: 2 }) };
  const all = d.days.flatMap(x => x.prayers);
  const next = all.find(p => p.at > ctx.now) || all[all.length - 1];
  const today = d.days.find(x => fmt.dayDiff(x.sunrise, ctx.now) === 0) || d.days[0];
  if (ctx.family === 'rectangular') return { content: ui.v([ui.text(next.name + ' ' + fmt.time(next.at), 18, { weight: 'bold' }), ui.live(next.at, 'timer', 15, { color: 'secondary' })], { width: 'fill' }) };

  const w = ctx.width, h = ctx.height, s = sky(ctx.now, today), f = 'NotoKufiArabic-Bold';
  const p = s.night ? 0.32 : Math.min(1, Math.max(0, (ctx.now - today.sunrise) / (today.sunset - today.sunrise)));
  if (ctx.family === 'live') {
    const e = all.find(x => ctx.now < x.at + STAY) || next, called = ctx.now >= e.at, soon = e.at - ctx.now <= BEFORE;
    const wide = ui.canvas(w, h, [{ d: draw.circle(w * 0.56, 38, 23), fill: s.orb + '33' }, { d: draw.circle(w * 0.56, 38, 12), fill: s.orb }, { d: skyline(w, h - 46, true, 0.72) + draw.rect(0, h - 47, w, 47), fill: s.ground }]);
    const head = ui.v([ui.text(called ? 'Time for the adhan of' : 'Adhan', 13, { color: 'white/0.85', weight: 'medium' }), ui.text(e.name, 34, { font: f, color: 'white' })], { spacing: -7 });
    const count = called ? ui.text(fmt.time(e.at), 28, { weight: 'bold', color: 'white' }) : ui.live(e.at, 'timer', 40, { weight: 'bold', color: 'white', width: 150, align: 'trailing' });
    return { background: { gradient: 'linear', colors: [s.top, s.low], from: 'top', to: 'bottom' }, backdrop: wide, padding: { top: 10, h: 18, bottom: called ? 6 : 10 },
      content: ui.v([ui.h([head, ui.gap(), count], { width: 'fill', align: 'top' }), ui.gap(),
        called ? ui.h([ui.text(ctx.options.city, 14, { font: 'Tajawal-Bold', color: 'white' }), ui.gap(), ui.tap('close', ui.text('Done', 15, { font: 'Tajawal-Bold', color: s.ground, background: 'white', radius: 18, width: 84, height: 34, anchor: 'center' }))], { width: 'fill', align: 'center' }) : ui.v([ui.h([ui.text(ctx.options.city, 13, { font: 'Tajawal-Bold', color: 'white' }), ui.gap(), ui.text(fmt.time(e.at), 13, { color: 'white', weight: 'semibold' })], { width: 'fill' }), soon ? { type: 'progress', from: e.at - BEFORE, to: e.at, color: s.orb, thickness: 4, width: 'fill' } : null], { width: 'fill', spacing: 5 })], { width: 'fill', height: 'fill' }) };
  }
  if (ctx.family === 'large' || ctx.family === 'extraLarge') {
    const tall = ctx.family === 'extraLarge', g = h * (tall ? 0.45 : 0.49), sx = w * (0.1 + 0.55 * p), sy = g * (0.92 - Math.sin(p * Math.PI) * 0.62), rs = random(7);
    const night = s.night ? Array.from({ length: 60 }, () => draw.circle(rs() * w, rs() * g * 0.85, 0.5 + rs() * 0.9)).join('') : '';
    const scene = ui.canvas(w, h, [{ d: night, fill: 'white/0.8' }, { d: draw.circle(sx, sy, tall ? 40 : 30), fill: s.orb + '33' }, { d: draw.circle(sx, sy, tall ? 22 : 17), fill: s.orb }, { d: skyline(w, g, true, tall ? 1.6 : 1.15) + draw.rect(0, g - 1, w, h - g + 1), fill: s.ground }]);
    const prev = all.filter(x => x.at <= ctx.now).pop(), from = prev ? prev.at : next.at - 6 * 3600000, share = Math.min(1, Math.max(0, (ctx.now - from) / (next.at - from)));
    const line = (x, name, icon) => { const on = x === next.at, past = x < ctx.now; return ui.h([ui.sym(icon, 13, { color: on ? s.orb : 'white/0.7', width: 22, anchor: 'center' }), ui.text(name, tall ? 17 : 14, { font: 'Tajawal-Bold', color: on ? s.orb : 'white' }), ui.gap(), ui.text(fmt.time(x), tall ? 17 : 14, { weight: on ? 'bold' : 'medium', color: on ? s.orb : 'white', monospacedDigit: true })], { width: 'fill', spacing: 8, height: tall ? 35 : 26, padding: { h: 10 }, radius: 10, background: on ? 'white/0.12' : 'clear', opacity: past && !on ? 0.55 : 1 }); };
    const icons = { 'Fajr': 'moon.haze', 'Dhuhr': 'sun.max', 'Asr': 'sun.min', 'Maghrib': 'sunset', 'Isha': 'moon.stars' };
    const rows = today.prayers.map(x => line(x.at, x.name, icons[x.name]));
    if (tall) rows.splice(1, 0, line(today.sunrise, 'Sunrise', 'sunrise'));
    const hijri = new Intl.DateTimeFormat('en-u-ca-islamic-umalqura-nu-latn', { timeZone: ctx.timeZone, day: 'numeric', month: 'long' }).format(new Date(ctx.now));
    const title = ui.v([ui.text(next.name, tall ? 46 : 32, { font: f, color: 'white' }), ui.text(fmt.time(next.at), tall ? 24 : 18, { weight: 'semibold', color: 'white' }), ui.live(next.at, 'timer', tall ? 17 : 14, { color: 'white/0.9', weight: 'medium', width: 110 })], { spacing: tall ? -6 : -5 });
    return { background: { gradient: 'linear', colors: [s.top, s.low], stops: [0, 0.5], from: 'top', to: 'bottom' }, backdrop: scene, padding: { top: tall ? 14 : 8, h: 14, bottom: tall ? 16 : 10 },
      content: ui.v([ui.h([title, ui.gap(), ui.v([ui.text(ctx.options.city, 14, { font: 'Tajawal-Bold', color: 'white' }), ui.text(hijri, 12, { color: 'white/0.8' })], { align: 'trailing', padding: { top: 12 } })], { width: 'fill', align: 'top', padding: { h: 4 } }), ui.gap(),
        tall ? ui.v([ui.h([ui.text(prev ? prev.name : '', 12, { color: 'white/0.7' }), ui.gap(), ui.text(next.name, 12, { color: s.orb, weight: 'bold' })], { width: 'fill' }), { type: 'progress', value: share, color: s.orb, track: 'white/0.16', thickness: 5 }], { spacing: 6, width: 'fill', padding: { h: 10, bottom: 10 } }) : null, ...rows], { height: 'fill', width: 'fill' }) };
  }
  const wide = ctx.family === 'medium', ox = w * (0.1 + (wide ? 0.5 : 0.26) * p), oy = h * ((wide ? 0.6 : 0.66) - Math.sin(p * Math.PI) * 0.34);
  const r = random(7), stars = s.night ? Array.from({ length: 34 }, () => draw.circle(r() * w, r() * h * 0.6, 0.5 + r() * 0.8)).join('') : '';
  const backdrop = ui.canvas(w, h, [
    { d: stars, fill: 'white/0.8' }, { d: draw.circle(ox, oy, 26), fill: s.orb + '33' }, { d: draw.circle(ox, oy, 14), fill: s.orb }, { d: skyline(w, h, wide), fill: s.ground } ]);
  const background = { gradient: 'linear', colors: [s.top, s.low], from: 'top', to: 'bottom' };
  const head = ui.v([ui.text(next.name, 30, { font: f, color: 'white' }), ui.text(fmt.time(next.at), 17, { weight: 'semibold', color: 'white' })], { spacing: -4 });
  const left = ui.live(next.at, 'timer', 14, { color: 'white/0.9', weight: 'medium', width: 80 });
  if (ctx.family === 'small') return { background, backdrop, padding: { top: 8, h: 14, bottom: 5 }, content: ui.v([head, left, ui.gap()], { height: 'fill' }) };
  const row = ui.h(today.prayers.map(x => ui.v([ui.text(x.name, 11, { color: x.at === next.at ? s.orb : 'white/0.75', weight: x.at === next.at ? 'bold' : 'regular' }), ui.text(fmt.time(x.at).replace(/\s?[AP]M$/, ''), 12, { color: x.at === next.at ? s.orb : 'white', weight: 'semibold' })], { align: 'center', width: 'fill', anchor: 'center' })), { width: 'fill' });
  return { background, backdrop, padding: { top: 8, h: 16, bottom: 9 },
    content: ui.v([ui.h([head, ui.gap(), ui.text(ctx.options.city, 13, { color: 'white/0.85', padding: { top: 9 } })], { width: 'fill', align: 'top' }), left, ui.gap(), row], { height: 'fill' }) };
}

const __draw = render;
render = (ctx) => { const t = __draw(ctx); if (t && t.backdrop && (true || [].includes(ctx.family))) t.backdrop.mirror = true; return t; };
