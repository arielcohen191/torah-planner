/* עין בתיבות סיסמה: לחיצה מציגה או מסתירה את מה שהוקלד. עובד גם על תיבות שנוצרות אחרי טעינת הדף. */
(function () {
  var EYE = '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/></svg>';
  var OFF = '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M17.9 17.9A10.4 10.4 0 0 1 12 19c-6.5 0-10-7-10-7a18.5 18.5 0 0 1 5.1-5.9M9.9 5.2A9.6 9.6 0 0 1 12 5c6.5 0 10 7 10 7a18.6 18.6 0 0 1-2.2 3.2"/><path d="M14.1 14.1a3 3 0 1 1-4.2-4.2"/><path d="M2 2l20 20"/></svg>';
  function add(inp) {
    if (inp.dataset.eye) return; inp.dataset.eye = '1';
    var par = inp.parentNode; if (!par) return;
    var w = document.createElement('span');
    var full = par.clientWidth && inp.offsetWidth >= par.clientWidth * 0.9;
    w.style.cssText = 'position:relative;display:' + (full || !inp.offsetWidth ? 'block' : 'inline-block');
    par.insertBefore(w, inp); w.appendChild(inp);
    var cs = getComputedStyle(inp);
    inp.style.paddingLeft = (parseFloat(cs.paddingLeft) || 0) + 34 + 'px';
    var b = document.createElement('button');
    b.type = 'button'; b.tabIndex = -1; b.innerHTML = EYE;
    b.setAttribute('aria-label', 'הצגת הסיסמה'); b.title = 'הצגת הסיסמה';
    b.style.cssText = 'position:absolute;left:6px;top:50%;transform:translateY(-50%);background:none;border:0;padding:6px;margin:0;cursor:pointer;color:#5b6878;display:flex;align-items:center;line-height:0;width:auto;min-width:0;box-shadow:none';
    b.addEventListener('mousedown', function (e) { e.preventDefault(); }); // שהמקלדת לא תיסגר
    b.addEventListener('click', function () {
      var show = inp.type === 'password';
      inp.type = show ? 'text' : 'password';
      b.innerHTML = show ? OFF : EYE;
      var t = show ? 'הסתרת הסיסמה' : 'הצגת הסיסמה'; b.title = t; b.setAttribute('aria-label', t);
    });
    // כששולחים את הטופס — מסתירים שוב
    if (inp.form) inp.form.addEventListener('submit', function () { if (inp.type === 'text') b.click(); });
    w.appendChild(b);
  }
  function scan(root) { (root.querySelectorAll ? root : document).querySelectorAll('input[type=password]').forEach(add); }
  function start() {
    scan(document);
    new MutationObserver(function (ms) { ms.forEach(function (m) { m.addedNodes.forEach(function (n) { if (n.nodeType === 1) { if (n.matches && n.matches('input[type=password]')) add(n); else scan(n); } }); }); })
      .observe(document.body, { childList: true, subtree: true });
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start); else start();
})();
