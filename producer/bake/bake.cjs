const fs=require('fs'),path=require('path'),assert=require('assert/strict'),crypto=require('crypto');
const C=require('./lib/pose-codec.cjs'),G=require('./lib/gaze.cjs'),F=require('./lib/formats.cjs');
const pivots=require('./lib/bind-pivots.json');
const names=require('../portable/lib/animation-names.json'),native=new Map(names.map((name,index)=>[name,index])),{windows,mapping,knots}=require('./timing.cjs'),{simplify}=require('./decimate.cjs');
const {readTracks}=require('./lib/read-tracks.cjs');
const upper=['spine','spine1','neck','neck1','head'];
const stance=[...upper,'pelvis','leftupleg','leftleg','leftfoot','lefttoebase','rightupleg','rightleg','rightfoot','righttoebase','spine2','spine3','leftshoulder','rightshoulder','leftarm','rightarm','leftforearm','rightforearm','lefthand','righthand','weapon'];
const ids=stance.map(n=>C.names.indexOf(n)), fitted=stance.map(n=>pivots[n].p95<.01 && Math.hypot(...pivots[n].centre)>.02);
const compress=require('../portable/lib/native-pack.cjs'),{MOVE_TABLE_MARKER}=require('../portable/lib/move-pages.cjs');
function half(x){const sign=x<0?32768:0;x=Math.abs(x);if(x<2**-14)return sign+Math.round(x*2**24);const e=Math.floor(Math.log2(x));return sign+((e+15)<<10)+Math.round((x/2**e-1)*1024);}
// The accepted five-frame filter operates independently on each joint.
// Computing only the output mask avoids filtering fingers and face vertices.
function filtered(raw,i,wide){
 const mid=raw[i+2],poses=[raw[i+1]?(raw[i]||raw[i+1]):mid,raw[i+1]||mid,mid,raw[i+3]||mid,raw[i+3]?(raw[i+4]||mid):mid];
 const result=Buffer.allocUnsafe((wide?stance:upper).length*14);
 for(let j=0;j<result.length/14;j++){
    const k=ids[j]*7;let a=Array.from(poses[0].subarray(k,k+7));
    for(let p=1;p<5;p++){
       if(poses[p]===poses[0] && poses.slice(0,p).every(v=>v===poses[0]))continue;
       const b=poses[p].subarray(k,k+7),f=[0,4/5,6/11,4/15,1/16][p],g=1-f;
       const h=a[0]*b[0]+a[1]*b[1]+a[2]*b[2]+a[3]*b[3]<0?-f:f;
       const q=[0,1,2,3].map(l=>a[l]*g+b[l]*h),m=1/Math.sqrt(q[0]**2+q[1]**2+q[2]**2+q[3]**2);for(let l=0;l<4;l++)q[l]*=m;
       const tr=[4,5,6].map(l=>a[l]*g+b[l]*f);
       if(fitted[j]){const pivot=pivots[stance[j]].centre,x=C.rot(a,pivot),y=C.rot(b,pivot),z=C.rot(q,pivot);for(let l=0;l<3;l++)tr[l]+=g*x[l]+f*y[l]-z[l];}
       a=[...q,...tr];
    }
    const at=j*14;
    for(const [l,v] of [-a[0],a[2],-a[1],a[3]].entries())result.writeInt16LE(Math.round(v*16384),at+2*l);
    for(const [l,v] of [-a[4],a[6],-a[5]].entries())result.writeUInt16LE(half(v),at+8+2*l);
 }
 return result;
}
const {parseData}=require('./lib/sqf-data.cjs');
const read=(root,f)=>parseData(fs.readFileSync(path.join(root,f),'utf8'));
// The export names its own move-state table; an older export has no such page.
const moveStates=root=>{const f=path.join(root,'move-states.sqf');return fs.existsSync(f)?read(root,'move-states.sqf'):[];};
// The recorded table gives each state's file, speed and loop flag, so the bake
// reads what the running game reported instead of a snapshot of one install.
const moveTable=root=>{const table=new Map();
 for(const [, ,rows] of moveStates(root))for(const [name,file,speed,looped] of rows){
  const key=String(name).toLowerCase();
  if(!table.has(key))table.set(key,{file,speed,looped});
 }
 return table;
};
function bake(root,work,g){
 const idx=0,table=moveTable(root);
 // A capture made before the recorder wrote the move table names no state file
 // or speed. Baking it would write a replay with no animation, so stop here.
 if(!table.size)throw new Error('This capture carries no move table, so its replay would have no animation. Record the round with the current recorder and convert that log.');
 const out=path.join(work,'animation',String(g));
 fs.mkdirSync(out,{recursive:true});const manifest=read(root,'manifest.sqf'),from=240000*g,to=Math.min(manifest[3],from+240000);
 const shots=new Map();for(let i=g*16;i<Math.min(manifest[5],(g+1)*16);i++){for(const [,r] of read(root,'chunks/'+i+'.sqf')[6])if(r[0]==='f'&&r[3]==='shot'){if(!shots.has(r[2]))shots.set(r[2],[]);shots.get(r[2]).push(r[1]);}}
 const pages=[],defs=[],laws=[],used=new Set(),recorded=new Set(),gestures=new Set(),cache=new Map();let poses=0;
 for(const [id,src] of readTracks(root,from,to,false)){
   for (const [,state] of src.states) {
     if(typeof state[4]==='string' && state[4]) recorded.add(state[4]);
     if(typeof state[24]==='string' && state[24]) gestures.add(state[24]);
   }
   if(!src.poses.length)continue;
   const {segments,calculate}=G.track(src,table,native),moves=[],gest=[],adjust=[],ranges=windows(src.states);
   for(let i=0;i<segments.length;i++){const s=segments[i];if(!s.use)continue;const n=native.get(s.name);
     const v=s.knots.map(r=>[r[1],+r[8][0].toFixed(5),+r[8][2].toFixed(4)]);
     const walking=/^amovp(?:erc|knl|pne)m(?:wlk|run|spr|eva|tac)/.test(s.name)&&!s.name.includes('_');
     const loop=s.use.loop||(walking&&(table.get(s.name)?.looped===undefined||v.some((r,j)=>j&&v[j-1][1]-r[1]>.5)));
     moves.push([s.t,segments[i+1]?.t??to+16000,'DR365N'+n,+(1000*s.use.duration).toFixed(3),loop,knots(v,loop),s.name]);used.add(n);
   }
   if(!moves.length)continue;
   const step=1000/30;
   for(let begin=from;begin<to;begin+=30000){
     const finish=Math.min(begin+30000,to),count=Math.round((finish-begin)/step);
     if(src.poses[0][1]>finish+70 ||src.poses.at(-1)[1]+100<begin-70 ||!moves.some(r=>r[0]<=finish+70&&r[1]>=begin-70))continue;
     const raw=Array.from({length:count+5},(_,i)=>calculate(begin+(i-2)*step));
     const filteredFull=new Map();
     function fullAt(i){if(filteredFull.has(i))return filteredFull.get(i);const mid=raw[i+2];if(!mid)return;let p=raw[i+1]?(raw[i]||raw[i+1]):mid,w=1;for(const [off,k] of [[-1,4],[0,6],[1,4],[2,1]]){p=C.mix(p,off===2&&!raw[i+3]?mid:raw[i+off+2]||mid,k/(w+k));w+=k;}filteredFull.set(i,p);return p;}
     const active=ranges.filter(([a,b])=>a<finish+70&&b>begin-70);
     for(let i=0;i<=count;){
       if(!raw[i+2]){i++;continue}
       const first=i;while(i+1<=count&&raw[i+3])i++;
       const last=i++;if(first===last)continue;
       const start=begin+first*step,end=begin+last*step;
       for(const [a,b] of active){const l=Math.max(a,Math.round(start)),r=Math.min(b,Math.round(end));if(r-l<100)continue;
         const pins=[l,...new Set((shots.get(id)||[]).filter(t=>t>l&&t<r)),r];
         // Supply only the frames touched by the retiming window, plus both interpolation endpoints.
         const lo=Math.max(first,Math.floor((l-begin)/step)-1),hi=Math.min(last,Math.ceil((r-begin)/step)+1);
         const clip={frames:[],times:[],anchors:new Map()};for(let k=lo;k<=hi;k++){clip.frames.push(fullAt(k));clip.times.push((begin+k*step-start)/(end-start));}
         for(let k=1;k<pins.length;k++){const w=mapping(pins[k-1],pins[k],clip,[0,0,'',start,end],src.poses);if(w)adjust.push(w);}
       }
       const wideAt=k=>active.some(([a,b])=>begin+(k+.5)*step>=a-66&&begin+(k+.5)*step<=b+66);
       for(let k=first;k<last;){
         const lo=k,wide=wideAt(k);while(k+1<last&&wideAt(k+1)===wide)k++;k++;
         const frames=[],times=[];for(let t=lo;t<=k;t++){frames.push(filtered(raw,t,wide));times.push((t-lo)/(k-lo));}poses+=frames.length;
         const {keep}=simplify(frames,times),phases=Buffer.allocUnsafe(keep.length*4);keep.forEach((v,j)=>phases.writeFloatLE(times[v],j*4));
         const bytes=F.writeBmtr({flag:0,motion:Buffer.alloc(12),unused:0,bones:wide?stance:upper,props:[],phases,frames:keep.map(n=>frames[n])});
         const key=crypto.createHash('sha256').update(bytes).digest('hex')+'_'+(k-lo);
         let name=cache.get(key);if(!name){const seq=defs.length,file='a\\'+g+'_'+seq+'.rtm';name='DR365B'+idx+'G'+g+'A'+seq;const packed=compress(bytes);const small=packed.length<bytes.length;
           fs.writeFileSync(path.join(out,seq+'.bin'),small?packed:bytes);defs.push({name,file,wide,seconds:((k-lo)*step/1000).toFixed(6),raw:small?bytes.length:0});cache.set(key,name);}
         const l=Math.round(begin+lo*step),r=Math.round(begin+k*step);
         gest.push([l,r,name,l,r]);
       }
     }
   }
   if(gest.length)pages.push([id,[moves,gest]]);if(adjust.length)laws.push([id,adjust]);
 }
 // A leading element marked MOVE_TABLE_MARKER carries the engine move-state table
 // this group recorded, filtered to the states this group played. An older export
 // has no table and its page keeps the previous shape exactly.
 const played=new Set([...recorded].map(s=>s.toLowerCase()));
 const tables=moveStates(root).map(([name,count,rows])=>[name,count,rows.filter(r=>played.has(String(r[0]).toLowerCase()))]);
 fs.writeFileSync(path.join(out,'page.sqf'),JSON.stringify(tables.length?[[MOVE_TABLE_MARKER,tables]].concat(pages):pages));
 fs.writeFileSync(path.join(out,'result.json'),JSON.stringify({defs,laws,used:[...used],recorded:[...recorded],gestures:[...gestures],poses}));return poses;
}
module.exports={bake};
