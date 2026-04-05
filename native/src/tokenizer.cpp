#include "tokenizer.h"
#include <fstream>
#include <sstream>
#include <set>
#include <algorithm>
#include <cassert>

// ── 字节 ↔ unicode 映射（与 Python GPT-2 一致）──────────────
std::unordered_map<uint8_t, std::string>& Tokenizer::byte_map() {
    static std::unordered_map<uint8_t, std::string> m = []() {
        std::unordered_map<uint8_t, std::string> r;
        int n = 0;
        for (int b = 0; b < 256; ++b) {
            bool printable =
                (b >= '!' && b <= '~') ||
                (b >= 0xA1 && b <= 0xAC) ||
                (b >= 0xAE && b <= 0xFF);
            if (printable) {
                r[(uint8_t)b] = std::string(1, (char)b);
            } else {
                // 映射到 256+ 的 unicode codepoint
                int cp = 256 + n++;
                char buf[5] = {};
                if (cp < 0x80) {
                    buf[0] = (char)cp;
                } else if (cp < 0x800) {
                    buf[0] = (char)(0xC0 | (cp >> 6));
                    buf[1] = (char)(0x80 | (cp & 0x3F));
                } else {
                    buf[0] = (char)(0xE0 | (cp >> 12));
                    buf[1] = (char)(0x80 | ((cp >> 6) & 0x3F));
                    buf[2] = (char)(0x80 | (cp & 0x3F));
                }
                r[(uint8_t)b] = std::string(buf);
            }
        }
        return r;
    }();
    return m;
}

std::unordered_map<std::string, uint8_t>& Tokenizer::inv_byte_map() {
    static std::unordered_map<std::string, uint8_t> m = []() {
        std::unordered_map<std::string, uint8_t> r;
        for (auto& [b, s] : byte_map()) r[s] = b;
        return r;
    }();
    return m;
}

// ── 词汇表加载（简单 JSON 解析）──────────────────────────────
static std::unordered_map<std::string, int64_t> parse_vocab(const std::string& path) {
    std::unordered_map<std::string, int64_t> vocab;
    std::ifstream f(path);
    if (!f.is_open()) return vocab;

    std::string line;
    while (std::getline(f, line)) {
        // 找 "token": id 模式
        auto colon = line.rfind(':');
        if (colon == std::string::npos) continue;
        auto val_str = line.substr(colon + 1);
        // trim
        val_str.erase(0, val_str.find_first_not_of(" \t"));
        val_str.erase(val_str.find_last_not_of(" ,}\t\r\n") + 1);

        auto key_end = line.rfind('"', colon - 1);
        auto key_start = line.rfind('"', key_end - 1);
        if (key_end == std::string::npos || key_start == std::string::npos) continue;
        std::string token = line.substr(key_start + 1, key_end - key_start - 1);

        try { vocab[token] = std::stoll(val_str); } catch (...) {}
    }
    return vocab;
}

bool Tokenizer::load(const std::string& vocab_path, const std::string& merges_path) {
    vocab_ = parse_vocab(vocab_path);
    for (auto& [tok, id] : vocab_) id_to_token_[id] = tok;

    std::ifstream mf(merges_path);
    if (!mf.is_open()) return false;
    std::string line;
    std::getline(mf, line); // 跳过 header
    while (std::getline(mf, line)) {
        if (line.empty()) continue;
        auto sp = line.find(' ');
        if (sp == std::string::npos) continue;
        merges_.push_back({line.substr(0, sp), line.substr(sp + 1)});
    }
    return !vocab_.empty();
}

