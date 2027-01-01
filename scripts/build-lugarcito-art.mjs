#!/usr/bin/env node
// Genera el arte del lugarcito de Nebu (Rinconera Rincón) en nebu/lugarcito/:
//   room.png, lamp_glow.png, night_dim.png, tv_glow_{cool,warm,game,music}.png
// Escena 800×480 unidades -> PNG 1600×960 (Retina 2x para una caja de 210×126 pt).
// Uso: node scripts/build-lugarcito-art.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.dirname(__dirname);
const OUT = path.join(ROOT, 'nebu', 'lugarcito');
const HTML = '/tmp/lugarcito-art-html';
fs.mkdirSync(OUT, { recursive: true });
fs.mkdirSync(HTML, { recursive: true });
const require = createRequire(path.join(ROOT, 'package.json'));

const C = {
  ink: '#22332b', cream: '#f6eedc', oat: '#e9dcc1', forest: '#2a4a3b', forestDeep: '#1e3529',
  sage: '#87a48b', terra: '#c77456', mustard: '#dfa94a', rust: '#b64f3c', walnut: '#6b4a31',
  teal: '#2f5e5e', teal2: '#3a6f6d', teal3: '#255050', mint: '#9fc4b0', brass: '#caa25c'
};

function defs() {
  return `<defs>
    <filter id="soft" x="-30%" y="-30%" width="160%" height="180%"><feDropShadow dx="0" dy="5" stdDeviation="6" flood-color="#140d07" flood-opacity=".32"/></filter>
    <filter id="softS" x="-30%" y="-30%" width="160%" height="180%"><feDropShadow dx="0" dy="3" stdDeviation="3" flood-color="#140d07" flood-opacity=".30"/></filter>
    <filter id="blurB" x="-40%" y="-40%" width="180%" height="180%"><feGaussianBlur stdDeviation="10"/></filter>
    <filter id="blurS" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="4"/></filter>
    <linearGradient id="wall" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ecdfc6"/><stop offset="1" stop-color="#d7c5a3"/></linearGradient>
    <radialGradient id="wallWarm" cx=".78" cy=".38" r=".7"><stop offset="0" stop-color="#ffe4b4" stop-opacity=".5"/><stop offset=".55" stop-color="#ffe4b4" stop-opacity=".12"/><stop offset="1" stop-color="#ffe4b4" stop-opacity="0"/></radialGradient>
    <linearGradient id="floor" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#7c593a"/><stop offset="1" stop-color="#4d3320"/></linearGradient>
    <pattern id="planks" width="130" height="40" patternUnits="userSpaceOnUse"><path d="M0 39.5 H130 M65 0 V40" stroke="#2d1d10" stroke-width="1.6" opacity=".36"/><path d="M0 11 C34 8 78 14 130 10" stroke="#9b7450" stroke-width="1.2" opacity=".26" fill="none"/></pattern>
    <pattern id="boucle" width="11" height="11" patternUnits="userSpaceOnUse"><circle cx="3" cy="3" r="1.1" fill="#fff" opacity=".25"/><circle cx="8" cy="7.5" r=".9" fill="#000" opacity=".14"/><circle cx="7.5" cy="3" r=".6" fill="#000" opacity=".1"/></pattern>
    <pattern id="corduroy" width="7" height="22" patternUnits="userSpaceOnUse"><rect width="2.6" height="22" fill="#fff" opacity=".15"/><rect x="4" width="1.8" height="22" fill="#000" opacity=".2"/></pattern>
    <pattern id="velvet" width="12" height="12" patternUnits="userSpaceOnUse" patternTransform="rotate(24)"><rect width="4" height="12" fill="#fff" opacity=".08"/><rect x="7" width="3" height="12" fill="#000" opacity=".1"/></pattern>
    <pattern id="knit" width="14" height="10" patternUnits="userSpaceOnUse"><path d="M0 8 L7 2 L14 8" fill="none" stroke="#fff" stroke-width="1.4" opacity=".3"/><path d="M0 8 L7 2 L14 8" fill="none" stroke="#000" stroke-width=".8" opacity=".16" transform="translate(0 1.2)"/></pattern>
    <linearGradient id="tealShade" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#4a7f7d"/><stop offset=".55" stop-color="#2f5e5e"/><stop offset="1" stop-color="#1c3e3e"/></linearGradient>
    <linearGradient id="tealShade2" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#578c89"/><stop offset=".55" stop-color="#3a6f6d"/><stop offset="1" stop-color="#224747"/></linearGradient>
    <linearGradient id="wood" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#8a6442"/><stop offset="1" stop-color="#5c3c25"/></linearGradient>
    <linearGradient id="woodDark" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#6b4a31"/><stop offset="1" stop-color="#3f2a1a"/></linearGradient>
    <linearGradient id="brass" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#f0d48f"/><stop offset=".5" stop-color="#c9a35a"/><stop offset="1" stop-color="#8a6a34"/></linearGradient>
    <linearGradient id="tvBezel" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#2a2f36"/><stop offset="1" stop-color="#111418"/></linearGradient>
    <linearGradient id="tvOff" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#1a2c3e"/><stop offset=".55" stop-color="#0f1a24"/><stop offset="1" stop-color="#080d13"/></linearGradient>
    <linearGradient id="shadeGrad" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#d98a63"/><stop offset=".45" stop-color="#f0b27a"/><stop offset="1" stop-color="#b8603f"/></linearGradient>
    <clipPath id="tvClip"><rect x="602" y="30" width="132" height="84" rx="3"/></clipPath>
    <clipPath id="capClip"><path d="M 300 240 C 300 172 332 142 372 142 C 412 142 444 172 444 240 Z"/></clipPath>
  </defs>`;
}

