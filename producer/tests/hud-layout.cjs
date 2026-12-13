'use strict';
// The replay HUD is a video player: a status panel on the left, a controls
// panel on the right and a scrubber between them along the bottom. A region is
// a fraction of the safe zone, so this test weighs that fraction over the
// aspects and viewports a viewer can have, and weighs the side panel's type
// tiers, its rows and the controls the clean view shows.
//
// It reads the region table, the tiers and the row table out of the runtime
// source, so an edit to any of them is weighed here. No Arma install and no
// network.
// Usage: node producer/tests/hud-layout.cjs
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');

const ROOT = path.join(__dirname, '..', 'runtime', 'replay');
const HUD = fs.readFileSync(path.join(ROOT, 'hud.sqf'), 'utf8');
const DRAW = fs.readFileSync(path.join(ROOT, 'studio-layout.sqf'), 'utf8');

const EPSILON = 1e-9;

function stated(source, name) {
    const match = new RegExp('\\b' + name + '\\s*=\\s*(-?[0-9.]+)\\s*;').exec(source);
    assert.ok(match, name + ' is not stated in hud.sqf');
    return Number(match[1]);
}

function statedList(source, name) {
    const match = new RegExp('\\b' + name + '\\s*=\\s*\\[([^\\]]*)\\]\\s*;').exec(source);
    assert.ok(match, name + ' is not stated in hud.sqf');
    return match[1].split(',').map(Number);
}

// A region row is a fraction of the safe zone: [variant, key, x, y, width,
// height]. One column of the grid is a fortieth of the safe zone width and one
// row a twenty-fifth of its height, which is how a panel's own rows are placed.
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

// A panel's rows: [control, column, row, columns, rows, tier] inside its
// region. The stacked variant is the then branch of the drawing code and the
// side-by-side variant the else branch.
function panelRows(source, panel) {
    const match = new RegExp('private _' + panel + 'Rows=if \\(_stacked\\) then \\{([\\s\\S]*?)\\} else \\{([\\s\\S]*?)\\n    \\};').exec(source);
    assert.ok(match, 'the ' + panel + ' rows are not stated in studio-layout.sqf');
    const parse = text => [...text.matchAll(/\[(\d+),(-?[0-9.]+),(-?[0-9.]+),(-?[0-9.]+),(-?[0-9.]+),(\d)\]/g)]
        .map(match => ({ id: Number(match[1]), rect: match.slice(2, 6).map(Number), tier: Number(match[6]) }));
    return new Map([[1, parse(match[1])], [0, parse(match[2])]]);
}

const edge = (rect, axis) => rect[axis] + rect[axis + 2];

function overlap(first, second) {
    return first[0] < edge(second, 0) - EPSILON && second[0] < edge(first, 0) - EPSILON
        && first[1] < edge(second, 1) - EPSILON && second[1] < edge(first, 1) - EPSILON;
}

// A region is a fraction, so the viewport's pixels are the fraction times the
// window. That is the whole conversion: no resolution is stated in the layout.
function pixels(rect, widthPx, heightPx) {
    return [rect[0] * widthPx, rect[1] * heightPx, rect[2] * widthPx, rect[3] * heightPx];
}

const rows = table(HUD);
const BELOW = stated(HUD, 'BRP_layoutStackBelow');
const SCRUBBER_MIN = stated(HUD, 'BRP_layoutScrubberMin');
const COLUMNS = stated(HUD, 'BRP_layoutColumns');
const ROWS = stated(HUD, 'BRP_layoutRows');
const SIDE = stated(HUD, 'BRP_layoutSideFraction');
const MARGIN = stated(HUD, 'BRP_layoutMargin');
const GUTTER = stated(HUD, 'BRP_layoutGutter');
const BAND = statedList(HUD, 'BRP_fontBand');

