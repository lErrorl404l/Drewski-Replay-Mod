const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict'),crypto=require('node:crypto');
const {openPbo,unpack,expandPage}=require("./pbo-runtime.cjs");
const {decodeNativePage}=require('./native-carrier.cjs');
const {decodeMoves}=require('./move-pages.cjs');
const {expandCheckpoint}=require('./cap-pack.cjs');
function verify(source,dest,sourceEntries){
 const old=sourceEntries||openPbo(source),rows=openPbo(dest),now=new Map(rows.map(e=>[e.name.toLowerCase(),e]));
 assert.equal(now.size,rows.length);
 function plain(name){
    const e=now.get(name);assert(e,name);const data=unpack(e);
    if(data.toString('utf8',0,15)==='/*DR366*/[]'){
      const compiled=now.get(name+'c');assert(compiled,name);return decodeNativePage(unpack(compiled));
    }
    return expandPage(data);
 }
 function content(name){return expandCheckpoint(plain(name),plain);}
 const result={from:path.basename(source),to:path.basename(dest),pboBytes:fs.statSync(dest).size,allSourceReplayDataBytesEqual:true,originalDataPages:0,originalDataBytes:0,nativeCompiledDataPages:0,compactSchedules:0,atlasPages:0};
 for(const e of old) {
   const name=e.name.toLowerCase();if(!/^replay\\(?:chunks\\|state-blocks\\|manifest\.sqf$|state-layouts\.sqf$)/.test(name))continue;
   const a=expandPage(unpack(e));const b=content(name);assert(a.equals(b),e.name);result.originalDataPages++;result.originalDataBytes+=a.length;
 }
 for(const [name,e] of now){
   if(!name.endsWith('.sqfc'))continue;
   const original=now.get(name.slice(0,-1));assert(original && unpack(original).toString()==='/*DR366*/[]',name);
   const data=decodeNativePage(unpack(e));result.nativeCompiledDataPages++;
   if(name.startsWith('replay\\moves\\')){const table=JSON.parse(data);assert(Array.isArray(table));if(table[0]==='M366'||table[0]==='M367'){const schedule=decodeMoves(table);assert(Array.isArray(schedule));result.compactSchedules++;}}
   if(name.startsWith('replay\\atlas\\')){assert(Array.isArray(JSON.parse(data)));result.atlasPages++;}
 }
 result.sha256=crypto.hash('sha256',fs.readFileSync(dest));return result;
}
module.exports={verify};
if(require.main===module){const [source,dest,out]=process.argv.slice(2);const result=verify(source,dest);if(out)fs.writeFileSync(out,JSON.stringify(result,null,2));console.log(result);}
