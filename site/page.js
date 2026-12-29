// The window that works, what you can try in it, and the small pictures. Everything comes from the drawings in window.js.
const system = matchMedia('(prefers-color-scheme:dark)'), $ = s => document.querySelector(s), root = $('#clx'), stage = root.querySelector('.stg');
document.querySelector('link[href="page.css"]').insertAdjacentHTML('beforebegin', CL_CSS);   // before the page's own styles, which change a few things
const look = () => { CL.dark = MODE ? MODE == 'dark' : system.matches; document.querySelectorAll('.pg-pic').forEach(p => p.classList.toggle('dark', CL.dark)); clDraw(); };
if (MODE) document.querySelectorAll('source').forEach(s => s.media = MODE == 'dark' ? 'all' : 'not all');
// As wide as the page lets it. On a phone only the list shows, larger, without the sidebar.
clFit = () => {
  const w = stage.clientWidth, phone = w < 620, wide = phone ? 470 : Math.max(w, CL.look == 'max' ? 1210 : 1040), k = w / wide, c = root.querySelector('.sc'); if (!c) return;
  const want = phone ? wide + CL_SB : wide; root.classList.toggle('phone', phone);
  if (CL.w != want) { CL.w = want; return clDraw(); }
  c.style.width = wide + 'px'; c.style.transform = `scale(${k})`; stage.style.height = root.querySelector('.win').offsetHeight * k + 'px';
};
// [name, what it does to the window, what to say]
const TRY = [
  ['Minimal', () => {}, 'Long names and few columns. The state is in the progress bar.'],
  ['Expanded', () => { CL.look = 'max'; }, 'A column for every number, as in qBittorrent.'],
  ['Posters', () => { CL.exp = true; CL.view = 'wall'; }, 'An experiment: films, shows and games with their covers. Off until you want it.'],
  ['Groups', () => { CL.by = 'Status'; }, 'By status, category, tracker or date, as in Finder.'],
  ['Undo', () => { CL.pick = new Set([2]); clRemove(); }, 'Removed the wrong one? Take it back within ten seconds.']];
function tryIt(i) {
  Object.assign(CL, CL0()); TRY[i][1](); clDraw(); $('.pg-try p').textContent = TRY[i][2];
  $('.pg-try span').innerHTML = TRY.map(([n], k) => `<button aria-pressed="${k == i}" onclick="tryIt(${k})">${n}</button>`).join('');
}
look(); tryIt(0); system.addEventListener('change', look); new ResizeObserver(() => clFit()).observe(stage);

