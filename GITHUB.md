# GitHub Branch, Version, and Approval Workflow

This repository works in **three modes** with one numbering scheme. Every commit carries a version comment so you can tell what happened from the number alone.

## The numbering scheme — Option A (continuous commit counter)

Every commit comment is **`v<line>.<pr>.<commit>`** with fixed widths:

| Part | Width | Meaning | Examples |
|---|---|---|---|
| `line` | 2 digits | `00` = initial workspace phase (before the first release branch exists); `01` = release line `v1`, `02` = `v2`, … | `00`, `01`, `02` |
| `pr` | 3 digits | the release batch number; `000` = pre-first-batch on a brand-new line. Workspace commits carry the *upcoming* batch's number. | `000`, `001`, `002` |
| `commit` | 4 digits | a **global, continuous counter** for the release line. Starts at `0001` and never resets. | `0001`, `0045`, `1234` |

Examples:

- `v00.000.0001` — first commit of the initial workspace phase (no release branch yet).
- `v01.001.0045` — the 45th commit on release line `v1`, from release batch `001`.
- `v02.003.1234` — the 1234th commit on release line `v2`, from release batch `003`.

### Why the commit counter never resets

The commit number is a **global sequence for the line**: unique, ordered, and never repeated. `v01.002.0046` unambiguously means "the 46th commit on v1, from batch 002." Because it never resets, you can tell exactly what happened from the number alone. The `pr` number groups commits by release batch; the `commit` number orders history.

`package.json` holds the **single authoritative version** as SemVer mapped from the latest release comment: `v01.001.0045` → `1.1.45`. Commit comments are the bookkeeping record; keep them in sync and run `npm run check:naming` before pushing.

## The three modes

### 1. Workspace mode — `arena/<session>-<slug>` (or typed `<type>/v<line>.<pr>.xxxx-<slug>`)

All unapproved work happens here. Commits carry the workspace comment:

- Initial workspace phase, before any `vN` branch exists: **`v00.000.<commit>`** (e.g. `v00.000.0001`).
- Fixes to an existing release line `vN`: **`v<0N>.<pr>.<commit>`** with the next batch number (e.g. `v01.002.0046`).
- Starting a brand-new line `vN`: **`v<0N>.000.<commit>`** until its first batch (e.g. `v02.000.0001`).

The commit counter continues from wherever the line left off — it never restarts at `0001`.

### 2. Release-line mode — `v1`, `v2`, `v3`

Each release line is a stable branch and the **PR target**. On the **first** merge into a new line, relabel the commits from the workspace comment to the release comment:

- `v00.000.0045` → **`v01.001.0045`** (line `00` → `01`, batch `000` → `001`, commit kept).

After that, workspace commits for fixes already carry the release line's number (`v01.002.0046`), so pushing them to the release line **does not change the numbers**. Tag the release with the batch's last comment: `v01.001.0045`.

Release-line branches are protected: PR required, owner approval required, no direct pushes.

### 3. Main mode — `main`

`main` is the **tested trunk**. After a release on `vN` is tested, the tested commits are pushed to `main` (or merged from `vN`). The commit comments keep their `v<0N>.<pr>.<commit>` labels on `main`.

## The flow

```text
Workspace commits (v00.000.xxxx or v0N.prr.xxxx)
        │  PR (test before pushing)
        ▼
Release line vN  ── first merge: relabel v00.000.xxxx -> v0N.001.xxxx, tag
        │  test the release
        ▼
main            ── tested trunk, comments keep v0N.prr.xxxx
```

1. Commit on the assigned workspace branch with a `v<line>.<pr>.<commit>` comment.
2. **Test** before pushing to a PR, and especially before anything reaches `main`.
3. Open a PR from the workspace branch into the matching release line (`v1`, `v2`, `v3`). PR title format: `[v<line>.<pr>.<commit>] <type>: <short summary>`.
4. **Owner review:** the project owner reviews and approves the PR. CI passing does not count as approval. Merge only after approval.
5. On the first merge into a new line, relabel commits to the release comment and tag the release. Later merges keep their numbers.
6. After testing the release, push/merge the tested commits to `main`.

For non-Arena work, an optional typed working branch is `<type>/v<line>.<pr>.xxxx-<short-name>`, for example `feat/v01.001.xxxx-add-a-receiver`. The `.xxxx` placeholder belongs only in a working branch; the PR title has the resolved comment.

## Worked example

```text
Initial workspace (batch 000):  v00.000.0001 … v00.000.0045
        │ first merge into v1: relabel line 00->01, batch 000->001, commits kept
        ▼
Release v1 (batch 001):         v01.001.0001 … v01.001.0045   (tag v01.001.0045)
        │
Next batch in workspace (002):  v01.002.0046, v01.002.0047, …   (counter continues)
        │ merge into v1: no relabel — already v01, batch 002
        ▼
Release v1 (batch 002):         v01.002.0046 … v01.002.0088   (tag v01.002.0088)
        │
Next batch (003):               v01.003.0089, …
```

## PR titles

```text
[v01.001.0045] <type>: <short, clear summary>
```

Allowed types: `feat`, `fix`, `perf`, `refactor`, `docs`, `test`, `build`, `chore`, `exp`, `release`.

## Helper commands

```bash
# Suggest a comment, PR title, and optional typed working-branch name
npm run branch:suggest -- feat add-a-receiver

# Move to the next commit comment (v01.001.0045 -> v01.001.0046)
npm run version:next

# Set an explicit comment or SemVer (updates package.json and the lock file)
npm run version:set -- v01.002.0001

# Check local version, branch, and commit comments
npm run check:naming

# Run the test suite
npm run test:all
```

`version:set`/`version:next` change the version in `package.json` and `package-lock.json`. Check the diff before committing it with the rest of the PR. Do not reuse a comment across commits — each commit gets its own.

## Commit comment rules

- Every commit comment must be exactly `v<line>.<pr>.<commit>` with **2/3/4 digits**, zero-padded (`v01.001.0045`).
- The line is `00` only for the initial workspace phase before the first release branch exists; afterwards it is the release line number (`01` = `v1`, `02` = `v2`).
- The batch number increments once per release batch, not per commit. Workspace commits carry the *upcoming* batch's number.
- The commit counter is global and continuous for the line — it starts at `0001` and never resets.
- On the **first** merge into a release line, relabel `v00.000.xxxx` → `v0<N>.001.xxxx` (keep commit numbers). Later merges keep their numbers.

`npm run check:naming` validates branch names, commit comments on the current branch, PR titles, and the tag ↔ `package.json` sync.

## Protect the branches

Configure branch protection or a ruleset on `main` and each release line (`v1`, `v2`, `v3`) to:

- require a pull request before merging;
- require approval from the project owner (and dismiss stale approvals if appropriate);
- block direct pushes and force pushes for contributors who should not bypass review;
- require the relevant status checks if CI is part of the project's merge policy.

Only the owner can decide whether the approval and checks are sufficient. Never merge or release just because a PR is green.

## Tags and releases

A release tag is optional but recommended; it uses the same comment form, for example `v01.001.0045`, and `npm run check:naming` checks it against `package.json`. Create release tags only after the owner approves the release and the release has been tested.
