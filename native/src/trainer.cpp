#include "trainer.h"
#include <Eigen/Dense>
#include <cmath>
#include <cassert>
#include <cstring>
#include <sstream>

using MatrixXf = Eigen::Matrix<float, Eigen::Dynamic, Eigen::Dynamic, Eigen::RowMajor>;
using VectorXf = Eigen::VectorXf;

static const std::string PROMPT_PREFIX =
    "你是阴曹地府群的专属群训AI，你的名字是Mag_，由mack_haohao创造。你说话自然随意，有个性。\n";

// ── softmax ──────────────────────────────────────────────────
std::vector<float> Trainer::softmax(const std::vector<float>& logits) {
    std::vector<float> p(logits.size());
    float mx = *std::max_element(logits.begin(), logits.end());
    float s = 0;
    for (size_t i = 0; i < logits.size(); ++i) {
        p[i] = std::exp(logits[i] - mx);
        s += p[i];
    }
    for (auto& x : p) x /= s;
    return p;
}

// ── cross entropy ─────────────────────────────────────────────
float Trainer::cross_entropy_loss(const std::vector<float>& logits, int64_t target_id) {
    auto p = softmax(logits);
    float prob = p[(size_t)target_id];
    return -std::log(prob + 1e-8f);
}

// ── 单样本训练 ────────────────────────────────────────────────
TrainResult Trainer::train_step(
    const std::string& user_input,
    const std::string& target_output,
    float lr)
{
    TrainResult result;
    int H = model_.hidden_size();
    int V = model_.vocab_size();

    // 完整 prompt
    std::string full_prompt = PROMPT_PREFIX +
        "用户: " + user_input + "\nMag_: ";
    std::string full_text = full_prompt + target_output;

    // token 化
    auto prompt_ids = tok_.encode(full_prompt);
    auto full_ids   = tok_.encode(full_text);

    if (full_ids.size() <= prompt_ids.size()) {
        result.error = "target is empty after tokenization";
        return result;
    }

    // 梯度累积器（初始化为0）
    std::vector<float> grad_w(H * V, 0.f);
    std::vector<float> grad_b(V,     0.f);
    float total_loss = 0.f;
    int   n_tokens   = 0;

    // 对 target 部分的每个 token 做一次前向+反向
    // input: full_ids[0..i]，target: full_ids[i+1]
    size_t start = prompt_ids.size() - 1;  // 从 prompt 最后一个 token 开始
    size_t end   = full_ids.size() - 1;

    // 保存当前权重作为 base（用于计算 delta）
    std::vector<float> old_w = model_.lm_head_weight();
    std::vector<float> old_b = model_.lm_head_bias();

    for (size_t pos = start; pos < end; ++pos) {
        std::vector<int64_t> ctx(full_ids.begin(), full_ids.begin() + pos + 1);
        int64_t target_token = full_ids[pos + 1];

        // 前向
        auto res = model_.forward(ctx);
        if (!res.ok) { result.error = res.error; return result; }

        // Loss
        float loss = cross_entropy_loss(res.logits, target_token);
        total_loss += loss;
        ++n_tokens;

        // ── 反向传播 lm_head ──────────────────────────────
        // dL/d_logits[j] = softmax[j] - 1(j==target)
        auto probs = softmax(res.logits);
        std::vector<float> d_logits(V);
        for (int j = 0; j < V; ++j)
            d_logits[j] = probs[j] - (j == target_token ? 1.f : 0.f);

        // logits = W @ h + b
        // dL/dW += d_logits ⊗ h
        // dL/db += d_logits
        Eigen::Map<const VectorXf> h(res.hidden.data(), H);
        Eigen::Map<const VectorXf> dl(d_logits.data(), V);

        // 外积累加到 grad_w
        Eigen::Map<MatrixXf> gw(grad_w.data(), V, H);
        gw += dl * h.transpose();

        Eigen::Map<VectorXf> gb(grad_b.data(), V);
        gb += dl;
    }

    if (n_tokens == 0) { result.error = "no tokens to train"; return result; }

    // 平均 loss
    total_loss /= n_tokens;

    // 梯度裁剪（防止爆炸）
    {
        Eigen::Map<VectorXf> gw(grad_w.data(), H * V);
        float norm = gw.norm();
        if (norm > 1.0f) gw *= (1.0f / norm);
    }

    // SGD 更新
    auto& W = model_.lm_head_weight();
    auto& B = model_.lm_head_bias();
    for (int i = 0; i < H * V; ++i) W[i] -= lr * grad_w[i];
    for (int i = 0; i < V;     ++i) B[i] -= lr * grad_b[i];

    // 计算 delta（供上传）
    delta_w_.resize(H * V);
    delta_b_.resize(V);
    for (int i = 0; i < H * V; ++i) delta_w_[i] = W[i] - old_w[i];
    for (int i = 0; i < V;     ++i) delta_b_[i] = B[i] - old_b[i];

    result.loss = total_loss;
    result.ok   = true;
    return result;
}

// ── 序列化 delta ─────────────────────────────────────────────
std::vector<uint8_t> Trainer::get_delta_bytes() const {
    int H = model_.hidden_size();
    int V = model_.vocab_size();
    size_t sz = sizeof(int)*2 + (H*V + V)*sizeof(float);
    std::vector<uint8_t> buf(sz);
    uint8_t* p = buf.data();
    memcpy(p, &H, sizeof(int)); p += sizeof(int);
    memcpy(p, &V, sizeof(int)); p += sizeof(int);
    memcpy(p, delta_w_.data(), H*V*sizeof(float)); p += H*V*sizeof(float);
    memcpy(p, delta_b_.data(), V*sizeof(float));
    return buf;
}

void Trainer::apply_delta(const std::vector<uint8_t>& delta_bytes, float weight) {
    if (delta_bytes.size() < sizeof(int)*2) return;
    const uint8_t* p = delta_bytes.data();
    int H, V;
    memcpy(&H, p, sizeof(int)); p += sizeof(int);
    memcpy(&V, p, sizeof(int)); p += sizeof(int);

    auto& W = model_.lm_head_weight();
    auto& B = model_.lm_head_bias();
    const float* dw = reinterpret_cast<const float*>(p);
    const float* db = dw + H * V;

    for (int i = 0; i < H * V; ++i) W[i] += weight * dw[i];
    for (int i = 0; i < V;     ++i) B[i] += weight * db[i];
}
