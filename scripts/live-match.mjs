// يمشّي مباراة كاملة على القالبين بردود محاكاة: قبل، انطلاق، شوط، استراحة، تعذر الاتصال، نهاية.
import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert';
const root = new URL('..', import.meta.url), prelude = fs.readFileSync(new URL('Shared/Prelude.swift', root), 'utf8').match(/#"""\n([\s\S]*?)\n"""#/)[1];
const at = Date.parse('2026-12-23T20:00:00Z'), M = 60000;
for (const file of ['00-club.js', '02-match.js']) {
  let world = {}, asked = [];
  const team = (id, name) => ({ id: String(id), displayName: name, shortDisplayName: name, logos: [{ href: `https://a.espncdn.com/${id}.png` }] });
  const stats = (p, s, t) => [['possessionPct', p], ['totalShots', s], ['shotsOnTarget', t]].map(([name, v]) => ({ name, displayValue: String(v) }));
  const event = (full) => ({ id: '900', date: new Date(at).toISOString(), league: { slug: 'esp.1' }, competitions: [{ status: world.status, competitors: [{ homeAway: 'home', team: team(86, 'Real Madrid'), score: String(world.score[0]), statistics: full && world.board ? stats(...world.us) : [] }, { homeAway: 'away', team: team(83, 'Barcelona'), score: String(world.score[1]), statistics: full && world.board ? stats(...world.them) : [] }] }] });
  const box = vm.createContext({ __log() {}, __http: (url) => {
    asked.push(url);
    if (world.offline) return JSON.stringify({ status: 0, body: '', error: 'offline' });
    let body = {};
    if (url.includes('/schedule?')) body = { events: world.status.type.state === 'post' ? [] : [event(false)] };
    else if (url.includes('/schedule')) body = { events: world.status.type.state === 'post' ? [event(false)] : [] };
    else if (url.includes('/scoreboard')) body = { events: url.includes('esp.1') ? [event(true)] : [] };
    else if (url.includes('/summary')) body = { header: event(false), boxscore: { teams: [{ team: { id: '83' }, statistics: stats(...world.them) }, { team: { id: '86' }, statistics: stats(...world.us) }] } };
    return JSON.stringify({ status: 200, body: JSON.stringify(body) });
  } });
  const src = fs.readFileSync(new URL('Resources/Templates/' + file, root), 'utf8');
  vm.runInContext(prelude, box); vm.runInContext(src, box);
  const call = (kind, now, data, more = {}) => { box.__ctx = JSON.stringify({ now, data, state: {}, options: { team: 'ريال مدريد' }, locale: 'ar', timeZone: 'Asia/Riyadh', family: 'live', width: 371, height: 160, ...more }); return JSON.parse(vm.runInContext(`__call('${kind}')`, box)); };
  const st = (name, state, clock, completed = false) => ({ displayClock: clock, type: { name, state, completed } });
  const text = (x) => JSON.stringify(x);

  world = { status: st('STATUS_SCHEDULED', 'pre', "0'"), score: [0, 0], us: [50, 0, 0], them: [50, 0, 0], board: true };
  let D = call('load', at - 300 * M, null), plan = call('live', at - 300 * M, D)[0];
  assert.equal(plan.start, at - 15 * M); assert.equal(plan.end, at); assert(plan.after);
  assert(text(call('render', at - 15 * M, D)).includes('"timer"'), 'countdown');
  assert(text(call('render', at + 1, D)).includes('بدأت'), 'kick-off without data');

  world.status = st('STATUS_FIRST_HALF', 'in', "31'"); world.score = [1, 0]; world.us = [61.4, 6, 3]; world.them = [38.6, 2, 1]; asked = [];
  D = call('load', at + 31 * M, D, { live: true }); plan = call('live', at + 31 * M, D)[0];
  assert.equal(asked.length, 1, 'one light request'); assert(/ 1، .* 0  /.test(plan.line), plan.line); assert.equal(plan.poll, 20);
  const shown = text(call('render', at + 31 * M, D));
  for (const x of ['61%', '39%', 'التسديدات', '"hours":false']) assert(shown.includes(x), x);
  const base = shown.match(/"value":(\d{13})/)[1];
  world.status.displayClock = "32'"; D = call('load', at + 32 * M - 20000, D, { live: true });
  assert(text(call('render', at + 32 * M, D)).includes(base), 'clock does not jump');

  world.board = false; world.us = [58, 8, 4]; asked = []; D = call('load', at + 40 * M, D, { live: true });
  assert(asked.some(x => x.includes('summary')) && text(call('render', at + 40 * M, D)).includes('58%'), 'stats fallback');
  world.status = st('STATUS_HALFTIME', 'in', "45'"); D = call('load', at + 48 * M, D, { live: true });
  assert(text(call('render', at + 48 * M, D)).includes('استراحة'));
  assert(text(call('render', at + 59 * M, D)).includes('آخر تحديث'), 'old data is labelled');
  world.offline = true; assert.throws(() => call('load', at + 60 * M, D, { live: true })); world.offline = false;
  world.status = st('STATUS_FULL_TIME', 'post', "90'+4'", true); world.score = [2, 1]; D = call('load', at + 112 * M, D, { live: true }); plan = call('live', at + 112 * M, D)[0];
  assert(plan.finished && / 2، .* 1  /.test(plan.line), plan.line); assert(text(call('render', at + 112 * M, D)).includes('انتهت'));
  assert.equal(call('live', at + 400 * M, D).length, 0, 'gone later');
  console.log(file, 'match ok');
}
