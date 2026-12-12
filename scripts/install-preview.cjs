'use strict';
// Install one replay as a preview mission, with this checkout's runtime.
//
// A replay is embedded with the runtime it was exported with, so a preview of a
// runtime change has to replace those files in the mission itself. The overlay
// is the same one validation/probe-replay.cjs uses for its probe copy: every
// file under producer/runtime/replay, except read117.sqf, which an export
// patches to read its own page layout and must stay a pair with that export.
//
// The installed copy goes into <game>/Missions. A copy of the same name in a
// profile's missions folder shadows the game folder, so every such copy is
// deleted. The revision the installed mission states is read back from the file
// that was written and compared with the checkout, because an overlay that
// half-applied would otherwise install silently.
//
// Usage: node scripts/install-preview.cjs <replay.pbo> "<game folder>" [--prefix <prefix>] [--dry-run]
//
// Exit 0 installed, 2 the arguments or the input are unusable, 3 a file the
// install needs is missing, 4 the installed and checkout revisions differ.

const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { openPbo, unpack, member, savePbo } = require('../producer/portable/lib/pbo-runtime.cjs');
const { shippedRuntime, checkoutRevision, worldOf } = require('../validation/probe-replay.cjs');

const REPO = path.join(__dirname, '..');
const RUNTIME = path.join(REPO, 'producer', 'runtime', 'replay');
const DEFAULT_PREFIX = process.env.BRP_PREFIX
    || '/ext/SteamLibrary/steamapps/compatdata/107410/pfx';
const RUN_FILE = 'replay\\version.sqf';

class Problem extends Error {
    constructor(message, code) {
        super(message);
        this.code = code;
    }
}

function parseArguments(argv) {
    const values = { input: '', game: '', prefix: DEFAULT_PREFIX, dry: false };
    const rest = argv.slice(2);
    for (let index = 0; index < rest.length; index += 1) {
        const argument = rest[index];
        if (argument === '--prefix') {
            values.prefix = rest[index += 1] || '';
            if (values.prefix === '') throw new Problem('--prefix needs a folder', 2);
        } else if (argument.startsWith('--prefix=')) {
            values.prefix = argument.slice('--prefix='.length);
        } else if (argument === '--dry-run') {
            values.dry = true;
        } else if (argument.startsWith('--')) {
            throw new Problem('unknown option ' + argument, 2);
        } else if (values.input === '') {
            values.input = argument;
        } else if (values.game === '') {
            values.game = argument;
        } else {
            throw new Problem('more than one replay or game folder was stated: ' + argument, 2);
        }
    }
    if (values.input === '' || values.game === '') {
        throw new Problem('usage: node scripts/install-preview.cjs <replay.pbo> "<game folder>" [--prefix <prefix>] [--dry-run]', 2);
    }
    return values;
}

function revisionOf(text) {
    const found = text.match(/BRP_runtimeRevision\s*=\s*"([^"]*)"/);
    return found === null ? '' : found[1];
}

// The name the mission takes: the input name without a world suffix the
// recording already carries, then the recording's own world. A preview of an
// Altis replay is therefore <name>.Altis.pbo, and another terrain is not
// relabelled as Altis.
function missionNameOf(input, world) {
    let base = path.basename(input).replace(/\.pbo$/i, '');
    const suffix = '.' + world;
    if (base.toLowerCase().endsWith(suffix.toLowerCase())) {
        base = base.slice(0, base.length - suffix.length);
    }
    return base + '.' + world + '.pbo';
}

// The runtime files the install needs, as archive member name to source path.
// A missing source is a missing file, not an install with one fewer file.
function runtimeSources() {
    const files = shippedRuntime();
    for (const [name, source] of files) {
        if (!fs.existsSync(source)) throw new Problem('the runtime file ' + path.relative(REPO, source) + ' for ' + name + ' is missing', 3);
    }
    if (files.size === 0) throw new Problem('no runtime files were found under ' + RUNTIME, 3);
    return files;
}

// The same overlay the probe copy applies: replace each runtime member in place,
// add any the archive does not carry, and leave every other member as built.
function overlay(entries, files) {
    const written = [];
    let refreshed = 0;
    let added = 0;
    for (const entry of entries) {
        const key = entry.name.toLowerCase();
        if (files.has(key)) {
            written.push(member(entry.name, fs.readFileSync(files.get(key))));
            refreshed += 1;
        } else {
            written.push(member(entry.name, unpack(entry)));
        }
    }
    for (const [key, source] of files) {
        if (written.some(entry => entry.name.toLowerCase() === key)) continue;
        written.push(member(key, fs.readFileSync(source)));
        added += 1;
    }
    return { written, refreshed, added };
}

