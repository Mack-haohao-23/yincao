#pragma once
#include <vector>
#include <string>
#include <cstdint>
#include "inference.h"
#include "tokenizer.h"

// ─────────────────────────────────────────────────────────────
// Trainer：只对 lm_head（最后一层 linear）做反向传播
//
// 为什么这样做：
//   backbone（transformer blocks）参数约 80M，训练代价极高
//   lm_head 只有 hidden(768) × vocab(50257) ≈ 38M float ≈ 150MB
//   但实际上我们只更新它，backbone 冻结推理即可
//   这样手机内存可控，训练一个样本 < 1 秒
// ─────────────────────────────────────────────────────────────

struct TrainResult {
    float loss   = 0.f;
    bool  ok     = false;
    std::string error;
};

class Trainer {
public:
    explicit Trainer(OrtInference& model, Tokenizer& tok)
        : model_(model), tok_(tok) {}

    // 单样本训练：input_text → target_text
    // 内部自动构建 prompt，只对 target 部分算 loss
    TrainResult train_step(
        const std::string& user_input,
        const std::string& target_output,
        float lr = 2e-5f
    );

    // 梯度 delta（相对于调用 train_step 前的权重）
    // 压缩格式：[int hidden][int vocab][float * h*v delta_w][float * v delta_b]
    std::vector<uint8_t> get_delta_bytes() const;

    // 把服务端聚合的 delta 应用到当前权重
    void apply_delta(const std::vector<uint8_t>& delta_bytes, float weight = 0.1f);

private:
    OrtInference& model_;
    Tokenizer&    tok_;

    std::vector<float> delta_w_;   // 上次训练产生的 delta
    std::vector<float> delta_b_;

    static float cross_entropy_loss(const std::vector<float>& logits, int64_t target_id);
    static std::vector<float> softmax(const std::vector<float>& logits);
};
