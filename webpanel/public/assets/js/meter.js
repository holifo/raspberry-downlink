/* Admin > Interference (Views/Admin/meter.html, v1.22.0): starts and stops the interference meter and
 * shows live/noise-meter.json once a second: the band's steady lines as one number, its last two
 * minutes, the band's spectrum and the line in each satellite's channel. With the sound on, the tone
 * falls with the number, so the phone can stay in a pocket. Texts: data-t-* of #im. */
(function () {
  'use strict';
  var box = document.getElementById('im');
  if (!box) { return; }
  var FULL = 40;                                  // dB at the end of the bar and of the drawings
  var $ = function (s) { return box.querySelector(s); };
  var form = document.getElementById('im-form'), msg = document.getElementById('im-msg');
  var card = document.getElementById('im-card'), table = document.getElementById('im-table');
  var sound = document.getElementById('im-sound');
  var hist = [], run = 0, max = 0, floor0 = null, lastT = 0, timer = 0, asked = 0, wake = null, audio = null;

  function t(k, map) {
    return String(box.getAttribute('data-t-' + k.replace(/_/g, '-')) || '').replace(/\{(\w+)\}/g, function (m, x) {
      return map && map[x] !== undefined ? map[x] : m;
    });
  }
  function say(text, cls) { msg.textContent = text || ''; msg.className = 'im-msg' + (cls ? ' ' + cls : ''); }
  function clock(s) { s = Math.max(0, Math.round(s)); return Math.floor(s / 60) + ':' + ('0' + s % 60).slice(-2); }
  function area(path, vals, w, h, slots) {        // a filled line; slots: where the newest sits at the right
    if (!vals.length) { path.setAttribute('d', ''); return; }
    var n = slots || vals.length, x0 = n - vals.length;
    var p = vals.map(function (v, i) {
      return ((x0 + i) * w / (n - 1)).toFixed(1) + ' ' + (h - Math.min(1, Math.max(0, v / FULL)) * (h - 2)).toFixed(1);
    });
    path.setAttribute('d', 'M' + p[0].split(' ')[0] + ' ' + h + 'L' + p.join('L') + 'L' + w + ' ' + h + 'Z');
  }
  function buttons(on) {
    $('.im-stop').hidden = !on;
    box.querySelectorAll('.im-start').forEach(function (b) { b.disabled = on; });
  }

  // the tone: 200 Hz for no lines up to 1600 Hz; only while the meter runs
  function tone(level) {
    if (!sound.checked || level === null) {
      if (audio) { audio.g.gain.setTargetAtTime(0, audio.c.currentTime, 0.05); }
      return;
    }
    if (!audio) {
      var C = window.AudioContext || window.webkitAudioContext;
      if (!C) { return; }
      var c = new C(), o = c.createOscillator(), g = c.createGain();
      g.gain.value = 0; o.connect(g); g.connect(c.destination); o.start();
      audio = { c: c, o: o, g: g };
    }
    audio.c.resume();
    audio.o.frequency.setTargetAtTime(200 * Math.pow(2, 3 * Math.min(1, level / FULL)), audio.c.currentTime, 0.05);
    audio.g.gain.setTargetAtTime(0.12, audio.c.currentTime, 0.05);
  }
  function stayOn(on) {                           // the phone's screen, while it measures
    if (on && !wake && navigator.wakeLock && document.visibilityState === 'visible') {
      wake = navigator.wakeLock.request('screen').catch(function () { wake = null; });
    } else if (!on && wake) {
      Promise.resolve(wake).then(function (w) { if (w) { w.release(); } });
      wake = null;
    }
  }

  function show(d) {
    if (d.started !== run) { run = d.started; hist = []; max = 0; floor0 = null; lastT = 0; }
    if (d.t === lastT) { return; }
    lastT = d.t;
    hist.push(d.level);
    if (hist.length > 120) { hist.shift(); }
    max = Math.max(max, d.level);
    if (floor0 === null) { floor0 = d.floor; }
    card.hidden = false;
    var cls = d.level < 3 ? 'none' : (d.level < 12 ? 'some' : 'strong');
    card.className = 'im-card is-' + cls;
    $('.im-band').textContent = d.band === '2m' ? '2 m' : '70 cm';
    $('.im-n').textContent = Math.round(d.level);
    $('.im-meter i').style.width = Math.min(100, d.level / FULL * 100) + '%';
    $('.im-word').textContent = t(cls);
    $('.im-max').textContent = t('max', { n: Math.round(max) });
    $('.im-lines').textContent = t('lines', { n: d.lines });
    var df = Math.round((d.floor - floor0) * 10) / 10;
    $('.im-floor').textContent = t('floor', { n: (df > 0 ? '+' : '') + df.toFixed(1) });
    area($('.im-hist path'), hist, 300, 80, 120);
    area($('.im-spec path'), d.spec || [], 400, 80);
    $('.im-lo').textContent = d.lo.toFixed(2) + ' MHz';
    $('.im-hi').textContent = d.hi.toFixed(2) + ' MHz';
    tone(d.level);
    near(d.near || []);
  }
  function near(list) {
    list.forEach(function (n) {
      var key = n[0] + ' ' + n[1].toFixed(3), row = null;
      table.querySelectorAll('tbody tr').forEach(function (r) { if (r.getAttribute('data-k') === key) { row = r; } });
      if (!row) {
        var none = table.querySelector('.im-empty');
        if (none) { none.remove(); }
        row = table.tBodies[0].insertRow();
        row.setAttribute('data-k', key);
        [n[0], n[1].toFixed(3), '–', ''].forEach(function (v, i) { var c = row.insertCell(); c.textContent = v; if (i) { c.className = 'num'; } });
        row.cells[3].className = 'num im-now';
      }
      var cell = row.querySelector('.im-now');
      cell.textContent = Math.round(n[2]) + ' dB';
      cell.classList.toggle('is-bad', n[2] >= 15);
    });
  }

  function poll() {
    clearTimeout(timer);
    fetch('/admin/meter?json=live', { cache: 'no-store', credentials: 'same-origin' }).then(function (r) { return r.json(); }).then(function (d) {
      var on = d.state === 'on' || d.state === 'waiting';
      buttons(on);
      stayOn(on);
      if (on) {
        if (d.state === 'on') {
          show(d);
          say(t(d.pass ? 'left_pass' : 'left', { t: clock(d.ends - d.now), pass: d.pass }));
        } else { say(t('waiting')); }
        timer = setTimeout(poll, 1000);
      } else {
        tone(null);
        if (asked || run) { say(t('w_' + (d.why || 'error')), d.why === 'error' || d.why === 'busy' ? 'is-bad' : ''); }
      }
    }).catch(function (e) { console.warn('interference meter', e); tone(null); timer = setTimeout(poll, 3000); });
  }
  function post(act, band) {
    var f = new FormData(form);
    f.append('act', act);
    if (band) { f.append('band', band); }
    return fetch('/admin/meter', { method: 'POST', body: f, credentials: 'same-origin' }).then(function (r) { return r.json(); });
  }
  box.querySelectorAll('.im-start').forEach(function (b) {
    b.addEventListener('click', function () {
      asked = 1;
      buttons(true);
      say(t('waiting'));
      if (sound.checked) { tone(0); }              // phones allow sound only from a tap
      post('start', b.getAttribute('data-band')).then(function (d) {
        if (d.ok) { poll(); return; }
        buttons(false);
        tone(null);
        say(t('e_' + d.error, { pass: d.pass || '' }) || t('e_fail'), 'is-bad');
      }).catch(function () { buttons(false); tone(null); say(t('e_fail'), 'is-bad'); });
    });
  });
  $('.im-stop').addEventListener('click', function () { post('stop').then(poll, poll); });
  sound.addEventListener('change', function () { tone(!$('.im-stop').hidden && hist.length ? hist[hist.length - 1] : null); });
  document.addEventListener('visibilitychange', function () {
    if (document.visibilityState === 'visible') { wake = null; poll(); }
  });
  poll();
}());
