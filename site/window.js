// What more than one drawing uses: the sample torrents, how numbers are written, the small icons and the posters.
// Light or dark, for every drawing at once. It starts as your Mac is.
const LOOK = { dark: matchMedia('(prefers-color-scheme:dark)').matches };
//  name, GiB, percent, state, down KiB/s, up KiB/s, seeds, all seeds, peers, all peers, minutes left, ratio, place in the queue, poster
const TB_ALL = [
  ['Tears.of.Steel.2012.2160p.WEB.x265.10bit.HDR', 6.4, 38, 'down', 8806, 410, 14, 632, 5, 295, 8, .12, 1, 'steel'],
  ['0ad-0.27.0-macos-aarch64.dmg', 1.5, 72, 'down', 2970, 205, 31, 88, 4, 12, 3, .31, 2, 'ad'],
  ['Cosmos.Laundromat.2015.1080p.BluRay.x264', 2.2, 9, 'stall', 0, 0, 0, 4, 0, 3, null, .02, 3, 'cosmos'],
  ['blender-4.3-benchmark-scenes', 14.8, 0, 'queue', 0, 0, 0, 57, 0, 9, null, 0, 4, ''],
  ['Pioneer.One.S01.COMPLETE.720p.x264-VODO', 4.2, 61, 'error', 0, 0, 0, 45, 0, 2, null, .2, 5, 'pioneer'],
  ['magnet: Agent 327, Operation Barbershop', 0, 0, 'meta', 0, 0, 0, 12, 2, 7, null, 0, 0, ''],
  ['Sintel.2010.1080p.BluRay.x264', 1.1, 100, 'up', 0, 1434, 0, 412, 9, 286, null, 2.34, 0, 'sintel'],
  ['ubuntu-24.04.1-desktop-amd64.iso', 5.9, 100, 'up', 0, 2253, 0, 4120, 22, 341, null, 5.02, 0, ''],
  ['debian-12.5.0-amd64-DVD-1.iso', 3.7, 100, 'up', 0, 922, 0, 840, 6, 97, null, 3.3, 0, ''],
  ['libreoffice-25.2-macos.dmg', .3, 100, 'wait', 0, 0, 0, 74, 0, 6, null, .9, 0, ''],
  ['nixos-26.05-graphical-x86_64.iso', 3.1, 47, 'check', 0, 0, 0, 0, 0, 0, null, .6, 0, ''],
  ['gimp-3.0-user-manual', .2, 100, 'move', 0, 0, 0, 9, 0, 1, null, 2.1, 0, ''],
  ['Spring.2019.2160p.WEB.x265', 1.8, 100, 'idle', 0, 0, 0, 120, 0, 4, null, 1.1, 0, 'spring'],
  ['archlinux-2026.12.01-x86_64.iso', 1.2, 100, 'idle', 0, 0, 0, 1980, 0, 31, null, 1.87, 0, ''],
  ['Big.Buck.Bunny.2008.1080p.BluRay.x264', .9, 64, 'stop', 0, 0, 0, 290, 0, 18, null, .4, 0, 'bunny'],
  ['fedora-workstation-41-x86_64.iso', 2.2, 22, 'stop', 0, 0, 0, 510, 0, 26, null, 0, 0, ''],
  ['SuperTuxKart-1.4-mac', .7, 100, 'done', 0, 0, 0, 61, 0, 2, null, 1, 0, 'kart'],
  ['Elephants.Dream.2006.1080p', .8, 100, 'done', 0, 0, 0, 77, 0, 1, null, 1.4, 0, 'dream'],
  ['Caminandes.S01.1080p.WEB', .5, 100, 'done', 0, 0, 0, 39, 0, 0, null, 1.2, 0, 'llama']
].map((x, i) => Object.fromEntries(['name', 'size', 'p', 'st', 'dn', 'up', 's', 'ss', 'l', 'ls', 'eta', 'ratio', 'q', 'art', 'id'].map((k, n) => [k, [...x, i][n]])));
// Names as long as real ones.
const TB_LONG = { steel: 'Tears.of.Steel.2012.2160p.WEB-DL.DDP5.1.HDR10.x265.10bit-VODO', cosmos: 'Cosmos.Laundromat.2015.1080p.BluRay.DTS-HD.MA.5.1.x264-ORCA', pioneer: 'Pioneer.One.S01.COMPLETE.720p.WEB-DL.AAC2.0.H.264-VODO', sintel: 'Sintel.2010.Remastered.2160p.UHD.BluRay.x265.10bit.HDR-ORCA', spring: 'Spring.2019.2160p.WEB-DL.DDP5.1.x265.10bit-BLENDER', bunny: 'Big.Buck.Bunny.2008.1080p.BluRay.60fps.DTS.x264-PEACH', dream: 'Elephants.Dream.2006.1080p.BluRay.AC3.x264-ORANGE', llama: 'Caminandes.S01.COMPLETE.1080p.WEB-DL.AAC2.0.H.264-LLAMA' };
TB_ALL.forEach(t => t.name = TB_LONG[t.art] || t.name);
const TB_ST = { meta: 'Downloading metadata', down: 'Downloading', stall: 'Stalled (DL)', queue: 'Queued (DL)', error: 'Errored', up: 'Seeding', idle: 'Seeding', wait: 'Queued (UP)', stop: 'Stopped', done: 'Completed', check: 'Checking', move: 'Moving' };
const TB_CAT = { Movies: /1080p|2160p|Agent/, 'TV Shows': /S01/, Games: /0ad|Kart/, Linux: /ubuntu|debian|fedora|arch|nixos/ }, TB_DAY = ['Today', 'Yesterday', 'Previous 7 Days', 'December'];
const tCat = t => /S01/.test(t.name) ? 'TV Shows' : Object.keys(TB_CAT).find(k => TB_CAT[k].test(t.name)) || 'Uncategorized';
// Group By: the names in their order, and which one a torrent is in
const TB_BY = {
  Status: [['Downloading', 'Seeding', 'Stopped', 'Completed', 'Checking and Moving', 'Errored'], t => ({ up: 'Seeding', idle: 'Seeding', wait: 'Seeding', stop: 'Stopped', done: 'Completed', check: 'Checking and Moving', move: 'Checking and Moving', error: 'Errored' })[t.st] || 'Downloading'],
  Category: [[...Object.keys(TB_CAT), 'Uncategorized'], tCat],
  Tracker: [['archive.org', 'debian.org', 'openbittorrent.com', 'ubuntu.com'], t => /ubuntu/.test(t.name) ? 'ubuntu.com' : /debian/.test(t.name) ? 'debian.org' : t.art ? 'archive.org' : 'openbittorrent.com'],
  'Date Added': [TB_DAY, t => TB_DAY[t.id < 3 ? 0 : t.id < 7 ? 1 : t.id < 14 ? 2 : 3]]
};
const tSize = g => !g ? '' : g < 1 ? `${(g * 1024).toFixed(1)} MiB` : `${g.toFixed(1)} GiB`, tSpeed = k => k >= 1024 ? `${(k / 1024).toFixed(1)} MiB/s` : k ? `${k.toFixed(1)} KiB/s` : '';
const tDim = (a, b) => `${a || '<i class="d">0</i>'} <i class="d">(${b})</i>`, tOff = t => t.st == 'stop' || t.st == 'done', tMin = m => m == null ? '' : m > 59 ? `${Math.floor(m / 60)}h ${m % 60}m` : `${m}m`;
const tEsc = t => t.replace(/[&<>"]/g, c => `&#${c.charCodeAt(0)};`);

const GX_ICON = {
  server: '<rect x="2" y="3" width="12" height="4.2" rx="1"/><rect x="2" y="8.8" width="12" height="4.2" rx="1"/><path d="M11.5 5.1h.01M11.5 10.9h.01"/>',
  all: '<path d="M2.5 4h11M2.5 8h11M2.5 12h11"/>', down: '<path d="M8 2.5v10.5M3.8 9 8 13.2 12.2 9"/>', up: '<path d="M8 13.5V3M3.8 7 8 2.8 12.2 7"/>', done: '<path d="m3 8.6 3.4 3.4L13 4.6"/>',
  stop: '<rect x="4" y="4" width="8" height="8" rx="1.4" fill="currentColor"/>', play: '<path d="M5 3.2v9.6L12.8 8z" fill="currentColor"/>', trash: '<path d="M2.8 4.4h10.4M6.2 4.2V2.7h3.6v1.5M4.2 4.6l.6 8.7h6.4l.6-8.7M6.8 7v4M9.2 7v4"/>',
  folder: '<path d="M2 12.6V3.6h4.2l1.6 1.8H14v7.2z"/>', plus: '<path d="M8 3v10M3 8h10"/>', find: '<circle cx="7" cy="7" r="4.2"/><path d="m10.2 10.2 3.3 3.3"/>', grid: '<rect x="2.5" y="2.5" width="4.4" height="4.4" rx="1"/><rect x="9.1" y="2.5" width="4.4" height="4.4" rx="1"/><rect x="2.5" y="9.1" width="4.4" height="4.4" rx="1"/><rect x="9.1" y="9.1" width="4.4" height="4.4" rx="1"/>',
  films: '<rect x="2" y="3" width="12" height="10" rx="1.6"/><path d="M5 3v10M11 3v10M2 6.3h3M2 9.7h3M11 6.3h3M11 9.7h3"/>', tv: '<rect x="2" y="3" width="12" height="8" rx="1.6"/><path d="M6 13.4h4"/>', games: '<path d="M4.6 5h6.8c2 0 3 5.8 1.7 6.6-1.2.7-2-1.9-3.2-1.9H6.1C4.9 9.7 4.1 12.3 2.9 11.6 1.6 10.8 2.6 5 4.6 5zM5.7 6.4v2M4.7 7.4h2M10.6 7.4h.1"/>', linux: '<circle cx="8" cy="8" r="5.7"/><circle cx="8" cy="8" r="1.7"/>',
  link: '<path d="M6.7 9.3a2.6 2.6 0 0 0 3.7 0l2.1-2.1a2.6 2.6 0 0 0-3.7-3.7l-.7.7M9.3 6.7a2.6 2.6 0 0 0-3.7 0L3.5 8.8a2.6 2.6 0 0 0 3.7 3.7l.7-.7"/>', chev: '<path d="m4 10 4-4 4 4"/>', x: '<path d="m4.5 4.5 7 7M11.5 4.5l-7 7"/>', tag: '<path d="M2.5 7.6V2.8h4.8l6 6-4.7 4.7z"/><path d="M5.3 5.5h.1"/>', undo: '<path d="M3 6.5h6.5a3.3 3.3 0 0 1 0 6.5H6M5.6 3.7 2.8 6.5l2.8 2.8"/>',
  updown: '<path d="M5 13V3.4M2.6 5.8 5 3.4l2.4 2.4M11 3v9.6M8.6 10.2l2.4 2.4 2.4-2.4"/>', rss: '<path d="M3.6 7.6a4.8 4.8 0 0 1 4.8 4.8M3.6 3.6a8.8 8.8 0 0 1 8.8 8.8M4.2 11.8h.01"/>', file: '<path d="M4 1.8h5l3.2 3.2v9.2H4z"/><path d="M9 1.8V5h3.2"/>',
  pane: '<rect x="2" y="3" width="12" height="10" rx="1.6"/><path d="M2 9.6h12v1.8a1.6 1.6 0 0 1-1.6 1.6H3.6A1.6 1.6 0 0 1 2 11.4z" fill="currentColor"/>', hide: '<path d="m4 6 4 4 4-4"/>', tower: '<path d="M8 7.5V14M5.6 9.6a3.4 3.4 0 0 1 0-4.8M10.4 4.8a3.4 3.4 0 0 1 0 4.8M3.6 11.6a6.2 6.2 0 0 1 0-8.8M12.4 2.8a6.2 6.2 0 0 1 0 8.8"/>', warn: '<path d="M8 2.4 14.4 13.4H1.6z"/><path d="M8 6.6v3M8 11.5v.1"/>', globe: '<circle cx="8" cy="8" r="5.8"/><path d="M2.2 8h11.6M8 2.2c-3.4 3.6-3.4 8 0 11.6M8 2.2c3.4 3.6 3.4 8 0 11.6"/>'
};
const gI = (k, px = 16) => `<svg width="${px}" height="${px}" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${GX_ICON[k]}</svg>`;
// The icon for Uncategorized: a folder with a line through it. tools/no_category.swift makes the app's symbol from it.
const UC_F = 'M2.75 5C2.75 3.4 3.7 2.5 5.2 2.5H8.5C9.4 2.5 9.8 2.7 10.4 3.2L11 3.7C11.5 4.1 11.9 4.3 12.7 4.3H19.8C21.3 4.3 22.25 5.2 22.25 6.7V14C22.25 15.6 21.3 16.5 19.8 16.5H5.2C3.7 16.5 2.75 15.6 2.75 14Z';
let ucId = 0;
const ucIcon = (w = 20) => { const id = 'ucm' + ucId++; return `<svg viewBox="0 0 25 19" width="${w}" height="${w * .76}" fill="none" stroke="currentColor" stroke-width="1.45" stroke-linecap="round" stroke-linejoin="round" overflow="visible" aria-hidden="true"><mask id="${id}" maskUnits="userSpaceOnUse" x="-2" y="-3" width="30" height="26"><path d="M-2-3H28V23H-2Z" fill="#fff" stroke="none"/><path d="M3.9.2 21.1 18.8" stroke="#000" stroke-width="4"/></mask><g mask="url(#${id})"><path d="${UC_F}"/><path d="M4.7 6.6H20.3" stroke-linecap="butt" stroke-width="1.35"/></g><path d="M3.9.2 21.1 18.8" stroke-width="1.4"/></svg>`; };

// The posters are my own drawings, only to show where a poster goes.
const GX_ART = {
  sintel: '<rect width="200" height="300" fill="#f0a35c"/><rect width="200" height="150" fill="#d9603f"/><circle cx="142" cy="112" r="34" fill="#ffe1a6"/><path d="M0 190 60 105l38 55 30-36 72 82v94H0z" fill="#7b3a4b"/><path d="M0 235 48 182l54 48 40-34 58 50v54H0z" fill="#43213a"/><path d="M60 108q18-24 40-8 20-20 44-6-22 2-32 18-8 10-18 4-14-12-34-8z" fill="#2b1429"/>',
  steel: '<rect width="200" height="300" fill="#0d2f38"/><g fill="#174a55"><path d="M0 170h30v130H0zM36 140h26v160H36zM68 185h34v115H68zM108 125h22v175h-22zM136 160h30v140h-30zM172 145h28v155h-28z"/></g><circle cx="100" cy="105" r="58" fill="#0a1f26" stroke="#5fd0d8" stroke-width="5"/><circle cx="100" cy="105" r="30" fill="#e2562f"/><circle cx="100" cy="105" r="11" fill="#ffe0b0"/><path d="M0 262q100-46 200 0v38H0z" fill="#071a20"/>',
  pioneer: '<rect width="200" height="300" fill="#efe3c8"/><path d="M0 214 200 170v130H0z" fill="#c23a2c"/><path d="M42 108a58 48 0 0 1 116 0q-14-12-29 0-14-12-29 0-14-12-29 0-15-12-29 0z" fill="#c23a2c"/><path d="M42 108 86 178M158 108l-44 70M100 108v70" stroke="#5b4a3c" stroke-width="2.5"/><path d="M84 178h32l14 38H70z" fill="#4b5a68"/><circle cx="100" cy="197" r="8" fill="#efe3c8"/>',
  ad: '<rect width="200" height="300" fill="#f2c987"/><circle cx="50" cy="66" r="26" fill="#fff1c9"/><path d="M28 148 100 98l72 50z" fill="#8a4b2a"/><g fill="#a9643a"><path d="M36 154h128v11H36zM40 169h16v66H40zM68 169h16v66H68zM116 169h16v66h-16zM144 169h16v66h-16zM92 169h16v66H92zM30 238h140v13H30z"/></g><path d="M0 251h200v49H0z" fill="#6b3820"/>',
  bunny: '<rect width="200" height="300" fill="#9fd8ef"/><path d="M0 200q60-44 110-10 50-30 90 0v110H0z" fill="#7cba4c"/><g fill="#a7a1b3"><ellipse cx="80" cy="92" rx="12" ry="40" transform="rotate(-10 80 92)"/><ellipse cx="120" cy="92" rx="12" ry="40" transform="rotate(10 120 92)"/><ellipse cx="100" cy="210" rx="56" ry="58"/><circle cx="100" cy="146" r="36"/></g><ellipse cx="100" cy="222" rx="34" ry="38" fill="#e6e1ea"/><g fill="#2e2a38"><circle cx="88" cy="140" r="4"/><circle cx="112" cy="140" r="4"/></g><ellipse cx="100" cy="153" rx="6" ry="4" fill="#e58a9b"/><path d="M0 262q100-24 200 0v38H0z" fill="#4f8f34"/>',
  kart: '<rect width="200" height="300" fill="#2f6fd0"/><path d="M0 170 200 130v170H0z" fill="#59606e"/><g fill="#fff"><path d="M0 40h25v25H0zM50 40h25v25H50zM100 40h25v25h-25zM150 40h25v25h-25zM25 65h25v25H25zM75 65h25v25H75zM125 65h25v25h-25zM175 65h25v25h-25z"/></g><path d="M50 190h100l18 34H32z" fill="#e0342c"/><circle cx="100" cy="160" r="28" fill="#1c1f27"/><ellipse cx="100" cy="166" rx="18" ry="19" fill="#fff"/><path d="M90 164h20l-10 9z" fill="#f5a623"/><circle cx="52" cy="230" r="19" fill="#15171c"/><circle cx="148" cy="230" r="19" fill="#15171c"/>',
  cosmos: '<rect width="200" height="300" fill="#2b2f6b"/><circle cx="100" cy="92" r="62" fill="#8d6be0"/><circle cx="100" cy="92" r="42" fill="#f0b6d8"/><circle cx="100" cy="92" r="20" fill="#fff2d0"/><path d="M0 214q100-52 200 0v86H0z" fill="#3f9c6b"/><g fill="#f6f3ee"><circle cx="84" cy="206" r="17"/><circle cx="104" cy="199" r="20"/><circle cx="122" cy="208" r="16"/><rect x="82" y="206" width="42" height="20" rx="10"/></g><ellipse cx="76" cy="207" rx="10" ry="12" fill="#33313d"/><path d="M90 224v16M116 224v16" stroke="#33313d" stroke-width="5"/>',
  spring: '<rect width="200" height="300" fill="#bfe3d8"/><circle cx="150" cy="62" r="24" fill="#fff6d8"/><path d="M0 170 54 92l44 60 36-42 66 74v116H0z" fill="#6aa7a0"/><path d="M0 216 62 156l50 46 34-26 54 44v80H0z" fill="#356f6c"/><path d="M100 262v-66M100 214l-22-20M100 206l22-24" stroke="#4a3527" stroke-width="7" stroke-linecap="round"/><g fill="#f28ba8"><circle cx="76" cy="190" r="13"/><circle cx="124" cy="178" r="15"/><circle cx="100" cy="182" r="17"/></g><path d="M0 258q100-22 200 0v42H0z" fill="#23504e"/>',
  dream: '<rect width="200" height="300" fill="#231a1c"/><g fill="none" stroke="#c98b3c" stroke-width="12"><circle cx="74" cy="112" r="38" stroke-dasharray="14 9"/><circle cx="140" cy="176" r="28" stroke="#8f4a2f" stroke-dasharray="12 8"/></g><circle cx="74" cy="112" r="20" fill="#e9b45f"/><circle cx="140" cy="176" r="13" fill="#c9693c"/><path d="M0 60h40M150 60h50M0 232h70M120 232h80" stroke="#5b4238" stroke-width="10"/><path d="M0 252h200v48H0z" fill="#120d0f"/>',
  llama: '<rect width="200" height="300" fill="#f6b04e"/><circle cx="52" cy="70" r="30" fill="#fff0c2"/><path d="M0 222q60-34 120-6t80-10v94H0z" fill="#c9622f"/><g fill="#fbf4e6"><path d="M92 214v-86q0-20 18-20t20 14l-8 12-8 2v36h30q22 0 22 24v52h-12v-34H106v34H92z"/></g><path d="m98 108-4-18 12 12M112 106l4-18 6 18" fill="#fbf4e6"/><circle cx="116" cy="122" r="3" fill="#33251b"/><path d="M30 238v-62M30 206h-14v-14M30 214h16v-20" stroke="#3f7f4f" stroke-width="9" stroke-linecap="round" fill="none"/><path d="M0 258q100-18 200 0v42H0z" fill="#8d3f22"/>'
};
// The colours of the states, and the sign for each state. The table, the sidebar and the small windows all take them from here.
// A colour is [on light, on dark], as in QBColors.swift. On light they are darker than the system's own, which can't be read there as small text.
const CO = { green: ['#1f8a3b', '#30d158'], blue: ['#0a6fdc', '#409cff'], orange: ['#b86200', '#ff9f0a'], red: ['#d0312b', '#ff6961'], purple: ['#8944ab', '#bf7af2'], grey: ['#73737b', '#96969e'] };
const CO_USE = { green: ['A download that is running, and its speed', ['down']], blue: ['An upload that is running, and its speed. Also what is finished', ['up', 'done']], orange: ['A download that is stuck', ['stall']], red: ['An error: it needs you', ['error']], purple: ['Jobs that are over soon', ['meta', 'check', 'move']], grey: ['What rests: stalled uploads, waiting, stopped', ['idle', 'queue', 'stop', 'wait']] };
// How well text can be read, as WCAG counts it: small text needs 4.5.
const coRead = (a, b) => { const l = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16) / 255).map(c => c <= .04045 ? c / 12.92 : ((c + .055) / 1.055) ** 2.4).reduce((s, c, i) => s + c * [.2126, .7152, .0722][i], 0); const [x, y] = [l(a), l(b)].sort((p, q) => q - p); return (x + .05) / (y + .05); };
document.head.insertAdjacentHTML('beforeend', '<style id="coS">' + Object.entries(CO_USE).flatMap(([k, [, states]]) => states.map(s => `:is(.tbx,#alr) .k-${s}{color:${CO[k][0]}}:is(.tbx,#alr).dark .k-${s}{color:${CO[k][1]}}`)).join('') + `</style>`);

