-- ============================================================================
-- 辰光 Agent 平台 V3.1 迁移前数据校验（MySQL / SQLite 通用）
-- 文档依据: docs/design/db/DATABASE_DESIGN_V3.md 第 6.3 节
-- 生成日期: 2026-12-18
--
-- 用法: 在执行 migration_v3_1_*_up.sql 之前运行。
--       所有查询均应返回 0 行；若返回行，先按业务规则清理数据再迁移。
-- 覆盖:
--   * 3 个业务唯一约束（D4）的重复检查
--   * 3 个单例约束（D5）的冲突检查
--   * D6 的 34 个 CHECK 约束中 33 个存量可校验项（8 张表；第 34 个 documents.file_size_bytes
--     为新增列，由迁移后 CHECK 兜底，存量行回填前为 NULL 合法，故此处不校验）
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. D4 业务唯一约束重复检查（应返回 0 行）
-- ----------------------------------------------------------------------------
SELECT 'dup_prompt_versions' AS check_name, prompt_id, version, COUNT(*) AS cnt
FROM prompt_versions GROUP BY prompt_id, version HAVING COUNT(*) > 1;

SELECT 'dup_agent_versions' AS check_name, agent_id, version, COUNT(*) AS cnt
FROM agent_versions GROUP BY agent_id, version HAVING COUNT(*) > 1;

SELECT 'dup_segments_position' AS check_name, document_id, position, COUNT(*) AS cnt
FROM segments GROUP BY document_id, position HAVING COUNT(*) > 1;

-- ----------------------------------------------------------------------------
-- 2. D5 单例约束冲突检查（应返回 0 行）
-- ----------------------------------------------------------------------------
SELECT 'dup_models_default' AS check_name, COUNT(*) AS cnt
FROM models WHERE is_default = 1 HAVING COUNT(*) > 1;

SELECT 'dup_prompt_current' AS check_name, prompt_id, COUNT(*) AS cnt
FROM prompt_versions WHERE is_current = 1 GROUP BY prompt_id HAVING COUNT(*) > 1;

SELECT 'dup_agent_current' AS check_name, agent_id, COUNT(*) AS cnt
FROM agent_versions WHERE is_current = 1 GROUP BY agent_id HAVING COUNT(*) > 1;

-- ----------------------------------------------------------------------------
-- 3. D6 CHECK 约束校验（按表校验 33 个存量 CHECK；另一项 documents.file_size_bytes 由迁移后 CHECK 保证；应全部返回 0 行）
-- ----------------------------------------------------------------------------

-- model_providers: chk_model_providers_type, chk_model_providers_status (2)
SELECT 'chk_model_providers' AS check_name, id FROM model_providers
WHERE type NOT IN ('openai','anthropic','aliyun','azure','local','custom')
   OR status NOT IN ('connected','disconnected','error');

-- models: chk_models_status, chk_models_context_length, chk_models_input_price, chk_models_output_price (4)
SELECT 'chk_models' AS check_name, id FROM models
WHERE status NOT IN ('available','unavailable','rate_limited')
   OR context_length <= 0
   OR input_price < 0
   OR output_price < 0;

-- prompts: chk_prompts_status (1)
SELECT 'chk_prompts' AS check_name, id FROM prompts
WHERE status NOT IN ('draft','published');

-- knowledge_bases: status, document_count, segment_count, chunk_method, chunk_size,
--                  chunk_overlap < chunk_size, retrieval_strategy, top_k, similarity_threshold (9)
SELECT 'chk_knowledge_bases' AS check_name, id FROM knowledge_bases
WHERE status NOT IN ('empty','indexing','ready','error')
   OR document_count < 0
   OR segment_count < 0
   OR chunk_method NOT IN ('fixed','sentence','paragraph')
   OR chunk_size <= 0
   OR chunk_overlap < 0
   OR chunk_overlap >= chunk_size
   OR retrieval_strategy NOT IN ('vector','fulltext','hybrid')
   OR top_k <= 0
   OR similarity_threshold < 0
   OR similarity_threshold > 1;

-- documents: file_type, status, segment_count, word_count (4；file_size_bytes 见文件头说明)
SELECT 'chk_documents' AS check_name, id FROM documents
WHERE file_type NOT IN ('pdf','docx','md','txt','html','csv')
   OR status NOT IN ('pending','processing','completed','failed')
   OR segment_count < 0
   OR word_count < 0;

-- segments: position, word_count, token_count, hit_count (4)
SELECT 'chk_segments' AS check_name, id FROM segments
WHERE position < 0
   OR word_count < 0
   OR token_count < 0
   OR hit_count < 0;

-- tools: type, status, call_count_7d, success_rate, avg_latency (5)
SELECT 'chk_tools' AS check_name, id FROM tools
WHERE type NOT IN ('builtin','http_api','custom_function')
   OR status NOT IN ('enabled','disabled','error')
   OR call_count_7d < 0
   OR success_rate < 0
   OR success_rate > 100
   OR avg_latency < 0;

-- agents: type, status, success_rate, call_count_7d (4)
SELECT 'chk_agents' AS check_name, id FROM agents
WHERE type NOT IN ('conversation','tool','analysis','creative','workflow')
   OR status NOT IN ('active','inactive','error','draft')
   OR success_rate < 0
   OR success_rate > 100
   OR call_count_7d < 0;

-- 合计: 2+4+1+9+4+4+5+4 = 33（documents.file_size_bytes 在回填后由迁移 CHECK 保证，共 34 个）

-- ----------------------------------------------------------------------------
-- 4. 可选：MySQL 存量索引检查（避免与 InnoDB 外键隐式索引重复）
-- ----------------------------------------------------------------------------
-- SELECT TABLE_NAME, INDEX_NAME, NON_UNIQUE, COLUMN_NAME, SEQ_IN_INDEX
-- FROM information_schema.STATISTICS
-- WHERE TABLE_SCHEMA = DATABASE()
--   AND TABLE_NAME IN ('model_providers','models','agents','prompt_versions',
--                      'knowledge_bases','documents','segments','tools',
--                      'prompts','user_roles','role_permissions')
-- ORDER BY TABLE_NAME, INDEX_NAME, SEQ_IN_INDEX;
