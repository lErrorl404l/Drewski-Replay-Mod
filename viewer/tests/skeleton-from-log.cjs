'use strict';

// Turns the server log of viewer/tests/SkeletonProbe.VR into the skeleton the
// masks are derived from: {bone: parent} in the engine's report order, with the
// root mapped to "". Without --check it writes the file; with --check it only
// compares, so a drift between the committed skeleton and the engine fails.
//
// Usage: node viewer/tests/skeleton-from-log.cjs <server.log> [--check]
// Exit 0 on a report that matches or a file just written, 1 on a drift or a
// report that cannot be read, 2 on a usage fault.

const fs = require('node:fs');
const path = require('node:path');

const TARGET = path.join(__dirname, '..', 'addon-source', 'skeleton-engine.json');

// diag_log may quote a line on the console and may print it bare. Both forms
// carry the same three fields.
const BONE = /BONE (\d+)\|([^|"]*)\|([^"|]*)/;

function parse(log) {
    const skeleton = {};
    const seen = [];
    for (const line of fs.readFileSync(log, 'utf8').split('\n')) {
        const match = BONE.exec(line);
        if (!match) continue;
        const index = Number(match[1]);
        const name = match[2];
        const parent = match[3];
        if (index !== seen.length) throw new Error('bone ' + index + ' out of order at ' + name);
        if (Object.hasOwn(skeleton, name)) throw new Error('duplicate bone ' + name);
        seen.push(name);
        skeleton[name] = parent;
    }
    if (seen.length === 0) throw new Error('the log holds no BONE line');
    return skeleton;
}

function main(argv) {
    const [log, flag] = argv;
    if (!log) {
        console.error('Usage: node viewer/tests/skeleton-from-log.cjs <server.log> [--check]');
        return 2;
    }
    const skeleton = parse(log);
    const text = JSON.stringify(skeleton, null, 2) + '\n';
    if (flag === '--check') {
        const current = fs.existsSync(TARGET) ? fs.readFileSync(TARGET, 'utf8') : '';
        if (current !== text) {
            console.error('skeleton-engine.json differs from the engine report at ' + log);
            return 1;
        }
        console.log('skeleton-engine.json matches the engine report: ' + Object.keys(skeleton).length + ' bones');
        return 0;
    }
    if (flag !== undefined) {
        console.error('Unknown argument: ' + flag);
        return 2;
    }
    fs.writeFileSync(TARGET, text);
    console.log('Wrote ' + TARGET + ' with ' + Object.keys(skeleton).length + ' bones');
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

module.exports = { parse };
