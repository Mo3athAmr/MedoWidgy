// يشغّل load لقوالب الخدمات على ردود بنفس شكل واجهات الخدمات الحقيقية، ويرسم كل المقاسات منها.
import fs from 'node:fs';
import vm from 'node:vm';
import { SIZE } from './templates.mjs';
const root = new URL('..', import.meta.url), now = Date.now(), iso = (h) => new Date(now + h * 3600000).toISOString(), day = (n) => iso(n * 24).slice(0, 10);
const prelude = fs.readFileSync(new URL('Shared/Prelude.swift', root), 'utf8').match(/#"""\n([\s\S]*?)\n"""#/)[1];
const REPLY = {
  GMAIL_FETCH_EMAILS: (a) => a.ids_only ? { messages: Array.from({ length: 50 }, (_, i) => ({ messageId: 'm' + i })), nextPageToken: 'x' } : { messages: [{ messageId: '1', threadId: '1', sender: '"Ahmad, Ali" <ahmad@x.com>', subject: 'مرحبا', labelIds: ['UNREAD', 'INBOX'], messageTimestamp: iso(-1), preview: { body: 'hi', subject: 's' } }, { messageId: '2', sender: 'no-reply@github.com', subject: '', labelIds: ['INBOX'], messageTimestamp: iso(-30) }], resultSizeEstimate: 2 },
  GITHUB_GET_THE_AUTHENTICATED_USER: () => ({ login: 'octo', id: 1, name: 'Octo' }),
  GITHUB_SEARCH_COMMITS: (a) => ({ total_count: 130, incomplete_results: false, items: Array.from({ length: a.page === 1 ? 100 : 30 }, (_, i) => ({ sha: 'a' + i, commit: { author: { name: 'O', date: iso(-(i + (a.page - 1) * 100) * 9) }, message: 'Fix\n\nbody' }, repository: { id: 3, name: 'r' + i % 5, full_name: 'octo/r' } })) }),
  GITHUB_SEARCH_ISSUES_AND_PULL_REQUESTS: () => ({ total_count: 4, items: [{ title: 'x' }] }),
  GOOGLECALENDAR_EVENTS_LIST: () => ({ kind: 'calendar#events', items: [{ id: 'a', status: 'confirmed', summary: 'اجتماع', start: { dateTime: iso(1), timeZone: 'Asia/Riyadh' }, end: { dateTime: iso(2) }, hangoutLink: 'https://meet' }, { id: 'b', summary: 'إجازة', start: { date: day(1) }, end: { date: day(2) } }, { id: 'c', status: 'cancelled' }, { id: 'd', start: { dateTime: iso(5) }, end: { dateTime: iso(6) }, location: 'الرياض، حي' }] }),
  GOOGLE_SEARCH_CONSOLE_LIST_SITES: () => ({ siteEntry: [{ siteUrl: 'sc-domain:example.com', permissionLevel: 'siteOwner' }] }),
  GOOGLE_SEARCH_CONSOLE_SEARCH_ANALYTICS_QUERY: (a) => ({ rows: a.dimensions[0] === 'date' ? Array.from({ length: 50 }, (_, i) => ({ keys: [day(-55 + i)], clicks: i % 9, impressions: 100, ctr: 0.1, position: 8.2 })) : [{ keys: [a.dimensions[0] === 'page' ? 'https://example.com/a' : 'كلمة'], clicks: 9, impressions: 90 }], responseAggregationType: 'byProperty' }),
  YOUTUBE_GET_CHANNEL_STATISTICS: () => ({ items: [{ id: 'UCabcdefghijklmnopqrstuv', snippet: { title: 'قناتي' }, statistics: { viewCount: '120000', subscriberCount: '1530', videoCount: '21' } }] }),
  YOUTUBE_LIST_CHANNEL_VIDEOS: () => ({ items: [{ id: { kind: 'youtube#video', videoId: 'v1' }, snippet: { publishedAt: iso(-50), title: 'فيديو' } }] }),
  TODOIST_GET_ALL_TASKS: () => ({ tasks: [{ id: '1', content: '**مهمة** [رابط](https://x)', is_completed: false, priority: 4, due: { date: day(0), string: 'today' } }, { id: '2', content: 'ثانية', priority: 1, due: null }, { id: '3', content: 'متأخرة', priority: 1, due: { date: day(-3) } }] }),
  NOTION_SEARCH_NOTION_PAGE: () => ({ object: 'list', results: [{ object: 'page', last_edited_time: iso(-2), properties: { Name: { id: 'title', type: 'title', title: [{ plain_text: 'خطة' }, { plain_text: ' السنة' }] }, Tags: { type: 'multi_select' } } }, { object: 'database', last_edited_time: iso(-9), title: [{ plain_text: 'قاعدة' }], properties: { Name: { type: 'title', title: {} } } }] }),
  SPOTIFY_GET_RECENTLY_PLAYED_TRACKS: () => ({ items: Array.from({ length: 8 }, (_, i) => ({ track: { name: 'أغنية ' + i, duration_ms: 200000, artists: [{ name: 'فنان ' + i % 2 }], album: { images: [{ url: 'https://i.scdn.co/image/a', height: 640 }, { url: 'https://i.scdn.co/image/b', height: 300 }] } }, played_at: iso(-i / 5) })) }),
  STRIPE_LIST_CHARGES: () => ({ object: 'list', data: [{ id: 'ch_1', amount: 4999, amount_refunded: 0, currency: 'usd', created: Math.floor(now / 1000) - 60, status: 'succeeded', description: null, billing_details: { name: 'سعد' } }, { id: 'ch_2', amount: 100, currency: 'eur', created: Math.floor(now / 1000) - 90000, status: 'succeeded' }, { id: 'ch_3', amount: 9, currency: 'usd', created: Math.floor(now / 1000), status: 'failed' }], has_more: false }),
  STRAVA_LIST_ATHLETE_ACTIVITIES: () => [{ name: 'Run', distance: 5012.3, moving_time: 1500, total_elevation_gain: 22.4, start_date: iso(-1), sport_type: 'Run', type: 'Run' }, { name: 'Lift', distance: 0, moving_time: 1800, start_date: iso(-200), type: 'WeightTraining' }]
};
let failed = 0;
for (const f of fs.readdirSync(new URL('Resources/Templates/', root)).filter(f => f.endsWith('.js') && +f.slice(0, 2) > 20 && +f.slice(0, 2) < 31).sort()) for (const mode of ['full', 'wrapped', 'empty', 'off']) {
  const src = fs.readFileSync(new URL('Resources/Templates/' + f, root), 'utf8'), meta = JSON.parse(src.match(/^\/\*(\{.*\})\*\//)[1]), calls = [];
  const box = vm.createContext({ __log: () => {}, __http: () => { throw new Error('no http'); }, __service: (app, tools, args) => {
    if (!meta.services.includes(app)) return JSON.stringify({ error: 'not listed' });
    if (mode === 'off') return JSON.stringify({ error: 'not connected' });
    const t = JSON.parse(tools).find(x => REPLY[x]); if (!t) return JSON.stringify({ error: 'no such tool' }); calls.push(t);
    let data = REPLY[t](JSON.parse(args));
    if (mode === 'empty' && !/USER$|SITES$|STATISTICS$/.test(t)) data = Array.isArray(data) ? [] : Object.fromEntries(Object.entries(data).map(([k, v]) => [k, Array.isArray(v) ? [] : 0]));
    return JSON.stringify({ data: mode === 'wrapped' ? { response: data, ok: true } : data }); } });
  vm.runInContext(prelude, box); vm.runInContext(src, box);
  const options = Object.fromEntries((meta.options || []).map(o => [o.key, o.default]));
  const call = (kind, ctx) => { box.__ctx = JSON.stringify({ now, locale: 'ar', timeZone: 'Asia/Riyadh', state: {}, data: null, options, sample: false, ...ctx }); return JSON.parse(vm.runInContext(`__call('${kind}')`, box)); };
  try {
    let data = null; try { data = call('load', {}); } catch (e) { if (mode !== 'off') throw e; }
    if (calls.length > 8) throw new Error('too many calls ' + calls.length);
    for (const s of meta.sizes) { const text = JSON.stringify(call('render', { family: s, width: SIZE[s][0], height: SIZE[s][1], data, error: data ? undefined : 'gmail: not connected' })); const bad = text.match(/.{30}(NaN|undefined|Infinity|Invalid Date).{10}/); if (bad) throw new Error(s + ' ' + bad[0]); }
    if (meta.sizes.includes('live')) call('live', { family: 'live', data });
    if (mode === 'full') console.log(f, calls.length, JSON.stringify(data).slice(0, 260));
  } catch (e) { failed++; console.log(f, mode, 'FAILED', e.message); }
}
process.exit(failed ? 1 : 0);
