/* Motion and star field from Dot's approved orbital entrance. */
(() => {
  const root = document.getElementById('pa-orbit');
  const canvas = document.getElementById('pa-stars');
  const cube = document.getElementById('pa-cube');
  const motion = document.getElementById('pa-motion');
  const initialize = document.getElementById('pa-init');
  if (!root || !canvas || !cube || !motion || !initialize) return;

  let paused = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const setPause = value => {
    paused = value;
    cube.classList.toggle('paused', paused);
    cube.style.animationPlayState = paused ? 'paused' : 'running';
    motion.setAttribute('aria-pressed', String(paused));
    const i18n = window.AcademyI18n;
    if (i18n) i18n.setStatus(motion, () => i18n.t(paused ? 'orbit_resume' : 'orbit_pause'));
    else motion.textContent = paused ? 'Nastavi rotaciju' : 'Pauziraj rotaciju';
  };
  setPause(paused);
  motion.addEventListener('click', () => setPause(!paused));

  function draw() {
    const r = root.getBoundingClientRect();
    if (!r.width || !r.height) return;
    const d = Math.min(window.devicePixelRatio || 1, 2);
    canvas.width = r.width * d;
    canvas.height = r.height * d;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    ctx.scale(d, d);
    let seed = 417;
    const rand = () => { seed = (seed * 1664525 + 1013904223) >>> 0; return seed / 4294967296; };
    ctx.fillStyle = '#080a0b';
    ctx.fillRect(0, 0, r.width, r.height);
    for (let i = 0; i < 170; i++) {
      const x = rand() * r.width, y = rand() * r.height, s = 0.35 + rand() * 1.15;
      ctx.fillStyle = 'rgba(182,218,196,' + (0.15 + rand() * .50) + ')';
      ctx.fillRect(x, y, s, s);
    }
    const g = ctx.createRadialGradient(r.width * .71, r.height * .48, 0,
      r.width * .71, r.height * .48, r.width * .5);
    g.addColorStop(0, 'rgba(42,100,64,.22)');
    g.addColorStop(.55, 'rgba(17,71,43,.07)');
    g.addColorStop(1, 'rgba(0,0,0,0)');
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, r.width, r.height);
  }
  draw();
  const observer = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(draw);
  if (observer) observer.observe(root);
  initialize.addEventListener('click', () => {
    setPause(true);
    if (observer) observer.disconnect();
  });
})();
