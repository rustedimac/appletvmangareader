// Small progressive enhancements. The page reads fully without this file.
(function () {
  var root = document.documentElement;

  // Light / dark toggle. Follows the system until the reader picks one.
  var toggle = document.getElementById('theme-toggle');
  if (toggle) {
    toggle.hidden = false;
    toggle.addEventListener('click', function () {
      var current = root.getAttribute('data-theme') ||
        (window.matchMedia('(prefers-color-scheme: light)').matches ? 'light' : 'dark');
      var next = current === 'dark' ? 'light' : 'dark';
      root.setAttribute('data-theme', next);
      try { localStorage.setItem('theme', next); } catch (e) {}
    });
  }

  // Reader demo on the television.
  var demo = document.getElementById('demo');
  var controls = document.getElementById('demo-controls');
  if (!demo || !controls) return;
  controls.hidden = false;

  var spreads = [].slice.call(demo.querySelectorAll('.spread'));
  var count = document.getElementById('count');
  var left = document.getElementById('turn-left');
  var right = document.getElementById('turn-right');
  var strip = document.getElementById('strip');
  var auto = document.getElementById('auto');
  var index = 0;
  var timer = null;

  function show() {
    spreads.forEach(function (s, i) { s.hidden = i !== index; });
    var pages = spreads[index].getAttribute('data-pages');
    count.textContent = (pages.length > 1 ? 'Pages ' : 'Page ') + pages + ' of 5';
    var rtl = demo.getAttribute('data-dir') === 'rtl';
    var nextBtn = rtl ? left : right;
    var prevBtn = rtl ? right : left;
    nextBtn.setAttribute('aria-label', 'Next pages');
    prevBtn.setAttribute('aria-label', 'Previous pages');
    nextBtn.disabled = index === spreads.length - 1;
    prevBtn.disabled = index === 0;
  }
  function step(by) {
    index = Math.max(0, Math.min(spreads.length - 1, index + by));
    show();
  }
  function press(group, attr, value) {
    [].forEach.call(group.querySelectorAll('button'), function (b) {
      b.setAttribute('aria-pressed', String(b.getAttribute(attr) === value));
    });
  }
  function stopAuto() {
    if (timer) { cancelAnimationFrame(timer); timer = null; }
    auto.setAttribute('aria-pressed', 'false');
    auto.textContent = 'Start auto-scroll';
  }
  function runAuto() {
    strip.scrollTop += 0.6;
    if (strip.scrollTop + strip.clientHeight >= strip.scrollHeight - 1) { stopAuto(); return; }
    timer = requestAnimationFrame(runAuto);
  }

  controls.addEventListener('click', function (e) {
    var b = e.target.closest('button');
    if (!b) return;
    if (b.hasAttribute('data-mode')) {
      var mode = b.getAttribute('data-mode');
      demo.setAttribute('data-mode', mode);
      press(b.parentNode, 'data-mode', mode);
      strip.tabIndex = mode === 'vertical' ? 0 : -1;
      if (mode !== 'vertical') stopAuto();
    } else if (b.hasAttribute('data-dir')) {
      var dir = b.getAttribute('data-dir');
      demo.setAttribute('data-dir', dir);
      press(b.parentNode, 'data-dir', dir);
      show();
    } else if (b === left || b === right) {
      var rtl = demo.getAttribute('data-dir') === 'rtl';
      step((b === left) === rtl ? 1 : -1);
    } else if (b === auto) {
      if (timer) { stopAuto(); return; }
      if (strip.scrollTop + strip.clientHeight >= strip.scrollHeight - 1) strip.scrollTop = 0;
      auto.setAttribute('aria-pressed', 'true');
      auto.textContent = 'Stop auto-scroll';
      timer = requestAnimationFrame(runAuto);
    }
  });

  // Arrow keys turn pages while the demo controls have focus.
  controls.addEventListener('keydown', function (e) {
    if (demo.getAttribute('data-mode') !== 'paged') return;
    if (e.key !== 'ArrowLeft' && e.key !== 'ArrowRight') return;
    var rtl = demo.getAttribute('data-dir') === 'rtl';
    step((e.key === 'ArrowLeft') === rtl ? 1 : -1);
    e.preventDefault();
  });

  show();
})();
