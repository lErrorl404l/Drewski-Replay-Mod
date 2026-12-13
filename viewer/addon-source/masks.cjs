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
// Three anchor names and one attachment are the smallest vocabulary the split
// needs: "head" marks the top of the chain, "spine" its lower end, "pelvis" the
// body, and "camera" hangs off the pelvis but drives the eye, not a limb. No
// engine query labels a bone as torso, limb or attachment.

const skeleton = require('./skeleton-engine.json');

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

// Upper: the head's ancestry down to and including the spine root, so the
// spine chain plus the neck and head. Stance: Upper, the pelvis, and every bone
// below the pelvis that no upper bone is above, except the camera bone, so the
// upper body plus the pelvis and the legs. Full: every bone the skeleton
// reports, in the order it reports them.
function derive(parents) {
    const order = Object.keys(parents);
    for (const name of [HEAD, SPINE, PELVIS]) {
        if (!Object.hasOwn(parents, name)) {
            throw new Error('Skeleton has no ' + name + ' bone, so no mask can be derived');
        }
    }
    const chain = ancestry(parents, HEAD, SPINE);
    const upper = new Set(chain);
    const stance = new Set([...chain, PELVIS]);
    for (const bone of order) {
        if (!upper.has(bone) && below(parents, bone, PELVIS) && !chain.some(name => below(parents, bone, name))) {
            stance.add(bone);
        }
    }
    stance.delete(CAMERA);
    const inOrder = set => order.filter(bone => set.has(bone));
    return Object.freeze({
        Upper: Object.freeze(inOrder(upper)),
        Stance: Object.freeze(inOrder(stance)),
        Full: Object.freeze(order),
    });
}

const masks = derive(skeleton);

module.exports = { derive, masks };
