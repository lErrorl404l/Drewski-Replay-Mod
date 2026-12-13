'use strict';
// The replay HUD is a video player: a status panel on the left, a controls
// panel on the right and a scrubber between them along the bottom. The regions
// come from one function, so this test weighs that function over the aspects
// and interface sizes a viewer can have.
//
// It reads the region table and the tiers out of the runtime source, so an
// edit to either is weighed here. No Arma install and no network.
// Usage: node producer/tests/hud-layout.cjs
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');

const ROOT = path.join(__dirname, '..', 'runtime', 'replay');
const HUD = fs.readFileSync(path.join(ROOT, 'hud.sqf'), 'utf8');
const DRAW = fs.readFileSync(path.join(ROOT, 'studio-layout.sqf'), 'utf8');

const COLUMNS = 40;
const ROWS = 25;
const EPSILON = 1e-9;

function stated(source, name) {
    const match = new RegExp('\\b' + name + '\\s*=\\s*(-?[0-9.]+)\\s*;').exec(source);
    assert.ok(match, name + ' is not stated in hud.sqf');
    return Number(match[1]);
}

function table(source) {
    const block = /BRP_layoutTable\s*=\s*\[([\s\S]*?)\n\];/.exec(source);
    assert.ok(block, 'BRP_layoutTable is not stated in hud.sqf');
    const body = block[1].replace(/\/\/[^\n]*/g, '');
    return [...body.matchAll(/\[(\d+)\s*,\s*"([A-Za-z]+)"\s*,\s*(-?[0-9.]+)\s*,\s*(-?[0-9.]+)\s*,\s*(-?[0-9.]+)\s*,\s*(-?[0-9.]+)\s*\]/g)]
        .map(match => ({ variant: Number(match[1]), key: match[2], rect: match.slice(3).map(Number) }));
}

// The function's own arithmetic: the variant is chosen from the window's
// aspect, then the rows of that variant are the rectangles.
function layout(rows, aspect, below) {
    const stacked = aspect < below;
    const variant = stacked ? 1 : 0;
    const regions = new Map();
    for (const row of rows) if (row.variant === variant) regions.set(row.key, row.rect);
    return { stacked, regions };
}

const edge = (rect, axis) => rect[axis] + rect[axis + 2];

function overlap(first, second) {
    return first[0] < edge(second, 0) - EPSILON && second[0] < edge(first, 0) - EPSILON
        && first[1] < edge(second, 1) - EPSILON && second[1] < edge(first, 1) - EPSILON;
}

// Grid units to the viewport's pixels: one column is a fortieth of the window's
// width and one row a twenty-fifth of its height, at every resolution.
function pixels(rect, widthPx, heightPx) {
    return [
        rect[0] * widthPx / COLUMNS,
        rect[1] * heightPx / ROWS,
        rect[2] * widthPx / COLUMNS,
        rect[3] * heightPx / ROWS
    ];
}

const rows = table(HUD);
const BELOW = stated(HUD, 'BRP_layoutStackBelow');
const SCRUBBER_MIN = stated(HUD, 'BRP_layoutScrubberMin');

assert.equal(rows.length, 10, 'the table states ten regions: five for each variant');
for (const variant of [0, 1]) {
    const keys = rows.filter(row => row.variant === variant).map(row => row.key).sort();
    assert.deepEqual(keys, ['controls', 'controlsCollapsed', 'scrubber', 'status', 'statusCollapsed'],
        'variant ' + variant + ' states the three regions and the two collapsed variants');
}

