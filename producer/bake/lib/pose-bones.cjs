'use strict';

// The bones each baked pose page records. A page is a subset of the mask its
// state declares: a name the mask does not declare drives nothing.
//
// A spine correction must carry the arms and the attachment, or the torso turns
// while the hands and the weapon keep the base move. The chain includes the
// twist bones between the upper arm and the forearm: with the twist bones
// native, the recorded forearm rotation is read in the wrong frame and the
// hands land 558 and 690 mm from the plain soldier's hands. The head's subtree
// and the unaddressable neck1 stay out.
//
// The budget is the widest page. The previous bake wrote at most 26 bones in a
// pose; the completed arm chain needs 29, so 29 is the budget.
const pageBudget = 29;
const upper = ['spine', 'spine1', 'spine2', 'spine3', 'neck', 'head',
    'leftshoulder', 'leftarm', 'leftarmroll', 'leftforearm', 'leftforearmroll', 'lefthand',
    'rightshoulder', 'rightarm', 'rightarmroll', 'rightforearm', 'rightforearmroll', 'righthand',
    'weapon', 'launcher'];
const stance = [...upper, 'pelvis', 'leftupleg', 'leftleg', 'leftfoot', 'lefttoebase',
    'rightupleg', 'rightleg', 'rightfoot', 'righttoebase'];

if (stance.length > pageBudget) {
    throw new Error('The stance page carries ' + stance.length + ' bones, over the ' + pageBudget + '-bone pose budget');
}

module.exports = { pageBudget, upper, stance };
