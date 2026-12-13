'use strict';
// Move pages carry the recorded schedule. A page with no engine move-state table
// keeps the M366 shape, and a page with one becomes M367 with the table at index
// one. Both hold the same actors, so the runtime reader and the verifier agree.
// No Arma install, no network.
const assert = require('node:assert/strict');
const {encodeMoves, decodeMoves, moveTableOf} = require('../portable/lib/move-pages.cjs');

// One actor: a two-knot move and a gesture, the shapes bake writes.
const schedule = [
    [7, [
        [[0, 1000, 'DR365N0', 1, true, [[0, 0.1, 1], [500, 0.5, 1]], 'AmovPercMstpSnonWnonDnon']],
        [[200, 600, 'BRAi_gesture', 150, 350]]
    ]]
];
const TABLE = [['CfgMovesMaleSdr', 2, [['AmovPercMstpSnonWnonDnon', '\\A3\\anims_f\\Data\\Anim\\Sdr\\Mov\\erc\\stp\\non\\non\\AmovPercMstpSnonWnonDnon', 8333, true]]]];

function encoded(raw) {
    return JSON.parse(encodeMoves(JSON.stringify(raw)).toString('utf8'));
}

// (a) No marker: the page still encodes to M366 and decodes to the same actors.
const plain = encoded(schedule);
assert.equal(plain[0], 'M366', 'a page with no table must stay M366');
assert.deepEqual(decodeMoves(plain), schedule, 'M366 round trip changed the actors');
assert.deepEqual(moveTableOf(plain), [], 'M366 has no move-state table');
console.log('PASS: a page with no table encodes to M366 and decodes to the same actors.');

// (b) With the marker: M367 carries the table, and the actors are identical.
const marked = encoded([['MT1', TABLE], ...schedule]);
assert.equal(marked[0], 'M367', 'a page with a table must encode to M367');
assert.deepEqual(moveTableOf(marked), TABLE, 'M367 lost or reordered the move-state table');
assert.deepEqual(marked[1], TABLE, 'the table must sit at index one');
assert.equal(marked[2].length, 1, 'M367 must keep one definition');
assert.deepEqual(decodeMoves(marked), decodeMoves(plain), 'M367 and M366 actors differ');
assert.deepEqual(decodeMoves(marked), schedule, 'M367 round trip changed the actors');
console.log('PASS: a page with a table encodes to M367, keeps the table and the same actors.');

// The packed form: the carrier must hand the same M367 page back byte for byte.
const {nativePage, decodeNativePage} = require('../portable/lib/native-carrier.cjs');
const packed = JSON.parse(Buffer.from(decodeNativePage(nativePage(encodeMoves(JSON.stringify([['MT1', TABLE], ...schedule]))))).toString('utf8'));
assert.equal(packed[0], 'M367', 'the packed page lost its M367 tag');
assert.deepEqual(moveTableOf(packed), TABLE, 'the packed page lost the move-state table');
assert.deepEqual(decodeMoves(packed), schedule, 'the packed page changed the actors');
console.log('PASS: the packed page keeps the M367 tag, the table and the actors.');
