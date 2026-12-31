# Termux DPC — Living Plan

> Active work plan, not the project's permanent definition. The agent updates status, completed work, blockers, and next steps as the project evolves. `project.md` remains the stable source for purpose and constraints.

## Current status

- **Updated:** 2026-12-31
- **Current milestone:** v0.01 — headless DPC APK + `dpc-ctl` (task brief: headless DPC and Termux CLI)
- **Overall status:** ACTIVE
- **Next checkpoint:** `build.sh` and `dpc-ctl` complete; full offline test suite green; versioning scheme adopted and enforced by `check-naming.mjs`.
- **Blockers / decisions needed:** None. Device-side validation (`dpc-ctl init` on a real Termux/Android device) is required to confirm the on-device flow.

## Goals

- [ ] Repository follows the AI workspace template guidelines (AGENTS/project/plan/GITHUB, naming checks, CI, tests).
- [x] Versioning scheme adopted: `v<line>.<pr>.<commit>` commit comments (2/3/4 digits, `vxx.xxx.xxxx`), `main` + `v1`/`v2`/`v3` release lines, three working modes, **Option A** (global continuous commit counter, never resets) — enforced by `scripts/check-naming.mjs` and documented in `GITHUB.md`.
- [ ] `setup_env.sh` installs the toolchain and obtains `lib/android.jar` (API 34/35).
- [ ] `AndroidManifest.xml` + `res/xml/device_admin.xml` + both receivers match the task spec.
- [ ] `build.sh` produces a signed, zipaligned `out/custom-dpc.apk` via standalone CLI tools.
- [ ] `dpc-ctl` supports `init`, `install`, `hide`, `unhide`, `status`, `destroy` with `adb`/`rish` backends.
- [ ] Offline tests pass (`npm run test:all`) and naming check passes (`npm run check:naming`).

## Work queue

### Now

- [x] **Read the AI workspace template and adapt repo guidelines** — Done when: AGENTS.md, project.md, plan.md, GITHUB.md, .github/, scripts/, package.json, tests/ reflect the template. ✅ (2026-12-31)
- [x] **Adopt the v0/vN versioning workflow** — Done when: `GITHUB.md` documents the three modes; `check-naming.mjs` validates comments, branches, PR titles, tags; tests updated. ✅ (2026-12-31)
- [x] **Write manifest, device-admin XML, and Java receivers** — Done when: files exist under `src/`, `res/`, `AndroidManifest.xml`. ✅ (2026-12-31)
- [x] **Write `setup_env.sh`** — Done when: installs toolchain packages and obtains `lib/android.jar`. ✅ (2026-12-31)
- [ ] **Write `build.sh`** — Done when: runs aapt2/javac/d8/zipalign/apksigner and outputs `out/custom-dpc.apk`.
- [ ] **Write `dpc-ctl`** — Done when: all six subcommands work with `DPC_BACKEND` adb/rish and dynamic user resolution.

### Next

- [ ] **Run offline validation** — Done when: `npm run test:all` and `npm run check:naming` pass; `bash -n` clean on all shell scripts.
- [ ] **Document on-device usage** — Done when: README covers setup, build, `dpc-ctl` flow, and backing up the profile.

### Later / optional

- [ ] **Extend `dpc-ctl` with remaining commands** (`netlog-on/off`, `block-uninstall`, `wipe`) — Reason to defer: the task spec defines only the six subcommands; keep the surface minimal.
- [ ] **Android API 35 variant of android.jar** — Reason to defer: API 34 is sufficient and already targeted.

## Completed

