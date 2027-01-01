# Nebu — a personal AI agent for macOS with its own pixel-art room

**English** | [Español](README.es.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Português](README.pt.md)

Nebu is a local personal agent for macOS: you talk or type to it from a floating panel (with local Whisper voice input), and it controls your Mac through its own tools (windows, files, shell, AppleScript, browser), remembers stable preferences, and lives in a pixel-art room (“su lugarcito”) where it rests, watches TV, plays, codes, eats and sleeps.

> **Status:** personal project in early public release (Apple Silicon macOS, beta). It is meant to run **on your own Mac**, with your permissions and your keys. It is not a cloud service or a web chatbot.

![Nebu animations in its room](docs/pieza-animaciones.png)

## What Nebu is (and is not)

**Nebu is a local desktop companion and personal AI agent for macOS.** It is a pixel-art alien that lives in its own little room on your screen, and also an assistant that can talk to the AI model you choose and act on your Mac with the permissions you grant.

- **It is:** open source (MIT), local-first, single-user, installed from Terminal, and powered by your own API key or a local model.
- **It is not:** a cloud service, a web chatbot, an account you sign up for, or a bot listening on the internet. There is no Nebu server and no telemetry.

## What it can do

- **Floating panel + local voice:** compact pill and expanded panel; local Whisper dictation (⌥T), hands-free mode and trackpad gesture; full-length answers in a floating card with no text clipping.
- **Its own room:** pixel-art corner room with real weather for Rancagua, Chile (Open-Meteo), animated TV, laptop, lamp with night dimming, and 15 hand-made animations (resting, eating, playing, sleeping, coding, watching TV, music, tea time, party, waving, lights on/off…). It can zoom ×2, be saved and restored.
- **An agent with hands:** screen and OCR, real mouse/keyboard events with its own cursor, AppleScript, files, clipboard, headless browser (Playwright), web search/fetch, reports, recorded routines and scheduled reminders.
- **Memory and conversations:** local deduplicated memories, summaries, conversation history and clipboard history.
- **OpenCode bridge:** turns what you dictate into a detailed prompt and sends it to OpenCode (or talks directly to an API).
- **Local by design:** all state (memory, sessions, screenshots) stays under your Nebu folder (`~/nebu` by default, configurable with `NEBU_HOME`); the panel and backend only listen on `127.0.0.1`.

## What it can connect to

