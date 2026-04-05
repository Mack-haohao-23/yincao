cmake_minimum_required(VERSION 3.18)
project(yincao_native CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# ── 平台检测 ─────────────────────────────────
if(ANDROID)
    set(ORT_PLATFORM "android")
    set(ORT_ABI ${ANDROID_ABI})   # arm64-v8a / x86_64
elseif(WIN32)
    set(ORT_PLATFORM "win")
    set(ORT_ABI "x64")
elseif(UNIX AND NOT APPLE)
    set(ORT_PLATFORM "linux")
    set(ORT_ABI "x64")
endif()

set(ORT_VERSION "1.17.3")

# ── 下载 ONNX Runtime 预编译包 ────────────────
include(FetchContent)

if(ANDROID)
    FetchContent_Declare(onnxruntime
        URL "https://repo1.maven.org/maven2/com/microsoft/onnxruntime/onnxruntime-android/${ORT_VERSION}/onnxruntime-android-${ORT_VERSION}.aar"
        DOWNLOAD_EXTRACT_TIMESTAMP TRUE
    )
elseif(WIN32)
    FetchContent_Declare(onnxruntime
        URL "https://github.com/microsoft/onnxruntime/releases/download/v${ORT_VERSION}/onnxruntime-win-x64-${ORT_VERSION}.zip"
        DOWNLOAD_EXTRACT_TIMESTAMP TRUE
    )
else()
    FetchContent_Declare(onnxruntime
        URL "https://github.com/microsoft/onnxruntime/releases/download/v${ORT_VERSION}/onnxruntime-linux-x64-${ORT_VERSION}.tgz"
        DOWNLOAD_EXTRACT_TIMESTAMP TRUE
    )
endif()
FetchContent_MakeAvailable(onnxruntime)

# ── Eigen（仅用于最后一层训练的矩阵运算）────────
FetchContent_Declare(eigen
    GIT_REPOSITORY https://gitlab.com/libeigen/eigen.git
    GIT_TAG 3.4.0
    GIT_SHALLOW TRUE
)
FetchContent_MakeAvailable(eigen)

# ── 源文件 ──────────────────────────────────
add_library(yincao_native SHARED
    src/tokenizer.cpp
    src/inference.cpp
    src/trainer.cpp
    src/bridge.cpp
)

# ── 头文件路径 ──────────────────────────────
if(WIN32)
    target_include_directories(yincao_native PRIVATE
        ${onnxruntime_SOURCE_DIR}/include
        ${eigen_SOURCE_DIR}
    )
    target_link_libraries(yincao_native PRIVATE
        ${onnxruntime_SOURCE_DIR}/lib/onnxruntime.lib
    )
elseif(ANDROID)
    target_include_directories(yincao_native PRIVATE
        ${eigen_SOURCE_DIR}
    )
    # Android AAR 里的 .so 由 Gradle 自动链接
else() # Linux
    target_include_directories(yincao_native PRIVATE
        ${onnxruntime_SOURCE_DIR}/include
        ${eigen_SOURCE_DIR}
    )
    target_link_libraries(yincao_native PRIVATE
        ${onnxruntime_SOURCE_DIR}/lib/libonnxruntime.so
    )
    set_target_properties(yincao_native PROPERTIES
        INSTALL_RPATH "$ORIGIN"
        BUILD_WITH_INSTALL_RPATH TRUE
    )
endif()

# ── 编译优化 ────────────────────────────────
if(CMAKE_BUILD_TYPE STREQUAL "Release")
    target_compile_options(yincao_native PRIVATE -O3)
    if(ANDROID)
        target_compile_options(yincao_native PRIVATE -march=armv8-a+fp16)
    endif()
endif()

# 复制产物到 Flutter 项目
if(NOT ANDROID)
    add_custom_command(TARGET yincao_native POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy
            $<TARGET_FILE:yincao_native>
            ${CMAKE_SOURCE_DIR}/../app/native_libs/$<TARGET_FILE_NAME:yincao_native>
        COMMENT "复制 native 库到 Flutter"
    )
endif()
