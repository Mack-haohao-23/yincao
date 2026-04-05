-- ============================================================
-- 阴曹地府 数据库 Schema
-- 在 Supabase SQL Editor 里直接运行此文件
-- ============================================================

-- 先建 bucket（存二进制权重文件）
-- 在 Supabase 控制台 Storage 里手动建一个名叫 model-weights 的 bucket（public=false）
-- 或者用下面的 SQL（需要 storage 扩展）：
-- INSERT INTO storage.buckets (id, name, public) VALUES ('model-weights', 'model-weights', false)
-- ON CONFLICT DO NOTHING;

-- ── 全局模型版本 ─────────────────────────────
CREATE TABLE IF NOT EXISTS model_versions (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    version_tag      TEXT NOT NULL UNIQUE,
    storage_path     TEXT NOT NULL,          -- Supabase Storage 路径
    size_bytes       BIGINT DEFAULT 0,
    contributor_count INT DEFAULT 0,
    created_at       TIMESTAMPTZ DEFAULT NOW()
);

-- ── 用户贡献的训练样本 ────────────────────────
CREATE TABLE IF NOT EXISTS training_samples (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id          TEXT NOT NULL,
    input_text       TEXT NOT NULL,
    corrected_output TEXT NOT NULL,
    base_version     TEXT NOT NULL,          -- 基于哪个版本训练的
    applied          BOOLEAN DEFAULT FALSE,  -- 是否已参与联邦平均
    created_at       TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_samples_version ON training_samples(base_version, applied);

-- ── 梯度上传记录 ──────────────────────────────
CREATE TABLE IF NOT EXISTS gradient_uploads (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id          TEXT NOT NULL,
    storage_path     TEXT NOT NULL,
    base_version     TEXT NOT NULL,
    size_bytes       BIGINT DEFAULT 0,
    applied          BOOLEAN DEFAULT FALSE,
    created_at       TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_gradients_version ON gradient_uploads(base_version, applied);

-- ── RLS（Row Level Security）────────────────
-- 允许所有人读模型版本（拉模型用）
ALTER TABLE model_versions ENABLE ROW LEVEL SECURITY;
CREATE POLICY "anyone can read versions"
    ON model_versions FOR SELECT USING (true);
CREATE POLICY "anyone can insert versions"
    ON model_versions FOR INSERT WITH CHECK (true);
CREATE POLICY "anyone can update versions"
    ON model_versions FOR UPDATE USING (true);

-- 训练样本：任何人都可以插入和读
ALTER TABLE training_samples ENABLE ROW LEVEL SECURITY;
CREATE POLICY "anyone can insert samples"
    ON training_samples FOR INSERT WITH CHECK (true);
CREATE POLICY "anyone can read samples"
    ON training_samples FOR SELECT USING (true);
CREATE POLICY "anyone can update samples"
    ON training_samples FOR UPDATE USING (true);

-- 梯度：同上
ALTER TABLE gradient_uploads ENABLE ROW LEVEL SECURITY;
CREATE POLICY "anyone can insert gradients"
    ON gradient_uploads FOR INSERT WITH CHECK (true);
CREATE POLICY "anyone can read gradients"
    ON gradient_uploads FOR SELECT USING (true);
CREATE POLICY "anyone can update gradients"
    ON gradient_uploads FOR UPDATE USING (true);

-- ── 统计视图（可选，方便查看贡献情况）────────
CREATE OR REPLACE VIEW model_stats AS
SELECT
    mv.version_tag,
    mv.contributor_count,
    mv.size_bytes,
    mv.created_at,
    COUNT(ts.id) AS sample_count
FROM model_versions mv
LEFT JOIN training_samples ts ON ts.base_version = mv.version_tag
GROUP BY mv.id
ORDER BY mv.created_at DESC;
