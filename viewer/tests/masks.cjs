'use strict';

// The pose masks are derived from the skeleton the engine reports, so this test
// pins the three rules, the addressability filter, and the behaviour that
// matters for a mod: a bone the skeleton adds is masked by where it hangs, not
// by a list, and a skeleton without the anchors fails instead of producing a
// mask that is silently wrong.
// Usage: node viewer/tests/masks.cjs

const assert = require('node:assert/strict');
const path = require('node:path');
const { derive } = require(path.join(__dirname, '..', 'addon-source', 'masks.cjs'));
const skeleton = require(path.join(__dirname, '..', 'addon-source', 'skeleton-engine.json'));
const selection = require(path.join(__dirname, '..', 'addon-source', 'skeleton-selection.json'));

let cases = 0;
function check(name, run) {
    run();
    cases += 1;
    console.log('ok ' + cases + ' - ' + name);
}

// Every bone addressable at 1 m up, unless the case states another answer.
function positions(parents, overrides) {
    const record = {};
    for (const bone of Object.keys(parents)) {
        record[bone] = (overrides || {})[bone] || { atOrigin: false, at: [0, 1, 0] };
    }
    return record;
}

const origin = { atOrigin: true, at: [0, 0, 0] };

check('vanilla upper mask is the spine chain the engine addresses plus the arms and the attachments', () => {
    const { Upper } = derive(skeleton, selection);
    const set = new Set(Upper);
    for (const bone of ['spine', 'spine1', 'spine2', 'spine3', 'neck', 'head',
        'leftshoulder', 'leftarm', 'leftforearm', 'lefthand',
        'rightshoulder', 'rightarm', 'rightforearm', 'righthand', 'weapon', 'launcher']) {
        assert.ok(set.has(bone), bone + ' is missing from the upper mask');
    }
    assert.equal(Upper.length, 23);
});

check('vanilla stance mask is the upper mask plus the pelvis and the legs', () => {
    const { Upper, Stance } = derive(skeleton, selection);
    assert.equal(Stance.length, 36);
    for (const bone of Upper) assert.ok(Stance.includes(bone), bone + ' is missing from the stance mask');
    const set = new Set(Stance);
    for (const bone of ['pelvis', 'leftupleg', 'leftleg', 'leftfoot', 'lefttoebase',
        'rightupleg', 'rightleg', 'rightfoot', 'righttoebase']) {
        assert.ok(set.has(bone), bone + ' is missing from the stance mask');
    }
    for (const bone of ['camera', 'face_hub', 'neck1']) {
        assert.ok(!set.has(bone), bone + ' must not be in the stance mask');
    }
});

check('full mask is every bone the engine addresses, in report order', () => {
    const { Full } = derive(skeleton, selection);
    const expected = Object.keys(skeleton).filter(bone => !selection[bone].atOrigin);
    assert.deepEqual([...Full], expected);
    assert.equal(Full.length, 38);
});

check('the engine answered 65 vanilla bones at the model origin', () => {
    const atOrigin = Object.keys(selection).filter(bone => selection[bone].atOrigin);
    assert.equal(atOrigin.length, 65);
    for (const bone of ['neck1', 'face_jawbone', 'eyeleft', 'eyeright', 'lefthandindex1', 'righthandthumb3']) {
        assert.ok(atOrigin.includes(bone), bone + ' must be reported at the origin');
    }
    for (const mask of Object.values(derive(skeleton, selection))) {
        for (const bone of atOrigin) assert.ok(!mask.includes(bone), bone + ' is in a mask');
    }
});

check('neck1 is the only bone upper and stance lose among the spine and the legs', () => {
    const unfiltered = derive(skeleton, positions(skeleton));
    const filtered = derive(skeleton, selection);
    const spineAndLegs = new Set(['spine', 'spine1', 'spine2', 'spine3', 'neck', 'neck1', 'head',
        'pelvis', 'leftupleg', 'leftleg', 'leftfoot', 'lefttoebase',
        'rightupleg', 'rightleg', 'rightfoot', 'righttoebase']);
    for (const mask of ['Upper', 'Stance']) {
        const lost = unfiltered[mask].filter(bone => !filtered[mask].includes(bone) && spineAndLegs.has(bone));
        assert.deepEqual(lost, ['neck1']);
    }
});