// The shapes, 16 by 16, drawn with a line. The circles are the other choice in Settings; they don't move.
const IC_P = { // 16 by 16, drawn with a line
  down: 'M8 2.6v10.2M3.8 8.8 8 13l4.2-4.2', up: 'M8 13.4V3.2M3.8 7.2 8 3l4.2 4.2', stall: 'M8 2.6v.1M8 5.7v.1M8 8.8v3.8M3.8 8.8 8 13l4.2-4.2', idle: 'M8 13.4v-.1M8 10.3v-.1M8 7.2V3.4M3.8 7.2 8 3l4.2 4.2',
  queue: 'M8 2.2a5.8 5.8 0 1 0 0 11.6 5.8 5.8 0 0 0 0-11.6zM8 5v3.2l2.2 1.3', done: 'm3 8.7 3.3 3.3L13 4.6', check: 'M13.3 7A5.5 5.5 0 0 0 3.6 4.6M2.7 9a5.5 5.5 0 0 0 9.7 2.4M3.3 2v2.9h2.9M12.7 14v-2.9H9.8', move: 'M2.4 8h8M7.2 4.6 10.6 8l-3.4 3.4',
  meta: 'M3.3 2.7v5.5a4.7 4.7 0 0 0 9.4 0V2.7H9.8v5.5a1.8 1.8 0 0 1-3.6 0V2.7zM3.3 5.7h2.9M9.8 5.7h2.9', error: 'M8 3v6M8 12.6v.1', stop: ''
};
IC_P.wait = IC_P.queue;
const icMark = (s, w = 1.7) => s == 'stop' ? '<rect x="3.6" y="3.6" width="8.8" height="8.8" rx="1.6" fill="currentColor"/>' : `<g fill="none" stroke="currentColor" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round">${s == 'move' ? '<path d="M13.5 3.2v9.6"/>' : ''}<path class="go" d="${IC_P[s]}"/></g>`;
const icIn = (s, k, c, w = 2.1) => `<g transform="translate(${8 - 8 * k} ${8 - 8 * k}) scale(${k})" color="${c}">${icMark(s, w)}</g>`;
const icCircle = s => s == 'stop' || s == 'check' ? icMark(s) : s == 'move' ? '<circle cx="8" cy="8" r="5.4" fill="none" stroke="currentColor" stroke-width="1.5"/><path d="M8 1v4M8 11v4M1 8h4M11 8h4" stroke="currentColor" stroke-width="1.5"/>' : `<circle cx="8" cy="8" r="7.5" fill="currentColor"/>` + (s == 'meta' ? '<path d="M4.6 8h.1M8 8h.1M11.4 8h.1" stroke="#fff" stroke-width="2" stroke-linecap="round"/>' : icIn({ stall: 'down', queue: 'down', idle: 'up', wait: 'up' }[s] || s, .66, '#fff', 2.5));
// Two tones: arrows have a light tray under them, and what waits is on a light disc. Stopped, completed and the error are full.
const DU = { light: .45 };
const DU_TRI = 'M8 1.8 15 14H1z', DU_ARC1 = 'M13.3 7A5.5 5.5 0 0 0 3.6 4.6M3.3 2v2.9h2.9', DU_ARC2 = 'M2.7 9a5.5 5.5 0 0 0 9.7 2.4M12.7 14v-2.9H9.8';
const duL = (d, w = 2) => `<path d="${d}" opacity="${DU.light}" stroke-width="${w}"/>`, duF = (d, w = 2) => `<path d="${d}" stroke-width="${w}"/>`;
const duArea = d => `<path d="${d}" fill="currentColor" stroke="none" opacity="${(DU.light * .7).toFixed(2)}"/>`, duFull = d => `<path d="${d}" fill="currentColor" stroke="none"/>`;
const duDisc = r => `M${8 - r} 8a${r} ${r} 0 1 0 ${2 * r} 0a${r} ${r} 0 1 0-${2 * r} 0`;
const DU_ERR = duF(DU_TRI, 1.4) + duFull(DU_TRI) + '<path d="M8 6v3.8M8 12v.1" stroke-width="1.7" style="stroke:var(--bg,#1e1e20)"/>';
const DU_MOVE = () => duL('M13.5 3.2v9.6') + `<g class="go">${duF('M2.4 8h8M7.2 4.6 10.6 8l-3.4 3.4')}</g>`, DU_CHECK = () => `<g class="go">${duF(DU_ARC1)}${duL(DU_ARC2)}</g>`;
const DU_SIGN = {
  down: () => duL('M2.8 14.2h10.4') + duF('M8 1.8v8.4M4.3 6.9 8 10.6l3.7-3.7'), up: () => duL('M2.8 14.2h10.4') + duF('M8 10.6V2.4M4.3 5.7 8 2l3.7 3.7'),
  stall: () => duL('M2.8 14.2h10.4') + duF('M8 1.4v.01M8 4.4v.01M4.3 6.9 8 10.6l3.7-3.7'), idle: () => duL('M2.8 14.2h10.4') + duF('M8 11v.01M8 8v.01M4.3 5.7 8 2l3.7 3.7'),
  queue: () => duArea(duDisc(7)) + duF('M8 4.4v3.8l2.5 1.5', 1.8)
};
// The magnet, drawn upright and turned, so the waves always come to the poles.
const mgDraw = () => `<g class="mg" transform="rotate(45 8 8)" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"><g transform="translate(1.6 4) scale(.8)" stroke-width="3.5" stroke-linecap="butt"><path d="M4.5 5.4V9.5a3.5 3.5 0 0 0 7 0V5.4"/><path opacity=".45" d="M4.5 1.9v3.3M11.5 1.9v3.3"/></g><g stroke-width="1.4"><path class="w1" d="M6 3.6q2-1.7 4 0"/><path class="w2" d="M4.2 1.4q3.8-3 7.6 0"/></g></g>`;
const icSign = s => s == 'meta' ? mgDraw() : s == 'stop' || s == 'done' ? icMark(s, 2) : `<g fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round">${s == 'error' ? DU_ERR : s == 'move' ? DU_MOVE() : s == 'check' ? DU_CHECK() : DU_SIGN[s == 'wait' ? 'queue' : s]()}</g>`;
const icDraw = (s, px = 14, circle = false) => `<svg width="${px}" height="${px}" viewBox="0 0 16 16" role="img" aria-label="${TB_ST[s]}" class="k-${s} ${circle ? '' : 'g-' + s}">${circle ? icCircle(s) : icSign(s)}</svg>`;

