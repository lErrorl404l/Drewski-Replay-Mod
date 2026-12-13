'use strict';
// The audit rows cite a merged commit as proof. A citation is only sound when
// the commit is on the integration branch and its diff touches the runtime
// file the row names, so a row cannot borrow a commit that never did the work.
// Rows whose site text names no runtime file are checked for ancestry only,
// and the count of those is printed rather than guessed around.
const fs = require('node:fs');
const path = require('node:path');
const {execFileSync} = require('node:child_process');

const ROOT = path.resolve(__dirname, '..', '..');
const DOC = path.join(ROOT, 'docs', 'engine-first-audit.md');
// Two shapes exist: "**Resolved in <sha>**" keeps the sha inside the bold, and
// "**Implemented** in <sha>" closes the bold first. Both are cited, and so is
// "**Removed** in <sha>", which proves a row that a change closed by deleting
// its subject. A row that mentions a verdict without a parseable sha fails
// rather than dropping out.
const CITATION = /\*\*(?:Resolved in|Implemented\*\* in|Removed\*\* in) ([0-9a-f]{7,40})/;
const CITATION_ATTEMPT = /(?:Resolved|Implemented|Removed).{0,8} in /;
const RUNTIME_FILE = /([A-Za-z0-9_.-]+\.sqf)/;

function git(args) {
    return execFileSync('git', args, {cwd: ROOT, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe']}).trim();
}

function integrationRef() {
    for (const ref of ['origin/integration', 'integration']) {
        try {
            git(['rev-parse', '--verify', ref + '^{commit}']);
            return ref;
        } catch {
            continue;
        }
    }
    throw new Error('no integration ref: fetch origin/integration or integration');
}

// Table cells split on unescaped pipes only, so a log line inside a cell survives.
function cells(line) {
    const out = [];
    let cell = '';
    for (let i = 0; i < line.length; i += 1) {
        if (line[i] === '\\' && line[i + 1] === '|') {
            cell += '\\|';
            i += 1;
            continue;
        }
        if (line[i] === '|') {
            out.push(cell);
            cell = '';
            continue;
        }
        cell += line[i];
    }
    out.push(cell);
    return out.map(part => part.trim());
}

function filesInCommit(sha) {
    // A merge commit lists no files on its own, so diff it against its first parent.
    const parents = git(['rev-list', '--parents', '-n', '1', sha]).split(/\s+/).slice(1);
    if (parents.length === 0) return [];
    return git(['diff', '--name-only', parents[0], sha]).split('\n').filter(Boolean);
}

function run() {
    const lines = fs.readFileSync(DOC, 'utf8').split('\n');
    const rows = [];
    let headingFiles = [];
    lines.forEach((line, index) => {
        if (line.startsWith('## ')) {
            headingFiles = [...new Set(line.match(/[A-Za-z0-9_.-]+\.sqf/g) || [])];
            return;
        }
        const match = line.match(CITATION);
        if (!match) {
            if (line.startsWith('|') && CITATION_ATTEMPT.test(line)) {
                throw new Error(`line ${index + 1} reads as a citation but names no sha`);
            }
            return;
        }
        const site = cells(line)[1] || '';
        const named = site.match(RUNTIME_FILE);
        let file = named ? named[1] : '';
        let source = 'its site cell';
        if (file === '' && headingFiles.length === 1) {
            file = headingFiles[0];
            source = 'its section heading';
        }
        rows.push({line: index + 1, sha: match[1], file, source});
    });

    if (rows.length === 0) throw new Error('no commit citation found in ' + path.relative(ROOT, DOC));

    const ref = integrationRef();
    const problems = [];
    let ancestryOnly = 0;
    let fileChecked = 0;

    rows.forEach(row => {
        let full;
        try {
            full = git(['rev-parse', '--verify', row.sha + '^{commit}']);
        } catch {
            problems.push(`line ${row.line}: ${row.sha} is not a commit`);
            return;
        }
        try {
            git(['merge-base', '--is-ancestor', full, ref]);
        } catch {
            problems.push(`line ${row.line}: ${row.sha} is not an ancestor of ${ref}`);
            return;
        }
        if (row.file === '') {
            ancestryOnly += 1;
            return;
        }
        const changed = filesInCommit(full);
        if (!changed.some(file => file.endsWith('/' + row.file))) {
            problems.push(`line ${row.line}: ${row.sha} does not touch ${row.file} (named by ${row.source})`);
            return;
        }
        fileChecked += 1;
    });

    if (problems.length > 0) {
        problems.forEach(problem => console.error('FAIL: ' + problem));
        return 1;
    }
    console.log(`PASS: ${rows.length} commit citations are on ${ref}, ` +
        `${fileChecked} name a runtime file the commit touches, ` +
        `${ancestryOnly} checked for ancestry only.`);
    return 0;
}

try {
    process.exitCode = run();
} catch (error) {
    console.error('FAIL: ' + error.message);
    process.exitCode = 1;
}
