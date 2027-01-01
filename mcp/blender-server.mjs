#!/usr/bin/env node
// blender-local — MCP (stdio) para ejecutar Blender en segundo plano en este Mac.
// Reutiliza la skill ~/skydive/skills/blender-3d y guarda salidas en ~/skydive/blender.

import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import os from 'node:os';
import { execFile } from 'node:child_process';

const HOME = os.homedir();
const BLENDER = process.env.BLENDER_BIN || '/Applications/Blender.app/Contents/MacOS/Blender';
const WORKDIR = process.env.BLENDER_WORKDIR || path.join(HOME, 'skydive', 'blender');

const SERVER_INFO = { name: 'blender-local', version: '1.0.0' };
const PROTOCOL_FALLBACK = '2025-06-18';
const INSTRUCTIONS = 'Blender 5 local en segundo plano para crear/modificar escenas 3D y renderizar. Antes de improvisar, lee la skill "blender-3d" (herramienta skills_read del servidor entorno). Usa blender_run con un script bpy completo; guarda .blend y una vista previa .png en ~/skydive/blender y verifica los archivos creados. No sobrescribas trabajos existentes sin necesidad.';

const log = (...a) => { try { process.stderr.write('[blender-local] ' + a.map(String).join(' ') + '\n'); } catch {} };
const ok = (text) => ({ content: [{ type: 'text', text: String(text) }] });
const fail = (text) => ({ content: [{ type: 'text', text: 'Error: ' + String(text) }], isError: true });
const RO = { readOnlyHint: true };
const RW = { readOnlyHint: false, destructiveHint: false };

function resolveWorkPath(p, { ext = null, mustExist = false } = {}) {
  let s = String(p ?? '').trim();
  if (!s) throw new Error('Ruta vacía.');
  let abs = path.isAbsolute(s) ? path.resolve(s) : path.resolve(WORKDIR, s);
  if (abs !== WORKDIR && !abs.startsWith(WORKDIR + path.sep)) throw new Error(`Ruta fuera de ${WORKDIR}: ${p}. Usa rutas dentro de ~/skydive/blender.`);
  if (ext && path.extname(abs).toLowerCase() !== ext) throw new Error(`La ruta debe terminar en ${ext}: ${p}`);
  if (mustExist && !fs.existsSync(abs)) throw new Error(`No existe el archivo: ${abs}`);
  return abs;
}

function run(cmd, args, opts = {}) {
  return new Promise((resolve) => {
    execFile(cmd, args, { cwd: WORKDIR, maxBuffer: 10 * 1024 * 1024, ...opts }, (error, stdout, stderr) => {
      resolve({ code: error ? (typeof error.code === 'number' ? error.code : 1) : 0, timedOut: !!error?.killed, signal: error?.signal || null, stdout: String(stdout || ''), stderr: String(stderr || '') });
    });
  });
}

async function listBlenderFiles({ pattern = '', limit = 40 } = {}) {
  const lim = Math.max(1, Math.min(200, Number(limit) || 40));
  const pat = String(pattern || '').toLowerCase();
  const exts = new Set(['.blend', '.png', '.jpg', '.jpeg', '.webp', '.glb', '.gltf', '.obj', '.fbx']);
  const out = [];
  async function walk(dir, relBase, depth) {
    if (depth > 3) return;
    let entries;
    try { entries = await fsp.readdir(dir, { withFileTypes: true }); } catch { return; }
    for (const e of entries) {
      if (e.name.startsWith('.')) continue;
      const abs = path.join(dir, e.name);
      const rel = relBase ? relBase + '/' + e.name : e.name;
      if (e.isDirectory()) await walk(abs, rel, depth + 1);
      else if (e.isFile()) {
        const ext = path.extname(e.name).toLowerCase();
        if (!exts.has(ext)) continue;
        if (pat && !rel.toLowerCase().includes(pat)) continue;
        const st = await fsp.stat(abs);
        out.push({ rel, bytes: st.size, mtime: st.mtime.toISOString() });
      }
    }
  }
  await walk(WORKDIR, '', 0);
  out.sort((a, b) => b.mtime.localeCompare(a.mtime));
  return out.slice(0, lim);
}

