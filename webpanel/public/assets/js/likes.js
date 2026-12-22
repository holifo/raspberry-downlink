/* Likes on a capture's pictures (v1.11.0): one per picture per browser (the server keeps a
 * cookie). The heart sits inside the picture's card, so its clicks don't open the viewer. */
(function () {
  var grid = document.querySelector('.cap-grid[data-likes]');
  if (!grid || !window.fetch) { return; }
  var pass = grid.dataset.likes, D = grid.dataset;

  function show(btn, liked, n) {
    btn.classList.toggle('is-liked', liked);
    btn.setAttribute('aria-pressed', liked ? 'true' : 'false');
    btn.title = liked ? D.tUnlike : D.tLike;
    var i = btn.querySelector('i');
    i.className = (liked ? 'fas' : 'far') + ' fa-heart';
    btn.querySelector('.like-n').textContent = n > 0 ? n : '';
  }

  function toggle(btn) {
    if (btn.dataset.busy) { return; }
    var on = !btn.classList.contains('is-liked');
    var before = parseInt(btn.querySelector('.like-n').textContent, 10) || 0;
    show(btn, on, Math.max(0, before + (on ? 1 : -1)));     // at once; the answer corrects it
    if (on) { btn.classList.add('pop'); setTimeout(function () { btn.classList.remove('pop'); }, 400); }
    btn.dataset.busy = '1';
    var body = new URLSearchParams({ pass_id: pass, image: btn.dataset.image, on: on ? '1' : '0' });
    fetch('/captures/like', { method: 'POST', body: body, credentials: 'same-origin' })
      .then(function (r) { return r.json().then(function (j) { return [r.status, j]; }); })
      .then(function (a) {
        if (a[1] && a[1].ok) { show(btn, a[1].liked, a[1].n); return; }
        show(btn, !on, before);
        if (a[0] === 429) { window.alert(D.tBusy); }
      })
      .catch(function () { show(btn, !on, before); })
      .then(function () { delete btn.dataset.busy; });
  }

  grid.addEventListener('click', function (ev) {
    var btn = ev.target.closest('.like-btn');
    if (!btn) { return; }
    ev.preventDefault();
    ev.stopPropagation();
    toggle(btn);
  }, true);                       // capture phase: before the card's own click opens the viewer
  grid.addEventListener('keydown', function (ev) {
    var btn = ev.target.closest('.like-btn');
    if (btn && (ev.key === 'Enter' || ev.key === ' ')) { ev.preventDefault(); ev.stopPropagation(); toggle(btn); }
  }, true);
})();
