<div align="center">

<img src="docs/icon.png" width="112" alt="MedoWidgy icon">

# MedoWidgy

**Describe a widget in chat. An AI designs it, looks at it, fixes it, and puts it on your iPhone.**

**English** · [العربية](README.ar.md) · [📱 Examples](examples/README.md)

![iOS 26](https://img.shields.io/badge/iOS-26%2B-0E6A70) ![SwiftUI](https://img.shields.io/badge/SwiftUI-Liquid%20Glass-FFB23E) ![Templates](https://img.shields.io/badge/templates-71-0E6A70) ![MCP](https://img.shields.io/badge/MCP-2026--07--28-FFB23E) ![Languages](https://img.shields.io/badge/language-العربية%20%7C%20English-0E6A70)

</div>

![Real Madrid and Barcelona widgets in home, away and third shirt colors](docs/hero.jpg)

> ⚽️ One template, any club. Type the club's name and the widget takes its shirts, colors and patterns. Tap the little shirt on the widget to switch between the home, away and third kits.

## 📱 On your iPhone

![Home Screen, Lock Screen, Dynamic Island and Arabic](docs/phones.jpg)

## 🎨 71 templates

![All 71 templates in mixed sizes](docs/all-templates.jpg)

Nine categories: 🏟️ sports, ☀️ daily, ❤️ health, ✅ productivity, 🔌 services, 💰 money, 🌿 nature, 📚 culture and ✈️ travel. Each one is a single JavaScript file you can change by chat or by hand.

**[See every template in every size →](examples/README.md)**

### 📐 Every size

![Small, medium, large, full and Lock Screen](docs/sizes.jpg)

## 💬 How it works

![Chat, touch editor, templates and Live Activity preview](docs/app-1.jpg)

| | |
| --- | --- |
| 💬 **Chat** | Write the idea, or attach a picture. The assistant writes the widget, draws it in every size, studies its own screenshots and fixes what is wrong before you see it |
| ✨ **Enhancer** | Turns a few words into a complete request |
| ✍️ **Touch editor** | Move, resize, recolor, rename, hide or change the font of any element. Your edits stay when the assistant changes the design |
| #️⃣ **Tag** | Type `#` to pick a template or one of your widgets and ask for a change |
| 🎨 **Colors and fonts** | Colors from a photo, light and dark looks, Arabic and Latin fonts, and your own font files |
| 📦 **Share** | Send a widget to a friend as one `.widgety` file, without keys or private data |
| 🧠 **Preferences** | It remembers the style you like |

## 📡 Live Activities and Dynamic Island

![Live matches in every kit, prayer, focus and flight](docs/live.jpg)

- ⚽️ **Matches:** score, minute, possession, shots and shots on target
- 🕌 **Prayer times**, ⏱️ **focus timer**, ✈️ **flights** and 🚇 **calendar events**
- 👀 Preview every stage inside the app, and rehearse it on the real Lock Screen with sample data
- 🤖 Ask the assistant for a Live Activity of anything that has a start and an end

## 🔔 Alerts from any widget

![Notifications and the alerts screen](docs/alerts.jpg)

Pick a widget and choose what should notify you:

📈 goes above a number · 📉 goes below a number · 🟰 equals a value · 🔄 changes · 🔤 a text appears · 🆕 a new item arrives · ⏰ minutes before a time · 📶 an update fails · 🤖 or any condition you describe, written by the assistant

Times known in advance arrive on the minute. Everything else is checked when iOS refreshes the widget, about every 15 minutes.

## 🔌 Connect anything

![Connect a service, connected apps and iPhone data](docs/app-2.jpg)

Say "a widget of my Linear issues" and the assistant finds the service, connects it and shows a sign-in card if one is needed. Or do it yourself in Settings.

| Way | Examples | What you need |
| --- | --- | --- |
| 🔐 MCP server, sign-in | Notion, Linear, Todoist, Sentry, Stripe, Supabase, Canva, ClickUp, monday, PostHog | A sign-in page opens |
| 🗝️ MCP server, key | GitHub | A read-only key |
| 🌍 MCP server, open | DeepWiki, Hugging Face, Microsoft Learn, Cloudflare Docs | Nothing |
| 🧰 HTTP API | Airtable, Home Assistant, Moyasar, or any API with documentation | Its key, if it has one |
| 🔗 Data link | RSS, Google Sheets, CSV, ICS calendars, XML, JSON | The link |
| ⚡️ Shortcuts | Any app with Shortcuts actions | An automation ending with "Save Value for Widget" |
| 🧩 Composio | Gmail, Google Calendar, Spotify and hundreds more | A Composio key |
| 📲 iPhone | Health, calendar, reminders, location, battery | Your permission |

The MCP client speaks the stateless 2026-07-28 revision and falls back to the 2025 session-based ones. Sign-in is OAuth 2.1 with PKCE and automatic registration.

## 🤖 Bring your own model

- 🟢 **ChatGPT plan** through OpenAI's official sign-in
- 🔑 **API key:** Claude, OpenAI, OpenRouter, OpenCode Zen
- 🏠 **Any compatible server,** including one on your own network
- 📊 **Usage and cost:** tokens in, out and cached, per model and per day
- 🛑 **Guards** that stop a request that loops or repeats itself

<details>
<summary><b>🛠️ What the assistant can do</b></summary>

| Tool | What it does |
| --- | --- |
| `write_widget`, `edit_widget` | Write a widget or change one part of it |
| `render_widget` | Draw it in every size and look at the result |
| `recolor_widget`, `set_font` | Change colors and fonts without touching the layout |
| `read_template`, `fill_template` | Start from a template and keep its design |
| `club_info` | Find a club's shirts, colors and fixtures |
| `web_search`, `fetch_url` | Find and read a data source |
| `find_service`, `connect_service`, `service_tools`, `use_service` | Find, connect and read a service |
| `phone_data` | See a sample of the iPhone data you allowed |
| `set_alert` | Create a notification for a widget |
| `list_widgets`, `read_widget`, `publish_widget` | Manage your widgets |
| `update_preferences`, `app_guide` | Remember your style, and know the app itself |

</details>

## 🌐 Two languages, light and dark

![Light, dark, language setting and Arabic library](docs/app-3.jpg)

Arabic and English everywhere: the app, all 71 templates, the notifications and the assistant's replies. It opens in the iPhone's language and follows its light or dark look. Change both in Settings.

## 🔒 Privacy

- 🗝️ Keys live in the Keychain, tied to the host they were entered for. The model never sees them
- 👁️ Widgets only read. Tools that send, change or delete are blocked
- 🧱 A widget that reads private data can reach only its own service and a short list of image hosts
- 🚫 There is no server of ours. The app talks to the model provider and the services you choose

## 🏗️ Build it

You need a Mac with Xcode 26 or later. XcodeGen is downloaded for you if it is missing.

```bash
cp Config/Local.example.xcconfig Config/Local.xcconfig   # put your own identifiers in it
bash build.command                                       # builds an unsigned IPA into ~/Desktop/Widgety
bash test.command                                        # tests on the simulator, then builds
bash build.command showcase                              # draws the pictures of this page
```

Sign the IPA with your own Apple ID or developer account, and keep App Extensions: the extension is the widget itself. Apple Health needs a signature that allows HealthKit. Without one, steps, distance and floors come from the motion sensor.

<details>
<summary><b>🧬 How it is built</b></summary>

| Folder | What is in it |
| --- | --- |
| `Shared/` | The engine, shared by the app and the widget extension: scripts in JavaScriptCore, drawing in SwiftUI, storage, services, alerts, language |
| `App/AI/` | Model clients, the assistant's tools and instructions, usage and cost |
| `App/Services/` | MCP, API and Composio connections, sign-in and keys |
| `App/Editor/`, `App/Live/`, `App/Library/` | Touch editor, Live Activities, gallery and alerts |
| `Resources/Templates/` | One JavaScript file per template. Drop in a new file and it appears in the gallery |
| `Widget/` | The widget extension |
| `Tests/` | Tests on the simulator, and the pictures of this page |

The Xcode targets are still called `Widgety`, the project's first name.

A widget is a small script with `load(ctx)` for data and `render(ctx)` for the picture:

```js
function load() { return http.getData('https://example.com/feed.xml').items.slice(0, 3); }
function render(ctx) {
  return { background: '#14213D', content: ui.v(ctx.data.map((x, i) => ui.text(x.title, 14, { id: 'row' + i, color: 'white' })), { spacing: 8 }) };
}
```

Checks that need no Mac:

```bash
node scripts/templates.mjs         # every template, every size (--en for English, --live for real data)
node scripts/services.mjs          # service templates against realistic replies
node scripts/english.mjs           # regenerates Resources/Templates/en from scripts/templates-en.json
python3 scripts/strings.py         # every Arabic string in the code has an English translation
```

</details>

## 📝 Notes

- The pictures use sample data. Matches, scores and times in them are not real.
- Club, league, product and service names and logos belong to their owners. Club crests are not part of this repository; the pictures use plain shields.
- Fonts in `Resources/Fonts` are under the SIL Open Font License. See `OFL.txt`.
- This project is not affiliated with Apple, OpenAI, Anthropic, any club or any service named here.

<div align="center">

Made by **Medo** · ميدو

</div>
