// Home tab (v2.15.0): the station status from /log/stats (every 15 s, not while the tab is
// hidden) and the next pass's countdown (every second). Texts come from the data-t-* attributes.
(function () {
  var root = document.getElementById('home');
  if (!root) { return; }
  function t(k, map) {
    var s = root.getAttribute('data-t-' + k) || '';
    Object.keys(map || {}).forEach(function (m) { s = s.split('{' + m + '}').join(map[m]); });
    return s;
  }

  var tr = window.tr || function (k, d) { return d; };
  var U = { d: tr('unit_d_short', 'd'), h: tr('unit_h', 'h'), min: tr('unit_min', 'min') };

  // countdown: "in 23 min", "now · 4 min left" with the bar while it is on
  var next = document.querySelector('.hm-next');
  var count = document.getElementById('hm-count');
  var bar = document.getElementById('hm-bar');
  function span(sec) {
    sec = Math.max(0, Math.round(sec));
    var d = Math.floor(sec / 86400), h = Math.floor(sec % 86400 / 3600), m = Math.floor(sec % 3600 / 60), s = sec % 60;
    if (d) { return d + ' ' + U.d + ' ' + h + ' ' + U.h; }
    if (h) { return h + ' ' + U.h + ' ' + (m < 10 ? '0' : '') + m + ' ' + U.min; }
    if (m >= 10) { return m + ' ' + U.min; }
    return m + ':' + (s < 10 ? '0' : '') + s;
  }
  function tick() {
    if (!next) { return; }
    var now = Date.now() / 1000, a = +next.getAttribute('data-start'), b = +next.getAttribute('data-end');
    if (now < a) {
      next.classList.remove('is-live');
      count.textContent = t('in', { t: span(a - now) });
    } else if (now < b) {
      next.classList.add('is-live');
      count.textContent = t('left', { t: span(b - now) });
      bar.style.width = Math.min(100, (now - a) / (b - a) * 100).toFixed(1) + '%';
    } else {
      count.textContent = t('now');
      next.classList.remove('is-live');
    }
  }
  tick();
  setInterval(tick, 1000);

  // station status
  var box = document.getElementById('hm-status');
  var title = document.getElementById('hm-status-title');
  var line = document.getElementById('hm-status-line');
  var pill = document.getElementById('hm-status-pill');
  var pills = document.getElementById('hm-pills');
  var pillText = pill.textContent, pillHref = pill.getAttribute('href');
  function days(sec) {
    var d = Math.floor(sec / 86400), h = Math.floor(sec % 86400 / 3600);
    return d ? d + ' ' + U.d + ' ' + h + ' ' + U.h : h + ' ' + U.h;
  }
  function show(s) {
    var state = 'ok', head = t('ok'), bits = [];
    var sdrs = s.sdrs || null;
    var missing = sdrs ? sdrs.filter(function (d) { return !d.present; }) : [];
    if (sdrs) {
      bits.push(t('sdrs', { n: sdrs.length - missing.length }));
    } else if (s.sdr) {
      bits.push(t('sdr-one') + ' (' + s.sdr + ')');
    }
    if (s.temp != null) { bits.push(Math.round(s.temp) + ' °C'); }
    var disk = s.disk_total ? Math.round(s.disk_used / s.disk_total * 100) : null;
    if (disk != null) { bits.push(t('disk', { p: disk })); }
    if (s.uptime) { bits.push(t('up', { d: days(s.uptime) })); }
    if ((!sdrs && !s.sdr) || missing.length) {
      state = 'bad'; head = t('sdr-missing') + (missing.length ? ': ' + missing.map(function (d) { return d.name + ' ' + d.serial; }).join(', ') : '');
    } else if (s.temp != null && s.temp >= 75) {
      state = 'warn'; head = t('hot');
    } else if (disk != null && disk >= 90) {
      state = 'warn'; head = t('disk-full');
    }
    var recs = s.recordings || [];
    if ((s.capturing || recs.length) && state !== 'bad') { state = 'rec'; head = t('rec'); }
    box.className = 'hm-card hm-status is-' + state;
    title.textContent = head;
    line.textContent = bits.join(' · ');
    // one pill per pass being recorded, opening it: here, or on Raspberry-SatWX's site (v1.30.0)
    while (pills.children.length > 1) { pills.removeChild(pills.lastChild); }
    pill.hidden = recs.length > 0;
    if (recs.length) {
      recs.forEach(function (r) {
        var a = document.createElement(r.url ? 'a' : 'span');
        a.className = 'hm-pill hm-rec';
        a.textContent = r.sat + (r.mine ? '' : ' · ' + r.name.replace('Raspberry-', ''));
        if (r.url) { a.href = r.url; }
        a.title = t('rec') + ': ' + r.sat + (r.name ? ' (' + r.name + ')' : '');
        pills.appendChild(a);
      });
    } else if (state === 'rec') { pill.textContent = t('rec'); pill.href = '/passes'; }
    else { pill.textContent = pillText; pill.href = pillHref; }
  }
  function poll() {
    if (document.hidden) { return; }
    fetch('/log/stats', { cache: 'no-store' })
      .then(function (r) { if (!r.ok) { throw new Error(r.status); } return r.json(); })
      .then(show)
      .catch(function () {
        box.className = 'hm-card hm-status is-warn';
        title.textContent = t('offline');
        line.textContent = '';
      });
  }
  poll();
  setInterval(poll, 15000);
  document.addEventListener('visibilitychange', function () { if (!document.hidden) { poll(); } });
})();
