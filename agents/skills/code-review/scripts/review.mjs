// Trusted local helper; no network, repository scripts, or dependency installation.
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { closeSync, constants, fstatSync, lstatSync, openSync, readFileSync, readSync, realpathSync } from 'node:fs';
import path from 'node:path';

const policy = JSON.parse(readFileSync(new URL('../policy.json', import.meta.url)));
const fail = message => { throw Error(message); };
const fields = s => s === '' ? [] : s.replace(/\0$/, '').split('\0');
function git(args, check = false) {
  const r = spawnSync('git-readonly', args, { encoding: 'utf8', timeout: 15000, maxBuffer: 4 * 1024 * 1024,
    env: { ...process.env, GIT_LITERAL_PATHSPECS: '1' } });
  if (r.error) throw r.error;
  if (check) return r;
  if (r.status !== 0) fail(r.stderr.trim() || `Git inspection failed: ${args[0]}`);
  return r.stdout;
}
const resolveCommit = ref => git(['rev-parse', '--verify', '--end-of-options', `${ref}^{commit}`]).trim();
const blob = (mode, id) => mode === '000000' ? null : { mode, object: id };
function validatePath(p) {
  if (!p || path.isAbsolute(p) || p.split('/').some(x => ['', '.', '..', '.git'].includes(x.toLowerCase()))) fail(`Expected a repository-relative literal path: ${p}`);
  return p;
}
const NOT_FILE = 'not a regular file (do not dereference)';
function onDisk(p) {
  validatePath(p);
  if (realpathSync(path.dirname(p)) !== path.resolve(path.dirname(p))) return { skipped: 'symlink ancestor' };
  const stat = lstatSync(p, { throwIfNoEntry: false });
  if (!stat) return { skipped: 'missing from working tree' };
  return stat.isFile() ? { workingFile: p } : { skipped: NOT_FILE };
}
const untracked = p => p.endsWith('/')
  // Git reports an embedded repository as a directory; do not descend.
  ? { path: validatePath(p.slice(0, -1)), after: { skipped: 'untracked nested checkout' } }
  : { path: p, after: onDisk(p) };
// A directory in a current-state review means its tracked and non-ignored untracked files.
function currentFiles(p) {
  const found = onDisk(p);
  if (found.skipped !== NOT_FILE || !lstatSync(p).isDirectory()) return [{ path: p, after: found }];
  const listed = fields(git(['ls-files', '--cached', '--others', '--exclude-standard', '-z', '--', p]));
  return listed.length ? listed.map(untracked) : [{ path: p, after: { skipped: 'directory without listed files' } }];
}
const enterRoot = () => process.chdir(git(['rev-parse', '--show-toplevel']).trimEnd());

