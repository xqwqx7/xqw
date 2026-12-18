-- ============================================================================
-- 辰光 Agent 平台 V3.1 增量迁移 — DOWN（完整回滚，MySQL 8.4）
-- 文档依据: docs/design/db/DATABASE_DESIGN_V3.md 第 6 章
-- 生成日期: 2026-12-18
--
-- 适用状态: 已执行 migration_v3_1_mysql_up.sql（及可选 contract）之后。
-- 回滚策略: 按 UP 的逆序撤销；file_size 由字节数格式化恢复（精度损失，仅作应急）。
-- 注意: 若 UP 阶段因与 InnoDB 外键隐式索引等价而跳过了任一 idx_*，
--       回滚时请同步跳过下方对应的 DROP INDEX 语句，避免因索引不存在中断。
--
-- 若“仅执行了 UP、尚未执行 Contract”（旧列 file_size 仍在）：
--   跳过下方“第 7 节”中 ADD COLUMN file_size 与 UPDATE 恢复两步，
--   仅执行其中的 DROP COLUMN file_size_bytes；其余步骤照常执行。
-- ============================================================================

-- ============================================================================
-- 1. 删除单例唯一索引（D5）
-- ============================================================================
DROP INDEX ux_models_default ON models;
DROP INDEX ux_prompt_versions_current ON prompt_versions;
DROP INDEX ux_agent_versions_current ON agent_versions;

-- ============================================================================
-- 2. 删除业务唯一约束（D4）与新增索引（D3）
-- ============================================================================
ALTER TABLE prompt_versions DROP INDEX ux_prompt_versions_prompt_version;
ALTER TABLE agent_versions DROP INDEX ux_agent_versions_agent_version;
ALTER TABLE segments DROP INDEX ux_segments_document_position;

DROP INDEX idx_models_provider_id ON models;
DROP INDEX idx_models_status ON models;
DROP INDEX idx_agents_model_id ON agents;
DROP INDEX idx_agents_status ON agents;
DROP INDEX idx_documents_knowledge_base_id ON documents;
DROP INDEX idx_segments_knowledge_base_id ON segments;
DROP INDEX idx_user_roles_role_id ON user_roles;
DROP INDEX idx_role_permissions_permission_id ON role_permissions;
DROP INDEX idx_prompts_category ON prompts;
DROP INDEX idx_prompts_status ON prompts;
DROP INDEX idx_knowledge_bases_status ON knowledge_bases;
DROP INDEX idx_model_providers_status ON model_providers;

-- ============================================================================
-- 3. 删除 CHECK 约束（D6，共 34 个）
-- ============================================================================
ALTER TABLE model_providers DROP CHECK chk_model_providers_type, DROP CHECK chk_model_providers_status;
ALTER TABLE models DROP CHECK chk_models_status, DROP CHECK chk_models_context_length,
  DROP CHECK chk_models_input_price, DROP CHECK chk_models_output_price;
ALTER TABLE prompts DROP CHECK chk_prompts_status;
ALTER TABLE knowledge_bases DROP CHECK chk_knowledge_bases_status, DROP CHECK chk_knowledge_bases_document_count,
  DROP CHECK chk_knowledge_bases_segment_count, DROP CHECK chk_knowledge_bases_chunk_method,
  DROP CHECK chk_knowledge_bases_chunk_size, DROP CHECK chk_knowledge_bases_chunk_overlap,
  DROP CHECK chk_knowledge_bases_retrieval_strategy, DROP CHECK chk_knowledge_bases_top_k,
  DROP CHECK chk_knowledge_bases_similarity_threshold;
ALTER TABLE documents DROP CHECK chk_documents_file_type, DROP CHECK chk_documents_status,
  DROP CHECK chk_documents_file_size_bytes, DROP CHECK chk_documents_segment_count,
  DROP CHECK chk_documents_word_count;
ALTER TABLE segments DROP CHECK chk_segments_position, DROP CHECK chk_segments_word_count,
  DROP CHECK chk_segments_token_count, DROP CHECK chk_segments_hit_count;
ALTER TABLE tools DROP CHECK chk_tools_type, DROP CHECK chk_tools_status,
  DROP CHECK chk_tools_call_count_7d, DROP CHECK chk_tools_success_rate, DROP CHECK chk_tools_avg_latency;
ALTER TABLE agents DROP CHECK chk_agents_type, DROP CHECK chk_agents_status,
  DROP CHECK chk_agents_success_rate, DROP CHECK chk_agents_call_count_7d;

