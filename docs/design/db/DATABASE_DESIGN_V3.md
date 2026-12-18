# 辰光 Agent 平台 V3 数据库设计说明书

> 文档版本：V3.0 ｜ 编写日期：2026-12-18 ｜ 状态：待评审
> 需求依据：[PROJECT_SPEC_V3.md](../../prd/PROJECT_SPEC_V3.md)（V3.0）
> 上游设计：[database-plan.md](../plans/database-plan.md)（V2 计划书，V2 口径仍有效部分以本文为准）
> 事实来源：ORM 源码 `src/modules/*/model.py`、`src/core/base_model.py`、实际库 `chenguang.db`
> 设计方法：`database-schema-designer`（分析 → 设计 → 优化 → 迁移）
> 产物目录：`docs/design/db/`

---

## 1. 设计范围与结论摘要

### 1.1 设计范围

| 范围 | 说明 |
|------|------|
| **现状基线** | 已落地的 13 个实体、15 张表（用户/角色/权限 + 供应商/模型/Prompt/知识库/工具/Agent），逐字段与 ORM 核对 |
| **V3 本期决策** | PRD V3 第 8.3 节明确"留待后续数据库设计"的前端字段口径；RBAC 维持"无结构变更、仅种子数据"结论 |
| **V3.1 设计增量** | 面向生产完整性补齐（字段调整、外键索引、业务唯一约束、单例唯一约束、CHECK 约束），合并入目标基线 DDL |
| **规划预留** | PRD V3 F4/F5 未来模块（系统管理扩展、对话日志、数据统计）的**数据架构预留设计**（附录 B，非本期落地、不纳入本期迁移） |

**不在范围**：应用代码 / ORM / Alembic 版本文件 / `init_data.py` 改造（后续实施阶段处理）；F4/F5 的后端接口实现。

### 1.2 结论摘要

1. **基线核对**：现状 15 张表与 ORM 定义逐字段一致（详见 4.2 节）；V2 RBAC 不新增、不修改表结构（沿用 `users.is_superuser` + 5 张 RBAC 表）。
2. **待决字段决策**（PRD 8.3 节 5 项 + 其他前端派生字段）：

   | 字段 | 决策 | 落地方式 |
   |------|------|----------|
   | `segments.keywords` | **落库** | 新增 `segments.keywords JSON NULL`（D1） |
   | `models.call_count_7d`、`models.token_usage_7d` | **不落库，派生** | F5 统计上线后由调用明细/日汇总聚合；当前接口可返回 0 |
   | `prompts.usage_count` | **不落库，派生** | 由 F5 调用明细/统计聚合 |
   | `knowledge_bases.vector_count` | **不落库，派生** | 按向量库 / 分段统计换算 |
   | `knowledge_bases.storage_size` | **不落库，派生** | 由 `SUM(documents.file_size_bytes)` 聚合（配合 D2） |
   | `*_count` / `last_run` / `model_name` 等展示派生字段 | **不落库，派生** | JOIN / 统计聚合 / 格式化 |

3. **目标基线增量**（D1–D6，详见第 5 章）：
   - D1 `segments.keywords JSON NULL`；
   - D2 `documents.file_size`（VARCHAR 展示串）→ `file_size_bytes BIGINT`（字节数，展示层格式化）；
   - D3 补齐外键与高频查询索引（含 `user_roles.role_id`、`role_permissions.permission_id` 反向列）；
   - D4 业务唯一约束：`prompt_versions(prompt_id, version)`、`agent_versions(agent_id, version)`、`segments(document_id, position)`；
   - D5 单例约束：全表至多一个 `models.is_default=TRUE`；同一 Prompt/Agent 至多一个 `is_current=TRUE`；
   - D6 枚举与范围 CHECK 约束（状态/类型、价格与成功率非负、阈值区间、分块参数关系等）。
4. **验证结果**：`schema_v3_target_sqlite.sql` 已在内存库实测通过（15 表、约束、级联、单例唯一索引均生效）。
5. **后续演进建议**（非本期阻塞，见 5.4 节）：Agent 对 Prompt/知识库/工具的 JSON 内引用可规范化为外键 + 关联表；`model_providers.api_key` 应用层加密；SQLite 连接强制 `PRAGMA foreign_keys=ON`。

### 1.3 设计产物清单

| 文件 | 用途 |
|------|------|
| `DATABASE_DESIGN_V3.md` | 本文档：概念模型、数据字典、设计决策、迁移与验收 |
| `ddl/schema_v3_target_mysql.sql` | 目标基线完整 DDL（MySQL 8.4，15 表 + V3.1 增量已合入） |
| `ddl/schema_v3_target_sqlite.sql` | 目标基线完整 DDL（SQLite，已实测） |
| `ddl/migration_v3_1_mysql_up.sql` | MySQL UP（Expand：列/索引/唯一/单例/CHECK/类型与默认值对齐） |
| `ddl/migration_v3_1_mysql_contract.sql` | MySQL Contract（回填并上线后：收紧 `file_size_bytes`、删除旧列） |
| `ddl/migration_v3_1_mysql_down.sql` | MySQL 完整回滚脚本（含 `file_size` 恢复说明） |
| `ddl/migration_v3_1_sqlite_up.sql` / `_down.sql` | SQLite 开发库增量脚本（仅列/索引/唯一/单例，限制见 6.4） |
| `ddl/precheck_v3_1.sql` | 迁移前数据校验 SQL（覆盖 3 重复 + 3 单例 + 33 存量 CHECK） |
| `ddl/reserved_f4_f5_mysql.sql` | F4/F5 预留 10 张表的 DDL（规划，不执行） |
| `er/domain_er.mmd` | 基线 15 表 ER 图 Mermaid 源文件 |
| `er/reserved_f4_f5_er.mmd` | F4/F5 预留领域 ER 图 Mermaid 源文件 |
| `er/er_diagrams.html` | 本地 HTML 预览页（需联网加载固定版本 Mermaid CDN，含 SRI 校验） |

---

## 2. 设计原则与数据库约定

### 2.1 选型与部署口径

| 项 | 约定 |
|----|------|
| 本地开发 | SQLite 3.35+（`sqlite+aiosqlite:///./chenguang.db`）；每个连接必须开启 `PRAGMA foreign_keys=ON`，否则 `ON DELETE CASCADE / SET NULL` 不生效 |
| 生产目标 | MySQL 8.4（InnoDB，`utf8mb4` / `utf8mb4_0900_ai_ci`）；要求 8.0.16+ 以启用 CHECK 约束、8.0.13+ 以启用函数索引 |
| 时间口径 | 所有 `DATETIME` 存 UTC；统计日期 `DATE` 按 UTC 日界切分。MySQL 连接/服务端必须设置 `time_zone='+00:00'`（如连接初始化执行 `SET time_zone='+00:00'`），否则 `CURRENT_TIMESTAMP` 按会话时区写入；应用层统一以 UTC 写入，存量本地时间数据在实施前确认换算口径 |
| 访问模式 | OLTP 为主：规范化至 3NF；仅保留经评估的冗余（知识库计数、对话汇总） |
| 迁移 | 可逆、向后兼容；存量升级采用 Expand → Backfill → Contract |

### 2.2 命名与结构约定

| 约定 | 说明 |
|------|------|
| 表 / 列命名 | 小写 `snake_case`；表名复数；外键 `<实体>_id` |
| 主键 | `id`，`BIGINT` 自增（SQLite 用 `INTEGER PRIMARY KEY`）；关联表使用复合主键 |
| 审计字段 | 实体表统一 `created_at`、`updated_at`；日志型追加表（F5/F4 的 `audit_logs`、`conversation_turns`、`turn_trace_steps`）仅 `created_at`；两张 RBAC 关联表按 V2 计划书约定不含审计字段 |
| 枚举 | `VARCHAR` 存英文枚举值 + CHECK 约束，不建字典表 |
| 布尔 | `BOOLEAN`（MySQL 为 `TINYINT(1)`）；`is_` 前缀 |
| 金额/比率 | 金额 `DECIMAL`（模型单价 `DECIMAL(10,6)`，会话/统计费用 `DECIMAL(12,6)`/`(14,6)`）；比率 `DECIMAL(5,2)` 表示百分数 `[0,100]` |
| JSON | 仅用于无关系查询需求的配置/标签/变量/快照；不允许用于需要外键约束的实体引用 |
| 索引命名 | `idx_<表>_<列>`；唯一索引 `ux_<表>_<列>`；外键 `fk_<表>_<列>`；检查 `chk_<表>_<语义>` |

### 2.3 完整性分层

| 层 | 职责 | 示例 |
|----|------|------|
| 数据库（DDL） | 硬完整性：主键、唯一、外键与删除动作、CHECK、默认值、单例唯一 | 枚举值域、`chunk_overlap < chunk_size`、`is_current` 唯一 |
| 应用 Service / 事务 | 跨行一致性、业务规则、冗余计数维护、单例切换 | 发布新版本时事务内切换旧版本 `is_current=false`；`document_count/segment_count` 同步 |
| Pydantic Schema | 边界输入校验、字段格式与长度 | 请求体字段必填/范围、枚举可读错误 |

> 原则：**数据库兜底、应用表达业务错误**。CHECK 约束用于防御脏数据与脚本误写，不替代友好的业务错误提示。