// The Documents folders under the prefix that hold missions. Arma reads
// Documents/Arma 3/missions and one folder per other profile.
function profileMissionFolders(prefix) {
    const documents = path.join(prefix, 'drive_c', 'users', 'steamuser', 'Documents');
    if (!fs.existsSync(documents)) return [];
    const folders = [];
    for (const name of fs.readdirSync(documents)) {
        if (!name.startsWith('Arma 3')) continue;
        const root = path.join(documents, name);
        if (!fs.statSync(root).isDirectory()) continue;
        folders.push(path.join(root, 'missions'));
        if (name === 'Arma 3 - Other Profiles') {
            for (const profile of fs.readdirSync(root)) {
                const folder = path.join(root, profile, 'missions');
                if (fs.existsSync(folder)) folders.push(folder);
            }
        }
    }
    return folders.filter(folder => fs.existsSync(folder));
}

// A profile copy of the same mission name shadows the game folder, so it goes.
function removeStale(folders, name, dry) {
    const removed = [];
    for (const folder of folders) {
        for (const file of fs.readdirSync(folder)) {
            if (file.toLowerCase() !== name.toLowerCase()) continue;
            const target = path.join(folder, file);
            if (!dry) fs.rmSync(target, { force: true });
            removed.push(target);
        }
    }
    return removed;
}

function digestOf(file) {
    return crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
}

function install(values) {
    const input = path.resolve(values.input);
    if (!fs.existsSync(input)) throw new Problem('the replay ' + values.input + ' is missing', 2);
    const game = path.resolve(values.game);
    if (!fs.existsSync(game) || !fs.statSync(game).isDirectory()) {
        throw new Problem('the game folder ' + values.game + ' is missing', 2);
    }
    let entries;
    try {
        entries = openPbo(input);
    } catch (error) {
        throw new Problem('the replay could not be read: ' + error.message, 2);
    }
    if (!entries.some(entry => entry.name.toLowerCase() === 'init.sqf')) {
        throw new Problem('the replay holds no init.sqf, so it is not an exported replay mission', 3);
    }
    const files = runtimeSources();
    const checkout = checkoutRevision();
    if (checkout.absent || checkout.revision === '') {
        throw new Problem('the checkout states no revision in producer/runtime/replay/version.sqf', 3);
    }

    const world = worldOf(input, entries) || 'Altis';
    const name = missionNameOf(input, world);
    const folder = path.join(game, 'Missions');
    const target = path.join(folder, name);

    const { written, refreshed, added } = overlay(entries, files);
    if (!values.dry) {
        fs.mkdirSync(folder, { recursive: true });
        savePbo(target, written);
    }

    // The revision is read from the file that was written, not from the sources,
    // so a writer that dropped the revision is caught.
    let installed;
    if (values.dry) {
        const carried = written.find(entry => entry.name.toLowerCase() === RUN_FILE.toLowerCase());
        installed = carried === undefined ? '' : revisionOf(unpack(carried).toString('utf8'));
    } else {
        const reopened = openPbo(target);
        const carried = reopened.find(entry => entry.name.toLowerCase() === RUN_FILE.toLowerCase());
        installed = carried === undefined ? '' : revisionOf(unpack(carried).toString('utf8'));
    }
    if (installed === '') throw new Problem('the installed mission carries no ' + RUN_FILE, 3);
    if (installed !== checkout.revision) {
        throw new Problem('the installed revision ' + installed + ' differs from the checkout revision ' + checkout.revision, 4);
    }

    const folders = profileMissionFolders(values.prefix);
    const removed = removeStale(folders, name, values.dry);

    return {
        input,
        target,
        members: entries.length,
        refreshed,
        added,
        installed,
        checkout: checkout.revision,
        folders: folders.length,
        removed,
        digest: values.dry ? '' : digestOf(target),
        dry: values.dry
    };
}

function report(result) {
    const out = [];
    out.push((result.dry ? 'install-preview (dry run): ' : 'install-preview: ') + result.input);
    out.push('  target     ' + result.target);
    out.push('  members    ' + result.members + ' (refreshed ' + result.refreshed + ', added ' + result.added + ')');
    out.push('  installed  revision ' + result.installed);
    out.push('  checkout   revision ' + result.checkout);
    out.push('  profiles   ' + result.folders + ' mission folder(s) checked, ' + result.removed.length + ' stale copy(ies) ' + (result.dry ? 'would be removed' : 'removed'));
    for (const file of result.removed) out.push('    ' + file);
    if (result.digest !== '') out.push('  sha256     ' + result.digest);
    return out.join('\n');
}

function main(argv) {
    try {
        const result = install(parseArguments(argv));
        console.log(report(result));
        return 0;
    } catch (error) {
        if (!(error instanceof Problem)) throw error;
        process.stderr.write('install-preview: ' + error.message + '\n');
        return error.code;
    }
}

if (require.main === module) {
    process.exitCode = main(process.argv);
}

module.exports = { parseArguments, missionNameOf, revisionOf, overlay, profileMissionFolders, install, Problem };
