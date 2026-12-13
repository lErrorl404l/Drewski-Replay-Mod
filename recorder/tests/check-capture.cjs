// Verify the converter's decoded archive for RecorderSmoke.VR against its RPT.
// Usage: node check-capture.cjs server.rpt exported.aar.gz [replay.pbo]
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const assert = require('node:assert/strict');
const [rpt, archive, replayPbo] = process.argv.slice(2);
if (!rpt || !archive) throw new Error('Supply the smoke test RPT and its converted AAR archive.');
const log = fs.readFileSync(rpt, 'utf8');
const actors = log.match(/DRQA_ACTORS\|(true|false)\|(\d+)\|([^|]+)\|(\d+)\|([^"\r\n]+)/);
assert.ok(actors && log.includes('DRQA_DONE'), 'Engine fixture did not finish');
const [, ace, soldierId, soldierClass, vehicleId, vehicleClass] = actors;
const capabilities = Array.from(log.matchAll(/DREWSKI_CAPTURE_CAPS\|v2\|game=(\d+)\|build=(\d+)\|tickMs=(\d+)\|writer=(\w+)/g));
assert.equal(capabilities.length, 1, 'Expected one startup record in this single-round RPT');
const [,game,build,tickMs,writer] = capabilities[0];
assert.equal(Number(tickMs),50);
assert.equal(writer,'rpt');
const decoded = zlib.gunzipSync(fs.readFileSync(archive)).toString('utf8').trim().split(/\r?\n/).map(JSON.parse);
if (log.includes('DRQA_LONG_SHOT|')) {
    const field='DRQA_'+ 'A'.repeat(113);
    const identity=Buffer.from([field,field,field,field,'1'].join('|'),'ascii');
    const packed=[];
    for (let i=0; i<identity.length; i+=2) packed.push(identity[i]*128+(identity[i+1] || 0));
    const shot=decoded.find(row => row[0]==='s' && row[3]===812345);
    assert.ok(log.includes('""sx""') && shot,'Long shot did not survive the compact RPT writer');
    assert.deepEqual(shot.slice(4),[12000,12500,150,0,100,0,-1,...packed]);
}
assert.equal(decoded.find(row => row[0] === 'replaySchema')[2], 0.05);
const records = decoded.filter(row => row[0] === 'rs');
const revisions = new Map();
for (const [tag, ms, id, owner, revision, kind, index, count, bytes] of records) {
    const key = [ms, id, owner, revision, kind].join(',');
    if (!revisions.has(key)) revisions.set(key, { ms, id, kind, parts: Array(count).fill(null) });
    const { parts } = revisions.get(key);
    assert.equal(parts[index], null, 'Duplicate state fragment');
    parts[index] = bytes;
}
const states = Array.from(revisions.values(), row => {
    assert.ok(row.parts.every(part => Array.isArray(part)), 'Incomplete state fragment set');
    return { ...row, value: JSON.parse(String.fromCodePoint(...row.parts.flat())) };
}).sort((a,b) => a.ms - b.ms);
const visual = states.filter(row => row.kind === 0 && row.id === Number(soldierId));
const down = visual.find(row => row.value[2] === 'INCAPACITATED');
const up = visual.find(row => down && row.ms > down.ms && row.value[2] === 'HEALTHY');
assert.ok(down && up, 'Native life state transition missing from the recording');
assert.equal(down.value[5], true, 'Incapacitated life state did not set the unconscious field');
assert.equal(up.value[5], false, 'The unconscious field did not clear on recovery');
assert.ok(visual.some(row => row.value[10] === Number(vehicleId) && row.value[11][0].toLowerCase() === 'driver'), 'Missing recorded attachment to the driver seat');
assert.ok(states.some(row => row.kind === 0 && row.id === Number(vehicleId) && row.value[17] === true), 'Missing engine-on state');
assert.ok(decoded.some(row => row[0] === 'entity' && row[6] === vehicleClass), 'Vehicle class missing');
assert.ok(decoded.some(row => row[0] === 'entity' && row[6] === soldierClass), 'Soldier class missing');

// The move-state table is the feature this gate guards. A capture without it
// replays no animation, so an absent or empty table fails here.
const textOf = value => {
    if (typeof value === 'string') return value;
    if (Array.isArray(value)) return value.map(code => String.fromCodePoint(code)).join('');
    return null;
};
const moveTables = decoded.filter(row => row[0] === 'moveTable');
assert.equal(moveTables.length, 1, 'Expected one moveTable record in this single-round capture');
const moveTableName = textOf(moveTables[0][2]);
const declaredStates = moveTables[0][3];
assert.equal(moveTableName, 'CfgMovesMaleSdr', 'Recorded table is "' + moveTableName + '", not CfgMovesMaleSdr');
assert.ok(Number.isInteger(declaredStates) && declaredStates >= 4000,
    'The move table declares ' + declaredStates + ' states, below the 4000 floor');
const moveStates = decoded.filter(row => row[0] === 'moveState');
// One percent covers a tail row dropped when the server stops mid-write.
const tolerance = Math.max(1, Math.floor(declaredStates / 100));
assert.ok(moveStates.length >= 4000, 'Recorded ' + moveStates.length + ' move states, expected at least 4000');
assert.ok(Math.abs(declaredStates - moveStates.length) <= tolerance,
    'Recorded ' + moveStates.length + ' move states against ' + declaredStates +
    ' declared, outside the 1 percent tolerance of ' + tolerance + ' rows');
const modStateName = /^(rhs|ace|cba|cup|tfar)/i;
const modStates = [];
for (const [, tableIndex, stateName, file, speed, looped] of moveStates) {
    const name = textOf(stateName);
    const source = textOf(file);
    assert.ok(name, 'A moveState record under table ' + tableIndex + ' has no state name');
    assert.ok(source, 'Move state ' + name + ' has no animation file');
    assert.ok(typeof speed === 'number' && Number.isFinite(speed),
        'Move state ' + name + ' has a non-finite speed of ' + speed);
    assert.equal(typeof looped, 'boolean', 'Move state ' + name + ' has a non-boolean looped field of ' + looped);
    if (modStateName.test(name)) modStates.push(name);
}
// The RPT holds no mod list, so the recorded entity classes decide whether a
// mod state must appear.
const rhsEntities = decoded.filter(row => row[0] === 'entity' && typeof row[6] === 'string' && /^rhs/i.test(row[6]));
if (rhsEntities.length) {
    assert.ok(modStates.length, 'RHS entities were recorded, but the move table holds no RHS state');
}

// The exported replay must carry the recorded table, or the viewer replays
// with the vanilla table and plays the wrong animation.
let movePageTag = null;
let movePageRows = 0;
let movePageActors = 0;
let movePageCount = 0;
if (!replayPbo) {
    console.log('Move page check skipped: no exported replay PBO was given.');
} else {
    const { openPbo, unpack, expandPage } = require(path.join(__dirname, '..', '..', 'producer/portable/lib/pbo-runtime.cjs'));
    const { decodeNativePage } = require(path.join(__dirname, '..', '..', 'producer/portable/lib/native-carrier.cjs'));
    const entries = openPbo(replayPbo);
    const pages = entries.filter(entry => /^replay\\moves\\\d+\.sqf(c)?$/i.test(entry.name))
        .sort((a, b) => a.name.localeCompare(b.name));
    if (!pages.length) {
        const found = entries.filter(entry => /^replay\\/i.test(entry.name)).map(entry => entry.name).slice(0, 20);
        throw new Error('No replay\\moves\\<n>.sqf page in ' + replayPbo + '. Members found: ' + (found.join(', ') || 'none'));
    }
    // Every moves page in the PBO must carry the table. A multi-group replay
    // writes one page per group, and one silent page plays the wrong clip.
    let pagesChecked = 0;
    for (const pageEntry of pages) {
        const bytes = unpack(pageEntry);
        // A packed page writes a marker member under the .sqf name and the
        // decoded page beside it under .sqfc. Check the page once, not twice.
        if (/\.sqf$/i.test(pageEntry.name) && bytes.toString('utf8', 0, 11) === '/*DR366*/[]') continue;
        let page;
        if (!/\.sqfc$/i.test(pageEntry.name) && bytes.toString('utf8', 0, 11) !== '/*DR366*/[]') {
            page = JSON.parse(expandPage(bytes).toString('utf8'));
        } else {
            const compiled = entries.find(entry => entry.name.toLowerCase() === pageEntry.name.replace(/\.sqf$/i, '.sqfc').toLowerCase());
            if (!compiled) throw new Error('The page ' + pageEntry.name + ' is a placeholder and no compiled page sits beside it');
            page = JSON.parse(decodeNativePage(unpack(compiled)).toString('utf8'));
        }
        if (page[0] !== 'M367') {
            throw new Error('The move page ' + pageEntry.name + ' carries ' + page[0] + ' and no recorded move-state table');
        }
        const table = page[1];
        if (!Array.isArray(table) || !Array.isArray(table[0])) {
            throw new Error('The M367 page ' + pageEntry.name + ' lists no move table');
        }
        if (table[0][0] !== moveTableName) {
            throw new Error('The move page ' + pageEntry.name + ' names table ' + table[0][0] + ' but the capture recorded ' + moveTableName);
        }
        // The bake filters the page table to the states this group played.
        const rows = Array.isArray(table[0][2]) ? table[0][2].length : 0;
        if (rows < 1) {
            throw new Error('The move page ' + pageEntry.name + ' carries the table ' + moveTableName + ' with no state row');
        }
        if (!pagesChecked) {
            movePageTag = page[0];
            movePageRows = rows;
            movePageActors = Array.isArray(page[4]) ? page[4].length : 0;
        }
        pagesChecked++;
    }
    movePageCount = pagesChecked;
}
const longNames = Array.from(log.matchAll(/DRQA_LONG\|(\d+)\|([^|]+)\|([^"\r\n]+)/g));
for (const [, id, intendedClass, intendedName] of longNames) {
    const identity = states.find(row => row.kind === 4 && row.id === Number(id))?.value;
    assert.deepEqual(identity?.slice(0,2),[intendedClass,intendedName]);
    const discovery = decoded.find(row => row[0] === 'entity' && row[2] === Number(id));
    assert.ok(discovery);
    if (intendedClass.length < 100) assert.equal(discovery[6],intendedClass);
}
if (longNames.length) {
    assert.equal(longNames.length,3);
    assert.equal(new Set(longNames.map(row => row[2])).size,3);
    assert.equal(new Set(longNames.map(row => row[2].slice(0,48))).size,1);
}
const inventories = states.filter(row => row.id === Number(soldierId) && row.kind === 1).map(row => JSON.stringify(row.value).toLowerCase());
if (ace === 'true') assert.ok(inventories.some(s => s.includes('ace_fielddressing')), 'ACE equipment missing');
const radio = log.match(/DRQA_RADIO\|([^"\r\n]+)/);
if (radio) assert.ok(inventories.some(s => s.includes(radio[1].toLowerCase())), 'TFAR backpack class missing');
const gesture = log.match(/DRQA_GESTURE\|([^|]+)\|([^"\r\n]+)/);
if (gesture) {
    assert.equal(gesture[1].toLowerCase(),gesture[2].toLowerCase(),'Engine never entered requested gesture');
    assert.ok(visual.some(row => row.value[24].toLowerCase() === gesture[2].toLowerCase()), 'Observed gesture missing');
}
assert.equal(decoded.findLast(row => row[0] === 'end')?.[2], 0, 'No complete loss-free server trailer');
console.log(JSON.stringify({
    archiveRecords: decoded.length, richMotion: decoded.filter(row => row[0] === 'rm').length,
    visualRevisions: visual.length, soldierClass, vehicleClass, downMs: down.ms, recoveryMs: up.ms,
    build: game + '.' + build, ace: ace === 'true',
    backpack: radio?.[1], observedGesture: gesture?.[2], longIdentifiers: longNames.map(row => row[2].length),
    moveTableName, moveStateRows: moveStates.length, modMoveStates: modStates.length,
    modMoveSample: modStates.slice(0, 3), movePageTag, movePageRows, movePageActors, movePageCount
}));