### 2.4 与 ORM 现状的核对结论

- 现状 15 张表的字段名、可空性、长度、精度、外键删除动作与 `src/modules/*/model.py` 一致（4.2 节逐表核对）。
- ORM 中多数 `default=` 为 **Python 侧默认值**（非 DDL 默认）；目标 DDL 补充数据库侧 `DEFAULT`，提升裸 SQL/迁移脚本场景的安全性。
- ORM `TimestampMixin.updated_at` 通过 `onupdate=func.now()` 在应用侧维护；MySQL 目标 DDL 额外声明 `ON UPDATE CURRENT_TIMESTAMP`，双保险且不影响 ORM 写入。
- ORM 注解小瑕疵：`Prompt.tags` / `Prompt.variables` 注为 `dict | None`，实际存 JSON 数组（`list`）；不影响存储，建议后续实施时改注解（非结构变更）。

### 2.5 前置分析与规模假设

**需求与访问模式**（依据 PRD V3 第 6、9 章及前端页面）：

| 访问场景 | 频率 | 关键表 / 访问路径 | 索引支撑 |
|----------|------|------------------|----------|
| 登录与认证 | 高读 | `users` 按 `username` 查；`roles`/`permissions` 按用户 JOIN（`selectin`） | `ux_users_username`、RBAC 主键/唯一索引 |
| 管理端分页搜索 | 中读 | 各表按 `name`/`category`/`status` 过滤 + `created_at` 排序（LIKE '%kw%' 走全表扫描，数据量小可接受） | status/category 索引 |
| Agent 配置读取 | 中读 | `agents` JOIN `models`；`agent_versions` 按 `agent_id` | FK 索引 + `(agent_id, version)` 唯一索引 |
| 版本发布 / 回滚 | 低写 | `prompt_versions`/`agent_versions` 事务切换 `is_current` | 单例唯一索引 D5 兜底 |
| 知识库文档与分段 | 中读、批量写 | `documents` 按 `knowledge_base_id`；`segments` 按 `document_id`/`knowledge_base_id` | `idx_documents_knowledge_base_id`、`ux_segments_document_position`、`idx_segments_knowledge_base_id` |
| 删除主数据 | 低写 | 级联清理关联表/子表（需 `foreign_keys=ON`） | FK 索引保障级联检查性能 |
| 对话与统计（F5，未来） | 高写 + 聚合读 | 追加写 `conversations`/`conversation_turns`；按日聚合 `daily_usage_stats` | 见附录 B 预留索引 |

**SQL vs NoSQL 选型**：选择关系型数据库（SQLite 本地 / MySQL 8.4 生产）。原因：实体关系明确（1:N、M:N、外键级联）、需要事务（版本切换、计数维护、授权绑定）、数据规模为平台管理类中等规模。配置/标签/变量/快照等无搜索需求的字段使用 JSON 列；文档原文件存 MinIO、向量存向量库，不入关系库。

**规模预估与读写比**（用于索引与分区决策）：

| 数据域 | 预估量级 | 读写特征 | 设计含义 |
|--------|---------|----------|----------|
| 用户/角色/权限 | 10²–10⁴ 行 | 读多写少 | 小表，索引足够 |
| 供应商/模型/Prompt/工具/Agent | 10²–10³ 行 | 读多写少 | 小表，常规索引 |
| 知识库 / 文档 / 分段 | 10¹–10² 库；10³–10⁵ 文档；10⁵–10⁶ 分段 | 分段批量写、按库/文档读 | 分段表索引与唯一约束关键；超大库（>10⁷ 分段）时再评估归档/分区 |
| 对话与用量（F5） | 10⁶+ 会话、10⁷+ 轮次 | 追加写多、聚合读 | 原始表按时间索引；聚合走 `daily_usage_stats` 预聚合（OLAP 思路） |

**范式化说明**：基线 15 表满足 3NF（无重复组、无部分依赖、无传递依赖；枚举不建字典表属务实取舍）。有意的冗余/反范式及其理由：

| 冗余项 | 位置 | 理由 | 一致性保障 |
|--------|------|------|-----------|
| 文档/分段/轮次计数 | `knowledge_bases.document_count/segment_count`、`documents.segment_count` | 避免列表页频繁 COUNT | Service 事务同步 + 对账 |
| `segments.knowledge_base_id` | 分段表冗余归属列 | 按知识库查询/统计/清理免 JOIN 文档表 | 写入时与 `document.knowledge_base_id` 同值 |
| 名称快照（F5/F4） | `agent_name`、`username`、`rule_name` 等 | 主数据删除后历史仍可读 | 事件发生时写入 |
| 会话汇总 | `turn_count`/`total_tokens`/`total_cost`/`total_duration_ms` | 列表页免聚合明细 | 每轮写入时同事务累加 |
| 成功率/调用量缓存 | `tools`/`agents` 的 `success_rate`/`call_count_7d` | 现状前端直接展示 | 后续由统计模块接管/派生（5.2 节） |

---

## 3. 概念模型（领域模型）

### 3.1 领域 ER 图（基线 15 表，目标结构）

```mermaid
erDiagram
    USERS {
        bigint id PK
        varchar username UK
        varchar email UK
        varchar hashed_password
        boolean is_active
        boolean is_superuser
        datetime last_login
    }
    ROLES {
        bigint id PK
        varchar code UK
        varchar name
        varchar description
    }
    PERMISSIONS {
        bigint id PK
        varchar code UK
        varchar name
        varchar description
    }
    USER_ROLES {
        bigint user_id PK,FK
        bigint role_id PK,FK
    }
    ROLE_PERMISSIONS {
        bigint role_id PK,FK
        bigint permission_id PK,FK
    }
    MODEL_PROVIDERS {
        bigint id PK
        varchar name
        varchar type
        varchar status
        varchar endpoint
        text api_key
    }
    MODELS {
        bigint id PK
        varchar name
        varchar model_id UK
        bigint provider_id FK
        int context_length
        varchar status
        decimal input_price
        decimal output_price
        boolean is_default
    }
    PROMPTS {
        bigint id PK
        varchar name
        varchar category
        json tags
        mediumtext content
        json variables
        varchar version
        varchar status
    }
    PROMPT_VERSIONS {
        bigint id PK
        bigint prompt_id FK
        varchar version
        mediumtext content
        boolean is_current
    }
    KNOWLEDGE_BASES {
        bigint id PK
        varchar name
        varchar status
        int document_count
        int segment_count
        int chunk_size
        int chunk_overlap
        int top_k
        float similarity_threshold
    }
    DOCUMENTS {
        bigint id PK
        bigint knowledge_base_id FK
        varchar file_name
        varchar file_type
        bigint file_size_bytes
        varchar status
    }
    SEGMENTS {
        bigint id PK
        bigint knowledge_base_id FK
        bigint document_id FK
        int position
        mediumtext content
        json keywords
        int hit_count
    }
    TOOLS {
        bigint id PK
        varchar name UK
        varchar type
        varchar status
        json config
        json function_definition
    }
    AGENTS {
        bigint id PK
        varchar name
        varchar type
        varchar status
        bigint model_id FK
        json config
        varchar version
    }
    AGENT_VERSIONS {
        bigint id PK
        bigint agent_id FK
        varchar version
        json config
        boolean is_current
    }

    USERS ||--o{ USER_ROLES : "拥有角色"
    ROLES ||--o{ USER_ROLES : "被授予用户"
    ROLES ||--o{ ROLE_PERMISSIONS : "拥有权限"
    PERMISSIONS ||--o{ ROLE_PERMISSIONS : "被授予角色"
    MODEL_PROVIDERS ||--o{ MODELS : "提供模型"
    MODELS |o--o{ AGENTS : "被Agent绑定"
    PROMPTS ||--o{ PROMPT_VERSIONS : "版本快照"
    KNOWLEDGE_BASES ||--o{ DOCUMENTS : "包含文档"
    DOCUMENTS ||--o{ SEGMENTS : "切分为分段"
    KNOWLEDGE_BASES ||--o{ SEGMENTS : "归属知识库"
    AGENTS ||--o{ AGENT_VERSIONS : "版本快照"
```

> 说明：`agents.config` 中以 JSON 引用 Prompt / 知识库 / 工具，概念上属于弱引用（无外键），规范化演进方案见 5.4 节 D7。

### 3.2 聚合边界与一致性边界

| 聚合根 | 聚合内实体 | 跨聚合引用 | 删除策略 |
|--------|-----------|-----------|----------|
| User / Role / Permission | 三者为独立聚合，经 `user_roles`/`role_permissions` 关联 | — | 关联行随任一端 `CASCADE` |
| ModelProvider | `models`（子实体随供应商） | Agent 引用 `models` | 供应商删除 → 模型级联删除 → Agent `model_id` 置空 |
| Prompt | `prompt_versions` | Agent 配置弱引用 | Prompt 删除 → 版本级联删除 |
| KnowledgeBase | `documents` → `segments` | Agent 配置弱引用 | 级联删除；MinIO 对象需 Service 同步清理 |
| Tool | 独立 | Agent 配置弱引用 | 独立删除，需 Service 清理弱引用 |
| Agent | `agent_versions` | 引用 `models` | Agent 删除 → 版本级联删除 |

