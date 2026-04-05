#!/usr/bin/env bash
# ============================================================
# 阴曹地府 构建脚本
# 使用前先运行：python scripts/export_model.py
# ============================================================
set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
NATIVE="$ROOT/native"
APP="$ROOT/app"
DIST="$ROOT/dist"
ASSETS="$APP/assets"
mkdir -p "$DIST" "$APP/native_libs"

# ── 检查 assets ──────────────────────────────────────────────
check_assets() {
    local missing=0
    for f in backbone.onnx lm_head.bin vocab.json merges.txt; do
        if [ ! -f "$ASSETS/$f" ]; then
            echo "❌ 缺少 assets/$f"
            missing=1
        fi
    done
    if [ $missing -eq 1 ]; then
        echo ""
        echo "请先运行：cd scripts && pip install torch transformers onnx && python export_model.py"
        exit 1
    fi
    echo "✅ assets 齐全"
    du -sh "$ASSETS"/*.onnx "$ASSETS"/*.bin 2>/dev/null | awk '{print "   "$2"\t"$1}'
}

# ── Linux ────────────────────────────────────────────────────
build_linux() {
    echo ">>> 构建 Linux native 库"
    mkdir -p "$NATIVE/build_linux"
    cmake -S "$NATIVE" -B "$NATIVE/build_linux" \
        -DCMAKE_BUILD_TYPE=Release -G Ninja
    cmake --build "$NATIVE/build_linux" -j$(nproc)
    cp "$NATIVE/build_linux/libyincao_native.so" "$APP/native_libs/"

    echo ">>> 构建 Flutter Linux"
    cd "$APP" && flutter pub get
    flutter build linux --release
    mkdir -p "$DIST/阴曹地府_linux"
    cp -r build/linux/x64/release/bundle/. "$DIST/阴曹地府_linux/"
    cp "$APP/native_libs/libyincao_native.so" "$DIST/阴曹地府_linux/"
    echo "✅ 产物：$DIST/阴曹地府_linux/"
}

# ── Android ──────────────────────────────────────────────────
build_android() {
    [ -z "$ANDROID_NDK_HOME" ] && echo "❌ 请设置 ANDROID_NDK_HOME" && exit 1
    echo ">>> 构建 Android native 库 (arm64-v8a)"
    mkdir -p "$NATIVE/build_android"
    cmake -S "$NATIVE" -B "$NATIVE/build_android" \
        -DCMAKE_BUILD_TYPE=Release \
        -DANDROID=ON -DANDROID_ABI=arm64-v8a \
        -DANDROID_PLATFORM=android-26 \
        -DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK_HOME/build/cmake/android.toolchain.cmake" \
        -G Ninja
    cmake --build "$NATIVE/build_android" -j$(nproc)
    mkdir -p "$APP/android/app/src/main/jniLibs/arm64-v8a"
    cp "$NATIVE/build_android/libyincao_native.so" \
       "$APP/android/app/src/main/jniLibs/arm64-v8a/"

    echo ">>> 构建 Flutter APK"
    cd "$APP" && flutter pub get
    flutter build apk --release --split-per-abi
    cp build/app/outputs/flutter-apk/app-arm64-v8a-release.apk \
       "$DIST/阴曹地府.apk"
    echo "✅ 产物：$DIST/阴曹地府.apk"
    echo "⚠️  注意：APK 含模型文件较大（~400MB），建议直接侧载安装"
}

# ── Windows（在 Windows 上运行）─────────────────────────────
build_windows() {
    echo ">>> 构建 Windows"
    mkdir -p "$NATIVE/build_windows"
    cmake -S "$NATIVE" -B "$NATIVE/build_windows" -DCMAKE_BUILD_TYPE=Release
    cmake --build "$NATIVE/build_windows" --config Release
    cd "$APP" && flutter pub get
    flutter build windows --release
    echo "✅ 产物：app/build/windows/x64/runner/Release/"
}

# ── 入口 ─────────────────────────────────────────────────────
case "$1" in
    export)
        cd "$ROOT/scripts"
        pip install torch transformers onnx --quiet
        python export_model.py
        ;;
    linux)
        check_assets
        build_linux
        ;;
    android)
        check_assets
        build_android
        ;;
    windows)
        check_assets
        build_windows
        ;;
    all)
        cd "$ROOT/scripts" && python export_model.py
        build_linux
        build_android
        ;;
    *)
        echo "用法: bash build.sh [export|linux|android|windows|all]"
        echo ""
        echo "  export   首次运行，下载模型并打包到 assets（需要 Python）"
        echo "  linux    构建 Linux 版"
        echo "  android  构建 APK（需要 Android NDK）"
        echo "  windows  构建 Windows（在 Windows 上运行）"
        echo "  all      export + linux + android"
        ;;
esac
