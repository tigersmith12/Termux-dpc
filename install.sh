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
# Usage:
#   ./install.sh [apk-path]
#
# Environment overrides:
#   DPC_APK      APK path (default: out/custom-dpc.apk; arg takes precedence)
#   DPC_BACKEND  adb (default) or rish
#   DPC_USER     Explicit user id to install into (overrides Work Profile lookup)
#   DEV_DPC_HOME Project root (default: directory containing this script)
set -euo pipefail

PROJECT_DIR="${DEV_DPC_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
DEFAULT_APK="$PROJECT_DIR/out/custom-dpc.apk"
DPC_BACKEND="${DPC_BACKEND:-adb}"

log()  { printf '[install] %s\n' "$*"; }
die()  { printf '[install] ERROR: %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'EOF'
Usage: install.sh [apk-path]

Install the DevDPC APK onto the device via adb or Shizuku (rish).

  apk-path    APK file to install (default: out/custom-dpc.apk)

Environment:
  DPC_APK      APK path (default: out/custom-dpc.apk; CLI arg wins).
  DPC_BACKEND  adb (default) or rish.
  DPC_USER     Explicit user id to install into (overrides Work Profile lookup).
EOF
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

main() {
    case "${1:-}" in
        -h|--help|help)
            usage
            return 0
            ;;
    esac

    local apk="${1:-${DPC_APK:-$DEFAULT_APK}}"
    [[ -f "$apk" ]] || die "APK not found: $apk (build it first: ./build.sh)"

    command -v adb >/dev/null 2>&1 || true
    if [[ "$DPC_BACKEND" == "adb" ]]; then
        command -v adb >/dev/null 2>&1 || die "backend 'adb' selected but adb not found; install android-tools or use DPC_BACKEND=rish"
    else
        command -v rish >/dev/null 2>&1 || die "backend 'rish' selected but rish not found; install Shizuku or use DPC_BACKEND=adb"
    fi

    local uid
    uid="$(resolve_user_id || true)"
    if [[ -n "$uid" ]]; then
        log "installing $apk into Work Profile user $uid"
        run pm install --user "$uid" "$apk" || die "pm install failed"
    else
        log "no managed Work Profile found; installing for the current user"
        run pm install "$apk" || die "pm install failed"
    fi

    log "install complete: $apk"
}

main "$@"
