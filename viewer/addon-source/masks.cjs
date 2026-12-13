'use strict';

// Pose masks for the portable addon. A mask names the bones a recorded
// correction drives, and every bone outside it keeps the native move, so the
// mask set decides what a correction may overwrite.
//
// The masks are derived from the soldier skeleton, not from a bone list:
// skeleton-engine.json is the output of getBoneNames on a live soldier, in the
// order the engine reports, as {bone: parent} with the root mapped to "". The
// engine is the authority because the mask must name the bones of the skeleton
// that actually loaded. A mod that changes the skeleton gets its own masks.
//
// A name in the skeleton is not enough. The engine answers selectionPosition
// with [0,0,0], the model origin, for a bone it cannot address, so a mask entry
// for that bone drives nothing. skeleton-selection.json records the position
// the engine gave each bone and whether it was exactly the origin. A bone is
// addressable when the engine did not answer with the origin. The test is the
// engine's exact 32-bit comparison, so a bone a fraction of a millimetre from
// the origin keeps a non-zero position and stays in the mask; only a bone the
// engine reports at exactly the origin is dropped. The origin is a bookkeeping
// point at the model's feet, not a joint, so no real bone sits on it.
//
// Three anchor names and one attachment are the smallest vocabulary the split
// needs: "head" marks the top of the chain, "spine" its lower end, "pelvis" the
// body, and "camera" hangs off the pelvis but drives the eye, not a limb. No
// engine query labels a bone as torso, limb or attachment.

const skeleton = require('./skeleton-engine.json');
const selection = require('./skeleton-selection.json');

const HEAD = 'head';
const SPINE = 'spine';
const PELVIS = 'pelvis';
const CAMERA = 'camera';

function ancestry(parents, from, to) {
    const chain = [];
    for (let at = from; at !== undefined && at !== ''; at = parents[at]) {
        chain.push(at);
        if (at === to) return chain;
        if (chain.length > Object.keys(parents).length) {
            throw new Error('Skeleton parent cycle above ' + from);
        }
    }
    throw new Error('Skeleton has no ' + to + ' above ' + from);
}

function below(parents, bone, ancestor) {
    for (let at = bone; at !== undefined && at !== ''; at = parents[at]) {
        if (at === ancestor) return true;
    }
    return false;
}

// True when the engine reported the bone at the model origin, so a mask entry
// for it would address nothing. The exact comparison is the engine's own, taken
// before the position was printed; a position that prints as three zeros while
// the comparison says the bone moved is a print-precision artefact, so the
// comparison decides and an all-zero position alone never drops a bone.
function origin(record) {
    if (!record || !Array.isArray(record.at) || record.at.length !== 3
        || typeof record.atOrigin !== 'boolean') {
        throw new Error('Selection record is malformed: ' + JSON.stringify(record));
    }
    if (record.atOrigin) {
        const zero = record.at[0] === 0 && record.at[1] === 0 && record.at[2] === 0;
        if (!zero) throw new Error('Selection record contradicts itself: ' + JSON.stringify(record));
    }
    return record.atOrigin;
}

function addressable(selections, bone) {
    if (!Object.hasOwn(selections, bone)) {
        throw new Error('No selection position for ' + bone + ', so the mask cannot be derived. Re-run the skeleton probe.');
    }
    return !origin(selections[bone]);
}

// Upper: the head's ancestry down to and including the spine root, plus every
// bone that hangs below that chain outside the head's own subtree. The chain
// alone leaves the shoulders, the arms, the hands and the weapon and launcher
// attachments on the native move, so a spine correction moves the torso and the
// hands and weapon stay where the base move put them. A bone below the head is
// a face bone, which the head layer drives, so it stays out. Stance: Upper, the
// pelvis, and every bone below the pelvis that no upper bone is above, except
// the camera bone, so the upper body plus the pelvis and the legs. Full: every
// bone the skeleton reports, in the order it reports them. Every mask keeps
// only the bones the engine addresses.
function derive(parents, selections) {
    const order = Object.keys(parents);
    for (const name of [HEAD, SPINE, PELVIS]) {
        if (!Object.hasOwn(parents, name)) {
            throw new Error('Skeleton has no ' + name + ' bone, so no mask can be derived');
        }
    }
    const chain = ancestry(parents, HEAD, SPINE);
    const upper = new Set(chain);
    for (const bone of order) {
        if (upper.has(bone)) continue;
        if (chain.some(name => below(parents, bone, name)) && !below(parents, bone, HEAD)) upper.add(bone);
    }
    const stance = new Set([...upper, PELVIS]);
    for (const bone of order) {
        if (!upper.has(bone) && below(parents, bone, PELVIS) && !chain.some(name => below(parents, bone, name))) {
            stance.add(bone);
        }
    }
    stance.delete(CAMERA);
    const inOrder = set => order.filter(bone => set.has(bone) && addressable(selections, bone));
    return Object.freeze({
        Upper: Object.freeze(inOrder(upper)),
        Stance: Object.freeze(inOrder(stance)),
        Full: Object.freeze(inOrder(new Set(order))),
    });
}

const masks = derive(skeleton, selection);

module.exports = { derive, masks };