### 3.3 关系基数与删除动作总表

| # | 父表 | 子表.列 | 基数 | ON DELETE | 说明 |
|---|------|---------|------|-----------|------|
| 1 | `users` | `user_roles.user_id` | 1:N | CASCADE | 用户删除清理授权关系 |
| 2 | `roles` | `user_roles.role_id` | 1:N | CASCADE | 角色删除清理绑定 |
| 3 | `roles` | `role_permissions.role_id` | 1:N | CASCADE | 角色删除清理权限绑定 |
| 4 | `permissions` | `role_permissions.permission_id` | 1:N | CASCADE | 权限删除清理绑定 |
| 5 | `model_providers` | `models.provider_id` | 1:N | CASCADE | 删除供应商影响其下模型，需前端二次确认 |
| 6 | `models` | `agents.model_id` | 1:0..N（子表可空） | SET NULL | 删除模型不删除 Agent，仅解绑 |
| 7 | `prompts` | `prompt_versions.prompt_id` | 1:N | CASCADE | 删除 Prompt 连带版本快照 |
| 8 | `knowledge_bases` | `documents.knowledge_base_id` | 1:N | CASCADE | 删除知识库连带文档，需清理 MinIO |
| 9 | `documents` | `segments.document_id` | 1:N | CASCADE | 删除文档连带分段 |
| 10 | `knowledge_bases` | `segments.knowledge_base_id` | 1:N | CASCADE | 冗余归属列，便于按库检索/统计，保持一致 |
| 11 | `agents` | `agent_versions.agent_id` | 1:N | CASCADE | 删除 Agent 连带版本快照 |

> `ON UPDATE` 统一采用默认 `RESTRICT`：主键为不可变自增列，不允许级联修改主键。
> 基数按「父表:子表」书写；第 6 行 `agents.model_id` 可空，故子表侧为 `0..N`（与 ER 图 `MODELS |o--o{ AGENTS` 一致）。
> 类型口径补充：目标 DDL 将 `prompts.content`、`prompt_versions.content`、`segments.content` 在 MySQL 侧加宽为 `MEDIUMTEXT`（16 MB 上限）以避免长 Prompt/长分段截断；ORM 的 `Text` 在 SQLite 无差异、在 MySQL 对应 `TEXT`，实施迁移时需显式指定列类型（低风险调整）。

---

## 4. 物理模型 — 基线 15 表数据字典

### 4.1 表清单

| # | 表名 | 中文名 | 主键 | 唯一键 | 外键（删除动作） | 归属 |
|---|------|--------|------|--------|------------------|------|
| 1 | `users` | 用户表 | `id` | `username`、`email` | — | RBAC |
| 2 | `roles` | 角色表 | `id` | `code` | — | RBAC |
| 3 | `permissions` | 权限表 | `id` | `code` | — | RBAC |
| 4 | `user_roles` | 用户角色关联 | `(user_id, role_id)` | — | `user_id`→users CASCADE；`role_id`→roles CASCADE | RBAC |
| 5 | `role_permissions` | 角色权限关联 | `(role_id, permission_id)` | — | `role_id`→roles CASCADE；`permission_id`→permissions CASCADE | RBAC |
| 6 | `model_providers` | 模型供应商 | `id` | — | — | provider |
| 7 | `models` | 大语言模型 | `id` | `model_id` | `provider_id`→model_providers CASCADE | model |
| 8 | `prompts` | Prompt 模板 | `id` | — | — | prompt |
| 9 | `prompt_versions` | Prompt 版本 | `id` | `(prompt_id, version)`[V3.1] | `prompt_id`→prompts CASCADE | prompt |
| 10 | `knowledge_bases` | 知识库 | `id` | — | — | knowledge |
| 11 | `documents` | 知识库文档 | `id` | — | `knowledge_base_id`→knowledge_bases CASCADE | knowledge |
| 12 | `segments` | 文档分段 | `id` | `(document_id, position)`[V3.1] | `knowledge_base_id`→knowledge_bases CASCADE；`document_id`→documents CASCADE | knowledge |
| 13 | `tools` | 工具 | `id` | `name` | — | tool |
| 14 | `agents` | Agent | `id` | — | `model_id`→models SET NULL（可空） | agent |
| 15 | `agent_versions` | Agent 版本 | `id` | `(agent_id, version)`[V3.1] | `agent_id`→agents CASCADE | agent |

> 标记 `[V3.1]` 为本次设计新增约束，详见第 5 章。

### 4.2 数据字典

> 约定：仅列出业务/关键列；`created_at` / `updated_at` 为实体表标配（`DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP`，MySQL 下 `updated_at` 另带 `ON UPDATE CURRENT_TIMESTAMP`），不再逐表重复说明。关联表无审计字段。

#### 4.2.1 `users` 用户表

| 列 | 目标类型（MySQL） | 空 | 默认 | 说明 / 约束 |
|----|------------------|----|------|-------------|
| `id` | BIGINT | N | AUTO_INCREMENT | PK |
| `username` | VARCHAR(50) | N | — | 登录名；UNIQUE `ux_users_username` |
| `email` | VARCHAR(100) | N | — | 邮箱；UNIQUE `ux_users_email` |
| `hashed_password` | VARCHAR(255) | N | — | bcrypt 哈希 |
| `is_active` | BOOLEAN | N | TRUE | 是否启用（禁用用户认证返回 401） |
| `is_superuser` | BOOLEAN | N | FALSE | 超级管理员，授权无条件放行，不建角色 |
| `last_login` | DATETIME | Y | NULL | 最后登录时间（登录成功更新） |

#### 4.2.2 `roles` 角色表

| 列 | 目标类型（MySQL） | 空 | 默认 | 说明 / 约束 |
|----|------------------|----|------|-------------|
| `id` | BIGINT | N | AUTO_INCREMENT | PK |
| `code` | VARCHAR(100) | N | — | 角色编码（`admin` / `operator` / `viewer`）；UNIQUE `ux_roles_code` |
| `name` | VARCHAR(100) | N | — | 角色名称 |
| `description` | VARCHAR(200) | Y | NULL | 描述 |

#### 4.2.3 `permissions` 权限表

| 列 | 目标类型（MySQL） | 空 | 默认 | 说明 / 约束 |
|----|------------------|----|------|-------------|
| `id` | BIGINT | N | AUTO_INCREMENT | PK |
| `code` | VARCHAR(100) | N | — | 权限码 `模块:操作`，48 个内置码（见 rbac-plan）；UNIQUE `ux_permissions_code` |
| `name` | VARCHAR(100) | N | — | 权限名称 |
| `description` | VARCHAR(200) | Y | NULL | 描述 |

#### 4.2.4 `user_roles` 用户角色关联

| 列 | 目标类型（MySQL） | 空 | 默认 | 说明 / 约束 |
|----|------------------|----|------|-------------|
| `user_id` | BIGINT | N | — | PK(1)，FK → `users.id` ON DELETE CASCADE |
| `role_id` | BIGINT | N | — | PK(2)，FK → `roles.id` ON DELETE CASCADE；索引 `idx_user_roles_role_id` |

#### 4.2.5 `role_permissions` 角色权限关联

| 列 | 目标类型（MySQL） | 空 | 默认 | 说明 / 约束 |
|----|------------------|----|------|-------------|
| `role_id` | BIGINT | N | — | PK(1)，FK → `roles.id` ON DELETE CASCADE |
| `permission_id` | BIGINT | N | — | PK(2)，FK → `permissions.id` ON DELETE CASCADE；索引 `idx_role_permissions_permission_id` |

#### 4.2.6 `model_providers` 模型供应商表

| 列 | 目标类型（MySQL） | 空 | 默认 | 说明 / 约束 |
|----|------------------|----|------|-------------|
| `id` | BIGINT | N | AUTO_INCREMENT | PK |
| `name` | VARCHAR(100) | N | — | 供应商名称 |
| `type` | VARCHAR(50) | N | — | `openai`/`anthropic`/`aliyun`/`azure`/`local`/`custom`；CHECK |
| `status` | VARCHAR(50) | N | `disconnected` | `connected`/`disconnected`/`error`；CHECK；索引 `idx_model_providers_status` |
| `endpoint` | VARCHAR(500) | N | — | API 端点地址 |
| `api_key` | TEXT | Y | NULL | API 密钥；**应用层加密存储**，接口响应不返回 |
| `description` | VARCHAR(500) | Y | NULL | 描述 |

#### 4.2.7 `models` 大语言模型表

