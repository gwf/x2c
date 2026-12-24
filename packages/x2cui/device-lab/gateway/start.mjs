import {createServer as https} from 'node:https'
import {createServer as local,isIPv4} from 'node:net'
import {readFileSync,writeFileSync,unlinkSync,existsSync,mkdtempSync} from 'node:fs'
import {join} from 'node:path'
import {randomBytes,randomInt,randomUUID} from 'node:crypto'
import {execFileSync} from 'node:child_process'
import {createRequire} from 'node:module'
import {reads,writes,checks} from './tools.mjs'
const require=createRequire(import.meta.url)
const ws=require('ws')
const {McpServer}=require('@modelcontextprotocol/sdk/server/mcp.js')
const {StdioServerTransport}=require('@modelcontextprotocol/sdk/server/stdio.js')
const z=require('zod')
const QR=require('qrcode-terminal/vendor/QRCode')
const test=process.argv[2]==='--test'
const ip=test?'127.0.0.1':process.argv[2]||'127.0.0.1'
if(!isIPv4(ip)||!/^((127|10)\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)/.test(ip))
 throw Error('Specify a loopback or private IPv4 address')
const port=test?48443:8443, host=ip+':'+port, origin='https://'+host
process.umask(0o077)
const dir=mkdtempSync('/tmp/lab-mcp-')
const socketPath=join(dir,'agent.sock')
const invite=randomBytes(24).toString('hex')
const session=randomUUID()
const code=String(randomInt(10000000,100000000))
writeFileSync(join(dir,'pair.code'),code)
let attempts=8
const url=origin+'/#pair='+invite
if(test)writeFileSync(join(dir,'test.url'),url)
const qr=new QR(-1,0)
qr.addData(url)
qr.make()
const width=qr.getModuleCount()+8
let bitmap='P1\n'+width+' '+width+'\n'
for(let y=0;y<width;y++){
 for(let x=0;x<width;x++)
  bitmap+=x>=4&&y>=4&&x<width-4&&y<width-4&&qr.isDark(y-4,x-4)?'1 ':'0 '
 bitmap+='\n'
}
execFileSync('ffmpeg',['-loglevel','error','-f','image2pipe','-vcodec','pbm','-i','-','-vf','scale=iw*10:ih*10:flags=neighbor','-frames:v','1',join(dir,'pair.png')],{input:bitmap})
const ca=execFileSync('mkcert',['-CAROOT'],{encoding:'utf8'}).trim()
for(const f of ['rootCA.pem','rootCA-key.pem'])if(!existsSync(join(ca,f)))throw Error('Existing trusted CA required')
const key=join(dir,'key.pem'),cert=join(dir,'site.pem')
let server
try{
 execFileSync('mkcert',['-key-file',key,'-cert-file',cert,ip],{stdio:'pipe'})
 server=https({key:readFileSync(key),cert:readFileSync(cert)})
}finally{if(existsSync(key))unlinkSync(key)}

const assets=new Map()
for(const file of ['index.html','host.js','panel.html','device.js','device.wasm','marker.js','notes.wav','file-picker.mjs','link.mjs','tools.mjs']){
 const folder=['link.mjs','tools.mjs'].includes(file)?'./':'../../builds/device-lab/'
 let data=readFileSync(new URL(folder+file,import.meta.url))
 if(file==='index.html'){
  const html=data.toString()
  if(!html.includes("connect-src 'none'"))throw Error('Check snapshot policy')
  data=Buffer.from(html.replace("connect-src 'none'",'connect-src wss://'+host+'/diagnostics')
    .replace('<title>','<meta name="lab-gateway" content="interactive" data-session="'+session+'"><title>'))
 }
 assets.set('/'+file,data)
}
server.on('request',(req,res)=>{
 const name=req.url==='/'?'/index.html':req.url
 let data=assets.get(name)
 if(req.headers.host!==host||!data||!['GET','HEAD'].includes(req.method))return res.writeHead(404).end()
 const mime={js:'text/javascript',mjs:'text/javascript',html:'text/html',wasm:'application/wasm',wav:'audio/wav'}
 const headers={'Content-Type':mime[name.split('.').pop()],'Accept-Ranges':'bytes','Cache-Control':'no-store',
  'X-Frame-Options':name==='/panel.html'?'SAMEORIGIN':'DENY','Cross-Origin-Resource-Policy':'same-origin','Referrer-Policy':'no-referrer'}
 const range=/^bytes=(\d+)-(\d*)$/.exec(req.headers.range)
 if(range){
  const a=+range[1],b=Math.min(data.length-1,Number(range[2]||data.length-1))
  if(a>b)return res.writeHead(416).end()
  headers['Content-Range']='bytes '+a+'-'+b+'/'+data.length
  data=data.subarray(a,b+1)
 }
 headers['Content-Length']=data.length
 res.writeHead(range?206:200,headers).end(data)
})

