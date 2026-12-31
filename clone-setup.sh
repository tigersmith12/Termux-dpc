#!/usr/bin/env bash
# clone-setup.sh — bootstrap Termux: clone the repo, check out the workspace
# branch, and run the environment setup.
#
# Usage:
#   ./clone-setup.sh
#
# Environment overrides:
#   DPC_REPO_URL  Repository URL (default: tigersmith12/Termux-dpc)
#   DPC_BRANCH    Workspace branch to check out
#                 (default: arena/36c49436-termux-dpc)
#   DPC_DIR       Target directory (default: $HOME/dev-dpc)
set -euo pipefail

REPO_URL="${DPC_REPO_URL:-https://github.com/tigersmith12/Termux-dpc.git}"
WORKSPACE_BRANCH="${DPC_BRANCH:-arena/36c49436-termux-dpc}"
TARGET_DIR="${DPC_DIR:-$HOME/projects/dev-dpc}"

log()  { printf '[clone-setup] %s\n' "$*"; }
die()  { printf '[clone-setup] ERROR: %s\n' "$*" >&2; exit 1; }

# Ensure git is available.
command -v git >/dev/null 2>&1 || die "git not found; run: pkg install git"

if [ -d "$TARGET_DIR/.git" ]; then
    log "repository already exists at $TARGET_DIR; updating"
    cd "$TARGET_DIR"
    git fetch origin
    git checkout "$WORKSPACE_BRANCH"
    git pull origin "$WORKSPACE_BRANCH"
else
    log "cloning $REPO_URL into $TARGET_DIR"
    git clone "$REPO_URL" "$TARGET_DIR"
    cd "$TARGET_DIR"
    git checkout "$WORKSPACE_BRANCH"
fi

# Verify we are on the right branch.
current="$(git rev-parse --abbrev-ref HEAD)"
[ "$current" = "$WORKSPACE_BRANCH" ] || die "expected branch $WORKSPACE_BRANCH, got $current"
log "on branch: $current"

# Run the Termux environment setup (toolchain + android.jar + dpc-ctl install).
log "running ./setup_env.sh"
./setup_env.sh

log "done."
log "Next: ./build.sh && ./dpc-ctl status"
