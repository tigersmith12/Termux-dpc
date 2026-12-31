#!/usr/bin/env bash
# install.sh — install the built DevDPC APK onto the device.
#
# Installs out/custom-dpc.apk (or a given APK path) through the same backends
# as dpc-ctl:
#   DPC_BACKEND=adb              android-tools via `adb shell`
#   DPC_BACKEND=rish  Shizuku rootless shell via `rish -c`
#
# If a managed Work Profile exists (or DPC_USER is set), the APK is installed
# into that user; otherwise it is installed for the current user.
#
# The APK is first staged on a device-readable path (/data/local/tmp) because Android's `pm install` cannot open files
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

The APK is staged on the device (/data/local/tmp for adb and rish) before installation because `pm install` cannot read Termux-private paths.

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

# Parse pm list users across Android formats: UserInfo{10:DevDPC:...}
# and older "User 10: ..." output. Only match managed/profile or our name.
find_profile_user() {
    local line id
    while IFS= read -r line; do
        case "$line" in
            *[Mm]anaged*|*[Pp]rofile*|*DevDPC*) ;;
            *) continue ;;
        esac
        if [[ "$line" =~ UserInfo\{([0-9]+): ]] || [[ "$line" =~ User[[:space:]]+([0-9]+): ]]; then
            id="${BASH_REMATCH[1]}"
            [[ "$id" != 0 ]] && { printf '%s\n' "$id"; return 0; }
        fi
    done
    return 1
}

resolve_user_id() {
    if [[ -n "${DPC_USER:-}" ]]; then
        printf '%s\n' "$DPC_USER"
        return 0
    fi
    local out id
    out="$(run pm list users 2>/dev/null)" || die "could not list device users (check Shizuku/adb connection)"
    id="$(printf '%s\n' "$out" | find_profile_user || true)"
    [[ -z "$id" ]] || printf '%s\n' "$id"
}

# Stage an APK in /data/local/tmp so system_server can read it.
stage_apk() {
    local apk="$1" stage="/data/local/tmp/dev-dpc-$$.apk" size remote_size
    case "$DPC_BACKEND" in
        adb)
            adb push "$apk" "$stage" >&2 || die "failed to stage APK on device ($stage)"
            ;;
        rish)
            # Shizuku runs as shell (uid 2000). Unlike /sdcard, files it
            # creates in /data/local/tmp can be read by system_server.
            # Feed the APK over stdin; don't pass a Termux-private path to pm.
            rish -c "cat > $stage" < "$apk" \
                || die "failed to stream APK via rish to $stage"
            ;;
        *)
            die "backend '$DPC_BACKEND' cannot stage an APK (use 'adb' or 'rish')"
            ;;
    esac
    size="$(wc -c < "$apk")"
    remote_size="$(run wc -c "$stage" 2>/dev/null || true)"
    [[ "$remote_size" =~ ^[[:space:]]*([0-9]+)[[:space:]] ]] \
        || die "cannot verify staged APK at $stage (check Shizuku/adb connection)"
    if [[ "${BASH_REMATCH[1]}" != "$size" ]]; then
        die "staged APK size mismatch ($size local, ${BASH_REMATCH[1]} device)"
    fi
    printf '%s\n' "$stage"
}

# pm can print an error while returning exit status 0 on some Android ROMs.
# Only an explicit Success line confirms installation.
install_staged_apk() {
    local result rc=0
    result="$(run pm install "$@" 2>&1)" || rc=$?
    printf '%s\n' "$result"
    if (( rc != 0 )) || ! printf '%s\n' "$result" | grep -x 'Success' >/dev/null; then
        return 1
    fi
}

cleanup_stage() {
    run rm -f "$1" >/dev/null 2>&1 || true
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
        install_staged_apk --user "$uid" "$stage" || { cleanup_stage "$stage"; die "pm install failed (see device error above)"; }
    else
        log "no managed Work Profile found; installing for the current user"
        install_staged_apk "$stage" || { cleanup_stage "$stage"; die "pm install failed (see device error above)"; }
    fi

    # Clean up the staged file (best-effort; /data/local/tmp is wiped on reboot).
    cleanup_stage "$stage"

    log "install complete: $apk"
}

main "$@"