let phone,owner
const pending=new Map()
const channel=new ws.WebSocketServer({noServer:true,maxPayload:256*1024,perMessageDeflate:false})
server.on('upgrade',(req,socket,head)=>{
 if(req.headers.host!==host||req.headers.origin!==origin||req.url!=='/diagnostics')return socket.destroy()
 channel.handleUpgrade(req,socket,head,peer=>{
  const timer=setTimeout(()=>peer.terminate(),5000)
  peer.on('error',()=>peer.terminate())
  peer.on('close',()=>{
   clearTimeout(timer)
   if(phone===peer){
    phone=null
    for(const finish of pending.values())finish(null,'Phone disconnected')
   }
  })
  peer.once('message',frame=>{
   let hello
   try{hello=JSON.parse(frame.toString())}catch{return peer.close(1008)}
   if(typeof hello?.reconnect!=='string'||!/^[a-f0-9-]{36}$/.test(hello.reconnect))return peer.close(1008)
   if(owner){
    if(hello.reconnect!==owner)return peer.close(1008)
   }else if(hello.invite!==invite){
    if(!attempts||typeof hello.code!=='string')return peer.close(1008)
    attempts--
    if(hello.code!==code)return peer.close(1008)
   }
   owner=hello.reconnect
   clearTimeout(timer)
   if(phone){
    for(const finish of pending.values())finish(null,'Phone reconnected')
    phone.terminate()
   }
   phone=peer
   peer.send(JSON.stringify({ready:true}))
   peer.on('message',frame=>{
    if(phone!==peer)return
    try{
     const {id,result,error}=JSON.parse(frame.toString())
     if(error)return pending.get(id)?.(null,String(error))
     if(result!==undefined)pending.get(id)?.(result)
    }catch{peer.close(1008)}
   })
  })
 })
})

function request(name,signal,args={}){
 return new Promise(resolve=>{
  const id=randomUUID()
  const timeout=setTimeout(()=>finish(null,'Page did not answer. Bring Device Lab to the foreground.'),5000)
  function cancel(){finish(null,'Cancelled')}
  function finish(value,error){
   pending.delete(id)
   signal.removeEventListener('abort',cancel)
   clearTimeout(timeout)
   const text=error||(typeof value==='string'?value:JSON.stringify(value))
   resolve({isError:!!error,content:[{type:'text',text}]})
  }
  if(!phone||phone.readyState!==ws.OPEN)return finish(null,'No connected foreground page')
  if(pending.size>=16)return finish(null,'Too many pending requests')
  pending.set(id,finish)
  signal.addEventListener('abort',cancel,{once:true})
  phone.send(JSON.stringify({id,name,args}))
 })
}
// One MCP session per local client. No TCP listener for MCP.
const schemas={
 lab_select:{title:z.string().min(1).max(48)},
 lab_sequence:{titles:z.array(z.enum(checks)).min(1).max(checks.length)},
 lab_configure:{raw:z.boolean(),explicit:z.boolean()}
}
const clients=local(socket=>{
 const mcp=new McpServer({name:'device-lab',version:'1.0.0'})
 for(const [name,description] of Object.entries(reads)){
  mcp.registerTool(name,{description,annotations:{readOnlyHint:true,destructiveHint:false,openWorldHint:false}},
   ({signal})=>request(name,signal))
 }
 for(const [name,description] of Object.entries(writes)){
  const inputSchema=schemas[name]||{}
  mcp.registerTool(name,{description,inputSchema,annotations:{readOnlyHint:false,destructiveHint:name==='lab_reset',openWorldHint:true}},
   (args,{signal})=>request(name,signal,args))
 }
 socket.on('close',()=>mcp.close())
 mcp.connect(new StdioServerTransport(socket,socket)).catch(()=>socket.destroy())
})
clients.listen(socketPath,()=>server.listen(port,ip,()=>{
 console.log('Ready',dir,origin,new Date().toISOString())
}))
setTimeout(()=>process.exit(0),2*60*60*1000)
