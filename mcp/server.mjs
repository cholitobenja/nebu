#!/usr/bin/env node
// skydive-mac — servidor MCP (stdio) con los "ojos y manos" de macOS para Skydive.
// Protocolo: JSON-RPC 2.0, un mensaje JSON por línea (MCP stdio).
// Registra logs SOLO por stderr: stdout es del protocolo.

import { execFile, spawn } from 'node:child_process';
import { promisify } from 'node:util';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import os from 'node:os';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { createHelper } from '../agent/helper-bridge.mjs';

const execFileP = promisify(execFile);
let _pw = null;
async function requirePlaywright() {
  if (!_pw) _pw = await import('playwright-core');
  return _pw;
}
const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const SHOTS = path.join(ROOT, 'screenshots');
const PANEL_APP = path.join(ROOT, 'Nebu.app');
const PANEL_URL = 'http://127.0.0.1:47820';
const SERVER_INFO = { name: 'skydive-mac', version: '0.2.0' };
const PROTOCOL_FALLBACK = '2025-06-18';

function log(...a) {
  try { process.stderr.write('[skydive-mac] ' + a.map(String).join(' ') + '\n'); } catch {}
}

// ---------------------------------------------------------------- helper

const helperBridge = createHelper({ root: ROOT });
function helper(cmd, args = {}, opts = {}) {
  return helperBridge.call(cmd, args, { timeout: opts.timeout ?? 20000 });
}

function warningSuffix(j) {
  return j && j.warning ? `\n\n⚠️ ${j.warning}` : '';
}

// ---------------------------------------------------------------- herramientas

const PERM_HELP = {
  screen: 'Grabación de pantalla (hacer capturas). Ajustes del Sistema → Privacidad y Seguridad → Grabación de pantalla → activa OpenCode.',
  accessibility: 'Accesibilidad (mover mouse, clics y teclado). Ajustes del Sistema → Privacidad y Seguridad → Accesibilidad → activa OpenCode.',
  automation: 'Automatización (AppleScript controlando otras apps). Aparece solo la primera vez que se usa cada app; también en Ajustes → Privacidad y Seguridad → Automatización.',
  microphone: 'Micrófono (voz, se usará más adelante). Ajustes → Privacidad y Seguridad → Micrófono.',
  input: 'Monitoreo de entrada (no suele ser necesario para este agente).',
};

const PRIVACY_URLS = {
  screen: 'x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture',
  accessibility: 'x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility',
  automation: 'x-apple.systempreferences:com.apple.preference.security?Privacy_Automation',
  microphone: 'x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone',
  input: 'x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent',
};

function sleep(ms) { return new Promise((r) => setTimeout(r, ms)); }

// ---------------------------------------------------------------- panel flotante

async function panelFetch(pathname, opts = {}) {
  const res = await fetch(PANEL_URL + pathname, { ...opts, signal: AbortSignal.timeout(2000) });
  let j = {};
  try { j = await res.json(); } catch {}
  if (!res.ok || j.ok === false) throw new Error(j.error || `panel HTTP ${res.status}`);
  return j;
}

// Efectos visuales del agente (cursor animado, clics, texto) en el overlay de Nebu.app.
// Nunca lanzan error: si el panel no está, la acción real sigue funcionando igual.
async function fxCall(pathname, payload = {}, timeoutMs = 1600) {
  try {
    const res = await fetch(PANEL_URL + pathname, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(payload),
      signal: AbortSignal.timeout(timeoutMs),
    });
    return await res.json().catch(() => null);
  } catch {
    return null;
  }
}

// Posición actual de la punta del cursor del agente (coordenadas de pantalla, origen arriba-izquierda).
async function fxPos() {
  try {
    const res = await fetch(PANEL_URL + '/fx/pos', { signal: AbortSignal.timeout(1500) });
    const j = await res.json();
    if (j && j.ok && Number.isFinite(Number(j.x)) && Number.isFinite(Number(j.y))) return { x: Number(j.x), y: Number(j.y) };
  } catch {}
  return null;
}

async function hideSys() {
  await fxCall('/fx/syshide', {}, 500);
}

async function fxLabel(text, durationMs = 1400) {
  await fxCall('/fx/label', { text, duration_ms: durationMs }, 1200);
}

// Interfaz del usuario que Nebu nunca toca: OpenCode (donde lo controla) y Nebu mismo.
const PROTECTED_BUNDLES = new Set(['ai.opencode.desktop', 'local.dive.panel', 'com.trycua.driver']);
function isProtectedWin(w) {
  const app = String(w?.app || '').toLowerCase();
  const b = String(w?.bundle_id || '').toLowerCase();
  return PROTECTED_BUNDLES.has(b) || b.startsWith('local.dive') || app.includes('opencode') || app === 'nebu' || app === 'dive' || app === 'cua driver';
}
function findSystemDialog(windows) {
  const list = Array.isArray(windows) ? windows : [];
  return list.find((w) => {
    const app = String(w.app || ''), title = String(w.title || '');
    if (/^(osascript|System Events|SecurityAgent|CoreServicesUIAgent|UserNotificationCenter|universalAccessAuthWarn|com\.apple\.SecurityAgent)$/i.test(app)) return true;
    if (/SecurityAgent|CoreServicesUIAgent|UserNotificationCenter|universalAccessAuthWarn/i.test(app) && /(controlar|acceder|permitir|autorizar|permiso|privacidad|grabaci[oó]n|escucha|microf|access|allow|control)/i.test(title)) return true;
    return false;
  }) || null;
}

// Utilidades de texto para localizar controles por etiqueta visible (AX u OCR).
function cleanNorm(s) {
  return String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
    .replace(/[^a-z0-9ñ ]+/g, ' ').replace(/\s+/g, ' ').trim();
}
function textMatchScore(label, want, exact = false) {
  const t = cleanNorm(label), w = cleanNorm(want);
  if (!t || !w) return 0;
  if (exact) return t === w ? 100 : 0;
  if (t === w) return 100;
  if (t.includes(w)) return 76 - Math.min(15, Math.max(0, t.length - w.length) * 0.35);
  if (w.includes(t) && t.length >= 3) return 48 - Math.min(12, (w.length - t.length) * 0.3);
  const wt = w.split(' ').filter(Boolean);
  if (wt.length >= 2) {
    const hit = wt.filter((x) => t.includes(x)).length / wt.length;
    if (hit >= 0.75) return 40 * hit;
  }
  return 0;
}
function dedupeHits(list) {
  const out = [];
  for (const h of list) {
    if (!Number.isFinite(h.x) || !Number.isFinite(h.y)) continue;
    if (out.some((o) => Math.hypot(o.x - h.x, o.y - h.y) < 12)) continue;
    out.push(h);
  }
  return out;
}
function chooseBestCandidate(list, text) {
  if (!list.length) return null;
  const top = list[0];
  const rivals = list.slice(1).filter((c) => top.score - c.score < 6 && Math.hypot(c.x - top.x, c.y - top.y) > 14);
  if (rivals.length) {
    const desc = (c, i) => `${i + 1}) ${c.role || 'OCR'} "${String(c.label || '').slice(0, 60)}" @(${Math.round(c.x)},${Math.round(c.y)})`;
    throw new Error(`Coincidencia ambigua para "${text}": ${[top, ...rivals].slice(0, 4).map(desc).join(' · ')}. Usa un texto más específico, exact:true o indica x,y.`);
  }
  return top;
}

// Ventana objetivo aproximada para restringir OCR (sin contar apps protegidas ni overlays del sistema).
async function getTargetWindow(appHint = '') {
  let ctx = null;
  try { ctx = await helper('context', { limit: 60 }); } catch { return null; }
  const noise = /^(windowmanager|dock|control center|spotlight|notification center|wallpaper|systemuiserver)$/i;
  const wins = (Array.isArray(ctx.windows) ? ctx.windows : []).filter((w) => !isProtectedWin(w) && !noise.test(String(w.app || '').trim()) && w.width >= 90 && w.height >= 60);
  const hint = cleanNorm(String(appHint || '').replace(/\.app$/i, ''));
  if (hint) {
    return wins.find((w) => {
      const a = cleanNorm(w.app || ''), b = cleanNorm(w.bundle_id || '');
      return a.includes(hint) || hint.includes(a) || (b && (b.includes(hint) || hint.includes(b)));
    }) || null;
  }
  let last = null;
  try { last = JSON.parse(fs.readFileSync('/tmp/dive-input-target.json', 'utf8')); } catch {}
  if (last) {
    const w = wins.find((x) => (last.window_number && x.window_number === last.window_number) || (last.pid && x.pid === last.pid));
    if (w) return w;
  }
  const front = ctx.frontmost || {};
  if (front.pid && !isProtectedWin({ app: front.name, bundle_id: front.bundle_id })) {
    const w = wins.find((x) => x.pid === front.pid);
    if (w) return w;
  }
  return wins[0] || null;
}

async function resolveAxCandidates(text, { app = '', role = '', exact = false } = {}) {
  const payload = { text };
  if (app) payload.app = app;
  if (role) payload.role = role;
  let r; try { r = await helper('ax_find', payload, { timeout: 12000 }); } catch { return []; }
  const out = [];
  for (const m of (r.matches || [])) {
    if (m.enabled === false) continue;
    const label = String(m.label || ''), value = String(m.value || '');
    const sc = Math.max(textMatchScore(label, text, exact), textMatchScore(value, text, exact));
    if (sc <= 0) continue;
    out.push({ x: Number(m.x), y: Number(m.y), w: Number(m.w), h: Number(m.h), role: m.role || 'AX', label: label || value, value, score: sc + 4 });
  }
  out.sort((a, b) => b.score - a.score);
  return dedupeHits(out);
}

async function resolveOcrCandidates(text, { app = '', exact = false, region = null } = {}) {
  let win = null, reg = region;
  if (!reg) {
    win = await getTargetWindow(app);
    if (win) reg = { x: win.x, y: win.y, w: win.width, h: win.height };
  }
  const payload = { accurate: true };
  if (reg) for (const k of ['x', 'y', 'w', 'h']) if (Number.isFinite(Number(reg[k]))) payload[k] = Number(reg[k]);
  let r; try { r = await helper('ocr_screen', payload, { timeout: 30000 }); } catch { return []; }
  const out = [];
  for (const it of (r.items || [])) {
    const label = String(it.text || '');
    const sc = textMatchScore(label, text, exact);
    if (sc <= 0) continue;
    out.push({ x: Number(it.cx), y: Number(it.cy), w: Number(it.w), h: Number(it.h), role: 'OCR', label,
               score: sc + Math.min(12, (it.confidence || 0) * 12) + Math.min(6, (it.w * it.h) / 3500) });
  }
  out.sort((a, b) => b.score - a.score);
  return dedupeHits(out);
}

