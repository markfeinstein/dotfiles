const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
// The Nix check passes the store copy; a local run uses the checkout's.
const helper = process.env.CODE_REVIEW_HELPER
  ?? path.resolve(__dirname, '../../agents/skills/code-review/scripts/review.mjs');
function fixture(t) {
  const cwd = fs.mkdtempSync(path.join(os.tmpdir(), 'review-fixture-'));
  t.after(() => fs.rmSync(cwd, { recursive: true }));
  const run = (bin, ...args) => execFileSync(bin, args, { cwd, encoding: 'utf8' }).trimEnd();
  const git = (...args) => run('git', ...args);
  const write = (file, value) => fs.writeFileSync(path.join(cwd, file), value);
  git('init', '-q', '-b', 'main'); git('config','user.name','Review Fixture'); git('config','user.email','fixture@example.com');
  const commit = msg => git('-c','commit.gpgsign=false','-c','core.hooksPath=/dev/null','commit','-qm',msg);
  write('retry.py','return_old = True\n'); git('add','retry.py'); commit('initial');
  const plan = (...args) => JSON.parse(run(process.execPath,helper,'plan',...args));
  return { cwd, git, write, commit, plan, details: (...args) => plan('--page','1',...args) };
}
test('staged review reads staged bug; current-file review sees unstaged fix', t => {
  const { cwd, git, write, details } = fixture(t);
  write('retry.py','attempts = 0  \n'); git('add','retry.py'); write('retry.py','attempts = 3\n');
  write('new.txt','new'); write('.gitignore','ignored\n'); write('ignored','skip');
  const staged = details('staged'), current = details('files','--','retry.py');
  assert.deepEqual(staged.files.map(f => f.path), ['retry.py']);
  assert.match(git('cat-file','-p',staged.files[0].after.object), /attempts = 0/);
  assert.equal(staged.whitespace.status, 'findings');
  assert.equal(fs.readFileSync(path.join(cwd,current.files[0].after.workingFile),'utf8'), 'attempts = 3\n');
  const local = details('local');
  assert.deepEqual(local.files.map(f => f.path).sort(), ['.gitignore','new.txt','retry.py']);
  assert.equal(local.whitespace.status,'passed');
  assert.deepEqual(details('local','--','new.txt').packs,['rules/common.md']);
  assert.deepEqual(staged.packs,['rules/common.md','rules/languages/python.md']);
  assert.equal(details('unstaged').files[0].before.object,staged.files[0].after.object);
});
test('local review rejects an unmerged index even if working content matches HEAD', t => {
  const { git, write, commit, details } = fixture(t);
  git('switch','-qc','topic'); write('retry.py','topic\n'); git('add','retry.py'); commit('topic');
  git('switch','-q','main'); write('retry.py','main\n'); git('add','retry.py'); commit('main');
  assert.throws(() => git('merge','topic'));
  write('retry.py','main\n');       // no conflict markers, but not resolved in the index
  assert.match(git('status','--short'), /UU retry\.py/);
  assert.throws(() => details('local'), /Unmerged index: retry\.py/);
  write('other.txt','ok\n');
  assert.deepEqual(details('local','--','other.txt').files.map(f => f.path), ['other.txt']);
});

test('skips untracked nested checkout and still plans neighboring files', t => {
  const { git, write, details } = fixture(t);
  git('init','-q','nested'); write('nested/private.py','outside scope'); write('other.txt','ok');
  for (const mode of ['local','unstaged']) {
    const result = details(mode);
    assert.deepEqual(result.skipped,{'untracked nested checkout':1});
    assert.deepEqual(result.files.map(f => f.path).sort(), ['nested','other.txt']);
    assert.equal(result.files.find(f => f.path === 'nested').after.skipped,'untracked nested checkout');
    assert.deepEqual(result.packs,['rules/common.md']);
  }
});

