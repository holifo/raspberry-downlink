// Satellites tab (/satellite): sends the tapped pass to the live map frame, marks the pass in
// progress, makes the map's full-screen button work, shows the pass the Passes page linked
// to (#pass=<satellite>|<aos>|<los>, Unix seconds), and fills in the selected satellite's
// details from the map's 'rd1-sat-state' messages.
(function () {
  // a satellite's colour classes (site.css .sat-c .sc-N; base.html rd1Sc)
  var satCls = function (name) { return 'sat-c sc-' + (window.rd1Sc ? window.rd1Sc(name) : 0); };
  'use strict';
  var frame = document.getElementById('sat-map-frame');
  if (!frame) { return; }
  var layout = document.querySelector('.sat-layout');
  var TZ = (layout && layout.dataset.tz) || undefined;
  var clearBtn = document.getElementById('sat-clear');
  var items = Array.prototype.slice.call(document.querySelectorAll('.sat-pass'));
  var selected = null;
  var chosen = null;                    // satellite picked with a tab or a pass; null = automatic

  function hhmm(ms) {
    try {
      return new Date(ms).toLocaleTimeString('en-GB', { timeZone: TZ, hour: '2-digit', minute: '2-digit', hour12: false });
    } catch (e) { var d = new Date(ms); return d.getHours() + ':' + ('0' + d.getMinutes()).slice(-2); }
  }

  // the map keeps a message that comes before its orbit data is loaded and draws it once ready
  function send(p) {
    if (!frame.contentWindow) { return; }
    frame.contentWindow.postMessage(p
      ? { type: 'rd1-pass', sat: p.sat, aos: p.aos, los: p.los, aosText: hhmm(p.aos), losText: hhmm(p.los) }
      : { type: 'rd1-pass', clear: true }, window.location.origin);
  }

  function show(p, el) {
    items.forEach(function (b) { b.classList.toggle('selected', b === el); });
    selected = p;
    if (p) { pick(p.sat); }
    if (clearBtn) { clearBtn.hidden = !p; }
    send(p);
    passBox(p);
  }

  // ---- the selected pass: what it records (pass_plan.py via RD1_PASSES, v2.13.0) ----------
  var PASSES = window.RD1_PASSES || {};
  var PT = window.RD1_PASS_TEXT || {};
  var FAIL = window.RD1_FAIL_TEXT || {};
  var passEl = document.getElementById('si-pass');
  function pesc(x) { return String(x == null ? '' : x).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); }
  function prow(k, v, cls) { return '<dt>' + pesc(k) + '</dt><dd' + (cls ? ' class="' + cls + '"' : '') + '>' + v + '</dd>'; }
  function fill(t, o) { return String(t).replace(/\{(\w+)\}/g, function (m, k) { return o[k] != null ? o[k] : m; }); }
  function dayLabel(ms) {
    var d = new Date(ms), f = function (x) {
      try { return x.toLocaleDateString('en-CA', { timeZone: TZ }); } catch (e) { return x.toISOString().slice(0, 10); }
    };
    var today = f(new Date()), tom = f(new Date(Date.now() + 86400000)), mine = f(d);
    if (mine === today) { return PT.today || (window.RD1_SAT_TEXT || {}).today || 'Today'; }
    if (mine === tom) { return (window.RD1_SAT_TEXT || {}).tomorrow || 'Tomorrow'; }
    try { return d.toLocaleDateString(document.documentElement.lang || 'en', { timeZone: TZ, weekday: 'long', day: 'numeric', month: 'numeric' }); }
    catch (e) { return mine; }
  }
  function compass16(az) {
    var p = ['N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE', 'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW'];
    return p[Math.round(((+az % 360) + 360) % 360 / 22.5) % 16];
  }
  function passBox(sel) {
    if (!passEl) { return; }
    var p = sel ? PASSES[String(Math.round(sel.aos / 1000))] : null;
    if (!p) { passEl.hidden = true; passEl.innerHTML = ''; return; }
    var now = Date.now(), aos = p.start * 1000, los = p.end * 1000, h = '';
    h += '<div class="pp-head ' + satCls(p.sat) + '"><span class="sat-dot"></span><b>' + pesc(p.sat) + '</b> · ' +
         pesc(PT.title || 'Pass details') + '<button type="button" class="pp-close" aria-label="' + pesc(PT.close || 'Clear track') + '">&times;</button></div>';
    h += '<dl>';
    h += prow(PT.when || 'When', pesc(dayLabel(aos) + ' ' + hhmm(aos) + ' – ' + hhmm(los)));
    h += prow(PT.dur || 'Duration', Math.round((p.end - p.start) / 60) + ' ' + pesc(PT.unit_min || 'min') +
              ' · ' + pesc(PT.max_el || 'Max elevation') + ' ' + p.max_elev + '°');
    var dir = p.dir === 'Northbound' ? PT.north : (p.dir === 'Southbound' ? PT.south : '');
    if (p.az !== null && p.az !== '' && p.az !== undefined) {
      h += prow(PT.rise || 'Rises in the', pesc(compass16(p.az) + ' (' + Math.round(+p.az) + '°)' + (dir ? ' · ' + dir : '')));
    }
    // status
    var st;
    if (now >= aos && now <= los && p.active) { st = '<span class="pp-live">' + pesc(PT.st_now || 'Recording now') + '</span>'; }
    else if (p.id && !p.fail) { st = pesc(PT.st_done || 'Captured') +
                                     ' · <a href="/captures/listImages?pass_id=' + p.id + '">' + pesc(PT.open || 'Open the capture') + ' &rsaquo;</a>'; }
    else if (p.fail) { st = '<span class="pp-fail">' + pesc(FAIL[p.fail] || p.fail) + '</span>' +
                            (p.id ? ' · <a href="/captures/listImages?pass_id=' + p.id + '">' + pesc(PT.open || 'Open the capture') + ' &rsaquo;</a>' : ''); }
    else if (!p.active) { st = pesc(PT.st_skip || 'Not scheduled'); }
    else if (los < now) { st = pesc(PT.st_missed || 'Not recorded'); }
    else { st = pesc(PT.st_sched || 'Scheduled'); }
    h += prow(PT.status || 'Status', st);
    var plan = p.plan;
    if (plan && plan.down) {
      var downs = Array.isArray(plan.down) ? plan.down : Object.keys(plan.down).map(function (k) { return plan.down[k]; });
      var lines = downs.map(function (d) {
        var use = d.use === 'main' ? (PT.main || 'recorded') : ((d.use === 'other' || d.use === 'second') ? (PT.other || 'at the same time on the other band\'s SDR') : (PT.extra || 'also decoded'));
        var off = d.off === 'wide' ? PT.off_wide : (d.off === 'grsat' ? PT.off_grsat : (d.off === 'sdr' ? PT.off_sdr || 'left out: this band has no SDR of its own' : ''));
        return '<div class="pp-down' + (d.use === 'main' ? ' main' : '') + (off ? ' off' : '') + '"><b>' + (+d.mhz).toFixed(3) + ' MHz</b> ' +
               pesc(d.mode || '') + '<span class="pp-note">' + pesc(use) + (d.dec ? ' · ' + pesc(PT.decoder || 'Decoder') + ': ' + pesc(d.dec) : '') +
               (off ? ' · ' + pesc(off) : '') + '</span></div>';
      });
      h += prow(PT.down || 'Frequencies', lines.join(''));
      // each band's RTL-SDR, gain and bias tee (v1.5.0; one receiver before)
      var sdrs = plan.sdrs || (plan.sdr ? { '': Object.assign({ gain: plan.gain, bias: plan.bias, main: true }, plan.sdr) } : {});
      var rx = Object.keys(sdrs).map(function (b) {
        var sd = sdrs[b], t = b ? '<b>' + (b === '70cm' ? '70 cm' : (b === '2m' ? '2 m' : pesc(b))) + '</b> ' : '';
        if (sd.index != null) {
          // by serial, like Admin > Settings' drop-downs; the USB position (rtl_sdr -d) after it
          t += (sd.type && sd.type !== 'rtlsdr' ? '' : 'RTL-SDR ') + (sd.serial ? pesc(PT.serial || 'serial') + ' ' + pesc(sd.serial) : '#' + sd.index) +
               (sd.maker || sd.model ? ' · ' + pesc(sd.maker === sd.model ? sd.maker : ((sd.maker || '') + ' ' + (sd.model || '')).trim()) : '') +
               (sd.serial ? ' · USB #' + sd.index : '');
        } else { t += '–'; }
        var g = [];
        if (sd.gain !== undefined && sd.gain !== null && sd.gain !== '') { g.push(pesc(sd.gain) + ' dB'); }
        if (sd.bias) { g.push(pesc(PT.bias || 'Bias tee') + ' ' + pesc(PT.yes || 'on')); }
        var note = sd.off === 'sdr' ? PT.off_sdr || 'left out: this band has no SDR of its own' : (sd.shared ? PT.shared : PT.own);
        return '<div class="pp-down' + (sd.off ? ' off' : '') + '">' + t + (g.length ? ' · ' + g.join(' · ') : '') +
               '<span class="pp-note">' + pesc(note || '') + '</span></div>';
      });
      if (rx.length) { h += prow(PT.sdr || 'Receiver', rx.join('')); }
      var rec = plan.rec === 'wide' ? fill(PT.rec_wide || 'whole band, {rate} MS/s (rtl_sdr)', { rate: plan.rate }).replace(' (rtl_sdr)', ({ sdrplay: ' (SDRplay)', airspy: ' (Airspy)', mirisdr: ' (MiriSDR)' })[(plan.sdr || {}).type] || ' (rtl_sdr)') :
                (plan.rec === 'rtl_fm' ? PT.rec_fm || 'FM audio (rtl_fm)' : '');
      if (rec) { h += prow(PT.rec || 'Recording', pesc(rec)); }
      if (plan.doppler) { h += prow(PT.doppler || 'Doppler', pesc(fill(PT.doppler_v || 'up to about ±{khz} kHz', { khz: plan.doppler }))); }
    } else {
      h += prow('', '<span class="pp-note">' + pesc(PT.no_plan || '') + '</span>');
    }
    h += '</dl>';
    passEl.innerHTML = h;
    passEl.hidden = false;
    var x = passEl.querySelector('.pp-close');
    if (x) { x.addEventListener('click', function () { show(null, null); }); }
  }

  items.forEach(function (b) {
    b.addEventListener('click', function () {
      var p = { sat: b.dataset.sat, aos: parseInt(b.dataset.start, 10) * 1000, los: parseInt(b.dataset.end, 10) * 1000 };
      if (selected && selected.sat === p.sat && selected.aos === p.aos) { show(null, null); }
      else { show(p, b); }
      if (window.innerWidth < 992) { frame.scrollIntoView({ behavior: 'smooth', block: 'start' }); }
    });
  });
  if (clearBtn) { clearBtn.addEventListener('click', function () { show(null, null); }); }

  // a pass from the Passes page
  var m = /[#&]pass=([^|&]+)\|(\d+)\|(\d+)/.exec(decodeURIComponent(window.location.hash));
  if (m) {
    var want = { sat: m[1], aos: parseInt(m[2], 10) * 1000, los: parseInt(m[3], 10) * 1000 };
    var match = items.filter(function (b) {
      return b.dataset.sat === want.sat && parseInt(b.dataset.start, 10) * 1000 === want.aos;
    })[0] || null;
    selected = want;
    chosen = want.sat;
    items.forEach(function (b) { b.classList.toggle('selected', b === match); });
    if (clearBtn) { clearBtn.hidden = false; }
    if (match) { match.scrollIntoView({ block: 'nearest' }); }
    passBox(want);
  }
  // (re)send the chosen pass whenever the map frame (re)loads
  frame.addEventListener('load', function () { if (selected) { send(selected); } });
  if (selected && frame.contentDocument && frame.contentDocument.readyState === 'complete' &&
      frame.contentWindow.location.pathname === '/satellite/map') { send(selected); }

  // the pass in progress
  function tick() {
    var now = Date.now();
    items.forEach(function (b) {
      var live = now >= b.dataset.start * 1000 && now <= b.dataset.end * 1000;
      b.classList.toggle('live', live);
      var tag = b.querySelector('.sp-live');
      if (tag) { tag.hidden = !live; }
      if (now > b.dataset.end * 1000) { b.parentNode.hidden = true; }
    });
  }
  tick();
  setInterval(tick, 15000);

  // full screen: the map's own button asks for it; the map redraws itself to the new size
  if (window.RD1FS) {
    var toggleMap = RD1FS.bind(frame.parentNode, function (on) {
      frame.contentWindow.postMessage({ type: 'rd1-fullscreen-state', on: on }, window.location.origin);
    });
    window.addEventListener('message', function (ev) {
      if (ev.origin === window.location.origin && ev.source === frame.contentWindow &&
          ev.data && ev.data.type === 'rd1-fullscreen') { toggleMap(); }
    });
  }

  // ---- the selected satellite's details ---------------------------------------------------
  var T = window.RD1_SAT_TEXT || {};
  var tr = window.tr || function (k, d) { return d; };
  var infoBody = document.getElementById('si-body');
  var tabs = Array.prototype.slice.call(document.querySelectorAll('.si-tab'));
  // the ISS's downlinks (scripts/tools/ham_sats.py): every pass records them all, both bands
  var DOWNLINK = { 'ISS': '437.825 MHz APRS · 437.550 SSTV (ARISS events) · 437.800 repeater · 145.825 APRS · 145.800 voice / SSTV' };
  // the other amateur satellites (ham_sats, window.RD1_HAM from SatelliteController): downlinks
  var HAM = window.RD1_HAM || {};
  Object.keys(HAM).forEach(function (n) {
    var h = HAM[n] || {}, parts = [];
    if (h.sstv) { parts.push((+h.sstv).toFixed(3) + ' MHz FM (SSTV' + (h.sstv_mode ? ', ' + h.sstv_mode : '') + ')'); }
    if (h.aprs) { parts.push((+h.aprs).toFixed(3) + ' MHz APRS'); }
    if (h.voice) { parts.push((+h.voice).toFixed(3) + ' MHz FM ' + tr('si_voice_rep', 'voice repeater')); }
    // the page encodes lists as objects ({"0": …}), so take the values either way
    var dl = h.digital || [];
    (Array.isArray(dl) ? dl : Object.keys(dl).map(function (k) { return dl[k]; })).forEach(function (d) {
      if (!d) { return; }
      parts.push((+d.mhz).toFixed(3) + ' MHz ' + d.proto + ' (' + (d.what === 'SSDV' ? 'SSDV' : tr('si_pictures_data', 'pictures as data')) + ')');
    });
    if (parts.length) { DOWNLINK[n] = parts.join(' · ') + (h.call ? ' · ' + h.call : ''); }
  });
  var hamSel = document.getElementById('si-ham');
  var lastState = null;

  function pick(sat) {
    chosen = sat;
    if (lastState) { render(lastState); }
  }
  tabs.forEach(function (t) { if (t !== hamSel) { t.addEventListener('click', function () { pick(t.dataset.sat); }); } });
  if (hamSel) { hamSel.addEventListener('change', function () { if (hamSel.value) { pick(hamSel.value); } }); }

  function esc(x) { return String(x).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); }
  function num(x, d) {
    try { return x.toLocaleString(document.documentElement.lang || 'en', { minimumFractionDigits: d, maximumFractionDigits: d }); }
    catch (e) { return x.toFixed(d); }
  }
  function compass(az) {
    var p = ['N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE', 'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW'];
    var letters = tr('compass_letters', 'NESW');
    return p[Math.round(((az % 360) + 360) % 360 / 22.5) % 16].replace(/[NESW]/g, function (c) {
      return letters.charAt('NESW'.indexOf(c));
    });
  }
  function latlon(lat, lon) {
    var L = tr('compass_letters', 'NESW');
    return num(Math.abs(lat), 2) + '° ' + (lat >= 0 ? L.charAt(0) : L.charAt(2)) + ', ' +
           num(Math.abs(lon), 2) + '° ' + (lon >= 0 ? L.charAt(1) : L.charAt(3));
  }
  function span(ms) {                   // 1 h 05 min, 4 min 20 s
    var sec = Math.max(0, Math.round(ms / 1000)), h = Math.floor(sec / 3600), m = Math.floor(sec % 3600 / 60), x = sec % 60;
    var H = tr('unit_h', 'h'), M = tr('unit_min', 'min'), S = tr('unit_s', 's');
    return h ? h + ' ' + H + ' ' + ('0' + m).slice(-2) + ' ' + M : m + ' ' + M + ' ' + ('0' + x).slice(-2) + ' ' + S;
  }
  function dayName(ms) {
    var f = function (t) { try { return new Date(t).toLocaleDateString('en-CA', { timeZone: TZ }); } catch (e) { return new Date(t).toDateString(); } };
    var d = f(ms), now = Date.now();
    if (d === f(now)) { return T.today || 'Today'; }
    if (d === f(now + 86400000)) { return T.tomorrow || 'Tomorrow'; }
    try { return new Date(ms).toLocaleDateString(document.documentElement.lang || 'en', { timeZone: TZ, weekday: 'short' }); }
    catch (e) { return ''; }
  }
  function row(label, value, cls) {
    return '<dt>' + esc(label) + '</dt><dd' + (cls ? ' class="' + cls + '"' : '') + '>' + value + '</dd>';
  }
  function head(label) { return '<div class="si-sec">' + esc(label) + '</div>'; }

  function current(state) {
    var sats = state.sats;
    if (chosen) { return sats.filter(function (x) { return x.name === chosen; })[0] || null; }
    // the pass being recorded (from the schedule), then a satellite in range, then the next to rise
    var rec = items.filter(function (b) { return b.classList.contains('live'); })[0];
    if (rec) {
      var r = sats.filter(function (x) { return x.name === rec.dataset.sat; })[0];
      if (r) { return r; }
    }
    // otherwise a satellite in range, else the next to rise: every satellite alike (v1.12.0)
    var live = sats.filter(function (x) { return x.inRange; })[0];
    if (live) { return live; }
    return sats.slice().sort(function (a, b) {
      return (a.next ? a.next.aos : Infinity) - (b.next ? b.next.aos : Infinity);
    })[0] || null;
  }

  function render(state) {
    var s = current(state), now = state.time;
    if (hamSel) {
      hamSel.classList.toggle('active', !!s);
      hamSel.className = hamSel.className.replace(/\b(sat-c|sc-\d+)\b/g, '').trim() + (s ? ' ' + satCls(s.name) : '');
      if (s && document.activeElement !== hamSel) { hamSel.value = s.name; }
    }
    tabs.forEach(function (t) {
      if (t === hamSel) { return; }
      var on = !!s && t.dataset.sat === s.name;
      t.classList.toggle('active', on);
      t.setAttribute('aria-selected', on ? 'true' : 'false');
    });
    if (!s) { return; }
    var o = s.orbit, html = '';
    html += '<div class="si-name ' + satCls(s.name) + '"><span class="sat-dot"></span>' + esc(s.name) +
      (s.inRange ? '<span class="si-badge on">' + esc(T.in_range || 'In range') + '</span>'
                 : '<span class="si-badge">' + esc(T.below || 'Below the horizon') + '</span>') + '</div>';
    html += '<dl>';
    html += head(T.now || 'Now');
    html += row(T.position || 'Position', latlon(s.lat, s.lon));
    html += row(T.altitude || 'Altitude', num(s.alt, 0) + ' km');
    html += row(T.speed || 'Speed', num(s.speed, 2) + ' km/s');
    html += row(T.azel || 'Azimuth / elevation', num(s.az, 0) + '° ' + compass(s.az) + ' · ' + num(s.el, 1) + '°',
                s.el >= s.minEl ? 'si-good' : (s.el < 0 ? 'si-dim' : ''));
    html += row(T.range || 'Distance', num(s.range, 0) + ' km');
    html += row(T.light || 'Sunlight', '<i class="fas fa-' + (s.sunlit ? 'sun' : 'moon') + ' dn"></i> ' +
                esc(s.sunlit ? (T.sunlit || 'In sunlight') : (T.shadow || "In Earth's shadow")));
    if (s.inRange && s.pass) {
      html += head(T.this_pass || 'This pass');
      html += row(T.los_in || 'LOS in', span(s.pass.los - now), 'si-good');
      html += row(T.window || 'AOS – LOS', hhmm(s.pass.aos) + ' – ' + hhmm(s.pass.los));
      html += row(T.max_el || 'Max elevation', num(s.pass.maxEl, 0) + '°');
    } else {
      html += head(T.next_pass || 'Next pass');
      if (s.next) {
        html += row(T.aos_in || 'AOS in', span(s.next.aos - now));
        html += row(T.window || 'AOS – LOS', esc(dayName(s.next.aos)) + ' ' + hhmm(s.next.aos) + ' – ' + hhmm(s.next.los));
        html += row(T.max_el || 'Max elevation', num(s.next.maxEl, 0) + '°');
      } else {
        html += row('', esc(T.none || 'None in the next 24 h'));
      }
    }
    html += head(T.orbit || 'Orbit');
    html += row(T.orbit_no || 'Orbit number', num(s.orbitNo, 0));
    html += row(T.period || 'Period', num(o.period, 1) + ' ' + tr('unit_min', 'min'));
    html += row(T.incl || 'Inclination', '<span title="' + esc(T.sso || 'sun-synchronous') + '">' + num(o.incl, 2) + '°</span>');
    html += row(T.height || 'Perigee / apogee', num(o.perigee, 0) + ' / ' + num(o.apogee, 0) + ' km');
    html += row(T.ids || 'NORAD / COSPAR', o.norad + ' / ' + esc(o.cospar));
    html += row(T.downlink || 'Downlink', esc(DOWNLINK[s.name] || '–'));
    var st = (window.RD1_SAT_STATUS || {})[s.name], ST = window.RD1_SAT_STATUS_TEXT || {};
    if (st) {
      // JSON_FORCE_OBJECT turns the list into {"0": …}: take its values either way
      var said = Object.keys(st.problems || {}).map(function (k) { return st.problems[k]; }).map(function (p) {
        return String(ST[p.what] || p.what).replace('{mhz}', p.mhz ? Number(p.mhz).toFixed(3) : '');
      });
      html += row(ST.title || 'SatNOGS DB', esc(said.length ? said.join(' · ') : (ST.ok || 'on the air')));
    }
    var days = (now - o.epoch) / 86400000;
    html += row(T.tle_age || 'Orbit data age', (days < 1 ? span(now - o.epoch) : num(days, 1) + ' d'),
                days > 4 ? 'si-warn' : '');
    html += '</dl>';
    infoBody.innerHTML = html;
  }

  window.addEventListener('message', function (ev) {
    if (ev.origin !== window.location.origin || ev.source !== frame.contentWindow ||
        !ev.data || ev.data.type !== 'rd1-sat-state' || !infoBody) { return; }
    lastState = ev.data;
    render(lastState);
  });

  // pick up schedule changes (the scheduler runs nightly and after reboots)
  setTimeout(function () { if (!document.hidden) { window.location.reload(); } }, 60 * 60000);
})();
