# Widgety · ويدجتي

**Describe a widget in chat. An AI designs it, looks at it, fixes it, and puts it on your iPhone.**

An iPhone app (iOS 26, SwiftUI, Liquid Glass) where an assistant makes real Home Screen widgets, Lock Screen widgets and Live Activities. Arabic and English, right to left and left to right.

[العربية](#بالعربي)

![Twelve of the ready-made widgets](docs/widgets.jpg)

## What it does

- **Widgets from words.** The assistant writes the widget, renders it at every size, checks its own screenshots and publishes it.
- **71 ready-made templates** in nine categories: health, sports, daily, productivity, services, money, nature, culture and travel.
- **Any data source.** MCP servers, any HTTP API, RSS, Google Sheets, CSV, ICS calendars, values from Shortcuts, Composio, and the iPhone's own health, calendar, reminders and location. Reading only.
- **Alerts.** Get a notification when a number passes a limit, a text changes, a new item arrives, minutes before a time, or on any condition the assistant writes.
- **Edit by hand.** Move, resize, recolor and rename any element with your finger. Your edits stay when the assistant changes the design.
- **Live Activities** for matches, prayer times, timers and more, with a preview of every stage.
- **Your own model.** Claude, OpenAI, OpenRouter, a local server or any compatible API, or your ChatGPT plan through OpenAI's official sign-in.

## Connecting a service

Ask in chat ("a widget of my Linear issues"), or open Settings, Connected Apps.

| Way | Examples | What you need |
| --- | --- | --- |
| MCP server, sign-in | Notion, Linear, Sentry, Todoist | Nothing: a sign-in page opens |
| MCP server, key | GitHub | A read-only key |
| MCP server, open | DeepWiki, Hugging Face, Microsoft Learn | Nothing |
| HTTP API | Airtable, Home Assistant, Moyasar, or any API with documentation | Its key, if it has one |
| Data link | RSS, Google Sheets, CSV, ICS, XML, JSON | The link |
| Shortcuts | Any app with Shortcuts actions | An automation ending with "Save Value for Widget" |
| Composio | Gmail, Google Calendar, Spotify and hundreds more | A Composio key |

The MCP client speaks the stateless 2026-07-28 revision and falls back to the 2025 session-based ones.

## Privacy

- Keys live in the Keychain, tied to the host they were entered for. The model never sees them.
- Widgets only read. Tools that send, change or delete are blocked.
- A widget that reads private data can reach only its own service and a short list of image hosts.
- There is no server of ours. The app talks to the model provider and the services you choose.

## Build

You need a Mac with Xcode 26 or later. XcodeGen is downloaded for you if it is missing.

```bash
cp Config/Local.example.xcconfig Config/Local.xcconfig   # put your own identifiers in it
bash build.command                                       # builds an unsigned IPA into ~/Desktop/Widgety
bash test.command                                        # tests on the simulator, then builds
```

Sign the IPA with your own Apple ID or developer account, and keep App Extensions: the extension is the widget itself. Apple Health needs a signature that allows HealthKit; without one, steps, distance and floors come from the motion sensor.

## How it is built

| Folder | What is in it |
| --- | --- |
| `Shared/` | The engine, shared by the app and the widget extension: scripts in JavaScriptCore, drawing in SwiftUI, storage, services, alerts, language |
| `App/AI/` | Model clients, the assistant's tools and instructions, usage and cost |
| `App/Services/` | MCP, API and Composio connections, sign-in and keys |
| `App/Editor/`, `App/Live/`, `App/Library/` | Touch editor, Live Activities, gallery and alerts |
| `Resources/Templates/` | One JavaScript file per template. Drop in a new file and it appears in the gallery |
| `Widget/` | The widget extension |

A widget is a small script with `load(ctx)` for data and `render(ctx)` for the picture:

```js
function load() { return http.getData('https://example.com/feed.xml').items.slice(0, 3); }
function render(ctx) {
  return { background: '#14213D', content: ui.v(ctx.data.map((x, i) => ui.text(x.title, 14, { id: 'row' + i, color: 'white' })), { spacing: 8 }) };
}
```

### Checks without a Mac

```bash
node scripts/templates.mjs         # every template, every size (--en for English, --live for real data)
node scripts/services.mjs          # service templates against realistic replies
node scripts/english.mjs           # regenerates Resources/Templates/en from scripts/templates-en.json
python3 scripts/strings.py         # every Arabic string in the code has an English translation
```

## Notes

- Club, league, product and service names and logos belong to their owners. They are loaded from public sources at run time and are not part of this repository.
- Fonts in `Resources/Fonts` are under the SIL Open Font License. See `OFL.txt`.
- This project is not affiliated with Apple, OpenAI, Anthropic or any service named here.

---

<div dir="rtl">

## بالعربي

**اطلب ويدجت بكلامك، والمساعد يصممه ويشوفه ويصلحه ويحطه على آيفونك.**

تطبيق آيفون (iOS 26 بتصميم Liquid Glass) يسوي ويدجت للشاشة الرئيسية وشاشة القفل ونشاط حي، بالعربي والإنجليزي.

- **71 قالب جاهز** في تسع فئات، وكلها تتعدل بالكلام أو بيدك.
- **أي مصدر بيانات:** خوادم MCP، وأي API، وRSS، وGoogle Sheets، وتقويمات ICS، والاختصارات، وكومبوسيو، وصحتك وتقويمك وتذكيراتك من الآيفون. قراءة فقط.
- **إشعارات:** يجيك تنبيه لما يصير أي شي تحدده في أي ويدجت.
- **موديلك أنت:** Claude أو OpenAI أو OpenRouter أو أي مزود متوافق، أو باقة ChatGPT.
- **الخصوصية:** المفاتيح في Keychain والموديل ما يشوفها، والويدجت اللي يقرأ بياناتك ما يوصل لأي موقع ثاني.

**للبناء:** انسخ `Config/Local.example.xcconfig` باسم `Config/Local.xcconfig` وحط معرّفاتك، ثم شغّل `bash build.command` على ماك فيه Xcode 26 أو أحدث. الناتج ملف IPA غير موقّع، وقّعه بحسابك مع إبقاء App Extensions.

</div>
