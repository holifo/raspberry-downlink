/* The antenna rotator (docs/rotator.md); the same file in Raspberry-SatWX and Raspberry-Downlink.
 *
 * #rot-live  (Views/rotator_live.html, on the Passes page): polls /rotator/live while the rotator
 *            follows, points at or has just finished a pass, and draws the sky: the pass's track,
 *            where the satellite is and where the antenna points.
 * #rot-admin (Views/Admin/rotator.html): polls /admin/rotator?json=status, draws the antenna on the
 *            sky, and sends Point / Stop / Park (POST act=goto|stop|park with the page's token).
 *            A click on the sky fills in the azimuth and elevation.
 * Texts come from the elements' data-t-* attributes. */
(function () {
  'use strict';
  var NS = 'http://www.w3.org/2000/svg';
  var R = 100;                                   // sky radius in the SVG's units (viewBox -120..120)

  function el(name, attrs, parent) {
    var e = document.createElementNS(NS, name);
    Object.keys(attrs || {}).forEach(function (k) { e.setAttribute(k, attrs[k]); });
    if (parent) { parent.appendChild(e); }
    return e;
  }
  function xy(az, elev) {                        // north up, east right, horizon at R, zenith at 0
    var r = R * (90 - Math.max(0, Math.min(90, elev))) / 90;
    var a = az * Math.PI / 180;
    return [r * Math.sin(a), -r * Math.cos(a)];
  }
  function t(box, key, def) {
    var v = box.getAttribute('data-t-' + key);
    return v === null ? def : v;
  }
  function fill(s, map) {
    return String(s).replace(/\{(\w+)\}/g, function (m, k) { return map[k] === undefined ? m : map[k]; });
  }
  function deg(v) { return (v === undefined || v === null) ? '–' : (Math.round(v * 10) / 10).toFixed(1) + '°'; }

  // the sky plot: rings at 0/30/60°, N E S W, then the track and the two markers (kept for updates)
  function sky(svg) {
    svg.setAttribute('viewBox', '-120 -120 240 240');
    var g = el('g', { 'class': 'rot-grid' }, svg);
    [0, 30, 60].forEach(function (e) { el('circle', { r: R * (90 - e) / 90 }, g); });
    el('line', { x1: -R, y1: 0, x2: R, y2: 0 }, g);
    el('line', { x1: 0, y1: -R, x2: 0, y2: R }, g);
    [['N', 0, -R - 9], ['E', R + 9, 0], ['S', 0, R + 9], ['W', -R - 9, 0]].forEach(function (d) {
      var tx = el('text', { x: d[1], y: d[2], 'class': 'rot-card' }, g);
      tx.textContent = d[0];
    });
    var s = {
      track: el('polyline', { 'class': 'rot-track', points: '' }, svg),
      beam: el('line', { 'class': 'rot-beam', x1: 0, y1: 0, x2: 0, y2: 0 }, svg),
      target: el('circle', { 'class': 'rot-sat', r: 6 }, svg),
      ant: el('circle', { 'class': 'rot-ant', r: 7 }, svg)
    };
    s.target.style.display = s.ant.style.display = s.beam.style.display = 'none';
    return s;
  }
  function draw(s, d) {
    var pts = (d.track || []).map(function (p) { return xy(p[0], p[1]).map(function (v) { return v.toFixed(1); }).join(','); });
    s.track.setAttribute('points', pts.join(' '));
    if (d.taz !== undefined && d.taz !== null) {
      var p = xy(d.taz, d.tel);
      s.target.setAttribute('cx', p[0]); s.target.setAttribute('cy', p[1]);
      s.target.style.display = '';
    } else { s.target.style.display = 'none'; }
    if (d.az !== undefined && d.az !== null) {
      var q = xy(d.az, d.el);
      s.ant.setAttribute('cx', q[0]); s.ant.setAttribute('cy', q[1]);
      s.beam.setAttribute('x2', q[0]); s.beam.setAttribute('y2', q[1]);
      s.ant.style.display = s.beam.style.display = '';
    } else { s.ant.style.display = s.beam.style.display = 'none'; }
  }

  var NAMES = { satwx: 'Raspberry-SatWX', downlink: 'Raspberry-Downlink' };
  function stateText(box, d) {
    var map = { sat: d.sat || '', project: NAMES[(d.by || {}).project] || (d.by || {}).project || '' };
    if (d.state === 'clash') { map.sat = (d.by || {}).sat || ''; }
    var line = fill(t(box, 'st-' + d.state, d.state || ''), map);
    if (d.why === 'no_connection') { line += ' · ' + t(box, 'noconn-short', 'no answer from rotctld'); }
    if (d.mode === 'flip' || d.mode === 'jump') { line += ' · ' + t(box, 'mode-' + d.mode, d.mode); }
    return line;
  }
  function poll(url, every, cb) {
    var timer = null;
    function run() {
      timer = null;
      if (document.hidden) { timer = setTimeout(run, every); return; }
      fetch(url, { credentials: 'same-origin', cache: 'no-store' })
        .then(function (r) { return r.ok ? r.json() : null; })
        .then(function (d) { cb(d); }, function (e) { console.warn('rotator:', e); cb(null); })
        .then(function () { timer = setTimeout(run, every); });
    }
    run();
    return function () { if (timer) { clearTimeout(timer); timer = null; } run(); };
  }

  // ---- the live box on the Passes page
  var live = document.getElementById('rot-live');
  if (live) {
    var ls = sky(live.querySelector('svg'));
    var q = function (sel) { return live.querySelector(sel); };
    poll('/rotator/live', 3000, function (d) {
      if (!d || !d.state) { live.hidden = true; return; }
      live.hidden = false;
      live.classList.toggle('is-on', d.state === 'tracking' || d.state === 'pointing');
      q('.rot-state').textContent = stateText(live, d);
      q('.rot-a').textContent = deg(d.az) + ' / ' + deg(d.el);
      q('.rot-t').textContent = (d.taz !== undefined && d.taz !== null) ? deg(d.taz) + ' / ' + deg(d.tel) : '–';
      q('.rot-trow').hidden = d.state === 'clash' || d.taz === undefined || d.taz === null;
      draw(ls, d);
    });
  }

  // ---- Admin > Rotator
  var adm = document.getElementById('rot-admin');
  if (adm) {
    var svg = adm.querySelector('svg');
    var as = sky(svg);
    var form = document.getElementById('rot-form');
    var msg = document.getElementById('rot-msg');
    var conn = document.getElementById('rot-conn');
    var a = function (sel) { return adm.querySelector(sel); };
    var addr = adm.getAttribute('data-addr') || '';
    var refresh = poll('/admin/rotator?json=status', 2000, function (d) {
      if (!d) { conn.textContent = t(adm, 'fail', 'Could not reach the station\'s rotator tool.'); conn.className = 'rot-conn is-bad'; return; }
      conn.textContent = fill(d.connected ? t(adm, 'conn', 'Connected to rotctld at {addr}') : t(adm, 'noconn', 'No answer from rotctld at {addr}'), { addr: addr });
      conn.className = 'rot-conn ' + (d.connected ? 'is-ok' : 'is-bad');
      var last = d.last || {};
      var busy = !!d.tracking;
      var show = { az: d.az, el: d.el, track: busy ? last.track : [], taz: busy ? last.taz : null, tel: busy ? last.tel : null };
      draw(as, show);
      a('.rot-a').textContent = deg(d.az) + ' / ' + deg(d.el);
      var st = a('.rot-state');
      st.textContent = last.state ? stateText(adm, last) : '';
      st.hidden = !busy && !(last.state && Date.now() / 1000 - (last.updated || 0) < 600);
      form.classList.toggle('is-busy', busy);
    });
    function send(act, extra) {
      var body = new URLSearchParams(new FormData(form));
      body.set('act', act);
      Object.keys(extra || {}).forEach(function (k) { body.set(k, extra[k]); });
      msg.textContent = '…'; msg.className = 'rot-msg';
      fetch('/admin/rotator', { method: 'POST', credentials: 'same-origin', body: body })
        .then(function (r) { return r.json(); })
        .then(function (d) {
          var ok = d && d.ok;
          msg.textContent = ok ? t(adm, 'r-ok', 'Sent.') : t(adm, 'r-' + ((d && d.error) || 'fail'), t(adm, 'r-fail', 'Failed.'));
          msg.className = 'rot-msg ' + (ok ? 'is-ok' : 'is-bad');
          refresh();
        }, function () { msg.textContent = t(adm, 'r-fail', 'Failed.'); msg.className = 'rot-msg is-bad'; });
    }
    form.addEventListener('submit', function (e) {
      e.preventDefault();
      send('goto', { az: form.elements.az.value, el: form.elements.el.value });
    });
    a('.rot-stop').addEventListener('click', function () { send('stop'); });
    a('.rot-park').addEventListener('click', function () { send('park'); });
    svg.addEventListener('click', function (e) {
      var pt = svg.createSVGPoint();
      pt.x = e.clientX; pt.y = e.clientY;
      var p = pt.matrixTransform(svg.getScreenCTM().inverse());
      var r = Math.sqrt(p.x * p.x + p.y * p.y);
      if (r > R) { return; }
      form.elements.az.value = Math.round(((Math.atan2(p.x, -p.y) * 180 / Math.PI) + 360) % 360);
      form.elements.el.value = Math.round(90 - r / R * 90);
    });
  }
})();
