#!/usr/bin/env bash
# setup-rish.sh — one-command setup for the Shizuku rish shell in Termux.
#
# What this replaces (the old manual flow):
#   Shizuku app: export files -> edit the script -> move to ~/.rish ->
#   chmod -> symlink -> export RISH_APPLICATION_ID -> verify
# This script does all of it for you:
#   1. If rish already works, do nothing (idempotent).
#   2. Look for the exported rish + rish_shizuku.dex files in shared storage.
#   3. Install both into $PREFIX/bin (on PATH), fix the PKG placeholder in the
#      launcher script automatically, and persist RISH_APPLICATION_ID for
#      bash and fish.
#   4. Verify the connection.
#
# The only thing you still do in the Shizuku app: tap
# "Use Shizuku in terminal apps" -> "Export files" and save the files to a
# Downloads folder. Then re-run this script — it finds them automatically.
#
# Usage:
#   ./setup-rish.sh
#
# Environment overrides:
#   DEV_DPC_HOME  Project root (default: directory containing this script)
set -euo pipefail

PROJECT_DIR="${DEV_DPC_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
PREFIX="${PREFIX:-}"

log()  { printf '[rish] %s\n' "$*"; }
warn() { printf '[rish] WARNING: %s\n' "$*" >&2; }
die()  { printf '[rish] ERROR: %s\n' "$*" >&2; exit 1; }

# Probe: is rish installed and connected to a running Shizuku service?
# NOTE: grep without -q — under pipefail, -q would SIGPIPE rish and falsely
# fail the pipeline.
rish_connected() {
    command -v rish >/dev/null 2>&1 || return 1
    rish -c 'echo shizuku-ok' 2>/dev/null | grep 'shizuku-ok' >/dev/null
}

# Find the exported rish files in shared storage. The Shizuku app export
# saves rish + rish_shizuku.dex into a folder the user picks; we search the
# usual locations (bounded depth so it stays fast).
locate_exported_rish() {
    local dirs=(
        "$HOME/storage/shared/Download"
        "$HOME/storage/shared/Downloads"
        "$HOME/storage/shared"
        "$HOME/storage/Download"
        "$HOME/storage/Downloads"
        "$HOME/storage"
    )
    local d dex dir

    for d in "${dirs[@]}"; do
        [ -d "$d" ] || continue
        # Direct: d/rish + d/rish_shizuku.dex
        if [ -f "$d/rish" ] && [ -f "$d/rish_shizuku.dex" ]; then
            printf '%s\n' "$d"
            return 0
        fi
        # Nested up to 2 levels (bounded, so shared storage stays fast).
        if command -v find >/dev/null 2>&1; then
            dex="$(find "$d" -maxdepth 2 -name 'rish_shizuku.dex' -print -quit 2>/dev/null || true)"
            if [ -n "$dex" ]; then
                dir="$(dirname "$dex")"
                if [ -f "$dir/rish" ]; then
                    printf '%s\n' "$dir"
                    return 0
                fi
            fi
        fi
    done
    return 1
}

# Install rish + rish_shizuku.dex into $PREFIX/bin and fix the launcher.
install_rish() {
    local src="$1"
    mkdir -p "$PREFIX/bin"
    # Remove any existing destination first. A previous manual setup may have
    # left symlinks in $PREFIX/bin (possibly dangling after their targets were
    # deleted), and `cp` refuses to write through a dangling symlink.
    rm -f "$PREFIX/bin/rish" "$PREFIX/bin/rish_shizuku.dex"
    cp -f "$src/rish" "$PREFIX/bin/rish"
    cp -f "$src/rish_shizuku.dex" "$PREFIX/bin/rish_shizuku.dex"
    chmod +x "$PREFIX/bin/rish"
    log "installed rish + rish_shizuku.dex to $PREFIX/bin"

    # The exported launcher contains the placeholder:
    #   [ -z "$RISH_APPLICATION_ID" ] && export RISH_APPLICATION_ID="PKG"
    # Replace "PKG" with the Termux application id so it works without any
    # manual editing or environment setup.
    local script="$PREFIX/bin/rish"
    sed -i 's/RISH_APPLICATION_ID="PKG"/RISH_APPLICATION_ID="com.termux"/' "$script" 2>/dev/null || true
    if ! grep -q 'RISH_APPLICATION_ID="com.termux"' "$script"; then
        # Fallback for other placeholder formats.
        sed -i 's/"PKG"/"com.termux"/' "$script" 2>/dev/null || true
    fi
    log "configured rish launcher for com.termux"
}

# Persist RISH_APPLICATION_ID in bash and fish rc files (idempotent).
configure_rish_env() {
    local bash_rc="$HOME/.bashrc"
    local fish_rc="$HOME/.config/fish/config.fish"
    local bash_line='export RISH_APPLICATION_ID=com.termux'
    local fish_line='set -gx RISH_APPLICATION_ID com.termux'

    if [ -f "$bash_rc" ] && ! grep -Fq "$bash_line" "$bash_rc"; then
        printf '\n# DevDPC: rish (Shizuku) terminal id\n%s\n' "$bash_line" >> "$bash_rc"
        log "added RISH_APPLICATION_ID to $bash_rc"
    fi

    if [ -f "$fish_rc" ] && ! grep -Fq "$fish_line" "$fish_rc"; then
        printf '\n# DevDPC: rish (Shizuku) terminal id\n%s\n' "$fish_line" >> "$fish_rc"
        log "added RISH_APPLICATION_ID to $fish_rc"
    fi
}

print_export_instructions() {
    cat <<'EOF'
rish files not found in shared storage.

The only manual step (one-time, in the Shizuku app):
  1. Open the Shizuku app.
  2. Tap "Use Shizuku in terminal apps" -> "Export files".
  3. Save the exported files (rish + rish_shizuku.dex) to a Downloads folder
     (e.g. the Download/Downloads folder in your file manager).

Then re-run:
  ./setup-rish.sh

It will find the files and finish the install automatically.
EOF
}

main() {
    if [ -z "$PREFIX" ]; then
        warn "not running in Termux (PREFIX unset); skipping rish setup."
        return 0
    fi

    if rish_connected; then
        log "rish is already installed and connected to Shizuku."
        configure_rish_env
        return 0
    fi

    # Not working (missing, deleted, dangling symlink, or Shizuku stopped).
    # If an export exists in shared storage, (re)install from it — this also
    # repairs broken installs left behind by a previous manual setup.
    local src
    src="$(locate_exported_rish || true)"
    if [ -n "$src" ]; then
        log "found exported rish files in: $src"
        install_rish "$src"
    elif ! command -v rish >/dev/null 2>&1; then
        print_export_instructions
        return 1
    else
        log "rish is installed but Shizuku is not running; refreshing config."
    fi

    configure_rish_env

    if rish_connected; then
        log "rish is installed and connected."
    else
        warn "rish is installed, but Shizuku's service is not running."
        warn "Open the Shizuku app and tap Start (or Start via Wireless debugging),"
        warn "then re-run ./setup-rish.sh to verify the connection."
    fi
}

main "$@"
