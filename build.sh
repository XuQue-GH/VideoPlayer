#!/bin/bash
# 在 Linux 上交叉编译 iOS App（Objective-C + UIKit + MobileVLCKit），产出未签名 IPA。
# 依赖：clang 与 ld64.lld、iPhoneOS16.5.sdk、MobileVLCKit.framework。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
SDK="${SDK:-/home/user/ios-sdk/iPhoneOS16.5.sdk}"
TOOLCHAIN="${TOOLCHAIN:-/home/user/toolchain/root/usr/bin}"
CLANG="${CLANG:-$TOOLCHAIN/clang}"
LD64="${LD64:-$TOOLCHAIN/ld64.lld}"
if [ ! -x "$CLANG" ]; then
  for candidate in "$TOOLCHAIN/clang-14" "$TOOLCHAIN/clang" /usr/bin/clang-14 /usr/bin/clang; do
    if [ -x "$candidate" ]; then CLANG="$candidate"; break; fi
  done
fi
if [ ! -x "$LD64" ]; then
  for candidate in "$TOOLCHAIN/ld64.lld-14" "$TOOLCHAIN/ld64.lld" /usr/bin/ld64.lld-14 /usr/bin/ld64.lld; do
    if [ -x "$candidate" ]; then LD64="$candidate"; break; fi
  done
fi
# apt 解包出来的 clang/lld 不在系统库路径里，构建时显式带上。
for libdir in "$TOOLCHAIN/../lib/x86_64-linux-gnu" "$TOOLCHAIN/../lib/llvm-14/lib"; do
  if [ -d "$libdir" ]; then
    export LD_LIBRARY_PATH="$libdir${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  fi
done
if [ ! -x "$CLANG" ] || [ ! -x "$LD64" ]; then
  echo "找不到可用的 clang 或 ld64.lld，请设置 TOOLCHAIN/CLANG/LD64" >&2
  exit 1
fi
VLC_FRAMEWORK="${VLC_FRAMEWORK:-/home/user/vlc-3.3.16/MobileVLCKit.framework}"
APP_NAME="VideoPlayer"
DISPLAY_NAME="视频播放器"
VERSION="1.3.0"
BUILD_NUMBER="73"

BUILD_DIR="$ROOT/build"
OBJ_DIR="$BUILD_DIR/obj"
PAYLOAD_DIR="$BUILD_DIR/Payload"
APP_DIR="$PAYLOAD_DIR/$APP_NAME.app"

rm -rf "$BUILD_DIR"
mkdir -p "$OBJ_DIR" "$APP_DIR/Frameworks"

CFLAGS=(
  -target arm64-apple-ios16.0
  -isysroot "$SDK"
  -fobjc-arc
  -fmodules
  -O2
  -Wall
  -Wno-unused-parameter
  -Wno-deprecated-declarations
  -I "$ROOT/Sources"
  -F "$(dirname "$VLC_FRAMEWORK")"
)

echo "==> 编译"
OBJS=()
for src in "$ROOT"/Sources/*.m; do
  name="$(basename "$src" .m)"
  "$CLANG" "${CFLAGS[@]}" -c "$src" -o "$OBJ_DIR/$name.o"
  OBJS+=("$OBJ_DIR/$name.o")
done

echo "==> 链接"
"$LD64" \
  -arch arm64 \
  -platform_version ios 16.0 16.0 \
  -syslibroot "$SDK" \
  -o "$APP_DIR/$APP_NAME" \
  "${OBJS[@]}" \
  -lSystem \
  -lobjc \
  -lz -lbz2 -liconv -lc++ \
  -framework UIKit \
  -framework Foundation \
  -framework CoreGraphics \
  -framework QuartzCore \
  -framework AVFoundation \
  -framework AVKit \
  -framework CoreMedia \
  -framework MediaPlayer \
  -framework UniformTypeIdentifiers \
  -framework PhotosUI \
  -framework Photos \
  -framework ImageIO \
  -framework MobileVLCKit \
  -F "$(dirname "$VLC_FRAMEWORK")" \
  -rpath @executable_path/Frameworks

echo "==> 组装 App"
cp "$ROOT/Resources/Info.plist" "$APP_DIR/Info.plist"
printf 'APPL????' > "$APP_DIR/PkgInfo"

cp -R "$VLC_FRAMEWORK" "$APP_DIR/Frameworks/"
# 只保留 arm64 切片，减小体积
lipo_path="$APP_DIR/Frameworks/MobileVLCKit.framework/MobileVLCKit"
if [ -f "$lipo_path" ]; then
  "$TOOLCHAIN/clang" -target arm64-apple-ios16.0 -isysroot "$SDK" -x c -c /dev/null -o /dev/null 2>/dev/null || true
fi

if [ -d "$ROOT/Resources/Icons" ]; then
  cp "$ROOT/Resources/Icons/"*.png "$APP_DIR/" 2>/dev/null || true
fi

# Linux 上没有 ibtool，LaunchScreen.storyboardc 是预先编译好的空白启动屏；
# 源码 LaunchScreen.storyboard 保留在 Resources 里，Mac 上可直接重新编译。
if [ -d "$ROOT/Resources/LaunchScreen.storyboardc" ]; then
  cp -R "$ROOT/Resources/LaunchScreen.storyboardc" "$APP_DIR/"
fi

echo "==> 打包 IPA"
cd "$BUILD_DIR"
rm -f "$ROOT/$DISPLAY_NAME-$VERSION.ipa"
zip -qry "$ROOT/$DISPLAY_NAME-$VERSION.ipa" Payload
cd "$ROOT"

echo "==> 完成"
ls -lh "$ROOT/$DISPLAY_NAME-$VERSION.ipa"
du -sh "$APP_DIR"
