#!/usr/bin/env node
/**
 * Version-comment, branch, PR-title, and release-tag checks for Termux DPC.
 *
 * Versioning scheme (see GITHUB.md) — Option A, continuous commit counter:
 *   Comment format: v<line>.<pr>.<commit>   e.g. v01.001.0045, v02.003.1234
 *   - line   : 2 digits. 00 = initial workspace phase (before the first
 *              release branch exists); 01 = release line v1, 02 = v2, ...
 *   - pr     : 3 digits. the release batch number. 000 = pre-first-batch on
 *              a brand-new line. Workspace commits carry the *upcoming*
 *              batch's number so a comment never changes after it is written.
 *   - commit : 4 digits. a global, continuous counter for the release line.
 *              Starts at 0001 and never resets.
 *
 *   Relabel rule: only the initial v00 -> v<N> transition changes a comment
 *   (line 00 -> 0N, pr 000 -> 001, commit kept). After that, pushing to a
 *   release line does not touch the numbers.
 *
 *   Branches: main (tested trunk), v1/v2/v3 (release lines), arena/<session>
 *   (workspace branches), <type>/v<line>.<pr>.xxx-<slug> (typed work branches).
 *
 *   package.json holds the single authoritative version as SemVer mapped from
 *   the latest release comment: v01.001.0045 -> 1.1.45.
 *
 * Uses only Node's built-in modules.
 */
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

export const WORK_TYPES = ['feat', 'fix', 'perf', 'refactor', 'docs', 'test', 'build', 'chore', 'exp', 'release'];
export const PR_TYPES = [...WORK_TYPES];
export const TRUNK_BRANCHES = new Set(['main', 'master']);

const SEMVER_RE = /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/;
export const COMMENT_RE = /^v(\d{2})\.(\d{3})\.(\d{4})$/;
export const RELEASE_LINE_RE = /^v(\d{1,2})$/;
const WORK_BRANCH_RE = new RegExp(
  `^(${WORK_TYPES.join('|')})\\/v(\\d{2})\\.(\\d{3})\\.(xxxx|\\d{4})-([a-z0-9]+(?:-[a-z0-9]+)*)$`
);
const ARENA_BRANCH_RE = /^arena\/[a-z0-9][a-z0-9._-]*$/i;
const PR_TITLE_RE = new RegExp(
  `^\\[v(\\d{2})\\.(\\d{3})\\.(\\d{4})\\]\\s+(${PR_TYPES.join('|')}):\\s+(\\S.*)$`
);
const TAG_RE = /^v(\d{2})\.(\d{3})\.(\d{4})$/;

const MAX_LINE = 99;
const MAX_PR = 999;
const MAX_COMMIT = 9999;

function assertCommentParts(line, pr, commit) {
  for (const [name, value, max] of Object.entries({ line, pr, commit }).map(([k, v]) => [k, v, k === 'line' ? MAX_LINE : k === 'pr' ? MAX_PR : MAX_COMMIT])) {
    if (!Number.isSafeInteger(Number(value)) || Number(value) < 0 || Number(value) > max) {
      throw new RangeError(`${name} must be an integer from 00 to ${String(max).padStart(name === 'line' ? 2 : name === 'pr' ? 3 : 4, '0')}`);
    }
  }
}

export function formatComment(line, pr, commit) {
  assertCommentParts(line, pr, commit);
  return `v${String(Number(line)).padStart(2, '0')}.${String(Number(pr)).padStart(3, '0')}.${String(Number(commit)).padStart(4, '0')}`;
}

export function parseComment(input) {
  const raw = String(input ?? '').trim();
  const match = raw.match(COMMENT_RE);
  if (!match) return null;
  const line = Number(match[1]);
  const pr = Number(match[2]);
  const commit = Number(match[3]);
  // The commit counter starts at 0001; 0000 is never a valid commit number.
  if (commit < 1) return null;
  return {
    line,
    pr,
    commit,
    comment: formatComment(line, pr, commit),
    semver: `${line}.${pr}.${commit}`
  };
}

export function parseSemver(input) {
  const raw = String(input ?? '').trim();
  const match = raw.match(SEMVER_RE);
  if (!match) return null;
  const line = Number(match[1]);
  const pr = Number(match[2]);
  const commit = Number(match[3]);
  return {
    line,
    pr,
    commit,
    comment: formatComment(line, pr, commit),
    semver: `${line}.${pr}.${commit}`
  };
}