| 列 | 目标类型（MySQL） | 空 | 默认 | 说明 / 约束 |
|----|------------------|----|------|-------------|
| `id` | BIGINT | N | AUTO_INCREMENT | PK |
| `name` | VARCHAR(100) | N | — | 模型显示名称 |
| `model_id` | VARCHAR(100) | N | — | 模型标识符（如 `gpt-4o`）；UNIQUE `ux_models_model_id`；注意 MySQL 排序规则大小写不敏感，应用层建议统一小写归一 |
| `provider_id` | BIGINT | N | — | FK → `model_providers.id` ON DELETE CASCADE；索引 `idx_models_provider_id` |
| `capabilities` | VARCHAR(500) | Y | NULL | 能力标签，逗号分隔：`function_call,vision,streaming` |
| `context_length` | INT | N | 4096 | CHECK > 0 |
| `status` | VARCHAR(50) | N | `available` | `available`/`unavailable`/`rate_limited`；CHECK；索引 `idx_models_status` |
| `input_price` | DECIMAL(10,6) | N | 0 | 输入价格（每 1K tokens）；CHECK ≥ 0 |
| `output_price` | DECIMAL(10,6) | N | 0 | 输出价格（每 1K tokens）；CHECK ≥ 0 |
| `currency` | VARCHAR(10) | N | `USD` | 货币单位 |
| `is_default` | BOOLEAN | N | FALSE | 默认模型；全表至多一个 TRUE（D5） |
| `description` | TEXT | Y | NULL | 描述 |

> 不落库字段：`call_count_7d`、`token_usage_7d`（见 5.1 节）。

#### 4.2.8 `prompts` Prompt 模板表

| 列 | 目标类型（MySQL） | 空 | 默认 | 说明 / 约束 |
|----|------------------|----|------|-------------|
| `id` | BIGINT | N | AUTO_INCREMENT | PK |
| `name` | VARCHAR(200) | N | — | 名称 |
| `description` | VARCHAR(500) | Y | NULL | 描述 |
| `category` | VARCHAR(50) | N | `general` | 分类；索引 `idx_prompts_category` |
| `tags` | JSON | Y | NULL | 标签数组 `string[]` |
| `content` | MEDIUMTEXT | N | — | Prompt 正文 |
| `variables` | JSON | Y | NULL | 变量定义数组（`PromptVariable[]`） |
| `version` | VARCHAR(50) | N | `v0.1` | 当前版本号（语义化如 `v1.0`） |
| `status` | VARCHAR(50) | N | `draft` | `draft`/`published`；CHECK；索引 `idx_prompts_status` |
| `created_by` | VARCHAR(100) | Y | NULL | 创建者名称快照 |

> 不落库字段：`usage_count`、`linked_agent_count`（见 5.1 / 5.2 节）。

#### 4.2.9 `prompt_versions` Prompt 版本表

| 列 | 目标类型（MySQL） | 空 | 默认 | 说明 / 约束 |
|----|------------------|----|------|-------------|
| `id` | BIGINT | N | AUTO_INCREMENT | PK |
| `prompt_id` | BIGINT | N | — | FK → `prompts.id` ON DELETE CASCADE |
| `version` | VARCHAR(50) | N | — | 版本号；UNIQUE `(prompt_id, version)`[V3.1]，最左前缀覆盖 `prompt_id` 查询索引 |
| `content` | MEDIUMTEXT | N | — | 版本内容快照 |
| `changelog` | VARCHAR(500) | Y | NULL | 变更说明 |
| `is_current` | BOOLEAN | N | FALSE | 当前版本；同一 `prompt_id` 下至多一个 TRUE（D5） |
| `published_by` | VARCHAR(100) | Y | NULL | 发布者 |
| `published_at` | DATETIME | Y | NULL | 发布时间 |

#### 4.2.10 `knowledge_bases` 知识库表

| 列 | 目标类型（MySQL） | 空 | 默认 | 说明 / 约束 |
|----|------------------|----|------|-------------|
| `id` | BIGINT | N | AUTO_INCREMENT | PK |
| `name` | VARCHAR(200) | N | — | 名称 |
| `description` | VARCHAR(500) | Y | NULL | 描述 |
| `status` | VARCHAR(50) | N | `empty` | `empty`/`indexing`/`ready`/`error`；CHECK；索引 `idx_knowledge_bases_status` |
| `document_count` | INT | N | 0 | 文档数量（冗余计数，Service 事务维护）；CHECK ≥ 0 |
| `segment_count` | INT | N | 0 | 分段数量（冗余计数）；CHECK ≥ 0 |
| `embedding_model` | VARCHAR(100) | N | `text-embedding-ada-002` | 向量化模型 |
| `chunk_method` | VARCHAR(20) | N | `fixed` | `fixed`/`sentence`/`paragraph`；CHECK |
| `chunk_size` | INT | N | 500 | 分段大小（tokens）；CHECK > 0 |
| `chunk_overlap` | INT | N | 50 | 重叠大小；CHECK `0 ≤ chunk_overlap < chunk_size` |
| `retrieval_strategy` | VARCHAR(20) | N | `hybrid` | `vector`/`fulltext`/`hybrid`；CHECK |
| `top_k` | INT | N | 5 | 返回结果数；CHECK > 0 |
| `similarity_threshold` | FLOAT | N | 0.7 | 相似度阈值；CHECK `0 ≤ x ≤ 1` |
| `created_by` | VARCHAR(100) | Y | NULL | 创建者快照 |

> 不落库字段：`vector_count`、`storage_size`、`linked_agent_count`（见 5.1 / 5.2 节）。

#### 4.2.11 `documents` 知识库文档表

| 列 | 目标类型（MySQL） | 空 | 默认 | 说明 / 约束 |
|----|------------------|----|------|-------------|
| `id` | BIGINT | N | AUTO_INCREMENT | PK |
| `knowledge_base_id` | BIGINT | N | — | FK → `knowledge_bases.id` ON DELETE CASCADE；索引 `idx_documents_knowledge_base_id` |
| `file_name` | VARCHAR(500) | N | — | 文件名 |
| `file_type` | VARCHAR(50) | N | — | `pdf`/`docx`/`md`/`txt`/`html`/`csv`；CHECK |
| `file_size_bytes` | BIGINT | N | 0 | **[V3.1 变更]** 文件大小（字节）；替代原 `file_size VARCHAR(50)`；CHECK ≥ 0 |
| `minio_path` | VARCHAR(1000) | Y | NULL | MinIO 存储路径 |
| `status` | VARCHAR(50) | N | `pending` | `pending`/`processing`/`completed`/`failed`；CHECK |
| `segment_count` | INT | N | 0 | 分段数量；CHECK ≥ 0 |
| `word_count` | INT | N | 0 | 字数；CHECK ≥ 0 |
| `error_message` | TEXT | Y | NULL | 解析/处理错误信息 |
| `uploaded_by` | VARCHAR(100) | Y | NULL | 上传者快照 |
| `processed_at` | DATETIME | Y | NULL | 处理完成时间 |

> API 边界：对外展示的 `file_size`（如 "2.4 MB"）由 `file_size_bytes` 格式化得到，不落库展示串。

#### 4.2.12 `segments` 文档分段表

| 列 | 目标类型（MySQL） | 空 | 默认 | 说明 / 约束 |
|----|------------------|----|------|-------------|
| `id` | BIGINT | N | AUTO_INCREMENT | PK |
| `knowledge_base_id` | BIGINT | N | — | FK → `knowledge_bases.id` ON DELETE CASCADE；索引 `idx_segments_knowledge_base_id` |
| `document_id` | BIGINT | N | — | FK → `documents.id` ON DELETE CASCADE |
| `position` | INT | N | — | 文档内序号；CHECK ≥ 0；UNIQUE `(document_id, position)`[V3.1]，覆盖 `document_id` 查询索引 |
| `content` | MEDIUMTEXT | N | — | 分段内容 |
| `word_count` | INT | N | 0 | 字数；CHECK ≥ 0 |
| `token_count` | INT | N | 0 | Token 数；CHECK ≥ 0 |
| `keywords` | JSON | Y | NULL | **[V3.1 新增]** 关键词数组 `string[]`（D1） |
| `hit_count` | INT | N | 0 | 检索命中次数；CHECK ≥ 0 |

#### 4.2.13 `tools` 工具表

| 列 | 目标类型（MySQL） | 空 | 默认 | 说明 / 约束 |
|----|------------------|----|------|-------------|
| `id` | BIGINT | N | AUTO_INCREMENT | PK |
| `name` | VARCHAR(200) | N | — | 工具名称；UNIQUE `ux_tools_name` |
| `description` | TEXT | Y | NULL | 描述 |
| `type` | VARCHAR(50) | N | — | `builtin`/`http_api`/`custom_function`；CHECK |
| `status` | VARCHAR(50) | N | `disabled` | `enabled`/`disabled`/`error`；CHECK |
| `config` | JSON | Y | NULL | 工具配置（`HttpApiConfig` / `CustomFunctionConfig`） |
| `function_definition` | JSON | Y | NULL | Function Calling 定义（OpenAI 格式） |
| `call_count_7d` | INT | N | 0 | 近 7 天调用次数（当前落库缓存值；F5 上线后可改为派生）；CHECK ≥ 0 |
| `success_rate` | DECIMAL(5,2) | N | 0 | 成功率 %；CHECK `0–100` |
| `avg_latency` | INT | N | 0 | 平均延迟 ms；CHECK ≥ 0 |
| `created_by` | VARCHAR(100) | Y | NULL | 创建者快照 |

#### 4.2.14 `agents` Agent 表

