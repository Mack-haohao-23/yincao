"""
联邦平均（FedAvg）
收集所有用户上传的梯度 delta，按均值叠加到全局模型上，然后推送新版本。
"""
import io
import gzip
import logging
import torch
from datetime import datetime

from model_manager import ModelManager
import supabase_client as db_utils

logger = logging.getLogger(__name__)


def run_fedavg(model: ModelManager, db) -> str | None:
    """
    返回新版本 tag，如果没有足够梯度则返回 None
    """
    latest = db_utils.get_latest_version(db)
    if not latest:
        logger.warning("没有找到当前版本，跳过 FedAvg")
        return None

    base_version = latest["version_tag"]
    pending = db_utils.get_pending_gradients(db, base_version)

    if len(pending) < 1:
        logger.info("没有待聚合的梯度，跳过")
        return None

    logger.info(f"开始聚合 {len(pending)} 个梯度 delta ...")

    # 下载并反序列化所有 delta
    deltas = []
    for grad_row in pending:
        try:
            raw = db.storage.from_(db_utils.BUCKET).download(grad_row["storage_path"])
            buf = io.BytesIO(gzip.decompress(raw))
            delta = torch.load(buf, map_location="cpu")
            deltas.append(delta)
        except Exception as e:
            logger.error(f"下载梯度失败 {grad_row['id']}: {e}")

    if not deltas:
        return None

    # FedAvg：取均值
    avg_delta = {}
    for key in deltas[0]:
        stacked = torch.stack([d[key].float() for d in deltas])
        avg_delta[key] = stacked.mean(dim=0)

    # 把均值 delta 序列化回 bytes 再应用
    avg_buf = io.BytesIO()
    torch.save(avg_delta, avg_buf)
    avg_bytes = gzip.compress(avg_buf.getvalue())

    model.apply_fedavg_delta(avg_bytes, weight=0.1)  # 小步长防止震荡

    # 保存新版本
    new_tag = datetime.utcnow().strftime("v%Y%m%d_%H%M%S")
    new_weights = model.get_weights_bytes()
    row = db_utils.upload_weights(db, new_weights, new_tag)

    # 更新贡献者数量
    new_count = db_utils.get_contributor_count(db, base_version) + len(deltas)
    db.table("model_versions").update({"contributor_count": new_count}).eq(
        "version_tag", new_tag
    ).execute()

    # 标记已应用
    db_utils.mark_gradients_applied(db, [g["id"] for g in pending])

    logger.info(f"FedAvg 完成，新版本: {new_tag}，贡献者: {new_count}")
    return new_tag
