-- ============================================================================
-- 辰光 Agent 平台 V3.1 增量迁移 — UP（Expand / 扩展阶段，MySQL 8.4）
-- 文档依据: docs/design/db/DATABASE_DESIGN_V3.md 第 6 章
-- 生成日期: 2026-12-18
--
-- 执行顺序:
--   1) 先执行 precheck_v3_1.sql 校验存量数据（重复值/单例冲突/非法枚举与范围）；
--   2) 执行本文件（Expand，向后兼容，旧代码可继续运行）；
--   3) 应用脚本回填 documents.file_size_bytes 与 segments.keywords；
--   4) 部署新代码（读写 file_size_bytes、keywords）；
--   5) 执行 migration_v3_1_mysql_contract.sql（Contract，收紧列并删除旧列）。
--
-- 回滚: migration_v3_1_mysql_down.sql（完整回滚，见其头部说明）。
-- 注意:
--   * 本文件只包含 UP，不包含可执行的 DOWN；请勿与 down 文件一起批量执行。
--   * 本脚本为一次性迁移（MySQL 不支持 CREATE INDEX IF NOT EXISTS）；
--     A2 显式索引可能与 InnoDB 为外键自动创建的隐式索引重复：
--     执行前可用 precheck_v3_1.sql 末尾的索引检查查询确认，必要时跳过已存在等价索引。
--   * 建议由 Alembic / 迁移工具记录版本后执行，而非重复手工执行。
--   * 要求 MySQL 8.0.16+（CHECK 生效）、8.0.13+（函数索引与 SET DEFAULT 语法）。
-- ============================================================================

-- ============================================================================
-- A1. 新增列（D1 / D2）
-- ============================================================================
ALTER TABLE segments
  ADD COLUMN keywords JSON NULL COMMENT '关键词数组（JSON string[]）' AFTER token_count;

ALTER TABLE documents
  ADD COLUMN file_size_bytes BIGINT NULL COMMENT '文件大小（字节）' AFTER file_type;

-- ============================================================================
-- A2. 外键 / 查询索引（D3）
--     InnoDB 会为外键自动创建隐式索引；此处显式声明统一命名，并补齐关联表反向列。
-- ============================================================================
CREATE INDEX idx_models_provider_id ON models (provider_id);
CREATE INDEX idx_models_status ON models (status);
CREATE INDEX idx_agents_model_id ON agents (model_id);
CREATE INDEX idx_agents_status ON agents (status);
CREATE INDEX idx_documents_knowledge_base_id ON documents (knowledge_base_id);
CREATE INDEX idx_segments_knowledge_base_id ON segments (knowledge_base_id);
CREATE INDEX idx_user_roles_role_id ON user_roles (role_id);
CREATE INDEX idx_role_permissions_permission_id ON role_permissions (permission_id);
CREATE INDEX idx_prompts_category ON prompts (category);
CREATE INDEX idx_prompts_status ON prompts (status);
CREATE INDEX idx_knowledge_bases_status ON knowledge_bases (status);
CREATE INDEX idx_model_providers_status ON model_providers (status);

-- ============================================================================
-- A3. 业务唯一约束（D4）—— 执行前确认 precheck 无重复数据
-- ============================================================================
ALTER TABLE prompt_versions
  ADD UNIQUE KEY ux_prompt_versions_prompt_version (prompt_id, version);
ALTER TABLE agent_versions
  ADD UNIQUE KEY ux_agent_versions_agent_version (agent_id, version);
ALTER TABLE segments
  ADD UNIQUE KEY ux_segments_document_position (document_id, position);

-- ============================================================================
-- A4. 单例唯一约束（D5）—— 函数唯一索引；表达式为 NULL 的行不参与唯一性
--     若环境不支持函数索引（< 8.0.13），改用生成列方案，见设计说明书 5.3 节。
-- ============================================================================
CREATE UNIQUE INDEX ux_models_default
  ON models ((CASE WHEN is_default = 1 THEN 1 ELSE NULL END));
CREATE UNIQUE INDEX ux_prompt_versions_current
  ON prompt_versions ((CASE WHEN is_current = 1 THEN prompt_id ELSE NULL END));
CREATE UNIQUE INDEX ux_agent_versions_current
  ON agent_versions ((CASE WHEN is_current = 1 THEN agent_id ELSE NULL END));

-- ============================================================================
-- A5. CHECK 约束（D6）—— 共 34 个；要求 MySQL 8.0.16+（旧版本会解析但忽略）
-- ============================================================================
ALTER TABLE model_providers
  ADD CONSTRAINT chk_model_providers_type CHECK (type IN ('openai','anthropic','aliyun','azure','local','custom')),
  ADD CONSTRAINT chk_model_providers_status CHECK (status IN ('connected','disconnected','error'));