async function blenderStatus() {
  const exists = fs.existsSync(BLENDER);
  let version = null;
  if (exists) {
    const r = await run(BLENDER, ['--version'], { timeout: 10000 });
    version = (r.stdout || r.stderr).split('\n')[0].trim();
  }
  const files = await listBlenderFiles({ limit: 12 });
  const lines = [
    `Blender: ${BLENDER}`, `Existe: ${exists ? 'sí' : 'no'}`, `Versión: ${version || '(desconocida)'}`,
    `Carpeta de trabajo: ${WORKDIR}`, '', 'Archivos recientes:',
    ...(files.length ? files.map((f) => `- ${f.rel} (${f.bytes} bytes, ${f.mtime})`) : ['(ninguno)'])
  ];
  return lines.join('\n');
}

async function blenderRun({ script, blend_file = null, save_as = null, render_output = null, timeout_sec = 180, label = null } = {}) {
  const py = String(script ?? '');
  if (!py.trim()) throw new Error('script es obligatorio (código Python para Blender).');
  const timeout = Math.max(5, Math.min(600, Number(timeout_sec) || 180));
  const timeoutMs = timeout * 1000;

  let blendAbs = null;
  if (blend_file) blendAbs = resolveWorkPath(blend_file, { ext: '.blend', mustExist: true });
  const saveAbs = save_as ? resolveWorkPath(save_as, { ext: '.blend' }) : null;
  let renderAbs = null;
  if (render_output) {
    renderAbs = resolveWorkPath(render_output);
    if (!['.png', '.jpg', '.jpeg'].includes(path.extname(renderAbs).toLowerCase())) throw new Error('render_output debe terminar en .png o .jpg');
  }

  const stamp = new Date().toISOString().replace(/[-:TZ.]/g, '').slice(0, 14) + '-' + Math.random().toString(36).slice(2, 7);
  const scriptDir = path.join(WORKDIR, 'mcp');
  const scriptPath = path.join(scriptDir, `run-${stamp}.py`);
  await fsp.mkdir(scriptDir, { recursive: true });
  let fullScript = py;
  if (!fullScript.endsWith('\n')) fullScript += '\n';
  fullScript += '\n# ==== MCP trailer (auto-generado por blender-local) ====\nimport bpy as _mcp_bpy, os as _mcp_os\n';
  if (saveAbs) fullScript += `_mcp_save = r"${saveAbs}"\n_mcp_os.makedirs(_mcp_os.path.dirname(_mcp_save), exist_ok=True)\n_mcp_bpy.ops.wm.save_as_mainfile(filepath=_mcp_save)\n`;
  if (renderAbs) fullScript += `_mcp_render = r"${renderAbs}"\n_mcp_os.makedirs(_mcp_os.path.dirname(_mcp_render), exist_ok=True)\n_mcp_bpy.context.scene.render.filepath = _mcp_render\n_mcp_bpy.ops.render.render(write_still=True)\n`;
  await fsp.writeFile(scriptPath, fullScript, 'utf8');

  const args = ['--background'];
  if (blendAbs) args.push(blendAbs);
  args.push('--python-exit-code', '1', '--python', scriptPath);
  const started = Date.now();
  const r = await run(BLENDER, args, { timeout: timeoutMs });
  const duration = ((Date.now() - started) / 1000).toFixed(1);
  const wanted = [saveAbs, renderAbs].filter(Boolean);
  const outputs = [];
  for (const f of wanted) {
    try { const st = await fsp.stat(f); outputs.push({ path: f, bytes: st.size }); } catch { outputs.push({ path: f, bytes: 0, missing: true }); }
  }
  const tail = (s, n = 3500) => (s.length > n ? '…' + s.slice(-n) : s);
  const lines = [
    `${r.code === 0 ? 'OK' : 'FALLÓ'} — Blender en segundo plano (${duration} s, código ${r.code}${r.timedOut ? ', TIMEOUT' : ''})`,
    `Script: ${scriptPath}`
  ];
  if (blendAbs) lines.push(`Abrió: ${blendAbs}`);
  if (outputs.length) lines.push('Salidas:\n' + outputs.map((o) => `- ${o.path} (${o.bytes} bytes${o.missing ? ' — NO CREADO' : ''})`).join('\n'));
  if (r.stdout.trim()) lines.push('--- stdout (últimas líneas) ---\n' + tail(r.stdout.trim()));
  if (r.stderr.trim()) lines.push('--- stderr (últimas líneas) ---\n' + tail(r.stderr.trim()));
  return lines.join('\n');
}

