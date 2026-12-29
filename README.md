# Pulse Island Open

**[Try the live demo](https://andyno996.github.io/pulse-island-open/?lang=en)** · Explore fictional tasks in your browser. No download or sign-in required.

[简体中文](README.zh-CN.md) · v0.3.0 · [MIT](LICENSE)

See which Codex sessions are running, asking for input or waiting for you to read a result. A compact AppKit panel sits at the top of a Mac display. A companion web board adds search, favorites and filters. Both clients support English and Simplified Chinese.

**[Download for Mac](https://github.com/AndyNo996/pulse-island-open/releases/download/v0.3.0/Pulse-Island-Open-macOS.zip)** · One app for Intel and Apple silicon, including MacBook Air models without a notch.

![Simulated MacBook Air without a notch showing the compact pill, unread results and details](docs/air-en.png)

![One unread manual result and two schedules in a single conversation](docs/en.png)

## Try it without personal data

Open [web/index.html](web/index.html) directly from the downloaded folder. This runs fictional tasks locally. Switch languages in the header. Choose **Unread** and then **Completed** to see only finished results you haven't opened.

Search for **comet** in the English demo. The archive has one manual turn and two scheduled tasks. Choose **Scheduled** to see the two plans, sorted by their next planned run.

For a portable HTML demo, run `python3 tools/make_preview.py` and open `dist/preview.html`. The export disables network connections.

## Run on macOS

Extract the archive and open **Pulse Island Open.app**. On a laptop without a notch, the pill floats just below the menu bar so the menus remain clickable. On a notched display, the counters flank the camera. Right-click the panel for settings. Quit any previous open edition and its standalone web service before upgrading.

| Environment | Requirement |
| --- | --- |
| Intel Mac | 64-bit x86_64, built for macOS Catalina 10.15 or later |
| Apple silicon | arm64, built for macOS Big Sur 11 or later |
| Offline preview | Double-click **Offline Demo.command** for fictional tasks. No Python or Codex required |
| Live tasks | Python 3.9+ and compatible local Codex records. **Open Preview.command** temporarily places the live panel below the menu bar |
| Start at login | macOS 13 or later, off by default |

These targets apply to Pulse. Installing a Codex client, opening a conversation and receiving read receipts depend on that client and its local data. Both slices ran on Apple silicon, with Rosetta for Intel. The display tests simulate a notch-free laptop. Physical Intel hardware and older macOS releases have not been tested.

The app is ad hoc signed and has no Apple notarization. macOS may block it. To build locally, use recent Xcode command line tools that target both architectures.

```sh
./build-mac.sh
open "dist/Pulse Island Open.app" --args --demo
```

The demo uses in-memory preferences. It won't contact Codex, register a login item or start the web service. Quit the demo from Settings before switching modes. Open the app normally to monitor local sessions. Add `--preview` to place the panel below the menu bar instead of at the notch.

- Hover or click to see a glance. Click **Full board** to inspect more tasks.
- Blue dots show unread receipts. A thread can be running and still have an unread result. The counters overlap.
- Opening details in Pulse leaves the receipt alone. **Open Codex** passes the thread link to the OS. A web fallback is available.
- Right-click for language, hover delay and level, title hiding, destination, display placement and optional launch at login. Login changes require a user click and may need macOS approval.
- Use **All displays** for one panel per extended desktop. The default prefers the built-in screen and follows the primary display when the laptop lid closes.

## Web board

```sh
python3 -B server.py --open
```

The web service listens at [127.0.0.1:49481](http://127.0.0.1:49481/). The app also starts this service on demand. It stops only a service it started. For a separate web-only instance, choose another port with `--port`. Use `--redact` to omit titles for every client of that instance. Append `?lang=en` or `?lang=zh` to set the UI language.

![Web board with manual, scheduled and unread tasks](docs/board-en.png)

## One conversation, multiple tasks

The most recent manual turn and each enabled schedule have independent rows. A scheduled check leaves the manual timestamp alone. **Turn ended** means the manual turn finished. Check the original conversation for the outcome.

**Scheduled** includes plans across dates. A plan that starts running also appears in **Running**. A request for input appears under **Needs input**. Each row counts once in **All**. Opening a web detail selects that row. **Open Codex** takes you back to the parent conversation.

The unread badge counts a conversation once. Pulse puts its dot on the first unread turn's schedule if it can identify one, otherwise on the main row or the most recently updated schedule. Viewing a row leaves the receipt unchanged.

## How to interpret the data

The clients poll about every five seconds. Unread counts reflect local Codex receipts, one per thread. They are independent of execution status. Completed results come first in the default unread list. The date filter retains earlier unread, running and input-needed tasks. A missing receipt is unknown. When the database has no compatible receipt table, the client shows that unread data is unavailable.

These local files can change between Codex releases. Results can lag or differ from the desktop sidebar. A finished turn does not guarantee success. Activity bars count observed events in each minute. Live sessions with no measurable step total have no percentage. Demo percentages are synthetic.

See [Data and privacy](docs/DATA.md) for schema assumptions, limitations and a read-only verification recipe. This is an independent community project.

## Tests

```sh
python3 -B -m unittest discover -s tests
./tools/test-mac.sh
```

The first command uses only synthetic data and temporary loopback ports. The second requires an active macOS desktop and exercises the panel off screen. It writes preview images under `dist/snapshots`. Do not commit local logs, databases, live screenshots or generated builds.

