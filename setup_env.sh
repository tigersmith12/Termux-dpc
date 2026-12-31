#!/usr/bin/env bash
# setup_env.sh — one-time Termux environment setup for DevDPC.
#
# Installs the standalone CLI toolchain (no Gradle / Android Studio):
#   openjdk-17, aapt2, d8, apksigner, zipalign, android-tools
# and locates or downloads a valid android.jar (API 34 or 35) to
#   <project>/lib/android.jar
# for `javac` compilation.
# Also enables Termux shared storage (~/storage) so build.sh can drop the
# finished APK into a folder visible from Android file managers, verifies
# the device connection backend (adb or Shizuku) needed by install.sh/dpc-ctl,
# and installs the Shizuku rish shell via setup-rish.sh.
#
# Usage:
#   ./setup_env.sh
#
# Environment overrides:
#   DEV_DPC_HOME   Project root (default: directory containing this script)
#   ANDROID_JAR    Path to an existing android.jar to copy into lib/
#   ANDROID_HOME / ANDROID_SDK_ROOT  SDK roots searched for android.jar
#   DPC_SHARED_DIR Shared-storage drop folder for the APK
#                  (default: ~/storage/shared/Download)
set -euo pipefail

PROJECT_DIR="${DEV_DPC_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
LIB_DIR="$PROJECT_DIR/lib"
ANDROID_JAR="$LIB_DIR/android.jar"

