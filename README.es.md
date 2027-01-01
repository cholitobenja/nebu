# Nebu — un agente personal con IA para macOS con su propia habitación pixel-art

[English](README.md) | **Español** | [Français](README.fr.md) | [Italiano](README.it.md) | [Português](README.pt.md)

Nebu es un agente personal local para macOS: le hablas o escribes desde un panel flotante (con voz local Whisper), controla tu Mac con herramientas propias (ventanas, archivos, terminal, AppleScript, navegador), recuerda preferencias estables y vive en una habitación pixel-art («su lugarcito») donde descansa, mira televisión, juega, programa, come y duerme.

> **Estado:** proyecto personal en liberación pública temprana (macOS Apple Silicon, beta). Está pensado para funcionar **en tu propio Mac**, con tus permisos y tus claves. No es un servicio en la nube ni un chatbot web.

![Animaciones de Nebu en su habitación](docs/pieza-animaciones.png)

## Qué es Nebu (y qué no es)

**Nebu es un compañero de escritorio local y un agente personal con IA para macOS.** Es un alien pixel-art que vive en su propia habitación en tu pantalla y, además, un asistente que habla con el modelo de IA que tú elijas y actúa en tu Mac con los permisos que le des.

- **Sí es:** código abierto (MIT), local-first, de un solo usuario, se instala desde la Terminal y usa tu propia API key o un modelo local.
- **No es:** un servicio en la nube, un chatbot web, una cuenta a la que te registras ni un bot que escucha desde internet. No hay servidor de Nebu ni telemetría.

## Qué puede hacer

- **Panel flotante + voz local:** píldora compacta y panel expandido; dictado con Whisper local (⌥T), manos libres y gesto de trackpad; respuestas completas en una tarjeta flotante sin cortes de texto.
- **Su habitación:** rincón pixel-art con clima real de Rancagua, Chile (Open-Meteo), televisión animada, portátil, lámpara con penumbra y 15 animaciones propias (descansar, comer, jugar, dormir, programar, ver televisión, música, once, fiesta, saludo, luces…). Se puede ampliar ×2, guardar y restaurar.
- **Un agente con manos:** pantalla y OCR, ratón/teclado reales con cursor propio, AppleScript, archivos, portapapeles, navegador headless (Playwright), búsqueda y lectura web, informes, rutinas grabadas y recordatorios programados.
- **Memoria y conversaciones:** recuerdos locales deduplicados, resúmenes, historial de conversaciones y del portapapeles.
- **Puente con OpenCode:** convierte lo que dictas en un prompt detallado y lo envía a OpenCode (o habla directamente con una API).
- **Local por diseño:** todo el estado (memoria, sesiones, capturas) queda en tu carpeta de Nebu (`~/nebu` por defecto, configurable con `NEBU_HOME`); el panel y el backend solo escuchan en `127.0.0.1`.

## A qué se puede conectar

- **Proveedores de IA (elige uno):** API de OpenCode (plan Go o pago por uso), cualquier API compatible con OpenAI (OpenAI, OpenRouter, Groq, DeepSeek, Mistral, endpoint compatible de Gemini o un servidor local), o sin key con el modelo gratuito de OpenCode headless. Sin internet puede usar Ollama si lo tienes instalado.
- **Tu Mac:** Terminal/zsh, archivos y carpetas, AppleScript, ventanas y menús, ratón/teclado reales, captura de pantalla y OCR, portapapeles, micrófono/dictado local con Whisper y atajos de Música/volumen/Calendario/Recordatorios.
- **Obsidian:** lee, busca, crea, agrega y edita notas Markdown en tu bóveda (una bóveda de Obsidian es una carpeta local de archivos `.md`; indícale la ruta o pídele que la busque). Las ediciones piden confirmación por defecto. La skill incluida `notas-obsidian` documenta el flujo.
- **Navegador y web:** navegador local automatizable con `playwright-core`, búsqueda web y descarga de páginas (las consultas van a Bing/DuckDuckGo y las páginas se descargan directo).
- **Extras opcionales:** Telegram (si configuras token/chat de bot) y `Nebu MCP`, un servidor MCP local por stdio que da a otras apps de IA los ojos y manos de Nebu.

## Cómo se usa

1. Instálalo y arráncalo desde la Terminal (ver *Instalar y ejecutar desde la Terminal*).
2. Abre el panel (clic en la píldora o en la mascota) y entra al **Centro de control (⚙️)** para pegar tu API key y elegir idioma, modelo y plan.
3. Escribe lo que quieres, o mantén **⌥T** (o pulsa el micrófono) para dictar con Whisper local.
4. Si una acción peligrosa pide confirmación, Nebu muestra una píldora: **Tab/Enter/clic = aprobar**, **Esc = cancelar**. El modo solo lectura y la confirmación están en el Centro de control.
5. Pídelo de forma natural, por ejemplo: «resume lo que hay en mi pantalla», «ordena mi carpeta de Descargas», «haz un informe sobre X en mi Escritorio», «recuerda que prefiero horario de 24 horas».

