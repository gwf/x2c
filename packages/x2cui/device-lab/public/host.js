import marker from './marker.js'
const $=id=>document.getElementById(id)
const n=navigator, run=$('run'), stop=$('stop'), stage=$('stage')
const cases=[], groups=new Map(), permissions={Camera:'camera',Microphone:'microphone',Location:'geolocation'}
const names=['Ready','Running','Measured','Unavailable','Blocked','Inconclusive','Stopped','Skipped','Reported','Selected']
const mode=n.standalone||matchMedia('(display-mode: standalone)').matches?'Standalone':'Browser'
const browser=n.userAgent.match(/(?:Firefox|Chrome|Version|CriOS|FxiOS|Edg)\/[0-9.]+/g)?.join(' ')||'Unknown version'
const platform=/iPhone|iPad|iPod/.test(n.userAgent)?'iOS':/Android/.test(n.userAgent)?'Android':/Macintosh/.test(n.userAgent)?'Mac or iPad':/Windows/.test(n.userAgent)?'Windows':'Other'
const env=[mode,platform,browser,isSecureContext?'Secure':'Insecure',crossOriginIsolated?'Isolated':'No cross-origin isolation'].join(' / ')
const accessLabels={granted:'Browser reports access',denied:'Browser reports blocked',prompt:'Browser may ask',unknown:'Access status unknown'}
const key='device-lab.access.1'
const timeline=[]
function log(event){
 timeline.push(new Date().toISOString()+'  '+event)
 if(timeline.length>300)timeline.shift()
}
log('Page loaded / '+mode)
let current,active,prior={},snapshot={},mainCount
$('mode').textContent=env
try{
 const saved=localStorage.getItem(key)
 if(saved){prior=JSON.parse(saved);$('remember').checked=true}
}catch{}
const describe=data=>Object.entries(data).map(([k,v])=>k+' '+v.state+(v.answer?' (prompt '+v.answer+')':'')).join(', ')
function showPermissions(){
 $('grants').textContent='Browser reports now: '+describe(snapshot)
 $('previous').textContent=prior.time?'Previous snapshot at '+prior.time+' / '+prior.mode+': '+describe(prior.values):''
 if(current){
  const info=snapshot[current.title]
  $('access').textContent=info?accessLabels[info.state]:''
 }
}
function persist(){
 if(!$('remember').checked)return
 try{localStorage.setItem(key,JSON.stringify({time:new Date().toISOString(),mode,values:snapshot}))}
 catch{$('remember').checked=false;$('previous').textContent='Browser storage unavailable.'}
}
$('remember').onchange=()=>{
 if($('remember').checked)persist()
 else{
  prior={};showPermissions()
  try{localStorage.removeItem(key)}catch{$('previous').textContent='Could not clear browser storage.'}
 }
}
let generation=0
async function refresh(){
 const id=++generation
 await Promise.all(Object.entries(permissions).map(async ([title,name])=>{
  let state='unknown'
  try{state=(await n.permissions.query({name})).state}catch{}
  if(id===generation)snapshot[title]={state,answer:cases.find(t=>t.title===title)?.answer}
 }))
 if(id===generation){log('Access query / '+describe(snapshot));showPermissions();if(cases.some(c=>c.after||c.answer))persist()}
}
addEventListener('pageshow',refresh)
function test(title,help,label,action,group='Main checks'){
 if(!groups.has(group)){
  const options=document.createElement('optgroup');options.label=group;$('jump').append(options)
  let container=$('list')
  if(groups.size){
   container=document.createElement('details')
   container.append(Object.assign(document.createElement('summary'),{textContent:group}))
   $('list').append(container)
  }
  groups.set(group,{options,container})
 }
 const {options,container}=groups.get(group),index=cases.length
 const item=document.createElement('button'),status=document.createElement('small')
 item.append(title,status);container.append(item)
 item.onclick=()=>jump(index)
 options.append(new Option(title,index))
 cases.push({title,help,label,action,group,item,status,state:0,detail:'Choose '+label+' to begin.'})
}
function jump(i,remote=false){
 if(!remote)agent?.stop()
 if(!current||!cases[i]||current===cases[i])return
 cancel()
 window.lab.jump=i
 run.disabled=true
 scrollTo(0,0)
}
$('jump').onchange=e=>jump(Number(e.target.value))
function render(){
 const c=current
 for(const t of cases){
  t.status.textContent=t.state?names[t.state]:''
  t.item.setAttribute('aria-current',String(t===c))
 }
 $('summary').textContent=cases.slice(0,mainCount).filter(t=>t.state>=2&&t.state!==6).length+' of '+mainCount+' reviewed'
 $('jump').value=cases.indexOf(c)
 window.lab.fields=[c.group,c.title,c.help,names[c.state],c.detail]
 run.textContent=c.label
 if(c.title==='Microphone'&&$('raw').checked)run.textContent='Check access only'
 run.disabled=!!active||!!settling
 $('audioOptions').hidden=!['Microphone','Generated sound','Audio file'].includes(c.title)
 $('rawOption').hidden=c.title!=='Microphone'
 $('audioHint').textContent=n.audioSession?
  'Optional mode requests '+(c.title==='Microphone'?'play and record':'playback')+'. The previous mode returns after the check.':
  'This browser manages the audio mode automatically.'
 $('explicit').parentElement.hidden=!n.audioSession
 $('raw').disabled=$('explicit').disabled=!!active
 stop.hidden=!active
 $('live').textContent=c.state===1?c.detail:''
 $('prompt').hidden=!c.ask||!!c.answer
 showPermissions()
}
let agent
function cancel(){active?.end(6,'Stopped. You can start again.')}
function skip(){
 agent?.stop();cancel()
 Object.assign(current,{state:7,detail:'Skipped by choice.',ask:false,answer:null,time:new Date().toISOString(),before:null,after:null,attempt:null})
 if(snapshot[current.title])delete snapshot[current.title].answer
 render()
}
window.lab={jump:-1,select(i){if(agent?.target&&agent.target!==cases[i])agent.stop();cancel();current=cases[i];render();return mainCount},
 skip,review,abort(){cancel();run.disabled=true}}