| 列 | 目标类型（MySQL） | 空 | 默认 | 说明 / 约束 |
|----|------------------|----|------|-------------|
| `id` | BIGINT | N | AUTO_INCREMENT | PK |
| `name` | VARCHAR(200) | N | — | Agent 名称 |
| `description` | TEXT | Y | NULL | 描述 |
| `type` | VARCHAR(50) | N | — | `conversation`/`tool`/`analysis`/`creative`/`workflow`；CHECK |
| `status` | VARCHAR(50) | N | `draft` | `active`/`inactive`/`error`/`draft`；CHECK；索引 `idx_agents_status` |
| `model_id` | BIGINT | Y | NULL | FK → `models.id` ON DELETE SET NULL；索引 `idx_agents_model_id` |
| `config` | JSON | Y | NULL | 完整配置（模型参数/系统提示词/RAG/工具/高级设置） |
| `success_rate` | DECIMAL(5,2) | N | 0 | 成功率 %；CHECK `0–100` |
| `call_count_7d` | INT | N | 0 | 近 7 天调用次数；CHECK ≥ 0 |
| `version` | VARCHAR(50) | N | `v0.1` | 当前版本号 |
| `created_by` | VARCHAR(100) | Y | NULL | 创建者快照 |

> 不落库字段：`model_name`（JOIN `models`）、`last_run`（F5 会话聚合）。

#### 4.2.15 `agent_versions` Agent 版本表

| 列 | 目标类型（MySQL） | 空 | 默认 | 说明 / 约束 |
|----|------------------|----|------|-------------|
| `id` | BIGINT | N | AUTO_INCREMENT | PK |
| `agent_id` | BIGINT | N | — | FK → `agents.id` ON DELETE CASCADE |
| `version` | VARCHAR(50) | N | — | 版本号；UNIQUE `(agent_id, version)`[V3.1]，覆盖 `agent_id` 查询索引 |
| `config` | JSON | Y | NULL | 配置快照 |
| `changelog` | VARCHAR(500) | Y | NULL | 变更说明 |
| `is_current` | BOOLEAN | N | FALSE | 当前版本；同一 `agent_id` 下至多一个 TRUE（D5） |
| `published_by` | VARCHAR(100) | Y | NULL | 发布者 |
| `published_at` | DATETIME | Y | NULL | 发布时间 |

### 4.3 枚举值域汇总

| 表.列 | 取值 | 默认 |
|-------|------|------|
| `model_providers.type` | `openai` / `anthropic` / `aliyun` / `azure` / `local` / `custom` | 必填 |
| `model_providers.status` | `connected` / `disconnected` / `error` | `disconnected` |
| `models.status` | `available` / `unavailable` / `rate_limited` | `available` |
| `prompts.status` | `draft` / `published` | `draft` |
| `knowledge_bases.status` | `empty` / `indexing` / `ready` / `error` | `empty` |
| `knowledge_bases.chunk_method` | `fixed` / `sentence` / `paragraph` | `fixed` |
| `knowledge_bases.retrieval_strategy` | `vector` / `fulltext` / `hybrid` | `hybrid` |
| `documents.file_type` | `pdf` / `docx` / `md` / `txt` / `html` / `csv` | 必填 |
| `documents.status` | `pending` / `processing` / `completed` / `failed` | `pending` |
| `tools.type` | `builtin` / `http_api` / `custom_function` | 必填 |
| `tools.status` | `enabled` / `disabled` / `error` | `disabled` |
| `agents.type` | `conversation` / `tool` / `analysis` / `creative` / `workflow` | 必填 |
| `agents.status` | `active` / `inactive` / `error` / `draft` | `draft` |

### 4.4 索引与唯一约束总表（目标基线）

| 表 | 约束/索引 | 类型 | 列 | 用途 | 来源 |
|----|----------|------|----|------|------|
| `users` | `ux_users_username` | UNIQUE | `username` | 登录名唯一 + 登录查询 | 现状 |
| `users` | `ux_users_email` | UNIQUE | `email` | 邮箱唯一 | 现状 |
| `roles` | `ux_roles_code` | UNIQUE | `code` | 角色编码唯一 + 按 code 查 | 现状 |
| `permissions` | `ux_permissions_code` | UNIQUE | `code` | 权限码唯一 + 授权判断 | 现状 |
| `user_roles` | PK | 复合主键 | `(user_id, role_id)` | 防重复绑定 + 按用户查角色 | 现状 |
| `user_roles` | `idx_user_roles_role_id` | INDEX | `role_id` | 按角色反查用户 / FK 检查 | V3.1 D3 |
| `role_permissions` | PK | 复合主键 | `(role_id, permission_id)` | 防重复绑定 + 按角色查权限 | 现状 |
| `role_permissions` | `idx_role_permissions_permission_id` | INDEX | `permission_id` | 按权限反查角色 / FK 检查 | V3.1 D3 |
| `model_providers` | `idx_model_providers_status` | INDEX | `status` | 状态筛选 | V3.1 D3 |
| `models` | `ux_models_model_id` | UNIQUE | `model_id` | 模型标识唯一 | 现状 |
| `models` | `idx_models_provider_id` | INDEX | `provider_id` | 按供应商筛选、FK 检查 | V3.1 D3 |
| `models` | `idx_models_status` | INDEX | `status` | 状态筛选 | V3.1 D3 |
| `models` | `ux_models_default` | UNIQUE（函数/部分） | `is_default=TRUE` | 全表至多一个默认模型 | V3.1 D5 |
| `prompts` | `idx_prompts_category` / `idx_prompts_status` | INDEX | `category` / `status` | 列表筛选 | V3.1 D3 |
| `prompt_versions` | `ux_prompt_versions_prompt_version` | UNIQUE | `(prompt_id, version)` | 版本号唯一 + 覆盖 `prompt_id` 查询 | V3.1 D4 |
| `prompt_versions` | `ux_prompt_versions_current` | UNIQUE（函数/部分） | `is_current=TRUE` | 同 Prompt 至多一个当前版本 | V3.1 D5 |
| `knowledge_bases` | `idx_knowledge_bases_status` | INDEX | `status` | 状态筛选 | V3.1 D3 |
| `documents` | `idx_documents_knowledge_base_id` | INDEX | `knowledge_base_id` | 按知识库查文档、FK 检查 | V3.1 D3 |
| `segments` | `ux_segments_document_position` | UNIQUE | `(document_id, position)` | 序号唯一 + 覆盖 `document_id` 查询 | V3.1 D4 |
| `segments` | `idx_segments_knowledge_base_id` | INDEX | `knowledge_base_id` | 按库查分段/统计 | V3.1 D3 |
| `tools` | `ux_tools_name` | UNIQUE | `name` | 工具名称唯一 | 现状 |
| `agents` | `idx_agents_model_id` | INDEX | `model_id` | 按模型查 Agent、FK 检查 | V3.1 D3 |
| `agents` | `idx_agents_status` | INDEX | `status` | 状态筛选 | V3.1 D3 |
| `agent_versions` | `ux_agent_versions_agent_version` | UNIQUE | `(agent_id, version)` | 版本号唯一 + 覆盖 `agent_id` 查询 | V3.1 D4 |
| `agent_versions` | `ux_agent_versions_current` | UNIQUE（函数/部分） | `is_current=TRUE` | 同 Agent 至多一个当前版本 | V3.1 D5 |

> **不建冗余索引**：`prompt_versions.prompt_id`、`agent_versions.agent_id`、`segments.document_id` 均被对应复合唯一索引的最左前缀覆盖，不再重复建单列索引。
> **MySQL 说明**：InnoDB 会为外键自动创建隐式索引，但命名与存在性不可控；本设计统一显式声明，消除 MySQL/SQLite 方言差异（SQLite 不会自动为外键列建索引）。

---

## 5. V3 设计决策

### 5.1 PRD 8.3 待决字段决策（核心）

| 前端字段 | 语义 | 决策 | 理由与实现 |
|----------|------|------|-----------|
| `segments.keywords` | `string[]` 关键词 | **落库**（D1） | 分段固有属性，由解析/分词流程一次性产出；分段列表与检索结果直接展示，后续可按关键词检索/统计。以 `JSON NULL` 存字符串数组；历史分段允许 NULL。若后续关键词过滤成为高频查询，可在 MySQL 8.0.17+ 追加多值索引 `((CAST(keywords AS CHAR(64) ARRAY)))` |
| `models.call_count_7d` | 近 7 天模型调用次数 | **不落列，派生** | "近 7 天"是滑动时间窗度量，落列必然陈旧；应由 F5 调用明细/`daily_usage_stats` 聚合。F5 上线前接口返回 0（或前端保持占位） |
| `models.token_usage_7d` | 近 7 天 Token 消耗 | **不落列，派生** | 同上，由 `conversation_turns`/`daily_usage_stats` 聚合 |
| `prompts.usage_count` | Prompt 使用次数 | **不落列，派生** | 使用发生在 Agent 执行时；避免与调用统计双写不一致。F5 上线后按 Agent 配置引用与轮次统计聚合（D7 规范化后可直接 JOIN） |
| `knowledge_bases.vector_count` | 向量数量 | **不落列，派生** | 权威来源是向量库/已向量化分段数；读取时按向量库统计或与 `segment_count` 对应，避免第三份计数冗余 |
| `knowledge_bases.storage_size` | 存储大小 | **不落列，派生** | 由 `SUM(documents.file_size_bytes)` 聚合；需先完成 D2（字节数列） |

### 5.2 其他前端派生字段口径

