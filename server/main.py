"""
阴曹地府 - 本地模型服务器
Flutter App 通过 HTTP 与此通信
"""
import os
import uuid
import logging
import asyncio
from contextlib import asynccontextmanager
from datetime import datetime
from pathlib import Path

from fastapi import FastAPI, HTTPException, BackgroundTasks
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel

from model_manager import ModelManager
import supabase_client as db_utils
import federated

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
logger = logging.getLogger(__name__)

# ── 状态 ────────────────────────────────────
model = ModelManager()
db = db_utils.get_client()
CACHE_PATH = Path(os.path.expanduser("~/.yincao/model_cache.bin"))
CACHE_PATH.parent.mkdir(parents=True, exist_ok=True)

current_version: str = "init"
FEDAVG_INTERVAL = 300  # 每 5 分钟聚合一次


# ── 启动 ─────────────────────────────────────
async def startup():
    global current_version
    logger.info("🔥 阴曹地府启动中 ...")

    # 1. 尝试从 Supabase 拉最新模型
    try:
        latest = db_utils.get_latest_version(db)
        if latest:
            logger.info(f"找到云端版本: {latest['version_tag']}")
            weights = db_utils.download_weights(db, latest["storage_path"])
            model.load_from_bytes(weights)
            CACHE_PATH.write_bytes(weights)
            current_version = latest["version_tag"]
            logger.info("云端模型加载完成 ✓")
            return
    except Exception as e:
        logger.warning(f"拉取云端模型失败: {e}")

    # 2. 本地缓存
    if CACHE_PATH.exists():
        try:
            model.load_from_file(str(CACHE_PATH))
            logger.info("从本地缓存加载 ✓")
            return
        except Exception as e:
            logger.warning(f"缓存加载失败: {e}")

    # 3. 首次：下载 DistilGPT-2 并上传到 Supabase
    logger.info("首次运行，下载 DistilGPT-2 ...")
    model.load_from_pretrained()
    weights = model.get_weights_bytes()
    CACHE_PATH.write_bytes(weights)

    try:
        tag = datetime.utcnow().strftime("v%Y%m%d_%H%M%S")
        db_utils.upload_weights(db, weights, tag)
        current_version = tag
        logger.info(f"初始模型已上传到 Supabase: {tag}")
    except Exception as e:
        logger.warning(f"上传初始模型失败: {e}")
        current_version = "local"


async def fedavg_loop():
    """后台定期执行联邦平均"""
    global current_version
    await asyncio.sleep(60)  # 启动 1 分钟后开始
    while True:
        try:
            new_ver = federated.run_fedavg(model, db)
            if new_ver:
                current_version = new_ver
                # 更新本地缓存
                CACHE_PATH.write_bytes(model.get_weights_bytes())
        except Exception as e:
            logger.error(f"FedAvg 出错: {e}")
        await asyncio.sleep(FEDAVG_INTERVAL)


@asynccontextmanager
async def lifespan(app: FastAPI):
    await startup()
    task = asyncio.create_task(fedavg_loop())
    yield
    task.cancel()


app = FastAPI(title="阴曹地府 模型服务", lifespan=lifespan)
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)


# ── Schemas ───────────────────────────────────
class ChatRequest(BaseModel):
    user_input: str
    user_id: str = "anonymous"


class ChatResponse(BaseModel):
    reply: str
    version: str


class TrainRequest(BaseModel):
    user_input: str
    corrected_output: str
    user_id: str = "anonymous"


class TrainResponse(BaseModel):
    loss: float
    message: str


class StatusResponse(BaseModel):
    loaded: bool
    version: str
    device: str


# ── Endpoints ────────────────────────────────
@app.get("/status", response_model=StatusResponse)
async def status():
    return StatusResponse(
        loaded=model.is_loaded(),
        version=current_version,
        device=model.device,
    )


@app.post("/chat", response_model=ChatResponse)
async def chat(req: ChatRequest):
    if not model.is_loaded():
        raise HTTPException(503, "模型还没加载好，稍等")
    reply = model.generate(req.user_input)
    return ChatResponse(reply=reply, version=current_version)


@app.post("/train", response_model=TrainResponse)
async def train(req: TrainRequest, bg: BackgroundTasks):
    if not model.is_loaded():
        raise HTTPException(503, "模型未加载")

    # 本地反向传播
    loss = model.train_on_sample(req.user_input, req.corrected_output)

    # 后台：上传训练样本 + 梯度 delta 到 Supabase
    bg.add_task(
        _upload_contribution,
        req.user_id,
        req.user_input,
        req.corrected_output,
    )

    return TrainResponse(
        loss=round(loss, 4),
        message=f"训练完成，loss={loss:.4f}，已提交到群模型",
    )


async def _upload_contribution(user_id: str, input_text: str, corrected_output: str):
    try:
        db_utils.save_training_sample(db, user_id, input_text, corrected_output, current_version)
        delta = model.get_gradient_delta()
        if delta:
            db_utils.upload_gradient(db, user_id, delta, current_version)
        # 更新本地缓存
        CACHE_PATH.write_bytes(model.get_weights_bytes())
    except Exception as e:
        logger.error(f"上传贡献失败: {e}")


@app.post("/sync")
async def sync_from_cloud():
    """手动触发从云端同步最新模型"""
    global current_version
    try:
        latest = db_utils.get_latest_version(db)
        if not latest:
            return {"message": "云端暂无模型"}
        if latest["version_tag"] == current_version:
            return {"message": "已是最新版本", "version": current_version}
        weights = db_utils.download_weights(db, latest["storage_path"])
        model.load_from_bytes(weights)
        CACHE_PATH.write_bytes(weights)
        current_version = latest["version_tag"]
        return {"message": "同步完成", "version": current_version}
    except Exception as e:
        raise HTTPException(500, str(e))


if __name__ == "__main__":
    import uvicorn
    uvicorn.run("main:app", host="127.0.0.1", port=8765, reload=False)
