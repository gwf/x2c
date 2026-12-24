import {supportsFolderPicker} from './file-picker.mjs'
import {reads,writes,checks} from './tools.mjs'

// The page initiates every connection. The invitation never enters an HTTP URL.
export function offerLink(readers,agent){
 const invitation=/^#pair=([a-f0-9]{48})$/.exec(location.hash)
 if(invitation)history.replaceState(null,'',location.pathname)
 const key='device-lab.mac'
 const session=document.querySelector('meta[name="lab-gateway"]').dataset.session
 let saved
 try{
  const entry=JSON.parse(localStorage.getItem(key))
  if(entry?.session===session)saved=entry.reconnect
  else localStorage.removeItem(key)
 }catch{}
 const reconnect=saved||crypto.randomUUID()
 const panel=document.getElementById('pairing')
 const button=panel.querySelector('button'), status=panel.querySelector('output')
 const code=document.createElement('input')
 Object.assign(code,{placeholder:'8-digit code from your Mac',inputMode:'numeric',maxLength:8,autocomplete:'off'})
 code.setAttribute('aria-label','8-digit code from your Mac')
 code.style.display=saved||invitation?'none':'block'
 code.hidden=!!(saved||invitation)
 const remember=document.createElement('input')
 remember.type='checkbox'
 remember.style.cssText='display:inline;width:auto'
 remember.checked=!!saved
 const label=document.createElement('label')
 label.append(remember,' Remember this Mac until the gateway expires. Tap Connect each launch. Disconnect clears pairing.')
 button.parentElement.before(code,label)
 const control=document.createElement('button')
 control.textContent='Allow agent controls'
 control.hidden=true
 button.after(control)
 function revoke(){
  agent.disable()
  control.hidden=true
  control.textContent='Allow agent controls'
 }
 control.onclick=()=>{
  if(agent.enabled){agent.disable();control.textContent='Allow agent controls'}
  else{agent.enable();control.textContent='Stop & disable controls'}
  show(agent.enabled?'Control on. Approve sensitive runs here.':'Read-only.')
 }
 panel.hidden=false
 let socket,enabled=false,paired=false,timer
 function show(text){
  code.disabled=remember.disabled=enabled
  button.textContent=enabled?'Disconnect':'Connect to Mac'
  status.textContent=text
 }
 function pause(){
  revoke()
  clearTimeout(timer)
  const old=socket
  socket=null
  old?.close()
 }
 function connect(){
  if(!enabled||document.hidden||socket)return
  show('Connecting...')
  const ws=socket=new WebSocket('wss://'+location.host+'/diagnostics')
  ws.onopen=()=>{
   if(ws===socket)ws.send(JSON.stringify({invite:paired?null:invitation?.[1],code:code.value,reconnect}))
  }
  ws.onmessage=event=>{
   if(ws!==socket||!enabled||document.hidden)return
   const {id,name,ready,args}=JSON.parse(event.data)
   if(ready){
    paired=true
    control.hidden=false
    code.value=''
    code.style.display='none'
    code.hidden=true
    if(remember.checked)try{
     localStorage.setItem(key,JSON.stringify({session,reconnect}))
    }catch{remember.checked=false;show('Connected for this page only. Storage unavailable.');return}
    show('Connected. Read-only access is on.')
    return
   }
   if(!paired||ws.readyState!==1)return
   try{
    let result
    if(name==='lab_status')result=agent.status()
    else if(Object.hasOwn(reads,name)&&Object.hasOwn(readers,name))result=readers[name]()
    else if(Object.hasOwn(writes,name)&&agent.enabled)result=agent.command(name,args)
    else throw Error('Controls off. Tap Allow agent controls on the phone.')
    ws.send(JSON.stringify({id,result}))
   }catch(e){ws.send(JSON.stringify({id,error:e.message}))}
  }
  ws.onclose=e=>{
   if(socket!==ws)return
   socket=null
   revoke()
   if(e.code===1008||!paired){
    enabled=false
    show(e.code===1008?'Pairing declined. Check the code or request a new invitation.':'Could not reach the Mac. Check Wi-Fi and retry.')
   }else{
    show('Connection lost. Retrying...')
    timer=setTimeout(connect,2500)
   }
  }
 }
 button.onclick=()=>{
  if(!enabled&&!code.hidden&&!/^\d{8}$/.test(code.value)){show('Enter the 8-digit code first.');code.focus();return}
  enabled=!enabled
  if(enabled)connect()
  else{
   pause()
   remember.checked=false
   try{localStorage.removeItem(key)}catch{show('Disconnected. Could not clear saved pairing.');return}
   show('Disconnected. No access. You can reconnect on this page.')
  }
 }
 document.addEventListener('visibilitychange',()=>{
  if(!enabled)return
  if(document.hidden){pause();show('Paused while hidden.')}
  else connect()
 })
 addEventListener('pagehide',pause)
 addEventListener('pageshow',connect)
 remember.onchange=()=>{
  if(!remember.checked)try{localStorage.removeItem(key)}catch{show('Could not clear saved pairing.')}
 }
 show('Off until you connect.')
}