async function resolveSemanticTarget(text, opts = {}) {
  let ax = [], ocr = [];
  try { ax = await resolveAxCandidates(text, opts); } catch {}
  if (ax.length && ax[0].score >= 55) { const hit = chooseBestCandidate(ax, text); return { ...hit, source: 'AX' }; }
  try { ocr = await resolveOcrCandidates(text, opts); } catch {}
  if (ocr.length && (!ax.length || ocr[0].score >= ax[0].score - 4)) {
    return { ...chooseBestCandidate(ocr, text), source: 'OCR' };
  }
  if (ax.length) return { ...chooseBestCandidate(ax, text), source: 'AX' };
  throw new Error(`No encontré "${text}" ni por accesibilidad ni por OCR${opts.app ? ` en ${opts.app}` : ''}. Prueba ax_tree u ocr_screen para ver los textos disponibles, o pasa coordenadas x,y.`);
}

async function clickAtPoint(x, y, opts = {}) {
  const xi = Number(x), yi = Number(y);
  if (!Number.isFinite(xi) || !Number.isFinite(yi)) throw new Error('Coordenadas x,y inválidas.');
  const probe = await helper('probe_point', { x: xi, y: yi }, { timeout: 8000 });
  const win = probe.window || {};
  const el = probe.element || null;
  const meaningful = !!(el && !probe.generic_element && (el.label || el.role));
  let targetBits = `[${win.app || '?'}] "${win.title || ''}"`;
  if (meaningful) targetBits += ` · ${el.role}${el.label ? ` "${el.label}"` : ''}`;
  else if (el && el.role && !probe.generic_element) targetBits += ` · ${el.role}`;
  let ocrText = '';
  if (opts.resolved && opts.resolved.label) {
    targetBits += ` · ${opts.resolved.source === 'OCR' ? 'texto OCR' : 'elemento'} "${String(opts.resolved.label).slice(0, 90)}" (localizado por ${opts.resolved.source})`;
    ocrText = opts.resolved.source === 'OCR' ? String(opts.resolved.label) : '';
  } else if (!meaningful) {
    // Apps canvas/Electron sin AX: identificar por OCR el texto que hay justo bajo el punto antes de pulsar.
    try {
      const or = await helper('ocr_screen', { x: Math.max(0, Math.round(xi - 150)), y: Math.max(0, Math.round(yi - 42)), w: 300, h: 84 }, { timeout: 12000 });
      let best = null;
      for (const it of (or.items || [])) {
        const inside = xi >= it.x - 4 && xi <= it.x + it.w + 4 && yi >= it.y - 4 && yi <= it.y + it.h + 4;
        const dist = Math.hypot(xi - it.cx, yi - it.cy);
        const sc = inside ? 100 - dist * 0.2 : (dist < 60 ? 60 - dist * 0.6 : 0);
        if (sc > 0 && (!best || sc > best.sc)) best = { it, sc };
      }
      if (best) { ocrText = String(best.it.text || '').trim(); targetBits += ` · texto visible OCR "${ocrText.slice(0, 90)}"`; }
    } catch {}
  }
  const warnings = [];
  if (probe.in_titlebar) warnings.push('⚠ El punto cae en la zona superior / barra de título de la ventana; si no querías tocar la barra de título, no hace falta: elige el control con click {text:"..."}.');
  if (!meaningful && !ocrText) warnings.push('⚠ No se detectó texto ni control accesible bajo el punto; se hizo clic igual en la ventana (verifica la captura antes de repetir).');
  const payload = { x: xi, y: yi, button: opts.button || 'left', count: Number(opts.count) || 1, modifiers: opts.modifiers || [] };
  // Movimiento del cursor overlay (rápido) y clic real en paralelo: menos latencia, misma precisión.
  const moveP = fxCall('/fx/move', { x: xi, y: yi }, 900);
  const clickP = helper('click', payload);
  let r;
  try { [, r] = await Promise.all([moveP, clickP]); }
  catch (e) { await moveP.catch(() => {}); throw new Error(e?.message || String(e)); }
  invalidateShotCache();
  await fxCall('/fx/click', { x: r.x, y: r.y, button: payload.button, count: payload.count }, 800);
  let line = `Clic ${payload.button} x${payload.count} en (${r.x}, ${r.y}) enviado → ${targetBits}.`;
  if (warnings.length) line += '\n' + warnings.join('\n');
  return { text: line + warningSuffix(r), r, probe, targetBits, ocrText };
}

async function ensurePanel() {
  try { await panelFetch('/health'); return false; } catch {}
  try {
    await execFileP('/usr/bin/open', ['-g', PANEL_APP], { timeout: 10000 });
  } catch (e) {
    throw new Error('No se pudo lanzar Nebu.app: ' + (e?.message || e));
  }
  for (let i = 0; i < 30; i++) {
    await sleep(120);
    try { await panelFetch('/health'); return true; } catch {}
  }
  throw new Error('El panel flotante no arrancó a tiempo (revisa que exista ~/skydive/Nebu.app y que el puerto 47820 esté libre).');
}

async function ensureShotsDir() {
  await fsp.mkdir(SHOTS, { recursive: true });
}

async function pruneShots(keep = 12) {
  try {
    const files = (await fsp.readdir(SHOTS))
      .filter((f) => f.startsWith('shot-') && f.endsWith('.jpg'))
      .sort()
      .reverse();
    for (const old of files.slice(keep)) {
      await fsp.unlink(path.join(SHOTS, old)).catch(() => {});
    }
  } catch {}
}

// Caché de la última captura: si el modelo vuelve a pedir screenshot sin haber actuado,
// se devuelve la misma imagen al instante (ahorra ~0,5-1 s y tokens de visión).
let shotCache = null; // { key, at, content }
function invalidateShotCache() { shotCache = null; }

