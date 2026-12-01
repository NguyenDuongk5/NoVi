import fs from 'node:fs'

const fixture=JSON.parse(fs.readFileSync(process.env.NOVI_E2E_FIXTURE,'utf8').replace(/^\uFEFF/,''))
const port=process.env.CDP_PORT||'9252'
const web=process.env.WEB_BASE_URL||'http://127.0.0.1:4012'
fs.mkdirSync('screenshots',{recursive:true})
const target=await fetch(`http://127.0.0.1:${port}/json/new?${encodeURIComponent(`${web}/login`)}`,{method:'PUT'}).then(r=>r.json())
const ws=new WebSocket(target.webSocketDebuggerUrl)
await new Promise((resolve,reject)=>{ws.onopen=resolve;ws.onerror=reject})
let id=0
const pending=new Map()
ws.onmessage=event=>{const message=JSON.parse(event.data);if(message.id&&pending.has(message.id)){pending.get(message.id)(message);pending.delete(message.id)}}
const send=(method,params={})=>new Promise((resolve,reject)=>{const requestId=++id;pending.set(requestId,message=>message.error?reject(Error(JSON.stringify(message.error))):resolve(message.result));ws.send(JSON.stringify({id:requestId,method,params}))})
const evaluate=async expression=>(await send('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true})).result.value
const wait=async(expression,label,timeout=20000)=>{const end=Date.now()+timeout;while(Date.now()<end){if(await evaluate(expression))return;await new Promise(r=>setTimeout(r,120))}throw Error(`Timeout: ${label}`)}
const input=(selector,value)=>`(()=>{const e=document.querySelector(${JSON.stringify(selector)});e.value=${JSON.stringify(value)};e.dispatchEvent(new Event('input',{bubbles:true}));return true})()`
const clickText=text=>`(()=>{const e=Array.from(document.querySelectorAll('button')).find(x=>x.textContent.trim().includes(${JSON.stringify(text)}));e?.click();return !!e})()`

async function decide(reportId,accept,note){
  await wait(`document.querySelector('tr[data-report-id="${reportId}"]')`,'report row')
  await evaluate(`document.querySelector('tr[data-report-id="${reportId}"] button').click();true`)
  await wait(`document.querySelector('.modal-backdrop .detail-grid')`,'report detail')
  await evaluate(clickText(accept?'Chấp nhận và ẩn':'Từ chối báo cáo'))
  await wait(`document.querySelector('textarea')`,'decision dialog')
  await evaluate(input('textarea',note))
  await evaluate(clickText('Xác nhận'))
  await wait(`!document.querySelector('tr[data-report-id="${reportId}"]')`,'report removed')
}

try{
  await send('Page.enable')
  await send('Emulation.setDeviceMetricsOverride',{width:1440,height:900,deviceScaleFactor:1,mobile:false})
  await wait(`document.readyState==='complete'`,'login page')
  await evaluate(input('input[type=email]',fixture.admin1))
  await evaluate(input('input[type=password]',fixture.password))
  await evaluate(`document.querySelector('form').requestSubmit();true`)
  await wait(`document.querySelector('.admin-shell')`,'admin shell')
  await evaluate(`location.assign('/content-reports');true`)
  await wait(`document.querySelector('table.data-table')`,'reports table')
  await decide(fixture.chapterReport,true,'E2E Chrome chấp nhận chương')
  await decide(fixture.novelReject,false,'E2E Chrome từ chối truyện')
  await decide(fixture.novelAccept,true,'E2E Chrome chấp nhận truyện')
  const screenshot=await send('Page.captureScreenshot',{format:'png',captureBeyondViewport:false})
  fs.writeFileSync('screenshots/content-reports-e2e.png',Buffer.from(screenshot.data,'base64'))
  console.log(JSON.stringify({result:'PASS',chapterAccepted:true,novelRejected:true,novelAccepted:true,screenshot:'screenshots/content-reports-e2e.png'}))
}finally{ws.close()}
