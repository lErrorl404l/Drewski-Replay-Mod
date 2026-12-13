// Per-page dictionary for move properties, with lossless integer time offsets.
// The decoder reconstructs the same legacy arrays the animation evaluator already consumes.
const assert = require('node:assert/strict');
function diff(t,previous){
  const d=t-previous;
  if(!Number.isSafeInteger(t)||!Number.isSafeInteger(previous)||Math.abs(t)>16777215||Math.abs(previous)>16777215||Math.abs(d)>16777215||Math.fround(Math.fround(previous)+Math.fround(d))!==t)throw new RangeError('inexact SQF time');
  return d;
}
// The bake writes the engine move-state table as a leading element marked by this
// tag. A page without one keeps the older M366 shape, so old archives still
// decode. The reader in move-reader.sqf carries the same literal as
// DRM_MOVE_TABLE_TAG, and producer/tests/move-pages.cjs fails if the two differ.
const MOVE_TABLE_MARKER='MT1';
const tableOf=rows=>Array.isArray(rows)&&Array.isArray(rows[0])&&rows[0][0]===MOVE_TABLE_MARKER?rows[0][1]:null;
function encodeMoves(raw){
  const page=JSON.parse(raw),tables=tableOf(page),data=tables?page.slice(1):page;
  const defs=[],defIds=new Map(),keys=[],keyIds=new Map(),actors=[];
  const word=(objects,ids,val)=>{const id=JSON.stringify(val);if(!ids.has(id)){ids.set(id,objects.length);objects.push(val);}return ids.get(id)};
  for(const [id,[moves,gestures]] of data){
    let t=0;const m=[[],[],[],[],[],[],[]];
    for(const [start,end,cls,duration,loop,knots,native] of moves){
      m[0].push(diff(start,t));m[1].push(diff(end,start));m[2].push(word(defs,defIds,[cls,duration,loop,native]));m[3].push(knots.length);t=end;
      let kt=start;
      for(const [stamp,phase,speed] of knots){m[4].push(diff(stamp,kt));kt=stamp;m[5].push(phase);m[6].push(speed);}
    }
    t=0;const g=[[],[],[],[],[]];
    for(const [start,end,cls,a,b] of gestures){
      g[0].push(diff(start,t));g[1].push(diff(end,start));g[2].push(word(keys,keyIds,cls));g[3].push(diff(a,start));g[4].push(diff(b,end));t=end;
    }
    actors.push([id,m,g]);
  }
  const result=tables?['M367',tables,defs,keys,actors]:['M366',defs,keys,actors];
  assert.deepEqual(decodeMoves(result),data);
  return Buffer.from(JSON.stringify(result));
}
// Field 1 of an M367 page is the table element, so every other field shifts by one.
function decodeMoves(page){
 const [defs,keys,actors]=page[0]==='M367'?page.slice(2,5):page.slice(1,4);
 return actors.map(([id,m,g])=>{
   let t=0,ki=0;
   const moves=m[0].map((d,i)=>{const start=t+d;t=start+m[1][i];const [cls,dur,loop,native]=defs[m[2][i]],knots=[];let kt=start;
     for(let j=0;j<m[3][i];j++,ki++){kt+=m[4][ki];knots.push([kt,m[5][ki],m[6][ki]]);}
     return [start,t,cls,dur,loop,knots,native];});
   t=0;const gest=g[0].map((d,i)=>{const st=t+d;t=st+g[1][i];return [st,t,keys[g[2][i]],st+g[3][i],t+g[4][i]];});
   return [id,[moves,gest]];
 });
}
function moveTableOf(page){return page[0]==='M367'?page[1]:[];}
module.exports={MOVE_TABLE_MARKER,encodeMoves,decodeMoves,moveTableOf};