- 2026-12-31 — Read `tigersmith12/ai-workspace-template` end to end; adapted `AGENTS.md`, `project.md`, `plan.md`, `GITHUB.md`, PR template, CI + naming workflows, `scripts/check-naming.mjs`, `tests/`, `package.json`, `.gitignore`, `.gitattributes`, `templates/task-brief.md` into this repo.
- 2026-12-31 — Adopted the project's v0/vN versioning workflow: rewrote `scripts/check-naming.mjs` and `tests/versioning.test.mjs` for `v<line>.<pr>.<commit>` comments, rewrote `GITHUB.md` for the three modes, updated `AGENTS.md` and `project.md`.
- 2026-12-31 — Switched to **Option A** with the wider `vxx.xxx.xxxx` format (2-digit line, 3-digit batch, 4-digit continuous commit counter): rewrote `scripts/check-naming.mjs`, `tests/versioning.test.mjs`, `GITHUB.md`; updated `AGENTS.md` and this plan.
- 2026-12-31 — Wrote `AndroidManifest.xml` (package `com.dev.customdpc`, `DevAdminReceiver` + `CommandReceiver`), `res/xml/device_admin.xml`, `res/values/strings.xml`, `src/com/dev/customdpc/DevAdminReceiver.java` (profile "Dev Sandbox", `setProfileEnabled`), `src/com/dev/customdpc/CommandReceiver.java` (all seven DPM commands with `Log` handling), and `setup_env.sh`.

## Risks and open questions

| Risk / question | Impact | Mitigation / owner / due point |
|---|---|---|
| No Android device in this environment to run `dpc-ctl`/`build.sh` end-to-end | APK and CLI cannot be functionally verified here | Validate statically (bash -n, content tests, syntax); on-device validation by owner after merge |
| `aapt2`/`d8`/`apksigner` versions vary across Termux packages | Build output may differ slightly between environments | Pin expectations in README; `build.sh` reports tool versions |
| `wipeData(0)` is destructive | Irrecoverable profile data loss | Explicit `wipe` command only, logged, never auto-triggered; documented in project.md |
| Version-stamped commits can drift from tags/package.json | History numbers and the authoritative version disagree | `npm run check:naming` validates comment format, branch names, PR titles, and tag ↔ package.json sync on every push/PR |

## Decisions made during the work

| Date | Decision | Reason / consequence |
|---|---|---|
| 2026-12-31 | Keep a minimal root `package.json` with version metadata only (no app dependencies) | Template allows this for non-Node projects; keeps `check-naming.mjs` working without adding a Node app. |
| 2026-12-31 | Repository root is the `~/dev-dpc/` project directory | The task spec's `~/dev-dpc/` layout maps to this repository root; `out/` and `lib/` hold artifacts. |
| 2026-12-31 | Copy only the template's generic files; skip its `examples/` | Examples are Python/JS patterns unrelated to a headless Android DPC; the template says copy only what fits. |
| 2026-12-31 | Adopt `v<line>.<pr>.<commit>` commit comments with `main` + `v1`/`v2`/`v3` release lines (user's explicit choice) | Self-documenting history; adapted the template's `check-naming.mjs` and `GITHUB.md` to enforce it. |
| 2026-12-31 | Switch to **Option A** (continuous commit counter, never resets) with the wider `vxx.xxx.xxxx` format (2-digit line, 3-digit batch, 4-digit commit) | User chose A over reset-per-PR: every commit number stays unique and ordered, so history is readable from the number alone. Wider fields give headroom (9,999 commits / 999 batches per line). |
| 2026-12-31 | Line `00` = initial workspace phase before the first release branch; new lines use `v<0N>.000.xxxx` until their first batch | Resolves the `v0.01.01` vs `v2.00.xx` ambiguity in the user's description; documented in `GITHUB.md`. |
| 2026-12-31 | Branch relation default: workspace → PR into release line `vN` (first merge relabels `v00.000.xxxx` → `v0N.001.xxxx` + tag) → tested merge to `main` | Sensible default where the user was unsure; one-line change in docs if they prefer otherwise. |

## Handoff notes

- **What changed since the last checkpoint:** Template guidelines adapted; manifest, receivers, `setup_env.sh` written; the v0/vN versioning workflow adopted and enforced by the naming validator.
- **What should happen next:** Write `build.sh` and `dpc-ctl`, then run offline validation and document usage.
- **Useful files / commands:** `./build.sh`, `./dpc-ctl status`, `npm run test:all`, `npm run check:naming`.

---

**Planning rules:** do not mark work complete without evidence; keep obsolete tasks out of the active queue; preserve completed items only when their history is useful. `project.md` remains the stable source for purpose and constraints.
