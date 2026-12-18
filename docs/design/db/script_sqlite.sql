-- ============================================================================
-- 辰光 Agent 平台 V3 数据库脚本 — 建表（本地开发：SQLite 3.35+）
-- 文档依据: docs/design/db/DATABASE_DESIGN_REPORT.md
-- 生成日期: 2026-12-18
--
-- 使用说明:
--   1. 本地开发库文件默认为项目根目录 chenguang.db（见 src/core/config.py）。
--   2. 本脚本与 script.sql（MySQL 8.4）字段、约束、索引语义对齐：
--      - SQLite 无 ON UPDATE CURRENT_TIMESTAMP，updated_at 由 ORM onupdate 维护；
--      - 单例约束使用部分唯一索引（WHERE is_current = 1 / WHERE is_default = 1）；
--      - 每个连接须执行 PRAGMA foreign_keys = ON 才会启用外键级联。
--   3. 本脚本会先删除同名 15 张表再重建，仅用于全新初始化；
--      存量开发库升级可运行 bootstrap_db.py 备份重建，或使用 ddl/migration_v3_1_sqlite_up.sql。
--   4. 初始化数据统一使用同目录 init_data.sql（标准 SQL，MySQL/SQLite 通用）：
--        sqlite3 chenguang.db < script_sqlite.sql
--        sqlite3 chenguang.db < init_data.sql
--   5. 上线切换 MySQL 时改执行 script.sql；应用层 SQLAlchemy 模型无需变更。
-- ============================================================================

PRAGMA foreign_keys = OFF;

-- 删除顺序与建表顺序相反，避免外键约束冲突
DROP TABLE IF EXISTS agent_versions;
DROP TABLE IF EXISTS agents;
DROP TABLE IF EXISTS tools;
DROP TABLE IF EXISTS segments;
DROP TABLE IF EXISTS documents;
DROP TABLE IF EXISTS knowledge_bases;
DROP TABLE IF EXISTS prompt_versions;
DROP TABLE IF EXISTS prompts;
DROP TABLE IF EXISTS models;
DROP TABLE IF EXISTS model_providers;
DROP TABLE IF EXISTS role_permissions;
DROP TABLE IF EXISTS user_roles;
DROP TABLE IF EXISTS permissions;
DROP TABLE IF EXISTS roles;
DROP TABLE IF EXISTS users;
PRAGMA foreign_keys = ON;

-- ----------------------------------------------------------------------------
-- 1. RBAC / 系统管理
-- ----------------------------------------------------------------------------

CREATE TABLE users (
  id INTEGER NOT NULL,
  username VARCHAR(50) NOT NULL,
  email VARCHAR(100) NOT NULL,
  hashed_password VARCHAR(255) NOT NULL,
  is_active BOOLEAN NOT NULL DEFAULT 1,
  is_superuser BOOLEAN NOT NULL DEFAULT 0,
  last_login DATETIME,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  CONSTRAINT ux_users_username UNIQUE (username),
  CONSTRAINT ux_users_email UNIQUE (email)
);

CREATE TABLE roles (
  id INTEGER NOT NULL,
  code VARCHAR(100) NOT NULL,
  name VARCHAR(100) NOT NULL,
  description VARCHAR(200),
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  CONSTRAINT ux_roles_code UNIQUE (code)
);

CREATE TABLE permissions (
  id INTEGER NOT NULL,
  code VARCHAR(100) NOT NULL,
  name VARCHAR(100) NOT NULL,
  description VARCHAR(200),
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  CONSTRAINT ux_permissions_code UNIQUE (code)
);

CREATE TABLE user_roles (
  user_id BIGINT NOT NULL,
  role_id BIGINT NOT NULL,
  PRIMARY KEY (user_id, role_id),
  CONSTRAINT fk_user_roles_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE,
  CONSTRAINT fk_user_roles_role FOREIGN KEY (role_id) REFERENCES roles (id) ON DELETE CASCADE
);
CREATE INDEX idx_user_roles_role_id ON user_roles (role_id);

