const headers={'Content-Type':'text/html; charset=utf-8','Cache-Control':'no-store','Content-Security-Policy':"default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'",'Referrer-Policy':'same-origin','X-Content-Type-Options':'nosniff'};
function page(title,body,status=200,extra={}) {
 return new Response(`<!doctype html><html lang="ar" dir="rtl"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>مرصد | ${title}</title><style>*{box-sizing:border-box}body{margin:0;background:#091623;color:#ecf7f6;font:17px/1.7 Rubik,Tahoma,Arial,sans-serif}main{width:min(800px,92%);margin:5vh auto}header{border-bottom:1px solid #325260;padding:15px 0;color:#84e2c3;font-weight:bold}section,article{background:#132938;border:1px solid #305261;border-radius:15px;padding:clamp(18px,4vw,35px);margin:16px 0}h1{font-size:clamp(28px,5vw,46px);margin:0 0 12px}input,select,button{font:inherit;border-radius:8px;padding:8px 14px}label{display:block;margin:14px 0}input,select{width:100%;color:inherit;background:#091b29;border:1px solid #507583}button{background:#90e8ce;color:#082821;border:0;cursor:pointer}form.inline{display:inline-block;margin:6px}dd{overflow-wrap:anywhere}p{color:#c1d8d7}</style><main><header>◈ مرصد</header><section><h1>${title}</h1>${body}</section></main></html>`,{status,headers:{...headers,...extra}});
}
export default {
 async fetch(request) {
  const path = new URL(request.url).pathname;
  if(path === '/login' || path === '/logout') return new Response(null,{status:303,headers:{Location:'/', 'Cache-Control':'no-store'}});
  if(path !== '/' || request.method !== 'GET') return page('الصفحة غير متاحة','<a href="/">العودة إلى مرصد</a>',404);
  return page('مستعرض السجلات','<p>لا توجد بيانات منشورة للعرض العام حالياً.</p>');
 }
};
