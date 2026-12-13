'use strict';
// A converted replay carries its own copy of the runtime, and the installer and
// the preview check compare the revision that copy states. Two different
// runtimes that answer to one revision make a replay claim a tree it was not
// built from, so a change to the runtime bytes must move BRP_runtimeRevision.
// This gate reads the committed diff against a base ref and fails when the
// runtime changed and the revision did not. It reads committed trees only: a
// change in the working folder is not in a tree that will be merged.
// Usage: node validation/check-runtime-revision.cjs [--base <ref>] [--root <dir>]
// Exit 0 on a consistent tree, 1 on a runtime change with no bump, 2 on a
// setup fault.

const path = require('node:path');
const { spawnSync } = require('node:child_process');

const DEFAULT_BASE = 'origin/integration';
// Every runtime byte the replay ships lives under this prefix. A comment
// change counts as a change, because the shipped source is what it names.
const RUNTIME = 'producer/runtime/';
const VERSION = 'producer/runtime/replay/version.sqf';
const REVISION = /BRP_runtimeRevision\s*=\s*"([^"\s]*)"/;

function git(root, args) {
    return spawnSync('git', args, { cwd: root, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
}

// --name-status states both sides of a rename or a copy, and --name-only states
// one. A runtime file moved to docs/ leaves the runtime either way, so the diff
// is read as --name-status and both paths count.
function parseDiff(text) {
    const paths = [];
    for (const line of text.split('\n')) {
        if (line === '') continue;
        for (const field of line.split('\t').slice(1)) paths.push(field);
    }
    return paths;
}

// A revision is absent when the base tree holds no version.sqf, and that is
// not the same as a file that states nothing. The two cases are kept apart.
function revisionOf(root, ref) {
    const result = git(root, ['show', ref + ':' + VERSION]);
    if (result.status !== 0) return { present: false, value: null };
    const match = REVISION.exec(result.stdout);
    return { present: true, value: match === null ? null : match[1] };
}

// The base ref is compared through its merge base, so a base branch that moved
// on its own does not fail a pull request that did not touch those files.
function inspect(options) {
    const stated = options || {};
    const base = stated.base || DEFAULT_BASE;
    const start = stated.root || process.cwd();
    const fault = reason => ({ code: 2, base, reason });

    const inside = git(start, ['rev-parse', '--show-toplevel']);
    if (inside.error) {
        return fault('git did not run: ' + inside.error.message);
    }
    if (inside.status !== 0) {
        return fault('No git checkout at ' + path.resolve(start) + '.');
    }
    const root = inside.stdout.trim();
    if (git(root, ['rev-parse', '--verify', '--quiet', base + '^{commit}']).status !== 0) {
        return fault('No such base ref: ' + base + '. Fetch it, or name one with --base <ref>.');
    }

    const diff = git(root, ['diff', '--name-status', '-M', '--no-color', base + '...HEAD']);
    if (diff.status !== 0) {
        return fault('git diff against ' + base + ' failed: ' + diff.stderr.trim());
    }

    const changed = [...new Set(parseDiff(diff.stdout))];
    const runtime = changed.filter(file => file.startsWith(RUNTIME) && file !== VERSION);
    const versionChanged = changed.includes(VERSION);
    const before = revisionOf(root, base);
    const after = revisionOf(root, 'HEAD');
    const listed = runtime.join(', ');
    const count = runtime.length + ' file(s) under ' + RUNTIME;
    const from = before.present ? before.value : '(absent)';

    if (versionChanged && (!after.present || after.value === null)) {
        return fault(VERSION + ' in HEAD states no BRP_runtimeRevision.');
    }
    if (runtime.length === 0) {
        return {
            code: 0, base, root, changed, runtime, versionChanged, before, after,
            reason: versionChanged
                ? 'No runtime file changed, and version.sqf moved ' + from + ' -> ' + after.value + '.'
                : 'No file under ' + RUNTIME + ' changed between ' + base + ' and HEAD.',
        };
    }
    if (!versionChanged) {
        return {
            code: 1, base, root, changed, runtime, versionChanged, before, after,
            reason: count + ' changed and ' + VERSION + ' did not: ' + listed,
        };
    }
    if (after.value === from) {
        return {
            code: 1, base, root, changed, runtime, versionChanged, before, after,
            reason: count + ' changed and ' + VERSION + ' still states ' + from + ': ' + listed,
        };
    }
    return {
        code: 0, base, root, changed, runtime, versionChanged, before, after,
        reason: 'Revision ' + from + ' -> ' + after.value + ' for ' + count + '.',
    };
}

function main(argv) {
    const options = { base: DEFAULT_BASE, root: process.cwd() };
    for (let index = 0; index < argv.length; index += 1) {
        const flag = argv[index];
        if (flag === '--base' || flag === '--root') {
            const value = argv[index + 1];
            if (value === undefined || value.startsWith('--')) {
                process.stderr.write(flag + ' needs a value\n');
                return 2;
            }
            options[flag.slice(2)] = value;
            index += 1;
            continue;
        }
        process.stderr.write('Unknown argument: ' + flag + '\n');
        return 2;
    }

    const result = inspect(options);
    for (const file of result.runtime || []) process.stdout.write('  ' + file + '\n');
    if (result.code === 2) {
        process.stderr.write(result.reason + '\n');
        return 2;
    }
    process.stdout.write(result.reason + '\n');
    if (result.code !== 0) {
        process.stdout.write('Result: FAIL\n');
        return 1;
    }
    process.stdout.write('Result: PASS\n');
    return 0;
}

module.exports = { inspect, parseDiff, revisionOf, main, DEFAULT_BASE, RUNTIME, VERSION };

if (require.main === module) process.exitCode = main(process.argv.slice(2));