// ---------------------------------------------------------------- piezas
function shelfArt() {
  return `<g>
    <rect x="44" y="100" width="260" height="12" rx="4" fill="url(#wood)" filter="url(#softS)"/>
    <rect x="44" y="100" width="260" height="3" fill="#fff" opacity=".16"/>
    <!-- libros -->
    <g>
      <rect x="56" y="52" width="13" height="48" rx="2" fill="#c77456"/><rect x="60" y="58" width="5" height="10" fill="#f1e3c4" opacity=".8"/>
      <rect x="71" y="42" width="11" height="58" rx="2" fill="#dfa94a"/><rect x="74" y="48" width="5" height="12" fill="#8a5a2b" opacity=".5"/>
      <rect x="84" y="56" width="14" height="44" rx="2" fill="#2f5e5e"/><rect x="88" y="62" width="6" height="8" fill="#f1e3c4" opacity=".8"/>
      <rect x="100" y="48" width="10" height="52" rx="2" fill="#e8dcc3"/>
      <rect x="112" y="54" width="12" height="46" rx="2" fill="#87a48b"/>
      <path d="M118 42 C116 34 120 28 126 26 M118 42 C122 36 128 34 132 34" stroke="#c77456" stroke-width="3" fill="none" stroke-linecap="round" opacity=".7"/>
    </g>
    <!-- tornamesa -->
    <g transform="translate(140 100)">
      <rect x="0" y="-17" width="88" height="17" rx="4" fill="#6b4a31" filter="url(#softS)"/>
      <rect x="4" y="-14" width="80" height="4" rx="2" fill="#fff" opacity=".14"/>
      <ellipse cx="32" cy="-21" rx="24" ry="7" fill="#161616"/><ellipse cx="32" cy="-21" rx="8" ry="2.6" fill="#c77456"/><circle cx="32" cy="-21" r="1.7" fill="#f1e3c4"/>
      <path d="M68 -15 L56 -27" stroke="#c9a35a" stroke-width="3" stroke-linecap="round"/><circle cx="55" cy="-28" r="3.4" fill="#c9a35a"/>
      <circle cx="80" cy="-9" r="2.4" fill="#7fd8c4"/>
    </g>
    <!-- plantita de repisa -->
    <g transform="translate(252 100)">
      <path d="M-14 0 H14 L10 -22 H-10 Z" fill="#b46a4f"/>
      <path d="M0 -22 C-2 -40 -12 -48 -20 -50 M0 -22 C2 -40 12 -48 20 -50 M0 -22 V-54" fill="none" stroke="#5d8a68" stroke-width="3.4" stroke-linecap="round"/>
      <ellipse cx="-20" cy="-52" rx="7" ry="10" fill="#6b9874" transform="rotate(-28 -20 -52)"/>
      <ellipse cx="20" cy="-52" rx="7" ry="10" fill="#5d8a68" transform="rotate(28 20 -52)"/>
      <ellipse cx="0" cy="-58" rx="7" ry="11" fill="#7aa582"/>
    </g>
  </g>`;
}

function futbolFrame1(x, y, w, h) {
  return `<g filter="url(#softS)">
    <rect x="${x}" y="${y}" width="${w}" height="${h}" rx="4" fill="#8a6442"/>
    <rect x="${x + 6}" y="${y + 6}" width="${w - 12}" height="${h - 12}" rx="2" fill="#f3e8d2"/>
    <g transform="translate(${x + 11} ${y + 11})">
      <rect width="${w - 22}" height="${h - 22}" rx="2" fill="#7fb6dc"/>
      <g fill="#f6f1e4"><rect x="0" y="0" width="${Math.round((w - 22) / 4)}" height="${h - 22}"/><rect x="${Math.round((w - 22) / 2)}" y="0" width="${Math.round((w - 22) / 4)}" height="${h - 22}"/></g>
      <!-- camiseta 10 -->
      <path d="M${(w - 22) * .28} ${(h - 22) * .24} L${(w - 22) * .4} ${(h - 22) * .18} L${(w - 22) * .6} ${(h - 22) * .18} L${(w - 22) * .72} ${(h - 22) * .24} L${(w - 22) * .66} ${(h - 22) * .34} L${(w - 22) * .6} ${(h - 22) * .3} L${(w - 22) * .6} ${(h - 22) * .78} L${(w - 22) * .4} ${(h - 22) * .78} L${(w - 22) * .4} ${(h - 22) * .3} L${(w - 22) * .34} ${(h - 22) * .34} Z" fill="#f8f4ea" stroke="#1b3450" stroke-width="2"/>
      <text x="${(w - 22) / 2}" y="${(h - 22) * .64}" text-anchor="middle" font-family="Avenir Next, Helvetica Neue, sans-serif" font-weight="900" font-size="${Math.round((h - 22) * .34)}" fill="#1b2c44">10</text>
      <!-- estrellas -->
      <path d="M${(w - 22) * .16} ${(h - 22) * .2} l2 4 4 .6 -3 3 .7 4.2 -3.7 -2 -3.7 2 .7 -4.2 -3 -3 4 -.6z" fill="#f4c95d"/>
      <path d="M${(w - 22) * .84} ${(h - 22) * .72} l1.6 3.2 3.2 .5 -2.4 2.4 .6 3.4 -3 -1.6 -3 1.6 .6 -3.4 -2.4 -2.4 3.2 -.5z" fill="#f4c95d" opacity=".9"/>
    </g>
  </g>`;
}