// ── BPE ──────────────────────────────────────────────────────
std::vector<std::string> Tokenizer::bpe(const std::string& word) const {
    if (word.empty()) return {};

    // word 里每个"字符"已经是 unicode 表示的字节
    std::vector<std::string> symbols;
    // 按 utf-8 分割
    size_t i = 0;
    while (i < word.size()) {
        unsigned char c = (unsigned char)word[i];
        int len = 1;
        if      (c >= 0xF0) len = 4;
        else if (c >= 0xE0) len = 3;
        else if (c >= 0xC0) len = 2;
        symbols.push_back(word.substr(i, len));
        i += len;
    }

    if (symbols.empty()) return symbols;

    // BPE 合并
    auto get_pairs = [&](const std::vector<std::string>& syms) {
        std::vector<std::pair<std::string,std::string>> pairs;
        for (size_t k = 0; k + 1 < syms.size(); ++k)
            pairs.push_back({syms[k], syms[k+1]});
        return pairs;
    };

    // 为合并规则建 rank map
    std::unordered_map<std::string, int> merge_rank;
    for (int r = 0; r < (int)merges_.size(); ++r)
        merge_rank[merges_[r].first + " " + merges_[r].second] = r;

    while (symbols.size() > 1) {
        auto pairs = get_pairs(symbols);
        int best_rank = INT32_MAX;
        std::pair<std::string,std::string> best_pair;
        for (auto& p : pairs) {
            auto key = p.first + " " + p.second;
            auto it = merge_rank.find(key);
            if (it != merge_rank.end() && it->second < best_rank) {
                best_rank = it->second;
                best_pair = p;
            }
        }
        if (best_rank == INT32_MAX) break;

        // 合并 best_pair
        std::vector<std::string> merged;
        size_t k = 0;
        while (k < symbols.size()) {
            if (k + 1 < symbols.size() &&
                symbols[k] == best_pair.first &&
                symbols[k+1] == best_pair.second) {
                merged.push_back(best_pair.first + best_pair.second);
                k += 2;
            } else {
                merged.push_back(symbols[k++]);
            }
        }
        symbols = merged;
    }
    return symbols;
}

std::string Tokenizer::text_to_bytes(const std::string& text) const {
    auto& bm = byte_map();
    std::string result;
    for (unsigned char c : text)
        result += bm.at(c);
    return result;
}

std::string Tokenizer::bytes_to_text(const std::string& s) const {
    // s 里每个字符是 byte_map 里的 unicode 字符，转回字节
    std::string result;
    auto& ibm = inv_byte_map();
    size_t i = 0;
    while (i < s.size()) {
        unsigned char c = (unsigned char)s[i];
        int len = 1;
        if      (c >= 0xF0) len = 4;
        else if (c >= 0xE0) len = 3;
        else if (c >= 0xC0) len = 2;
        std::string ch = s.substr(i, len);
        auto it = ibm.find(ch);
        if (it != ibm.end()) result += (char)it->second;
        else result += ch; // fallback
        i += len;
    }
    return result;
}

std::vector<int64_t> Tokenizer::encode(const std::string& text) const {
    std::vector<int64_t> ids;
    if (text.empty()) return ids;

    // GPT-2: 按空格前加 Ġ 分词
    std::vector<std::string> words;
    std::string cur;
    for (size_t i = 0; i < text.size(); ++i) {
        if (text[i] == ' ' && !cur.empty()) {
            words.push_back(cur);
            cur = "\xC4\xa0"; // Ġ (space prefix)
        } else {
            cur += text[i];
        }
    }
    if (!cur.empty()) words.push_back(cur);

    for (auto& w : words) {
        std::string w_bytes = text_to_bytes(w);
        auto tokens = bpe(w_bytes);
        for (auto& tok : tokens) {
            auto it = vocab_.find(tok);
            if (it != vocab_.end()) ids.push_back(it->second);
        }
    }
    return ids;
}

std::string Tokenizer::decode(const std::vector<int64_t>& ids) const {
    std::string raw;
    for (auto id : ids) {
        auto it = id_to_token_.find(id);
        if (it != id_to_token_.end()) raw += it->second;
    }
    // Ġ → 空格
    std::string result;
    size_t i = 0;
    while (i < raw.size()) {
        unsigned char c = (unsigned char)raw[i];
        if (c == 0xC4 && i+1 < raw.size() && (unsigned char)raw[i+1] == 0xA0) {
            result += ' ';
            i += 2;
        } else {
            result += raw[i++];
        }
    }
    // byte-level decode
    return bytes_to_text(result);
}

Tokenizer::~Tokenizer() {}
