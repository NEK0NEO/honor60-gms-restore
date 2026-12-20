#!/usr/bin/env bash
# Build script for Honor 60 GMS Restore (Linux x86_64 & ARM64)
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")" && pwd)"
PYTHON="${PYTHON:-python3}"
PAYLOAD_DIR=""
FROM_APK=""
EPHEMERAL_DEBUG=0
APK_NAME="Honor60GmsRestore-v1.2.0.apk"

while [ $# -gt 0 ]; do
  case "$1" in
    --payload) PAYLOAD_DIR="$2"; shift 2;;
    --from-apk) FROM_APK="$2"; shift 2;;
    --ephemeral-debug) EPHEMERAL_DEBUG=1; shift;;
    --out-name) APK_NAME="$2"; shift 2;;
    *) echo "Unknown argument: $1" >&2; exit 1;;
  esac
done

# Locate Android platform jar, d8, aapt, zipalign, apksigner
find_platform_jar() {
  for candidate in \
    "${ANDROID_PLATFORM_JAR:-}" \
    "${ANDROID_SDK_ROOT:-}/platforms/android-34/android.jar" \
    "${ANDROID_HOME:-}/platforms/android-34/android.jar" \
    "/opt/android-sdk-arm64/platforms/android-34/android.jar" \
    "${ANDROID_SDK_ROOT:-}/platforms/android-35/android.jar" \
    "${ANDROID_HOME:-}/platforms/android-35/android.jar" \
    "/opt/android-sdk-arm64/platforms/android-35/android.jar"; do
    if [ -n "$candidate" ] && [ -f "$candidate" ]; then
      echo "$candidate"
      return 0
    fi
  done
  return 1
}

find_sdk_jar() {
  jar_name="$1"
  for base in "${ANDROID_SDK_ROOT:-}" "${ANDROID_HOME:-}" "/opt/android-sdk-arm64"; do
    [ -n "$base" ] || continue
    for bt in "$base"/build-tools/36.* "$base"/build-tools/35.* "$base"/build-tools/34.*; do
      if [ -f "$bt/lib/$jar_name" ]; then
        echo "$bt/lib/$jar_name"
        return 0
      fi
    done
  done
  return 1
}

find_sdk_bin() {
  bin_name="$1"
  for base in "${ANDROID_SDK_ROOT:-}" "${ANDROID_HOME:-}"; do
    [ -n "$base" ] || continue
    for bt in "$base"/build-tools/36.* "$base"/build-tools/35.* "$base"/build-tools/34.*; do
      if [ -x "$bt/$bin_name" ] && "$bt/$bin_name" version >/dev/null 2>&1; then
        echo "$bt/$bin_name"
        return 0
      fi
    done
  done
  if command -v "$bin_name" >/dev/null 2>&1; then
    command -v "$bin_name"
    return 0
  fi
  return 1
}

PLATFORM_JAR="$(find_platform_jar)" || { echo "android.jar (API 34/35) not found; set ANDROID_SDK_ROOT or ANDROID_PLATFORM_JAR" >&2; exit 1; }
D8_JAR="$(find_sdk_jar d8.jar)" || { echo "d8.jar not found; set ANDROID_SDK_ROOT" >&2; exit 1; }
APKSIGNER_JAR="$(find_sdk_jar apksigner.jar || true)"
AAPT_BIN="$(find_sdk_bin aapt)" || { echo "aapt not found" >&2; exit 1; }
ZIPALIGN_BIN="$(command -v zipalign || true)"
if [ -z "$ZIPALIGN_BIN" ]; then
  for base in "${ANDROID_SDK_ROOT:-}" "${ANDROID_HOME:-}"; do
    [ -n "$base" ] || continue
    for bt in "$base"/build-tools/36.* "$base"/build-tools/35.* "$base"/build-tools/34.*; do
      if [ -x "$bt/zipalign" ]; then ZIPALIGN_BIN="$bt/zipalign"; break 2; fi
    done
  done
fi
[ -n "$ZIPALIGN_BIN" ] || { echo "zipalign not found" >&2; exit 1; }

JAVAC_BIN="${JAVAC_BIN:-$(command -v javac)}"
JAR_BIN="${JAR_BIN:-$(command -v jar)}"
JAVA_BIN="${JAVA_BIN:-$(command -v java)}"
KEYTOOL_BIN="${KEYTOOL_BIN:-$(command -v keytool)}"