- **AI providers (choose one):** OpenCode API (Go plan or pay-as-you-go), any OpenAI-compatible API (OpenAI, OpenRouter, Groq, DeepSeek, Mistral, Gemini's OpenAI-compatible endpoint, or a local server), or no key at all with OpenCode's headless free model. Offline it can fall back to Ollama if you have it installed.
- **Your Mac:** Terminal/zsh, files and folders, AppleScript, windows and menus, real mouse/keyboard events, screen capture and OCR, clipboard, local microphone/Whisper dictation, and Music/volume/Calendar/Reminders shortcuts.
- **Obsidian:** read, search, create, append and edit Markdown notes in your vault (an Obsidian vault is a local folder of `.md` files; point Nebu to it or ask it to find it). Note edits ask for confirmation by default. The included `notas-obsidian` skill documents the workflow.
- **Browser and web:** a local scriptable browser via `playwright-core`, web search and page fetching (queries go to Bing/DuckDuckGo and pages are downloaded directly).
- **Optional extras:** Telegram (if you configure a bot token/chat) and `Nebu MCP`, a local stdio MCP server that gives other AI apps Nebu's eyes and hands.

## How to use it

1. Install and start it from Terminal (see *Install and run from Terminal* below).
2. Open the panel (click the status pill or the pet) and open the **Control Center (⚙️)** to paste your API key and choose language, model and plan.
3. Type a request, or hold **⌥T** (or click the microphone) to dictate with local Whisper.
4. When a dangerous action needs confirmation, Nebu shows a confirm pill: **Tab/Enter/click = approve**, **Esc = cancel**. Read-only mode and confirmation are in the Control Center.
5. Ask naturally, for example: *“summarize what is on my screen”*, *“organize my Downloads folder”*, *“make a report about X on my Desktop”*, *“remember that I prefer 24-hour time”*.

## Commands and shortcuts

### Panel shortcuts
- **⌥T** hold to talk (push-to-talk); click the mic to start/stop dictation.
- **⌥S** look at my screen (read-only screenshot question); **⌥W** ask about the current window (read-only).
- **⌥N** show/hide Nebu; **⌥P** pause/resume the current task; **double Esc** stop.
- Click the pet to cycle its effort form; triple-click for party mode; drag it to a screen edge to dock it. You can attach files/images by dropping them on the panel.

### Chat commands (write in the panel)
- Talk naturally in English or your language; replies default to your `language` setting (English in the example config).
- Fun local commands handled without calling the model: `nebu baila`, `nebu corre`, `nebu vuela`, `nebu rey`.
- `modo turbo` (fast, no tools) and `modo trabajar` / `modo normal` (full tools again).
- Built-in Spanish quick shortcuts include `¿qué hora es?`, `silencio`, `volumen 40`, `pon música`, `pausa`, `¿qué tengo en el calendario hoy?`, `mis recordatorios`, `resume el portapapeles`, `abre el portapapeles`. Free-form requests work in any supported language through the agent.

### Terminal commands (from the cloned folder, usually `~/nebu`)
- `./scripts/instalar.sh` — check requirements, install dependency, build helper + app, and start the panel. Add `--login` to also create the `/Applications` shortcut and start at login.
- `./scripts/start-panel.sh` / `./scripts/stop-panel.sh` — start or stop the panel.
- `./scripts/self-test.sh` — backend self-check (development; run with `NEBU_DEBUG=1`).
- `./scripts/nebu-backup.sh backup` — encrypted local backup; also supports `verify` and `restore`.

## Languages

- **Agent responses:** default **English**, and it can reply in Spanish, French, Italian, Portuguese, German, or **Chilean Spanish (`es-CL`, optional)** depending on `language` in `config.json` (and switches to the language you write in). Whisper transcription follows the same setting.
- **This README:** English (default), Español, Français, Italiano, Português.
- **Panel UI:** currently Spanish; full UI localization is on the roadmap.

## Does Nebu steal my data? (privacy in plain words)

**No telemetry, no analytics, no maintainer server.** Nebu does not send your information to the project author, and there is no tracking code. Everything it saves stays on your Mac unless you or the model you configure ask it to go online.

- **Where your data lives:** memory, conversations, screenshots, attachments, clipboard history, logs and encrypted backups stay in your Nebu folder (`~/nebu` by default, or `NEBU_HOME`) with owner-only permissions (600/700). Your API key is stored in the macOS Keychain, not in `config.json`.
- **Network exposure:** the panel (`127.0.0.1:47820`) and backend (`127.0.0.1:47821`) only listen on loopback, are not reachable from the internet/LAN, and reject browser-origin requests (CSRF/DNS-rebinding protection). Test/debug endpoints exist only when started with `NEBU_DEBUG=1`.
- **What leaves your Mac, and only when needed:**
  - Text you type or dictate, and screenshots/files/clipboard content you ask Nebu to inspect, are sent to the **AI provider you configure** (OpenCode by default, or your own OpenAI-compatible endpoint; with a local Ollama model they stay local). That provider's privacy policy applies.
  - Web searches go to Bing/DuckDuckGo and pages you ask it to open are fetched directly.
  - If you enable Telegram, those messages go through Telegram's API.
  - The room's weather widget asks Open-Meteo for Rancagua's weather.
- **Safety controls:** confirmation before dangerous actions by default (`confirm_dangerous: true`: `shell`, `write_file`, `move_file`, `trash`, `opencode_send`, `applescript`, routines), read-only mode, prompt-injection defenses that block dangerous tools until you confirm, API keys/tokens excluded from clipboard history, encrypted backups (**keep `~/.nebu-backup.key` safe outside the Mac**; without it backups cannot be restored).
- **Honest limits:** Nebu is powerful by design — it can run commands and control your Mac with your user permissions. Treat it like code you choose to run: keep backups, use read-only mode when unsure, and avoid installing untrusted third-party skills. No software is 100% secure. See [`SECURITY.md`](SECURITY.md) for the threat model.

## Requirements

- macOS 14+ on Apple Silicon (tested on macOS 27, M1, 1280×800).
- Node.js ≥ 20 (only dependency: `playwright-core`, pinned in `package-lock.json`).
- Xcode command line tools (`swiftc`) to build the panel and native helper.
- macOS permissions on demand: Accessibility, Screen Recording, Microphone, Input Monitoring, Automation.
- An AI provider: OpenCode API key (Go plan or pay-as-you-go), **or any OpenAI-compatible API** (see below), **or** OpenCode headless with no key, **or** local Ollama when offline.

## API key: which providers work?

Nebu supports three modes:

1. **OpenCode API (default):** create a key at OpenCode Console → API keys and paste it in the panel’s Control Center (⚙️). It is stored in the macOS Keychain. Choose plan “Go” (monthly quota) or “Pay as you go” (balance).
2. **Any OpenAI-compatible provider:** set `api_base` and `model` in `config.json` (or `POST /config`) and store the key in the Keychain with the same Control Center (or `POST /config {"apiKey":"…"}`). Examples: OpenAI (`https://api.openai.com/v1`), OpenRouter (`https://openrouter.ai/api/v1`), Groq, DeepSeek, Mistral, Gemini’s OpenAI-compatible endpoint, or a local server (`http://localhost:…/v1`). The provider must support `/chat/completions` with tools and streaming (most do). Anthropic’s native API is not OpenAI-compatible; use a gateway/proxy or OpenCode.
3. **No key:** Nebu uses OpenCode’s headless free model (`opencode/muse-ember-1.1-free`) through the local `opencode` CLI; offline it falls back to Ollama if installed.

```json
{ "language": "en", "api_base": "https://api.openai.com/v1", "model": "gpt-4.1-mini", "plan": "payg", "confirm_dangerous": true }
```

## Install and run from Terminal (recommended)

No DMG and no Apple Developer account are needed: Nebu runs locally from the cloned folder.

```bash
git clone https://github.com/cholitobenja/nebu.git ~/nebu
cd ~/nebu
./scripts/instalar.sh
```

`instalar.sh` checks Node 20+ and Swift, runs `npm ci` if needed, creates `config.json` (600) from `config.example.json`, builds the helper and `Nebu.app`, and starts the panel. Use `./scripts/instalar.sh --login` to also add the `/Applications` shortcut and start Nebu at login.

- Configure your API key (and model/plan) in the panel's **Control Center (⚙️)**; the key goes to the macOS Keychain.
- `config.example.json` enables `"confirm_dangerous": true` and sets `"language": "en"`.
- To run the tests in development: `NEBU_DEBUG=1 ./scripts/start-panel.sh` (the backend inherits debug mode; otherwise self-test/debug endpoints return 404).

Manual steps (equivalent): `npm ci && cp config.example.json config.json && chmod 600 config.json && ./scripts/build-helper.sh && ./scripts/build-panel.sh && ./scripts/start-panel.sh`.

## Project layout

```
panel/              macOS app (Swift/AppKit): floating panel, voice, pixel-art room, local HTTP
agent/              Node backend (server.mjs): agent loop, tools, memory, security
helper/             Native helper: typing/keyboard/window control (AX) and screenshots
mcp/                MCP stdio server (Nebu MCP): eyes and hands for AI apps
nebu/               Nebu pixel-art assets and animations
scripts/            Build, install, tests, backups and public export
```

## Tests

Start Nebu with `NEBU_DEBUG=1 ./scripts/start-panel.sh` first.

```bash
./scripts/self-test.sh              # backend self-check
./scripts/ui-test.sh                # panel UI tests (38)
python3 scripts/lugarcito-test.py   # room interactions
python3 scripts/seguridad-test.py   # security + chaos QA (isolated staging backend)
./scripts/smoke.sh                  # MCP protocol smoke test
```

## Known limitations

- macOS Apple Silicon only (uses AppKit, Quartz, Accessibility, AppleScript).
- Single local user: there is no login, accounts or sync. Any process running as your user can read your files (that is why state files are 600/700 and you should not install untrusted skills/plugins in the same account).
- The agent has powerful tools (`shell`, `write_file`, `opencode_send`, real clicks). Treat it as code running with your permissions. Read-only mode, confirmation before acting and injection guards reduce risk but no AI system is 100 % immune.
- Panel UI is still Spanish-only; agent replies and docs are multilingual (English default).
- Backups are local and encrypted; you must keep `~/.nebu-backup.key` somewhere safe (e.g. your password manager or another device).
- **License:** MIT (see [`LICENSE`](LICENSE)); all visual assets are original (see [`ASSETS.md`](ASSETS.md)). Third-party software dependencies keep their own licenses.

## Reporting security issues

Read [`SECURITY.md`](SECURITY.md). Please do not open a public issue with exploit details; use GitHub’s private vulnerability reporting or contact the maintainer privately.
