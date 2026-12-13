# Vanilla capture: what the bake lost and gained

The retail fixture pair (`server-m367.rpt` and `smoke-m367.aar.gz` from
`/home/matt/.omo/evidence/task-fixture-engine-walk/`) converted twice:

- **baseline**: base commit `9e91e49`, which still reads
  `producer/bake/lib/motion-config.json`. Receipt: `receipts/baseline.json`.
- **recorded table**: this branch (`b8afaae` or later on
  `bake/move-table-from-capture`). Receipt: `receipts/recorded-table.json`.

Both trees were built and converted with these exact commands, run in a
worktree of that commit:

```
pwsh -NoProfile -File scripts/publish-cli.ps1 -Runtime linux-x64
producer/cli/bin/linux-x64/drewski-replay convert \
  --input /home/matt/.omo/evidence/task-fixture-engine-walk/server-m367.rpt \
  --out /tmp/opencode/ew13-base-retail --game "/ext/SteamLibrary/steamapps/common/Arma 3"
```

The baseline used `git worktree add -b base/ew13-baseline2 /ext/Development/wt-ew13-base 9e91e49`.
That worktree and its output folder were removed after the receipts were
copied here, so the receipt is reproduced by repeating those three commands.
The recorded-table run used the output folder `/tmp/opencode/ew13-new-retail`
and the same build command in this worktree.

## Receipts

| field | baseline | recorded table |
| --- | --- | --- |
| bytes | 228,534 | 228,330 |
| sha256 | 39ffedde…bf83a | 22020689…ef87b8b |
| bankSha256 | f80bc65f…0e278 | c7757745…f5c35c2 |
| sourceCurves | 7 | 7 |
| nativeFiles | 7 | 7 |
| nativeSchedules | 1 | 1 |
| correctionStates | 7, identical list | 7, identical list |

`sourceSha256` is identical, so both runs read the same recording.

## The claim, scoped to this fixture's baked definitions

The claim covers only the seven definitions this fixture bakes. It does not
describe the 5,575-state table as a whole, and this task does not measure that
table beyond what the page records.

Within those seven definitions:

- the actor schedule is identical,
- the recorded move-state table in the page is identical (9 rows),
- four definitions differ, and only in the loop flag:

```
[["DRNative604",0,false,"aidlpercmstpsraswrfldnon_ai"],["DRNative1144",3631.61,false,"amovpercmwlkslowwrfldf_ver2"],["DRNative1464",0,false,"amovpknlmstpslowwrfldnon"],["DRNative626",0,false,"aidlpknlmstpslowwrfldnon_ai"]]   baseline
[["DRNative604",0,true,"aidlpercmstpsraswrfldnon_ai"],["DRNative1144",3631.61,true,"amovpercmwlkslowwrfldf_ver2"],["DRNative1464",0,true,"amovpknlmstpslowwrfldnon"],["DRNative626",0,true,"aidlpknlmstpslowwrfldnon_ai"]]    recorded table
```

The snapshot left the flag unset, so the bake wrote `false`. The recorded table
carries the game's own `looped` value. The byte count follows from that: a
loop flag changes the knot interpolation the page stores.

## The command that produced the comparison

The two PBOs are not tracked (`*.pbo` is in `.gitignore`). Rebuild them with the
two convert commands above, then run:

```
node -e "
const fs=require('fs'),path=require('path');
const {openPbo,unpack}=require('./producer/portable/lib/pbo-runtime.cjs');
const {decodeNativePage}=require('./producer/portable/lib/native-carrier.cjs');
function page(dir){const pbo=fs.readdirSync(dir).find(f=>f.endsWith('.pbo'));
 const e=new Map(openPbo(path.join(dir,pbo)).map(x=>[x.name.toLowerCase(),x]));
 return JSON.parse(decodeNativePage(unpack(e.get('replay\\\\moves\\\\0.sqfc'))));}
const a=page(process.argv[1]),b=page(process.argv[2]);
const da=a[2],db=b[2],key=d=>JSON.stringify(d),sa=new Set(da.map(key)),sb=new Set(db.map(key));
console.log('actors identical',JSON.stringify(a[4])===JSON.stringify(b[4]));
console.log('table identical',JSON.stringify(a[1])===JSON.stringify(b[1]));
console.log('only baseline',JSON.stringify(da.filter(d=>!sb.has(key(d)))));
console.log('only recorded',JSON.stringify(db.filter(d=>!sa.has(key(d)))));
" <baseline folder> <recorded-table folder>
```