export function parseAnyVersion(input) {
  return parseComment(input) ?? parseSemver(input);
}

export function validateComment(comment) {
  const parsed = parseComment(comment);
  if (!parsed) {
    return {
      valid: false,
      reason: `Comment "${comment}" must be v<line>.<pr>.<commit> with 2/3/4 digits, for example v01.001.0045 or v02.003.1234.`
    };
  }
  return { valid: true, ...parsed };
}

export function nextComment(comment) {
  const parsed = typeof comment === 'string' ? parseComment(comment) : comment;
  if (!parsed) throw new Error('Current comment must be v<line>.<pr>.<commit>.');
  if (parsed.commit < MAX_COMMIT) return formatComment(parsed.line, parsed.pr, parsed.commit + 1);
  // After commit .9999, advance the batch number and continue the counter.
  return formatComment(parsed.line, parsed.pr + 1, 1);
}

export function readRepoVersionInfo(rootDir = ROOT) {
  const packagePath = path.join(rootDir, 'package.json');
  if (!fs.existsSync(packagePath)) return { rawVersion: '', parsed: null };
  const pkg = JSON.parse(fs.readFileSync(packagePath, 'utf8'));
  const rawVersion = String(pkg.version ?? '').trim();
  return { rawVersion, parsed: parseSemver(rawVersion) };
}

export function validateVersionSync(errors, rootDir = ROOT) {
  const packagePath = path.join(rootDir, 'package.json');
  if (!fs.existsSync(packagePath)) {
    errors.push('package.json is missing. Add a SemVer version (mapped from the latest release comment, for example 1.1.45 = v01.001.0045).');
    return null;
  }

  let pkg;
  try {
    pkg = JSON.parse(fs.readFileSync(packagePath, 'utf8'));
  } catch (error) {
    errors.push(`package.json is not valid JSON: ${error.message}`);
    return null;
  }
  const rawVersion = String(pkg.version ?? '').trim();
  const parsed = parseSemver(rawVersion);
  if (!parsed) {
    errors.push(
      `package.json version "${rawVersion}" must be SemVer mapped from a release comment, for example "1.1.45" = v01.001.0045.`
    );
    return null;
  }

  const lockPath = path.join(rootDir, 'package-lock.json');
  if (fs.existsSync(lockPath)) {
    let lock;
    try {
      lock = JSON.parse(fs.readFileSync(lockPath, 'utf8'));
    } catch (error) {
      errors.push(`package-lock.json is not valid JSON: ${error.message}`);
      return null;
    }
    if (lock.version !== parsed.semver || lock.packages?.['']?.version !== parsed.semver) {
      errors.push(
        `package-lock.json must match package.json version ${parsed.semver}; run \`npm run version:set -- v${parsed.comment}\`.`
      );
    }
  }

  // Keep the latest release tag in sync with the authoritative package version.
  const latestTag = getLatestTag(rootDir);
  if (latestTag) {
    const tag = parseComment(latestTag);
    if (!tag) {
      errors.push(`Latest tag "${latestTag}" must use v<line>.<pr>.<commit>, for example v01.001.0045.`);
    } else if (tag.semver !== parsed.semver) {
      errors.push(
        `Latest tag v${tag.comment} does not match package.json version ${parsed.semver}; run \`npm run version:set -- v${tag.comment}\`.`
      );
    }
  }

  return parsed;
}

function getLatestTag(rootDir) {
  try {
    return execFileSync('git', ['describe', '--tags', '--abbrev=0'], {
      cwd: rootDir,
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore']
    }).trim();
  } catch {
    return null;
  }
}

export function classifyBranch(branchName) {
  const branch = String(branchName ?? '').trim();
  if (!branch) return { valid: false, kind: 'empty', reason: 'Branch name is empty.' };
  if (branch === 'HEAD') return { valid: true, kind: 'detached', branch };
  if (TRUNK_BRANCHES.has(branch)) return { valid: true, kind: 'trunk', branch };

  let match = branch.match(RELEASE_LINE_RE);
  if (match) {
    const line = `v${String(Number(match[1])).padStart(2, '0')}`;
    if (branch === `v${Number(match[1])}`) return { valid: true, kind: 'release-line', branch, line };
  }

  match = branch.match(WORK_BRANCH_RE);
  if (match) {
    const [, type, lineText, prText, slot, slug] = match;
    const line = Number(lineText);
    const pr = Number(prText);
    if (lineText === String(line).padStart(2, '0') && prText === String(pr).padStart(3, '0')) {
      return { valid: true, kind: 'work', branch, type, line, pr, slot, slug };
    }
  }

  if (ARENA_BRANCH_RE.test(branch)) return { valid: true, kind: 'arena-session', branch };

  return {
    valid: false,
    kind: 'invalid',
    branch,
    reason: [
      `Branch "${branch}" does not match the branch scheme.`,
      'Use main, a release line (v1, v2, v3), an Arena workspace branch (arena/<session-slug>), or a typed work branch:',
      `  <type>/v<line>.<pr>.xxx-<short-name>   (types: ${WORK_TYPES.join(', ')})`
    ].join('\n')
  };
}