CREATE TABLE role_permissions (
  role_id BIGINT NOT NULL,
  permission_id BIGINT NOT NULL,
  PRIMARY KEY (role_id, permission_id),
  CONSTRAINT fk_role_permissions_role FOREIGN KEY (role_id) REFERENCES roles (id) ON DELETE CASCADE,
  CONSTRAINT fk_role_permissions_permission FOREIGN KEY (permission_id) REFERENCES permissions (id) ON DELETE CASCADE
);
CREATE INDEX idx_role_permissions_permission_id ON role_permissions (permission_id);

-- ----------------------------------------------------------------------------
-- 2. 模型接入（供应商 → 模型）
-- ----------------------------------------------------------------------------

CREATE TABLE model_providers (
  id INTEGER NOT NULL,
  name VARCHAR(100) NOT NULL,
  type VARCHAR(50) NOT NULL,
  status VARCHAR(50) NOT NULL DEFAULT 'disconnected',
  endpoint VARCHAR(500) NOT NULL,
  api_key TEXT,
  description VARCHAR(500),
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  CONSTRAINT chk_model_providers_type CHECK (type IN ('openai','anthropic','aliyun','azure','local','custom')),
  CONSTRAINT chk_model_providers_status CHECK (status IN ('connected','disconnected','error'))
);
CREATE INDEX idx_model_providers_status ON model_providers (status);

CREATE TABLE models (
  id INTEGER NOT NULL,
  name VARCHAR(100) NOT NULL,
  model_id VARCHAR(100) NOT NULL,
  provider_id BIGINT NOT NULL,
  capabilities VARCHAR(500),
  context_length INTEGER NOT NULL DEFAULT 4096,
  status VARCHAR(50) NOT NULL DEFAULT 'available',
  input_price DECIMAL(10,6) NOT NULL DEFAULT 0,
  output_price DECIMAL(10,6) NOT NULL DEFAULT 0,
  currency VARCHAR(10) NOT NULL DEFAULT 'USD',
  is_default BOOLEAN NOT NULL DEFAULT 0,
  description TEXT,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  CONSTRAINT ux_models_model_id UNIQUE (model_id),
  CONSTRAINT fk_models_provider FOREIGN KEY (provider_id) REFERENCES model_providers (id) ON DELETE CASCADE,
  CONSTRAINT chk_models_status CHECK (status IN ('available','unavailable','rate_limited')),
  CONSTRAINT chk_models_context_length CHECK (context_length > 0),
  CONSTRAINT chk_models_input_price CHECK (input_price >= 0),
  CONSTRAINT chk_models_output_price CHECK (output_price >= 0)
);
CREATE INDEX idx_models_provider_id ON models (provider_id);
CREATE INDEX idx_models_status ON models (status);

-- ----------------------------------------------------------------------------
-- 3. Prompt 编排（Prompt → 版本）
-- ----------------------------------------------------------------------------

CREATE TABLE prompts (
  id INTEGER NOT NULL,
  name VARCHAR(200) NOT NULL,
  description VARCHAR(500),
  category VARCHAR(50) NOT NULL DEFAULT 'general',
  tags JSON,
  content TEXT NOT NULL,
  variables JSON,
  version VARCHAR(50) NOT NULL DEFAULT 'v0.1',
  status VARCHAR(50) NOT NULL DEFAULT 'draft',
  created_by VARCHAR(100),
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  CONSTRAINT chk_prompts_status CHECK (status IN ('draft','published'))
);
CREATE INDEX idx_prompts_category ON prompts (category);
CREATE INDEX idx_prompts_status ON prompts (status);

CREATE TABLE prompt_versions (
  id INTEGER NOT NULL,
  prompt_id BIGINT NOT NULL,
  version VARCHAR(50) NOT NULL,
  content TEXT NOT NULL,
  changelog VARCHAR(500),
  is_current BOOLEAN NOT NULL DEFAULT 0,
  published_by VARCHAR(100),
  published_at DATETIME,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  CONSTRAINT ux_prompt_versions_prompt_version UNIQUE (prompt_id, version),
  CONSTRAINT fk_prompt_versions_prompt FOREIGN KEY (prompt_id) REFERENCES prompts (id) ON DELETE CASCADE
);

-- ----------------------------------------------------------------------------
-- 4. 知识库 RAG（知识库 → 文档 → 分段）
-- ----------------------------------------------------------------------------