function futbolFrame2(x, y, w, h) {
  const iw = w - 22, ih = h - 22;
  return `<g filter="url(#softS)">
    <rect x="${x}" y="${y}" width="${w}" height="${h}" rx="4" fill="#6b4a31"/>
    <rect x="${x + 6}" y="${y + 6}" width="${w - 12}" height="${h - 12}" rx="2" fill="#f3e8d2"/>
    <g transform="translate(${x + 11} ${y + 11})">
      <rect width="${iw}" height="${ih}" rx="2" fill="#2c5a4b"/>
      <rect y="${ih * .72}" width="${iw}" height="${ih * .28}" fill="#3f7a5d"/>
      <!-- jugador -->
      <circle cx="${iw * .48}" cy="${ih * .24}" r="${ih * .11}" fill="#e9c39a"/>
      <path d="M${iw * .3} ${ih * .2} C${iw * .34} ${ih * .04} ${iw * .58} ${ih * .04} ${iw * .66} ${ih * .22} L${iw * .58} ${ih * .16} L${iw * .42} ${ih * .17} Z" fill="#2a1d14"/>
      <path d="M${iw * .4} ${ih * .34} L${iw * .62} ${ih * .34} L${iw * .7} ${ih * .66} L${iw * .58} ${ih * .68} L${iw * .52} ${ih * .5} L${iw * .36} ${ih * .7} L${iw * .26} ${ih * .62} Z" fill="#8fc1e3"/>
      <path d="M${iw * .44} ${ih * .34} L${iw * .58} ${ih * .34} L${iw * .58} ${ih * .68} L${iw * .46} ${ih * .68} Z" fill="#f5f1e6"/>
      <text x="${iw * .52}" y="${ih * .62}" text-anchor="middle" font-family="Avenir Next, Helvetica Neue, sans-serif" font-weight="900" font-size="${Math.round(ih * .22)}" fill="#1b2c44">10</text>
      <!-- pierna y pelota -->
      <path d="M${iw * .56} ${ih * .68} L${iw * .74} ${ih * .84} L${iw * .64} ${ih * .9}" stroke="#e9c39a" stroke-width="${ih * .065}" stroke-linecap="round" fill="none"/>
      <circle cx="${iw * .82}" cy="${ih * .82}" r="${ih * .12}" fill="#f6f1e4" stroke="#2a2a2a" stroke-width="1.6"/>
      <path d="M${iw * .82} ${ih * .74} l${ih * .06} ${ih * .05} -${ih * .04} ${ih * .09} -${ih * .08} -.02 -${ih * .03} ${ih * .06}" stroke="#2a2a2a" stroke-width="1.4" fill="none"/>
      <!-- confeti -->
      <g fill="#f4c95d"><rect x="${iw * .14}" y="${ih * .18}" width="4" height="4" transform="rotate(20 ${iw * .14} ${ih * .18})"/><rect x="${iw * .82}" y="${ih * .16}" width="4" height="4" transform="rotate(-15 ${iw * .82} ${ih * .16})"/><circle cx="${iw * .22}" cy="${ih * .5}" r="2.2"/></g>
      <rect x="${iw * .76}" y="${ih * .3}" width="8" height="4" fill="#8fc1e3" transform="rotate(30 ${iw * .76} ${ih * .3})"/>
    </g>
  </g>`;
}

function alienPoster(x, y, w, h) {
  const cx = x + w / 2;
  return `<g filter="url(#softS)">
    <rect x="${x}" y="${y}" width="${w}" height="${h}" rx="4" fill="#b9834f"/>
    <rect x="${x + 6}" y="${y + 6}" width="${w - 12}" height="${h - 12}" rx="2" fill="#22333b"/>
    <g transform="translate(${cx} ${y + h * .52}) scale(${w / 86})">
      <g fill="#e9dcc1" opacity=".7"><circle cx="-24" cy="-30" r="2"/><circle cx="22" cy="-22" r="1.6"/><circle cx="12" cy="-34" r="1.4"/><circle cx="-14" cy="-14" r="1.2"/></g>
      <!-- alien estilo Nebu -->
      <g fill="#8d9aac">
        <rect x="-4" y="-22" width="8" height="5"/><rect x="-7" y="-17" width="14" height="8"/><rect x="-10" y="-9" width="20" height="17" rx="2"/>
        <rect x="-16" y="-3" width="5" height="6"/><rect x="11" y="-3" width="5" height="6"/>
        <rect x="-9" y="8" width="7" height="8"/><rect x="2" y="8" width="7" height="8"/>
        <rect x="-7" y="-32" width="3" height="11" transform="rotate(-22 -5 -27)"/><rect x="-10" y="-35" width="4" height="4"/>
        <rect x="4" y="-32" width="3" height="11" transform="rotate(22 6 -27)"/><rect x="6" y="-35" width="4" height="4"/>
      </g>
      <rect x="-8" y="-6" width="6" height="7" fill="#0f1720"/><rect x="2" y="-6" width="6" height="7" fill="#0f1720"/>
      <rect x="-7" y="-5" width="2.4" height="2.4" fill="#fff"/><rect x="3" y="-5" width="2.4" height="2.4" fill="#fff"/>
      <rect x="-2" y="2" width="4" height="3" fill="#dfa94a"/>
    </g>
    <text x="${cx}" y="${y + h - 10}" text-anchor="middle" font-family="Avenir Next, Helvetica Neue, sans-serif" font-weight="800" font-size="7" letter-spacing="2" fill="#e9dcc1" opacity=".85">NEBU</text>
  </g>`;
}

