// The loading screen in index.html: says it is still loading if the app has not drawn after 8 seconds (a slow
// connection can take a minute), and goes away once the app has drawn its first frame.
(function () {
  var slow = setTimeout(function () {
    var s = document.getElementById('cleer-splash');
    if (s) s.classList.add('slow');
  }, 8000);
  window.addEventListener('flutter-first-frame', function () {
    clearTimeout(slow);
    var s = document.getElementById('cleer-splash');
    if (!s) return;
    s.classList.add('gone');
    setTimeout(function () { s.remove(); }, 300);
  });
})();
