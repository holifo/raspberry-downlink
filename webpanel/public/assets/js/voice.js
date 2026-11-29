// ISS voice on a capture's page (Captures/show.html: iss_voice.sh and the cross-band repeater):
// in each .voice-box, jump to a stretch, show which one is playing, and switch between the
// noise-filtered and the unfiltered audio at the same place. One player plays at a time.
(function () {
  var players = [];
  Array.prototype.forEach.call(document.querySelectorAll('.voice-box'), function (box) {
    var audio = box.querySelector('audio');
    if (!audio) { return; }
    players.push(audio);
    audio.addEventListener('play', function () {
      players.forEach(function (p) { if (p !== audio) { p.pause(); } });
    });
    var buttons = Array.prototype.slice.call(box.querySelectorAll('.voice-segs button'));
    buttons.forEach(function (b) {
      b.addEventListener('click', function () {
        audio.currentTime = parseFloat(b.dataset.at) || 0;
        audio.play();
      });
    });
    audio.addEventListener('timeupdate', function () {
      var t = audio.currentTime;
      buttons.forEach(function (b) {
        var a = parseFloat(b.dataset.at), d = parseFloat(b.dataset.dur);
        b.parentNode.classList.toggle('playing', !audio.paused && t >= a && t < a + d);
      });
    });
    var filter = box.querySelector('.voice-filter-box');
    if (filter) {
      filter.addEventListener('change', function () {
        var t = audio.currentTime, playing = !audio.paused;
        audio.src = filter.checked ? audio.dataset.clean : audio.dataset.raw;
        audio.addEventListener('loadedmetadata', function once() {
          audio.removeEventListener('loadedmetadata', once);
          audio.currentTime = t;
          if (playing) { audio.play(); }
        });
        audio.load();
      });
    }
  });
})();
