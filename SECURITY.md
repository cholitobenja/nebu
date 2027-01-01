# Política de seguridad — Nebu

## Versiones soportadas

Solo la última versión publicada recibe correcciones de seguridad. Al momento de escribir: **v0.55.0**.

## Cómo reportar una vulnerabilidad

- **No abras un issue público** con pasos para explotar un fallo.
- Usa el canal privado de seguridad de GitHub (Security → Report a vulnerability) o contacta al mantenedor por privado.
- Incluye: versión, macOS, pasos para reproducir, impacto esperado y evidencia redactada (sin claves ni datos personales).
- Objetivo de respuesta: acuse en 72 h y evaluación inicial en 7 días.

## Modelo de amenazas (resumen)

Nebu corre **en tu Mac**, como tu usuario, y escucha solo en `127.0.0.1` (panel 47820, backend 47821). No hay servidor remoto ni telemetría.

Protegido y verificado con `scripts/seguridad-test.py`:

- **CSRF / DNS-rebinding** desde páginas web abiertas: se exige `Host` loopback, se rechazan `Origin`/`Referer`/`Sec-Fetch-Site` ajenos, `POST` con cuerpo requiere `application/json`, topes de tamaño y límite de tasa.
- **Rutas arbitrarias:** `/look` solo acepta capturas propias de imagen; `/attach` valida archivo regular; `inject_wav` solo `.wav`.
- **Inyección de prompts:** contenido de herramientas externas (web, archivos, navegador, OCR/AX, portapapeles, AppleScript) se envuelve como *datos no confiables*, se escanea por patrones y se registra. Si se detecta una inyección, las herramientas peligrosas (`shell`, `write_file`, `opencode_send`, `applescript`, clics/teclado…) quedan bloqueadas hasta que el usuario confirme con `confirm`.
- **Límites:** mensajes ≤ 20.000 caracteres, adjuntos ≤ 8 × 25 MB, memoria ≤ 2.000, rutinas ≤ 1.500, dedupe de doble envío, cuerpos HTTP acotados.
- **Backups cifrados** (AES-256-CBC + PBKDF2) con retención, verificación y restore; clave en `~/.nebu-backup.key` (600). Guárdala fuera del Mac: sin ella no se restauran.
- **Confirmación por defecto** (`confirm_dangerous: true`) para `shell`, `write_file`, `move_file`, `trash`, `opencode_send`, `applescript` y rutinas; se puede desactivar explícitamente con `"confirm_dangerous": false`.
- **API key en el Llavero de macOS** (`local.nebu.opencode`), no en `config.json`.
- **Endpoints de autoprueba apagados** por defecto: solo con `NEBU_DEBUG=1`.
- **Registro de seguridad** en `state/security.jsonl` (600) y resumen en `GET /status`.

## Privacidad: qué datos salen del Mac

- **No hay telemetría ni analítica** hacia el mantenedor de Nebu.
- **Proveedor de IA:** los mensajes que escribes o dictas, y las capturas de pantalla, imágenes adjuntas o texto de archivos/portapapeles que le pidas revisar, se envían al proveedor configurado (por defecto la API de OpenCode; o el modelo local de Ollama si no hay internet). Revisa la política de ese proveedor.
- **Búsqueda/lectura web:** las consultas van a Bing/DuckDuckGo y las URLs que pidas abrir se descargan directamente.
- **Telegram (opcional):** si configuras token/chat, los mensajes y respuestas de ese chat pasan por la API de Telegram.
- **Local:** memoria, conversaciones, historial, capturas de `journal/`, portapapeles y backups cifrados se guardan solo en tu Mac (`~/nebu`), con permisos 600/700.

## Riesgos residuales / responsabilidades del usuario

- La misma cuenta de usuario puede leer `~/nebu` (archivos 600), el Llavero desbloqueado y llamar al HTTP local: no es una frontera contra malware que ya corre como tú.
- Nebu ejecuta comandos y acciones reales cuando se lo pides. Activa **modo solo lectura** si no necesitas acciones; revisa las confirmaciones; no instales skills/plugins de fuentes no confiables.
- El modelo de IA puede equivocarse o ser inducido a error por contenido malicioso; las mitigaciones reducen el riesgo, no lo eliminan.
- Tu API key se guarda en `config.json` (600). No compartas ese archivo; si se filtra, rótala. Se recomienda moverla a Keychain en el futuro.
- Guarda `~/.nebu-backup.key` fuera del Mac: sin ella los backups no se pueden restaurar.
- Los endpoints de autoprueba locales (`/selftest`, `/debug/*`) están protegidos por la puerta local; en máquinas compartidas conviene desactivarlos o no exponer la cuenta.

## Alcance

Quedan fuera de alcance vulnerabilidades de servicios de terceros (OpenCode, Telegram, Ollama, sitios web visitados) y de apps que Nebu controle mediante automatización.