function tvBackground() {
  return `<g>
    <!-- soporte de pared y marco -->
    <rect x="596" y="122" width="144" height="6" rx="2" fill="#000" opacity=".18" filter="url(#blurS)"/>
    <rect x="591" y="16" width="154" height="112" rx="11" fill="url(#tvBezel)" filter="url(#soft)"/>
    <rect x="594" y="19" width="148" height="106" rx="8" fill="none" stroke="#fff" stroke-width="1.4" opacity=".12"/>
    <!-- pantalla apagada -->
    <g clip-path="url(#tvClip)">
      <rect x="602" y="30" width="132" height="84" fill="url(#tvOff)"/>
      <path d="M602 104 L684 30 L712 30 L630 114 L602 114 Z" fill="#fff" opacity=".045"/>
      <path d="M602 84 L660 30 L668 30 L610 88 Z" fill="#fff" opacity=".03"/>
    </g>
    <rect x="602" y="30" width="132" height="84" rx="3" fill="none" stroke="#000" stroke-width="2.4" opacity=".7"/>
    <circle cx="736" cy="123" r="2" fill="#ff8a5b" opacity=".9"/>
    <!-- repisa de la consola -->
    <rect x="596" y="148" width="152" height="10" rx="4" fill="url(#wood)" filter="url(#softS)"/>
    <rect x="596" y="148" width="152" height="2.6" fill="#fff" opacity=".16"/>
    <!-- consola horizontal -->
    <g transform="translate(614 130)">
      <path d="M2 18 C-4 12 -4 4 4 0 C24 6 58 6 78 0 C86 4 86 12 80 18 Z" fill="#f4f0e6" filter="url(#softS)"/>
      <path d="M6 15 C22 10 58 10 76 15 C74 18 70 18 66 18 H16 C12 18 8 18 6 15 Z" fill="#ded7c7"/>
      <rect x="4" y="5" width="74" height="8" rx="4" fill="#1c2529"/>
      <rect x="34" y="7" width="12" height="4" rx="2" fill="#7fd8c4" opacity=".9"/>
      <rect x="20" y="4" width="44" height="2" fill="#fff" opacity=".25"/>
    </g>
    <!-- plantita en la repisa -->
    <g transform="translate(726 148)">
      <path d="M-11 0 H11 L8 -17 H-8 Z" fill="#b46a4f"/>
      <path d="M0 -17 C-2 -30 -9 -36 -15 -38 M0 -17 C2 -30 9 -36 15 -38" fill="none" stroke="#5d8a68" stroke-width="3" stroke-linecap="round"/>
      <ellipse cx="-15" cy="-40" rx="5.5" ry="8" fill="#6b9874" transform="rotate(-26 -15 -40)"/>
      <ellipse cx="15" cy="-40" rx="5.5" ry="8" fill="#5d8a68" transform="rotate(26 15 -40)"/>
      <ellipse cx="0" cy="-44" rx="5.5" ry="9" fill="#7aa582"/>
    </g>
  </g>`;
}

function lampArt(includeGlowBulb = true) {
  return `<g>
    <ellipse cx="780" cy="452" rx="30" ry="8" fill="#0b0704" opacity=".35" filter="url(#blurS)"/>
    <ellipse cx="780" cy="450" rx="28" ry="7" fill="url(#brass)"/>
    <rect x="775" y="172" width="9" height="280" rx="4" fill="url(#brass)"/>
    <rect x="777" y="178" width="2.4" height="268" fill="#fff" opacity=".35"/>
    <path d="M757 150 Q780 128 803 150 L814 176 Q780 190 746 176 Z" fill="url(#shadeGrad)" filter="url(#softS)"/>
    <path d="M760 154 Q780 136 800 154" fill="none" stroke="#ffe3ad" stroke-width="3" opacity=".55"/>
    ${includeGlowBulb ? `<ellipse cx="780" cy="180" rx="30" ry="6" fill="#ffe7b0"/>` : ''}
    <path d="M762 150 L750 176 M798 150 L810 176 M780 136 L780 186" stroke="#8a4a30" stroke-width="1.6" opacity=".35" fill="none"/>
  </g>`;
}

function plantLeft() {
  return `<g transform="translate(40 458) scale(0.99)">
    <ellipse cx="0" cy="4" rx="46" ry="9" fill="#0b0704" opacity=".32" filter="url(#blurS)"/>
    <g>
      <path d="M0 -6 C-48 -34 -64 -96 -38 -136 C-6 -108 -2 -52 0 -6 Z" fill="#5d8a68"/>
      <path d="M0 -6 C44 -32 66 -88 44 -128 C12 -106 2 -52 0 -6 Z" fill="#4d7a5c"/>
      <path d="M0 -10 C-12 -64 -4 -132 8 -168 C28 -122 24 -60 0 -10 Z" fill="#6b9874"/>
      <path d="M0 -4 C-32 -24 -60 -56 -68 -90 C-36 -82 -12 -48 0 -4 Z" fill="#456f55"/>
      <path d="M0 -4 C32 -22 60 -50 74 -80 C40 -72 12 -44 0 -4 Z" fill="#3f684f"/>
      <path d="M0 -4 C-20 -20 -30 -46 -24 -66 C-8 -54 -2 -28 0 -4 Z" fill="#75a17c"/>
      <path d="M2 -18 C2 -72 4 -112 8 -160 M0 -18 C-10 -56 -26 -88 -42 -112 M0 -18 C12 -54 30 -82 46 -104" fill="none" stroke="#2f523e" stroke-width="2.2" opacity=".5"/>
    </g>
    <path d="M-38 0 H38 L29 62 Q0 70 -29 62 Z" fill="#b8684b"/>
    <path d="M-38 0 H38 L35 14 H-35 Z" fill="#fff" opacity=".18"/>
    <path d="M-14 22 L-11 58 M6 22 L5 60 M22 20 L18 56" stroke="#000" stroke-width="2" opacity=".14"/>
    <path d="M-22 6 Q0 12 22 6" fill="none" stroke="#000" stroke-width="2" opacity=".12"/>
  </g>`;
}