test('PR uses merge base; endpoint range includes base-only change; root and deletes retain blob evidence', t => {
  const { git, write, commit, details } = fixture(t);
  const root = git('rev-parse','HEAD'); git('switch','-qc','topic');
  git('rm','-q','retry.py'); write('new.py','x = 1\n'); git('add','new.py'); commit('replace');
  git('switch','-q','main'); write('base.txt','base\n'); git('add','base.txt'); commit('base advances');
  const pr = details('pr','main','topic');
  assert.equal(pr.comparison.base,root); assert.equal(pr.comparison.head,git('rev-parse','topic'));
  assert.deepEqual(pr.files.map(f => f.path),['new.py','retry.py']);
  assert.ok(details('range','main','topic').files.some(f => f.path === 'base.txt'));
  assert.deepEqual(details('commit',root).files.map(f => f.status), ['A']);
  const deleted = pr.files.find(f => f.path === 'retry.py');
  assert.equal(deleted.after,null); assert.match(git('cat-file','-p',deleted.before.object),/return_old/);
});
test('current-file review skips symlinks and rejects escaping paths', t => {
  const { cwd, details } = fixture(t); fs.symlinkSync('retry.py',path.join(cwd,'link.py'));
  assert.match(details('files','--','link.py').files[0].after.skipped,/not a regular file/);
  assert.throws(() => details('files','--','../outside'));
});
test('large default plan is compact; pages and path filters retain blob details', t => {
  const { git, write, plan } = fixture(t);
  for (let i = 0; i < 300; ++i) write(`file-${i}.txt`,'fixture  \n');
  git('add','--all');
  const summary = plan('staged');
  assert.equal(summary.total,300); assert.equal(summary.files,undefined);
  assert.deepEqual(summary.skipped,{}); assert.equal(summary.whitespace.locationsTotal,300);
  const bytes = Buffer.byteLength(JSON.stringify(summary,null,2) + '\n');
  t.diagnostic(`300 paths: ${bytes} bytes, ${summary.pages} pages`);
  assert.ok(bytes < 2048);
  const first = plan('--page','1','staged'), last = plan('--page',String(summary.pages),'staged');
  assert.equal(first.scopeId,last.scopeId); assert.equal(summary.scopeId,first.scopeId);
  assert.equal(first.files.length,summary.pageSize); assert.equal(last.files.at(-1).path,'file-99.txt');
  assert.equal(plan('--page','1','staged','--','file-95.txt').files[0].after.mode,'100644');
  assert.throws(() => plan('--page',String(summary.pages + 1),'staged'), /Page outside scope/);
});

