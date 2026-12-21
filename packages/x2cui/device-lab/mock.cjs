module.exports=()=>{
  window.calls=[];window.mode='deny'
  function stub(key,value){Object.defineProperty(navigator,key,{value,configurable:true})}
  function video(){
   const c=document.createElement('canvas')
   c.width=80;c.height=60
   const ctx=c.getContext('2d')
   const stream=c.captureStream(10)
   const id=setInterval(()=>{ctx.fillStyle='lime';ctx.fillRect(0,0,80,60)},50)
   const track=stream.getVideoTracks()[0],end=track.stop.bind(track)
   track.stop=()=>{calls.push('release');clearInterval(id);end()}
   return stream
  }
  stub('mediaDevices',{async getUserMedia(opts){
   calls.push('open')
   if(mode==='deny')throw new DOMException('blocked','NotAllowedError')
   if(mode==='late')return new Promise(r=>window.resolveStream=()=>r(video()))
   if(opts.audio){
    const track=window.track=Object.assign(new EventTarget(),{enabled:true,muted:false,readyState:'live',stop(){calls.push('audio end')}})
    return {getTracks:()=>[track],getAudioTracks:()=>[track]}
   }
   return video()
  },getDisplayMedia:undefined})
  stub('audioSession',Object.assign(new EventTarget(),{type:'auto',state:'active'}))
  window.AudioContext=class extends EventTarget{
   constructor(){super();window.ctx=this}
   async suspend(){calls.push('suspend');this.state='suspended'}
   state='running'
   get currentTime(){return window.freeze?0:performance.now()/1000}
   createGain(){return {disconnect(){},gain:{setValueAtTime(){},linearRampToValueAtTime(){}},connect(){}}}
   createOscillator(){return {disconnect(){},frequency:{},connect(g){return g},start(){},stop(){}}}
   sampleRate=48000
   async close(){calls.push('close')}
   async resume(){if(window.rejectResume)throw new DOMException('','NotAllowedError');this.state='running';calls.push('resume')}
   createAnalyser(){return {fftSize:64,getFloatTimeDomainData(a){a.fill(window.quiet?0:.25)}}}
   createMediaStreamSource(){return {connect(){},disconnect(){}}}
  }
  stub('geolocation',{watchPosition(ok,fail){
   calls.push('location')
   window.fix=()=>ok({coords:{accuracy:6.6,get latitude(){throw Error('read coordinates')}}})
   window.deny=()=>fail({code:1});return 123
  },clearWatch(id){calls.push('clear '+id)}})
  stub('bluetooth',undefined)
  stub('getGamepads',()=>[{buttons:[{pressed:true}],axes:[1]}])
  for(const api of ['usb','hid','serial'])stub(api,{requestDevice:async()=>[{}],requestPort:async()=>({})})
  window.DeviceMotionEvent=window.DeviceOrientationEvent=class{}
  window.NDEFReader=undefined
  window.BarcodeDetector=undefined
  window.showDirectoryPicker=async()=>({keys:async function*(){yield 'mock'}})
  window.mockReady=true
  let sample=''
  stub('clipboard',{async readText(){return sample},async writeText(v){sample=v}})
  stub('permissions',{async query(){return {state:window.mode==='ok'?'granted':'prompt'}}})
  stub('share',async({text})=>window.shared=text)
  window.Audio=class extends EventTarget{
   async play(){this.dispatchEvent(new Event('ended'))}
   load(){} pause(){} removeAttribute(){}
  }
 }
