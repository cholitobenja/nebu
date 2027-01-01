// Enrutador de herramientas dinámicas (clasificación de tareas y sets de herramientas).
const MCP_TOOL_NAMES = ['screenshot','click','drag','scroll','type_text','press_key','get_context','open_app','open_url','applescript','clipboard','wait','permissions','open_privacy_settings','wait_stable','ocr_screen','click_text','ax_menu','bring_to_front','browser_open','browser_read','browser_click','browser_fill','browser_press','browser_tab','browser_downloads','browser_close','ax_tree','click_element','wait_for','panel_say','opencode_send'];
const TASK_TOOLSETS = {
  simple: new Set(['opencode_send', 'check_internet', 'recall', 'remember', 'web_search', 'web_fetch', 'write_report', 'annotate', 'annotate_steps']),
  web: new Set(['opencode_send', 'check_internet', 'web_search', 'web_fetch', 'browser_open', 'browser_read', 'browser_click', 'browser_fill', 'browser_press', 'browser_tab', 'browser_downloads', 'browser_close', 'open_url', 'write_report', 'recall', 'remember', 'plan', 'annotate', 'annotate_steps', 'shell']),
  files: new Set(['opencode_send', 'check_internet', 'shell', 'write_file', 'read_file', 'view_image', 'move_file', 'trash', 'undo_last', 'write_report', 'plan', 'remember', 'recall', 'web_search', 'web_fetch', 'annotate', 'annotate_steps', 'batch']),
  schedule: new Set(['opencode_send', 'check_internet', 'schedule_routine', 'record_routine', 'plan', 'shell', 'read_file', 'write_file', 'remember', 'recall', 'annotate', 'annotate_steps']),
  ui: new Set([...MCP_TOOL_NAMES, 'shell', 'write_file', 'read_file', 'view_image', 'confirm', 'annotate', 'annotate_steps', 'schedule_routine', 'record_routine', 'check_internet', 'plan', 'remember', 'recall', 'forget', 'trash', 'undo_last', 'write_report', 'web_search', 'web_fetch', 'move_file', 'batch']),
  full: null,
};
function classifyTask(text, opts = {}) {
  const raw = String(text || '');
  const t = raw.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');
  if (opts.attachments && opts.attachments.length) return 'files';
  if (raw.length > 600) return 'full';
  const scheduleRe = /\b(rutina programada|recordatorio|programame|programa (una|el|mi|esto)|todos los dias|todas las mananas|cada dia|cada manana|a las \d{1,2}(:\d{2})?|graba (una )?rutina|macro|recordar que)\b/;
  // Autoidentidad y autopromoción: anuncios, videos, pósters, presentaciones o reels sobre Nebu/sobre sí misma
  // necesitan el set completo (archivos, shell, vista de imágenes, navegador) desde la primera vuelta.
  const mediaRe = /\b(anuncio|autoanuncio|spot(?: publicitario)?|reel|v[ií]deo|p[oó]ster|poster|cartel|presentaci[oó]n|landing|promo(?:ci[oó]n)?|publicidad|autopromoci[oó]n|banner|sticker|comercial|campa[nñ]a)\b/;
  const makeRe = /\b(haz|hazme|hazte|crea|cr[eé]ame|creame|genera|gen[eé]rame|generame|arma|[aá]rmame|armame|produce|produceme|dise[nñ]a|dise[nñ]ame|disename|monta|m[oó]ntame|montame|prepara|prep[aá]rame|preparame|quiero|necesito|dame|mu[eé]strame|muestrame)\b/;
  const selfRefRe = /\b(nebu|ti mismo|ti misma|de ti|sobre ti|contigo|te ves|tu criatura|tu avatar|tu mascota|mi criatura|mi avatar|mi mascota|alien gris|alien|mascota)\b/;
  const visualSelfRe = /\b(mu[eé]strame|muestrame|ens[eé]ñame|ensename|c[oó]mo te ves|como te ves|pres[eé]ntate|presentate)\b/;
  if (mediaRe.test(t) && (selfRefRe.test(t) || makeRe.test(t))) return 'full';
  if (visualSelfRe.test(t) && selfRefRe.test(t)) return 'files';
  const uiRe = /\b(abre|abrir|cierra|cerrar|haz clic|hacer clic|clic en|escribe en|escribir en|pega |pegar |teclea|pulsa|presiona|arrastra|scroll|navega|ve a|entra a|instala|reproduce|pausa|whatsapp|telegram|chat\s*gpt|calculadora|notas|textedit|finder|correo|mail|safari|brave|chrome|app |aplicacion|ventana|pantalla|menu|ajustes|configura|envia|manda|preguntale|pide a|dicta)\b/;
  const filesRe = /\b(archivo|archivos|carpeta|carpetas|descargas|documentos|escritorio|pdf|word|excel|powerpoint|informe|reporte|resumen de|resumeme|crea|crear|guarda|guardar|renombra|mueve|borra|elimina|directorio|ruta|\.txt|\.md|\.py|\.json|\.csv)\b/;
  const webRe = /\b(busca|buscame|investiga|internet|en la web|en google|pagina web|noticias|precio de|cuanto cuesta|clima|tiempo en|quien gano|cuando se estrena|cuando sale|cotizacion|traduce la pagina|https?:\/\/|www\.)\b/;
  if (scheduleRe.test(t)) return 'schedule';
  if (uiRe.test(t)) return 'ui';
  if (filesRe.test(t)) return 'files';
  if (webRe.test(t)) return 'web';
  if (raw.length <= 500) return 'simple';
  return 'full';
}

export { MCP_TOOL_NAMES, TASK_TOOLSETS, classifyTask };
