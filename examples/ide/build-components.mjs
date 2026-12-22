// Extract named examples from the x2cui scene registry. Scene bodies
// are excerpts, so retain provenance and flag references to shared state.
import {readFileSync, readdirSync, writeFileSync} from "node:fs";
import {dirname, join} from "node:path";
import {gunzipSync} from "node:zlib";
const root = new URL("../../packages/x2cui/examples/scenes/", import.meta.url);
const components = {};
for (const file of readdirSync(root).filter(f => f.endsWith(".x")).sort()) {
  const source = readFileSync(new URL(file, root), "utf8");
  const scenes = new Map(Array.from(source.matchAll(
    /^static void (scene_\w+)\(Ui ui\) \{\n([\s\S]*?)^\}/gm),
    ([,name,body]) => [name,body.replace(/^  /gm,"").trim()]));
  for (const [,name,fn] of source.matchAll(/\{\s*"(\w+)",\s*(scene_\w+)\s*\}/g)) {
    if (!scenes.has(fn)) throw Error("Missing scene " + fn);
    components[name] = {category:file.slice(0,-2), source:"scenes/" + file,
      example:scenes.get(fn)};
  }
}
// The registry also names C begin calls. Prefer the spelling a developer
// can use in x2c when the scene demonstrates that block.
for (const [key,entry] of Object.entries(components)) {
  const method = key.replace(/_(begin|scope)$/, "");
  if (method !== key && !components[method] && entry.example.includes("ui."+method+" (")) {
    components[method] = entry;
    delete components[key];
  }
}
if (!components.inspector || !components.button) throw Error("Incomplete component index");
// Read the same compiler interfaces and CUI declarations the IDE ships.
// Retain x2c references (&) and variadic parameters, lost in the C ABI.
function apiReference(output) {
  const archive = name => JSON.parse(gunzipSync(readFileSync(join(dirname(output),"ui",name+".gz"))));
  const xi = archive("interfaces")["packages/x2cui/builds/x2cui.xi"];
  const {cui,units} = archive("headers");
  const methods={}, records={}, enums={};
  const typeName = (xiType) => {
    const words=xiType.replaceAll('"','').replaceAll("x2cui__","").split(" ");
    const base=words.pop();
    return [...words.filter(w=>w==="const"),base,...words.filter(w=>w!=="const")
      .map(w=>w==="...."?"@":w==="opt-ref"?"&?":w)].join(" ");
  };
  const source=units["x2cui.x"];
  const collections=new Map();
  for (const [,list,type] of source.matchAll(/\$x2cui\.collection\((\w+), (cui_\w+)\);/g)) {
    methods[list.toLowerCase()]={signature:list+".of([...])",returns:list,element:type};
    collections.set(type,list);
  }
  // The same form table tells the compiler which array counts it can infer.
  const forms=source.split("begin generated forms")[1].split("end generated forms")[0];
  const pairs=new Map(Array.from(forms.matchAll(/\((\w+) ([\d ]+)\)/g),
    ([,name,positions])=>[name,positions.split(" ").map(Number)]));
  const args = new Map();
  for (const [,id,names] of xi.matchAll(/\(arg-names "(x2cui__\w+)"\)\) \(arg-names ([^)]*)\)/g))
    args.set(id,names.replaceAll('"','').split(" "));
  const blocks = new Set(Array.from(xi.matchAll(/\(macrodef \(name Ui\.(\w+)\) \(kind decorator\)/g),m=>m[1]));
  // Only flat method types. Leave nested function signatures to the raw API.
  for (const [,id,owner,method,types,result] of xi.matchAll(
    /\(\("(x2cui__(Ui|App|TextField)_(\w+))"\) \(\(func \(((?:\([^()]*\) ?)*)\)\) ([^()]+)\)\)/g)) {
    const names=args.get(id);
    const params=Array.from(types.matchAll(/\(([^()]*)\)/g),m=>typeName(m[1]));
    if (!names || names.length!==params.length) throw Error("Missing parameter names for "+id);
    const receiver=owner==="Ui" || params[0]===owner;
    const key=owner==="Ui"?method:owner.toLowerCase()+"."+method;
    const call=(receiver?{Ui:"ui",App:"app",TextField:"field"}[owner]:owner)+"."+method;
    const options=/(?:_opts|Options)$|^cui_box$/.test(params.at(-1)) || key==="app.open" ? params.pop() : undefined;
    const parameters=params.map((t,i)=>t+" "+names[i]).slice(receiver?1:0);
    const returns=typeName(result);
    const signature=call+"("+parameters.join(", ")+")";
    methods[key]={signature,returns,options};
    // Pair indexes omit the receiver. Shorten only when every array has
    // a known collection type followed by its own count.
    const arrays=pairs.get(key);
    const collection=i=>collections.get(params[i+1].match(/^(?:const )?(cui_\w+) \*$/)?.[1]);
    if (arrays && arrays.every(i=>/^int /.test(parameters[i+1]) && collection(i))) {
      const short=parameters.slice();
      for (const i of arrays) {
        short[i]=collection(i)+" "+names[i+1];
        short[i+1]=null;
      }
      methods[key].explicitSignature=signature;
      methods[key].signature=call+"("+short.filter(Boolean).join(", ")+")";
    }
    const block=method.replace(/_begin$/,"");
    if (block!==method && blocks.has(block))
      methods[block]={signature:methods[key].signature.replace("_begin("," (")+" { ... }",options,block:true};
  }
  // These decorators have their own argument order in x2cui-containers.x.
  for (const [key,params] of Object.entries({
    table:"String id, columns: {...}", data_grid:"String id, int rows, first, last, columns: {...}",
    kanban_column:"add, String title, int card_count", id:"key", disabled:"bool disabled"
  })) methods[key]={signature:"ui."+key+" ("+params+") { ... }",block:true,options:methods[key+"_begin"]?.options};
  const headers = [cui["cui.h"],cui["cui_app.h"],units["x2cui-containers.x"]].join("\n");
  for (const [,type,body] of headers.matchAll(/typedef enum (cui_\w+)\s*\{([^{}]*)\}/g))
    enums[type]=body.replace(/\/\*[\s\S]*?\*\//g,"").match(/\bCUI_\w+/g) || [];
  // Keep grouped declarations intact (e.g. float min_width, max_width).
  // Only advertise defaults actually documented on the field.
  for (const [,type,body] of headers.matchAll(/typedef struct (cui_\w+|RowOptions)\s*\{([^{}]*)\}/g)) {
    const rows=[];
    let start=0;
    for (const token of body.matchAll(/\/\*([\s\S]*?)\*\/|;/g)) {
      if (token[1]!==undefined) {
        if (rows.length && /^[ \t]*$/.test(body.slice(start,token.index)) && /default|\b0 (?:=|means)/i.test(token[1]))
          rows[rows.length-1]+=" // "+token[1].trim().replace(/\s+/g," ");
      } else {
        const field=body.slice(start,token.index).trim().replace(/\s+/g," ");
        if (field && field!=="int _") rows.push(field);
      }
      start=token.index+token[0].length;
    }
    records[type]=rows;
  }
  if (!methods.slider || !methods.column || !records.cui_slider_opts || !methods.series)
    throw Error("Incomplete x2cui reference");
  return {methods,records,enums};
}
const reference=apiReference(process.argv[2]);
writeFileSync(process.argv[2], "export default "+JSON.stringify(components)+";\nexport const api = "+JSON.stringify(reference)+";\n");
