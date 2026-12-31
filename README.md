# Termux DPC

A **headless Android Device Policy Controller (DPC)** (`com.dev.customdpc`) plus a **Termux CLI wrapper** (`dpc-ctl`), built natively inside Termux on ARM64 Android using standalone CLI tools — no Gradle, no Android Studio.

The APK is headless: no Activities, no XML layouts. It is controlled through `BroadcastReceiver` intents sent from User 0 to a managed Work Profile, so you can hide/unhide apps, block uninstalls, toggle network logging, and wipe profile data from the command line.

## What's here

| Path | Responsibility |
|---|---|
| `AGENTS.md` | Agent working agreement, adapted to this project. |
| `project.md` | Stable project definition (purpose, scope, architecture, commands). |
| `plan.md` | Living work plan. |
| `GITHUB.md` | Version-line, branch, PR, and approval workflow. |
| `AndroidManifest.xml` | App manifest: package, `DevAdminReceiver`, `CommandReceiver`. |
| `res/xml/device_admin.xml` | Device-admin `<uses-policies>` block. |
| `src/com/dev/customdpc/DevAdminReceiver.java` | Profile owner receiver (names/enables the "Dev Sandbox" profile). |
| `src/com/dev/customdpc/CommandReceiver.java` | Broadcast command receiver mapping `cmd`/`pkg`/`val` to `DevicePolicyManager` calls. |
| `setup_env.sh` | Installs the Termux toolchain and obtains `lib/android.jar` (API 34/35). |
| `build.sh` | Standalone CLI build producing `out/custom-dpc.apk`. |
| `setup-rish.sh` | One-command Shizuku `rish` setup — finds the Shizuku app export and finishes the install automatically (called by `setup_env.sh`). |
| `install.sh` | Installs the built APK onto the device (adb or Shizuku `rish`). |
| `dpc-ctl` | Termux CLI for provisioning and driving the Work Profile. |
| `dpc-gui` | Optional Termux:GUI dashboard showing ADB/rish connectivity, DevDPC owner status, and Work Profile processes. |
| `scripts/check-naming.mjs` | Version-line / branch / PR / tag naming validator. |
| `tests/` | Offline, deterministic tests (versioning + project checks). |
| `templates/task-brief.md` | Optional per-task brief template. |
| `.github/` | PR template and CI / naming workflows. |

## Commands

```text
Install: ./setup_env.sh        # Termux toolchain + lib/android.jar + installs dpc-ctl
Build:   ./build.sh            # -> out/custom-dpc.apk (signed, zipaligned)
Deploy:  ./install.sh          # install out/custom-dpc.apk onto the device
Run:     ./dpc-ctl <command>   # init | install | hide | unhide | status | destroy
Test:    npm run test:all      # Node versioning tests + Python project tests
Check:   npm run check:naming  # version / branch / PR naming
```

## Optional native dashboard (Termux:GUI)

Install the **Termux:GUI Android plugin** from the same source as your Termux app, then in Termux run `pip install termuxgui`. After `./setup_env.sh` installs the launcher, run `dpc-gui` (or `./dpc-gui` from the repository). The home screen reports ADB/rish connection, DevDPC profile/owner, and running processes under the Work Profile UID; tap **⋮** for connection preference and setup notes. The CLI remains usable without the plugin. Open **Apps** to browse and search third-party packages installed in your personal user. Tap a package, then **Add to Work Profile** to run `pm install-existing --user <DevDPC user>`, automatically unhide it through DevDPC if needed, and verify it is visible. Personal app data stays separate. The app list shows package identifiers for now, not friendly names/icons. Policy controls and a file explorer are not implemented yet. ADB/rish cannot browse other apps' private `/data/user/13` data without root; a future file browser must show only readable profile files.

## Quick start (on Termux, ARM64)

The APK is built at `out/custom-dpc.apk` and copied to **`~/storage/shared/Download/custom-dpc.apk`** (the Android-visible Download folder). Installation stages a separate temporary copy in `/data/local/tmp` because Android's package manager cannot read `/sdcard/Download` on some devices; `install.sh` now requires `pm install` to actually report `Success`. `~/storage/Download` is a different, Termux-private directory. To repair an older setup with broken `rish` symlinks, pull the latest changes and run `./setup_env.sh` again; it reinstalls both files from the Shizuku export. The directory is `~/.rish`, not `/.rish`, but manual symlinks are no longer needed.