for(const id of ['asked','silent'])$(id).onclick=()=>{
 current.answer=id==='asked'?'yes':'no'
 snapshot[current.title]={state:snapshot[current.title]?.state||'unknown',answer:current.answer}
 log(current.title+' prompt reported '+current.answer)
 current.detail+=' Prompt: '+current.answer+'.'
 persist();render()
}
$('raw').onchange=render
stop.onclick=()=>{agent?.stop();cancel()}
addEventListener('pagehide',()=>{log('Page hidden or unloaded');cancel();releaseAudio(true)})
document.addEventListener('visibilitychange',()=>{
 log(document.hidden?'Hidden':'Visible')
 if(document.hidden){if(!active?.picker)cancel();releaseAudio(true)}
 if(!document.hidden)refresh()
})
function reportText(local){
 const lines=['x2cui Device Lab / v3',env,'Latest attempts plus first permission checks on retry. Times in UTC.',
 'Access states are browser reports. Prompt answers are user observations.','']
 for(const t of cases){
  if(!t.state)continue
  if(t.first)lines.push(t.title+' / first attempt / '+t.first)
  lines.push(t.title+' / '+names[t.state]+' / '+t.time,t.detail)
  if(t.before)lines.push('Last query before start: '+t.before+' / after: '+(t.after||'unknown'))
 }
 lines.push('','Not run: '+cases.filter(t=>!t.state).map(t=>t.title).join(', '),
  'Latest permission query: '+describe(snapshot))
 if(local&&prior.time)lines.push('Previous snapshot '+prior.time+' / '+prior.mode+': '+describe(prior.values))
 lines.push('','Diagnostic timeline / UTC / latest 300 events',...timeline)
 if(local&&$('notes').value.trim())lines.push('','User notes', $('notes').value.trim())
 return lines.join('\n')
}
function summary(){
 $('preview').textContent=reportText(true)
}
function review(){
 agent?.stop();cancel();summary();$('notice').textContent='';$('report').showModal()
}
$('review').onclick=review
$('close').onclick=()=>$('report').close()
$('notes').oninput=summary
$('save').onclick=()=>{
 const link=document.createElement('a')
 link.download='Device-Lab-'+Date.now()+'.txt'
 link.href=URL.createObjectURL(new Blob([$('preview').textContent],{type:'text/plain;charset=utf-8'}))
 link.click();setTimeout(()=>URL.revokeObjectURL(link.href),30000)
 $('notice').textContent='Download requested. Your browser chooses where to save it.'
}
$('share').hidden=!n.share
$('share').onclick=async()=>{
 try{await n.share({title:'Device Lab',text:$('preview').textContent})}
 catch(e){$('notice').textContent=e.name==='AbortError'?'Share cancelled.':'Sharing unavailable. Download the text instead.'}
}
run.onclick=()=>{agent?.stop();begin()}
async function begin(){
 if(active||settling||!current||document.hidden||window.lab.jump>=0)return
 const clean=[],t=current
 log('Start '+t.title)
 const s=active={
  alive:()=>active===s,
  defer(fn){if(s.alive())clean.push(fn);else fn()},
  say(detail){if(s.alive()){t.detail=detail;render()}},
  end(state,detail){
   if(!s.alive())return
   active=null
   for(const f of clean.reverse())try{f()}catch{state=5;detail='Cleanup incomplete. Close the tab.'}
   stage.replaceChildren()
   log(t.title+' / '+names[state]+' / '+detail)
   Object.assign(t,{state,detail,ask:!!permissions[t.title]&&[2,4,5].includes(state)})
   render()
   if(t.before)refresh().then(()=>{
    if(t.attempt!==s.id)return
    t.after=snapshot[t.title]?.state||'unknown'
    persist()
   })
  },
  id:Symbol(),pass:msg=>s.end(2,msg),help:msg=>s.end(5,msg),
  missing:()=>s.end(3,'This browser does not expose the required API here.'),
  fail(e){
   log(t.title+' / '+e.name)
   if(['NotAllowedError','SecurityError'].includes(e.name))s.end(4,'Access blocked or dismissed. Check site access.')
   else if(e.name==='NotSupportedError')s.missing()
   else if(e.name==='AbortError')s.end(6,'Cancelled.')
   else if(e.name==='NotFoundError')s.help('No matching device or no selection.')
   else s.help(e.name+' during '+t.title+'.')
  },
  element(tag,attrs={}){const el=Object.assign(document.createElement(tag),attrs);stage.append(el);return el},
  listen(el,event,fn){el.addEventListener(event,fn);s.defer(()=>el.removeEventListener(event,fn))},
  later(fn,ms){const id=setTimeout(()=>{if(s.alive())fn()},ms);s.defer(()=>clearTimeout(id))}
 }
 if(t.before&&!t.first&&[2,4,5].includes(t.state)){
  t.first=[t.time,names[t.state],t.detail,t.before+' to '+(t.after||'unknown')].join(' / ')
 }
 if(snapshot[t.title])delete snapshot[t.title].answer
 Object.assign(t,{state:1,detail:t.help,ask:false,answer:null,time:new Date().toISOString(),attempt:s.id,
   before:permissions[t.title]?snapshot[t.title]?.state||'unknown':null,after:null})
 render()
 s.later(()=>s.help('No result after 30 seconds. Retry or skip.'),30000)
 try{await t.action(s)}catch(e){s.fail(e)}
}
// Use one context for adjacent foreground checks. Never keep a capture track
// alive between checks. A fresh user gesture can rebuild a failed context.
let context,settling,discard=false
function releaseAudio(close=false){
 const ctx=context
 if(!ctx)return
 if(close||discard||ctx.state==='closed'){
  context=null
  discard=false
  close=true
 }
 const op=close?'close':'suspend'
 const done=Promise.resolve().then(()=>ctx[op]()).then(()=>log('Audio '+op+' completed'),
  e=>{log('Audio '+op+' failed '+e.name);if(context===ctx)discard=true})
 settling=done
 if(current)run.disabled=true
 const timer=setTimeout(()=>{
  if(settling===done){
   log('Audio '+op+' timed out')
   if(context===ctx)releaseAudio(true)
   else{settling=null;render()}
  }
 },1500)
 done.then(()=>{
  clearTimeout(timer)
  if(settling===done){settling=null;render()}
 })
}
function session(s,type){
 const api=n.audioSession
 if(!api){log('Audio session API unavailable');return}
 const before=api.type
 log('Session '+before+' / '+api.state)
 s.listen(api,'statechange',()=>log('Session '+api.type+' / '+api.state))
 if(!$('explicit').checked)return
 try{
  api.type=type
  log('Requested '+type+' / observed '+api.type)
  s.defer(()=>{api.type=before;log('Restored session '+api.type)})
 }catch(e){log('Session selection '+e.name)}
}
function processing(s,awaitTrack=false){
 const ctx=context??=new AudioContext()
 s.defer(()=>releaseAudio(document.hidden))
 s.listen(ctx,'statechange',()=>log('Audio context '+ctx.state))
 let recovered=false,last=ctx.currentTime,ready=false,waiting=false
 function fail(reason){
  if(!s.alive())return
  discard=true
  log('Processing failed: '+reason)
  s.help('Audio processing stalled. Tap the start button again to rebuild it.')
 }
 function resume(reset){
  waiting=true
  log(reset?'Recover audio clock':'Resume audio / '+ctx.state)
  const promise=reset&&ctx.state==='running'?ctx.suspend().then(()=>{
   if(s.alive())return ctx.resume()
  }):ctx.resume()
  promise.then(()=>{
   if(!s.alive())return
   waiting=false
   last=ctx.currentTime
  },e=>fail(e.name))
 }
 resume(false)
 let stalled=0
 function check(){
  if(!s.alive()||s.completed)return
  const time=ctx.currentTime
  const moving=!waiting&&ctx.state==='running'&&time>last
  last=time
  if(moving){
   if(!ready||stalled)log('Audio clock advancing')
   ready=true
   stalled=0
  }else if(++stalled>=5){
   if(recovered||waiting)return fail(ctx.state+' / clock stopped')
   recovered=true
   stalled=0
   resume(true)
  }
  s.later(check,200)
 }
 if(!awaitTrack)s.later(check,200)
 return {ctx,start:()=>s.later(check,200),healthy:()=>ready&&!waiting&&!stalled&&ctx.state==='running'}
}
function microphone(s){
 const raw=$('raw').checked
 if(!n.mediaDevices?.getUserMedia||(!raw&&!window.AudioContext))return s.missing()
 session(s,'play-and-record')
 log(raw?'Acquire only':'Acquire with analyser')
 const audio=raw?null:processing(s,true)
 s.say('Waiting for microphone access. Capture stops after five seconds.')
 return n.mediaDevices.getUserMedia({audio:true,video:false}).then(stream=>{
  log('Microphone stream returned')
  s.defer(()=>{stream.getTracks().forEach(t=>t.stop());log('Microphone released')})
  if(!s.alive())return
  const track=stream.getAudioTracks()[0]
  if(!track)return s.help('No audio track returned.')
  let peak=0,good=0,muted=track.muted,interrupted=muted
  log('Track '+track.readyState+(muted?' muted':' unmuted'))
  s.listen(track,'ended',()=>s.help('Microphone track ended early.'))
  for(const event of ['mute','unmute'])s.listen(track,event,()=>{
   log('Track '+event);muted=track.muted
   if(muted){interrupted=true;good=peak=0}
   s.say(muted?'Microphone temporarily muted.':'Microphone available again.')
  })
  const live=()=>track.readyState==='live'&&!track.muted&&track.enabled
  s.later(()=>{
   if(!live())return s.help('Microphone opened but the track is muted or ended.')
   if(raw)return s.pass('Live and unmuted at end. Samples untested.')
   if(!audio.healthy()||good<3)return s.help('Audio did not run continuously at the end. Retry.')
   if(!peak)return s.help('Track live and clock moving. No nonzero samples observed.')
   s.pass(audio.ctx.sampleRate+' Hz, peak RMS '+peak.toPrecision(2)+(interrupted?' after interruption.':'.'))
  },5000)
  if(raw){s.say('Checking for a live track. No sound analysis.');return}
  audio.start()
  const ctx=audio.ctx
  const source=ctx.createMediaStreamSource(stream),analyser=ctx.createAnalyser()
  const samples=new Float32Array(analyser.fftSize)
  s.defer(()=>{source.disconnect();samples.fill(0)})
  source.connect(analyser)
  const meter=s.element('meter',{max:.15})
  let previous=ctx.currentTime
  function read(){
   const now=ctx.currentTime
   if(!audio.healthy()||!live()||now<=previous){
    if(good){interrupted=true;log('Samples interrupted');s.say('Waiting for audio to resume...')}
    good=peak=meter.value=0
   }else{
    if(!good){s.say('Speak now and watch the meter.');log('Sampling started')}
    good++
    analyser.getFloatTimeDomainData(samples)
    let sum=0
    for(const x of samples)sum+=x*x
    const rms=Math.sqrt(sum/samples.length)
    meter.value=rms
    peak=Math.max(peak,rms)
   }
   previous=now
   s.later(read,100)
  }
  read()
 },e=>{log('Microphone request '+e.name);s.fail(e)})
}
function tones(s){
 if(!window.AudioContext)return s.missing()
 session(s,'playback')
 const audio=processing(s),ctx=audio.ctx
 s.say('Starting Web Audio...')
 function start(){
  if(!audio.healthy())return s.later(start,100)
  const begin=ctx.currentTime
  log('Generated notes scheduled')
  for(const i of [0,1]){
   const osc=ctx.createOscillator(),gain=ctx.createGain(),at=begin+i
   osc.frequency.value=i?660:440
   gain.gain.setValueAtTime(0,at)
   gain.gain.linearRampToValueAtTime(.12,at+.15)
   gain.gain.linearRampToValueAtTime(0,at+.95)
   osc.connect(gain).connect(ctx.destination)
   s.defer(()=>{osc.disconnect();gain.disconnect();osc.stop()})
   osc.start(at);osc.stop(at+1)
  }
  s.say('Playing two generated notes...')
  function finish(){
   if(!audio.healthy()||ctx.currentTime<begin+2)return s.later(finish,100)
   log('Audio clock completed two seconds')
   audioChoices(s)
  }
  s.later(finish,2000)
 }
 s.later(start,220)
}

