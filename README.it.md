# Nebu — un agente personale IA per macOS con la sua stanza in pixel-art

[English](README.md) | [Español](README.es.md) | [Français](README.fr.md) | **Italiano** | [Português](README.pt.md)

Nebu è un agente personale locale per macOS: gli parli o scrivi da un pannello flottante (con voce locale Whisper), controlla il tuo Mac con strumenti propri (finestre, file, terminale, AppleScript, browser), ricorda preferenze stabili e vive in una stanza pixel-art («su lugarcito») dove riposa, guarda la TV, gioca, programma, mangia e dorme.

> **Stato:** progetto personale in prima release pubblica (macOS Apple Silicon, beta). È pensato per girare **sul tuo Mac**, con i tuoi permessi e le tue chiavi. Non è un servizio cloud né un chatbot web.

![Animazioni di Nebu nella sua stanza](docs/pieza-animaciones.png)

## Cos’è Nebu (e cosa non è)

**Nebu è un compagno desktop locale e un agente personale IA per macOS.** È un alien pixel-art che vive nella sua stanzetta sullo schermo e anche un assistente che parla con il modello IA che scegli e agisce sul tuo Mac con i permessi che gli concedi.

- **È:** open source (MIT), local-first, per un solo utente, si installa dal Terminale e funziona con la tua API key o un modello locale.
- **Non è:** un servizio cloud, un chatbot web, un account a cui registrarsi né un bot in ascolto su internet. Non ci sono server Nebu né telemetria.

## Cosa sa fare

- **Pannello flottante + voce locale:** pillola compatta e pannello esteso; dettatura Whisper locale (⌥T), mani libere e gesto del trackpad; risposte complete in una scheda flottante senza testo tagliato.
- **La sua stanza:** angolo pixel-art con meteo reale di Rancagua (Cile, Open-Meteo), TV animata, portatile, lampada con penombra e 15 animazioni fatte a mano (riposo, cibo, gioco, sonno, programmazione, TV, musica, merenda, festa, saluto, luci…). Zoom ×2, salvataggio e ripristino.
- **Un agente con le mani:** schermo e OCR, mouse/tastiera reali con cursore proprio, AppleScript, file, appunti, browser headless (Playwright), ricerca/lettura web, report, routine registrate e promemoria programmati.
- **Memoria e conversazioni:** ricordi locali deduplicati, riepiloghi, cronologia di conversazioni e appunti.
- **Ponte OpenCode:** trasforma ciò che detti in un prompt dettagliato e lo invia a OpenCode (oppure parla direttamente con un’API).
- **Locale per design:** tutto lo stato (memoria, sessioni, catture) resta nella tua cartella Nebu (`~/nebu` di default, configurabile con `NEBU_HOME`); pannello e backend ascoltano solo su `127.0.0.1`.

## A cosa può connettersi

- **Provider IA (scegline uno):** API OpenCode (piano Go o pagamento a consumo), qualsiasi API compatibile OpenAI (OpenAI, OpenRouter, Groq, DeepSeek, Mistral, endpoint compatibile Gemini o server locale), oppure senza chiave con il modello gratuito OpenCode headless. Offline può ripiegare su Ollama se installato.
- **Il tuo Mac:** Terminale/zsh, file e cartelle, AppleScript, finestre e menu, mouse/tastiera reali, cattura schermo e OCR, appunti, microfono/dettatura locale Whisper e scorciatoie Musica/volume/Calendario/Promemoria.
- **Obsidian:** legge, cerca, crea, aggiunge e modifica note Markdown nel tuo vault (un vault Obsidian è una cartella locale di file `.md`; indicagli il percorso o chiedigli di trovarlo). Le modifiche chiedono conferma di default. La skill inclusa `notas-obsidian` documenta il flusso.
- **Browser e web:** browser locale automatizzabile con `playwright-core`, ricerca web e download di pagine (le query vanno a Bing/DuckDuckGo e le pagine vengono scaricate direttamente).
- **Extra opzionali:** Telegram (se configuri token/chat del bot) e `Nebu MCP`, server MCP locale stdio che dà agli altri software IA gli occhi e le mani di Nebu.

## Come si usa

1. Installalo e avvialo dal Terminale (vedi *Installare ed eseguire dal Terminale* sotto).
2. Apri il pannello (clic sulla pillola o sulla mascotte) e apri il **Centro di controllo (⚙️)** per incollare la API key e scegliere lingua, modello e piano.
3. Scrivi una richiesta, oppure tieni premuto **⌥T** (o clicca il microfono) per dettare con Whisper locale.
4. Se un’azione pericolosa richiede conferma, Nebu mostra una pillola: **Tab/Invio/clic = approva**, **Esc = annulla**. La modalità sola lettura e la conferma sono nel Centro di controllo.
5. Chiedi in modo naturale, per esempio: «riassumi cosa c’è sullo schermo», «ordina la cartella Download», «fai un report su X nella Scrivania», «ricorda che preferisco l’orario 24 ore».