assert.equal(rows.length, 10, 'the table states ten regions: five for each variant');
for (const variant of [0, 1]) {
    const keys = rows.filter(row => row.variant === variant).map(row => row.key).sort();
    assert.deepEqual(keys, ['controls', 'controlsCollapsed', 'scrubber', 'status', 'statusCollapsed'],
        'variant ' + variant + ' states the three regions and the two collapsed variants');
}

// The status panel takes a stated fraction of the safe zone width, not a grid
// count that the interface size can move, and the controls panel takes the same
// fraction on the other side. The scrubber is what is left between them.
const side = new Map(rows.filter(row => row.variant === 0).map(row => [row.key, row.rect]));
assert.equal(side.get('status')[2], SIDE, 'the status panel does not state the side fraction as its width');
assert.equal(side.get('controls')[2], SIDE, 'the controls panel does not state the same fraction as the status panel');
assert.equal(side.get('status')[0], MARGIN, 'the status panel does not sit a margin inside the safe zone');
assert.ok(Math.abs(edge(side.get('controls'), 0) - (1 - MARGIN)) < EPSILON,
    'the controls panel does not end a margin inside the safe zone');
assert.ok(SIDE <= 0.25, 'a side panel takes more than a quarter of the safe zone width');
assert.ok(Math.abs(side.get('scrubber')[0] - (edge(side.get('status'), 0) + GUTTER)) < EPSILON,
    'the scrubber does not start a gutter past the status panel');
assert.ok(Math.abs(edge(side.get('scrubber'), 0) - (side.get('controls')[0] - GUTTER)) < EPSILON,
    'the scrubber does not end a gutter before the controls panel');
assert.ok(side.get('scrubber')[2] > side.get('status')[2] + side.get('controls')[2],
    'the scrubber is not the widest region of the player');
// The stacked variant gives both panels the width instead of shrinking them.
const stack = new Map(rows.filter(row => row.variant === 1).map(row => [row.key, row.rect]));
assert.equal(stack.get('status')[0], stack.get('controls')[0], 'the stacked panels do not share a column');
assert.equal(stack.get('status')[2], stack.get('controls')[2], 'the stacked panels do not share a width');
assert.ok(stack.get('status')[2] > SIDE, 'the stacked status panel is no wider than the side panel');

// The approved tiers. A side panel carries its own scale, and the test refuses
// a new value that leaves the panel's band.
const TIERS = {
    BRP_fontTimecode: 0.48,
    BRP_fontBody: 0.34,
    BRP_fontHeading: 0.4,
    BRP_fontPanel: 0.38,
    BRP_fontGuide: 0.34
};
const tiers = {};
for (const [name, approved] of Object.entries(TIERS)) {
    tiers[name] = stated(HUD, name);
    assert.equal(tiers[name], approved, name + ' left its approved tier');
}
assert.equal(BAND.length, 2, 'the readable band is not a pair of fractions');
assert.ok(BAND[0] > 0 && BAND[0] < BAND[1] && BAND[1] < 1, 'the readable band is not stated as fractions of the window height');

