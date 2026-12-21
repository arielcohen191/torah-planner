/* ביטול ושחזור פעולה · משותף לכל כלי כנפי רוח
   כל כלי רושם כל פעולה ששינתה נתונים: KRUndo.push({label, undo, redo}). undo/redo יכולים להחזיר Promise (שמירה בשרת).
   כפתורים: כל כפתור עם data-kr-undo או data-kr-redo מקבל אוטומטית לחיצה, מצב מושבת ותיאור הפעולה. אחרי ציור מחדש: KRUndo.sync().
   מקלדת: Ctrl+Z (ב־Mac גם Cmd+Z) פותח חלון אישור לפני ביטול, כדי שלא יקרה בטעות. Ctrl+Y או Ctrl+Shift+Z פותחים אישור לשחזור.
   בתוך שדה טקסט Ctrl+Z נשאר ביטול ההקלדה הרגיל של הדפדפן; כשיוצאים מהשדה, השינוי כולו נרשם כפעולה אחת. */
(function(){
  'use strict';
  if(window.KRUndo)return;
  var MAX=50,U=[],R=[],busy=false,listeners=[];
  function esc(x){return String(x==null?'':x).replace(/[&<>"']/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]})}
  function toast(t){var el=document.getElementById('toast');if(!el){el=document.createElement('div');el.id='toast';el.style.cssText='position:fixed;bottom:24px;left:50%;transform:translateX(-50%);background:#1f2a37;color:#fff;padding:14px 24px;border-radius:10px;z-index:90';document.body.appendChild(el)}
    el.textContent=t;el.className='on';el.style.opacity='1';clearTimeout(toast.t);toast.t=setTimeout(function(){el.className='';el.style.opacity=''},2600)}
  function sync(){
    var u=U[U.length-1],r=R[R.length-1];
    document.querySelectorAll('[data-kr-undo]').forEach(function(b){b.disabled=!u||busy;b.title=u?'ביטול: '+u.label+' (Ctrl+Z)':'אין פעולה לביטול'});
    document.querySelectorAll('[data-kr-redo]').forEach(function(b){b.disabled=!r||busy;b.title=r?'שחזור: '+r.label+' (Ctrl+Y)':'אין פעולה לשחזור'});
    listeners.forEach(function(f){try{f()}catch(e){}});
  }
  function push(a){if(!a||typeof a.undo!=='function'||typeof a.redo!=='function')return;U.push(a);if(U.length>MAX)U.shift();R=[];sync()}
  function run(from,to,fn,done){
    if(busy||!from.length)return Promise.resolve(false);
    var a=from.pop();busy=true;sync();
    return Promise.resolve().then(function(){return a[fn]()}).then(function(){to.push(a);toast(done+': '+a.label);return true},
      function(){from.push(a);toast('לא הצלחתי. בדקו חיבור ונסו שוב.');return false}).then(function(x){busy=false;sync();return x});
  }
  function undo(){return run(U,R,'undo','בוטל')}
  function redo(){return run(R,U,'redo','שוחזר')}
  function clear(){U=[];R=[];sync()}

  /* חלון אישור (למקלדת בלבד; הכפתורים מבצעים ישר) */
  var dlg=null;
  function confirmBox(kind){
    var a=kind==='undo'?U[U.length-1]:R[R.length-1];
    if(!a){toast(kind==='undo'?'אין פעולה לביטול':'אין פעולה לשחזור');return}
    if(dlg)return;
    dlg=document.createElement('div');
    dlg.setAttribute('role','dialog');dlg.setAttribute('aria-modal','true');
    dlg.style.cssText='position:fixed;inset:0;background:rgba(31,42,55,.45);display:flex;align-items:center;justify-content:center;z-index:95;padding:16px;font-family:inherit';
    dlg.innerHTML='<div style="background:#fff;border-radius:14px;box-shadow:0 10px 30px rgba(0,0,0,.25);padding:22px 24px;width:min(440px,100%);direction:rtl;text-align:right">'+
      '<h2 style="margin:0 0 8px;font-size:20px">'+(kind==='undo'?'לבטל את הפעולה האחרונה?':'לשחזר את הפעולה שבוטלה?')+'</h2>'+
      '<p style="margin:0 0 18px;font-size:16px;color:#5b6878">'+esc(a.label)+'</p>'+
      '<div style="display:flex;gap:8px;flex-wrap:wrap"><button type="button" data-ok style="min-height:46px;padding:0 20px;border:0;border-radius:10px;background:#2f7fd6;color:#fff;font:inherit;font-weight:600;cursor:pointer">'+(kind==='undo'?'ביטול הפעולה':'שחזור')+'</button>'+
      '<button type="button" data-no style="min-height:46px;padding:0 20px;border:1.5px solid #c9d1db;border-radius:10px;background:#fff;font:inherit;cursor:pointer">השארה כמו שזה</button></div></div>';
    document.body.appendChild(dlg);
    var ok=dlg.querySelector('[data-ok]');ok.focus();
    function close(){if(dlg){dlg.remove();dlg=null}}
    dlg.addEventListener('click',function(e){if(e.target===dlg||e.target.closest('[data-no]'))close();else if(e.target.closest('[data-ok]')){close();kind==='undo'?undo():redo()}});
    dlg.addEventListener('keydown',function(e){if(e.key==='Escape'){e.preventDefault();close()}});
  }
  function editable(el){return el&&(el.isContentEditable||/^(INPUT|TEXTAREA|SELECT)$/.test(el.tagName)&&!/^(button|checkbox|radio|submit)$/i.test(el.type||''))}
  document.addEventListener('keydown',function(e){
    if(!(e.ctrlKey||e.metaKey)||e.altKey||dlg)return;
    var k=(e.key||'').toLowerCase(),code=e.code;
    var isZ=k==='z'||code==='KeyZ',isY=k==='y'||code==='KeyY';
    if(!isZ&&!isY)return;
    if(editable(document.activeElement))return;   /* ביטול הקלדה רגיל בתוך שדה */
    e.preventDefault();
    confirmBox(isY||(isZ&&e.shiftKey)?'redo':'undo');
  });
  document.addEventListener('click',function(e){
    var b=e.target.closest&&e.target.closest('[data-kr-undo],[data-kr-redo]');if(!b||b.disabled)return;
    e.preventDefault();e.stopPropagation();b.hasAttribute('data-kr-undo')?undo():redo();
  },true);
  /* כפתורים מוכנים לשילוב בכותרת של כל כלי */
  var IC_U='<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9 14l5-5-5-5"/><path d="M14 9H8a5 5 0 0 0 0 10h3"/></svg>';
  var IC_R='<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M15 14l-5-5 5-5"/><path d="M10 9h6a5 5 0 0 1 0 10h-3"/></svg>';
  function buttons(cls){cls=cls||'btng sm';return '<span class="kr-ur" style="display:inline-flex;gap:6px"><button type="button" class="'+cls+'" data-kr-undo disabled title="אין פעולה לביטול">'+IC_U+'ביטול פעולה</button>'+
    '<button type="button" class="'+cls+'" data-kr-redo disabled title="אין פעולה לשחזור">'+IC_R+'שחזור</button></span>'}
  window.KRUndo={push:push,undo:undo,redo:redo,clear:clear,sync:sync,buttons:buttons,onChange:function(f){listeners.push(f)},
    canUndo:function(){return U.length>0},canRedo:function(){return R.length>0}};
})();