## Comandos y atajos

### Atajos del panel
- **⌥T** mantener para hablar (push-to-talk); clic en el micrófono para iniciar/detener dictado.
- **⌥S** mirar mi pantalla (consulta de solo lectura); **⌥W** preguntar por la ventana actual (solo lectura).
- **⌥N** mostrar/ocultar Nebu; **⌥P** pausar/reanudar la tarea; **doble Esc** detener.
- Clic en la mascota para cambiar su forma de esfuerzo; triple clic para modo fiesta; arrástrala a un borde para anclarla. Puedes adjuntar archivos/imágenes soltándolos en el panel.

### Comandos del chat (escribe en el panel)
- Habla naturalmente en inglés o tu idioma; responde en tu ajuste `language` (inglés en el ejemplo).
- Comandos locales divertidos sin llamar al modelo: `nebu baila`, `nebu corre`, `nebu vuela`, `nebu rey`.
- `modo turbo` (rápido, sin herramientas) y `modo trabajar` / `modo normal` (vuelve a todas las herramientas).
- Atajos rápidos en español: `¿qué hora es?`, `silencio`, `volumen 40`, `pon música`, `pausa`, `¿qué tengo en el calendario hoy?`, `mis recordatorios`, `resume el portapapeles`, `abre el portapapeles`. Las peticiones libres funcionan en cualquier idioma soportado por el agente.

### Comandos de Terminal (desde la carpeta clonada, normalmente `~/nebu`)
- `./scripts/instalar.sh` — revisa requisitos, instala la dependencia, compila helper + app e inicia el panel. Agrega `--login` para crear el acceso en `/Applications` y arrancar al iniciar sesión.
- `./scripts/start-panel.sh` / `./scripts/stop-panel.sh` — iniciar o detener el panel.
- `./scripts/self-test.sh` — autodiagnóstico del backend (desarrollo; usar con `NEBU_DEBUG=1`).
- `./scripts/nebu-backup.sh backup` — backup local cifrado; también `verify` y `restore`.

## Idiomas

- **Respuestas del agente:** **inglés por defecto**; también responde en español, francés, italiano, portugués, alemán o **español de Chile (`es-CL`, opcional)** según `language` en `config.json` (y se adapta al idioma en que le escribas). La transcripción de Whisper sigue el mismo ajuste.
- **Este README:** English (por defecto), Español, Français, Italiano, Português.
- **Interfaz del panel:** por ahora en español; la localización completa de la UI está en la hoja de ruta.

## ¿Nebu roba mis datos? (privacidad en palabras simples)

**Sin telemetría, sin analítica, sin servidor del autor.** Nebu no envía tu información al autor del proyecto y no tiene código de rastreo. Todo lo que guarda queda en tu Mac salvo cuando tú o el modelo que configuraste piden salir a internet.

- **Dónde viven tus datos:** memoria, conversaciones, capturas, adjuntos, historial del portapapeles, logs y backups cifrados quedan en tu carpeta de Nebu (`~/nebu` por defecto, o `NEBU_HOME`) con permisos solo para tu usuario (600/700). La API key se guarda en el Llavero de macOS, no en `config.json`.
- **Exposición en red:** el panel (`127.0.0.1:47820`) y el backend (`127.0.0.1:47821`) solo escuchan en loopback, no son accesibles desde internet/LAN y rechazan peticiones de navegadores (protección CSRF/DNS-rebinding). Los endpoints de prueba/debug solo existen con `NEBU_DEBUG=1`.
- **Qué sale de tu Mac, y solo cuando hace falta:**
  - El texto que escribes o dictas, y las capturas/archivos/portapapeles que le pides revisar, se envían al **proveedor de IA que tú configures** (OpenCode por defecto, o tu endpoint compatible con OpenAI; con Ollama local se quedan local). Aplica la política de privacidad de ese proveedor.
  - Las búsquedas web van a Bing/DuckDuckGo y las páginas que pides abrir se descargan directo.
  - Si activas Telegram, esos mensajes pasan por la API de Telegram.
  - El clima de la habitación consulta Open-Meteo para Rancagua.
- **Controles de seguridad:** confirmación antes de acciones peligrosas por defecto (`confirm_dangerous: true`: `shell`, `write_file`, `move_file`, `trash`, `opencode_send`, `applescript`, rutinas), modo solo lectura, defensa contra inyección de prompts que bloquea herramientas peligrosas hasta que confirmes, API keys/tokens excluidos del historial del portapapeles y backups cifrados (**guarda `~/.nebu-backup.key` fuera del Mac**; sin ella no se pueden restaurar).
- **Límites honestos:** Nebu es potente por diseño — puede ejecutar comandos y controlar tu Mac con tus permisos de usuario. Trátalo como código que decides ejecutar: mantén backups, usa modo solo lectura si dudas y no instales skills de terceros que no confíes. Ningún software es 100 % seguro. Detalle del modelo de amenazas en [`SECURITY.md`](SECURITY.md).