| 字段 | 来源 | 处理 |
|------|------|------|
| `model_providers.model_count` / `Model.modelName` | `COUNT(models)` / JOIN `models` | 查询派生 |
| `prompts.linked_agent_count`、`knowledge_bases.linked_agent_count`、`tools.linked_agent_count` | `agents.config` JSON 弱引用 | 本期查询派生；D7 规范化后改为关联表 COUNT（可建索引） |
| `agents.model_name` | JOIN `models.name` | 查询派生 |
| `models.providerName` | JOIN `model_providers.name` | 查询派生 |
| `segments.documentName` | JOIN `documents.file_name` | 查询派生 |
| `documents.uploadedAt` | 映射 `documents.created_at` | 字段别名映射，不额外落库 |
| `agents.last_run` | F5 会话聚合 | F5 上线后按 `MAX(conversations.started_at)` 派生 |
| `documents.file_size`（展示串） | 由 `file_size_bytes` 格式化 | 不落库展示串，API 层格式化 |

### 5.3 本次设计采纳的 Schema 增量（D1–D6）

| 编号 | 变更 | 解决的问题 | 兼容性/风险 |
|------|------|-----------|-------------|
| **D1** | `segments.keywords JSON NULL` | PRD 待决字段落库；分段列表/检索展示 | 仅新增可空列，向后兼容；历史数据 NULL |
| **D2** | `documents.file_size VARCHAR(50)` → `file_size_bytes BIGINT` | 原值为展示串（如 "2.4 MB"），无法排序/求和，阻塞 `storage_size` 与容量统计 | 需 Expand→Backfill→Contract 三步；API 层改为格式化输出；回滚由字节数格式化，可能精度损失 |
| **D3** | 新增 12 个普通索引（见 4.4 节） | 外键/过滤/反向列查询性能；SQLite 不自动索引外键；关联表复合主键未覆盖反向列 | 仅增索引，可在线/低风险；写入略增开销 |
| **D4** | 新增 3 个业务唯一约束：`prompt_versions(prompt_id, version)`、`agent_versions(agent_id, version)`、`segments(document_id, position)` | 防止版本号重复、文档分段序号重复 | 执行前需校验无重复数据（6.3 节）；存量重复需先清理 |
| **D5** | 单例唯一约束：`models.is_default` 全表唯一；`prompt_versions`/`agent_versions` 同父至多一个 `is_current` | 原仅靠 Service 事务保证，并发或脚本误写会破坏 "唯一当前版本/默认模型" | MySQL 用函数唯一索引（`CASE ... ELSE NULL`，NULL 不参与唯一性）；SQLite 用部分唯一索引 `WHERE is_current=1`。**MySQL < 8.0.13 备选**：加生成列 `current_key`（`CASE WHEN is_current=1 THEN prompt_id ELSE NULL END`）并对其建唯一索引 |
| **D6** | 为 8 张业务表新增 34 个 CHECK 约束（枚举值域、非负计数、价格/成功率范围、阈值区间、`chunk_overlap < chunk_size`） | Pydantic 只在 API 边界校验；脚本导入/直接 SQL 缺乏保护 | MySQL 8.0.16+ 强制生效；SQLite 生效。存量数据不合法会导致迁移失败，需先按 6.3 节校验 |

### 5.4 设计评审发现与后续建议（非本期阻塞）

| 编号 | 发现 | 建议 | 级别 |
|------|------|------|------|
| D7 | `agents.config`（JSON）内引用 Prompt / 知识库 / 工具，无外键约束、无法索引，存在悬空引用风险，`linked_agent_count` 只能扫 JSON | 在 Agent 运行时或 F5 落地前演进为关系模型：`agents.prompt_id BIGINT NULL FK prompts.id ON DELETE SET NULL` + 关联表 `agent_knowledge_bases(agent_id, knowledge_base_id)`、`agent_tools(agent_id, tool_id)`；模型参数/高级设置保留在 JSON | 中（规划） |
| D8 | `model_providers.api_key` 明文存储 | **生产上线门禁项**：生产部署前必须完成应用层对称加密（密钥外置/可轮换，预留密钥版本）+ 响应脱敏（`ProviderRead` 不返回）；并补充存量明文回填加密迁移方案。本期设计层维持"响应不返回"约定，但明确未经加密不得上线生产 | 高（安全门禁） |
| D9 | SQLite 未开启 `PRAGMA foreign_keys=ON` | `src/infra/database.py` 注册连接事件执行 PRAGMA，否则 SQLite 下 CASCADE/SET NULL 均不生效 | 高（实施前置） |
| D10 | `documents.file_size` 原为字符串 | 已由 D2 解决；迁移回填建议由应用脚本解析原展示串，精度可控 | 已纳入 D2 |
| D11 | `similarity_threshold` 使用 FLOAT | 阈值语义为近似值，FLOAT 可接受；若需严格十进制语义可改 `DECIMAL(4,3)`，非必须 | 低（可选） |
| D12 | 唯一键大小写敏感性方言差异 | MySQL `utf8mb4_0900_ai_ci` 大小写不敏感，SQLite 默认敏感（`model_id`、`username`、`email`、`tools.name` 等） | 低：应用层写入前做归一（如 `model_id` 小写），或在 SQLite 建 `COLLATE NOCASE` 唯一索引，二选一保持一致 |
| D13 | 删除知识库/文档/Agent 时的外部资源清理 | MinIO 对象、向量库数据需 Service 层同步清理并容忍不存在；数据库只负责关系级联 | 中（实施时处理） |
| D14 | 冗余计数一致性 | `knowledge_bases.document_count/segment_count`、`conversations.turn_count` 等由 Service 在事务内维护；提供定时对账 SQL | 低 |
| D15 | 软删除 | 现状为物理删除 + 级联；若后续需要审计可追溯，可对关键实体演进 `deleted_at` + 部分索引，本期不引入 | 低（演进） |

### 5.5 数据一致性规则（事务边界）

| 规则 | 说明 |
|------|------|
| 单当前版本 | 发布新 Prompt/Agent 版本：同一事务内将旧版本 `is_current=false`、插入/更新新版本 `is_current=true`；D5 从数据库层兜底 |
| 单默认模型 | 设置默认模型：同一事务内清除其他模型 `is_default=false` 再置目标为 `true`；D5 兜底 |
| 冗余计数 | 文档增删改文档的 `segment_count`/`word_count` 与知识库 `document_count`/`segment_count` 在同一事务更新；对账以明细表为准 |
| 分段序号 | 重新分段时先删旧分段再按 `position` 连续写入（同文档 `position` 唯一，D4 兜底） |
| 跨表引用 | 删除供应商级联删除模型并使 Agent `model_id` 置空——属于设计预期，前端需二次确认影响范围 |
| 迁移事务 | 结构变更与回填分阶段执行，避免长事务锁表；每阶段可独立回滚 |

---

## 6. 迁移设计

### 6.1 阶段划分

| 阶段 | 内容 | 是否改结构 | 对应脚本 |
|------|------|-----------|----------|
| Phase 0（V2 RBAC） | 仅重构 `init_data.py` 种子（48 权限码、3 角色、管理员账号）；不动表结构 | 否 | 无（见 rbac-plan 第 5 章） |
| Phase 1（V3.1 Expand） | MySQL：新增列/索引/唯一/单例/CHECK + 长文本列改 MEDIUMTEXT + DB 默认值 + `updated_at ON UPDATE` 对齐；旧代码可继续运行 | 是（向后兼容） | MySQL：`migration_v3_1_mysql_up.sql`；SQLite：`migration_v3_1_sqlite_up.sql` |
| Phase 2（Backfill） | 回填 `file_size_bytes`、`keywords` | 否 | 应用脚本 / 6.2 节模板 |
| Phase 3（V3.1 Contract） | 收紧 `file_size_bytes` 为 NOT NULL DEFAULT 0、更新 CHECK、删除 `file_size` 旧列 | 是（需新代码上线后） | MySQL：`migration_v3_1_mysql_contract.sql`；SQLite 需表重建（见 6.4） |
| Phase 4（F4/F5，另行立项） | 新建 10 张预留表 | 是（新增表） | `reserved_f4_f5_mysql.sql`（现阶段不执行） |

> **SQLite 口径**：SQLite 不支持 `ADD CONSTRAINT` / `MODIFY COLUMN`，`migration_v3_1_sqlite_up.sql` 仅覆盖列/索引/业务唯一/单例约束，**不含 CHECK、DB 默认值与 Contract**；本地开发库推荐按 6.4 节重建至目标基线。

### 6.2 增量迁移步骤（Expand → Backfill → Contract）