// MARK: The drawings
const SG = { move: true, px: 16 };
const CO_MORE = [['Main blue', '#1e72d6', '#2f80e6', 'Buttons, the progress bar, a chosen thing. With “Increase contrast” in macOS: #0B4FA3 and #6CB2FF'], ['Selected row', '#2a5db8', '#2a5db8', 'One row or many, in every table. The text on it is white'], ['Bar with an error', '#d0312b', '#d0312b', 'White text can be read on it'], ['Bar that rests', '#73737b', '#73737b', 'Stopped and queued'], ['Lock and turtle', '#f0a030', '#f0a030', 'A private torrent, and the alternative speed limits']];
const CO_CATS = [['Red', '#ff3b30', '#ff453a'], ['Orange', '#ff9500', '#ff9f0a'], ['Yellow', '#ffcc00', '#ffd60a'], ['Green', '#34c759', '#30d158'], ['Blue', '#007aff', '#0a84ff'], ['Purple', '#af52de', '#bf5af2'], ['Pink', '#ff2d55', '#ff375f'], ['Teal', '#30b0c7', '#40c8e0']];
const coHalf = (dark, rows) => `<div class="tbx half ${dark ? 'dark' : ''}">${rows}</div>`, coBoth = f => `<div class="co2">${coHalf(false, f(0))}${coHalf(true, f(1))}</div>`;
const drawColours = () => `<style>.co2{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(420px,100%),1fr));gap:14px}.co2+h4{margin-top:26px}.half{margin:0!important;background:var(--w);color:var(--fg);border-radius:12px;padding:8px 16px;font-size:13px}.half .c1{display:grid;grid-template-columns:22px 74px minmax(0,1fr) auto;gap:12px;align-items:center;min-height:44px}.half .c1+.c1{border-top:1px solid var(--ln)}.half .c1.w{grid-template-columns:22px minmax(0,1fr) auto}.half .c1 i{width:22px;height:22px;border-radius:7px;box-shadow:inset 0 0 0 1px #8883}.half .c1 span{display:flex;gap:7px}.half small{color:var(--sub);font-size:12px;display:block}.half code{color:var(--sub);margin:0}.half .cc{display:flex;flex-wrap:wrap;gap:8px 18px;padding:9px 0}.half .cc span{display:flex;gap:7px;align-items:center}.half .cc i{width:14px;height:14px;border-radius:50%}</style>
  <h4>The states of a torrent</h4><p class="text" style="margin-bottom:12px">They are for signs and speeds. The number says how well small text can be read: 4.5 is the rule. Green and orange are just under it on white.</p>${coBoth(n => Object.entries(CO_USE).map(([k, [use, st]]) => `<div class="c1"><i style="background:${CO[k][n]}"></i><span>${st.slice(0, 3).map(s => icDraw(s, 17)).join('')}</span><div>${use}</div><code>${CO[k][n].toUpperCase()}<br>${coRead(CO[k][n], n ? '#1e1e20' : '#ffffff').toFixed(1)}</code></div>`).join(''))}
  <h4>The rest</h4><div style="height:10px"></div>${coBoth(n => CO_MORE.map(([t, a, b, d]) => `<div class="c1 w"><i style="background:${n ? b : a}"></i><div>${t}<small>${d}</small></div><code>${(n ? b : a).toUpperCase()}</code></div>`).join(''))}
  <h4>Categories</h4><p class="text" style="margin-bottom:12px">Colours of macOS. A new category takes the one that its name gives, so it is the same on every Mac.</p>${coBoth(n => `<div class="cc">${CO_CATS.map(c => `<span><i style="background:${c[n + 1]}"></i>${c[0]}</span>`).join('')}</div>`)}`;
const sgSet = js => { js(); sgDraw(); };
function sgDraw() {
  const r = document.getElementById('sgx'); if (!r) return; const all = Object.keys(TB_ST);
  r.innerHTML = `<div class="b0"><label><input type="checkbox" ${SG.move ? 'checked' : ''} onchange="sgSet(()=>SG.move=this.checked)">They move</label><label>Size <input type="range" min="12" max="64" value="${SG.px}" oninput="SG.px=+this.value;document.querySelectorAll('#sgx .big svg').forEach(s=>{s.setAttribute('width',SG.px);s.setAttribute('height',SG.px)})"></label></div>
  ${[false, true].map(dark => `<div class="tbx half ${dark ? 'dark' : ''} ${SG.move ? 'move' : ''}"><div class="gd big">${['Signs', 'Circles'].map(k => `<b>${k}</b>${all.map(s => `<i>${icDraw(s, SG.px, k == 'Circles')}</i>`).join('')}`).join('')}<b></b>${all.map(s => `<small>${TB_ST[s].replace('Downloading metadata', 'Metadata')}</small>`).join('')}</div></div>`).join('')}`;
}
const drawSigns = () => { setTimeout(sgDraw); return `<style>#sgx{margin-top:-18px}#sgx .half{margin-top:12px!important;overflow:auto;background:var(--w);color:var(--fg);border-radius:12px;padding:16px;font-size:13px}#sgx .gd{display:grid;grid-template-columns:60px repeat(12,minmax(64px,1fr));gap:18px 4px;align-items:center;justify-items:center}#sgx .gd b{justify-self:start;font-weight:500}#sgx .gd small{color:var(--sub);font-size:11.5px;text-align:center;align-self:start}</style><div id="sgx" class="tbx"></div>`; };
// The sizes of the app, as text.
const drawSizes = () => `<style>.sz{border-collapse:collapse;width:100%;max-width:900px}.sz td{padding:8px 14px 8px 0;border-top:1px solid var(--line);vertical-align:top}.sz tr:first-child td{border:0}.sz td:first-child{width:210px;color:var(--dim)}</style><table class="sz">${[['Main window', '1180 × 820 at first, 900 × 600 at least'], ['Sidebar', '230 wide, from 200 to 320'], ['Row in the torrent list', '22 high. Other tables: 20'], ['Between the columns', '8'], ['Progress bar', '14 high, corners of 4. The bar with the state in it: 16'], ['Sign of a torrent', '16 × 16'], ['Text', 'The system font. 12 in the list, 13 elsewhere, numbers all equally wide'], ['Small dialogs', '380 wide. Add Torrent 470, Already in your list 320, Import 520'], ['First launch', '780 × 480'], ['Posters', '2 to 3, corners of 6']].map(([a, b]) => `<tr><td>${a}</td><td>${b}</td></tr>`).join('')}</table>`;
// Where the technical part of a torrent's name begins. It gives the part that keeps its colour;
// the whole name when it isn't sure. Nothing is sent anywhere, and the name itself never changes.

// Before the first technical word, and before the tags at the end.
// First step, from the front: films, series, anime, music. One of these words is enough:
const CUT_SURE = /^(?:(?:240|360|480|540|576|720|1080|1440|2160|4320)p(?:\d\d)?|(?:480|576|1080)i(?:\d\d)?|(\d{3,4})x(?!\1)\d{3,4}|b[dr]-?rip|bd-?remux|web-?(?:dl-?rip|dl|rip)|(?:hd|sd|pd|u?hd)tv(?:rip)?|hd-?rip|hdcam|hdts|hdtc|hd-?dvd|predvd|telesync|hdlight|dvd-?(?:rip|scr|r|[59])|x26[45]|h26[45]|xvid|\d{2,3}kbps|hdr10\+?)$/i;
// These need another sign, because a program or a book can have one in its title ("MP3 Converter"): a second technical word, a year or an
// episode before it, a bracket in front of it, or the end of the name.
const CUT_ALSO = /^(?:blu-?ray|hevc|avc|divx|av1|flac|alac|mp3|m4b|aac\d*|e?ac3|ddp?\d*|dts(?:-?(?:hd|x))?|l?pcm|truehd|atmos|(?:8|10)-?bit|sdr)$/i;
// These only count between a year, an episode or a bracket and a technical word: "Charlotte's Web 1080p", but "1973 WEB 1080p".
const CUT_MAYBE = /^(?:web|uhd|4k|8k|hdr|dv|dovi|remux|proper|repack|rerip|internal|multi|hybrid|nf|amzn|dsnp|hmax|atvp|hc|ts|cam|ppv|dl|ita|eng|kor|kr|german|french|spanish|italian|russian|swedish|korean|japanese|dubbed|subbed)$/i;
const CUT_CAPS = /^(?:BD|HQ|VOSTFR|ENGLISH|NORDIC|DUTCH|POLISH|CZECH|TURKISH|HINDI|PORTUGUESE|DANISH)$/;
// With one of these in the grey part the whole name stays: an episode, an edition, a version, a volume, a date, or plain words.
const CUT_KEEP = new RegExp([
  String.raw`(?<![\p{L}\p{N}])(?:s\d{1,2}(?:e\d+)?|e\d{1,3}|\d{1,2}x\d{2}|v\d+(?:\.\d+)*|\d+\.\d+\.\d+)(?![\p{L}\p{N}])`,
  String.raw`(?<![\p{L}\p{N}])(?:seasons?|series|episodes?|eps?|books?|disc|disk|cd|parts?|vol|volumes?|issues?|no|chapters?|ch|sections?|modules?|lessons?|lectures?|weeks?|days?|units?|levels?|acts?|tapes?|sides?|round|race|patch|update|build|cap|cap[ií]tulo|epis[oó]dio|épisodes?|temporada|saison|staffel|folge|stagione|sezon|tom[eo]|сезон|сери[яи]|часть|том|книга)[\s._:#(-]*(?:\d|(?:one|two|three|ii+)(?!\p{L}))`,
  String.raw`\d(?:ª|\s?(?:сезон|сери|из\s?\d|of\s?\d))|[第全제][\d一二三四五六七八九十]|режисс|完全版|劇場版|剧场版|导演剪辑`,
  String.raw`[\s._]cut(?!\p{L})|extended|theatrical|unrated|uncut|uncensored|remaster|restored|imax|edition|criterion|open[\s._]matte|colou?rized|redux|anniversary|commentary|fan[\s._]edit|goty|dlc|deluxe|gold|ultimate|premium|omnibus|annual|tpb|compendium|highlights|discography|bonus|collection|complete[\s._]series|(?:duo|tri|quadri|antho)logy`,
  String.raw`(?<!\p{L})(?:live|mono|acoustic|ost|soundtrack|ovas?|movies?|portable|x64|x86|arm64|switch|ps[1-5]|converter|ripper|player|codec|encoder)(?!\p{L})|\d\s?albums|\d\s?cd\s*(?:[\])]|$)`,
  String.raw`[\])}][\s_]*[-#+]?[\s_]*\d|\s-\s\d{1,3}(?![\p{L}\d.])|[[(]\d{1,3}[\])]|(?<![\d.])(?!(?:16|24|32)-(?:44|48|88|96|176|192))\d{1,3}\s?[-~+/]\s?\d{1,3}(?![\d.\p{L}])`,
  String.raw`\s[-–]\s+\p{L}+\s\p{L}|[\])}]\s*by\s|[\s._](?:and|the|from|for|with|to|in|vs)[\s._]`].join('|'), 'iu');