## Requisitos

- macOS 14+ en Apple Silicon (probado en macOS 27, M1, 1280×800).
- Node.js ≥ 20 (única dependencia: `playwright-core`, fijada en `package-lock.json`).
- Command line tools de Xcode (`swiftc`) para compilar el panel y el helper nativo.
- Permisos de macOS cuando se usen: Accesibilidad, Grabación de pantalla, Micrófono, Monitorización de entrada, Automatización.
- Un proveedor de IA: API key de OpenCode (plan Go o pago por uso), **o cualquier API compatible con OpenAI**, **o** OpenCode headless sin key, **o** Ollama local sin internet.

## API key: ¿qué proveedores funcionan?

1. **API de OpenCode (por defecto):** crea una key en OpenCode Console → API keys y pégala en el Centro de control del panel (⚙️). Se guarda en el Llavero. Elige plan «Go» o «Pago por uso».
2. **Cualquier proveedor compatible con OpenAI:** define `api_base` y `model` en `config.json` (o `POST /config`) y guarda la key con el mismo Centro de control. Ejemplos: OpenAI (`https://api.openai.com/v1`), OpenRouter, Groq, DeepSeek, Mistral, endpoint compatible de Gemini o un servidor local. Debe soportar `/chat/completions` con herramientas y streaming. La API nativa de Anthropic no es compatible con OpenAI; usa un gateway/proxy u OpenCode.
3. **Sin key:** Nebu usa el modelo gratis de OpenCode headless (`opencode/muse-ember-1.1-free`) con el CLI local `opencode`; sin internet recurre a Ollama si está instalado.

```json
{ "language": "es", "api_base": "https://api.openai.com/v1", "model": "gpt-4.1-mini", "plan": "payg", "confirm_dangerous": true }
```

## Instalar y ejecutar desde la Terminal (recomendado)

No necesitas DMG ni cuenta Apple Developer: Nebu corre localmente desde la carpeta clonada.

```bash
git clone https://github.com/cholitobenja/nebu.git ~/nebu
cd ~/nebu
./scripts/instalar.sh
```

`instalar.sh` revisa Node 20+ y Swift, ejecuta `npm ci` si hace falta, crea `config.json` (600) desde `config.example.json`, compila el helper y `Nebu.app`, e inicia el panel. Usa `./scripts/instalar.sh --login` para además crear el acceso en `/Applications` y arrancar Nebu al iniciar sesión.

- Configura tu API key (y modelo/plan) en el **Centro de control (⚙️)** del panel; la key va al Llavero de macOS.
- `config.example.json` trae `"confirm_dangerous": true` y `"language": "en"`.
- Para correr las pruebas en desarrollo: `NEBU_DEBUG=1 ./scripts/start-panel.sh` (el backend hereda el modo debug; si no, los endpoints de autoprueba responden 404).

Pasos manuales (equivalentes): `npm ci && cp config.example.json config.json && chmod 600 config.json && ./scripts/build-helper.sh && ./scripts/build-panel.sh && ./scripts/start-panel.sh`.

## Estructura

```
panel/  app macOS (Swift/AppKit): panel, voz, habitación pixel-art, HTTP local
agent/  backend Node (server.mjs): bucle del agente, herramientas, memoria, seguridad
helper/ helper nativo (AX, teclado, ventanas, capturas)
mcp/    servidor MCP stdio (Nebu MCP)
nebu/   arte y animaciones pixel-art
scripts/ compilación, instalación, pruebas, backups y exportación pública
```

## Pruebas

Inicia Nebu con `NEBU_DEBUG=1 ./scripts/start-panel.sh` antes de ejecutarlas.

```bash
./scripts/self-test.sh
./scripts/ui-test.sh
python3 scripts/lugarcito-test.py
python3 scripts/seguridad-test.py
./scripts/smoke.sh
```

## Limitaciones conocidas

- Solo macOS Apple Silicon.
- Un solo usuario local, sin login, cuentas ni sincronización. Cualquier proceso de tu usuario puede leer tus archivos (por eso los permisos son 600/700).
- El agente tiene herramientas potentes (`shell`, `write_file`, `opencode_send`, clics reales). Trátalo como código con tus permisos: el modo solo lectura, las confirmaciones y los filtros reducen el riesgo, pero ninguna IA es 100 % inmune.
- La interfaz del panel sigue en español; las respuestas del agente y la documentación son multilingües (inglés por defecto).
- Backups locales cifrados; guarda `~/.nebu-backup.key` en un lugar seguro (gestor de contraseñas u otro dispositivo).
- **Licencia:** MIT (ver [`LICENSE`](LICENSE)); todos los assets visuales son originales (ver [`ASSETS.md`](ASSETS.md)). Las dependencias de software de terceros conservan sus licencias.

## Reportar problemas de seguridad

Lee [`SECURITY.md`](SECURITY.md). No publiques detalles de explotación en un issue público; usa el canal privado de GitHub o contacta al mantenedor por privado.
