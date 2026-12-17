# 数据库设计计划书（Database Plan）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 文档版本：V1.0 ｜ 编写日期：2026-12-17 ｜ 状态：待评审
> 需求依据：`docs/prd/PROJECT_SPEC_V2.md`（V2.0）第 3、5.2、5.4、7、8、10.3 章
> 关联计划：`architecture-plan.md`、`rbac-plan.md`、各业务模块 `*-plan.md`
> 文档性质：**设计计划书，不含实现代码与 DDL**；概念模型 = 类图（Mermaid classDiagram），物理模型 = ER 模型（Mermaid erDiagram）。

**Goal:** 建立辰光 Agent 平台全域数据库基线：一份概念模型（类图）与一份物理模型（ER 模型），覆盖全部 15 张表，并明确 V2 RBAC 不新增/不修改表结构、仅重构种子数据。

**Architecture:** 单一关系型数据库（本地 SQLite、生产可选 MySQL 8.4），全部业务表继承统一审计字段 `id / created_at / updated_at`；RBAC 采用标准五表模型（用户/角色/权限 + 用户角色/角色权限关联表）；业务域按“供应商-模型- Agent”“Prompt-版本”“知识库-文档-分段”“工具”四组聚合组织；关联关系由 SQLAlchemy 2.0 ORM 定义，`ON DELETE CASCADE / SET NULL` 维护聚合边界。

