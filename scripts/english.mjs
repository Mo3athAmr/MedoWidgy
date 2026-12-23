// يولد القوالب الإنجليزية في Resources/Templates/en من العربية، بترجمة كل نص في scripts/templates-en.json.
// node scripts/english.mjs          يولد ويتأكد
// node scripts/english.mjs --list   يطبع النصوص الناقصة
import fs from 'node:fs';
const root = new URL('..', import.meta.url), folder = new URL('Resources/Templates/', root), out = new URL('en/', folder), mapFile = new URL('scripts/templates-en.json', root);
const map = fs.existsSync(mapFile) ? JSON.parse(fs.readFileSync(mapFile, 'utf8')) : {}, AR = /[\u0600-\u06ff]/, missing = new Map();
let file = '';
const tr = (text) => { if (!AR.test(text)) return text; const key = map[file.slice(0, 2) + ':' + text] !== undefined ? file.slice(0, 2) + ':' + text : text; if (map[key] !== undefined) return map[key]; if (!missing.has(key)) missing.set(key, file); return text; };

/** يمر على كود JS ويغير محتوى النصوص فقط. ‎30:نص في الترجمة يخص القالب رقم 30. القالب `…` ينقسم حول ${…}، وكل جزء ينترجم لحاله. */
function translate(src) {
  let o = '', i = 0; const n = src.length;
  const quoted = (q) => { let j = i + 1; while (src[j] !== q) j += src[j] === '\\' ? 2 : 1; const body = src.slice(i + 1, j); i = j + 1; return q + tr(body).replaceAll(q === "'" && !body.includes("\\'") ? "'" : '\0', "\\'") + q; };
  const template = () => { let r = '`', part = ''; i++; for (;;) { const c = src[i]; if (c === '\\') { part += c + src[i + 1]; i += 2; } else if (c === '`') { i++; return r + tr(part) + '`'; } else if (c === '$' && src[i + 1] === '{') { r += tr(part) + '${'; part = ''; i += 2; r += code('}') + '}'; i++; } else { part += c; i++; } } };
  const code = (end) => { let r = '', depth = 0; while (i < n) { const c = src[i];
    if (c === "'" || c === '"') { r += quoted(c); continue; } if (c === '`') { r += template(); continue; }
    if (c === '/' && src[i + 1] === '/') { const e = src.indexOf('\n', i); const j = e < 0 ? n : e; r += src.slice(i, j); i = j; continue; }
    if (c === '/' && src[i + 1] === '*') { const e = src.indexOf('*/', i) + 2; r += src.slice(i, e); i = e; continue; }
    if (c === '/' && /[(=,:;!&|?{}\[]\s*$|return\s*$/.test(r.slice(-12))) { let j = i + 1, set = false; while (src[j] !== '/' || set) { if (src[j] === '\\') j++; else if (src[j] === '[') set = true; else if (src[j] === ']') set = false; j++; } const re = src.slice(i, j + 1); if (AR.test(re)) r += (map['re:' + re] ?? (missing.set('re:' + re, file), re)); else r += re; i = j + 1; continue; }
    if (end && c === '{') depth++; if (end && c === end) { if (!depth) return r; depth--; } r += c; i++; } return r; };
  o = code(); return o;
}
/** تعديلات تخص النسخة الإنجليزية من قالب: مصدر بلغة ثانية، أو سطور أقل */
/** قوالب رسمتها ثابتة على جهة: تنقلب في الإنجليزي حتى يبقى النص على مساحته. * كل المقاسات */
const M = 'medium', L = 'large', X = 'extraLarge', S = 'small', MIRROR = { '01': '*', '02': '*', '07': [M], '08': '*', '10': [M], '11': ['live'], '12': [M], '13': [M], '17': [S, M], '21': [M, L, X], '22': [M], '23': '*', '25': [M], '26': '*', '32': [M, L, X], '44': [M], '45': [M], '50': '*', '63': [M], '64': [M, L, X], '65': '*', '66': '*', '69': [M, L, X] };
const PATCH = { '00': [["dy+(dy<11?' أيام':' يوم')", "dy+' أيام'"], ["+' '+months[d.getUTCMonth()]", "+' '+(full?months[d.getUTCMonth()]:months[d.getUTCMonth()].slice(0,3))"]],
  '03': [['moon(w * 0.33,', 'moon(w * 0.67,'], ['moon(h * 0.3, h * 0.5', 'moon(w - h * 0.3, h * 0.5']],
  '14': [['x0 = wide ? 18 :', 'x0 = wide ? w - 18 - total :'], ["let cx = X;\n    const time", "let cx = w - X - 134;\n    const time"], ['let cx = X;\n    const board', 'let cx = w - X - 164;\n    const board']],
  // علامة الصح ما تنقلب، ومسافة بين الوقت والبوابة
  '50': [['M${x - r * 0.34} ${y + r * 0.02}l${r * 0.24} ${r * 0.26}l${r * 0.46} ${-r * 0.54}', 'M${x + r * 0.34} ${y + r * 0.02}l${-r * 0.24} ${r * 0.26}l${-r * 0.46} ${-r * 0.54}']],
  '12': [['padding: { v: 9, h: 0 }', 'padding: { v: 9, leading: 0, trailing: 12 }'], ['{ width: w - 12 })', '{ width: w - 24 })']],
  '28': [['scene(h * 0.47, h * 0.52', 'scene(w - h * 0.53, h * 0.52']],
  '01': [['draw.circle(w * 0.56, 38', 'draw.circle(w * 0.48, 38']],
  // الأسبوع والشمس من اليسار لليمين
  '35': [['x + W - (k + 1) * c', 'x + k * c']], '56': [['x + R * Math.cos', 'x - R * Math.cos']], '09': [["ui.h([ui.gap(), ui.text('آخر 7 أيام، بالدولار'", "ui.h([ui.text('آخر 7 أيام، بالدولار'"]],
  // المدن بترتيب الأسماء من اليسار
  '67': [['face(w - 10 - cw * (i % cols + 0.5)', 'face(10 + cw * (i % cols + 0.5)']],
  '29': [['till(14, h * 0.14, W)', 'till(w - 14 - W, h * 0.14, W)']],
  '66': [["{ width: 'fill' })], { width: w - c - 12 - 36", "{ width: 'fill', spacing: 12 })], { width: w - c - 12 - 36"]],
  '69': [['language=ar', 'language=en']], '16': [['ar.wikipedia.org', 'en.wikipedia.org'], ['lines: 4, minScale: 0.6', 'lines: 3, minScale: 0.6'], ['lines: 3, minScale: 0.6, lineSpacing: -7', 'lines: 2, minScale: 0.6, lineSpacing: -7'], ['lines: 3, minScale: 0.6, lineSpacing: -6', 'lines: 2, minScale: 0.6, lineSpacing: -6']] };
/** فروق اللغة في الكود نفسه: «قبل ساعة» تصير hour ago، وبعد العشرة العربي مفرد والإنجليزي جمع. */
function grammar(src) {
  for (let at; (at = src.indexOf("'قبل ' + plural(")) >= 0;) { let j = at + 16, d = 1; while (d) { d += (src[j] === '(') - (src[j] === ')'); j++; } src = src.slice(0, at) + src.slice(at + 9, j) + " + ' ago'" + src.slice(j); }
  for (const [many, one] of [['أيام', 'يوم'], ['ساعات', 'ساعة'], ['دقايق', 'دقيقة'], ['مهام', 'مهمة'], ['جمع', 'جمعة']]) src = src.replace(new RegExp(`('${many}([^']*)' : )'${one}\\2'`, 'g'), `$1'${many}$2'`);
  return src.replaceAll("'ar-SA-u-ca-islamic-umalqura-nu-latn'", "'en-u-ca-islamic-umalqura-nu-latn'");
}
const deep = (x) => typeof x === 'string' ? tr(x) : Array.isArray(x) ? x.map(deep) : x && typeof x === 'object' ? Object.fromEntries(Object.entries(x).map(([k, v]) => [k, k === 'category' ? v : deep(v)])) : x;
fs.mkdirSync(out, { recursive: true });
let count = 0;
for (const f of fs.readdirSync(folder).filter((x) => x.endsWith('.js')).sort()) {
  file = f; const src = (PATCH[f.slice(0, 2)] || []).reduce((s, [a, b]) => s.replaceAll(a, b), fs.readFileSync(new URL(f, folder), 'utf8')), end = src.indexOf('*/') + 2, head = JSON.parse(src.slice(2, end - 2));
  const flip = MIRROR[f.slice(0, 2)];
  const text = '/*' + JSON.stringify(deep(head)) + '*/' + translate(grammar(src.slice(end))) + (flip ? `\nconst __draw = render;\nrender = (ctx) => { const t = __draw(ctx); if (t && t.backdrop && (${flip === '*'} || ${JSON.stringify(flip === '*' ? [] : flip)}.includes(ctx.family))) t.backdrop.mirror = true; return t; };\n` : '');
  if (!process.argv.includes('--list')) fs.writeFileSync(new URL(f, out), text); count++;
}
if (process.argv.includes('--list')) console.log(JSON.stringify([...missing].map(([k, f]) => [f, k]), null, 0));
else { console.log(count, 'templates,', missing.size, 'missing'); for (const [k, f] of [...missing].slice(0, 20)) console.log(f, JSON.stringify(k)); process.exit(missing.size ? 1 : 0); }
