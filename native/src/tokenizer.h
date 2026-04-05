#pragma once
#include <string>
#include <vector>
#include <unordered_map>
#include <map>
#include <cstdint>

// ─────────────────────────────────────────────────────────────
// GPT-2 BPE Tokenizer（纯 C++，从 vocab.json + merges.txt 加载）
// ─────────────────────────────────────────────────────────────

struct TokenizerData;

class Tokenizer {
public:
    Tokenizer() = default;
    ~Tokenizer();

    // 从文件加载（与模型放在同一目录）
    bool load(const std::string& vocab_path, const std::string& merges_path);

    // 编码：文本 → token id 列表
    std::vector<int64_t> encode(const std::string& text) const;

    // 解码：token id 列表 → 文本
    std::string decode(const std::vector<int64_t>& ids) const;

    int64_t eos_token_id() const { return 50256; }  // GPT-2 EOS = <|endoftext|>
    int64_t pad_token_id() const { return 50256; }

private:
    std::unordered_map<std::string, int64_t> vocab_;       // token_str → id
    std::unordered_map<int64_t, std::string> id_to_token_; // id → token_str
    std::vector<std::pair<std::string, std::string>> merges_; // BPE 合并规则

    // 字节级 BPE
    std::vector<std::string> bpe(const std::string& word) const;
    static std::string bytes_to_unicode(uint8_t b);
    static std::unordered_map<uint8_t, std::string>& byte_map();
    static std::unordered_map<std::string, uint8_t>& inv_byte_map();

    std::string text_to_bytes(const std::string& text) const;
    std::string bytes_to_text(const std::string& s) const;
};
