#!/usr/bin/env bash
# build.sh — build the headless DevDPC APK with standalone CLI tools (no Gradle).
#
# Pipeline: aapt2 compile -> aapt2 link -> javac --release 17 -> d8 -> inject
# classes.dex -> zipalign -f 4 -> apksigner sign.
#
# Output: out/custom-dpc.apk
# Also copies the signed APK to Termux shared storage so it is visible from
# Android file managers (default: ~/storage/shared/Download/custom-dpc.apk).
# NOTE: ~/storage/Download is NOT shared storage — it is a Termux-private
# directory. The shared Download folder is ~/storage/shared/Download.
#
# Environment overrides:
#   DEV_DPC_HOME   Project root (default: directory containing this script)
#   DPC_SHARED_DIR Shared-storage drop folder (default: ~/storage/shared/Download)
set -euo pipefail

PROJECT_DIR="${DEV_DPC_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
RES_DIR="$PROJECT_DIR/res"
SRC_DIR="$PROJECT_DIR/src"
LIB_DIR="$PROJECT_DIR/lib"
MANIFEST="$PROJECT_DIR/AndroidManifest.xml"
OUT_DIR="$PROJECT_DIR/out"
BUILD_DIR="$PROJECT_DIR/build"
ANDROID_JAR="$LIB_DIR/android.jar"
APK="$OUT_DIR/custom-dpc.apk"
SHARED_DIR="${DPC_SHARED_DIR:-$HOME/storage/shared/Download}"

log()  { printf '[build] %s\n' "$*"; }
warn() { printf '[build] WARNING: %s\n' "$*" >&2; }
die()  { printf '[build] ERROR: %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# 0. Preflight
# ---------------------------------------------------------------------------
for tool in aapt2 javac d8 apksigner keytool; do
    command -v "$tool" >/dev/null 2>&1 || die "missing '$tool'. Run ./setup_env.sh (Termux) or install the toolchain."
done

# zipalign: use the binary if available, else the Python fallback.
if command -v zipalign >/dev/null 2>&1; then
    ZIPALIGN=(zipalign)
elif command -v python3 >/dev/null 2>&1; then
    log "zipalign binary not found; using Python fallback (scripts/zipalign.py)"
    ZIPALIGN=(python3 "$PROJECT_DIR/scripts/zipalign.py")
else
    die "zipalign not found and python3 unavailable for the zipalign fallback. Run ./setup_env.sh"
fi
[ -f "$ANDROID_JAR" ] || die "android.jar missing at $ANDROID_JAR. Run ./setup_env.sh first."
[ -f "$MANIFEST" ] || die "AndroidManifest.xml missing at $MANIFEST"

mkdir -p "$OUT_DIR" "$BUILD_DIR"
rm -rf "$BUILD_DIR"/* "$OUT_DIR"/*

# ---------------------------------------------------------------------------
# 1. Compile resources
# ---------------------------------------------------------------------------
log "aapt2 compile res/"
RES_ZIP="$BUILD_DIR/res.zip"
aapt2 compile --dir "$RES_DIR" -o "$RES_ZIP"

# ---------------------------------------------------------------------------
# 2. Link manifest + resources into a base APK
# ---------------------------------------------------------------------------
log "aapt2 link -> base.apk"
BASE_APK="$BUILD_DIR/base.apk"
aapt2 link \
    --manifest "$MANIFEST" \
    --min-sdk-version 26 \
    --target-sdk-version 34 \
    --no-version-vectors \
    --auto-add-overlay \
    -I "$ANDROID_JAR" \
    -R "$RES_ZIP" \
    -o "$BASE_APK"

# ---------------------------------------------------------------------------
# 3. Compile Java sources
# ---------------------------------------------------------------------------
log "javac --release 17"
CLASSES_DIR="$BUILD_DIR/classes"
mkdir -p "$CLASSES_DIR"
mapfile -t SOURCES < <(find "$SRC_DIR" -name '*.java' | sort)
[ "${#SOURCES[@]}" -gt 0 ] || die "no .java sources found under $SRC_DIR"
javac --release 17 -cp "$ANDROID_JAR" -d "$CLASSES_DIR" "${SOURCES[@]}"

# ---------------------------------------------------------------------------
# 4. Convert .class files to classes.dex
# ---------------------------------------------------------------------------
log "d8 -> classes.dex"
DEX_DIR="$BUILD_DIR/dex"
mkdir -p "$DEX_DIR"
d8 --lib "$ANDROID_JAR" --output "$DEX_DIR" "$CLASSES_DIR"/com/dev/customdpc/*.class
[ -f "$DEX_DIR/classes.dex" ] || die "d8 did not produce classes.dex"

# ---------------------------------------------------------------------------
# 5. Inject classes.dex into the linked APK
# ---------------------------------------------------------------------------
log "injecting classes.dex into APK"
zip -j -u "$BASE_APK" "$DEX_DIR/classes.dex"

# ---------------------------------------------------------------------------
# 6. Align (must happen before signing)
# ---------------------------------------------------------------------------
log "aligning (4-byte)"
UNALIGNED="$BUILD_DIR/custom-dpc-unaligned.apk"
"${ZIPALIGN[@]}" -f 4 "$BASE_APK" "$UNALIGNED"

# ---------------------------------------------------------------------------
# 7. Sign with a debug keystore (generated if absent)
# ---------------------------------------------------------------------------
KEYSTORE="$OUT_DIR/debug.keystore"
if [ ! -f "$KEYSTORE" ]; then
    log "generating debug keystore at $KEYSTORE"
    keytool -genkeypair -v \
        -keystore "$KEYSTORE" \
        -alias dpc \
        -keyalg RSA -keysize 2048 -validity 10000 \
        -storepass android -keypass android \
        -dname "CN=DevDPC, OU=Dev, O=Dev, L=Dev, ST=Dev, C=US"
fi

log "apksigner sign"
apksigner sign \
    --ks "$KEYSTORE" \
    --ks-key-alias dpc \
    --ks-pass pass:android \
    --key-pass pass:android \
    --out "$APK" \
    "$UNALIGNED"

log "verifying signature"
apksigner verify --verbose "$APK" | tail -n 1

log "built: $APK"

# ---------------------------------------------------------------------------
# 8. Copy the signed APK to Termux shared storage (best-effort)
# ---------------------------------------------------------------------------
# The copy is verified: success is only reported if the file actually exists
# in shared storage afterwards. Note ~/storage/shared/Download is the shared
# Download folder; ~/storage/Download is Termux-private and invisible to
# Android file managers.
if [ -z "${DPC_SHARED_DIR:-}" ] && [ ! -L "$HOME/storage/shared" ]; then
    warn "shared storage is not mounted at $HOME/storage/shared; APK remains at $APK"
    warn "grant storage access (run ./setup_env.sh) and re-run ./build.sh."
elif [ -d "$SHARED_DIR" ] && [ -w "$SHARED_DIR" ]; then
    if cp -f "$APK" "$SHARED_DIR/custom-dpc.apk" && cmp -s "$APK" "$SHARED_DIR/custom-dpc.apk"; then
        log "copied APK to shared storage: $SHARED_DIR/custom-dpc.apk ($(du -h "$SHARED_DIR/custom-dpc.apk" | cut -f1))"
    else
        warn "could not copy APK to $SHARED_DIR (write denied?); APK remains at $APK"
    fi
else
    warn "shared storage not mounted ($SHARED_DIR); skipping copy. APK is at $APK"
    warn "grant storage access (run ./setup_env.sh) and re-run ./build.sh to also drop the APK there."
fi