**Tech Stack:** SQLAlchemy 2.0 Async（类型化 `Mapped`/`mapped_column`）、SQLite（`sqlite+aiosqlite`，本地默认）、MySQL 8.4（可选）、Alembic（迁移）、`bootstrap_db.py`（建库/迁移/损坏重建）、`init_data.py`（幂等种子）。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`

## 全局约束（Global Constraints）

- 表总数固定为 **15 张**：`users`、`roles`、`permissions`、`user_roles`、`role_permissions`、`model_providers`、`models`、`prompts`、`prompt_versions`、`knowledge_bases`、`documents`、`segments`、`tools`、`agents`、`agent_versions`。
- V2 **不新增、不删除、不修改任何表结构**：复用 `users.is_superuser` 等既有字段；仅重构 `init_data.py` 的权限码、角色、角色绑定与账号种子（PRD 第 3 章结论 1）。
- 主键：统一 `id`，类型 `BigInteger` 并在 SQLite 下使用 `with_variant(Integer, "sqlite")` 以支持自增。
- 审计字段：所有实体表含 `created_at`、`updated_at`（`DateTime`，数据库默认 `now()`，更新时自动刷新）；两张关联表仅含复合主键，不含审计字段。
- 关联表复合主键天然防重复：`user_roles(user_id, role_id)`、`role_permissions(role_id, permission_id)`；外键均 `ON DELETE CASCADE`。
- 唯一约束：`users.username`、`users.email`、`roles.code`、`permissions.code`、`models.model_id`、`tools.name`。
- 关联删除策略：供应商 → 模型 `CASCADE`；模型 → Agent `SET NULL`；Prompt → 版本 `CASCADE`；知识库 → 文档 `CASCADE`；文档 → 分段 `CASCADE`；Agent → 版本 `CASCADE`。
- JSON 列仅用于无搜索需求的配置/标签/变量（`prompts.tags`、`prompts.variables`、`tools.config`、`tools.function_definition`、`agents.config`、`agent_versions.config`）。
- 金额/比率使用 `Numeric`：价格 `Numeric(10,6)`，成功率 `Numeric(5,2)`。
- 本计划书不含 SQL DDL 与 Python 代码；字段实现以 ORM 定义为准，文档与 ORM 冲突时以先修正文档再改代码为原则。

## Review Focus

- SQLite 连接默认未开启 `PRAGMA foreign_keys=ON`，`ON DELETE CASCADE / SET NULL` 可能不生效：删除角色后 `role_permissions` 可能残留、删除模型后 `agents.model_id` 可能悬空。实施时必须在 `src/infra/database.py` 为 SQLite 连接注册开启外键约束的事件监听；否则级联只依赖 ORM 关系配置，覆盖不全。
- 删除供应商会级联删除其下全部模型（`models.provider_id ON DELETE CASCADE`），同时这些模型被 Agent 引用时 `agents.model_id` 置空；删除前必须在前端二次确认并提示影响范围，避免误删导致 Agent 绑定丢失。
- 删除知识库级联删除文档与分段，但 MinIO 中的原始文件不会自动清理，会留下孤儿对象；删除知识库/文档时 Service 层需同步清理对象存储并容忍对象不存在。
- `init_data.py` 现有 `seed_auth` 以 `User` 表是否有数据作为整体开关；存量库已有用户时会跳过新的权限码/角色写入。重构时必须改为按业务键（权限码/角色 code）分别幂等对齐，或提供存量库升级说明。
- 唯一约束冲突：重复写入用户名、邮箱、角色编码、权限编码、模型标识、工具名时应返回明确业务错误，而不是数据库原生异常 500。
- 两位小数成功率 `Numeric(5,2)` 在 SQLite 中按浮点存储，展示/比较时按 `DECIMAL` 语义四舍五入；价格 `Numeric(10,6)` 避免用二进制浮点直接累加。
- 外键列在 MySQL 不会自动建索引：`models.provider_id`、`prompt_versions.prompt_id`、`documents.knowledge_base_id`、`segments.knowledge_base_id`、`segments.document_id`、`agents.model_id`、`agent_versions.agent_id` 建议补充普通索引（随迁移创建，不改字段）。
- 删除 Prompt/Agent 时 ORM `cascade="all, delete-orphan"` 与外键 `ON DELETE CASCADE` 同时存在，需确认不会触发重复删除或性能问题。
- 关联表无审计字段属有意设计；不得因“统一审计字段”而给 `user_roles`/`role_permissions` 增列。

---

## 1. 设计范围与建模方法

### 1.1 文档定位

- **概念模型（类图）**：面向业务人员与开发评审，描述实体、核心属性与实体间关系（1:1 / 1:N / M:N），不涉及物理列类型与索引。
- **物理模型（ER 图）**：面向实现与 DBA，描述全部 15 张表的列、类型、主键、唯一键、外键与级联动作。
- 两者与 ORM 定义（`src/modules/*/model.py`）保持逐字段一致。

### 1.2 建模约定

| 约定 | 说明 |
|------|------|
| 命名 | 表名小写复数 `snake_case`；列名小写 `snake_case`；外键 `<实体>_id` |
| 主键 | `id` 自增 `BIGINT`（SQLite 变体 `INTEGER`） |
| 时间 | `created_at`、`updated_at`；业务时间 `last_login`、`published_at`、`processed_at` 可空 |
| 枚举 | 以 `VARCHAR` 存储英文枚举值，不建字典表；取值范围在各表说明中列出 |
| 布尔 | `BOOLEAN`，默认值由 ORM 侧给出（如 `is_active=true`、`is_superuser=false`、`is_default=false`） |
| JSON | `JSON` 列，结构由对应 Pydantic Schema/接口契约约束 |
| 字符串长度 | 用户名 50、邮箱 100、角色/权限编码 100、名称 100–200、描述 200–500、路径 1000、内容/密钥 `TEXT` |

## 2. 概念模型（类图）

```mermaid
classDiagram
    class User {
        +int id
        +string username
        +string email
        +string hashed_password
        +bool is_active
        +bool is_superuser
        +datetime last_login
        +datetime created_at
        +datetime updated_at
    }

    class Role {
        +int id
        +string code
        +string name
        +string description
        +datetime created_at
        +datetime updated_at
    }

    class Permission {
        +int id
        +string code
        +string name
        +string description
        +datetime created_at
        +datetime updated_at
    }

    class ModelProvider {
        +int id
        +string name
        +string type
        +string status
        +string endpoint
        +string api_key
        +string description
    }

    class LLMModel {
        +int id
        +string name
        +string model_id
        +int provider_id
        +string capabilities
        +int context_length
        +string status
        +decimal input_price
        +decimal output_price
        +string currency
        +bool is_default
        +string description
    }

    class Prompt {
        +int id
        +string name
        +string description
        +string category
        +json tags
        +text content
        +json variables
        +string version
        +string status
        +string created_by
    }

    class PromptVersion {
        +int id
        +int prompt_id
        +string version
        +text content
        +string changelog
        +bool is_current
        +string published_by
        +datetime published_at
    }

    class KnowledgeBase {
        +int id
        +string name
        +string description
        +string status
        +int document_count
        +int segment_count
        +string embedding_model
        +string chunk_method
        +int chunk_size
        +int chunk_overlap
        +string retrieval_strategy
        +int top_k
        +float similarity_threshold
        +string created_by
    }

    class Document {
        +int id
        +int knowledge_base_id
        +string file_name
        +string file_type
        +string file_size
        +string minio_path
        +string status
        +int segment_count
        +int word_count
        +text error_message
        +string uploaded_by
        +datetime processed_at
    }

    class Segment {
        +int id
        +int knowledge_base_id
        +int document_id
        +int position
        +text content
        +int word_count
        +int token_count
        +int hit_count
    }

    class Tool {
        +int id
        +string name
        +text description
        +string type
        +string status
        +json config
        +json function_definition
        +int call_count_7d
        +decimal success_rate
        +int avg_latency
        +string created_by
    }

    class Agent {
        +int id
        +string name
        +text description
        +string type
        +string status
        +int model_id
        +json config
        +decimal success_rate
        +int call_count_7d
        +string version
        +string created_by
    }

    class AgentVersion {
        +int id
        +int agent_id
        +string version
        +json config
        +string changelog
        +bool is_current
        +string published_by
        +datetime published_at
    }

    User "0..*" -- "0..*" Role : 拥有（user_roles）
    Role "0..*" -- "0..*" Permission : 拥有（role_permissions）
    ModelProvider "1" -- "0..*" LLMModel : 提供
    LLMModel "0..1" -- "0..*" Agent : 被绑定（model_id）
    Prompt "1" *-- "0..*" PromptVersion : 版本快照
    KnowledgeBase "1" *-- "0..*" Document : 包含文档
    Document "1" *-- "0..*" Segment : 切分为分段
    KnowledgeBase "1" -- "0..*" Segment : 归属知识库
    Agent "1" *-- "0..*" AgentVersion : 版本快照
```

### 2.1 核心领域解读

| 领域 | 聚合根 | 关键关系 | 说明 |
|------|--------|----------|------|
| 认证与授权（RBAC） | `User` / `Role` / `Permission` | 用户 ↔ 角色 M:N；角色 ↔ 权限 M:N | 权限码是授权最小单元；超级管理员由 `users.is_superuser=true` 表达，不建角色 |
| 模型接入 | `ModelProvider` → `LLMModel` | 供应商 1:N 模型；模型 1:N Agent（可空） | 模型强依赖供应商；Agent 绑定模型可空（草稿可不绑定） |
| Prompt 编排 | `Prompt` → `PromptVersion` | 1:N，版本快照保存 `content` 与 `config` 类字段 | 删除 Prompt 级联删除全部版本 |
| 知识库 RAG | `KnowledgeBase` → `Document` → `Segment` | 三段式 1:N；`Segment` 同时冗余 `knowledge_base_id` 便于按库查询/统计 | 知识库维护 `document_count`/`segment_count` 冗余计数 |
| 工具 | `Tool` | 独立聚合，无外键依赖 | `config`、`function_definition` 为 JSON，因类型而异 |
| Agent | `Agent` → `AgentVersion` | 1:N 版本快照；`agents.config` 保存当前完整配置 | 发布生成版本快照，回滚切换 `is_current` |

## 3. 物理模型（ER 模型）

```mermaid
erDiagram
    USERS {
        bigint id PK
        string username UK "唯一，索引"
        string email UK "唯一，索引"
        string hashed_password "bcrypt 哈希"
        bool is_active "默认 true"
        bool is_superuser "默认 false"
        datetime last_login "可空"
        datetime created_at
        datetime updated_at
    }

    ROLES {
        bigint id PK
        string code UK "角色编码 admin/operator/viewer"
        string name
        string description "可空"
        datetime created_at
        datetime updated_at
    }

    PERMISSIONS {
        bigint id PK
        string code UK "模块:操作，共48个"
        string name
        string description "可空"
        datetime created_at
        datetime updated_at
    }

    USER_ROLES {
        bigint user_id PK,FK "users.id CASCADE"
        bigint role_id PK,FK "roles.id CASCADE"
    }

    ROLE_PERMISSIONS {
        bigint role_id PK,FK "roles.id CASCADE"
        bigint permission_id PK,FK "permissions.id CASCADE"
    }

    MODEL_PROVIDERS {
        bigint id PK
        string name "供应商名称"
        string type "openai/anthropic/aliyun/azure/local/custom"
        string status "connected/disconnected/error"
        string endpoint "API 端点"
        text api_key "可空，加密存储"
        string description "可空"
        datetime created_at
        datetime updated_at
    }

    MODELS {
        bigint id PK
        string name "显示名称"
        string model_id UK "模型标识符"
        bigint provider_id FK "model_providers.id CASCADE"
        string capabilities "可空，逗号分隔"
        int context_length "默认4096"
        string status "available/unavailable/rate_limited"
        decimal input_price "Numeric(10,6)"
        decimal output_price "Numeric(10,6)"
        string currency "默认USD"
        bool is_default "默认false"
        text description "可空"
        datetime created_at
        datetime updated_at
    }

    PROMPTS {
        bigint id PK
        string name
        string description "可空"
        string category "默认general"
        json tags "可空，标签数组"
        text content "Prompt正文"
        json variables "可空，变量定义"
        string version "默认v0.1"
        string status "draft/published"
        string created_by "可空"
        datetime created_at
        datetime updated_at
    }

    PROMPT_VERSIONS {
        bigint id PK
        bigint prompt_id FK "prompts.id CASCADE"
        string version
        text content "版本内容快照"
        string changelog "可空"
        bool is_current "默认false"
        string published_by "可空"
        datetime published_at "可空"
        datetime created_at
        datetime updated_at
    }

    KNOWLEDGE_BASES {
        bigint id PK
        string name
        string description "可空"
        string status "empty/indexing/ready/error"
        int document_count "默认0"
        int segment_count "默认0"
        string embedding_model "默认text-embedding-ada-002"
        string chunk_method "fixed/sentence/paragraph"
        int chunk_size "默认500"
        int chunk_overlap "默认50"
        string retrieval_strategy "vector/fulltext/hybrid"
        int top_k "默认5"
        float similarity_threshold "默认0.7"
        string created_by "可空"
        datetime created_at
        datetime updated_at
    }

    DOCUMENTS {
        bigint id PK
        bigint knowledge_base_id FK "knowledge_bases.id CASCADE"
        string file_name
        string file_type "pdf/docx/md/txt/html/csv"
        string file_size "可空"
        string minio_path "可空"
        string status "pending/processing/completed/failed"
        int segment_count "默认0"
        int word_count "默认0"
        text error_message "可空"
        string uploaded_by "可空"
        datetime processed_at "可空"
        datetime created_at
        datetime updated_at
    }

    SEGMENTS {
        bigint id PK
        bigint knowledge_base_id FK "knowledge_bases.id CASCADE"
        bigint document_id FK "documents.id CASCADE"
        int position "文档内序号"
        text content
        int word_count "默认0"
        int token_count "默认0"
        int hit_count "默认0"
        datetime created_at
        datetime updated_at
    }

    TOOLS {
        bigint id PK
        string name UK
        text description "可空"
        string type "builtin/http_api/custom_function"
        string status "enabled/disabled/error"
        json config "可空"
        json function_definition "可空，OpenAI Function Calling 格式"
        int call_count_7d "默认0"
        decimal success_rate "Numeric(5,2)"
        int avg_latency "默认0，ms"
        string created_by "可空"
        datetime created_at
        datetime updated_at
    }

    AGENTS {
        bigint id PK
        string name
        text description "可空"
        string type "conversation/tool/analysis/creative/workflow"
        string status "active/inactive/error/draft"
        bigint model_id FK "models.id SET NULL，可空"
        json config "可空，完整配置"
        decimal success_rate "Numeric(5,2)"
        int call_count_7d "默认0"
        string version "默认v0.1"
        string created_by "可空"
        datetime created_at
        datetime updated_at
    }

    AGENT_VERSIONS {
        bigint id PK
        bigint agent_id FK "agents.id CASCADE"
        string version
        json config "可空，配置快照"
        string changelog "可空"
        bool is_current "默认false"
        string published_by "可空"
        datetime published_at "可空"
        datetime created_at
        datetime updated_at
    }

    USERS ||--o{ USER_ROLES : "拥有角色"
    ROLES ||--o{ USER_ROLES : "被授予用户"
    ROLES ||--o{ ROLE_PERMISSIONS : "拥有权限"
    PERMISSIONS ||--o{ ROLE_PERMISSIONS : "被授予角色"
    MODEL_PROVIDERS ||--o{ MODELS : "提供模型"
    MODELS |o--o{ AGENTS : "被 Agent 绑定"
    PROMPTS ||--o{ PROMPT_VERSIONS : "版本快照"
    KNOWLEDGE_BASES ||--o{ DOCUMENTS : "包含文档"
    DOCUMENTS ||--o{ SEGMENTS : "切分为分段"
    KNOWLEDGE_BASES ||--o{ SEGMENTS : "归属知识库"
    AGENTS ||--o{ AGENT_VERSIONS : "版本快照"
```

## 4. 数据字典与表说明

### 4.1 表清单

| # | 表名 | 中文名 | 主键 | 唯一键 | 外键（删除动作） | 种子数据（`init_data.py`） |
|---|------|--------|------|--------|------------------|---------------------------|
| 1 | `users` | 用户表 | `id` | `username`、`email` | — | `admin / 123456`，`is_superuser=true` |
| 2 | `roles` | 角色表 | `id` | `code` | — | `admin`、`operator`、`viewer`（3 个） |
| 3 | `permissions` | 权限表 | `id` | `code` | — | 48 个权限码 |
| 4 | `user_roles` | 用户角色关联 | `(user_id, role_id)` | — | `user_id→users.id CASCADE`；`role_id→roles.id CASCADE` | admin 用户绑定 admin 角色 |
| 5 | `role_permissions` | 角色权限关联 | `(role_id, permission_id)` | — | `role_id→roles.id CASCADE`；`permission_id→permissions.id CASCADE` | admin 48、operator 34、viewer 9 |
| 6 | `model_providers` | 模型供应商 | `id` | — | — | 5 个演示供应商 |
| 7 | `models` | 大语言模型 | `id` | `model_id` | `provider_id→model_providers.id CASCADE` | 10 个演示模型 |
| 8 | `prompts` | Prompt 模板 | `id` | — | — | 4 个演示 Prompt |
| 9 | `prompt_versions` | Prompt 版本 | `id` | — | `prompt_id→prompts.id CASCADE` | 每个 Prompt 1 个初始版本 |
| 10 | `knowledge_bases` | 知识库 | `id` | — | — | 3 个演示知识库 |
| 11 | `documents` | 知识库文档 | `id` | — | `knowledge_base_id→knowledge_bases.id CASCADE` | 4 篇演示文档 |
| 12 | `segments` | 文档分段 | `id` | — | `knowledge_base_id→knowledge_bases.id CASCADE`；`document_id→documents.id CASCADE` | 8 个演示分段 |
| 13 | `tools` | 工具 | `id` | `name` | — | 4 个演示工具 |
| 14 | `agents` | Agent | `id` | — | `model_id→models.id SET NULL`（可空） | 4 个演示 Agent |
| 15 | `agent_versions` | Agent 版本 | `id` | — | `agent_id→agents.id CASCADE` | 每个 Agent 1 个初始版本 |

> 种子数量为当前 `init_data.py` 演示数据基线；`init_data.py` 幂等，重复执行不重复写入。

### 4.2 枚举取值

| 表.列 | 取值 | 默认值 |
|-------|------|--------|
| `model_providers.type` | `openai` / `anthropic` / `aliyun` / `azure` / `local` / `custom` | 必填 |
| `model_providers.status` | `connected` / `disconnected` / `error` | `disconnected` |
| `models.status` | `available` / `unavailable` / `rate_limited` | `available` |
| `prompts.status` | `draft` / `published` | `draft` |
| `knowledge_bases.status` | `empty` / `indexing` / `ready` / `error` | `empty` |
| `knowledge_bases.chunk_method` | `fixed` / `sentence` / `paragraph` | `fixed` |
| `knowledge_bases.retrieval_strategy` | `vector` / `fulltext` / `hybrid` | `hybrid` |
| `documents.status` | `pending` / `processing` / `completed` / `failed` | `pending` |
| `tools.type` | `builtin` / `http_api` / `custom_function` | 必填 |
| `tools.status` | `enabled` / `disabled` / `error` | `disabled` |
| `agents.type` | `conversation` / `tool` / `analysis` / `creative` / `workflow` | 必填 |
| `agents.status` | `active` / `inactive` / `error` / `draft` | `draft` |

### 4.3 关键约束与索引设计

| 表.列 | 约束类型 | 说明 |
|-------|----------|------|
| `users.username` | UNIQUE + INDEX | 登录名唯一；重复创建返回业务错误 |
| `users.email` | UNIQUE + INDEX | 邮箱唯一 |
| `roles.code` | UNIQUE | 角色编码唯一 |
| `permissions.code` | UNIQUE | 权限码唯一（如 `agent:delete`） |
| `models.model_id` | UNIQUE | 模型标识唯一（如 `gpt-4o`） |
| `tools.name` | UNIQUE | 工具名称唯一 |
| `user_roles(user_id, role_id)` | 复合主键 | 防止同一用户重复绑定同一角色 |
| `role_permissions(role_id, permission_id)` | 复合主键 | 防止同一角色重复绑定同一权限 |
| `models.provider_id` | 外键 + 建议普通索引 | 按供应商筛选模型 |
| `agents.model_id` | 外键（可空）+ 建议普通索引 | 模型删除时置空 |
| `prompt_versions.prompt_id` | 外键 + 建议普通索引 | 按 Prompt 查询版本 |
| `documents.knowledge_base_id` | 外键 + 建议普通索引 | 按知识库查询文档 |
| `segments.knowledge_base_id` / `segments.document_id` | 外键 + 建议普通索引 | 按库/文档查询分段 |
| `agent_versions.agent_id` | 外键 + 建议普通索引 | 按 Agent 查询版本 |

### 4.4 V2 RBAC 对数据库的影响

| 影响项 | 结论 |
|--------|------|
| 表结构 | **无变更**：`users.is_superuser`、`roles`、`permissions`、`user_roles`、`role_permissions` 已满足授权模型 |
| 索引/约束 | 无必须新增；可选补充 4.3 中“建议普通索引” |
| 数据初始化 | 重构 `init_data.py`：写入 48 个权限码、3 个角色、对应角色绑定；保留并确保 `admin` 账号为 `is_superuser=true` |
| 存量库升级 | 需删除旧内置权限码（`user:list`、`role:list`、`role:assign`、`permission:list`、`agent:*`、`model:*`、`prompt:*`、`knowledge:*`、`tool:*`）并重绑内置角色；不得删除用户自定义权限码；迁移步骤与校验见 `rbac-plan.md` 第 5 章 |
| 迁移方式 | 结构无变化时不生成 Alembic 版本；若补充索引则单独生成迁移并验证 SQLite/MySQL 均可执行 |

### 4.5 数据一致性规则

| 规则 | 说明 |
|------|------|
| 跨表计数 | `knowledge_bases.document_count/segment_count` 为冗余计数，文档新增/删除、分段编辑/删除时由 Service 同步维护；出现偏差时以 `documents`/`segments` 实际行数为准 |
| 当前版本唯一 | 同一 `prompt_id` 下至多一个 `is_current=true` 的 `PromptVersion`；发布新版本时在同一事务内切换旧版本 `is_current=false`；`AgentVersion` 同理 |
| 默认模型唯一 | `models.is_default` 业务上应至多一个为 true；设为默认时在同一事务内清除其他模型的默认标记 |
| 版本号 | `prompts.version`、`agents.version` 为语义化版本字符串（如 `v1.0`、`v1.2`）；版本快照表记录每次发布 |
| 级联清理 | 删除知识库/文档时同步清理 MinIO 对象；删除用户/角色/权限时关联表随外键级联清理 |
| 事务边界 | 以 `get_db` 请求级会话为准；涉及多表写入（发布、回滚、分配角色/权限）在单个请求事务内完成 |

## 5. 任务分解（Tasks）

### Task 1: 核对 15 张表与 ORM 定义

**Files:**
- Review: `src/modules/user/model.py`、`role/model.py`、`permission/model.py`、`provider/model.py`、`model/model.py`、`prompt/model.py`、`knowledge/model.py`、`tool/model.py`、`agent/model.py`
- Create: `docs/design/plans/database-plan.md` 第 3、4 章（初稿已完成）

**Interfaces:**
- Consumes: 各模块 ORM 的 `Mapped`/`mapped_column` 定义、`src/core/base_model.py` 的 `BaseModel`/`TimestampMixin`
- Produces: 15 张表的字段字典、枚举取值、约束与级联策略基线

- [ ] **Step 1: 逐表核对字段**

将本文 ER 图中的每个字段与 ORM 源码逐一比对（字段名、可空、默认值、长度、数值精度、外键动作），记录差异并修正文档或标注。

- [ ] **Step 2: 核对关联表与级联动作**

确认 `user_roles`、`role_permissions` 复合主键；确认 `prompts→prompt_versions`、`knowledge_bases→documents→segments`、`agents→agent_versions` 的 `CASCADE`，以及 `models→agents` 的 `SET NULL`。

- [ ] **Step 3: 验证**

对照本文第 4.1 节表清单，确认 15 张表全部有 ER 图节点与表说明。预期结果：无遗漏表、无多余表。

- [ ] **Step 4: 提交**

文档纳入本次提交；若发现 ORM 与文档不一致，先修正文档再另行记录代码问题。

### Task 2: 概念模型（类图）定稿

**Files:**
- Create: `docs/design/plans/database-plan.md` 第 2 章
- Review: `docs/design/plans/architecture-plan.md` 第 3.3 节模块依赖规则

**Interfaces:**
- Consumes: Task 1 核对的字段与关系清单
- Produces: 领域聚合边界、实体关系基数（M:N、1:N、0..1:N）约定

- [ ] **Step 1: 编写类图**

按 `User`、`Role`、`Permission`、`ModelProvider`、`LLMModel`、`Prompt`、`PromptVersion`、`KnowledgeBase`、`Document`、`Segment`、`Tool`、`Agent`、`AgentVersion` 13 个实体编写 Mermaid classDiagram，并标注 9 条关联线及基数。

- [ ] **Step 2: 自检**

确认类图中的每个属性都在 ER 图中存在；确认关联表以 `拥有（user_roles）`/`拥有（role_permissions）` 形式表达，不单独建类。

- [ ] **Step 3: 评审**

邀请后端开发按类图口述一次数据流（用户授权、Agent 绑定模型、知识库上传到分段、Agent 发布回滚），确认与代码一致。

### Task 3: 物理模型（ER 模型）与数据字典定稿

**Files:**
- Create: `docs/design/plans/database-plan.md` 第 3、4 章
- Modify: `docs/design/plans/README.md`（写入数据库基线链接）

**Interfaces:**
- Consumes: Task 1、Task 2 结果
- Produces: 可供建表/迁移/评审使用的 ER 图、表清单、枚举、索引建议、V2 影响结论

- [ ] **Step 1: 编写 ER 图**

为 15 张表逐一列出列名、类型、PK/FK/UK 标记、可空语义与默认值说明，并补齐 11 条关系线。

- [ ] **Step 2: 核对 V2 无结构变更结论**

确认 `users.is_superuser` 已存在；确认 48 个权限码写入 `permissions` 不需新增列；确认 3 个角色写入 `roles` 不需新增列。

- [ ] **Step 3: 验证**

检查 ER 图语法可在支持 Mermaid 的 Markdown 预览工具中正常渲染；统计表数量为 15、关系线为 11。

- [ ] **Step 4: 提交**

文档纳入本次提交。

### Task 4: 索引、约束与迁移策略评审

**Files:**
- Create: `docs/design/plans/database-plan.md` 第 4.3、4.4、4.5 节
- Review: `src/infra/database.py`、`bootstrap_db.py`、`alembic/env.py`、`init_data.py`

**Interfaces:**
- Consumes: `init_data.py` 现有 `seed_auth` 逻辑、`bootstrap_db.py` 建库流程、`alembic` 配置
- Produces: SQLite 外键 PRAGMA 开启要求、级联清理规则、存量库升级说明、冗余计数维护规则

- [ ] **Step 1: 评审 SQLite 外键**

确认 SQLite 连接是否开启 `PRAGMA foreign_keys=ON`；若未开启，记录为实施任务并验证开启后级联行为（删除角色后关联表无残留、删除模型后 Agent `model_id` 为空）。

- [ ] **Step 2: 评审删除影响**

手工验证删除供应商、模型、知识库、Prompt、Agent 时级联范围符合第 4.5 节与 Review Focus 描述；确认 MinIO 对象清理策略。

- [ ] **Step 3: 评审存量升级路径**

按 `rbac-plan.md` 第 5 章列出旧权限码清理与角色重绑步骤，并确认重复执行 `init_data.py` 不报错、不产生重复行。

- [ ] **Step 4: 评审迁移**

确认结构无变更时不生成 Alembic 版本；如采纳索引建议，生成迁移并在 SQLite（本地）与 MySQL（docker）各执行一次 `alembic upgrade head`。

### Task 5: 数据库设计评审与自查

**Files:**
- Review: `docs/design/plans/database-plan.md`
- Review: 全部模块计划书的“数据库设计”章节

**Interfaces:**
- Consumes: PRD V2 第 3、5.4、10.3 章
- Produces: 评审通过结论与问题清单

- [ ] **Step 1: 一致性核对**

确认各模块计划书引用的表名、字段名、外键动作与本计划书完全一致；确认无计划书新增第 16 张表（除非标注为后续需求并明确不属本期）。

- [ ] **Step 2: 覆盖核对**

确认 15 张表在 11 个模块计划书中均有归属（`auth`、`captcha` 无独立业务表或仅读 `users`）。

- [ ] **Step 3: 无代码核对**

确认本计划书不含 SQL DDL、Python/SQLAlchemy 代码或可执行脚本片段（Mermaid 图示除外）。

## 6. 验收标准

- [ ] 概念类图包含 13 个实体类、9 条关联关系，覆盖 15 张表（两张关联表以关系表达）。
- [ ] 物理 ER 图包含 15 张表、全部字段、PK/FK/UK 标记与 11 条关系线。
- [ ] 数据字典逐表说明清楚：用途、主键、唯一键、外键动作、种子数据量、枚举取值范围。
- [ ] 明确 V2 RBAC **不新增、不修改表结构**；仅种子数据变化。
- [ ] 级联删除、SQLite 外键 PRAGMA、MinIO 孤儿对象、存量库升级等风险均有明确应对。
- [ ] 全文无实现代码。
