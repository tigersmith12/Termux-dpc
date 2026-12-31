#!/usr/bin/env bash
# install.sh — install the built DevDPC APK onto the device.
#
# Installs out/custom-dpc.apk (or a given APK path) through the same backends
# as dpc-ctl:
#   DPC_BACKEND=adb   (default)  android-tools via `adb shell`
#   DPC_BACKEND=rish  Shizuku rootless shell via `rish -c`
#
# If a managed Work Profile exists (or DPC_USER is set), the APK is installed
# into that user; otherwise it is installed for the current user.
#
# The APK is first staged on a device-readable path (/data/local/tmp for adb,
# shared storage for rish) because Android's `pm install` cannot open files
# under Termux's private data dir.
#
# The backend is auto-detected when DPC_BACKEND is unset: rish (Shizuku) is
# preferred because it needs no cable once Shizuku's service is running; adb
# is the fallback.
#
# Usage:
#   ./install.sh [apk-path]
#
# Environment overrides:
#   DPC_APK      APK path (default: out/custom-dpc.apk; arg takes precedence)
#   DPC_BACKEND  adb, rish, or auto (default: auto-detect)
#   DPC_USER     Explicit user id to install into (overrides Work Profile lookup)
#   DEV_DPC_HOME Project root (default: directory containing this script)
set -euo pipefail

PROJECT_DIR="${DEV_DPC_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
DEFAULT_APK="$PROJECT_DIR/out/custom-dpc.apk"
DPC_BACKEND="${DPC_BACKEND:-}"

log()  { printf '[install] %s\n' "$*"; }
die()  { printf '[install] ERROR: %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'EOF'
Usage: install.sh [apk-path]

Install the DevDPC APK onto the device via adb or Shizuku (rish).

  apk-path    APK file to install (default: out/custom-dpc.apk)

The APK is staged on the device (/data/local/tmp for adb, shared storage for
rish) before installation because `pm install` cannot read Termux-private paths.

Environment:
  DPC_APK      APK path (default: out/custom-dpc.apk; CLI arg wins).
  DPC_BACKEND  Backend: adb, rish, or auto (default: auto-detect — prefers
               rish when Shizuku is active, else adb).
  DPC_USER     Explicit user id to install into (overrides Work Profile lookup).
EOF
}

# Auto-select the device backend when DPC_BACKEND is not set.
# Prefer rish (Shizuku): once its service is running it connects automatically
# — no cable, no repeated authorization. Fall back to adb otherwise.
resolve_backend() {
    if [[ -n "$DPC_BACKEND" && "$DPC_BACKEND" != "auto" ]]; then
        case "$DPC_BACKEND" in
            adb|rish)
                return 0
                ;;
            *)
                die "unknown DPC_BACKEND '$DPC_BACKEND' (use 'adb', 'rish', or 'auto')"
                ;;
        esac
    fi
    # NOTE: grep without -q — under pipefail, -q would SIGPIPE rish and
    # falsely fail the pipeline.
    if command -v rish >/dev/null 2>&1 && rish -c 'echo shizuku-ok' 2>/dev/null | grep 'shizuku-ok' >/dev/null; then
        DPC_BACKEND=rish
        log "auto-selected backend: rish (Shizuku active)"
    elif command -v adb >/dev/null 2>&1; then
        DPC_BACKEND=adb
        log "auto-selected backend: adb"
    else
        die "no device backend found. Install android-tools (adb) or Shizuku (rish), or set DPC_BACKEND=adb|rish"
    fi
}

# Dispatch a shell command to the selected backend.
run() {
    case "$DPC_BACKEND" in
        adb)
            adb shell "$@"
            ;;
        rish)
            # rish -c takes a single command string; %q keeps arguments safe.
            rish -c "$(printf '%q ' "$@")"
            ;;
        *)
            die "unknown DPC_BACKEND '$DPC_BACKEND' (use 'adb' or 'rish')"
            ;;
    esac
}

# Resolve the managed Work Profile user id via `pm list users`.
resolve_user_id() {
    if [[ -n "${DPC_USER:-}" ]]; then
        printf '%s\n' "$DPC_USER"
        return 0
    fi

    local out id
    out="$(run pm list users 2>/dev/null || true)"
    id="$(printf '%s\n' "$out" \
        | grep -E '^[[:space:]]*User [0-9]+:' \
        | grep -iE 'managed|profile' \
        | grep -oE 'User [0-9]+' \
        | grep -oE '[0-9]+' \
        | tail -n 1 || true)"
    if [[ -n "$id" ]]; then
        printf '%s\n' "$id"
    fi
}

# Stage an APK on a device-readable path and echo the device-side path.
# adb: push to /data/local/tmp (standard adb temp dir, installer-readable).
# rish: runs as the shell user, which can read shared storage but not
#       Termux-private dirs. Translate $HOME/storage paths to /sdcard paths;
#       otherwise copy the APK into shared storage first.
stage_apk() {
    local apk="$1"
    case "$DPC_BACKEND" in
        adb)
            local stage="/data/local/tmp/$(basename "$apk")"
            adb push "$apk" "$stage" || die "failed to stage APK on device ($stage)"
            printf '%s\n' "$stage"
            ;;
        rish)
            # ~/storage/shared is a symlink to /sdcard; ~/storage/downloads
            # is a symlink to /sdcard/Download. (~/storage/Download is NOT
            # shared storage — it is Termux-private.)
            case "$apk" in
                "$HOME"/storage/shared/*)
                    printf '/sdcard/%s\n' "${apk#"$HOME"/storage/shared/}"
                    ;;
                "$HOME"/storage/downloads/*)
                    printf '/sdcard/Download/%s\n' "${apk#"$HOME"/storage/downloads/}"
                    ;;
                *)
                    [ -L "$HOME/storage/shared" ] \
                        || die "shared storage not mounted; run ./setup_env.sh to grant storage access"
                    mkdir -p "$HOME/storage/shared/Download"
                    cp -f "$apk" "$HOME/storage/shared/Download/$(basename "$apk")" \
                        || die "failed to stage APK into shared storage"
                    printf '/sdcard/Download/%s\n' "$(basename "$apk")"
                    ;;
            esac
            ;;
        *)
            die "backend '$DPC_BACKEND' cannot stage an APK (use 'adb' or 'rish')"
            ;;
    esac
}

main() {
    case "${1:-}" in
        -h|--help|help)
            usage
            return 0
            ;;
    esac

    local apk="${1:-${DPC_APK:-$DEFAULT_APK}}"
    [[ -f "$apk" ]] || die "APK not found: $apk (build it first: ./build.sh)"

    resolve_backend

    local uid stage
    uid="$(resolve_user_id || true)"
    stage="$(stage_apk "$apk")"
    log "staged APK on device at: $stage"

    if [[ -n "$uid" ]]; then
        log "installing into Work Profile user $uid"
        run pm install --user "$uid" "$stage" || die "pm install failed"
    else
        log "no managed Work Profile found; installing for the current user"
        run pm install "$stage" || die "pm install failed"
    fi

    # Clean up the staged file (best-effort; /data/local/tmp is wiped on reboot).
    if [[ "$DPC_BACKEND" == "adb" ]]; then
        adb shell rm -f "$stage" 2>/dev/null || true
    fi

    log "install complete: $apk"
}

main "$@"
