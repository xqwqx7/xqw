-- ============================================================================
-- 辰光 Agent 平台 V3.1 增量迁移 — Contract（收缩阶段，MySQL 8.4）
-- 文档依据: docs/design/db/DATABASE_DESIGN_V3.md 第 6 章
-- 生成日期: 2026-12-18
--
-- 前置条件（必须全部满足才可执行）:
--   1) 已执行 migration_v3_1_mysql_up.sql；
--   2) 已完成 documents.file_size_bytes 回填（SELECT COUNT(*) FROM documents WHERE file_size_bytes IS NULL = 0）；
--   3) 新代码已上线：所有写入 file_size_bytes，展示层由字节数格式化；不再读写 file_size。
--
-- 回滚: 若已执行本文件，使用 migration_v3_1_mysql_down.sql（含 file_size 恢复）。
-- ============================================================================

-- 前置校验（任一项不为 0 时应先处理，勿继续；请在 STRICT_TRANS_TABLES 严格模式下执行，
--           避免非严格模式把 NULL 静默转为 0）:
-- SELECT COUNT(*) AS null_bytes FROM documents WHERE file_size_bytes IS NULL;

-- C1. 收紧 file_size_bytes 为 NOT NULL DEFAULT 0，并更新 CHECK
ALTER TABLE documents
  MODIFY COLUMN file_size_bytes BIGINT NOT NULL DEFAULT 0 COMMENT '文件大小（字节）';
ALTER TABLE documents
  DROP CHECK chk_documents_file_size_bytes;
ALTER TABLE documents
  ADD CONSTRAINT chk_documents_file_size_bytes CHECK (file_size_bytes >= 0);

-- C2. 删除旧展示列（确认所有读写已切换后）
ALTER TABLE documents DROP COLUMN file_size;