const CUT_YEAR = /(?<!\d)(?:19|20)\d\d(?![\dx])/, CUT_SIGN = /(?:(?<!\d)(?:19|20)\d\d|(?<![\p{L}\p{N}])s\d{1,2}(?:e\d+)*(?:-?e?\d+)?|\d{1,2}x\d{2}|(?:season|episode|saison|épisode|temporada)[ ._]\d{1,3})[)\]]?$/iu;
const CUT_YEARS = /(?<!\d)(?:19|20)\d\d(?![\dx])/g, CUT_SOUND = /^(?:flac|alac|mp3|m4b|aac\d*|\d{2,3}kbps|blu-?ray|divx)$/i;
const CUT_TONGUE = /^(?:eng|ita|kor|german|french|spanish|italian|russian|swedish|korean|japanese|english)$/i, CUT_JOIN = /(?<![\p{L}\p{N}])(?:to|the|of|a|an|and|or|vs|for|with|rip)[\s._]+$/iu;
const CUT_SUM = /[[(](?=[0-9A-F]*[A-F])[0-9A-F]{8}[\])]/gi;
const cutFront = n => {
  // A word and where it begins. "WEB-DL" and "h.264" are one word.
  const l = [...n.matchAll(/(?:h\.26[45]|web-?(?:dl-?rip|dl|rip)|hd-?dvd|blu-?ray|b[dr]-?rip|bd-?remux|hd-?rip|dvd-?(?:rip|scr|r)|dts-?(?:hd|x))(?![\p{L}\p{N}])|[\p{L}\p{N}'’+]+/giu)].map(m => ({ w: m[0].replace('.', ''), at: m.index, end: m.index + m[0].length }));
  const tech = k => l[k] && (CUT_SURE.test(l[k].w) || CUT_ALSO.test(l[k].w)), trim = t => { let e = t.length; while (e && ' ._-–,+([{|/\t'.includes(t[e - 1])) e--; return t.slice(0, e); };
  // A year, an episode or the start of a bracket right before a word.
  const isPlace = k => /[([{]\s*$/.test(n.slice(Math.max(0, l[k].at - 3), l[k].at)) || CUT_SIGN.test(trim(n.slice(0, l[k].at)));
  // "WAV to FLAC", "Guide to x265".
  const joins = k => CUT_JOIN.test(n.slice(Math.max(0, l[k].at - 8), l[k].at));
  let i = l.findIndex(({ w }, k) => k > 0 && !joins(k) && (CUT_SURE.test(w) || CUT_ALSO.test(w) && (tech(k + 1) || l[k + 1] && (CUT_MAYBE.test(l[k + 1].w) || /^(?:\d+|ma|hd|x|bd)$/i.test(l[k + 1].w)) && tech(k + 2) || isPlace(k) || k == l.length - 1 && CUT_SOUND.test(w))));
  if (i < 1) return n;
  let back = i; while (back > 1 && !(CUT_SOUND.test(l[i].w) && CUT_TONGUE.test(l[back - 1].w)) && (CUT_MAYBE.test(l[back - 1].w) || CUT_CAPS.test(l[back - 1].w))) { back--; if (isPlace(back)) { i = back; } }
  const head = trim(n.slice(0, l[i].at)), rest = n.slice(l[i].at).replace(CUT_SUM, '').replace(/[-\s]*\d+(?:\.\d+)?\s?[GM]i?B\b/gi, '');
  if (CUT_KEEP.test(rest) || (rest.match(CUT_YEARS) || []).some(y => !head.includes(y))) return n;
  // "Dashcam 1080p Rear", "Lectures [720p] Magnetism": plain words after it, and nothing that says it is a film or an episode.
  if (/\s/.test(n) && !/^[[【]/.test(n) && !CUT_YEAR.test(head) && !CUT_SIGN.test(head) && !l.some((_, k) => k > i && tech(k))
    && l.some(({ w }, k) => k > i && /^\p{L}{3,}$/u.test(w) && !CUT_FILE.test('.' + w) && ![CUT_MAYBE, CUT_CAPS, CUT_TAG, CUT_WITH].some(x => x.test(w)))) return n;
  // Only a group in brackets is no title, and neither is "HD".
  return /[\p{L}\p{N}]/u.test(head.replace(/^(?:\s*[[(【][^\])】]*(?:[\])】]|$))+/u, '').replace(/^\s*(?:full hd|hd|4k|uhd)$/i, '')) ? head : n;
};

// Second step, from the end: games, programs, books, comics. There the technical part is a tag at the end.
const CUT_FILE = /\.(?:mkv|mp4|avi|m4v|ts|mp3|flac|m4b|epub|pdf|mobi|azw3?|cb[rz7t]|djvu|zip|rar|7z|iso|dmg|pkg|exe|apk)$/i;
// A bracket is a tag when it has one of these and nothing but such words...
const CUT_TAG = /^(?:epub|pdf|mobi|azw[348]?|cb[rz]|djvu|retail|digital|scans?|c2c|noads|gog|ape|wv|m4a|aac|ogg|opus|wav|dsd|lossless|v0|320|256|192|bd|bdmv|dvd|web|vinyl|\d\dbit|\d+(?:\.\d+)?k(?:hz|bps))$/i;
const CUT_WITH = /^(?:true|audio|dual|multi|sub|subs|subtitles?|esubs?|eng|english|rip|plus|itunes|cr|hi|res|log|cue|\d\d|\d+k|hq|bit|khz|kbps)$/i;
// ...or when it says who packed it. "(Digital-Empire)" is one too.
const CUT_PACK = /^digital(?:$|\s*[-,+])|\b(?:re-?pack|repacklab|fitgirl|dodi|elamigos)\b/i;
const CUT_LAST = /[\s._-]+(?:e-?book|epub|mobi|azw3|true[ ._]?pdf|c2c|retail|read[ ._]?nfo|proper|repack|internal|cracked|regged|multilingual|multi\d+|bookware|incl[ ._](?:keygen|keymaker|patch|crack|serial)|lossless)$/i;
const CUT_ALONE = /[\s._-]+(?:epub|mobi|azw3|true[ ._]?pdf|c2c|re-?pack by \S+|(?:128|160|192|224|256|320) ?kbps)$|(?<=[)\]])\s*(?:192|256|320)$/i;
// The end of "-CODEX" that isn't a group: a system, a processor, a disc.
const CUT_NOT = /^(?:x64|x86|arm64|amd64|mac|macos|win\w*|linux|android|nsw|switch|ps[1-5]|psp|wii|xbox\w*|dvd\d?|cd\d*|iso|usb|beta|alpha|rc\d*|lts|usa|eur|jpn|uk|eu|dlc|ost|hd|tv|ii+|iv|vi+|aarch64|arm|armhf|riscv\d*|cuda\d*|rocm|cpu|gpu|ltsc|oem|sdk|full|final|draft|raw|pdf|vr|demo|nsp|apk|goty|osx|macosx|ios|vst\d?|appimage|applesilicon|nas|roms?|com|ep|lp|live|ix|x[iv]+|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)\d*|gnome|kde|xfce|mate|gguf)$/i;
const CUT_GROUP = /^(?:codex|rune|flt|skidrow|reloaded|plaza|cpy|empress|hoodlum|tenoke|darksiders|simplex|razor1911|prophet|tinyiso|doge|kaos|p2p|goldberg|chronos|unleashed|venom|vitality|postmortem|bigbluebox|suxxors|dinobytes|lightforce|elamigos)$/i;
const isTag = t => { t = t.trim(); if (/^opus\s+\d{1,3}$/i.test(t)) return false; const w = t.split(/[\s,+/._-]+/).filter(Boolean), sure = x => CUT_TAG.test(x) || CUT_SURE.test(x) || CUT_ALSO.test(x);
  return CUT_PACK.test(t) || /^(?=[0-9A-F]*[A-F])[0-9A-F]{8}$/i.test(t) || w.some(sure) && w.every(x => sure(x) || CUT_WITH.test(x) || CUT_MAYBE.test(x)); };
const cutEnd = (n, f) => {
  let t = n.replace(CUT_FILE, ''), cut = false; const set = x => { if (/[\p{L}\p{N}]/u.test(x.replace(/^(?:\s*[[(【][^\])】]*(?:[\])】]|$))+/u, ''))) { t = x; cut = true; return true; } return false; };
  // "Game.Name.v1.2-CODEX": words with dots, one short word in capitals after the last hyphen.
  const g = t.match(/^(.*)-([A-Za-z0-9]{3,14})$/s), dots = (t.match(/[._]/g) || []).length, lines = (t.match(/-/g) || []).length;
  if (g && !/\.(?:epub|pdf|mobi|azw3?|djvu)$/i.test(n) && !/\s/.test(t) && !CUT_NOT.test(g[2]) && (g[2].match(/[A-Z]/g) || []).length >= 2 && (/[a-z]/.test(g[1]) || /[a-z]/.test(g[2]))
    && (lines == 1 && (dots > 2 || dots && CUT_GROUP.test(g[2])) || dots >= 3 * lines || /-(?:19|20)\d\d$/.test(g[1]))) set(g[1]);
  for (let more = true; more;) {
    more = false;
    // The brackets at the end, and the first of them that is a tag. A year or a volume after it stays.
    const b = t.match(/(?:[\s_.]*[[({][^[\](){}]*[\])}])+$/);
    if (b) {
      const p = [...b[0].matchAll(/[\s_.]*[[({]([^[\](){}]*)[\])}]/g)]; let k = p.length;
      for (let j = p.length - 1; j >= 0 && !CUT_YEAR.test(p[j][1].replace(/^[0-9A-F]{8}$/i, '')) && !CUT_KEEP.test(p[j][1]) && !/^\s*#?\d+\s*$/.test(p[j][1]); j--) {
        if (!isTag(p[j][1])) continue;
        // "(Digital) (Zone-Empire)" is a comic and who made it. After another tag an unknown bracket can matter: "(PDF) (Violin)".
        if (j + 1 < k && !/^(?:digital|c2c)/i.test(p[j][1].trim())) break;
        k = j;
      }
      if (k < p.length) more = set(t.slice(0, b.index + p[k].index));
    }
    // A bracket that the first step left open: "(2019) [Vinyl 24-96".
    const o = !more && t.match(/\s*[[(]([^[\](){}]*)$/);
    if (o && (isTag(o[1]) || f && o[1].split(/[\s,/-]+/).every(x => CUT_WITH.test(x) || /^(?:eac|sacd)$/i.test(x)))) more = set(t.slice(0, o.index));
    const e = !more && (t.match(CUT_ALONE) || cut && !/\s/.test(n) && t.match(CUT_LAST));
    if (e && !CUT_JOIN.test(t.slice(0, e.index) + ' ')) more = set(t.slice(0, e.index));
  }
  return cut ? t.replace(/\s/.test(n) ? /[\s_,-]+$/ : /[\s._,-]+$/, '') : n;
};
const cutWords = n => n.length > 300 ? n : (f => f == n ? cutEnd(n) : cutEnd(f, true))(cutFront(n));

if (typeof module == 'object') module.exports = { B: cutWords };

// How wide a text is, in the table's own font.
const clPen = Object.assign(document.createElement('span'), { ariaHidden: true }), clSeen = {}; clPen.style.cssText = 'position:absolute;top:-99px;white-space:pre;visibility:hidden;font:12px -apple-system,system-ui,sans-serif;font-variant-numeric:tabular-nums';
const clLong = t => { if (!clPen.parentNode) document.body.append(clPen); if (!clSeen[t]) { clPen.textContent = t; clSeen[t] = clPen.getBoundingClientRect().width; } return clSeen[t]; };
const clCut = (n, w) => { if (clLong(n) <= w) return n; let k = n.length; while (k > 2 && clLong(n.slice(0, Math.ceil(k / 2)) + '…' + n.slice(n.length - Math.floor(k / 2))) > w) k--; return n.slice(0, Math.ceil(k / 2)) + '…' + n.slice(n.length - Math.floor(k / 2)); };
// The grey part gives way first. When only the title is left and it still doesn't fit, it is cut in the middle.
const clFitted = (n, w) => clLong(cutWords(n)) > w ? `<span class="nm" title="${tEsc(n)}">${tEsc(clCut(cutWords(n), w))}</span>` : clParts(n);
const clParts = n => { const h = cutWords(n); return `<span class="nm" title="${tEsc(n)}">${tEsc(h)}${h == n ? '' : `<i class="d">${tEsc(n.slice(h.length))}</i>`}</span>`; };

// MARK: The drawing
const CL_HARD = ['Shogun.2024.S01E05.Broken.to.the.Fist.1080p.WEB.H264-CASCADE', 'Nosferatu.1922.Directors.Cut.1080p.BluRay.x264-OLDREEL', '[Hoshizora] Kaze no Tegami - 05 [1080p][ABCD1234].mkv', 'Charlottes.Web.1973.WEB.1080p.x264-BARN', 'Blade.Runner.2049.2017.2160p.UHD.BluRay.x265', 'Nora Bell - Quiet Rooms (2019) [FLAC 24bit]', 'Harbor.Lights.1080p.S01E05.WEB-DL.x264', 'ubuntu-24.04.1-desktop-amd64.iso', 'Family photos summer 2023'];
// The same rule on every kind of torrent. right: how many names of the last test it cut in the right place.
const CL_KIND = [
  ['Films and series', '20 of 23', ['Sintel.2010.1080p.BluRay.x264-LANTERN', 'The Paper Orchard (2019) [1080p] [BluRay] [5.1]', 'Harbor.Lights.S01E03.PROPER.1080p.WEB.H264-MARLOW', 'La.Maison.des.Vents.2019.FRENCH.1080p.BluRay.x264']],
  ['Anime and Asian films', '17 of 22', ['[MoonSubs] Clockwork Shrine - 07 (1080p) [A3F91C0D].mkv', '[Hoshizora] Lantern Riders - 01-24 [BD 1080p x265 FLAC]', '[Kumo] Umi to Rocket [1080p] - 05']],
  ['Games and programs', '14 of 21', ['Iron Meadow (v1.0.8 + 5 DLCs) [FitGirl Repack]', 'Dead.Dungeon.v1.0.11-SiMPLEX', 'Lantern Road v1.6.2 [GOG]', 'Iron Meadow [GOG] [Update 5]', 'Adobe.XD.CC.2019.v21.0.12.X64.Multilingual-WEBiSO', 'Pixel Forge 4.2.1 macOS', 'debian-13.8.0-amd64-DVD-1.iso']],
  ['Music', '13 of 22', ['Nora Bell - Quiet Rooms (2019) [FLAC 24bit]', 'Mara Velden - Northern Rooms (Deluxe Edition) (2017) 320', 'The_Tin_Orchard-Paper_Suns-WEB-2021-VERDE']],
  ['Books, comics and courses', '14 of 22', ['Jane Austen - Persuasion (1817) (retail) (epub)', 'Captain Ferrous 012 (2023) (Digital) (Zephyr-Scans).cbz', 'Practical Data Structures, 3rd Edition (2022) [PDF]', 'Guitar Lessons 1080p Level 3', 'Pimsleur German MP3']],
  ['Your own files', '', ['Family photos summer 2023', 'Annual_Report-FINAL.pdf', 'Dashcam 1080p Rear']]];
const clKinds = () => `<div class="ru">${CL_KIND.map(([t, n, l]) => `<div class="kd"><b>${t}</b><span>${n ? n + ' cut in the right place' : 'Never cut'}</span><span class="rl">${l.map(clParts).join('')}</span></div>`).join('')}</div>`;
const CL_LONGEST = ['The.Extraordinary.Voyages.of.Captain.Hartley.S02E05.1080p.WEB.H264', 'The.Extraordinary.Voyages.of.Captain.Hartley.S02E06.1080p.WEB.H264', 'Tears.of.Steel.2012.2160p.WEB-DL.DDP5.1.HDR10.x265'];
const NA = { dark: LOOK.dark, w: 210, own: '' }, NA_STATES = [0, 2, 3, 5, 4, 14, 10, 6, 12, 16].map(i => TB_ALL[i]).concat({ ...TB_ALL[1], f: 1 }, { ...TB_ALL[6], f: 1 });
const naOwn = v => { NA.own = v; document.querySelector('#nax .ow').innerHTML = v ? clParts(v) : '<i class="d">Your own name comes here</i>'; }, naW = v => { NA.w = +v; document.querySelector('#nax .na').innerHTML = naLong(); };
const naLong = () => `<span class="rl" style="width:${NA.w + 24}px">${CL_LONGEST.map(n => clFitted(n, NA.w)).join('')}</span>`;
function naDraw() {
  const r = document.getElementById('nax'); if (!r) return; r.className = 'tbx ' + (NA.dark ? 'dark' : '');
  r.innerHTML = `<h4>The bar in every state</h4><p>In the Minimal look, State is one bar for the status and the percentage. A complete torrent has a pale bar, so the strong blue is only where something still has to come in.</p><div class="bl">${NA_STATES.map(clBar).join('')}</div>
  <h4>Where the name is cut</h4><p>The app looks for the place where the title ends and the technical part begins. That part is grey, and it is the first to go when there is no room. When the app isn’t sure, it cuts nothing. The full name is always in the tip.</p>${clKinds()}<div class="ru"><div class="kd"><b>Not easy</b><span class="rl">${CL_HARD.map(clParts).join('')}<span class="nm ow"></span></span></div></div>
  <label class="own">Try a name <input value="${tEsc(NA.own)}" placeholder="Paste the name of a torrent" oninput="naOwn(this.value)"></label>
  <h4>When even the title is too long</h4><p>It is cut in the middle, so the episode at its end stays.</p><div class="b0"><label>Width of the column <input type="range" min="120" max="420" value="${NA.w}" oninput="naW(this.value)"></label></div><div class="na">${naLong()}</div>`;
  naOwn(NA.own);
}
const drawNames = () => { setTimeout(naDraw); return `<style>
#nax h4{margin-top:28px}#nax h4:first-child{margin-top:0}#nax>p{color:var(--dim);max-width:820px}#nax .bl{display:grid;grid-template-columns:repeat(auto-fill,116px);gap:8px 12px;background:var(--w);color:var(--fg);padding:12px;border-radius:9px;font:12px system-ui;font-variant-numeric:tabular-nums;margin-top:12px}
#nax .ru{display:grid;grid-template-columns:repeat(auto-fit,minmax(340px,1fr));gap:10px;margin-top:12px}#nax .kd{display:grid;grid-template-rows:auto auto 1fr;gap:4px;border-radius:14px;padding:14px;background:#17171b;color:var(--dim);font-size:13px;min-width:0}#nax .kd b{color:var(--ink)}#nax .kd:not(:has(b+span:not(.rl))){grid-template-rows:auto 1fr}
#nax .rl{display:grid;gap:5px;align-content:start;background:var(--w);color:var(--fg);border-radius:8px;padding:10px 12px;font:12px/1.35 -apple-system,system-ui,sans-serif;min-width:0;overflow:hidden}
#nax .own{display:flex;gap:10px;align-items:center;margin-top:12px;color:var(--dim)}#nax .own input{flex:1;max-width:560px;background:#17171b;border:1px solid var(--line);border-radius:8px;padding:6px 10px;color:var(--ink)}#nax .na{border-radius:14px;padding:14px;background:#17171b}
</style><div id="nax"></div>`; };
// The changes "file-icons-2" and "file-icons", as chosen on 23 December 2026. tools/file_icons.py makes the .icns files from fIcon.
// icons for our two file types in Finder, and the small icons in the app's file lists.
// The page has the exact shape of the macOS document icon (measured on macOS 27).
const FI = { dark: false, size: 190, n: 0 };
const F_PAGE = 'M215 73H590Q611 73 626 88L823 285Q838 300 838 321V920a30 30 0 0 1-30 30H215a30 30 0 0 1-30-30V103a30 30 0 0 1 30-30Z';
const F_FOLD = 'M612 78V270a30 30 0 0 0 30 30H834Q830 292 823 285L626 88Q619 81 612 78Z';
const F_CLOUD = '<circle cx="260.5" cy="540.7" r="158.5"/><circle cx="672.2" cy="604.3" r="127.6"/><circle cx="404.9" cy="397.7" r="145.8"/><circle cx="599.3" cy="418" r="123.5"/><circle cx="459.6" cy="642" r="126.5"/><circle cx="500" cy="520" r="110"/><circle cx="690" cy="500" r="46"/><path d="M725.4 403C745.7 396.8 776.5 400.1 818 431.2C886 482.2 953.6 452.5 979 431.2C980 478.8 963.2 579.4 887.8 601.3C857.5 610.1 827.1 609.4 799.7 603.9C730 591 670 421 725.4 403Z"/>';      // the cloud of the app icon, with its whole tail

// The real cloud of the app icon, with its light, cut out of its picture in renders/. On a white page the same light is blue.
const F_SKY = 'icon.webp', F_SHAPE = `<g transform="translate(${512 - 469 * 1.07} ${512 - 510 * 1.07}) scale(1.07)">${F_CLOUD}</g>`;
// TORRENT in Apple's rounded font, as a shape: a browser doesn't have that font.
const F_WORDS = { TORRENT: 'M-197.1 1.0Q-200.6 1.0 -202.5 -1.1Q-204.5 -3.1 -204.5 -6.7L-204.5 -58.3L-219.1 -58.3Q-222.1 -58.3 -223.9 -59.9Q-225.7 -61.5 -225.7 -64.4Q-225.7 -67.2 -223.9 -68.8Q-222.1 -70.5 -219.1 -70.5L-175.2 -70.5Q-172.2 -70.5 -170.3 -68.8Q-168.5 -67.2 -168.5 -64.4Q-168.5 -61.5 -170.4 -59.9Q-172.2 -58.3 -175.2 -58.3L-189.8 -58.3L-189.8 -6.7Q-189.8 -3.1 -191.7 -1.1Q-193.7 1.0 -197.1 1.0ZM-132.3 1.2Q-142.8 1.2 -150.4 -3.2Q-158.0 -7.7 -162.2 -15.8Q-166.3 -24.0 -166.3 -35.2Q-166.3 -46.4 -162.2 -54.6Q-158.0 -62.8 -150.4 -67.2Q-142.8 -71.7 -132.3 -71.7Q-121.9 -71.7 -114.3 -67.2Q-106.7 -62.8 -102.5 -54.6Q-98.4 -46.4 -98.4 -35.2Q-98.4 -24.0 -102.5 -15.8Q-106.7 -7.7 -114.3 -3.2Q-121.9 1.2 -132.3 1.2ZM-132.3 -11.1Q-126.5 -11.1 -122.3 -14.1Q-118.1 -17.0 -115.7 -22.4Q-113.4 -27.9 -113.4 -35.2Q-113.4 -42.6 -115.7 -48.0Q-118.1 -53.4 -122.3 -56.4Q-126.5 -59.4 -132.3 -59.4Q-138.1 -59.4 -142.3 -56.4Q-146.6 -53.4 -148.9 -48.0Q-151.3 -42.6 -151.3 -35.2Q-151.3 -27.9 -148.9 -22.4Q-146.6 -17.0 -142.4 -14.1Q-138.1 -11.1 -132.3 -11.1ZM-80.5 1.0Q-83.9 1.0 -85.9 -1.0Q-87.9 -3.0 -87.9 -6.6L-87.9 -62.8Q-87.9 -66.4 -85.9 -68.4Q-83.9 -70.5 -80.5 -70.5L-59.0 -70.5Q-50.9 -70.5 -45.2 -67.7Q-39.5 -65.0 -36.5 -60.0Q-33.5 -55.0 -33.5 -48.0Q-33.5 -41.4 -36.7 -36.1Q-39.8 -30.9 -45.6 -28.3L-35.5 -10.8Q-34.5 -9.2 -34.2 -8.1Q-33.9 -7.0 -33.9 -5.7Q-33.9 -2.8 -36.0 -0.9Q-38.1 1.0 -41.3 1.0Q-43.1 1.0 -44.3 0.5Q-45.6 0.0 -46.6 -1.2Q-47.6 -2.4 -48.9 -4.5L-60.6 -25.8Q-60.6 -25.8 -60.6 -25.8Q-60.6 -25.8 -60.6 -25.8L-73.1 -25.8L-73.1 -6.6Q-73.1 -3.0 -75.1 -1.0Q-77.0 1.0 -80.5 1.0ZM-73.1 -36.5L-60.4 -36.5Q-54.8 -36.5 -51.7 -39.5Q-48.6 -42.4 -48.6 -47.7Q-48.6 -52.8 -51.9 -55.9Q-55.1 -58.9 -60.6 -58.9L-73.1 -58.9ZM-15.5 1.0Q-18.9 1.0 -20.9 -1.0Q-22.8 -3.0 -22.8 -6.6L-22.8 -62.8Q-22.8 -66.4 -20.9 -68.4Q-18.9 -70.5 -15.5 -70.5L6.0 -70.5Q14.1 -70.5 19.8 -67.7Q25.5 -65.0 28.5 -60.0Q31.5 -55.0 31.5 -48.0Q31.5 -41.4 28.4 -36.1Q25.2 -30.9 19.4 -28.3L29.5 -10.8Q30.5 -9.2 30.8 -8.1Q31.1 -7.0 31.1 -5.7Q31.1 -2.8 29.0 -0.9Q26.9 1.0 23.7 1.0Q21.9 1.0 20.7 0.5Q19.4 0.0 18.4 -1.2Q17.4 -2.4 16.1 -4.5L4.5 -25.8Q4.5 -25.8 4.5 -25.8Q4.5 -25.8 4.5 -25.8L-8.1 -25.8L-8.1 -6.6Q-8.1 -3.0 -10.0 -1.0Q-12.0 1.0 -15.5 1.0ZM-8.1 -36.5L4.6 -36.5Q10.2 -36.5 13.3 -39.5Q16.4 -42.4 16.4 -47.7Q16.4 -52.8 13.2 -55.9Q9.9 -58.9 4.4 -58.9L-8.1 -58.9ZM49.5 -0.0Q46.1 -0.0 44.1 -2.0Q42.2 -4.1 42.2 -7.7L42.2 -62.8Q42.2 -66.4 44.1 -68.4Q46.1 -70.5 49.5 -70.5L83.0 -70.5Q86.1 -70.5 87.9 -68.8Q89.7 -67.2 89.7 -64.4Q89.7 -61.5 87.9 -59.9Q86.0 -58.3 83.0 -58.3L56.9 -58.3L56.9 -41.3L81.7 -41.3Q84.5 -41.3 86.2 -39.8Q87.9 -38.3 87.9 -35.6Q87.9 -33.0 86.2 -31.5Q84.6 -30.0 81.7 -30.0L56.9 -30.0L56.9 -12.2L83.0 -12.2Q86.0 -12.2 87.9 -10.6Q89.7 -9.0 89.7 -6.1Q89.7 -3.2 87.9 -1.6Q86.1 -0.0 83.0 -0.0ZM107.5 1.0Q104.2 1.0 102.3 -1.0Q100.5 -2.9 100.5 -6.4L100.5 -64.1Q100.5 -67.6 102.4 -69.5Q104.4 -71.4 107.9 -71.4Q110.2 -71.4 111.8 -70.4Q113.5 -69.5 115.2 -67.1L145.7 -24.5L146.1 -24.5L146.1 -64.0Q146.1 -67.6 148.0 -69.5Q149.8 -71.4 153.1 -71.4Q156.5 -71.4 158.3 -69.5Q160.2 -67.6 160.2 -64.0L160.2 -6.2Q160.2 -2.8 158.3 -0.9Q156.4 1.0 152.9 1.0Q150.5 1.0 148.9 -0.0Q147.3 -1.0 145.6 -3.3L115.0 -46.1L114.6 -46.1L114.6 -6.4Q114.6 -2.9 112.7 -1.0Q110.9 1.0 107.5 1.0ZM197.1 1.0Q193.7 1.0 191.7 -1.1Q189.8 -3.1 189.8 -6.7L189.8 -58.3L175.2 -58.3Q172.2 -58.3 170.4 -59.9Q168.5 -61.5 168.5 -64.4Q168.5 -67.2 170.3 -68.8Q172.2 -70.5 175.2 -70.5L219.1 -70.5Q222.1 -70.5 223.9 -68.8Q225.7 -67.2 225.7 -64.4Q225.7 -61.5 223.9 -59.9Q222.1 -58.3 219.1 -58.3L204.5 -58.3L204.5 -6.7Q204.5 -3.1 202.5 -1.1Q200.6 1.0 197.1 1.0Z' };
// "part" is the unfinished download. At 32 and smaller the cloud is flat and larger, and there is no word.
const fIcon = (part, px, small = px <= 32) => {
  const id = 'f' + FI.n++, [k, x, y] = small ? [.7, 520, 590] : [.665, 541, 540], bar = small ? [830, 84] : [842, 50], pill = (w, c) => `<rect x="280" y="${bar[0]}" width="${w}" height="${bar[1]}" rx="${bar[1] / 2}" fill="${c}"/>`;
  return `<svg width="${px}" height="${px}" viewBox="0 0 1024 1024" role="img" aria-label="${part ? 'Unfinished download' : 'Torrent file'}"><defs>
    <linearGradient id="${id}b" gradientUnits="userSpaceOnUse" x1="0" y1="73" x2="0" y2="950"><stop stop-color="#55b3ff"/><stop offset="1" stop-color="#0f4be6"/></linearGradient>
    <linearGradient id="${id}w" x1="1" y1="0" x2=".3" y2="1"><stop stop-color="#e9eaec"/><stop offset=".6" stop-color="#f8f9fa"/></linearGradient>
    <linearGradient id="${id}f" gradientUnits="userSpaceOnUse" x1="725" y1="187" x2="630" y2="282"><stop stop-color="#e4e5e7"/><stop offset=".7" stop-color="#fff"/></linearGradient>
    <clipPath id="${id}p"><path d="${F_PAGE}"/></clipPath><mask id="${id}m" maskUnits="userSpaceOnUse" x="0" y="0" width="1100" height="1024"><g fill="#fff">${F_SHAPE}</g></mask>
    <filter id="${id}t" color-interpolation-filters="sRGB" x="0" y="0" width="100%" height="100%"><feColorMatrix values="1 0 0 0 0 1 0 0 0 0 1 0 0 0 0 0 0 0 1 0"/><feComponentTransfer><feFuncR type="table" tableValues=".04 .04 .06 .14 .56"/><feFuncG type="table" tableValues=".26 .28 .36 .5 .8"/><feFuncB type="table" tableValues=".8 .84 .92 .97 1"/></feComponentTransfer></filter>
    <filter id="${id}s" x="-60%" y="-60%" width="220%" height="220%"><feDropShadow dx="-4" dy="12" stdDeviation="18" flood-opacity=".28"/></filter><filter id="${id}o" x="-10%" y="-10%" width="120%" height="122%"><feDropShadow dx="0" dy="9" stdDeviation="9" flood-opacity=".32"/></filter></defs>
    <g filter="url(#${id}o)"><path d="${F_PAGE}" fill="url(#${id}${part ? 'w' : 'b'})"/></g><g clip-path="url(#${id}p)"><g transform="translate(${x} ${y}) scale(${k}) translate(-567 -512)">${small ? `<g fill="${part ? '#2f7ff0' : '#fff'}">${F_SHAPE}</g>` : `<g mask="url(#${id}m)"><image href="${F_SKY}" width="1024" height="1024" ${part ? `filter="url(#${id}t)"` : ''}/></g>`}</g><path d="${F_FOLD}" fill="url(#${id}f)" filter="url(#${id}s)"/></g>
    ${part ? pill(463, '#d5dfec') + pill(270, '#2f7ff0') : small ? '' : `<path transform="translate(511.5 884) scale(1.02)" d="${F_WORDS.TORRENT}" fill="#fff"/>`}</svg>`;
};

const F_LISTS = {
  tile: ['Coloured tiles', 'One colour and one symbol for every kind. You find the video between twenty small files at once.']
};
const F_FILES = [['folder', 'Rick.and.Morty.S09', '1.3 GiB'], ['video', 'Rick.and.Morty.S09E06.1080p.mkv', '446.1 MiB'], ['subs', 'Rick.and.Morty.S09E06.en.srt', '62 KiB'], ['audio', 'Theme song.flac', '24.8 MiB'], ['image', 'Poster.jpg', '812 KiB'], ['text', 'Read me.nfo', '4 KiB'], ['zip', 'Extras.zip', '118.0 MiB'], ['disc', 'Bonus disc.iso', '702.4 MiB'], ['other', 'data.bin', '1.2 MiB']];
const F_DESK = [['folder', 'Movies'], ['torrent', 'ubuntu-24.04.torrent'], ['part', 'Sintel.mkv.!qB'], ['mp4', 'Holiday.mp4'], ['pdf', 'Invoice.pdf'], ['zip', 'Photos.zip'], ['torrent', 'debian-12.5.torrent'], ['part', 'debian-12.5.iso.!qB']];
const fDesk = (k, px) => k == 'torrent' || k == 'part' ? fIcon(k == 'part', px) : `<img src="files/finder-${k}.png" width="${px}" height="${px}" alt="">`;
const fSeg = (key, all) => `<span class="seg">${all.map(([v, t]) => `<button class="${FI[key] === v ? 'on' : ''}" aria-pressed="${FI[key] === v}" onclick="fSet('${key}',${typeof v == 'string' ? `'${v}'` : v})">${t}</button>`).join('')}</span>`;

const F_PARTS = {
  finder: () => `<div class="stage"><span class="big">${fIcon(false, 512)}${fIcon(true, 512)}</span><span class="sizes">${[64, 32, 16].map(s => `<span>${fIcon(false, s)}${fIcon(true, s)}<small>${s}</small></span>`).join('')}</span></div>
  <div class="finder"><div class="win"><header><i></i><i></i><i></i><b>Downloads</b></header><div class="cols"><div class="grid">${F_DESK.map(([k, n]) => `<figure>${fDesk(k, 72)}<figcaption>${n}</figcaption></figure>`).join('')}</div><div class="list">${F_DESK.map(([k, n]) => `<div>${fDesk(k, 16)}<span>${n}</span></div>`).join('')}</div></div></div></div>`,
  lists: () => `<div class="opts three">${Object.entries(F_LISTS).map(([k, o]) => `<article><div class="stage"><div class="files">${F_FILES.map(([t, n, s], j) => `<div ${j ? 'class="in"' : ''}><img src="files/${k}-${t}.png" alt=""><span>${n}</span><small>${s}</small></div>`).join('')}</div></div><p><b>${o[0]}</b><br>${o[1]}</p></article>`).join('')}</div>`
};
const fHTML = part => `<div class="bar0">${part == 'finder' ? `<label>Zoom <input type="range" min="110" max="420" value="${FI.size}" oninput="fZoom(this.value)"></label>` : ''}</div>${F_PARTS[part]()}`;
function fSet(key, value) { FI[key] = value; document.querySelectorAll('.fic').forEach(el => { el.classList.toggle('dark', FI.dark); el.innerHTML = fHTML(el.dataset.part); }); }
function fZoom(v) { FI.size = v; document.querySelectorAll('.fic').forEach(el => el.style.setProperty('--s', v + 'px')); }

const drawFiles = part => `<style>
.fic{--s:190px;margin-top:20px}.fic button,.fic input{font:inherit}.fic button{cursor:pointer}.fic :is(button,input):focus-visible{outline:2px solid #4a7dff;outline-offset:2px}.fic h4{font-size:17px;margin:22px 0 4px}.fic p{color:var(--dim);max-width:720px}.fic p b{color:var(--ink)}.fic mark{background:#4a7dff;color:#fff;font-size:11px;border-radius:9px;padding:1px 8px;margin-left:6px}
.fic .bar0{display:flex;gap:16px;align-items:center;flex-wrap:wrap;position:sticky;top:0;background:var(--panel);padding:10px 0;z-index:5;color:var(--dim)}.fic .bar0 label{display:flex;gap:8px;align-items:center}.fic .bar0 input{accent-color:#4a7dff}
.fic .seg{display:inline-flex;flex-wrap:wrap;background:#17171b;border-radius:9px;padding:3px}.fic .seg button{border:0;background:none;color:var(--dim);padding:4px 11px;border-radius:7px}.fic .seg .on{background:#3b3b46;color:#fff}
.fic .opts{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(560px,100%),1fr));gap:20px;margin-top:14px}.fic .opts.three{grid-template-columns:repeat(auto-fit,minmax(min(380px,100%),1fr))}.fic article{min-width:0;display:grid;gap:10px;align-content:start}
.fic .stage{--bg:linear-gradient(135deg,#dfe8f3,#cfd6e6);--win:#fff;--fg:#1d1d1f;--sub:#75757c;--ln:#ececef;border:0;width:100%;border-radius:14px;padding:18px;background:var(--bg);color:var(--fg);display:grid;gap:12px;justify-items:center;overflow:auto;box-sizing:border-box}.fic.dark .stage{--bg:linear-gradient(135deg,#27303f,#2c2838);--win:#232326;--fg:#f2f2f4;--sub:#a2a2a8;--ln:#343438}
.fic .big{display:flex}.fic .big svg{width:var(--s);height:var(--s);flex:none}.fic .sizes{display:flex;gap:26px;align-items:end}.fic .sizes>span{display:grid;grid-template-columns:auto auto;gap:2px 8px;justify-items:center}.fic .sizes small{grid-column:1/-1;color:var(--sub);font-size:11px}
.fic .finder{margin-top:20px;border-radius:14px;padding:26px;background:linear-gradient(135deg,#8fb7e8,#c9b8e6)}.fic.dark .finder{background:linear-gradient(135deg,#22344f,#3a2e52)}.fic .win{max-width:980px;margin:auto;background:#fff;color:#1d1d1f;border-radius:14px;box-shadow:0 16px 44px #0005;overflow:hidden}.fic.dark .win{background:#232326;color:#f2f2f4}
.fic .win header{display:flex;flex-wrap:wrap;gap:8px;align-items:center;padding:10px 16px}.fic .win header i{width:12px;height:12px;border-radius:50%;background:#ff5f57}.fic .win header i+i{background:#febc2e}.fic .win header i+i+i{background:#28c840}.fic .win header b{margin:0 auto 0 10px}
.fic .cols{display:grid;grid-template-columns:1.7fr 1fr}.fic .grid{display:grid;grid-template-columns:repeat(4,1fr);gap:14px 6px;padding:14px}.fic figure{margin:0;text-align:center;min-width:0}.fic figcaption{font-size:12px;overflow-wrap:anywhere}.fic .list{border-left:1px solid #8883;padding:10px;font-size:13px}.fic .list div{display:flex;gap:7px;align-items:center;padding:4px 8px;border-radius:6px}.fic .list div:nth-child(even){background:#8881}.fic .list span{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.fic .list :is(svg,img){flex:none}
.fic .files{width:100%;max-width:620px;background:var(--win);border-radius:10px;padding:6px 12px;box-sizing:border-box;font-size:13px}.fic .files>div{display:flex;gap:8px;align-items:center;padding:4px 0}.fic .files>div+div{border-top:1px solid var(--ln)}.fic .files .in{padding-left:18px}.fic .files img{width:18px;height:18px;flex:none}.fic .files span{flex:1;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.fic .files small{color:var(--sub);white-space:nowrap}
@media(max-width:760px){.fic .cols{grid-template-columns:1fr}.fic .list{border-left:0;border-top:1px solid #8883}}
</style><div class="fic ${FI.dark ? 'dark' : ''}" data-part="${part}">${fHTML(part)}</div>`;
// The main window, once, with everything in it that works: the sidebar, the list in both looks, groups, posters, the details, the status bar and removing.
// The widths are those of TorrentTableView.swift, and the gaps those of CompactTable.swift. It has its own list, so removing here removes nothing elsewhere.
const CL_SB = 230;   // the sidebar, as wide as the app makes it
const CL0 = () => ({ look: 'min', exp: false, view: 'list', by: '', last: 'Status', menu: false, shut: {}, sort: ['', 1], pick: new Set([1]), from: 1, busy: false, list: TB_ALL.map(t => ({ ...t })), open: false, ask: false, gone: null, q: '',
  at: 'all', cat: '', tag: '', host: '', fav: new Set(['all', 'down', 'up', 'done', 'stop']), more: false, edit: false, closed: {} });
const CL = { dark: LOOK.dark, w: 1180, zoom: 1, ...CL0() };

// MARK: The bar with the state in it. Short words: a full bar already says that a queued torrent is one that uploads.
const CL_WORD = { meta: 'Metadata', down: 'Downloading', stall: 'Stalled', queue: 'Queued', error: 'Errored', up: 'Seeding', idle: 'Seeding', wait: 'Queued', stop: 'Stopped', done: 'Completed', check: 'Checking', move: 'Moving' };
// A complete torrent has a pale bar, so the strong blue is only where something still has to come in.
const clBar = t => { const full = t.p == 100, pc = Math.floor(t.p) + '%', w = `<span>${t.f ? '[F] ' : ''}${CL_WORD[t.st]}</span>${full || t.st == 'meta' ? '' : `<b>${pc}</b>`}`;
  return `<span class="nb sb k-${t.st} ${full ? 'pale' : ''}" title="${t.f ? '[F] ' : ''}${TB_ST[t.st]}${t.st == 'meta' ? '' : ', ' + pc}"><i style="width:${t.p}%"></i><em>${w}</em>${full ? '' : `<em class="w" style="clip-path:inset(0 ${100 - t.p}% 0 0)">${w}</em>`}</span>`; };

// MARK: The list. A column: title, width (0 grows), right?, sort key, what is in the cell
const clArrow = (up, t) => `<span class="${up ? 'k-up' : 'k-down'}">${up ? '↑' : '↓'} ${t}</span>`;
const CL_COL = {
  Name: ['Name', 0, 0, 'name'], Size: ['Size', 66, 1, 'size', t => tSize(t.size)],
  Progress: ['Progress', 96, 0, 'p', t => `<span class="nb k-${t.st}"><i style="width:${t.p}%"></i><em>${t.p.toFixed(1)}%</em><em class="w" style="clip-path:inset(0 ${100 - t.p}% 0 0)">${t.p.toFixed(1)}%</em></span>`],
  Status: ['Status', 82, 0, 'st', t => `<span class="${t.st == 'error' ? 'k-error' : tOff(t) || t.st == 'idle' || t.st == 'wait' ? 'd' : ''}">${TB_ST[t.st]}</span>`],
  State: ['State', 116, 0, 'state', t => clBar(t)], Speed: ['Speed', 88, 1, 'sp', t => t.dn || t.up ? clArrow(!t.dn, tSpeed(t.dn || t.up)) : ''],
  Down: ['Down', 72, 1, 'dn', t => t.dn ? `<span class="k-down">${tSpeed(t.dn)}</span>` : ''], Up: ['Up', 72, 1, 'up', t => t.up ? `<span class="k-up">${tSpeed(t.up)}</span>` : ''], ETA: ['ETA', 50, 1, 'eta', t => tMin(t.eta)],
  Seeds: ['Seeds', 58, 1, 's', t => tDim(t.s, t.ss)], Peers: ['Peers', 52, 1, 'l', t => tDim(t.l, t.ls)], Ratio: ['Ratio', 40, 1, 'ratio', t => t.ratio.toFixed(2)]
};
const CL_V = { min: ['Minimal', ['Name', 'Size', 'State', 'Speed', 'ETA', 'Seeds', 'Peers', 'Ratio']], max: ['Expanded', ['Name', 'Size', 'Progress', 'Status', 'Down', 'Up', 'ETA', 'Seeds', 'Peers', 'Ratio']] };
const clRest = v => CL_V[v][1].slice(1).reduce((a, c) => a + CL_COL[c][1] + 8, 0);
const clName = (v, w) => Math.max(160, w - 12 - clRest(v)) - 22;   // 160: the least the app gives the column. 22: the sign and its gap
const clRow = (t, v, w, pick) => { const on = pick.has(t.id), n = clName(v, w); return `<div class="r ${on ? 'on' : ''} ${tOff(t) ? 'off' : ''}" role="row" aria-selected="${on}" data-id="${t.id}">${CL_V[v][1].map(c => `<span class="${CL_COL[c][2] ? 'rt' : ''}" role="cell">${c != 'Name' ? CL_COL[c][4](t) : icDraw(t.st) + (v == 'max' ? `<span class="nm" title="${tEsc(t.name)}">${tEsc(clCut(t.name, n))}</span>` : clFitted(t.name, n))}</span>`).join('')}</div>`; };
// State brings equal states together, and sorts by progress inside each.
const clKey = (t, k) => k == 'sp' ? t.dn || t.up : k == 'state' ? CL_WORD[t.st] + String(t.p).padStart(4, '0') : k == 'st' ? TB_ST[t.st] : t[k] ?? 1e9;
const clOrder = (x, y) => typeof x == 'string' ? x.localeCompare(y, undefined, { numeric: true, sensitivity: 'base' }) : x - y;
const clSorted = (l, [k, d]) => k ? [...l].sort((a, b) => clOrder(clKey(a, k), clKey(b, k)) * d) : l;
const clMark = up => `<svg width="8" height="8" viewBox="0 0 8 8" fill="none" stroke="currentColor" stroke-width="1.5"><path d="${up ? 'm1 5.5 3-3 3 3' : 'm1 2.5 3 3 3-3'}"/></svg>`;
// v: the look. w: how wide the table is, for the names that are cut. o: what is sorted, selected and grouped
const clTable = (v, list, w, o = CL) => {
  const rows = l => `<div class="gr">${l.map(t => clRow(t, v, w, o.pick)).join('')}</div>`, l = clSorted(list, o.sort);
  const body = !o.by ? rows(l) : TB_BY[o.by][0].map(n => { const x = l.filter(t => TB_BY[o.by][1](t) == n), sum = x.reduce((a, t) => a + (n == 'Seeding' ? t.up : t.dn), 0); return !x.length ? '' : `<button class="g" aria-expanded="${!o.shut[n]}" onclick="CL.shut['${n}']=!CL.shut['${n}'];clDraw()">${o.shut[n] ? '<svg width="8" height="8" viewBox="0 0 8 8" fill="none" stroke="currentColor" stroke-width="1.5"><path d="m2.5 1 3 3-3 3"/></svg>' : clMark(0)}${n}<small>${x.length}${sum ? ', ' + tSpeed(sum) : ''}</small></button>${o.shut[n] ? '' : rows(x)}`; }).join('');
  return `<div class="t clt" role="table" style="--c:${CL_V[v][1].map(c => c == 'Name' ? 'minmax(160px,1fr)' : CL_COL[c][1] + 'px').join(' ')};--min:${172 + clRest(v)}px"><div class="h" role="row">${CL_V[v][1].map(c => { const [n, , r, k] = CL_COL[c], by = (CL_SAME[v][o.sort[0]] || o.sort[0]) == k; return `<button class="${r ? 'rt' : ''} ${by ? 'by' : ''}" onclick="clSort('${k}')">${n}${by ? clMark(o.sort[1] > 0) : ''}</button>`; }).join('')}</div><div class="bd">${body}</div></div>`;
};
// The order stays when the look changes. A column that isn't there gives it to the one that took its place.
const CL_SAME = { min: { p: 'state', st: 'state', dn: 'sp', up: 'sp' }, max: { state: 'st', sp: 'dn' } };
function clLook(v) { CL.look = v; CL.sort[0] = CL_SAME[v][CL.sort[0]] || CL.sort[0]; clDraw(); }
function clSort(k) { CL.sort = CL.sort[0] != k ? [k, 1] : CL.sort[1] > 0 ? [k, -1] : ['', 1]; clDraw(); }

// MARK: The sidebar. The 14 statuses of the app: [icon, name, which torrents]
const FL_IN = (...l) => t => l.includes(t.st);
const FL = { all: ['all', 'All', () => true], down: ['down', 'Downloading', FL_IN('down', 'stall', 'queue', 'meta')], up: ['up', 'Seeding', FL_IN('up', 'idle', 'wait')], done: ['done', 'Completed', t => t.p == 100], run: ['play', 'Running', t => !tOff(t)], stop: ['stop', 'Stopped', tOff], act: ['updown', 'Active', t => t.dn || t.up], inact: ['updown', 'Inactive', t => !t.dn && !t.up], stalled: ['updown', 'Stalled', FL_IN('stall', 'idle')], idle: ['idle', 'Stalled Uploading', FL_IN('idle')], stall: ['stall', 'Stalled Downloading', FL_IN('stall')], check: ['check', 'Checking', FL_IN('check')], move: ['move', 'Moving', FL_IN('move')], error: ['error', 'Errored', FL_IN('error')] };
// A category keeps the colour that its name gives it.
const CL_CATS = [['Movies', 'films', '#ff375f'], ['TV Shows', 'tv', '#40c8e0'], ['Games', 'games', '#ff453a'], ['Linux', 'linux', '#30d158']], CL_TAGS = { '4K': /2160p/, 'to watch': /Spring|Pioneer|Caminandes/ };
const CL_HOST = t => TB_BY.Tracker[1](t), CL_FIND = { cat: v => t => tCat(t) == v, tag: v => t => v == '-' ? !Object.values(CL_TAGS).some(r => r.test(t.name)) : CL_TAGS[v].test(t.name), host: v => t => CL_HOST(t) == v };
// On a normal day nothing is wrong and no short jobs are running.
const clDay = () => CL.list.filter(t => CL.busy || !['error', 'check', 'move', 'queue', 'wait', 'meta'].includes(t.st)), clCount = f => clDay().filter(f).length;
const clShown = () => clDay().filter(t => FL[CL.at][2](t) && ['cat', 'tag', 'host'].every(k => !CL[k] || CL_FIND[k](CL[k])(t)) && CL.q.toLowerCase().split(/\s+/).every(w => t.name.toLowerCase().includes(w)));
const clSection = (t, extra, rows) => `<h6><button onclick="CL.closed['${t}']=!CL.closed['${t}'];clDraw()" aria-expanded="${!CL.closed[t]}">${t}</button><i class="ex">${extra}</i><i class="ch" onclick="this.previousElementSibling.previousElementSibling.click()">${CL.closed[t] ? '<svg width="9" height="9" viewBox="0 0 8 8" fill="none" stroke="currentColor" stroke-width="1.5"><path d="m2.5 1 3 3-3 3"/></svg>' : clMark(0)}</i></h6>${CL.closed[t] ? '' : rows()}`;
const clSi = (icon, name, n, on, act, more = '', c = '') => `<button class="si ${on ? 'on' : ''} ${more}" ${on == null ? '' : `aria-pressed="${!!on}"`} onclick="${act}" ${c ? `style="--ic:${c}"` : ''}>${icon}<span>${name}</span><small>${n}</small></button>`;
// A second click takes a filter off. Each section keeps its own choice, and a torrent has to fit all of them.
const clPick = (k, v) => { CL[k] = CL[k] == v ? (k == 'at' ? 'all' : '') : v; clDraw(); }, clFor = (k, v) => `clPick('${k}','${v}')`;
const clStatus = () => {
  const all = Object.keys(FL), bad = clCount(FL.error[2]) > 0, row = k => clSi(TB_ST[k] ? icDraw(k, 16) : gI(FL[k][0]), FL[k][1], clCount(FL[k][2]), CL.at == k, clFor('at', k), k == 'error' && bad ? 'bad' : '');
  if (CL.edit) return all.map(k => `<label class="si"><input type="checkbox" ${CL.fav.has(k) ? 'checked' : ''} ${k == 'all' ? 'disabled' : ''} onchange="this.checked?CL.fav.add('${k}'):CL.fav.delete('${k}');clDraw()"><span>${FL[k][1]}</span></label>`).join('');
  const show = all.filter(k => CL.fav.has(k) || k == 'error' && bad || k == CL.at && !CL.more), rest = all.filter(k => !show.includes(k));
  return show.map(row).join('') + (rest.length ? clSi(`<svg width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="${CL.more ? 'm4 6 4 4 4-4' : 'm6 4 4 4-4 4'}"/></svg>`, CL.more ? 'Less' : 'More', '', null, 'CL.more=!CL.more;clDraw()', 'mo') : '') + (CL.more ? rest.map(row).join('') : '');
};
const clSide = () => `<span class="tl"><i></i><i></i><i></i></span><div class="srv">${gI('server')}<span>This Mac</span><kbd>⌘K</kbd><svg width="9" height="13" viewBox="0 0 9 13" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M1.5 4.5 4.5 1.5l3 3M1.5 8.5l3 3 3-3"/></svg></div><div class="ss">`
  + clSection('Discover', '', () => clSi(gI('find'), 'Search', '', null, '') + clSi(gI('rss'), 'RSS', 3, null, ''))
  + clSection('Status', `<button onclick="CL.edit=!CL.edit;clDraw()" ${CL.edit ? 'class="in"' : ''}>${CL.edit ? 'Done' : 'Edit'}</button>`, clStatus)
  + clSection('Categories', `<button aria-label="New Category…" title="New Category…">${gI('plus', 13)}</button>`, () => [['Uncategorized', '', ''], ...CL_CATS].map(([n, i, c]) => clSi(i ? gI(i) : ucIcon(18), n, clCount(CL_FIND.cat(n)), CL.cat == n, clFor('cat', n), '', c)).join(''))
  + clSection('Tags', `<button aria-label="New Tag…" title="New Tag…">${gI('plus', 13)}</button>`, () => ['-', ...Object.keys(CL_TAGS)].map(k => clSi(k == '-' ? CL_NOTAG : gI('tag'), k == '-' ? 'Untagged' : k, clCount(CL_FIND.tag(k)), CL.tag == k, clFor('tag', k))).join(''))
  + clSection('Trackers', '', () => TB_BY.Tracker[0].map(h => clSi(gI('tower'), h, clCount(CL_FIND.host(h)), CL.host == h, clFor('host', h))).join('')) + '</div>';
const CL_NOTAG = gI('tag').replace('</svg>', '<path d="M2.5 2 14 14" stroke="var(--sd)" stroke-width="4"/><path d="M2.5 2 14 14"/></svg>');

// MARK: What you can do
const clById = id => CL.list.find(t => t.id == id), clPicked = () => clShown().filter(t => CL.pick.has(t.id));
const clFlip = (t, start) => { if (start != tOff(t)) return; if (start) Object.assign(t, t.was || (t.p == 100 ? { st: 'up', up: 640 } : { st: 'down', dn: 1890, up: 120 })); else { t.was = { st: t.st, dn: t.dn, up: t.up }; Object.assign(t, { st: t.p == 100 ? 'done' : 'stop', dn: 0, up: 0 }); } };
const clRun = start => { clPicked().forEach(t => clFlip(t, start)); clDraw(); }, clRunOne = id => { const t = clById(id); clFlip(t, tOff(t)); clDraw(); };
const clRemove = () => { const l = clPicked(); CL.ask = false; CL.gone = { l, list: CL.list, key: Date.now() }; CL.list = CL.list.filter(t => !l.includes(t)); CL.pick = new Set(); clDraw(); };
const clUndo = () => { if (!CL.gone) return; CL.list = CL.gone.list; CL.pick = new Set(CL.gone.l.map(t => t.id)); CL.gone = null; clDraw(); }, clDone = () => { CL.gone = null; clDraw(); };
const clTitle = t => ({ ad: '0 A.D.', kart: 'SuperTuxKart' })[t.art] || (/\.(\d{4}|S\d\d)\./.test(t.name) ? t.name.split(/\.(?=(?:\d{4}|S\d\d)\.)/)[0].replace(/\./g, ' ') : t.name);
const clFacts = t => !t.art ? '' : [t.name.match(/\.(\d{4})\./)?.[1], ...({ Games: ['Game', 'Steam'], 'TV Shows': ['TV show, season 1', 'TVmaze'] }[tCat(t)] || ['Film', 'TMDB'])].filter(Boolean).join(' · ');
// The question before removing. The files stay, unless the box is ticked.
const clAsk = () => { const l = clPicked(); return `<div class="veil"></div><div class="rm" role="dialog" aria-label="Remove"><b>${l.length > 1 ? `Remove ${l.length} torrents?` : 'Remove this torrent?'}</b><div class="bx">${l.map(t => `<div>${gI('file', 14)}<span class="nm">${tEsc(t.name)}</span>${l.length > 1 ? `<small>${tSize(t.size) || 'no files yet'}</small>` : ''}</div>`).join('')}</div><label><input type="checkbox"><span>Also move the files to the Trash<small>${[tSize(l.reduce((a, t) => a + t.size * t.p / 100, 0)), 'in Downloads'].filter(Boolean).join(' ')}</small></span></label><p><button class="bt" onclick="CL.ask=false;clDraw()">Cancel</button><button class="bt blue" onclick="clRemove()">Remove</button></p></div>`; };
const clToast = () => !CL.gone ? '' : `<div class="old ts"><svg class="ring" width="16" height="16" viewBox="0 0 16 16" aria-hidden="true"><circle cx="8" cy="8" r="6.2"/><circle class="go" cx="8" cy="8" r="6.2" pathLength="1" onanimationend="clDone()"/></svg><span>Removed ${CL.gone.l.length == 1 ? clTitle(CL.gone.l[0]) : CL.gone.l.length + ' torrents'}. The files are kept.</span><button class="bt" onclick="clDone()">Trash Files Too</button><button class="bt blue" onclick="clUndo()">Undo</button></div>`;

// MARK: Posters. The two buttons come when you point at one.
const clArt = (t, w) => `<span class="pp" style="--pw:${w}px">${t.art ? `<svg viewBox="0 0 200 300" role="img" aria-label="Poster of ${clTitle(t)}">${GX_ART[t.art]}<text x="100" y="284" text-anchor="middle" fill="#fff" font-size="${clTitle(t).length > 15 ? 16 : clTitle(t).length > 11 ? 19 : 25}" font-weight="700">${clTitle(t).toUpperCase()}</text></svg>` : `<span class="nop">${fIcon(false, w * .7)}</span>`}`;
const CL_DOTS = '<svg width="14" height="14" viewBox="0 0 16 16" fill="currentColor" aria-hidden="true"><circle cx="3" cy="8" r="1.5"/><circle cx="8" cy="8" r="1.5"/><circle cx="13" cy="8" r="1.5"/></svg>';
const clPoster = t => `<div class="pw ${CL.pick.has(t.id) ? 'on' : ''}" data-id="${t.id}">${clArt(t, 112)}<span class="hov"><button class="lg" aria-label="${tOff(t) ? 'Start' : 'Stop'}" onclick="clRunOne(${t.id})">${gI(tOff(t) ? 'play' : 'stop', 13)}</button><button class="lg" aria-label="More">${CL_DOTS}</button></span></span><b>${clTitle(t)}</b><small class="${t.dn ? 'k-down' : t.up ? 'k-up' : ''}">${TB_ST[t.st]}${t.p < 100 ? `, ${t.p}%` : ''}</small><i class="th"><i style="width:${t.p}%"></i></i></div>`;

// MARK: The details and the status bar
const clDet = () => { const t = clPicked()[0]; if (!t || !CL.open) return ''; const done = tSize(t.size * t.p / 100) || '0 B';
  return `<div class="dt"><div class="dh"><span class="tabs"><b>General</b><i>Trackers</i><i>Peers</i><i>HTTP Sources</i><i>Content</i><i>Speed</i></span><button aria-label="Hide Details" title="Hide Details" onclick="CL.open=false;clDraw()">${gI('hide', 15)}</button></div><div class="ge">${clArt(t, 82)}</span><div><h5>${clTitle(t)}</h5><p class="d">${clFacts(t)}</p><span class="nb k-${t.st}"><i style="width:${t.p}%"></i></span><div class="kv">${[['Seeds', `${t.s} (${t.ss})`], ['Total Size', tSize(t.size) || 'Unknown'], ['Peers', `${t.l} (${t.ls})`], ['Pieces', '1,412 × 4.0 MiB'], ['Downloaded', done], ['Added On', '24 Dec 2026'], ['Share Ratio', t.ratio.toFixed(2)], ['Save Path', '~/Downloads']].map(([a, b]) => `<span>${a}</span><span>${b}</span>`).join('')}</div></div></div></div>`; };
const CL_TURTLE = '<svg width="17" height="16" viewBox="0 0 17 16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M2.4 10.4c0-3.4 2-5.6 4.8-5.6s4.7 2.2 4.7 5.6zM11.9 9.3c1-.1 1.3-.8 1.5-1.6.3-1 2.2-.9 2.2.5 0 1.5-1.4 2.2-3.7 2.2M4.4 10.6v1.8M9.8 10.6v1.8"/></svg>', CL_DISK = '<svg width="15" height="15" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linejoin="round" aria-hidden="true"><path d="M2 9.4 4 4h8l2 5.4v3H2zM2 9.4h12M11.4 11h.1"/></svg>';
const clSum = k => clDay().reduce((a, t) => a + t[k], 0), clFoot = () => `<div class="strip"><span title="Free space on the disk">${CL_DISK}44.1 GiB free</span><s></s><span>DHT: 312 nodes</span><span class="k-down" title="Connected">${gI('globe', 14)}</span><u></u><button title="Alternative speed limits are off">${CL_TURTLE}</button><button title="Download limit">${clArrow(0, tSpeed(clSum('dn')) || '0 KiB/s')}</button><button title="Upload limit">${clArrow(1, tSpeed(clSum('up')) || '0 KiB/s')}</button>${CL.open && clPicked().length ? '' : `<button aria-label="Show Details" title="Show the details (⌥⌘I)" ${clPicked().length ? '' : 'disabled'} onclick="CL.open=true;clDraw()">${gI('pane', 15)}</button>`}</div>`;

// MARK: The menu bar, with the View menu
const clItem = (on, t, act, key = '') => `<button onclick="${act}"><i>${on ? '✓' : ''}</i>${t}<small>${key}</small></button>`, clBy = by => `CL.menu=false;CL.by='${by}';if(CL.by)CL.last=CL.by;clDraw()`, clView = v => `CL.menu=false;CL.view='${v}';clDraw()`;
const clMenu = () => `<b>SwiftTorrent</b><span>File</span><span>Edit</span><button class="${CL.menu ? 'on' : ''}" aria-expanded="${CL.menu}" onclick="CL.menu=!CL.menu;clDraw()">View</button><span>Torrent</span><span>Server</span><span>Window</span><span>Help</span>${CL.menu ? `<div class="mn">${CL.exp ? clItem(CL.view == 'list', 'as List', clView('list')) + clItem(CL.view != 'list', 'as Posters', clView('wall')) + '<hr>' : ''}${clItem(CL.by, 'Use Groups', clBy(CL.by ? '' : CL.last), '⌃⌘0')}<div class="sm"><button><i></i>Group By<small>▸</small></button><div class="mn">${clItem(!CL.by, 'None', clBy(''))}<hr>${Object.keys(TB_BY).map(k => clItem(CL.by == k, k, clBy(k))).join('')}</div></div></div>` : ''}`;

// MARK: Drawing it
const clSeg = (k, l) => `<span class="sg">${l.map(([v, t]) => `<button class="${CL[k] === v ? 'on' : ''}" aria-pressed="${CL[k] === v}" onclick="${k == 'look' ? `clLook('${v}')` : `CL.${k}=${v};clDraw()`}">${t}</button>`).join('')}</span>`;
const clPut = (e, html) => { if (e.was != html) { e.was = html; e.innerHTML = html; return true; } };
/// keep: a slider is held, so the tools stay as they are.
function clDraw(keep) {
  const r = document.getElementById('clx'); if (!r) return; const q = s => r.querySelector(s); r.className = 'tbx move ' + (CL.dark ? 'dark' : '');
  if (!CL.busy && CL.at == 'error') CL.at = 'all'; if (!CL.exp) CL.view = 'list';
  if (!q('.win')) q('.stg').innerHTML = `<div class="fit"><div class="sc"><div class="mb"></div><div class="win"><aside></aside><section><header><b></b><span class="cp t1"></span><span class="cp t2"></span><label class="cp fi">${gI('find', 14)}<input placeholder="Find" aria-label="Find" oninput="CL.q=this.value;clDraw()"><kbd>⌘F</kbd></label></header><div class="ls"><div class="li"></div><div class="slot" role="status"></div></div><div class="de"></div><div class="fo"></div></section><div class="dm"></div></div></div></div>`;
  if (!keep) clPut(q('.b0'), clSeg('look', Object.entries(CL_V).map(([k, x]) => [k, x[0]])) + clSeg('busy', [[false, 'Normal day'], [true, 'Busy day, with an error']]) + clSeg('exp', [[false, 'No experiments'], [true, 'Posters on']]) + `<label>Width <input type="range" min="900" max="1700" step="10" value="${CL.w}" oninput="CL.w=+this.value;clDraw(1)"></label><label>Zoom <input type="range" min=".6" max="2" step=".05" value="${CL.zoom}" oninput="CL.zoom=+this.value;clFit()"></label><span class="sg"><button onclick="Object.assign(CL,CL0());document.querySelector('#clx .fi input').value='';clDraw()">Start again</button></span>`);
  const side = q('.ss')?.scrollTop || 0, l = clShown(), p = clPicked(), at = q('.bd,.wall')?.scrollTop || 0, x = q('.clt')?.scrollLeft || 0, n = l.length == 1 ? '1 torrent' : l.length + ' torrents', moving = l.filter(t => t.st == 'down').length;
  if (clPut(q('aside'), clSide())) q('.ss').scrollTop = side;
  clPut(q('.mb'), clMenu()); clPut(q('header b'), `${[CL.at != 'all' && FL[CL.at][1], CL.cat, CL.tag == '-' ? 'Untagged' : CL.tag, CL.host].filter(Boolean).join(', ') || 'All Torrents'}<small>${CL.q ? `Searching for “${tEsc(CL.q)}”, ${n}` : l.length ? n + (moving ? `, ${moving} downloading` : '') : ''}</small>`);
  clPut(q('.t1'), [['plus', 'Open File', ''], ['link', 'Add Link', ''], ['play', 'Start', 'clRun(true)', p.some(tOff)], ['stop', 'Stop', 'clRun(false)', p.some(t => !tOff(t))], ['trash', 'Remove', 'CL.ask=true;clDraw()', p.length]].map(([i, t, act, can = 1]) => `<button aria-label="${t}" title="${t}" onclick="${act}" ${can ? '' : 'disabled'}>${gI(i)}</button>`).join(''));
  q('.t2').style.display = CL.exp ? '' : 'none'; clPut(q('.t2'), [['list', 'all', 'List'], ['wall', 'grid', 'Posters']].map(([v, i, t]) => `<button class="${CL.view == v ? 'on' : ''}" aria-label="${t}" title="${t}" onclick="${clView(v)}">${gI(i)}</button>`).join(''));
  if (clPut(q('.li'), !l.length ? `<div class="em">${gI('find', 30)}<b>No Torrents Here</b><button class="bt" onclick="Object.assign(CL,{at:'all',cat:'',tag:'',host:'',q:''});document.querySelector('#clx .fi input').value='';clDraw()">Show All Torrents</button></div>` : CL.view == 'list' ? clTable(CL.look, l, CL.w - CL_SB) : `<div class="wall">${[...l].sort((a, b) => !a.art - !b.art).map(clPoster).join('')}</div>`) && l.length) { q('.bd,.wall').scrollTop = at; if (q('.clt')) q('.clt').scrollLeft = x; }
  clPut(q('.de'), clDet()); clPut(q('.fo'), clFoot()); clPut(q('.dm'), CL.ask && p.length ? clAsk() : ''); q('.win').classList.toggle('open', CL.open && !!p.length);
  if (clPut(q('.slot'), clToast()) && CL.gone && !matchMedia('(prefers-reduced-motion:reduce)').matches) q('.slot').firstChild.animate([{ opacity: 0, transform: 'translateY(12px) scale(.96)' }, { opacity: 1, transform: 'none' }], { duration: 260, easing: 'cubic-bezier(.22,1,.36,1)' });
  clFit();
}
function clFit() { const r = document.getElementById('clx'), s = r?.querySelector('.stg'); if (!s?.firstChild) return; const k = Math.min(1.15, (s.clientWidth - 48) / CL.w) * CL.zoom, f = r.querySelector('.fit'), c = r.querySelector('.sc'); c.style.width = CL.w + 'px'; c.style.transform = `scale(${k})`; f.style.width = CL.w * k + 'px'; f.style.height = 758 * k + 'px'; }
addEventListener('resize', () => clFit());
addEventListener('mousedown', e => {
  const row = e.target.closest?.('#clx .li :is(.r,.pw)'); if (!row || e.target.closest('button')) return; const id = +row.dataset.id, ids = [...document.querySelectorAll('#clx .li :is(.r,.pw)')].map(x => +x.dataset.id);
  if (e.shiftKey && ids.includes(CL.from)) { const a = ids.indexOf(CL.from), b = ids.indexOf(id); CL.pick = new Set(ids.slice(Math.min(a, b), Math.max(a, b) + 1)); } else { if (e.metaKey) CL.pick.has(id) ? CL.pick.delete(id) : CL.pick.add(id); else { CL.pick = new Set([id]); CL.open = true; } CL.from = id; }
  e.preventDefault(); clDraw(); document.querySelector(`#clx .li [data-id="${id}"]`)?.scrollIntoView({ block: 'nearest' });
});
// A drag from the space between the posters selects with a rectangle. The details wait until it ends, or they would move the posters.
addEventListener('mousedown', e => {
  const wall = e.target.closest?.('#clx .wall'); if (!wall || e.button || e.target.closest('.pw')) return;
  const box = wall.getBoundingClientRect(), k = box.width / wall.offsetWidth, at = m => [(m.clientX - box.left) / k, (m.clientY - box.top) / k + wall.scrollTop], from = at(e), was = e.shiftKey || e.metaKey ? new Set(CL.pick) : new Set(), band = document.createElement('i'); band.className = 'band';
  let pick = was, last = e, timer = 0; e.preventDefault();
  const move = () => {
    const to = at(last), [x, X] = [from[0], to[0]].sort((a, b) => a - b).map(v => Math.max(0, Math.min(wall.clientWidth, v))), [y, Y] = [from[1], to[1]].sort((a, b) => a - b).map(v => Math.max(0, Math.min(wall.scrollHeight, v)));
    if (!band.isConnected) { if (Math.hypot(to[0] - from[0], to[1] - from[1]) < 3) return; wall.append(band); }
    band.style.cssText = `left:${x}px;top:${y}px;width:${X - x}px;height:${Y - y}px`; pick = new Set(was);
    wall.querySelectorAll('.pw').forEach(p => { const id = +p.dataset.id, l = p.offsetLeft, t = p.offsetTop; if (l + 8 < X && l + p.offsetWidth - 8 > x && t + 8 < Y && t + p.offsetHeight - 8 > y) e.metaKey && was.has(id) ? pick.delete(id) : pick.add(id); p.classList.toggle('on', pick.has(id)); });
  };
  const drag = m => { last = m; move(); const b = (m.clientY - box.top) / k, over = b < 0 ? b : Math.max(0, b - wall.clientHeight); clearInterval(timer); if (over) timer = setInterval(() => { wall.scrollTop += Math.sign(over) * Math.min(20, Math.max(2, Math.abs(over) / 5)); move(); }, 16); };
  addEventListener('mousemove', drag); addEventListener('mouseup', () => { removeEventListener('mousemove', drag); clearInterval(timer); band.remove(); CL.pick = pick; CL.from = [...pick][0]; clDraw(); }, { once: true });
});
const CL_CSS = `<style>
#clx .sc{transform-origin:0 0}#clx .win{height:720px;grid-template-columns:${CL_SB}px minmax(0,1fr);position:relative}#clx .win section{grid-template-rows:52px minmax(0,1fr) auto auto;position:relative}#clx kbd{font:inherit;font-size:11px;color:var(--sub)}
#clx .mb{display:flex;gap:4px;align-items:center;height:28px;margin-bottom:10px;padding:0 12px;border-radius:9px;background:#ffffff59;color:#111;position:relative;z-index:5;font:13px/1.3 -apple-system,system-ui,sans-serif;user-select:none}#clx.dark .mb{background:#16181f;color:#f1f0f5}#clx .mb>*{padding:3px 9px;border-radius:5px}#clx .mb>.on{background:#8886}
#clx .mn{position:absolute;left:176px;top:27px;width:210px;padding:5px;border-radius:10px;background:var(--sd);color:var(--fg);box-shadow:0 0 0 1px var(--ln),0 14px 34px #0008}#clx .mn button{display:flex;align-items:center;width:100%;height:24px;padding:0 8px 0 2px;border-radius:6px}#clx .mn button:hover{background:var(--blue);color:#fff}#clx .mn button i{width:20px;text-align:center}#clx .mn small{margin-left:auto;opacity:.65}#clx hr{border:0;border-top:1px solid var(--ln);margin:5px 9px}#clx .sm{position:relative}#clx .sm .mn{left:196px;top:-6px;width:170px}
#clx aside{display:flex;flex-direction:column;min-height:0}#clx .srv span{flex:1}#clx .srv svg{color:var(--sub)}#clx .ss{overflow:auto;scrollbar-width:none;min-height:0}#clx .si{width:100%;height:26px}#clx .si span{min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}#clx .si svg{width:18px;color:var(--ic,var(--blue))}#clx .si:is(.mo) :is(span,svg){color:var(--sub)}#clx .bad :is(span,svg,small){color:var(--red)!important}
#clx h6{display:flex;align-items:center;gap:8px;height:16px;color:var(--sub)}#clx h6>button{font-weight:600;flex:1}#clx .ex button{color:var(--sub);font-weight:500;display:block}#clx .ex button:not(.in){opacity:0}#clx h6:hover .ex button,#clx .ex button:focus-visible{opacity:1!important}#clx .ch{cursor:pointer;padding:3px}
#clx .fi input{background:none;border:0;outline:0;min-width:0;flex:1;padding:0;color:var(--fg)}#clx .fi:focus-within{box-shadow:0 0 0 2px #4a7dff}#clx .fi:focus-within kbd,#clx .fi input:not(:placeholder-shown)+kbd{display:none}
#clx .ls{position:relative;min-height:0;display:grid}#clx .li{min-height:0;display:grid}#clx .em{display:grid;place-content:center;justify-items:center;gap:10px;color:var(--sub)}#clx .em b{font-size:17px;color:var(--fg)}
#clx .lg{width:28px;height:28px;border-radius:50%;display:grid;place-items:center;background:#1c1c2438;color:#fff;backdrop-filter:blur(5px) saturate(1.7) brightness(.92);-webkit-backdrop-filter:blur(5px) saturate(1.7) brightness(.92);box-shadow:inset 1px 1.2px 1px -.6px #ffffffb8,inset -1px -1.2px 1px -.6px #ffffffb8,inset 0 0 5px #ffffff47,0 2px 8px #0005}#clx :is(.lg,.bt):active{transform:scale(.96)}
#clx .old{background:color-mix(in srgb,var(--sd) 86%,transparent);backdrop-filter:blur(20px);-webkit-backdrop-filter:blur(20px);border-radius:99px;box-shadow:inset 0 0 0 1px var(--ln),0 4px 14px #0004}
#clx .slot{position:absolute;left:12px;right:12px;bottom:12px;display:flex;justify-content:center;pointer-events:none;z-index:3}#clx .slot>*{pointer-events:auto;white-space:nowrap;overflow:hidden}#clx .win:not(.open) .slot{bottom:40px}#clx .win:not(.open) :is(.bd,.wall){padding-bottom:34px}
#clx .ts{display:flex;align-items:center;gap:8px;height:42px;padding:0 8px 0 14px;font-size:13px}#clx .ts>span{margin-right:8px}#clx .bt{height:26px;padding:0 12px;border-radius:13px;background:var(--box)}#clx .bt.blue{background:var(--blue);color:#fff;font-weight:500}
#clx .ring{transform:rotate(-90deg);fill:none;stroke-width:1.8}#clx .ring circle{stroke:var(--trk)}#clx .ring .go{stroke:var(--sub);stroke-dasharray:1;stroke-linecap:round;animation:clring 10s linear forwards!important}#clx .ts:hover .go{animation-play-state:paused!important}@keyframes clring{from{stroke-dashoffset:0}to{stroke-dashoffset:1}}
#clx .strip{display:flex;align-items:center;gap:12px;height:28px;padding:0 12px;font-size:12px;font-variant-numeric:tabular-nums;color:var(--sub);background:color-mix(in srgb,var(--sd) 72%,transparent);backdrop-filter:blur(22px) saturate(1.4);-webkit-backdrop-filter:blur(22px) saturate(1.4);box-shadow:0 -1px 0 var(--ln);position:absolute;left:0;right:0;bottom:0;z-index:2;border-radius:0 0 16px 0}#clx .strip>span{display:flex;gap:5px;align-items:center}#clx .strip s{flex:1}#clx .strip u{width:1px;height:12px;background:var(--ln)}#clx .strip button:disabled{opacity:.35}#clx .strip :is(.k-down,.k-up){filter:saturate(.8)}
#clx .dt{border-top:1px solid var(--ln);height:216px;padding:8px 14px 34px;font-size:12px;background:var(--w)}#clx .dh{display:grid;grid-template-columns:20px 1fr 20px;align-items:center}#clx .dh button{color:var(--sub)}#clx .tabs{grid-column:2;justify-self:center;display:flex;background:var(--box);border-radius:12px;padding:2px;font-size:11.5px}#clx .tabs>*{padding:2px 12px;border-radius:10px;font-weight:400}#clx .tabs b{background:var(--blue);color:#fff}
#clx .ge{display:flex;gap:16px;margin-top:10px}#clx .ge>div{flex:1;display:grid;gap:5px;align-content:start;min-width:0}#clx h5{margin:0;font-size:15px}#clx .kv{display:grid;grid-template-columns:auto 1fr auto 1fr;gap:3px 14px;margin-top:3px}#clx .kv span:nth-child(odd){color:var(--sub)}
#clx .wall{position:relative;display:grid;grid-template-columns:repeat(auto-fill,minmax(128px,1fr));justify-items:center;gap:10px 8px;padding:14px;overflow:auto;scrollbar-width:none;align-content:start;min-height:0}#clx .band{position:absolute;background:color-mix(in srgb,currentColor 8%,transparent);border:1px solid color-mix(in srgb,currentColor 35%,transparent);box-sizing:border-box;pointer-events:none}#clx .pw{padding:8px;border-radius:10px;display:grid;justify-items:center;gap:1px;align-content:start}#clx .pw.on{background:color-mix(in srgb,var(--blue) 20%,transparent);box-shadow:inset 0 0 0 2px var(--blue)}#clx .pw>b{font-weight:500;font-size:12px;width:112px;text-align:center;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;margin-top:6px}#clx .pw>small{font-size:11px}#clx .pw>small:not([class^=k-]){color:var(--sub)}#clx .th{width:108px;height:4px;border-radius:3px;background:var(--trk);overflow:hidden;margin-top:3px}#clx .th i{display:block;height:100%;background:var(--blue)}
#clx .pp{position:relative;display:block;flex:none;width:var(--pw);height:calc(var(--pw)*1.5);border-radius:6px;overflow:hidden;box-shadow:0 1px 5px #0006}#clx .pp>svg{width:100%;height:100%;font-family:-apple-system,system-ui}#clx .nop{display:grid;place-items:center;height:100%;background:var(--box)}#clx .hov{position:absolute;left:7px;right:7px;bottom:7px;display:flex;justify-content:space-between;opacity:0;transition:opacity .15s}#clx .pw:is(:hover,:focus-within) .hov{opacity:1}
#clx .veil{position:absolute;inset:0;background:#0003;z-index:6}#clx .rm{position:absolute;left:50%;top:50%;translate:-50% -50%;width:380px;z-index:7;background:var(--w);border-radius:16px;padding:20px;display:grid;gap:12px;box-shadow:0 0 0 .5px #0004,0 16px 44px #0006}#clx.dark .rm{background:#2c2c2f}#clx .bx{background:var(--box);border-radius:10px;padding:2px 10px;font-size:12px;max-height:170px;overflow:auto}#clx .bx div{display:flex;gap:8px;align-items:center;padding:5px 0}#clx .bx div+div{border-top:1px solid var(--ln)}#clx .bx .nm{flex:1}#clx .rm :is(small,svg){color:var(--sub)}#clx .rm label{display:flex;gap:8px;align-items:baseline}#clx .rm label input{accent-color:var(--blue);margin:0;position:relative;top:2px}#clx .rm label small{display:block;font-size:11.5px}#clx .rm p{display:flex;gap:8px;justify-content:flex-end}
@media(prefers-reduced-motion:reduce){#clx .hov{transition:none}}
</style>`;
const drawWindow = () => { setTimeout(clDraw); return CL_CSS + `<div class="tbx" id="clx"><div class="b0"></div><div class="stg"></div></div>`; };