// The phone owns the sequence. Only the displayed, approved list can advance.
export function controller(host){
 const {cases,names,log,cancel,render,begin,jump}=host
 const el=id=>document.getElementById(id)
 const bar=document.createElement('section')
 bar.id='agentRun'
 bar.style.cssText='padding:10px;background:#fff4da;position:sticky;top:0;z-index:3'
 const text=document.createElement('div'),approve=document.createElement('button'),stop=document.createElement('button')
 stop.textContent='Stop run'
 bar.append(text,approve,stop)
 bar.hidden=true
 el('jump').before(bar)
 let job,enabled=false
 function status(){
  const c=host.current
  return {enabled,selected:c?.title,state:names[c?.state],detail:c?.detail,
   wait:job?text.textContent:null,remaining:job?.list.slice(1).map(t=>t.title),
   raw:el('raw').checked,explicit:el('explicit').checked,
   exposed:{screen:!!navigator.mediaDevices?.getDisplayMedia,clipboard:!!navigator.clipboard?.readText,
    controller:!!navigator.getGamepads,bluetooth:!!navigator.bluetooth?.requestDevice,
    usb:!!navigator.usb?.requestDevice,serial:!!navigator.serial?.requestPort,hid:!!navigator.hid?.requestDevice,
    nfc:!!window.NDEFReader,folder:supportsFolderPicker(),motion:!!window.DeviceMotionEvent,
    orientation:!!window.DeviceOrientationEvent,qr:!!window.BarcodeDetector}}
 }
 function finish(reason){
  if(!job)return
  clearInterval(job.timer)
  const running=job.phase==='running'
  job=null
  bar.hidden=true
  approve.onclick=null
  if(running)cancel()
  el('run').hidden=false
  log('Agent '+reason)
  render()
 }
 stop.onclick=()=>finish('stopped')
 function ask(message,label,fn){
  bar.scrollIntoView()
  text.textContent=message
  approve.hidden=false
  approve.textContent=label
  const pending=job
  approve.onclick=()=>{
   if(job!==pending||Date.now()>job.deadline||!enabled||document.hidden||host.busy||el('report').open)return
   approve.hidden=true
   approve.onclick=null
   fn()
  }
 }
 function launch(){
  if(!job||Date.now()>job.deadline||document.hidden||host.current!==job.list[0]||window.lab.jump>=0||host.busy)return finish('interrupted')
  bar.scrollIntoView()
  job.phase='running'
  text.textContent=host.current.title+' in progress'
  begin()
 }
 function tick(){
  if(!job)return
  if(document.hidden||!enabled||el('report').open||Date.now()>job.deadline)return finish('expired or interrupted')
  const c=job.list[0]
  if(job.phase==='selecting'){
   if(host.current!==c||window.lab.jump>=0||host.busy)return
   job.phase='approval'
   if(!job.approved){
    ask('Run once: '+job.list.map(t=>t.title).join(', ')+'. Capture lasts up to 5 seconds per device. Only diagnostics go to the Mac.',
      'Start this run',()=>{job.approved=true;log('Approved '+job.list.map(t=>t.title).join(', '));launch()})
   }else if(['Motion','Orientation'].includes(c.title)){
    ask(c.help,c.label,launch)
   }else launch()
   return
  }
  if(job.phase!=='running')return
  if(host.current!==c||[6,7].includes(c.state))return finish('stopped')
  if(host.busy){
   const message=c.title+' - '+(c.state===1?c.detail:'Finishing')
   if(text.textContent!==message)text.textContent=message
   return
  }
  if(c.title==='Audio file'&&c.state===4&&!job.retried){
   job.retried=true
   job.phase='approval'
   ask('Playback blocked. Tap to retry the sample.',c.label,launch)
   return
  }
  if(c.ask&&!c.answer){
   const message=c.title+' - Did you see a permission prompt? Answer Yes or No below.'
   if(text.textContent!==message)text.textContent=message
   return
  }
  job.list.shift()
  if(!job.list.length)return finish('complete')
  job.phase='selecting'
  text.textContent='Next: '+job.list[0].title
  jump(cases.indexOf(job.list[0]),true)
 }
 function command(name,args){
  if(!enabled||document.hidden)throw Error('Controls off')
  if(name==='lab_stop'){finish('stopped');cancel();return status()}
  if(job||host.busy||window.lab.jump>=0||!host.current||el('report').open)throw Error('Busy. Stop or wait.')
  log('Agent '+name)
  if(name==='lab_select'){
   const i=cases.findIndex(t=>t.title===args.title)
   if(i<0)throw Error('Unknown check')
   jump(i,true)
   return {requested:args.title}
  }
  if(name==='lab_configure'){
   el('raw').checked=args.raw
   el('explicit').checked=args.explicit
   render()
   return status()
  }
  const titles=name==='lab_sequence'?args.titles:[host.current.title]
  const list=titles.map(title=>cases.find(t=>t.title===title))
  if(name!=='lab_reset'&&(!list.length||titles.some(t=>!checks.includes(t))||new Set(titles).size!==titles.length))
   throw Error('Requires manual operation or invalid list')
  job={list,phase:'selecting',approved:titles.length===1&&['QR recognition','Touch or mouse'].includes(titles[0]),
   deadline:Date.now()+300000,timer:setInterval(tick,100)}
  bar.hidden=false
  approve.hidden=true
  el('run').hidden=true
  text.textContent='Preparing run'
  if(name==='lab_reset'){
   job.phase='approval'
   ask('Clear results for this page? History and permission grants remain.','Clear results',()=>{
    for(const t of cases){
     Object.assign(t,{state:0,detail:'Choose '+t.label+' to begin.',first:null,ask:false,answer:null,time:null,attempt:null,before:null,after:null})
     if(host.snapshot[t.title])delete host.snapshot[t.title].answer
    }
    finish('results cleared')
   })
  }else{
   jump(cases.indexOf(list[0]),true)
   tick()
  }
  return status()
 }
 return {command,status,get target(){return job?.list[0]},get enabled(){return enabled},
  enable(){enabled=true;log('Agent controls enabled')},
  disable(){if(enabled){enabled=false;finish('stopped');log('Agent controls disabled')}},
  stop(){finish('stopped')}}
}