`install.sh` and `dpc-ctl` need a working device backend: a connected **adb** device (USB debugging + authorization) or a running **Shizuku** service. `./setup_env.sh` sets up both paths automatically — it installs the Shizuku `rish` shell via `setup-rish.sh` (export the rish files from the Shizuku app once, save them to a Downloads folder, and the script finds and finishes the install) and checks connectivity, telling you what to do if neither backend is ready.

```bash
git clone <this-repo> dev-dpc && cd dev-dpc

./setup_env.sh          # pkg install toolchain; fetches lib/android.jar; installs dpc-ctl
./build.sh              # builds out/custom-dpc.apk
./install.sh            # (optional) install the APK onto the device via adb/rish

./dpc-ctl init          # creates the managed Work Profile, installs the APK, sets profile owner
./dpc-ctl status        # shows profile user id, owner, and installed packages
./dpc-ctl hide com.example.app
./dpc-ctl unhide com.example.app
./dpc-ctl destroy       # removes the Work Profile (destructive)
```

## Command reference

`dpc-ctl` resolves the managed Work Profile user id dynamically from `pm list users`.

| Command | Effect |
|---|---|
| `init` | `pm create-user --profileOf 0 --managed DevDPC`, installs `out/custom-dpc.apk` into that user, sets profile owner, starts the user. |
| `install <apk>` | `pm install --user <id> <apk>` |
| `hide <pkg>` | Broadcasts `cmd=hide` — `setApplicationHidden(admin, pkg, true)` |
| `unhide <pkg>` | Broadcasts `cmd=unhide` — `setApplicationHidden(admin, pkg, false)` |
| `status` | Prints profile user id, `dpm list-owners`, and installed packages. |
| `destroy` | `pm remove-user <id>` — removes the Work Profile. |

Backend selection via environment:

```bash
./dpc-ctl status        # backend auto-detects: rish (Shizuku) if active, else adb
DPC_BACKEND=adb   ./dpc-ctl status   # force android-tools via adb
DPC_BACKEND=rish  ./dpc-ctl status   # force Shizuku rootless shell
DPC_USER=10       ./dpc-ctl status   # pin a user id instead of resolving
DPC_APK=/path/x.apk ./dpc-ctl install # custom APK path
```

`install.sh` uses the same `DPC_BACKEND` handling. With Shizuku running, `rish` connects automatically — no cable or repeated authorization. ADB is the fallback when Shizuku is not active.

The receiver also supports `block-uninstall`, `unblock-uninstall`, `netlog-on`, `netlog-off`, and `wipe` broadcasts; `wipe` calls `dpm.wipeData(0)` and is destructive by design.

## Version workflow

The project works in **three modes** with one numbering scheme. Every commit carries a version comment `v<line>.<pr>.<commit>` with 2/3/4 digits (e.g. `v00.000.0001` on the initial workspace, `v01.001.0045` on release line `v1`) so you can tell what happened from the number alone. The commit counter is **global and continuous** for the line — it starts at `0001` and never resets, so every commit number is unique and ordered:

1. **Workspace** (`arena/<session>-<slug>`) — commits get `v00.000.xxxx` (initial phase) or `v<0N>.<pr>.xxxx` (fixes to release line `vN`).
2. **Release line** (`v1`, `v2`, `v3`) — PR target; on the first merge, commits are relabeled (`v00.000.0045` → `v01.001.0045`) and tagged. Later merges keep their numbers.
3. **Main** — the tested trunk; tested releases land here.

`package.json` is the single authoritative version (SemVer mapped from the latest release comment, e.g. `1.1.45` = `v01.001.0045`). `npm run check:naming` validates branch names, commit comments, PR titles, and tag ↔ version sync. See [`GITHUB.md`](GITHUB.md) for the full workflow and helper commands.

## License

No license is selected. Choose one before redistributing.
