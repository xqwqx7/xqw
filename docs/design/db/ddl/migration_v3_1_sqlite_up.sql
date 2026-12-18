-- ============================================================================
-- 辰光 Agent 平台 V3.1 增量迁移 — UP（SQLite 3.35+，本地开发库）
-- 文档依据: docs/design/db/DATABASE_DESIGN_V3.md 第 6 章
-- 生成日期: 2026-12-18
--
-- ⚠ 重要限制（与目标基线 schema_v3_target_sqlite.sql 的差异）:
--   * 本脚本仅完成：新增列（keywords / file_size_bytes，均可空）、索引、业务唯一约束、单例约束。
--   * 不包含：CHECK 约束（34 个）、数据库侧 DEFAULT、updated_at 触发器、
--     file_size_bytes NOT NULL / 删除旧列 file_size 的 Contract 阶段。
--     —— SQLite 不支持 ALTER TABLE ADD CONSTRAINT / MODIFY COLUMN。
--   * 本地开发库推荐路径：先手动备份 chenguang.db，再按 schema_v3_target_sqlite.sql 重建 +
--     init_data.py 灌种子（当前 bootstrap_db.py 仍走 ORM create_all，需实施阶段更新后
--     才会生成目标基线；见设计说明书 6.4 节）。
--   * 如需保留数据：执行本脚本后，按 SQLite 官方 12 步表重建流程补齐 CHECK 与契约段。
--   * 执行前先运行 precheck_v3_1.sql 校验；每个连接需 PRAGMA foreign_keys = ON。
--   * 回滚见 migration_v3_1_sqlite_down.sql（请勿与本文件批量连续执行）。
-- ============================================================================

PRAGMA foreign_keys = ON;

-- A1. 新增列（D1 / D2）
ALTER TABLE segments ADD COLUMN keywords JSON NULL;
ALTER TABLE documents ADD COLUMN file_size_bytes BIGINT NULL;

-- A2. 外键 / 查询索引（D3）
CREATE INDEX IF NOT EXISTS idx_models_provider_id ON models (provider_id);
CREATE INDEX IF NOT EXISTS idx_models_status ON models (status);
CREATE INDEX IF NOT EXISTS idx_agents_model_id ON agents (model_id);
CREATE INDEX IF NOT EXISTS idx_agents_status ON agents (status);
CREATE INDEX IF NOT EXISTS idx_documents_knowledge_base_id ON documents (knowledge_base_id);
CREATE INDEX IF NOT EXISTS idx_segments_knowledge_base_id ON segments (knowledge_base_id);
CREATE INDEX IF NOT EXISTS idx_user_roles_role_id ON user_roles (role_id);
CREATE INDEX IF NOT EXISTS idx_role_permissions_permission_id ON role_permissions (permission_id);
CREATE INDEX IF NOT EXISTS idx_prompts_category ON prompts (category);
CREATE INDEX IF NOT EXISTS idx_prompts_status ON prompts (status);
CREATE INDEX IF NOT EXISTS idx_knowledge_bases_status ON knowledge_bases (status);
CREATE INDEX IF NOT EXISTS idx_model_providers_status ON model_providers (status);

-- A3. 业务唯一约束（D4）—— 执行前需确认无重复数据（precheck_v3_1.sql）
CREATE UNIQUE INDEX IF NOT EXISTS ux_prompt_versions_prompt_version ON prompt_versions (prompt_id, version);
CREATE UNIQUE INDEX IF NOT EXISTS ux_agent_versions_agent_version ON agent_versions (agent_id, version);
CREATE UNIQUE INDEX IF NOT EXISTS ux_segments_document_position ON segments (document_id, position);

-- A4. 单例唯一约束（D5）—— SQLite 部分唯一索引
CREATE UNIQUE INDEX IF NOT EXISTS ux_models_default ON models (is_default) WHERE is_default = 1;
CREATE UNIQUE INDEX IF NOT EXISTS ux_prompt_versions_current ON prompt_versions (prompt_id) WHERE is_current = 1;
CREATE UNIQUE INDEX IF NOT EXISTS ux_agent_versions_current ON agent_versions (agent_id) WHERE is_current = 1;

-- Backfill（由应用脚本执行）:
--   file_size_bytes 按旧 file_size 展示值解析后写入；
--   keywords 由文档处理任务重算写入（允许 NULL）。