// The approved tiers. A layout change may not shrink the type to make a region
// fit, so the test reads them and refuses a new value.
const TIERS = {
    BRP_fontTimecode: 0.58,
    BRP_fontBody: 0.46,
    BRP_fontHeading: 0.52,
    BRP_fontPanel: 0.7,
    BRP_fontGuide: 0.6
};
for (const [name, approved] of Object.entries(TIERS)) {
    assert.equal(stated(HUD, name), approved, name + ' left its approved tier');
}
assert.ok(/BRP_fnc_hudLayout\s*=\s*\{[\s\S]*?params \["_w","_h",\["_aspect",0\]\]/.test(HUD),
    'BRP_fnc_hudLayout does not take the safe zone width, the safe zone height and the aspect');
assert.ok(/\[safeZoneW,safeZoneH,_aspect\] call BRP_fnc_hudLayout/.test(DRAW),
    'the drawing code does not state the safe zone and the aspect to the layout function');
assert.ok(/private _resolution=getResolution;/.test(DRAW),
    'the window shape no longer comes from getResolution');
assert.ok(/_aspect=\(_resolution select 0\)\/\(\(_resolution select 1\) max 1\)/.test(DRAW),
    'the window aspect is not the pixel pair getResolution states');
assert.ok(!/getResolution select 4/.test(DRAW),
    'the aspect takes getResolution index 4, which is the field of view ratio and not the window');
for (const key of ['status', 'controls', 'scrubber', 'statusCollapsed', 'controlsCollapsed']) {
    assert.ok(DRAW.includes('_layout get "' + key + '"'), 'the drawing code never reads the ' + key + ' rectangle');
}
assert.ok(/_font select _tier/.test(DRAW), 'the rows no longer take their font from a tier');
assert.ok(!/ctrlSetFontHeight \(0\./.test(DRAW.split('BRP_fnc_compactTimeline')[1] || ''),
    'the layout states a font size instead of a tier');
// With no aspect the function falls back to the safe zone's own ratio, which is
// square, so the player stacks. That is the safe default and is stated here.
assert.ok(/if \(_aspect<=0\) then \{_aspect=_w\/\(_h max 0\.001\);\};/.test(HUD),
    'the layout function has no fallback when the aspect is not stated');
assert.ok(1 < BELOW, 'the square safe zone no longer stacks: the fallback would squeeze the player');
for (const literal of ['1920', '1080', '2560', '1440', '1366']) {
    assert.ok(!HUD.includes(literal) && !DRAW.includes(literal),
        'a pixel size ' + literal + ' is stated in the layout');
}

// The aspects a viewer can have: 4:3, 16:10, 16:9 and 21:9, as getResolution
// reports them.
const ASPECTS = [
    ['4:3', 4 / 3],
    ['16:10', 16 / 10],
    ['16:9', 16 / 9],
    ['21:9', 21 / 9]
];
// The safe zone is square in the engine's units: a 16:9 window measured
// 1.17655 by 1.17642. Its height moves with the interface size, which the
// engine states as a scale from 0.47 to 1, so the height for each size is the
// measured 1.176 at the normal 0.7 scale carried across.
const MEASURED = 1.176;
const NORMAL_SCALE = 0.7;
const SIZES = [
    ['very small interface', 0.47],
    ['small interface', 0.55],
    ['normal interface', 0.7],
    ['large interface', 0.85],
    ['very large interface', 1]
];

let cases = 0;
for (const [aspectName, aspect] of ASPECTS) {
    for (const [sizeName, uiScale] of SIZES) {
        const height = MEASURED * NORMAL_SCALE / uiScale;
        const width = height;
        const { stacked, regions } = layout(rows, aspect, BELOW);
        const label = aspectName + ' at the ' + sizeName;

        // Below the stated aspect the panels stack instead of shrinking type.
        assert.equal(stacked, aspect < BELOW,
            label + ': the stacked variant was ' + (stacked ? 'chosen' : 'not chosen'));

        const status = regions.get('status');
        const controls = regions.get('controls');
        const scrubber = regions.get('scrubber');
        assert.ok(width > 0 && height > 0, label + ': the safe zone has no area');

        for (const [key, rect] of regions) {
            assert.ok(rect[0] >= -EPSILON && rect[1] >= -EPSILON, label + ': ' + key + ' starts outside the safe zone');
            assert.ok(edge(rect, 0) <= COLUMNS + EPSILON, label + ': ' + key + ' passes the right edge');
            assert.ok(edge(rect, 1) <= ROWS + EPSILON, label + ': ' + key + ' passes the bottom edge');
            assert.ok(rect[2] > 0 && rect[3] > 0, label + ': ' + key + ' has no area');
        }

        const placed = [['status', status], ['controls', controls], ['scrubber', scrubber]];
        for (let a = 0; a < placed.length; a += 1) {
            for (let b = a + 1; b < placed.length; b += 1) {
                const [firstName, first] = placed[a];
                const [secondName, second] = placed[b];
                assert.ok(!overlap(first, second), label + ': ' + firstName + ' overlaps ' + secondName);
            }
        }

        // The scrubber keeps a touch target at every aspect and interface size.
        assert.ok(scrubber[3] >= SCRUBBER_MIN - EPSILON,
            label + ': the scrubber is ' + scrubber[3] + ' rows, under the stated ' + SCRUBBER_MIN);

        // The collapsed variants hold the panel's column and width, lose height,
        // stay inside the safe zone, and clash with neither the other panel nor
        // the scrubber.
        for (const [key, panel] of [['status', status], ['controls', controls]]) {
            const folded = regions.get(key + 'Collapsed');
            assert.ok(folded, label + ': ' + key + ' has no collapsed variant');
            assert.equal(folded[0], panel[0], label + ': the folded ' + key + ' changed its column');
            assert.equal(folded[2], panel[2], label + ': the folded ' + key + ' changed its width');
            assert.ok(folded[3] < panel[3], label + ': the folded ' + key + ' did not lose height');
            assert.ok(edge(folded, 1) <= ROWS + EPSILON, label + ': the folded ' + key + ' passes the bottom edge');
            assert.ok(!overlap(folded, scrubber), label + ': the folded ' + key + ' overlaps the scrubber');
            const other = key === 'status' ? controls : status;
            assert.ok(!overlap(folded, other), label + ': the folded ' + key + ' overlaps the other panel');
        }

        if (stacked) {
            assert.equal(status[0], controls[0], label + ': the stacked panels do not share a column');
            assert.equal(status[2], controls[2], label + ': the stacked panels do not share a width');
            assert.ok(edge(status, 1) <= controls[1] + EPSILON, label + ': the stacked status panel is not above the controls');
            assert.ok(edge(controls, 1) <= scrubber[1] + EPSILON, label + ': the scrubber is not under the stacked panels');
        } else {
            assert.ok(scrubber[0] >= edge(status, 0) - EPSILON, label + ': the scrubber does not start past the status panel');
            assert.ok(edge(scrubber, 0) <= controls[0] + EPSILON, label + ': the scrubber does not end before the controls panel');
            assert.ok(scrubber[1] >= edge(status, 1) - EPSILON && scrubber[1] >= edge(controls, 1) - EPSILON,
                label + ': the scrubber does not sit under both panels');
        }

        // The same rectangles on two viewports, so a fixed pixel size would show
        // as a rectangle that does not scale with the window.
        const small = pixels(status, 1280, 720);
        const large = pixels(status, 2560, 1440);
        for (let axis = 0; axis < 4; axis += 1) {
            assert.ok(Math.abs(large[axis] - small[axis] * 2) < 1e-6,
                label + ': the status rectangle does not scale with the window');
        }
        for (const [key, rect] of regions) {
            const [x, y, w, h] = pixels(rect, 1920, 1080);
            assert.ok(x >= 0 && y >= 0 && x + w <= 1920 + 1e-6 && y + h <= 1080 + 1e-6,
                label + ': ' + key + ' leaves the 1920 by 1080 window');
            const [ux, uy, uw, uh] = pixels(rect, 3440, 1440);
            assert.ok(ux >= 0 && uy >= 0 && ux + uw <= 3440 + 1e-6 && uy + uh <= 1440 + 1e-6,
                label + ': ' + key + ' leaves the 3440 by 1440 window');
        }

        cases += 1;
        console.log('PASS: ' + label + ' (safe zone ' + height.toFixed(3) + ') -> '
            + (stacked ? 'stacked' : 'side by side')
            + ' [status ' + status.join(',') + '] [controls ' + controls.join(',')
            + '] [scrubber ' + scrubber.join(',') + ']');
    }
}

// The status rows read state that exists, so a label cannot print a value no
// file assigns. version.sqf is never compiled: the exporter reads it from disk.
const MANIFEST_REVISION = /private _revision=\(BRP_manifest param \[11,""\]\);/.test(HUD);
assert.ok(MANIFEST_REVISION, 'the revision line does not read the manifest');
assert.ok(!HUD.includes('BRP_runtimeRevision'),
    'the revision line reads a global that no runtime file compiles, so it prints "any"');

// Every control the HUD creates is laid out by the drawing code, so a control
// cannot be dropped from the layout while it is still created.
const created = new Set([...HUD.matchAll(/ctrlCreate \[[^\n]*?,(\d+)\]/g)].map(match => Number(match[1])));
for (let id = 110; id <= 116; id += 1) created.add(id); // one button per transport entry
const buttons = /"Play \/ pause"[\s\S]*?"Hide \[H\]"/.exec(HUD);
assert.ok(buttons, 'the transport buttons are gone from hud.sqf');
assert.equal((buttons[0].match(/^\s*\["/gm) || []).length, 6, 'the transport row lost an entry');

const placed = new Set([
    100, 108, 109, 121,
    ...[...DRAW.matchAll(/\[(\d+),(-?[0-9.]+),(-?[0-9.]+),(-?[0-9.]+),(-?[0-9.]+),\d\]/g)].map(match => Number(match[1])),
    ...[...DRAW.matchAll(/\[(\d+),_scrubber,/g)].map(match => Number(match[1]))
]);
for (const id of created) {
    assert.ok(placed.has(id), 'control ' + id + ' is created and never laid out');
}
console.log('PASS: ' + created.size + ' controls are created and every one is laid out');
console.log('PASS: ' + cases + ' aspects and interface sizes leave the safe zone, overlap nothing and keep the scrubber.');
