'use strict';
// The runtime revision gate against synthetic repositories. Each case commits
// one change on top of a base and states the verdict the gate must reach, so a
// rule about what counts as a runtime change is stated once and measured.
// Usage: node validation/tests/check-runtime-revision.cjs

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const gate = require('../check-runtime-revision.cjs');

const script = path.join(__dirname, '..', 'check-runtime-revision.cjs');
const repository = path.join(__dirname, '..', '..');
const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'runtime-revision-'));

const BASE = 'origin/integration';

function git(root, args) {
    const result = spawnSync('git', args, { cwd: root, encoding: 'utf8' });
    assert.equal(result.status, 0, 'git ' + args.join(' ') + ' failed: ' + result.stderr);
    return result.stdout;
}

function write(root, file, body) {
    const full = path.join(root, file);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, body);
}

function revision(value) {
    return 'BRP_runtimeRevision = "' + value + '";\n';
}

function commit(root, message) {
    git(root, ['add', '--all']);
    git(root, ['commit', '-q', '-m', message]);
}

// A repository whose base commit is the state a pull request starts from, held
// as origin/integration so the default base ref is exercised too.
function repo(name) {
    const root = path.join(folder, name);
    fs.mkdirSync(root, { recursive: true });
    git(root, ['init', '-q', '-b', 'integration']);
    git(root, ['config', 'user.email', 'gate@example.invalid']);
    git(root, ['config', 'user.name', 'Gate Test']);
    git(root, ['config', 'commit.gpgsign', 'false']);
    write(root, gate.VERSION, revision('20261213.55'));
    write(root, 'producer/runtime/replay/dust.sqf', 'BRP_dustStep = 0.1;\n');
    write(root, 'docs/Maintenance.md', '# Maintenance map\n');
    commit(root, 'base');
    git(root, ['update-ref', 'refs/remotes/' + BASE, 'HEAD']);
    return root;
}

function run(root, args) {
    return spawnSync(process.execPath, [script, ...args], { cwd: root, encoding: 'utf8' });
}

