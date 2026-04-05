/**
 * bridge.cpp — Flutter dart:ffi 调用入口
 * 所有函数使用 C linkage，返回简单类型
 */
#include "inference.h"
#include "trainer.h"
#include "tokenizer.h"

#include <cstring>
#include <cstdlib>
#include <mutex>
#include <string>
#include <vector>

// ── 全局单例 ─────────────────────────────────────────────────
static OrtInference  g_model;
static Tokenizer     g_tok;
static Trainer*      g_trainer = nullptr;
static std::mutex    g_mtx;
static std::string   g_last_error;

// 字符串传回 Dart 的辅助（Dart 负责 free）
static char* dup_str(const std::string& s) {
    char* p = static_cast<char*>(malloc(s.size() + 1));
    memcpy(p, s.c_str(), s.size() + 1);
    return p;
}

extern "C" {

// ── 初始化 ───────────────────────────────────────────────────

/**
 * 加载模型
 * backbone_path : backbone.onnx 路径
 * lm_head_path  : lm_head.bin 路径
 * vocab_path    : vocab.json 路径
 * merges_path   : merges.txt 路径
 * 返回 1=成功 0=失败
 */
int yincao_load(const char* backbone_path,
                const char* lm_head_path,
                const char* vocab_path,
                const char* merges_path)
{
    std::lock_guard<std::mutex> lk(g_mtx);
    if (!g_tok.load(vocab_path, merges_path)) {
        g_last_error = "tokenizer load failed";
        return 0;
    }
    if (!g_model.load_backbone(backbone_path)) {
        g_last_error = "backbone load failed";
        return 0;
    }
    if (!g_model.load_lm_head(lm_head_path)) {
        g_last_error = "lm_head load failed";
        return 0;
    }
    delete g_trainer;
    g_trainer = new Trainer(g_model, g_tok);
    return 1;
}

int yincao_is_loaded() {
    return g_model.is_loaded() ? 1 : 0;
}

const char* yincao_last_error() {
    return g_last_error.c_str();
}

// ── 生成 ─────────────────────────────────────────────────────

/**
 * 生成回复
 * user_input : 用户输入文本（UTF-8）
 * 返回：新分配的 C 字符串，调用方需 yincao_free_string() 释放
 */
char* yincao_generate(const char* user_input,
                      int max_new_tokens,
                      float temperature,
                      float top_p)
{
    std::lock_guard<std::mutex> lk(g_mtx);
    if (!g_model.is_loaded()) return dup_str("[模型未加载]");

    static const std::string PREFIX =
    "你是阴曹地府群的专属群训AI，你的名字是Mag_，由mack_haohao创造。你说话自然随意，有个性。\n";

    std::string prompt = PREFIX + "用户: " + user_input + "\nMag_: ";
    auto prompt_ids = g_tok.encode(prompt);

    // 逐 token 生成
    std::vector<int64_t> ids = prompt_ids;
    std::vector<int64_t> new_ids;
    std::mt19937 rng(std::random_device{}());

    for (int i = 0; i < max_new_tokens; ++i) {
        // 窗口
        std::vector<int64_t> window(
            ids.size() > 512 ? ids.end() - 512 : ids.begin(),
            ids.end());

        auto res = g_model.forward(window);
        if (!res.ok) break;

        // temperature + top-p sampling（内联简化版）
        auto& logits = res.logits;
        int V = (int)logits.size();
        std::vector<float> probs(logits.begin(), logits.end());
        for (auto& x : probs) x /= temperature;
        float mx = *std::max_element(probs.begin(), probs.end());
        float sm = 0;
        for (auto& x : probs) { x = std::exp(x - mx); sm += x; }
        for (auto& x : probs) x /= sm;

        std::vector<int> idx(V); std::iota(idx.begin(), idx.end(), 0);
        std::sort(idx.begin(), idx.end(), [&](int a, int b){ return probs[a] > probs[b]; });
        float cum = 0; int cut = V;
        for (int j = 0; j < V; ++j) {
            cum += probs[idx[j]];
            if (cum >= top_p) { cut = j + 1; break; }
        }
        std::vector<float> np(cut);
        std::vector<int>   ni(cut);
        for (int j = 0; j < cut; ++j) { np[j] = probs[idx[j]]; ni[j] = idx[j]; }
        std::discrete_distribution<int> dist(np.begin(), np.end());
        int64_t next = (int64_t)ni[dist(rng)];

        if (next == g_tok.eos_token_id()) break;
        ids.push_back(next);
        new_ids.push_back(next);

        // 遇到 "用户:" 模式停止
        std::string partial = g_tok.decode(new_ids);
        if (partial.find("用户:") != std::string::npos ||
            partial.find("\n用户") != std::string::npos) break;
    }

    std::string reply = g_tok.decode(new_ids);
    // 截断到第一个"用户:"前
    auto cut_pos = reply.find("用户:");
    if (cut_pos != std::string::npos) reply = reply.substr(0, cut_pos);
    // trim
    while (!reply.empty() && (reply.back() == '\n' || reply.back() == ' '))
        reply.pop_back();

    return dup_str(reply.empty() ? "..." : reply);
}

void yincao_free_string(char* s) {
    free(s);
}

// ── 训练 ─────────────────────────────────────────────────────

/**
 * 本地反向传播（只训练 lm_head）
 * 返回 loss * 10000（整数，避免浮点 ABI 问题），失败返回 -1
 */
int yincao_train(const char* user_input,
                 const char* corrected_output,
                 float lr)
{
    std::lock_guard<std::mutex> lk(g_mtx);
    if (!g_trainer) { g_last_error = "trainer not ready"; return -1; }

    auto r = g_trainer->train_step(user_input, corrected_output, lr);
    if (!r.ok) { g_last_error = r.error; return -1; }
    return (int)(r.loss * 10000.f);
}

/**
 * 获取训练产生的 delta bytes（供上传到 Supabase）
 * 写入 out_buf（调用方分配），返回实际字节数
 * out_buf = nullptr 时只返回所需大小
 */
int yincao_get_delta(uint8_t* out_buf, int buf_size) {
    std::lock_guard<std::mutex> lk(g_mtx);
    if (!g_trainer) return -1;
    auto delta = g_trainer->get_delta_bytes();
    if (!out_buf) return (int)delta.size();
    if (buf_size < (int)delta.size()) return -1;
    memcpy(out_buf, delta.data(), delta.size());
    return (int)delta.size();
}

/**
 * 应用来自服务端的聚合 delta
 */
int yincao_apply_delta(const uint8_t* delta_buf, int delta_size, float weight) {
    std::lock_guard<std::mutex> lk(g_mtx);
    if (!g_trainer) return 0;
    std::vector<uint8_t> delta(delta_buf, delta_buf + delta_size);
    g_trainer->apply_delta(delta, weight);
    return 1;
}

// ── lm_head 权重 I/O ─────────────────────────────────────────

int yincao_save_lm_head(const char* path) {
    std::lock_guard<std::mutex> lk(g_mtx);
    return g_model.save_lm_head(path) ? 1 : 0;
}

int yincao_load_lm_head(const char* path) {
    std::lock_guard<std::mutex> lk(g_mtx);
    return g_model.load_lm_head(path) ? 1 : 0;
}

} // extern "C"
