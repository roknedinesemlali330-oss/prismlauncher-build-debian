#!/usr/bin/env bash
# build-deb.sh - يبني حزمة deb من الكود المصدري لـ PrismLauncher-Cracked
# الاستعمال: ./build-deb.sh <مجلد المصدر> [الإصدار]
# مثال:      ./build-deb.sh ./src 12.0.0
set -euo pipefail

SRC="$(realpath "${1:?استعمل: $0 <مجلد المصدر> [الإصدار]}")"
VERSION="${2:-12.0.0}"
VERSION="${VERSION#v}"

PKG_NAME="prismlauncher-cracked"
ARCH="$(dpkg --print-architecture)"
OUT="$PWD"
STAGE="$OUT/pkgroot"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

rm -rf "$STAGE" "$SRC/build"

echo "==> [1/5] إعداد CMake"
cmake -S "$SRC" -B "$SRC/build" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX=/usr \
  -DLauncher_QT_VERSION_MAJOR=6

echo "==> [2/5] البناء"
cmake --build "$SRC/build" --parallel

echo "==> [3/5] التثبيت في مجلد مؤقت"
DESTDIR="$STAGE" cmake --install "$SRC/build"

echo "==> [4/5] توليد الاعتماديات تلقائيًا"
BIN="$STAGE/usr/bin/prismlauncher"
SHLIBS=""
if [ -x "$BIN" ]; then
  mkdir -p "$TMP/debian"
  printf 'Source: %s\n\nPackage: %s\n' "$PKG_NAME" "$PKG_NAME" > "$TMP/debian/control"
  SHLIBS="$(cd "$TMP" && dpkg-shlibdeps -O -e"$BIN" 2>/dev/null \
            | sed -n 's/^shlibs:Depends=//p' || true)"
else
  echo "تحذير: لم أجد $BIN، سأستعمل اعتماديات افتراضية"
fi
DEPENDS="${SHLIBS:+$SHLIBS, }default-jre-headless | java-runtime-headless, zlib1g, libgl1"

echo "==> [5/5] بناء حزمة deb"
mkdir -p "$STAGE/DEBIAN"
cat > "$STAGE/DEBIAN/control" <<EOF
Package: $PKG_NAME
Version: $VERSION
Section: games
Priority: optional
Architecture: $ARCH
Depends: $DEPENDS
Maintainer: CI <ci@localhost>
Description: Prism Launcher (cracked fork)
 Custom Minecraft launcher built from source.
EOF

DEB="${PKG_NAME}_${VERSION}_${ARCH}.deb"
dpkg-deb --build --root-owner-group "$STAGE" "$OUT/$DEB"

echo "تم بنجاح: $OUT/$DEB"