function workingDigest(p) {
  const { skipped } = onDisk(p);
  if (skipped) fail(`Cannot fingerprint ${p}: ${skipped}`);
  const fd = openSync(p, constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
  try {
    const stat = fstatSync(fd, { bigint: true });
    if (!stat.isFile() || stat.size > 64n * 1024n * 1024n) fail(`Cannot fingerprint ${p}: expected regular file at most 64 MiB`);
    const hash = createHash('sha256'), buf = Buffer.allocUnsafe(64 * 1024);
    let remaining = Number(stat.size);
    while (remaining > 0) {
      const count = readSync(fd, buf, 0, Math.min(remaining, buf.length), null);
      if (!count) fail(`File changed while fingerprinting: ${p}`);
      hash.update(buf.subarray(0,count));
      remaining -= count;
    }
    // A rename/replacement or in-place write during the read invalidates the receipt.
    const now = lstatSync(p, { bigint: true });
    if (['dev','ino','ctimeNs','size'].some(k => now[k] !== stat[k])) fail(`File changed while fingerprinting: ${p}`);
    return hash.digest('hex');
  } finally { closeSync(fd); }
}

function fingerprint([sep, ...paths]) {
  if (sep !== '--' || !paths.length) fail('fingerprint needs -- PATH... for the files about to be inspected');
  enterRoot();
  return [...new Set(paths)].map(p => ({ path: p, sha256: workingDigest(p) }));
}
// Accepts one fingerprint array or appended fingerprint lines; the latest entry for a path wins.
function verify(args) {
  if (args.length) fail('verify reads a fingerprint receipt from stdin');
  const text = readFileSync(0, 'utf8');
  let batches;
  try { batches = [JSON.parse(text)]; } catch { batches = text.split('\n').filter(x => x.trim()).map(x => JSON.parse(x)); }
  const latest = new Map();
  for (const rows of batches) {
    if (!Array.isArray(rows)) fail('Invalid fingerprint receipt');
    for (const row of rows) {
      if (!row || typeof row.path !== 'string' || typeof row.sha256 !== 'string' || !/^[a-f0-9]{64}$/.test(row.sha256)) fail('Invalid fingerprint receipt');
      latest.delete(row.path); latest.set(row.path, row.sha256);
    }
  }
  if (!latest.size) fail('Expected a nonempty fingerprint receipt');
  enterRoot();
  const problems = [];
  for (const [p, sha256] of latest) {
    try { if (workingDigest(p) !== sha256) problems.push(`${p} (changed)`); }
    catch (e) { problems.push(`${p} (${e.message})`); }
  }
  if (problems.length) fail(`Reviewed content changed or unverifiable in ${problems.length} of ${latest.size} file(s); inspect again:\n${problems.join('\n')}`);
  return `Verified reviewed content: ${latest.size} file(s)`;
}

const PAGE_SIZE = 10;
function plan(argv) {
  let page;
  if (argv[0] === '--page') {
    const value = argv[1];
    if (!/^[1-9]\d*$/.test(value) || !Number.isSafeInteger(Number(value))) fail('Expected --page and a positive page number');
    page = Number(value);
    argv = argv.slice(2);
  }
  const [mode, ...args] = argv;
  const sep = args.indexOf('--');
  const paths = (sep < 0 ? [] : args.splice(sep).slice(1)).map(p => validatePath(p.replace(/(.)\/+$/, '$1')));
  enterRoot();
  const arity = { staged: 0, unstaged: 0, local: 0, files: 0, commit: 1, range: 2, pr: 2 };
  if (!Object.hasOwn(arity, mode) || args.length !== arity[mode]) fail('plan staged|unstaged|local|files, commit REV, range A B, or pr BASE HEAD; optional -- PATH...');
  let comparison, diffArgs, whitespace;
  const files = [];
  if (mode === 'files') {
    if (!paths.length) fail('files needs -- PATH... (functionality: start with its entry point)');
    comparison = 'current files';
    const seen = new Set();
    for (const f of paths.flatMap(currentFiles)) if (!seen.has(f.path)) { seen.add(f.path); files.push(f); }
  } else {
    if (mode === 'commit' || mode === 'range' || mode === 'pr') {
      const head = resolveCommit(args.at(-1));
      let base;
      if (mode === 'commit') {
        // Root commit compares to the empty tree; merges use first parent by default.
        const header = git(['cat-file', '-p', head]).split('\n\n', 1)[0];
        const parents = [...header.matchAll(/^parent ([0-9a-f]+)$/gm)].map(m => m[1]);
        base = parents[0] ?? createHash(head.length === 64 ? 'sha256' : 'sha1').update('tree 0\0').digest('hex');
        comparison = { base, head, parents };
      } else {
        base = resolveCommit(args[0]);
        if (mode === 'pr') base = git(['merge-base', base, head]).trim();
        comparison = { base, head };
      }
      diffArgs = [base, head];
    } else {
      // HEAD-to-worktree can be empty even though the index still has merge stages.
      const unmerged = fields(git(['ls-files','--unmerged','-z','--',...paths]));
      if (unmerged.length) fail(`Unmerged index: ${unmerged[0].split('\t').slice(1).join('\t')}; choose an unambiguous scope`);
      diffArgs = mode === 'staged' ? ['--cached'] : mode === 'local' ? ['HEAD'] : [];
      comparison = { staged: 'HEAD to index', unstaged: 'index to working tree', local: 'HEAD to working tree (net) plus non-ignored untracked files' }[mode];
    }
    const diff = (...opts) => ['diff', '--no-ext-diff', '--no-textconv', '--ignore-submodules=none', '--no-renames', ...opts, ...diffArgs, '--', ...paths];
    const raw = fields(git(diff('--raw', '-z', '--no-abbrev')));
    for (let i = 0; i < raw.length; i += 2) {
      const [a, b, oldId, newId, status] = raw[i].slice(1).split(' '), p = raw[i+1];
      if (status === 'U') fail(`Unmerged index: ${p}; choose an unambiguous scope`);
      const after = ['local','unstaged'].includes(mode) && b !== '000000' ? onDisk(p) : blob(b, newId);
      files.push({ path: p, status, before: blob(a, oldId), after });
    }
    if (['local','unstaged'].includes(mode)) {
      for (const p of fields(git(['ls-files','--others','--exclude-standard','-z','--',...paths]))) {
        const { path: q, after } = untracked(p);
        files.push({ path: q, status: '?', after });
      }
    }
    const r = git(diff('--check'), true);
    const locations = r.stdout.split('\n').filter(x => /:\d+: /.test(x) && !x.startsWith('+'));
    whitespace = { status: r.status === 0 ? 'passed' : r.status === 2 && !r.stderr ? 'findings' : 'error',
      scope: 'tracked diff only', ...(locations.length ? { locationsTotal: locations.length,
        sample: locations.slice(0, 3).map(x => x.slice(0, 200)) } : {}) };
  }
  const packs = ['rules/common.md', ...Object.entries(policy.languages).filter(([,exts]) => files.some(f => exts.some(ext => f.path.endsWith(ext)))).map(([pack]) => pack)];
  const skipped = {};
  for (const f of files) if (f.after?.skipped) skipped[f.after.skipped] = (skipped[f.after.skipped] ?? 0) + 1;
  const pages = Math.ceil(files.length / PAGE_SIZE);
  if (page && page > pages) fail(`Page outside scope: ${pages} page(s)`);
  // Detect inventory, order, or staged-blob changes across pages; not a working-content hash.
  const scopeId = createHash('sha256').update(JSON.stringify([mode,comparison,files])).digest('hex');
  return { mode, comparison, total: files.length, skipped, packs, scopeId, pageSize: PAGE_SIZE, pages,
    ...(page ? { page, files: files.slice((page - 1) * PAGE_SIZE, page * PAGE_SIZE) } : {}),
    whitespace: whitespace ?? { status: 'not run', scope: 'no diff' } };
}

// Input is already challenged and grouped by the reviewer, one row per root cause.
function format(args) {
  if (args.length > 1 || (args.length && !['--nits', '--all'].includes(args[0]))) fail('format accepts --nits or --all');
  const all = args[0] === '--all', nits = all || args[0] === '--nits';
  const findings = JSON.parse(readFileSync(0, 'utf8'));
  if (!Array.isArray(findings)) fail('Expected a JSON array');
  for (const f of findings) {
    if (!f || !Object.hasOwn(policy.severity, f.severity) || !['where','claim','evidence'].every(k => typeof f[k] === 'string' && f[k].trim()) || typeof f.blocker !== 'boolean' || (f.blocker && (f.severity === 'nit' || !f.reason?.trim()))) fail('Invalid finding: need severity, where, claim, evidence, blocker, and reason if blocking');
  }
  const lines = [];
  for (const [severity, { limit }] of Object.entries(policy.severity)) {
    const group = findings.filter(f => f.severity === severity), visible = group.filter(f => f.blocker);
    const others = group.filter(f => !f.blocker);
    visible.push(...others.slice(0, limit === null || all || (severity === 'nit' && nits) ? undefined : Math.max(0, limit - visible.length)));
    for (const f of visible) lines.push(`- ${severity}${f.blocker ? ' (blocking)' : ''} · ${f.where}: ${f.claim}${severity === 'low' && !f.blocker ? '' : ' Evidence: ' + f.evidence}${f.blocker ? ' Blocker: ' + f.reason : ''}${f.fix ? ' Fix: ' + f.fix : ''}`);
    if (group.length > visible.length && severity !== 'nit') lines.push(`- ${group.length - visible.length} additional ${severity} finding(s) not detailed.`);
  }
  return lines.join('\n') || 'No reportable findings within the reviewed scope.';
}
try {
  const [command,...args] = process.argv.slice(2);
  switch (command) {
    case 'plan': console.log(JSON.stringify(plan(args), null, 2)); break;
    case 'format': console.log(format(args)); break;
    case 'fingerprint': console.log(JSON.stringify(fingerprint(args))); break;
    case 'verify': console.log(verify(args)); break;
    default: fail('Expected plan, fingerprint, verify or format');
  }
} catch (e) { console.error(`code-review: ${e.message}`); process.exitCode = 1; }