export function validatePrTitle(title, branchInfo = null, repoVersion = null) {
  const trimmed = String(title ?? '').trim();
  const match = trimmed.match(PR_TITLE_RE);
  if (!match) {
    const example = repoVersion?.comment ?? 'v01.001.0001';
    return {
      valid: false,
      reason: [
        `PR title "${trimmed}" must follow the versioned title scheme.`,
        `Use: [${example}] <type>: <short summary>`,
        `Allowed types: ${PR_TYPES.join(', ')}`
      ].join('\n')
    };
  }

  const [, lineText, prText, commitText, type, summary] = match;
  const line = Number(lineText);
  const pr = Number(prText);
  const commit = Number(commitText);
  if (lineText !== String(line).padStart(2, '0') || prText !== String(pr).padStart(3, '0') || commitText !== String(commit).padStart(4, '0')) {
    return { valid: false, reason: 'The PR title must use the canonical, zero-padded comment format.' };
  }
  if (!summary.trim()) {
    return { valid: false, reason: 'The PR summary must not be empty.' };
  }

  const comment = formatComment(line, pr, commit);
  if (repoVersion && comment === repoVersion.comment) {
    return { valid: true, major: line, minor: pr, patch: commit, type, summary, comment, semver: repoVersion.semver };
  }
  // Workspace PRs legitimately carry a comment that precedes the next release;
  // the title is checked for format, not forced to equal package.json.
  return { valid: true, major: line, minor: pr, patch: commit, type, summary, comment };
}

export function validatePrBase(baseBranch, { allowMain = false } = {}) {
  const base = classifyBranch(baseBranch);
  if (allowMain && base.kind === 'trunk' && base.branch === 'main') {
    return { valid: true, bootstrap: true };
  }
  if (!base.valid || base.kind !== 'release-line') {
    return { valid: false, reason: `PR base "${baseBranch}" must be a release-line branch such as v1.` };
  }
  return { valid: true, line: base.line, bootstrap: false };
}

export function validateTag(tagName, repoVersion = null) {
  const match = String(tagName ?? '').trim().match(TAG_RE);
  if (!match) {
    return { valid: false, reason: `Tag "${tagName}" must use v<line>.<pr>.<commit>, for example v01.001.0045.` };
  }
  const line = Number(match[1]);
  const pr = Number(match[2]);
  const commit = Number(match[3]);
  if (match[1] !== String(line).padStart(2, '0') || match[2] !== String(pr).padStart(3, '0') || match[3] !== String(commit).padStart(4, '0')) {
    return { valid: false, reason: 'Tag must use the canonical, zero-padded comment format.' };
  }
  const comment = formatComment(line, pr, commit);
  const semver = `${line}.${pr}.${commit}`;
  if (repoVersion && semver !== repoVersion.semver) {
    return { valid: false, reason: `Tag v${comment} does not match package.json version ${repoVersion.semver}.` };
  }
  return { valid: true, comment, semver };
}

export function validateCommitMessages(messages) {
  const errors = [];
  const invalid = [];
  for (const subject of messages) {
    const subjectText = String(subject ?? '').trim();
    if (!subjectText || COMMENT_RE.test(subjectText)) continue;
    invalid.push(subjectText);
  }
  if (invalid.length) {
    errors.push(
      [
        'Commit comments must be v<line>.<pr>.<commit> with 2/3/4 digits (for example v01.001.0045).',
        'Offending commit subjects:',
        `  - ${invalid.join('\n  - ')}`
      ].join('\n')
    );
  }
  return errors;
}