function sofaArt() {
  return `<g>
    <ellipse cx="352" cy="438" rx="310" ry="32" fill="#0b0704" opacity=".38" filter="url(#blurB)"/>
    <!-- base y patas -->
    <rect x="108" y="396" width="520" height="34" rx="18" fill="#224444"/>
    <g fill="#4b3220"><rect x="128" y="426" width="20" height="18" rx="6"/><rect x="230" y="430" width="20" height="16" rx="6"/><rect x="486" y="430" width="20" height="16" rx="6"/><rect x="620" y="442" width="20" height="16" rx="6"/></g>
    <!-- chaise derecha -->
    <g filter="url(#soft)">
      <rect x="500" y="366" width="158" height="88" rx="32" fill="url(#tealShade2)"/>
    </g>
    <rect x="500" y="366" width="158" height="88" rx="32" fill="url(#corduroy)" opacity=".85"/>
    <path d="M518 376 C552 368 606 368 640 376" fill="none" stroke="#fff" stroke-width="3" opacity=".2" stroke-linecap="round"/>
    <path d="M510 442 C546 450 616 450 650 442" fill="none" stroke="#102828" stroke-width="5" opacity=".35" stroke-linecap="round"/>
    <!-- respaldo principal -->
    <rect x="104" y="236" width="486" height="120" rx="52" fill="url(#tealShade)" filter="url(#soft)"/>
    <rect x="104" y="236" width="486" height="120" rx="52" fill="url(#corduroy)" opacity=".82"/>
    <!-- cojines de respaldo -->
    <g filter="url(#softS)">
      <rect x="136" y="246" width="114" height="88" rx="28" fill="#3a6f6d"/>
      <rect x="256" y="244" width="114" height="90" rx="28" fill="#336766"/>
      <rect x="376" y="244" width="114" height="90" rx="28" fill="#3a6f6d"/>
      <rect x="496" y="246" width="82" height="88" rx="26" fill="#336766"/>
    </g>
    <g fill="url(#corduroy)" opacity=".78">
      <rect x="136" y="246" width="114" height="88" rx="28"/><rect x="256" y="244" width="114" height="90" rx="28"/>
      <rect x="376" y="244" width="114" height="90" rx="28"/><rect x="496" y="246" width="82" height="88" rx="26"/>
    </g>
    <!-- asientos principales -->
    <g filter="url(#softS)">
      <rect x="140" y="330" width="152" height="74" rx="28" fill="url(#tealShade2)"/>
      <rect x="298" y="330" width="152" height="74" rx="28" fill="url(#tealShade2)"/>
      <rect x="456" y="334" width="76" height="70" rx="28" fill="url(#tealShade2)"/>
    </g>
    <g fill="url(#corduroy)" opacity=".85">
      <rect x="140" y="330" width="152" height="74" rx="28"/><rect x="298" y="330" width="152" height="74" rx="28"/><rect x="456" y="334" width="76" height="70" rx="28"/>
    </g>
    <path d="M160 342 C206 334 246 334 276 340 M318 342 C364 334 404 334 434 340 M468 346 C490 340 510 340 522 344" fill="none" stroke="#fff" stroke-width="2.6" opacity=".24" stroke-linecap="round"/>
    <!-- brazos -->
    <g filter="url(#soft)">
      <rect x="84" y="300" width="64" height="112" rx="32" fill="url(#tealShade2)"/>
      <rect x="552" y="298" width="64" height="92" rx="32" fill="url(#tealShade2)"/>
    </g>
    <rect x="84" y="300" width="64" height="112" rx="32" fill="url(#corduroy)" opacity=".85"/>
    <rect x="552" y="298" width="64" height="92" rx="32" fill="url(#corduroy)" opacity=".85"/>
    <path d="M96 322 C98 312 106 306 118 306" fill="none" stroke="#fff" stroke-width="3" opacity=".22" stroke-linecap="round"/>
    <path d="M564 318 C566 310 574 304 584 304" fill="none" stroke="#fff" stroke-width="3" opacity=".22" stroke-linecap="round"/>
    <!-- manta mostaza en la chaise -->
    <path d="M596 380 C626 368 668 374 688 392 C680 426 660 448 634 452 C610 448 594 420 596 380 Z" fill="#dfa94a" filter="url(#softS)"/>
    <path d="M596 380 C626 368 668 374 688 392 C680 426 660 448 634 452 C610 448 594 420 596 380 Z" fill="url(#knit)"/>
    <path d="M608 440 l-2 9 M622 447 l-2 9 M636 450 l-1 9 M650 446 l0 9 M664 438 l2 9" stroke="#b07d2f" stroke-width="3" stroke-linecap="round"/>
    <!-- cojines sueltos -->
    <g transform="translate(168 300) rotate(-13)" filter="url(#softS)">
      <rect x="-27" y="-25" width="54" height="50" rx="16" fill="#dfa94a"/>
      <rect x="-27" y="-25" width="54" height="50" rx="16" fill="url(#velvet)"/>
      <path d="M-17 -7 H17 M-17 7 H17" stroke="#fff" stroke-width="2.2" opacity=".35"/>
    </g>
    <g transform="translate(530 294)" filter="url(#softS)">
      <circle r="29" fill="#c77456"/><circle r="29" fill="url(#boucle)" opacity=".6"/>
      <path d="M-17 -8 C-6 2 6 2 17 -8 M-15 10 C-4 16 4 16 15 10" fill="none" stroke="#fff" stroke-width="2.4" opacity=".35"/>
    </g>
    <g transform="translate(476 306) rotate(8)" filter="url(#softS)">
      <rect x="-22" y="-21" width="44" height="42" rx="14" fill="#f1e3c4"/>
      <path d="M-14 -8 H14 M-14 2 H14 M-14 11 H4" stroke="#c77456" stroke-width="3" opacity=".6" stroke-linecap="round"/>
    </g>
  </g>`;
}

