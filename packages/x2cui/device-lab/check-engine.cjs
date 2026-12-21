const {chromium}=require('playwright')
;(async()=>{
 const b=await chromium.launch({executablePath:process.env.LAB_CHROMIUM,args:["--mute-audio",'--enable-unsafe-swiftshader']})
 try{
 const p=await b.newPage({viewport:process.env.DESKTOP?{width:1200,height:800}:{width:375,height:780}})
 const assert=require('node:assert/strict')
 const errors=[]
 p.on('pageerror',e=>errors.push(e.message))
 p.on('request',r=>{if(!r.url().startsWith('http://127.0.0.1:48762/')) errors.push('external request')})
 await p.addInitScript(()=>{
  Object.defineProperty(navigator,'mediaDevices',{value:{async getUserMedia(){
    const ctx=new AudioContext(),osc=ctx.createOscillator(),sink=ctx.createMediaStreamDestination()
    osc.connect(sink);osc.start();await ctx.resume()
    window.fake=ctx
    return sink.stream
  }}})
  Object.defineProperty(navigator,'permissions',{value:{async query(){return {state:'prompt'}}}})
 })
 await p.goto('http://127.0.0.1:48762/')
 p.setDefaultTimeout(9500)
 for(const i of [1,4,5]){
  await p.waitForFunction(()=>window.lab?.fields)
  await p.evaluate(i=>{lab.jump=i},i)
  await p.waitForFunction(i=>lab.fields[1]===['','Microphone','','','Generated sound','Audio file'][i],i)
  await p.click('#run')
  if(i===1){
   await p.waitForFunction(()=>lab.fields[3]==='Measured')
   await p.evaluate(()=>fake.close())
  }else{
   await p.getByText('Unsure',{exact:true}).click()
   await p.waitForFunction(()=>lab.fields[3]==='Reported')
  }
  console.log(await p.evaluate(()=>lab.fields.slice(1)))
 }
 await p.click('#review')
 console.log((await p.innerText('#preview')).split('\n').filter(s=>s.includes('Audio clock')||s.includes('Audio file ')))
 assert.deepEqual(errors,[])
 }finally{await b.close()}
})()