1. **预检**：执行 `ddl/precheck_v3_1.sql`（6.3 节），确认无重复版本号/分段序号、单例标记不冲突、枚举值与数值范围合法（全部查询返回 0 行）。
2. **Expand**：MySQL 执行 `migration_v3_1_mysql_up.sql`（SQLite 执行 `migration_v3_1_sqlite_up.sql`）：加列、加索引、加唯一/单例约束、加 CHECK、对齐长文本类型与数据库默认值。
3. **Backfill**：应用脚本解析 `file_size` 展示串写入 `file_size_bytes`；文档重处理写入 `keywords`。
4. **部署新代码**：读写切换至 `file_size_bytes`，API 层格式化 `file_size` 展示；ORM 同步 `keywords`。
5. **Contract**：确认 `documents.file_size_bytes` 无 NULL 且新代码已上线后，MySQL 执行 `migration_v3_1_mysql_contract.sql`：`file_size_bytes NOT NULL DEFAULT 0`、更新 CHECK、删除 `file_size`；SQLite 按 6.4 节表重建。
6. **回滚**：MySQL 执行 `migration_v3_1_mysql_down.sql`（完整逆序回滚；`file_size` 由字节数近似格式化恢复，存在精度损失；若只执行过 Expand 未执行 Contract，按脚本头部说明跳过 `file_size` 恢复小节）；SQLite 执行 `migration_v3_1_sqlite_down.sql`，或直接用备份库恢复。UP 与 DOWN 为独立文件，**切勿批量连续执行**。

### 6.3 迁移前数据校验 SQL

完整脚本见 [`ddl/precheck_v3_1.sql`](ddl/precheck_v3_1.sql)，覆盖 3 个业务唯一约束重复检查、3 个单例冲突检查、以及 D6 的全部存量可校验 CHECK（33 个；`documents.file_size_bytes` 为新增列，回填后由迁移 CHECK 与 Contract 保证）。以下摘录核心校验：

```sql
-- 1) D4 业务唯一约束重复检查（应返回 0 行）
SELECT 'dup_prompt_versions' AS check_name, prompt_id, version, COUNT(*) AS cnt
FROM prompt_versions GROUP BY prompt_id, version HAVING COUNT(*) > 1;
SELECT 'dup_agent_versions' AS check_name, agent_id, version, COUNT(*) AS cnt
FROM agent_versions GROUP BY agent_id, version HAVING COUNT(*) > 1;
SELECT 'dup_segments_position' AS check_name, document_id, position, COUNT(*) AS cnt
FROM segments GROUP BY document_id, position HAVING COUNT(*) > 1;

-- 2) D5 单例约束冲突检查（应返回 0 行）
SELECT 'dup_models_default' AS check_name, COUNT(*) AS cnt
FROM models WHERE is_default = 1 HAVING COUNT(*) > 1;
SELECT 'dup_prompt_current' AS check_name, prompt_id, COUNT(*) AS cnt
FROM prompt_versions WHERE is_current = 1 GROUP BY prompt_id HAVING COUNT(*) > 1;
SELECT 'dup_agent_current' AS check_name, agent_id, COUNT(*) AS cnt
FROM agent_versions WHERE is_current = 1 GROUP BY agent_id HAVING COUNT(*) > 1;

-- 3) D6 CHECK 约束全量校验（8 张表 / 33 项存量校验；应全部返回 0 行）
SELECT 'chk_model_providers' AS check_name, id FROM model_providers
WHERE type NOT IN ('openai','anthropic','aliyun','azure','local','custom')
   OR status NOT IN ('connected','disconnected','error');

SELECT 'chk_models' AS check_name, id FROM models
WHERE status NOT IN ('available','unavailable','rate_limited')
   OR context_length <= 0 OR input_price < 0 OR output_price < 0;

SELECT 'chk_prompts' AS check_name, id FROM prompts
WHERE status NOT IN ('draft','published');

SELECT 'chk_knowledge_bases' AS check_name, id FROM knowledge_bases
WHERE status NOT IN ('empty','indexing','ready','error')
   OR document_count < 0 OR segment_count < 0
   OR chunk_method NOT IN ('fixed','sentence','paragraph')
   OR chunk_size <= 0 OR chunk_overlap < 0 OR chunk_overlap >= chunk_size
   OR retrieval_strategy NOT IN ('vector','fulltext','hybrid')
   OR top_k <= 0 OR similarity_threshold < 0 OR similarity_threshold > 1;

SELECT 'chk_documents' AS check_name, id FROM documents
WHERE file_type NOT IN ('pdf','docx','md','txt','html','csv')
   OR status NOT IN ('pending','processing','completed','failed')
   OR segment_count < 0 OR word_count < 0;

SELECT 'chk_segments' AS check_name, id FROM segments
WHERE position < 0 OR word_count < 0 OR token_count < 0 OR hit_count < 0;

SELECT 'chk_tools' AS check_name, id FROM tools
WHERE type NOT IN ('builtin','http_api','custom_function')
   OR status NOT IN ('enabled','disabled','error')
   OR call_count_7d < 0 OR success_rate < 0 OR success_rate > 100 OR avg_latency < 0;

SELECT 'chk_agents' AS check_name, id FROM agents
WHERE type NOT IN ('conversation','tool','analysis','creative','workflow')
   OR status NOT IN ('active','inactive','error','draft')
   OR success_rate < 0 OR success_rate > 100 OR call_count_7d < 0;
```

> 校验发现冲突数据时：重复版本/序号先按业务规则清理（保留最新或重新编号）；单例冲突保留最新一条置 TRUE；非法枚举值对照 4.3 节映射修正。
> MySQL 执行 `up` 前可另运行 `precheck_v3_1.sql` 末尾注释中的 `information_schema.STATISTICS` 查询，确认待建 `idx_*` 是否已被 InnoDB 外键隐式索引等价覆盖（避免冗余索引）。

### 6.4 SQLite 本地库说明

- SQLite 不支持 `ALTER TABLE ADD CONSTRAINT`（CHECK/FK）与 `MODIFY COLUMN`，且 `DROP COLUMN` 要求列上无索引/约束依赖；因此 `migration_v3_1_sqlite_up.sql` 只完成加列（可空）、索引、业务唯一与单例约束。
- 本地开发库重建路径（推荐）：**先手动备份 `chenguang.db`**，再按 `schema_v3_target_sqlite.sql` 重建库结构，最后运行 `init_data.py` 灌入种子，使结构与目标基线完全一致（含 CHECK、DEFAULT 与 Contract 结果）。注意：当前 `bootstrap_db.py` 的 `build_fresh()` 调用 `init_data.py`（ORM `create_all`）建表，不读取目标 DDL，且仅在迁移失败重建时自动备份；需在实施阶段同步更新 ORM/建库脚本后，`bootstrap_db.py` 才能直接产出目标基线结构。
- 需保留数据的本地库：执行 `migration_v3_1_sqlite_up.sql` 后，CHECK 约束、DB 默认值与 `file_size_bytes NOT NULL` / 删除 `file_size` 需按 SQLite 官方 12 步表重建流程补齐，或留待 MySQL/测试环境验证。
- 无论如何，连接层必须启用 `PRAGMA foreign_keys=ON`（D9）。

### 6.5 迁移后与目标 DDL 的对齐说明（MySQL）

- `migration_v3_1_mysql_up.sql` 的 A6–A8 将长文本列（MEDIUMTEXT）、数据库侧 DEFAULT 与 `updated_at ON UPDATE CURRENT_TIMESTAMP` 对齐到 `schema_v3_target_mysql.sql`；A1–A5 覆盖 D1–D6 的结构增量；`migration_v3_1_mysql_contract.sql` 完成 `file_size_bytes NOT NULL DEFAULT 0` 与旧列删除。全部执行后，存量库结构等价于目标基线 DDL。
- 已知非功能性差异：由 InnoDB 自动创建的外键隐式索引可能与显式 `idx_*` 索引并存（名称不同、语义重叠），不影响正确性，可由 DBA 在低峰期评估清理。若 UP 阶段跳过了某个显式索引，回滚时请同步跳过对应的 `DROP INDEX`（见 `migration_v3_1_mysql_down.sql` 头部说明）。
- 升级前请确认 MySQL 版本满足 8.0.16+；否则 CHECK 不会生效，需先升级实例。

---

## 7. 验收清单（对应 database-schema-designer 校验项）

- [x] 每张表都有主键（15/15；关联表为复合主键）
- [x] 所有关系均有外键约束（11 条关系全部声明 FK）
- [x] 每条外键定义了 ON DELETE 策略（CASCADE 10 条（含 RBAC 关联表 4 条）、SET NULL 1 条）
- [x] 所有外键列均有索引或由复合唯一索引最左前缀覆盖
- [x] 高频查询列有索引（status/category/created 相关）
- [x] 金额使用 DECIMAL；比率使用 `DECIMAL(5,2)`（百分数）
- [x] 必填字段 NOT NULL；数据库侧默认值与 ORM 默认语义一致
- [x] 唯一约束覆盖业务键（用户名、邮箱、角色/权限编码、模型标识、工具名、版本号、分段序号）
- [x] CHECK 约束覆盖枚举值域与数值范围（D6）
- [x] 实体表含 `created_at`/`updated_at`；日志表仅 `created_at`（显式约定）
- [x] 迁移脚本拆分为独立 UP / Contract / DOWN 文件；MySQL 完整对称回滚，SQLite 限制已显式注明
- [x] SQLite 目标 DDL 已在内存库实测（建表、CHECK、UNIQUE、级联、部分唯一索引）
- [x] SQLite 增量 UP/DOWN 脚本已在现有库副本上实测通过
- [x] 迁移前数据校验 SQL 覆盖全部存量可校验项（`precheck_v3_1.sql`）
- [ ] MySQL 8.4 目标 DDL / 迁移脚本在 docker MySQL 实例实测（待实施阶段）

