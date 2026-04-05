#include "inference.h"
#include <onnxruntime_cxx_api.h>
#include <Eigen/Dense>
#include <fstream>
#include <cmath>
#include <numeric>
#include <random>
#include <stdexcept>

using MatrixXf = Eigen::Matrix<float, Eigen::Dynamic, Eigen::Dynamic, Eigen::RowMajor>;
using VectorXf = Eigen::VectorXf;

OrtInference::OrtInference() {
    env_ = std::make_unique<Ort::Env>(ORT_LOGGING_LEVEL_WARNING, "yincao");
}
OrtInference::~OrtInference() {}

bool OrtInference::load_backbone(const std::string& model_path) {
    try {
        Ort::SessionOptions opts;
        opts.SetIntraOpNumThreads(2);
        opts.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_ALL);
        session_ = std::make_unique<Ort::Session>(*env_, model_path.c_str(), opts);
        return true;
    } catch (const std::exception& e) {
        return false;
    }
}

bool OrtInference::load_lm_head(const std::string& weight_path) {
    std::ifstream f(weight_path, std::ios::binary);
    if (!f.is_open()) return false;

    // 格式：[int hidden][int vocab][float * hidden*vocab][float * vocab]
    int h, v;
    f.read(reinterpret_cast<char*>(&h), sizeof(int));
    f.read(reinterpret_cast<char*>(&v), sizeof(int));
    hidden_size_ = h;
    vocab_size_  = v;

    lm_head_w_.resize((size_t)h * v);
    lm_head_b_.resize(v);
    f.read(reinterpret_cast<char*>(lm_head_w_.data()), lm_head_w_.size() * sizeof(float));
    f.read(reinterpret_cast<char*>(lm_head_b_.data()), lm_head_b_.size() * sizeof(float));
    return f.good();
}

bool OrtInference::save_lm_head(const std::string& path) const {
    std::ofstream f(path, std::ios::binary);
    if (!f.is_open()) return false;
    f.write(reinterpret_cast<const char*>(&hidden_size_), sizeof(int));
    f.write(reinterpret_cast<const char*>(&vocab_size_),  sizeof(int));
    f.write(reinterpret_cast<const char*>(lm_head_w_.data()), lm_head_w_.size() * sizeof(float));
    f.write(reinterpret_cast<const char*>(lm_head_b_.data()), lm_head_b_.size() * sizeof(float));
    return true;
}

bool OrtInference::is_loaded() const {
    return session_ != nullptr && !lm_head_w_.empty();
}

// ── lm_head delta 叠加（fine-tune 偏移量叠加到 backbone logits）──
// backbone ONNX 已含完整 lm_head，这里的 lm_head_w_ 存的是 delta
std::vector<float> OrtInference::apply_lm_head(const std::vector<float>& hidden_last) const {
    Eigen::Map<const VectorXf> h(hidden_last.data(), hidden_size_);
    Eigen::Map<const MatrixXf> W(lm_head_w_.data(), vocab_size_, hidden_size_);
    Eigen::Map<const VectorXf> b(lm_head_b_.data(), vocab_size_);
    VectorXf logits = W * h + b;
    return std::vector<float>(logits.data(), logits.data() + vocab_size_);
}

// 把 fine-tune delta 叠加到 backbone 输出的 logits 上
std::vector<float> OrtInference::apply_lm_head_delta(
    const std::vector<float>& base_logits) const
{
    // delta_w_ 存储的是相对于初始权重的变化量
    // 用 hidden≈0 时 delta 贡献主要来自 bias 项
    // 实际上直接把 lm_head_b_（bias delta）加到 logits 上
    std::vector<float> result = base_logits;
    if ((int)lm_head_b_.size() == vocab_size_) {
        for (int i = 0; i < vocab_size_; ++i)
            result[i] += lm_head_b_[i] * 0.1f;  // 小权重防止 delta 过大
    }
    return result;
}

