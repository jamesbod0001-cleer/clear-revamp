// Takes the loading screen in index.html away once the app has drawn its first frame.
window.addEventListener('flutter-first-frame', function () {
  var s = document.getElementById('cleer-splash');
  if (!s) return;
  s.classList.add('gone');
  setTimeout(function () { s.remove(); }, 300);
});