ALTER TABLE models
  ADD CONSTRAINT chk_models_status CHECK (status IN ('available','unavailable','rate_limited')),
  ADD CONSTRAINT chk_models_context_length CHECK (context_length > 0),
  ADD CONSTRAINT chk_models_input_price CHECK (input_price >= 0),
  ADD CONSTRAINT chk_models_output_price CHECK (output_price >= 0);

ALTER TABLE prompts
  ADD CONSTRAINT chk_prompts_status CHECK (status IN ('draft','published'));

ALTER TABLE knowledge_bases
  ADD CONSTRAINT chk_knowledge_bases_status CHECK (status IN ('empty','indexing','ready','error')),
  ADD CONSTRAINT chk_knowledge_bases_document_count CHECK (document_count >= 0),
  ADD CONSTRAINT chk_knowledge_bases_segment_count CHECK (segment_count >= 0),
  ADD CONSTRAINT chk_knowledge_bases_chunk_method CHECK (chunk_method IN ('fixed','sentence','paragraph')),
  ADD CONSTRAINT chk_knowledge_bases_chunk_size CHECK (chunk_size > 0),
  ADD CONSTRAINT chk_knowledge_bases_chunk_overlap CHECK (chunk_overlap >= 0 AND chunk_overlap < chunk_size),
  ADD CONSTRAINT chk_knowledge_bases_retrieval_strategy CHECK (retrieval_strategy IN ('vector','fulltext','hybrid')),
  ADD CONSTRAINT chk_knowledge_bases_top_k CHECK (top_k > 0),
  ADD CONSTRAINT chk_knowledge_bases_similarity_threshold CHECK (similarity_threshold >= 0 AND similarity_threshold <= 1);

ALTER TABLE documents
  ADD CONSTRAINT chk_documents_file_type CHECK (file_type IN ('pdf','docx','md','txt','html','csv')),
  ADD CONSTRAINT chk_documents_status CHECK (status IN ('pending','processing','completed','failed')),
  ADD CONSTRAINT chk_documents_file_size_bytes CHECK (file_size_bytes IS NULL OR file_size_bytes >= 0),
  ADD CONSTRAINT chk_documents_segment_count CHECK (segment_count >= 0),
  ADD CONSTRAINT chk_documents_word_count CHECK (word_count >= 0);

ALTER TABLE segments
  ADD CONSTRAINT chk_segments_position CHECK (position >= 0),
  ADD CONSTRAINT chk_segments_word_count CHECK (word_count >= 0),
  ADD CONSTRAINT chk_segments_token_count CHECK (token_count >= 0),
  ADD CONSTRAINT chk_segments_hit_count CHECK (hit_count >= 0);

ALTER TABLE tools
  ADD CONSTRAINT chk_tools_type CHECK (type IN ('builtin','http_api','custom_function')),
  ADD CONSTRAINT chk_tools_status CHECK (status IN ('enabled','disabled','error')),
  ADD CONSTRAINT chk_tools_call_count_7d CHECK (call_count_7d >= 0),
  ADD CONSTRAINT chk_tools_success_rate CHECK (success_rate >= 0 AND success_rate <= 100),
  ADD CONSTRAINT chk_tools_avg_latency CHECK (avg_latency >= 0);

ALTER TABLE agents
  ADD CONSTRAINT chk_agents_type CHECK (type IN ('conversation','tool','analysis','creative','workflow')),
  ADD CONSTRAINT chk_agents_status CHECK (status IN ('active','inactive','error','draft')),
  ADD CONSTRAINT chk_agents_success_rate CHECK (success_rate >= 0 AND success_rate <= 100),
  ADD CONSTRAINT chk_agents_call_count_7d CHECK (call_count_7d >= 0);

-- ============================================================================
-- A6. 长文本列类型对齐（目标 DDL 为 MEDIUMTEXT，防 64KB 截断）
-- ============================================================================
ALTER TABLE prompts
  MODIFY COLUMN content MEDIUMTEXT NOT NULL COMMENT 'Prompt 正文内容';
ALTER TABLE prompt_versions
  MODIFY COLUMN content MEDIUMTEXT NOT NULL COMMENT '该版本的内容快照';
ALTER TABLE segments
  MODIFY COLUMN content MEDIUMTEXT NOT NULL COMMENT '分段内容';