echo "Using PLATFORM_JAR=$PLATFORM_JAR"
echo "Using D8_JAR=$D8_JAR"
echo "Using AAPT_BIN=$AAPT_BIN"
echo "Using ZIPALIGN_BIN=$ZIPALIGN_BIN"

BUILD="$PROJECT_ROOT/build"
OUT="$PROJECT_ROOT/out"
rm -rf "$BUILD/helper-classes" "$BUILD/helper-dex" "$BUILD/classes" "$BUILD/dex"
mkdir -p "$BUILD/helper-classes" "$BUILD/helper-dex" "$BUILD/classes" "$BUILD/dex" "$OUT"

# Step 1: Ensure verified payload assets exist
if [ -n "$FROM_APK" ]; then
  "$PYTHON" "$PROJECT_ROOT/extract-payload-from-apk.py" --apk "$FROM_APK" --assets "$PROJECT_ROOT/assets"
elif [ -n "$PAYLOAD_DIR" ]; then
  "$PYTHON" "$PROJECT_ROOT/pack-assets.py" --payload "$PAYLOAD_DIR"
elif [ -f "$PROJECT_ROOT/assets/payload.zip" ] && [ -f "$PROJECT_ROOT/assets/payload.sha256" ]; then
  "$PYTHON" - "$PROJECT_ROOT" <<'PY'
import hashlib, sys, zipfile
from pathlib import Path
root = Path(sys.argv[1])
expected = (root / 'config/expected-payload.sha256').read_text(encoding='utf-8')
actual = (root / 'assets/payload.sha256').read_text(encoding='utf-8').replace('\r\n', '\n')
if actual != expected:
    raise SystemExit('assets/payload.sha256 does not match config/expected-payload.sha256')
emap = {l.split('  ', 1)[1]: l.split('  ', 1)[0] for l in expected.splitlines() if l.strip()}
with zipfile.ZipFile(root / 'assets/payload.zip', 'r') as z:
    if set(z.namelist()) != set(emap):
        raise SystemExit('assets/payload.zip entries mismatch expected-payload.sha256')
    for k, want in emap.items():
        if hashlib.sha256(z.read(k)).hexdigest() != want:
            raise SystemExit(f'assets/payload.zip hash mismatch: {k}')
print(f'Verified existing assets/payload.zip ({len(emap)} files)')
PY
else
  "$PYTHON" "$PROJECT_ROOT/pack-assets.py" --payload "$PROJECT_ROOT/payload/system"
fi

# Step 2: Build control.jar from helper/RestorePolicy.java
"$JAVAC_BIN" -encoding UTF-8 -source 8 -target 8 -classpath "$PLATFORM_JAR" \
  -d "$BUILD/helper-classes" "$PROJECT_ROOT/helper/RestorePolicy.java"
"$JAVA_BIN" -cp "$D8_JAR" com.android.tools.r8.D8 --min-api 26 --lib "$PLATFORM_JAR" \
  --output "$BUILD/helper-dex" "$BUILD/helper-classes/RestorePolicy.class"
"$JAR_BIN" cf "$PROJECT_ROOT/assets/control.jar" -C "$BUILD/helper-dex" classes.dex

# Step 3: Generate AssetHashes.java
"$PYTHON" - "$PROJECT_ROOT" "$BUILD/AssetHashes.java" <<'PY'
import hashlib, sys
from pathlib import Path
root = Path(sys.argv[1])
out = Path(sys.argv[2])
lines = ['package io.github.nek0neo.honor60gms;', 'final class AssetHashes {']
for name, filename in [
    ('SCRIPT', 'restore.sh'),
    ('CONTROL', 'control.jar'),
    ('PAYLOAD', 'payload.zip'),
    ('SUMS', 'payload.sha256'),
]:
    digest = hashlib.sha256((root / 'assets' / filename).read_bytes()).hexdigest()
    lines.append(f'  static final String {name} = "{digest}";')
lines.append('}')
out.write_text('\n'.join(lines) + '\n', encoding='utf-8')
PY

# Step 4: Compile app Java -> DEX
"$JAVAC_BIN" -encoding UTF-8 -source 8 -target 8 -classpath "$PLATFORM_JAR" \
  -d "$BUILD/classes" "$BUILD/AssetHashes.java" \
  "$PROJECT_ROOT/src/io/github/nek0neo/honor60gms/MainActivity.java"
