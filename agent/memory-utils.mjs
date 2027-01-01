// Utilidades puras de memoria (normalización, stemming español, similitud semántica y categorías).
const STOPWORDS = new Set(['para','como','pero','porque','cuando','donde','sobre','entre','hasta','desde','todo','todos','esta','este','estos','estas','muy','mas','más','que','con','por','una','uno','unos','unas','los','las','del','sus','mis','tus','the','and','for','with','that','this','have','from','eres','soy','quieres','quiero','puedes','puede','hacer','haz','dime','hola','gracias','usuario','prefiere','prefiero','preferir','prefieren','preferencia','usar','usa','siempre','nunca','tiene','tener','esta','estan','ser','son','fue','favorita','favorito']);
const MEMORY_CATEGORIES = ['preferencia', 'proyecto', 'persona', 'rutina', 'instalado', 'otro'];
function memoryTokens(s) {
  return new Set(String(s || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').split(/[^a-z0-9ñ]+/).filter((w) => w.length >= 3 && !STOPWORDS.has(w)));
}
function memStem(w) {
  let x = String(w || '').toLowerCase();
  if (x.length > 4) {
    x = x.replace(/(aciones|acion|amientos|amiento|idades|idad|mente)$/i, '');
    if (x.length > 4) x = x.replace(/(ados|adas|idos|idas|ando|iendo)$/i, '');
    if (x.length > 4) x = x.replace(/(as|os|es|s)$/i, '');
    if (x.length > 4) x = x.replace(/[ao]$/i, '');
  }
  if (/^respond|^respuest/.test(x)) x = 'respuest';
  else if (/^prefier|^prefer/.test(x)) x = 'prefer';
  else if (/^aplicac|^apps?$/.test(x)) x = 'app';
  return x.slice(0, 22);
}
function memStemTokens(s) { return new Set([...memoryTokens(s)].map(memStem).filter(Boolean)); }
function memJaccard(a, b) {
  if (!a.size || !b.size) return 0;
  let inter = 0; for (const w of a) if (b.has(w)) inter++;
  return inter / (a.size + b.size - inter);
}
function memSimilarity(a, b) { return memJaccard(memStemTokens(a), memStemTokens(b)); }
function memPolarityNeg(s) {
  return /\b(no (?:me|le|te|nos) gusta(?:n)?|no prefiero|odio|detesto|nunca|no quiero|no usar|no uses|no hagas|evita|evitar|sin emojis|no respondas)\b/i.test(String(s || ''));
}
function memPolarity(a, b) { return memPolarityNeg(a) === memPolarityNeg(b) ? 0 : 1; }
function memConflicts(items) {
  const out = [];
  const clean = (x) => String(x || '').replace(/^(preferencia del usuario|correcci[oó]n del usuario):\s*/i, '');
  for (let i = 0; i < items.length; i++) for (let j = i + 1; j < items.length; j++) {
    const a = items[i], b = items[j];
    const sim = memSimilarity(clean(a.text), clean(b.text));
    if (sim >= 0.42 && memPolarity(a.text, b.text) === 1) out.push({ a: { id: a.id, text: a.text }, b: { id: b.id, text: b.text }, score: Number(sim.toFixed(2)) });
  }
  return out.slice(0, 12);
}
function inferMemoryCategory(it) {
  const k = String(it?.key || '').toLowerCase();
  const t = String(it?.text || '').toLowerCase();
  if (MEMORY_CATEGORIES.includes(it?.category)) return it.category;
  if (k.startsWith('instalado_')) return 'instalado';
  if (k.startsWith('rutina_')) return 'rutina';
  if (k === 'estilo_respuesta' || k === 'app_favorita' || /preferenc|prefier|me gusta|me encanta|no me gusta|odio|detesto|estilo|tono|siempre (usa|responde|contesta|habla)|nunca (uses|respondas|escribas)|respuestas? (cortas?|breves?|directas?)/.test(t)) return 'preferencia';
  if (/proyecto|trabajo en|empresa|marca|sitio web|aplicación|negocio|cliente|startup|skydive|nebu/.test(t)) return 'proyecto';
  if (/se llama|es mi (mamá|papa|papá|hermano|hermana|pareja|novia|novio|esposa|esposo|hijo|hija|amigo|amiga|jefe|jefa|profesor|profesora)|mi (mamá|papa|papá|hermano|hermana|pareja|novia|novio|esposa|esposo|hijo|hija|amigo|amiga|jefe|jefa|profesor|profesora|cumpleaños)|su (teléfono|correo|email|cumpleaños)/.test(t)) return 'persona';
  return 'otro';
}

export { MEMORY_CATEGORIES, STOPWORDS, memoryTokens, memStem, memStemTokens, memJaccard, memSimilarity, memPolarityNeg, memPolarity, memConflicts, inferMemoryCategory };