function sideTableArt() {
  return `<g>
    <ellipse cx="706" cy="462" rx="48" ry="10" fill="#0b0704" opacity=".34" filter="url(#blurS)"/>
    <rect x="701" y="392" width="10" height="62" rx="4" fill="url(#brass)"/>
    <ellipse cx="706" cy="458" rx="34" ry="8" fill="#a07d42"/>
    <ellipse cx="706" cy="384" rx="48" ry="13" fill="#6b4a31" filter="url(#softS)"/>
    <ellipse cx="706" cy="380" rx="48" ry="12" fill="#8a6442"/>
    <ellipse cx="706" cy="380" rx="38" ry="8" fill="none" stroke="#9b7450" stroke-width="1.4" opacity=".7"/>
    <!-- tacita -->
    <ellipse cx="700" cy="376" rx="22" ry="6" fill="#f1e3c4" filter="url(#softS)"/>
    <path d="M716 354 Q730 353 728 362 Q726 370 714 367" fill="none" stroke="#f1e3c4" stroke-width="4"/>
    <rect x="684" y="342" width="28" height="32" rx="8" fill="#f6eedc" filter="url(#softS)"/>
    <rect x="684" y="356" width="28" height="7" fill="#c77456" opacity=".85"/>
    <ellipse cx="698" cy="343" rx="12" ry="4" fill="#6b4630"/>
    <g stroke="#fff" stroke-width="2.2" opacity=".62" fill="none" stroke-linecap="round">
      <path d="M692 332 C688 324 698 320 694 310"/><path d="M703 332 C700 325 710 321 706 311"/>
    </g>
  </g>`;
}

function floorRug() {
  return `<g>
    <ellipse cx="360" cy="446" rx="322" ry="38" fill="#b9583f" opacity=".95"/>
    <ellipse cx="360" cy="446" rx="322" ry="38" fill="url(#boucle)" opacity=".4"/>
    <ellipse cx="360" cy="446" rx="292" ry="30" fill="none" stroke="#f1e3c4" stroke-width="4" opacity=".7" stroke-dasharray="20 14"/>
    <ellipse cx="360" cy="446" rx="258" ry="24" fill="none" stroke="#8f3e2b" stroke-width="2.5" opacity=".5"/>
  </g>`;
}