-- ============================================================================
-- A7. 数据库侧默认值对齐（目标 DDL 的 DEFAULT；ORM 原为 Python 侧默认值）
--     MySQL 8.0.13+ 支持 ALTER COLUMN ... SET DEFAULT。
-- ============================================================================
ALTER TABLE users
  ALTER COLUMN is_active SET DEFAULT 1,
  ALTER COLUMN is_superuser SET DEFAULT 0;

ALTER TABLE model_providers
  ALTER COLUMN status SET DEFAULT 'disconnected';

ALTER TABLE models
  ALTER COLUMN context_length SET DEFAULT 4096,
  ALTER COLUMN status SET DEFAULT 'available',
  ALTER COLUMN input_price SET DEFAULT 0,
  ALTER COLUMN output_price SET DEFAULT 0,
  ALTER COLUMN currency SET DEFAULT 'USD',
  ALTER COLUMN is_default SET DEFAULT 0;

ALTER TABLE prompts
  ALTER COLUMN category SET DEFAULT 'general',
  ALTER COLUMN version SET DEFAULT 'v0.1',
  ALTER COLUMN status SET DEFAULT 'draft';

ALTER TABLE prompt_versions
  ALTER COLUMN is_current SET DEFAULT 0;

ALTER TABLE knowledge_bases
  ALTER COLUMN status SET DEFAULT 'empty',
  ALTER COLUMN document_count SET DEFAULT 0,
  ALTER COLUMN segment_count SET DEFAULT 0,
  ALTER COLUMN embedding_model SET DEFAULT 'text-embedding-ada-002',
  ALTER COLUMN chunk_method SET DEFAULT 'fixed',
  ALTER COLUMN chunk_size SET DEFAULT 500,
  ALTER COLUMN chunk_overlap SET DEFAULT 50,
  ALTER COLUMN retrieval_strategy SET DEFAULT 'hybrid',
  ALTER COLUMN top_k SET DEFAULT 5,
  ALTER COLUMN similarity_threshold SET DEFAULT 0.7;

ALTER TABLE documents
  ALTER COLUMN status SET DEFAULT 'pending',
  ALTER COLUMN segment_count SET DEFAULT 0,
  ALTER COLUMN word_count SET DEFAULT 0;

ALTER TABLE segments
  ALTER COLUMN word_count SET DEFAULT 0,
  ALTER COLUMN token_count SET DEFAULT 0,
  ALTER COLUMN hit_count SET DEFAULT 0;

ALTER TABLE tools
  ALTER COLUMN status SET DEFAULT 'disabled',
  ALTER COLUMN call_count_7d SET DEFAULT 0,
  ALTER COLUMN success_rate SET DEFAULT 0,
  ALTER COLUMN avg_latency SET DEFAULT 0;

ALTER TABLE agents
  ALTER COLUMN status SET DEFAULT 'draft',
  ALTER COLUMN success_rate SET DEFAULT 0,
  ALTER COLUMN call_count_7d SET DEFAULT 0,
  ALTER COLUMN version SET DEFAULT 'v0.1';

ALTER TABLE agent_versions
  ALTER COLUMN is_current SET DEFAULT 0;

-- ============================================================================
-- A8. updated_at 数据库侧自动刷新对齐（目标 DDL：ON UPDATE CURRENT_TIMESTAMP）
--     ORM onupdate 仍保留，双保险。
-- ============================================================================
ALTER TABLE users MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE roles MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE permissions MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE model_providers MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE models MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE prompts MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE prompt_versions MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE knowledge_bases MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE documents MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE segments MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE tools MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE agents MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间';
ALTER TABLE agent_versions MODIFY COLUMN updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间';

-- ============================================================================
-- 数据回填（Backfill，可从应用脚本执行；以下为参考 SQL）
-- ============================================================================
-- UPDATE documents SET file_size_bytes = CASE
--   WHEN file_size IS NULL OR TRIM(file_size) = '' THEN NULL
--   WHEN UPPER(TRIM(file_size)) LIKE '%GB' THEN ROUND(CAST(REPLACE(UPPER(TRIM(file_size)),'GB','') AS DECIMAL(14,4)) * 1073741824)
--   WHEN UPPER(TRIM(file_size)) LIKE '%MB' THEN ROUND(CAST(REPLACE(UPPER(TRIM(file_size)),'MB','') AS DECIMAL(14,4)) * 1048576)
--   WHEN UPPER(TRIM(file_size)) LIKE '%KB' THEN ROUND(CAST(REPLACE(UPPER(TRIM(file_size)),'KB','') AS DECIMAL(14,4)) * 1024)
--   ELSE CAST(TRIM(file_size) AS UNSIGNED)
-- END
-- WHERE file_size_bytes IS NULL;
-- keywords 由文档解析/分段任务重算写入（历史数据允许 NULL）。
