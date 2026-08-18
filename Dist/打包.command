#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="${0:A:h}"
PROJECT_ROOT="${SCRIPT_DIR:h}"
PROJECT_FILE="$PROJECT_ROOT/XcodeTaskLauncher.xcodeproj"
SCHEME="XcodeTaskLauncher"
DERIVED_DATA="$PROJECT_ROOT/.build/ReleaseDerivedData"
BUILT_APP="$DERIVED_DATA/Build/Products/Release/XcodeTaskLauncher.app"

OUTPUT_APP="$SCRIPT_DIR/XcodeTaskLauncher.app"
OUTPUT_ZIP="$SCRIPT_DIR/XcodeTaskLauncher-macOS-arm64.zip"
OUTPUT_DMG="$SCRIPT_DIR/XcodeTaskLauncher-macOS-arm64.dmg"

PAUSE_ON_EXIT=1
if [[ "${1:-}" == "--no-pause" ]]; then
    PAUSE_ON_EXIT=0
fi

STAGING_DIR=""
NEW_APP="$SCRIPT_DIR/.XcodeTaskLauncher.app.$$"
NEW_ZIP="$SCRIPT_DIR/.XcodeTaskLauncher-macOS-arm64.zip.$$"
NEW_DMG="$SCRIPT_DIR/.XcodeTaskLauncher-macOS-arm64.dmg.$$"
COMPLETED=0

cleanup_path() {
    local target="$1"
    local allowed_prefix="$2"
    if [[ -n "$target" && "$target" == "$allowed_prefix"* && -e "$target" ]]; then
        /bin/rm -rf -- "$target"
    fi
}

on_exit() {
    local exit_code=$?
    trap - EXIT

    if [[ -n "$STAGING_DIR" ]]; then
        cleanup_path "$STAGING_DIR" "${TMPDIR%/}/XcodeTaskLauncher-package."
    fi
    cleanup_path "$NEW_APP" "$SCRIPT_DIR/.XcodeTaskLauncher.app."
    cleanup_path "$NEW_ZIP" "$SCRIPT_DIR/.XcodeTaskLauncher-macOS-arm64.zip."
    cleanup_path "$NEW_DMG" "$SCRIPT_DIR/.XcodeTaskLauncher-macOS-arm64.dmg."

    echo
    if (( exit_code == 0 && COMPLETED == 1 )); then
        echo "打包完成。"
    else
        echo "打包失败，请查看上方错误信息。"
    fi

    if (( PAUSE_ON_EXIT == 1 )) && [[ -t 0 ]]; then
        echo "按任意键关闭窗口..."
        read -k 1 || true
        echo
    fi

    exit "$exit_code"
}

trap on_exit EXIT

echo "========================================"
echo "XcodeTaskLauncher Release 打包"
echo "========================================"
echo "工程目录: $PROJECT_ROOT"
echo

if [[ ! -d "$PROJECT_FILE" ]]; then
    echo "找不到工程: $PROJECT_FILE" >&2
    exit 1
fi

echo "[1/5] 构建 arm64 Release 应用..."
/usr/bin/xcodebuild \
    -project "$PROJECT_FILE" \
    -scheme "$SCHEME" \
    -configuration Release \
    -destination "generic/platform=macOS" \
    -derivedDataPath "$DERIVED_DATA" \
    ARCHS=arm64 \
    ONLY_ACTIVE_ARCH=YES \
    CODE_SIGN_IDENTITY=- \
    build

if [[ ! -d "$BUILT_APP" ]]; then
    echo "Release 构建完成，但找不到应用: $BUILT_APP" >&2
    exit 1
fi

echo
echo "[2/5] 校验应用版本、架构和签名..."
/usr/bin/codesign --verify --deep --strict --verbose=2 "$BUILT_APP"
/usr/bin/file "$BUILT_APP/Contents/MacOS/XcodeTaskLauncher"

VERSION=$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$BUILT_APP/Contents/Info.plist")
BUILD_NUMBER=$(/usr/bin/plutil -extract CFBundleVersion raw "$BUILT_APP/Contents/Info.plist")
echo "版本: $VERSION ($BUILD_NUMBER)"

STAGING_DIR=$(/usr/bin/mktemp -d "${TMPDIR%/}/XcodeTaskLauncher-package.XXXXXX")
/bin/mkdir "$STAGING_DIR/dmg-root"
/usr/bin/ditto "$BUILT_APP" "$STAGING_DIR/dmg-root/XcodeTaskLauncher.app"
/bin/ln -s /Applications "$STAGING_DIR/dmg-root/Applications"

echo
echo "[3/5] 生成 ZIP..."
/usr/bin/ditto \
    -c -k --sequesterRsrc --keepParent \
    "$BUILT_APP" \
    "$STAGING_DIR/XcodeTaskLauncher-macOS-arm64.zip"
/usr/bin/unzip -t "$STAGING_DIR/XcodeTaskLauncher-macOS-arm64.zip"

echo
echo "[4/5] 生成 DMG..."
/usr/bin/hdiutil create \
    -volname "Xcode 项目启动器 $VERSION" \
    -srcfolder "$STAGING_DIR/dmg-root" \
    -ov \
    -format UDZO \
    "$STAGING_DIR/XcodeTaskLauncher-macOS-arm64.dmg"
/usr/bin/hdiutil verify "$STAGING_DIR/XcodeTaskLauncher-macOS-arm64.dmg"

echo
echo "[5/5] 更新 Dist 发布物..."
/usr/bin/ditto "$BUILT_APP" "$NEW_APP"
/bin/cp "$STAGING_DIR/XcodeTaskLauncher-macOS-arm64.zip" "$NEW_ZIP"
/bin/cp "$STAGING_DIR/XcodeTaskLauncher-macOS-arm64.dmg" "$NEW_DMG"

/usr/bin/codesign --verify --deep --strict --verbose=2 "$NEW_APP"
/usr/bin/unzip -t "$NEW_ZIP" >/dev/null
/usr/bin/hdiutil verify "$NEW_DMG" >/dev/null

/bin/mv -f "$NEW_ZIP" "$OUTPUT_ZIP"
/bin/mv -f "$NEW_DMG" "$OUTPUT_DMG"
cleanup_path "$OUTPUT_APP" "$SCRIPT_DIR/XcodeTaskLauncher.app"
/bin/mv "$NEW_APP" "$OUTPUT_APP"

echo
echo "发布物:"
echo "  $OUTPUT_APP"
echo "  $OUTPUT_ZIP"
echo "  $OUTPUT_DMG"
echo
echo "SHA-256:"
/usr/bin/shasum -a 256 "$OUTPUT_ZIP" "$OUTPUT_DMG"

COMPLETED=1