function extraWallArt() {
  return `<g>
    <!-- repisa flotante central con cositas -->
    <g>
      <rect x="324" y="174" width="170" height="8" rx="4" fill="url(#wood)" filter="url(#softS)"/>
      <rect x="324" y="174" width="170" height="2" fill="#fff" opacity=".16"/>
      <!-- cactus chico -->
      <g transform="translate(342 174)">
        <path d="M-11 0 H11 L9 -16 H-9 Z" fill="#c77456"/>
        <rect x="-4" y="-31" width="8" height="16" rx="4" fill="#6b9874"/>
        <path d="M-4 -23 C-10 -23 -11 -27 -11 -30 M4 -26 C10 -26 11 -30 11 -33" stroke="#6b9874" stroke-width="4" fill="none" stroke-linecap="round"/>
        <circle cx="0" cy="-32" r="2.2" fill="#f4c95d"/>
      </g>
      <!-- jueguitos apilados -->
      <g transform="translate(368 174)">
        <rect x="0" y="-34" width="8" height="34" rx="2" fill="#dfa94a"/>
        <rect x="9" y="-30" width="7" height="30" rx="2" fill="#2f5e5e"/>
        <rect x="17" y="-27" width="7" height="27" rx="2" fill="#c77456"/>
        <rect x="26" y="-32" width="6" height="32" rx="2" fill="#e8dcc3"/>
        <rect x="2" y="-28" width="4" height="6" fill="#8a5a2b" opacity=".6"/>
        <rect x="11" y="-24" width="3" height="6" fill="#f1e3c4" opacity=".8"/>
      </g>
      <!-- controlcito de adorno -->
      <g transform="translate(424 174)">
        <path d="M-17 -10 C-11 -15 -4 -13 0 -11 C4 -13 11 -15 17 -10 C23 -4 24 8 18 12 C13 15 10 8 7 4 L-7 4 C-10 8 -13 15 -18 12 C-24 8 -23 -4 -17 -10 Z" fill="#2b3138" stroke="#151a1e" stroke-width="1.4"/>
        <circle cx="-10" cy="0" r="3" fill="#171c20"/><circle cx="10" cy="2" r="3" fill="#171c20"/>
        <path d="M-4 -4 v6 M-7 -1 h6" stroke="#9aa6b0" stroke-width="1.6" stroke-linecap="round"/>
        <circle cx="6" cy="-4" r="1.5" fill="#e66a5a"/><circle cx="9" cy="-1" r="1.5" fill="#e9b84a"/><circle cx="6" cy="2" r="1.5" fill="#6fbf8a"/>
      </g>
      <!-- tacita / matero chico -->
      <g transform="translate(466 174)">
        <ellipse cx="0" cy="0" rx="13" ry="3.4" fill="#e8dcc3"/>
        <rect x="-8" y="-15" width="16" height="15" rx="4" fill="#e8dcc3"/>
        <path d="M8 -11 Q15 -10 13 -5 Q12 -2 8 -4" fill="none" stroke="#e8dcc3" stroke-width="2.6"/>
        <ellipse cx="0" cy="-15" rx="7" ry="2.2" fill="#6b4630"/>
        <path d="M-2 -19 C-4 -23 2 -25 0 -29" stroke="#fff" stroke-width="1.6" fill="none" opacity=".55" stroke-linecap="round"/>
      </g>
    </g>
    <!-- repisa baja derecha con consolita y enredadera -->
    <g>
      <rect x="602" y="204" width="134" height="8" rx="4" fill="url(#wood)" filter="url(#softS)"/>
      <rect x="602" y="204" width="134" height="2" fill="#fff" opacity=".16"/>
      <!-- parlantito -->
      <g transform="translate(620 204)">
        <rect x="-12" y="-26" width="24" height="26" rx="4" fill="#2b3138"/>
        <circle cx="0" cy="-14" r="6.5" fill="#171c20" stroke="#4c5560" stroke-width="1.4"/><circle cx="0" cy="-14" r="2" fill="#7fd8c4"/>
        <circle cx="0" cy="-5" r="1.6" fill="#5b6672"/>
      </g>
      <!-- juegos -->
      <g transform="translate(648 204)">
        <rect x="0" y="-26" width="8" height="26" rx="2" fill="#b64f3c"/>
        <rect x="9" y="-24" width="8" height="24" rx="2" fill="#2f5e5e"/>
        <rect x="18" y="-22" width="7" height="22" rx="2" fill="#dfa94a"/>
        <rect x="2" y="-21" width="4" height="6" fill="#f1e3c4" opacity=".75"/>
        <rect x="11" y="-19" width="4" height="5" fill="#f1e3c4" opacity=".65"/>
      </g>
      <!-- plantita colgante -->
      <g transform="translate(706 204)">
        <path d="M-10 0 H10 L8 -15 H-8 Z" fill="#b46a4f"/>
        <path d="M0 -15 C-3 -28 5 -34 10 -38 M-4 -15 C-8 -26 -14 -30 -18 -34" stroke="#5d8a68" stroke-width="3" fill="none" stroke-linecap="round"/>
        <ellipse cx="10" cy="-39" rx="5" ry="7" fill="#7aa582" transform="rotate(28 10 -39)"/>
        <ellipse cx="-18" cy="-35" rx="5" ry="7" fill="#6b9874" transform="rotate(-28 -18 -35)"/>
        <ellipse cx="0" cy="-17" rx="4" ry="6" fill="#8ab591"/>
        <!-- hojas cayendo por la repisa -->
        <path d="M8 -3 C18 6 22 20 20 34" stroke="#5d8a68" stroke-width="2.2" fill="none" stroke-linecap="round"/>
        <ellipse cx="12" cy="6" rx="4" ry="5.5" fill="#7aa582" transform="rotate(35 12 6)"/>
        <ellipse cx="19" cy="18" rx="4" ry="5.5" fill="#6b9874" transform="rotate(20 19 18)"/>
        <ellipse cx="20" cy="32" rx="4" ry="5.5" fill="#7aa582" transform="rotate(8 20 32)"/>
      </g>
    </g>
  </g>`;
}