test('verify detects drift that leaves the plan unchanged; only selected working bytes matter', t => {
  const { cwd, write, plan } = fixture(t);
  write('retry.py','attempts = 9\n'); write('other.txt','scratch');
  const invoke = (args, input) => execFileSync(process.execPath, [helper, ...args], { cwd, input, encoding:'utf8' });
  const before = plan('local');
  const receipt = invoke(['fingerprint','--','retry.py']);
  assert.deepEqual(JSON.parse(receipt).map(r => r.path), ['retry.py']);
  write('other.txt','unrelated edit');
  assert.match(invoke(['verify'], receipt), /Verified reviewed content: 1 file/);
  write('retry.py','attempts = 0\n');
  assert.deepEqual(plan('local'), before);
  assert.throws(() => invoke(['verify'], receipt), /1 of 1 file\(s\); inspect again:\nretry\.py \(changed\)/);
  fs.unlinkSync(path.join(cwd,'retry.py'));
  assert.throws(() => invoke(['verify'], receipt), /retry\.py \(.*missing from working tree\)/);
  fs.symlinkSync('other.txt',path.join(cwd,'retry.py'));
  assert.throws(() => invoke(['verify'], receipt), /not a regular file/);
});
test('verify reports every drifted file and accepts appended receipts with the latest entry winning', t => {
  const { cwd, write } = fixture(t);
  write('a.txt','a'); write('b.txt','b'); write('c.txt','c');
  const invoke = (args, input) => execFileSync(process.execPath, [helper, ...args], { cwd, input, encoding:'utf8' });
  const receipt = invoke(['fingerprint','--','a.txt','b.txt']) + invoke(['fingerprint','--','c.txt']);
  assert.match(invoke(['verify'], receipt), /Verified reviewed content: 3 file/);
  write('a.txt','A'); fs.unlinkSync(path.join(cwd,'c.txt'));
  assert.throws(() => invoke(['verify'], receipt), /2 of 3 file\(s\)[^]*a\.txt \(changed\)[^]*c\.txt \(.*missing/);
  write('c.txt','c');
  const refreshed = receipt + invoke(['fingerprint','--','a.txt']);
  assert.match(invoke(['verify'], refreshed), /Verified reviewed content: 3 file/);
  assert.match(invoke(['verify'], JSON.stringify(JSON.parse(invoke(['fingerprint','--','a.txt'])), null, 2)), /1 file/);
});
test('current-file review expands directories into Git-listed files', t => {
  const { cwd, git, write, commit, details } = fixture(t);
  fs.mkdirSync(path.join(cwd,'src/pkg'),{recursive:true});
  write('src/a.py','x = 1\n'); write('src/pkg/b.txt','b'); git('add','src'); commit('src');
  write('src/new.py','y = 2\n'); write('src/skip.log','x'); write('.gitignore','*.log\n');
  git('init','-q','src/nested'); fs.symlinkSync('a.py',path.join(cwd,'src/link.py'));
  for (const dir of ['src','src/']) {
    const plan = details('files','--',dir,'src/a.py');
    assert.deepEqual(plan.files.map(f => f.path).sort(), ['src/a.py','src/link.py','src/nested','src/new.py','src/pkg/b.txt']);
    assert.deepEqual(plan.packs, ['rules/common.md','rules/languages/python.md']);
    assert.deepEqual(plan.skipped, {'untracked nested checkout':1,'not a regular file (do not dereference)':1});
  }
  fs.mkdirSync(path.join(cwd,'empty'));
  assert.deepEqual(details('files','--','empty').skipped, {'directory without listed files':1});
  assert.deepEqual(details('files','--','gone.py').skipped, {'missing from working tree':1});
});
test('commit plan lists parents so a merge can be identified', t => {
  const { git, write, commit, details } = fixture(t);
  const root = git('rev-parse','HEAD');
  assert.deepEqual(details('commit',root).comparison.parents, []);
  git('switch','-qc','topic'); write('topic.txt','t'); git('add','topic.txt'); commit('topic');
  git('switch','-q','main'); write('main.txt','m'); git('add','main.txt'); commit('main');
  const first = git('rev-parse','HEAD'), second = git('rev-parse','topic');
  git('-c','commit.gpgsign=false','-c','core.hooksPath=/dev/null','merge','-q','--no-edit','topic');
  const merge = details('commit','HEAD');
  assert.deepEqual(merge.comparison.parents, [first, second]);
  assert.equal(merge.comparison.base, first);
  assert.deepEqual(merge.files.map(f => f.path), ['topic.txt']);
});

test('format keeps blockers, caps mediums, suppresses nits, and does not inflate a clean review', () => {
  const findings = [];
  const add = (severity, n) => { for (let i = 0; i < n; i++) findings.push({ severity, where: `p:${i}`, claim: `${severity}-${i}`, evidence:'checked caller', blocker:false }); };
  add('critical',2); add('medium',5); add('nit',10);
  Object.assign(findings[6],{blocker:true,reason:'required behavior'});
  const fmt = (rows,...opts) => execFileSync(process.execPath,[helper,'format',...opts],{input:JSON.stringify(rows),encoding:'utf8'});
  const out = fmt(findings);
  assert.match(out,/critical-1/); assert.match(out,/medium-4.*required behavior/); assert.doesNotMatch(out,/nit-|medium-2/);
  assert.match(out,/critical-0 Evidence: checked caller/); assert.doesNotMatch(out,/\u2014/);
  assert.match(out,/2 additional medium/); assert.match(fmt(findings,'--nits'),/nit-9/);
  const all = fmt(findings,'--all');
  assert.match(all,/medium-2/); assert.match(all,/nit-9/); assert.doesNotMatch(all,/additional/);
  assert.throws(() => fmt(findings,'--nits','--all'), /format accepts --nits or --all/);
  assert.match(fmt([]),/No reportable findings/);
});
