/* בניית מערכת: טיוטה של מערכת השעות, לפי כיתה ולפי מורה, עם חוסרים והתנגשויות. מופעל מתוך milui/index.html (S, rpc, render…). */
(function(){
const PD=[0,1,2,3,4,5], MAXH=8;
const P=()=>S.plan||(S.plan={list:null,draft:null,mode:'class',cls:null,tid:null,cell:null,pick:null,confirm:null,q:'',tq:'',list_:null,seq:1});
const T=id=>S.data.T[id];
const tn=id=>id&&T(id)?T(id).name:'';
const tshort=id=>id&&T(id)?shortName(T(id).name):'';
const dayName=d=>DAYS[d];
const cellLbl=(c,d,h)=>cls(c)+' · יום '+dayName(d)+' · שעה '+h;
const isL=s=>s.kind==='שיעור'||s.kind==='שיעור משותף';
const KLBL={'פרטני':'שעה פרטנית','שהייה':'שהייה','תפקיד':'תפקיד','חלון':'חלון'};
let saveT=null;

/* ---------- נתונים נגזרים מהטיוטה ---------- */
/* היעדרות ממושכת (חופשת לידה, מילואים...): יום שלם, קבוע / פתוחה / שבוע ומעלה, ועוד לא הסתיימה */
function longAbs(){if(S.data._la)return S.data._la;const t=today(),m={};
  for(const a of S.data.absences||[]){if(a.hours&&a.hours.length)continue;if(a.date_to&&a.date_to<t)continue;
    const days=a.date_to?(new Date(a.date_to)-new Date(a.date_from))/864e5:999;
    if(!(a.permanent||!a.date_to||days>=6))continue;
    const cur=m[a.teacher_id];if(!cur||a.date_from<cur.date_from)m[a.teacher_id]=a}
  return S.data._la=m}
const absTxt=a=>'בהיעדרות ממושכת'+(a.date_from>today()?' מ־'+short(a.date_from):'')+(a.date_to?' עד '+short(a.date_to):'');
function idx(){const D=P().draft;if(D._ix&&D._ix.v===D.v)return D._ix;
  const byT={},byC={},days={};
  for(const s of D.slots){
    if(s.tid!=null){const k=s.tid+'|'+s.day+'|'+s.hour;(byT[k]=byT[k]||[]).push(s);(days[s.tid]=days[s.tid]||new Set()).add(s.day)}
    if(isL(s))for(const c of s.classes){const k=c+'|'+s.day+'|'+s.hour;(byC[k]=byC[k]||[]).push(s)}}
  const la=longAbs();
  const gaps=D.slots.filter(s=>isL(s)&&(s.tid==null||la[s.tid])).sort((a,b)=>a.day-b.day||a.hour-b.hour);
  /* התנגשות: מורה עם שני שיעורים או יותר באותה שעה, שלא היו כך במערכת הנוכחית */
  const liveCl=new Set();const lv={};S.data.slots.forEach(s=>{if(isL(s)){const k=s.tid+'|'+s.day+'|'+s.hour;(lv[k]=lv[k]||[]).push(s)}});Object.keys(lv).forEach(k=>{if(lv[k].length>1)liveCl.add(k)});
  const confl=Object.keys(byT).filter(k=>byT[k].filter(isL).length>1&&!liveCl.has(k)).map(k=>byT[k].filter(isL));
  D._ix={v:D.v,byT,byC,days,gaps,confl};return D._ix}
function changes(){const D=P().draft,live={};S.data.slots.forEach(s=>live[s.id]=s);
  const same=(a,b)=>a.tid===b.tid&&a.day===b.day&&a.hour===b.hour&&a.kind===b.kind&&(a.subject||'')===(b.subject||'')&&a.classes.join()===b.classes.join();
  const out=[],seen=new Set();
  for(const s of D.slots){if(s.id&&live[s.id]){seen.add(s.id);if(!same(s,live[s.id])&&(isL(s)||isL(live[s.id])))out.push({was:live[s.id],now:s})}else if(isL(s))out.push({was:null,now:s})}
  for(const s of S.data.slots)if(!seen.has(s.id)&&isL(s))out.push({was:s,now:null});
  return out.sort((a,b)=>{const x=a.now||a.was,y=b.now||b.was;return (x.classes[0]||'').localeCompare(y.classes[0]||'','he')||x.day-y.day||x.hour-y.hour})}
const lessonTxt=s=>(s.subject||'שיעור')+' · '+(s.tid?tn(s.tid):'בלי מורה');
function changeTxt(c){const s=c.now||c.was,where=s.classes.map(cls).join(', ')+' · '+dayName(s.day)+' שעה '+s.hour;
  if(!c.was)return where+': נוסף '+lessonTxt(c.now);
  if(!c.now)return where+': בוטל '+lessonTxt(c.was);
  if(c.now.tid==null)return where+': '+(c.was.subject||'שיעור')+' · '+tn(c.was.tid)+' ← חסר מורה';
  return where+': '+lessonTxt(c.was)+' ← '+lessonTxt(c.now)}

/* מה מורה עושה בשעה מסוימת בטיוטה */
function status(tid,d,h,exceptK){const ix=idx();const here=(ix.byT[tid+'|'+d+'|'+h]||[]).filter(s=>s.k!==exceptK);
  const la=longAbs()[tid];if(la)return{g:5,red:true,why:absTxt(la),ls:[],here,abs:true};
  const ls=here.filter(isL);
  if(ls.length)return{g:3,red:true,why:'מלמד/ת '+ls.map(s=>(s.subject||'')+' ב'+s.classes.map(cls).join(', ')).join(' + '),ls,here};
  if(T(tid)&&T(tid).is_external&&!here.length)return{g:1,red:false,why:'ממלא/ת מקום · זמין/ה בכל יום',ls:[],here};
  if(!(ix.days[tid]&&ix.days[tid].has(d)))return{g:4,red:true,why:'לא בבית הספר ביום '+dayName(d),ls:[],here};
  const o=here[0];
  if(o&&o.kind!=='חלון')return{g:2,red:false,why:(KLBL[o.kind]||o.kind)+(o.detail?': '+String(o.detail).replace(/``/g,'״'):'')+' · תתבטל',ls:[],here};
  return{g:1,red:false,why:o?'חלון':'פנוי/ה בשעה הזו',ls:[],here}}

/* ---------- שמירה ---------- */
const active=D=>!!(D&&D.applied_at&&!D.reverted_at);
/* ביטול פעולה / שחזור: צילום של הטיוטה לפני כל שינוי */
function snap(){const p=P();p.undo=p.undo||[];p.undo.push(JSON.stringify(p.draft.slots));if(p.undo.length>80)p.undo.shift();p.redo=[]}
function restoreSlots(json){const p=P(),D=p.draft;D.slots=JSON.parse(json);p.seq=Math.max(p.seq,...D.slots.map(s=>s.k+1),1);p.pick=null;p.confirm=null;touch()}
function undo(){const p=P();if(!p.undo||!p.undo.length)return;(p.redo=p.redo||[]).push(JSON.stringify(p.draft.slots));restoreSlots(p.undo.pop());toast('הפעולה האחרונה בוטלה');render()}
function redo(){const p=P();if(!p.redo||!p.redo.length)return;p.undo.push(JSON.stringify(p.draft.slots));restoreSlots(p.redo.pop());toast('הפעולה שוחזרה');render()}
function touch(){const D=P().draft;D.v=(D.v||0)+1;D.dirty=true;clearTimeout(saveT);saveT=setTimeout(save,700)}
async function save(){const D=P().draft;if(!D||!D.dirty||active(D))return;D.dirty=false;D.saving=true;
  const slots=D.slots.map(({_x,...s})=>s);
  try{await rpc('milui_draft_save',{p_phone:S.phone,p_id:D.id,p_name:D.name,p_slots:slots});D.saving=false;D.savedAt=Date.now();const el=document.getElementById('pSaved');if(el)el.textContent='נשמר ✓'}
  catch(e){D.dirty=true;D.saving=false;handleErr(e)}}
async function loadList(){P().list=await rpc('milui_drafts_list',{p_phone:S.phone})||[]}
async function openDraft(id){const r=await rpc('milui_draft_get',{p_phone:S.phone,p_id:id});if(!r){toast('הטיוטה לא נמצאה');return}
  let seq=1;const slots=(r.slots||[]).map(s=>({k:seq++,id:s.id||null,tid:s.tid==null?null:+s.tid,day:+s.day,hour:+s.hour,kind:s.kind||'שיעור',subject:s.subject||'',classes:s.classes||[],detail:s.detail||'',room:s.room||null}));
  Object.assign(P(),{draft:{id:r.id,name:r.name,slots,v:1,applied_at:r.applied_at,applied_by:r.applied_by,reverted_at:r.reverted_at,reverted_by:r.reverted_by,can_revert:!!r.can_revert,created_at:r.created_at},seq,cell:null,pick:null,confirm:null,list_:null,undo:[],redo:[]});
  const first=(S.data.classes||[])[0];if(!P().cls&&first)P().cls=first.name}
async function newDraft(name){let seq=1;const slots=S.data.slots.map(s=>({k:seq++,id:s.id,tid:s.tid,day:s.day,hour:s.hour,kind:s.kind,subject:s.subject||'',classes:[...s.classes],detail:s.detail||''}));
  const id=await rpc('milui_draft_save',{p_phone:S.phone,p_id:null,p_name:name||'שינוי מערכת',p_slots:slots});await openDraft(id)}

/* ---------- פעולות על הטיוטה ---------- */
function assign(k,tid){const D=P().draft,L=D.slots.find(s=>s.k===k);if(!L)return;snap();
  const st=status(tid,L.day,L.hour,k);const notes=[];
  for(const o of st.here){if(isL(o)){o.tid=null;notes.push(o.classes.map(cls).join(', ')+' נשאר/ה בלי מורה')}else{D.slots=D.slots.filter(x=>x.k!==o.k);notes.push((KLBL[o.kind]||o.kind)+' של '+tshort(tid)+' בוטל/ה')}}
  L.tid=tid;touch();toast(tshort(tid)+' שובץ/ה'+(notes.length?'. '+notes.join('. '):''))}
function clearTeacher(k){const L=P().draft.slots.find(s=>s.k===k);if(L){snap();L.tid=null;touch();toast('השיעור נשאר בלי מורה (חוסר)')}}
function removeLesson(k){const D=P().draft;snap();D.slots=D.slots.filter(s=>s.k!==k);touch();toast('השיעור הוסר מהטיוטה')}
function addLesson(c,d,h,subject){const D=P().draft;snap();const s={k:P().seq++,id:null,tid:null,day:d,hour:h,kind:'שיעור',subject:subject||'',classes:[c],detail:''};D.slots.push(s);touch();return s}
function freeTeacher(tid){const D=P().draft;snap();let n=0;D.slots=D.slots.filter(s=>{if(s.tid!==tid)return true;if(isL(s)){s.tid=null;n++;return true}return false});touch();toast(n+' שיעורים של '+tshort(tid)+' נשארו בלי מורה. עכשיו משבצים להם מחליפים')}

/* ---------- תצוגה ---------- */
function view(){const p=P();
  if(!p.draft)return viewList();
  const D=p.draft,ix=idx(),ch=changes(),ro=active(D);
  const st=ro?'פעילה: הכלי עובד לפי הטיוטה הזו מ־'+short(D.applied_at.slice(0,10))+(D.applied_by?' ('+esc(D.applied_by)+')':''):
    D.reverted_at?'ההפעלה בוטלה ב־'+short(D.reverted_at.slice(0,10))+'. אפשר לתקן ולהפעיל שוב':'טיוטה. שום דבר לא משתנה בכלי עד שלוחצים "הפעלה"';
  const U=p.undo||[],R=p.redo||[];
  let h='<header class="card topbar"><div style="flex:1 1 280px"><div class="muted small">בניית מערכת · '+st+'</div>'+
    (ro?'<h1>'+esc(D.name)+'</h1>':'<input type="text" data-act="p_name" value="'+esc(D.name)+'" aria-label="שם הטיוטה" style="font-size:22px;font-weight:700;max-width:520px">')+
    '<div class="muted small" id="pSaved" aria-live="polite">'+(ro?'':D.saving?'שומר…':'נשמר ✓')+'</div></div>'+
    '<div class="chips">'+(ro?'':'<button class="btn sec sm" data-act="p_undo"'+(U.length?'':' disabled')+' title="Ctrl+Z" aria-label="ביטול פעולה">↶ ביטול פעולה</button><button class="btn sec sm" data-act="p_redo"'+(R.length?'':' disabled')+' title="Ctrl+Y" aria-label="שחזור פעולה">↷ שחזור</button><button class="btn ok" data-act="p_apply">'+(D.reverted_at?'הפעלה מחדש':'הפעלה')+'</button>')+
    (ro&&D.can_revert?'<button class="btn sm" style="background:var(--red)" data-act="p_revert">ביטול ההפעלה</button>':'')+'<button class="btn sec sm" data-act="p_print">פריסת יום (PDF)</button><button class="btn sec sm" data-act="p_back">כל הטיוטות</button></div></header>'+
    (ro&&!D.can_revert?'<div class="pwarn">אחרי הטיוטה הזו הופעלה טיוטה חדשה יותר. כדי לבטל את זו, קודם מבטלים את החדשה.</div>':'')+
    (p.revertAsk?revertPanel(D):'');
  h+='<section class="kpis pkpis">'+
    pk('k-red','חוסרים','בלי מורה או שהמורה נעדר/ת',ix.gaps.length,'gaps')+pk('k-orange','התנגשויות','מורה בשני מקומות',ix.confl.length,'confl')+pk('k-blue','שינויים','לעומת המערכת היום',ch.length,'changes')+'</section>';
  if(p.list_)h+=listPanel(p.list_,ix,ch);
  h+='<section class="card" style="padding:16px 20px;display:flex;flex-direction:column;gap:14px"><div class="pills" role="group" aria-label="תצוגה">'+
    [['class','לפי כיתה'],['teacher','לפי מורה']].map(([k,l])=>'<button type="button" data-act="p_mode" data-v="'+k+'" aria-pressed="'+(p.mode===k)+'">'+l+'</button>').join('')+'</div>'+
    (p.mode==='class'?classView(ix,ro):teacherView(ix,ro))+'</section>';
  if(p.cell)h+=cellPanel(ix,ro);
  if(p.applyAsk)h+=applyPanel(ix,ch);
  if(p.print!=null)h+=printView(ix,p.print);
  return h}
function pk(c,t,sub,n,k){return '<button type="button" class="kpi '+c+'" data-act="p_kpi" data-k="'+k+'" aria-pressed="'+(P().list_===k)+'"><div><b>'+t+'</b><span>'+sub+'</span><span class="go">'+(P().list_===k?'סגירה ↑':'הצג ←')+'</span></div><span class="n">'+n+'</span></button>'}
function viewList(){const p=P(),L=p.list;
  let h='<header class="card topbar"><div><h1>בניית מערכת</h1><div class="muted">משנים את מערכת השעות בטיוטה: מזיזים מורים, רואים מי פנוי, ואיפה נוצרו חוסרים. רק כשהכול מסתדר לוחצים "הפעלה", והכלי עובר לעבוד לפי המערכת החדשה.</div></div></header>';
  h+='<section class="card box"><h2>טיוטה חדשה</h2><div class="muted small">מתחילה כהעתק של המערכת שבכלי היום.</div><form id="pNew" style="display:flex;gap:10px;flex-wrap:wrap"><input type="text" name="name" placeholder="למשל: נירית במקום רעות" style="flex:1 1 260px" aria-label="שם הטיוטה"><button class="btn" type="submit">'+ICON.plus+'יצירת טיוטה</button></form></section>';
  if(L==null)return h+'<div class="loading">טוען טיוטות…</div>';
  h+='<section class="card box"><h2>טיוטות</h2>'+(L.length?L.map(d=>{const on=d.applied_at&&!d.reverted_at;return '<div class="item '+(on?'s-assigned':d.reverted_at?'s-open':'s-asking')+'"><div class="t"><b>'+esc(d.name)+'</b><span class="tag '+(on?'assigned':d.reverted_at?'open':'asking')+'">'+(on?'פעילה מ־'+short(d.applied_at.slice(0,10)):d.reverted_at?'ההפעלה בוטלה '+short(d.reverted_at.slice(0,10)):'טיוטה')+'</span></div><div class="small muted">עודכנה '+short(d.updated_at.slice(0,10))+(d.updated_by?' · '+esc(d.updated_by):'')+'</div><div class="chips"><button class="btn sm" data-act="p_open" data-id="'+d.id+'">'+(on?'צפייה':'המשך עבודה')+'</button>'+(d.can_revert?'<button class="btn sm" style="background:var(--red)" data-act="p_revertl" data-id="'+d.id+'">ביטול ההפעלה</button>':'')+(on?'':'<button class="btn sec sm" data-act="p_del" data-id="'+d.id+'">מחיקה</button>')+'</div></div>'}).join(''):'<div class="empty">עוד אין טיוטות.</div>')+'</section>';
  return h}
function listPanel(k,ix,ch){
  if(k==='gaps')return '<section class="card box" id="pList"><h2>חוסרים: שיעורים שצריך לטפל בהם</h2>'+(ix.gaps.length?'<div class="muted small">שיעורים בלי מורה, ושיעורים של מורים בהיעדרות ממושכת. לחיצה פותחת את השעה במערכת של הכיתה.</div>'+ix.gaps.map(s=>'<button type="button" class="item s-open" style="border:0;text-align:right;cursor:pointer" data-act="p_goto" data-c="'+esc(s.classes[0]||'')+'" data-d="'+s.day+'" data-h="'+s.hour+'"><div class="t"><b>'+esc(s.classes.map(cls).join(', '))+' · יום '+dayName(s.day)+' · שעה '+s.hour+'</b><span class="tag open">'+(s.tid==null?'חסר מורה':esc(tshort(s.tid))+' נעדר/ת')+'</span></div><div class="small">'+esc(s.subject||'שיעור')+(s.tid!=null?' · '+esc(absTxt(longAbs()[s.tid])):'')+'</div></button>').join(''):'<div class="empty">אין חוסרים. כל השיעורים מאוישים.</div>')+'</section>';
  if(k==='confl')return '<section class="card box" id="pList"><h2>התנגשויות: מורה בשני מקומות באותה שעה</h2>'+(ix.confl.length?ix.confl.map(ls=>{const s=ls[0];return '<div class="item s-asking"><div class="t"><b>'+esc(tn(s.tid))+' · יום '+dayName(s.day)+' · שעה '+s.hour+'</b></div><div class="chips">'+ls.map(x=>'<button class="btn sec xs" data-act="p_goto" data-c="'+esc(x.classes[0]||'')+'" data-d="'+x.day+'" data-h="'+x.hour+'">'+esc((x.subject||'')+' · '+x.classes.map(cls).join(', '))+'</button>').join('')+'</div></div>'}).join(''):'<div class="empty">אין התנגשויות.</div>')+'</section>';
  return '<section class="card box" id="pList"><div style="display:flex;justify-content:space-between;flex-wrap:wrap;gap:10px;align-items:center"><h2>השינויים לעומת המערכת היום</h2>'+(ch.length?'<button class="btn sec sm" data-act="p_copych">העתקת הרשימה (לתלמ"ש)</button>':'')+'</div>'+
    (ch.length?'<ul style="margin:0;padding-inline-start:20px;display:flex;flex-direction:column;gap:6px">'+ch.map(c=>'<li>'+esc(changeTxt(c))+'</li>').join('')+'</ul>':'<div class="empty">עוד לא שינית כלום.</div>')+'</section>'}
function grid(head,cellFn){let g='<div class="tablewrap"><table class="pgrid"><thead><tr><th style="width:56px">שעה</th>'+PD.map(d=>'<th>'+dayName(d)+'</th>').join('')+'</tr></thead><tbody>';
  for(let h=1;h<=MAXH;h++)g+='<tr><th>'+h+'</th>'+PD.map(d=>cellFn(d,h)).join('')+'</tr>';return g+'</tbody></table></div>'}
function classView(ix,ro){const p=P(),C=S.data.classes||[];
  const gapsBy={};ix.gaps.forEach(s=>s.classes.forEach(c=>gapsBy[c]=(gapsBy[c]||0)+1));
  let h='<div class="pills" role="group" aria-label="כיתה">'+C.map(c=>'<button type="button" data-act="p_cls" data-c="'+esc(c.name)+'" aria-pressed="'+(p.cls===c.name)+'">'+esc(cls(c.name))+(gapsBy[c.name]?' <span class="pbad">'+gapsBy[c.name]+'</span>':'')+'</button>').join('')+'</div>';
  const live={};S.data.slots.forEach(s=>live[s.id]=s);
  h+='<div class="muted small">לחיצה על שעה פותחת אותה: מי מלמד, מי יכול להיכנס, והחלפה. <span class="pkey pk-gap">חסר מורה</span> <span class="pkey pk-ch">שונה מהיום</span> <span class="pkey pk-bad">מורה לא מתאים</span></div>';
  h+=grid(null,(d,h)=>{const ls=ix.byC[p.cls+'|'+d+'|'+h]||[];
    const gap=ls.some(s=>s.tid==null),bad=ls.some(s=>s.tid!=null&&status(s.tid,d,h,s.k).red),chg=ls.some(s=>!s.id||!live[s.id]||live[s.id].tid!==s.tid||(live[s.id].subject||'')!==(s.subject||''));
    const liveHad=S.data.slots.some(s=>isL(s)&&s.day===d&&s.hour===h&&s.classes.includes(p.cls));
    const cl=gap||bad?'pc pc-red':chg||(!ls.length&&liveHad)?'pc pc-ch':ls.length?'pc':'pc pc-empty';
    return '<td class="'+cl+'"><button type="button" data-act="p_cell" data-c="'+esc(p.cls)+'" data-d="'+d+'" data-h="'+h+'" aria-label="'+esc(cellLbl(p.cls,d,h))+'">'+
      (ls.length?ls.map(s=>'<span class="pl"><b>'+esc(s.subject||'שיעור')+'</b><span>'+(s.tid?(longAbs()[s.tid]?'<em>'+esc(tshort(s.tid))+' · נעדר/ת</em>':esc(tshort(s.tid))):'<em>חסר מורה</em>')+'</span></span>').join(''):(liveHad?'<span class="muted small">בוטל</span>':''))+'</button></td>'});
  return h}
function teacherView(ix,ro){const p=P();
  const list=matchTeachers(p.tq||'',true).slice(0,p.tq?12:0);
  let h='<div class="combo" style="max-width:520px"><div class="field"><input type="text" id="pTq" data-act="p_tq" value="'+esc(p.tq||'')+'" placeholder="חיפוש מורה לפי שם" autocomplete="off" aria-label="חיפוש מורה"></div>'+
    (list.length?'<div class="pop" style="position:static;margin-top:6px">'+list.map(t=>'<button type="button" class="opt" data-act="p_tid" data-tid="'+t.id+'"><span class="av" style="background:'+AVC[t.id%AVC.length]+'">'+esc(initials(t.name))+'</span><span class="tx"><b>'+hl(t.name,p.tq)+'</b>'+(t.is_external?'<span>ממלא/ת מקום מבחוץ</span>':t.kind==='sub'?'<span>ממלא/ת מקום</span>':'')+'</span></button>').join('')+'</div>':'')+'</div>';
  /* ממלאי מקום (מבחוץ, או מהצוות שסומנו במסך "מורים") שיש להם שיעורים קבועים במערכת: קיצור לפריסה השבועית שלהם */
  const cnt={};P().draft.slots.forEach(s=>{if(isL(s)&&s.tid!=null)cnt[s.tid]=(cnt[s.tid]||0)+1});
  const ext=S.data.teachers.filter(t=>(t.is_external||t.kind==='sub')&&cnt[t.id]).sort((a,b)=>a.name.localeCompare(b.name,'he'));
  if(ext.length)h+='<div class="pills" role="group" aria-label="ממלאי מקום"><span class="small muted" style="align-self:center">ממלאי מקום:</span>'+ext.map(t=>'<button type="button" data-act="p_tid" data-tid="'+t.id+'" aria-pressed="'+(p.tid===t.id)+'">'+esc(t.name)+' · '+cnt[t.id]+'</button>').join('')+'</div>';
  if(!p.tid)return h+'<div class="empty">בחרו מורה כדי לראות את המערכת שלו/ה.</div>';
  const mine=P().draft.slots.filter(s=>s.tid===p.tid),nL=mine.filter(isL).length,la=longAbs()[p.tid];
  if(la&&nL)h+='<div class="pwarn">'+esc(tn(p.tid))+' '+esc(absTxt(la))+'. השיעורים שלו/ה מסומנים באדום עד שמשבצים להם מחליפים, או לוחצים "פינוי כל השיעורים" ומשבצים אחד אחד.</div>';
  h+='<div style="display:flex;justify-content:space-between;flex-wrap:wrap;gap:10px;align-items:center"><h2>'+esc(tn(p.tid))+' · '+nL+' שיעורים</h2>'+(ro||!nL?'':'<button class="btn sec sm" data-act="p_free" data-tid="'+p.tid+'">פינוי כל השיעורים (חופשה, מילואים)</button>')+'</div>';
  h+=grid(null,(d,hh)=>{const here=(ix.byT[p.tid+'|'+d+'|'+hh]||[]),ls=here.filter(isL);
    if(!here.length)return '<td class="pc pc-empty"></td>';
    const red=ls.length>1||(la&&ls.length);
    return '<td class="'+(red?'pc pc-red':'pc')+'">'+here.map(s=>isL(s)?'<button type="button" data-act="p_goto" data-c="'+esc(s.classes[0]||'')+'" data-d="'+d+'" data-h="'+hh+'" aria-label="'+esc(cellLbl(s.classes[0]||'',d,hh))+'"><span class="pl"><b>'+esc(s.subject||'שיעור')+'</b><span>'+esc(s.classes.map(cls).join(', '))+'</span></span></button>':'<span class="pl pk-other"><span>'+esc(KLBL[s.kind]||s.kind)+'</span></span>').join('')+'</td>'});
  return h}
function cellPanel(ix,ro){const p=P(),{c,d,h}=p.cell,ls=ix.byC[c+'|'+d+'|'+h]||[];
  let b='<div class="overlay" data-act="p_close"><div class="modal wide" role="dialog" aria-modal="true" aria-labelledby="pCellH"><div class="mhead" id="pCellH">'+esc(cellLbl(c,d,h))+'</div><div class="mbody">';
  const liveLs=S.data.slots.filter(s=>isL(s)&&s.day===d&&s.hour===h&&s.classes.includes(c));
  if(liveLs.length)b+='<div class="small muted">במערכת היום: '+esc(liveLs.map(s=>(s.subject||'שיעור')+' · '+tn(s.tid)).join(' + '))+'</div>';
  if(!ls.length)b+='<div class="empty">אין שיעור בשעה הזו בטיוטה.</div>';
  for(const s of ls){const st=s.tid!=null?status(s.tid,d,h,s.k):null;
    b+='<div class="item '+(s.tid==null||st.red?'s-open':'s-assigned')+'"><div class="t"><b>'+esc(s.subject||'שיעור')+(s.classes.length>1?' · '+esc(s.classes.map(cls).join(' + ')):'')+'</b><span class="tag '+(s.tid==null?'open':st.red?'open':'assigned')+'">'+(s.tid==null?'חסר מורה':esc(tn(s.tid)))+'</span></div>'+
      (st&&st.red?'<div class="pwarn">⚠ '+esc(tshort(s.tid)+': '+st.why)+'</div>':'')+
      (ro?'':'<div class="chips"><button class="btn sm" data-act="p_pick" data-k="'+s.k+'">'+(s.tid==null?'שיבוץ מורה':'החלפת מורה')+'</button>'+(s.tid!=null?'<button class="btn sec xs" data-act="p_clear" data-k="'+s.k+'">הוצאת המורה</button>':'')+'<button class="btn sec xs" data-act="p_rm" data-k="'+s.k+'">ביטול השיעור</button></div>')+'</div>';
    if(p.pick===s.k&&!ro)b+=candList(s)}
  if(!ro)b+='<details><summary style="font-weight:600;cursor:pointer">＋ הוספת שיעור בשעה הזו</summary><form id="pAdd" style="display:flex;gap:10px;flex-wrap:wrap;margin-top:10px"><input type="text" name="subject" placeholder="מקצוע" style="flex:1 1 200px" aria-label="מקצוע"><button class="btn sm" type="submit">הוספה</button></form></details>';
  b+='</div><div class="mfoot"><button class="btn sec" data-act="p_x">סגירה</button></div></div></div>';
  return b}
function candList(L){const p=P(),q=p.q||'',ws=fold(q).split(' ').filter(Boolean);
  const all=S.data.teachers.filter(t=>t.id!==L.tid&&(!ws.length||ws.every(w=>fold(t.name).includes(w))));
  const rows=all.map(t=>({t,st:status(t.id,L.day,L.hour,L.k),knows:S.data.knows[t.id+'|'+(L.classes[0]||'')]})).sort((a,b)=>a.st.g-b.st.g||(b.knows?1:0)-(a.knows?1:0)||a.t.name.localeCompare(b.t.name,'he'));
  const G={1:'פנויים בשעה הזו',2:'בשעה פרטנית, שהייה או תפקיד (השעה תתבטל)',3:'מלמדים בשעה הזו: ייווצר חוסר',4:'לא בבית הספר ביום הזה',5:'בהיעדרות ממושכת'};
  let h='<div class="card" style="padding:14px;box-shadow:none;border:1.5px solid var(--line);display:flex;flex-direction:column;gap:10px"><b>מי ייכנס לשיעור?</b>'+
    '<input type="text" id="pQ" data-act="p_q" value="'+esc(q)+'" placeholder="הקלידו שם מורה" autocomplete="off" aria-label="חיפוש מורה">';
  if(p.confirm&&p.confirm.k===L.k){const t=p.confirm.tid,st=status(t,L.day,L.hour,L.k);
    h+='<div class="pwarn" role="alert"><b>'+esc(tn(t))+' לא מתאים/ה כאן.</b><br>'+esc(st.why)+(st.ls.length?'. אם משבצים, '+esc(st.ls.map(s=>s.classes.map(cls).join(', ')).join(' ו־'))+' תישאר בלי מורה.':'.')+'<div class="chips" style="margin-top:8px"><button class="btn xs" style="background:var(--red)" data-act="p_force" data-k="'+L.k+'" data-tid="'+t+'">לשבץ בכל זאת</button><button class="btn sec xs" data-act="p_nof">ביטול</button></div></div>'}
  let lastG=0,n=0,hid=0;const cap=ws.length?40:10;
  for(const r of rows){if(r.st.g!==lastG){if(hid)h+='<div class="small muted">ועוד '+hid+'. הקלידו שם כדי למצוא.</div>';hid=0;n=0;h+='<div class="ghead" style="'+(r.st.g>=3?'background:var(--red)':r.st.g===2?'background:var(--orange)':'')+'">'+G[r.st.g]+'</div>';lastG=r.st.g}
    if(n>=cap){hid++;continue}
    h+='<button type="button" class="cand" style="border:0;text-align:right;cursor:pointer'+(r.st.red?';outline:1.5px solid #f2b8b3':'')+'" data-act="p_as" data-k="'+L.k+'" data-tid="'+r.t.id+'"><span class="who"><b'+(r.st.red?' style="color:var(--red)"':'')+'>'+esc(r.t.name)+(r.knows?' <span class="star">'+ICON.star+'</span>':'')+'</b><span class="small muted">'+esc(r.st.why)+'</span></span></button>';n++}
  if(hid)h+='<div class="small muted">ועוד '+hid+'. הקלידו שם כדי למצוא.</div>';
  if(!rows.length)h+='<div class="empty">לא נמצא מורה בשם הזה.</div>';
  return h+'<div class="small muted">⭐ = כבר מלמד/ת בכיתה הזו</div></div>'}
function revertPanel(D){
  return '<div class="overlay" data-act="p_close"><div class="modal" role="dialog" aria-modal="true" aria-labelledby="pRvH"><div class="mhead" id="pRvH">ביטול ההפעלה: '+esc(D.name)+'</div><div class="mbody">'+
    '<div>המערכת בכלי תחזור בדיוק למה שהייתה לפני שהפעלת את הטיוטה הזו. שיבוצים עתידיים שנמחקו בהפעלה יחזרו. מילויי מקום שכבר עברו נשארים.</div>'+
    '<div class="small muted">הטיוטה עצמה נשמרת, ואפשר לתקן אותה ולהפעיל שוב.</div></div>'+
    '<div class="mfoot"><button class="btn" style="background:var(--red)" data-act="p_revertok">ביטול ההפעלה</button><button class="btn sec" data-act="p_x3">השארה כמו שזה</button></div></div></div>'}
/* פריסת יום: כל הכיתות וכל המורים של יום אחד, להדפסה או לשמירה כ-PDF */
function printView(ix,d){const D=P().draft,C=S.data.classes||[],la=longAbs();
  const hrs=[];for(let h=1;h<=MAXH;h++)if(D.slots.some(s=>s.day===d&&s.hour===h))hrs.push(h);
  const tcell=s=>s.tid==null?'<span class="pp-red">חסר מורה</span>':(la[s.tid]||status(s.tid,s.day,s.hour,s.k).ls.length?'<span class="pp-red">'+esc(tshort(s.tid))+(la[s.tid]?' (נעדר/ת)':' (כפול)')+'</span>':esc(tshort(s.tid)));
  let h='<div class="pp-wrap" id="pPrint" role="dialog" aria-modal="true" aria-labelledby="ppH"><div class="pp-bar noprint"><b id="ppH">פריסת יום</b><div class="pills" role="group" aria-label="יום">'+
    PD.map(x=>'<button type="button" data-act="p_pday" data-d="'+x+'" aria-pressed="'+(x===d)+'">'+dayName(x)+'</button>').join('')+'</div>'+
    '<button class="btn sm" data-act="p_pgo">הדפסה / שמירה כ־PDF</button><button class="btn sec sm" data-act="p_px">סגירה</button></div>';
  h+='<div class="pp-page"><div class="pp-head"><b>מערכת יום '+dayName(d)+'</b> · '+esc(D.name)+(active(D)?' (פעילה)':' (טיוטה)')+' · הופק '+short(today())+'<span class="pp-legend"><span class="pp-red">אדום</span> = חסר מורה / מורה נעדר / מורה בשני מקומות</span></div>';
  /* לפי כיתה: עד 9 כיתות בכל טבלה */
  for(let i=0;i<C.length;i+=9){const part=C.slice(i,i+9);
    h+='<table class="pp-t"><thead><tr><th class="pp-h">שעה</th>'+part.map(c=>'<th>'+esc(cls(c.name))+'</th>').join('')+'</tr></thead><tbody>'+
      hrs.map(hh=>'<tr><th class="pp-h">'+hh+'</th>'+part.map(c=>{const ls=ix.byC[c.name+'|'+d+'|'+hh]||[];
        return '<td>'+ls.map(s=>'<div class="pp-l"><b>'+esc(s.subject||'שיעור')+'</b>'+tcell(s)+'</div>').join('')+'</td>'}).join('')+'</tr>').join('')+'</tbody></table>'}
  /* לפי מורה */
  const tids=[...new Set(D.slots.filter(s=>s.day===d&&s.tid!=null).map(s=>s.tid))].sort((a,b)=>tn(a).localeCompare(tn(b),'he'));
  h+='<div class="pp-head pp-break"><b>מורים ביום '+dayName(d)+'</b> · '+tids.length+' מורים</div><table class="pp-t pp-tt"><thead><tr><th class="pp-n">מורה</th>'+hrs.map(x=>'<th>'+x+'</th>').join('')+'</tr></thead><tbody>'+
    tids.map(t=>'<tr><th class="pp-n">'+(la[t]?'<span class="pp-red">'+esc(tn(t))+' · נעדר/ת</span>':esc(tn(t)))+'</th>'+hrs.map(hh=>{const here=ix.byT[t+'|'+d+'|'+hh]||[],ls=here.filter(isL);
      return '<td'+(ls.length>1?' class="pp-bad"':'')+'>'+here.map(s=>isL(s)?'<div class="pp-l"><b>'+esc(s.classes.map(cls).join(', '))+'</b><span>'+esc(s.subject||'')+'</span></div>':'<div class="pp-o">'+esc(KLBL[s.kind]||s.kind)+'</div>').join('')+'</td>'}).join('')+'</tr>').join('')+'</tbody></table>';
  return h+'</div></div>'}
function applyPanel(ix,ch){
  return '<div class="overlay" data-act="p_close"><div class="modal" role="dialog" aria-modal="true" aria-labelledby="pApH"><div class="mhead" id="pApH">הפעלת המערכת החדשה</div><div class="mbody">'+
    '<div>'+ch.length+' שינויים ייכנסו לכלי מעכשיו. מילויי מקום שכבר עברו נשמרים כמו שהם. שיבוצים עתידיים לשיעורים שהשתנו יימחקו, ויופיעו שוב בלוח אם עדיין צריך מחליף.</div>'+
    (()=>{const no=ix.gaps.filter(s=>s.tid==null).length,ab=ix.gaps.length-no;return (no?'<div class="pwarn">⚠ יש עוד '+no+' שיעורים בלי מורה. אם מפעילים עכשיו, הם לא יופיעו במערכת בכלי.</div>':'')+(ab?'<div class="pwarn">⚠ '+ab+' שיעורים עדיין של מורים בהיעדרות ממושכת. אחרי ההפעלה הם יופיעו כל יום בלוח כשיעורים פתוחים.</div>':'')})()+
    (ix.confl.length?'<div class="pwarn">⚠ יש '+ix.confl.length+' התנגשויות (מורה בשני מקומות).</div>':'')+
    '<div class="small muted">אם משהו לא מסתדר, אפשר לבטל את ההפעלה בכפתור "ביטול ההפעלה", והמערכת תחזור למה שהייתה. את אותם שינויים צריך להזין גם בתלמ"ש. רשימה מוכנה להעתקה נמצאת באריח "שינויים".</div></div>'+
    '<div class="mfoot"><button class="btn ok" data-act="p_applyok">הפעלה</button><button class="btn sec" data-act="p_x2">ביטול</button></div></div></div>'}

/* ---------- אירועים ---------- */
async function click(a,b,e){const p=P();
  switch(a){
   case 'p_open':await guard(()=>openDraft(+b.dataset.id));break;
   case 'p_del':{if(!confirm('למחוק את הטיוטה? אי אפשר לשחזר.'))break;await guard(async()=>{await rpc('milui_draft_delete',{p_phone:S.phone,p_id:+b.dataset.id});await loadList()});toast('הטיוטה נמחקה');break}
   case 'p_back':await save();p.draft=null;await guard(loadList);break;
   case 'p_mode':p.mode=b.dataset.v;render();break;
   case 'p_cls':p.cls=b.dataset.c;render();break;
   case 'p_tid':p.tid=+b.dataset.tid;p.tq='';render();break;
   case 'p_kpi':p.list_=p.list_===b.dataset.k?null:b.dataset.k;render();if(p.list_)setTimeout(()=>document.getElementById('pList')?.scrollIntoView({behavior:'smooth',block:'start'}),30);break;
   case 'p_cell':p.cell={c:b.dataset.c,d:+b.dataset.d,h:+b.dataset.h};p.pick=null;p.confirm=null;p.q='';render();break;
   case 'p_goto':p.mode='class';p.cls=b.dataset.c;p.cell={c:b.dataset.c,d:+b.dataset.d,h:+b.dataset.h};p.pick=null;p.confirm=null;p.q='';render();break;
   case 'p_close':if(e.target!==b)break;p.cell=null;p.applyAsk=false;p.revertAsk=false;render();break;
   case 'p_x':p.cell=null;render();break;
   case 'p_x2':p.applyAsk=false;render();break;
   case 'p_pick':{const k=+b.dataset.k;p.pick=p.pick===k?null:k;p.confirm=null;p.q='';render();document.getElementById('pQ')?.focus();break}
   case 'p_as':{const k=+b.dataset.k,tid=+b.dataset.tid,L=p.draft.slots.find(s=>s.k===k);if(!L)break;
     if(status(tid,L.day,L.hour,k).red){p.confirm={k,tid};render();break}
     assign(k,tid);p.pick=null;p.confirm=null;render();break}
   case 'p_force':assign(+b.dataset.k,+b.dataset.tid);p.pick=null;p.confirm=null;render();break;
   case 'p_nof':p.confirm=null;render();break;
   case 'p_clear':clearTeacher(+b.dataset.k);render();break;
   case 'p_rm':removeLesson(+b.dataset.k);render();break;
   case 'p_free':{const tid=+b.dataset.tid;if(!confirm('להוציא את '+tn(tid)+' מכל השיעורים בטיוטה? השיעורים יישארו כחוסרים לשיבוץ.'))break;freeTeacher(tid);p.list_='gaps';render();break}
   case 'p_copych':{const t=changes().map(changeTxt).join('\n');try{await navigator.clipboard.writeText('שינויים במערכת: '+p.draft.name+'\n'+t);toast('הרשימה הועתקה')}catch(x){toast('לא הצלחתי להעתיק')}break}
   case 'p_apply':await save();p.applyAsk=true;render();break;
   case 'p_print':{const dw=new Date().getDay();p.print=dw<=5?dw:0;render();break}
   case 'p_pday':p.print=+b.dataset.d;render();break;
   case 'p_px':p.print=null;render();break;
   case 'p_pgo':window.print();break;
   case 'p_undo':undo();break;
   case 'p_redo':redo();break;
   case 'p_revert':p.revertAsk=true;render();break;
   case 'p_x3':p.revertAsk=false;render();break;
   case 'p_revertl':await guard(()=>openDraft(+b.dataset.id));p.revertAsk=true;render();break;
   case 'p_revertok':{p.revertAsk=false;await guard(async()=>{const r=await rpc('milui_draft_revert',{p_phone:S.phone,p_id:p.draft.id});await load(true);await openDraft(p.draft.id);
       toast('ההפעלה בוטלה. המערכת חזרה למה שהייתה ('+(r.restored||0)+' שיעורים חזרו)')});break}
   case 'p_applyok':{p.applyAsk=false;await guard(async()=>{await save();const r=await rpc('milui_draft_apply',{p_phone:S.phone,p_id:p.draft.id});await load(true);await openDraft(p.draft.id);
       toast('המערכת החדשה פעילה בכלי ('+(r.added||0)+' שיעורים חדשים, '+(r.removed||0)+' הוחלפו)')});break}
  }}
async function guard(fn){if(S.busy)return;S.busy=true;try{await fn()}catch(e){if(/draft_locked/.test(e.message))toast('הטיוטה פעילה. כדי לשנות אותה, קודם מבטלים את ההפעלה');else if(/not_latest/.test(e.message))toast('קודם מבטלים את הטיוטה שהופעלה אחריה');else if(/not_revertable|revert_missing/.test(e.message))toast('את ההפעלה הזו אי אפשר לבטל מכאן. פנו לאריאל');else handleErr(e)}finally{S.busy=false;render()}}
function input(a,t){const p=P();
  if(a==='p_name'){p.draft.name=t.value;touch();return}
  if(a==='p_q'||a==='p_tq'){if(a==='p_q')p.q=t.value;else p.tq=t.value;const id=t.id,pos=t.selectionStart;render();const el=document.getElementById(id);if(el){el.focus();try{el.setSelectionRange(pos,pos)}catch(x){}}}}
async function submit(f){const p=P();
  if(f.id==='pNew'){const name=(new FormData(f).get('name')||'').trim()||'שינוי מערכת';await guard(()=>newDraft(name));toast('הטיוטה נוצרה. שום דבר לא משתנה בכלי עד ההפעלה');return true}
  if(f.id==='pAdd'){const subj=(new FormData(f).get('subject')||'').trim();const {c,d,h}=p.cell;const s=addLesson(c,d,h,subj);p.pick=s.k;render();document.getElementById('pQ')?.focus();return true}
  return false}
async function enter(){const p=P();if(p.list==null&&!p.draft){try{await loadList()}catch(e){handleErr(e)}render()}}
function esc_(){const p=P();if(p.print!=null){p.print=null}else if(p.revertAsk){p.revertAsk=false}else if(p.confirm){p.confirm=null}else if(p.applyAsk){p.applyAsk=false}else if(p.cell){p.cell=null}else return false;render();return true}
/* Ctrl+Z / Ctrl+Y (לפי מיקום המקש, עובד גם במקלדת בעברית) */
document.addEventListener('keydown',e=>{if(S.view!=='plan'||!P().draft||active(P().draft))return;if(!(e.ctrlKey||e.metaKey))return;
  const t=e.target;if(t&&(t.tagName==='INPUT'||t.tagName==='TEXTAREA'))return;
  if(e.code==='KeyZ'&&!e.shiftKey){e.preventDefault();undo()}else if(e.code==='KeyY'||(e.code==='KeyZ'&&e.shiftKey)){e.preventDefault();redo()}});
window.PLAN={view,click,input,submit,enter,esc:esc_,flush:save};
})();
