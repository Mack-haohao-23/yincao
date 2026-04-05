#!/usr/bin/env python3
"""
首次运行：初始化 Supabase 数据库 + 上传初始模型
"""
import sys
import os

sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'server'))

from datetime import datetime
from supabase import create_client
from model_manager import ModelManager
import supabase_client as db_utils

SUPABASE_URL = "https://xjfeiscsepgjgihqwtwc.supabase.co"
SUPABASE_KEY = "sb_publishable_DpUBqJzHPEvjpxrKDwk3Cg_MaM_NyOG"


def setup():
    print("🔥 阴曹地府 Supabase 初始化")
    print("=" * 40)

    db = create_client(SUPABASE_URL, SUPABASE_KEY)

    # 检查 bucket
    try:
        buckets = db.storage.list_buckets()
        bucket_names = [b.name for b in buckets]
        if 'model-weights' not in bucket_names:
            db.storage.create_bucket('model-weights', options={'public': False})
            print("✅ 创建 Storage bucket: model-weights")
        else:
            print("✅ bucket 已存在")
    except Exception as e:
        print(f"⚠️  bucket 操作: {e}")

    # 检查是否已有模型
    existing = db_utils.get_latest_version(db)
    if existing:
        print(f"✅ 已有模型版本: {existing['version_tag']}")
        print("   跳过初始上传（如需重置请手动删除 Supabase 数据）")
        return

    # 下载并上传初始模型
    print("\n📥 下载 DistilGPT-2（约350MB，请耐心等待）...")
    model = ModelManager()
    model.load_from_pretrained()
    print("✅ 模型加载完成")

    print("📦 压缩模型权重...")
    weights = model.get_weights_bytes()
    print(f"   压缩后大小: {len(weights) / 1024 / 1024:.1f} MB")

    print("☁️  上传到 Supabase Storage ...")
    tag = datetime.utcnow().strftime("v%Y%m%d_%H%M%S")
    row = db_utils.upload_weights(db, weights, tag)
    print(f"✅ 初始模型上传完成！版本: {tag}")
    print(f"   ID: {row['id']}")

    print("\n🎉 初始化完成！现在可以运行服务器了：")
    print("   cd server && python main.py")


if __name__ == "__main__":
    setup()
