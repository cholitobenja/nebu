// Puente al helper nativo (skydive-helper).
//
// Contexto: cuando el backend lo arranca el panel (Nebu.app), macOS atribuye el
// permiso de Accesibilidad al panel. Si su entrada TCC quedó obsoleta tras una
// recompilación, el helper hijo no recibe Accesibilidad ni PostEvent (aunque sí
// Grabación de pantalla). Para no depender de eso:
//   - las órdenes de captura/OCR siguen yendo directo (Nebu.app sí tiene pantalla);
//   - las que necesitan Accesibilidad/teclado/ratón se ejecutan por un túnel
//     launchctl -> osascript -> helper, donde osascript conserva su permiso vigente.
// Si el helper directo ya tiene Accesibilidad (p. ej. backend lanzado desde OpenCode),
// no se usa ningún túnel.

import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import fsp from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';

const execFileP = promisify(execFile);

const AX_CMDS = new Set([
  'click', 'drag', 'scroll', 'type', 'key',
  'ax_tree', 'ax_find', 'click_element', 'ax_menu', 'bring_to_front',
  'opencode_send',
]);

let tunnelSeq = 0;

export function createHelper({ root, defaultTimeout = 20000 }) {
  const HELPER = path.join(root, 'bin', 'skydive-helper');
  const TUNNEL_SCRIPT = path.join(root, 'bin', 'nebu-ax-tunnel.applescript');
  let statePromise = null;

  function parseOut(stdout) {
    const line = String(stdout || '').trim().split('\n').pop() || '';
    try { return JSON.parse(line); } catch { return null; }
  }

  async function directRaw(cmd, args = {}, opts = {}) {
    let stdout = '';
    let stderr = '';
    try {
      const r = await execFileP(HELPER, [cmd, JSON.stringify(args)], {
        timeout: opts.timeout ?? defaultTimeout,
        maxBuffer: 16 * 1024 * 1024,
        cwd: root,
      });
      stdout = r.stdout;
      stderr = r.stderr;
    } catch (e) {
      stdout = e.stdout || '';
      stderr = e.stderr || '';
      const j = parseOut(stdout);
      if (j && j.error) throw new Error(j.error);
      throw new Error(`skydive-helper ${cmd} falló: ${(stderr || e.message || '').trim()}`);
    }
    const j = parseOut(stdout);
    if (!j) throw new Error(`skydive-helper ${cmd} devolvió salida inválida: ${String(stdout).slice(0, 200)}`);
    if (j.ok === false) throw new Error(j.error || 'error desconocido del helper');
    return j;
  }

  async function tunnelRaw(cmd, args = {}, opts = {}) {
    const id = `${process.pid.toString(36)}${Date.now().toString(36)}${(tunnelSeq++).toString(36)}`;
    const label = `local.nebu.axtun.${id}`;
    const outFile = path.join(os.tmpdir(), `nebu-axtun-${id}.out`);
    const errFile = path.join(os.tmpdir(), `nebu-axtun-${id}.err`);
    const b64cmd = Buffer.from(String(cmd), 'utf8').toString('base64');
    const b64args = Buffer.from(JSON.stringify(args || {}), 'utf8').toString('base64');
    try {
      await execFileP('/bin/launchctl', [
        'submit', '-l', label, '-o', outFile, '-e', errFile, '--',
        '/usr/bin/osascript', TUNNEL_SCRIPT, b64cmd, b64args,
      ], { timeout: 6000 });
    } catch (e) {
      throw new Error(`no pude iniciar el puente de Accesibilidad (${cmd}): ${(e.stderr || e.message || '').trim()}`);
    }
    const timeout = (opts.timeout ?? defaultTimeout) + 2500;
    const deadline = Date.now() + timeout;
    let parsed = null;
    let raw = '';
    while (Date.now() < deadline) {
      try {
        raw = await fsp.readFile(outFile, 'utf8');
        if (raw.trim()) {
          parsed = parseOut(raw);
          if (parsed) break;
        }
      } catch {}
      await new Promise((r) => setTimeout(r, 25));
    }
    // Limpieza: job y archivos temporales.
    try { execFile('/bin/launchctl', ['remove', label], () => {}); } catch {}
    let err = '';
    try { err = await fsp.readFile(errFile, 'utf8'); } catch {}
    for (const f of [outFile, errFile]) { try { await fsp.unlink(f); } catch {} }
    if (!parsed) {
      throw new Error(`skydive-helper ${cmd} (puente Accesibilidad) no respondió${err.trim() ? ': ' + err.trim().slice(0, 200) : ''}`);
    }
    if (parsed.ok === false) throw new Error(parsed.error || 'error desconocido del helper');
    return parsed;
  }

  async function resolveState() {
    if (!statePromise) {
      statePromise = (async () => {
        let directPerms = {};
        try {
          const st = await directRaw('status', {}, { timeout: 5000 });
          directPerms = st.permissions || {};
        } catch {}
        const lacks = !directPerms.accessibility || !directPerms.post_events;
        let tunnelPerms = null;
        if (lacks) {
          try {
            const st = await tunnelRaw('status', {}, { timeout: 5000 });
            tunnelPerms = st.permissions || {};
          } catch {}
        }
        const tunnel = !!(lacks && tunnelPerms && tunnelPerms.accessibility && tunnelPerms.post_events);
        return { tunnel, directPerms, tunnelPerms };
      })();
    }
    return statePromise;
  }

  function mergeEffectivePerms(j, st) {
    if (!j || !st || !st.tunnel || !st.tunnelPerms || !j.permissions) return j;
    const p = j.permissions;
    p.accessibility = !!(p.accessibility || st.tunnelPerms.accessibility);
    p.post_events = !!(p.post_events || st.tunnelPerms.post_events);
    p.listen_events = !!(p.listen_events || st.tunnelPerms.listen_events);
    return j;
  }

  async function call(cmd, args = {}, opts = {}) {
    const st = await resolveState();
    if (st.tunnel && AX_CMDS.has(cmd)) return await tunnelRaw(cmd, args, opts);
    const j = await directRaw(cmd, args, opts);
    if (cmd === 'status' || cmd === 'context') mergeEffectivePerms(j, st);
    return j;
  }

  return { call, directRaw, tunnelRaw, resolveState, AX_CMDS };
}
