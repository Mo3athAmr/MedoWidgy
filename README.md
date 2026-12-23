<div align="center">

<img src="docs/icon.png" width="112" alt="MedoWidgy icon">

# MedoWidgy

**Describe a widget in chat. An AI designs it, looks at it, fixes it, and puts it on your iPhone.**

**English** · [العربية](README.ar.md) · [📲 Install](#-install) · [📱 Examples](examples/README.md)

[![Release](https://img.shields.io/github/v/release/Mo3athAmr/MedoWidgy?color=0E6A70)](https://github.com/Mo3athAmr/MedoWidgy/releases/latest) [![License: MIT](https://img.shields.io/badge/license-MIT-0E6A70)](LICENSE) ![iOS 26](https://img.shields.io/badge/iOS-26%2B-0E6A70) ![SwiftUI](https://img.shields.io/badge/SwiftUI-Liquid%20Glass-FFB23E) ![Templates](https://img.shields.io/badge/templates-71-0E6A70) ![MCP](https://img.shields.io/badge/MCP-2026--07--28-FFB23E) ![Languages](https://img.shields.io/badge/language-العربية%20%7C%20English-0E6A70)

</div>

![Real Madrid and Barcelona widgets in home, away and third shirt colors](docs/hero.jpg)

> ⚽️ One template, any club. Type the club's name and the widget takes its shirts, colors and patterns. Tap the little shirt on the widget to switch between the home, away and third kits.

## 📱 On your iPhone

![Home Screen, Lock Screen, Dynamic Island and Arabic](docs/phones.jpg)

## 📲 Install

**[⬇️ Download the IPA from the latest release](https://github.com/Mo3athAmr/MedoWidgy/releases/latest)**

You need an iPhone on iOS 26 or later, a computer for the first setup and an Apple Account. MedoWidgy is not on the App Store, so you sign the file with your own account. Pick one way:

| Way | Computer | Best for |
| --- | --- | --- |
| 🟢 [AltStore Classic](#-altstore-classic) | Mac or Windows | Most people. Renews the app by itself over Wi-Fi |
| 🔵 [Sideloadly](#-sideloadly) | Mac or Windows | Installing by cable, with nothing extra on the phone |
| 🟣 [SideStore](#-sidestore) | Only the first time | Renewing later without a computer |
| 🛠️ [Xcode](#-xcode) | Mac | Signing it on your Mac from the source code |

> [!IMPORTANT]
> With a free Apple Account, Apple lets an app run for **7 days** before you renew it, allows **3 sideloaded apps** at a time and **10 App IDs** a week. MedoWidgy uses 1 app and 2 App IDs, because the widget is an extension with its own ID. With a paid developer account the app runs for a year.
>
> If a tool asks about app extensions, choose **Keep App Extensions**. Without them the app opens but there are no widgets.

### 🟢 AltStore Classic

**On the computer**

1. Download AltServer from [altstore.io](https://altstore.io). On a Mac, copy it to Applications and open it: its icon appears in the menu bar. On Windows, install iTunes first, run the AltServer setup, then open AltServer as administrator.
2. Connect the iPhone with a cable, unlock it and tap **Trust**.
3. Turn on Wi-Fi sync, so the app can renew itself later. On a Mac: Finder → your iPhone → **Show this iPhone when on Wi-Fi**. On Windows: the same option in iTunes.
4. Click the AltServer icon → **Install AltStore** → your iPhone, and sign in with your Apple Account.

**On the iPhone**

5. Settings → General → **VPN & Device Management** → your account → **Trust**.
6. Settings → Privacy & Security → **Developer Mode** → on. The iPhone restarts.
7. Open [the latest release](https://github.com/Mo3athAmr/MedoWidgy/releases/latest) in Safari and download `MedoWidgy-1.9.1.ipa`.
8. Open AltStore → **My Apps** → **+** → choose the file. Keep AltServer running on the computer, on the same Wi-Fi or by cable.

**Every week:** AltStore renews the app in the background when AltServer is running on the same Wi-Fi. To do it by hand: My Apps → **Refresh All**.

### 🔵 Sideloadly

1. Install [Sideloadly](https://sideloadly.io) on your Mac or Windows PC and download the IPA to the computer.
2. Connect the iPhone with a cable, unlock it and tap **Trust**.
3. Drag the IPA into Sideloadly, choose your iPhone, type your Apple Account and press **Start**.
4. On the iPhone, trust your account and turn on Developer Mode, as in steps 5 and 6 above.
5. Within 7 days, do it again with the same file and the same account, or turn on automatic refresh in Sideloadly. Don't delete the app first, or you lose your widgets.

### 🟣 SideStore

1. On the iPhone, install **LocalDevVPN** from the App Store.
2. On the computer, open [iloader](https://github.com/nab138/iloader), connect the iPhone, sign in and choose **Install SideStore (Stable)**.
3. On the iPhone, trust your account and turn on Developer Mode, as in steps 5 and 6 above.
4. Open LocalDevVPN and tap **Connect**, then open SideStore and sign in with the same account.
5. In SideStore: **My Apps** → **+** → choose the IPA.

Renew from the phone itself, with LocalDevVPN connected. After an iOS update you may need the computer again for a new pairing file. The [SideStore guide](https://docs.sidestore.io/docs/installation/install) has the details.

### 🛠️ Xcode

You need a Mac with Xcode 26 or later.

1. Get the code and create your settings file:
   ```bash
   git clone https://github.com/Mo3athAmr/MedoWidgy.git && cd MedoWidgy
   cp Config/Local.example.xcconfig Config/Local.xcconfig
   ```
2. In `Config/Local.xcconfig`, change both lines to an identifier of your own, such as `com.yourname.widgy` and `group.com.yourname.widgy`.
3. Run `bash build.command`. It creates `Widgety.xcodeproj` and also saves an IPA in `Desktop/Widgety`, which you can use with any way above.
4. Open the project. Xcode → Settings → **Accounts**: add your Apple Account.
5. Select the project → **Signing & Capabilities**, and choose your team for both targets: `Widgety` and `WidgetyWidget`.
6. Connect the iPhone, turn on Developer Mode, choose it at the top of the window and press **Run**.

### ✅ After installing

1. Open MedoWidgy → **Settings** and sign in with your ChatGPT plan or add an API key. The templates work without one.
2. Hold an empty spot on the Home Screen → **Edit** → **Add Widget** → **MedoWidgy** → pick a size.
3. Hold the new widget → **Edit Widget** and choose your design.

**To update,** install the new IPA over the old app, the same way and with the same account. Your widgets stay.

<details>
<summary><b>🩹 If something goes wrong</b></summary>

| Problem | What to do |
| --- | --- |
| AltStore can't find the server or the device | Open AltServer, connect the cable, unlock the iPhone and check both are on the same Wi-Fi |
| "Your account information was entered incorrectly" though it is right | Install AltStore again from AltServer on the computer, then sign in once more |
| The app doesn't open: untrusted developer | Settings → General → VPN & Device Management → Trust |
| The app stopped opening after a week | The signature expired. Renew it, and don't delete it |
| Maximum number of App IDs | Wait until older ones expire. Each lasts 7 days |
| MedoWidgy isn't in the widget list | Open the app once and restart the iPhone. If it is still missing, the extension was removed while signing: install again and keep it |
| Steps show but not Apple Health | Your signature doesn't allow HealthKit. Steps, distance and floors come from the motion sensor instead |

</details>

AltStore PAL and TestFlight are not available for this app. Avoid websites that sign IPA files with a shared certificate: it can be revoked at any time and the file they give you may be changed.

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

To put it on your iPhone, see [Install](#-install). Apple Health needs a signature that allows HealthKit. Without one, steps, distance and floors come from the motion sensor.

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

## 📄 License

[MIT](LICENSE). Use it, change it and share it, and keep the copyright line. The fonts keep their own license, and the names and logos mentioned here belong to their owners.

<div align="center">

Made by **Medo** · ميدو

</div>