---

## 附录 A：设计产物清单

| 文件 | 说明 |
|------|------|
| `docs/design/db/DATABASE_DESIGN_V3.md` | 本设计说明书 |
| `docs/design/db/ddl/schema_v3_target_mysql.sql` | MySQL 8.4 目标基线 DDL（15 表） |
| `docs/design/db/ddl/schema_v3_target_sqlite.sql` | SQLite 目标基线 DDL（15 表，已实测） |
| `docs/design/db/ddl/migration_v3_1_mysql_up.sql` | MySQL UP（Expand，含类型/默认值/`updated_at` 对齐） |
| `docs/design/db/ddl/migration_v3_1_mysql_contract.sql` | MySQL Contract（收缩阶段） |
| `docs/design/db/ddl/migration_v3_1_mysql_down.sql` | MySQL 完整回滚 |
| `docs/design/db/ddl/migration_v3_1_sqlite_up.sql`、`_down.sql` | SQLite 增量 UP / DOWN（仅列/索引/唯一/单例） |
| `docs/design/db/ddl/precheck_v3_1.sql` | 迁移前数据校验 SQL |
| `docs/design/db/ddl/reserved_f4_f5_mysql.sql` | F4/F5 预留表 DDL（规划，不执行） |
| `docs/design/db/er/domain_er.mmd`、`er/reserved_f4_f5_er.mmd` | ER 图 Mermaid 源文件（与正文图示一致） |
| `docs/design/db/er/er_diagrams.html` | ER 图本地 HTML 预览页（需联网加载固定版本 Mermaid CDN，含 SRI） |

---

## 附录 B：F4/F5 后续模块预留数据模型（规划阶段，非本期落地）

> 依据 PRD V3 第 6.7 / 6.8 / 6.9.4 章与前端类型 `app/src/services/types/{conversation,analytics,system,dashboard}.ts` 设计。
> 对应 PRD 非目标 F4/F5，**须另行立项评审**；本附录只锁定数据架构方向，不改变本期范围。
> 完整 DDL 见 `reserved_f4_f5_mysql.sql`。

### B.1 预留表清单（10 张）

| 分组 | 表名 | 对应前端/需求口径 | 关键设计点 |
|------|------|------------------|-----------|
| F4 | `api_keys` | API Key 管理 | **只存密钥哈希**（SHA-256）+ 展示前缀，明文仅创建时返回一次；`scope` 对应前端 `permissions` 字段（固定枚举 `all/readonly/agent_only`，非权限表关联）；限流/过期/累计调用 |
| F4 | `audit_logs` | 审计日志 | 追加写不可变（仅 `created_at`）；用户名快照 + 用户 FK SET NULL；IP 支持 IPv6 `VARCHAR(45)` |
| F4 | `alert_rules` | 告警规则 | 指标/操作符/阈值/持续时间窗口；阈值 `DECIMAL(14,4)` |
| F4 | `alert_instances` | ActiveAlert / SystemAlert | 统一告警实例：`level` + `status` + 累计次数 + 首末触发时间 + 确认/解决信息 |
| F4 | `system_settings` | 系统配置 | KV 模型（`setting_key` 唯一 + `setting_value JSON` + `is_secret` 脱敏标记） |
| F5 | `conversations` | 对话会话 | Agent/用户名快照 + FK SET NULL，保留历史可读性；汇总 tokens/费用/耗时/轮次 |
| F5 | `conversation_turns` | 多轮消息 | 追加写；`(conversation_id, turn_index)` 唯一；token/耗时/模型快照；长文本 `MEDIUMTEXT` |
| F5 | `turn_trace_steps` | 链路追踪步骤 | **规范化为步骤表**（而非 JSON 数组），支持按步骤类型做耗时统计与工具调用分析；`(turn_id, step_index)` 唯一 |
| F5 | `conversation_annotations` | 用户标注 | 与会话 1:1（`conversation_id` 唯一）；评分 1–5 CHECK；标签 JSON；标注人快照 |
| F5 | `daily_usage_stats` | 用量/费用统计 | OLAP 日汇总：维度 `(stat_date, agent_id, model_id)` 唯一，维度 `0 = 全部`；成功率/平均延迟由计数派生；不设外键 |

### B.2 预留领域 ER 图

```mermaid
erDiagram
    AGENTS |o--o{ CONVERSATIONS : "产生会话"
    USERS |o--o{ CONVERSATIONS : "发起会话"
    CONVERSATIONS ||--o{ CONVERSATION_TURNS : "包含轮次"
    CONVERSATION_TURNS ||--o{ TURN_TRACE_STEPS : "链路步骤"
    MODELS |o--o{ CONVERSATION_TURNS : "本轮使用模型"
    CONVERSATIONS ||--o| CONVERSATION_ANNOTATIONS : "人工标注(1:1)"
    USERS |o--o{ CONVERSATION_ANNOTATIONS : "标注人"
    ALERT_RULES |o--o{ ALERT_INSTANCES : "触发告警"
    USERS |o--o{ ALERT_RULES : "创建"
    USERS |o--o{ ALERT_INSTANCES : "确认"
    USERS |o--o{ API_KEYS : "创建"
    USERS |o--o{ AUDIT_LOGS : "操作"
    USERS |o--o{ SYSTEM_SETTINGS : "修改"

    CONVERSATIONS {
        bigint id PK
        bigint agent_id FK
        bigint user_id FK
        varchar agent_name "快照"
        varchar status
        int turn_count
        bigint total_tokens
        decimal total_cost
        varchar satisfaction
    }
    CONVERSATION_TURNS {
        bigint id PK
        bigint conversation_id FK
        int turn_index
        varchar role
        mediumtext content
        bigint model_id FK
        int input_tokens
        int output_tokens
    }
    TURN_TRACE_STEPS {
        bigint id PK
        bigint turn_id FK
        int step_index
        varchar type
        varchar name
        int duration_ms
        json detail
    }
    CONVERSATION_ANNOTATIONS {
        bigint id PK
        bigint conversation_id FK,UK
        smallint rating
        json tags
        text notes
        bigint annotated_by FK
    }
    DAILY_USAGE_STATS {
        bigint id PK
        date stat_date
        bigint agent_id "0=全部"
        bigint model_id "0=全部"
        int calls
        bigint total_tokens
        decimal total_cost
        int success_count
        int error_count
    }
    API_KEYS {
        bigint id PK
        varchar name
        varchar key_prefix
        char key_hash UK
        varchar scope
        varchar status
        int rate_limit_per_min
    }
    AUDIT_LOGS {
        bigint id PK
        bigint user_id FK
        varchar username "快照"
        varchar action
        varchar module
        varchar target_id
        varchar ip_address
    }
    ALERT_RULES {
        bigint id PK
        varchar name UK
        varchar metric
        varchar operator
        decimal threshold
        int duration_seconds
        varchar status
    }
    ALERT_INSTANCES {
        bigint id PK
        bigint rule_id FK
        varchar level
        varchar status
        int occurrence_count
        datetime first_occurred_at
        datetime last_occurred_at
    }
    SYSTEM_SETTINGS {
        bigint id PK
        varchar setting_key UK
        json setting_value
        boolean is_secret
    }
```

### B.3 预留表设计要点

1. **日志类表追加写**：`audit_logs`、`conversation_turns`、`turn_trace_steps` 不设 `updated_at`；删除策略以父级 `CASCADE` 或 `SET NULL` 为准。
2. **历史可读性**：会话/审计/告警保留名称快照（`agent_name`、`username`、`rule_name`），外键使用 `SET NULL`，避免主数据删除导致历史记录不可读或级联丢失。
3. **安全**：`api_keys` 不存明文密钥，只存 `key_hash`（UNIQUE）+ `key_prefix`；`system_settings` 以 `is_secret` 标记敏感配置，敏感值须应用层加密后写入或仅存密钥管理服务引用，接口返回时脱敏；`audit_logs.detail` 写入前按脱敏规则处理敏感字段。
4. **统计口径**：`daily_usage_stats` 以 `(stat_date, agent_id, model_id)` 为唯一维度，`0` 表示"全部"汇总行（避免 MySQL 复合唯一键 NULL 可重复问题）；`success_rate`、`avg_latency` 由计数/累计耗时派生，不冗余存储。
5. **数据来源**：F5 上线后 `conversations`/`conversation_turns` 为原始事实表，`daily_usage_stats` 由离线/定时任务按 UTC 日界聚合；`models.call_count_7d`、`token_usage_7d`、`prompts.usage_count` 等仪表字段均由这些表派生（5.1 节结论）。
6. **与现有字段衔接**：`tools.call_count_7d` / `agents.call_count_7d` / `success_rate` 当前为落库缓存；F5 上线后可切换为统计派生并评估是否弃用该列。
7. **前端类型映射**：`ActiveAlert.level` 直连 `alert_instances.level`；`SystemAlert.severity`（low/medium/high/critical）映射到 `level`（low→info、medium→warning、high→error、critical→critical），`SystemAlert.type`（error/warning/info）由 `level` 归并派生；`Evaluation.commonIssues` 与 `needsOptimization` 由 `conversation_annotations` 的 `tags` 与 `rating` 聚合派生，不单独建表。
