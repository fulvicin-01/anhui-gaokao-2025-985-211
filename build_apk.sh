#!/usr/bin/env bash
set -euo pipefail

SDK=/opt/android-sdk
BUILD_TOOLS="$SDK/build-tools/35.0.0"
PLATFORM="$SDK/platforms/android-35/android.jar"

ROOT=/home/antigravity/anhui-gaokao-2025
ANDROID_DIR="$ROOT/android"
BUILD_DIR="$ROOT/build"
DIST_DIR="$ROOT/dist"

rm -rf "$BUILD_DIR" "$DIST_DIR"
mkdir -p "$BUILD_DIR/gen" "$BUILD_DIR/obj" "$BUILD_DIR/dex" "$DIST_DIR" "$ANDROID_DIR/res/mipmap-hdpi"

# Generate a simple crisp PNG launcher icon (blue graduation-style badge)
python3 - <<'PY'
import struct, zlib
from pathlib import Path

def make_png(w, h, fn):
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        for x in range(w):
            r, g, b, a = fn(x, y, w, h)
            raw.extend((r, g, b, a))
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")

def icon_px(x, y, w, h):
    cx, cy = w / 2, h / 2
    dx, dy = abs(x - cx), abs(y - cy)
    # Rounded square blue background
    rad = w * 0.22
    lim = w * 0.46
    in_box = (dx <= lim - rad and dy <= lim) or (dy <= lim - rad and dx <= lim) or ((dx - (lim - rad))**2 + (dy - (lim - rad))**2 <= rad**2)
    if not in_box:
        return (0, 0, 0, 0)
    # Subtle gradient blue
    t = y / h
    r = int(29 + t * 14)
    g = int(78 + t * 62)
    b = int(216 + t * 20)
    # White geometric "A" / bar-chart motif in center
    nx, ny = (x - cx) / w, (y - cy) / h
    bar1 = (-0.24 <= nx <= -0.12) and (0.02 <= ny <= 0.24)
    bar2 = (-0.06 <= nx <= 0.06) and (-0.12 <= ny <= 0.24)
    bar3 = (0.12 <= nx <= 0.24) and (-0.24 <= ny <= 0.24)
    if bar1 or bar2 or bar3:
        return (255, 255, 255, 255)
    return (r, g, b, 255)

Path("/home/antigravity/anhui-gaokao-2025/android/res/mipmap-hdpi/ic_launcher.png").write_bytes(make_png(96, 96, icon_px))
PY

# 1. Compile resources
"$BUILD_TOOLS/aapt2" compile --dir "$ANDROID_DIR/res" -o "$BUILD_DIR/res.zip"

# 2. Link resources + assets + manifest
"$BUILD_TOOLS/aapt2" link \
  -o "$BUILD_DIR/unsigned.apk" \
  -I "$PLATFORM" \
  --manifest "$ANDROID_DIR/AndroidManifest.xml" \
  -A "$ANDROID_DIR/assets" \
  --java "$BUILD_DIR/gen" \
  "$BUILD_DIR/res.zip"

# 3. Compile Java sources
javac --release 11 \
  -classpath "$PLATFORM" \
  -d "$BUILD_DIR/obj" \
  "$BUILD_DIR/gen/com/anhuigaokao/scores2025/R.java" \
  "$ANDROID_DIR/src/com/anhuigaokao/scores2025/MainActivity.java"

# 4. Convert .class to classes.dex
"$BUILD_TOOLS/d8" \
  --output "$BUILD_DIR/dex" \
  --lib "$PLATFORM" \
  $(find "$BUILD_DIR/obj" -name "*.class")

# 5. Add classes.dex into unsigned.apk
python3 - <<'PY'
import zipfile
with zipfile.ZipFile("/home/antigravity/anhui-gaokao-2025/build/unsigned.apk", "a", compression=zipfile.ZIP_DEFLATED) as zf:
    zf.write("/home/antigravity/anhui-gaokao-2025/build/dex/classes.dex", "classes.dex")
PY

# 6. Align APK
"$BUILD_TOOLS/zipalign" -f -p 4 "$BUILD_DIR/unsigned.apk" "$BUILD_DIR/aligned.apk"

# 7. Create signing keystore (if not present) and sign APK
KEYSTORE="$BUILD_DIR/release.keystore"
keytool -genkeypair -v \
  -keystore "$KEYSTORE" \
  -storepass anhui2025 \
  -keypass anhui2025 \
  -alias release \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -dname "CN=AnhuiGaokao2025, OU=App, O=AnhuiGaokao, L=Hefei, ST=Anhui, C=CN"

APK_OUT="$DIST_DIR/anhui-2025-985-211-physics.apk"
"$BUILD_TOOLS/apksigner" sign \
  --ks "$KEYSTORE" \
  --ks-key-alias release \
  --ks-pass pass:anhui2025 \
  --key-pass pass:anhui2025 \
  --out "$APK_OUT" \
  "$BUILD_DIR/aligned.apk"

# 8. Verify APK signature
"$BUILD_TOOLS/apksigner" verify --verbose "$APK_OUT"
ls -lh "$APK_OUT"
