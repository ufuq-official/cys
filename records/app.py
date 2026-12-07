import base64
import hmac
import os
import sqlite3
from contextlib import closing
from html import escape
from pathlib import Path
from urllib.parse import parse_qsl

ROOT = Path(os.environ.get("RECORDS_DIR", "data")).resolve()
REGIONS = dict(alanbar="الأنبار", babylon="بابل", balad="بلد", basrah="البصرة", dhiqar="ذي قار", duhok="دهوك", erbil="أربيل", karbalaa="كربلاء", kirkuk="كركوك", mesan="ميسان", muthana="المثنى", najaf="النجف", qadisiya="القادسية", salahaldeen="صلاح الدين", sulaymaniyah="السليمانية", wasit="واسط")
NAMES = ("p_first","p_father","p_grand")
LABELS = dict(zip(NAMES, ["الاسم","اسم الأب","اسم الجد"]))
LABELS.update(p_birth="المواليد",fam_no="رقم الأسرة",rc_no="رقم المركز",p_mother="اسم الأم",p_job="المهنة",p_salary="الراتب",p_work="العمل",seq_no="التسلسل",ss_br_nm="الفرع",p_relation="رمز القرابة")

def clean(v):
    return "" if v is None else str(v).replace("\x84","").strip()

def html(v):
    return escape(clean(v), quote=True)

def summary(row):
    name = " ".join(html(row[k]) for k in NAMES)
    raw = clean(row["p_birth"]).split(".")[0]
    year = raw[:4] if len(raw)>=4 and raw[:4].isdigit() and 1800<=int(raw[:4])<=2100 else "غير محدد"
    return f'<strong>{name or "اسم غير متاح"}</strong><small>المواليد · {year}</small>'

def button(action, label, fields):
    inputs = ''.join(f'<input type="hidden" name="{k}" value="{html(v)}">' for k,v in (dict(fields,action=action)).items())
    return f'<form method="post">{inputs}<button>{label}</button></form>'

def search(db, region, term, after):
    parts = term.split()
    if not 1 <= len(parts) <= 3:
        return "أدخل الاسم الأول، ويمكنك إضافة اسم الأب والجد."
    # Native files contain U+0084 padding. Prefix comparisons preserve index eligibility.
    conditions = ["rowid > ?"]
    args = [after]
    for col, part in zip(NAMES, parts):
        conditions.append(f"substr({col},1,length(?))=?")
        args.extend([part,part])
    rows = db.execute("SELECT rowid,* FROM person WHERE "+" AND ".join(conditions)+" ORDER BY rowid LIMIT 31",args).fetchall()
    cards = []
    for r in rows[:30]:
        fields = dict(region=region, record=r["rowid"])
        actions = button("family","عرض الأسرة",fields)+button("full","بحث شامل",fields)
        cards.append('<article>'+summary(r)+'<section>'+actions+'</section></article>')
    if len(rows)>30:
        cards.append(button("search","النتائج التالية",dict(region=region,name=term,after=rows[29]["rowid"])))
    return ''.join(cards) or "ماكو نتائج مطابقة."

def household(db, record, full):
    target=db.execute("SELECT * FROM person WHERE rowid=?",(record,)).fetchone()
    if target is None:
        return "السجل غير موجود."
    if all(clean(target[k]) for k in ("fam_no","rc_no")):
        rows=db.execute("SELECT * FROM person WHERE fam_no=? AND rc_no=? ORDER BY rowid",(target["fam_no"],target["rc_no"]))
        heading="الأسرة المسجّلة في نفس المركز"
    else:
        rows=[target]
        heading="بيانات ربط الأسرة غير مكتملة"
    cards=[]
    for r in rows:
        detail=""
        if full:
            fields=''.join(f'<dt>{html(LABELS.get(k,k))}</dt><dd>{html(r[k])}</dd>' for k in r.keys() if clean(r[k]))
            detail=f'<details><summary>كل الحقول المتاحة</summary><dl>{fields}</dl></details>'
        cards.append('<article>'+summary(r)+detail+'</article>')
    phones='<p>مصدر أرقام الموبايل غير متوفر.</p>' if full else ''
    return f'<h2>{heading}</h2>'+phones+''.join(cards)

TEMPLATE=Path(__file__).with_name("page.html").read_text()
def application(env,start):
    def reply(status,body,extra=()):
        start(status,[("Content-Type","text/html; charset=utf-8"),("Cache-Control","no-store"),("X-Content-Type-Options","nosniff"),("Referrer-Policy","no-referrer"),("Content-Security-Policy","default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'"),*extra])
        return [body.encode()]
    password=os.environ.get("RECORDS_PASSWORD","")
    if len(password)<16:
        return reply("503 Service Unavailable","يجب ضبط كلمة مرور المالك على الخادم.")
    expected="Basic "+base64.b64encode(("owner:"+password).encode()).decode()
    if not hmac.compare_digest(env.get("HTTP_AUTHORIZATION","").encode(),expected.encode()):
        return reply("401 Unauthorized","الدخول مخصص للمالك.",[("WWW-Authenticate",'Basic realm="Records", charset="UTF-8"')])
    if env.get("PATH_INFO")!="/":
        return reply("404 Not Found","الصفحة غير موجودة")
    args={}
    if env["REQUEST_METHOD"]=="POST":
        try:
            length=int(env.get("CONTENT_LENGTH") or 0)
            if not 0<=length<=4096: raise ValueError
            args=dict(parse_qsl(env["wsgi.input"].read(length).decode(),max_num_fields=8))
        except (UnicodeError,ValueError):
            return reply("400 Bad Request","طلب غير صالح")
    elif env["REQUEST_METHOD"]!="GET":
        return reply("405 Method Not Allowed","طلب غير صالح")
    available={k:v for k,v in REGIONS.items() if (ROOT/(k+".db")).is_file()}
    region=args.get("region",next(iter(available),""))
    term=args.get("name","").strip()
    result="اختر المحافظة واكتب الاسم للبحث." if available else "بانتظار ربط مجلد قواعد البيانات بالخادم."
    if args:
        if region not in available: return reply("400 Bad Request","محافظة غير متاحة")
        try:
            with closing(sqlite3.connect((ROOT/(region+".db")).as_uri()+"?mode=ro",uri=True)) as db:
                db.row_factory=sqlite3.Row
                if args.get("action")=="search":
                    result=search(db,region,term,int(args.get("after",0)))
                elif args.get("action") in ("family","full"):
                    result=household(db,int(args["record"]),args["action"]=="full")
                else: raise ValueError
        except (ValueError,KeyError,OverflowError):
            return reply("400 Bad Request","طلب غير صالح")
        except sqlite3.Error:
            return reply("503 Service Unavailable","تعذرت قراءة القاعدة.")
    options=''.join(f'<option value="{k}" {"selected" if k==region else ""}>{v}</option>' for k,v in available.items())
    page=TEMPLATE.replace("{{options}}",options).replace("{{term}}",html(term)).replace("{{results}}",result)
    return reply("200 OK",page)
