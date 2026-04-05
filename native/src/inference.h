#pragma once
#include <string>
#include <vector>
#include <memory>
#include <cstdint>

// ONNX Runtime 前向声明
namespace Ort { class Session; class Env; class SessionOptions; }

struct InferenceResult {
    std::vector<float> logits;   // [vocab_size]
    std::vector<float> hidden;   // [hidden_size]  最后一层隐状态（用于训练）
    bool ok = false;
    std::string error;
};

class OrtInference {
public:
    OrtInference();
    ~OrtInference();

    // 加载 backbone.onnx（DistilGPT-2 去掉 lm_head 的部分）
    bool load_backbone(const std::string& model_path);

    // 加载 lm_head 权重（独立存储，可更新）
    bool load_lm_head(const std::string& weight_path);

    // 单步推理：给定 input_ids 返回下一个 token 的 logits
    InferenceResult forward(const std::vector<int64_t>& input_ids);

    // 生成文本（greedy + sampling）
    std::string generate(
        const std::vector<int64_t>& prompt_ids,
        int max_new_tokens = 200,
        float temperature  = 0.85f,
        float top_p        = 0.92f,
        int64_t eos_id     = 50256
    );

    bool is_loaded() const;

    // lm_head 权重（[hidden_size, vocab_size]）供 Trainer 访问
    std::vector<float>& lm_head_weight() { return lm_head_w_; }
    std::vector<float>& lm_head_bias()   { return lm_head_b_; }
    int hidden_size()  const { return hidden_size_; }
    int vocab_size()   const { return vocab_size_; }

    // 保存 lm_head 权重到文件
    bool save_lm_head(const std::string& path) const;

private:
    std::unique_ptr<Ort::Env>            env_;
    std::unique_ptr<Ort::Session>        session_;

    std::vector<float> lm_head_w_;  // [hidden * vocab]
    std::vector<float> lm_head_b_;  // [vocab]
    int hidden_size_ = 768;
    int vocab_size_  = 50257;

    // lm_head（Eigen）
    std::vector<float> apply_lm_head(const std::vector<float>& hidden_last) const;
    std::vector<float> apply_lm_head_delta(const std::vector<float>& base_logits) const;
};
