// ISS voice on a capture's page (Captures/show.html, iss_voice.sh): jump to a stretch, show which
// one is playing, and switch between the noise-filtered and the unfiltered audio at the same place.
(function () {
  var audio = document.getElementById('voice-audio');
  if (!audio) { return; }
  var buttons = Array.prototype.slice.call(document.querySelectorAll('.voice-segs button'));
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
  var filter = document.getElementById('voice-filter');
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
})();
