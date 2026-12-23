// يفحص القوالب خارج الآيفون. --live يستدعي مصادر البيانات الحقيقية، --en يفحص النسخة الإنجليزية.
import fs from 'node:fs';
import vm from 'node:vm';
import { execFileSync } from 'node:child_process';
const root = new URL('..', import.meta.url), live = process.argv.includes('--live'), en = process.argv.includes('--en'), folder = 'Resources/Templates/' + (en ? 'en/' : '');
// قوالب محتواها نفسه عربي
const ARABIC = ['07-poetry.js', '61-ayah.js', '63-dallah.js', '65-letter.js'];
const prelude = fs.readFileSync(new URL('Shared/Prelude.swift', root), 'utf8').match(/#"""\n([\s\S]*?)\n"""#/)[1];
const SIZE = { small: [158, 158], medium: [338, 158], large: [338, 354], extraLarge: [338, 550], circular: [76, 76], rectangular: [172, 76], live: [371, 160] };
const types = new Set(['vstack','hstack','zstack','grid','text','date','symbol','image','spacer','divider','progress','ring','chart','shape','button','link','canvas']);
export const run = (file, { now = Date.now(), liveData = live, state = {}, options = {}, config } = {}) => {
  let src = fs.readFileSync(new URL(folder + file, root), 'utf8');
  if (config) src = src.replace(/const CONFIG = (.*);\n/, (_, c) => `const CONFIG = ${JSON.stringify({ ...JSON.parse(c), ...config })};\n`);
  const meta = JSON.parse(src.match(/^\/\*(\{.*\})\*\//)[1]);
  const net = [];
  const box = vm.createContext({ __device: () => JSON.stringify({ error: 'not allowed yet' }), __log: (s) => net.push('log ' + s), __http: (url, o) => {
    if (!meta.hosts.includes(new URL(url).host)) return JSON.stringify({ status: 0, body: '', error: 'host not declared ' + url });
    try { const out = execFileSync('curl', ['-sSL', '-m', '20', '-A', 'Widgety/1.0', '-w', '\n%{http_code}', url], { maxBuffer: 3e7 }).toString(); const i = out.lastIndexOf('\n'); net.push(out.slice(i + 1) + ' ' + url); return JSON.stringify({ status: +out.slice(i + 1), body: out.slice(0, i) }); } catch (e) { return JSON.stringify({ status: 0, body: '', error: String(e.message).slice(0, 200) }); } } });
  vm.runInContext(prelude, box); vm.runInContext(src, box);
  const opts = { ...Object.fromEntries((meta.options || []).map(o => [o.key, o.default])), ...options };
  const call = (kind, ctx) => { box.__ctx = JSON.stringify({ now, locale: en ? 'en' : 'ar', timeZone: 'Asia/Riyadh', state, data: null, options: opts, sample: !liveData, ...ctx }); return JSON.parse(vm.runInContext(`__call('${kind}')`, box)); };
  const data = call(liveData ? 'load' : 'sample', {});
  const render = (family, d = data) => call('render', { family, width: SIZE[family][0], height: SIZE[family][1], data: d });
  return { meta, data, net, render, call };
};
export const files = fs.readdirSync(new URL(folder, root)).filter(f => f.endsWith('.js')).sort();
export { SIZE };
if (process.argv[1].endsWith('templates.mjs')) {
  let failed = 0;
  for (const f of files) {
    try {
      const t = run(f), bad = [];
      const walk = (n) => { if (!types.has(n.type)) bad.push('type ' + n.type); if (n.type === 'canvas') for (const i of n.items) { if (i.d !== undefined && /NaN|undefined|Infinity/.test(i.d)) bad.push('path ' + i.d.slice(0, 60)); if (/undefined|NaN/.test(i.text || '')) bad.push(i.text); } if (en && !ARABIC.includes(f)) for (const x of [n.value, ...(n.items || []).map((i) => i.text), ...(n.spans || []).map((i) => i.value)]) if (/[\u0600-\u06ff]/.test(String(x ?? ''))) bad.push('عربي: ' + x); if (/undefined|NaN|Invalid/.test(String(n.value ?? ''))) bad.push('value ' + n.value); (n.children || []).forEach(walk); if (n.child) walk(n.child); };
      for (const s of t.meta.sizes) for (const d of [t.data, null]) { const tree = t.render(s, d); walk(tree.content); if (tree.backdrop) walk(tree.backdrop); }
      if (t.meta.sizes.includes('live')) {
        const events = [].concat(t.call('live', { data: t.data, family: 'live' }) || []);
        if (!events.length) bad.push('no live event in sample');
        for (const e of events) { if (!e.key || !(e.end > e.start)) bad.push('live window'); for (const p of [e.compactLeading, e.compactTrailing, e.minimal, ...Object.values(e.expanded)]) walk(p); if (JSON.stringify(e).includes('null,"width"')) bad.push('null size'); }
        const stages = t.call('scenes', { data: t.data, family: 'live', sample: false });
        if (!stages || stages.length < 3) bad.push('scenes');
        for (const s of stages || []) {
          const c = { family: 'live', width: 371, height: 160, sample: false, data: 'data' in s ? s.data : t.data, state: s.state || {}, options: { ...Object.fromEntries((t.meta.options || []).map(o => [o.key, o.default])), ...s.options } };
          walk(t.call('render', c).content);
          if (![].concat(t.call('live', c) || []).length) bad.push('scene without event: ' + s.name);
        }
        if (t.call('live', { data: null, family: 'live' }) === null) bad.push('live without data');
      }
      if (bad.length) { failed++; console.log(f, 'BAD', [...new Set(bad)].slice(0, 5)); } else console.log(f, 'ok', live ? JSON.stringify(t.data).slice(0, 700) + '\n   ' + t.net.join('\n   ') : '');
    } catch (e) { failed++; console.log(f, 'FAILED', e.message, (e.stack || '').split('\n').slice(1, 3).join(' ')); }
  }
  if (live) for (const team of ['برشلونة', 'الهلال', 'النصر', 'الاتحاد', 'الأهلي']) { try { console.log(team, JSON.stringify(run('02-match.js', { options: { team } }).data).slice(0, 420)); } catch (e) { console.log(team, 'FAILED', e.message); } }
  if (live) for (const id of [83, 929, 364, 160]) { try { const d = run('00-club.js', { config: { id } }).data; console.log('club', id, JSON.stringify(d.games.slice(0, 3).map(g => [g.name, g.league, g.cup, g.valid])), d.partial); } catch (e) { console.log('club', id, 'FAILED', e.message); } }
  process.exit(failed && !live ? 1 : 0);
}