// 16:9 at 1080p and 1440p, the two viewports the operator watches. A tier is a
// fraction of the window height, so the same tier is more pixels on the taller
// screen and still inside the band that reads without taking the view.
const VIEWPORTS = [['1080p', 1920, 1080], ['1440p', 2560, 1440]];
for (const [name, widthPx, heightPx] of VIEWPORTS) {
    const { regions } = layout(rows, 16 / 9, BELOW);
    const status = pixels(regions.get('status'), widthPx, heightPx);
    const controls = pixels(regions.get('controls'), widthPx, heightPx);
    const scrubber = pixels(regions.get('scrubber'), widthPx, heightPx);
    assert.ok(Math.abs(status[2] - SIDE * widthPx) < 1e-6,
        name + ': the status panel is ' + status[2] + ' px, not the stated fraction of the width');
    assert.ok(Math.abs(controls[2] - SIDE * widthPx) < 1e-6,
        name + ': the controls panel is ' + controls[2] + ' px, not the stated fraction of the width');
    assert.ok(Math.abs(scrubber[0] - (edge(status, 0) + GUTTER * widthPx)) < 1e-6,
        name + ': the scrubber does not start a gutter past the status panel');
    assert.ok(Math.abs(edge(scrubber, 0) - (controls[0] - GUTTER * widthPx)) < 1e-6,
        name + ': the scrubber does not end a gutter before the controls panel');
    const regionsPx = [['status', status], ['controls', controls], ['scrubber', scrubber]];
    for (let a = 0; a < regionsPx.length; a += 1) {
        for (let b = a + 1; b < regionsPx.length; b += 1) {
            assert.ok(!overlap(regionsPx[a][1], regionsPx[b][1]),
                name + ': ' + regionsPx[a][0] + ' overlaps ' + regionsPx[b][0]);
        }
    }
    const tierPx = Object.entries(tiers).map(([tier, value]) => [tier, value * heightPx / ROWS]);
    for (const [tier, value] of tierPx) {
        assert.ok(value >= BAND[0] * heightPx - EPSILON,
            name + ': ' + tier + ' is ' + value.toFixed(1) + ' px, under the readable band');
        assert.ok(value <= BAND[1] * heightPx + EPSILON,
            name + ': ' + tier + ' is ' + value.toFixed(1) + ' px, over the readable band');
    }
    console.log('PASS: 16:9 at ' + name + ' -> status ' + status.map(Math.round).join(',')
        + ' px, controls ' + controls.map(Math.round).join(',')
        + ' px, scrubber ' + scrubber.map(Math.round).join(',')
        + ' px, tiers ' + tierPx.map(([tier, value]) => tier.replace('BRP_font', '') + ' ' + value.toFixed(1) + 'px').join(', '));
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

let cases = 0;
for (const [aspectName, aspect] of ASPECTS) {
    const { stacked, regions } = layout(rows, aspect, BELOW);
    const status = regions.get('status');
    const controls = regions.get('controls');
    const scrubber = regions.get('scrubber');
    assert.equal(stacked, aspect < BELOW, aspectName + ': the stacked variant was ' + (stacked ? 'chosen' : 'not chosen'));

    for (const [key, rect] of regions) {
        assert.ok(rect[0] >= -EPSILON && rect[1] >= -EPSILON, aspectName + ': ' + key + ' starts outside the safe zone');
        assert.ok(edge(rect, 0) <= 1 + EPSILON, aspectName + ': ' + key + ' passes the right edge');
        assert.ok(edge(rect, 1) <= 1 + EPSILON, aspectName + ': ' + key + ' passes the bottom edge');
        assert.ok(rect[2] > 0 && rect[3] > 0, aspectName + ': ' + key + ' has no area');
    }

    const placed = [['status', status], ['controls', controls], ['scrubber', scrubber]];
    for (let a = 0; a < placed.length; a += 1) {
        for (let b = a + 1; b < placed.length; b += 1) {
            const [firstName, first] = placed[a];
            const [secondName, second] = placed[b];
            assert.ok(!overlap(first, second), aspectName + ': ' + firstName + ' overlaps ' + secondName);
        }
    }

    // The scrubber keeps a touch target at every aspect: its stated height in
    // rows of the safe zone is what the reader has to hit.
    assert.ok(scrubber[3] * ROWS >= SCRUBBER_MIN - EPSILON,
        aspectName + ': the scrubber is ' + (scrubber[3] * ROWS).toFixed(2) + ' rows, under the stated ' + SCRUBBER_MIN);

    // The collapsed variants hold the panel's column and width, lose height,
    // stay inside the safe zone, and clash with neither the other panel nor
    // the scrubber.
    for (const [key, panel] of [['status', status], ['controls', controls]]) {
        const folded = regions.get(key + 'Collapsed');
        assert.ok(folded, aspectName + ': ' + key + ' has no collapsed variant');
        assert.equal(folded[0], panel[0], aspectName + ': the folded ' + key + ' changed its column');
        assert.equal(folded[2], panel[2], aspectName + ': the folded ' + key + ' changed its width');
        assert.ok(folded[3] < panel[3], aspectName + ': the folded ' + key + ' did not lose height');
        assert.ok(edge(folded, 1) <= 1 + EPSILON, aspectName + ': the folded ' + key + ' passes the bottom edge');
        assert.ok(!overlap(folded, scrubber), aspectName + ': the folded ' + key + ' overlaps the scrubber');
        const other = key === 'status' ? controls : status;
        assert.ok(!overlap(folded, other), aspectName + ': the folded ' + key + ' overlaps the other panel');
    }

    if (stacked) {
        assert.ok(edge(status, 1) <= controls[1] + EPSILON, aspectName + ': the stacked status panel is not above the controls');
        assert.ok(edge(controls, 1) <= scrubber[1] + EPSILON, aspectName + ': the scrubber is not under the stacked panels');
    } else {
        assert.ok(scrubber[0] >= edge(status, 0) - EPSILON, aspectName + ': the scrubber does not start past the status panel');
        assert.ok(edge(scrubber, 0) <= controls[0] + EPSILON, aspectName + ': the scrubber does not end before the controls panel');
        assert.ok(scrubber[1] >= edge(status, 1) - EPSILON && scrubber[1] >= edge(controls, 1) - EPSILON,
            aspectName + ': the scrubber does not sit under both panels');
    }

    // The same rectangles on two viewports, so a fixed pixel size would show as
    // a rectangle that does not scale with the window.
    const small = pixels(status, 1280, 720);
    const large = pixels(status, 2560, 1440);
    for (let axis = 0; axis < 4; axis += 1) {
        assert.ok(Math.abs(large[axis] - small[axis] * 2) < 1e-6,
            aspectName + ': the status rectangle does not scale with the window');
    }
    for (const [key, rect] of regions) {
        const [x, y, w, h] = pixels(rect, 1920, 1080);
        assert.ok(x >= 0 && y >= 0 && x + w <= 1920 + 1e-6 && y + h <= 1080 + 1e-6,
            aspectName + ': ' + key + ' leaves the 1920 by 1080 window');
        const [ux, uy, uw, uh] = pixels(rect, 3440, 1440);
        assert.ok(ux >= 0 && uy >= 0 && ux + uw <= 3440 + 1e-6 && uy + uh <= 1440 + 1e-6,
            aspectName + ': ' + key + ' leaves the 3440 by 1440 window');
    }

    cases += 1;
    console.log('PASS: ' + aspectName + ' -> ' + (stacked ? 'stacked' : 'side by side')
        + ' [status ' + status.join(',') + '] [controls ' + controls.join(',')
        + '] [scrubber ' + scrubber.join(',') + ']');
}

// Every control the drawing code places, in grid units of the safe zone, for
// one variant: the region backgrounds, the rows of both panels, the scrubber's
// three rows and the pause badge in the middle of the player.
function placements(variant) {
    const { regions } = layout(rows, variant === 1 ? 4 / 3 : 16 / 9, BELOW);
    const found = new Map();
    for (const [key, id] of [['status', 100], ['controls', 108], ['scrubber', 109]]) {
        const region = regions.get(key);
        found.set(id, [region[0] * COLUMNS, region[1] * ROWS, region[2] * COLUMNS, region[3] * ROWS]);
    }
    for (const [key, panel] of [['status', panelRows(DRAW, 'status')], ['controls', panelRows(DRAW, 'controls')]]) {
        const region = regions.get(key);
        for (const row of panel.get(variant)) {
            found.set(row.id, [region[0] * COLUMNS + row.rect[0], region[1] * ROWS + row.rect[1], row.rect[2], row.rect[3], row.tier, key]);
        }
    }
    const scrubber = regions.get('scrubber');
    for (const match of DRAW.matchAll(/\[(\d+),_scrubber,0,(-?[0-9.]+),\(_scrubber select 2\)\*BRP_layoutColumns,(-?[0-9.]+),(\d)\]/g)) {
        found.set(Number(match[1]), [
            scrubber[0] * COLUMNS,
            scrubber[1] * ROWS + Number(match[2]),
            scrubber[2] * COLUMNS,
            Number(match[3])
        ]);
    }
    found.set(121, [14.4, 10.5, 11.2, 2.25]);
    return found;
}

// Every row of both panels sits inside its own region: a row is placed in grid
// units inside a fraction, so a panel that changes width must carry its rows.
for (const [variant, name] of [[0, 'side by side'], [1, 'stacked']]) {
    const placed = placements(variant);
    const { regions } = layout(rows, variant === 1 ? 4 / 3 : 16 / 9, BELOW);
    for (const [key, panel] of [['status', 'status'], ['controls', 'controls']]) {
        const region = regions.get(key);
        const box = [region[0] * COLUMNS, region[1] * ROWS, region[2] * COLUMNS, region[3] * ROWS];
        const ids = [...placed.keys()].filter(id => (placed.get(id)[5] || '') === panel);
        assert.ok(ids.length > 0, name + ': the ' + key + ' panel states no rows');
        for (const id of ids) {
            const [x, y, w, h, tier] = placed.get(id);
            assert.ok(x >= box[0] - EPSILON && y >= box[1] - EPSILON,
                name + ': control ' + id + ' starts outside the ' + key + ' panel');
            assert.ok(x + w <= edge(box, 0) + EPSILON && y + h <= edge(box, 1) + EPSILON,
                name + ': control ' + id + ' passes the edge of the ' + key + ' panel');
            assert.ok(w > 0 && h > 0, name + ': control ' + id + ' has no area');
            assert.ok(tier >= 0 && tier < Object.keys(TIERS).length,
                name + ': control ' + id + ' names a font tier that does not exist');
        }
    }
}

// Every control the clean view shows is created there and holds a rectangle, so
// a viewer who is flying sees the transport and not an empty panel.
const CLEAN = statedList(HUD, 'BRP_hudCleanControls');
assert.ok(CLEAN.length >= 10, 'the clean view states fewer than ten controls');
for (const id of CLEAN) {
    assert.ok(new RegExp('ctrlCreate \\[[^\\n]*?,' + id + '\\]').test(HUD),
        'clean control ' + id + ' is never created in hud.sqf');
    for (const variant of [0, 1]) {
        const rect = placements(variant).get(id);
        assert.ok(rect, 'clean control ' + id + ' has no rectangle in variant ' + variant);
        assert.ok(rect[2] > 0 && rect[3] > 0, 'clean control ' + id + ' has no area in variant ' + variant);
    }
}
// The clean view carries the transport state and the seek keys, and the frame
// keeps the state current.
assert.ok(/ctrlCreate \["RscText",128\]/.test(HUD), 'the clean view has no play-state row');
assert.ok(/ctrlCreate \["RscText",129\]/.test(HUD), 'the clean view has no seek row');
assert.ok(/\[128,\["Play  \(Space\)","Pause  \(Space\)"\] select BRP_playing\] call _text;/.test(HUD),
    'the play-state row is not kept current');
assert.ok(!/_bgControls ctrlShow _interactive/.test(DRAW),
    'the controls panel is still hidden when the cursor is up, so the clean view shows a heading only');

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

const misplaced = [...created].filter(id => !placements(0).has(id) || !placements(1).has(id));
assert.deepEqual(misplaced, [], 'controls created and never laid out: ' + misplaced.join(', '));
console.log('PASS: ' + created.size + ' controls are created and every one is laid out');
console.log('PASS: ' + cases + ' aspects leave the safe zone, overlap nothing and keep the scrubber.');
console.log('PASS: ' + CLEAN.length + ' clean-view controls hold a rectangle in both variants.');