check('a bone the engine answers at the origin leaves every mask that named it', () => {
    const { Upper, Stance, Full } = derive(skeleton, positions(skeleton, { neck1: origin }));
    assert.ok(!Upper.includes('neck1'));
    assert.ok(!Stance.includes('neck1'));
    assert.ok(!Full.includes('neck1'));
});

check('a bone a fraction of a millimetre from the origin stays in the mask', () => {
    const near = { atOrigin: false, at: [0.0001, 0, 0] };
    const { Upper, Stance, Full } = derive(skeleton, positions(skeleton, { neck1: near }));
    assert.ok(Upper.includes('neck1'));
    assert.ok(Stance.includes('neck1'));
    assert.ok(Full.includes('neck1'));
});

check('every mask bone is a bone the skeleton reports', () => {
    const bones = new Set(Object.keys(skeleton));
    for (const mask of Object.values(derive(skeleton, selection))) {
        for (const bone of mask) assert.ok(bones.has(bone), bone + ' is not a skeleton bone');
    }
});

check('a bone added under the pelvis joins the stance mask by its parent', () => {
    const modded = Object.assign({}, skeleton);
    modded.tail = 'pelvis';
    modded.tail_tip = 'tail';
    const { Stance, Upper, Full } = derive(modded, positions(modded));
    assert.ok(Stance.includes('tail') && Stance.includes('tail_tip'));
    assert.ok(!Upper.includes('tail'));
    assert.ok(Full.includes('tail'));
});

check('a bone added under the head stays out of upper and stance', () => {
    const modded = Object.assign({}, skeleton);
    modded.antenna = 'head';
    const { Stance, Upper, Full } = derive(modded, positions(modded));
    assert.ok(!Upper.includes('antenna'));
    assert.ok(!Stance.includes('antenna'));
    assert.ok(Full.includes('antenna'));
});

check('an arm the skeleton adds joins the upper and stance masks', () => {
    const modded = Object.assign({}, skeleton);
    modded.leftarm_heavy = 'leftshoulder';
    modded.leftforearm = 'leftarm_heavy';
    const { Upper, Stance } = derive(modded, positions(modded));
    assert.ok(Upper.includes('leftarm_heavy'));
    assert.ok(Stance.includes('leftarm_heavy'));
});

check('a skeleton without the head anchor fails and names it', () => {
    const modded = Object.assign({}, skeleton);
    delete modded.head;
    assert.throws(() => derive(modded, positions(modded)), /no head bone/);
});

check('a bone with no recorded selection fails and names it', () => {
    const record = positions(skeleton);
    delete record.neck1;
    assert.throws(() => derive(skeleton, record), /No selection position for neck1/);
});

check('a selection record that states no position fails', () => {
    const record = positions(skeleton);
    record.neck1 = { atOrigin: false };
    assert.throws(() => derive(skeleton, record), /Selection record is malformed/);
});

check('two derivations are byte-identical', () => {
    assert.equal(JSON.stringify(derive(skeleton, selection)), JSON.stringify(derive(skeleton, selection)));
});

check('a pose page names only bones its mask declares, inside the pose budget', () => {
    const { upper, stance, pageBudget } = require(path.join(__dirname, '..', '..', 'producer', 'bake', 'lib', 'pose-bones.cjs'));
    const { Upper, Stance } = derive(skeleton, selection);
    for (const bone of upper) assert.ok(Upper.includes(bone), bone + ' is in the upper page but not the upper mask');
    for (const bone of stance) assert.ok(Stance.includes(bone), bone + ' is in the stance page but not the stance mask');
    assert.ok(stance.length <= pageBudget, stance.length + ' bones over the ' + pageBudget + '-bone budget');
    for (const bone of ['neck1', 'face_hub']) {
        assert.ok(!upper.includes(bone) && !stance.includes(bone), bone + ' must not be in a pose page');
    }
});

console.log(cases + ' cases pass');
