#!/usr/bin/env bash
# build-deb.sh - يبني حزمة deb من الكود المصدري لـ PrismLauncher-Cracked
# الاستعمال: ./build-deb.sh <مجلد المصدر> [الإصدار]
# إذا كان QT_ROOT_DIR معرّفًا (من install-qt-action) يُستعمل Qt منه ويُضمَّن في الحزمة.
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

QT_ROOT="${QT_ROOT_DIR:-}"
CMAKE_EXTRA=()
if [ -n "$QT_ROOT" ]; then
  echo "==> استعمال Qt من: $QT_ROOT"
  CMAKE_EXTRA+=("-DCMAKE_PREFIX_PATH=$QT_ROOT")
fi

rm -rf "$STAGE" "$SRC/build"

echo "==> [1/6] إعداد CMake"
cmake -S "$SRC" -B "$SRC/build" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX=/usr \
  -DLauncher_QT_VERSION_MAJOR=6 \
  "${CMAKE_EXTRA[@]}"

echo "==> [2/6] البناء"
cmake --build "$SRC/build" --parallel

echo "==> [3/6] التثبيت في مجلد مؤقت"
DESTDIR="$STAGE" cmake --install "$SRC/build"
BIN="$STAGE/usr/bin/prismlauncher"
[ -x "$BIN" ] || { echo "خطأ: لم أجد $BIN"; exit 1; }

echo "==> [4/6] توليد الاعتماديات"
SHLIBS=""
if [ -z "$QT_ROOT" ]; then
  mkdir -p "$TMP/debian"
  printf 'Source: %s\n\nPackage: %s\n' "$PKG_NAME" "$PKG_NAME" > "$TMP/debian/control"
  SHLIBS="$(cd "$TMP" && dpkg-shlibdeps -O -e"$BIN" 2>/dev/null \
            | sed -n 's/^shlibs:Depends=//p' || true)"
fi
DEPENDS="default-jre-headless | java-runtime-headless, zlib1g, libgl1, libegl1, libglx0, \
libxkbcommon0, libxkbcommon-x11-0, libfontconfig1, libfreetype6, libdbus-1-3, \
libxcb-cursor0, libxcb-icccm4, libxcb-image0, libxcb-keysyms1, libxcb-render-util0, \
libxcb-xinerama0, libxcb-xkb1, libarchive13t64 | libarchive13, libqrencode4"
[ -n "$SHLIBS" ] && DEPENDS="$SHLIBS, $DEPENDS"

if [ -n "$QT_ROOT" ]; then
  echo "==> [5/6] تضمين مكتبات Qt داخل الحزمة"
  command -v patchelf >/dev/null || { echo "patchelf مطلوب"; exit 1; }
  QTDEST="$STAGE/usr/lib/$PKG_NAME"
  mkdir -p "$QTDEST/lib" "$QTDEST/plugins"

  # كل مكتبة مرتبطة وموجودة داخل مجلد Qt
  ldd "$BIN" | awk '/=>/ {print $3}' | grep -F "$QT_ROOT" | sort -u | while read -r lib; do
    cp -L "$lib" "$QTDEST/lib/"
  done

  # الإضافات (plugins) الضرورية
  for p in platforms imageformats iconengines tls xcbglintegrations egldeviceintegrations \
           platformthemes wayland-decoration-client wayland-graphics-integration-client \
           wayland-shell-integration; do
    [ -d "$QT_ROOT/plugins/$p" ] && cp -rL "$QT_ROOT/plugins/$p" "$QTDEST/plugins/"
  done

  # مكتبات الإضافات نفسها قد تعتمد على مكتبات Qt إضافية
  find "$QTDEST/plugins" -name '*.so' | while read -r so; do
    ldd "$so" 2>/dev/null | awk '/=>/ {print $3}' | grep -F "$QT_ROOT" | sort -u | while read -r lib; do
      [ -e "$QTDEST/lib/$(basename "$lib")" ] || cp -L "$lib" "$QTDEST/lib/"
    done
    patchelf --set-rpath '$ORIGIN/../../lib' "$so" || true
  done
  find "$QTDEST/lib" -name '*.so*' -type f -exec patchelf --set-rpath '$ORIGIN' {} \; || true

  patchelf --set-rpath "/usr/lib/$PKG_NAME/lib" "$BIN"

  # qt.conf بجانب الملف التنفيذي ليجد Qt الإضافات
  cat > "$STAGE/usr/bin/qt.conf" <<QTCONF
[Paths]
Prefix = /usr/lib/$PKG_NAME
Plugins = plugins
QTCONF
else
  echo "==> [5/6] تخطي تضمين Qt (يُستعمل Qt النظام)"
fi

echo "==> [6/6] بناء حزمة deb"
mkdir -p "$STAGE/DEBIAN"
cat > "$STAGE/DEBIAN/control" <<CTRL
Package: $PKG_NAME
Version: $VERSION
Section: games
Priority: optional
Architecture: $ARCH
Depends: $DEPENDS
Maintainer: CI <ci@localhost>
Description: Prism Launcher (cracked fork)
 Custom Minecraft launcher built from source.
CTRL

DEB="${PKG_NAME}_${VERSION}_${ARCH}.deb"
dpkg-deb --build --root-owner-group "$STAGE" "$OUT/$DEB"
echo "تم بنجاح: $OUT/$DEB"