const TOOLS = [
  { name: 'blender_status', description: 'Estado de Blender: binario, versión, carpeta de trabajo y archivos recientes. Solo lectura.', inputSchema: { type: 'object', properties: {} }, annotations: RO },
  { name: 'blender_list_files', description: 'Lista archivos de trabajo 3D (.blend, .png, .glb, etc.) en ~/skydive/blender. Solo lectura.', inputSchema: { type: 'object', properties: { pattern: { type: 'string', description: 'Filtro opcional por parte del nombre.' }, limit: { type: 'integer', description: 'Máximo de archivos (por defecto 40).' } } }, annotations: RO },
  { name: 'blender_run', description: 'Ejecuta un script Python (bpy) en Blender en segundo plano; opcionalmente abre un .blend existente, guarda save_as y renderiza render_output (.png). Devuelve salida, errores y archivos creados. Pide confirmación.', inputSchema: { type: 'object', properties: { script: { type: 'string', description: 'Código Python completo para Blender (bpy).' }, blend_file: { type: 'string', description: 'Opcional: .blend existente dentro de ~/skydive/blender para abrir antes del script.' }, save_as: { type: 'string', description: 'Opcional: ruta relativa dentro de ~/skydive/blender donde guardar el .blend resultante.' }, render_output: { type: 'string', description: 'Opcional: ruta relativa dentro de ~/skydive/blender para renderizar una imagen .png/.jpg.' }, timeout_sec: { type: 'integer', description: 'Timeout en segundos (5–600, por defecto 180).' } }, required: ['script'] }, annotations: RW }
];

const handlers = {
  blender_status: async () => ok(await blenderStatus()),
  blender_list_files: async (a) => {
    const files = await listBlenderFiles(a || {});
    return ok(files.length ? files.map((f) => `${f.rel} — ${f.bytes} bytes — ${f.mtime}`).join('\n') : 'No hay archivos en ~/skydive/blender.');
  },
  blender_run: async (a) => ok(await blenderRun(a || {}))
};

function send(msg) { process.stdout.write(JSON.stringify(msg) + '\n'); }
function reply(id, result) { send({ jsonrpc: '2.0', id, result }); }
function replyError(id, code, message) { send({ jsonrpc: '2.0', id, error: { code, message: String(message) } }); }

async function handleMessage(msg) {
  if (!msg || typeof msg !== 'object') return;
  const { id, method, params } = msg;
  const isRequest = id !== undefined && id !== null;
  if (method === 'initialize') {
    const version = params && typeof params.protocolVersion === 'string' ? params.protocolVersion : PROTOCOL_FALLBACK;
    return reply(id, { protocolVersion: version, capabilities: { tools: { listChanged: false } }, serverInfo: SERVER_INFO, instructions: INSTRUCTIONS });
  }
  if (method === 'notifications/initialized' || method === 'initialized') return;
  if (method === 'ping') return isRequest ? reply(id, {}) : undefined;
  if (method === 'tools/list') return reply(id, { tools: TOOLS });
  if (method === 'tools/call') {
    const name = params?.name, args = params?.arguments || {};
    const fn = handlers[name];
    if (!fn) return reply(id, fail(`Herramienta desconocida: ${name}`));
    try { return reply(id, await fn(args)); }
    catch (e) { log('tools/call', name, 'error:', e?.message || e); return reply(id, fail(e?.message || e)); }
  }
  if (method === 'resources/list') return isRequest ? reply(id, { resources: [] }) : undefined;
  if (method === 'prompts/list') return isRequest ? reply(id, { prompts: [] }) : undefined;
  if (isRequest) replyError(id, -32601, `Método no encontrado: ${method}`);
}

let buffer = '';
const pending = new Set();
const track = (p) => { pending.add(p); p.finally(() => pending.delete(p)); };
process.stdin.setEncoding('utf8');
process.stdin.on('data', (chunk) => {
  buffer += chunk;
  let idx;
  while ((idx = buffer.indexOf('\n')) >= 0) {
    const line = buffer.slice(0, idx).trim(); buffer = buffer.slice(idx + 1);
    if (!line) continue;
    let msg; try { msg = JSON.parse(line); } catch { log('JSON inválido ignorado'); continue; }
    track(handleMessage(msg).catch((e) => {
      log('error no controlado:', e?.message || e);
      if (msg && msg.id !== undefined) replyError(msg.id, -32603, e?.message || 'error interno');
    }));
  }
});
process.stdin.on('end', async () => { await Promise.allSettled([...pending]); process.exit(0); });
