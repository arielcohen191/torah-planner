/* כניסה בסיסמה לכל כלי הצוות · כנפי רוח
   מזדהים פעם אחת בטלפון + סיסמה (אותה סיסמה של מפת כיתה). השרת מנפיק אסימון כניסה שנשמר בדפדפן,
   והקובץ הזה מצרף אותו לכל קריאה לשרת כסיומת של הטלפון: "0501234567~<אסימון>". בלי אסימון תקף השרת דוחה את הקריאה.
   נטען לפני as/as.js ולפני הקוד של הכלי. הכלים עצמם ממשיכים לעבוד עם מספר הטלפון כרגיל. */
(function(){
  'use strict';
  if(window.KRAuth||!window.fetch)return;
  var CFG={url:'https://onocjgbtensczpdbeanf.supabase.co',key:'sb_publishable_JpV-E-qPnV9ZdnRnY9Kv8Q_TaRzCnyc'};
  var KEY='kr_session',lastPhone='',resetOk=false;
  function ls(k){try{return localStorage.getItem(k)}catch(e){return null}}
  function norm(p){var d=String(p==null?'':p).split('~')[0].replace(/\D/g,'');
    if(d.indexOf('00972')===0)d='0'+d.slice(5);else if(d.indexOf('972')===0)d='0'+d.slice(3);else if(d.length===9&&/^[2-9]/.test(d))d='0'+d;return d}
  function get(){try{var s=JSON.parse(ls(KEY)||'null');return s&&s.phone&&s.token?s:null}catch(e){return null}}
  function set(s){try{if(s)localStorage.setItem(KEY,JSON.stringify(s));else localStorage.removeItem(KEY)}catch(e){}}
  function asGet(){try{var a=JSON.parse(ls('kr_as')||'null');return a&&a.phone&&a.real?a:null}catch(e){return null}}
  /* מצב "בנעליים של" שנשמר לפני המעבר לסיסמאות (בלי אסימון צפייה) כבר לא תקף */
  (function(){var a=asGet();if(a&&!a.tok){try{localStorage.removeItem('kr_as')}catch(e){}}})();
  if(/[?&]reset=ok/.test(location.search)){resetOk=true;try{history.replaceState(null,'',location.pathname+location.hash)}catch(e){}}
  var of=window.fetch.bind(window);
  function call(fn,args){return of(CFG.url+'/rest/v1/rpc/'+fn,{method:'POST',headers:{apikey:CFG.key,Authorization:'Bearer '+CFG.key,'Content-Type':'application/json'},body:JSON.stringify(args||{})})
    .then(function(r){return r.text().then(function(t){var j=null;try{j=t?JSON.parse(t):null}catch(e){}if(!r.ok)throw new Error((j&&j.message)||'error');return j})})}
  /* מי שכבר מחובר למפת כיתה במכשיר הזה (טלפון + סיסמה) מקבל אסימון בלי להקליד שוב */
  var silent={};
  function fromMapat(n){
    if(silent[n])return silent[n];
    var m=null;try{m=JSON.parse(ls('mapat-kita-session')||'null')}catch(e){}
    if(!m||!m.pin||norm(m.phone)!==n||String(m.pin).indexOf('kr-as:')===0)return (silent[n]=Promise.resolve(null));
    return (silent[n]=call('kr_login',{p_phone:n,p_pin:m.pin}).then(function(r){if(r&&r.token){set({phone:n,token:r.token});return r.token}return null},function(){delete silent[n];return null}));
  }
  function tokenFor(phone){
    var n=norm(phone);if(!n)return Promise.resolve(null);
    var a=asGet();if(a&&a.tok&&norm(a.phone)===n)return Promise.resolve(a.tok);
    var s=get();if(s&&s.phone===n)return Promise.resolve(s.token);
    return fromMapat(n);
  }
  window.fetch=function(input,init){
    var url=typeof input==='string'?input:(input&&input.url)||'';
    if(url.indexOf(CFG.url)!==0||!init||typeof init.body!=='string')return of(input,init);
    var rpcM=/\/rest\/v1\/rpc\/([A-Za-z0-9_]+)/.exec(url),isFn=/\/functions\/v1\/ruchi/.test(url);
    if((!rpcM&&!isFn)||(rpcM&&/^kr_/.test(rpcM[1])))return of(input,init);
    var b;try{b=JSON.parse(init.body)}catch(e){return of(input,init)}
    if(!b||typeof b!=='object')return of(input,init);
    var o=null,k=null;
    if(isFn){o=b;k='phone'}
    else if(typeof b.p_phone==='string'&&!('p_pin' in b)){o=b;k='p_phone'}
    else if(/^ruchi_/.test(rpcM[1])&&b.p&&typeof b.p==='object'){o=b.p;k='phone'}
    if(!o||typeof o[k]!=='string'||!o[k]||o[k].indexOf('~')>=0)return of(input,init);
    if(window.KR_DEMO&&KR_DEMO.isDemo&&KR_DEMO.isDemo(o[k]))return of(input,init);
    lastPhone=o[k];
    return tokenFor(o[k]).then(function(t){
      if(!t)return of(input,init);
      o[k]=norm(o[k])+'~'+t;
      return of(input,Object.assign({},init,{body:JSON.stringify(b)}))});
  };

  function esc(x){return String(x==null?'':x).replace(/[&<>"']/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]})}
  function css(){if(document.getElementById('krCss'))return;var st=document.createElement('style');st.id='krCss';st.textContent='#krGate input{width:100%;box-sizing:border-box;font:inherit;font-size:18px;min-height:52px;padding:0 14px;border:1.5px solid #c9d1db;border-radius:12px;background:#fff;color:inherit}#krGate input:focus{outline:3px solid #2f80d0;outline-offset:1px}';document.head.appendChild(st)}
  function eye(){css();if(document.querySelector('script[src*="pw-eye.js"]'))return;var s=document.createElement('script');s.src='/assets/pw-eye.js';document.head.appendChild(s)}
  var ERR={bad:'הסיסמה לא נכונה.',locked:'יותר מדי ניסיונות. נסו שוב בעוד רבע שעה.',none:'המספר הזה לא מורשה להיכנס.',pin_format:'הסיסמה צריכה להיות באורך 4 עד 30 תווים.'};
  var LINK='background:none;border:0;padding:8px;margin:2px auto 0;display:block;font:inherit;font-size:15px;color:#2f5fd0;text-decoration:underline;cursor:pointer;min-height:40px;width:auto;box-shadow:none';
  /* מסך הכניסה. o: {root, head (HTML של לוגו וכותרת), phone, err, verify(phone)→הודעת שגיאה או null, ok(phone)} */
  function gate(o){
    eye();
    var root=o.root,phone=o.phone||lastPhone||'',busy=false;
    var first=get()?o.err:'';            /* בלי כניסה קיימת, "לא מורשה" מהשרת פירושו רק שצריך להזדהות */
    if(resetOk){first='הסיסמה עודכנה ✓ היכנסו עם הסיסמה החדשה.';resetOk=false}
    function draw(step,msg){
      var h='<div class="login"><form class="card" id="krGate" autocomplete="on">'+(o.head||'');
      if(step==='phone')h+='<label for="krPh" style="font-weight:600">מספר טלפון</label><input id="krPh" name="tel" type="tel" inputmode="tel" autocomplete="tel" required value="'+esc(phone)+'" placeholder="05X-XXXXXXX">';
      if(step==='pin')h+='<div class="muted" style="font-size:14px">'+esc(phone)+'</div><label for="krPin" style="font-weight:600">סיסמה</label><input id="krPin" name="pin" type="password" autocomplete="current-password" required>'+
        '<div class="muted" style="font-size:14px">הסיסמה האישית שלך בכלי כנפי רוח (אותה סיסמה של מפת כיתה).</div>';
      if(step==='new')h+='<div class="muted" style="font-size:14px">'+esc(phone)+' · כניסה ראשונה: בחרו סיסמה אישית (4 תווים לפחות). היא תשמש אותך בכל כלי כנפי רוח.</div>'+
        '<label for="krN1" style="font-weight:600">סיסמה חדשה</label><input id="krN1" name="n1" type="password" autocomplete="new-password" minlength="4" required>'+
        '<label for="krN2" style="font-weight:600">שוב, לאימות</label><input id="krN2" name="n2" type="password" autocomplete="new-password" minlength="4" required>';
      h+='<div class="err" role="alert" id="krMsg"'+(msg?'':' hidden')+'>'+esc(msg||'')+'</div>'+
        '<button class="btn wide" type="submit">'+(step==='phone'?'המשך':step==='pin'?'כניסה':'שמירה וכניסה')+'</button>';
      if(step==='pin')h+='<button type="button" data-kr="forgot" style="'+LINK+'">שכחתי סיסמה</button>';
      if(step!=='phone')h+='<button type="button" data-kr="back" style="'+LINK+'">מספר אחר</button>';
      h+='</form></div>';
      root.innerHTML=h;
      var f=root.querySelector('#krGate'),m=f.querySelector('#krMsg');
      function say(t){m.textContent=t||'';m.hidden=!t}
      var foc=f.querySelector(step==='phone'?'#krPh':step==='pin'?'#krPin':'#krN1');if(foc)try{foc.focus()}catch(e){}
      f.addEventListener('click',function(e){var b=e.target.closest('[data-kr]');if(!b)return;e.stopPropagation();
        if(b.dataset.kr==='back'){phone='';draw('phone')}
        else location.href='/mapat-kita/?forgot=1&back='+encodeURIComponent(location.pathname)});
      f.addEventListener('submit',function(e){e.preventDefault();e.stopPropagation();if(busy)return;
        var p;
        if(step==='phone'){phone=f.querySelector('#krPh').value.trim();p=check()}
        else if(step==='pin')p=call('kr_login',{p_phone:phone,p_pin:f.querySelector('#krPin').value}).then(done);
        else{var a=f.querySelector('#krN1').value;if(a!==f.querySelector('#krN2').value){say('הסיסמאות לא זהות.');return}
          p=call('kr_create',{p_phone:phone,p_new_pin:a}).then(function(r){if(r&&r.error==='bad'){draw('pin','למספר הזה כבר יש סיסמה. היכנסו איתה.');return}return done(r)})}
        busy=true;say('רגע…');
        p.catch(function(){say('אין חיבור לשרת. נסו שוב.')}).then(function(){busy=false});
        function done(r){if(!r||r.error||!r.token){say(ERR[r&&r.error]||'לא ניתן להיכנס כרגע.');return}
          set({phone:norm(phone),token:r.token});return finish()}
      });
    }
    function finish(){
      var v=o.verify?Promise.resolve(o.verify(phone)):Promise.resolve(null);
      return v.then(function(er){if(er){draw('phone',er);return}o.ok(phone)},function(){draw('phone','אין חיבור לשרת. נסו שוב.')})}
    function check(){
      if(window.KR_DEMO&&KR_DEMO.isDemo&&KR_DEMO.isDemo(phone))return finish();
      var s=get();if(s&&s.phone===norm(phone))return finish();
      return fromMapat(norm(phone)).then(function(t){if(t)return finish();
        return call('kr_check',{p_phone:phone}).then(function(r){
          if(!r||r.status==='none'){draw('phone',ERR.none);return}
          draw(r.status==='pin'?'pin':'new')})})}
    draw('phone',first);
    /* מי שהמספר שלו כבר שמור במכשיר עובר ישר לשלב הסיסמה */
    if(phone&&!first){busy=true;check().catch(function(){}).then(function(){busy=false})}
  }
  function out(){var s=get();set(null);silent={};if(s)call('kr_logout',{p_phone:s.phone+'~'+s.token}).catch(function(){})}
  /* "בנעליים של": אסימון צפייה בשם איש צוות אחר (השרת מאשר רק למנהל בית הספר ולמנהל המערכת) */
  function asStart(target){var s=get();if(!s)return Promise.reject(new Error('no_session'));
    return call('kr_as_start',{p_phone:s.phone+'~'+s.token,p_target:target}).then(function(r){if(!r||!r.token)throw new Error((r&&r.error)||'error');return r.token})}
  function asStop(a){if(a&&a.tok)call('kr_logout',{p_phone:norm(a.phone)+'~'+a.tok}).catch(function(){})}
  window.KRAuth={gate:gate,out:out,asStart:asStart,asStop:asStop,session:get};
})();
