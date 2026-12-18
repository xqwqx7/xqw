-- ============================================================================
-- 辰光 Agent 平台 V3 数据库脚本 — 建库 + 建表（生产目标：MySQL 8.4）
-- 文档依据: docs/prd/PROJECT_SPEC_V3.md
--           docs/design/plans/database-plan.md
--           docs/design/db/DATABASE_DESIGN_V3.md
--           本报告: docs/design/db/DATABASE_DESIGN_REPORT.md
-- 生成日期: 2026-12-18
--
-- 使用说明:
--   1. 适用于 MySQL 8.0.16+（CHECK 约束生效）与 8.0.13+（函数索引），
--      目标生产版本为 MySQL 8.4，默认字符集 utf8mb4 / utf8mb4_0900_ai_ci。
--   2. 执行方式: mysql -u root -p --default-character-set=utf8mb4 < script.sql
--      随后执行初始化数据脚本:
--      mysql -u root -p --default-character-set=utf8mb4 chenguang < init_data.sql
--   3. 本脚本会先删除同名 15 张表再重建（仅用于全新初始化或确认可清空的库）；
--      存量库升级请使用 docs/design/db/ddl/migration_v3_1_mysql_up.sql 等迁移脚本。
--   4. 本地开发阶段使用 SQLite，请执行同目录 script_sqlite.sql。
--   5. 采用 V3.1 设计决策：D1 segments.keywords、D2 documents.file_size_bytes、
--      D3 外键索引、D4 业务唯一约束、D5 单例唯一约束（函数唯一索引）、D6 CHECK 约束。
--   6. 时间统一存 UTC；金额/单价使用 DECIMAL；JSON 列存字符串化 JSON。
-- ============================================================================

SET NAMES utf8mb4;
SET time_zone = '+00:00';
SET FOREIGN_KEY_CHECKS = 0;

CREATE DATABASE IF NOT EXISTS `chenguang`
  DEFAULT CHARACTER SET utf8mb4
  DEFAULT COLLATE utf8mb4_0900_ai_ci;
USE `chenguang`;

-- 删除顺序与建表顺序相反，避免外键约束冲突
DROP TABLE IF EXISTS `agent_versions`;
DROP TABLE IF EXISTS `agents`;
DROP TABLE IF EXISTS `tools`;
DROP TABLE IF EXISTS `segments`;
DROP TABLE IF EXISTS `documents`;
DROP TABLE IF EXISTS `knowledge_bases`;
DROP TABLE IF EXISTS `prompt_versions`;
DROP TABLE IF EXISTS `prompts`;
DROP TABLE IF EXISTS `models`;
DROP TABLE IF EXISTS `model_providers`;
DROP TABLE IF EXISTS `role_permissions`;
DROP TABLE IF EXISTS `user_roles`;
DROP TABLE IF EXISTS `permissions`;
DROP TABLE IF EXISTS `roles`;
DROP TABLE IF EXISTS `users`;
SET FOREIGN_KEY_CHECKS = 1;

-- ----------------------------------------------------------------------------
-- 1. RBAC / 系统管理
-- ----------------------------------------------------------------------------

