import fs from 'node:fs'
const fixture=JSON.parse(fs.readFileSync(process.env.NOVI_E2E_FIXTURE,'utf8').replace(/^\uFEFF/,''))
const port=process.env.CDP_PORT||'9251',web=process.env.WEB_BASE_URL||'http://127.0.0.1:4011'
const targetId='b2000000-0000-0000-0000-000000000001'
fs.mkdirSync('screenshots',{recursive:true})
const target=await fetch(`http://127.0.0.1:${port}/json/new?${encodeURIComponent(`${web}/login`)}`,{method:'PUT'}).then(r=>r.json())
const ws=new WebSocket(target.webSocketDebuggerUrl);await new Promise((ok,no)=>{ws.onopen=ok;ws.onerror=no})
let id=0;const pending=new Map();ws.onmessage=e=>{const m=JSON.parse(e.data);if(m.id&&pending.has(m.id)){pending.get(m.id)(m);pending.delete(m.id)}}
const send=(method,params={})=>new Promise((ok,no)=>{const n=++id;pending.set(n,m=>m.error?no(Error(JSON.stringify(m.error))):ok(m.result));ws.send(JSON.stringify({id:n,method,params}))})
const ev=async expression=>(await send('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true})).result.value
const wait=async(expression,label,timeout=20000)=>{const end=Date.now()+timeout;while(Date.now()<end){if(await ev(expression))return;await new Promise(r=>setTimeout(r,100))}throw Error(`Timeout ${label}`)}
const input=(selector,value)=>`(()=>{const e=document.querySelector(${JSON.stringify(selector)});e.value=${JSON.stringify(value)};e.dispatchEvent(new Event('input',{bubbles:true}));return true})()`
try{
 await send('Page.enable');await send('Emulation.setDeviceMetricsOverride',{width:1440,height:900,deviceScaleFactor:1,mobile:false});await wait(`document.readyState==='complete'`,'login')
 await ev(input('input[type=email]',fixture.accounts.admin));await ev(input('input[type=password]',fixture.password));await ev(`document.querySelector('form').requestSubmit();true`);await wait(`document.querySelector('.admin-shell')`,'shell')
 if(process.env.THEME==='dark'){await ev(`document.querySelector('button[aria-label="Chuyển sang giao diện tối"]')?.click();true`);await wait(`document.documentElement.dataset.theme==='dark'`,'dark theme')}
 await ev(`location.assign('/moderation');true`);await wait(`document.querySelector('tr[data-moderation-id="${targetId}"]')`,'target row')
 await ev(`document.querySelector('tr[data-moderation-id="${targetId}"] button').click();true`);await wait(`document.querySelector('.similarity-panel')`,'similarity panel')
 await ev(`document.querySelector('.similarity-panel .button.primary').click();true`);await wait(`document.querySelector('.similarity-score')?.textContent.includes('100')`,'100 percent')
 const firstMatch=await ev(`document.querySelector('.similarity-match strong')?.textContent||''`)
 await ev(`document.querySelector('.similarity-match .button').click();true`);await wait(`document.querySelector('.comparison-content')?.textContent.length>100`,'comparison content')
 await ev(`Array.from(document.querySelectorAll('.moderation-modal>.button')).find(x=>x.textContent.includes('Quay lại'))?.click();true`);await wait(`document.querySelector('.similarity-score')`,'back to result')
 const screenshot=process.env.SCREENSHOT_NAME||'admin-similarity-result.png';const shot=await send('Page.captureScreenshot',{format:'png',captureBeyondViewport:false});fs.writeFileSync(`screenshots/${screenshot}`,Buffer.from(shot.data,'base64'))
 await ev(`location.reload();true`);await wait(`document.querySelector('tr[data-moderation-id="${targetId}"]')`,'row after reload');await ev(`document.querySelector('tr[data-moderation-id="${targetId}"] button').click();true`);await wait(`document.querySelector('.similarity-score')?.textContent.includes('100')`,'persisted score')
 console.log(JSON.stringify({result:'PASS',score:'100%',match:firstMatch,persistedAfterReload:true,screenshot:`screenshots/${screenshot}`}))
}finally{ws.close()}