// MARK: The small pictures
const ST_K = { mac: '<rect x="1.5" y="6" width="13" height="4.5" rx="1.3"/><path d="M11 8.3h.01M12.7 8.3h.01"/>', nas: '<path d="M3 8l1.5-4.5h7L13 8M2.5 8h11v3h-11zM8 11v2.5M4 14h8M11 9.5h.01"/>', windows: '<rect x="2" y="2.5" width="12" height="8.5" rx="1.2"/><path d="M8 11v2.5M5 13.5h6M4.5 5.5h3M4.5 7.5h5"/>', linux: '<rect x="1.5" y="3" width="13" height="10" rx="1.5"/><path d="M4 6l1.8 1.5L4 9M7.5 9.5h2.5"/>' };
const kind = k => `<svg viewBox="0 0 16 16" width="20" height="20" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${ST_K[k]}</svg>`;
$('#move').innerHTML = `<div class="pg-box"><b>Move from qBittorrent?</b>${[['Torrents', '24, with progress'], ['Categories and tags', '3 with folders, 5 tags'], ['Settings', '6: port, queue, VPN…'], ['Search plugins', '4, need Python']].map(([a, b]) => `<label><input type="checkbox" checked><span>${a}</span><small>${b}</small></label>`).join('')}<p><i>Not Now</i><i class="pg-blue">Bring Them</i></p></div>`;
let at = 1; const SERVERS = [['mac', 'This Mac', '24 torrents'], ['nas', 'Home NAS', '118 torrents'], ['windows', 'Office PC', '7 torrents'], ['linux', 'Studio', '31 torrents']];
const servers = () => { $('#servers').innerHTML = `<div class="pg-box pg-menu">${SERVERS.map(([k, n, s], i) => `<button aria-pressed="${i == at}" onclick="at=${i};servers()"><i>${i == at ? '✓' : ''}</i>${kind(k)}<span>${n}<small>${s}</small></span><kbd>⌘${i + 1}</kbd></button>`).join('')}</div>`; }; servers();
const CLOUD = '<svg viewBox="102 252 877 516.4" width="25" height="15" fill="currentColor" aria-hidden="true"><circle cx="260.5" cy="540.7" r="158.5"/><circle cx="672.2" cy="604.3" r="127.6"/><circle cx="404.9" cy="397.7" r="145.8"/><circle cx="599.3" cy="418" r="123.5"/><circle cx="459.6" cy="642" r="126.5"/><circle cx="500" cy="520" r="110"/><circle cx="690" cy="500" r="46"/><path d="M725.4 403C745.7 396.8 776.5 400.1 818 431.2C886 482.2 953.6 452.5 979 431.2C980 478.8 963.2 579.4 887.8 601.3C857.5 610.1 827.1 609.4 799.7 603.9C730 591 670 421 725.4 403Z"/></svg>';
const MOVES = [['down', 'Tears.of.Steel.2012', 38, '↓ 8.6 MiB/s'], ['down', '0ad-0.27.0-macos-aarch64.dmg', 72, '↓ 2.9 MiB/s'], ['up', 'ubuntu-24.04.1-desktop-amd64.iso', 100, '↑ 2.2 MiB/s']];
let paused = false;
const bar = () => { $('#bar').innerHTML = `<div class="pg-bar">${CLOUD}<span>${paused ? 'Paused' : '↓ 11.5 MiB/s'}</span><span>Sun 27 Dec 09:41</span></div><div class="pg-box pg-drop"><div class="pg-sp"><b class="dn">↓</b>${paused ? '0 B/s' : '11.5 MiB/s'}<b class="up">↑</b>${paused ? '0 B/s' : '2.2 MiB/s'}<button aria-pressed="${paused}" onclick="paused=!paused;bar()">${paused ? 'Resume' : 'Pause'}</button></div>${MOVES.map(([k, n, p, v]) => `<div class="pg-mv"><span>${n}</span><small>${paused ? 'Paused' : v}</small><i class="${k}"><u style="width:${p}%"></u></i></div>`).join('')}</div>`; }; bar();
// Spotlight finds the names that have the typed words in them.
const SPOT = [['Sintel.2010.Remastered', 'Seeding, 1.1 GiB, Movies'], ['ubuntu-24.04.1-desktop-amd64', 'Seeding, 5.9 GiB, Linux'], ['debian-12.5.0-amd64-DVD-1', 'Seeding, 3.7 GiB, Linux'], ['Big.Buck.Bunny.2008', 'Stopped, 921.6 MiB, Movies'], ['Tears.of.Steel.2012', 'Downloading, 6.4 GiB, Movies'], ['SuperTuxKart-1.4-mac', 'Completed, 716.8 MiB, Games']];
$('#spot').innerHTML = `<div class="pg-box pg-spot"><label>${gI('find', 19)}<input value="linux" aria-label="Search the sample torrents, as in Spotlight" spellcheck="false" autocomplete="off"></label><div aria-live="polite"></div></div>`;
const spot = () => { const w = $('#spot input').value.toLowerCase().split(/\s+/).filter(Boolean), l = w.length ? SPOT.filter(t => w.every(x => t.join(' ').toLowerCase().includes(x))) : []; $('#spot label+div').innerHTML = l.slice(0, 3).map(([n, d], i) => `<div class="${i ? '' : 'on'}"><img src="icon.webp" alt="" width="30" height="30"><span><b>${n}</b><small>${d}</small></span></div>`).join('') || `<p>${w.length ? 'No torrent has that name. Try “sintel”.' : 'Try “sintel” or “linux”.'}</p>`; };
$('#spot input').addEventListener('input', spot); spot();
$('#space').innerHTML = `<div class="pg-box pg-look"><div class="pg-hd">${fIcon(false, 48)}<span><b>Sintel.2010.1080p.BluRay</b><small>2.4 GiB, 5 files</small></span></div>${[['video', 'Sintel.2010.1080p.mkv', '2.2 GiB'], ['audio', 'Soundtrack.flac', '211.4 MiB'], ['image', 'Poster.jpg', '819.2 KiB'], ['subs', 'Sintel.en.srt', '29.7 KiB'], ['text', 'Sintel.nfo', '4.1 KiB']].map(([k, n, s]) => `<div class="pg-rw"><img src="files/tile-${k}.png" alt="" width="18" height="18"><span>${n}</span><small>${s}</small></div>`).join('')}</div><kbd class="pg-key">Space</kbd>`;
if (top != self) document.querySelectorAll('a[href^=http]').forEach(a => a.target = '_blank');