async function capture(s,type){
 const screen=type==='screen',api=screen?'getDisplayMedia':'getUserMedia'
 if(!n.mediaDevices?.[api])return s.missing()
 s.say(screen?'Choose a screen or window to preview.':'Waiting for camera access.')
 const stream=await n.mediaDevices[api]({audio:false,video:true})
 s.defer(()=>stream.getTracks().forEach(t=>t.stop()))
 if(!s.alive())return
 for(const t of stream.getTracks())s.listen(t,'ended',()=>s.help('Stream ended early.'))
 let bytes=0,record='No encoder'
 if(!screen&&window.MediaRecorder)try{
   const r=new MediaRecorder(stream)
   r.ondataavailable=e=>{bytes+=e.data.size}
   r.start(300);record='No encoded chunk observed'
   s.defer(()=>{r.ondataavailable=null;if(r.state!=='inactive')r.stop()})
 }catch{}
 let result=''
 s.say('Look for the live picture. Capture stops after five seconds.')
 s.later(()=>result?s.pass(result+(screen?'':bytes?' / '+bytes+' encoded bytes':' / '+record)):s.help('No signal or frame detected. Check the input.'),5000)
 {
   const v=s.element('video',{muted:true,playsInline:true,srcObject:stream})
   s.defer(()=>{v.pause();v.srcObject=null})
   await v.play()
   if(!s.alive())return
   const canvas=document.createElement('canvas');canvas.width=canvas.height=16
   const ctx=canvas.getContext('2d')
   function read(){
     if(v.readyState>=2){
       ctx.drawImage(v,0,0,16,16)
       const p=ctx.getImageData(0,0,16,16).data
       let sum=0;for(let i=0;i<p.length;i+=4)sum+=p[i+1]
       result=v.videoWidth+' x '+v.videoHeight+' / mean green '+Math.round(sum/256)
       ctx.clearRect(0,0,16,16)
     }
     s.later(read,250)
   }
   read()
 }
}
test('Camera','Start the camera and allow access if asked. A live picture should appear for five seconds.','Start camera',s=>capture(s,'video'))
test('Microphone','Allow access if asked. Speak when the meter appears. Switch away to stop, then tap again on return.','Start microphone',microphone)
test('Location','Allow location access if asked. Wait up to 15 seconds for an accuracy estimate in metres.','Locate once',s=>{
 if(!n.geolocation)return s.missing()
 s.say('Waiting for a position. Only the accuracy estimate will appear.')
 const id=n.geolocation.watchPosition(p=>s.pass('Estimated accuracy '+Math.ceil(p.coords.accuracy)+' m.'),e=>e.code===1?s.end(4,'Location blocked.'):s.help('No position received. Retry or skip.'),{maximumAge:0,timeout:15000})
 s.defer(()=>n.geolocation.clearWatch(id))
})
test('Touch or mouse','Show the target. Hold down and drag across it with a finger, mouse or pen.','Show target',s=>{
 const pad=s.element('div',{id:'pad',textContent:'Press here and drag'})
 s.say('Drag inside the box below.')
 s.listen(pad,'pointermove',e=>{if(e.buttons)s.pass(e.pointerType+' drag received.')})
})
function audioChoices(s){
 s.completed=true
 s.say('Did you hear the two notes? Choose below. You can replay after answering.')
 for(const answer of ['I heard them','I heard nothing','Unsure']){
  const button=s.element('button',{textContent:answer})
  button.onclick=()=>s.end(8,answer+'. User observation.')
 }
}
test('Generated sound','Listen for two notes, low then high. Tell us what you heard. This uses Web Audio.','Play two notes',tones)
test('Audio file','Listen for two notes from a built-in audio file. Tell us what you heard.','Play sample',async s=>{
 session(s,'playback')
 const player=new Audio('notes.wav')
 s.defer(()=>{player.pause();player.removeAttribute('src');player.load()})
 for(const event of ['playing','waiting','stalled','pause','ended'])s.listen(player,event,()=>log('Audio file '+event))
 s.listen(player,'ended',()=>audioChoices(s))
 s.listen(player,'error',()=>s.help('Browser could not play the sample.'))
 s.say('Playing the supplied audio file...')
 await player.play()
})
mainCount=cases.length
const extra='More built-in checks', gear='Optional accessories', files='Optional files',assist='Optional input methods'
test('Screen sharing','Choose a harmless window or tab if offered. Look for a five-second preview without audio.','Choose screen',s=>capture(s,'screen'),extra)
for(const motion of [true,false])test(motion?'Motion':'Orientation',motion?'Hold your phone upright and tilt it left and right.':'Tilt the top of your phone toward you and away.', 'Listen for movement',async s=>{
 const api=motion?window.DeviceMotionEvent:window.DeviceOrientationEvent
 if(!api)return s.missing()
 if(api.requestPermission&&await api.requestPermission()!=='granted')return s.end(4,'Sensor permission denied.')
 let first
 s.listen(window,motion?'devicemotion':'deviceorientation',e=>{
  const v=motion?e.accelerationIncludingGravity?.x:e.beta
  if(!Number.isFinite(v))return
  first??=v
  if(Math.abs(first-v)>.1)s.pass('Change '+Math.abs(first-v).toFixed(2)+(motion?' m/s^2':' degrees'))
 })
},extra)
test('Clipboard','Use the supplied text below. Copying replaces your clipboard. Read checks for this attempt only.','Show sample',s=>{
 if(!n.clipboard?.readText)return s.missing()
 const text='Lab-'+crypto.getRandomValues(new Uint32Array(1))[0].toString(16)
 const field=s.element('input',{value:text,readOnly:true})
 field.setAttribute('aria-label','Sample to copy')
 s.say('Copy the sample, then choose Read and compare.')
 let copied=false
 if(n.clipboard.writeText)s.element('button',{textContent:'Copy sample'}).onclick=async()=>{
  try{await n.clipboard.writeText(text);copied=true;s.say('Copied. Choose Read and compare.')}
  catch{s.say('Select and copy the text manually, then choose Read and compare.')}
 }
 s.element('button',{textContent:'Read and compare'}).onclick=async()=>{
  try{if(await n.clipboard.readText()===text)s.pass(copied?'Write and read matched.':'Read matched the sample.')
  else s.help('Different text. Retry and copy the new sample first.')}catch(e){s.fail(e)}
 }
},extra)
function drawMarker(s){
 const canvas=s.element('canvas',{width:198,height:198})
 const ctx=canvas.getContext('2d')
 ctx.fillStyle='white';ctx.fillRect(0,0,198,198);ctx.fillStyle='black'
 marker.forEach((row,y)=>[...row].forEach((bit,x)=>{if(bit==='1')ctx.fillRect(x*6,y*6,6,6)}))
 return canvas
}
test('QR recognition','Decode a supplied QR image directly in this browser. No camera, photo or preparation needed.','Decode sample',async s=>{
 if(!window.BarcodeDetector)return s.missing()
 const codes=await new BarcodeDetector({formats:['qr_code']}).detect(drawMarker(s))
 if(codes.some(c=>c.rawValue==='blue'))s.pass('Decoded the supplied QR correctly.')
 else s.help('Browser did not recognize the sample.')
},extra)
test('Game controller','Only if you have a controller. Press any button on a connected controller or skip.','Listen for button',s=>{
 if(!n.getGamepads)return s.missing()
 function poll(){
  try{
   const pads=Array.from(n.getGamepads()).filter(Boolean)
   if(pads.some(g=>g.buttons.some(b=>b.pressed)))return s.pass('Controller button pressed.')
   const msg=pads.length?'Controller visible. Press a button.':'No controller visible yet. Press a button or skip.'
   if(current.detail!==msg)s.say(msg)
   s.later(poll,100)
  }catch(e){s.fail(e)}
 }poll()
},gear)
for(const [title,api,method,options] of [
 ['Bluetooth LE','bluetooth','requestDevice',{acceptAllDevices:true}],
 ['USB','usb','requestDevice',{filters:[]}],
 ['Serial','serial','requestPort',{}],
 ['HID','hid','requestDevice',{filters:[]}]
])test(title,'Only with compatible equipment. Choose a device. Selection may grant site access. No port is opened or written.','Choose '+title,async s=>{
 if(!n[api]?.[method])return s.end(3,'No browser API. A native adapter may be needed.')
 const result=await n[api][method](options)
 if(result&&result.length!==0)s.end(9,'Device selected. Communication untested.')
 else s.help('Nothing selected.')
},gear)
test('NFC','Hold an NDEF tag near the device. Count records without reading their contents.','Scan tag',async s=>{
 if(!window.NDEFReader)return s.missing()
 const reader=new NDEFReader(),ab=new AbortController()
 s.defer(()=>ab.abort())
 s.listen(reader,'reading',e=>s.pass(e.message.records.length+' NDEF records.'))
 s.listen(reader,'readingerror',()=>s.help('Unreadable tag.'))
 await reader.scan({signal:ab.signal})
},gear)
test('Keyboard scanner','Only with a QR scanner that types like a keyboard. Scan the displayed code. Do not type.','Show code',s=>{
 drawMarker(s)
 const input=s.element('input',{autocomplete:'off',inputMode:'none'})
 input.setAttribute('aria-label','Scanner input')
 s.say('Scan this code with the external reader. Skip if you have none.')
 s.listen(input,'input',()=>{if(input.value.trim()==='blue')s.pass('Text matched. Source unverified.')})
 input.focus()
},gear)
test('Voice or switch','Only if configured. Use Voice Control to say Tap Confirm or use your switch. Otherwise skip.','Show button',s=>{
 const button=s.element('button',{textContent:'Confirm'})
 s.say('Activate Confirm by voice or switch. A tap also activates this button.')
 button.onclick=()=>s.pass('Button activated. Input method unknown.')
 button.focus()
},assist)
test('Dictation','Only if you use dictation. Tap the keyboard microphone and say blue. Do not type.','Show empty field',s=>{
 const input=s.element('input',{autocomplete:'off'})
 input.setAttribute('aria-label','Dictated text')
 s.say('Dictate the word blue. Only the text match is measured.')
 s.listen(input,'input',()=>{if(input.value.trim().toLowerCase()==='blue')s.pass('Text matched. Input method unknown.')})
 input.focus()
},assist)
for(const [title,accept] of [['Local file',''],['Photo picker','image/*'],['Video picker','video/*'],['Audio picker','audio/*']])
 test(title,accept==='audio/*'?'Choose File, then an existing audio file. Only size and type are checked.':'Choose an existing '+(accept.split('/')[0]||'nonempty')+' file. Only metadata is checked. Skip if none is handy.','Choose file',s=>{
  s.picker=true
  const input=s.element('input',{type:'file',hidden:true,accept})
  s.listen(input,'change',()=>{
   const file=input.files[0]
   if(file?.size&&(!accept||file.type.startsWith(accept.split('*')[0])))s.end(9,'Nonempty file selected. Contents untested.')
   else s.help('Empty file or missing or different type.')
  })
  s.listen(input,'cancel',()=>s.end(6,'Picker cancelled.'))
  input.click()
 },files)
test('Folder access','Choose an existing test folder. Empty folders work too. No names are retained.','Choose folder',async s=>{
 if(!window.showDirectoryPicker)return s.missing()
 const dir=await showDirectoryPicker({mode:'read'})
 if(!s.alive())return
 const first=await dir.keys().next()
 s.pass(first.done?'Directory opened, empty.':'Directory opened, entry found.')
},files)
refresh()

// Sharing is available only in the gateway's HTTPS snapshot.
if(document.querySelector('meta[name="lab-gateway"]')){
 import('./link.mjs').then(({offerLink,controller})=>{
  agent=controller({cases,names,log,cancel,render,begin,jump,snapshot,
   get current(){return current},get busy(){return !!(active||settling)}})
  offerLink({
  lab_environment:()=>({env}),
  lab_permissions:()=>snapshot,
  lab_experiments:()=>cases.map(t=>({name:t.title,state:names[t.state],detail:t.detail,time:t.time})),
  lab_audio:()=>timeline.filter(line=>/audio|microphone|clock|track|samples|session|processing|notes|hidden|visible|playback/i.test(line)),
  lab_timeline:()=>timeline,
  lab_report:()=>reportText(false)
 },agent)
 })
}