## Comandi e scorciatoie

### Scorciatoie del pannello
- **⌥T** tieni premuto per parlare (push-to-talk); clic sul microfono per avviare/fermare la dettatura.
- **⌥S** guarda il mio schermo (domanda in sola lettura); **⌥W** parla della finestra attiva (sola lettura).
- **⌥N** mostra/nascondi Nebu; **⌥P** pausa/riprendi l’attività; **doppio Esc** ferma.
- Clic sulla mascotte per cambiare la sua forma di impegno; triplo clic per la modalità festa; trascinala verso un bordo per ancorarla. Puoi allegare file/immagini trascinandoli sul pannello.

### Comandi della chat (scrivi nel pannello)
- Parla naturalmente in inglese o nella tua lingua; risponde nella lingua impostata in `language` (inglese nell’esempio).
- Comandi locali divertenti senza chiamare il modello: `nebu baila`, `nebu corre`, `nebu vuela`, `nebu rey`.
- `modo turbo` (rapido, senza strumenti) e `modo trabajar` / `modo normal` (tutti gli strumenti).
- Scorciatoie rapide integrate in spagnolo: `¿qué hora es?`, `silencio`, `volumen 40`, `pon música`, `pausa`, `¿qué tengo en el calendario hoy?`, `mis recordatorios`, `resume el portapapeles`, `abre el portapapeles`. Le richieste libere funzionano in qualsiasi lingua supportata dall’agente.

### Comandi da Terminale (dalla cartella clonata, di solito `~/nebu`)
- `./scripts/instalar.sh` — controlla i requisiti, installa la dipendenza, compila helper + app e avvia il pannello. Aggiungi `--login` per creare il collegamento in `/Applications` e avviare al login.
- `./scripts/start-panel.sh` / `./scripts/stop-panel.sh` — avvia o ferma il pannello.
- `./scripts/self-test.sh` — autotest del backend (sviluppo; usare con `NEBU_DEBUG=1`).
- `./scripts/nebu-backup.sh backup` — backup locale cifrato; supporta anche `verify` e `restore`.

## Lingue

- **Risposte dell’agente:** **inglese di default**; risponde anche in spagnolo, francese, italiano, portoghese, tedesco o **spagnolo cileno (`es-CL`, opzionale)** in base a `language` in `config.json` (e si adatta alla lingua in cui scrivi). La trascrizione Whisper segue la stessa impostazione.
- **Questo README:** English (default), Español, Français, Italiano, Português.
- **Interfaccia del pannello:** per ora in spagnolo; la localizzazione completa è in programma.

## Nebu ruba i miei dati? (privacy in parole semplici)

**Nessuna telemetria, nessuna analisi, nessun server del manutentore.** Nebu non invia le tue informazioni all’autore del progetto e non contiene codice di tracciamento. Tutto ciò che salva resta sul tuo Mac, a meno che tu o il modello configurato non chiediate di andare online.

- **Dove vivono i tuoi dati:** memoria, conversazioni, schermate, allegati, cronologia degli appunti, log e backup cifrati restano nella cartella Nebu (`~/nebu` di default, o `NEBU_HOME`) con permessi solo per il proprietario (600/700). La API key è nel Portachiavi di macOS, non in `config.json`.
- **Esposizione di rete:** pannello (`127.0.0.1:47820`) e backend (`127.0.0.1:47821`) ascoltano solo su loopback, non sono raggiungibili da internet/LAN e rifiutano richieste di origine browser (protezione CSRF/DNS-rebinding). Gli endpoint di test/debug esistono solo con `NEBU_DEBUG=1`.
- **Cosa esce dal tuo Mac, e solo quando serve:**
  - Il testo scritto/dettato e schermate/file/appunti che chiedi a Nebu di esaminare vengono inviati al **provider IA che configuri** (OpenCode di default, o il tuo endpoint compatibile OpenAI; con Ollama locale restano locali). Si applica la privacy policy di quel provider.
  - Le ricerche web passano da Bing/DuckDuckGo e le pagine richieste vengono scaricate direttamente.
  - Se attivi Telegram, quei messaggi passano dall’API di Telegram.
  - Il widget meteo della stanza interroga Open-Meteo per Rancagua.
- **Controlli di sicurezza:** conferma prima delle azioni pericolose di default (`confirm_dangerous: true`: `shell`, `write_file`, `move_file`, `trash`, `opencode_send`, `applescript`, routine), modalità sola lettura, difese contro prompt injection che bloccano gli strumenti pericolosi fino alla conferma, API key/token esclusi dalla cronologia appunti e backup cifrati (**conserva `~/.nebu-backup.key` fuori dal Mac**; senza di essa i backup non sono recuperabili).
- **Limiti onesti:** Nebu è potente per design — può eseguire comandi e controllare il tuo Mac con i tuoi permessi. Trattalo come codice che scegli di eseguire: tieni backup, usa la modalità sola lettura se hai dubbi e non installare skill di terzi non affidabili. Nessun software è sicuro al 100 %. Dettagli in [`SECURITY.md`](SECURITY.md).

