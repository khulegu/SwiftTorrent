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

// MARK: The menu bar above its picture, and Spotlight, which is drawn. The other pictures are photos of the app, in shots/.
const CLOUD = '<svg viewBox="102 252 877 516.4" width="25" height="15" fill="currentColor" aria-hidden="true"><circle cx="260.5" cy="540.7" r="158.5"/><circle cx="672.2" cy="604.3" r="127.6"/><circle cx="404.9" cy="397.7" r="145.8"/><circle cx="599.3" cy="418" r="123.5"/><circle cx="459.6" cy="642" r="126.5"/><circle cx="500" cy="520" r="110"/><circle cx="690" cy="500" r="46"/><path d="M725.4 403C745.7 396.8 776.5 400.1 818 431.2C886 482.2 953.6 452.5 979 431.2C980 478.8 963.2 579.4 887.8 601.3C857.5 610.1 827.1 609.4 799.7 603.9C730 591 670 421 725.4 403Z"/></svg>';
$('#bar').innerHTML = `${CLOUD}<span>↓ 11.5 MiB/s</span><span>Tue 29 Dec 09:41</span>`;
// Spotlight finds the names that have the typed words in them.
const SPOT = [['Sintel.2010.Remastered', 'Seeding, 1.1 GiB, Movies'], ['ubuntu-24.04.1-desktop-amd64', 'Seeding, 5.9 GiB, Linux'], ['debian-12.5.0-amd64-DVD-1', 'Seeding, 3.7 GiB, Linux'], ['archlinux-2026.12.01-x86_64', 'Seeding, 1.2 GiB, Linux'], ['nixos-26.05-graphical-x86_64', 'Checking, 3.1 GiB, Linux'], ['Big.Buck.Bunny.2008', 'Stopped, 921.6 MiB, Movies'], ['Tears.of.Steel.2012', 'Downloading, 6.4 GiB, Movies'], ['SuperTuxKart-1.4-mac', 'Completed, 716.8 MiB, Games']];
$('#spot').innerHTML = `<div class="pg-box pg-spot"><label>${gI('find', 19)}<input value="linux" aria-label="Search the sample torrents, as in Spotlight" spellcheck="false" autocomplete="off"></label><div aria-live="polite"></div></div>`;
const spot = () => { const w = $('#spot input').value.toLowerCase().split(/\s+/).filter(Boolean), l = w.length ? SPOT.filter(t => w.every(x => t.join(' ').toLowerCase().includes(x))) : []; $('#spot label+div').innerHTML = l.slice(0, 4).map(([n, d], i) => `<div class="${i ? '' : 'on'}"><img src="icon.webp" alt="" width="30" height="30"><span><b>${n}</b><small>${d}</small></span></div>`).join('') || `<p>${w.length ? 'No torrent has that name. Try “sintel”.' : 'Try “sintel” or “linux”.'}</p>`; };
$('#spot input').addEventListener('input', spot); spot();
if (top != self) document.querySelectorAll('a[href^=http]').forEach(a => a.target = '_blank');
