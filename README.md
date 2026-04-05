# 🔥 阴曹地府 v2

> 群专属AI · 纯本地运行 · 无需 Python 服务器 · 三端原生
> 创造者：mack_haohao

## 架构

Flutter App → dart:ffi → C++ Native库
  ├── ONNX Runtime → backbone推理
  ├── Eigen → lm_head反向传播
  └── 自实现BPE → GPT-2 tokenizer
                    ↓
             Supabase（直连，无中间服务器）

## 第一步：导出模型（只做一次，需要Python）

cd scripts
pip install torch transformers onnx
python export_model.py

生成到 app/assets/：backbone.onnx, lm_head.bin, vocab.json, merges.txt
同时自动上传 lm_head.bin 到 Supabase。

## 第二步：初始化数据库

把 supabase/schema.sql 贴到 Supabase SQL Editor 执行。

## 第三步：构建

Linux:
  bash build.sh linux
  产物: dist/阴曹地府_linux/

Android APK:
  export ANDROID_NDK_HOME=/path/to/ndk
  bash build.sh android
  产物: dist/阴曹地府.apk

Windows（在Windows上运行）:
  cd native\build_windows
  cmake .. && cmake --build . --config Release
  cd ..\..\app && flutter build windows

## 使用方式

1. 打开App → 自动加载最新lm_head
2. 发消息 → 完全本地推理
3. 长按AI回复 → 编辑纠正 → 本地训练 → 上传delta
4. 右上角🔄 → 拉取云端聚合权重

## 内存占用

backbone推理 ~500MB + lm_head ~150MB + 训练梯度 ~300MB = ~950MB
远低于3GB限制。

by mack_haohao · 阴曹地府群专属
