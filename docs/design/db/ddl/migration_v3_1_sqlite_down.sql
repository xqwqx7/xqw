-- ============================================================================
-- 辰光 Agent 平台 V3.1 增量迁移 — DOWN（SQLite 3.35+，本地开发库）
-- 文档依据: docs/design/db/DATABASE_DESIGN_V3.md 第 6 章
-- 生成日期: 2026-12-18
--
-- 适用状态: 已执行 migration_v3_1_sqlite_up.sql 之后。
-- 说明: 回滚将删除 keywords、file_size_bytes 及本增量新增的全部索引/约束；
--       若已通过表重建补齐 CHECK 等，请改用备份库恢复。
-- ============================================================================

PRAGMA foreign_keys = ON;

DROP INDEX IF EXISTS ux_agent_versions_current;
DROP INDEX IF EXISTS ux_prompt_versions_current;
DROP INDEX IF EXISTS ux_models_default;
DROP INDEX IF EXISTS ux_segments_document_position;
DROP INDEX IF EXISTS ux_agent_versions_agent_version;
DROP INDEX IF EXISTS ux_prompt_versions_prompt_version;
DROP INDEX IF EXISTS idx_model_providers_status;
DROP INDEX IF EXISTS idx_knowledge_bases_status;
DROP INDEX IF EXISTS idx_prompts_status;
DROP INDEX IF EXISTS idx_prompts_category;
DROP INDEX IF EXISTS idx_role_permissions_permission_id;
DROP INDEX IF EXISTS idx_user_roles_role_id;
DROP INDEX IF EXISTS idx_segments_knowledge_base_id;
DROP INDEX IF EXISTS idx_documents_knowledge_base_id;
DROP INDEX IF EXISTS idx_agents_status;
DROP INDEX IF EXISTS idx_agents_model_id;
DROP INDEX IF EXISTS idx_models_status;
DROP INDEX IF EXISTS idx_models_provider_id;

ALTER TABLE segments DROP COLUMN keywords;
ALTER TABLE documents DROP COLUMN file_size_bytes;
