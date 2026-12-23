/*{"id":"dunes","name":"Weather Dunes","summary":"The weather as a landscape that changes with time and conditions","symbol":"cloud.sun.fill","category":"طبيعة","sizes":["small","medium","large","extraLarge"],"hosts":["api.open-meteo.com"],"refresh":30,"step":0,"options":[{"key":"city","label":"City","type":"choice","default":"Riyadh","choices":["Riyadh","Makkah","City","Jeddah","Dammam","Abha","Tabuk","Kuwait","Dubai","Doha","Manama","Muscat","Cairo","Amman"]}]}*/
const CITIES = { 'Riyadh': [24.71, 46.68], 'Makkah': [21.42, 39.83], 'City': [24.47, 39.61], 'Jeddah': [21.54, 39.17], 'Dammam': [26.43, 50.10], 'Abha': [18.22, 42.50], 'Tabuk': [28.38, 36.57], 'Kuwait': [29.38, 47.99], 'Dubai': [25.20, 55.27], 'Doha': [25.29, 51.53], 'Manama': [26.23, 50.59], 'Muscat': [23.59, 58.41], 'Cairo': [30.04, 31.24], 'Amman': [31.95, 35.93] };
function load(ctx) {
  const [lat, lon] = CITIES[ctx.options.city] || CITIES['Riyadh'];
  const d = http.getJSON(`https://api.open-meteo.com/v1/forecast?latitude=${lat}&longitude=${lon}&current=temperature_2m,weather_code&hourly=temperature_2m,weather_code&daily=temperature_2m_max,temperature_2m_min,sunrise,sunset,weather_code&timezone=auto&timeformat=unixtime&forecast_days=7`);
  return { t: d.current.temperature_2m, code: d.current.weather_code, hi: d.daily.temperature_2m_max[0], lo: d.daily.temperature_2m_min[0], sun: d.daily.sunrise.map((x, i) => [x * 1000, d.daily.sunset[i] * 1000]),
    days: d.daily.time.map((t, i) => [t * 1000, d.daily.temperature_2m_max[i], d.daily.temperature_2m_min[i], d.daily.weather_code[i]]),
    hours: d.hourly.time.slice(0, 48).map((t, i) => [t * 1000, d.hourly.temperature_2m[i], d.hourly.weather_code[i]]) };
}
function sample(ctx) { return { t: 24, code: 2, hi: 27, lo: 13, sun: [[ctx.now - 8.6 * 3600000, ctx.now + 1.1 * 3600000]], days: [[27, 13, 2], [28, 14, 0], [25, 15, 3], [21, 12, 61], [22, 10, 1], [24, 11, 0], [26, 13, 0]].map((x, i) => [ctx.now + i * 86400000, ...x]), hours: Array.from({ length: 12 }, (_, i) => [ctx.now + (i + 0.5) * 3600000, 24 - i, i % 3 ? 1 : 2]) }; }
const word = (c) => c <= 1 ? 'Clear' : c <= 3 ? 'Partly cloudy' : c <= 48 ? 'Fog' : c <= 67 ? 'Rain' : c <= 77 ? 'Snow' : c <= 82 ? 'Showers' : 'Thunderstorms';