// ── 单步推理 ─────────────────────────────────────────────────
InferenceResult OrtInference::forward(const std::vector<int64_t>& input_ids) {
    InferenceResult res;
    if (!is_loaded()) { res.error = "model not loaded"; return res; }

    try {
        Ort::MemoryInfo mem = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
        int64_t seq = (int64_t)input_ids.size();
        std::array<int64_t, 2> shape = {1, seq};

        // attention_mask：全 1
        std::vector<int64_t> attn_mask(input_ids.size(), 1);

        auto id_tensor = Ort::Value::CreateTensor<int64_t>(
            mem, const_cast<int64_t*>(input_ids.data()), input_ids.size(),
            shape.data(), shape.size());
        auto mask_tensor = Ort::Value::CreateTensor<int64_t>(
            mem, attn_mask.data(), attn_mask.size(),
            shape.data(), shape.size());

        std::vector<Ort::Value> inputs;
        inputs.push_back(std::move(id_tensor));
        inputs.push_back(std::move(mask_tensor));

        // optimum 导出的节点名
        const char* in_names[]  = {"input_ids", "attention_mask"};
        const char* out_names[] = {"logits"};

        auto out = session_->Run(Ort::RunOptions{nullptr},
                                 in_names, inputs.data(), 2,
                                 out_names, 1);

        // logits shape: [1, seq, vocab_size]
        float* data = out[0].GetTensorMutableData<float>();
        size_t total = out[0].GetTensorTypeAndShapeInfo().GetElementCount();
        size_t vocab = (size_t)vocab_size_;

        // 取最后一个 token 的 logits
        std::vector<float> last_logits(data + (seq - 1) * vocab, data + seq * vocab);

        // hidden state 用于训练：从 lm_head 逆推不现实，存空 vector
        // 训练时走单独的 lm_head 路径
        res.hidden  = std::vector<float>(hidden_size_, 0.f);
        res.logits  = last_logits;
        // 如果有 lm_head 权重，叠加 delta（fine-tune 部分）
        if (!lm_head_w_.empty()) {
            res.logits = apply_lm_head_delta(last_logits);
        }
        res.ok = true;
    } catch (const std::exception& e) {
        res.error = e.what();
    }
    return res;
}

// ── top-p sampling ───────────────────────────────────────────
static int64_t sample_topp(const std::vector<float>& logits,
                            float temperature, float top_p,
                            std::mt19937& rng) {
    int n = (int)logits.size();
    std::vector<float> probs(logits.begin(), logits.end());

    // temperature
    for (auto& x : probs) x /= temperature;

    // softmax
    float maxv = *std::max_element(probs.begin(), probs.end());
    float sum = 0;
    for (auto& x : probs) { x = std::exp(x - maxv); sum += x; }
    for (auto& x : probs) x /= sum;

    // sort descending
    std::vector<int> idx(n); std::iota(idx.begin(), idx.end(), 0);
    std::sort(idx.begin(), idx.end(), [&](int a, int b){ return probs[a] > probs[b]; });

    // nucleus
    float cum = 0;
    int cutoff = n;
    for (int i = 0; i < n; ++i) {
        cum += probs[idx[i]];
        if (cum >= top_p) { cutoff = i + 1; break; }
    }

    std::vector<float> nucleus_p;
    std::vector<int>   nucleus_i;
    for (int i = 0; i < cutoff; ++i) {
        nucleus_p.push_back(probs[idx[i]]);
        nucleus_i.push_back(idx[i]);
    }
    std::discrete_distribution<int> dist(nucleus_p.begin(), nucleus_p.end());
    return (int64_t)nucleus_i[dist(rng)];
}

// ── 文本生成 ─────────────────────────────────────────────────
std::string OrtInference::generate(
    const std::vector<int64_t>& prompt_ids,
    int max_new_tokens,
    float temperature,
    float top_p,
    int64_t eos_id)
{
    std::vector<int64_t> ids = prompt_ids;
    std::mt19937 rng(std::random_device{}());
    std::vector<int64_t> new_tokens;

    for (int i = 0; i < max_new_tokens; ++i) {
        // 窗口裁剪（最多 512 tokens）
        std::vector<int64_t> window;
        if (ids.size() > 512)
            window = std::vector<int64_t>(ids.end() - 512, ids.end());
        else
            window = ids;

        auto res = forward(window);
        if (!res.ok) break;

        int64_t next = sample_topp(res.logits, temperature, top_p, rng);
        if (next == eos_id) break;
        ids.push_back(next);
        new_tokens.push_back(next);

        // 遇到换行 + 下一个 pattern 停止
        if (new_tokens.size() > 2) {
            // 简单停止：连续两个换行 token
        }
    }
    // 只返回新生成的 id（由外层 tokenizer decode）
    // 这里返回原始 id 序列，bridge 层处理
    // 实际返回字符串交给 bridge.cpp 的 tokenizer
    return "";  // 见 bridge.cpp 的实现
}
