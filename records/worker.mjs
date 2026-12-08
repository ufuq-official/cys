// Set OWNER_EMAIL and OWNER_PASSWORD as Worker secrets. Bind a D1 database per region.
const regions = {alanbar:'الأنبار',babylon:'بابل',balad:'بلد',basrah:'البصرة',dhiqar:'ذي قار',duhok:'دهوك',erbil:'أربيل',karbalaa:'كربلاء',kirkuk:'كركوك',mesan:'ميسان',muthana:'المثنى',najaf:'النجف',qadisiya:'القادسية',salahaldeen:'صلاح الدين',sulaymaniyah:'السليمانية',wasit:'واسط'};
const escape = value => String(value ?? '').replaceAll('\u0084','').trim().replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const headers={'Content-Type':'text/html; charset=utf-8','Cache-Control':'no-store','Content-Security-Policy':"default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'",'Referrer-Policy':'no-referrer','X-Content-Type-Options':'nosniff'};
function page(title,body,status=200,extra={}) {
 return new Response(`<!doctype html><html lang="ar" dir="rtl"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>مرصد | ${title}</title><style>*{box-sizing:border-box}body{margin:0;background:#091623;color:#ecf7f6;font:17px/1.7 Rubik,Tahoma,Arial,sans-serif}main{width:min(800px,92%);margin:5vh auto}header{border-bottom:1px solid #325260;padding:15px 0;color:#84e2c3;font-weight:bold}section,article{background:#132938;border:1px solid #305261;border-radius:15px;padding:clamp(18px,4vw,35px);margin:16px 0}h1{font-size:clamp(28px,5vw,46px);margin:0 0 12px}input,select,button{font:inherit;border-radius:8px;padding:8px 14px}label{display:block;margin:14px 0}input,select{width:100%;color:inherit;background:#091b29;border:1px solid #507583}button{background:#90e8ce;color:#082821;border:0;cursor:pointer}form.inline{display:inline-block;margin:6px}dd{overflow-wrap:anywhere}p{color:#c1d8d7}</style><main><header>◈ مرصد</header><section><h1>${title}</h1>${body}</section></main></html>`,{status,headers:{...headers,...extra}});
}
const enc=new TextEncoder();
function hex(a){return Array.from(new Uint8Array(a),n=>n.toString(16).padStart(2,'0')).join('');}
async function key(env){return crypto.subtle.importKey('raw',enc.encode(env.OWNER_PASSWORD),{name:'HMAC',hash:'SHA-256'},false,['sign','verify']);}
async function session(env,request){
 const match=(request.headers.get('cookie')||'').match(/(?:^|;\s*)__Host-marsad=(\d{13})\.([0-9a-f]{64})(?:;|$)/);
 if(!match || Number(match[1])<=Date.now()) return false;
 return crypto.subtle.verify('HMAC',await key(env),Uint8Array.from(match[2].match(/../g),s=>parseInt(s,16)),enc.encode(env.OWNER_EMAIL+':'+match[1]));
}
function login(msg='',status=200){return page('دخول المالك',`<p>${msg}</p><form method="post" action="/login"><label>البريد الإلكتروني<input name="email" type="email" autocomplete="username" required></label><label>كلمة المرور<input name="password" type="password" autocomplete="current-password" required></label><button>دخول</button></form>`,status);}
function action(path,label,fields={}){return `<form class="inline" method="post" action="${path}">${Object.entries(fields).map(([k,v])=>`<input type="hidden" name="${k}" value="${escape(v)}">`).join('')}<button>${label}</button></form>`;}
async function handle(req,env){
 const url=new URL(req.url),path=url.pathname,post=req.method==='POST';
 if(!['GET','POST'].includes(req.method))return page('طلب غير مسموح','',405);
 if(post && req.headers.get('Origin')!==url.origin)return page('طلب غير صالح','',403);
 const configured=env.OWNER_EMAIL && env.OWNER_PASSWORD?.length>=16;
 if(path==='/login' && post){
 if(!configured)return login('تسجيل الدخول ينتظر إعداد حساب المالك.',503);
 const f=await req.formData(),digest=async v=>new Uint8Array(await crypto.subtle.digest('SHA-256',enc.encode(v)));
 const a=await digest(String(f.get('password'))),b=await digest(env.OWNER_PASSWORD);
 if(a.reduce((d,v,i)=>d|(v^b[i]),0)!==0 || String(f.get('email')).trim().toLowerCase()!==env.OWNER_EMAIL.trim().toLowerCase())return login('تحقق من البريد وكلمة المرور.',401);
 const expiry=String(Date.now()+3600000),sig=hex(await crypto.subtle.sign('HMAC',await key(env),enc.encode(env.OWNER_EMAIL+':'+expiry)));
 return redirect('__Host-marsad='+expiry+'.'+sig+'; Max-Age=3600');
 }
 if(!configured||!await session(env,req))return login('',path==='/'?200:401);
 if(path==='/logout' && post)return redirect('__Host-marsad=; Max-Age=0');
 const available=Object.keys(regions).filter(k=>env['DB_'+k.toUpperCase()]);
 const form=available.length?`<form action="/search" method="post"><label>المحافظة<select name="region">${available.map(k=>`<option value="${k}">${regions[k]}</option>`).join('')}</select></label><label>الاسم<input name="name" maxlength="100" required></label><button>بحث</button></form>`:'<p>بانتظار ربط قواعد المحافظات.</p>';
 if(path==='/')return page('بحث السجلات',form+action('/logout','تسجيل الخروج'));
 if(!post||!['/search','/family','/full'].includes(path))return page('الصفحة غير موجودة','',404);
 const f=await req.formData(),region=String(f.get('region'));if(!available.includes(region))return page('محافظة غير متاحة',form,400);
 const db=env['DB_'+region.toUpperCase()];let rows,more='';
 if(path==='/search'){
 const name=String(f.get('name')||'').trim(),parts=name.split(/\s+/);if(!name||name.length>100||parts.length>3)return page('أدخل اسماً من مقطع إلى ثلاثة',form,400);
 const cols=['p_first','p_father','p_grand'];const sql=parts.map((_,i)=>'substr('+cols[i]+',1,length(?))=?').join(' AND ');
 rows=(await db.prepare('SELECT rowid AS record,p_first,p_father,p_grand,p_birth FROM person WHERE rowid>? AND '+sql+' ORDER BY rowid LIMIT 31').bind(Number(f.get('after')||0),...parts.flatMap(p=>[p,p])).all()).results;
 if(rows.length===31){rows.pop();more=action('/search','الصفحة التالية',{region,name,after:rows.at(-1).record});}
 }else{
 const target=await db.prepare('SELECT rowid AS record,* FROM person WHERE rowid=?').bind(Number(f.get('record'))).first();
 if(!target)return page('السجل غير موجود',form,404);
 rows=target.rc_no?.trim() && target.fam_no?.trim()?(await db.prepare('SELECT rowid AS record,* FROM person WHERE rc_no=? AND fam_no=? ORDER BY rowid').bind(target.rc_no,target.fam_no).all()).results:[target];
 }
 const cards=rows.map(r=>`<article><b>${[r.p_first,r.p_father,r.p_grand].map(escape).join(' ')}</b><p>المواليد · ${escape(r.p_birth).match(/^(?:18|19|20)\d\d/)?.[0]||'غير محدد'}</p>${path==='/search'?action('/family','عرض الأسرة',{region,record:r.record})+action('/full','بحث شامل',{region,record:r.record}):path==='/full'?'<details><summary>كل المعلومات المتاحة</summary><dl>'+Object.entries(r).filter(([k,v])=>k!=='record'&&escape(v)).map(([k,v])=>'<dt>'+escape(k)+'</dt><dd>'+escape(v)+'</dd>').join('')+'</dl></details>':''}</article>`).join('');
 return page(path==='/search'?'نتائج البحث':'سجلات الأسرة',form+(cards||'<p>ماكو نتائج مطابقة.</p>')+more+(path==='/full'?'<p>مصدر أرقام الموبايل غير مرتبط.</p>':'')+action('/logout','تسجيل الخروج'));
}
function redirect(cookie){return new Response(null,{status:303,headers:{Location:'/','Cache-Control':'no-store','Set-Cookie':cookie+'; Path=/; Secure; HttpOnly; SameSite=Strict'}});}
export default {async fetch(req,env){try{return await handle(req,env);}catch{return page('تعذّر تنفيذ الطلب','حاول مرة ثانية.',503);}}};