function cases() {
    const bumped = repo('bumped');
    write(bumped, 'producer/runtime/replay/dust.sqf', 'BRP_dustStep = 0.2;\n');
    write(bumped, gate.VERSION, revision('20261213.56'));
    commit(bumped, 'replay: halve the dust step');
    const bumpedRun = run(bumped, []);
    assert.equal(bumpedRun.status, 0, 'a runtime change with a bump passes: ' + bumpedRun.stdout + bumpedRun.stderr);
    assert.match(bumpedRun.stdout, /20261213\.55 -> 20261213\.56/, 'the two revisions are stated');
    assert.match(bumpedRun.stdout, /Result: PASS/);

    const stale = repo('stale');
    write(stale, 'producer/runtime/replay/dust.sqf', 'BRP_dustStep = 0.2;\n');
    commit(stale, 'replay: halve the dust step');
    const staleRun = run(stale, ['--base', BASE]);
    assert.equal(staleRun.status, 1, 'a runtime change with no bump fails');
    assert.match(staleRun.stdout, /producer\/runtime\/replay\/dust\.sqf/, 'the changed runtime file is named');
    assert.match(staleRun.stdout, /version\.sqf did not/, 'the gate states what is missing');
    assert.match(staleRun.stdout, /Result: FAIL/);
    assert.equal(run(stale, []).status, 1, 'the default base ref is origin/integration');

    const docs = repo('docs');
    write(docs, 'docs/Maintenance.md', '# Maintenance map\n\nThe gate reads one diff.\n');
    commit(docs, 'docs: state the gate');
    assert.equal(run(docs, []).status, 0, 'a docs-only change passes');
    assert.deepEqual(gate.inspect({ root: docs, base: BASE }).runtime, [], 'a docs change is not a runtime change');

    const comment = repo('comment');
    write(comment, 'producer/runtime/replay/dust.sqf', '// Halved by hand on test evidence.\nBRP_dustStep = 0.2;\n');
    commit(comment, 'replay: state why the step halved');
    const commentRun = run(comment, ['--base', BASE]);
    assert.equal(commentRun.status, 1, 'a comment-only runtime change still needs a bump');
    assert.match(commentRun.stdout, /dust\.sqf/, 'the comment-only change is named');

    const valueOnly = repo('value-only');
    write(valueOnly, 'producer/runtime/replay/dust.sqf', 'BRP_dustStep = 0.2;\n');
    write(valueOnly, gate.VERSION, '// Replay runtime revision, stated by the bytes above.\n' + revision('20261213.55'));
    commit(valueOnly, 'replay: reword the revision comment');
    const valueRun = run(valueOnly, ['--base', BASE]);
    assert.equal(valueRun.status, 1, 'a version.sqf edit that keeps the value is not a bump');
    assert.match(valueRun.stdout, /still states 20261213\.55/, 'the unchanged value is stated');

    const alone = repo('alone');
    write(alone, gate.VERSION, revision('20261213.56'));
    commit(alone, 'replay: state the revision');
    assert.equal(run(alone, ['--base', BASE]).status, 0, 'a bump with no runtime change passes');
    assert.match(run(alone, ['--base', BASE]).stdout, /version\.sqf moved 20261213\.55 -> 20261213\.56/,
        'a bump on its own is stated');

    const removed = repo('removed');
    fs.rmSync(path.join(removed, 'producer/runtime/replay/dust.sqf'));
    commit(removed, 'replay: drop the dust step');
    assert.equal(run(removed, ['--base', BASE]).status, 1, 'a deleted runtime file needs a bump');

    const moved = repo('moved');
    fs.renameSync(path.join(moved, 'producer/runtime/replay/dust.sqf'), path.join(moved, 'dust-notes.md'));
    commit(moved, 'docs: move the dust note');
    const movedRun = run(moved, ['--base', BASE]);
    assert.equal(movedRun.status, 1, 'a runtime file moved out of the runtime needs a bump');
    assert.match(movedRun.stdout, /producer\/runtime\/replay\/dust\.sqf/, 'the side that left the runtime is named');

    const nothing = repo('nothing');
    assert.equal(run(nothing, ['--base', BASE]).status, 0, 'an unchanged tree passes');
    assert.match(run(nothing, ['--base', BASE]).stdout, /No file under producer\/runtime\/ changed/);

    const missing = repo('missing');
    assert.equal(run(missing, ['--base', 'origin/absent']).status, 2, 'an unknown base ref is a setup fault');

    const blank = repo('blank');
    write(blank, 'producer/runtime/replay/dust.sqf', 'BRP_dustStep = 0.2;\n');
    write(blank, gate.VERSION, '// Replay runtime revision.\n');
    commit(blank, 'replay: remove the revision');
    assert.equal(run(blank, ['--base', BASE]).status, 2, 'a version.sqf that states no revision is a setup fault');

    const bogus = run(repo('bogus'), ['--base']);
    assert.equal(bogus.status, 2, 'a flag with no value is a setup fault');
    assert.equal(run(repo('unknown'), ['--runtime', 'x']).status, 2, 'an unknown argument is a setup fault');

    const outside = path.join(folder, 'outside');
    fs.mkdirSync(outside);
    assert.equal(run(outside, ['--base', BASE]).status, 2, 'a folder outside git is a setup fault');

    // The shipped tree is judged against the branch it merges into, when that
    // ref is present in this checkout. A runtime change here with no bump is
    // the defect the gate exists for, so this case may fail honestly.
    if (spawnSync('git', ['rev-parse', '--verify', '--quiet', BASE], { cwd: repository }).status === 0) {
        const live = run(repository, []);
        assert.equal(live.status, 0, 'the shipped tree names its own runtime: ' + live.stdout + live.stderr);
    }

    return ['bump passes', 'stale fails', 'docs pass', 'comment needs a bump', 'same value fails',
        'bump alone passes', 'deletion', 'move out of the runtime', 'unchanged tree', 'unknown base',
        'no revision stated', 'bad arguments', 'outside git', 'shipped tree'];
}

try {
    const passed = cases();
    process.stdout.write('Runtime revision gate test: ' + passed.length + ' cases pass\n');
} finally {
    fs.rmSync(folder, { recursive: true, force: true });
}