async function doScreenshot(args) {
  const st = await helper('status');
  if (!st.permissions.screen_recording) {
    throw new Error(
      'Falta el permiso de Grabación de pantalla; no puedo capturar la pantalla todavía.\n' +
      'Pide al usuario activar OpenCode en: ' + PERM_HELP.screen + '\n' +
      'Opcional: `permissions` con {"op":"request"} muestra el aviso del sistema, y `open_privacy_settings` con {"pane":"screen"} abre el panel. Después de activarlo, reintenta (puede requerir reiniciar OpenCode).'
    );
  }
  await ensureShotsDir();
  const screensOrdered = [...st.screens.filter((s) => s.main), ...st.screens.filter((s) => !s.main)];
  const main = screensOrdered[0];
  if (!main) throw new Error('No se detectó ninguna pantalla.');
  let screenIdx = 0;
  if (args?.screen !== undefined && args.screen !== null && args.screen !== '') {
    const n = Number(args.screen);
    if (Number.isFinite(n)) screenIdx = Math.max(0, Math.min(screensOrdered.length - 1, Math.round(n)));
  }
  const targetScreen = screensOrdered[screenIdx] || main;

  const region = (Number.isFinite(Number(args?.x)) && Number.isFinite(Number(args?.y)) && Number.isFinite(Number(args?.width)) && Number.isFinite(Number(args?.height)))
    ? { x: Number(args.x), y: Number(args.y), width: Number(args.width), height: Number(args.height) } : null;
  const winQuery = args?.window || args?.app || args?.title_contains ? { app: args?.app ? String(args.app) : (args?.window ? String(args.window) : ''), title: args?.title_contains ? String(args.title_contains) : '' } : null;
  let win = null;
  if (winQuery) {
    const ctx = await helper('context', { limit: 60 });
    const needle = winQuery.app.toLowerCase().replace(/\.app$/, '');
    const tneedle = winQuery.title.toLowerCase();
    win = (ctx.windows || []).find((w) => {
      if (isProtectedWin(w)) return false;
      const hay = `${w.app || ''} ${w.bundle_id || ''}`.toLowerCase();
      const appOk = !needle || hay.includes(needle) || needle.includes(String(w.app || '').toLowerCase());
      const titleOk = !tneedle || String(w.title || '').toLowerCase().includes(tneedle);
      return appOk && titleOk && w.window_number > 0;
    }) || null;
    if (!win) throw new Error(`No encontré una ventana visible que coincida con ${JSON.stringify(args?.window || args?.app || args?.title_contains)}. Usa get_context para ver las ventanas.`);
  }
  const display = args?.display === 'all' ? 'all' : 'main';
  const maxWidth = Math.max(320, Math.min(2400, Number(args?.max_width) || 1400));
  const quality = Math.max(30, Math.min(95, Number(args?.quality) || 68));
  const cacheKey = `${display}|s${screenIdx}|${maxWidth}|${quality}|${region ? JSON.stringify(region) : ''}|${win ? win.window_number + ':' + win.x + ',' + win.y + ',' + win.width + ',' + win.height : ''}|${winQuery ? JSON.stringify(winQuery) : ''}`;
  if (shotCache && shotCache.key === cacheKey && Date.now() - shotCache.at < 8000) {
    return shotCache.content.map((c) => (c.type === 'text')
      ? { ...c, text: c.text + '\n(Nota: captura en caché; no hubo acciones desde la última captura, la pantalla no cambió.)' }
      : c);
  }
  const stamp = new Date().toISOString().replace(/[-:T]/g, '').slice(0, 14) + '-' + String(Date.now() % 1000).padStart(3, '0');
  const raw = path.join(SHOTS, `raw-${stamp}.png`);
  const out = path.join(SHOTS, `shot-${stamp}.jpg`);
  let content = null;
  try {
    // ocultar Nebu (panel/pet) y el cursor overlay durante la captura
    try { await panelFetch('/hide-for-shot', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' }); } catch {}
    await fxCall('/fx/hide', {}, 700);
    await sleep(90);
    const capArgs = ['-x', '-t', 'png'];
    if (win) {
      capArgs.push('-o', '-l', String(win.window_number), raw);
    } else if (region) {
      capArgs.push('-R', `${Math.round(region.x)},${Math.round(region.y)},${Math.round(region.width)},${Math.round(region.height)}`, raw);
    } else {
      capArgs.push('-D', String(screenIdx + 1));
      capArgs.push(raw);
    }
    await execFileP('/usr/sbin/screencapture', capArgs, { timeout: 20000 });
    await fsp.access(raw);
    const targetMax = (win || region) ? maxWidth : Math.min(Math.max(targetScreen.width, targetScreen.height), maxWidth);
    await execFileP('/usr/bin/sips', ['-s', 'format', 'jpeg', '-s', 'formatOptions', String(Math.round(quality)), '-Z', String(Math.round(targetMax)), raw, '--out', out], { timeout: 20000 });
    const info = await execFileP('/usr/bin/sips', ['-g', 'pixelWidth', '-g', 'pixelHeight', out]);
    const iw = Number((info.stdout.match(/pixelWidth:\s*(\d+)/) || [])[1]);
    const ih = Number((info.stdout.match(/pixelHeight:\s*(\d+)/) || [])[1]);
    if (!iw || !ih) throw new Error('No se pudo leer el tamaño de la captura.');
    const box = win ? { x: win.x, y: win.y, width: win.width, height: win.height } : (region || { x: targetScreen.origin_x, y: targetScreen.origin_y, width: targetScreen.width, height: targetScreen.height });
    const scaleX = box.width / iw, scaleY = box.height / ih;
    const scale = (Math.abs(scaleX - scaleY) / Math.max(scaleX, scaleY) < 0.03) ? (scaleX + scaleY) / 2 : null;
    const shotLines = [];
    if (win) shotLines.push(`Captura de la ventana [${win.app}] "${win.title || ''}" (id ${win.window_number}).`);
    else if (region) shotLines.push(`Captura de la región x=${box.x}, y=${box.y}, ${box.width}x${box.height} puntos.`);
    else shotLines.push(`Captura de pantalla ${screenIdx} (${targetScreen.main ? 'principal' : 'secundaria'}) ${targetScreen.width}x${targetScreen.height} puntos en (${Math.round(targetScreen.origin_x)}, ${Math.round(targetScreen.origin_y)}).`);
    shotLines.push(`Archivo: ${out} (también puedes abrirlo con la herramienta read si la imagen adjunta no llega).`);
    shotLines.push(`Imagen: ${iw}x${ih} px. Origen en pantalla de la imagen: (${Math.round(box.x)}, ${Math.round(box.y)}) puntos (origen arriba-izquierda).`);
    if (scale) {
      shotLines.push(`coordinate_scale = ${scale.toFixed(4)} → pantalla_x = ${Math.round(box.x)} + img_x × ${scale.toFixed(4)} ; pantalla_y = ${Math.round(box.y)} + img_y × ${scale.toFixed(4)}.`);
    } else {
      shotLines.push(`scale_x = ${scaleX.toFixed(4)}, scale_y = ${scaleY.toFixed(4)} → pantalla_x = ${Math.round(box.x)} + img_x × ${scaleX.toFixed(4)} ; pantalla_y = ${Math.round(box.y)} + img_y × ${scaleY.toFixed(4)}.`);
    }
    if (!win && !region && screensOrdered.length > 1) shotLines.push('Pantallas detectadas (índice → tamaño+origen): ' + screensOrdered.map((s, i) => `${i}=${s.main ? 'principal' : 'secundaria'} ${s.width}x${s.height}+${s.origin_x}+${s.origin_y}`).join('; ') + '. Usa screenshot con {screen: N} para otra pantalla.');
    const text = shotLines.join('\n');
    const b64 = (await fsp.readFile(out)).toString('base64');
    pruneShots().catch(() => {});
    content = [{ type: 'text', text }, { type: 'image', data: b64, mimeType: 'image/jpeg' }];
    shotCache = { key: cacheKey, at: Date.now(), content };
    return content;
  } finally {
    fsp.unlink(raw).catch(() => {});
    fxCall('/fx/show', {}, 700).catch(() => {});
    try { await panelFetch('/show-after-shot', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' }); } catch {}
  }
}

const txt = (t) => ({ content: [{ type: 'text', text: t }] });
const errTxt = (t) => ({ content: [{ type: 'text', text: 'Error: ' + t }], isError: true });

const TOOLS = [
  {
    name: 'screenshot',
    description: 'Toma una captura de pantalla y la devuelve como imagen (JPEG) para que puedas ver la pantalla. Devuelve también coordinate_scale: multiplica las coordenadas de la imagen por ese valor (y súmalo si se indica origen) para obtener coordenadas en puntos que entienden click/drag/scroll. Haz una captura antes de decidir clics y otra después para verificar.',
    inputSchema: {
      type: 'object',
      properties: {
        display: { type: 'string', enum: ['main', 'all'], description: "'main' (por defecto): pantalla principal. 'all': todas las pantallas." },
        screen: { type: 'integer', description: 'Índice de pantalla (0=principal, 1=secundaria, … ver get_context) para capturar esa pantalla completa con sus coordenadas.' },
        max_width: { type: 'integer', description: 'Ancho máximo de la imagen en px (por defecto 1400).' },
        quality: { type: 'integer', description: 'Calidad JPEG 30–95 (por defecto 68).' },
        x: { type: 'number', description: 'Opcional: captura SOLO una región: X en puntos (origen arriba-izquierda).' },
        y: { type: 'number', description: 'Opcional: región Y en puntos.' },
        width: { type: 'number', description: 'Opcional: ancho de la región en puntos.' },
        height: { type: 'number', description: 'Opcional: alto de la región en puntos.' },
        window: { type: 'string', description: 'Opcional: captura SOLO una ventana por nombre de app o parte del título (ej. "Calculator" o "Documento"). No importa si está tapada por otras ventanas ni dónde esté; devuelve su origen en pantalla.' },
        app: { type: 'string', description: 'Opcional: nombre/bundle de la app de la ventana a capturar.' },
        title_contains: { type: 'string', description: 'Opcional: filtra la ventana por texto del título.' },
      },
    },
    annotations: { readOnlyHint: true },
  },
  {
    name: 'click',
    description: 'Clic preciso y verificado. PREFERIDO: pasa text con el texto visible del control a pulsar (ej. {"text":"Enviar"} o {"text":"Escribe un mensaje"}); se localiza por accesibilidad y, si no hay AX, por OCR, y se verifica el elemento antes de pulsar. También acepta x,y en puntos para iconos/canvas sin texto: antes de pulsar comprueba la ventana y el elemento AX (o el texto OCR) bajo el punto. Clic de fondo dirigido a esa ventana, sin tocar el cursor del usuario ni robar foco; se niega sobre OpenCode/Nebu. button?, count?, modifiers?, app?, role?, exact?.',
    inputSchema: {
      type: 'object',
      properties: {
        x: { type: 'number', description: 'Coordenada X en puntos (solo si no usas text).' },
        y: { type: 'number', description: 'Coordenada Y en puntos (solo si no usas text).' },
        text: { type: 'string', description: 'Texto visible del botón/campo/enlace a pulsar (recomendado). Se resuelve por AX y si no por OCR.' },
        role: { type: 'string', description: 'Opcional con text: rol AX preferido (AXButton, AXLink, AXTextField…).' },
        app: { type: 'string', description: 'Opcional con text: app destino (por defecto, la última usada).' },
        exact: { type: 'boolean', description: 'Opcional con text: exigir coincidencia exacta.' },
        button: { type: 'string', enum: ['left', 'right', 'middle'], description: 'Botón del mouse (por defecto left).' },
        count: { type: 'integer', description: 'Número de clics: 1, 2 (doble) o 3 (por defecto 1).' },
        modifiers: { type: 'array', items: { type: 'string' }, description: 'Modificadores mantenidos: "cmd", "shift", "alt", "ctrl".' },
      },
    },
  },
  {
    name: 'drag',
    description: 'Arrastra desde (from_x, from_y) hasta (to_x, to_y) en puntos, con movimiento intermedio suave. Útil para seleccionar texto, mover ventanas, deslizar, etc.',
    inputSchema: {
      type: 'object',
      properties: {
        from_x: { type: 'number' }, from_y: { type: 'number' },
        to_x: { type: 'number' }, to_y: { type: 'number' },
        duration_ms: { type: 'integer', description: 'Duración del arrastre en ms (por defecto 400).' },
        modifiers: { type: 'array', items: { type: 'string' } },
      },
      required: ['from_x', 'from_y', 'to_x', 'to_y'],
    },
  },
  {
    name: 'scroll',
    description: 'Hace scroll (rueda del mouse) en la posición (x, y) o donde esté el cursor. dy positivo = hacia arriba (ver contenido anterior), dy negativo = hacia abajo. dx positivo = derecha. Unidades en píxeles (ej. 400 ≈ varias líneas).',
    inputSchema: {
      type: 'object',
      properties: {
        dy: { type: 'integer', description: 'Scroll vertical en px (positivo = arriba).' },
        dx: { type: 'integer', description: 'Scroll horizontal en px (positivo = derecha).' },
        x: { type: 'number', description: 'Posición X opcional para poner el cursor antes.' },
        y: { type: 'number', description: 'Posición Y opcional.' },
      },
    },
  },
  {
    name: 'type_text',
    description: 'Escribe texto (Unicode, incluidos acentos y emojis) dirigido a la app donde Nebu hizo clic o abrió por última vez (o la que pases en app/pid). No mueve el cursor del usuario ni escribe en OpenCode/Nebu. Haz clic primero en el campo correcto y verifica con screenshot antes de escribir. Para texto largo, portapapeles + press_key cmd+v.',
    inputSchema: {
      type: 'object',
      properties: {
        text: { type: 'string', description: 'Texto a escribir.' },
        app: { type: 'string', description: 'Opcional: app destino (nombre o bundle id). Por defecto, la última ventana donde Nebu hizo clic o abrió.' },
      },
      required: ['text'],
    },
  },
  {
    name: 'press_key',
    description: 'Presiona una tecla o atajo dirigido a la app donde Nebu hizo clic o abrió por última vez (o la que pases en app/pid), sin mover el cursor del usuario ni afectar a la app que el usuario tenga enfrente. Teclas: "return", "tab", "escape", "backspace", "delete", "left", "right", "up", "down", "space", "home", "end", "pageup", "pagedown", "f1".."f12" o letra/número/símbolo. modifiers: ["cmd","shift","alt","ctrl"].',
    inputSchema: {
      type: 'object',
      properties: {
        key: { type: 'string', description: 'Nombre de la tecla o carácter.' },
        modifiers: { type: 'array', items: { type: 'string' }, description: 'Opcional: "cmd", "shift", "alt", "ctrl".' },
        app: { type: 'string', description: 'Opcional: app destino (nombre o bundle id). Por defecto, la última ventana donde Nebu hizo clic o abrió.' },
      },
      required: ['key'],
    },
  },
  {
    name: 'opencode_send',
    description: 'Escribe y ENVÍA un mensaje en el chat de la app OpenCode (como si el usuario lo escribiera y pulsara Enter), de forma directa y verificada. Úsala SOLO cuando el usuario te pida explícitamente decirle, preguntarle, pedirle o escribirle algo a OpenCode (p. ej. "dile a OpenCode que...", "mándale esta instrucción a OpenCode"). Trae OpenCode al frente, localiza su campo de mensaje por accesibilidad, escribe el texto (admite varias líneas), pulsa Enter y comprueba que se envió. Si el usuario tenía un borrador sin enviar, lo conserva y lo restaura. No uses click/type_text/press_key sobre OpenCode (sigue protegido para esas herramientas).',
    inputSchema: {
      type: 'object',
      properties: {
        text: { type: 'string', description: 'Mensaje completo a escribir y enviar en OpenCode (puede tener varias líneas).' },
      },
      required: ['text'],
    },
  },
  {
    name: 'get_context',
    description: 'Devuelve el contexto actual del escritorio: app en primer plano, ventanas visibles (app, título, posición y tamaño en puntos, ordenadas de adelante hacia atrás), pantallas y estado de permisos. Úsalo para saber qué hay abierto antes de actuar.',
    inputSchema: { type: 'object', properties: { limit: { type: 'integer', description: 'Máximo de ventanas (por defecto 25).' } } },
    annotations: { readOnlyHint: true },
  },
  {
    name: 'open_app',
    description: 'Abre o trae al frente una aplicación de macOS SIN hacer clics extra (ni en la barra de título ni arriba): solo la activa y devuelve su ventana. Puedes pasar name (ej. "Blender", "Mail", "Safari", "Finder", "Claude"), bundle_id (ej. "com.apple.Mail") o path (ej. "/Applications/Blender.app"). Después usa click {text} o ax_tree/click_element para ir directo al control que necesitas.',
    inputSchema: {
      type: 'object',
      properties: {
        name: { type: 'string' },
        bundle_id: { type: 'string' },
        path: { type: 'string' },
      },
    },
  },
  {
    name: 'open_url',
    description: 'Abre una URL en el navegador por defecto (http/https/mailto u otro esquema).',
    inputSchema: { type: 'object', properties: { url: { type: 'string' } }, required: ['url'] },
  },
  {
    name: 'applescript',
    description: 'Ejecuta un script de AppleScript/osascript (JavaScript for Automation no; solo AppleScript). Úsalo para automatizar apps con diccionario AppleScript (Mail, Finder, Calendar, Safari, System Events...). La primera vez macOS pedirá permiso de Automatización para la app destino.',
    inputSchema: {
      type: 'object',
      properties: {
        script: { type: 'string', description: 'Código AppleScript. Ej.: \'tell application "Mail" to get name of every account\'' },
        timeout_ms: { type: 'integer', description: 'Tiempo máximo en ms (por defecto 30000, máx 120000).' },
      },
      required: ['script'],
    },
  },
  {
    name: 'clipboard',
    description: 'Lee o escribe el portapapeles del sistema. action "get" devuelve el texto actual; action "set" con text lo reemplaza. Muy útil para pegar texto largo con press_key cmd+v.',
    inputSchema: {
      type: 'object',
      properties: {
        action: { type: 'string', enum: ['get', 'set'] },
        text: { type: 'string', description: 'Requerido para action "set".' },
      },
      required: ['action'],
    },
  },
  {
    name: 'wait',
    description: 'Espera unos segundos (0.05–30) y devuelve el control. Úsalo tras abrir una app o lanzar una acción antes de tomar la siguiente captura.',
    inputSchema: {
      type: 'object',
      properties: { seconds: { type: 'number', description: 'Segundos a esperar (por defecto 1).' } },
    },
  },
  {
    name: 'permissions',
    description: 'Consulta o solicita los permisos de macOS que necesita el agente. op "status" (por defecto) devuelve qué falta y cómo activarlo; op "request" muestra los avisos del sistema para Grabación de pantalla y Accesibilidad.',
    inputSchema: {
      type: 'object',
      properties: { op: { type: 'string', enum: ['status', 'request'], description: 'status (defecto) o request.' } },
    },
  },
  {
    name: 'open_privacy_settings',
    description: 'Abre directamente el panel de Ajustes del Sistema → Privacidad y Seguridad correspondiente (screen, accessibility, automation, microphone, input).',
    inputSchema: {
      type: 'object',
      properties: { pane: { type: 'string', enum: ['screen', 'accessibility', 'automation', 'microphone', 'input'] } },
      required: ['pane'],
    },
  },
  {
    name: 'wait_stable',
    description: 'Espera a que la interfaz de la app destino (o la última tocada) deje de cambiar (misma firma AX durante quiet_ms seguidos). Úsala tras abrir/cerrar diálogos, cargar datos o navegar para no capturar a medias; si tarda demasiado, usa wait_for o screenshot.',
    inputSchema: {
      type: 'object',
      properties: {
        app: { type: 'string', description: 'Opcional: app destino (nombre o bundle).' },
        quiet_ms: { type: 'integer', description: 'Tiempo sin cambios para considerar estable (por defecto 650).' },
        timeout_ms: { type: 'integer', description: 'Tiempo máximo de espera (por defecto 10000).' },
        interval_ms: { type: 'integer', description: 'Intervalo de sondeo (por defecto 260).' },
      },
    },
    annotations: { readOnlyHint: true },
  },
  {
    name: 'ocr_screen',
    description: 'OCR local (Vision) sobre la pantalla o una región: devuelve los textos visibles con su coordenada central (puntos de pantalla). Úsalo cuando la app no tenga árbol de accesibilidad útil (canvas, juegos, iconos) o para localizar texto en cualquier app. Luego puedes usar click_text o click.',
    inputSchema: {
      type: 'object',
      properties: {
        x: { type: 'number' }, y: { type: 'number' }, w: { type: 'number' }, h: { type: 'number' },
        query: { type: 'string', description: 'Opcional: filtra textos que contengan esto.' },
        min_conf: { type: 'number', description: 'Confianza mínima 0–1 (por defecto 0.25).' },
        limit: { type: 'integer', description: 'Máximo de líneas a devolver (por defecto 35).' },
        accurate: { type: 'boolean', description: 'OCR más preciso (.more lento pero mejor para localizar controles).' },
      },
    },
    annotations: { readOnlyHint: true },
  },
  {
    name: 'click_text',
    description: 'Localiza por OCR preciso (Vision .accurate) el texto visible que coincida (exacto o contenido) y pulsa su centro con clic de fondo verificado (sin mover el cursor del usuario; se niega sobre OpenCode/Nebu). Ideal para apps sin accesibilidad. Si hay varias coincidencias ambiguas lo indica en vez de adivinar.',
    inputSchema: {
      type: 'object',
      properties: {
        text: { type: 'string', description: 'Texto visible a pulsar.' },
        app: { type: 'string', description: 'Opcional: limita la búsqueda a la ventana de esta app.' },
        exact: { type: 'boolean', description: 'Exigir coincidencia exacta del texto.' },
        x: { type: 'number' }, y: { type: 'number' }, w: { type: 'number' }, h: { type: 'number' },
        count: { type: 'integer', description: 'Clics: 1, 2 o 3.' },
        button: { type: 'string', enum: ['left', 'right', 'middle'] },
      },
      required: ['text'],
    },
  },
  {
    name: 'ax_menu',
    description: 'Pulsa una opción de la barra de menús de la app destino por accesibilidad (AXPress), sin coordenadas ni cursor. Ej.: path ["Archivo","Guardar"], "Edición > Buscar > Buscar…". Primero puedes probar; si no existe devuelve los menús disponibles.',
    inputSchema: {
      type: 'object',
      properties: {
        path: { oneOf: [{ type: 'string' }, { type: 'array', items: { type: 'string' } }], description: 'Ruta de menús: "Archivo > Guardar" o ["Archivo","Guardar"].' },
        app: { type: 'string', description: 'Opcional: app destino.' },
      },
      required: ['path'],
    },
  },
  {
    name: 'bring_to_front',
    description: 'Trae al frente (activa) la ventana de la app destino sin mover el cursor del usuario. Úsalo cuando la ventana esté tapada o para enfocar una app antes de usar ax_menu/teclado. No permite OpenCode ni Nebu.',
    inputSchema: {
      type: 'object',
      properties: { app: { type: 'string', description: 'Nombre o bundle id de la app.' } },
      required: ['app'],
    },
  },
  {
    name: 'browser_open',
    description: 'Abre una URL en el navegador real de Nebu (Chromium/Brave headless vía Playwright, DOM completo, sin afectar tu cursor ni tus ventanas). Devuelve título, URL y texto. Luego usa browser_read (text/links/html), browser_click (por texto/selector), browser_fill, browser_press, browser_tab y browser_downloads.',
    inputSchema: {
      type: 'object',
      properties: { url: { type: 'string' }, new_tab: { type: 'boolean', description: 'Abrir en pestaña nueva.' } },
      required: ['url'],
    },
  },
  {
    name: 'browser_read',
    description: 'Lee la página activa del navegador de Nebu: format "text" (texto visible), "links" (lista texto → URL) o "html".',
    inputSchema: {
      type: 'object',
      properties: { format: { type: 'string', enum: ['text', 'links', 'html'] }, max_chars: { type: 'integer' } },
    },
    annotations: { readOnlyHint: true },
  },
  {
    name: 'browser_click',
    description: 'Pulsa un elemento de la página por su texto visible (text), rol+nombre (role "button"/"link"/"tab"… + text) o selector CSS. Si wait_download=true espera una descarga y la guarda en ~/Downloads devolviendo la ruta.',
    inputSchema: {
      type: 'object',
      properties: {
        text: { type: 'string' }, selector: { type: 'string' },
        role: { type: 'string' }, exact: { type: 'boolean' },
        wait_download: { type: 'boolean' }, download_timeout_ms: { type: 'integer' },
      },
    },
  },
  {
    name: 'browser_fill',
    description: 'Rellena un campo del formulario de la página activa por selector CSS, label (etiqueta accesible) o placeholder.',
    inputSchema: {
      type: 'object',
      properties: { selector: { type: 'string' }, label: { type: 'string' }, placeholder: { type: 'string' }, text: { type: 'string' }, exact: { type: 'boolean' } },
      required: ['text'],
    },
  },
  {
    name: 'browser_press',
    description: 'Pulsa una tecla en la página activa (ej. "Enter", "Tab", "Escape", "Control+A").',
    inputSchema: { type: 'object', properties: { key: { type: 'string' } }, required: ['key'] },
  },
  {
    name: 'browser_tab',
    description: 'Gestiona pestañas del navegador de Nebu: action list (lista), new (nueva, opcional url), switch (index), close (index).',
    inputSchema: {
      type: 'object',
      properties: { action: { type: 'string', enum: ['list', 'new', 'switch', 'close'] }, index: { type: 'integer' }, url: { type: 'string' } },
    },
  },
  {
    name: 'browser_downloads',
    description: 'Lista las descargas hechas en esta sesión del navegador de Nebu y su ruta en ~/Downloads.',
    inputSchema: { type: 'object', properties: {} },
    annotations: { readOnlyHint: true },
  },
  {
    name: 'browser_close',
    description: 'Cierra el navegador interno de Nebu (libera memoria; se reabre solo con browser_open).',
    inputSchema: { type: 'object', properties: {} },
  },
  {
    name: 'ax_tree',
    description: 'Lee el árbol de accesibilidad (AX) de la app destino (la última donde Nebu hizo clic/abrió, o la que pases en app/pid) y devuelve una lista numerada de elementos interactivos: [índice] Rol "etiqueta" {acciones} @x,y wxh, más el texto visible. Es más rápido y fiable que mirar la pantalla: úsalo antes de hacer clic por coordenadas. No funciona bien en canvas/WebGL (Blender); ahí usa screenshot.',
    inputSchema: {
      type: 'object',
      properties: {
        app: { type: 'string', description: 'Opcional: nombre o bundle id de la app.' },
        max_nodes: { type: 'integer', description: 'Máximo de nodos a recorrer (por defecto 520).' },
        query: { type: 'string', description: 'Opcional: filtra elementos que contengan este texto.' },
      },
    },
    annotations: { readOnlyHint: true },
  },
  {
    name: 'click_element',
    description: 'Pulsa un elemento accesible por su índice (de la última llamada ax_tree) o por su etiqueta/texto y rol (ej. label "Enviar", role "AXButton"). Usa AXPress (o foco en campos de texto); si no hay acción AX, hace clic de fondo en su centro sin mover el cursor del usuario. Se niega en OpenCode/Nebu y en modo solo lectura.',
    inputSchema: {
      type: 'object',
      properties: {
        index: { type: 'integer', description: 'Índice devuelto por ax_tree (preferido si acabas de llamarlo).' },
        label: { type: 'string', description: 'Texto/etiqueta del elemento (alternativa al índice).' },
        role: { type: 'string', description: 'Opcional: rol AX (AXButton, AXLink, AXTextField, AXMenuItem…).' },
        app: { type: 'string', description: 'Opcional: app destino.' },
      },
    },
  },
  {
    name: 'wait_for',
    description: 'Espera inteligente por eventos en vez de dormir a ciegas: kind "window" (aparece una ventana de app; opcional title_contains), "window_gone", "text" (aparece un texto/elemento accesible en la app destino), "text_gone", "file" (existe la ruta) o "file_gone". Devuelve en cuanto ocurre; si no, error tras timeout_ms (por defecto 10000, máx 120000).',
    inputSchema: {
      type: 'object',
      properties: {
        kind: { type: 'string', enum: ['window', 'window_gone', 'text', 'text_gone', 'file', 'file_gone'] },
        app: { type: 'string', description: 'Para window/text: nombre o bundle id de la app.' },
        title_contains: { type: 'string', description: 'Para window/window_gone: texto del título.' },
        text: { type: 'string', description: 'Para text/text_gone: texto o etiqueta a esperar.' },
        role: { type: 'string', description: 'Opcional para text: rol AX.' },
        path: { type: 'string', description: 'Para file/file_gone: ruta (admite ~).' },
        timeout_ms: { type: 'integer', description: 'Tiempo máximo (por defecto 10000).' },
        interval_ms: { type: 'integer', description: 'Intervalo de sondeo (por defecto 350).' },
      },
      required: ['kind'],
    },
  },
  {
    name: 'panel_say',
    description: 'Muestra un mensaje al usuario en el panel flotante de Nebu (la píldora de la esquina) y lo deja en su historial. Úsalo para que el usuario vea tu avance sin mirar el chat: "status" = paso actual en curso (píldora), "done" = resultado listo, "question" = necesitas respuesta (despliega el panel), "error" = fallo, "info" = aviso normal. Si el panel no está abierto, lo arranca solo. Mensajes cortos, en texto plano, sin markdown. El panel muestra el estado; la conversación completa sigue en OpenCode (o por voz más adelante).',
    inputSchema: {
      type: 'object',
      properties: {
        text: { type: 'string', description: 'Mensaje breve para el usuario (1–2 frases).' },
        kind: { type: 'string', enum: ['status', 'info', 'done', 'question', 'error'], description: 'status (paso actual), done (resultado), question (pregunta), error (fallo), info (aviso). Por defecto info.' },
      },
      required: ['text'],
    },
  },
];

// ---------------------------------------------------------------- navegador real (Playwright + Brave headless)

const browserState = { browser: null, ctx: null, page: null, downloads: [] };
const dlSaved = new WeakMap();

async function browserEnsure() {
  if (browserState.browser && browserState.browser.isConnected() && browserState.ctx) {
    if (!browserState.page || browserState.page.isClosed()) await browserNewPage();
    return browserState;
  }
  const { chromium } = await requirePlaywright();
  const exe = '/Applications/Brave Browser.app/Contents/MacOS/Brave Browser';
  if (!fs.existsSync(exe)) throw new Error('No encontré Brave Browser para el navegador de Nebu.');
  const browser = await chromium.launch({ executablePath: exe, headless: true, args: ['--no-first-run', '--no-default-browser-check', '--disable-features=Translate', '--disable-background-networking'] });
  const ctx = await browser.newContext({ locale: 'es-CL', acceptDownloads: true, viewport: { width: 1280, height: 800 } });
  browserState.browser = browser; browserState.ctx = ctx; browserState.page = null; browserState.downloads = [];
  await browserNewPage();
  return browserState;
}

async function saveDownload(d) {
  if (dlSaved.has(d)) return dlSaved.get(d);
  const p = (async () => {
    try {
      const fn = (d.suggestedFilename() || ('descarga-' + Date.now())).replace(/[\/]/g, '_');
      let dest = path.join(os.homedir(), 'Downloads', fn);
      const ext = path.extname(fn), base = dest.slice(0, dest.length - ext.length);
      let i = 1;
      while (fs.existsSync(dest)) dest = `${base}-${i++}${ext}`;
      await d.saveAs(dest);
      browserState.downloads.unshift({ file: dest, url: d.url(), name: path.basename(dest), at: Date.now() });
      return dest;
    } catch { return null; }
  })();
  dlSaved.set(d, p);
  return p;
}

async function browserNewPage(url) {
  const page = await browserState.ctx.newPage();
  browserState.page = page;
  page.setDefaultTimeout(15000);
  page.setDefaultNavigationTimeout(30000);
  page.on('download', (d) => { saveDownload(d).catch(() => {}); });
  page.on('dialog', (d) => { d.accept().catch(() => {}); });
  if (url) await page.goto(url, { waitUntil: 'domcontentloaded' });
  return page;
}

async function pageSummary(page, max = 700) {
  const title = await page.title().catch(() => '');
  let text = '';
  try { text = await page.locator('body').innerText({ timeout: 4000 }); } catch {}
  text = String(text || '').replace(/\n{3,}/g, '\n\n').trim();
  return { title, url: page.url(), text: text.slice(0, max), textLen: text.length };
}
const summarizeText = (sm) => `Página: ${sm.title || '(sin título)'}\nURL: ${sm.url}\nTexto (${Math.min(sm.text.length, sm.textLen)} de ${sm.textLen} car.):\n${sm.text}`;

async function pickVisible(locator) {
  const n = Math.min(await locator.count(), 12);
  for (let i = 0; i < n; i++) {
    const l = locator.nth(i);
    if (await l.isVisible().catch(() => false)) return l;
  }
  return locator.first();
}

function normalizeUrl(u) {
  const s = String(u || '').trim();
  if (!s) return s;
  if (/^[a-z][a-z0-9+.-]*:/i.test(s)) return s;
  return 'https://' + s;
}

// ---------------------------------------------------------------- handlers

const handlers = {
  async screenshot(a) {
    const content = await doScreenshot(a || {});
    return { content };
  },

  async click(a) {
    const text = String(a?.text ?? '').trim();
    if (text) {
      const resolved = await resolveSemanticTarget(text, { app: a?.app || '', role: a?.role || '', exact: !!a?.exact });
      const out = await clickAtPoint(resolved.x, resolved.y, { button: a?.button, count: a?.count, modifiers: a?.modifiers, resolved });
      return txt(out.text);
    }
    const x = Number(a?.x), y = Number(a?.y);
    if (!Number.isFinite(x) || !Number.isFinite(y)) throw new Error('Indica text (texto visible del control) o coordenadas numéricas x e y.');
    const out = await clickAtPoint(x, y, { button: a?.button, count: a?.count, modifiers: a?.modifiers });
    return txt(out.text);
  },

  async drag(a) {
    for (const k of ['from_x', 'from_y', 'to_x', 'to_y']) {
      if (!Number.isFinite(Number(a?.[k]))) throw new Error(`${k} es obligatorio (número).`);
    }
    const payload = {
      from_x: Number(a.from_x), from_y: Number(a.from_y), to_x: Number(a.to_x), to_y: Number(a.to_y),
      duration_ms: a.duration_ms ?? 400, modifiers: a.modifiers || [],
    };
    // el arrastre real y la animación del cursor ocurren a la vez
    await hideSys();
    const dragPromise = helper('drag', payload);
    await fxCall('/fx/drag', {
      from_x: payload.from_x, from_y: payload.from_y, to_x: payload.to_x, to_y: payload.to_y,
      duration_ms: payload.duration_ms, button: a.button || 'left',
    }, payload.duration_ms + 1800);
    invalidateShotCache();
    const r = await dragPromise;
    await hideSys();
    await fxCall('/fx/click', { x: r.to[0], y: r.to[1], button: a.button || 'left', count: 1 }, 900);
    return txt(`Arrastre de (${r.from[0]}, ${r.from[1]}) a (${r.to[0]}, ${r.to[1]}) enviado.${warningSuffix(r)}`);
  },

  async scroll(a) {
    const payload = { dy: Number(a?.dy || 0), dx: Number(a?.dx || 0) };
    if (Number.isFinite(Number(a?.x)) && Number.isFinite(Number(a?.y))) {
      payload.x = Number(a.x); payload.y = Number(a.y);
    } else {
      // el cursor real está oculto/restaurado: hacer scroll donde está el cursor del agente
      const p = await fxPos();
      if (p) { payload.x = p.x; payload.y = p.y; }
    }
    await hideSys();
    const scrollPromise = helper('scroll', payload);
    await fxCall('/fx/scroll', { dy: payload.dy, dx: payload.dx }, 900);
    invalidateShotCache();
    const r = await scrollPromise;
    await hideSys();
    return txt(`Scroll enviado (dy=${r.dy}, dx=${r.dx}).${warningSuffix(r)}`);
  },

  async type_text(a) {
    if (typeof a?.text !== 'string' || !a.text.length) throw new Error('text es obligatorio.');
    await hideSys();
    const typePayload = { text: a.text };
    if (a.app) typePayload.app = String(a.app);
    if (a.pid) typePayload.pid = Number(a.pid);
    const typePromise = helper('type', typePayload);
    await fxCall('/fx/type', { text: a.text }, 900);
    invalidateShotCache();
    const r = await typePromise;
    await hideSys();
    return txt(`Texto escrito (${a.text.length} caracteres).${warningSuffix(r)}`);
  },

  async press_key(a) {
    if (typeof a?.key !== 'string' || !a.key) throw new Error('key es obligatorio.');
    await hideSys();
    const keyPayload = { key: a.key, modifiers: a.modifiers || [] };
    if (a.app) keyPayload.app = String(a.app);
    if (a.pid) keyPayload.pid = Number(a.pid);
    const keyPromise = helper('key', keyPayload);
    await fxCall('/fx/key', { key: a.key, modifiers: a.modifiers || [] }, 900);
    invalidateShotCache();
    const r = await keyPromise;
    await hideSys();
    return txt(`Tecla "${r.key}"${a.modifiers?.length ? ' con ' + a.modifiers.join('+') : ''} enviada.${warningSuffix(r)}`);
  },

  async get_context(a) {
    const r = await helper('context', { limit: Number(a?.limit) || 25 });
    const lines = [];
    lines.push(`App en primer plano: ${r.frontmost.name || '?'} (${r.frontmost.bundle_id || '?'}, pid ${r.frontmost.pid ?? '?'})`);
    lines.push(`Pantallas: ${r.screens.map((s) => `${s.main ? 'principal ' : ''}${s.width}x${s.height}+${s.origin_x}+${s.origin_y} (px ${s.pixel_width}x${s.pixel_height})`).join(' | ')}`);
    lines.push(`Permisos: ${Object.entries(r.permissions).map(([k, v]) => `${k}=${v ? 'sí' : 'NO'}`).join(', ')}`);
    lines.push('Ventanas visibles (de adelante hacia atrás). [PROTEGIDA] = interfaz del usuario (OpenCode/Nebu): NO se puede hacer clic ni escribir ahí:');
    r.windows.forEach((w, i) => {
      lines.push(`${i + 1}. [${w.app}]${isProtectedWin(w) ? ' [PROTEGIDA]' : ''} "${w.title || '(sin título)'}" x=${Math.round(w.x)} y=${Math.round(w.y)} w=${Math.round(w.width)} h=${Math.round(w.height)}`);
    });
    if (!r.windows.length) lines.push('(ninguna)');
    const dlg = findSystemDialog(r.windows);
    if (dlg) lines.push(`\n⚠ Hay un diálogo del sistema esperando al usuario: [${dlg.app}] "${dlg.title || ''}". Pídele que lo acepte o rechace; Nebu no pulsa permisos del sistema por ti.`);
    return txt(lines.join('\n'));
  },

  async open_app(a) {
    const reqLower = [a?.bundle_id, a?.path, a?.name].filter(Boolean).join(' ').toLowerCase();
    if (/opencode|local\.dive|cua\s*driver|cudadriver/.test(reqLower) || /(^|\/)dive(\.app)?$/.test(String(a?.name || '').trim().toLowerCase())) {
      throw new Error('No controlo la interfaz de OpenCode ni la de Nebu (protegidas). Elige otra app.');
    }
    const argv = [];
    if (a?.bundle_id) argv.push('-b', String(a.bundle_id));
    else if (a?.path) argv.push(String(a.path));
    else if (a?.name) argv.push('-a', String(a.name));
    else throw new Error('Indica name, bundle_id o path.');
    try {
      await execFileP('/usr/bin/open', argv, { timeout: 15000 });
    } catch (e) {
      throw new Error(`No se pudo abrir: ${(e.stderr || e.message || '').trim()}. Prueba con path exacto (ej. /Applications/Blender.app).`);
    }
    invalidateShotCache();
    const label = a?.name || a?.bundle_id || a?.path || 'app';
    await fxLabel(`Abriendo ${label}…`, 1600);
    const hint = String(a?.name || a?.path || '').replace(/^.*\//, '').replace(/\.app$/i, '').toLowerCase().trim();
    const bundleHint = String(a?.bundle_id || '').toLowerCase().trim();
    let win = null, dlg = null, ctx = null;
    for (let i = 0; i < 12; i++) {
      await sleep(220);
      try { ctx = await helper('context', { limit: 26 }); } catch { ctx = null; }
      const wins = (Array.isArray(ctx?.windows) ? ctx.windows : []).filter((w) => !isProtectedWin(w));
      win = wins.find((w) => {
        if (!(w.width >= 160 && w.height >= 100)) return false;
        if (!hint && !bundleHint) return true;
        const hay = `${w.app || ''} ${w.bundle_id || ''}`.toLowerCase();
        if (bundleHint && hay.includes(bundleHint)) return true;
        if (hint && (hay.includes(hint) || hint.includes(String(w.app || '').toLowerCase()))) return true;
        return false;
      }) || null;
      dlg = findSystemDialog(ctx?.windows || []);
      if (win || dlg) break;
    }
    // IMPORTANTE: no hacemos ningún clic extra en la barra de título ni movemos el cursor arriba.
    // La app ya queda abierta/activada por `open`; el siguiente clic real irá directo al control elegido.
    // Guardamos esta app/ventana como destino recordado para que click {text}, type_text y press_key apunten a ella.
    if (win) {
      try {
        fs.writeFileSync('/tmp/dive-input-target.json', JSON.stringify({
          pid: win.pid, window_number: win.window_number, owner: win.app, bundle: win.bundle_id, title: win.title, updated: Date.now() / 1000,
        }), { mode: 0o600 });
      } catch {}
    }
    let extra = win ? ` Ventana [${win.app}] "${win.title || ''}" x=${Math.round(win.x)}, y=${Math.round(win.y)}, ${Math.round(win.width)}x${Math.round(win.height)}.` : ' No detecté su ventana aún (puede tardar): usa wait_for/wait_stable antes de capturar.';
    if (dlg) extra += ` ⚠ Hay un diálogo del sistema esperando al usuario: [${dlg.app}] "${dlg.title || ''}". Pídele que lo acepte o rechace.`;
    return txt(`Abierta/activada la app (${argv.join(' ')}).${extra}`);
  },

  async open_url(a) {
    const url = String(a?.url || '').trim();
    if (!url || /\s/.test(url)) throw new Error('URL inválida.');
    await execFileP('/usr/bin/open', [url], { timeout: 15000 });
    invalidateShotCache();
    await fxLabel('Abriendo sitio web…', 1600);
    await sleep(350);
    return txt(`URL abierta: ${url}`);
  },

  async applescript(a) {
    const script = String(a?.script || '');
    if (!script.trim()) throw new Error('script es obligatorio.');
    if (/opencode|local\.dive|cua\s*driver|cudadriver/i.test(script) || /(tell\s+application\s+["']?Nebu\b|Nebu\.app)/i.test(script)) {
      throw new Error('No ejecuto AppleScript sobre la interfaz de OpenCode ni de Nebu (protegidas).');
    }
    const timeout = Math.max(1000, Math.min(120000, Number(a?.timeout_ms) || 30000));
    try {
      const r = await execFileP('/usr/bin/osascript', ['-e', script], { timeout, maxBuffer: 8 * 1024 * 1024 });
      invalidateShotCache();
      fxLabel('⚙ AppleScript', 1100);
      const out = (r.stdout || '').trim();
      return txt(out ? `AppleScript OK:\n${out}` : 'AppleScript ejecutado sin salida.');
    } catch (e) {
      const err = (e.stderr || e.message || '').trim();
      let hint = '';
      if (/1743|not authori[sz]ed to send apple events|no está autorizado/i.test(err)) {
        hint = '\n\n⚠️ Falta permiso de Automatización para la app destino. Pide al usuario activarlo en Ajustes → Privacidad y Seguridad → Automatización (o usa open_privacy_settings con pane "automation").';
      }
      throw new Error(`AppleScript falló: ${err}${hint}`);
    }
  },

  async clipboard(a) {
    if (a?.action === 'set') {
      if (typeof a.text !== 'string') throw new Error('text es obligatorio para action "set".');
      await new Promise((resolve, reject) => {
        const p = execFile('/usr/bin/pbcopy', [], { timeout: 5000 }, (err) => (err ? reject(err) : resolve()));
        p.stdin.end(a.text, 'utf8');
      });
      invalidateShotCache();
      return txt(`Portapapeles actualizado (${a.text.length} caracteres).`);
    }
    const r = await execFileP('/usr/bin/pbpaste', [], { timeout: 5000, maxBuffer: 4 * 1024 * 1024 });
    const full = r.stdout || '';
    const cut = full.length > 20000 ? full.slice(0, 20000) + `\n…(truncado, ${full.length} caracteres en total)` : full;
    return txt(cut ? `Portapapeles:\n${cut}` : 'Portapapeles vacío (o sin texto).');
  },

  async wait(a) {
    const seconds = Math.max(0.05, Math.min(30, Number(a?.seconds) || 1));
    await sleep(seconds * 1000);
    invalidateShotCache();
    return txt(`Esperados ${seconds} s.`);
  },

  async permissions(a) {
    if (a?.op === 'request') {
      const r = await helper('request-permissions', {});
      return txt('Avisos de permisos solicitados al sistema. Estado ahora:\n' + formatPerms(r.permissions));
    }
    const r = await helper('status', {});
    return txt(formatPerms(r.permissions));
  },

  async open_privacy_settings(a) {
    const key = String(a?.pane || '');
    const url = PRIVACY_URLS[key];
    if (!url) throw new Error('pane debe ser: screen, accessibility, automation, microphone o input.');
    await execFileP('/usr/bin/open', [url], { timeout: 10000 });
    return txt(`Abriendo Ajustes → Privacidad y Seguridad (${key}). ${PERM_HELP[key] || ''}`);
  },

  async browser_open(a) {
    const url = normalizeUrl(a?.url);
    if (!url) throw new Error('url es obligatorio.');
    const st = await browserEnsure();
    let page = st.page;
    const cur = page && !page.isClosed() ? page.url() : 'about:blank';
    if (a?.new_tab || (cur && cur !== 'about:blank')) page = await browserNewPage();
    if (!page || page.isClosed()) page = await browserNewPage();
    await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 30000 });
    await sleep(250);
    const sm = await pageSummary(page, 900);
    return txt(summarizeText(sm) + `\n\nUsa browser_read (text/links/html), browser_click, browser_fill, browser_press, browser_tab y browser_downloads.`);
  },

  async browser_read(a) {
    const st = await browserEnsure();
    const page = st.page;
    if (!page) throw new Error('No hay página abierta. Usa browser_open.');
    const fmt = String(a?.format || 'text');
    const max = Math.max(300, Math.min(30000, Number(a?.max_chars) || 7000));
    const title = await page.title().catch(() => '');
    if (fmt === 'links') {
      const links = await page.evaluate(() => {
        const seen = new Set(); const out = [];
        for (const el of document.querySelectorAll('a[href]')) {
          const href = el.href; if (!href || href.startsWith('javascript:')) continue;
          const text = (el.innerText || el.getAttribute('aria-label') || el.title || '').replace(/\s+/g, ' ').trim();
          const key = href + '|' + text; if (seen.has(key)) continue;
          seen.add(key); out.push({ text: text.slice(0, 140), href });
          if (out.length >= 140) break;
        }
        return out;
      });
      const lines = links.map((l) => `- ${l.text || '(sin texto)'} → ${l.href}`);
      return txt(`Enlaces en "${title || page.url()}" (${links.length}):\n` + lines.join('\n').slice(0, max));
    }
    if (fmt === 'html') {
      const html = await page.content();
      return txt(`HTML de "${title || page.url()}" (${html.length} car.):\n` + html.slice(0, Math.min(max, 16000)));
    }
    const sm = await pageSummary(page, max);
    return txt(summarizeText(sm));
  },

  async browser_click(a) {
    const st = await browserEnsure();
    const page = st.page;
    if (!page) throw new Error('No hay página abierta. Usa browser_open.');
    const text = a?.text ? String(a.text) : '';
    const selector = a?.selector ? String(a.selector) : '';
    if (!text && !selector) throw new Error('Indica text (texto visible) o selector CSS.');
    let loc;
    if (selector) loc = page.locator(selector);
    else if (a?.role) loc = page.getByRole(String(a.role), { name: text, exact: !!a.exact });
    else loc = page.getByText(text, { exact: !!a.exact });
    const target = await pickVisible(loc);
    if (!(await target.count().catch(() => 0))) throw new Error(`No encontré un elemento visible que coincida con ${text ? `"${text}"` : selector}. Prueba browser_read formato links o text.`);
    let dlPromise = null;
    if (a?.wait_download) {
      const dto = Math.max(2000, Math.min(120000, Number(a?.download_timeout_ms) || 30000));
      dlPromise = page.waitForEvent('download', { timeout: dto }).then((d) => saveDownload(d)).catch(() => null);
    }
    await target.click({ timeout: 12000 });
    await sleep(350);
    await page.waitForLoadState('domcontentloaded', { timeout: 4000 }).catch(() => {});
    const sm = await pageSummary(page, 600);
    let extra = '';
    if (dlPromise) {
      const file = await dlPromise;
      extra = file ? `\nDescarga guardada en: ${file}` : '\nNo se detectó descarga (timeout).';
    }
    return txt(`Clic en ${text ? `"${text}"` : selector}. ${summarizeText(sm)}${extra}`);
  },

  async browser_fill(a) {
    const st = await browserEnsure();
    const page = st.page;
    if (!page) throw new Error('No hay página abierta. Usa browser_open.');
    const text = String(a?.text ?? '');
    let loc;
    if (a?.selector) loc = page.locator(String(a.selector));
    else if (a?.label) loc = page.getByLabel(String(a.label), { exact: !!a.exact });
    else if (a?.placeholder) loc = page.getByPlaceholder(String(a.placeholder), { exact: !!a.exact });
    else throw new Error('Indica selector, label o placeholder.');
    const target = await pickVisible(loc);
    if (!(await target.count().catch(() => 0))) throw new Error('No encontré el campo a rellenar.');
    await target.fill(text, { timeout: 10000 });
    return txt(`Campo rellenado con ${text.length} caracteres.`);
  },

  async browser_press(a) {
    const st = await browserEnsure();
    const page = st.page;
    if (!page) throw new Error('No hay página abierta. Usa browser_open.');
    const key = String(a?.key || 'Enter');
    await page.keyboard.press(key);
    await sleep(350);
    await page.waitForLoadState('domcontentloaded', { timeout: 4000 }).catch(() => {});
    const sm = await pageSummary(page, 500);
    return txt(`Tecla ${key}. ${summarizeText(sm)}`);
  },

  async browser_tab(a) {
    const st = await browserEnsure();
    const pages = st.ctx.pages().filter((p) => !p.isClosed());
    const action = String(a?.action || 'list');
    if (action === 'list') {
      const lines = [];
      for (let i = 0; i < pages.length; i++) {
        const p = pages[i];
        lines.push(`${i}${p === st.page ? ' [activa]' : ''}: ${await p.title().catch(() => '')} — ${p.url()}`);
      }
      return txt('Pestañas:\n' + lines.join('\n'));
    }
    if (action === 'new') {
      const p = await browserNewPage(normalizeUrl(a?.url || 'about:blank'));
      if (a?.url) await p.waitForLoadState('domcontentloaded', { timeout: 8000 }).catch(() => {});
      const sm = await pageSummary(p, 500);
      return txt(`Nueva pestaña abierta. ${summarizeText(sm)}`);
    }
    const idx = Math.max(0, Math.min(pages.length - 1, Number(a?.index) || 0));
    if (action === 'switch') {
      const p = pages[idx];
      if (!p) throw new Error('Índice de pestaña inválido.');
      browserState.page = p;
      await p.bringToFront().catch(() => {});
      const sm = await pageSummary(p, 600);
      return txt(`Pestaña activa: ${idx}. ${summarizeText(sm)}`);
    }
    if (action === 'close') {
      const p = pages[idx];
      if (!p) throw new Error('Índice de pestaña inválido.');
      await p.close();
      const rest = browserState.ctx.pages().filter((x) => !x.isClosed());
      browserState.page = rest[rest.length - 1] || await browserNewPage();
      return txt('Pestaña cerrada.');
    }
    throw new Error('action debe ser list, new, switch o close.');
  },

  async browser_downloads() {
    if (!browserState.downloads.length) return txt('No hay descargas registradas en esta sesión del navegador.');
    return txt('Descargas:\n' + browserState.downloads.slice(0, 20).map((d) => `- ${d.name} → ${d.file}`).join('\n'));
  },

  async browser_close() {
    try { await browserState.browser?.close(); } catch {}
    browserState.browser = null; browserState.ctx = null; browserState.page = null;
    return txt('Navegador de Nebu cerrado.');
  },

  async ocr_screen(a) {
    const payload = {};
    for (const k of ['x', 'y', 'w', 'h']) if (Number.isFinite(Number(a?.[k]))) payload[k] = Number(a[k]);
    if (a?.min_conf !== undefined) payload.min_conf = Number(a.min_conf);
    if (a?.accurate === true) payload.accurate = true;
    const r = await helper('ocr_screen', payload, { timeout: 30000 });
    const norm = (t) => String(t || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
    let items = r.items || [];
    const q = a?.query ? norm(a.query) : '';
    if (q) items = items.filter((it) => norm(it.text).includes(q));
    const max = Math.max(1, Math.min(80, Number(a?.limit) || 35));
    const lines = items.slice(0, max).map((it, i) => `${i + 1}. "${it.text}" @(${Math.round(it.cx)}, ${Math.round(it.cy)}) caja ${Math.round(it.w)}x${Math.round(it.h)} conf ${(it.confidence * 100).toFixed(0)}%`);
    return txt(`OCR (${r.count} textos en región ${Math.round(r.region.x)},${Math.round(r.region.y)} ${Math.round(r.region.w)}x${Math.round(r.region.h)}${q ? `, filtro "${a.query}"` : ''}):\n` + (lines.length ? lines.join('\n') : '(sin coincidencias)') + '\nPara pulsar uno: click_text {text:"..."} o click {x,y}.');
  },

  async click_text(a) {
    const text = String(a?.text || '').trim();
    if (!text) throw new Error('text es obligatorio.');
    let region = null;
    if (['x', 'y', 'w', 'h'].every((k) => Number.isFinite(Number(a?.[k])))) {
      region = { x: Number(a.x), y: Number(a.y), w: Number(a.w), h: Number(a.h) };
    }
    const hits = await resolveOcrCandidates(text, { app: a?.app || '', exact: !!a?.exact, region });
    if (!hits.length) throw new Error(`OCR no encontró ningún texto que coincida con "${text}"${a?.app ? ' en ' + a.app : ''}. Usa ocr_screen para ver los textos disponibles.`);
    const hit = chooseBestCandidate(hits, text);
    const x = Math.round(hit.x), y = Math.round(hit.y);
    const out = await clickAtPoint(x, y, { count: Number(a?.count) || 1, button: a?.button || 'left', resolved: { source: 'OCR', label: hit.label } });
    return txt(`OCR pulsó "${hit.label}" en (${x}, ${y}). ${out.text}`);
  },

  async wait_stable(a) {
    const timeout = Math.max(600, Math.min(120000, Number(a?.timeout_ms) || 10000));
    const quiet = Math.max(250, Math.min(5000, Number(a?.quiet_ms) || 650));
    const interval = Math.max(120, Math.min(1500, Number(a?.interval_ms) || 260));
    const payload = {};
    for (const k of ['app', 'name', 'bundle_id', 'pid']) if (a?.[k] !== undefined) payload[k] = a[k];
    const t0 = Date.now();
    let last = null, stableSince = 0, changes = 0, lastInfo = '';
    while (Date.now() - t0 < timeout) {
      const r = await helper('ui_sig', payload, { timeout: 15000 });
      const now = Date.now();
      lastInfo = `${r.app || '?'}: ${r.text || ''}`;
      if (r.sig !== last) { last = r.sig; stableSince = now; changes++; }
      else if (now - stableSince >= quiet) {
        return txt(`UI estable tras ${Math.round(now - t0)} ms (${changes} cambio(s), ${r.nodes} nodos AX). ${r.app || ''}: ${(r.text || '').slice(0, 160)}`);
      }
      await sleep(interval);
    }
    throw new Error(`wait_stable agotó ${timeout} ms sin estabilizarse (${changes} cambios; último: ${lastInfo.slice(0, 140)}). Prueba wait_for o screenshot.`);
  },

  async ax_menu(a) {
    const payload = {};
    if (a?.path) payload.path = a.path;
    for (const k of ['app', 'name', 'bundle_id', 'pid']) if (a?.[k] !== undefined) payload[k] = a[k];
    const r = await helper('ax_menu', payload, { timeout: 20000 });
    invalidateShotCache();
    return txt(`Menú pulsado (AXPress): ${(r.path || []).join(' → ')} en ${r.target?.app || '?'} (pid ${r.target?.pid ?? '?'}).${warningSuffix(r)}`);
  },

  async bring_to_front(a) {
    const payload = {};
    for (const k of ['app', 'name', 'bundle_id', 'pid']) if (a?.[k] !== undefined) payload[k] = a[k];
    const r = await helper('bring_to_front', payload, { timeout: 20000 });
    invalidateShotCache();
    const w = r.window || {};
    return txt(`Ventana al frente: ${r.target?.app || '?'} (pid ${r.target?.pid ?? '?'})${w.title ? ` — "${w.title}"` : ''} en ${Math.round(w.x ?? 0)},${Math.round(w.y ?? 0)} ${Math.round(w.width ?? 0)}x${Math.round(w.height ?? 0)}.`);
  },

  async ax_tree(a) {
    const payload = {};
    for (const k of ['app', 'name', 'bundle_id', 'pid', 'query']) if (a?.[k] !== undefined) payload[k] = a[k];
    if (a?.max_nodes) payload.max_nodes = Number(a.max_nodes);
    const r = await helper('ax_tree', payload, { timeout: 30000 });
    const lines = [];
    lines.push(`App: ${r.app || '?'} (pid ${r.pid ?? '?'}) · ${r.count || 0} elementos accesibles`);
    for (const l of (r.elements || [])) lines.push(l);
    if (!r.count) lines.push(r.note || '(sin elementos accesibles)');
    if (r.text) lines.push('', 'Texto visible: ' + r.text);
    return txt(lines.join('\n'));
  },

  async click_element(a) {
    const payload = {};
    for (const k of ['index', 'label', 'text', 'role', 'app', 'name', 'bundle_id', 'pid']) if (a?.[k] !== undefined) payload[k] = a[k];
    if (payload.index !== undefined) payload.index = Number(payload.index);
    const r = await helper('click_element', payload, { timeout: 30000 });
    invalidateShotCache();
    const el = r.element || {};
    return txt(`Elemento pulsado (${r.action}): ${el.role || '?'} "${el.label || ''}" en ${r.target?.app || '?'} (pid ${r.target?.pid ?? '?'}).${warningSuffix(r)}`);
  },

  async wait_for(a) {
    const kind = String(a?.kind || '');
    const timeout = Math.max(400, Math.min(120000, Number(a?.timeout_ms) || 10000));
    const interval = Math.max(120, Math.min(2000, Number(a?.interval_ms) || 350));
    const deadline = Date.now() + timeout;
    const app = a?.app ? String(a.app).toLowerCase().replace(/\.app$/i, '') : '';
    const title = a?.title_contains ? String(a.title_contains).toLowerCase() : '';
    function winMatch(w) {
      const hay = `${w.app || ''} ${w.bundle_id || ''}`.toLowerCase();
      if (app && !hay.includes(app) && !app.includes(String(w.app || '').toLowerCase())) return false;
      if (title && !String(w.title || '').toLowerCase().includes(title)) return false;
      return true;
    }
    function resolveP(p) {
      let s = String(p || '').trim();
      if (s === '~') return process.env.HOME || '';
      if (s.startsWith('~/')) return path.join(process.env.HOME || '', s.slice(2));
      return path.isAbsolute(s) ? s : path.join(ROOT, s);
    }
    if ((kind === 'window' || kind === 'window_gone') && !app && !title) throw new Error('Para window/window_gone indica app y/o title_contains.');
    if ((kind === 'text' || kind === 'text_gone') && !a?.text) throw new Error('Para text/text_gone indica text.');
    if ((kind === 'file' || kind === 'file_gone') && !a?.path) throw new Error('Para file/file_gone indica path.');
    if (!['window', 'window_gone', 'text', 'text_gone', 'file', 'file_gone'].includes(kind)) throw new Error('kind inválido.');
    let lastInfo = '';
    while (true) {
      let done = false;
      if (kind === 'window' || kind === 'window_gone') {
        const ctx = await helper('context', { limit: 40 }, { timeout: 15000 });
        const wins = (ctx.windows || []).filter((w) => !isProtectedWin(w));
        const hit = wins.find(winMatch);
        lastInfo = hit ? `${hit.app} "${hit.title || ''}"` : 'sin ventana coincidente';
        done = kind === 'window' ? !!hit : !hit;
        if (done) return txt(kind === 'window' ? `Ventana lista: [${hit.app}] "${hit.title || ''}" en ${Math.round(hit.x)},${Math.round(hit.y)} ${Math.round(hit.width)}x${Math.round(hit.height)}.` : `La ventana ya no está visible (${app}${title ? ' / ' + title : ''}).`);
      } else if (kind === 'text' || kind === 'text_gone') {
        const payload = { text: String(a.text) };
        if (a.role) payload.role = String(a.role);
        if (a.app) payload.app = String(a.app);
        const r = await helper('ax_find', payload, { timeout: 20000 });
        const found = (r.count || 0) > 0 || (r.text_hits || 0) > 0;
        lastInfo = `${r.count || 0} elementos, ${r.text_hits || 0} textos`;
        done = kind === 'text' ? found : !found;
        if (done) {
          if (kind === 'text') {
            const m = r.matches?.[0];
            return txt(`Texto/elemento encontrado en ${r.app}: ${m ? `${m.role} "${m.label}" en ${Math.round(m.x)},${Math.round(m.y)}` : `"${a.text}" (texto visible)`}.`);
          }
          return txt(`El texto "${a.text}" ya no aparece en ${r.app}.`);
        }
      } else {
        const exists = fs.existsSync(resolveP(a.path));
        lastInfo = exists ? 'existe' : 'no existe';
        done = kind === 'file' ? exists : !exists;
        if (done) return txt(kind === 'file' ? `Archivo listo: ${resolveP(a.path)}` : `El archivo ya no existe: ${resolveP(a.path)}`);
      }
      if (Date.now() + interval > deadline) throw new Error(`wait_for (${kind}) agotó ${timeout} ms sin cumplirse (${lastInfo}). Revisa con screenshot/get_context/ax_tree.`);
      await sleep(interval);
    }
  },

  async opencode_send(a) {
    const text = String(a?.text ?? '').trim();
    if (!text) throw new Error('text es obligatorio (mensaje a enviar en OpenCode).');
    let r;
    try {
      r = await helper('opencode_send', { text }, { timeout: 30000 });
    } catch (e) {
      throw new Error(String(e?.message || e));
    }
    invalidateShotCache();
    const extra = r.draft_before ? (r.draft_restored ? ' · borrador anterior conservado' : ' · ⚠️ no se pudo restaurar el borrador anterior') : '';
    const warn = r.warning ? `\n\n⚠️ ${r.warning}` : '';
    return txt(`Mensaje enviado a OpenCode (${r.via || 'enter'}, ${r.chars} caracteres)${r.window ? ` en "${r.window}"` : ''}${extra}.${warn}`);
  },

  async panel_say(a) {
    const text = String(a?.text ?? '').trim();
    if (!text) throw new Error('text es obligatorio.');
    const kind = ['status', 'info', 'done', 'question', 'error'].includes(a?.kind) ? a.kind : 'info';
    const started = await ensurePanel();
    await panelFetch('/say', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ text, kind }),
    });
    return txt(`Mostrado en el panel (${kind})${started ? ', panel recién abierto' : ''}: ${text.length > 120 ? text.slice(0, 120) + '…' : text}`);
  },
};

function formatPerms(p = {}) {
  const state = (b) => (b ? '✅ concedido' : '❌ falta');
  return [
    `Grabación de pantalla: ${state(p.screen_recording)}`,
    `Accesibilidad (post eventos): ${state(p.post_events)} · AX: ${state(p.accessibility)}`,
    `Monitoreo de entrada: ${state(p.listen_events)}`,
    '',
    'Cómo activar lo que falte:',
    '- ' + PERM_HELP.screen,
    '- ' + PERM_HELP.accessibility,
    '- ' + PERM_HELP.automation,
    'Tras activar permisos, si siguen en falta, reinicia OpenCode.',
  ].join('\n');
}

// ---------------------------------------------------------------- MCP (stdio)

const INSTRUCTIONS = 'Herramientas para controlar este Mac: para clicar algo, identifícalo por su texto: primero ax_tree + click_element, y si la app no expone accesibilidad (Claude/ChatGPT/Electron/canvas), usa click {text:"..."} o click_text {text:"..."} (OCR preciso) en vez de adivinar coordenadas. Usa click {x,y} solo para iconos/canvas sin texto; click verifica antes la ventana y el elemento bajo el punto. open_app no hace clics extra: después ve directo al control. Trabaja en segundo plano sin tocar el cursor del usuario ni OpenCode/Nebu. Pide confirmación antes de enviar correos/mensajes, pagar, borrar o publicar (excepción: opencode_send escribe en OpenCode cuando el usuario lo pide explícitamente). panel_say avisa en el panel flotante.';

function send(msg) {
  process.stdout.write(JSON.stringify(msg) + '\n');
}

function reply(id, result) {
  send({ jsonrpc: '2.0', id, result });
}

function replyError(id, code, message) {
  send({ jsonrpc: '2.0', id, error: { code, message: String(message) } });
}

async function handleMessage(msg) {
  if (!msg || typeof msg !== 'object') return;
  const { id, method, params } = msg;
  const isRequest = id !== undefined && id !== null;

  if (method === 'initialize') {
    const version = (params && typeof params.protocolVersion === 'string') ? params.protocolVersion : PROTOCOL_FALLBACK;
    return reply(id, {
      protocolVersion: version,
      capabilities: { tools: { listChanged: false } },
      serverInfo: SERVER_INFO,
      instructions: INSTRUCTIONS,
    });
  }
  if (method === 'notifications/initialized' || method === 'initialized') return;
  if (method === 'ping') return isRequest ? reply(id, {}) : undefined;

  if (method === 'tools/list') {
    return reply(id, { tools: TOOLS });
  }

  if (method === 'tools/call') {
    const name = params?.name;
    const args = params?.arguments || {};
    const fn = handlers[name];
    if (!fn) return reply(id, errTxt(`Herramienta desconocida: ${name}`));
    try {
      const ACTION_TOOLS = new Set(['click', 'click_element', 'click_text', 'drag', 'scroll', 'type_text', 'press_key', 'open_app', 'open_url', 'applescript', 'trash', 'ax_menu', 'bring_to_front', 'browser_click', 'browser_fill', 'browser_press', 'opencode_send']);
      if (ACTION_TOOLS.has(name) || (name === 'clipboard' && args?.action === 'set')) {
        let ro = false;
        try {
          const cfgPath = process.env.SKYDIVE_CONFIG || path.join(ROOT, 'config.json');
          ro = JSON.parse(fs.readFileSync(cfgPath, 'utf8')).read_only === true;
        } catch {}
        if (ro) throw new Error('Modo solo lectura activo: Nebu observa y señala, pero no hace clic, no escribe, no abre apps ni ejecuta AppleScript. Desactívalo en el Centro de control.');
      }
      const result = await fn(args);
      return reply(id, result);
    } catch (e) {
      log('tools/call', name, 'error:', e?.message || e);
      return reply(id, errTxt(e?.message || String(e)));
    }
  }

  // Recursos/prompts no implementados
  if (method === 'resources/list') return isRequest ? reply(id, { resources: [] }) : undefined;
  if (method === 'prompts/list') return isRequest ? reply(id, { prompts: [] }) : undefined;

  if (isRequest) replyError(id, -32601, `Método no encontrado: ${method}`);
}

let buffer = '';
const pending = new Set();
function track(p) {
  pending.add(p);
  p.finally(() => pending.delete(p));
}

process.stdin.setEncoding('utf8');
process.stdin.on('data', (chunk) => {
  buffer += chunk;
  let idx;
  while ((idx = buffer.indexOf('\n')) >= 0) {
    const line = buffer.slice(0, idx).trim();
    buffer = buffer.slice(idx + 1);
    if (!line) continue;
    let msg;
    try { msg = JSON.parse(line); } catch { log('JSON inválido ignorado'); continue; }
    track(handleMessage(msg).catch((e) => {
      log('error no controlado:', e?.message || e);
      if (msg && msg.id !== undefined) replyError(msg.id, -32603, e?.message || 'error interno');
    }));
  }
});
process.stdin.on('end', () => {
  Promise.allSettled([...pending]).finally(() => process.exit(0));
});
process.on('uncaughtException', (e) => { log('uncaught:', e?.stack || e); });
process.on('unhandledRejection', (e) => { log('unhandled:', e?.stack || e); });
process.on('SIGTERM', () => process.exit(0));
process.on('SIGINT', () => process.exit(0));
