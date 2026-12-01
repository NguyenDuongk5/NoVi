import fs from 'node:fs'

const fixture=JSON.parse(fs.readFileSync(process.env.NOVI_E2E_FIXTURE,'utf8').replace(/^\uFEFF/,''))
const port=process.env.CDP_PORT||'9252',web=process.env.WEB_BASE_URL||'http://localhost:4012'
const target=await fetch(`http://127.0.0.1:${port}/json/new?${encodeURIComponent(`${web}/login`)}`,{method:'PUT'}).then(r=>r.json())
const ws=new WebSocket(target.webSocketDebuggerUrl);await new Promise((ok,no)=>{ws.onopen=ok;ws.onerror=no})
let id=0;const pending=new Map(),events=[]
ws.onmessage=e=>{const m=JSON.parse(e.data);if(m.method)events.push(m);if(m.id&&pending.has(m.id)){pending.get(m.id)(m);pending.delete(m.id)}}
const send=(method,params={})=>new Promise((ok,no)=>{const n=++id;pending.set(n,m=>m.error?no(Error(JSON.stringify(m.error))):ok(m.result));ws.send(JSON.stringify({id:n,method,params}))})
const ev=async expression=>(await send('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true})).result.value
const wait=async(expression,label,timeout=20000)=>{const end=Date.now()+timeout;while(Date.now()<end){if(await ev(expression))return;await new Promise(r=>setTimeout(r,100))}throw Error(`Timeout ${label}`)}
const input=(selector,value)=>`(()=>{const e=document.querySelector(${JSON.stringify(selector)});e.value=${JSON.stringify(value)};e.dispatchEvent(new Event('input',{bubbles:true}));return true})()`
const clickText=text=>`(()=>{const e=Array.from(document.querySelectorAll('button')).find(x=>x.textContent.includes(${JSON.stringify(text)}));e?.click();return !!e})()`
const open=id=>ev(`document.querySelector('tr[data-report-id="${id}"] button').click();true`)

try{
 await send('Page.enable');await send('Network.enable');await wait(`document.readyState==='complete'`,'load')
 await ev(`localStorage.removeItem('novi_admin_session');location.assign('/login');true`);await wait(`document.querySelector('form')`,'login')
 await ev(input('input[type=email]',fixture.admin1));await ev(input('input[type=password]',fixture.password));await ev(`document.querySelector('form').requestSubmit();true`);await wait(`document.querySelector('.admin-shell')`,'shell')
 await ev(`location.assign('/content-reports');true`);await wait(`document.querySelector('tr[data-report-id="${fixture.networkReport}"]')`,'network report')
 await open(fixture.networkReport);await wait(`document.querySelector('.detail-grid')`,'detail');await ev(clickText('Từ chối báo cáo'));await wait(`document.querySelector('textarea')`,'decision')
 const reason='Lý do phải còn nguyên sau lỗi kết nối';await ev(input('textarea',reason));await send('Network.emulateNetworkConditions',{offline:true,latency:0,downloadThroughput:0,uploadThroughput:0});await ev(clickText('Xác nhận'));await wait(`document.querySelector('.notice.error')`,'offline error')
 const retained=await ev(`document.querySelector('textarea').value`);if(retained!==reason)throw Error('Decision note was lost')
 await send('Network.emulateNetworkConditions',{offline:false,latency:0,downloadThroughput:-1,uploadThroughput:-1});await ev(`location.reload();true`);await wait(`document.querySelector('tr[data-report-id="${fixture.doubleReport}"]')`,'double report after reload')
 await open(fixture.doubleReport);await wait(`document.querySelector('.detail-grid')`,'double detail');await ev(clickText('Từ chối báo cáo'));await wait(`document.querySelector('textarea')`,'double decision');await ev(input('textarea','Double click E2E'))
 const marker=events.length;await ev(`(()=>{const buttons=Array.from(document.querySelectorAll('.modal.compact button'));const b=buttons[buttons.length-1];b.click();b.click();return true})()`);await wait(`!document.querySelector('textarea')`,'decision completes')
 const needle=`/api/admin/content-reports/${fixture.doubleReport}/decision`;const requests=events.slice(marker).filter(e=>e.method==='Network.requestWillBeSent'&&e.params.request.method==='POST'&&e.params.request.url.includes(needle));if(requests.length!==1)throw Error(`Expected 1 request, got ${requests.length}`)
 console.log(JSON.stringify({result:'PASS',reasonRetained:true,doubleClickRequests:requests.length}))
}finally{try{await send('Network.emulateNetworkConditions',{offline:false,latency:0,downloadThroughput:-1,uploadThroughput:-1})}catch{}ws.close()}
