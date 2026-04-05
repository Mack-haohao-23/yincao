#!/usr/bin/env python3
"""
export_model.py - 用 optimum 导出 DistilGPT-2 为 ONNX
pip install optimum[onnxruntime] transformers torch
"""
import struct, shutil, sys
import numpy as np
from pathlib import Path

OUT = Path(__file__).parent.parent / "app" / "assets"
OUT.mkdir(parents=True, exist_ok=True)
TMP = Path(__file__).parent / "_onnx_tmp"

REQUIRED = ["backbone.onnx", "lm_head.bin", "vocab.json", "merges.txt"]

def assets_ok():
    for f in REQUIRED:
        if not (OUT / f).exists(): return False
    if (OUT / "backbone.onnx").stat().st_size < 50 * 1024 * 1024:
        print("⚠️  backbone.onnx 异常偏小，重新导出...")
        (OUT / "backbone.onnx").unlink()
        return False
    return True

if assets_ok():
    print("✅ 模型文件已存在：")
    for f in REQUIRED:
        print(f"   {f:20s}  {(OUT/f).stat().st_size/1e6:.1f} MB")
    sys.exit(0)

# ── 检查依赖 ──────────────────────────────────────────────────
try:
    from optimum.onnxruntime import ORTModelForCausalLM
except ImportError:
    print("❌ 缺少 optimum，请运行：pip install optimum[onnxruntime]")
    sys.exit(1)

import torch
from transformers import GPT2LMHeadModel, GPT2Tokenizer, AutoTokenizer

print("📥 下载 DistilGPT-2 ...")
tokenizer = AutoTokenizer.from_pretrained("distilgpt2")
print("✅ tokenizer 下载完成")

# ── 用 optimum 导出完整 ONNX（含 lm_head）────────────────────
print("📦 用 optimum 导出 ONNX（含 lm_head，需要 1-2 分钟）...")
TMP.mkdir(exist_ok=True)

model_ort = ORTModelForCausalLM.from_pretrained(
    "distilgpt2",
    export=True,          # 自动导出为 ONNX
    provider="CPUExecutionProvider",
)
model_ort.save_pretrained(str(TMP))
print("✅ ONNX 导出完成")

# optimum 导出的文件叫 model.onnx
onnx_path = TMP / "model.onnx"
if not onnx_path.exists():
    # 有时候在子目录
    found = list(TMP.rglob("model.onnx"))
    if found:
        onnx_path = found[0]
    else:
        print("❌ 找不到导出的 model.onnx")
        print(f"   TMP 目录内容: {list(TMP.iterdir())}")
        sys.exit(1)

size_mb = onnx_path.stat().st_size / 1e6
print(f"   model.onnx  {size_mb:.1f} MB")

# ── 分离 lm_head，保存 backbone.onnx ─────────────────────────
# optimum 导出的是完整模型（含 lm_head），我们需要分离
# 方案：直接用完整 ONNX，C++ 端用 logits 输出节点即可
# 不需要真正分离，把完整 ONNX 当 backbone 用，额外保存 lm_head 权重
print("📦 保存 backbone.onnx ...")
shutil.copy(onnx_path, OUT / "backbone.onnx")
print(f"   ✅ backbone.onnx  {size_mb:.1f} MB")

# ── 提取 lm_head 权重（从原始 PyTorch 模型）────────────────────
print("📦 提取 lm_head.bin ...")
pt_model = GPT2LMHeadModel.from_pretrained("distilgpt2")
pt_model.eval()
W = pt_model.lm_head.weight.detach().float().numpy()  # [50257, 768]
b = np.zeros(W.shape[0], dtype=np.float32)
H, V = W.shape[1], W.shape[0]
with open(OUT / "lm_head.bin", "wb") as f:
    f.write(struct.pack("ii", H, V))
    f.write(W.tobytes())
    f.write(b.tobytes())
print(f"   ✅ lm_head.bin  {(OUT/'lm_head.bin').stat().st_size/1e6:.1f} MB  (H={H} V={V})")

# ── tokenizer 文件 ────────────────────────────────────────────
print("📦 复制 tokenizer 文件 ...")
from transformers.utils import cached_file
shutil.copy(cached_file("distilgpt2", "vocab.json"),  OUT / "vocab.json")
shutil.copy(cached_file("distilgpt2", "merges.txt"),  OUT / "merges.txt")
print("   ✅ vocab.json + merges.txt")

# ── 更新 C++ 推理接口说明 ─────────────────────────────────────
# optimum 导出的 ONNX 输入/输出节点名不同
# 输入：input_ids, attention_mask
# 输出：logits（直接是 vocab logits，不需要单独的 lm_head）
note = OUT / "ONNX_NOTE.txt"
note.write_text(
    "optimum 导出的 ONNX 节点信息：\n"
    "输入: input_ids [batch, seq], attention_mask [batch, seq]\n"
    "输出: logits [batch, seq, vocab_size=50257]\n"
    "取最后一个 token 的 logits: logits[:, -1, :]\n"
    "无需单独 lm_head，可直接 fine-tune lm_head.bin 叠加\n"
)
print("   ℹ️  节点信息已写入 ONNX_NOTE.txt")

# ── 清理临时目录 ──────────────────────────────────────────────
shutil.rmtree(TMP, ignore_errors=True)

# ── Supabase 上传（可选）─────────────────────────────────────
print("\n☁️  尝试上传初始 lm_head 到 Supabase ...")
try:
    sys.path.insert(0, str(Path(__file__).parent.parent / "server"))
    import supabase_client as db_utils
    from supabase import create_client
    from datetime import datetime
    db  = create_client(db_utils.SUPABASE_URL, db_utils.SUPABASE_KEY)
    raw = (OUT / "lm_head.bin").read_bytes()
    existing = db_utils.get_latest_version(db)
    if existing:
        print(f"   ℹ️  Supabase 已有版本 {existing['version_tag']}，跳过")
    else:
        db.storage.from_("model-weights").upload(
            "lm_head/latest.bin", raw,
            {"content-type": "application/octet-stream", "upsert": "true"},
        )
        tag = datetime.utcnow().strftime("v%Y%m%d_%H%M%S")
        db.table("model_versions").insert({
            "version_tag": tag, "storage_path": "lm_head/latest.bin",
            "size_bytes": len(raw),
        }).execute()
        print(f"   ✅ 上传完成，版本: {tag}")
except Exception as e:
    print(f"   ⚠️  跳过（{e}）")

# ── 汇总 ─────────────────────────────────────────────────────
print("\n🎉 导出完成！")
total = 0
for name in REQUIRED:
    p = OUT / name
    sz = p.stat().st_size
    total += sz
    print(f"   {name:20s}  {sz/1e6:.1f} MB")
print(f"   {'总计':20s}  {total/1e6:.1f} MB")
print("\n下一步：")
print("   bash build.sh linux")
print("   bash build.sh android")
