/* Antenna calculators on the About page's Antennas tab (#pane-antennas, item 54 in CLAUDE.md).
   Ten receiving antennas (V-dipole, half-wave dipole, ground plane, J-pole, QFH; since v2.7.0
   turnstile, eggbeater, parasitic Lindenblad, hand-held Yagi and an experimental crossed V). Everything is
   worked out in millimetres; the unit switch only changes what is shown and typed. The drawing
   (inline SVG), the cut list and the print sheet (#ant-print, A4/Letter with 1:1 parts and a
   100 mm check ruler) are redrawn on every input. State is kept in localStorage `rd1-ant`.
   Text: tr('ant_*', 'English') (keys in every language file). */
(function () {
  'use strict';
  var root = document.getElementById('ant-calc');
  if (!root) return;
  var T = function (k, d) { return (window.tr ? window.tr(k, d) : d); };
  var C = 299792.458;            // speed of light, mm per microsecond: lambda(mm) = C / f(MHz)
  var MM_IN = 25.4;
  var MIN_F = 25, MAX_F = 3000;
  var PRINT_MAX = 180;           // longest part drawn at 1:1 on the sheet (mm)

  // ---------- the antennas ----------
  // params: id, label key + English, default (mm for kind 'len'), step, min, max
  function P(id, k, en, def, kind, min, max, step) {
    return { id: id, k: k, en: en, def: def, kind: kind || 'num', min: min, max: max, step: step };
  }
  var TYPES = {
    vdipole: {
      k: 'ant_vdipole', en: 'V-dipole',
      dk: 'ant_vdipole_desc', den: 'Two quarter-wave legs 120° apart, laid flat. The easiest start for weather satellites.',
      params: [P('k', 'ant_k', 'Shortening factor', 0.975, 'num', 0.85, 1.05, 0.001),
               P('angle', 'ant_angle', 'Angle between the legs', 120, 'deg', 60, 180, 1),
               P('d', 'ant_diam', 'Conductor diameter', 4, 'len', 0.5, 30, 0.1)],
      calc: function (f, p) {
        var lam = C / f, leg = lam / 4 * p.k;
        return { lam: lam, parts: [
          { k: 'ant_leg', en: 'Leg', qty: 2, mm: leg }],
          note: ['ant_n_vdipole', 'Lay it flat (horizontal), the legs pointing north and south, and feed it straight from 50 Ω coax: centre to one leg, braid to the other.'],
          draw: drawV };
      }
    },
    dipole: {
      k: 'ant_dipole', en: 'Half-wave dipole',
      dk: 'ant_dipole_desc', den: 'Two quarter-wave legs in a straight line, fed in the middle.',
      params: [P('k', 'ant_k', 'Shortening factor', 0.95, 'num', 0.85, 1.05, 0.001),
               P('gap', 'ant_gap', 'Feed gap', 10, 'len', 0, 100, 1),
               P('d', 'ant_diam', 'Conductor diameter', 4, 'len', 0.5, 30, 0.1)],
      calc: function (f, p) {
        var lam = C / f, total = lam / 2 * p.k, leg = (total - p.gap) / 2;
        return { lam: lam, parts: [
          { k: 'ant_leg', en: 'Leg', qty: 2, mm: leg },
          { k: 'ant_total', en: 'Total length', qty: 0, mm: total }],
          note: ['ant_n_dipole', 'Mount it vertical for terrestrial signals or horizontal for overhead passes. A 1:1 balun or a few ferrite beads on the coax keep the braid quiet.'],
          draw: drawDipole };
      }
    },
    gp: {
      k: 'ant_gp', en: 'Ground plane',
      dk: 'ant_gp_desc', den: 'A quarter-wave radiator with four radials sloping down at 45°.',
      params: [P('k', 'ant_k', 'Shortening factor', 0.95, 'num', 0.85, 1.05, 0.001),
               P('droop', 'ant_droop', 'Radial slope', 45, 'deg', 0, 90, 1),
               P('d', 'ant_diam', 'Conductor diameter', 3, 'len', 0.5, 30, 0.1)],
      calc: function (f, p) {
        var lam = C / f, rad = lam / 4 * p.k, radial = rad * 1.1;
        return { lam: lam, parts: [
          { k: 'ant_radiator', en: 'Radiator', qty: 1, mm: rad },
          { k: 'ant_radial', en: 'Radial', qty: 4, mm: radial }],
          note: ['ant_n_gp', 'Radiator to the coax centre, radials to the braid. Sloping the radials 45° down brings the feed close to 50 Ω; flat radials give about 36 Ω.'],
          draw: drawGP };
      }
    },
    jpole: {
      k: 'ant_jpole', en: 'J-pole',
      dk: 'ant_jpole_desc', den: 'A half-wave radiator above a quarter-wave matching stub; no radials needed.',
      params: [P('k', 'ant_k', 'Shortening factor', 0.95, 'num', 0.85, 1.05, 0.001),
               P('s', 'ant_spacing', 'Element spacing', 0, 'len', 0, 200, 1),
               P('d', 'ant_diam', 'Conductor diameter', 15, 'len', 0.5, 40, 0.1)],
      calc: function (f, p) {
        var lam = C / f, a = lam * 0.75 * p.k, b = lam * 0.25 * p.k, tap = lam * 0.022 * p.k;
        var s = p.s > 0 ? p.s : Math.round(lam * 0.019);
        return { lam: lam, parts: [
          { k: 'ant_long', en: 'Long element', qty: 1, mm: a },
          { k: 'ant_short', en: 'Short element (stub)', qty: 1, mm: b },
          { k: 'ant_bar', en: 'Bottom bar (centre to centre)', qty: 1, mm: s },
          { k: 'ant_feed', en: 'Feed point above the bottom bar', qty: 0, mm: tap }],
          note: ['ant_n_jpole', 'Coax centre to the long element, braid to the stub, both at the feed point. That point is a starting value: slide it up or down for the lowest SWR.'],
          spacing: s, draw: drawJ };
      }
    },
    qfh: {
      k: 'ant_qfh', en: 'QFH (quadrifilar helix)',
      dk: 'ant_qfh_desc', den: 'Two twisted loops for circular polarisation: the best all-sky antenna for satellites.',
      params: [P('turns', 'ant_turns', 'Turns', 0.5, 'num', 0.25, 2, 0.25),
               P('tl', 'ant_turnlen', 'Loop length (wavelengths)', 1, 'num', 0.5, 2, 0.5),
               P('ratio', 'ant_ratio', 'Width/height ratio', 0.44, 'num', 0.2, 1, 0.01),
               P('bend', 'ant_bend', 'Bending radius', 10, 'len', 0, 100, 1),
               P('d', 'ant_diam', 'Conductor diameter', 6, 'len', 0.5, 30, 0.1)],
      calc: qfh
    },
    // v2.7.0: more satellite antennas. Turnstile, eggbeater and Lindenblad are fixed, circularly
    // polarised and well known; the Yagi is a hand-held beam; the cross-V is an AI-suggested
    // experiment (exp: true), shown with a warning.
    turnstile: {
      k: 'ant_turnstile', en: 'Turnstile (crossed dipoles)',
      dk: 'ant_turnstile_desc', den: 'Two half-wave dipoles crossed at 90° and fed 90° apart through a quarter-wave phasing line, over a reflector: circular polarisation from a few rods.',
      params: [P('k', 'ant_k', 'Shortening factor', 0.95, 'num', 0.85, 1.05, 0.001),
               P('droop', 'ant_droop2', 'Leg droop', 30, 'deg', 0, 60, 1),
               P('refl', 'ant_refl', 'Reflector below (wavelengths, 0 = none)', 0.3, 'num', 0, 0.6, 0.01),
               P('vf', 'ant_vf', 'Phasing coax velocity factor', 0.66, 'num', 0.5, 1, 0.01),
               P('d', 'ant_diam', 'Conductor diameter', 4, 'len', 0.5, 30, 0.1)],
      calc: function (f, p) {
        var lam = C / f, leg = lam / 4 * p.k;
        var parts = [{ k: 'ant_leg', en: 'Leg', qty: 4, mm: leg },
                     { k: 'ant_phasing', en: 'Phasing line, 75 Ω coax (λ/4 × velocity factor)', qty: 1, mm: lam / 4 * p.vf }];
        if (p.refl > 0) {
          parts.push({ k: 'ant_reflrod', en: 'Reflector rod (or a mesh screen at least λ across)', qty: 2, mm: lam / 2 * 1.05 });
          parts.push({ k: 'ant_refl_dist', en: 'Reflector below the dipoles', qty: 0, mm: lam * p.refl });
        }
        return { lam: lam, parts: parts,
          note: ['ant_n_turnstile', 'Feed one dipole straight from the coax and the other through the phasing line from the first one\'s terminals: the line\'s 90° delay makes the field rotate. Drooping the legs 30° widens the coverage towards the horizon; a reflector about 0.3 λ below fills in overhead.'],
          draw: drawTurnstile };
      }
    },
    eggbeater: {
      k: 'ant_egg', en: 'Eggbeater (crossed loops)',
      dk: 'ant_egg_desc', den: 'Two full-wave loops crossed at 90° and fed 90° apart (K5OE\'s design): circular polarisation, strongest towards the horizon, small and sturdy.',
      params: [P('k', 'ant_kloop', 'Loop length factor', 1.02, 'num', 0.9, 1.15, 0.001),
               P('refl', 'ant_refl', 'Reflector below (wavelengths, 0 = none)', 0.2, 'num', 0, 0.6, 0.01),
               P('vf', 'ant_vf93', 'Phasing coax velocity factor (93 Ω)', 0.84, 'num', 0.5, 1, 0.01),
               P('d', 'ant_diam', 'Conductor diameter', 3, 'len', 0.5, 30, 0.1)],
      calc: function (f, p) {
        var lam = C / f, L = lam * p.k, D = L / Math.PI;
        var parts = [{ k: 'ant_loop', en: 'Loop conductor', qty: 2, mm: L },
                     { k: 'ant_loop_d', en: 'Loop diameter', qty: 0, mm: D },
                     { k: 'ant_phasing93', en: 'Phasing line, 93 Ω coax (λ/4 × velocity factor)', qty: 1, mm: lam / 4 * p.vf }];
        if (p.refl > 0) {
          parts.push({ k: 'ant_reflrod', en: 'Reflector rod (or a mesh screen at least λ across)', qty: 2, mm: lam / 2 * 1.05 });
          parts.push({ k: 'ant_refl_dist', en: 'Reflector below the dipoles', qty: 0, mm: lam * p.refl });
        }
        return { lam: lam, parts: parts, D: D,
          note: ['ant_n_egg', 'Bend each conductor into a circle and stand the two loops at right angles, joined at the top with an insulator. Each loop is about 100 Ω: one fed straight, the other through the 93 Ω (RG-62) quarter-wave line, together close to 50 Ω.'],
          draw: drawEgg };
      }
    },
    lindenblad: {
      k: 'ant_linden', en: 'Parasitic Lindenblad (AA2TX)',
      dk: 'ant_linden_desc', den: 'One driven dipole and four tilted parasitic wires around it: circular polarisation all round, strongest low down where passes spend most of their time.',
      params: [P('tilt', 'ant_tilt', 'Tilt of the parasitic wires', 30, 'deg', 15, 45, 1),
               P('d', 'ant_diam', 'Conductor diameter', 3.3, 'len', 0.5, 30, 0.1)],
      calc: function (f, p) {
        // AA2TX (AMSAT Symposium 2006) at 436 MHz, scaled by wavelength: dipole 12-3/8" with a
        // 1/4" gap, parasitic wires 11-3/4", centred 4-1/16" from the axis, 30° tilt
        var lam = C / f, s = lam / (C / 436);
        return { lam: lam, parts: [
          { k: 'ant_driven_half', en: 'Driven dipole half', qty: 2, mm: (314.3 - 6.35) / 2 * s },
          { k: 'ant_parasitic', en: 'Parasitic wire', qty: 4, mm: 298.5 * s },
          { k: 'ant_radius', en: 'Wire centre from the dipole axis', qty: 0, mm: 103.2 * s },
          { k: 'ant_total', en: 'Total length', qty: 0, mm: 314.3 * s }],
          info: [[T('ant_tilt', 'Tilt of the parasitic wires'), p.tilt + '°']],
          note: ['ant_n_linden', 'The dipole stands vertical in the middle and is fed directly by the coax; the four wires are not connected to anything. Tilt them all the same way: seen from outside, each wire\'s upper end to the right (the tops turn anticlockwise seen from above) gives right-hand circular. Lengths scaled from AA2TX\'s 70 cm design.'],
          draw: drawLinden };
      }
    },
    yagi: {
      k: 'ant_yagi', en: 'Hand-held Yagi',
      dk: 'ant_yagi_desc', den: 'A short beam you point at the satellite by hand during the pass: much more gain, but it has to follow the satellite.',
      params: [P('n', 'ant_elements', 'Elements', 3, 'num', 3, 7, 1),
               P('aim', 'ant_aim', 'Pointed at elevation (for the pattern)', 45, 'deg', 0, 90, 1),
               P('d', 'ant_diam', 'Conductor diameter', 4, 'len', 0.5, 30, 0.1)],
      calc: function (f, p) {
        var lam = C / f, n = Math.round(Math.max(3, Math.min(7, p.n))), el = [], x = 0, parts = [];
        // usual short-Yagi proportions: reflector 0.495 λ, driven 0.473 λ, directors from 0.44 λ
        // getting 0.005 λ shorter; 0.2 λ to the driven element, then 0.15 λ, then 0.2–0.3 λ
        var SP = [0.2, 0.15, 0.2, 0.25, 0.25, 0.3];
        el.push({ k: 'ant_yagi_r', en: 'Reflector', len: 0.495 * lam, x: 0 });
        x += SP[0] * lam; el.push({ k: 'ant_yagi_de', en: 'Driven element (both halves)', len: 0.473 * lam, x: x, de: true });
        for (var i = 0; i < n - 2; i++) { x += SP[i + 1] * lam; el.push({ k: 'ant_yagi_d', en: 'Director', len: (0.44 - 0.005 * i) * lam, x: x, n: i + 1 }); }
        el.forEach(function (e) {
          parts.push({ label: T(e.k, e.en) + (e.n ? ' ' + e.n : ''), qty: 1, mm: e.len });
          if (e.x > 0) parts.push({ label: '↳ ' + T('ant_from_refl', 'from the reflector'), qty: 0, mm: e.x });
        });
        parts.push({ k: 'ant_boom', en: 'Boom (plus a little to hold)', qty: 0, mm: x + 0.1 * lam });
        return { lam: lam, parts: parts, els: el,
          note: ['ant_n_yagi', 'Elements across a non-metal boom (or insulated from a metal one). The driven element is split in the middle for the coax. Hold the elements across the satellite\'s path and turn the boom slowly as it goes by; a few degrees of error cost little.'],
          draw: drawYagi };
      }
    },
    crossv: {
      k: 'ant_crossv', en: 'Crossed V over a screen (experimental)', exp: true,
      dk: 'ant_crossv_desc', den: 'An AI-suggested experiment: two V-dipoles crossed at 90° and phased like a turnstile, legs drooping, over a ground screen, aiming at more right-hand gain at 20–40° than a single V.',
      params: [P('k', 'ant_k', 'Shortening factor', 0.975, 'num', 0.85, 1.05, 0.001),
               P('angle', 'ant_angle', 'Angle between the legs', 120, 'deg', 60, 180, 1),
               P('droop', 'ant_droop2', 'Leg droop', 25, 'deg', 0, 60, 1),
               P('refl', 'ant_refl', 'Reflector below (wavelengths, 0 = none)', 0.35, 'num', 0, 0.6, 0.01),
               P('vf', 'ant_vf', 'Phasing coax velocity factor', 0.66, 'num', 0.5, 1, 0.01),
               P('d', 'ant_diam', 'Conductor diameter', 4, 'len', 0.5, 30, 0.1)],
      calc: function (f, p) {
        var lam = C / f, leg = lam / 4 * p.k;
        var parts = [{ k: 'ant_leg', en: 'Leg', qty: 4, mm: leg },
                     { k: 'ant_phasing', en: 'Phasing line, 75 Ω coax (λ/4 × velocity factor)', qty: 1, mm: lam / 4 * p.vf }];
        if (p.refl > 0) parts.push({ k: 'ant_screen', en: 'Ground screen below the apex (mesh, at least λ across)', qty: 0, mm: lam * p.refl });
        return { lam: lam, parts: parts,
          note: ['ant_n_crossv', 'Two V-dipoles on one insulating hub, rotated 90° to each other, the legs drooping. Feed one V from the coax and the other through the phasing line, as for a turnstile. Untested: compare it with a known antenna before relying on it.'],
          draw: drawCrossV };
      }
    }
  };
  var ORDER = ['vdipole', 'dipole', 'gp', 'jpole', 'qfh', 'turnstile', 'eggbeater', 'lindenblad', 'yagi', 'crossv'];

  // QFH after John Coppens ON6JC (jcoppens.com/ant/qfh/calc.en.php, qfhcalc.js): the wavelength
  // is lengthened for the conductor diameter (table, mm), the large loop is 1.026 and the small
  // 0.975 of it, plus 4 bending corrections; D = L / 2 / (1 + sqrt(1/r² + (nπ)²)).
  var DL = [1.045, 1.053, 1.060, 1.064, 1.068, 1.070, 1.070, 1.071, 1.071, 1.070, 1.070, 1.070,
            1.070, 1.069, 1.069, 1.068, 1.067];
  function qfh(f, p) {
    var lam = C / f;
    var d = Math.min(Math.max(p.d, 0), 15.999);
    var i = Math.floor(d), lc = lam * (DL[i] + (DL[i + 1] - DL[i]) * (d - i));
    var bc = 2 * p.bend - Math.PI * p.bend / 2;
    function loop(fac) {
      var tot = lc * p.tl * fac, totc = tot + 4 * bc;
      var D = 0.5 * totc / (1 + Math.sqrt(1 / (p.ratio * p.ratio) + Math.pow(p.turns * Math.PI, 2)));
      var vert = (totc - 2 * D) / 2;
      return { tot: totc, D: D, Dc: D - 2 * p.bend, vert: vert, vertc: vert - 2 * p.bend, H: D / p.ratio, Di: D - p.d };
    }
    var L = loop(1.026), S = loop(0.975);
    var parts = [];
    [[L, 'ant_big', 'Large loop'], [S, 'ant_small', 'Small loop']].forEach(function (x) {
      var g = T(x[1], x[2]) + ': ';
      parts.push({ k: x[1], en: x[2], label: g + T('ant_qfh_total', 'conductor per loop'), qty: 1, mm: x[0].tot });
      parts.push({ label: g + T('ant_qfh_vert', 'helix leg (straight part)'), qty: 2, mm: x[0].vertc });
      parts.push({ label: g + T('ant_qfh_hsep', 'horizontal separator (straight part)'), qty: 2, mm: x[0].Dc });
      parts.push({ label: g + T('ant_qfh_diam', 'diameter, centre to centre'), qty: 0, mm: x[0].D });
      parts.push({ label: g + T('ant_qfh_height', 'height'), qty: 0, mm: x[0].H });
    });
    return { lam: lam, parts: parts, L: L, S: S, p: p,
      info: [[T('ant_lamc', 'Compensated wavelength'), fmt(lc)], [T('ant_bendc', 'Bending correction'), fmt(bc)],
             [T('ant_qfh_opt', 'Optimum conductor diameter'), fmt(0.0088 * lc)]],
      note: ['ant_n_qfh', 'Mount the two loops at right angles on the mast and feed at the top, the coax running down inside the mast. The size difference between the loops gives the 90° phasing; the twist sets the hand (right-hand for these satellites).'],
      draw: drawQFH };
  }

  // ---------- state ----------
  var st = load();
  function load() {
    var s = null;
    try { s = JSON.parse(localStorage.getItem('rd1-ant') || 'null'); } catch (e) {}
    s = s && typeof s === 'object' ? s : {};
    if (!TYPES[s.type]) s.type = root.getAttribute('data-type') || 'vdipole';
    if (!(s.f >= MIN_F && s.f <= MAX_F)) s.f = parseFloat(root.getAttribute('data-freq')) || 137.9;
    if (s.unit !== 'in') s.unit = 'mm';
    s.p = s.p && typeof s.p === 'object' ? s.p : {};
    ORDER.forEach(function (t) {
      var o = s.p[t] = (s.p[t] && typeof s.p[t] === 'object') ? s.p[t] : {};
      TYPES[t].params.forEach(function (q) { if (typeof o[q.id] !== 'number' || isNaN(o[q.id])) o[q.id] = q.def; });
    });
    return s;
  }
  function save() { try { localStorage.setItem('rd1-ant', JSON.stringify(st)); } catch (e) {} }

  // ---------- numbers ----------
  function r1(x) { return Math.round(x * 10) / 10; }
  function frac16(inch) {
    var whole = Math.floor(inch), n = Math.round((inch - whole) * 16);
    if (n === 16) { whole++; n = 0; }
    if (!n) return whole + '″';
    var d = 16; while (n % 2 === 0) { n /= 2; d /= 2; }
    return (whole ? whole + ' ' : '') + n + '/' + d + '″';
  }
  // a length for the reader in the chosen unit
  function fmt(mm, long) {
    if (st.unit === 'in') {
      var i = mm / MM_IN;
      return long ? i.toFixed(2) + '″ (' + frac16(i) + ')' : i.toFixed(2) + '″';
    }
    if (mm >= 1000) return (mm / 1000).toFixed(3) + ' m';
    return (mm < 100 ? r1(mm).toFixed(1) : Math.round(mm)) + ' mm';
  }
  function toUnit(mm) { return st.unit === 'in' ? +(mm / MM_IN).toFixed(3) : r1(mm); }
  function fromUnit(v) { return st.unit === 'in' ? v * MM_IN : v; }

  // ---------- form ----------
  var $ = function (s) { return root.querySelector(s); };
  var typeSel = $('#ant-type'), freq = $('#ant-freq'), paramsBox = $('#ant-params'), unitBox = $('#ant-unit');
  var desc = $('#ant-desc'), svgBox = $('#ant-svg'), table = $('#ant-parts tbody'), infoBox = $('#ant-info'),
      noteBox = $('#ant-note'), lamBox = $('#ant-lam'), err = $('#ant-err');

  ORDER.forEach(function (t) {
    var o = document.createElement('option');
    o.value = t; o.textContent = (TYPES[t].exp ? '⚗ ' : '') + T(TYPES[t].k, TYPES[t].en);
    typeSel.appendChild(o);
  });

  // ---------- coax types: a velocity factor from the cable's dielectric ----------
  var COAX_VF = [[0.66, 'ant_cx_pe', 'Solid PE (RG-58, RG-59, RG-213)'],
                 [0.82, 'ant_cx_foam', 'Foam PE (LMR-240, LMR-400, H-155)'],
                 [0.70, 'ant_cx_ptfe', 'PTFE (RG-316, RG-142)'],
                 [0.84, 'ant_cx_air', 'Air-spaced PE (RG-62, RG-71)']];
  function coaxPick(inp, v) {
    var sl = document.createElement('select');
    sl.className = 'form-control form-control-sm ant-coaxsel';
    sl.setAttribute('aria-label', T('ant_coax_type', 'Coax type'));
    var o = document.createElement('option'); o.value = ''; o.textContent = T('ant_coax_type', 'Coax type') + '…'; sl.appendChild(o);
    COAX_VF.forEach(function (c) {
      var x = document.createElement('option'); x.value = c[0]; x.textContent = T(c[1], c[2]) + ' · ' + c[0].toFixed(2); sl.appendChild(x);
      if (Math.abs(c[0] - v) < 0.001) x.selected = true;
    });
    sl.addEventListener('change', function () {
      if (!sl.value) return;
      inp.value = sl.value;
      inp.dispatchEvent(new Event('input'));
    });
    return sl;
  }

  function buildParams() {
    paramsBox.innerHTML = '';
    TYPES[st.type].params.forEach(function (q) {
      var lab = document.createElement('label');
      lab.className = 'ant-field';
      var span = document.createElement('span');
      var unit = q.kind === 'len' ? (st.unit === 'in' ? 'in' : 'mm') : (q.kind === 'deg' ? '°' : '');
      span.textContent = T(q.k, q.en) + (unit ? ' (' + unit + ')' : '');
      var inp = document.createElement('input');
      inp.type = 'number'; inp.inputMode = 'decimal'; inp.className = 'form-control form-control-sm';
      inp.dataset.p = q.id;
      var v = st.p[st.type][q.id];
      inp.value = q.kind === 'len' ? toUnit(v) : v;
      inp.step = q.kind === 'len' ? (st.unit === 'in' ? 0.01 : 0.1) : (q.step || 'any');
      if (q.id === 's' && v === 0) inp.placeholder = T('ant_auto', 'automatic');
      if (q.id === 's' && v === 0) inp.value = '';
      inp.addEventListener('input', function () {
        var x = parseFloat(String(inp.value).replace(',', '.'));
        if (inp.value === '' && q.id === 's') x = 0;
        if (isNaN(x)) return;
        if (q.kind === 'len') x = fromUnit(x);
        if (q.min != null && x < q.min && !(q.id === 's' && x === 0)) { inp.classList.add('is-invalid'); return; }
        if (q.max != null && x > q.max) { inp.classList.add('is-invalid'); return; }
        inp.classList.remove('is-invalid');
        st.p[st.type][q.id] = x;
        update();
      });
      lab.appendChild(span); lab.appendChild(inp);
      if (q.id === 'vf') lab.appendChild(coaxPick(inp, v));
      if (q.id === 'k') {
        var h = document.createElement('small');
        h.textContent = T('ant_k_hint', 'Thicker elements resonate shorter; 0.95–0.98 is usual.');
        lab.appendChild(h);
      }
      paramsBox.appendChild(lab);
    });
    var reset = document.createElement('button');
    reset.type = 'button'; reset.className = 'btn btn-sm btn-link ant-reset';
    reset.textContent = T('ant_reset', 'Reset to defaults');
    reset.addEventListener('click', function () {
      TYPES[st.type].params.forEach(function (q) { st.p[st.type][q.id] = q.def; });
      buildParams(); update();
    });
    paramsBox.appendChild(reset);
  }

  typeSel.addEventListener('change', function () { st.type = typeSel.value; buildParams(); update(); });
  freq.addEventListener('input', function () {
    var f = parseFloat(String(freq.value).replace(',', '.'));
    if (f >= MIN_F && f <= MAX_F) { st.f = f; freq.classList.remove('is-invalid'); err.hidden = true; update(); }
    else { freq.classList.add('is-invalid'); err.hidden = false; }
  });
  root.querySelectorAll('.ant-preset').forEach(function (b) {
    b.addEventListener('click', function () {
      st.f = parseFloat(b.getAttribute('data-f'));
      if (b.getAttribute('data-type')) { st.type = b.getAttribute('data-type'); buildParams(); }
      freq.value = st.f; freq.classList.remove('is-invalid'); err.hidden = true;
      update();
    });
  });
  unitBox.querySelectorAll('button').forEach(function (b) {
    b.addEventListener('click', function () { st.unit = b.getAttribute('data-unit'); buildParams(); feForm(); update(); });
  });
  $('#ant-print-btn').addEventListener('click', function () { window.print(); });

  // ---------- drawing helpers ----------
  var NS = 'http://www.w3.org/2000/svg';
  function el(name, a, parent) {
    var e = document.createElementNS(NS, name);
    for (var k in a) if (a.hasOwnProperty(k)) e.setAttribute(k, a[k]);
    if (parent) parent.appendChild(e);
    return e;
  }
  // labels grow on narrow screens (the 640-unit drawing is shrunk to the box); 1 on paper
  var FS = 1;
  function text(g, x, y, s, cls, anchor) {
    var t = el('text', { x: x, y: y, 'class': cls || 'ad-lbl', 'text-anchor': anchor || 'middle', 'dominant-baseline': 'middle' }, g);
    if (FS !== 1) t.style.fontSize = (cls === 'ad-cap' ? 12 : 12.5) * FS + 'px';
    t.textContent = s;
    return t;
  }
  // a dimension line from (x1,y1) to (x2,y2), pushed `off` px sideways, with end ticks and a label
  function dim(g, x1, y1, x2, y2, label, off) {
    var dx = x2 - x1, dy = y2 - y1, len = Math.sqrt(dx * dx + dy * dy) || 1;
    var nx = -dy / len * off, ny = dx / len * off;
    var a = [x1 + nx, y1 + ny], b = [x2 + nx, y2 + ny];
    el('line', { x1: x1, y1: y1, x2: a[0], y2: a[1], 'class': 'ad-ext' }, g);
    el('line', { x1: x2, y1: y2, x2: b[0], y2: b[1], 'class': 'ad-ext' }, g);
    el('line', { x1: a[0], y1: a[1], x2: b[0], y2: b[1], 'class': 'ad-dim', 'marker-start': 'url(#' + arr + ')', 'marker-end': 'url(#' + arr + ')' }, g);
    var mx = (a[0] + b[0]) / 2, my = (a[1] + b[1]) / 2;
    var w = (label.length * 7.4 + 12) * FS, ph = 20 * FS;
    el('rect', { x: mx - w / 2, y: my - ph / 2, width: w, height: ph, rx: ph / 2, 'class': 'ad-pill' }, g);
    text(g, mx, my + 0.5, label);
  }
  var svgN = 0, arr = 'ad-arr0';
  function newSvg(w, h) {
    var s = el('svg', { viewBox: '0 0 ' + w + ' ' + h, 'class': 'ant-draw', role: 'img' });
    var defs = el('defs', {}, s);
    arr = 'ad-arr' + (++svgN);
    var m = el('marker', { id: arr, viewBox: '0 0 10 10', refX: 5, refY: 5, markerWidth: 7, markerHeight: 7, orient: 'auto-start-reverse' }, defs);
    el('path', { d: 'M0,1 L9,5 L0,9 z', 'class': 'ad-arrow' }, m);
    return s;
  }
  function feed(g, x, y) {
    el('circle', { cx: x, cy: y, r: 6, 'class': 'ad-feed' }, g);
  }
  function caption(s, w, h, str) { text(s, w / 2, h - 12, str, 'ad-cap'); }

  // ---------- the drawings (all to scale within the frame) ----------
  function drawV(r, p) {
    var W = 640, H = 380, s = newSvg(W, H), leg = r.parts[0].mm;
    var a = p.angle * Math.PI / 180, cx = W / 2, cy = 70;
    var half = a / 2, sc = Math.min((W / 2 - 60) / (leg * Math.sin(half) || 1), (H - 130) / (leg * Math.cos(half) || 1));
    if (!isFinite(sc) || sc <= 0) sc = 0.3;
    var L = leg * sc, ex = L * Math.sin(half), ey = L * Math.cos(half);
    var g = el('g', {}, s);
    // the angle arc
    var ar = Math.min(60, L * 0.35);
    el('path', { d: 'M' + (cx - ar * Math.sin(half)) + ',' + (cy + ar * Math.cos(half)) + ' A' + ar + ',' + ar + ' 0 0 0 ' + (cx + ar * Math.sin(half)) + ',' + (cy + ar * Math.cos(half)), 'class': 'ad-arc' }, g);
    text(g, cx, cy + ar + 16, p.angle + '°');
    el('line', { x1: cx, y1: cy, x2: cx - ex, y2: cy + ey, 'class': 'ad-wire' }, g);
    el('line', { x1: cx, y1: cy, x2: cx + ex, y2: cy + ey, 'class': 'ad-wire' }, g);
    el('line', { x1: cx, y1: cy, x2: cx, y2: cy - 40, 'class': 'ad-coax' }, g);
    feed(g, cx, cy);
    dim(g, cx - ex, cy + ey, cx, cy, fmt(leg), -26);
    dim(g, cx, cy, cx + ex, cy + ey, fmt(leg), -26);
    text(g, cx - ex, cy + ey + 18, 'N', 'ad-cap');
    text(g, cx + ex, cy + ey + 18, 'S', 'ad-cap');
    caption(s, W, H, T('ant_cap_top', 'Seen from above · coax at the apex'));
    return s;
  }
  function drawDipole(r, p) {
    var W = 640, H = 240, s = newSvg(W, H), leg = r.parts[0].mm, tot = r.parts[1].mm;
    var sc = (W - 80) / tot, cx = W / 2, cy = 110, gap = Math.max(p.gap * sc, 8);
    var g = el('g', {}, s);
    var l = leg * sc;
    el('line', { x1: cx - gap / 2 - l, y1: cy, x2: cx - gap / 2, y2: cy, 'class': 'ad-wire' }, g);
    el('line', { x1: cx + gap / 2, y1: cy, x2: cx + gap / 2 + l, y2: cy, 'class': 'ad-wire' }, g);
    el('line', { x1: cx, y1: cy, x2: cx, y2: cy + 70, 'class': 'ad-coax' }, g);
    feed(g, cx, cy);
    dim(g, cx - gap / 2 - l, cy, cx - gap / 2, cy, fmt(leg), -30);
    dim(g, cx + gap / 2, cy, cx + gap / 2 + l, cy, fmt(leg), -30);
    dim(g, cx - gap / 2 - l, cy, cx + gap / 2 + l, cy, fmt(tot), 34);
    caption(s, W, H, T('ant_cap_dipole', 'Gap at the centre for the coax'));
    return s;
  }
  function drawGP(r, p) {
    var W = 640, H = 420, s = newSvg(W, H), rad = r.parts[0].mm, rl = r.parts[1].mm;
    var dr = p.droop * Math.PI / 180;
    var span = Math.max(rad + rl * Math.sin(dr), 1), wid = 2 * rl * Math.cos(dr) || 1;
    var sc = Math.min((H - 90) / span, (W - 120) / wid);
    var cx = W / 2, top = 30, base = top + rad * sc;
    var g = el('g', {}, s);
    var rx = rl * sc * Math.cos(dr), ry = rl * sc * Math.sin(dr);
    // back radials (lighter), then front ones
    el('line', { x1: cx, y1: base, x2: cx - rx * 0.45, y2: base + ry * 0.8, 'class': 'ad-wire ad-back' }, g);
    el('line', { x1: cx, y1: base, x2: cx + rx * 0.45, y2: base + ry * 0.8, 'class': 'ad-wire ad-back' }, g);
    el('line', { x1: cx, y1: top, x2: cx, y2: base, 'class': 'ad-wire' }, g);
    el('line', { x1: cx, y1: base, x2: cx - rx, y2: base + ry, 'class': 'ad-wire' }, g);
    el('line', { x1: cx, y1: base, x2: cx + rx, y2: base + ry, 'class': 'ad-wire' }, g);
    el('line', { x1: cx, y1: base, x2: cx, y2: H - 30, 'class': 'ad-coax' }, g);
    feed(g, cx, base);
    dim(g, cx, top, cx, base, fmt(rad), -40);
    dim(g, cx, base, cx + rx, base + ry, fmt(rl), -28);
    text(g, cx - rx + 30, base + 10, p.droop + '°', 'ad-cap');
    caption(s, W, H, T('ant_cap_side', 'Side view · coax up the mast to the feed point'));
    return s;
  }
  function drawJ(r, p) {
    var W = 640, H = 460, s = newSvg(W, H);
    var a = r.parts[0].mm, b = r.parts[1].mm, sp = r.spacing, tap = r.parts[3].mm;
    var sc = (H - 70) / a, x1 = W / 2 - Math.max(sp * sc, 26) / 2, x2 = W / 2 + Math.max(sp * sc, 26) / 2;
    var bot = H - 30, g = el('g', {}, s);
    el('line', { x1: x1, y1: bot, x2: x1, y2: bot - a * sc, 'class': 'ad-wire' }, g);
    el('line', { x1: x2, y1: bot, x2: x2, y2: bot - b * sc, 'class': 'ad-wire' }, g);
    el('line', { x1: x1, y1: bot, x2: x2, y2: bot, 'class': 'ad-wire' }, g);
    var ty = bot - Math.max(tap * sc, 12);
    el('line', { x1: x1, y1: ty, x2: x2, y2: ty, 'class': 'ad-coax' }, g);
    feed(g, x1, ty); feed(g, x2, ty);
    dim(g, x1, bot, x1, bot - a * sc, fmt(a), 50);
    dim(g, x2, bot, x2, bot - b * sc, fmt(b), -50);
    dim(g, x1, bot, x2, bot, fmt(sp), 22);
    text(g, x2 + 70, ty, '↕ ' + fmt(tap), 'ad-lbl', 'start');
    return s;
  }
  // QFH: both loops side by side to the same scale, each a projection of its two helix legs
  // (front solid, back faint) with the top and bottom separators
  function drawQFH(r, p) {
    var W = 640, H = 470, s = newSvg(W, H), L = r.L, S = r.S;
    var sc = Math.min((H - 110) / L.H, (W / 2 - 110) / L.D);
    var g = el('g', {}, s);
    [[L, W * 0.27, 'ant_big', 'Large loop'], [S, W * 0.73, 'ant_small', 'Small loop']].forEach(function (x) {
      var o = x[0], cx = x[1], R = o.D / 2 * sc, h = o.H * sc, top = 40 + (L.H - o.H) * sc, n = p.turns;
      [0, Math.PI].forEach(function (th0) {
        var seg = 48, prev = null;
        for (var i = 0; i <= seg; i++) {
          var t = i / seg, th = th0 + 2 * Math.PI * n * t;
          var pt = [cx + R * Math.cos(th), top + t * h, Math.sin(th)];
          if (prev) el('line', { x1: prev[0], y1: prev[1], x2: pt[0], y2: pt[1], 'class': 'ad-wire' + ((prev[2] + pt[2]) / 2 < 0 ? ' ad-back' : '') }, g);
          prev = pt;
        }
      });
      // separators (seen edge-on at the angle of the leg ends)
      el('line', { x1: cx + R, y1: top, x2: cx - R, y2: top, 'class': 'ad-wire' }, g);
      var e = Math.cos(2 * Math.PI * n);
      el('line', { x1: cx + R * e, y1: top + h, x2: cx - R * e, y2: top + h, 'class': 'ad-wire' }, g);
      el('line', { x1: cx, y1: top - 14, x2: cx, y2: top + h + 22, 'class': 'ad-mast' }, g);
      dim(g, cx - R, top + h, cx + R, top + h, fmt(o.D), 26);
      dim(g, cx - R, top, cx - R, top + h, fmt(o.H), 30);
      text(g, cx, 20, T(x[2], x[3]), 'ad-cap');
    });
    caption(s, W, H, T('ant_cap_qfh', 'Side view, same scale · mount the loops at 90° to each other'));
    return s;
  }

  // crossed antennas (turnstile, cross-V): top view on the left, side view with the reflector on
  // the right. legs: [[x, y], …] tips seen from above in mm (x right, y up), centre at the hub.
  function drawCrossed(r, p, legs, sideHalf, sideDrop, cap) {
    var W = 640, H = 380, s = newSvg(W, H), g = el('g', {}, s), leg = r.parts[0].mm, lam = r.lam;
    var ext = 1; legs.forEach(function (t) { ext = Math.max(ext, Math.abs(t[0]), Math.abs(t[1])); });
    var refl = p.refl > 0 ? lam * p.refl : 0;
    var sc = Math.min(130 / ext, 260 / Math.max(2 * sideHalf, 1), (H - 130) / Math.max(sideDrop + refl, 1));
    var tx = 160, ty = 175;
    el('line', { x1: tx - 150, y1: ty, x2: tx + 150, y2: ty, 'class': 'ad-ext' }, g);
    el('line', { x1: tx, y1: ty - 150, x2: tx, y2: ty + 150, 'class': 'ad-ext' }, g);
    legs.forEach(function (t, i) {
      el('line', { x1: tx, y1: ty, x2: tx + t[0] * sc, y2: ty - t[1] * sc, 'class': 'ad-wire' + (i >= 2 ? ' ad-b' : '') }, g);
    });
    feed(g, tx, ty);
    text(g, tx, 22, T('ant_cap_topv', 'From above'), 'ad-cap');
    text(g, tx + legs[0][0] * sc + 4, ty - legs[0][1] * sc - 12, 'A', 'ad-cap', 'start');
    text(g, tx + legs[2][0] * sc + 6, ty - legs[2][1] * sc + 4, 'B', 'ad-cap', 'start');
    // side view: one element's two legs, drooping, and the reflector below
    var sx = 470, sy = 80, hx = sideHalf * sc, hy = sideDrop * sc;
    el('line', { x1: sx, y1: sy, x2: sx - hx, y2: sy + hy, 'class': 'ad-wire' }, g);
    el('line', { x1: sx, y1: sy, x2: sx + hx, y2: sy + hy, 'class': 'ad-wire' }, g);
    el('line', { x1: sx, y1: sy - 20, x2: sx, y2: H - 40, 'class': 'ad-mast' }, g);
    feed(g, sx, sy);
    dim(g, sx, sy, sx + hx, sy + hy, fmt(leg), -24);
    if (p.droop) text(g, sx - hx + 8, sy + hy + 18, p.droop + '°', 'ad-cap', 'start');
    if (refl) {
      var ry = sy + refl * sc, rw = Math.max(hx * 1.15, 60);
      el('line', { x1: sx - rw, y1: ry, x2: sx + rw, y2: ry, 'class': 'ad-wire ad-refl' }, g);
      dim(g, sx + rw, sy, sx + rw, ry, fmt(refl), -26);
      text(g, sx, ry + 18, T('ant_reflector', 'reflector'), 'ad-cap');
    }
    text(g, sx, 22, T('ant_cap_sidev', 'From the side'), 'ad-cap');
    caption(s, W, H, cap);
    return s;
  }
  function drawTurnstile(r, p) {
    var leg = r.parts[0].mm, d = p.droop * Math.PI / 180, h = leg * Math.cos(d);
    return drawCrossed(r, p, [[-h, 0], [h, 0], [0, -h], [0, h]], h, leg * Math.sin(d),
      T('ant_cap_turnstile', 'Dipole A fed by the coax, dipole B through the phasing line'));
  }
  function drawCrossV(r, p) {
    var leg = r.parts[0].mm, d = p.droop * Math.PI / 180, h = leg * Math.cos(d), a = p.angle * Math.PI / 360;
    // V A opens downwards on the page, V B (a quarter turn anticlockwise) to the right
    return drawCrossed(r, p, [[-h * Math.sin(a), -h * Math.cos(a)], [h * Math.sin(a), -h * Math.cos(a)], [h * Math.cos(a), -h * Math.sin(a)], [h * Math.cos(a), h * Math.sin(a)]],
      h * Math.sin(a), leg * Math.sin(d), T('ant_cap_crossv', 'Two V-dipoles on one hub, a quarter turn apart'));
  }
  function drawEgg(r, p) {
    var W = 640, H = 400, s = newSvg(W, H), g = el('g', {}, s), D = r.D, lam = r.lam;
    var refl = p.refl > 0 ? lam * p.refl : 0, sc = Math.min(300 / D, (H - 110) / (D + refl));
    var cx = 230, top = 50, R = D / 2 * sc, cy = top + R;
    el('circle', { cx: cx, cy: cy, r: R, 'class': 'ad-wire ad-loop' }, g);
    el('line', { x1: cx, y1: top, x2: cx, y2: top + 2 * R, 'class': 'ad-wire ad-b' }, g);
    el('line', { x1: cx, y1: top + 2 * R, x2: cx, y2: H - 40, 'class': 'ad-mast' }, g);
    feed(g, cx, top + 2 * R);
    el('rect', { x: cx - 7, y: top - 7, width: 14, height: 14, rx: 3, 'class': 'cx-block' }, g);
    dim(g, cx - R, cy, cx + R, cy, fmt(D), 0);
    text(g, cx + R + 10, cy - R * 0.7, 'A', 'ad-cap', 'start');
    text(g, cx + 10, top + 24, 'B', 'ad-cap', 'start');
    text(g, cx + 18, top - 4, T('ant_insulator', 'insulator'), 'ad-cap', 'start');
    if (refl) {
      var ry = top + 2 * R + refl * sc;
      el('line', { x1: cx - R * 1.3, y1: ry, x2: cx + R * 1.3, y2: ry, 'class': 'ad-wire ad-refl' }, g);
      dim(g, cx + R * 1.3, top + 2 * R, cx + R * 1.3, ry, fmt(refl), -26);
    }
    var lx = 450;
    text(g, lx, 90, T('ant_egg_l1', 'Loop A seen face on,'), 'ad-cap', 'start');
    text(g, lx, 110, T('ant_egg_l2', 'loop B edge on'), 'ad-cap', 'start');
    text(g, lx, 140, T('ant_loop', 'Loop conductor') + ':', 'ad-cap', 'start');
    text(g, lx, 160, fmt(r.parts[0].mm) + ' × 2', 'ad-lbl', 'start');
    caption(s, W, H, T('ant_cap_egg', 'Side view · feed at the bottom, the loops joined by an insulator at the top'));
    return s;
  }
  function drawLinden(r, p) {
    var W = 640, H = 430, s = newSvg(W, H), g = el('g', {}, s);
    var tot = r.parts[3].mm, half = r.parts[0].mm, par = r.parts[1].mm, rad = r.parts[2].mm, ti = p.tilt * Math.PI / 180;
    var sc = (H - 110) / tot, cx = 250, cy = (H - 20) / 2, gap = Math.max((tot - 2 * half) * sc, 6);
    // the parasitic wires at 45°, 135°, 225°, 315° around the axis, seen from the side
    [45, 135, 225, 315].forEach(function (a) {
      var ps = a * Math.PI / 180, x = cx + rad * Math.sin(ps) * sc, depth = Math.cos(ps);
      var hx = Math.cos(ps) * Math.sin(ti) * par / 2 * sc, hy = Math.cos(ti) * par / 2 * sc;
      el('line', { x1: x - hx, y1: cy + hy, x2: x + hx, y2: cy - hy, 'class': 'ad-wire ad-b' + (depth < 0 ? ' ad-back' : '') }, g);
    });
    el('line', { x1: cx, y1: cy - gap / 2 - half * sc, x2: cx, y2: cy - gap / 2, 'class': 'ad-wire' }, g);
    el('line', { x1: cx, y1: cy + gap / 2, x2: cx, y2: cy + gap / 2 + half * sc, 'class': 'ad-wire' }, g);
    el('line', { x1: cx, y1: cy, x2: 20, y2: cy, 'class': 'ad-coax' }, g);
    feed(g, cx, cy);
    dim(g, cx, cy - gap / 2 - half * sc, cx, cy + gap / 2 + half * sc, fmt(tot), -150);
    var x0 = cx + rad * Math.sin(Math.PI / 4) * sc;
    dim(g, cx, cy + gap / 2 + half * sc + 18, x0, cy + gap / 2 + half * sc + 18, fmt(rad), -16);
    var lx = 430;
    text(g, lx, 110, T('ant_parasitic', 'Parasitic wire') + ':', 'ad-cap', 'start');
    text(g, lx, 130, fmt(par) + ' × 4', 'ad-lbl', 'start');
    text(g, lx, 160, T('ant_tilt', 'Tilt of the parasitic wires') + ':', 'ad-cap', 'start');
    text(g, lx, 180, p.tilt + '°', 'ad-lbl', 'start');
    caption(s, W, H, T('ant_cap_linden', 'Side view · driven dipole in the middle, four tilted wires around it, not connected'));
    return s;
  }
  function drawYagi(r, p) {
    var els = r.els, W = 640, H = 380, s = newSvg(W, H), g = el('g', {}, s);
    var boom = els[els.length - 1].x, sc = Math.min((W - 120) / Math.max(boom, 1), (H - 150) / els[0].len);
    var x0 = (W - boom * sc) / 2, cy = 175;
    el('line', { x1: x0 - 30, y1: cy, x2: x0 + boom * sc + 30, y2: cy, 'class': 'ad-mast' }, g);
    els.forEach(function (e, i) {
      var x = x0 + e.x * sc, h = e.len / 2 * sc;
      if (e.de) {
        el('line', { x1: x, y1: cy - h, x2: x, y2: cy - 5, 'class': 'ad-wire' }, g);
        el('line', { x1: x, y1: cy + 5, x2: x, y2: cy + h, 'class': 'ad-wire' }, g);
        feed(g, x, cy);
      } else el('line', { x1: x, y1: cy - h, x2: x, y2: cy + h, 'class': 'ad-wire' + (i === 0 ? ' ad-refl' : '') }, g);
      text(g, x, cy - h - 14, i === 0 ? 'R' : (e.de ? 'DE' : 'D' + e.n), 'ad-cap');
      if (i > 0) dim(g, x0 + els[i - 1].x * sc, cy + 105, x, cy + 105, fmt(e.x - els[i - 1].x), 0);
    });
    text(g, x0 + boom * sc + 34, cy, '→', 'ad-lbl', 'start');
    caption(s, W, H, T('ant_cap_yagi', 'From above · point the end with the directors at the satellite'));
    return s;
  }

  // ---------- feed line & front end (#ant-fe) ----------
  // The receive chain from the antenna to the SDR: connectors, an LNA (at the antenna or at the
  // SDR), a filter, the coax and the SDR. Losses in dB at the chosen frequency, the system noise
  // figure by Friis' formula, and what an LNA at the antenna gains over none or one at the SDR.
  // Coax: dB per 100 m from published tables, log-log interpolated between their frequencies
  // (LMR-400 from Times Microwave's formula, dB/100 ft = 0.12229·√f + 0.00026·f).
  var CABLES = {
    rg174: { n: 'RG-174', d: 2.8, pts: [[144, 34], [432, 60], [1296, 110]] },
    rg58: { n: 'RG-58 C/U', d: 5.0, pts: [[50, 11], [144, 20], [432, 40], [1296, 90]] },
    lmr195: { n: 'LMR-195', d: 4.95, pts: [[30, 6.5], [50, 8.4], [150, 14.6], [220, 17.7], [450, 25.5], [900, 36.5], [1500, 47.7], [2500, 62.4]] },
    h155: { n: 'H-155', d: 5.4, pts: [[50, 6.5], [144, 11.2], [432, 19.8], [1296, 34.9]] },
    aircell7: { n: 'Aircell 7', d: 7.3, pts: [[50, 4.8], [144, 7.9], [432, 14.1], [1296, 26.1]] },
    rg213: { n: 'RG-213', d: 10.3, pts: [[50, 4.3], [144, 8.2], [432, 15], [1296, 26]] },
    ecoflex10: { n: 'Ecoflex 10', d: 10.2, pts: [[144, 4.8], [432, 8.9], [1296, 16.5]] },
    lmr400: { n: 'LMR-400', d: 10.3, k: [0.12229, 0.00026] }
  };
  var CABLE_ORDER = ['rg174', 'rg58', 'lmr195', 'h155', 'aircell7', 'rg213', 'ecoflex10', 'lmr400'];
  // dB per 100 m at f MHz, and whether f is inside the table's range
  function cableLoss(c, f) {
    if (c.k) return { db: (c.k[0] * Math.sqrt(f) + c.k[1] * f) / 0.3048, inRange: f >= 30 && f <= 6000 };
    var p = c.pts, i = 0;
    if (f <= p[0][0]) i = 0; else if (f >= p[p.length - 1][0]) i = p.length - 2;
    else while (f > p[i + 1][0]) i++;
    var a = p[i], b = p[i + 1], s = Math.log(b[1] / a[1]) / Math.log(b[0] / a[0]);
    return { db: a[1] * Math.pow(f / a[0], s), inRange: f >= p[0][0] * 0.8 && f <= p[p.length - 1][0] * 1.2 };
  }
  // LNAs: gain, noise figure, passband (MHz), current; makers' figures
  var LNAS = {
    none: null,
    sawbird_noaa: { n: 'Nooelec SAWbird NOAA', g: 20, nf: 0.7, lo: 135, hi: 140, ma: 80 },
    sawbird_2m: { n: 'Nooelec SAWbird+ 2m', g: 40, nf: 0.65, lo: 142, hi: 148, ma: 200 },
    custom: { n: '', g: 20, nf: 1, lo: 0, hi: 0, ma: 0 }
  };
  var LNA_ORDER = ['none', 'sawbird_noaa', 'sawbird_2m', 'custom'];
  // connectors: loss per mated pair (typical VHF/UHF), and a note key
  var CONNS = {
    sma: { n: 'SMA', loss: function () { return 0.1; } },
    n: { n: 'N', loss: function () { return 0.1; } },
    bnc: { n: 'BNC', loss: function () { return 0.1; } },
    uhf: { n: 'UHF (PL-259 / SO-239)', loss: function (f) { return f > 300 ? 0.2 : 0.1; } },
    f: { n: 'F (75 Ω)', loss: function () { return 0.3; } },
    none: { n: '', loss: function () { return 0; } }
  };
  var CONN_ORDER = ['sma', 'n', 'bnc', 'uhf', 'f', 'none'];
  var FE_DEF = { cable: 'h155', len: 10000, lna: 'none', pos: 'ant', g: 20, nf: 1, lo: 0, hi: 0,
                 filter: 'none', flo: 0, fhi: 0, floss: 1, conn: 'sma', adapters: 0, sdrnf: 8, power: 'bt' };
  if (!st.fe || typeof st.fe !== 'object') {
    st.fe = JSON.parse(JSON.stringify(FE_DEF));
    if (root.getAttribute('data-type') === 'vdipole') st.fe.lna = 'sawbird_noaa';
  }
  for (var fk in FE_DEF) if (FE_DEF.hasOwnProperty(fk) && (st.fe[fk] === undefined || st.fe[fk] === null)) st.fe[fk] = FE_DEF[fk];

  function db2lin(x) { return Math.pow(10, x / 10); }
  function lin2db(x) { return 10 * Math.log(x) / Math.LN10; }
  // Friis: stages [{g: dB, nf: dB}] → system NF in dB
  function friis(stages) {
    var F = 0, G = 1;
    stages.forEach(function (s, i) {
      var f = db2lin(s.nf);
      F += i === 0 ? f : (f - 1) / G;
      G *= db2lin(s.g);
    });
    return lin2db(F);
  }
  function passive(name, k, db) { return { name: name, k: k, g: -db, nf: db, kind: 'loss' }; }

  // the chain for frequency f; pos 'ant' | 'sdr' | 'none' overrides where the LNA sits
  function chain(f, fe, pos) {
    var warn = [], st0 = [];
    var cAnt = CONNS[fe.conn] || CONNS.sma;
    var lnaDef = fe.lna === 'custom' ? { n: T('fe_lna_custom', 'Your LNA'), g: fe.g, nf: fe.nf, lo: fe.lo, hi: fe.hi } : LNAS[fe.lna];
    var usePos = pos || (lnaDef ? fe.pos : 'none');
    var lna = null;
    if (lnaDef && usePos !== 'none') {
      var inBand = !(lnaDef.lo > 0 && lnaDef.hi > 0) || (f >= lnaDef.lo && f <= lnaDef.hi);
      lna = { name: lnaDef.n, k: 'lna', g: inBand ? lnaDef.g : -40, nf: inBand ? lnaDef.nf : 40, kind: inBand ? 'lna' : 'block' };
      if (!inBand) warn.push(T('fe_w_lna_band', 'The LNA\'s filter passes only {lo}–{hi} MHz: it blocks {f} MHz.').replace('{lo}', lnaDef.lo).replace('{hi}', lnaDef.hi).replace('{f}', f));
    }
    var filt = null;
    if (fe.filter === 'fm') {
      var inFm = f >= 87.5 && f <= 108;
      filt = { name: T('fe_filter_fm', 'FM broadcast stop filter'), k: 'filter', g: inFm ? -30 : -fe.floss, nf: inFm ? 30 : fe.floss, kind: inFm ? 'block' : 'loss' };
      if (inFm) warn.push(T('fe_w_fm', 'The FM stop filter blocks 87.5–108 MHz, including {f} MHz.').replace('{f}', f));
    } else if (fe.filter === 'bp') {
      var inBp = f >= fe.flo && f <= fe.fhi;
      filt = { name: T('fe_filter_bp', 'Band-pass filter') + ' ' + fe.flo + '–' + fe.fhi + ' MHz', k: 'filter', g: inBp ? -fe.floss : -40, nf: inBp ? fe.floss : 40, kind: inBp ? 'loss' : 'block' };
      if (!inBp) warn.push(T('fe_w_bp', 'The band-pass filter ({lo}–{hi} MHz) blocks {f} MHz.').replace('{lo}', fe.flo).replace('{hi}', fe.fhi).replace('{f}', f));
    }
    var cl = cableLoss(CABLES[fe.cable] || CABLES.h155, f);
    var coax = passive((CABLES[fe.cable] || CABLES.h155).n + ' · ' + fmtLen(fe.len), 'coax', cl.db * fe.len / 100000);
    var sdrConn = passive('SMA · ' + T('fe_at_sdr', 'at the SDR') + (fe.adapters ? ' + ' + fe.adapters : ''), 'conn', 0.1 * (1 + fe.adapters));
    if (fe.conn !== 'none') st0.push(passive(cAnt.n.split(' (')[0] + ' · ' + T('fe_at_ant', 'at the antenna'), 'conn', cAnt.loss(f)));
    if (lna && usePos === 'ant') { st0.push(lna); }
    if (filt && usePos === 'ant') st0.push(filt);
    st0.push(coax);
    st0.push(sdrConn);
    if (filt && usePos !== 'ant') st0.push(filt);
    if (lna && usePos === 'sdr') st0.push(lna);
    st0.push({ name: T('fe_sdr', 'SDR'), k: 'sdr', g: 0, nf: fe.sdrnf, kind: 'sdr' });
    var nf = friis(st0);
    var gain = 0, before = 0, seenLna = false;
    st0.forEach(function (s) { if (s.kind !== 'sdr') gain += s.g; if (s.kind === 'lna') seenLna = true; if (!seenLna && s.kind === 'loss') before += -s.g; });
    return { stages: st0, nf: nf, gain: gain, lossBefore: before, coaxDb: coax.nf, coaxPer100: cl.db, inRange: cl.inRange, warn: warn, lna: lnaDef, pos: usePos };
  }
  function fmtLen(mm) {
    if (st.unit === 'in') { var ft = mm / 304.8; return (ft < 10 ? ft.toFixed(1) : Math.round(ft)) + ' ft'; }
    var m = mm / 1000; return (m < 10 ? +m.toFixed(1) : Math.round(m)) + ' m';
  }
  function dB(x, plus) { var s = (Math.round(x * 10) / 10).toFixed(1); return (plus && x > 0 ? '+' : '') + s + ' dB'; }

  // ---- form ----
  var feBox = document.getElementById('ant-fe');
  function sel(id, opts, val) {
    var s = document.createElement('select');
    s.className = 'form-control form-control-sm'; s.id = id;
    opts.forEach(function (o) { var e = document.createElement('option'); e.value = o[0]; e.textContent = o[1]; if (String(o[0]) === String(val)) e.selected = true; s.appendChild(e); });
    return s;
  }
  function num(id, val, step) {
    var i = document.createElement('input');
    i.type = 'number'; i.inputMode = 'decimal'; i.className = 'form-control form-control-sm'; i.id = id; i.value = val; i.step = step || 'any';
    return i;
  }
  function field(label, ctl, hint) {
    var l = document.createElement('label'); l.className = 'ant-field';
    var s = document.createElement('span'); s.textContent = label; l.appendChild(s); l.appendChild(ctl);
    if (hint) { var h = document.createElement('small'); h.textContent = hint; l.appendChild(h); }
    return l;
  }
  function feForm() {
    if (!feBox) return;
    var fe = st.fe, form = feBox.querySelector('.fe-form');
    form.innerHTML = '';
    var lenUnit = st.unit === 'in' ? 'ft' : 'm';
    var lenVal = st.unit === 'in' ? +(fe.len / 304.8).toFixed(1) : +(fe.len / 1000).toFixed(2);
    var cab = sel('fe-cable', CABLE_ORDER.map(function (k) { return [k, CABLES[k].n + ' (Ø ' + CABLES[k].d + ' mm)']; }), fe.cable);
    var len = num('fe-len', lenVal, 0.1);
    var conn = sel('fe-conn', CONN_ORDER.map(function (k) { return [k, k === 'none' ? T('fe_conn_none', 'None (soldered)') : CONNS[k].n]; }), fe.conn);
    var ad = num('fe-adapters', fe.adapters, 1); ad.min = 0; ad.max = 6;
    var lna = sel('fe-lna', LNA_ORDER.map(function (k) { return [k, k === 'none' ? T('fe_lna_none', 'No LNA') : (k === 'custom' ? T('fe_lna_custom', 'Your LNA') : LNAS[k].n)]; }), fe.lna);
    var pos = sel('fe-pos', [['ant', T('fe_pos_ant', 'At the antenna')], ['sdr', T('fe_pos_sdr', 'At the SDR')]], fe.pos);
    var filt = sel('fe-filter', [['none', T('fe_filter_none', 'No extra filter')], ['fm', T('fe_filter_fm', 'FM broadcast stop filter')], ['bp', T('fe_filter_bp', 'Band-pass filter')]], fe.filter);
    var power = sel('fe-power', [['bt', T('fe_pw_bt', 'Bias tee (power through the coax)')], ['usb', T('fe_pw_usb', 'USB or separate supply')]], fe.power);
    var sdrnf = num('fe-sdrnf', fe.sdrnf, 0.5);
    form.appendChild(field(T('fe_cable', 'Coax'), cab));
    form.appendChild(field(T('fe_len', 'Coax length') + ' (' + lenUnit + ')', len));
    form.appendChild(field(T('fe_conn', 'Connector at the antenna'), conn));
    form.appendChild(field(T('fe_adapters', 'Adapters in the line'), ad, T('fe_adapters_hint', 'About 0.1 dB each.')));
    form.appendChild(field(T('fe_lna', 'LNA'), lna));
    if (fe.lna !== 'none') form.appendChild(field(T('fe_pos', 'LNA position'), pos));
    if (fe.lna === 'custom') {
      var g = num('fe-g', fe.g, 0.5), nf = num('fe-nf', fe.nf, 0.1), lo = num('fe-lo', fe.lo || '', 1), hi = num('fe-hi', fe.hi || '', 1);
      form.appendChild(field(T('fe_gain', 'LNA gain') + ' (dB)', g));
      form.appendChild(field(T('fe_nf', 'LNA noise figure') + ' (dB)', nf));
      form.appendChild(field(T('fe_pass', 'LNA filter passband') + ' (MHz)', lo, T('fe_pass_hint', 'From; leave both empty for a wideband LNA.')));
      form.appendChild(field(' ', hi));
    }
    if (fe.lna !== 'none') form.appendChild(field(T('fe_power', 'LNA power'), power));
    form.appendChild(field(T('fe_filter', 'Filter'), filt));
    if (fe.filter === 'bp') {
      form.appendChild(field(T('fe_bp_from', 'Passes from') + ' (MHz)', num('fe-flo', fe.flo || '', 1)));
      form.appendChild(field(T('fe_bp_to', 'to') + ' (MHz)', num('fe-fhi', fe.fhi || '', 1)));
    }
    if (fe.filter !== 'none') form.appendChild(field(T('fe_floss', 'Filter loss') + ' (dB)', num('fe-floss', fe.floss, 0.1)));
    form.appendChild(field(T('fe_sdrnf', 'SDR noise figure') + ' (dB)', sdrnf, T('fe_sdrnf_hint', 'RTL-SDRs measure about 6–9 dB at VHF.')));
    // wiring
    function on(id, key, conv, rebuild) {
      var e = form.querySelector('#' + id); if (!e) return;
      e.addEventListener(e.tagName === 'SELECT' ? 'change' : 'input', function () {
        var v = e.tagName === 'SELECT' ? e.value : parseFloat(String(e.value).replace(',', '.'));
        if (e.tagName !== 'SELECT' && (e.value === '')) v = 0;
        if (e.tagName !== 'SELECT' && (isNaN(v) || v < 0)) { e.classList.add('is-invalid'); return; }
        e.classList.remove('is-invalid');
        st.fe[key] = conv ? conv(v) : v;
        if (rebuild) feForm();
        feUpdate(); save();
      });
    }
    on('fe-cable', 'cable'); on('fe-len', 'len', function (v) { return st.unit === 'in' ? v * 304.8 : v * 1000; });
    on('fe-conn', 'conn'); on('fe-adapters', 'adapters', function (v) { return Math.min(6, Math.round(v)); });
    on('fe-lna', 'lna', null, true); on('fe-pos', 'pos'); on('fe-power', 'power');
    on('fe-g', 'g'); on('fe-nf', 'nf'); on('fe-lo', 'lo'); on('fe-hi', 'hi');
    on('fe-filter', 'filter', null, true); on('fe-flo', 'flo'); on('fe-fhi', 'fhi'); on('fe-floss', 'floss');
    on('fe-sdrnf', 'sdrnf');
  }

  // ---- the chain drawing ----
  function drawChain(c, narrow) {
    if (narrow) return drawChainV(c);
    var n = c.stages.length, W = 640, bw = Math.min(104, (W - 20 - (n - 1) * 14) / n), H = 190, y = 46, bh = 64;
    var s = newSvg(W, H), g = el('g', {}, s);
    var x0 = (W - (n * bw + (n - 1) * 14)) / 2, run = 0;
    text(g, 8, 18, T('fe_from_ant', 'Antenna'), 'ad-cap', 'start');
    c.stages.forEach(function (st1, i) {
      var x = x0 + i * (bw + 14);
      if (i) el('line', { x1: x - 14, y1: y + bh / 2, x2: x - 2, y2: y + bh / 2, 'class': 'fe-arrow', 'marker-end': 'url(#' + arr + ')' }, g);
      el('rect', { x: x, y: y, width: bw, height: bh, rx: 10, 'class': 'fe-blk fe-' + st1.kind }, g);
      var words = st1.name.split(' · ');
      var lim = Math.floor(bw / 6.6), label = words[0].length > lim ? words[0].slice(0, lim - 1) + '…' : words[0];
      text(g, x + bw / 2, y + 20, label, 'fe-name');
      if (words[1]) text(g, x + bw / 2, y + 36, words[1], 'fe-sub');
      if (st1.kind !== 'sdr') text(g, x + bw / 2, y + bh - 13, dB(st1.g, true), 'fe-db');
      else text(g, x + bw / 2, y + bh - 13, 'NF ' + dB(st1.nf), 'fe-db');
      if (st1.kind !== 'sdr') run += st1.g;
      text(g, x + bw / 2, y + bh + 18, st1.kind === 'sdr' ? '' : '∑ ' + dB(run, true), 'fe-run');
    });
    text(g, W / 2, H - 14, T('fe_total_nf', 'System noise figure') + ' ' + dB(c.nf) + ' · ' + T('fe_total_gain', 'gain to the SDR') + ' ' + dB(c.gain, true), 'fe-sum');
    return s;
  }
  // phones: the same chain top to bottom, one block a row, its dB and the running sum beside it
  function drawChainV(c) {
    var n = c.stages.length, W = 340, bh = 46, gap = 16, top = 26, H = top + n * (bh + gap) + 26;
    var s = newSvg(W, H), g = el('g', {}, s), run = 0, bw = 170, x = 8;
    text(g, 8, 12, T('fe_from_ant', 'Antenna'), 'ad-cap', 'start');
    c.stages.forEach(function (st1, i) {
      var y = top + i * (bh + gap);
      if (i) el('line', { x1: x + bw / 2, y1: y - gap, x2: x + bw / 2, y2: y - 2, 'class': 'fe-arrow', 'marker-end': 'url(#' + arr + ')' }, g);
      el('rect', { x: x, y: y, width: bw, height: bh, rx: 10, 'class': 'fe-blk fe-' + st1.kind }, g);
      var words = st1.name.split(' · ');
      text(g, x + 10, y + 17, words[0].length > 22 ? words[0].slice(0, 21) + '…' : words[0], 'fe-name', 'start');
      if (words[1]) text(g, x + 10, y + 33, words[1], 'fe-sub', 'start');
      text(g, x + bw + 12, y + 17, st1.kind === 'sdr' ? 'NF ' + dB(st1.nf) : dB(st1.g, true), 'fe-db', 'start');
      if (st1.kind !== 'sdr') { run += st1.g; text(g, x + bw + 12, y + 33, '∑ ' + dB(run, true), 'fe-run', 'start'); }
    });
    text(g, 8, H - 10, 'NF ' + dB(c.nf) + ' · ' + T('fe_total_gain', 'gain to the SDR') + ' ' + dB(c.gain, true), 'fe-sum', 'start');
    return s;
  }
  // three bars: no LNA / LNA at the SDR / LNA at the antenna
  function drawCompare(f, fe, narrow) {
    if (fe.lna === 'none') return null;
    var opts = [['none', T('fe_cmp_none', 'No LNA')], ['sdr', T('fe_cmp_sdr', 'LNA at the SDR')], ['ant', T('fe_cmp_ant', 'LNA at the antenna')]];
    var vals = opts.map(function (o) { return chain(f, fe, o[0]).nf; });
    var W = narrow ? 340 : 640, lab = narrow ? 138 : 170, room = narrow ? 112 : 150;
    var mx = Math.min(30, Math.max.apply(null, vals.concat([3]))), H = 40 + opts.length * 34, s = newSvg(W, H), g = el('g', {}, s);
    text(g, 8, 14, T('fe_cmp_title', 'System noise figure: lower is better, every dB is SNR'), 'ad-cap', 'start');
    opts.forEach(function (o, i) {
      var y = 30 + i * 34, w = Math.max(2, (W - lab - room) * Math.min(vals[i], mx) / mx);
      text(g, 8, y + 11, o[1], 'fe-name', 'start');
      el('rect', { x: lab, y: y, width: w, height: 22, rx: 6, 'class': 'fe-bar' + (o[0] === fe.pos ? ' is-on' : '') }, g);
      text(g, lab + 6 + w, y + 11, dB(vals[i]) + (i ? '  (' + dB(vals[i] - vals[0], true).replace('+', '+') + ')' : ''), 'fe-db', 'start');
    });
    return s;
  }

  // ---- advice ----
  function advice(f, fe, c) {
    var a = [];
    if (f >= 136 && f <= 138) a.push(T('fe_a_137', 'Weather satellites (137 MHz): a SAW-filtered LNA at the antenna helps most. Pagers and FM broadcast nearby can overload an RTL-SDR without the filter.'));
    else if (f >= 144 && f <= 146) a.push(T('fe_a_2m', '2 m: a filtered 2 m LNA at the antenna (such as the SAWbird+ 2m) keeps pagers and FM broadcast out.'));
    else if (f >= 430 && f <= 440) a.push(T('fe_a_70', '70 cm: coax loses about twice as much as at 2 m. Put the LNA at the antenna and keep the coax short or low-loss.'));
    else a.push(T('fe_a_other', 'Put any LNA at the antenna, before the coax: loss in front of the LNA adds straight to the noise figure.'));
    if (c.coaxDb > 3 && (fe.lna === 'none' || c.pos === 'sdr')) a.push(T('fe_a_coax', 'The coax loses {db} here. An LNA at the antenna would hide most of that loss.').replace('{db}', dB(c.coaxDb)));
    if (fe.lna !== 'none' && c.pos === 'sdr') a.push(T('fe_a_pos', 'An LNA at the SDR end cannot recover the coax loss in front of it; move it to the antenna.'));
    if (c.gain > 45) a.push(T('fe_a_gain', 'Over 45 dB of gain reaches the SDR: lower the SDR\'s gain, or strong signals will overload it.'));
    if (fe.lna !== 'none' && fe.power === 'bt') a.push(T('fe_a_bt', 'Bias tee: RTL-SDR Blog V3/V4 dongles give 4.5 V on the antenna socket. Anything between the SDR and the LNA must pass DC. In this station\'s settings: iss_bias_tee for the ISS dongle.'));
    if (fe.lna !== 'none' && fe.power !== 'bt') a.push(T('fe_a_usb', 'Powered on its own: keep the SDR\'s bias tee off, so two supplies never meet on the coax.'));
    if (fe.conn === 'uhf' && f > 300) a.push(T('fe_a_uhf', 'UHF (PL-259) plugs are not constant-impedance: fine on 2 m, but prefer N or SMA at 70 cm.'));
    if (fe.conn === 'f') a.push(T('fe_a_f', 'F connectors are 75 Ω TV fittings: the mismatch to 50 Ω costs about 0.2 dB, and they let water in.'));
    a.push(T('fe_a_weather', 'Outdoors: N connectors seal best; wrap any connector in self-amalgamating tape and point it down so water runs off.'));
    if (!c.inRange) a.push(T('fe_a_range', 'This coax\'s loss is extrapolated beyond its published data at this frequency.'));
    return a;
  }

  function feUpdate() {
    if (!feBox) return;
    var f = st.f, fe = st.fe, c = chain(f, fe);
    var dia = feBox.querySelector('.fe-chain');
    dia.innerHTML = '';
    var narrow = (dia.clientWidth || 640) < 520;
    dia.appendChild(drawChain(c, narrow));
    if (narrow) dia.firstChild.style.maxWidth = '420px';
    var cmp = feBox.querySelector('.fe-cmp');
    cmp.innerHTML = '';
    var cs = drawCompare(f, fe, narrow); if (cs) cmp.appendChild(cs);
    cmp.hidden = !cs;
    var kpi = feBox.querySelector('.fe-kpis');
    var per = st.unit === 'in' ? (Math.round(c.coaxPer100 * 3.048) / 10) + ' dB/100 ft' : (Math.round(c.coaxPer100 * 10) / 10) + ' dB/100 m';
    var items = [[T('fe_k_coax', 'Coax loss'), dB(c.coaxDb), fmtLen(fe.len) + ' · ' + per],
                 [T('fe_k_before', 'Loss before the first amplifier'), dB(c.lossBefore), T('fe_k_before_sub', 'adds straight to the noise figure')],
                 [T('fe_total_nf', 'System noise figure'), dB(c.nf), ''],
                 [T('fe_k_gain', 'Gain to the SDR'), dB(c.gain, true), '']];
    if (fe.lna !== 'none') {
      var none = chain(f, fe, 'none').nf;
      var d1 = none - c.nf;
      items.push([d1 >= 0 ? T('fe_k_better', 'LNA improves the SNR by') : T('fe_k_worse', 'LNA makes the SNR worse by'), dB(Math.abs(d1)), T('fe_k_better_sub', 'compared with no LNA')]);
    }
    kpi.innerHTML = '';
    items.forEach(function (it) {
      var d = document.createElement('div'); d.className = 'kpi fe-kpi';
      d.innerHTML = '<span class="kpi-l"></span><b class="kpi-v"></b><small></small>';
      d.children[0].textContent = it[0]; d.children[1].textContent = it[1]; d.children[2].textContent = it[2];
      kpi.appendChild(d);
    });
    var w = feBox.querySelector('.fe-warn');
    w.innerHTML = ''; w.hidden = !c.warn.length;
    c.warn.forEach(function (x) { var p = document.createElement('p'); p.innerHTML = '<i class="fas fa-exclamation-triangle"></i> '; p.appendChild(document.createTextNode(x)); w.appendChild(p); });
    var ul = feBox.querySelector('.fe-advice');
    ul.innerHTML = '';
    advice(f, fe, c).forEach(function (x) { var li = document.createElement('li'); li.textContent = x; ul.appendChild(li); });
    last && (last.fe = c);
    if (typeof coaxUpdate === 'function' && last && last.coax) coaxUpdate();
  }

  // the front end on the print sheet: the chain, a checklist and the warnings
  function feSheet(sheetEl) {
    if (!feBox || !last) return;
    var f = st.f, fe = st.fe, c = chain(f, fe);
    var box = document.createElement('div');
    box.className = 'ap-fe';
    var h = document.createElement('h2'); h.textContent = T('fe_title', 'Feed line & front end'); box.appendChild(h);
    var fig = document.createElement('div'); fig.className = 'ap-fig ap-fig-fe'; fig.appendChild(drawChain(c)); box.appendChild(fig);
    var tb = document.createElement('table'); tb.className = 'ap-table';
    var rows = [];
    if (fe.conn !== 'none') rows.push([CONNS[fe.conn].n + ' ' + T('fe_at_ant', 'at the antenna'), '× 1', dB(-CONNS[fe.conn].loss(f))]);
    if (fe.lna !== 'none') rows.push([(fe.lna === 'custom' ? T('fe_lna_custom', 'Your LNA') : LNAS[fe.lna].n) + ' · ' + (fe.pos === 'ant' ? T('fe_pos_ant', 'At the antenna') : T('fe_pos_sdr', 'At the SDR')) + ' · ' + (fe.power === 'bt' ? T('fe_pw_bt', 'Bias tee (power through the coax)') : T('fe_pw_usb', 'USB or separate supply')), '× 1', dB(c.stages.filter(function (s) { return s.k === 'lna'; })[0].g, true)]);
    if (fe.filter !== 'none') rows.push([c.stages.filter(function (s) { return s.k === 'filter'; })[0].name, '× 1', dB(-fe.floss)]);
    rows.push([CABLES[fe.cable].n + ' · ' + fmtLen(fe.len), '', dB(-c.coaxDb)]);
    rows.push(['SMA ' + T('fe_at_sdr', 'at the SDR') + (fe.adapters ? ' + ' + fe.adapters + ' ' + T('fe_adapters_short', 'adapters') : ''), '× ' + (1 + fe.adapters), dB(-0.1 * (1 + fe.adapters))]);
    rows.push([T('fe_total_nf', 'System noise figure'), '', dB(c.nf)]);
    rows.forEach(function (r, i) {
      var tr = document.createElement('tr');
      tr.innerHTML = '<td class="ap-box">' + (i < rows.length - 1 ? '☐' : '') + '</td><td></td><td></td><td class="num"></td>';
      tr.children[1].textContent = r[0]; tr.children[2].textContent = r[1]; tr.children[3].textContent = r[2];
      tb.appendChild(tr);
    });
    box.appendChild(tb);
    c.warn.forEach(function (x) { var p = document.createElement('p'); p.className = 'ap-warn'; p.textContent = '⚠ ' + x; box.appendChild(p); });
    var ul = document.createElement('ul'); ul.className = 'ap-adv';
    advice(f, fe, c).forEach(function (x) { var li = document.createElement('li'); li.textContent = x; ul.appendChild(li); });
    box.appendChild(ul);
    sheetEl.appendChild(box);
  }
  if (feBox) {
    feBox.innerHTML = '<h3 class="mi-h3"></h3><p class="ant-desc fe-intro"></p><div class="fe-grid"><div class="fe-form mi-box"></div><div class="fe-out">' +
      '<div class="fe-warn" hidden></div><div class="fe-chain mi-box"></div><div class="fe-kpis kpis"></div><div class="fe-cmp mi-box"></div><ul class="fe-advice"></ul></div></div>';
    feBox.querySelector('h3').textContent = T('fe_title', 'Feed line & front end');
    feBox.querySelector('.fe-intro').textContent = T('fe_intro', 'Everything between the antenna and the SDR: connectors, an LNA, a filter and the coax. The losses are worked out at the frequency above.');
  }

  // ---------- radiation pattern (#ant-pat) ----------
  // Far field of each antenna from an assumed current on its wires (the classic sinusoidal
  // distribution of resonant elements), summed over short segments: A = Σ I·dl·û·e^{jk r̂·r}.
  // Free space: no ground, no losses, no feed line. Directivity by integrating over the sphere.
  // Axes: x north, y east, z up; azimuth from north towards east, elevation from the horizon.
  // Circular components (IEEE, e^{jωt}): E_R = (Eθ + jEφ)/√2, E_L = (Eθ − jEφ)/√2.
  var PAT_EL = 2, PAT_AZ = 4;                     // grid steps, degrees
  function wire(segs, a, b, nseg, cur) {
    // a, b: end points (mm); cur(s, len) → [re, im] current at distance s from a, flowing a→b
    var dx = b[0] - a[0], dy = b[1] - a[1], dz = b[2] - a[2], len = Math.sqrt(dx * dx + dy * dy + dz * dz);
    if (!(len > 0)) return;
    var u = [dx / len, dy / len, dz / len], dl = len / nseg;
    if (REC) REC.push([a.slice(), b.slice()]);
    for (var i = 0; i < nseg; i++) {
      var s = (i + 0.5) * dl, c = cur(s, len);
      segs.push({ p: [a[0] + u[0] * s, a[1] + u[1] * s, a[2] + u[2] * s], u: u, re: c[0] * dl, im: c[1] * dl });
    }
  }
  var REC = null;                                  // set by model(): the wires, for the 3D view
  function nseg(len, lam) { return Math.max(6, Math.ceil(len / (lam / 40))); }
  function cplx(a, ph) { return [a * Math.cos(ph), a * Math.sin(ph)]; }

  // the wire model of the antenna on screen; opt.orient 'h' | 'v' for the dipole
  function antennaWires(type, r, p, opt) {
    var lam = r.lam, segs = [];
    if (type === 'vdipole' || type === 'dipole') {
      var h = r.parts[0].mm, ke = Math.PI / (2 * h), half;
      if (type === 'vdipole') {
        half = p.angle * Math.PI / 360;
        var tipN = [h * Math.sin(half), h * Math.cos(half), 0], tipS = [-h * Math.sin(half), h * Math.cos(half), 0];
        // the apex at the origin, the legs opening towards east; tips north and south of it
        wire(segs, tipN, [0, 0, 0], nseg(h, lam), function (s) { return [Math.sin(ke * s), 0]; });
        wire(segs, [0, 0, 0], tipS, nseg(h, lam), function (s) { return [Math.sin(ke * (h - s)), 0]; });
      } else {
        var g = (p.gap || 0) / 2, ax = opt.orient === 'v' ? [0, 0, 1] : [1, 0, 0];
        var P = function (t) { return [ax[0] * t, ax[1] * t, ax[2] * t]; };
        wire(segs, P(-(h + g)), P(-g), nseg(h, lam), function (s) { return [Math.sin(ke * s), 0]; });
        wire(segs, P(g), P(h + g), nseg(h, lam), function (s) { return [Math.sin(ke * (h - s)), 0]; });
      }
    } else if (type === 'gp') {
      var hr = r.parts[0].mm, hl = r.parts[1].mm, k1 = Math.PI / (2 * hr), k2 = Math.PI / (2 * hl), dr = p.droop * Math.PI / 180;
      wire(segs, [0, 0, 0], [0, 0, hr], nseg(hr, lam), function (s) { return [Math.sin(k1 * (hr - s)), 0]; });
      [0, 90, 180, 270].forEach(function (a) {
        var az = a * Math.PI / 180, tip = [hl * Math.cos(dr) * Math.cos(az), hl * Math.cos(dr) * Math.sin(az), -hl * Math.sin(dr)];
        // the return current flows in towards the feed, a quarter of it in each radial
        wire(segs, tip, [0, 0, 0], nseg(hl, lam), function (s) { return [0.25 * Math.sin(k2 * s), 0]; });
      });
    } else if (type === 'jpole') {
      var aL = r.parts[0].mm, bL = r.parts[1].mm, sp = r.spacing, Lr = aL - bL, kr = Math.PI / Lr, ks = Math.PI / (2 * bL);
      // the half-wave radiator above the stub, then the stub's two sides with opposite currents
      wire(segs, [0, 0, bL], [0, 0, aL], nseg(Lr, lam), function (s) { return [Math.sin(kr * s), 0]; });
      wire(segs, [0, 0, 0], [0, 0, bL], nseg(bL, lam), function (s) { return [0.5 * Math.cos(ks * s), 0]; });
      wire(segs, [sp, 0, 0], [sp, 0, bL], nseg(bL, lam), function (s) { return [-0.5 * Math.cos(ks * s), 0]; });
    } else if (type === 'qfh') {
      // each loop: feed at the top centre → half top bar → helix leg down → bottom bar → leg up →
      // half top bar back; a one-wavelength loop's standing wave cos(2πs/L) along that path. The
      // larger loop lags by 45°, the smaller leads by 45° (their 90° phasing).
      [[r.L, 0, Math.PI / 4], [r.S, Math.PI / 2, -Math.PI / 4]].forEach(function (lp) {
        var o = lp[0], R = o.D / 2, H = o.H, a0 = lp[1], ph = lp[2], n = p.turns, pts = [], m = 48;
        pts.push([0, 0, H]);
        pts.push([R * Math.cos(a0), R * Math.sin(a0), H]);
        for (var i = 1; i <= m; i++) { var t = i / m, an = a0 + 2 * Math.PI * n * t; pts.push([R * Math.cos(an), R * Math.sin(an), H - H * t]); }
        var b0 = a0 + 2 * Math.PI * n, b1 = b0 + Math.PI;
        pts.push([0, 0, 0]);
        pts.push([R * Math.cos(b1), R * Math.sin(b1), 0]);
        for (i = 1; i <= m; i++) { t = i / m; an = b1 - 2 * Math.PI * n * t; pts.push([R * Math.cos(an), R * Math.sin(an), H * t]); }
        pts.push([0, 0, H]);
        var tot = 0, segl = [];
        for (i = 1; i < pts.length; i++) { var d = Math.sqrt(Math.pow(pts[i][0] - pts[i - 1][0], 2) + Math.pow(pts[i][1] - pts[i - 1][1], 2) + Math.pow(pts[i][2] - pts[i - 1][2], 2)); segl.push(d); tot += d; }
        var acc = 0;
        for (i = 1; i < pts.length; i++) {
          (function (s0) {
            wire(segs, pts[i - 1], pts[i], Math.max(1, Math.ceil(segl[i - 1] / (lam / 40))), function (s) {
              return cplx(Math.cos(2 * Math.PI * (s0 + s) / tot), ph);
            });
          })(acc);
          acc += segl[i - 1];
        }
      });
    } else if (type === 'turnstile' || type === 'crossv') {
      // two dipoles a quarter turn apart, B fed 90° late through the phasing line (x then −j·y:
      // right-hand circular upwards); legs drooping; the cross-V's legs also bent into a V
      var lg = r.parts[0].mm, kl = Math.PI / (2 * lg), dd = p.droop * Math.PI / 180;
      var ha = type === 'crossv' ? p.angle * Math.PI / 360 : Math.PI / 2;
      [[0, 0], [Math.PI / 2, -Math.PI / 2]].forEach(function (e) {
        var rot = e[0], ph = e[1];
        // in the element's own frame the current flows from tip 1 to tip 2 along +x
        // (a V opens towards −y, like the V-dipole above rotated)
        var t1 = [-lg * Math.cos(dd) * Math.sin(ha), -lg * Math.cos(dd) * Math.cos(ha), -lg * Math.sin(dd)];
        var t2 = [lg * Math.cos(dd) * Math.sin(ha), -lg * Math.cos(dd) * Math.cos(ha), -lg * Math.sin(dd)];
        var R = function (v) { return [v[0] * Math.cos(rot) - v[1] * Math.sin(rot), v[0] * Math.sin(rot) + v[1] * Math.cos(rot), v[2]]; };
        wire(segs, R(t1), [0, 0, 0], nseg(lg, lam), function (s) { return cplx(Math.sin(kl * s), ph); });
        wire(segs, [0, 0, 0], R(t2), nseg(lg, lam), function (s) { return cplx(Math.sin(kl * (lg - s)), ph); });
      });
      if (p.refl > 0) screen(segs, lam * p.refl);
    } else if (type === 'eggbeater') {
      // two one-wavelength loops standing on the feed point, crossed; current cos(2πs/L) from the
      // feed, loop B 90° late
      var Lc = r.parts[0].mm, Rr = Lc / (2 * Math.PI), m2 = 72;
      [[0, 0], [Math.PI / 2, -Math.PI / 2]].forEach(function (e) {
        var rot = e[0], ph = e[1], prev = [0, 0, 0];
        for (var i = 1; i <= m2; i++) {
          var phi = 2 * Math.PI * i / m2, q = Rr * Math.sin(phi);
          var pt = [q * Math.cos(rot), q * Math.sin(rot), Rr - Rr * Math.cos(phi)];
          (function (s0) {
            wire(segs, prev, pt, 1, function (s) { return cplx(Math.cos(2 * Math.PI * (s0 + s) / Lc), ph); });
          })((i - 1) * Lc / m2);
          prev = pt;
        }
      });
      if (p.refl > 0) screen(segs, lam * p.refl);
    } else if (type === 'lindenblad') {
      // modelled as the classic Lindenblad: four tilted half-wave dipoles around the axis, all in
      // phase, which the parasitic version imitates
      var pl = r.parts[1].mm, hl2 = pl / 2, kp = Math.PI / pl, rd = r.parts[2].mm, tl = p.tilt * Math.PI / 180;
      [0, 90, 180, 270].forEach(function (a) {
        var ps = a * Math.PI / 180, c = [rd * Math.cos(ps), rd * Math.sin(ps), 0];
        var u = [-Math.sin(ps) * Math.sin(tl) * LIND_SENSE, Math.cos(ps) * Math.sin(tl) * LIND_SENSE, Math.cos(tl)];
        var e1 = [c[0] - u[0] * hl2, c[1] - u[1] * hl2, -u[2] * hl2], e2 = [c[0] + u[0] * hl2, c[1] + u[1] * hl2, u[2] * hl2];
        wire(segs, e1, e2, nseg(pl, lam), function (s) { return [Math.sin(kp * s), 0]; });
      });
    } else if (type === 'yagi') {
      // a travelling wave along the boom (β = 1.3·k, a slow wave as on a Yagi), the
      // reflector a little weaker, the directors weaker towards the tip; the boom points north,
      // raised to the aim elevation, the elements horizontal east–west
      var ay = p.aim * Math.PI / 180, bv = [Math.cos(ay), 0, Math.sin(ay)], kk = 2 * Math.PI / lam;
      r.els.forEach(function (e, i) {
        var amp = i === 0 ? 0.9 : (e.de ? 1 : Math.max(0.4, 0.8 - 0.05 * (e.n - 1))), ph = -YAGI_BETA * kk * e.x;
        var c = [bv[0] * e.x, bv[1] * e.x, bv[2] * e.x], hh = e.len / 2, ke2 = Math.PI / e.len;
        wire(segs, [c[0], c[1] - hh, c[2]], [c[0], c[1] + hh, c[2]], nseg(e.len, lam), function (s) { return cplx(amp * Math.sin(ke2 * s), ph); });
      });
    }
    return segs;
  }
  var LIND_SENSE = 1, YAGI_BETA = 1.3;   // β checked: 3, 5, 7 elements give 6.5, 9.1, 10.4 dBi
  // a ground screen d below the feed: each segment's mirror image with the current reversed
  // (horizontal currents image opposite, vertical ones the same); the pattern then covers the
  // upper half only
  function screen(segs, d) {
    var n = segs.length;
    for (var i = 0; i < n; i++) {
      var g = segs[i];
      segs.push({ p: [g.p[0], g.p[1], -2 * d - g.p[2]], u: [g.u[0], g.u[1], -g.u[2]], re: -g.re, im: -g.im });
    }
    segs.screen = true;
    if (REC) REC.screen = d;
  }

  // the pattern on the grid: total, RHCP and LHCP directivity (linear), normalised by the
  // power over the whole sphere
  function pattern(segs, lam) {
    var k = 2 * Math.PI / lam, nEl = Math.round(180 / PAT_EL) + 1, nAz = Math.round(360 / PAT_AZ);
    var tot = new Float64Array(nEl * nAz), rh = new Float64Array(nEl * nAz), lh = new Float64Array(nEl * nAz), sum = 0;
    var e0 = segs.screen ? Math.round(90 / PAT_EL) : 0;   // with a ground screen nothing below the horizon
    for (var ie = e0; ie < nEl; ie++) {
      var el = (-90 + ie * PAT_EL) * Math.PI / 180, th = Math.PI / 2 - el, ct = Math.cos(th), st = Math.sin(th);
      for (var ia = 0; ia < nAz; ia++) {
        var az = ia * PAT_AZ * Math.PI / 180, cp = Math.cos(az), sp = Math.sin(az);
        var rx = st * cp, ry = st * sp, rz = ct;
        var Ax = [0, 0], Ay = [0, 0], Az = [0, 0];
        for (var j = 0; j < segs.length; j++) {
          var sg = segs[j], phs = k * (rx * sg.p[0] + ry * sg.p[1] + rz * sg.p[2]);
          var c = Math.cos(phs), s = Math.sin(phs), re = sg.re * c - sg.im * s, im = sg.re * s + sg.im * c;
          Ax[0] += re * sg.u[0]; Ax[1] += im * sg.u[0];
          Ay[0] += re * sg.u[1]; Ay[1] += im * sg.u[1];
          Az[0] += re * sg.u[2]; Az[1] += im * sg.u[2];
        }
        // Eθ = A·θ̂, Eφ = A·φ̂ (constant factors drop out with the normalisation)
        var tx = ct * cp, ty = ct * sp, tz = -st, fx = -sp, fy = cp;
        var Et = [Ax[0] * tx + Ay[0] * ty + Az[0] * tz, Ax[1] * tx + Ay[1] * ty + Az[1] * tz];
        var Ef = [Ax[0] * fx + Ay[0] * fy, Ax[1] * fx + Ay[1] * fy];
        var t2 = Et[0] * Et[0] + Et[1] * Et[1] + Ef[0] * Ef[0] + Ef[1] * Ef[1];
        // E_R = (Eθ + jEφ)/√2, E_L = (Eθ − jEφ)/√2
        var rr = [Et[0] - Ef[1], Et[1] + Ef[0]], ll = [Et[0] + Ef[1], Et[1] - Ef[0]];
        var idx = ie * nAz + ia;
        tot[idx] = t2; rh[idx] = (rr[0] * rr[0] + rr[1] * rr[1]) / 2; lh[idx] = (ll[0] * ll[0] + ll[1] * ll[1]) / 2;
        var w = Math.cos(el) * (ie === e0 || ie === nEl - 1 ? 0.5 : 1);
        sum += t2 * w;
      }
    }
    var dOmega = (PAT_EL * Math.PI / 180) * (PAT_AZ * Math.PI / 180), norm = 4 * Math.PI / (sum * dOmega);
    for (var q = 0; q < tot.length; q++) { tot[q] *= norm; rh[q] *= norm; lh[q] *= norm; }
    return { tot: tot, rh: rh, lh: lh, nEl: nEl, nAz: nAz };
  }
  function dBi(x) { return x > 1e-12 ? 10 * Math.log(x) / Math.LN10 : -120; }
  // value at elevation/azimuth (degrees), bilinear on the grid
  function patAt(arr, P, el, az) {
    az = ((az % 360) + 360) % 360;
    var fe = (el + 90) / PAT_EL, fa = az / PAT_AZ, ie = Math.min(P.nEl - 2, Math.max(0, Math.floor(fe))), ia = Math.floor(fa) % P.nAz;
    var te = Math.min(1, Math.max(0, fe - ie)), ta = fa - Math.floor(fa), ia2 = (ia + 1) % P.nAz;
    var v00 = arr[ie * P.nAz + ia], v01 = arr[ie * P.nAz + ia2], v10 = arr[(ie + 1) * P.nAz + ia], v11 = arr[(ie + 1) * P.nAz + ia2];
    return (v00 * (1 - ta) + v01 * ta) * (1 - te) + (v10 * (1 - ta) + v11 * ta) * te;
  }

  // ---- the section ----
  var patBox = document.getElementById('ant-pat');
  if (!st.pat || typeof st.pat !== 'object') st.pat = { show: 'rh', el: 30, cut: 0, orient: 'h' };
  var patCache = { key: '', P: null }, patTimer = null;
  function patKey(r, p) { return st.type + '|' + st.f + '|' + JSON.stringify(p) + '|' + st.pat.orient; }
  function patShown(P) { return st.pat.show === 'rh' ? P.rh : P.tot; }
  function patLabel() { return st.pat.show === 'rh' ? T('pat_rhcp', 'RHCP gain (dBic)') : T('pat_total', 'Total gain (dBi)'); }

  if (patBox) {
    patBox.innerHTML = '<h3 class="mi-h3"></h3><p class="ant-desc pat-intro"></p>' +
      '<div class="pat-ctl"></div><div class="pat-kpis kpis"></div>' +
      '<div class="pat-grid"><figure class="pat-fig mi-box"><figcaption></figcaption><div class="pat-sky"><canvas width="440" height="440"></canvas></div><div class="pat-scale"></div></figure>' +
      '<figure class="pat-fig mi-box"><figcaption></figcaption><div class="pat-el"></div></figure>' +
      '<figure class="pat-fig mi-box"><figcaption></figcaption><div class="pat-az"></div></figure></div>' +
      '<p class="mi-note pat-note"><i class="fas fa-info-circle"></i> <span></span></p>';
    patBox.querySelector('h3').textContent = T('pat_title', 'Gain and direction');
    patBox.querySelector('.pat-intro').textContent = T('pat_intro', 'Where the antenna hears best, worked out from the dimensions above. Satellites send circular polarisation (right-hand for Meteor), so the RHCP gain is what a pass sees.');
    patBox.querySelector('.pat-note span').textContent = T('pat_note', 'Computed from the ideal current on each wire, in free space: no ground, mast, feed line or losses. Real antennas differ by a few dB; for exact figures model yours in NEC (e.g. 4nec2).');
    var caps = patBox.querySelectorAll('figcaption');
    caps[0].textContent = T('pat_sky', 'The whole sky as a map from above: zenith in the middle, the horizon at the edge');
  }
  function patForm() {
    if (!patBox) return;
    var c = patBox.querySelector('.pat-ctl'); c.innerHTML = '';
    var show = sel('pat-show', [['rh', T('pat_rhcp', 'RHCP gain (dBic)')], ['tot', T('pat_total', 'Total gain (dBi)')]], st.pat.show);
    var cut = sel('pat-cut', [[0, T('pat_cut_ns', 'North–south')], [90, T('pat_cut_ew', 'East–west')]], st.pat.cut);
    var el = num('pat-elv', st.pat.el, 5); el.type = 'range'; el.min = 0; el.max = 85; el.className = 'custom-range';
    c.appendChild(field(T('pat_show', 'Show'), show));
    c.appendChild(field(T('pat_cutsel', 'Side view along'), cut));
    var ef = field(T('pat_elv', 'Top view at elevation') + ' ' + st.pat.el + '°', el);
    c.appendChild(ef);
    if (st.type === 'dipole') c.appendChild(field(T('pat_orient', 'Dipole mounted'), sel('pat-orient', [['h', T('pat_h', 'Horizontal, north–south')], ['v', T('pat_v', 'Vertical')]], st.pat.orient)));
    c.querySelector('#pat-show').addEventListener('change', function (e) { st.pat.show = e.target.value; patDraw(); save(); });
    c.querySelector('#pat-cut').addEventListener('change', function (e) { st.pat.cut = +e.target.value; patDraw(); save(); });
    el.addEventListener('input', function () { st.pat.el = +el.value; ef.firstChild.textContent = T('pat_elv', 'Top view at elevation') + ' ' + st.pat.el + '°'; patDraw(); save(); });
    var o = c.querySelector('#pat-orient');
    if (o) o.addEventListener('change', function () { st.pat.orient = o.value; patUpdate(); save(); });
  }
  function patUpdate() {
    if (!patBox || !last) return;
    clearTimeout(patTimer);
    patTimer = setTimeout(function () {
      var key = patKey(last.r, last.p);
      if (key !== patCache.key) {
        patCache.key = key;
        patCache.P = pattern(antennaWires(st.type, last.r, last.p, { orient: st.pat.orient }), last.r.lam);
      }
      patDraw();
      fire3d();
    }, 40);
  }
  // colours for the sky map: dark blue (weak) → teal → yellow → red (strong)
  var RAMP = [[11, 18, 32], [32, 64, 128], [34, 169, 156], [242, 179, 61], [229, 72, 77]];
  function ramp(t) {
    t = Math.max(0, Math.min(1, t)) * (RAMP.length - 1);
    var i = Math.min(RAMP.length - 2, Math.floor(t)), f = t - i, a = RAMP[i], b = RAMP[i + 1];
    return [a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f];
  }
  function patStats(P) {
    var arr = patShown(P), best = -1, bi = 0;
    for (var i = arr.length - 1; i >= 0; i--) if (arr[i] > best + 1e-12) { best = arr[i]; bi = i; }
    var avg = function (el) { var s = 0; for (var a = 0; a < 360; a += PAT_AZ) s += patAt(arr, P, el, a); return s / (360 / PAT_AZ); };
    return { peak: dBi(best), pel: -90 + Math.floor(bi / P.nAz) * PAT_EL, paz: (bi % P.nAz) * PAT_AZ,
             zen: dBi(patAt(arr, P, 90, 0)), e30: dBi(avg(30)), e10: dBi(avg(10)) };
  }
  // compass points in the page's language (compass_letters: N, E, S, W as four characters)
  function compassL() { var L = window.tr ? tr('compass_letters', 'NESW') : 'NESW'; return L.length === 4 ? L : 'NESW'; }
  function compass(az) {
    var L = compassL(), n = [L[0], L[0] + L[1], L[1], L[2] + L[1], L[2], L[2] + L[3], L[3], L[0] + L[3]];
    return n[Math.round(((az % 360) + 360) % 360 / 45) % 8];
  }
  function drawSky(canvas, P, top, rng) {
    var ctx = canvas.getContext('2d'), W = canvas.width, c = W / 2, R = c - 26, arr = patShown(P);
    ctx.clearRect(0, 0, W, W);
    var img = ctx.createImageData(W, W), d = img.data;
    for (var y = 0; y < W; y++) for (var x = 0; x < W; x++) {
      var dx = x - c, dy = y - c, rr = Math.sqrt(dx * dx + dy * dy);
      if (rr > R) continue;
      // azimuthal equidistant: centre = zenith, edge = horizon; north up, east right
      var el = 90 - 90 * rr / R, az = Math.atan2(dx, -dy) * 180 / Math.PI;
      var v = dBi(patAt(arr, P, el, az)), col = ramp((v - (top - rng)) / rng), o = (y * W + x) * 4;
      d[o] = col[0]; d[o + 1] = col[1]; d[o + 2] = col[2]; d[o + 3] = 255;
    }
    ctx.putImageData(img, 0, 0);
    var css = getComputedStyle(patBox);
    ctx.strokeStyle = 'rgba(255,255,255,.35)'; ctx.lineWidth = 1;
    [30, 60].forEach(function (e) { ctx.beginPath(); ctx.arc(c, c, R * (90 - e) / 90, 0, 2 * Math.PI); ctx.stroke(); });
    ctx.beginPath(); ctx.moveTo(c - R, c); ctx.lineTo(c + R, c); ctx.moveTo(c, c - R); ctx.lineTo(c, c + R); ctx.stroke();
    ctx.strokeStyle = css.getPropertyValue('--pl-dim') || '#888'; ctx.beginPath(); ctx.arc(c, c, R, 0, 2 * Math.PI); ctx.stroke();
    ctx.fillStyle = getComputedStyle(document.body).color; ctx.font = '600 14px system-ui, sans-serif'; ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    var L = (window.tr ? tr('compass_letters', 'NESW') : 'NESW');
    ctx.fillText(L[0], c, 12); ctx.fillText(L[2], c, W - 12); ctx.fillText(L[1], W - 12, c); ctx.fillText(L[3], 12, c);
    ctx.fillStyle = 'rgba(255,255,255,.8)'; ctx.font = '11px system-ui, sans-serif';
    ctx.fillText('60°', c + 6, c - R * 30 / 90 + 9); ctx.fillText('30°', c + 6, c - R * 60 / 90 + 9);
  }
  function scaleBar(box, top, rng) {
    var stops = [];
    for (var i = 0; i <= 10; i++) { var c = ramp(i / 10); stops.push('rgb(' + c.map(Math.round).join(',') + ') ' + (i * 10) + '%'); }
    box.innerHTML = '<div class="pat-bar"></div><div class="pat-ticks"><span></span><span></span><span></span></div>';
    box.firstChild.style.background = 'linear-gradient(90deg,' + stops.join(',') + ')';
    var t = box.querySelectorAll('.pat-ticks span');
    t[0].textContent = Math.round(top - rng) + ' dB'; t[1].textContent = Math.round(top - rng / 2); t[2].textContent = Math.round(top) + ' ' + (st.pat.show === 'rh' ? 'dBic' : 'dBi');
  }
  // polar cut: pts(angle°) → value; angles drawn clockwise from the top (sky view) or from north
  function polar(P, kind, top, rng) {
    var W = 360, c = W / 2, R = 140, s = newSvg(W, W), g = el('g', {}, s);
    s.setAttribute('class', 'ant-draw pat-polar');
    for (var k = 0; k <= 3; k++) {
      var rr = R * (1 - k * 10 / rng); if (rr <= 0) break;
      el('circle', { cx: c, cy: c, r: rr, 'class': 'pat-ring' }, g);
      text(g, c + 4, c - rr + 8, Math.round(top - k * 10) + '', 'pat-tick', 'start');
    }
    for (var a = 0; a < 360; a += 30) { var ra = a * Math.PI / 180; el('line', { x1: c, y1: c, x2: c + R * Math.sin(ra), y2: c - R * Math.cos(ra), 'class': 'pat-spoke' }, g); }
    var series = st.pat.show === 'rh' ? [[P.tot, 'pat-tot'], [P.rh, 'pat-rh']] : [[P.tot, 'pat-tot']];
    series.forEach(function (sr) {
      var d = '';
      for (var a2 = 0; a2 <= 360; a2 += 2) {
        var v;
        if (kind === 'el') {
          // a2: 0 = zenith, 90 = horizon toward cut az, 180 = nadir, 270 = horizon opposite
          var elv = 90 - (a2 <= 180 ? a2 : 360 - a2), azv = a2 <= 180 ? st.pat.cut : st.pat.cut + 180;
          v = patAt(sr[0], P, elv, azv);
        } else v = patAt(sr[0], P, st.pat.el, a2);
        var rr2 = Math.max(0, R * (1 - (top - dBi(v)) / rng)), ra2 = a2 * Math.PI / 180;
        d += (d ? 'L' : 'M') + (c + rr2 * Math.sin(ra2)).toFixed(1) + ',' + (c - rr2 * Math.cos(ra2)).toFixed(1);
      }
      el('path', { d: d + 'Z', 'class': sr[1] }, g);
    });
    var lbl = kind === 'el'
      ? [T('pat_zenith', 'Zenith'), compass(st.pat.cut), T('pat_down', 'Down'), compass(st.pat.cut + 180)]
      : compassL().split('');
    text(g, c, 12, lbl[0], 'ad-cap'); text(g, W - 10, c, lbl[1], 'ad-cap', 'end'); text(g, c, W - 10, lbl[2], 'ad-cap'); text(g, 10, c, lbl[3], 'ad-cap', 'start');
    if (kind === 'el') el('line', { x1: c - R, y1: c, x2: c + R, y2: c, 'class': 'pat-ground' }, g);
    return s;
  }
  function patDraw() {
    if (!patBox || !patCache.P) return;
    var P = patCache.P, S = patStats(P), top = Math.ceil(Math.max(S.peak, dBi(Math.max.apply(null, Array.prototype.slice.call(P.tot)))) / 5) * 5, rng = 30;
    drawSky(patBox.querySelector('canvas'), P, top, rng);
    scaleBar(patBox.querySelector('.pat-scale'), top, rng);
    var caps = patBox.querySelectorAll('figcaption');
    caps[1].textContent = T('pat_elcut', 'Side view, along') + ' ' + compass(st.pat.cut) + '–' + compass(st.pat.cut + 180) + ' (dB)';
    caps[2].textContent = T('pat_azcut', 'Top view at') + ' ' + st.pat.el + '° ' + T('pat_elev_word', 'elevation') + ' (dB)';
    var e1 = patBox.querySelector('.pat-el'), a1 = patBox.querySelector('.pat-az');
    e1.innerHTML = ''; e1.appendChild(polar(P, 'el', top, rng));
    a1.innerHTML = ''; a1.appendChild(polar(P, 'az', top, rng));
    var leg = st.pat.show === 'rh' ? '<span class="pat-key pat-key-rh"></span> ' + T('pat_key_rh', 'RHCP') + ' &nbsp; <span class="pat-key pat-key-tot"></span> ' + T('pat_key_tot', 'total') : '';
    [e1, a1].forEach(function (b) { var l = document.createElement('div'); l.className = 'pat-legend'; l.innerHTML = leg; b.appendChild(l); });
    var unit = st.pat.show === 'rh' ? ' dBic' : ' dBi', f1 = function (x) { return (x < -60 ? '< −60' : (Math.round(x * 10) / 10).toFixed(1)) + unit; };
    var where = S.pel >= 89 ? T('pat_overhead', 'overhead') : (S.pel <= -89 ? T('pat_below', 'straight down') : S.pel + '° ' + T('pat_elev_word', 'elevation') + ', ' + compass(S.paz));
    var items = [[T('pat_k_peak', 'Strongest'), f1(S.peak), where],
                 [T('pat_k_zen', 'Overhead'), f1(S.zen), T('pat_k_zen_sub', 'a pass straight above')],
                 [T('pat_k_30', 'At 30°'), f1(S.e30), T('pat_k_avg', 'average all round')],
                 [T('pat_k_10', 'At 10°'), f1(S.e10), T('pat_k_avg', 'average all round')]];
    patCache.items = items;
    var kp = patBox.querySelector('.pat-kpis'); kp.innerHTML = '';
    items.forEach(function (it) {
      var d = document.createElement('div'); d.className = 'kpi fe-kpi';
      d.innerHTML = '<span class="kpi-l"></span><b class="kpi-v"></b><small></small>';
      d.children[0].textContent = it[0]; d.children[1].textContent = it[1]; d.children[2].textContent = it[2];
      kp.appendChild(d);
    });
    var hint = patBox.querySelector('.pat-hint');
    if (!hint) { hint = document.createElement('p'); hint.className = 'pat-hint'; patBox.insertBefore(hint, patBox.querySelector('.pat-grid')); }
    var HINTS = {
      vdipole: ['pat_hint_vdipole', 'Strongest overhead and across the V (east–west here); weakest low down off the legs\' ends. Linear polarisation: about 3 dB below the total for a circular signal.'],
      dipole: ['pat_hint_dipole', 'A figure of eight: nothing off the ends of the wire. Mounted horizontally it hears overhead passes; vertically it hears the horizon all round.'],
      gp: ['pat_hint_gp', 'Low-angle and all round, with a hole straight up: good for terrestrial signals and low passes, poor overhead.'],
      jpole: ['pat_hint_jpole', 'Like a vertical half-wave dipole: strongest at the horizon, a hole overhead.'],
      qfh: ['pat_hint_qfh', 'A wide dome of right-hand circular gain: strongest overhead and still useful down to about 10°. This is why a QFH suits polar-orbiting satellites.'],
      turnstile: ['pat_hint_turnstile', 'Right-hand circular overhead, turning linear (horizontal) towards the horizon. The reflector (modelled as a ground screen) removes the downward lobe; droop and its distance trade overhead against low passes.'],
      eggbeater: ['pat_hint_egg', 'Circular overhead, horizontal polarisation and most gain low down: it favours the long, low parts of a pass. A reflector (modelled as a ground screen) fills in the sky above.'],
      lindenblad: ['pat_hint_linden', 'Circular at every azimuth with its gain near the horizon, little straight up. Modelled as the classic four-dipole Lindenblad, which the parasitic version imitates.'],
      yagi: ['pat_hint_yagi', 'One narrow beam where you point it, with the most gain of these antennas. Linear polarisation, so about 3 dB below the total for a circular signal; turn it about the boom if the signal fades.'],
      crossv: ['pat_hint_crossv', 'Experimental: compare it with the turnstile and the QFH at the same frequency. The screen (modelled as perfect and infinite) removes the downward half.']
    };
    hint.textContent = HINTS[st.type] ? T(HINTS[st.type][0], HINTS[st.type][1]) : '';
    hint.hidden = !hint.textContent;
  }
  // the pattern on the print sheet: the sky map as a picture and the two cuts
  function patSheet(sheetEl) {
    if (!patBox || !patCache.P) return;
    var box = document.createElement('div'); box.className = 'ap-pat';
    var h = document.createElement('h2'); h.textContent = T('pat_title', 'Gain and direction') + ' · ' + patLabel(); box.appendChild(h);
    var row = document.createElement('div'); row.className = 'ap-pat-row';
    var img = document.createElement('img'); img.src = patBox.querySelector('canvas').toDataURL('image/png'); img.className = 'ap-sky';
    row.appendChild(img);
    var P = patCache.P, S = patStats(P), top = Math.ceil(dBi(Math.max.apply(null, Array.prototype.slice.call(P.tot))) / 5) * 5;
    row.appendChild(polar(P, 'el', top, 30)); row.appendChild(polar(P, 'az', top, 30));
    box.appendChild(row);
    var p = document.createElement('p'); p.className = 'ap-note';
    p.textContent = (patCache.items || []).map(function (it) { return it[0] + ': ' + it[1] + ' (' + it[2] + ')'; }).join(' · ') + '. ' +
      T('pat_note', 'Computed from the ideal current on each wire, in free space: no ground, mast, feed line or losses. Real antennas differ by a few dB; for exact figures model yours in NEC (e.g. 4nec2).');
    box.appendChild(p);
    sheetEl.appendChild(box);
  }

  // ---------- connecting the coax (#ant-coax) ----------
  // How the feed line meets each antenna: a close-up drawing of the feed point (centre conductor
  // copper, braid grey), numbered steps with this antenna's numbers, the feed impedance, whether
  // it needs a choke, and the multimeter check between centre and braid. A DC-shorted antenna
  // (J-pole, QFH) with the front end's bias tee on and no LNA gets a red warning.
  // Sources: jcoppens.com/ant/qfh/adapt (loops in parallel, "nearly 50 Ohm, resistive", infinite
  // balun or a choke near the top), g4ilo.com/qfh (the feeder as half the large loop, DC short).
  var coaxBox = document.getElementById('ant-coax');
  function coaxInfo(type, r, p) {
    var lam = r.lam, sleeve = lam / 4 * 0.95, pig = Math.max(3, lam * 0.01);
    var I = { sleeve: sleeve, pig: pig };
    if (type === 'vdipole' || type === 'dipole') {
      I.imp = type === 'vdipole' ? '≈ 50 Ω' : '≈ 70 Ω';
      I.dc = 'open'; I.balanced = true;
      I.steps = [
        [T('cx_s_strip', 'Strip the coax end: jacket back about {a}, comb the braid out and twist it into one lead; strip the inner insulation back about {b}.'), { a: fmt(Math.max(15, pig * 2)), b: fmt(Math.max(6, pig)) }],
        [T('cx_s_dip_centre', 'Centre conductor to one leg, braid to the other. Keep both leads under {p} long: longer leads add to the legs and pull the tuning down.'), { p: fmt(pig) }],
        [T('cx_s_dip_gap', 'Mount the legs on an insulating block, gap {g}, and solder or clamp the leads; a screw terminal block is fine indoors.'), { g: fmt(type === 'dipole' ? (p.gap || 10) : 10) }],
        [T('cx_s_choke', 'Stop current on the outside of the braid: clip 3–5 ferrite beads on the coax right at the feed (mix 43 up to about 300 MHz, mix 61 above), or wind a few turns of the coax as small as it allows.'), {}],
        [T('cx_s_dip_route', 'Lead the coax away at right angles to the legs for at least {q} before it turns.'), { q: fmt(lam / 4) }],
        [T('cx_s_seal', 'Seal the feed point against water (self-amalgamating tape or a sealed box) and fit the connector at the other end of the coax.'), {}]
      ];
    } else if (type === 'gp') {
      I.imp = p.droop >= 30 ? '≈ 50 Ω' : '≈ 36 Ω';
      I.dc = 'open'; I.balanced = false;
      I.steps = [
        [T('cx_s_gp_socket', 'Use a chassis socket (N or SO-239) on a small plate: the plate and the socket body are the ground.'), {}],
        [T('cx_s_gp_radiator', 'Solder the radiator into the socket\'s centre pin (or a short brass tube over it). Keep it insulated from the plate.'), {}],
        [T('cx_s_gp_radials', 'Bolt the four radials to the plate\'s corners, sloping down at {d}°: they connect to the braid through the socket body.'), { d: p.droop }],
        [T('cx_s_gp_coax', 'Plug the coax in from below and run it down the mast; the radials keep most current off the braid, so no choke is needed.'), {}],
        [T('cx_s_seal', 'Seal the feed point against water (self-amalgamating tape or a sealed box) and fit the connector at the other end of the coax.'), {}]
      ];
    } else if (type === 'jpole') {
      I.imp = '≈ 50 Ω ' + T('cx_at_tap', 'at the tap');
      I.dc = 'short'; I.balanced = true;
      I.steps = [
        [T('cx_s_j_tap', 'Mark the feed point {t} above the bottom bar on both elements.'), { t: fmt(r.parts[3].mm) }],
        [T('cx_s_j_conn', 'Centre conductor to the long element, braid to the short element (the stub), with clamps or solder at the marks; leads under {p}.'), { p: fmt(pig) }],
        [T('cx_s_j_swr', 'With an SWR meter or analyser, slide both clamps up or down together for the lowest SWR, then solder.'), {}],
        [T('cx_s_j_choke', 'The J-pole is fed off-centre, so it needs a choke: 3–5 turns of the coax just below the feed, or ferrite beads there.'), {}],
        [T('cx_s_seal', 'Seal the feed point against water (self-amalgamating tape or a sealed box) and fit the connector at the other end of the coax.'), {}]
      ];
    } else if (type === 'turnstile' || type === 'crossv' || type === 'eggbeater') {
      var egg = type === 'eggbeater', ph = r.parts.filter(function (x) { return /^ant_phasing/.test(x.k || ''); })[0];
      I.imp = egg ? '≈ 50 Ω' : '≈ 35–50 Ω';
      I.dc = egg ? 'short' : 'open'; I.balanced = true; I.phased = true;
      I.steps = [
        [egg ? T('cx_s_egg_ends', 'Each loop\'s two ends meet at the feed point at the bottom, one on each side of a small insulating block.') : T('cx_s_ts_hub', 'Mount the four legs on an insulating hub: element A\'s two legs on one line, element B\'s a quarter turn round.'), {}],
        [T('cx_s_ts_main', 'Main coax: centre conductor to one end of A, braid to the other end of A, leads under {p}.'), { p: fmt(pig) }],
        [T('cx_s_ts_phase', 'Phasing line ({l} of {c} coax, measured from braid end to braid end): at A, its centre to A\'s centre-conductor end and its braid to A\'s braid end; at B, its centre to one end of B and its braid to the other.'), { l: fmt(ph.mm), c: egg ? '93 Ω (RG-62)' : '75 Ω (RG-59 / RG-6)' }],
        [T('cx_s_ts_hand', 'For right-hand circular (Meteor, most satellites): seen from above, B\'s end on the phasing line\'s centre must be a quarter turn anticlockwise from A\'s end on the main coax\'s centre. If passes are weak overhead and better off to the side, swap the phasing line\'s two leads at B.'), {}],
        [T('cx_s_choke', 'Stop current on the outside of the braid: clip 3–5 ferrite beads on the coax right at the feed (mix 43 up to about 300 MHz, mix 61 above), or wind a few turns of the coax as small as it allows.'), {}],
        [T('cx_s_seal', 'Seal the feed point against water (self-amalgamating tape or a sealed box) and fit the connector at the other end of the coax.'), {}]
      ];
      if (egg) I.steps.splice(3, 0, [T('cx_s_egg_vf', 'Check your RG-62\'s velocity factor on its data sheet (0.84 for foam types, about 0.66 for solid): the phasing length depends on it.'), {}]);
    } else if (type === 'lindenblad' || type === 'yagi') {
      I.imp = type === 'yagi' ? '≈ 25 Ω' : '≈ 50 Ω';
      I.dc = 'open'; I.balanced = true;
      I.steps = [
        [T('cx_s_strip', 'Strip the coax end: jacket back about {a}, comb the braid out and twist it into one lead; strip the inner insulation back about {b}.'), { a: fmt(Math.max(15, pig * 2)), b: fmt(Math.max(6, pig)) }],
        [T(type === 'yagi' ? 'cx_s_yagi_de' : 'cx_s_lin_de', type === 'yagi' ? 'Only the driven element connects: centre conductor to one half, braid to the other, leads under {p}. Reflector and directors connect to nothing (a metal boom may touch their middles).' : 'Only the middle dipole connects: centre conductor to the upper half, braid to the lower half, leads under {p}. The four tilted wires connect to nothing.'), { p: fmt(pig) }],
        [T('cx_s_choke', 'Stop current on the outside of the braid: clip 3–5 ferrite beads on the coax right at the feed (mix 43 up to about 300 MHz, mix 61 above), or wind a few turns of the coax as small as it allows.'), {}],
        type === 'yagi' ? [T('cx_s_yagi_match', 'A short Yagi\'s driven element is near 25 Ω. For receiving, feed it directly: the mismatch costs about half a dB. To transmit through it, add a hairpin or gamma match.'), {}]
          : [T('cx_s_lin_route', 'Run the coax down along the axis, away from the tilted wires, before it leaves the antenna.'), {}],
        [T('cx_s_seal', 'Seal the feed point against water (self-amalgamating tape or a sealed box) and fit the connector at the other end of the coax.'), {}]
      ];
    } else {
      I.imp = '≈ 50 Ω';
      I.dc = 'short'; I.balanced = true;
      var halfL = r.L.tot / 2;
      I.steps = [
        [T('cx_s_q_parallel', 'Both loops connect in parallel at the feed point in the middle of the top: each loop has one end on the centre conductor and one end on the braid.'), {}],
        [T('cx_s_q_large', 'Large loop: one half ({h}) is the feeder coax itself, its braid acting as the conductor. Open a short window in the feeder\'s jacket {h} from its top end; at the bottom of the loop, solder the lower end of the other half there. Below that point the feeder carries on down the mast.'), { h: fmt(halfL) }],
        [T('cx_s_q_top', 'At the top: the other half of the large loop to the feeder\'s centre conductor; the small loop, one end to the centre conductor and the other to the braid.'), {}],
        [T('cx_s_q_balun', 'Running the feeder inside one half of the large loop makes an "infinite balun", so no extra balun is needed. Without it, wind a few turns of coax as small as practical just below the top.'), {}],
        [T('cx_s_q_hand', 'Wind both loops the same way. The twist decides right- or left-hand polarisation: Meteor is right-hand. Follow your construction guide; a wrong-hand QFH loses a lot of signal overhead.'), {}],
        [T('cx_s_q_route', 'Take the feeder down inside the mast to a connector at the bottom (N is best outdoors).'), {}]
      ];
    }
    return I;
  }

  // the feed point drawn up close
  function coaxDraw(type, r, p) {
    var W = 640, H = 300, s = newSvg(W, H), g = el('g', {}, s);
    // a coax end entering from below at x, ending at y: jacket, braid, dielectric, centre pin
    function cable(x, y, len) {
      el('rect', { x: x - 11, y: y + 34, width: 22, height: len, rx: 4, 'class': 'cx-jacket' }, g);
      el('rect', { x: x - 10, y: y + 18, width: 20, height: 18, 'class': 'cx-braid' }, g);
      el('rect', { x: x - 5, y: y + 6, width: 10, height: 14, 'class': 'cx-diel' }, g);
      el('line', { x1: x, y1: y + 8, x2: x, y2: y - 4, 'class': 'cx-centre' }, g);
      text(g, x + 18, y + len + 20, T('cx_coax', 'coax'), 'ad-cap', 'start');
    }
    function wireTo(x1, y1, x2, y2, kind) { el('path', { d: 'M' + x1 + ',' + y1 + ' C' + x1 + ',' + (y1 + y2) / 2 + ' ' + x2 + ',' + (y1 + y2) / 2 + ' ' + x2 + ',' + y2, 'class': kind === 'c' ? 'cx-lead-c' : 'cx-lead-b' }, g); }
    function tag(x, y, kind, anchor) { text(g, x, y, kind === 'c' ? T('cx_centre', 'centre conductor') : T('cx_braid', 'braid (shield)'), kind === 'c' ? 'cx-tag-c' : 'cx-tag-b', anchor || 'middle'); }
    var cx = W / 2;
    if (type === 'turnstile' || type === 'crossv' || type === 'eggbeater') {
      // from above: A left–right on the main coax, B up–down on the phasing line; B's centre end
      // a quarter turn anticlockwise from A's (A's centre on the left, B's at the bottom)
      var py = 165, RA = 210;
      s.setAttribute('viewBox', '0 0 ' + W + ' 340');
      el('line', { x1: cx - RA, y1: py, x2: cx - 30, y2: py, 'class': 'cx-arm-c' }, g);
      el('line', { x1: cx + 30, y1: py, x2: cx + RA, y2: py, 'class': 'cx-arm-b' }, g);
      el('line', { x1: cx, y1: py + 30, x2: cx, y2: py + 140, 'class': 'cx-arm-c cx-small' }, g);
      el('line', { x1: cx, y1: py - 140, x2: cx, y2: py - 30, 'class': 'cx-arm-b cx-small' }, g);
      el('rect', { x: cx - 30, y: py - 30, width: 60, height: 60, rx: 8, 'class': 'cx-block' }, g);
      // the phasing line: from A's terminals round to B's
      el('path', { d: 'M' + (cx + 26) + ',' + (py + 6) + ' C' + (cx + 130) + ',' + (py + 70) + ' ' + (cx + 70) + ',' + (py + 120) + ' ' + (cx + 4) + ',' + (py + 28), 'class': 'cx-phase' }, g);
      text(g, cx + 84, py + 112, T('cx_phasing', 'phasing line') + ' (λ/4)', 'ad-cap', 'start');
      text(g, cx - RA, py - 22, 'A · ' + T('cx_centre', 'centre conductor'), 'cx-tag-c', 'start');
      text(g, cx + RA, py - 22, 'A · ' + T('cx_braid', 'braid (shield)'), 'cx-tag-b', 'end');
      text(g, cx + 14, py + 134, 'B · ' + T('cx_ph_centre', 'phasing line centre'), 'cx-tag-c', 'start');
      text(g, cx + 14, py - 130, 'B · ' + T('cx_ph_braid', 'phasing line braid'), 'cx-tag-b', 'start');
      // a quarter turn anticlockwise from A's centre end to B's
      el('path', { d: 'M' + (cx - 90) + ',' + py + ' A90,90 0 0 0 ' + cx + ',' + (py + 90), 'class': 'ad-arc', 'marker-end': 'url(#' + arr + ')' }, g);
      text(g, cx - 92, py + 82, '¼ ↺', 'ad-lbl');
      text(g, 8, 14, T('cx_ph_top', 'Seen from above at the feed point'), 'ad-cap', 'start');
    } else if (type === 'vdipole' || type === 'dipole' || type === 'lindenblad' || type === 'yagi') {
      var y = 90;
      el('rect', { x: cx - 40, y: y - 14, width: 80, height: 28, rx: 5, 'class': 'cx-block' }, g);
      if (type === 'vdipole') {
        el('line', { x1: cx - 26, y1: y, x2: cx - 250, y2: y - 70, 'class': 'ad-wire' }, g);
        el('line', { x1: cx + 26, y1: y, x2: cx + 250, y2: y - 70, 'class': 'ad-wire' }, g);
      } else {
        el('line', { x1: cx - 26, y1: y, x2: cx - 300, y2: y, 'class': 'ad-wire' }, g);
        el('line', { x1: cx + 26, y1: y, x2: cx + 300, y2: y, 'class': 'ad-wire' }, g);
      }
      cable(cx, y + 50, 90);
      wireTo(cx, y + 46, cx + 24, y + 2, 'c'); wireTo(cx - 9, y + 60, cx - 24, y + 2, 'b');
      tag(cx + 130, y + 40, 'c'); tag(cx - 130, y + 40, 'b');
      [0, 1, 2].forEach(function (i) { el('rect', { x: cx - 16, y: y + 100 + i * 22, width: 32, height: 16, rx: 4, 'class': 'cx-ferrite' }, g); });
      text(g, cx + 26, y + 122, T('cx_ferrites', 'ferrite beads (choke)'), 'ad-cap', 'start');
    } else if (type === 'gp') {
      var yp = 150;
      el('line', { x1: cx, y1: yp - 8, x2: cx, y2: 20, 'class': 'ad-wire' }, g);
      el('rect', { x: cx - 70, y: yp - 6, width: 140, height: 12, rx: 3, 'class': 'cx-plate' }, g);
      [-1, 1].forEach(function (sx) { el('line', { x1: cx + sx * 66, y1: yp, x2: cx + sx * 250, y2: yp + 90, 'class': 'ad-wire' }, g); });
      el('rect', { x: cx - 14, y: yp + 6, width: 28, height: 24, rx: 3, 'class': 'cx-socket' }, g);
      cable(cx, yp + 44, 70);
      tag(cx + 70, 60, 'c', 'start'); text(g, cx + 70, 78, T('cx_to_radiator', '→ radiator (socket pin)'), 'ad-cap', 'start');
      tag(cx - 130, yp - 30, 'b'); text(g, cx - 130, yp - 14, T('cx_to_radials', '→ plate and radials'), 'ad-cap');
      text(g, cx - 22, yp + 22, T('cx_socket', 'N / SO-239 socket'), 'ad-cap', 'end');
    } else if (type === 'jpole') {
      var x1 = cx - 60, x2 = cx + 60, bot = 250;
      s.setAttribute('viewBox', '0 0 ' + W + ' 350');
      el('line', { x1: x1, y1: bot, x2: x1, y2: 20, 'class': 'ad-wire' }, g);
      el('line', { x1: x2, y1: bot, x2: x2, y2: 110, 'class': 'ad-wire' }, g);
      el('line', { x1: x1, y1: bot, x2: x2, y2: bot, 'class': 'ad-wire' }, g);
      var ty = 190;
      el('line', { x1: x1, y1: ty, x2: x2, y2: ty, 'class': 'ad-ext' }, g);
      cable(cx, ty + 14, 80);
      wireTo(cx, ty + 10, x1 + 4, ty, 'c'); wireTo(cx - 9, ty + 24, x2 - 4, ty, 'b');
      tag(x1 - 14, ty - 20, 'c', 'end'); text(g, x1 - 14, ty - 4, T('cx_to_long', '→ long element'), 'ad-cap', 'end');
      tag(x2 + 14, ty - 20, 'b', 'start'); text(g, x2 + 14, ty - 4, T('cx_to_stub', '→ stub'), 'ad-cap', 'start');
      dim(g, x2 + 4, bot, x2 + 4, ty, fmt(r.parts[3].mm), -60);
    } else {
      // QFH from above: the large loop's top bar north–south, the small loop's east–west; each
      // arm drawn in the colour of what it connects to at the feed
      var qy = 185, RL = 120, RS = 190, pc = [cx - 16, qy], pb = [cx + 16, qy];
      s.setAttribute('viewBox', '0 0 ' + W + ' 370');
      el('line', { x1: cx, y1: qy - RL, x2: cx, y2: qy - 22, 'class': 'cx-arm-c' }, g);
      el('line', { x1: cx, y1: qy + 22, x2: cx, y2: qy + RL, 'class': 'cx-arm-b' }, g);
      el('line', { x1: cx - RS, y1: qy, x2: cx - 34, y2: qy, 'class': 'cx-arm-c cx-small' }, g);
      el('line', { x1: cx + 34, y1: qy, x2: cx + RS, y2: qy, 'class': 'cx-arm-b cx-small' }, g);
      el('rect', { x: cx - 34, y: qy - 22, width: 68, height: 44, rx: 8, 'class': 'cx-block' }, g);
      el('circle', { cx: pc[0], cy: pc[1], r: 8, 'class': 'cx-pad-c' }, g);
      el('circle', { cx: pb[0], cy: pb[1], r: 8, 'class': 'cx-pad-b' }, g);
      wireTo(cx, qy - 22, pc[0], pc[1] - 8, 'c'); wireTo(cx - 34, qy, pc[0] - 8, pc[1], 'c');
      wireTo(cx, qy + 22, pb[0], pb[1] + 8, 'b'); wireTo(cx + 34, qy, pb[0] + 8, pb[1], 'b');
      function two(x, y, a, b, kind, anchor) { text(g, x, y, a, kind === 'c' ? 'cx-tag-c' : 'cx-tag-b', anchor); text(g, x, y + 17, '→ ' + b, 'ad-cap', anchor); }
      var C = T('cx_centre', 'centre conductor'), B = T('cx_braid', 'braid (shield)');
      two(cx, qy - RL - 40, T('cx_q_large_el', 'large loop, element'), C, 'c');
      two(cx, qy + RL + 20, T('cx_q_large_feed', 'large loop, the feeder itself (braid)'), B, 'b');
      two(cx - RS, qy - 40, T('cx_q_small', 'small loop'), C, 'c', 'start');
      two(cx + RS, qy + 24, T('cx_q_small', 'small loop'), B, 'b', 'end');
      text(g, 8, 14, T('cx_q_top', 'Seen from above at the top of the mast'), 'ad-cap', 'start');
    }
    return s;
  }
  function coaxUpdate() {
    if (!coaxBox || !last) return;
    var I = coaxInfo(st.type, last.r, last.p);
    coaxBox.querySelector('.cx-fig').innerHTML = '';
    coaxBox.querySelector('.cx-fig').appendChild(coaxDraw(st.type, last.r, last.p));
    var items = [[T('cx_k_imp', 'Feed impedance'), I.imp, I.balanced ? T('cx_k_bal', 'balanced: needs a choke or balun') : T('cx_k_unbal', 'unbalanced: coax fits directly')],
                 [T('cx_k_dc', 'Meter, centre to braid'), I.dc === 'short' ? T('cx_k_short', 'short (0 Ω)') : T('cx_k_open', 'open'), I.dc === 'short' ? T('cx_k_short_sub', 'normal for this antenna') : T('cx_k_open_sub', 'a short means a fault')],
                 [T('cx_k_sleeve', 'λ/4 sleeve choke'), fmt(I.sleeve), T('cx_k_sleeve_sub', 'tube over the coax, shorted to the braid at its far end')],
                 [T('cx_k_pig', 'Longest bare lead'), fmt(I.pig), T('cx_k_pig_sub', 'about 1 % of a wavelength')]];
    var kp = coaxBox.querySelector('.cx-kpis'); kp.innerHTML = '';
    items.forEach(function (it) {
      var d = document.createElement('div'); d.className = 'kpi fe-kpi';
      d.innerHTML = '<span class="kpi-l"></span><b class="kpi-v"></b><small></small>';
      d.children[0].textContent = it[0]; d.children[1].textContent = it[1]; d.children[2].textContent = it[2];
      kp.appendChild(d);
    });
    var ol = coaxBox.querySelector('.cx-steps'); ol.innerHTML = '';
    I.steps.forEach(function (sx) {
      var t = sx[0]; for (var k in sx[1]) t = t.split('{' + k + '}').join(sx[1][k]);
      var li = document.createElement('li'); li.textContent = t; ol.appendChild(li);
    });
    var w = coaxBox.querySelector('.cx-warn');
    var bt = I.dc === 'short' && st.fe && st.fe.power === 'bt' && st.fe.lna === 'none';
    w.hidden = !(I.dc === 'short');
    w.className = 'cx-warn' + (bt ? ' is-bad' : '');
    w.textContent = (bt ? '⚠ ' : '') + T('cx_w_dc', 'This antenna is a DC short between centre and braid. Never turn on the SDR\'s bias tee unless an LNA sits between them: the bias tee would be shorted.') +
      (bt ? ' ' + T('cx_w_dc_now', 'The front end below is set to a bias tee with no LNA: change one of them.') : '');
    I.text = Array.prototype.map.call(ol.children, function (li) { return li.textContent; });
    last.coax = I;
    matchUpdate();
  }

  // ---------- matching to 50 Ω, with the SWR it gives ----------
  // Feed-point resistance (Ω) estimated for an ideal build, by antenna:
  //  dipole 73; ground plane 36 flat rising to about 50 at 45° droop; turnstile and cross-V:
  //  each dipole 73 Ω, falling about 0.5 Ω per degree of droop, the second seen through the
  //  75 Ω λ/4 phasing line (Z0²/Z) in parallel with the first; eggbeater: two ~100 Ω loops the
  //  same way through 93 Ω.
  function feedZ(type, r, p) {
    if (type === 'dipole') return 73;
    if (type === 'gp') return 36 + 14 * Math.min(1, (p.droop || 0) / 45);
    if (type === 'turnstile' || type === 'crossv') {
      var zd = 73 - 0.5 * Math.min(45, p.droop || 0) - (type === 'crossv' ? 0.15 * (180 - (p.angle || 180)) : 0);
      return 1 / (1 / zd + zd / (75 * 75));
    }
    if (type === 'eggbeater') return 1 / (1 / 100 + 100 / (93 * 93));
    return 0;
  }
  var Q_Z0 = [['ideal', 0], ['50', 50], ['75', 75], ['93', 93], ['2x75', 37.5], ['2x93', 46.5]];
  function swrOf(z) { var g = Math.abs(z - 50) / (z + 50); return { g: g, swr: (1 + g) / (1 - g), loss: -10 * Math.log(1 - g * g) / Math.LN10 }; }
  function matchUpdate() {
    var mb = coaxBox && coaxBox.querySelector('.cx-match');
    if (!mb || !last) return;
    var z = feedZ(st.type, last.r, last.p);
    mb.hidden = !z;
    if (!z) return;
    if (!st.match || typeof st.match !== 'object') st.match = { m: 'direct', z0: 'ideal', vf: 0.66 };
    var m = st.match, ideal = Math.sqrt(z * 50);
    mb.innerHTML = '<h4 class="ant-h4"></h4><p class="ant-desc"></p><div class="cxm-grid"><div class="cxm-form"></div><div class="kpis fe-kpis cxm-kpis"></div></div><p class="mi-note"><i class="fas fa-info-circle"></i> <span></span></p>';
    mb.querySelector('h4').textContent = T('mt_title', 'Matching to 50 Ω');
    mb.querySelector('.ant-desc').textContent = T('mt_intro', 'How well the feed point suits 50 Ω coax, straight or through a quarter-wave matching section, and what the mismatch costs.');
    var form = mb.querySelector('.cxm-form');
    var how = sel('mt-how', [['direct', T('mt_direct', 'Straight to 50 Ω coax')], ['q', T('mt_q', 'λ/4 matching section (Q-section)')]], m.m);
    form.appendChild(field(T('mt_how', 'Feed'), how));
    var z0opts = Q_Z0.map(function (o) {
      var v = o[0] === 'ideal' ? ideal : o[1];
      var lab = o[0] === 'ideal' ? T('mt_z_ideal', 'Ideal') + ' ' + v.toFixed(0) + ' Ω' :
        (o[0].indexOf('2x') === 0 ? T('mt_z_two', 'Two {z} Ω cables in parallel').replace('{z}', o[0].slice(2)) + ' = ' + v + ' Ω' : v + ' Ω ' + T('mt_z_coax', 'coax'));
      return [o[0], lab];
    });
    var zs = sel('mt-z0', z0opts, m.z0);
    var vfs = sel('mt-vf', COAX_VF.map(function (c) { return [c[0], T(c[1], c[2]) + ' · ' + c[0].toFixed(2)]; }), m.vf);
    if (m.m === 'q') {
      form.appendChild(field(T('mt_z0', 'Section impedance'), zs, T('mt_z0_hint', 'Ideal: √(feed × 50). 75 Ω TV coax is only right for feed points near 110 Ω.')));
      form.appendChild(field(T('mt_vf', 'Section coax'), vfs));
    }
    how.addEventListener('change', function () { m.m = how.value; matchUpdate(); save(); });
    zs.addEventListener('change', function () { m.z0 = zs.value; matchUpdate(); save(); });
    vfs.addEventListener('change', function () { m.vf = +vfs.value; matchUpdate(); save(); });
    var z0 = m.z0 === 'ideal' ? ideal : (Q_Z0.filter(function (o) { return o[0] === m.z0; })[0] || [0, ideal])[1];
    var zin = m.m === 'q' ? z0 * z0 / z : z, sw = swrOf(zin);
    var tiles = [[T('mt_feed', 'Feed point'), '≈ ' + z.toFixed(0) + ' Ω', T('mt_feed_sub', 'estimated for an ideal build')],
                 [T('mt_seen', 'The coax sees'), '≈ ' + zin.toFixed(0) + ' Ω', m.m === 'q' ? T('mt_seen_q', 'after the section: Z0² / feed') : T('mt_seen_d', 'the feed point itself')],
                 [T('mt_swr', 'SWR'), sw.swr.toFixed(2) + ' : 1', sw.swr < 1.5 ? T('mt_good', 'good') : (sw.swr < 2 ? T('mt_ok', 'fine for receiving') : T('mt_bad', 'worth matching'))],
                 [T('mt_loss', 'Mismatch loss'), sw.loss.toFixed(2) + ' dB', T('mt_loss_sub', 'signal lost to the mismatch')]];
    if (m.m === 'q') tiles.push([T('mt_len', 'Section length'), fmt(last.r.lam / 4 * m.vf), T('mt_len_sub', 'λ/4 × velocity factor, between the feed point and the coax')]);
    var kp = mb.querySelector('.cxm-kpis');
    tiles.forEach(function (it, i) {
      var d = document.createElement('div'); d.className = 'kpi fe-kpi' + (i === 2 ? (sw.swr < 1.5 ? ' is-good' : (sw.swr < 2 ? '' : ' is-warn')) : '');
      d.innerHTML = '<span class="kpi-l"></span><b class="kpi-v"></b><small></small>';
      d.children[0].textContent = it[0]; d.children[1].textContent = it[1]; d.children[2].textContent = it[2];
      kp.appendChild(d);
    });
    mb.querySelector('.mi-note span').textContent = T('mt_note', 'For receiving, an SWR under 2 loses less than half a dB: a straight feed is usually fine for an SDR. The figures are estimates: droop, a reflector and nearby metal move them, so check with an antenna analyser if you have one.');
    last.match = { z: z, zin: zin, sw: sw, m: m.m, z0: z0 };
  }
  function coaxSheet(sheetEl) {
    if (!coaxBox || !last || !last.coax) return;
    var I = last.coax, box = document.createElement('div'); box.className = 'ap-coax';
    var h = document.createElement('h2'); h.textContent = T('cx_title', 'Connecting the coax'); box.appendChild(h);
    var row = document.createElement('div'); row.className = 'ap-coax-row';
    var fig = document.createElement('div'); fig.className = 'ap-fig'; fig.appendChild(coaxDraw(st.type, last.r, last.p)); row.appendChild(fig);
    var ol = document.createElement('ol'); ol.className = 'ap-steps';
    I.text.forEach(function (t) { var li = document.createElement('li'); li.textContent = '☐ ' + t; ol.appendChild(li); });
    row.appendChild(ol); box.appendChild(row);
    var p = document.createElement('p'); p.className = 'ap-note';
    p.textContent = T('cx_k_imp', 'Feed impedance') + ' ' + I.imp + ' · ' + T('cx_k_dc', 'Meter, centre to braid') + ': ' + (I.dc === 'short' ? T('cx_k_short', 'short (0 Ω)') : T('cx_k_open', 'open')) +
      ' · ' + T('cx_k_sleeve', 'λ/4 sleeve choke') + ' ' + fmt(I.sleeve) + (I.dc === 'short' ? ' · ⚠ ' + T('cx_w_dc', 'This antenna is a DC short between centre and braid. Never turn on the SDR\'s bias tee unless an LNA sits between them: the bias tee would be shorted.') : '');
    box.appendChild(p);
    sheetEl.appendChild(box);
  }
  if (coaxBox) {
    coaxBox.innerHTML = '<h3 class="mi-h3"></h3><p class="ant-desc cx-intro"></p><div class="cx-warn" hidden></div>' +
      '<div class="cx-grid"><div class="cx-fig mi-box"></div><div class="cx-side"><div class="cx-kpis kpis"></div><ol class="cx-steps"></ol></div></div>' +
      '<div class="cx-match mi-box" hidden></div>';
    coaxBox.querySelector('h3').textContent = T('cx_title', 'Connecting the coax');
    coaxBox.querySelector('.cx-intro').textContent = T('cx_intro', 'Where the centre conductor and the braid go on this antenna, with the lengths for your frequency.');
  }

  // ---------- hardware: what to buy besides the elements ----------
  // [key, English, quantity, size or note]
  function hardware(type, r, p) {
    var lam = r.lam, L = [], crossed = type === 'turnstile' || type === 'crossv';
    var height = type === 'qfh' ? r.L.H : (type === 'jpole' ? r.parts[0].mm : (type === 'lindenblad' ? r.parts[1].mm : 0));
    var mast = height + lam / 2 + (p.refl > 0 ? lam * p.refl : 0);
    if (type === 'yagi') {
      L.push(['hw_boom', 'Boom: square aluminium tube or dry wood', 1, '≥ ' + fmt(r.parts.filter(function (x) { return x.k === 'ant_boom'; })[0].mm)]);
      L.push(['hw_clips', 'Element clips or insulated mounts', r.els.length, '']);
      L.push(['hw_handle', 'Handle (PVC pipe)', 1, '≈ 300 mm']);
    } else {
      L.push(['hw_mast', 'Mast: PVC pipe Ø 25–40 mm (not metal near the elements)', 1, '≥ ' + fmt(mast)]);
    }
    if (crossed) L.push(['hw_cross', '4-way PVC cross fitting or a plastic hub for the legs', 1, '']);
    if (type === 'vdipole' || type === 'dipole') L.push(['hw_block', 'Insulating block or a screw terminal block for the feed', 1, '']);
    if (type === 'gp') L.push(['hw_socket', 'Chassis socket (N or SO-239) on an aluminium plate', 1, '≈ 80 × 80 mm']);
    if (type === 'qfh') L.push(['hw_bars', 'Cross-bars for the loops (PVC tube or wood), top and bottom', 4, '']);
    if (type === 'eggbeater') L.push(['hw_ins', 'Insulator joining the loops at the top', 1, '']);
    if (type === 'jpole') L.push(['hw_spacers', 'Insulating spacers between the elements', 2, fmt(r.spacing)]);
    if (type === 'lindenblad') L.push(['hw_disc', 'Plastic discs holding the parasitic elements', 2, '']);
    if (p.refl > 0) L.push(['hw_refl', 'Reflector: the rods above, or wire mesh at least 1.1 λ across', 1, fmt(lam * 1.1)]);
    if (type !== 'gp' && type !== 'qfh' && type !== 'eggbeater') L.push(['hw_ferrite', 'Clip-on ferrites for the coax (mix 43 below 300 MHz, 61 above)', 4, '']);
    L.push(['hw_bolts', 'Stainless steel (A2/304) bolts, nuts and ring terminals, M4/M5', type === 'yagi' ? r.els.length * 2 : 4, '']);
    L.push(['hw_coax', '50 Ω coax to the receiver, low-loss for long runs (see Feed line below)', 1, T('hw_as_needed', 'as needed')]);
    L.push(['hw_conn', 'Connectors: N or BNC at the antenna, SMA at the SDR', 2, '']);
    L.push(['hw_box', 'IP65 junction box for the feed point', 1, '']);
    L.push(['hw_seal', 'Self-amalgamating tape, adhesive heat-shrink, neutral-cure silicone (not the vinegar-smelling kind)', 1, '']);
    return L;
  }
  var hwBox = $('#ant-hw');
  function hwShow(list) {
    if (!hwBox) return;
    hwBox.innerHTML = '<h4 class="ant-h4"></h4><table class="ant-parts ant-hwt"><tbody></tbody></table>';
    hwBox.querySelector('h4').textContent = T('hw_title', 'Also to buy');
    var tb = hwBox.querySelector('tbody');
    list.forEach(function (x) {
      var tr = document.createElement('tr');
      tr.innerHTML = '<td></td><td class="num"></td><td class="num"></td>';
      tr.children[0].textContent = T(x[0], x[1]);
      tr.children[1].textContent = x[2] ? '× ' + x[2] : '';
      tr.children[2].textContent = x[3] || '';
      tb.appendChild(tr);
    });
    last.hw = list;
  }

  // ---------- the 3D view (antennas3d.js draws it from model()) ----------
  // The same wires as the pattern model, the pattern itself and the sizes, for #ant-3d.
  function model() {
    if (!last) return null;
    REC = [];
    try { antennaWires(st.type, last.r, last.p, { orient: st.pat.orient }); } finally { var w = REC; REC = null; }
    return { type: st.type, f: st.f, r: last.r, p: last.p, wires: w, screen: w.screen || 0,
             P: patCache.P, show: st.pat.show, fmt: fmt, T: T };
  }
  function fire3d() {
    try { document.dispatchEvent(new CustomEvent('rd1-ant-model')); } catch (e) {}
  }
  var vtabs = $('#ant-vtabs'), box3d = $('#ant-3d');
  function setView(v) {
    if (!vtabs || !box3d) return;
    st.view = v === 'draw' ? 'draw' : '3d';
    vtabs.querySelectorAll('button').forEach(function (b) {
      var on = b.getAttribute('data-v') === st.view;
      b.classList.toggle('active', on); b.setAttribute('aria-selected', on ? 'true' : 'false');
    });
    box3d.hidden = st.view !== '3d';
    svgBox.hidden = st.view === '3d';
    if (st.view === '3d') fire3d();
  }
  if (vtabs) vtabs.addEventListener('click', function (e) {
    var b = e.target.closest('button[data-v]');
    if (b) { setView(b.getAttribute('data-v')); save(); }
  });
  // wide: the model across the whole page, the form under it
  var wideBtn = $('#ant-wide');
  function setWide(on) {
    st.wide = !!on;
    root.classList.toggle('is-wide', st.wide);
    if (wideBtn) { wideBtn.classList.toggle('active', st.wide); wideBtn.setAttribute('aria-pressed', st.wide ? 'true' : 'false'); }
  }
  if (wideBtn) wideBtn.addEventListener('click', function () { setWide(!st.wide); save(); update(); });
  setWide(st.wide);

  // ---------- render ----------
  var last = null;
  function update() {
    var t = TYPES[st.type], p = st.p[st.type];
    typeSel.value = st.type;
    if (document.activeElement !== freq) freq.value = st.f;
    unitBox.querySelectorAll('button').forEach(function (b) { b.classList.toggle('active', b.getAttribute('data-unit') === st.unit); });
    root.querySelectorAll('.ant-preset').forEach(function (b) { b.classList.toggle('active', +b.getAttribute('data-f') === +st.f); });
    var r = t.calc(st.f, p);
    last = { t: t, r: r, p: p };
    desc.textContent = T(t.dk, t.den);
    var xw = root.querySelector('.ant-exp');
    if (!xw) { xw = document.createElement('p'); xw.className = 'ant-exp'; desc.parentNode.insertBefore(xw, desc.nextSibling); }
    xw.hidden = !t.exp;
    xw.textContent = t.exp ? '⚗ ' + T('ant_exp_warn', 'Experimental, suggested by AI: nobody has built or measured this one. The pattern below is its only test so far, and that model is idealised. Build it to experiment, next to an antenna you know works.') : '';
    lamBox.textContent = T('ant_wavelength', 'Wavelength') + ' λ = ' + fmt(r.lam) + ' · ' + st.f + ' MHz';
    svgBox.innerHTML = '';
    FS = Math.min(1.8, Math.max(1, 560 / (svgBox.clientWidth || 640)));
    var svg = r.draw(r, p);
    FS = 1;
    svg.setAttribute('aria-label', T(t.k, t.en) + ', ' + st.f + ' MHz');
    svgBox.appendChild(svg);
    table.innerHTML = '';
    r.parts.forEach(function (x) {
      var tr = document.createElement('tr');
      if (!x.qty) tr.className = 'ant-ref';
      var bad = !(x.mm > 0);
      tr.innerHTML = '<td></td><td class="num"></td><td class="num"></td>';
      tr.children[0].textContent = x.label || T(x.k, x.en);
      tr.children[1].textContent = x.qty ? '× ' + x.qty : '';
      tr.children[2].textContent = bad ? '—' : fmt(x.mm, true);
      table.appendChild(tr);
    });
    infoBox.innerHTML = '';
    (r.info || []).forEach(function (x) {
      var d = document.createElement('div');
      d.innerHTML = '<span></span> <b></b>';
      d.children[0].textContent = x[0]; d.children[1].textContent = x[1];
      infoBox.appendChild(d);
    });
    noteBox.textContent = T(r.note[0], r.note[1]) + ' ' + T('ant_n_trim', 'Cut a little long and trim: these lengths are a starting point.');
    hwShow(hardware(st.type, r, p));
    feUpdate();
    coaxUpdate();
    patForm();
    patUpdate();
    setView(st.view);
    save();
  }

  // ---------- the print sheet ----------
  var sheet = document.getElementById('ant-print');
  // a child of <body>, so the print rules can hide everything else
  if (sheet && sheet.parentNode !== document.body) document.body.appendChild(sheet);
  function mmSvg(len) {
    // a true-size bar len mm long with cm ticks, in an SVG sized in mm
    var w = len + 4, s = el('svg', { width: w + 'mm', height: '9mm', viewBox: '0 0 ' + w + ' 9', 'class': 'ap-bar' });
    el('rect', { x: 2, y: 2, width: len, height: 3, 'class': 'ap-rod' }, s);
    for (var i = 0; i <= len + 0.001; i += 10) el('line', { x1: 2 + i, y1: 5, x2: 2 + i, y2: 7.5, 'class': 'ap-tick' }, s);
    el('line', { x1: 2, y1: 1, x2: 2, y2: 8.5, 'class': 'ap-end' }, s);
    el('line', { x1: 2 + len, y1: 1, x2: 2 + len, y2: 8.5, 'class': 'ap-end' }, s);
    return s;
  }
  function buildSheet() {
    if (!last || !sheet) return;
    var t = last.t, r = last.r, p = last.p;
    sheet.innerHTML = '';
    var h = document.createElement('div');
    h.className = 'ap-head';
    h.innerHTML = '<div><div class="ap-kicker"></div><h1></h1><div class="ap-sub"></div></div><div class="ap-meta"></div>';
    h.querySelector('.ap-kicker').textContent = T('ant_sheet', 'Build sheet');
    h.querySelector('h1').textContent = T(t.k, t.en) + ' · ' + st.f + ' MHz';
    h.querySelector('.ap-sub').textContent = T(t.dk, t.den);
    h.querySelector('.ap-meta').textContent = (root.getAttribute('data-station') || '') + ' · ' + T('ant_made', 'Made') + ' ' + (root.getAttribute('data-today') || new Date().toLocaleDateString(window.RD1_LOCALE || undefined));
    sheet.appendChild(h);
    var fig = document.createElement('div');
    fig.className = 'ap-fig';
    fig.appendChild(r.draw(r, p));
    sheet.appendChild(fig);
    var cols = document.createElement('div');
    cols.className = 'ap-cols';
    // cut list with a tick box per part
    var tb = '<table class="ap-table"><thead><tr><th></th><th></th><th></th><th class="num"></th></tr></thead><tbody></tbody></table>';
    var wrap = document.createElement('div');
    wrap.innerHTML = '<h2></h2>' + tb;
    wrap.querySelector('h2').textContent = T('ant_parts', 'Cut list');
    var ths = wrap.querySelectorAll('th');
    ths[1].textContent = T('ant_part', 'Part'); ths[2].textContent = T('ant_qty', 'Qty'); ths[3].textContent = T('ant_length', 'Length');
    var body = wrap.querySelector('tbody');
    r.parts.forEach(function (x) {
      var tr = document.createElement('tr');
      tr.innerHTML = '<td class="ap-box">' + (x.qty ? '☐' : '') + '</td><td></td><td></td><td class="num"></td>';
      tr.children[1].textContent = x.label || T(x.k, x.en);
      tr.children[2].textContent = x.qty ? '× ' + x.qty : '';
      tr.children[3].textContent = x.mm > 0 ? fmt(x.mm, true) + (st.unit === 'in' ? ' · ' + Math.round(x.mm) + ' mm' : ' · ' + (x.mm / MM_IN).toFixed(2) + '″') : '—';
      body.appendChild(tr);
    });
    if (last.hw) {
      var hh = document.createElement('h2'); hh.textContent = T('hw_title', 'Also to buy'); wrap.appendChild(hh);
      var ul = document.createElement('ul'); ul.className = 'ap-hw';
      last.hw.forEach(function (x) { var li = document.createElement('li'); li.textContent = '☐ ' + (x[2] ? x[2] + ' × ' : '') + T(x[0], x[1]) + (x[3] ? ' · ' + x[3] : ''); ul.appendChild(li); });
      wrap.appendChild(ul);
    }
    cols.appendChild(wrap);
    // the inputs and notes
    var side = document.createElement('div');
    var dl = '<h2></h2><dl class="ap-dl"></dl><h2 class="ap-notes-h"></h2><p class="ap-note"></p>';
    side.innerHTML = dl;
    side.querySelector('h2').textContent = T('ant_inputs', 'Design values');
    side.querySelector('.ap-notes-h').textContent = T('ant_notes', 'Notes');
    var d = side.querySelector('dl');
    function row(k, v) { var a = document.createElement('dt'), b = document.createElement('dd'); a.textContent = k; b.textContent = v; d.appendChild(a); d.appendChild(b); }
    row(T('ant_freq', 'Frequency'), st.f + ' MHz');
    row(T('ant_wavelength', 'Wavelength'), fmt(r.lam, true));
    t.params.forEach(function (q) {
      var v = p[q.id];
      var auto = q.id === 's' && v === 0;
      if (auto) v = r.spacing;
      row(T(q.k, q.en), (q.kind === 'len' ? fmt(v) : (q.kind === 'deg' ? v + '°' : String(v))) + (auto ? ' (' + T('ant_auto', 'automatic') + ', 0.019 λ)' : ''));
    });
    (r.info || []).forEach(function (x) { row(x[0], x[1]); });
    side.querySelector('.ap-note').textContent = T(r.note[0], r.note[1]) + ' ' + T('ant_n_trim', 'Cut a little long and trim: these lengths are a starting point.');
    cols.appendChild(side);
    sheet.appendChild(cols);
    // 1:1 parts (short enough for the paper) and the 100 mm check ruler
    var small = r.parts.filter(function (x) { return x.mm > 0 && x.mm <= PRINT_MAX; });
    var one = document.createElement('div');
    one.className = 'ap-one';
    var h2 = document.createElement('h2');
    h2.textContent = T('ant_scale', '1:1 parts: lay the rod on the paper to mark it');
    one.appendChild(h2);
    small.forEach(function (x) {
      var rw = document.createElement('div');
      rw.className = 'ap-part';
      var lb = document.createElement('div');
      lb.textContent = (x.label || T(x.k, x.en)) + ' · ' + fmt(x.mm);
      rw.appendChild(lb); rw.appendChild(mmSvg(x.mm));
      one.appendChild(rw);
    });
    var ru = document.createElement('div');
    ru.className = 'ap-part ap-ruler';
    var rl = document.createElement('div');
    rl.textContent = T('ant_ruler', 'Check the print: this ruler must measure 100 mm (print at 100 %, no "fit to page")');
    ru.appendChild(rl); ru.appendChild(mmSvg(100));
    one.appendChild(ru);
    sheet.appendChild(one);
    coaxSheet(sheet);
    patSheet(sheet);
    feSheet(sheet);
    var foot = document.createElement('div');
    foot.className = 'ap-foot';
    foot.textContent = 'Raspberry-Downlink · ' + T('ant_source', 'QFH formulas after John Coppens ON6JC (jcoppens.com); the others from the usual λ/4 and λ/2 rules.');
    sheet.appendChild(foot);
  }
  // only while the Antennas tab is the one on screen does printing give the sheet
  function beforePrint() {
    var pane = document.getElementById('pane-antennas');
    if (!pane || pane.hidden) return;
    buildSheet();
    // after Bootstrap's own @page { size: a3 } (its CSS comes after this page's in <head>)
    if (!document.getElementById('ant-page-css')) {
      var css = document.createElement('style');
      css.id = 'ant-page-css';
      css.textContent = '@media print { @page { size: auto; margin: 12mm; } }';
      document.head.appendChild(css);
    }
    document.documentElement.classList.add('ant-print-on');
  }
  function afterPrint() { document.documentElement.classList.remove('ant-print-on'); }
  window.addEventListener('beforeprint', beforePrint);
  window.addEventListener('afterprint', afterPrint);
  if (window.matchMedia) {
    var mq = window.matchMedia('print');
    var cb = function (e) { if (e.matches) beforePrint(); else afterPrint(); };
    if (mq.addEventListener) mq.addEventListener('change', cb); else if (mq.addListener) mq.addListener(cb);
  }
  // for tests: window.RD1_ANT.calc('qfh', 137.5, {...})
  window.RD1_ANT = { model: model, pattern: function () { return patCache.P && patStats(patCache.P); }, patternOf: function (type, f, p, orient) { var o = {}; TYPES[type].params.forEach(function (q) { o[q.id] = q.def; }); for (var k in p) o[k] = p[k]; var r = TYPES[type].calc(f, o); var P = pattern(antennaWires(type, r, o, { orient: orient || 'h' }), r.lam); return { zen_rh: dBi(patAt(P.rh, P, 90, 0)), zen_tot: dBi(patAt(P.tot, P, 90, 0)), hor_tot: dBi(patAt(P.tot, P, 0, 0)), e30_rh: dBi(patAt(P.rh, P, 30, 0)), e10_rh: dBi(patAt(P.rh, P, 10, 0)), peak_tot: dBi(Math.max.apply(null, Array.prototype.slice.call(P.tot))) }; }, chain: function (f, fe, pos) { var o = JSON.parse(JSON.stringify(FE_DEF)); for (var k in fe) o[k] = fe[k]; return chain(f, o, pos); }, cableLoss: function (k, f) { return cableLoss(CABLES[k], f).db; }, calc: function (type, f, p) { var o = {}; TYPES[type].params.forEach(function (q) { o[q.id] = q.def; }); for (var k in p) o[k] = p[k]; return TYPES[type].calc(f, o); }, sheet: buildSheet };

  var rsz = null;
  window.addEventListener('resize', function () { clearTimeout(rsz); rsz = setTimeout(update, 150); });
  buildParams();
  feForm();
  update();
})();
