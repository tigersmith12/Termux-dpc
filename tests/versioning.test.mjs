import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import {
  classifyBranch,
  formatComment,
  nextComment,
  parseAnyVersion,
  parseComment,
  parseSemver,
  validateComment,
  validateCommitMessages,
  validatePrBase,
  validatePrTitle,
  validateTag,
  validateVersionSync,
  writeRepoVersion
} from '../scripts/check-naming.mjs';

function makeTempRepo(files) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'dpc-version-'));
  for (const [name, content] of Object.entries(files)) {
    fs.writeFileSync(path.join(dir, name), content);
  }
  return dir;
}

test('comment format maps to line, pr, and commit with 2/3/4 digits', () => {
  assert.equal(formatComment(0, 0, 1), 'v00.000.0001');
  assert.equal(formatComment(1, 1, 45), 'v01.001.0045');
  assert.equal(formatComment(2, 3, 1234), 'v02.003.1234');
  assert.deepEqual(parseComment('v01.001.0045'), {
    line: 1,
    pr: 1,
    commit: 45,
    comment: 'v01.001.0045',
    semver: '1.1.45'
  });
});

test('invalid comments are rejected', () => {
  for (const bad of ['Initial commit', 'v1.01.45', 'v01.001.45', 'v01.1.0045', 'v1.01.0045', 'v01.001.99999', '', 'v01.001.0000']) {
    assert.equal(validateComment(bad).valid, false, `should reject: ${bad}`);
  }
});

test('SemVer maps to the release comment', () => {
  assert.deepEqual(parseSemver('1.1.45'), {
    line: 1,
    pr: 1,
    commit: 45,
    comment: 'v01.001.0045',
    semver: '1.1.45'
  });
  assert.equal(parseAnyVersion('v01.001.0045').comment, 'v01.001.0045');
  assert.equal(parseAnyVersion('1.1.45').comment, 'v01.001.0045');
});

test('nextComment bumps the commit, then the batch', () => {
  assert.equal(nextComment('v01.001.0045'), 'v01.001.0046');
  assert.equal(nextComment('v01.001.9999'), 'v01.002.0001');
  assert.equal(nextComment(parseComment('v02.003.1234')), 'v02.003.1235');
});

test('branches classify as trunk, release line, arena, or typed work', () => {
  assert.equal(classifyBranch('main').kind, 'trunk');
  assert.equal(classifyBranch('v1').kind, 'release-line');
  assert.equal(classifyBranch('v1').line, 'v01');
  assert.equal(classifyBranch('v2').kind, 'release-line');
  assert.equal(classifyBranch('arena/36c49436-termux-dpc').kind, 'arena-session');
  assert.equal(classifyBranch('feat/v01.001.xxxx-add-receiver').kind, 'work');
  assert.equal(classifyBranch('dev').valid, false);
});

test('PR titles follow the versioned scheme', () => {
  const ok = validatePrTitle('[v01.001.0045] feat: add device-admin receiver');
  assert.equal(ok.valid, true);
  assert.equal(ok.type, 'feat');
  assert.equal(validatePrTitle('feat: add receiver').valid, false);
  assert.equal(validatePrTitle('[v01.001.0045] bad: x').valid, false);
  assert.equal(validatePrTitle('[v01.001.45] feat: x').valid, false);
  assert.equal(validatePrTitle('[v1.01.0045] feat: x').valid, false);
  assert.equal(validatePrTitle('[v01.001.0045] feat:').valid, false);
});

test('PR base must be a release line (or main with an explicit override)', () => {
  assert.equal(validatePrBase('v1').valid, true);
  assert.equal(validatePrBase('v1').line, 'v01');
  assert.equal(validatePrBase('main').valid, false);
  assert.equal(validatePrBase('main', { allowMain: true }).valid, true);
  assert.equal(validatePrBase('dev').valid, false);
});

test('tags use the comment format and match the package version', () => {
  assert.equal(validateTag('v01.001.0045').valid, true);
  assert.equal(validateTag('v1.01.045').valid, false);
  const repoVersion = parseSemver('1.1.45');
  assert.equal(validateTag('v01.001.0046', repoVersion).valid, false);
  assert.equal(validateTag('v01.001.0045', repoVersion).valid, true);
});

test('commit messages must carry a version comment', () => {
  assert.deepEqual(validateCommitMessages(['v00.000.0001', 'v01.001.0045']), []);
  const errors = validateCommitMessages(['v01.001.0045', 'Initial commit']);
  assert.equal(errors.length, 1);
  assert.match(errors[0], /Initial commit/);
});

test('version sync validates package.json and the lock file', () => {
  const okDir = makeTempRepo({
    'package.json': JSON.stringify({ name: 'termux-dpc', version: '1.1.45' }),
    'package-lock.json': JSON.stringify({ name: 'termux-dpc', version: '1.1.45', packages: { '': { version: '1.1.45' } } })
  });
  const errors = [];
  const parsed = validateVersionSync(errors, okDir);
  assert.equal(errors.length, 0, errors.join('\n'));
  assert.equal(parsed.comment, 'v01.001.0045');

  const badDir = makeTempRepo({
    'package.json': JSON.stringify({ name: 'termux-dpc', version: '1.1.45' }),
    'package-lock.json': JSON.stringify({ name: 'termux-dpc', version: '1.1.44', packages: { '': { version: '1.1.44' } } })
  });
  const badErrors = [];
  validateVersionSync(badErrors, badDir);
  assert.equal(badErrors.length, 1);
  assert.match(badErrors[0], /package-lock.json must match/);
});

test('version setter writes package and lock files together', () => {
  const dir = makeTempRepo({
    'package.json': JSON.stringify({ name: 'termux-dpc', version: '0.1.1' }),
    'package-lock.json': JSON.stringify({ name: 'termux-dpc', version: '0.1.1', packages: { '': { version: '0.1.1' } } })
  });
  const updated = writeRepoVersion('v01.002.0001', dir);
  assert.equal(updated.comment, 'v01.002.0001');
  const pkg = JSON.parse(fs.readFileSync(path.join(dir, 'package.json'), 'utf8'));
  assert.equal(pkg.version, '1.2.1');
  const lock = JSON.parse(fs.readFileSync(path.join(dir, 'package-lock.json'), 'utf8'));
  assert.equal(lock.version, '1.2.1');
  assert.equal(lock.packages[''].version, '1.2.1');
});