function roomSVG() {
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 800 480" width="800" height="480">
    ${defs()}
    <!-- pared -->
    <rect width="800" height="350" fill="url(#wall)"/>
    <rect width="800" height="350" fill="url(#wallWarm)"/>
    <!-- zócalo / wainscot -->
    <rect x="0" y="300" width="800" height="52" fill="#2a4a3b"/>
    <rect x="0" y="294" width="800" height="7" fill="#3e6653"/>
    <rect x="0" y="295.5" width="800" height="2" fill="#fff" opacity=".18"/>
    <path d="M0 314 H800" stroke="#1d3328" stroke-width="2" opacity=".5"/>
    <!-- piso -->
    <rect x="0" y="350" width="800" height="130" fill="url(#floor)"/>
    <rect x="0" y="350" width="800" height="130" fill="url(#planks)"/>
    <rect x="0" y="350" width="800" height="4" fill="#2c1c10" opacity=".5"/>
    <rect x="0" y="354" width="800" height="2" fill="#fff" opacity=".07"/>
    <!-- decoración de pared -->
    ${shelfArt()}
    ${futbolFrame1(318, 40, 80, 92)}
    ${futbolFrame2(408, 56, 82, 76)}
    ${alienPoster(500, 44, 82, 86)}
    ${extraWallArt()}
    ${tvBackground()}
    ${lampArt()}
    <!-- alfombra -->
    ${floorRug()}
    <!-- sofá -->
    ${sofaArt()}
    <!-- mesita y tacita -->
    ${sideTableArt()}
    <!-- planta grande izquierda -->
    ${plantLeft()}
    <!-- librocito en el suelo -->
    <g transform="translate(104 466) rotate(-4)">
      <rect x="-26" y="-8" width="52" height="10" rx="3" fill="#2f5e5e"/><rect x="-20" y="-13" width="46" height="8" rx="3" fill="#dfa94a"/><rect x="-16" y="-17" width="38" height="6" rx="3" fill="#c77456"/>
    </g>
  </svg>`;
}

function lampGlowSVG() {
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 800 480" width="800" height="480">
    <defs>
      <radialGradient id="lg" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="#ffe8b6" stop-opacity=".56"/><stop offset=".25" stop-color="#ffd58a" stop-opacity=".3"/><stop offset=".58" stop-color="#ffbe6a" stop-opacity=".11"/><stop offset="1" stop-color="#ffbe6a" stop-opacity="0"/></radialGradient>
      <radialGradient id="cone" cx=".5" cy="0" r="1"><stop offset="0" stop-color="#ffe2a8" stop-opacity=".34"/><stop offset="1" stop-color="#ffe2a8" stop-opacity="0"/></radialGradient>
    </defs>
    <ellipse cx="740" cy="220" rx="430" ry="350" fill="url(#lg)"/>
    <ellipse cx="778" cy="176" rx="58" ry="44" fill="#fff0c9" opacity=".38" filter="url(#blurB)"/>
    <path d="M700 176 L810 176 L860 470 L580 470 Z" fill="url(#cone)" opacity=".28" filter="url(#blurB)"/>
  </svg>`;
}

function nightDimSVG() {
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 800 480" width="800" height="480">
    <defs>
      <radialGradient id="nd" cx=".5" cy=".45" r=".75"><stop offset="0" stop-color="#071322" stop-opacity=".40"/><stop offset=".7" stop-color="#071322" stop-opacity=".48"/><stop offset="1" stop-color="#040c16" stop-opacity=".62"/></radialGradient>
    </defs>
    <rect width="800" height="480" fill="url(#nd)"/>
  </svg>`;
}

function tvGlowSVG(stops) {
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 800 480" width="800" height="480">
    <defs><radialGradient id="tg" cx=".5" cy=".5" r=".5">${stops}</radialGradient></defs>
    <ellipse cx="668" cy="76" rx="330" ry="270" fill="url(#tg)"/>
  </svg>`;
}

// ---------------------------------------------------------------- render
const jobs = [
  { name: 'room', html: wrapSvg(roomSVG(), '#000') },
  { name: 'lamp_glow', html: wrapSvg(lampGlowSVG(), 'transparent') },
  { name: 'night_dim', html: wrapSvg(nightDimSVG(), 'transparent') },
  { name: 'tv_glow_cool', html: wrapSvg(tvGlowSVG('<stop offset="0" stop-color="#9fdcff" stop-opacity=".62"/><stop offset=".35" stop-color="#4c9ee6" stop-opacity=".28"/><stop offset=".7" stop-color="#3f7fd0" stop-opacity=".08"/><stop offset="1" stop-color="#3f7fd0" stop-opacity="0"/>'), 'transparent') },
  { name: 'tv_glow_warm', html: wrapSvg(tvGlowSVG('<stop offset="0" stop-color="#ffe0a0" stop-opacity=".6"/><stop offset=".35" stop-color="#ffab6b" stop-opacity=".28"/><stop offset=".7" stop-color="#e8875a" stop-opacity=".08"/><stop offset="1" stop-color="#e8875a" stop-opacity="0"/>'), 'transparent') },
  { name: 'tv_glow_game', html: wrapSvg(tvGlowSVG('<stop offset="0" stop-color="#9af2ff" stop-opacity=".72"/><stop offset=".35" stop-color="#3fa7e8" stop-opacity=".32"/><stop offset=".7" stop-color="#4a5be0" stop-opacity=".1"/><stop offset="1" stop-color="#4a5be0" stop-opacity="0"/>'), 'transparent') },
  { name: 'tv_glow_music', html: wrapSvg(tvGlowSVG('<stop offset="0" stop-color="#ffc0f0" stop-opacity=".68"/><stop offset=".35" stop-color="#c06be8" stop-opacity=".3"/><stop offset=".7" stop-color="#5f7fe8" stop-opacity=".1"/><stop offset="1" stop-color="#5f7fe8" stop-opacity="0"/>'), 'transparent') }
];

function wrapSvg(svg, bg) {
  return `<!doctype html><html><head><meta charset="utf-8"><style>html,body{margin:0;background:${bg}}svg{display:block;width:800px;height:480px}</style></head><body>${svg}</body></html>`;
}

for (const j of jobs) fs.writeFileSync(path.join(HTML, j.name + '.html'), j.html);

const { chromium } = require('playwright-core');
const browser = await chromium.launch({
  executablePath: '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
  headless: true, args: ['--no-sandbox', '--force-color-profile=srgb']
});
const page = await browser.newPage({ viewport: { width: 800, height: 480 }, deviceScaleFactor: 2 });
for (const j of jobs) {
  await page.goto('file://' + path.join(HTML, j.name + '.html'));
  await page.waitForTimeout(120);
  await page.screenshot({ path: path.join(OUT, j.name + '.png'), clip: { x: 0, y: 0, width: 800, height: 480 }, omitBackground: j.name !== 'room' });
  console.log('✓', path.join('nebu/lugarcito', j.name + '.png'));
}
await browser.close();
