#!/usr/bin/env bash
# ============================================================
# 在 Linux 上交叉编译 Windows .exe
# 依赖：sudo apt install mingw-w64 cmake ninja-build
# ============================================================
set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
NATIVE="$ROOT/native"
APP="$ROOT/app"
DIST="$ROOT/dist"
ORT_VER="1.17.3"
ORT_WIN_URL="https://github.com/microsoft/onnxruntime/releases/download/v${ORT_VER}/onnxruntime-win-x64-${ORT_VER}.zip"

mkdir -p "$DIST" "$ROOT/deps/ort_win"

# ── 下载 Windows 版 ONNX Runtime ──────────────────────────────
ORT_ZIP="$ROOT/deps/ort_win.zip"
if [ ! -f "$ROOT/deps/ort_win/include/onnxruntime_cxx_api.h" ]; then
    echo ">>> 下载 ONNX Runtime Windows 预编译包..."
    wget -q --show-progress "$ORT_WIN_URL" -O "$ORT_ZIP"
    unzip -q "$ORT_ZIP" -d "$ROOT/deps/ort_win_tmp"
    mv "$ROOT/deps/ort_win_tmp"/onnxruntime-win-x64-*/* "$ROOT/deps/ort_win/"
    rm -rf "$ROOT/deps/ort_win_tmp" "$ORT_ZIP"
    echo "✅ ONNX Runtime Windows 已下载"
fi

# ── 下载 Eigen ────────────────────────────────────────────────
EIGEN_DIR="$ROOT/deps/eigen"
if [ ! -d "$EIGEN_DIR" ]; then
    echo ">>> 下载 Eigen..."
    mkdir -p "$EIGEN_DIR"
    wget -q --show-progress "https://gitlab.com/libeigen/eigen/-/archive/3.4.0/eigen-3.4.0.tar.gz" -O /tmp/eigen.tgz
    tar -xzf /tmp/eigen.tgz -C "$EIGEN_DIR" --strip-components=1
    echo "✅ Eigen 已下载"
fi

# ── 交叉编译 C++ native 库 ────────────────────────────────────
echo ">>> 交叉编译 Windows native DLL..."
BUILD_DIR="$NATIVE/build_windows_cross"
mkdir -p "$BUILD_DIR"

cat > "$BUILD_DIR/toolchain.cmake" << 'TOOLCHAIN'
set(CMAKE_SYSTEM_NAME Windows)
set(CMAKE_C_COMPILER   x86_64-w64-mingw32-gcc)
set(CMAKE_CXX_COMPILER x86_64-w64-mingw32-g++)
set(CMAKE_RC_COMPILER  x86_64-w64-mingw32-windres)
set(CMAKE_FIND_ROOT_PATH /usr/x86_64-w64-mingw32)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
TOOLCHAIN

cmake -S "$NATIVE" -B "$BUILD_DIR" \
    -DCMAKE_TOOLCHAIN_FILE="$BUILD_DIR/toolchain.cmake" \
    -DCMAKE_BUILD_TYPE=Release \
    -DORT_INCLUDE_DIR="$ROOT/deps/ort_win/include" \
    -DORT_LIB="$ROOT/deps/ort_win/lib/onnxruntime.lib" \
    -DEIGEN_DIR="$EIGEN_DIR" \
    -G Ninja

cmake --build "$BUILD_DIR" -j$(nproc)

mkdir -p "$DIST/阴曹地府_windows"
cp "$BUILD_DIR/yincao_native.dll" "$DIST/阴曹地府_windows/"
cp "$ROOT/deps/ort_win/lib/onnxruntime.dll" "$DIST/阴曹地府_windows/"
echo "✅ Windows DLL 已生成：$DIST/阴曹地府_windows/"

# ── Flutter Windows App（用 wine 或跳过）───────────────────────
echo ""
echo ">>> Flutter Windows 构建"
echo "⚠️  Flutter Windows 需要在 Windows 或 WSL2 + Windows Flutter 上构建"
echo "   推荐方案：把整个 yincao/ 目录复制到 Windows，运行："
echo "   flutter pub get && flutter build windows --release"
echo "   然后把 dist/阴曹地府_windows/*.dll 复制到 build/windows/x64/runner/Release/"
echo ""
echo "   或者使用 GitHub Actions 自动打包（见 .github/workflows/build.yml）"

# ── 生成 GitHub Actions workflow ─────────────────────────────
mkdir -p "$ROOT/.github/workflows"
cat > "$ROOT/.github/workflows/build.yml" << 'YAML'
name: 构建全平台

on:
  push:
    branches: [main]
  workflow_dispatch:

jobs:
  build-linux:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: subosito/flutter-action@v2
        with: { flutter-version: '3.22.0' }
      - name: 安装依赖
        run: sudo apt-get install -y ninja-build cmake g++
      - name: 构建
        run: bash build.sh linux
      - uses: actions/upload-artifact@v4
        with:
          name: 阴曹地府_linux
          path: dist/阴曹地府_linux/

  build-windows:
    runs-on: windows-latest
    steps:
      - uses: actions/checkout@v4
      - uses: subosito/flutter-action@v2
        with: { flutter-version: '3.22.0' }
      - name: 安装 cmake
        run: choco install cmake ninja
      - name: 构建
        shell: bash
        run: bash build.sh windows
      - uses: actions/upload-artifact@v4
        with:
          name: 阴曹地府_windows
          path: app/build/windows/x64/runner/Release/

  build-android:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with: { java-version: '17', distribution: 'temurin' }
      - uses: subosito/flutter-action@v2
        with: { flutter-version: '3.22.0' }
      - name: 安装 NDK
        run: |
          echo "y" | $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager "ndk;26.1.10909125"
          echo "ANDROID_NDK_HOME=$ANDROID_HOME/ndk/26.1.10909125" >> $GITHUB_ENV
      - name: 安装依赖
        run: sudo apt-get install -y ninja-build cmake
      - name: 构建
        run: bash build.sh android
      - uses: actions/upload-artifact@v4
        with:
          name: 阴曹地府_apk
          path: dist/阴曹地府.apk
YAML

echo "✅ GitHub Actions workflow 已生成：.github/workflows/build.yml"
echo "   把项目推到 GitHub，自动打包三端！"
