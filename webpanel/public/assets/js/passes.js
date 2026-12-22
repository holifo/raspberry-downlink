// Passes page: station bar, next pass / recording card, live row states, day/night
// icons, folding of earlier passes, and a tapped pass opens on the Satellites tab's map.
(function () {
  'use strict';
  var T = window.RD1_PASS_TEXT || {};
  var tr = window.tr || function (k, d) { return d; };
  var U = { h: tr('unit_h', 'h'), min: tr('unit_min', 'min'), s: tr('unit_s', 's') };
  var list = document.getElementById('passes');
  if (!list) { return; }

  var LAT = parseFloat(list.dataset.lat), LON = parseFloat(list.dataset.lon);
  var SUN_MIN = parseFloat(list.dataset.sunMin || '0');
  var rows = Array.prototype.slice.call(list.querySelectorAll('.pass-row')).map(function (el) {
    return {
      el: el,
      sat: el.dataset.sat,
      start: parseInt(el.dataset.start, 10) * 1000,
      end: parseInt(el.dataset.end, 10) * 1000,
      elev: parseInt(el.dataset.elev, 10),
      dir: el.dataset.dir,
      captured: !!el.dataset.capture,
      skipped: el.classList.contains('skipped'),
      status: el.querySelector('.st-live')
    };
  });

  // ---- helpers ----------------------------------------------------------------
  function pad(n) { return (n < 10 ? '0' : '') + n; }
  // times in the station's time zone, like the rest of the page (rendered by PHP)
  var TZ = list.dataset.tz || undefined;
  function hhmm(ms) {
    try {
      return new Date(ms).toLocaleTimeString('en-GB', { timeZone: TZ, hour: '2-digit', minute: '2-digit', hour12: false });
    } catch (e) { var d = new Date(ms); return pad(d.getHours()) + ':' + pad(d.getMinutes()); }
  }

  function grid(lat, lon) {                       // Maidenhead locator, 6 characters
    var a = lon + 180, b = lat + 90, A = 'ABCDEFGHIJKLMNOPQR';
    return A[Math.floor(a / 20)] + A[Math.floor(b / 10)] +
      Math.floor((a % 20) / 2) + Math.floor(b % 10) +
      'abcdefghijklmnopqrstuvwx'[Math.floor((a % 2) * 12)] +
      'abcdefghijklmnopqrstuvwx'[Math.floor((b % 1) * 24)];
  }

  function compass(az) {
    var p = ['N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE', 'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW'];
    var letters = tr('compass_letters', 'NESW');   // the page language's N, E, S, W
    return p[Math.round(((az % 360) + 360) % 360 / 22.5) % 16].replace(/[NESW]/g, function (c) {
      return letters.charAt('NESW'.indexOf(c));
    });
  }

  // sun elevation (degrees) at the station - low-precision solar formulas (Astronomical Almanac), good to a fraction of a degree
  function sunElevation(ms) {
    var rad = Math.PI / 180, d = ms / 86400000 + 2440587.5 - 2451545.0;
    var g = (357.529 + 0.98560028 * d) * rad;
    var q = 280.459 + 0.98564736 * d;
    var L = (q + 1.915 * Math.sin(g) + 0.020 * Math.sin(2 * g)) * rad;
    var e = (23.439 - 0.00000036 * d) * rad;
    var ra = Math.atan2(Math.cos(e) * Math.sin(L), Math.cos(L));
    var dec = Math.asin(Math.sin(e) * Math.sin(L));
    var gmst = (18.697374558 + 24.06570982441908 * d) % 24;
    var ha = (gmst * 15 + LON) * rad - ra;
    var lat = LAT * rad;
    return Math.asin(Math.sin(lat) * Math.sin(dec) + Math.cos(lat) * Math.cos(dec) * Math.cos(ha)) / rad;
  }

  function duration(ms, withSeconds) {
    var s = Math.max(0, Math.round(ms / 1000)), h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60);
    if (h > 0) { return h + ' ' + U.h + ' ' + m + ' ' + U.min; }
    if (withSeconds || m < 10) { return m + ' ' + U.min + ' ' + pad(s % 60) + ' ' + U.s; }
    return m + ' ' + U.min;
  }

  // ---- static parts -------------------------------------------------------------
  var gridEl = document.getElementById('station-grid');
  if (gridEl && !isNaN(LAT)) { gridEl.textContent = grid(LAT, LON); }

  rows.forEach(function (r) {
    r.day = sunElevation((r.start + r.end) / 2) > SUN_MIN;
    var dn = r.el.querySelector('.c-dn');
    dn.innerHTML = '<i class="fas fa-' + (r.day ? 'sun' : 'moon') + '"></i>';
    dn.title = r.day ? T.day : T.night;
    var from = r.el.querySelector('.dir-from');
    if (from) { from.textContent = tr('from', 'from') + ' ' + compass(parseFloat(from.dataset.az)); }
  });

  // ---- earlier passes fold --------------------------------------------------------
  var showEarlier = false;
  function updateFolds(now) {
    Array.prototype.forEach.call(list.querySelectorAll('.pass-day'), function (day) {
      var btn = day.querySelector('.earlier-toggle');
      var earlier = day.querySelectorAll('.pass-row.past').length;
      if (!earlier) { btn.hidden = true; day.classList.remove('folded'); return; }
      btn.hidden = false;
      day.classList.toggle('folded', !showEarlier);
      btn.setAttribute('aria-expanded', showEarlier ? 'true' : 'false');
      btn.innerHTML = showEarlier ? '<i class="fas fa-chevron-up"></i> ' + T.hide
                                  : '<i class="fas fa-chevron-down"></i> ' + earlier + ' ' + T.earlier;
    });
  }
  list.addEventListener('click', function (ev) {
    var btn = ev.target.closest('.earlier-toggle');
    if (btn) { showEarlier = !showEarlier; updateFolds(Date.now()); return; }
    var head = ev.target.closest('.day-head');
    if (head) { toggleDay(head.parentNode); }
  });
  list.addEventListener('keydown', function (ev) {
    var head = ev.target.closest && ev.target.closest('.day-head');
    if (head && ev.target === head && (ev.key === 'Enter' || ev.key === ' ')) { ev.preventDefault(); toggleDay(head.parentNode); }
  });

  // ---- collapsible days: today open, the others closed, unless opened or closed by hand
  // (kept for this browser tab, so the half-hourly reload doesn't undo it) -------------------
  var dayState = {};
  try { dayState = JSON.parse(sessionStorage.getItem('rd1-days') || '{}'); } catch (e) {}
  var days = Array.prototype.slice.call(list.querySelectorAll('.pass-day'));
  var openByDefault = list.querySelector('.pass-day.is-today') || days[0];
  function setDay(day, open) {
    day.classList.toggle('collapsed', !open);
    day.querySelector('.day-head').setAttribute('aria-expanded', open ? 'true' : 'false');
  }
  function toggleDay(day) {
    var open = day.classList.contains('collapsed');
    setDay(day, open);
    dayState[day.dataset.day] = open;
    try { sessionStorage.setItem('rd1-days', JSON.stringify(dayState)); } catch (e) {}
  }
  days.forEach(function (day) {
    var key = day.dataset.day;
    setDay(day, key in dayState ? dayState[key] : day === openByDefault);
    // summary shown while closed: number of passes per satellite and the best elevation
    var rowsOfDay = day.querySelectorAll('.pass-row:not(.skipped)'), best = 0, per = {};
    Array.prototype.forEach.call(rowsOfDay, function (r) {
      best = Math.max(best, parseInt(r.dataset.elev, 10) || 0);
      var c = /sat-(iss|ham)\b/.exec(r.className); c = c ? c[1] : 'ham';
      per[c] = (per[c] || 0) + 1;
    });
    var html = rowsOfDay.length + ' ' + tr('passes_lower', 'passes');
    ['iss', 'ham'].filter(function (c) { return per[c]; }).forEach(function (c) { html += '<span class="sat-dot sat-' + c + '"></span>' + per[c]; });
    if (best) { html += ' · ' + tr('best', 'best') + ' ' + best + '°'; }
    day.querySelector('.day-sum').innerHTML = html;
  });

  // ---- live state -------------------------------------------------------------------
  var card = document.getElementById('next-card');
  var el = function (id) { return document.getElementById(id); };
  var stateEl = document.getElementById('station-state');
  var lastPastCount = -1;
  var tlTick = function () {};    // the timeline's live part, set further down

  function tick() {
    var now = Date.now(), live = null, next = null, pastCount = 0;
    tlTick(now);
    rows.forEach(function (r) {
      var isLive = !r.skipped && now >= r.start && now < r.end;
      var isPast = now >= r.end;
      r.el.classList.toggle('live', isLive);
      r.el.classList.toggle('past', isPast);
      if (isPast) { pastCount++; }
      if (r.status) {
        r.status.className = 'st-live' + (isLive ? ' rec' : (isPast && !r.captured ? ' fas fa-times missed' : ''));
        r.status.title = isLive ? T.recording : (isPast && !r.captured ? (r.el.dataset.fail || T.missed) : '');
      }
      // two passes at once (one on each RTL-SDR): the card shows the ISS, like the live panel
      if (isLive && (!live || (live.sat !== 'ISS' && r.sat === 'ISS'))) { live = r; }
      if (!r.skipped && now < r.start && !next) { next = r; }
    });

    if (pastCount !== lastPastCount) { lastPastCount = pastCount; updateFolds(now); }

    var show = live || next;
    if (stateEl) {
      stateEl.className = 'station-state' + (live ? ' rec' : '');
      stateEl.lastChild.textContent = live ? T.recording : (next ? T.waiting : T.idle);
    }
    if (!show) { card.hidden = true; return; }
    card.hidden = false;
    var nc = /sat-(iss|ham)\b/.exec(show.el.className);
    card.className = 'next-card sat-' + (nc ? nc[1] : 'ham') + (live ? ' rec' : '');
    el('next-label').textContent = live ? T.recording : T.next;
    el('next-count').textContent = live ? duration(show.end - now, true) + ' ' + T.left
                                        : tr('in_time', 'in') + ' ' + duration(show.start - now, false);
    el('next-chip').textContent = show.sat;
    el('next-times').textContent = hhmm(show.start) + ' – ' + hhmm(show.end);
    el('next-extra').innerHTML = show.elev + '° ' + tr('max', 'max') + ' · <i class="fas fa-arrow-' +
      (show.dir === 'Northbound' ? 'up' : 'down') + '"></i> ' + (show.dir === 'Northbound' ? T.north : T.south);
    el('next-daynight').innerHTML = '<i class="fas fa-' + (show.day ? 'sun' : 'moon') + '"></i> ' + (show.day ? T.day : T.night);
    el('next-bar').style.width = live ? Math.min(100, (now - show.start) / (show.end - show.start) * 100) + '%' : '0';
  }
  tick();
  setInterval(tick, 1000);

  // ---- show a pass on the map: the Satellites tab draws its track --------------------------
  var mapUrl = list.dataset.map;
  function open(r) {
    // a finished pass with a capture opens that capture; the rest open the Satellites tab,
    // which shows every satellite the station records, the other amateur ones too
    if (r.captured && r.end <= Date.now()) {
      window.location.href = r.el.dataset.capture;
      return;
    }
    window.location.href = mapUrl + '#pass=' + encodeURIComponent(r.sat) + '|' + r.start / 1000 + '|' + r.end / 1000;
  }
  if (mapUrl) {
    rows.forEach(function (r) {
      r.el.addEventListener('click', function (ev) { if (!ev.target.closest('a')) { open(r); } });
      r.el.addEventListener('keydown', function (ev) {
        if (ev.key === 'Enter' || ev.key === ' ') { ev.preventDefault(); open(r); }
      });
    });
  }

  // ---- 24-hour timeline (v1.10.0, from Raspberry-SatWX): one strip per day with night and twilight shaded, each pass a
  // bar at its time, as high as its maximum elevation, coloured by satellite and its result ------
  var tlBox = document.getElementById('pass-tl');
  var tlRows = [];
  function tzParts(ms) {
    try {
      var o = {};
      new Intl.DateTimeFormat('en-GB', { timeZone: TZ, hour: '2-digit', minute: '2-digit', second: '2-digit', hour12: false })
        .formatToParts(new Date(ms)).forEach(function (p) { o[p.type] = parseInt(p.value, 10); });
      return (o.hour % 24) * 3600 + o.minute * 60 + o.second;
    } catch (e) { var d = new Date(ms); return d.getHours() * 3600 + d.getMinutes() * 60 + d.getSeconds(); }
  }
  function skyGradient(day0) {
    // sun elevation every 10 minutes: night under -6°, twilight to 0°, day above
    var stops = [], prev = null;
    for (var m = 0; m <= 1440; m += 10) {
      var e = sunElevation(day0 + m * 60000), k = e > 0 ? 'var(--tl-day)' : (e > -6 ? 'var(--tl-tw)' : 'var(--tl-night)');
      var at = (m / 14.4).toFixed(2) + '%';
      if (k !== prev) { if (prev) { stops.push(prev + ' ' + at); } stops.push(k + ' ' + at); prev = k; }
    }
    stops.push(prev + ' 100%');
    return 'linear-gradient(90deg, ' + stops.join(', ') + ')';
  }
  function buildTimeline() {
    if (!tlBox || tlBox.dataset.built) { return; }
    tlBox.dataset.built = '1';
    var D = tlBox.dataset, html = '<div class="tl-axis"><span class="tl-lab"></span><span class="tl-hours">';
    for (var h = 0; h <= 24; h += 3) {
      html += '<span style="left:' + (h / 24 * 100) + '%">' + pad(h % 24) + '</span>';
    }
    html += '</span></div>';
    tlBox.innerHTML = html;
    days.forEach(function (day) {
      var dr = rows.filter(function (r) { return r.el.closest('.pass-day') === day; });
      if (!dr.length) { return; }
      var day0 = dr[0].start - tzParts(dr[0].start) * 1000;
      var wrap = document.createElement('div');
      wrap.className = 'tl-day' + (day.classList.contains('is-today') ? ' is-today' : '');
      var name = day.querySelector('.day-name').textContent.trim(), date = day.querySelector('.day-date').textContent.trim();
      wrap.innerHTML = '<span class="tl-lab"><b>' + name + '</b><small>' + date + '</small></span>' +
                       '<span class="tl-track" style="background:' + skyGradient(day0) + '"></span>';
      var track = wrap.querySelector('.tl-track');
      for (var g = 3; g < 24; g += 3) {
        var t = document.createElement('span'); t.className = 'tl-grid'; t.style.left = (g / 24 * 100) + '%'; track.appendChild(t);
      }
      dr.forEach(function (r) {
        var b = document.createElement('span'), x0 = (r.start - day0) / 864e5 * 100, w = (r.end - r.start) / 864e5 * 100;
        var c = /sat-(iss|ham)\b/.exec(r.el.className);
        var failed = r.el.classList.contains('failed'), dark = false;
        b.className = 'tl-pass sat-' + (c ? c[1] : 'ham') + (r.skipped ? ' skipped' : '') +
                      (r.captured && !failed && !dark ? ' done' : '') + (failed ? ' failed' : '') + (dark ? ' dark' : '') +
                      (r.elev < 30 ? ' low' : '');
        b.style.left = Math.max(0, x0) + '%';
        b.style.width = Math.max(w, 0.45) + '%';
        b.style.height = (22 + Math.min(90, r.elev) / 90 * 72) + '%';
        var state = r.skipped ? D.tSkipped : (failed ? (r.el.dataset.fail || D.tFailed) : (dark ? r.el.dataset.fail : (r.captured ? D.tDone : D.tPlanned)));
        b.title = r.sat + ' ' + hhmm(r.start) + '–' + hhmm(r.end) + ' · ' + r.elev + '° · ' +
                  (r.day ? T.day : T.night) + ' · ' + state;
        b.tabIndex = 0; b.setAttribute('role', 'button'); b.setAttribute('aria-label', b.title);
        b.addEventListener('click', function () { open(r); });
        b.addEventListener('keydown', function (ev) { if (ev.key === 'Enter' || ev.key === ' ') { ev.preventDefault(); open(r); } });
        track.appendChild(b);
        tlRows.push({ r: r, el: b });
      });
      if (wrap.classList.contains('is-today')) {
        var now = document.createElement('span'); now.className = 'tl-now'; track.appendChild(now);
        wrap.dataset.day0 = day0;
      }
      tlBox.appendChild(wrap);
    });
    var leg = document.createElement('div');
    leg.className = 'tl-legend';
    var have = {}; tlRows.forEach(function (t) { have[/sat-(iss|ham)\b/.exec(t.el.className)[1]] = 1; });
    leg.innerHTML = (have.iss ? '<span><span class="sat-dot sat-iss"></span>' + D.tIss + '</span>' : '') +
      (have.ham ? '<span><span class="sat-dot sat-ham"></span>' + D.tHam + '</span>' : '') +
      '<span><i class="tl-sw done"></i>' + D.tDone + '</span><span><i class="tl-sw failed"></i>' + D.tFailed + '</span>' +
      '<span><i class="tl-sw planned"></i>' + D.tPlanned + '</span>' +
      '<span><i class="tl-sky day"></i>' + T.day + '</span><span><i class="tl-sky tw"></i>' + D.tTwilight + '</span>' +
      '<span><i class="tl-sky night"></i>' + T.night + '</span><span class="legend-tip">' + D.tHint + '</span>';
    tlBox.appendChild(leg);
    tlTick(Date.now());
  }
  tlTick = function (now) {
    if (!tlRows.length) { return; }
    tlRows.forEach(function (t) {
      t.el.classList.toggle('live', !t.r.skipped && now >= t.r.start && now < t.r.end);
      t.el.classList.toggle('past', now >= t.r.end);
    });
    var today = tlBox.querySelector('.tl-day.is-today');
    if (today) {
      var x = (now - parseFloat(today.dataset.day0)) / 864e5 * 100;
      var line = today.querySelector('.tl-now');
      line.hidden = x < 0 || x > 100;
      line.style.left = x + '%';
    }
  };
  var views = document.querySelectorAll('.pv-btn');
  function setView(v) {
    var tl = v === 'timeline' && tlBox;
    if (tl) { buildTimeline(); }
    if (tlBox) { tlBox.hidden = !tl; }
    list.classList.toggle('tl-on', !!tl);
    Array.prototype.forEach.call(views, function (b) {
      var on = b.dataset.view === (tl ? 'timeline' : 'list');
      b.classList.toggle('is-on', on); b.setAttribute('aria-pressed', on ? 'true' : 'false');
    });
  }
  Array.prototype.forEach.call(views, function (b) {
    b.addEventListener('click', function () {
      setView(b.dataset.view);
      try { localStorage.setItem('rd1-pass-view', b.dataset.view); } catch (e) {}
    });
  });
  var savedView = 'list';
  try { savedView = localStorage.getItem('rd1-pass-view') || 'list'; } catch (e) {}
  if (/[?&#]view=timeline/.test(window.location.href)) { savedView = 'timeline'; }
  setView(savedView);

  // pick up schedule changes (the scheduler runs nightly and after reboots)
  setTimeout(function () { if (!document.hidden) { window.location.reload(); } }, 30 * 60000);
})();
