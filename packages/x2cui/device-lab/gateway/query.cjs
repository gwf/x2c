const {Client}=require('@modelcontextprotocol/sdk/client/index.js')
const {StdioClientTransport}=require('@modelcontextprotocol/sdk/client/stdio.js')
const [path,name]=process.argv.slice(2)
async function query(){
 const client=new Client({name:'device-lab-client',version:'1.0.0'})
 try{
  await client.connect(new StdioClientTransport({command:'/usr/bin/nc',args:['-U',path]}))
  if(!name)return console.log((await client.listTools()).tools.map(t=>t.name).join('\n'))
  const response=await client.callTool({name,arguments:JSON.parse(process.argv[4]||'{}')})
  if(response.isError)process.exitCode=2
  console.log(response.content[0].text)
 }finally{await client.close()}
}
query().catch(e=>{console.error(e.message);process.exitCode=1})
