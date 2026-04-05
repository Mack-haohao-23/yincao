import torch
from transformers import GPT2LMHeadModel, GPT2Tokenizer
import io
import gzip
import logging
import os

logger = logging.getLogger(__name__)

SYSTEM_PROMPT = (
    "你是「阴曹地府」群的专属聊天AI，名字叫阴曹。你的创造者是mack_haohao。"
    "你说话随意直接，有自己的个性，不装。\n"
)


class ModelManager:
    def __init__(self):
        self.model: GPT2LMHeadModel | None = None
        self.tokenizer: GPT2Tokenizer | None = None
        self.device = "cpu"
        self.base_weights_cache: bytes | None = None  # 用于计算梯度delta

    # ──────────────────────────────────────────
    # 加载
    # ──────────────────────────────────────────
    def load_from_pretrained(self):
        """首次启动：从 HuggingFace 下载 DistilGPT-2"""
        logger.info("从 HuggingFace 加载 DistilGPT-2 ...")
        self.tokenizer = GPT2Tokenizer.from_pretrained("distilgpt2")
        self.tokenizer.pad_token = self.tokenizer.eos_token
        self.model = GPT2LMHeadModel.from_pretrained("distilgpt2")
        self.model.to(self.device)
        self.model.eval()
        logger.info("模型加载完成")

    def load_from_bytes(self, weights_bytes: bytes):
        """从 Supabase 拉回的压缩权重加载"""
        if self.tokenizer is None:
            self.tokenizer = GPT2Tokenizer.from_pretrained("distilgpt2")
            self.tokenizer.pad_token = self.tokenizer.eos_token

        if self.model is None:
            self.model = GPT2LMHeadModel.from_pretrained("distilgpt2")

        buf = io.BytesIO(gzip.decompress(weights_bytes))
        state = torch.load(buf, map_location=self.device)
        self.model.load_state_dict(state)
        self.model.to(self.device)
        self.model.eval()
        self.base_weights_cache = weights_bytes
        logger.info("从 Supabase 权重加载完成")

    def load_from_file(self, path: str):
        """从本地缓存文件加载"""
        with open(path, "rb") as f:
            self.load_from_bytes(f.read())

    # ──────────────────────────────────────────
    # 推理
    # ──────────────────────────────────────────
    def generate(self, user_input: str, max_new_tokens: int = 256) -> str:
        assert self.model is not None, "模型未加载"
        prompt = f"{SYSTEM_PROMPT}用户: {user_input}\n阴曹: "
        input_ids = self.tokenizer.encode(prompt, return_tensors="pt").to(self.device)

        with torch.no_grad():
            out = self.model.generate(
                input_ids,
                max_new_tokens=max_new_tokens,
                temperature=0.85,
                top_p=0.92,
                do_sample=True,
                repetition_penalty=1.3,
                pad_token_id=self.tokenizer.eos_token_id,
                eos_token_id=self.tokenizer.eos_token_id,
            )

        new_tokens = out[0][input_ids.shape[1]:]
        text = self.tokenizer.decode(new_tokens, skip_special_tokens=True)
        # 只取第一句话避免跑偏
        for sep in ["\n用户:", "\n阴曹:", "\n\n"]:
            if sep in text:
                text = text.split(sep)[0]
        return text.strip()

    # ──────────────────────────────────────────
    # 本地训练（单样本反向传播）
    # ──────────────────────────────────────────
    def train_on_sample(
        self,
        user_input: str,
        target_output: str,
        lr: float = 2e-5,
        freeze_bottom_layers: int = 4,  # 冻结底部 n 层，省内存省时间
    ) -> float:
        assert self.model is not None, "模型未加载"

        # 冻结底部 transformer block
        for i, layer in enumerate(self.model.transformer.h):
            for p in layer.parameters():
                p.requires_grad = i >= freeze_bottom_layers

        self.model.train()
        optimizer = torch.optim.AdamW(
            filter(lambda p: p.requires_grad, self.model.parameters()), lr=lr
        )

        full_text = (
            f"{SYSTEM_PROMPT}用户: {user_input}\n阴曹: {target_output}"
        )
        enc = self.tokenizer(
            full_text,
            return_tensors="pt",
            truncation=True,
            max_length=512,
        ).to(self.device)

        labels = enc["input_ids"].clone()
        prompt_ids = self.tokenizer.encode(
            f"{SYSTEM_PROMPT}用户: {user_input}\n阴曹: "
        )
        labels[0, : len(prompt_ids)] = -100  # 只对回答部分算 loss

        outputs = self.model(**enc, labels=labels)
        loss = outputs.loss
        optimizer.zero_grad()
        loss.backward()
        torch.nn.utils.clip_grad_norm_(self.model.parameters(), 1.0)
        optimizer.step()

        self.model.eval()
        # 恢复所有层可训练
        for p in self.model.parameters():
            p.requires_grad = True

        return loss.item()

    # ──────────────────────────────────────────
    # 序列化
    # ──────────────────────────────────────────
    def get_weights_bytes(self) -> bytes:
        """完整权重 → gzip 压缩字节"""
        buf = io.BytesIO()
        torch.save(self.model.state_dict(), buf)
        return gzip.compress(buf.getvalue(), compresslevel=6)

    def get_gradient_delta(self) -> bytes | None:
        """相对于 base 的梯度 delta（float16 节省空间）"""
        if self.base_weights_cache is None:
            return None
        base_buf = io.BytesIO(gzip.decompress(self.base_weights_cache))
        base_state = torch.load(base_buf, map_location=self.device)
        cur_state = self.model.state_dict()
        delta = {k: (cur_state[k].float() - base_state[k].float()).half() for k in cur_state}
        buf = io.BytesIO()
        torch.save(delta, buf)
        return gzip.compress(buf.getvalue(), compresslevel=6)

    def apply_fedavg_delta(self, delta_bytes: bytes, weight: float = 1.0):
        """把服务端聚合后的 delta 叠加到当前权重"""
        buf = io.BytesIO(gzip.decompress(delta_bytes))
        delta = torch.load(buf, map_location=self.device)
        cur = self.model.state_dict()
        for k in cur:
            if k in delta:
                cur[k] = cur[k].float() + delta[k].float() * weight
        self.model.load_state_dict(cur)

    def is_loaded(self) -> bool:
        return self.model is not None
