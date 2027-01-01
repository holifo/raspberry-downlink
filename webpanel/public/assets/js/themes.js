// Colour themes (the same file in Raspberry-Downlink, Raspberry-SatWX and Raspberry-AeroLink; the colours are in
// css/themes.css). Load it in <head> without defer, so the page never flashes in the wrong colours:
//   <script src=".../themes.js" data-key="sw1-theme"></script>
// data-key names this browser's saved choice: auto (none saved), light, dark or a theme's id.
// The menu goes into <div id="theme-menu" data-label="Theme" data-auto="As the device" data-light="Light"
// data-dark="Dark"></div>. After a change the document gets a "themechange" event.
(function () {
  'use strict';
  var KEY = (document.currentScript && document.currentScript.getAttribute('data-key')) || 'theme';
  // id, name, light or dark underneath, swatch: page, text or brand, second colour; the top bar's colour
  var THEMES = [
    ['solarized', 'Solarized Light', 'light', '#fdf6e3', '#1b6ca8', '#b58900', '#073642'],
    ['nord', 'Nord', 'dark', '#2e3440', '#88c0d0', '#a3be8c', '#242933'],
    ['dracula', 'Dracula', 'dark', '#282a36', '#bd93f9', '#ff79c6', '#1e1f29'],
    ['gruvbox', 'Gruvbox', 'dark', '#282828', '#fe9a3c', '#b8bb26', '#1d2021'],
    ['neon', 'Neon (OLED)', 'dark', '#000000', '#00e5ff', '#ff3df0', '#000000']
  ];
  var root = document.documentElement;
  var media = window.matchMedia ? window.matchMedia('(prefers-color-scheme: dark)') : null;

  function find(id) { for (var i = 0; i < THEMES.length; i++) { if (THEMES[i][0] === id) { return THEMES[i]; } } return null; }
  function saved() {
    var v = null;
    try { v = localStorage.getItem(KEY); } catch (e) {}
    return v === 'light' || v === 'dark' || find(v) ? v : 'auto';
  }
  function apply(v) {
    var t = find(v);
    root.setAttribute('data-theme', t ? t[2] : (v === 'auto' ? (media && media.matches ? 'dark' : 'light') : v));
    if (t) { root.setAttribute('data-palette', t[0]); } else { root.removeAttribute('data-palette'); }
    var bar = document.querySelector('meta[name="theme-color"]');
    if (bar) {
      if (!bar.getAttribute('data-own')) { bar.setAttribute('data-own', bar.content); }
      bar.content = t ? t[6] : bar.getAttribute('data-own');
    }
  }
  function changed() {
    var e;
    try { e = new Event('themechange'); } catch (x) { e = document.createEvent('Event'); e.initEvent('themechange', true, false); }
    document.dispatchEvent(e);
  }
  apply(saved());

  function swatch(a, b, c) {
    var s = document.createElement('span');
    s.className = 'theme-sw';
    s.setAttribute('aria-hidden', 'true');
    [a, b, c].forEach(function (x) { var i = document.createElement('i'); i.style.background = x; s.appendChild(i); });
    return s;
  }
  function menu() {
    apply(saved());                                   // the <meta> is there now
    var tab = document.querySelector('.subnav a.active');   // the open tab, when the row of tabs scrolls
    if (tab && tab.parentNode.scrollWidth > tab.parentNode.clientWidth) { tab.parentNode.scrollLeft = tab.offsetLeft - tab.parentNode.offsetLeft - 30; }
    var box = document.getElementById('theme-menu');
    if (!box) { return; }
    var word = function (k, d) { return box.getAttribute('data-' + k) || d; };
    var list = [['auto', word('auto', 'As the device'), '', '#ffffff', '#8a96a3', '#0f1724'],
                ['light', word('light', 'Light'), '', '#ffffff', '#2563c9', '#e09a12'],
                ['dark', word('dark', 'Dark'), '', '#0f1724', '#5b9cf5', '#f2b33d']].concat(THEMES);
    box.className += ' dropdown theme-menu';
    var btn = document.createElement('button');
    btn.type = 'button';
    btn.id = 'theme-toggle';
    btn.className = 'btn btn-sm btn-outline-light';
    btn.setAttribute('data-toggle', 'dropdown');
    btn.setAttribute('aria-haspopup', 'true');
    btn.setAttribute('aria-expanded', 'false');
    btn.title = word('label', 'Theme');
    btn.setAttribute('aria-label', btn.title);
    btn.innerHTML = '<i class="fas fa-palette" aria-hidden="true"></i>';
    var m = document.createElement('div');
    m.className = 'dropdown-menu dropdown-menu-right';
    m.setAttribute('aria-labelledby', btn.id);
    function mark() {
      var now = saved();
      Array.prototype.forEach.call(m.querySelectorAll('[data-set-theme]'), function (b) {
        var on = b.getAttribute('data-set-theme') === now;
        b.classList.toggle('active', on);
        if (on) { b.setAttribute('aria-current', 'true'); } else { b.removeAttribute('aria-current'); }
      });
    }
    list.forEach(function (t, n) {
      if (n === 3) { var d = document.createElement('div'); d.className = 'dropdown-divider'; m.appendChild(d); }
      var b = document.createElement('button');
      b.type = 'button';
      b.className = 'dropdown-item';
      b.setAttribute('data-set-theme', t[0]);
      b.appendChild(swatch(t[3], t[4], t[5]));
      var s = document.createElement('span');
      s.textContent = t[1];
      b.appendChild(s);
      b.addEventListener('click', function () {
        try { if (t[0] === 'auto') { localStorage.removeItem(KEY); } else { localStorage.setItem(KEY, t[0]); } } catch (e) {}
        apply(t[0]);
        mark();
        changed();
      });
      m.appendChild(b);
    });
    box.appendChild(btn);
    box.appendChild(m);
    mark();
  }
  if (document.readyState === 'loading') { document.addEventListener('DOMContentLoaded', menu); } else { menu(); }
  // the device goes from light to dark, or another tab changed the theme
  function again() { apply(saved()); changed(); }
  if (media) { if (media.addEventListener) { media.addEventListener('change', again); } else if (media.addListener) { media.addListener(again); } }
  window.addEventListener('storage', function (e) { if (e.key === KEY) { again(); } });
})();
