/*
 * Daily map (v1.6.0): one day's passes on a live map, for Views/Daily/index.html.
 *
 * The page gives the day in #dm-map's data-day: the passes (state, saved ground track, APRS
 * stations, SSTV pictures), the station and the orbits (App/Static/orbits.tle). A pass without a
 * saved track (to come, or one that recorded nothing) is drawn from its orbit with satellite.js.
 * Today, every second, the satellites in range move along their tracks with their reception
 * footprint, and a pass about to start or in progress is picked by itself.
 *
 * The map is azimuthal equidistant around the station (distances from it are true), zoomable
 * (wheel with Ctrl, pinch, the buttons). Base layers sit in one zoom group with non-scaling
 * strokes; markers and labels are placed in screen space (toScreen) at a fixed size.
 */
(function () {
  // each satellite's colour (base.html rd1Sc), from the dark palette: the map is always dark
  var SC = function (name) { return window.rd1Sc ? window.rd1Sc(name, true) : '#a78bfa'; };
  'use strict';
  var box = document.getElementById('dm-map');
  if (!box || !window.d3) { return; }
  var DAY;
  try { DAY = JSON.parse(box.getAttribute('data-day')); } catch (e) { return; }
  var T = function (k, d) { return (window.tr ? window.tr(k, d) : d); };
  var OBS = DAY.observer, PASSES = DAY.passes || [];
  var RANGE = 26;           // degrees of great circle: the area shown, about a satellite's horizon
  var STEP = 10;            // seconds between computed track points
  var R_EARTH = 6371;
  var sel = -1, userPicked = false, transform = d3.zoomIdentity;

  // ---- orbits: name line + two element lines, by upper-case name
  var SATREC = {};
  (DAY.tle || '').split(/\r?\n/).reduce(function (acc, l) {
    l = l.replace(/\s+$/, '');
    if (!l) { return acc; }
    if (l[0] === '1' && l[1] === ' ' && acc.name) { acc.l1 = l; }
    else if (l[0] === '2' && l[1] === ' ' && acc.l1) {
      try { SATREC[acc.name.toUpperCase()] = satellite.twoline2satrec(acc.l1, l); } catch (e) { /* bad lines */ }
      acc.name = null; acc.l1 = null;
    } else { acc.name = l.trim(); acc.l1 = null; }
    return acc;
  }, { name: null, l1: null });

  function where(satrec, t) {
    var pv = satellite.propagate(satrec, new Date(t * 1000));
    if (!pv || !pv.position) { return null; }
    var g = satellite.eciToGeodetic(pv.position, satellite.gstime(new Date(t * 1000)));
    return { lon: satellite.degreesLong(g.longitude), lat: satellite.degreesLat(g.latitude), alt: g.height };
  }
  function lookAngle(satrec, t) {
    var pv = satellite.propagate(satrec, new Date(t * 1000));
    if (!pv || !pv.position) { return null; }
    var obs = { longitude: satellite.degreesToRadians(OBS.lon), latitude: satellite.degreesToRadians(OBS.lat), height: 0.1 };
    var ecf = satellite.eciToEcf(pv.position, satellite.gstime(new Date(t * 1000)));
    var la = satellite.ecfToLookAngles(obs, ecf);
    return { az: satellite.radiansToDegrees(la.azimuth), el: satellite.radiansToDegrees(la.elevation) };
  }
  // great-circle radius (deg) of the area a satellite at alt km sees above the horizon
  function footprint(alt) { return 180 / Math.PI * Math.acos(R_EARTH / (R_EARTH + alt)); }

  PASSES.forEach(function (p) {
    p.rec = SATREC[String(p.sat).toUpperCase()] || null;
    if ((!p.track || p.track.length < 2) && p.rec) {
      p.track = [];
      for (var t = p.start; t <= p.end; t += STEP) {
        var w = where(p.rec, t);
        if (w) { p.track.push([w.lon, w.lat]); }
      }
      p.computed = true;
    }
    p.future = p.state === 'scheduled' || p.state === 'skipped';
    p.dashed = p.future || p.state === 'nothing' || p.state === 'missed' || p.state === 'failed';
  });

  // ---- map
  var svg, gZoom, gTop, proj, path, zoom, W = 0, H = 0, world = null;

  function build() {
    box.innerHTML = '';
    W = box.clientWidth; H = box.clientHeight;
    proj = d3.geoAzimuthalEquidistant().rotate([-OBS.lon, -OBS.lat]).clipAngle(RANGE + 14)
      .fitExtent([[10, 10], [W - 10, H - 10]], d3.geoCircle().center([OBS.lon, OBS.lat]).radius(RANGE)());
    path = d3.geoPath(proj);
    svg = d3.select(box).append('svg').attr('viewBox', '0 0 ' + W + ' ' + H).attr('class', 'dm-svg');
    gZoom = svg.append('g').attr('class', 'dm-zoom');
    gZoom.append('path').attr('class', 'dm-sea').attr('d', path({ type: 'Sphere' }));
    gZoom.append('path').attr('class', 'dm-grat').attr('d', path(d3.geoGraticule10()));
    if (world) {
      gZoom.append('path').attr('class', 'dm-land').attr('d', path(world.land));
      gZoom.append('path').attr('class', 'dm-border').attr('d', path(world.borders));
    }
    // distance rings from the station, 1000 km apart
    [1000, 2000, 3000].forEach(function (km) {
      gZoom.append('path').attr('class', 'dm-ring')
        .attr('d', path(d3.geoCircle().center([OBS.lon, OBS.lat]).radius(km / R_EARTH * 180 / Math.PI)()));
    });
    var gTracks = gZoom.append('g').attr('class', 'dm-tracks');
    PASSES.forEach(function (p, i) {
      if (!p.track || p.track.length < 2) { return; }
      var d = path({ type: 'LineString', coordinates: p.track });
      var cls = 'dm-track' + (p.dashed ? ' dashed' : '') + ' st-' + p.state;
      gTracks.append('path').attr('class', cls).attr('data-i', i).attr('d', d).style('--sc', SC(p.sat));
      gTracks.append('path').attr('class', 'dm-hit').attr('data-i', i).attr('d', d)
        .on('click', function (ev) { ev.stopPropagation(); pick(i, true); });
    });
    gZoom.append('g').attr('class', 'dm-foot');     // live footprints
    gTop = svg.append('g').attr('class', 'dm-top');
    zoom = d3.zoom().scaleExtent([0.6, 30])
      .filter(function (ev) { return ev.type === 'wheel' ? (ev.ctrlKey || document.fullscreenElement) : !ev.button; })
      .on('zoom', function (ev) { transform = ev.transform; gZoom.attr('transform', transform); drawTop(); });
    svg.call(zoom).on('dblclick.zoom', null);
    svg.on('click', function () { if (sel >= 0) { pick(-1, true); } });
    svg.call(zoom.transform, transform);
    style();
    drawTop();
  }

  function toScreen(lonlat) {
    var xy = proj(lonlat);
    return xy ? transform.apply(xy) : null;
  }

  // closest point of a track to the station (where the label goes)
  function closest(track) {
    var best = null, bd = 1e9;
    track.forEach(function (q) {
      var d = d3.geoDistance(q, [OBS.lon, OBS.lat]);
      if (d < bd) { bd = d; best = q; }
    });
    return best;
  }

  // labels, arrows, APRS stations, the station and the live satellites, in screen space
  function drawTop() {
    if (!gTop) { return; }
    gTop.selectAll('*').remove();
    var now = Date.now() / 1000, labels = [];
    PASSES.forEach(function (p, i) {
      if (!p.track || p.track.length < 2) { return; }
      var faded = sel >= 0 && sel !== i;
      var g = gTop.append('g').attr('class', 'dm-pass' + (faded ? ' faded' : '') + (sel === i ? ' is-sel' : '')).style('--sc', SC(p.sat));
      var a = toScreen(p.track[p.track.length - 2]), b = toScreen(p.track[p.track.length - 1]);
      if (a && b) {
        var ang = Math.atan2(b[1] - a[1], b[0] - a[0]) * 180 / Math.PI;
        g.append('path').attr('class', 'dm-tip').attr('d', 'M0,0 L-11,-5 L-11,5 Z')
          .attr('transform', 'translate(' + b[0] + ',' + b[1] + ') rotate(' + ang + ')');
      }
      var c = toScreen(closest(p.track));
      if (c) { labels.push({ g: g, x: c[0], y: c[1], text: p.sat + ' ' + hm(p.start), i: i }); }
      // APRS stations heard on this pass
      if (!faded) {
        (p.stations || []).forEach(function (s) {
          var xy = toScreen([s.lon, s.lat]);
          if (!xy) { return; }
          g.append('circle').attr('class', 'dm-aprs').attr('cx', xy[0]).attr('cy', xy[1]).attr('r', 3.5);
          if (sel === i || transform.k > 2.5) {
            g.append('text').attr('class', 'dm-call').attr('x', xy[0] + 5).attr('y', xy[1] - 4).text(s.call);
          }
        });
      }
    });
    // pass labels: off the station's star, and skip one that would sit on an earlier one
    var home = toScreen([OBS.lon, OBS.lat]), placed = home ? [{ x: home[0] + 4, y: home[1], w: 26 }] : [];
    labels.forEach(function (l) {
      if (home && Math.abs(l.x - home[0]) < 70 && Math.abs(l.y - home[1]) < 14) { l.y = home[1] + 20; }
    });
    labels.sort(function (x, y) { return (x.i === sel ? -1 : 0) - (y.i === sel ? -1 : 0); });
    labels.forEach(function (l) {
      var w = l.text.length * 6.6 + 10;
      var hit = placed.some(function (q) { return Math.abs(q.x - l.x) < (q.w + w) / 2 && Math.abs(q.y - l.y) < 16; });
      if (hit && l.i !== sel) { return; }
      placed.push({ x: l.x, y: l.y, w: w });
      l.g.append('text').attr('class', 'dm-label').attr('x', l.x + 8).attr('y', l.y + 4).text(l.text)
        .on('click', function (ev) { ev.stopPropagation(); pick(l.i, true); });
    });
    // this station
    var o = toScreen([OBS.lon, OBS.lat]);
    if (o) {
      gTop.append('path').attr('class', 'dm-home').attr('transform', 'translate(' + o[0] + ',' + o[1] + ')')
        .attr('d', d3.symbol().type(d3.symbolStar).size(170)());
    }
    // today: the satellites in range now, with their footprints
    var foot = gZoom.select('.dm-foot');
    foot.selectAll('*').remove();
    if (DAY.today) {
      PASSES.forEach(function (p, i) {
        if (!p.rec || now < p.start - 30 || now > p.end + 30) { return; }
        var w = where(p.rec, now);
        if (!w) { return; }
        foot.append('path').attr('class', 'dm-fp').style('--sc', SC(p.sat))
          .attr('d', path(d3.geoCircle().center([w.lon, w.lat]).radius(footprint(w.alt))()));
        var xy = toScreen([w.lon, w.lat]);
        if (!xy) { return; }
        var g = gTop.append('g').attr('class', 'dm-now').style('--sc', SC(p.sat))
          .attr('transform', 'translate(' + xy[0] + ',' + xy[1] + ')')
          .on('click', function (ev) { ev.stopPropagation(); pick(i, true); });
        g.append('circle').attr('class', 'dm-pulse').attr('r', 7);
        g.append('circle').attr('class', 'dm-dot').attr('r', 6);
        g.append('text').attr('class', 'dm-now-label').attr('x', 10).attr('y', -9).text(p.sat);
      });
    }
  }

  function style() {
    if (!gZoom) { return; }
    gZoom.selectAll('.dm-track').classed('faded', function () { return sel >= 0 && +this.getAttribute('data-i') !== sel; })
      .classed('is-sel', function () { return +this.getAttribute('data-i') === sel; });
    // the picked track on top
    var t = gZoom.select('.dm-track[data-i="' + sel + '"]').node();
    if (t) { t.parentNode.appendChild(t); }
  }

  // ---- side list and details
  var detail = document.getElementById('dm-detail');
  var allBtn = document.getElementById('dm-all');
  var rows = Array.prototype.slice.call(document.querySelectorAll('.dm-row'));
  rows.forEach(function (r) { r.addEventListener('click', function () { pick(+r.getAttribute('data-i'), true, true); }); });
  if (allBtn) { allBtn.addEventListener('click', function () { pick(-1, true); }); }

  function hm(t) {
    var d = new Date(t * 1000);
    return ('0' + d.getHours()).slice(-2) + ':' + ('0' + d.getMinutes()).slice(-2);
  }
  function esc(s) { return String(s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function mins(s) { return s >= 3600 ? Math.floor(s / 3600) + ' ' + T('unit_h', 'h') + ' ' + Math.round(s % 3600 / 60) + ' ' + T('unit_min', 'min') : Math.max(1, Math.round(s / 60)) + ' ' + T('unit_min', 'min'); }

  var STATE = {
    decoded: ['fa-check', T('dm_st_decoded', 'Decoded')],
    nothing: ['fa-times', T('f_nothing', 'Nothing decoded')],
    recording: ['fa-circle', T('dm_st_recording', 'Recording now')],
    scheduled: ['fa-clock', T('dm_st_scheduled', 'Scheduled')],
    skipped: ['fa-ban', T('dm_st_skipped', 'Not scheduled (another pass is recorded)')],
    failed: ['fa-times', T('dm_st_failed', 'Not recorded')],
    missed: ['fa-times', T('dm_st_missed', 'Not recorded')]
  };

  function renderDetail() {
    if (!detail) { return; }
    if (sel < 0) { detail.hidden = true; if (allBtn) { allBtn.hidden = true; } return; }
    var p = PASSES[sel], now = Date.now() / 1000, state = p.state;
    if (state === 'scheduled' && DAY.today && now >= p.start && now <= p.end) { state = 'recording'; }
    var st = STATE[state] || STATE.missed;
    var h = '<div class="dm-d-head"><span class="sat-chip sat-c sc-' + window.rd1Sc(p.sat) + '">' + esc(p.sat) + '</span>' +
            '<span class="dm-d-time">' + hm(p.start) + '–' + hm(p.end) + '</span>' +
            '<button type="button" class="dm-d-close" aria-label="' + esc(T('dm_all', 'Show all')) + '">&times;</button></div>';
    var stText = st[1];
    if (state === 'failed' && p.fail) { stText = T('fail_' + p.fail, stText); }
    h += '<div class="dm-d-state st-' + state + '"><i class="' + (state === 'scheduled' ? 'far ' : 'fas ') + st[0] + '"></i> ' + esc(stText);
    if (state === 'scheduled' && p.start > now && DAY.today) { h += ' · ' + esc(T('dm_in', 'in {t}').replace('{t}', mins(p.start - now))); }
    h += '</div>';
    var facts = [[T('max_elev', 'Max elevation'), (p.max_elev != null ? p.max_elev + '°' : '–')],
                 [T('dm_length', 'Length'), mins(p.end - p.start)]];
    if (p.dir) { facts.push([T('dm_direction', 'Direction'), p.dir]); }
    if (p.quality != null && p.quality !== '') { facts.push([T('quality', 'Quality'), Math.round(p.quality) + ' %']); }
    if (p.stations && p.stations.length) { facts.push(['APRS', p.stations.length + ' ' + T('dm_stations', 'stations')]); }
    if (p.voice) { facts.push([T('voice_tag', 'voice'), '✓']); }
    if (DAY.today && p.rec && now >= p.start && now <= p.end) {
      var la = lookAngle(p.rec, now);
      if (la) { facts.push([T('dm_now', 'Now'), Math.round(la.el) + '° · ' + Math.round((la.az + 360) % 360) + '°']); }
      facts.push([T('dm_left', 'Left'), mins(p.end - now)]);
    }
    h += '<dl class="dm-d-facts">' + facts.map(function (f) { return '<div><dt>' + esc(f[0]) + '</dt><dd>' + esc(f[1]) + '</dd></div>'; }).join('') + '</dl>';
    if (p.pictures && p.pictures.length) {
      h += '<div class="dm-d-pics">' + p.pictures.map(function (pic) {
        return '<a href="' + esc(pic.image) + '" data-pic="' + esc(pic.image) + '"><img src="' + esc(pic.thumb) + '" alt="SSTV" loading="lazy"></a>';
      }).join('') + '</div>';
    }
    if (p.computed && !p.future && p.state !== 'recording') { h += '<p class="dm-d-note">' + esc(T('dm_track_orbit', 'Track worked out from the current orbit')) + '</p>'; }
    if (p.id) { h += '<a class="dm-d-open" href="/captures/listImages?pass_id=' + p.id + '">' + esc(T('open_capture', 'Open this capture')) + ' <i class="fas fa-arrow-right"></i></a>'; }
    else if (p.track && p.track.length) { h += '<a class="dm-d-open" href="/satellite#pass=' + encodeURIComponent(p.sat) + '|' + p.start + '|' + p.end + '">' + esc(T('dm_on_sat', 'On the Satellites tab')) + ' <i class="fas fa-arrow-right"></i></a>'; }
    detail.innerHTML = h;
    detail.hidden = false;
    if (allBtn) { allBtn.hidden = false; }
    detail.querySelector('.dm-d-close').addEventListener('click', function () { pick(-1, true); });
    // a picture opens in the image viewer through its card in the pictures grid below
    Array.prototype.forEach.call(detail.querySelectorAll('[data-pic]'), function (a) {
      a.addEventListener('click', function (ev) {
        var card = document.querySelector('#dm-pics a.cap-card[href="' + a.getAttribute('data-pic').replace(/"/g, '\\"') + '"]');
        if (card) { ev.preventDefault(); card.click(); }
      });
    });
  }

  function pick(i, byUser, fromList) {
    if (byUser) { userPicked = i >= 0; }
    sel = i;
    rows.forEach(function (r) { r.classList.toggle('is-sel', +r.getAttribute('data-i') === sel); });
    style();
    drawTop();
    renderDetail();
    if (sel >= 0 && fromList && window.innerWidth < 992) { box.scrollIntoView({ behavior: 'smooth', block: 'center' }); }
    if (sel >= 0 && byUser) { focusPass(sel); }
  }

  // zoom so the picked pass's track and the station fit
  function focusPass(i) {
    var p = PASSES[i];
    if (!p.track || p.track.length < 2 || !svg) { return; }
    var pts = p.track.map(proj).filter(Boolean).concat([proj([OBS.lon, OBS.lat])]);
    var x0 = d3.min(pts, function (q) { return q[0]; }), x1 = d3.max(pts, function (q) { return q[0]; });
    var y0 = d3.min(pts, function (q) { return q[1]; }), y1 = d3.max(pts, function (q) { return q[1]; });
    var k = Math.max(1, Math.min(4, 0.8 / Math.max((x1 - x0) / W, (y1 - y0) / H)));
    var t = d3.zoomIdentity.translate(W / 2, H / 2).scale(k).translate(-(x0 + x1) / 2, -(y0 + y1) / 2);
    svg.transition().duration(500).call(zoom.transform, t);
  }

  // ---- today: rows and the moving satellites follow the clock
  function tick() {
    var now = Date.now() / 1000;
    if (!userPicked) {
      var live = -1;
      PASSES.forEach(function (p, i) { if (live < 0 && now >= p.start - 120 && now <= p.end) { live = i; } });
      if (live !== sel) { pick(live, false); }
    }
    rows.forEach(function (r) {
      var p = PASSES[+r.getAttribute('data-i')];
      r.classList.toggle('is-now', now >= p.start && now <= p.end);
      r.classList.toggle('is-past', now > p.end);
    });
    drawTop();
    if (sel >= 0 && now >= PASSES[sel].start - 120 && now <= PASSES[sel].end + 5) { renderDetail(); }
  }

  // ---- buttons, resize, start
  function zoomBy(f) { if (svg) { svg.transition().duration(250).call(zoom.scaleBy, f); } }
  document.getElementById('dm-zin').addEventListener('click', function () { zoomBy(1.6); });
  document.getElementById('dm-zout').addEventListener('click', function () { zoomBy(1 / 1.6); });
  document.getElementById('dm-zreset').addEventListener('click', function () { if (svg) { svg.transition().duration(350).call(zoom.transform, d3.zoomIdentity); } });
  var rt;
  window.addEventListener('resize', function () {
    clearTimeout(rt);
    rt = setTimeout(function () { if (box.clientWidth !== W || box.clientHeight !== H) { transform = d3.zoomIdentity; build(); renderDetail(); } }, 200);
  });

  // the strip of days: the one shown in view
  var cur = document.querySelector('.dm-chip.is-cur');
  if (cur && cur.parentNode.scrollWidth > cur.parentNode.clientWidth) {
    cur.parentNode.scrollLeft = cur.offsetLeft - cur.parentNode.clientWidth / 2 + cur.clientWidth / 2;
  }

  function start() {
    build();
    if (DAY.today) { tick(); setInterval(tick, 1000); }
  }
  d3.json(box.getAttribute('data-world')).then(function (topo) {
    var c = topo.objects.countries;
    world = { land: topojson.merge(topo, c.geometries), borders: topojson.mesh(topo, c, function (a, b) { return a !== b; }) };
    start();
  }).catch(function () { start(); });
})();