## Requisiti

- macOS 14+ su Apple Silicon (testato su macOS 27, M1, 1280×800).
- Node.js ≥ 20 (unica dipendenza: `playwright-core`, bloccata in `package-lock.json`).
- Strumenti da riga di comando Xcode (`swiftc`) per compilare pannello e helper nativo.
- Permessi macOS su richiesta: Accessibilità, Registrazione schermo, Microfono, Monitoraggio input, Automazione.
- Un provider IA: chiave API OpenCode (piano Go o a consumo), **oppure qualsiasi API compatibile OpenAI**, **oppure** OpenCode headless senza chiave, **oppure** Ollama locale offline.

## Chiave API: quali provider funzionano?

1. **API OpenCode (default):** crea una chiave in OpenCode Console → API keys e incollala nel Centro di controllo (⚙️) del pannello. Viene salvata nel Portachiavi. Scegli «Go» o «A consumo».
2. **Qualsiasi provider compatibile OpenAI:** imposta `api_base` e `model` in `config.json` (o `POST /config`) e salva la chiave dal Centro di controllo. Esempi: OpenAI (`https://api.openai.com/v1`), OpenRouter, Groq, DeepSeek, Mistral, endpoint compatibile Gemini o server locale. L’API nativa di Anthropic non è compatibile OpenAI; usa un gateway/proxy o OpenCode.
3. **Senza chiave:** Nebu usa il modello gratuito di OpenCode headless (`opencode/muse-ember-1.1-free`) tramite la CLI locale `opencode`; offline ripiega su Ollama se installato.

```json
{ "language": "it", "api_base": "https://api.openai.com/v1", "model": "gpt-4.1-mini", "plan": "payg", "confirm_dangerous": true }
```

## Installare ed eseguire dal Terminale (consigliato)

Non servono DMG né account Apple Developer: Nebu gira localmente dalla cartella clonata.

```bash
git clone https://github.com/cholitobenja/nebu.git ~/nebu
cd ~/nebu
./scripts/instalar.sh
```

`instalar.sh` controlla Node 20+ e Swift, esegue `npm ci` se serve, crea `config.json` (600) da `config.example.json`, compila l’helper e `Nebu.app` e avvia il pannello. Usa `./scripts/instalar.sh --login` per aggiungere anche il collegamento in `/Applications` e avviare Nebu al login.

- Configura la chiave API (e modello/piano) nel **Centro di controllo (⚙️)** del pannello; la chiave viene salvata nel Portachiavi di macOS.
- `config.example.json` attiva `"confirm_dangerous": true` e imposta `"language": "en"`.
- Per eseguire i test in sviluppo: `NEBU_DEBUG=1 ./scripts/start-panel.sh` (il backend eredita la modalità debug; altrimenti gli endpoint di test rispondono 404).

Passaggi manuali (equivalenti): `npm ci && cp config.example.json config.json && chmod 600 config.json && ./scripts/build-helper.sh && ./scripts/build-panel.sh && ./scripts/start-panel.sh`.

## Struttura

```
panel/  app macOS (Swift/AppKit): pannello, voce, stanza pixel-art, HTTP locale
agent/  backend Node (server.mjs): ciclo dell’agente, strumenti, memoria, sicurezza
helper/ helper nativo (AX, tastiera, finestre, catture)
mcp/    server MCP stdio (Nebu MCP)
nebu/   asset e animazioni pixel-art
scripts/ build, installazione, test, backup ed export pubblico
```

## Test

Avvia Nebu con `NEBU_DEBUG=1 ./scripts/start-panel.sh` prima di eseguirli.

```bash
./scripts/self-test.sh
./scripts/ui-test.sh
python3 scripts/lugarcito-test.py
python3 scripts/seguridad-test.py
./scripts/smoke.sh
```

## Limiti noti

- Solo macOS Apple Silicon.
- Un solo utente locale, senza login, account o sincronizzazione. Qualsiasi processo del tuo utente può leggere i tuoi file (per questo i permessi sono 600/700).
- L’agente ha strumenti potenti (`shell`, `write_file`, `opencode_send`, clic reali). Trattalo come codice eseguito con i tuoi permessi: modalità sola lettura, conferme e filtri riducono il rischio ma nessuna IA è immune al 100 %.
- L’interfaccia del pannello è ancora in spagnolo; risposte dell’agente e documentazione sono multilingue (inglese di default).
- Backup locali cifrati; conserva `~/.nebu-backup.key` in un luogo sicuro (password manager o altro dispositivo).
- **Licenza:** MIT (vedi [`LICENSE`](LICENSE)); tutti gli asset visivi sono originali (vedi [`ASSETS.md`](ASSETS.md)). Le dipendenze software di terzi mantengono le proprie licenze.

## Segnalare problemi di sicurezza

Leggi [`SECURITY.md`](SECURITY.md). Non aprire issue pubbliche con dettagli di exploit; usa il canale privato GitHub o contatta il manutentore in privato.
