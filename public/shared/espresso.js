/* Espresso que cae al bajar: 40 cuadros de un video, dibujados en un canvas
   según cuánto se avanzó en la sección "Café calibrado, siempre".
   En escritorio la sección es sticky: el avance es el de la sección.
   En teléfono no es sticky: el avance es el paso de la imagen por la pantalla. */
(function () {
  var N = 40, cv = document.getElementById('espv');
  if (!cv) return;
  var cx = cv.getContext('2d'), fr = new Array(N), hero = document.getElementById('hero'),
      fig = cv.parentNode, stick = hero.querySelector('.stick'),
      reduce = matchMedia('(prefers-reduced-motion: reduce)').matches, cur = -1, want = 0, started = false;
  function load(i) {
    if (fr[i] !== undefined) return;
    fr[i] = null;
    var im = new Image();
    im.decoding = 'async';
    im.onload = function () { fr[i] = im; if (cur < 0 || i === want) draw(want, true); };
    im.src = '/img/espresso/e' + (i < 10 ? '0' : '') + i + '.webp';
  }
  function draw(i, force) {
    var k = i;
    while (k > 0 && !fr[k]) k--;
    if (!fr[k] || (k === cur && !force)) return;
    cur = k;
    cx.drawImage(fr[k], 0, 0, 600, 800);
  }
  function prog() {
    if (reduce) return 1;
    var r;
    if (getComputedStyle(stick).position === 'sticky') {
      r = hero.getBoundingClientRect();
      return Math.min(1, Math.max(0, -r.top / Math.max(1, r.height - innerHeight)));
    }
    r = fig.getBoundingClientRect();
    var c = r.top + r.height / 2;
    return Math.min(1, Math.max(0, (innerHeight * 0.95 - c) / (innerHeight * 0.65)));
  }
  var raf = 0;
  function tick() { raf = 0; want = Math.round(prog() * (N - 1)); draw(want); }
  function all() { if (started) return; started = true; for (var i = 0; i < N; i++) load(i); }
  addEventListener('scroll', function () { if (!raf) raf = requestAnimationFrame(tick); }, { passive: true });
  addEventListener('resize', tick);
  load(0); load(N - 1);
  if ('IntersectionObserver' in window) {
    new IntersectionObserver(function (es, o) { if (es[0].isIntersecting) { all(); o.disconnect(); } }, { rootMargin: '150% 0px' }).observe(hero);
  } else all();
  tick();
})();