CREATE TABLE knowledge_bases (
  id INTEGER NOT NULL,
  name VARCHAR(200) NOT NULL,
  description VARCHAR(500),
  status VARCHAR(50) NOT NULL DEFAULT 'empty',
  document_count INTEGER NOT NULL DEFAULT 0,
  segment_count INTEGER NOT NULL DEFAULT 0,
  embedding_model VARCHAR(100) NOT NULL DEFAULT 'text-embedding-ada-002',
  chunk_method VARCHAR(20) NOT NULL DEFAULT 'fixed',
  chunk_size INTEGER NOT NULL DEFAULT 500,
  chunk_overlap INTEGER NOT NULL DEFAULT 50,
  retrieval_strategy VARCHAR(20) NOT NULL DEFAULT 'hybrid',
  top_k INTEGER NOT NULL DEFAULT 5,
  similarity_threshold FLOAT NOT NULL DEFAULT 0.7,
  created_by VARCHAR(100),
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  CONSTRAINT chk_knowledge_bases_status CHECK (status IN ('empty','indexing','ready','error')),
  CONSTRAINT chk_knowledge_bases_document_count CHECK (document_count >= 0),
  CONSTRAINT chk_knowledge_bases_segment_count CHECK (segment_count >= 0),
  CONSTRAINT chk_knowledge_bases_chunk_method CHECK (chunk_method IN ('fixed','sentence','paragraph')),
  CONSTRAINT chk_knowledge_bases_chunk_size CHECK (chunk_size > 0),
  CONSTRAINT chk_knowledge_bases_chunk_overlap CHECK (chunk_overlap >= 0 AND chunk_overlap < chunk_size),
  CONSTRAINT chk_knowledge_bases_retrieval_strategy CHECK (retrieval_strategy IN ('vector','fulltext','hybrid')),
  CONSTRAINT chk_knowledge_bases_top_k CHECK (top_k > 0),
  CONSTRAINT chk_knowledge_bases_similarity_threshold CHECK (similarity_threshold >= 0 AND similarity_threshold <= 1)
);
CREATE INDEX idx_knowledge_bases_status ON knowledge_bases (status);

CREATE TABLE documents (
  id INTEGER NOT NULL,
  knowledge_base_id BIGINT NOT NULL,
  file_name VARCHAR(500) NOT NULL,
  file_type VARCHAR(50) NOT NULL,
  file_size_bytes BIGINT NOT NULL DEFAULT 0,
  minio_path VARCHAR(1000),
  status VARCHAR(50) NOT NULL DEFAULT 'pending',
  segment_count INTEGER NOT NULL DEFAULT 0,
  word_count INTEGER NOT NULL DEFAULT 0,
  error_message TEXT,
  uploaded_by VARCHAR(100),
  processed_at DATETIME,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  CONSTRAINT fk_documents_knowledge_base FOREIGN KEY (knowledge_base_id) REFERENCES knowledge_bases (id) ON DELETE CASCADE,
  CONSTRAINT chk_documents_file_type CHECK (file_type IN ('pdf','docx','md','txt','html','csv')),
  CONSTRAINT chk_documents_status CHECK (status IN ('pending','processing','completed','failed')),
  CONSTRAINT chk_documents_file_size_bytes CHECK (file_size_bytes >= 0),
  CONSTRAINT chk_documents_segment_count CHECK (segment_count >= 0),
  CONSTRAINT chk_documents_word_count CHECK (word_count >= 0)
);
CREATE INDEX idx_documents_knowledge_base_id ON documents (knowledge_base_id);

CREATE TABLE segments (
  id INTEGER NOT NULL,
  knowledge_base_id BIGINT NOT NULL,
  document_id BIGINT NOT NULL,
  position INTEGER NOT NULL,
  content TEXT NOT NULL,
  word_count INTEGER NOT NULL DEFAULT 0,
  token_count INTEGER NOT NULL DEFAULT 0,
  keywords JSON,
  hit_count INTEGER NOT NULL DEFAULT 0,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  CONSTRAINT ux_segments_document_position UNIQUE (document_id, position),
  CONSTRAINT fk_segments_knowledge_base FOREIGN KEY (knowledge_base_id) REFERENCES knowledge_bases (id) ON DELETE CASCADE,
  CONSTRAINT fk_segments_document FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE,
  CONSTRAINT chk_segments_position CHECK (position >= 0),
  CONSTRAINT chk_segments_word_count CHECK (word_count >= 0),
  CONSTRAINT chk_segments_token_count CHECK (token_count >= 0),
  CONSTRAINT chk_segments_hit_count CHECK (hit_count >= 0)
);
CREATE INDEX idx_segments_knowledge_base_id ON segments (knowledge_base_id);

