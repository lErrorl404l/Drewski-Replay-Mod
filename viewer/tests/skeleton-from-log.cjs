'use strict';

// Turns the server log of viewer/tests/SkeletonProbe.VR into the two records
// the pose masks are derived from: skeleton-engine.json, {bone: parent} in the
// engine's report order with the root mapped to "", and skeleton-selection.json,
// each bone's selection position as the engine answered it plus whether that
// answer was exactly the model origin. A bone at the origin is one the engine
// cannot address. Without --check it writes the files; with --check it only
// compares, so a drift between the committed records and the engine fails.
// --report prints, for every model in the log, which mask bones the engine
// addresses and which it does not, so a mod soldier's membership can be read
// off the same run.
//
// Usage: node viewer/tests/skeleton-from-log.cjs <server.log> [--check | --report]
// Exit 0 on a report that matches or files just written, 1 on a drift or a
// report that cannot be read, 2 on a usage fault.

const fs = require('node:fs');
const path = require('node:path');

const SKELETON = path.join(__dirname, '..', 'addon-source', 'skeleton-engine.json');
const SELECTION = path.join(__dirname, '..', 'addon-source', 'skeleton-selection.json');

// diag_log may quote a line on the console and may print it bare. Both forms
// carry the same fields.
const BONE = /BONE (\d+)\|([^|"]*)\|([^"|]*)/;
const SELECTION_LINE = /SEL (\d+)\|([^|"]*)\|(true|false)\|\[([^\]"]*)\]/;
const MODEL = /MODEL\|([^|"]*)\|/;

function numbers(text) {
    const parts = text.split(',').map(part => Number(part.trim()));
    if (parts.length !== 3 || parts.some(value => !Number.isFinite(value))) {
        throw new Error('Selection position is not three numbers: [' + text + ']');
    }
    return parts;
}

// Each MODEL line opens a section. A bone line and a selection line are indexed
// within their section, so the two are joined by index, and the first section
// is the vanilla soldier.
function sections(log) {
    const found = new Map();
    let current = null;
    for (const line of fs.readFileSync(log, 'utf8').split('\n')) {
        const model = MODEL.exec(line);
        if (model) {
            current = { tag: model[1], parents: {}, selections: {}, order: [], selIndex: {} };
            if (found.has(current.tag)) throw new Error('duplicate model section ' + current.tag);
            found.set(current.tag, current);
            continue;
        }
        if (!current) continue;
        const bone = BONE.exec(line);
        if (bone) {
            const index = Number(bone[1]);
            const name = bone[2];
            if (index !== current.order.length) {
                throw new Error('bone ' + index + ' out of order at ' + name + ' in ' + current.tag);
            }
            if (Object.hasOwn(current.parents, name)) throw new Error('duplicate bone ' + name);
            current.order.push(name);
            current.parents[name] = bone[3];
            continue;
        }
        const selection = SELECTION_LINE.exec(line);
        if (selection) {
            const index = Number(selection[1]);
            const name = selection[2];
            if (current.selIndex[name] !== undefined) throw new Error('duplicate selection ' + name);
            if (!Number.isInteger(index) || index < 0) throw new Error('selection index ' + index + ' at ' + name);
            current.selIndex[name] = index;
            current.selections[name] = { atOrigin: selection[3] === 'true', at: numbers(selection[4]) };
        }
    }
    if (found.size === 0) throw new Error('the log holds no MODEL line');
    return found;
}

// The first section is the model the masks ship for. A section with no BONE
// line is not a skeleton.
function parse(log) {
    const all = sections(log);
    for (const [tag, section] of all) {
        if (section.order.length === 0) throw new Error('the ' + tag + ' section holds no BONE line');
    }
    const vanilla = all.values().next().value;
    return vanilla.parents;
}

function selectionOf(log) {
    const all = sections(log);
    const vanilla = all.values().next().value;
    for (const bone of vanilla.order) {
        if (!Object.hasOwn(vanilla.selections, bone)) {
            throw new Error('the ' + vanilla.tag + ' section states no SEL line for ' + bone);
        }
    }
    const record = {};
    for (const bone of vanilla.order) record[bone] = vanilla.selections[bone];
    return record;
}

function text(value) {
    return JSON.stringify(value, null, 2) + '\n';
}

function compare(target, value) {
    const current = fs.existsSync(target) ? fs.readFileSync(target, 'utf8') : '';
    return current === text(value);
}

// The membership report reads the unfiltered rules against the engine's answer,
// so the count states what the probe removed without depending on the filter
// already having been applied.
function report(log) {
    const { derive } = require(path.join(__dirname, '..', 'addon-source', 'masks.cjs'));
    const all = sections(log);
    const lines = [];
    for (const [tag, section] of all) {
        if (section.order.length === 0) continue;
        const every = Object.fromEntries(section.order.map(bone => [bone, { atOrigin: false, at: [0, 1, 0] }]));
        const full = derive(section.parents, every);
        const filtered = derive(section.parents, section.selections);
        for (const mask of ['Upper', 'Stance', 'Full']) {
            const left = full[mask].filter(bone => !filtered[mask].includes(bone));
            const unaddressed = section.order.filter(bone => !Object.hasOwn(section.selections, bone));
            lines.push(tag + ' ' + mask + ' bones=' + filtered[mask].length
                + ' left=' + (left.length ? left.join(',') : '-')
                + ' unrecorded=' + (unaddressed.length ? unaddressed.join(',') : '-'));
        }
    }
    return lines.join('\n');
}

function main(argv) {
    const [log, flag] = argv;
    if (!log) {
        console.error('Usage: node viewer/tests/skeleton-from-log.cjs <server.log> [--check | --report]');
        return 2;
    }
    const skeleton = parse(log);
    if (flag === '--report') {
        console.log(report(log));
        return 0;
    }
    const selections = selectionOf(log);
    if (flag === '--check') {
        if (!compare(SKELETON, skeleton)) {
            console.error('skeleton-engine.json differs from the engine report at ' + log);
            return 1;
        }
        if (!compare(SELECTION, selections)) {
            console.error('skeleton-selection.json differs from the engine report at ' + log);
            return 1;
        }
        console.log('skeleton-engine.json and skeleton-selection.json match the engine report: '
            + Object.keys(skeleton).length + ' bones');
        return 0;
    }
    if (flag !== undefined) {
        console.error('Unknown argument: ' + flag);
        return 2;
    }
    fs.writeFileSync(SKELETON, text(skeleton));
    fs.writeFileSync(SELECTION, text(selections));
    console.log('Wrote ' + SKELETON + ' and ' + SELECTION + ' with ' + Object.keys(skeleton).length + ' bones');
    return 0;
}

if (require.main === module) {
    try {
        process.exitCode = main(process.argv.slice(2));
    } catch (error) {
        console.error(error.message);
        process.exitCode = 1;
    }
}

module.exports = { parse, selectionOf, sections, report };