log()  { printf '[setup] %s\n' "$*"; }
warn() { printf '[setup] WARNING: %s\n' "$*" >&2; }
die()  { printf '[setup] ERROR: %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# 1. Install toolchain packages
# ---------------------------------------------------------------------------
install_termux_packages() {
    log "Installing core Termux packages: openjdk-17 aapt2 d8 apksigner android-tools curl unzip zip python"
    # curl + unzip are needed to fetch android.jar; zip is needed by build.sh;
    # python provides the zipalign fallback if the zipalign package is missing.
    if ! pkg install -y openjdk-17 aapt2 d8 apksigner android-tools curl unzip zip python; then
        warn "Package mirror/update failed. Checking already-installed tools before continuing."
    fi

    # zipalign is not packaged on every Termux mirror. Try it, but do not fail
    # the whole setup if it is unavailable — build.sh falls back to
    # scripts/zipalign.py (Python) when the binary is absent.
    if command -v zipalign >/dev/null 2>&1; then
        log "zipalign already installed"
    elif pkg install -y zipalign; then
        log "zipalign installed via pkg"
    else
        warn "zipalign package not available on this mirror; build.sh will use the Python fallback (scripts/zipalign.py)"
    fi
}

install_debian_packages() {
    log "Installing Debian packages (non-Termux fallback): openjdk-17-jdk-headless"
    apt-get update
    apt-get install -y openjdk-17-jdk-headless curl unzip zip
    warn "aapt2/d8/apksigner/zipalign are not available via Debian apt."
    warn "On Linux, install the Android SDK build-tools manually, or run this script in Termux."
}

if command -v pkg >/dev/null 2>&1; then
    install_termux_packages
elif command -v apt-get >/dev/null 2>&1 && [ "$(id -u)" -eq 0 ]; then
    install_debian_packages
else
    warn "No 'pkg' (Termux) or root 'apt-get' found; skipping package install."
    warn "Ensure these tools are on PATH: java javac keytool aapt2 d8 apksigner zipalign"
fi

# Verify core tools
missing=0
for tool in java javac keytool; do
    if command -v "$tool" >/dev/null 2>&1; then
        log "found $tool: $(command -v "$tool")"
    else
        warn "missing $tool"
        missing=1
    fi
done
for tool in aapt2 d8 apksigner; do
    if command -v "$tool" >/dev/null 2>&1; then
        log "found $tool: $(command -v "$tool")"
    else
        warn "missing $tool (expected in Termux; install via: pkg install $tool)"
        missing=1
    fi
done
# zipalign is optional: build.sh falls back to scripts/zipalign.py if absent.
if command -v zipalign >/dev/null 2>&1; then
    log "found zipalign: $(command -v zipalign)"
else
    warn "zipalign binary not found; build.sh will use the Python fallback (scripts/zipalign.py)"
fi
if [ "$missing" -ne 0 ]; then
    warn "Some tools are missing. On Termux, re-run: pkg install openjdk-17 aapt2 d8 apksigner zipalign android-tools"
fi

# ---------------------------------------------------------------------------
# 2. Locate or fetch android.jar (API 34 or 35)
# ---------------------------------------------------------------------------
mkdir -p "$LIB_DIR"

validate_android_jar() {
    local jar="$1"
    [ -f "$jar" ] || return 1
    # Must be a readable zip/jar and contain the DPM class.
    # NOTE: do not use `grep -q` here — under `set -o pipefail`, grep -q exits
    # on the first match and unzip gets SIGPIPE (rc 141), failing the pipeline
    # even though the class was found. Use grep without -q and discard output.
    if command -v unzip >/dev/null 2>&1; then
        unzip -l "$jar" 2>/dev/null | grep "android/app/admin/DevicePolicyManager.class" >/dev/null || return 1
    elif command -v jar >/dev/null 2>&1; then
        jar tf "$jar" 2>/dev/null | grep "android/app/admin/DevicePolicyManager.class" >/dev/null || return 1
    else
        # Fallback: non-empty file check only.
        [ -s "$jar" ] || return 1
    fi
    return 0
}

find_local_android_jar() {
    local candidates=()

    # Explicit override
    if [ -n "${ANDROID_JAR_SRC:-}" ] && [ -f "${ANDROID_JAR_SRC:-}" ]; then
        candidates+=("${ANDROID_JAR_SRC:-}")
    fi

    # Standard SDK locations
    for sdk in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" "$HOME/Android/Sdk" "$HOME/Library/Android/sdk"; do
        [ -n "$sdk" ] || continue
        for api in 35 34; do
            candidates+=("$sdk/platforms/android-$api/android.jar")
        done
    done

    # Termux-local guesses
    if [ -n "${PREFIX:-}" ]; then
        candidates+=("$PREFIX/share/java/android.jar")
        candidates+=("$PREFIX/share/android.jar")
    fi
    candidates+=("$HOME/android.jar")

    for c in "${candidates[@]}"; do
        [ -n "$c" ] || continue
        if [ -f "$c" ] && validate_android_jar "$c"; then
            printf '%s\n' "$c"
            return 0
        fi
    done
    return 1
}

download_android_jar() {
    log "Downloading android.jar (API 34)..."
    # tmpdir must be global: the EXIT trap fires after this function returns,
    # so a local variable would be out of scope under `set -u`.
    tmpdir="$(mktemp -d)"
    # shellcheck disable=SC2064
    trap 'rm -rf "$tmpdir"' EXIT

    # Primary: official Google platform zip (API 34).
    local zip_url="https://dl.google.com/android/repository/platform-34_r02.zip"
    local zip_file="$tmpdir/platform-34.zip"
    if command -v curl >/dev/null 2>&1; then
        if curl -fL --retry 3 -o "$zip_file" "$zip_url"; then
            log "Downloaded $zip_url"
            if command -v unzip >/dev/null 2>&1; then
                unzip -o -q "$zip_file" -d "$tmpdir"
                local found=""
                found="$(find "$tmpdir" -name android.jar -print -quit 2>/dev/null || true)"
                if [ -n "$found" ] && validate_android_jar "$found"; then
                    cp "$found" "$ANDROID_JAR"
                    log "Installed android.jar from Google platform zip"
                    return 0
                fi
            fi
        else
            warn "Google platform zip download failed; trying GitHub fallback."
        fi
    fi

    # Fallback: Sable/android-platforms raw jar (API 34, then 35).
    for api in 34 35; do
        local url="https://github.com/Sable/android-platforms/raw/master/android-$api/android.jar"
        log "Trying fallback: $url"
        if command -v curl >/dev/null 2>&1; then
            if curl -fL --retry 3 -o "$ANDROID_JAR" "$url" && validate_android_jar "$ANDROID_JAR"; then
                log "Installed android.jar from $url"
                return 0
            fi
        elif command -v wget >/dev/null 2>&1; then
            if wget -O "$ANDROID_JAR" "$url" && validate_android_jar "$ANDROID_JAR"; then
                log "Installed android.jar from $url"
                return 0
            fi
        fi
        rm -f "$ANDROID_JAR"
    done

    return 1
}

if [ -f "$ANDROID_JAR" ] && validate_android_jar "$ANDROID_JAR"; then
    log "android.jar already present and valid: $ANDROID_JAR"
else
    found=""
    found="$(find_local_android_jar || true)"
    if [ -n "$found" ]; then
        log "Found local android.jar: $found"
        cp "$found" "$ANDROID_JAR"
    else
        if ! download_android_jar; then
            die "Could not obtain android.jar. Manual fix: download API 34/35 android.jar and place it at $ANDROID_JAR, then re-run ./build.sh"
        fi
    fi
fi

if ! validate_android_jar "$ANDROID_JAR"; then
    die "android.jar validation failed at $ANDROID_JAR"
fi
log "android.jar ready: $ANDROID_JAR ($(du -h "$ANDROID_JAR" | cut -f1))"

# ---------------------------------------------------------------------------
# 3. Enable Termux shared storage and prepare the APK drop folder
# ---------------------------------------------------------------------------
SHARED_DIR="${DPC_SHARED_DIR:-$HOME/storage/shared/Download}"
if [ -L "$HOME/storage/shared" ] && [ -d "$HOME/storage/shared" ]; then
    log "Termux shared storage already mounted; skipping permission prompt."
elif command -v termux-setup-storage >/dev/null 2>&1; then
    log "Requesting Termux shared storage access..."
    # termux-setup-storage opens an Android permission dialog on first run.
    # Best-effort: if the user has not granted it yet, warn and continue.
    if termux-setup-storage; then
        log "Termux shared storage enabled."
    else
        warn "termux-setup-storage did not complete; storage permission may not be granted yet."
        warn "Grant the storage permission in Android, then re-run ./setup_env.sh."
    fi
else
    log "termux-setup-storage not available; skipping shared-storage setup."
fi

# Create the drop folder only when shared storage is actually mounted
# (~/storage/shared is a symlink to /sdcard). Creating it otherwise would
# make a Termux-private directory that merely looks like shared storage.
if [ -L "$HOME/storage/shared" ] || [ -n "${DPC_SHARED_DIR:-}" ]; then
    mkdir -p "$SHARED_DIR" 2>/dev/null || true
fi
if [ -d "$SHARED_DIR" ]; then
    log "APK drop folder ready: $SHARED_DIR"
else
    warn "APK drop folder not created yet ($SHARED_DIR). Run ./setup_env.sh again after granting storage access."
fi

# ---------------------------------------------------------------------------
# 4. Verify the device connection backend (adb or Shizuku)
# ---------------------------------------------------------------------------
# install.sh and dpc-ctl both need a working backend to reach the device.
# Check both, warn clearly (no hard fail — you may connect later).
check_device_backend() {
    local adb_ok=0 rish_ok=0

    if command -v adb >/dev/null 2>&1; then
        # `adb devices` prints lines like "emulator-5554   device".
        if adb devices 2>/dev/null | grep -E '^[A-Za-z0-9_.-]+[[:space:]]+device$' >/dev/null; then
            adb_ok=1
            log "adb: device connected and authorized."
        else
            warn "adb found, but no authorized device is connected."
            warn "Connect your phone via USB (or start a TCP adb session), run 'adb devices', and accept the authorization prompt on the phone."
        fi
    else
        log "adb not found; adb backend unavailable."
    fi

    if command -v rish >/dev/null 2>&1; then
        if rish -c 'echo shizuku-ok' 2>/dev/null | grep 'shizuku-ok' >/dev/null; then
            rish_ok=1
            log "Shizuku (rish): active."
        else
            warn "rish found, but Shizuku is not running."
            warn "Start the Shizuku app and its service, then re-run ./setup_env.sh."
        fi
    fi

    if [ "$adb_ok" -eq 0 ] && [ "$rish_ok" -eq 0 ]; then
        warn "No working device backend yet — ./install.sh and dpc-ctl need one of:"
        warn "  adb:      enable USB debugging, connect the phone, run 'adb devices' and accept the prompt"
        warn "  Shizuku:  start the Shizuku app + service"
        warn "Re-run ./setup_env.sh after connecting; it will re-check."
    else
        log "device backend ready for install.sh / dpc-ctl."
    fi
}


# ---------------------------------------------------------------------------
# 5. Install dpc-ctl into $PREFIX/bin (Termux)
# ---------------------------------------------------------------------------
if [ -n "${PREFIX:-}" ] && [ -d "$PREFIX/bin" ] && [ -f "$PROJECT_DIR/dpc-ctl" ]; then
    log "Installing dpc-ctl to $PREFIX/bin/dpc-ctl"
    install -m 0755 "$PROJECT_DIR/dpc-ctl" "$PREFIX/bin/dpc-ctl" 2>/dev/null \
        || { cp "$PROJECT_DIR/dpc-ctl" "$PREFIX/bin/dpc-ctl" && chmod +x "$PREFIX/bin/dpc-ctl"; }
else
    log "Skipping \$PREFIX/bin install (not in Termux or PREFIX unset)."
    log "To install manually: cp dpc-ctl \$PREFIX/bin/dpc-ctl && chmod +x \$PREFIX/bin/dpc-ctl"
fi

# ---------------------------------------------------------------------------
# 6. Ensure the rish (Shizuku shell) is installed (best-effort)
# ---------------------------------------------------------------------------
# setup-rish.sh finds the Shizuku app export in shared storage and finishes
# the whole rish install (copy to $PREFIX/bin, fix the launcher, set
# RISH_APPLICATION_ID in bash/fish). No manual export/edit/move steps needed.
if [ -n "${PREFIX:-}" ] && [ -f "$PROJECT_DIR/setup-rish.sh" ]; then
    log "Running setup-rish.sh to install the Shizuku shell (rish)..."
    "$PROJECT_DIR/setup-rish.sh" || warn "setup-rish.sh could not set up rish; the adb backend will be used instead."
else
    log "Skipping rish setup (not in Termux or setup-rish.sh missing)."
fi

check_device_backend

# Optional native GUI launcher; the Termux:GUI plugin and Python bindings are
# separate installs. Keep CLI setup working even when the GUI is unavailable.
if [ -n "${PREFIX:-}" ] && [ -d "$PREFIX/bin" ] && [ -f "$PROJECT_DIR/dpc-gui" ]; then
    install -m 0755 "$PROJECT_DIR/dpc-gui" "$PREFIX/bin/dpc-gui" \
        || warn "Could not install dpc-gui launcher; use ./dpc-gui from this folder."
    if ! python -c 'import termuxgui' >/dev/null 2>&1; then
        warn "For the optional native dashboard, run: pip install termuxgui"
        warn "Install the Termux:GUI Android plugin from the same source as Termux."
    fi
fi

log "Setup complete."
log "Next steps:"
log "  ./build.sh          # build out/custom-dpc.apk"
log "  (APK is copied to $SHARED_DIR/custom-dpc.apk when shared storage is available)"
log "  ./install.sh        # install the APK (needs adb or Shizuku — checked above)"
log "  ./dpc-ctl init      # create Work Profile + set profile owner"
log "  ./dpc-ctl status    # verify"
