'use strict';

// The pose masks are derived from the skeleton the engine reports, so this test
// pins the three rules and the behaviour that matters for a mod: a bone the
// skeleton adds is masked by where it hangs, not by a list, and a skeleton
// without the anchors fails instead of producing a mask that is silently wrong.
// Usage: node viewer/tests/masks.cjs

const assert = require('node:assert/strict');
const path = require('node:path');
const { derive } = require(path.join(__dirname, '..', 'addon-source', 'masks.cjs'));
const skeleton = require(path.join(__dirname, '..', 'addon-source', 'skeleton-engine.json'));

let cases = 0;
function check(name, run) {
    run();
    cases += 1;
    console.log('ok ' + cases + ' - ' + name);
}

check('vanilla upper mask is the spine chain plus neck and head', () => {
    const { Upper } = derive(skeleton);
    assert.deepEqual([...Upper], ['spine', 'spine1', 'spine2', 'spine3', 'neck', 'neck1', 'head']);
});

check('vanilla stance mask is the upper mask plus the pelvis and the legs', () => {
    const { Stance } = derive(skeleton);
    const set = new Set(Stance);
    for (const bone of ['pelvis', 'leftupleg', 'leftleg', 'leftfoot', 'lefttoebase',
        'rightupleg', 'rightleg', 'rightfoot', 'righttoebase']) {
        assert.ok(set.has(bone), bone + ' is missing from the stance mask');
    }
    for (const bone of ['camera', 'leftarm', 'lefthand', 'face_hub']) {
        assert.ok(!set.has(bone), bone + ' must not be in the stance mask');
    }
});

check('full mask is every bone the skeleton reports, in report order', () => {
    const { Full } = derive(skeleton);
    assert.deepEqual([...Full], Object.keys(skeleton));
});

check('a bone added under the pelvis joins the stance mask by its parent', () => {
    const modded = Object.assign({}, skeleton);
    modded.tail = 'pelvis';
    modded.tail_tip = 'tail';
    const { Stance, Upper, Full } = derive(modded);
    assert.ok(Stance.includes('tail') && Stance.includes('tail_tip'));
    assert.ok(!Upper.includes('tail'));
    assert.ok(Full.includes('tail'));
});

check('a bone added under the head stays out of upper and stance', () => {
    const modded = Object.assign({}, skeleton);
    modded.antenna = 'head';
    const { Stance, Upper, Full } = derive(modded);
    assert.ok(!Upper.includes('antenna'));
    assert.ok(!Stance.includes('antenna'));
    assert.ok(Full.includes('antenna'));
});

check('an arm the skeleton changes keeps the arm rule', () => {
    const modded = Object.assign({}, skeleton);
    modded.leftarm_heavy = 'leftshoulder';
    modded.leftforearm = 'leftarm_heavy';
    const { Stance, Upper } = derive(modded);
    assert.ok(!Upper.includes('leftarm_heavy'));
    assert.ok(!Stance.includes('leftarm_heavy'));
});

check('a skeleton without the head anchor fails and names it', () => {
    const modded = Object.assign({}, skeleton);
    delete modded.head;
    assert.throws(() => derive(modded), /no head bone/);
});

check('two derivations are byte-identical', () => {
    assert.equal(JSON.stringify(derive(skeleton)), JSON.stringify(derive(skeleton)));
});

check('every mask bone is a bone the skeleton reports', () => {
    const bones = new Set(Object.keys(skeleton));
    for (const mask of Object.values(derive(skeleton))) {
        for (const bone of mask) assert.ok(bones.has(bone), bone + ' is not a skeleton bone');
    }
});

console.log(cases + ' cases pass');
