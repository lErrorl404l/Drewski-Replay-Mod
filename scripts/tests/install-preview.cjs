'use strict';
// Preview installer checks: argument handling, the mission name, the runtime
// overlay, the revision check and a full install into a scratch game folder.
// No Arma install, no game process and no network.
// Usage: node scripts/tests/install-preview.cjs

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { openPbo, unpack, member, savePbo } = require('../../producer/portable/lib/pbo-runtime.cjs');
const { parseArguments, missionNameOf, revisionOf, install, Problem } = require('../install-preview.cjs');

const SCRIPT = path.join(__dirname, '..', 'install-preview.cjs');
const CHECKOUT_REVISION = fs.readFileSync(
    path.join(__dirname, '..', '..', 'producer', 'runtime', 'replay', 'version.sqf'), 'utf8'
).match(/BRP_runtimeRevision\s*=\s*"([^"]*)"/)[1];
const area = fs.mkdtempSync(path.join(os.tmpdir(), 'install-preview-test-'));
let checks = 0;

function ok(condition, what) {
    checks += 1;
    assert.ok(condition, what);
}

function run(args) {
    const result = spawnSync(process.execPath, [SCRIPT, ...args], { encoding: 'utf8' });
    return { code: result.status, out: result.stdout, err: result.stderr };
}

// A replay with the members the installer reads and an old runtime revision.
function writeReplay(file) {
    savePbo(file, [
        member('init.sqf', Buffer.from('BRP_probe = false;\n')),
        member('replay\\manifest.sqf', Buffer.from('[1,"Altis",0]\n')),
        member('replay\\version.sqf', Buffer.from('BRP_runtimeRevision = "20200101.1";\n')),
        member('replay\\camera.sqf', Buffer.from('// old runtime\n')),
        member('replay\\read117.sqf', Buffer.from('// export patched\n'))
    ]);
}

function tree() {
    const root = path.join(area, 'tree');
    const game = path.join(root, 'Arma 3');
    const prefix = path.join(root, 'pfx');
    const documents = path.join(prefix, 'drive_c', 'users', 'steamuser', 'Documents');
    const main = path.join(documents, 'Arma 3', 'missions');
    const other = path.join(documents, 'Arma 3 - Other Profiles', 'Barker', 'missions');
    for (const folder of [path.join(game, 'Missions'), main, other]) fs.mkdirSync(folder, { recursive: true });
    const replay = path.join(root, 'Preview.pbo');
    writeReplay(replay);
    return { root, game, prefix, main, other, replay };
}

