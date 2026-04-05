import os
import io
import logging
from supabase import create_client, Client

logger = logging.getLogger(__name__)

SUPABASE_URL = "https://xjfeiscsepgjgihqwtwc.supabase.co"
SUPABASE_KEY = "sb_publishable_DpUBqJzHPEvjpxrKDwk3Cg_MaM_NyOG"
BUCKET = "model-weights"


def get_client() -> Client:
    return create_client(SUPABASE_URL, SUPABASE_KEY)


# ──────────────────────────────────────────
# 模型版本
# ──────────────────────────────────────────

def get_latest_version(db: Client) -> dict | None:
    res = (
        db.table("model_versions")
        .select("*")
        .order("created_at", desc=True)
        .limit(1)
        .execute()
    )
    return res.data[0] if res.data else None


def download_weights(db: Client, storage_path: str) -> bytes:
    data = db.storage.from_(BUCKET).download(storage_path)
    return data


def upload_weights(db: Client, weights_bytes: bytes, version_tag: str) -> dict:
    path = f"weights/{version_tag}.bin"
    db.storage.from_(BUCKET).upload(
        path,
        weights_bytes,
        {"content-type": "application/octet-stream", "upsert": "true"},
    )
    row = (
        db.table("model_versions")
        .insert(
            {
                "version_tag": version_tag,
                "storage_path": path,
                "size_bytes": len(weights_bytes),
            }
        )
        .execute()
    )
    return row.data[0]


# ──────────────────────────────────────────
# 训练样本
# ──────────────────────────────────────────

def save_training_sample(
    db: Client, user_id: str, input_text: str, corrected_output: str, base_version: str
):
    db.table("training_samples").insert(
        {
            "user_id": user_id,
            "input_text": input_text,
            "corrected_output": corrected_output,
            "base_version": base_version,
        }
    ).execute()


def get_pending_samples(db: Client, base_version: str, limit: int = 50) -> list[dict]:
    res = (
        db.table("training_samples")
        .select("*")
        .eq("base_version", base_version)
        .eq("applied", False)
        .limit(limit)
        .execute()
    )
    return res.data


# ──────────────────────────────────────────
# 梯度上传 & 联邦平均
# ──────────────────────────────────────────

def upload_gradient(
    db: Client, user_id: str, delta_bytes: bytes, base_version: str
):
    path = f"gradients/{base_version}/{user_id}.bin"
    db.storage.from_(BUCKET).upload(
        path,
        delta_bytes,
        {"content-type": "application/octet-stream", "upsert": "true"},
    )
    db.table("gradient_uploads").insert(
        {
            "user_id": user_id,
            "storage_path": path,
            "base_version": base_version,
            "size_bytes": len(delta_bytes),
        }
    ).execute()


def get_pending_gradients(db: Client, base_version: str) -> list[dict]:
    res = (
        db.table("gradient_uploads")
        .select("*")
        .eq("base_version", base_version)
        .eq("applied", False)
        .execute()
    )
    return res.data


def mark_gradients_applied(db: Client, ids: list[str]):
    db.table("gradient_uploads").update({"applied": True}).in_("id", ids).execute()


def get_contributor_count(db: Client, version_tag: str) -> int:
    res = (
        db.table("model_versions")
        .select("contributor_count")
        .eq("version_tag", version_tag)
        .execute()
    )
    return res.data[0]["contributor_count"] if res.data else 0