export function writeRepoVersion(targetVersion, rootDir = ROOT) {
  const parsed = parseAnyVersion(targetVersion);
  if (!parsed) throw new Error(`Invalid version "${targetVersion}". Use v<line>.<pr>.<commit> or matching SemVer (for example v01.002.0001 or 1.2.1).`);
  const packagePath = path.join(rootDir, 'package.json');
  if (!fs.existsSync(packagePath)) throw new Error('package.json is missing.');
  const pkg = JSON.parse(fs.readFileSync(packagePath, 'utf8'));
  pkg.version = parsed.semver;
  fs.writeFileSync(packagePath, `${JSON.stringify(pkg, null, 2)}\n`);

  const lockPath = path.join(rootDir, 'package-lock.json');
  if (fs.existsSync(lockPath)) {
    const lock = JSON.parse(fs.readFileSync(lockPath, 'utf8'));
    lock.version = parsed.semver;
    if (lock.packages?.['']) lock.packages[''].version = parsed.semver;
    fs.writeFileSync(lockPath, `${JSON.stringify(lock, null, 2)}\n`);
  }
  return parsed;
}

function detectCurrentBranch() {
  try {
    return execFileSync('git', ['rev-parse', '--abbrev-ref', 'HEAD'], {
      cwd: ROOT,
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore']
    }).trim();
  } catch {
    return '';
  }
}

/**
 * Commit subjects unique to the current branch (trunk..HEAD). Falls back to
 * the head commit only when no trunk ref is available (shallow CI checkouts).
 */
export function getBranchCommitMessages(rootDir = ROOT) {
  for (const from of ['main', 'origin/main', 'master']) {
    try {
      const out = execFileSync('git', ['log', '--no-merges', '--format=%s', `${from}..HEAD`], {
        cwd: rootDir,
        encoding: 'utf8',
        stdio: ['ignore', 'pipe', 'ignore']
      });
      return out.split('\n').map((s) => s.trim()).filter(Boolean);
    } catch {
      // Try the next trunk ref.
    }
  }
  try {
    const head = execFileSync('git', ['log', '-1', '--format=%s'], {
      cwd: rootDir,
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore']
    }).trim();
    return head ? [head] : [];
  } catch {
    return [];
  }
}

function slugify(text) {
  return text.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').replace(/-{2,}/g, '-');
}

function runSuggest(args) {
  const { parsed: current } = readRepoVersionInfo();
  const base = current ?? { line: 0, pr: 0, comment: 'v00.000.0001' };
  const words = [];
  for (let i = 0; i < args.length; i += 1) {
    if (args[i] === '--version' && args[i + 1]) {
      const target = parseAnyVersion(args[i + 1]);
      if (!target) throw new Error('Invalid --version; use v<line>.<pr>.<commit> or SemVer.');
      Object.assign(base, target);
      i += 1;
    } else {
      words.push(args[i]);
    }
  }
  const [type, ...descriptionWords] = words;
  const description = descriptionWords.join(' ').trim();
  if (!PR_TYPES.includes(type) || !description) {
    throw new Error(`Usage: npm run branch:suggest -- <type> <short description> [--version v01.002.0001]\nTypes: ${PR_TYPES.join(', ')}`);
  }
  const slug = slugify(description);
  if (!slug) throw new Error('The description must contain at least one letter or number.');
  const title = `[${base.comment}] ${type}: ${description.replace(/\s+/g, ' ')}`;
  const slot = `v${String(base.line).padStart(2, '0')}.${String(base.pr).padStart(3, '0')}.xxxx`;
  console.log(`Suggested comment: ${base.comment}`);
  console.log(`PR title        : ${title}`);
  console.log(`Optional branch: ${type}/${slot}-${slug}`);
  console.log('Arena note     : keep working commits on the assigned workspace branch; do not rename it.');
}

function parseArgs(argv) {
  const options = { suggest: false, suggestArgs: [], setVersion: null, nextVersion: false, branch: null, prTitle: null, base: null, tag: null, allowMainBase: false };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === '--suggest') {
      options.suggest = true;
      options.suggestArgs = argv.slice(i + 1);
      break;
    }
    if (arg === '--set-version' && argv[i + 1] !== undefined) options.setVersion = argv[++i];
    else if (arg === '--next-version') options.nextVersion = true;
    else if (arg === '--branch' && argv[i + 1] !== undefined) options.branch = argv[++i];
    else if (arg === '--pr-title' && argv[i + 1] !== undefined) options.prTitle = argv[++i];
    else if (arg === '--base' && argv[i + 1] !== undefined) options.base = argv[++i];
    else if (arg === '--tag' && argv[i + 1] !== undefined) options.tag = argv[++i];
    else if (arg === '--allow-main-base') options.allowMainBase = true;
  }
  return options;
}

