/* The 3D model on the About page's Antennas tab (#ant-3d): the antenna's wires from the same wire
   model as the gain pattern (RD1_ANT.model() in antennas.js), a mast, the feed coax and phasing
   line, the reflector screen, sizes as labels and the gain pattern drawn as a balloon around it.
   three.js comes from the CDN (data-three) and is loaded only when the 3D view is shown.
   Axes of the model: x north, y east, z up (mm); in three.js: X east, Y up, Z south, in
   wavelengths. Drag turns it, pinch or Ctrl+wheel (any wheel in full screen) zooms. */
(function () {
  'use strict';
  var box = document.getElementById('ant-3d');
  if (!box) return;
  var T = function (k, d) { return (window.tr ? window.tr(k, d) : d); };
  var THREE = null, loading = false, failed = false;
  var renderer, scene, camera, grpAnt, grpPat, labelsEl, canvasWrap, M = null;
  var view = { th: 0.75, ph: 1.05, dist: 3, tgt: [0, 0, 0] };   // camera around the target
  var opt = { pattern: true, labels: true, spin: false };
  try { var sv = JSON.parse(localStorage.getItem('rd1-ant3d') || 'null'); if (sv) for (var k in opt) if (typeof sv[k] === 'boolean') opt[k] = sv[k]; } catch (e) {}
  function saveOpt() { try { localStorage.setItem('rd1-ant3d', JSON.stringify(opt)); } catch (e) {} }
  var labels = [], ext = 1, raf = 0, dirty = true, current = '3d';

  // ---------- the frame: canvas, toolbar, labels layer ----------
  box.innerHTML = '<div class="a3-stage"><div class="a3-canvas"></div><div class="a3-labels"></div>' +
    '<div class="a3-msg"></div>' +
    '<div class="a3-legend"></div>' +
    '<div class="a3-tools a3-tl"><button type="button" data-o="pattern"></button><button type="button" data-o="labels"></button><button type="button" data-o="spin"></button></div>' +
    '<div class="a3-tools a3-tr"><button type="button" class="a3-fs" aria-label=""><i class="fas fa-expand"></i></button></div>' +
    '<div class="a3-tools a3-views"><button type="button" data-view="3d"></button><button type="button" data-view="top"></button>' +
    '<button type="button" data-view="front"></button><button type="button" data-view="side"></button><button type="button" data-view="feed"></button></div>' +
    '<div class="a3-hint"></div></div>';
  var stage = box.querySelector('.a3-stage');
  canvasWrap = box.querySelector('.a3-canvas');
  labelsEl = box.querySelector('.a3-labels');
  var msg = box.querySelector('.a3-msg'), legend = box.querySelector('.a3-legend');
  var VIEWS = { '3d': ['ant_3d_iso', '3D'], top: ['ant_3d_top', 'Top'], front: ['ant_3d_front', 'Front'], side: ['ant_3d_side', 'Side'], feed: ['ant_3d_feed', 'Feed'] };
  box.querySelectorAll('[data-view]').forEach(function (b) {
    var v = VIEWS[b.getAttribute('data-view')]; b.textContent = T(v[0], v[1]);
  });
  var OPTS = { pattern: ['ant_3d_pattern', 'Pattern', 'fa-globe'], labels: ['ant_3d_labels', 'Sizes', 'fa-ruler'], spin: ['ant_3d_spin', 'Turn', 'fa-sync-alt'] };
  box.querySelectorAll('[data-o]').forEach(function (b) {
    var o = OPTS[b.getAttribute('data-o')];
    b.innerHTML = '<i class="fas ' + o[2] + '"></i> <span></span>';
    b.querySelector('span').textContent = T(o[0], o[1]);
  });
  box.querySelector('.a3-hint').textContent = T('ant_3d_hint', 'Drag to turn · pinch or Ctrl+wheel to zoom');
  var fsBtn = box.querySelector('.a3-fs');
  fsBtn.setAttribute('aria-label', T('ant_3d_full', 'Full screen')); fsBtn.title = fsBtn.getAttribute('aria-label');
  var fsToggle = window.RD1FS ? window.RD1FS.bind(stage, function (on) {
    stage.classList.toggle('is-fs', on);
    fsBtn.innerHTML = '<i class="fas fa-' + (on ? 'compress' : 'expand') + '"></i>';
    setTimeout(resize, 60);
  }) : null;
  fsBtn.addEventListener('click', function () { if (fsToggle) fsToggle(); });
  function showOpts() {
    box.querySelectorAll('[data-o]').forEach(function (b) { b.classList.toggle('active', !!opt[b.getAttribute('data-o')]); });
    box.querySelectorAll('[data-view]').forEach(function (b) { b.classList.toggle('active', b.getAttribute('data-view') === current); });
  }
  box.addEventListener('click', function (e) {
    var b = e.target.closest('[data-o]');
    if (b) { var o = b.getAttribute('data-o'); opt[o] = !opt[o]; saveOpt(); showOpts(); if (o === 'pattern') { buildPattern(); setCam(current); } if (o === 'labels') placeLabels(); dirty = true; loop(); return; }
    b = e.target.closest('[data-view]');
    if (b) { setCam(b.getAttribute('data-view')); }
  });

  // ---------- loading three.js ----------
  function need() {
    if (THREE || loading || failed) return;
    loading = true;
    msg.textContent = T('dm_loading', 'Loading…');
    var url = box.getAttribute('data-three');
    var ok = (function () { try { var c = document.createElement('canvas'); return !!(c.getContext('webgl2') || c.getContext('webgl')); } catch (e) { return false; } })();
    if (!ok) { fail(); return; }
    import(url).then(function (m) { THREE = m; loading = false; msg.textContent = ''; init(); refresh(); })
      .catch(function () { fail(); });
  }
  function fail() {
    failed = true; loading = false;
    msg.textContent = T('ant_3d_nogl', 'The 3D model can’t be shown in this browser. The drawing is still there: choose Drawing above.');
  }

  // ---------- scene ----------
  var C = {};
  function init() {
    renderer = new THREE.WebGLRenderer({ antialias: true, alpha: false });
    renderer.setPixelRatio(Math.min(2, window.devicePixelRatio || 1));
    canvasWrap.appendChild(renderer.domElement);
    scene = new THREE.Scene();
    scene.background = new THREE.Color(0x0b1220);
    camera = new THREE.PerspectiveCamera(40, 1, 0.01, 200);
    scene.add(new THREE.HemisphereLight(0xcfe2ff, 0x1a2233, 1.6));
    var d1 = new THREE.DirectionalLight(0xffffff, 1.6); d1.position.set(3, 5, 4); scene.add(d1);
    var d2 = new THREE.DirectionalLight(0x88aaff, 0.6); d2.position.set(-4, 2, -3); scene.add(d2);
    C.copper = new THREE.MeshStandardMaterial({ color: 0xd98a4a, metalness: 0.75, roughness: 0.32 });
    C.copper2 = new THREE.MeshStandardMaterial({ color: 0x9fb4cc, metalness: 0.8, roughness: 0.3 });
    C.mast = new THREE.MeshStandardMaterial({ color: 0xdfe6ee, metalness: 0, roughness: 0.6, transparent: true, opacity: 0.55 });
    C.coax = new THREE.MeshStandardMaterial({ color: 0x1b1e24, metalness: 0.1, roughness: 0.7 });
    C.phase = new THREE.MeshStandardMaterial({ color: 0x2bb673, metalness: 0.1, roughness: 0.6 });
    C.refl = new THREE.LineBasicMaterial({ color: 0x8fa3bd, transparent: true, opacity: 0.8 });
    C.hub = new THREE.MeshStandardMaterial({ color: 0xf2f2f2, roughness: 0.5, transparent: true, opacity: 0.45 });
    C.core = new THREE.MeshStandardMaterial({ color: 0xffb066, metalness: 0.9, roughness: 0.25 });
    C.braid = new THREE.MeshStandardMaterial({ color: 0xb9c2cc, metalness: 0.85, roughness: 0.45 });
    grpAnt = new THREE.Group(); grpPat = new THREE.Group();
    scene.add(grpAnt); scene.add(grpPat);
    controls();
    new ResizeObserver(resize).observe(stage);
    resize();
    showOpts();
  }
  function resize() {
    if (!renderer) return;
    var w = stage.clientWidth, h = stage.clientHeight;
    renderer.setSize(w, h, false);
    renderer.domElement.style.width = w + 'px'; renderer.domElement.style.height = h + 'px';
    camera.aspect = w / Math.max(1, h); camera.updateProjectionMatrix();
    dirty = true; loop();
  }

  // the model's (x north, y east, z up) mm → three.js (east, up, south) in wavelengths
  var S = 1;
  function V(p) { return new THREE.Vector3(p[1] * S, p[2] * S, -p[0] * S); }
  function same(a, b) { return Math.abs(a[0] - b[0]) + Math.abs(a[1] - b[1]) + Math.abs(a[2] - b[2]) < 1e-6; }
  function clear(g) {
    while (g.children.length) {
      var c = g.children.pop();
      if (c.geometry) c.geometry.dispose();
    }
  }
  function tube(pts, rad, mat, closed) {
    var path = new THREE.CurvePath();
    for (var i = 1; i < pts.length; i++) path.add(new THREE.LineCurve3(pts[i - 1], pts[i]));
    var g = new THREE.TubeGeometry(path, Math.max(2, (pts.length - 1) * 2), rad, 10, !!closed);
    return new THREE.Mesh(g, mat);
  }
  function rod(a, b, rad, mat) { return tube([a, b], rad, mat); }
  // a coax end at c (model mm) opened into its centre conductor (to t[0]) and braid (to t[1]),
  // labelled in the Feed view
  function leads(c, t, rad, quiet) {
    var U = C.U, up = [c[0], c[1], c[2] + U];
    grpAnt.add(tube([V(c), V(up)], rad * 1.05, C.braid));
    grpAnt.add(tube([V(up), V([(t[1][0] + c[0]) / 2, (t[1][1] + c[1]) / 2, up[2] + 0.9 * U]), V(t[1])], rad * 0.55, C.braid));
    grpAnt.add(tube([V(up), V([(t[0][0] + c[0]) / 2, (t[0][1] + c[1]) / 2, up[2] + 1.4 * U]), V(t[0])], rad * 0.32, C.core));
    if (!quiet) {
      // each label beside its lead, the centre one on the far side from the braid
      // (terminals on the axis, as on the Lindenblad's vertical dipole: out to either side at their own height)
      var away = function (q, k, side) {
        var n = Math.hypot(q[0], q[1]);
        if (!n) return [side * U * 2.5, 0, q[2]];
        return [q[0] + q[0] / n * U * k, q[1] + q[1] / n * U * k, up[2] + U * 0.6];
      };
      labels.push({ p: away(t[0], 1.2, 1), t: T('ant_3d_core', 'Centre'), feed: true, cls: 'a3-core' });
      labels.push({ p: away(t[1], 1.2, -1), t: T('ant_3d_braid', 'Braid'), feed: true, cls: 'a3-braid' });
      labels.push({ p: [c[0], c[1], c[2] - U * 1.5], t: T('ant_3d_coax', 'Coax to the receiver'), feed: true });
    }
  }
  // the antenna's size in wavelengths, from its wires
  function ext0(w) {
    var lo = [1e9, 1e9, 1e9], hi = [-1e9, -1e9, -1e9];
    w.forEach(function (sg) { sg.forEach(function (p) { for (var k = 0; k < 3; k++) { lo[k] = Math.min(lo[k], p[k]); hi[k] = Math.max(hi[k], p[k]); } }); });
    return Math.max(hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]) * S;
  }

  // ---------- the antenna ----------
  // fine: true sizes for the Feed close-up; otherwise thin parts are drawn thicker so they show
  var built = null;
  function buildAntenna(fine) {
    built = !!fine;
    clear(grpAnt);
    labels = [];
    var r = M.r, lam = r.lam, w = M.wires, type = M.type;
    S = 1 / lam;
    var d = (M.p.d || M.p.dia || lam / 250) / 2 * S;
    var E0 = ext0(w); if (!fine) d = Math.max(d, 0.004, E0 * 0.016);
    var mastR = fine ? 16 * S : Math.max(d * 3.2, 0.012);
    // join the wires into paths where one ends where the next starts
    var paths = [], cur = null;
    w.forEach(function (seg) {
      if (cur && same(cur[cur.length - 1], seg[0])) cur.push(seg[1]);
      else { cur = [seg[0], seg[1]]; paths.push(cur); }
    });
    var lo = [1e9, 1e9, 1e9], hi = [-1e9, -1e9, -1e9];
    // dipole-fed antennas: a small gap at the feed point, so the coax leads have terminals to go to
    var LIND = type === 'lindenblad';
    var FEED = type === 'dipole' || type === 'vdipole' || type === 'turnstile' || type === 'crossv' || LIND;
    var gapmm = Math.max(0.012 * lam, 2.5 * d / S), terms = [], draw = [];
    C.U = gapmm;
    var toward = function (pt) { var n = Math.hypot(pt[0], pt[1], pt[2]) || 1; return [pt[0] / n * gapmm, pt[1] / n * gapmm, pt[2] / n * gapmm]; };
    paths.forEach(function (pth, i) {
      var k = -1;
      if (FEED) pth.forEach(function (q, j) { if (Math.hypot(q[0], q[1], q[2]) < 1e-6) k = j; });
      if (k > 0 && k < pth.length - 1) {
        var t1 = toward(pth[k - 1]), t2 = toward(pth[k + 1]);
        draw.push({ p: pth.slice(0, k).concat([t1]), e: i });
        draw.push({ p: [t2].concat(pth.slice(k + 1)), e: i });
        terms.push([t1, t2]);
      } else draw.push({ p: pth, e: i });
    });
    if (type === 'dipole' && paths.length === 2) terms = [[paths[0][paths[0].length - 1], paths[1][0]]];
    draw.forEach(function (it) {
      it.p.forEach(function (p) { for (var k = 0; k < 3; k++) { lo[k] = Math.min(lo[k], p[k]); hi[k] = Math.max(hi[k], p[k]); } });
      // crossed antennas: the second element in a lighter metal, so the two read apart
      var second = (type === 'turnstile' || type === 'crossv' || type === 'eggbeater') && it.e >= paths.length / 2;
      // crossed antennas: the second element in a lighter metal, so the two read apart; the
      // Lindenblad's wires (the pattern model's four dipoles) are its unconnected parasitic wires
      grpAnt.add(tube(it.p.map(V), d, second || LIND ? C.copper2 : C.copper));
    });
    if (LIND) {
      // the fed vertical dipole in the middle (not in the pattern model), with its centre gap
      var half = r.parts[0].mm, g = fine ? Math.max(r.parts[3].mm - 2 * half, 1) : 2 * gapmm;
      [[g / 2, g / 2 + half], [-g / 2, -g / 2 - half]].forEach(function (z) {
        grpAnt.add(tube([V([0, 0, z[0]]), V([0, 0, z[1]])], d, C.copper));
        lo[2] = Math.min(lo[2], z[1]); hi[2] = Math.max(hi[2], z[1]);
      });
      terms = [[[0, 0, g / 2], [0, 0, -g / 2]]];
      C.lindTip = -g / 2 - half;
      labels.push({ p: [0, 0, g / 2 + half * 0.6], t: T('ant_driven_half', 'Driven dipole half') + ' ' + M.fmt(half) });
      labels.push({ p: [r.parts[2].mm, 0, -r.parts[1].mm * 0.38], t: T('ant_parasitic', 'Parasitic wire') + ' ' + M.fmt(r.parts[1].mm) + ' · ' + T('ant_3d_unfed', 'not connected') });
    }
    ext = Math.max(hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]) * S;
    // the middle of the antenna (three.js coordinates) and the radius that holds it
    C.mid = [0, (lo[2] + hi[2]) / 2 * S, 0];
    C.rad = 0;
    paths.forEach(function (pth) { pth.forEach(function (p) {
      C.rad = Math.max(C.rad, Math.hypot(p[0] * S, p[1] * S, p[2] * S - C.mid[1]));
    }); });
    if (M.screen > 0) C.rad = Math.max(C.rad, Math.hypot(0.5, M.screen * S + C.mid[1]));
    // sizes: each straight element once (the QFH and the eggbeater get their loop sizes)
    var seen = {};
    if (type === 'qfh') {
      [['L', T('ant_big', 'Large loop')], ['S', T('ant_small', 'Small loop')]].forEach(function (x, i) {
        var o = r[x[0]];
        if (!o) return;
        labels.push({ p: [0, (i ? -1 : 1) * o.D / 2, i ? o.H * 0.25 : o.H * 1.02], t: x[1] + ': Ø ' + M.fmt(o.D) + ' · H ' + M.fmt(o.H) });
      });
    } else if (type === 'eggbeater') {
      labels.push({ p: [0, 0, hi[2]], t: T('ant_loop', 'Loop') + ' ' + M.fmt(r.parts[0].mm) });
    } else if (!LIND) {           // (the Lindenblad's two sizes are labelled with the dipole above)
      paths.forEach(function (pth) {
        if (pth.length > 5) return;            // straight pieces only, not curves
        for (var q = 1; q < pth.length; q++) {
          var a = pth[q - 1], b = pth[q], L = Math.sqrt(Math.pow(b[0] - a[0], 2) + Math.pow(b[1] - a[1], 2) + Math.pow(b[2] - a[2], 2));
          if (L < lam / 30) continue;
          var key = Math.round(L);
          if (seen[key]) continue;
          seen[key] = 1;
          labels.push({ p: [a[0] * 0.4 + b[0] * 0.6, a[1] * 0.4 + b[1] * 0.6, a[2] * 0.4 + b[2] * 0.6], t: M.fmt(L) });
        }
      });
    }
    // the boom of the Yagi, else a mast (plastic) below the feed point; the coax down it
    var foot = lo[2] - 0.35 * lam;
    if (type === 'yagi') {
      var e0 = r.els[0], e1 = r.els[r.els.length - 1], ay = M.p.aim * Math.PI / 180;
      var b0 = [Math.cos(ay) * e0.x, 0, Math.sin(ay) * e0.x], b1 = [Math.cos(ay) * e1.x, 0, Math.sin(ay) * e1.x];
      grpAnt.add(rod(V(b0), V(b1), Math.max(d * 2.2, 0.008), C.mast));
      labels.push({ p: [(b0[0] + b1[0]) / 2, -0.04 * lam, (b0[2] + b1[2]) / 2 - 0.03 * lam], t: T('ant_3d_boom', 'Boom') + ' ' + M.fmt(Math.abs(e1.x - e0.x)) });
    } else if (type !== 'jpole') {
      var top = type === 'qfh' ? hi[2] + 0.02 * lam : (LIND ? C.lindTip - C.U : (FEED ? -2.2 * C.U : 0));
      grpAnt.add(rod(V([0, 0, foot]), V([0, 0, top]), mastR, C.mast));
      // a hub where crossed elements meet
      if (type === 'turnstile' || type === 'crossv' || type === 'dipole' || type === 'vdipole') {
        // an insulating block under the feed point (see-through, so the terminals show)
        var hub = new THREE.Mesh(new THREE.BoxGeometry(3 * C.U * S, 0.7 * C.U * S, 3 * C.U * S), C.hub);
        hub.position.copy(V([0, 0, -1.8 * C.U])); grpAnt.add(hub);
      }
      // the feed coax runs down beside the mast from the feed point
      var cx = mastR + (fine ? 6 * S : 0.008), cr = fine ? 2.6 * S : Math.max(0.004, E0 * 0.012);
      var fz = type === 'qfh' ? hi[2] : 0;
      if (FEED && terms.length) {
        if (!fine) cr = Math.min(cr, 0.45 * C.U * S);
        // the coax ends just under the feed: centre conductor to one side of element A, braid to the other
        var cp = [0, -cx / S, -3.6 * C.U];
        grpAnt.add(tube([V(cp), V([0, -cx / S, foot])], cr, C.coax));
        leads(cp, terms[0], cr);
        if (terms.length > 1) {
          // the phasing line: from element A's terminals round to element B's, 90° late
          var pa = [cx / S * 0.7, 0, -3.6 * C.U], pb = [0, cx / S, -3.6 * C.U], arc = [];
          var mid = [(pa[0] + pb[0]) * 1.8, (pa[1] + pb[1]) * 1.8, -9 * C.U];
          for (var u = 0; u <= 20; u++) {
            var tt = u / 20, a1 = (1 - tt) * (1 - tt), a2 = 2 * tt * (1 - tt), a3 = tt * tt;
            arc.push(V([a1 * pa[0] + a2 * mid[0] + a3 * pb[0], a1 * pa[1] + a2 * mid[1] + a3 * pb[1], a1 * pa[2] + a2 * mid[2] + a3 * pb[2]]));
          }
          grpAnt.add(tube(arc, cr * 0.85, C.phase));
          leads(pa, terms[0], cr * 0.85, true);
          leads(pb, terms[1], cr * 0.85, true);
          var ph0 = r.parts.filter(function (x) { return /phas/.test(x.k); })[0];
          labels.push({ p: mid, t: T('ant_3d_phasing', 'Phasing line') + (ph0 ? ' ' + M.fmt(ph0.mm) : ''), cls: 'a3-phase' });
        }
      } else {
        grpAnt.add(tube([V([0, 0, fz]), V([0, -cx / S, fz - 0.04 * lam]), V([0, -cx / S, foot])], cr, C.coax));
      }
    } else {
      // the J-pole's coax at the tap, along the stub
      var tap = (r.parts[2] && r.parts[2].mm) || 0.02 * lam;
      grpAnt.add(tube([V([0, 0, tap]), V([r.spacing / 2, -0.02 * lam, tap]), V([r.spacing / 2, -0.02 * lam, -0.3 * lam])], Math.max(0.004, E0 * 0.012), C.coax));
      foot = -0.3 * lam;
    }
    // the eggbeater: the 90° phasing line as a loop under the loops' feed
    if (type === 'eggbeater') {
      var pr = 0.035 * lam, pts = [];
      for (var i = 0; i <= 24; i++) {
        var a = Math.PI * i / 24;
        pts.push(V([pr * Math.cos(a) * 0.7, pr * Math.cos(a) * 0.7, -pr * Math.sin(a) * 1.4 - 0.01 * lam]));
      }
      grpAnt.add(tube(pts, Math.max(0.004, E0 * 0.01), C.phase));
      var ph = r.parts.filter(function (x) { return /phas/.test(x.k); })[0];
      labels.push({ p: [pr * 0.7, pr * 0.7, -pr * 1.4], t: T('ant_3d_phasing', 'Phasing line') + (ph ? ' ' + M.fmt(ph.mm) : ''), cls: 'a3-phase' });
    }
    // the reflector screen: a square of rods 1.1 λ wide
    if (M.screen > 0) {
      var half = 0.55 * lam, z = -M.screen, n = 6, g = new THREE.BufferGeometry(), v = [];
      for (var k2 = 0; k2 <= n; k2++) {
        var t = -half + 2 * half * k2 / n;
        [[t, -half, z], [t, half, z], [-half, t, z], [half, t, z]].forEach(function (q) { var p = V(q); v.push(p.x, p.y, p.z); });
      }
      g.setAttribute('position', new THREE.Float32BufferAttribute(v, 3));
      grpAnt.add(new THREE.LineSegments(g, C.refl));
      labels.push({ p: [half, half, z], t: T('ant_3d_refl', 'Reflector') + ' ' + M.fmt(M.screen) + ' ' + T('ant_3d_below', 'below') });
    }
    // the floor: a grid a little under the foot of the mast
    var grid = new THREE.GridHelper(4, 16, 0x2b3b55, 0x1a263a);
    grid.position.y = foot * S - 0.02;
    grpAnt.add(grid);
    C.floor = grid.position.y;
    labels = labels.filter(function (l) { return !l.hide; });
    makeLabels();
  }

  // ---------- the pattern balloon ----------
  // a little larger than the antenna, so the antenna shows inside it
  function balloon() { return Math.max(0.3, ext * 1.25); }
  var RANGE = 30;   // dB from the peak to the centre
  function ramp(t) {
    // dark blue → cyan → green → yellow → red, like a heat map
    var st = [[0, [40, 70, 160]], [0.3, [40, 170, 210]], [0.55, [80, 200, 120]], [0.78, [240, 210, 70]], [1, [235, 80, 60]]];
    for (var i = 1; i < st.length; i++) if (t <= st[i][0]) {
      var a = st[i - 1], b = st[i], u = (t - a[0]) / (b[0] - a[0]);
      return [0, 1, 2].map(function (k) { return (a[1][k] + (b[1][k] - a[1][k]) * u) / 255; });
    }
    return [235 / 255, 80 / 255, 60 / 255];
  }
  function buildPattern() {
    clear(grpPat);
    if (!M || !M.P || !opt.pattern) { legend.hidden = true; return; }
    var P = M.P, arr = M.show === 'rh' ? P.rh : P.tot, nEl = P.nEl, nAz = P.nAz;
    var top = -1e9, i, j;
    for (i = 0; i < arr.length; i++) if (arr[i] > 0) top = Math.max(top, 10 * Math.log(arr[i]) / Math.LN10);
    var Rb = balloon(), pos = [], col = [], idx = [];
    for (i = 0; i < nEl; i++) {
      var el = (-90 + i * 180 / (nEl - 1)) * Math.PI / 180;
      for (j = 0; j <= nAz; j++) {
        var az = (j % nAz) * 2 * Math.PI / nAz, v = arr[i * nAz + (j % nAz)];
        var dB = v > 1e-12 ? 10 * Math.log(v) / Math.LN10 : -120, t = Math.max(0, Math.min(1, (dB - (top - RANGE)) / RANGE));
        var rr = t * Rb, p = V([rr * Math.cos(el) * Math.cos(az) / S, rr * Math.cos(el) * Math.sin(az) / S, rr * Math.sin(el) / S]);
        pos.push(p.x, p.y, p.z);
        var c = ramp(t); col.push(c[0], c[1], c[2]);
      }
    }
    var W = nAz + 1;
    for (i = 0; i < nEl - 1; i++) for (j = 0; j < nAz; j++) {
      var a = i * W + j, b = a + 1, c2 = a + W, d2 = c2 + 1;
      idx.push(a, c2, b, b, c2, d2);
    }
    var g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
    g.setAttribute('color', new THREE.Float32BufferAttribute(col, 3));
    g.setIndex(idx);
    g.computeVertexNormals();
    var mesh = new THREE.Mesh(g, new THREE.MeshStandardMaterial({ vertexColors: true, transparent: true, opacity: 0.32,
      roughness: 0.55, metalness: 0, side: THREE.DoubleSide, depthWrite: false }));
    mesh.renderOrder = 2;
    grpPat.add(mesh);
    var wire = new THREE.LineSegments(new THREE.WireframeGeometry(g), new THREE.LineBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.035 }));
    grpPat.add(wire);
    legend.hidden = false;
    legend.innerHTML = '<span class="a3-bar"></span><span class="a3-lt"></span>';
    legend.querySelector('.a3-lt').textContent = (M.show === 'rh' ? T('pat_rhcp', 'RHCP gain (dBic)') : T('pat_total', 'Total gain (dBi)')) +
      ': ' + T('ant_3d_peak', 'peak') + ' ' + top.toFixed(1) + ' · ' + T('ant_3d_centre', 'centre') + ' ' + (top - RANGE).toFixed(0);
  }

  // ---------- labels (HTML over the canvas) ----------
  function makeLabels() {
    labelsEl.innerHTML = '';
    labels.forEach(function (l) {
      var s = document.createElement('span');
      s.className = 'a3-label' + (l.cls ? ' ' + l.cls : '');
      s.textContent = l.t;
      labelsEl.appendChild(s);
      l.el = s;
      l.v = V(l.p);
    });
  }
  function placeLabels() {
    labelsEl.hidden = !opt.labels;
    if (!opt.labels || !camera) return;
    var w = stage.clientWidth, h = stage.clientHeight, taken = [];
    labels.forEach(function (l) {
      if (!!l.feed !== (current === 'feed') && !(l.cls === 'a3-phase')) { l.el.style.display = 'none'; return; }
      var q = l.v.clone().project(camera);
      var x = (q.x + 1) / 2 * w, y = (1 - q.y) / 2 * h;
      var vis = q.z < 1 && x > 0 && x < w && y > 0 && y < h;
      if (vis) {
        l.el.style.display = '';
        // keep labels off each other: the first one placed wins
        var bw = (l.bw = l.bw || l.el.offsetWidth || 80) + 6, bh = 24, r = [x - bw / 2, y - bh * 1.3 - 2, x + bw / 2, y - 2];
        vis = !taken.some(function (t) { return r[0] < t[2] && r[2] > t[0] && r[1] < t[3] && r[3] > t[1]; });
        if (vis) taken.push(r);
      }
      l.el.style.display = vis ? '' : 'none';
      if (vis) l.el.style.transform = 'translate(' + x + 'px,' + y + 'px) translate(-50%, -130%)';
    });
  }

  // ---------- camera and controls ----------
  function setCam(v) {
    current = v;
    if (M && built !== (v === 'feed')) { buildAntenna(v === 'feed'); }
    // far enough that the antenna (and the balloon) fit the view
    var R = Math.max(C.rad || 0.5, opt.pattern && M && M.P ? balloon() : 0) * 1.08;
    var fov = camera.fov * Math.PI / 360, asp = Math.min(1, camera.aspect);
    var fit = R / Math.sin(Math.atan(Math.tan(fov) * asp));
    view.tgt = opt.pattern && M && M.P ? [0, 0, 0] : (C.mid || [0, 0, 0]).slice();
    if (v === 'top') { view.th = 0; view.ph = 0.0001; view.dist = fit * 1.1; }
    else if (v === 'front') { view.th = 0; view.ph = Math.PI / 2; view.dist = fit; }
    else if (v === 'side') { view.th = Math.PI / 2; view.ph = Math.PI / 2; view.dist = fit; }
    else if (v === 'feed') { var U = (C.U || 0.012 * M.r.lam) * S; view.th = 0.5; view.ph = 1.2; view.dist = Math.max(0.05, U * 11); view.tgt = [0, -U * 2.2, 0];
      if (M && M.type === 'qfh') view.tgt = [0, C.mid[1] * 2 - 0.03, 0]; }
    else { view.th = 0.75; view.ph = 1.05; view.dist = fit; }
    grpPat.visible = v !== 'feed';
    legend.style.visibility = v === 'feed' ? 'hidden' : '';
    showOpts();
    dirty = true; loop();
  }
  function placeCam() {
    var s = Math.sin(view.ph), t = view.tgt;
    camera.position.set(t[0] + view.dist * s * Math.sin(view.th), t[1] + view.dist * Math.cos(view.ph), t[2] + view.dist * s * Math.cos(view.th));
    camera.lookAt(t[0], t[1], t[2]);
  }
  function controls() {
    var el = renderer.domElement, pts = {}, lastD = 0;
    el.style.touchAction = 'none';
    el.addEventListener('pointerdown', function (e) { el.setPointerCapture(e.pointerId); pts[e.pointerId] = [e.clientX, e.clientY]; lastD = 0; stopSpin(); });
    el.addEventListener('pointermove', function (e) {
      if (!pts[e.pointerId]) return;
      var ids = Object.keys(pts), p = pts[e.pointerId];
      if (ids.length === 1) {
        view.th -= (e.clientX - p[0]) * 0.008;
        view.ph = Math.max(0.0001, Math.min(Math.PI - 0.0001, view.ph - (e.clientY - p[1]) * 0.008));
      }
      pts[e.pointerId] = [e.clientX, e.clientY];
      if (ids.length === 2) {
        var a = pts[ids[0]], b = pts[ids[1]], dd = Math.hypot(a[0] - b[0], a[1] - b[1]);
        if (lastD) zoom(lastD / dd);
        lastD = dd;
      }
      dirty = true; loop();
    });
    var up = function (e) { delete pts[e.pointerId]; lastD = 0; };
    el.addEventListener('pointerup', up); el.addEventListener('pointercancel', up);
    el.addEventListener('wheel', function (e) {
      if (!(e.ctrlKey || stage.classList.contains('is-fs'))) return;
      e.preventDefault();
      zoom(Math.exp(e.deltaY * 0.0015));
    }, { passive: false });
    el.addEventListener('dblclick', function () { zoom(0.7); });
  }
  function zoom(f) { view.dist = Math.max(0.12, Math.min(40, view.dist * f)); dirty = true; loop(); }
  function stopSpin() { if (opt.spin) { opt.spin = false; showOpts(); } }

  function loop() {
    if (raf || !renderer) return;
    raf = requestAnimationFrame(function () {
      raf = 0;
      if (box.hidden) return;
      if (opt.spin) { view.th += 0.006; dirty = true; }
      if (!dirty) return;
      dirty = false;
      placeCam();
      renderer.render(scene, camera);
      placeLabels();
      if (opt.spin) loop();
    });
  }

  // ---------- updates from the calculator ----------
  var lastKey = '';
  function refresh() {
    if (box.hidden) return;
    if (!THREE) { need(); return; }
    if (!window.RD1_ANT || !window.RD1_ANT.model) return;
    M = window.RD1_ANT.model();
    if (!M) return;
    var key = M.type + '|' + M.f + '|' + JSON.stringify(M.p);
    var newType = key.split('|')[0] !== lastKey.split('|')[0];
    buildAntenna(current === 'feed');
    buildPattern();
    if (newType || !lastKey) setCam(current === 'feed' ? '3d' : current);
    lastKey = key;
    dirty = true; loop();
  }
  document.addEventListener('rd1-ant-model', refresh);
  window.RD1_ANT3D = { view: function (v) { setCam(v); }, opt: opt };
})();
