// The window that works. It comes from the drawings in window.js. The other pictures are in shots/.
const system = matchMedia('(prefers-color-scheme:dark)'), $ = s => document.querySelector(s), root = $('#clx'), stage = root.querySelector('.stg');
document.querySelector('link[href="page.css"]').insertAdjacentHTML('beforebegin', CL_CSS);   // before the page's own styles, which change a few things
const look = () => { CL.dark = MODE ? MODE == 'dark' : system.matches; clDraw(); };
if (MODE) document.querySelectorAll('source[srcset*=dark]').forEach(s => s.media = MODE == 'dark' ? 'all' : 'not all');
// As wide as the page lets it. On a phone only the list shows, larger, without the sidebar.
clFit = () => {
  const w = stage.clientWidth, phone = w < 620, wide = phone ? 470 : Math.max(w, CL.look == 'max' ? 1210 : 1040), k = w / wide, c = root.querySelector('.sc'); if (!c) return;
  const want = phone ? wide + CL_SB : wide; root.classList.toggle('phone', phone);
  if (CL.w != want) { CL.w = want; return clDraw(); }
  c.style.width = wide + 'px'; c.style.transform = `scale(${k})`; stage.style.height = root.querySelector('.win').offsetHeight * k + 'px';
};
Object.assign(CL, CL0()); look(); system.addEventListener('change', look); new ResizeObserver(() => clFit()).observe(stage);

// The command for Homebrew. It isn't on the page before the first release.
$('.pg-copy')?.addEventListener('click', async e => {
  const b = e.currentTarget; let done = 'Copied';
  try { await navigator.clipboard.writeText($('.pg-brew code').textContent); } catch { getSelection().selectAllChildren($('.pg-brew code')); done = 'Press ⌘C'; }
  b.textContent = done; setTimeout(() => b.textContent = 'Copy', 2000);
});
// The end of the long name turns grey when it comes into view.
new IntersectionObserver((l, o) => l.forEach(x => { if (x.isIntersecting) { x.target.classList.add('quiet'); o.disconnect(); } }), { threshold: 1, rootMargin: '0px 0px -15% 0px' }).observe($('.pg-name'));
if (top != self) document.querySelectorAll('a[href^=http]').forEach(a => a.target = '_blank');
