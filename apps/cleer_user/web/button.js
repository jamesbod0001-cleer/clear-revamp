/*! Pay safely with Cleer — button for seller websites.
 * Usage:
 *   <a href="https://cleerpayments.com/p/your-handle/your-link" class="cleer-pay">Pay safely with Cleer</a>
 *   <script src="https://cleerpayments.com/button.js" async></script>
 * Options on the link: data-size="small|large", data-theme="mint|light", data-label="Pay ₦25,000 with Cleer".
 * The script only styles links that point at Cleer. It reads nothing from the page and sets no cookies.
 */
(function () {
  'use strict';
  var HOSTS = /(^|\.)cleerpayments\.com$/i;
  var LOGO = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 332 209" aria-hidden="true" focusable="false" style="height:1.5em;width:auto;flex:none;display:block"><path fill-rule="evenodd" clip-rule="evenodd" fill="currentColor" d="M106.347 6.73002C104.667 10.44 100.987 17.3 98.1769 21.98C95.3669 26.66 91.5469 32.5 89.6769 34.98C87.8169 37.46 82.8269 43.01 78.5969 47.31C74.3569 51.62 67.5269 57.24 63.3969 59.79C59.2769 62.35 52.6369 65.69 48.6469 67.21C44.6569 68.73 37.4569 70.66 32.6469 71.49C27.8369 72.32 19.2869 73 13.6469 72.99L3.3969 72.98C-0.023103 88.71 -0.30311 91.78 0.43689 92.48C1.05689 93.07 7.9869 93.45 17.1969 93.4C30.8769 93.33 34.1869 92.98 42.8969 90.65C48.3969 89.19 57.1769 85.92 62.3969 83.39C67.6269 80.86 75.0469 76.6 78.8969 73.92C82.7469 71.24 89.8069 65.1 94.5869 60.27C99.3769 55.43 105.787 48.11 108.847 43.98C111.907 39.85 117.567 30.18 121.427 22.48C125.287 14.78 128.437 8.03002 128.417 7.48002C128.397 6.93002 124.447 5.03002 119.637 3.25002C114.827 1.47002 110.567 0.0100247 110.157 2.46816e-05C109.747 -0.00997532 108.037 3.02002 106.347 6.73002ZM326.347 88.28C324.397 88.94 321.917 90.16 320.847 90.98C319.777 91.8 318.347 93.16 317.677 93.98C316.667 95.22 316.457 94.83 316.427 91.73L316.397 87.98L300.897 88.48L300.397 136.98H316.397C316.867 110.58 317.117 108.8 318.897 106.96C320.187 105.63 322.847 104.64 326.397 104.19L331.897 103.48C331.897 91.14 331.457 87.52 330.897 87.36C330.347 87.2 328.297 87.61 326.347 88.28ZM4.3969 115.64C2.4669 115.91 0.556902 116.43 0.136903 116.8C-0.283097 117.17 0.296901 121.53 1.4169 126.48L3.45689 135.48C29.7769 136.64 34.7469 137.32 41.6469 139.38C46.4569 140.81 53.4369 143.5 57.1469 145.35C60.8569 147.2 67.2769 151.42 71.3969 154.71C75.5269 158.01 81.4269 163.8 84.5269 167.59C87.6269 171.38 92.5069 178.08 95.3669 182.48C98.2369 186.88 102.557 194.64 104.987 199.73C107.417 204.82 109.737 208.97 110.147 208.96C110.557 208.95 114.827 207.49 119.637 205.71C124.447 203.93 128.387 201.92 128.387 201.23C128.397 200.54 125.357 194.01 121.647 186.71C117.937 179.4 112.197 169.68 108.897 165.1C105.597 160.52 98.3969 152.41 92.8969 147.08C87.3969 141.75 79.2969 135.04 74.8969 132.17C70.4969 129.29 63.7469 125.63 59.8969 124.03C56.0469 122.43 48.8469 119.93 43.8969 118.48C36.5769 116.33 32.3769 115.77 21.3969 115.5C13.9669 115.31 6.3269 115.38 4.3969 115.64ZM176.397 102.48V136.98H191.397V67.98H176.397V102.48ZM132.897 76.07C129.597 76.55 123.077 78.11 118.397 79.54C113.717 80.98 107.867 83.32 105.397 84.76C102.927 86.2 98.9269 89.2 96.5269 91.43C94.1269 93.66 91.3169 97.17 90.2769 99.23C89.2469 101.29 88.3869 104.44 88.3669 106.23C88.3569 108.17 89.4669 111.14 91.1169 113.59C92.6469 115.85 95.4669 119.04 97.3969 120.68C99.3269 122.32 102.927 124.81 105.397 126.22C107.867 127.62 113.267 129.93 117.397 131.34C121.517 132.76 129.397 134.6 134.897 135.43C140.397 136.27 150.967 137.07 158.397 137.22L171.897 137.48V117.48C137.987 116.44 128.127 115.63 122.897 114.51C118.497 113.56 113.657 112.15 112.147 111.38C110.637 110.61 108.947 109.08 108.397 107.98C107.617 106.42 107.837 105.54 109.397 103.98C110.497 102.88 113.987 101.24 117.147 100.35C120.307 99.45 126.277 98.08 130.397 97.32C134.517 96.55 145.677 95.6 155.187 95.2L172.467 94.48L171.897 75.48C146.327 75.26 136.197 75.59 132.897 76.07ZM214.897 87.67C213.797 87.92 210.907 88.88 208.477 89.8C205.907 90.78 202.657 93.15 200.677 95.48C198.817 97.68 196.587 101.95 195.717 104.98C194.67 108.647 194.354 112.23 194.767 115.73C195.117 118.62 195.987 122.44 196.717 124.23C197.447 126.02 199.587 129.07 201.467 131.02C203.567 133.19 207.037 135.28 210.397 136.4C213.417 137.41 218.147 138.19 220.897 138.14C224.247 138.08 227.697 137.12 231.357 135.26C234.357 133.73 238.027 130.91 239.507 128.98C240.987 127.05 242.467 124.47 242.797 123.23C243.387 121.03 243.227 120.98 234.897 120.98C229.897 120.98 226.397 121.39 226.397 121.98C226.397 122.53 224.827 123.66 222.897 124.48C219.787 125.81 219.007 125.81 215.897 124.48C213.967 123.66 211.947 122.08 211.397 120.98C210.847 119.88 210.397 118.53 210.397 117.98C210.397 117.35 216.727 116.98 227.397 116.98H244.397C244.417 106.91 243.737 104.13 241.657 100.05C240.137 97.06 237.547 93.58 235.897 92.31C234.247 91.05 230.647 89.32 227.897 88.48C225.147 87.64 221.547 87.01 219.897 87.08C218.247 87.15 215.997 87.42 214.897 87.67ZM212.867 103.06C214.937 100.7 216.417 99.97 219.227 99.94C221.337 99.91 223.817 100.66 225.057 101.69C226.247 102.67 227.487 104.49 227.807 105.73C228.387 107.94 228.237 107.98 219.397 107.98C214.447 107.98 210.347 107.56 210.277 107.06C210.217 106.55 211.377 104.75 212.867 103.06ZM267.897 87.67C266.797 87.92 263.907 88.88 261.477 89.8C258.907 90.78 255.657 93.15 253.677 95.48C251.817 97.68 249.587 101.95 248.717 104.98C247.67 108.647 247.354 112.23 247.767 115.73C248.117 118.62 248.987 122.44 249.717 124.23C250.447 126.02 252.587 129.07 254.467 131.02C256.567 133.19 260.037 135.28 263.397 136.4C266.417 137.41 271.147 138.19 273.897 138.14C277.247 138.08 280.697 137.12 284.357 135.26C287.357 133.73 291.027 130.91 292.507 128.98C293.987 127.05 295.467 124.47 295.797 123.23C296.387 121.03 296.227 120.98 287.897 120.98C282.897 120.98 279.397 121.39 279.397 121.98C279.397 122.53 277.827 123.66 275.897 124.48C272.787 125.81 272.007 125.81 268.897 124.48C266.967 123.66 264.947 122.08 264.397 120.98C263.847 119.88 263.397 118.53 263.397 117.98C263.397 117.35 269.727 116.98 280.397 116.98H297.397C297.417 106.91 296.737 104.13 294.657 100.05C293.137 97.06 290.547 93.58 288.897 92.31C287.247 91.05 283.647 89.32 280.897 88.48C278.147 87.64 274.547 87.01 272.897 87.08C271.247 87.15 268.997 87.42 267.897 87.67ZM265.867 103.06C267.937 100.7 269.417 99.97 272.227 99.94C274.337 99.91 276.817 100.66 278.057 101.69C279.247 102.67 280.487 104.49 280.807 105.73C281.387 107.94 281.237 107.98 272.397 107.98C267.447 107.98 263.347 107.56 263.277 107.06C263.217 106.55 264.377 104.75 265.867 103.06Z"/></svg>';
  var CSS = '.cleer-pay-btn{all:initial;box-sizing:border-box;display:inline-flex;align-items:center;justify-content:center;gap:.6em;'
    + 'font:600 16px/1.2 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif;'
    + 'padding:.8em 1.25em;min-height:48px;border-radius:12px;background:#030551;color:#fff;cursor:pointer;text-decoration:none;'
    + 'box-shadow:0 1px 2px rgba(3,5,81,.25);transition:transform .08s ease,box-shadow .15s ease}'
    + '.cleer-pay-btn:hover{box-shadow:0 4px 14px rgba(3,5,81,.28)}.cleer-pay-btn:active{transform:translateY(1px)}'
    + '.cleer-pay-btn:focus-visible{outline:3px solid #60E491;outline-offset:2px}'
    + '.cleer-pay-btn .cleer-pay-mark{color:#62E393;display:inline-flex}'
    + '.cleer-pay-btn .cleer-pay-lock{font-weight:400;opacity:.8;font-size:.75em;margin-left:.15em}'
    + '.cleer-pay-btn[data-size=small]{font-size:14px;min-height:40px;padding:.6em 1em;border-radius:10px}'
    + '.cleer-pay-btn[data-size=large]{font-size:18px;min-height:56px;padding:.9em 1.5em;border-radius:14px}'
    + '.cleer-pay-btn[data-theme=light]{background:#fff;color:#030551;box-shadow:inset 0 0 0 1.5px #030551}'
    + '.cleer-pay-btn[data-theme=light] .cleer-pay-mark{color:#005833}'
    + '.cleer-pay-btn[data-theme=mint]{background:#62E393;color:#030551;box-shadow:0 1px 2px rgba(0,88,51,.25)}'
    + '.cleer-pay-btn[data-theme=mint] .cleer-pay-mark{color:#030551}';

  function style() {
    if (document.getElementById('cleer-pay-style')) return;
    var s = document.createElement('style');
    s.id = 'cleer-pay-style';
    s.textContent = CSS;
    (document.head || document.documentElement).appendChild(s);
  }

  function upgrade(a) {
    if (a.getAttribute('data-cleer-ready')) return;
    var url;
    try { url = new URL(a.getAttribute('href'), location.href); } catch (e) { return; }
    // Never dress up a link that doesn't go to Cleer: that would help copycats.
    if (url.protocol !== 'https:' || !HOSTS.test(url.hostname)) return;
    var label = a.getAttribute('data-label') || (a.textContent || '').trim() || 'Pay safely with Cleer';
    a.setAttribute('data-cleer-ready', '1');
    a.classList.add('cleer-pay-btn');
    a.setAttribute('target', '_blank');
    a.setAttribute('rel', 'noopener');
    a.setAttribute('aria-label', label + ' (opens Cleer, money held in escrow)');
    a.textContent = '';
    var mark = document.createElement('span');
    mark.className = 'cleer-pay-mark';
    mark.innerHTML = LOGO;
    var text = document.createElement('span');
    text.textContent = label;
    a.appendChild(mark);
    a.appendChild(text);
  }

  function run() {
    style();
    var links = document.querySelectorAll('a.cleer-pay');
    for (var i = 0; i < links.length; i++) upgrade(links[i]);
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', run); else run();
  // Pages that add the link later (site builders, single-page apps).
  if (window.MutationObserver) new MutationObserver(run).observe(document.documentElement, { childList: true, subtree: true });
  window.CleerPay = { render: run };
})();
