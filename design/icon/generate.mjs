// Draws the Deck icon ("F", stacked pages) and writes every platform's files.
// Run from anywhere: node design/icon/generate.mjs (needs rsvg-convert).
import { execFileSync } from 'node:child_process';
import { mkdirSync, writeFileSync, rmSync, readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const root = join(here, '..', '..');
const tmp = join(here, '.out');

// The art lives on a 1024 canvas and is kept inside a circle of radius ~390,
// so the Android circle mask never cuts it.
const plates = [
  { x: 336, y: 232, w: 352, h: 300, r: 80, tone: 'back' },
  { x: 290, y: 306, w: 444, h: 340, r: 96, tone: 'middle' },
  { x: 244, y: 396, w: 536, h: 380, r: 112, tone: 'front' },
];
const dot = { x: 682, y: 678, r: 48 };

const tones = {
  light: {
    bg: ['#FFFFFF', '#DEDFE4'], back: ['#DDDEE3', '#CBCCD3'], middle: ['#CDCED5', '#B4B5BE'],
    front: ['#4A4B51', '#121214'], dot: ['#7C68F5', '#4C37CC'], shadow: 0.24,
  },
  dark: {
    bg: ['#36373C', '#0D0D0F'], back: ['#46474D', '#36373C'], middle: ['#5F6068', '#46474E'],
    front: ['#FFFFFF', '#CFD0D6'], dot: ['#A599FF', '#7565F0'], shadow: 0.5,
  },
};

const rect = (p) => `<rect x="${p.x}" y="${p.y}" width="${p.w}" height="${p.h}" rx="${p.r}"`;
const circle = (c) => `<circle cx="${c.x}" cy="${c.y}" r="${c.r}"`;
const grad = (id, [a, b]) =>
  `<linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient>`;

function defs(t) {
  return Object.entries(t).filter(([, v]) => Array.isArray(v)).map(([k, v]) => grad(k, v)).join('')
    + '<linearGradient id="edge" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#fff" stop-opacity=".6"/><stop offset=".45" stop-color="#fff" stop-opacity="0"/></linearGradient>'
    + `<filter id="lift" x="-30%" y="-30%" width="160%" height="170%"><feDropShadow dx="0" dy="14" stdDeviation="16" flood-color="#000" flood-opacity="${t.shadow}"/></filter>`;
}

// The plates and the dot, without background.
function art(t) {
  const piece = (shape, tone) =>
    `${shape} fill="url(#${tone})" filter="url(#lift)"/>${shape} fill="none" stroke="url(#edge)" stroke-width="5"/>`;
  return plates.map((p) => piece(rect(p), p.tone)).join('') + piece(circle(dot), 'dot');
}

const svg = (size, body, d = '') =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 ${size} ${size}"><defs>${d}</defs>${body}</svg>`;

const designs = {
  // Full bleed square: iOS and Android masks are applied by the system.
  'square-light': svg(1024, `<rect width="1024" height="1024" fill="url(#bg)"/>${art(tones.light)}`, defs(tones.light)),
  // iOS 18 dark appearance: transparent, the system draws the dark ground.
  'square-dark': svg(1024, art(tones.dark), defs(tones.dark)),
  // iOS 18 tinted appearance and Android themed icon: one colour, tones as alpha.
  'mono-1024': svg(1024, `<mask id="m">${plates.map((p, i) => `${rect(p)} fill="#fff" fill-opacity="${[0.4, 0.65, 1][i]}"/>`).join('')}${circle(dot)} fill="#000"/></mask><rect width="1024" height="1024" fill="#fff" mask="url(#m)"/>`),
  // macOS: the body is 824 on 1024 with its own shadow (Apple's grid).
  'mac': svg(1024,
    `<g filter="url(#tile)"><rect x="100" y="100" width="824" height="824" rx="185" fill="url(#bg)"/></g>`
    + `<g clip-path="url(#body)" transform="translate(100 100) scale(${824 / 1024})">${art(tones.light)}</g>`,
    defs(tones.light)
      + '<clipPath id="body"><rect width="1024" height="1024" rx="230"/></clipPath>'
      + '<filter id="tile" x="-10%" y="-10%" width="120%" height="125%"><feDropShadow dx="0" dy="10" stdDeviation="10" flood-color="#000" flood-opacity=".3"/></filter>'),
};

// Android adaptive layers are 108dp; the visible 72dp holds the 1024 canvas.
const fg = 72 / 108;
const layer = (inner) => svg(1024, `<g transform="translate(${512 * (1 - fg)} ${512 * (1 - fg)}) scale(${fg})">${inner}</g>`);
designs['android-foreground'] = layer(art(tones.light)).replace('<defs></defs>', `<defs>${defs(tones.light)}</defs>`);
designs['android-background'] = svg(1024, '<rect width="1024" height="1024" fill="url(#bg)"/>', defs(tones.light));
designs['android-monochrome'] = layer(designs['mono-1024'].replace(/^<svg[^>]*>|<\/svg>$/g, ''));
// Before Android 8 there is no mask: a rounded square with a little air.
designs['android-legacy'] = svg(1024,
  `<g transform="translate(64 64) scale(${896 / 1024})"><clipPath id="c"><rect width="1024" height="1024" rx="230"/></clipPath><g clip-path="url(#c)"><rect width="1024" height="1024" fill="url(#bg)"/>${art(tones.light)}</g></g>`,
  defs(tones.light));

rmSync(tmp, { recursive: true, force: true });
mkdirSync(tmp, { recursive: true });
for (const [name, s] of Object.entries(designs)) writeFileSync(join(tmp, `${name}.svg`), s);
writeFileSync(join(here, 'deck-icon.svg'), designs['square-light']);
writeFileSync(join(here, 'deck-icon-dark.svg'), designs['square-dark']);

function png(name, size, out, { opaque = false } = {}) {
  mkdirSync(dirname(out), { recursive: true });
  const args = ['-w', size, '-h', size, join(tmp, `${name}.svg`), '-o', out];
  if (opaque) args.unshift('-b', '#FFFFFF');
  execFileSync('rsvg-convert', args.map(String));
}

// iOS: one 1024 per appearance; Xcode makes the sizes.
const ios = join(root, 'apps/deck/ios/Runner/Assets.xcassets/AppIcon.appiconset');
for (const f of readdirSync(ios)) rmSync(join(ios, f));
png('square-light', 1024, join(ios, 'icon.png'), { opaque: true });
png('square-dark', 1024, join(ios, 'icon-dark.png'));
png('mono-1024', 1024, join(ios, 'icon-tinted.png'));
const appearance = (v) => [{ appearance: 'luminosity', value: v }];
writeFileSync(join(ios, 'Contents.json'), JSON.stringify({
  images: [
    { filename: 'icon.png', idiom: 'universal', platform: 'ios', size: '1024x1024' },
    { appearances: appearance('dark'), filename: 'icon-dark.png', idiom: 'universal', platform: 'ios', size: '1024x1024' },
    { appearances: appearance('tinted'), filename: 'icon-tinted.png', idiom: 'universal', platform: 'ios', size: '1024x1024' },
  ],
  info: { author: 'xcode', version: 1 },
}, null, 2) + '\n');

// macOS host: keeps Flutter's file names, which Contents.json already lists.
const mac = join(root, 'apps/host/macos/Runner/Assets.xcassets/AppIcon.appiconset');
for (const s of [16, 32, 64, 128, 256, 512, 1024]) png('mac', s, join(mac, `app_icon_${s}.png`));

// Android.
const res = join(root, 'apps/deck/android/app/src/main/res');
const densities = { mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 };
for (const [d, k] of Object.entries(densities)) {
  const dir = join(res, `mipmap-${d}`);
  png('android-legacy', 48 * k, join(dir, 'ic_launcher.png'));
  png('android-foreground', 108 * k, join(dir, 'ic_launcher_foreground.png'));
  png('android-background', 108 * k, join(dir, 'ic_launcher_background.png'));
  png('android-monochrome', 108 * k, join(dir, 'ic_launcher_monochrome.png'));
}
mkdirSync(join(res, 'mipmap-anydpi-v26'), { recursive: true });
writeFileSync(join(res, 'mipmap-anydpi-v26/ic_launcher.xml'), `<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
    <monochrome android:drawable="@mipmap/ic_launcher_monochrome" />
</adaptive-icon>
`);

// Play Store listing.
png('square-light', 512, join(here, 'play-store-512.png'), { opaque: true });
rmSync(tmp, { recursive: true, force: true });
console.log('done');
