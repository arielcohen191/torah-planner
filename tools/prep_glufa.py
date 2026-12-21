#!/usr/bin/env python3
"""הכנת גלופת וורד לכלי התעודות.
כל שדה מיזוג (MERGEFIELD) בגלופה הופך לטקסט {{שם_השדה}} באותו עיצוב, כדי שהכלי באתר ימלא אותו.
שימוש: python3 tools/prep_glufa.py <גלופה.docx> <שכבה: א..ו>
יוצא: teudot/glufot/<שכבה>.docx, ועדכון teudot/glufot/fields.json (רשימת השדות וההקשר של כל אחד בטבלה)."""
import sys, re, json, zipfile, copy, os
from lxml import etree
W='http://schemas.openxmlformats.org/wordprocessingml/2006/main'
q=lambda t:'{%s}%s'%(W,t)
src,grade=sys.argv[1],sys.argv[2]
here=os.path.dirname(os.path.abspath(__file__));out_dir=os.path.join(here,'..','teudot','glufot');os.makedirs(out_dir,exist_ok=True)
z=zipfile.ZipFile(src);xml=z.read('word/document.xml')
root=etree.fromstring(xml)
def text_of(el):return ''.join(t.text or '' for t in el.iter(q('t')))
fields=[]
for p in root.iter(q('p')):
    runs=[r for r in p.iter(q('r'))]
    state=None;grp=[];instr='';res_rpr=None;first_rpr=None
    for r in runs:
        fc=r.find(q('fldChar'))
        if fc is not None:
            t=fc.get(q('fldCharType'))
            if t=='begin' and state is None:state='instr';grp=[r];instr='';res_rpr=None;first_rpr=r.find(q('rPr'));continue
            if state and t=='separate':state='result';grp.append(r);continue
            if state and t=='end':
                grp.append(r)
                m=re.search(r'MERGEFIELD\s+"?([^"\\]+?)"?\s*(\\|$)',instr.strip())
                if m:
                    name=m.group(1).strip()
                    nr=etree.Element(q('r'))
                    rp=res_rpr if res_rpr is not None else first_rpr
                    if rp is not None:nr.append(copy.deepcopy(rp))
                    tt=etree.SubElement(nr,q('t'));tt.text='{{'+name+'}}';tt.set('{http://www.w3.org/XML/1998/namespace}space','preserve')
                    par=grp[0].getparent();par.insert(par.index(grp[0]),nr)
                    for g in grp:
                        if g.getparent() is not None:g.getparent().remove(g)
                    fields.append(name)
                state=None;grp=[];continue
        if state=='instr':
            grp.append(r);it=r.find(q('instrText'))
            if it is not None:instr+=it.text or ''
        elif state=='result':
            grp.append(r)
            if res_rpr is None and r.find(q('rPr')) is not None:res_rpr=r.find(q('rPr'))
# הקשר לכל שדה: הטקסט של התא הראשון בשורה, והטקסט של התא שבו השדה נמצא
ctx={}
for tc in root.iter(q('tc')):
    tx=text_of(tc)
    for name in re.findall(r'\{\{(.+?)\}\}',tx):
        tr=tc.getparent();first=tr.find(q('tc'))
        ctx.setdefault(name,{'row':re.sub(r'\{\{.+?\}\}','',text_of(first)).strip(),'cell':re.sub(r'\{\{.+?\}\}','',tx).strip()})
newxml=etree.tostring(root,xml_declaration=True,encoding='UTF-8',standalone=True)
dst=os.path.join(out_dir,{'א':'a','ב':'b','ג':'g','ד':'d','ה':'h','ו':'v'}[grade]+'.docx')
with zipfile.ZipFile(dst,'w',zipfile.ZIP_DEFLATED) as o:
    for i in z.infolist():
        o.writestr(i,newxml if i.filename=='word/document.xml' else z.read(i.filename))
fj=os.path.join(out_dir,'fields.json')
data=json.load(open(fj,encoding='utf-8')) if os.path.exists(fj) else {}
seen=[];[seen.append(f) for f in fields if f not in seen]
data[grade]=[{'f':f,**ctx.get(f,{'row':'','cell':''})} for f in seen]
json.dump(data,open(fj,'w',encoding='utf-8'),ensure_ascii=False,indent=1)
print(grade,len(seen),'fields ->',dst)