-- ----------------------------------------------------------------------------
-- 5. 工具
-- ----------------------------------------------------------------------------

CREATE TABLE tools (
  id INTEGER NOT NULL,
  name VARCHAR(200) NOT NULL,
  description TEXT,
  type VARCHAR(50) NOT NULL,
  status VARCHAR(50) NOT NULL DEFAULT 'disabled',
  config JSON,
  function_definition JSON,
  call_count_7d INTEGER NOT NULL DEFAULT 0,
  success_rate DECIMAL(5,2) NOT NULL DEFAULT 0,
  avg_latency INTEGER NOT NULL DEFAULT 0,
  created_by VARCHAR(100),
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  CONSTRAINT ux_tools_name UNIQUE (name),
  CONSTRAINT chk_tools_type CHECK (type IN ('builtin','http_api','custom_function')),
  CONSTRAINT chk_tools_status CHECK (status IN ('enabled','disabled','error')),
  CONSTRAINT chk_tools_call_count_7d CHECK (call_count_7d >= 0),
  CONSTRAINT chk_tools_success_rate CHECK (success_rate >= 0 AND success_rate <= 100),
  CONSTRAINT chk_tools_avg_latency CHECK (avg_latency >= 0)
);

-- ----------------------------------------------------------------------------
-- 6. Agent 与版本
-- ----------------------------------------------------------------------------

CREATE TABLE agents (
  id INTEGER NOT NULL,
  name VARCHAR(200) NOT NULL,
  description TEXT,
  type VARCHAR(50) NOT NULL,
  status VARCHAR(50) NOT NULL DEFAULT 'draft',
  model_id BIGINT,
  config JSON,
  success_rate DECIMAL(5,2) NOT NULL DEFAULT 0,
  call_count_7d INTEGER NOT NULL DEFAULT 0,
  version VARCHAR(50) NOT NULL DEFAULT 'v0.1',
  created_by VARCHAR(100),
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  CONSTRAINT fk_agents_model FOREIGN KEY (model_id) REFERENCES models (id) ON DELETE SET NULL,
  CONSTRAINT chk_agents_type CHECK (type IN ('conversation','tool','analysis','creative','workflow')),
  CONSTRAINT chk_agents_status CHECK (status IN ('active','inactive','error','draft')),
  CONSTRAINT chk_agents_success_rate CHECK (success_rate >= 0 AND success_rate <= 100),
  CONSTRAINT chk_agents_call_count_7d CHECK (call_count_7d >= 0)
);
CREATE INDEX idx_agents_model_id ON agents (model_id);
CREATE INDEX idx_agents_status ON agents (status);

CREATE TABLE agent_versions (
  id INTEGER NOT NULL,
  agent_id BIGINT NOT NULL,
  version VARCHAR(50) NOT NULL,
  config JSON,
  changelog VARCHAR(500),
  is_current BOOLEAN NOT NULL DEFAULT 0,
  published_by VARCHAR(100),
  published_at DATETIME,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  CONSTRAINT ux_agent_versions_agent_version UNIQUE (agent_id, version),
  CONSTRAINT fk_agent_versions_agent FOREIGN KEY (agent_id) REFERENCES agents (id) ON DELETE CASCADE
);

-- ----------------------------------------------------------------------------
-- 7. 单例唯一约束（D5）：SQLite 部分唯一索引
-- ----------------------------------------------------------------------------

CREATE UNIQUE INDEX ux_models_default ON models (is_default) WHERE is_default = 1;
CREATE UNIQUE INDEX ux_prompt_versions_current ON prompt_versions (prompt_id) WHERE is_current = 1;
CREATE UNIQUE INDEX ux_agent_versions_current ON agent_versions (agent_id) WHERE is_current = 1;