-- ============================================================================
-- 4. 长文本列类型还原为 TEXT（A6 逆操作；若数据超过 64KB 将失败/截断，先评估）
-- ============================================================================
ALTER TABLE prompts MODIFY COLUMN content TEXT NOT NULL COMMENT 'Prompt 正文内容';
ALTER TABLE prompt_versions MODIFY COLUMN content TEXT NOT NULL COMMENT '该版本的内容快照';
ALTER TABLE segments MODIFY COLUMN content TEXT NOT NULL COMMENT '分段内容';

-- ============================================================================
-- 5. 撤销数据库侧默认值（A7 逆操作）
-- ============================================================================
ALTER TABLE users
  ALTER COLUMN is_active DROP DEFAULT,
  ALTER COLUMN is_superuser DROP DEFAULT;

ALTER TABLE model_providers
  ALTER COLUMN status DROP DEFAULT;

ALTER TABLE models
  ALTER COLUMN context_length DROP DEFAULT,
  ALTER COLUMN status DROP DEFAULT,
  ALTER COLUMN input_price DROP DEFAULT,
  ALTER COLUMN output_price DROP DEFAULT,
  ALTER COLUMN currency DROP DEFAULT,
  ALTER COLUMN is_default DROP DEFAULT;

ALTER TABLE prompts
  ALTER COLUMN category DROP DEFAULT,
  ALTER COLUMN version DROP DEFAULT,
  ALTER COLUMN status DROP DEFAULT;

ALTER TABLE prompt_versions
  ALTER COLUMN is_current DROP DEFAULT;

ALTER TABLE knowledge_bases
  ALTER COLUMN status DROP DEFAULT,
  ALTER COLUMN document_count DROP DEFAULT,
  ALTER COLUMN segment_count DROP DEFAULT,
  ALTER COLUMN embedding_model DROP DEFAULT,
  ALTER COLUMN chunk_method DROP DEFAULT,
  ALTER COLUMN chunk_size DROP DEFAULT,
  ALTER COLUMN chunk_overlap DROP DEFAULT,
  ALTER COLUMN retrieval_strategy DROP DEFAULT,
  ALTER COLUMN top_k DROP DEFAULT,
  ALTER COLUMN similarity_threshold DROP DEFAULT;

ALTER TABLE documents
  ALTER COLUMN status DROP DEFAULT,
  ALTER COLUMN segment_count DROP DEFAULT,
  ALTER COLUMN word_count DROP DEFAULT;

ALTER TABLE segments
  ALTER COLUMN word_count DROP DEFAULT,
  ALTER COLUMN token_count DROP DEFAULT,
  ALTER COLUMN hit_count DROP DEFAULT;

ALTER TABLE tools
  ALTER COLUMN status DROP DEFAULT,
  ALTER COLUMN call_count_7d DROP DEFAULT,
  ALTER COLUMN success_rate DROP DEFAULT,
  ALTER COLUMN avg_latency DROP DEFAULT;

ALTER TABLE agents
  ALTER COLUMN status DROP DEFAULT,
  ALTER COLUMN success_rate DROP DEFAULT,
  ALTER COLUMN call_count_7d DROP DEFAULT,
  ALTER COLUMN version DROP DEFAULT;

ALTER TABLE agent_versions
  ALTER COLUMN is_current DROP DEFAULT;

-- ============================================================================
-- 6. 撤销 updated_at 的 ON UPDATE CURRENT_TIMESTAMP（A8 逆操作）
-- ============================================================================
ALTER TABLE users MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE roles MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE permissions MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE model_providers MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE models MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE prompts MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE prompt_versions MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE knowledge_bases MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE documents MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE segments MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE tools MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE agents MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE agent_versions MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '更新时间';

-- ============================================================================
-- 7. 恢复 file_size 旧列并删除 file_size_bytes（D2 逆操作）
--    仅当已执行 Contract 时执行本节的 ADD COLUMN 与 UPDATE；
--    若仅执行过 UP（file_size 仍在），跳过这两步，仅执行 DROP COLUMN file_size_bytes。
-- ============================================================================
ALTER TABLE documents
  ADD COLUMN file_size VARCHAR(50) NULL COMMENT '文件大小' AFTER file_type;

UPDATE documents
  SET file_size = CONCAT(ROUND(file_size_bytes / 1048576, 2), ' MB')
  WHERE file_size IS NULL AND file_size_bytes IS NOT NULL;

ALTER TABLE documents DROP COLUMN file_size_bytes;

-- 删除新增列 keywords（D1 逆操作）
ALTER TABLE segments DROP COLUMN keywords;