function loadGitHubContext(options) {
  const eventName = process.env.GITHUB_EVENT_NAME;
  const eventPath = process.env.GITHUB_EVENT_PATH;
  if ((eventName === 'pull_request' || eventName === 'pull_request_target') && eventPath && fs.existsSync(eventPath)) {
    const payload = JSON.parse(fs.readFileSync(eventPath, 'utf8'));
    options.branch ??= payload.pull_request?.head?.ref ?? null;
    options.base ??= payload.pull_request?.base?.ref ?? null;
    options.prTitle ??= payload.pull_request?.title ?? null;
  } else if (process.env.GITHUB_REF_TYPE === 'tag' && process.env.GITHUB_REF_NAME) {
    options.tag ??= process.env.GITHUB_REF_NAME;
  } else if (process.env.GITHUB_REF_TYPE === 'branch' && process.env.GITHUB_REF_NAME) {
    options.branch ??= process.env.GITHUB_REF_NAME;
  }
}

function main() {
  const options = parseArgs(process.argv.slice(2));
  if (options.suggest) {
    runSuggest(options.suggestArgs);
    return;
  }

  if (options.setVersion !== null || options.nextVersion) {
    const { parsed: current } = readRepoVersionInfo();
    if (!current) throw new Error('Could not read a valid version from package.json.');
    const target = options.nextVersion ? nextComment(current.comment) : options.setVersion;
    const updated = writeRepoVersion(target);
    console.log(`Updated version to v${updated.comment} (SemVer ${updated.semver}).`);
    return;
  }

  loadGitHubContext(options);
  const errors = [];
  const notes = [];
  const repoVersion = validateVersionSync(errors);
  if (repoVersion && errors.length === 0) {
    notes.push(`Version sync OK: ${repoVersion.comment} (SemVer ${repoVersion.semver}).`);
  }

  let branchInfo = null;
  if (!options.tag) {
    const branchName = options.branch ?? detectCurrentBranch();
    if (branchName) {
      branchInfo = classifyBranch(branchName);
      if (!branchInfo.valid) errors.push(branchInfo.reason);
      else notes.push(`Branch OK: ${branchInfo.branch} (${branchInfo.kind}).`);

      // Validate commit comments unique to this branch (skipped on trunk).
      if (branchInfo.kind !== 'trunk') {
        const messages = getBranchCommitMessages();
        if (messages.length) {
          const commitErrors = validateCommitMessages(messages);
          errors.push(...commitErrors);
          if (!commitErrors.length) notes.push(`Commit comments OK: ${messages.length} commit(s) validated.`);
        } else {
          notes.push('No unique commits on this branch to validate.');
        }
      }
    }
  }

  let prInfo = null;
  if (options.prTitle !== null) {
    prInfo = validatePrTitle(options.prTitle, branchInfo, repoVersion);
    if (!prInfo.valid) errors.push(prInfo.reason);
    else notes.push(`PR title OK: [${prInfo.comment}] ${prInfo.type}: ${prInfo.summary}`);
    if (options.base !== null && prInfo.valid) {
      const baseInfo = validatePrBase(options.base, { allowMain: options.allowMainBase });
      if (!baseInfo.valid) errors.push(baseInfo.reason);
      else notes.push(baseInfo.bootstrap ? 'PR base OK: main (explicit repository override).' : `PR base OK: ${baseInfo.line}.`);
    }
  }

  if (options.tag !== null) {
    const tagInfo = validateTag(options.tag, repoVersion);
    if (!tagInfo.valid) errors.push(tagInfo.reason);
    else notes.push(`Tag OK: v${tagInfo.comment} (SemVer ${tagInfo.semver}).`);
  }

  for (const note of notes) console.log(`✓ ${note}`);
  if (errors.length) {
    console.error('\n✗ Version / naming check failed:\n');
    for (const error of errors) console.error(`${error}\n`);
    process.exitCode = 1;
  }
}

const invokedDirectly = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (invokedDirectly) {
  try {
    main();
  } catch (error) {
    console.error(`Version / naming check failed: ${error.message}`);
    process.exitCode = 1;
  }
}