function check() {
    // Arguments.
    assert.throws(() => parseArguments(['node', SCRIPT]), Problem);
    assert.throws(() => parseArguments(['node', SCRIPT, 'a.pbo']), Problem);
    assert.throws(() => parseArguments(['node', SCRIPT, 'a.pbo', 'b', 'c']), Problem);
    assert.throws(() => parseArguments(['node', SCRIPT, 'a.pbo', 'b', '--nope']), Problem);
    ok(parseArguments(['node', SCRIPT, 'a.pbo', 'b']).prefix.includes('compatdata'), 'the prefix defaults beside the game');
    ok(parseArguments(['node', SCRIPT, 'a.pbo', 'b', '--dry-run']).dry, 'a dry run is stated');
    ok(parseArguments(['node', SCRIPT, 'a.pbo', 'b', '--prefix', '/p']).prefix === '/p', 'the prefix can be stated');

    // The name keeps the recording's world and does not repeat it.
    ok(missionNameOf('/x/Preview.Farabad.pbo', 'Farabad') === 'Preview.Farabad.pbo', 'a world suffix is not repeated');
    ok(missionNameOf('/x/Preview.pbo', 'Altis') === 'Preview.Altis.pbo', 'a replay without a world gains one');
    ok(missionNameOf('/x/Preview.altis.pbo', 'Altis') === 'Preview.Altis.pbo', 'a suffix matches without case');

    // The revision reader.
    ok(revisionOf('BRP_runtimeRevision = "20261212.22";') === '20261212.22', 'a revision is read');
    ok(revisionOf('nothing here') === '', 'an absent revision is empty');

    // A full install into a scratch tree, twice, with a stale profile copy.
    const fixture = tree();
    const stale = path.join(fixture.main, 'Preview.Altis.pbo');
    fs.writeFileSync(stale, 'stale\n');
    const first = run([fixture.replay, fixture.game, '--prefix', fixture.prefix]);
    ok(first.code === 0, 'the install exits 0: ' + first.err);
    ok(first.out.includes('installed  revision ' + CHECKOUT_REVISION), 'the installed revision is the checkout revision');
    ok(first.out.includes('checkout   revision ' + CHECKOUT_REVISION), 'the checkout revision is stated beside it');
    const target = path.join(fixture.game, 'Missions', 'Preview.Altis.pbo');
    ok(fs.existsSync(target), 'the mission is in the game Missions folder');
    ok(first.out.includes(target), 'the resulting path is printed');
    ok(!fs.existsSync(stale), 'a stale profile copy is removed');
    const written = openPbo(target);
    const camera = written.find(entry => entry.name.toLowerCase() === 'replay\\camera.sqf');
    ok(unpack(camera).toString('utf8').includes('BRP_fnc_adjustSensitivity'), 'the runtime is overlaid from the checkout');
    ok(written.some(entry => entry.name.toLowerCase() === 'replay\\read117.sqf'), 'read117.sqf is kept as the export patched it');
    ok(unpack(written.find(entry => entry.name.toLowerCase() === 'replay\\read117.sqf')).toString('utf8').includes('export patched'), 'read117.sqf is not replaced by the checkout');
    const digest = first.out.match(/sha256\s+([0-9a-f]{64})/);
    ok(digest !== null, 'a digest is printed');

    // Idempotent: the same bytes and the same report.
    const second = run([fixture.replay, fixture.game, '--prefix', fixture.prefix]);
    ok(second.code === 0, 'the second install exits 0');
    ok(second.out.match(/sha256\s+([0-9a-f]{64})/)[1] === digest[1], 'the second install writes the same bytes');
    ok(second.out.includes('0 stale copy(ies) removed'), 'the second install finds nothing stale');

    // A dry run writes nothing.
    const dryTarget = path.join(fixture.root, 'dry', 'Arma 3', 'Missions');
    fs.mkdirSync(dryTarget, { recursive: true });
    const dry = run([fixture.replay, path.join(fixture.root, 'dry', 'Arma 3'), '--prefix', fixture.prefix, '--dry-run']);
    ok(dry.code === 0, 'a dry run exits 0');
    ok(!fs.existsSync(path.join(dryTarget, 'Preview.Altis.pbo')), 'a dry run writes no mission');

    // Exit codes for an input it cannot use and a file that is missing.
    ok(run([path.join(area, 'absent.pbo'), fixture.game, '--prefix', fixture.prefix]).code === 2, 'a missing replay exits 2');
    ok(run([fixture.replay, path.join(area, 'absent-game'), '--prefix', fixture.prefix]).code === 2, 'a missing game folder exits 2');
    const noInit = path.join(area, 'no-init.Altis.pbo');
    savePbo(noInit, [member('replay\\version.sqf', Buffer.from('BRP_runtimeRevision = "x";\n'))]);
    ok(run([noInit, fixture.game, '--prefix', fixture.prefix]).code === 3, 'a PBO that is not a replay exits 3');

    // The revision check refuses a mission whose runtime does not state the
    // checkout's revision, which is what a half-applied overlay looks like.
    const half = path.join(area, 'half.Altis.pbo');
    savePbo(half, [member('init.sqf', Buffer.from('')), member('replay\\version.sqf', Buffer.from('BRP_runtimeRevision = "19990101.1";\n'))]);
    const served = path.join(area, 'serve.Altis.pbo');
    savePbo(served, [member('init.sqf', Buffer.from('')), member('replay\\version.sqf', Buffer.from('BRP_runtimeRevision = "' + CHECKOUT_REVISION + '";\n'))]);
    const forced = install({ input: half, game: fixture.game, prefix: fixture.prefix, dry: true });
    ok(forced.installed === CHECKOUT_REVISION, 'the overlay replaces an old revision even in a dry run');
    ok(install({ input: served, game: fixture.game, prefix: fixture.prefix, dry: true }).installed === CHECKOUT_REVISION, 'a mission already on the checkout revision installs');

    return checks;
}

try {
    const total = check();
    console.log('install-preview: ' + total + ' checks pass');
    process.exitCode = 0;
} catch (error) {
    console.error('FAIL: ' + error.message);
    process.exitCode = 1;
} finally {
    fs.rmSync(area, { recursive: true, force: true });
}