CREATE TABLE users (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  username VARCHAR(50) NOT NULL COMMENT '用户名（登录名）',
  email VARCHAR(100) NOT NULL COMMENT '邮箱',
  hashed_password VARCHAR(255) NOT NULL COMMENT '密码哈希（bcrypt）',
  is_active BOOLEAN NOT NULL DEFAULT TRUE COMMENT '是否启用',
  is_superuser BOOLEAN NOT NULL DEFAULT FALSE COMMENT '是否超级管理员',
  last_login DATETIME NULL COMMENT '最后登录时间',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  UNIQUE KEY ux_users_username (username),
  UNIQUE KEY ux_users_email (email)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='用户表';

CREATE TABLE roles (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  code VARCHAR(100) NOT NULL COMMENT '角色编码（admin/operator/viewer）',
  name VARCHAR(100) NOT NULL COMMENT '角色名称',
  description VARCHAR(200) NULL COMMENT '角色描述',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  UNIQUE KEY ux_roles_code (code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='角色表';

CREATE TABLE permissions (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  code VARCHAR(100) NOT NULL COMMENT '权限编码（模块:操作，如 agent:delete）',
  name VARCHAR(100) NOT NULL COMMENT '权限名称',
  description VARCHAR(200) NULL COMMENT '权限描述',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  UNIQUE KEY ux_permissions_code (code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='权限表';

CREATE TABLE user_roles (
  user_id BIGINT NOT NULL COMMENT '用户ID',
  role_id BIGINT NOT NULL COMMENT '角色ID',
  PRIMARY KEY (user_id, role_id),
  KEY idx_user_roles_role_id (role_id),
  CONSTRAINT fk_user_roles_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE,
  CONSTRAINT fk_user_roles_role FOREIGN KEY (role_id) REFERENCES roles (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='用户角色关联表';

CREATE TABLE role_permissions (
  role_id BIGINT NOT NULL COMMENT '角色ID',
  permission_id BIGINT NOT NULL COMMENT '权限ID',
  PRIMARY KEY (role_id, permission_id),
  KEY idx_role_permissions_permission_id (permission_id),
  CONSTRAINT fk_role_permissions_role FOREIGN KEY (role_id) REFERENCES roles (id) ON DELETE CASCADE,
  CONSTRAINT fk_role_permissions_permission FOREIGN KEY (permission_id) REFERENCES permissions (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='角色权限关联表';

-- ----------------------------------------------------------------------------
-- 2. 模型接入（供应商 → 模型）
-- ----------------------------------------------------------------------------

CREATE TABLE model_providers (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  name VARCHAR(100) NOT NULL COMMENT '供应商名称',
  type VARCHAR(50) NOT NULL COMMENT '类型: openai/anthropic/aliyun/azure/local/custom',
  status VARCHAR(50) NOT NULL DEFAULT 'disconnected' COMMENT '状态: connected/disconnected/error',
  endpoint VARCHAR(500) NOT NULL COMMENT 'API 端点地址',
  api_key TEXT NULL COMMENT 'API 密钥（应用层加密存储，接口不返回明文）',
  description VARCHAR(500) NULL COMMENT '供应商描述',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  KEY idx_model_providers_status (status),
  CONSTRAINT chk_model_providers_type CHECK (type IN ('openai','anthropic','aliyun','azure','local','custom')),
  CONSTRAINT chk_model_providers_status CHECK (status IN ('connected','disconnected','error'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='模型供应商表';

CREATE TABLE models (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  name VARCHAR(100) NOT NULL COMMENT '模型显示名称',
  model_id VARCHAR(100) NOT NULL COMMENT '模型标识符（如 gpt-4o；业务唯一）',
  provider_id BIGINT NOT NULL COMMENT '所属供应商ID',
  capabilities VARCHAR(500) NULL COMMENT '能力标签，逗号分隔: function_call,vision,streaming',
  context_length INT NOT NULL DEFAULT 4096 COMMENT '上下文窗口大小（tokens）',
  status VARCHAR(50) NOT NULL DEFAULT 'available' COMMENT '状态: available/unavailable/rate_limited',
  input_price DECIMAL(10,6) NOT NULL DEFAULT 0 COMMENT '输入价格（每 1K tokens）',
  output_price DECIMAL(10,6) NOT NULL DEFAULT 0 COMMENT '输出价格（每 1K tokens）',
  currency VARCHAR(10) NOT NULL DEFAULT 'USD' COMMENT '货币单位',
  is_default BOOLEAN NOT NULL DEFAULT FALSE COMMENT '是否为默认模型（全表至多一个 TRUE）',
  description TEXT NULL COMMENT '模型描述',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  UNIQUE KEY ux_models_model_id (model_id),
  KEY idx_models_provider_id (provider_id),
  KEY idx_models_status (status),
  CONSTRAINT fk_models_provider FOREIGN KEY (provider_id) REFERENCES model_providers (id) ON DELETE CASCADE,
  CONSTRAINT chk_models_status CHECK (status IN ('available','unavailable','rate_limited')),
  CONSTRAINT chk_models_context_length CHECK (context_length > 0),
  CONSTRAINT chk_models_input_price CHECK (input_price >= 0),
  CONSTRAINT chk_models_output_price CHECK (output_price >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='大语言模型表';

-- ----------------------------------------------------------------------------
-- 3. Prompt 编排（Prompt → 版本）
-- ----------------------------------------------------------------------------

CREATE TABLE prompts (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  name VARCHAR(200) NOT NULL COMMENT 'Prompt 名称',
  description VARCHAR(500) NULL COMMENT '描述',
  category VARCHAR(50) NOT NULL DEFAULT 'general' COMMENT '分类',
  tags JSON NULL COMMENT '标签数组（JSON string[]）',
  content MEDIUMTEXT NOT NULL COMMENT 'Prompt 正文内容',
  variables JSON NULL COMMENT '变量定义数组（JSON PromptVariable[]）',
  version VARCHAR(50) NOT NULL DEFAULT 'v0.1' COMMENT '当前版本号（语义化，如 v1.0）',
  status VARCHAR(50) NOT NULL DEFAULT 'draft' COMMENT '状态: draft/published',
  created_by VARCHAR(100) NULL COMMENT '创建者',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  KEY idx_prompts_category (category),
  KEY idx_prompts_status (status),
  CONSTRAINT chk_prompts_status CHECK (status IN ('draft','published'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='Prompt 模板表';

CREATE TABLE prompt_versions (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  prompt_id BIGINT NOT NULL COMMENT '所属 Prompt ID',
  version VARCHAR(50) NOT NULL COMMENT '版本号',
  content MEDIUMTEXT NOT NULL COMMENT '该版本的内容快照',
  changelog VARCHAR(500) NULL COMMENT '变更说明',
  is_current BOOLEAN NOT NULL DEFAULT FALSE COMMENT '是否为当前版本（同一 prompt 至多一个 TRUE）',
  published_by VARCHAR(100) NULL COMMENT '发布者',
  published_at DATETIME NULL COMMENT '发布时间',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  UNIQUE KEY ux_prompt_versions_prompt_version (prompt_id, version),
  CONSTRAINT fk_prompt_versions_prompt FOREIGN KEY (prompt_id) REFERENCES prompts (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='Prompt 版本表';

-- ----------------------------------------------------------------------------
-- 4. 知识库 RAG（知识库 → 文档 → 分段）
-- ----------------------------------------------------------------------------

CREATE TABLE knowledge_bases (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  name VARCHAR(200) NOT NULL COMMENT '知识库名称',
  description VARCHAR(500) NULL COMMENT '描述',
  status VARCHAR(50) NOT NULL DEFAULT 'empty' COMMENT '状态: empty/indexing/ready/error',
  document_count INT NOT NULL DEFAULT 0 COMMENT '文档数量（冗余计数）',
  segment_count INT NOT NULL DEFAULT 0 COMMENT '分段数量（冗余计数）',
  embedding_model VARCHAR(100) NOT NULL DEFAULT 'text-embedding-ada-002' COMMENT '向量化模型',
  chunk_method VARCHAR(20) NOT NULL DEFAULT 'fixed' COMMENT '分段方式: fixed/sentence/paragraph',
  chunk_size INT NOT NULL DEFAULT 500 COMMENT '分段大小（tokens）',
  chunk_overlap INT NOT NULL DEFAULT 50 COMMENT '重叠大小（tokens）',
  retrieval_strategy VARCHAR(20) NOT NULL DEFAULT 'hybrid' COMMENT '检索策略: vector/fulltext/hybrid',
  top_k INT NOT NULL DEFAULT 5 COMMENT '返回结果数',
  similarity_threshold FLOAT NOT NULL DEFAULT 0.7 COMMENT '相似度阈值 [0,1]',
  created_by VARCHAR(100) NULL COMMENT '创建者',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  KEY idx_knowledge_bases_status (status),
  CONSTRAINT chk_knowledge_bases_status CHECK (status IN ('empty','indexing','ready','error')),
  CONSTRAINT chk_knowledge_bases_document_count CHECK (document_count >= 0),
  CONSTRAINT chk_knowledge_bases_segment_count CHECK (segment_count >= 0),
  CONSTRAINT chk_knowledge_bases_chunk_method CHECK (chunk_method IN ('fixed','sentence','paragraph')),
  CONSTRAINT chk_knowledge_bases_chunk_size CHECK (chunk_size > 0),
  CONSTRAINT chk_knowledge_bases_chunk_overlap CHECK (chunk_overlap >= 0 AND chunk_overlap < chunk_size),
  CONSTRAINT chk_knowledge_bases_retrieval_strategy CHECK (retrieval_strategy IN ('vector','fulltext','hybrid')),
  CONSTRAINT chk_knowledge_bases_top_k CHECK (top_k > 0),
  CONSTRAINT chk_knowledge_bases_similarity_threshold CHECK (similarity_threshold >= 0 AND similarity_threshold <= 1)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='知识库表';

CREATE TABLE documents (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  knowledge_base_id BIGINT NOT NULL COMMENT '所属知识库ID',
  file_name VARCHAR(500) NOT NULL COMMENT '文件名',
  file_type VARCHAR(50) NOT NULL COMMENT '文件类型: pdf/docx/md/txt/html/csv',
  file_size_bytes BIGINT NOT NULL DEFAULT 0 COMMENT '[V3.1 变更] 文件大小（字节，替代原 VARCHAR(50) file_size）',
  minio_path VARCHAR(1000) NULL COMMENT 'MinIO 存储路径',
  status VARCHAR(50) NOT NULL DEFAULT 'pending' COMMENT '处理状态: pending/processing/completed/failed',
  segment_count INT NOT NULL DEFAULT 0 COMMENT '分段数量',
  word_count INT NOT NULL DEFAULT 0 COMMENT '字数',
  error_message TEXT NULL COMMENT '错误信息',
  uploaded_by VARCHAR(100) NULL COMMENT '上传者',
  processed_at DATETIME NULL COMMENT '处理完成时间',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  KEY idx_documents_knowledge_base_id (knowledge_base_id),
  CONSTRAINT fk_documents_knowledge_base FOREIGN KEY (knowledge_base_id) REFERENCES knowledge_bases (id) ON DELETE CASCADE,
  CONSTRAINT chk_documents_file_type CHECK (file_type IN ('pdf','docx','md','txt','html','csv')),
  CONSTRAINT chk_documents_status CHECK (status IN ('pending','processing','completed','failed')),
  CONSTRAINT chk_documents_file_size_bytes CHECK (file_size_bytes >= 0),
  CONSTRAINT chk_documents_segment_count CHECK (segment_count >= 0),
  CONSTRAINT chk_documents_word_count CHECK (word_count >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='知识库文档表';

CREATE TABLE segments (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  knowledge_base_id BIGINT NOT NULL COMMENT '所属知识库ID（冗余，便于按库查询/统计）',
  document_id BIGINT NOT NULL COMMENT '所属文档ID',
  position INT NOT NULL COMMENT '在文档中的位置序号（从 0 或 1 起，同一文档内唯一）',
  content MEDIUMTEXT NOT NULL COMMENT '分段内容',
  word_count INT NOT NULL DEFAULT 0 COMMENT '字数',
  token_count INT NOT NULL DEFAULT 0 COMMENT 'Token 数',
  keywords JSON NULL COMMENT '[V3.1 新增] 关键词数组（JSON string[]）',
  hit_count INT NOT NULL DEFAULT 0 COMMENT '检索命中次数',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  UNIQUE KEY ux_segments_document_position (document_id, position),
  KEY idx_segments_knowledge_base_id (knowledge_base_id),
  CONSTRAINT fk_segments_knowledge_base FOREIGN KEY (knowledge_base_id) REFERENCES knowledge_bases (id) ON DELETE CASCADE,
  CONSTRAINT fk_segments_document FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE,
  CONSTRAINT chk_segments_position CHECK (position >= 0),
  CONSTRAINT chk_segments_word_count CHECK (word_count >= 0),
  CONSTRAINT chk_segments_token_count CHECK (token_count >= 0),
  CONSTRAINT chk_segments_hit_count CHECK (hit_count >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='文档分段表';

-- ----------------------------------------------------------------------------
-- 5. 工具
-- ----------------------------------------------------------------------------

CREATE TABLE tools (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  name VARCHAR(200) NOT NULL COMMENT '工具名称（唯一）',
  description TEXT NULL COMMENT '工具描述',
  type VARCHAR(50) NOT NULL COMMENT '类型: builtin/http_api/custom_function',
  status VARCHAR(50) NOT NULL DEFAULT 'disabled' COMMENT '状态: enabled/disabled/error',
  config JSON NULL COMMENT '工具配置（因类型而异）',
  function_definition JSON NULL COMMENT 'Function Calling 定义（OpenAI 格式）',
  call_count_7d INT NOT NULL DEFAULT 0 COMMENT '近 7 天调用次数（近期待统计模块接管后改为派生）',
  success_rate DECIMAL(5,2) NOT NULL DEFAULT 0 COMMENT '成功率 % [0,100]',
  avg_latency INT NOT NULL DEFAULT 0 COMMENT '平均延迟（ms）',
  created_by VARCHAR(100) NULL COMMENT '创建者',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  UNIQUE KEY ux_tools_name (name),
  CONSTRAINT chk_tools_type CHECK (type IN ('builtin','http_api','custom_function')),
  CONSTRAINT chk_tools_status CHECK (status IN ('enabled','disabled','error')),
  CONSTRAINT chk_tools_call_count_7d CHECK (call_count_7d >= 0),
  CONSTRAINT chk_tools_success_rate CHECK (success_rate >= 0 AND success_rate <= 100),
  CONSTRAINT chk_tools_avg_latency CHECK (avg_latency >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='工具表';

-- ----------------------------------------------------------------------------
-- 6. Agent 与版本
-- ----------------------------------------------------------------------------

CREATE TABLE agents (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  name VARCHAR(200) NOT NULL COMMENT 'Agent 名称',
  description TEXT NULL COMMENT '描述',
  type VARCHAR(50) NOT NULL COMMENT '类型: conversation/tool/analysis/creative/workflow',
  status VARCHAR(50) NOT NULL DEFAULT 'draft' COMMENT '状态: active/inactive/error/draft',
  model_id BIGINT NULL COMMENT '关联模型ID（可空；模型删除时置空）',
  config JSON NULL COMMENT 'Agent 完整配置（模型参数/系统提示词/RAG/工具/高级设置）',
  success_rate DECIMAL(5,2) NOT NULL DEFAULT 0 COMMENT '成功率 % [0,100]',
  call_count_7d INT NOT NULL DEFAULT 0 COMMENT '近 7 天调用次数',
  version VARCHAR(50) NOT NULL DEFAULT 'v0.1' COMMENT '当前版本号',
  created_by VARCHAR(100) NULL COMMENT '创建者',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  KEY idx_agents_model_id (model_id),
  KEY idx_agents_status (status),
  CONSTRAINT fk_agents_model FOREIGN KEY (model_id) REFERENCES models (id) ON DELETE SET NULL,
  CONSTRAINT chk_agents_type CHECK (type IN ('conversation','tool','analysis','creative','workflow')),
  CONSTRAINT chk_agents_status CHECK (status IN ('active','inactive','error','draft')),
  CONSTRAINT chk_agents_success_rate CHECK (success_rate >= 0 AND success_rate <= 100),
  CONSTRAINT chk_agents_call_count_7d CHECK (call_count_7d >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='Agent 表';

CREATE TABLE agent_versions (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  agent_id BIGINT NOT NULL COMMENT '所属 Agent ID',
  version VARCHAR(50) NOT NULL COMMENT '版本号',
  config JSON NULL COMMENT '该版本的配置快照',
  changelog VARCHAR(500) NULL COMMENT '变更说明',
  is_current BOOLEAN NOT NULL DEFAULT FALSE COMMENT '是否为当前版本（同一 agent 至多一个 TRUE）',
  published_by VARCHAR(100) NULL COMMENT '发布者',
  published_at DATETIME NULL COMMENT '发布时间',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  UNIQUE KEY ux_agent_versions_agent_version (agent_id, version),
  CONSTRAINT fk_agent_versions_agent FOREIGN KEY (agent_id) REFERENCES agents (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='Agent 版本表';

-- ----------------------------------------------------------------------------
-- 7. 单例唯一约束（D5）
--    MySQL 无部分唯一索引：用函数唯一索引实现（表达式返回 NULL 的行不参与唯一约束）
--    备选方案（MySQL < 8.0.13）：增加生成列后建唯一索引，见设计说明书 5.3 节
-- ----------------------------------------------------------------------------

CREATE UNIQUE INDEX ux_models_default
  ON models ((CASE WHEN is_default = 1 THEN 1 ELSE NULL END));

CREATE UNIQUE INDEX ux_prompt_versions_current
  ON prompt_versions ((CASE WHEN is_current = 1 THEN prompt_id ELSE NULL END));

CREATE UNIQUE INDEX ux_agent_versions_current
  ON agent_versions ((CASE WHEN is_current = 1 THEN agent_id ELSE NULL END));

