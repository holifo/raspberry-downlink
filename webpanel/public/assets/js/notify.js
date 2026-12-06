// Raspberry-Downlink phone app (v2.17.0): the service worker, the install button and the
// notifications (a pass about to start, new pictures). Loaded on every page. The notifications
// come from the open panel (a tab or the installed app): it asks /home/upcoming every 5 minutes.
// A push service that wakes a closed phone would need a server outside the station, so there is
// none. Settings in localStorage rd1-notify; what was already shown in rd1-notified.
(function () {
  'use strict';
  var tr = window.tr || function (k, d) { return d; };
  var KEY = 'rd1-notify', SEEN = 'rd1-notified';
  function load(k, d) { try { return JSON.parse(localStorage.getItem(k)) || d; } catch (e) { return d; } }
  function save(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch (e) { /* private mode */ } }
  var cfg = load(KEY, { on: false, lead: 10, weather: true, amateur: true, pictures: true });
  var canNotify = window.isSecureContext && 'Notification' in window && 'serviceWorker' in navigator;

  if (window.isSecureContext && 'serviceWorker' in navigator) {
    navigator.serviceWorker.register('/sw.js').catch(function () { /* not served: nothing to do */ });
  }

  function show(title, body, url, tag, icon) {
    var opts = { body: body, tag: tag, icon: icon || '/assets/web_img/icon-192.png',
                 badge: '/assets/web_img/icon-192.png', data: { url: url } };
    navigator.serviceWorker.ready.then(function (reg) { return reg.showNotification(title, opts); })
      .catch(function () { try { new Notification(title, opts); } catch (e) { /* not allowed here */ } });
  }

  var timers = [];
  function hhmm(t) { var d = new Date(t * 1000); return ('0' + d.getHours()).slice(-2) + ':' + ('0' + d.getMinutes()).slice(-2); }
  function poll() {
    if (!cfg.on || !canNotify || Notification.permission !== 'granted') return;
    fetch('/home/upcoming', { cache: 'no-store' }).then(function (r) { return r.json(); }).then(function (d) {
      var seen = load(SEEN, { passes: [], latest: {} });
      timers.forEach(clearTimeout); timers = [];
      var now = Date.now() / 1000, lead = (cfg.lead || 10) * 60;
      (d.passes || []).forEach(function (p) {
        if (!cfg[p.cat] || seen.passes.indexOf(p.start) >= 0) return;
        var wait = (p.start - lead - now) * 1000;
        var fire = function () {
          var s = load(SEEN, { passes: [], latest: {} });
          if (s.passes.indexOf(p.start) >= 0) return;            // another tab was first
          s.passes = s.passes.concat([p.start]).slice(-60); save(SEEN, s);
          var mins = Math.max(1, Math.round((p.start - Date.now() / 1000) / 60));
          show(tr('nt_pass', '{sat} in {m} min').replace('{sat}', p.sat).replace('{m}', mins),
               tr('nt_pass_body', 'Starts {time}, up to {el}°').replace('{time}', hhmm(p.start)).replace('{el}', p.el),
               '/passes?cat=' + p.cat, 'pass-' + p.start);
        };
        if (p.start > now && wait <= 0) fire();
        else if (wait > 0 && wait < 3 * 3600 * 1000) timers.push(setTimeout(fire, wait));
      });
      if (cfg.pictures) {
        ['weather', 'amateur'].forEach(function (c) {
          var l = d.latest && d.latest[c];
          if (!l || !cfg[c]) return;
          var old = seen.latest[c];
          seen.latest[c] = l.id;
          if (old && l.id > old && l.count > 0) {
            show(tr('nt_pics', 'New pictures: {sat}').replace('{sat}', l.sat), hhmm(l.start),
                 '/captures/listImages?pass_id=' + l.id, 'cap-' + l.id, l.thumb);
          }
        });
      }
      save(SEEN, seen);
    }).catch(function () { /* offline: next time */ });
  }
  poll();
  setInterval(poll, 5 * 60 * 1000);
  document.addEventListener('visibilitychange', function () { if (!document.hidden) poll(); });

  // the Home tab's "Phone app" card
  var card = document.getElementById('pwa-card');
  if (!card) return;
  var $ = function (id) { return document.getElementById(id); };
  var standalone = window.matchMedia('(display-mode: standalone)').matches || navigator.standalone;
  var ios = /iphone|ipad|ipod/i.test(navigator.userAgent);
  var deferred = null;
  window.addEventListener('beforeinstallprompt', function (e) {
    e.preventDefault(); deferred = e; $('pwa-install').hidden = false;
  });
  $('pwa-install').addEventListener('click', function () {
    if (!deferred) return;
    deferred.prompt(); deferred.userChoice.then(function () { deferred = null; $('pwa-install').hidden = true; });
  });
  $('pwa-installed').hidden = !standalone;
  $('pwa-ios').hidden = !(ios && !standalone);
  $('pwa-insecure').hidden = window.isSecureContext;
  var box = $('pwa-notify');
  box.hidden = !canNotify;
  if (!canNotify) return;
  function paint() {
    var granted = Notification.permission === 'granted';
    $('nt-on').checked = cfg.on && granted;
    $('nt-denied').hidden = Notification.permission !== 'denied';
    ['nt-lead', 'nt-weather', 'nt-amateur', 'nt-pictures'].forEach(function (id) { $(id).disabled = !(cfg.on && granted); });
    $('nt-lead').value = String(cfg.lead || 10);
    $('nt-weather').checked = cfg.weather !== false;
    $('nt-amateur').checked = cfg.amateur !== false;
    $('nt-pictures').checked = cfg.pictures !== false;
  }
  $('nt-on').addEventListener('change', function () {
    if (!this.checked) { cfg.on = false; save(KEY, cfg); paint(); return; }
    Notification.requestPermission().then(function (p) {
      cfg.on = p === 'granted'; save(KEY, cfg); paint();
      if (cfg.on) {
        show(tr('nt_test', 'Notifications are on'), tr('nt_test_body', 'You will hear about passes and new pictures while the panel is open.'), '/home', 'rd1-test');
        poll();
      }
    });
  });
  $('nt-lead').addEventListener('change', function () { cfg.lead = parseInt(this.value, 10) || 10; save(KEY, cfg); poll(); });
  ['weather', 'amateur', 'pictures'].forEach(function (k) {
    $('nt-' + k).addEventListener('change', function () { cfg[k] = this.checked; save(KEY, cfg); poll(); });
  });
  paint();
})();