CLASS_FILES=()
while IFS= read -r -d '' f; do CLASS_FILES+=("$f"); done < <(find "$BUILD/classes" -name '*.class' -print0)
"$JAVA_BIN" -cp "$D8_JAR" com.android.tools.r8.D8 --min-api 26 --lib "$PLATFORM_JAR" \
  --output "$BUILD/dex" "${CLASS_FILES[@]}"

# Step 5: Package & zipalign APK
UNSIGNED="$BUILD/unsigned.apk"
ALIGNED="$BUILD/aligned.apk"
"$AAPT_BIN" package -f -M "$PROJECT_ROOT/AndroidManifest.xml" -S "$PROJECT_ROOT/res" \
  -A "$PROJECT_ROOT/assets" -I "$PLATFORM_JAR" -0 zip -F "$UNSIGNED"
(cd "$BUILD/dex" && "$AAPT_BIN" add "$UNSIGNED" classes.dex)
"$ZIPALIGN_BIN" -f 4 "$UNSIGNED" "$ALIGNED"

# Step 6: Sign APK
if [ -n "${KEYSTORE_PATH:-}" ]; then
  KS_FILE="$KEYSTORE_PATH"
  KS_ALIAS="${KEY_ALIAS:-release}"
  KS_PASS_ARG="env:KEYSTORE_PASS"
  KEY_PASS_ARG="env:KEY_PASS"
  export KEY_PASS="${KEY_PASS:-$KEYSTORE_PASS}"
elif [ "$EPHEMERAL_DEBUG" = 1 ]; then
  KS_FILE="$BUILD/ephemeral-debug.jks"
  KS_ALIAS="debug"
  export EPHEMERAL_PASS="debug-ephemeral-ci"
  rm -f "$KS_FILE"
  "$KEYTOOL_BIN" -genkeypair -keystore "$KS_FILE" -storepass:env EPHEMERAL_PASS \
    -keypass:env EPHEMERAL_PASS -alias "$KS_ALIAS" -keyalg RSA -keysize 2048 \
    -validity 365 -dname "CN=Honor60 GMS Restore CI Debug"
  KS_PASS_ARG="env:EPHEMERAL_PASS"
  KEY_PASS_ARG="env:EPHEMERAL_PASS"
else
  SIGNING="$PROJECT_ROOT/.signing"
  mkdir -p "$SIGNING"
  chmod 700 "$SIGNING"
  KS_FILE="$SIGNING/honor60-gms-restore.jks"
  PASS_FILE="$SIGNING/password.txt"
  KS_ALIAS="release"
  if [ ! -f "$KS_FILE" ]; then
    if [ -f "$PASS_FILE" ]; then
      echo "Signing password exists without keystore; inspect $SIGNING manually" >&2
      exit 1
    fi
    "$PYTHON" -c "import secrets; print(secrets.token_hex(24), end='')" > "$PASS_FILE"
    chmod 600 "$PASS_FILE"
    "$KEYTOOL_BIN" -genkeypair -keystore "$KS_FILE" -storepass:file "$PASS_FILE" \
      -keypass:file "$PASS_FILE" -alias "$KS_ALIAS" -keyalg RSA -keysize 2048 \
      -validity 10000 -dname "CN=Honor60 GMS Restore, O=NEK0NEO"
    chmod 600 "$KS_FILE"
    echo "Generated new local release keystore at $KS_FILE (keep .signing/ backed up securely!)"
  fi
  KS_PASS_ARG="file:$PASS_FILE"
  KEY_PASS_ARG=""
fi

OUT_APK="$OUT/$APK_NAME"
run_apksigner() {
  if [ -n "$APKSIGNER_JAR" ]; then
    "$JAVA_BIN" -jar "$APKSIGNER_JAR" "$@"
  else
    apksigner "$@"
  fi
}

SIGN_ARGS=(sign --ks "$KS_FILE" --ks-key-alias "$KS_ALIAS" --ks-pass "$KS_PASS_ARG")
if [ -n "$KEY_PASS_ARG" ]; then
  SIGN_ARGS+=(--key-pass "$KEY_PASS_ARG")
fi
SIGN_ARGS+=(--out "$OUT_APK" "$ALIGNED")

run_apksigner "${SIGN_ARGS[@]}"
run_apksigner verify --verbose "$OUT_APK"

(cd "$OUT" && sha256sum "$APK_NAME" > "$APK_NAME.sha256")
ls -lh "$OUT_APK" "$OUT/$APK_NAME.sha256"
cat "$OUT/$APK_NAME.sha256"