function render(ctx) {
  const d = ctx.data, w = ctx.width, h = ctx.height;
  if (!d) return { background: '#D98B5F', content: ui.text('Couldn\'t get the weather', 15, { color: 'white' }) };
  const [rise, set] = d.sun.find(s => ctx.now < s[1] + 4 * 3600000) || d.sun[0], hr = 3600000;
  const P = ctx.now < rise - hr || ctx.now > set + hr ? { sky: ['#0A1230', '#27356E'], d: ['#3A3F6B', '#272B52', '#171A38'], orb: '#F2EBD3', night: 1 }
    : ctx.now < rise + 1.5 * hr ? { sky: ['#6E86C4', '#FBC9A6'], d: ['#E3A07A', '#BE7258', '#86483F'], orb: '#FFF0C9' }
    : ctx.now > set - 2 * hr ? { sky: ['#5B3B7A', '#FF9A62'], d: ['#D8694A', '#A5423D', '#5F2538'], orb: '#FFE0A3' }
    : { sky: ['#4FA6D8', '#D9EEF0'], d: ['#EFC58A', '#DDA262', '#BC7B43'], orb: '#FFF7DC' };
  const full = ctx.family === 'extraLarge', wet = d.code >= 51, g = full ? 0.24 : ctx.family === 'large' ? 0.5 : 0.52, dune = (y, pts) => draw.smooth(pts.map(([x, k]) => [x * w, h * (y + k)]), h);
  const p = P.night ? 0.7 : Math.min(1, Math.max(0, (ctx.now - rise) / (set - rise))), ox = w * (0.1 + (ctx.family === 'small' ? 0.28 : full ? 0.24 : 0.42) * p), oy = h * (g + 0.06 - (full ? 0.17 : 0.3) * Math.sin(p * Math.PI)), R = Math.min(w, h) * 0.12;
  const cloud = (x, y, s) => draw.circle(x, y, 11 * s) + draw.circle(x + 14 * s, y - 6 * s, 14 * s) + draw.circle(x + 31 * s, y, 11 * s) + draw.rect(x - 2 * s, y, 35 * s, 11 * s, 5 * s);
  const r = random(9), specks = P.night && d.code < 3 ? Array.from({ length: 30 }, () => draw.circle(r() * w, r() * h * 0.5, 0.5 + r() * 0.8)).join('') : '';
  const rain = wet ? Array.from({ length: 26 }, () => { const x = r() * w, y = h * 0.25 + r() * h * 0.5; return draw.line(x, y, x - 4, y + 11); }).join('') : '';
  const backdrop = ui.canvas(w, h, [{ d: specks, fill: 'white/0.8' }, d.code < 45 && { d: draw.circle(ox, oy, R * 1.7), fill: P.orb + '30' }, d.code < 45 && { d: draw.circle(ox, oy, R), fill: P.orb },
    { d: dune(g + 0.1, [[-0.1, 0.12], [0.2, 0.02], [0.5, 0.13], [0.8, 0], [1.1, 0.1]]), fill: P.d[0] }, d.code >= 2 && { d: cloud(w * 0.08, h * (full ? 0.23 : 0.46), full ? 1.4 : 1) + (ctx.family === 'small' ? '' : cloud(w * (full ? 0.44 : 0.34), h * (full ? 0.29 : 0.51), full ? 0.9 : 0.7)), fill: P.night ? '#8A93BD' : 'white', opacity: 0.92 },
    { d: dune(g + 0.2, [[-0.1, 0], [0.25, 0.12], [0.55, 0], [0.85, 0.12], [1.1, 0.05]]), fill: P.d[1] }, { d: dune(g + 0.33, [[-0.1, 0.1], [0.3, 0], [0.7, 0.1], [1.1, -0.04]]), fill: P.d[2] }, { d: rain, stroke: 'white/0.7', lineWidth: 1.4, cap: 'round' }]);
  const background = { gradient: 'linear', colors: P.sky, stops: [0, 0.75] }, T = (v, s, o) => ui.text(v, s, { color: 'white', ...o });
  const top = ui.v([T(ctx.options.city, 14, { font: 'Tajawal-Bold' }), T(Math.round(d.t) + '°', full ? 92 : ctx.family === 'large' ? 72 : 50, { weight: 'light' })], { spacing: -5 });
  const foot = T(word(d.code) + '  ' + Math.round(d.hi) + '° / ' + Math.round(d.lo) + '°', 12, { weight: 'semibold' });
  if (ctx.family === 'small') return { background, backdrop, padding: { top: 13, h: 14, bottom: 12 }, content: ui.v([top, ui.gap(), foot], { height: 'fill' }) };
  const hours = ui.h(d.hours.filter(x => x[0] > ctx.now).slice(0, 6).map(x => ui.v([T(fmt.date(x[0], { hour: 'numeric' }), 11, { opacity: 0.8 }), T(Math.round(x[1]) + '°', 15, { weight: 'bold' })], { align: 'center', width: 'fill', anchor: 'center', spacing: 1 })), { width: 'fill' });
  if (full) {
    const days = d.days || [], lo = Math.min(...days.map(x => x[2])), hi = Math.max(...days.map(x => x[1])), span = Math.max(1, hi - lo), B = 92;
    const icon = (c) => c <= 1 ? 'sun.max.fill' : c <= 3 ? 'cloud.sun.fill' : c <= 48 ? 'cloud.fog.fill' : c <= 67 ? 'cloud.rain.fill' : c <= 77 ? 'cloud.snow.fill' : c <= 82 ? 'cloud.heavyrain.fill' : 'cloud.bolt.fill';
    const line = (x, i) => ui.h([T(i ? fmt.weekday(x[0]) : 'Today', 14, { font: 'Tajawal-Bold', width: 70 }), ui.sym(icon(x[3]), 15, { color: P.orb, width: 26, anchor: 'center' }), ui.gap(), T(Math.round(x[2]) + '°', 13, { opacity: 0.75, width: 30, anchor: 'center' }), ui.canvas(B, 6, [{ d: draw.rect(0, 0, B, 6, 3), fill: 'white/0.18' }, { d: draw.rect((x[2] - lo) / span * B, 0, Math.max(8, (x[1] - x[2]) / span * B), 6, 3), fill: P.orb }], { width: B, height: 6 }), T(Math.round(x[1]) + '°', 14, { weight: 'bold', width: 34, anchor: 'center' })], { width: 'fill', height: 28, spacing: 6 });
    const side = ui.v([T(word(d.code), 17, { font: 'Tajawal-Bold' }), T(Math.round(d.hi) + '° / ' + Math.round(d.lo) + '°', 14, { weight: 'semibold' })], { align: 'trailing', padding: { top: 4 } });
    return { background, backdrop, padding: { top: 16, h: 20, bottom: 16 }, content: ui.v([ui.h([top, ui.gap(), side], { width: 'fill', align: 'top' }), ui.gap(), hours, { type: 'divider', color: 'white/0.2', padding: { v: 8 } }, ...days.slice(0, 7).map(line)], { height: 'fill', width: 'fill' }) };
  }
  return { background, backdrop, padding: { top: 13, h: 18, bottom: 12 }, content: ui.v([ui.h([top, ui.gap(), T(word(d.code) + '\n' + Math.round(d.hi) + '° / ' + Math.round(d.lo) + '°', 13, { lines: 2, weight: 'semibold', align: 'trailing' })], { width: 'fill', align: 'top' }), ui.gap(), hours], { height: 'fill' }) };
}

const __draw = render;
render = (ctx) => { const t = __draw(ctx); if (t && t.backdrop && (true || [].includes(ctx.family))) t.backdrop.mirror = true; return t; };
