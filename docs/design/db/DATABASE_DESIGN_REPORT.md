# 辰光 Agent 平台 · 数据库设计报告（V3）

> 文档版本：V3.0（2026-12-18）
> 适用阶段：V3 数据库基线设计（MySQL 目标 / SQLite 本地开发 + Redis NoSQL）
> 输入依据：`docs/prd/PROJECT_SPEC_V3.md`、`docs/design/plans/**/*.md`、`docs/design/db/DATABASE_DESIGN_V3.md`
> 产物目录：`docs/design/db/`

---

## 1. 设计范围与结论摘要

本报告面向辰光 Agent 平台 V3 的数据存储层，覆盖**两类数据库**：

| 类别 | 选型 | 当前开发阶段 | 上线目标 | 承载数据 |
|------|------|--------------|----------|----------|
| 关系型数据库 | MySQL 8.4（InnoDB / utf8mb4） | SQLite 3.35+（`chenguang.db`） | MySQL 8.4 | 15 张业务基线表：RBAC、模型接入、Prompt 编排、知识库 RAG、工具、Agent 与版本 |
| NoSQL 数据库 | Redis 7.x（本地 fakeredis） | fakeredis 进程内内存实现 | Redis 7.x（独立实例） | 登录验证码 `captcha:{uuid}`（TTL 300s，一次性消费）；按 PRD 不缓存权限 |
| 对象存储（关联组件） | MinIO | MinIO / 本地路径字段 | MinIO | 知识库原始文件：`documents.minio_path` 指向存储对象，不存二进制 |

**核心结论：**

1. **15 张关系表**由 13 个概念实体落地而来（`user_roles`、`role_permissions` 为多对多关联表），共 11 条外键约束、12 个显式二级索引、12 个唯一约束（含 3 个复合唯一键、3 个单例唯一索引）、34 个 CHECK 约束。
2. **SQLite 与 MySQL 语义对齐**：字段/类型/约束一一映射；差异点仅限方言能力（自增语法、`ON UPDATE CURRENT_TIMESTAMP`、函数唯一索引 vs 部分唯一索引），在 `script.sql` / `script_sqlite.sql` 中分别实现，应用层 SQLAlchemy 2.0 模型不变。
3. **Redis 仅承载验证码临时数据**，库表无验证码字段；`captcha:{uuid}` 为 String 值，TTL 300s，校验成功即删除，登录与验证码流程按 `auth-plan.md` / `captcha-plan.md` 实现。
4. **交付产物齐备**：建库建表脚本 `script.sql`（MySQL）与开发等价脚本 `script_sqlite.sql`、初始化数据脚本 `init_data.sql`、概念/物理 ER 图（HTML + 高清居中 PNG）、V3 详细设计说明书与迁移/预检/预留 DDL。
5. **验证通过**：SQLite 全新建库 + 初始化数据执行成功（15 表、194 行：RBAC 与管理员基线 144 行 + 业务演示数据 50 行，外键/完整性检查通过），MySQL 8.0.43 临时库实测同样通过（CHECK 与 D5 函数唯一索引生效）；两张 ER 图通过 diagram-design 的 `self_check.py` 与 `verify_geometry.py` 检查（0 项问题）并完成渲染后的目视检查。

---

## 2. 数据库总体架构

```mermaid
flowchart LR
    FE["React 19 前端<br/>Vite"] -->|"/api/v1（HTTP/JSON）"| BE["FastAPI 后端<br/>SQLAlchemy 2.0 Async"]
    BE -->|"开发：sqlite+aiosqlite<br/>上线：MySQL 8.4"| RDB[("关系型数据库<br/>15 张基线表")]
    BE -->|"redis.asyncio<br/>开发：fakeredis"| KV[("Redis<br/>captcha:{uuid} · TTL 300s")]
    BE -->|"S3 API"| OBJ[("MinIO<br/>知识库原文件")]
    BE -.->|"ALEMBIC / bootstrap_db.py"| RDB
    subgraph REDIS_NS["Redis 键空间（仅验证码启用）"]
        K1["captcha:{uuid} = 4 位验证码<br/>EX 300s · 成功即 DEL"]
        K2["F4 预留命名空间（未启用）<br/>限流 / 会话 / 缓存"]
    end
    KV --- REDIS_NS
```

**分层职责：**

- **MySQL / SQLite**：唯一的事实来源（Source of Truth），保存平台所有结构化业务数据与版本快照，承担事务一致性与外键级联。
- **Redis**：只保存短生命周期、高并发的临时状态（当前仅验证码），避免登录接口在数据库产生无效写入与清理负担。
- **MinIO**：保存文档原文件；关系库仅保存 `documents.minio_path`（对象路径）与 `file_size_bytes` 等元数据。

### 2.1 关系型数据库：MySQL（生产目标）与 SQLite（开发）

| 维度 | SQLite（开发默认） | MySQL 8.4（生产目标） |
|------|-------------------|----------------------|
| 连接串 | `sqlite+aiosqlite:///./chenguang.db`（`src/core/config.py:DATABASE_URL`） | `mysql+asyncmy://user:pass@host:3306/chenguang?charset=utf8mb4`（上线时切换） |
| 引擎 / 字符集 | 单文件，默认 UTF-8 | InnoDB，`utf8mb4` / `utf8mb4_0900_ai_ci` |
| 自增主键 | `INTEGER PRIMARY KEY` | `BIGINT AUTO_INCREMENT` |
| 更新时间 | `updated_at` 由 ORM `onupdate` 维护 | `DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP` |
| 单例唯一（D5） | 部分唯一索引 `WHERE is_default = 1` / `WHERE is_current = 1` | 函数唯一索引 `((CASE WHEN ... THEN ... ELSE NULL END))`（MySQL 8.0.13+） |
| CHECK 约束 | 表内 `CONSTRAINT ... CHECK` | 表内 `CONSTRAINT ... CHECK`（MySQL 8.0.16+ 生效） |
| 长文本 | `TEXT` | `MEDIUMTEXT`（`prompts.content`、`prompt_versions.content`、`segments.content`） |
| 外键级联 | 连接需 `PRAGMA foreign_keys = ON`（脚本内已开启） | InnoDB 外键强制生效 |

**切换策略（开发 → 上线）：**

1. 开发期执行 `script_sqlite.sql` 建表，`init_data.sql` 初始化数据；文件库默认位于项目根目录 `chenguang.db`。
2. 上线前部署 MySQL 8.4，执行 `script.sql` 建库（`chenguang`）与 15 张表，再执行 `init_data.sql` 初始化基线数据（管理员账号、48 个权限码、3 个角色、91 条角色权限绑定及 50 行业务演示数据，见第 6 章），业务数据由迁移/导入流程接管。
3. 切换仅涉及数据库连接串与异步驱动（如 `asyncmy` / `aiomysql`）；由于已规避 MySQL 专有函数（业务查询使用标准 SQL），SQLAlchemy ORM 与 Repository/Service 代码无需改动。
4. 既有开发库升级而非新建时，使用 `docs/design/db/ddl/migration_v3_1_*` 迁移脚本与 `precheck_v3_1.sql` 预检（详见 `DATABASE_DESIGN_V3.md` 第 6 章）。

### 2.2 NoSQL 数据库：Redis 设计

#### 2.2.1 键空间与数据结构

| 键模式 | 数据结构 | 值 | TTL | 写入时机 | 消费时机 |
|--------|----------|----|-----|----------|----------|
| `captcha:{uuid}` | String | 4 位大写字母/数字（`A-Z`+`0-9`，易混字符替换 `0→O`、`1→I`、`5→S`） | 300 秒（`CAPTCHA_EXPIRE=300`） | `GET /api/v1/captcha` → `CaptchaService.create_captcha` | `POST /api/v1/auth/login` / `POST /api/v1/captcha` → `verify_captcha` 校验成功后立即 `DEL` |

**键设计要点：**

- **命名空间**：`captcha:` 为当前唯一启用前缀（`CAPTCHA_KEY_PREFIX="captcha:"`）；后续功能按 `模块:业务:{id}` 续接，避免键冲突。
- **UUID 作为 key**：`key` 由服务端生成 UUID 并返回给前端，作为验证码会话句柄，不可枚举、不携带业务语义。
- **一次性消费**：校验成功立即删除键，防止重放；校验失败返回业务码并保留原键直至过期或重新获取（前端登录失败自动刷新验证码，生成新键）。
- **错误码约定**：键不存在/已过期 → 业务码 `10001`「验证码不存在或已过期」；取值不一致（忽略大小写比较）→ `10002`「验证码错误」。
- **图片不落库、不落对象存储**：`GET /api/v1/captcha` 返回 `{key, image}`，`image` 为 162×54 PNG 的 `data:image/png;base64,...` 内联数据。

#### 2.2.2 访问边界与约束

| 接口 | 认证要求 | Redis 操作 |
|------|----------|------------|
| `GET /api/v1/captcha` | 公开（白名单） | `SET captcha:{uuid} {code} EX 300` |
| `POST /api/v1/captcha` | 仅认证（不要求权限码） | `GET` 比对 → 成功 `DEL` |
| `POST /api/v1/auth/login` | 公开（白名单） | 内部调用 `verify_captcha`，失败直接返回业务错误，不进入密码校验 |
| 其他业务接口 | `get_current_user` / `require_permission` | **不使用 Redis 缓存权限**（PRD 5.2 要求每次请求从数据库读取用户、角色与权限码，保证授权变更即时生效） |

#### 2.2.3 开发实现与生产配置

| 项目 | 开发（fakeredis） | 生产（Redis 7.x） |
|------|-------------------|------------------|
| 客户端 | `src/infra/redis_cache.py` 模块级 `fakeredis.aioredis.FakeRedis(decode_responses=True)` | 同接口切换为 `redis.asyncio.Redis` |
| 连接配置 | 无需 Docker，零配置 | `REDIS_HOST`、`REDIS_PORT`、`REDIS_PASSWORD`、`REDIS_DB`（`src/core/config.py` / `.env`） |
| 进程模型 | **仅支持单 worker**：fakeredis 为进程内内存，多 worker 间不共享验证码 | 支持多 worker / 多实例共享 |
| 持久化 | 不需要 | RDB 快照 + AOF（`appendonly yes`，`appendfsync everysec`），重启后验证码可继续使用至 TTL 到期（也可接受丢失，登录时重新获取） |
| 内存策略 | 默认 | `maxmemory` + `maxmemory-policy volatile-lru`（仅淘汰带 TTL 的键，避免误删未来非 TTL 数据） |
| 安全 | 本机回环 | 独立实例/内网部署、`requirepass` 强口令、禁用公网暴露、TLS 可选、按环境使用独立 DB 或 key 前缀 |
| 可观测性 | 日志 | 监控连接数、内存、命中率、过期键数、`INFO commandstats`；告警延迟与连接失败 |

**异常处理约定：** Redis 不可用或 fakeredis 抛错时，`GET /captcha` 应返回明确的业务错误响应而非裸 500 堆栈，登录页展示「验证码加载失败，点击重试」。

**F4 预留（当前未启用，不在 `script.sql` / `init_data.sql` 中）：** 速率限制（如 `ratelimit:{scope}:{id}` 滑动窗口）、会话/令牌黑名单、热点配置缓存等命名空间；实施前需在 PRD 中明确 TTL 与失效策略，严禁引入跨请求权限缓存（与 PRD 5.2 冲突）。

---

## 3. 概念设计模型（ER Diagram）

### 3.1 概念模型概述

概念模型以业务语义表达 **13 个实体**，并将 RBAC 的多对多关系直接表示为实体间关系（物理落地为 `user_roles`、`role_permissions` 两张关联表）：

| # | 概念实体（中文） | 物理表 | 核心属性 | 关系说明 |
|---|------------------|--------|----------|----------|
| 1 | 用户 | `users` | id、username、email、is_active、is_superuser | 与角色 M:N |
| 2 | 角色 | `roles` | id、code、name | 与用户 M:N；与权限 M:N |
| 3 | 权限 | `permissions` | id、code（`模块:操作`）、name | 与角色 M:N；共 48 个权限码 |
| 4 | 模型供应商 | `model_providers` | id、name、type、status、endpoint | 1:N 提供模型 |
| 5 | 模型 | `models` | id、model_id、provider_id、status、is_default | 属于供应商；被 Agent 绑定（0..1 : N） |
| 6 | Prompt 模板 | `prompts` | id、name、category、version、status | 1:N 版本快照 |
| 7 | Prompt 版本 | `prompt_versions` | id、prompt_id、version、content、is_current | 属于 Prompt；同一 Prompt 至多一个当前版本 |
| 8 | 知识库 | `knowledge_bases` | id、name、status、document/segment 冗余计数、分块配置 | 1:N 文档；1:N 分段（冗余归属） |
| 9 | 知识库文档 | `documents` | id、knowledge_base_id、file_name、file_size_bytes、status | 属于知识库；1:N 分段 |
| 10 | 文档分段 | `segments` | id、knowledge_base_id、document_id、position、content、keywords | 属于文档与知识库；同文档内 position 唯一 |
| 11 | Agent | `agents` | id、name、type、status、model_id、config、version | **焦点实体**；0..1 绑定模型；1:N 版本快照 |
| 12 | Agent 版本 | `agent_versions` | id、agent_id、version、config、is_current | 属于 Agent；同一 Agent 至多一个当前版本 |
| 13 | 工具 | `tools` | id、name、type、status、call_count_7d | 独立实体，由 Agent 配置 JSON 按名称引用（无外键） |

> 概念模型不表达外键列、索引与约束细节；这些内容落在物理模型与 `script.sql` 中。

### 3.2 概念模型产物

| 产物 | 路径 | 说明 |
|------|------|------|
| **概念模型 PNG（高清居中）** | `docs/design/db/er_conceptual_model.png` | 3600×2640 像素（1800×1320 视口 @2x），HTML 页 flex 水平/垂直居中 |
| 概念模型 HTML（源文件） | `docs/design/db/er_conceptual_model.html` | 自包含单文件 + 内联 SVG；diagram-design 类型 ER，采用项目淡蓝 token（`#f1f6fb` 纸面、`#0c2036` 墨色、`#1f57c3` 焦点蓝） |
| Mermaid 概念 ER 源码 | `docs/design/db/er/domain_er.mmd` | 可在 Mermaid 渲染器中复用 |

**概念模型视觉规范：** 13 个实体按 5 个逻辑分区排布（RBAC · 用户与权限 / 模型接入 / Prompt 编排 / 知识库 RAG / Agent 与工具）；`agents` 为唯一焦点实体（强调色标题带）；关系线采用正交圆角路径，两端标注基数（`1` / `N` / `M` / `0..1`），关系名使用 12px 中文标签并带遮罩；底部为图例条。

---

## 4. 物理设计模型

### 4.1 物理模型产物

| 产物 | 路径 | 说明 |
|------|------|------|
| **物理模型 PNG（高清居中）** | `docs/design/db/er_physical_model.png` | 4400×3560 像素（2200×1780 视口 @2x），HTML 页 flex 水平/垂直居中 |
| 物理模型 HTML（源文件） | `docs/design/db/er_physical_model.html` | 自包含单文件 + 内联 SVG；diagram-design 类型 Database Schema，列级外键锚定 |
| 物理 DDL（MySQL 8.4） | `docs/design/db/script.sql` | 建库 + 15 张表 + 索引/约束（可直接执行） |
| 物理 DDL（SQLite 开发） | `docs/design/db/script_sqlite.sql` | 与 MySQL 语义对齐的 SQLite 建表脚本 |
| 基线目标 DDL（拆分版） | `docs/design/db/ddl/schema_v3_target_mysql.sql` / `schema_v3_target_sqlite.sql` | 无库级/删表语句的干净目标结构，供审查与迁移比对 |
| 详细设计与迁移脚本 | `docs/design/db/DATABASE_DESIGN_V3.md`、`docs/design/db/ddl/migration_v3_1_*`、`precheck_v3_1.sql` | V3.1 决策全文、存量库 Expand/Contract/Rollback 迁移与预检 |
| F4/F5 预留模型 | `docs/design/db/ddl/reserved_f4_f5_mysql.sql`、`docs/design/db/er/reserved_f4_f5_er.mmd` | 10 张后续规划表（api_keys、audit_logs、alert_rules/instances、system_settings、conversations 等），不进入当前 `script.sql` |

**物理模型视觉规范：** 15 张表按 5 个虚线逻辑分区排布；每表展示表头（`chenguang.<table>` + `TABLE` 标签）、关键列（列名 + SQL 类型 + `PK`/`FK`/`UQ`/`NN` 约束徽标），其余列以 `+ N more columns` 折叠（完整列字典见 `DATABASE_DESIGN_V3.md` 第 4 章与 `script.sql`）；11 条外键以列级锚点方式连接，统一标注 `ON DELETE CASCADE` / `ON DELETE SET NULL`；底部图例说明约束徽标、外键与分区。

### 4.2 关键设计决策（V3.1）

| 编号 | 决策 | 落地位置 | 理由 |
|------|------|----------|------|
| D1 | `segments.keywords JSON NULL` 预留 | `script.sql` / `script_sqlite.sql` | PRD 8.3 待决字段；先占位不启用，避免后续 DDL 变更 |
| D2 | `documents.file_size`（VARCHAR）→ `file_size_bytes BIGINT NOT NULL DEFAULT 0` | 15 张表定义 | 语义化字节数，支持排序/统计/阈值校验（≥0） |
| D3 | 12 个显式二级索引（含 `user_roles.role_id`、`role_permissions.permission_id` 反向索引） | `script.sql` `KEY` / `CREATE INDEX` | 外键列与高频筛选列（status、category、provider_id、model_id、knowledge_base_id 等）查询加速 |
| D4 | 业务复合唯一约束：`prompt_versions(prompt_id, version)`、`agent_versions(agent_id, version)`、`segments(document_id, position)` | 表内 `UNIQUE KEY` | 保证版本号与分段位序不重复 |
| D5 | 单例唯一约束：`models.is_default` 全表至多一个 TRUE；`prompt_versions.is_current` 按 `prompt_id` 至多一个；`agent_versions.is_current` 按 `agent_id` 至多一个 | MySQL 函数唯一索引 / SQLite 部分唯一索引 | 数据库层保证「唯一默认/当前版本」不变量 |
| D6 | 34 个 CHECK 约束覆盖 8 张表（枚举值、非负计数、价格/成功率区间、`chunk_overlap < chunk_size`、阈值 [0,1] 等） | `script.sql` / `script_sqlite.sql` | 在 MySQL 8.0.16+ 生效，拦截非法枚举与负数 |
| — | 长文本列使用 `MEDIUMTEXT`；时间统一 UTC；默认时间戳与 `updated_at` 自动更新；DDL 显式 `COMMENT` | 全部表 | 避免大文本截断（16MB 上限），排查与审计友好 |

### 4.3 物理表清单（15 张）

| # | 表名 | 所属模块 | 主键 | 外键（→ 目标 · 删除行为） | 主要约束 / 索引 | 行数（初始化后） |
|---|------|----------|------|--------------------------|-----------------|------------------|
| 1 | `users` | RBAC | `id` | — | `ux_users_username`、`ux_users_email` | 1 |
| 2 | `roles` | RBAC | `id` | — | `ux_roles_code` | 3 |
| 3 | `permissions` | RBAC | `id` | — | `ux_permissions_code` | 48 |
| 4 | `user_roles` | RBAC | `(user_id, role_id)` | `user_id → users.id` CASCADE；`role_id → roles.id` CASCADE | `idx_user_roles_role_id` | 1 |
| 5 | `role_permissions` | RBAC | `(role_id, permission_id)` | `role_id → roles.id` CASCADE；`permission_id → permissions.id` CASCADE | `idx_role_permissions_permission_id` | 91 |
| 6 | `model_providers` | 模型接入 | `id` | — | `idx_model_providers_status`；2 CHECK | 5 |
| 7 | `models` | 模型接入 | `id` | `provider_id → model_providers.id` CASCADE | `ux_models_model_id`、`idx_models_provider_id`、`idx_models_status`、`ux_models_default`（D5）；4 CHECK | 10 |
| 8 | `prompts` | Prompt | `id` | — | `idx_prompts_category`、`idx_prompts_status`；1 CHECK | 4 |
| 9 | `prompt_versions` | Prompt | `id` | `prompt_id → prompts.id` CASCADE | `ux_prompt_versions_prompt_version`（D4）、`ux_prompt_versions_current`（D5） | 4 |
| 10 | `knowledge_bases` | 知识库 RAG | `id` | — | `idx_knowledge_bases_status`；9 CHECK | 3 |
| 11 | `documents` | 知识库 RAG | `id` | `knowledge_base_id → knowledge_bases.id` CASCADE | `idx_documents_knowledge_base_id`；5 CHECK | 4 |
| 12 | `segments` | 知识库 RAG | `id` | `knowledge_base_id → knowledge_bases.id` CASCADE；`document_id → documents.id` CASCADE | `ux_segments_document_position`（D4）、`idx_segments_knowledge_base_id`；4 CHECK | 8 |
| 13 | `tools` | 工具 | `id` | — | `ux_tools_name`；5 CHECK | 4 |
| 14 | `agents` | Agent | `id` | `model_id → models.id` SET NULL（可空） | `idx_agents_model_id`、`idx_agents_status`；4 CHECK | 4 |
| 15 | `agent_versions` | Agent | `id` | `agent_id → agents.id` CASCADE | `ux_agent_versions_agent_version`（D4）、`ux_agent_versions_current`（D5） | 4 |

> 说明：`segments` 同时保留 `knowledge_base_id` 与 `document_id` 两个外键，前者为冗余归属以便按知识库检索/统计，删除知识库时可直接级联清理分段。
> 完整字段级数据字典（列名、类型、可空、默认值、注释）见 `DATABASE_DESIGN_V3.md` 第 4 章与 `script.sql`。

### 4.4 外键关系一览（11 条）

| 子表.列 | 父表.列 | ON DELETE |
|---------|---------|-----------|
| `user_roles.user_id` | `users.id` | CASCADE |
| `user_roles.role_id` | `roles.id` | CASCADE |
| `role_permissions.role_id` | `roles.id` | CASCADE |
| `role_permissions.permission_id` | `permissions.id` | CASCADE |
| `models.provider_id` | `model_providers.id` | CASCADE |
| `prompt_versions.prompt_id` | `prompts.id` | CASCADE |
| `documents.knowledge_base_id` | `knowledge_bases.id` | CASCADE |
| `segments.knowledge_base_id` | `knowledge_bases.id` | CASCADE |
| `segments.document_id` | `documents.id` | CASCADE |
| `agents.model_id` | `models.id` | SET NULL |
| `agent_versions.agent_id` | `agents.id` | CASCADE |

> F4/F5 预留 10 张表及其外键关系未包含在当前 `script.sql` 中，单独存放于 `ddl/reserved_f4_f5_mysql.sql` 与 `er/reserved_f4_f5_er.mmd`。

---

## 5. 数据库与表脚本说明

### 5.1 `script.sql`（MySQL 8.4 目标生产）

- **位置**：`docs/design/db/script.sql`
- **内容**：`SET NAMES utf8mb4` → `SET time_zone = '+00:00'`（会话 UTC）→ 关闭外键检查 → `CREATE DATABASE IF NOT EXISTS chenguang`（utf8mb4 / utf8mb4_0900_ai_ci）→ `USE chenguang` → 按依赖逆序 `DROP TABLE IF EXISTS`（15 张）→ 恢复外键检查 → 建 15 张表（字段、主键、唯一键、二级索引、外键、CHECK、默认值、`ON UPDATE CURRENT_TIMESTAMP`、注释）→ 3 个 D5 函数唯一索引。
- **适用版本**：MySQL 8.0.16+（CHECK 生效）；函数索引需 8.0.13+；目标 MySQL 8.4。
- **执行方式**：

```bash
mysql -u root -p --default-character-set=utf8mb4 < docs/design/db/script.sql
mysql -u root -p --default-character-set=utf8mb4 chenguang < docs/design/db/init_data.sql
```

- **注意**：脚本包含 `DROP TABLE IF EXISTS`，仅用于全新初始化或确认可清空的库；存量库升级请使用 `ddl/migration_v3_1_mysql_up.sql` → `migration_v3_1_mysql_contract.sql`（含 `precheck_v3_1.sql` 预检），回滚使用 `migration_v3_1_mysql_down.sql`。

### 5.2 `script_sqlite.sql`（SQLite 本地开发）

- **位置**：`docs/design/db/script_sqlite.sql`
- **内容**：`PRAGMA foreign_keys = OFF` → 逆序 `DROP TABLE IF EXISTS` → `PRAGMA foreign_keys = ON` → 15 张表的 SQLite 等价 DDL（`INTEGER PRIMARY KEY` 自增、表内 `CHECK`/`FOREIGN KEY`、3 个部分唯一索引 `WHERE is_default = 1` / `WHERE is_current = 1`、12 个 `CREATE INDEX`）。
- **执行方式**：

```bash
sqlite3 chenguang.db < docs/design/db/script_sqlite.sql
sqlite3 chenguang.db < docs/design/db/init_data.sql
```

- **与 MySQL 差异**：无 `ON UPDATE CURRENT_TIMESTAMP`（由 ORM `onupdate` 维护）；单例唯一使用部分唯一索引；外键级联依赖连接级 `PRAGMA foreign_keys = ON`。
- **注意**：同样含删表语句，仅用于全新初始化；既有开发库可用 `bootstrap_db.py` 备份重建或 `ddl/migration_v3_1_sqlite_up.sql` 增量升级。

---

## 6. 初始化数据脚本说明（`init_data.sql`）

- **位置**：`docs/design/db/init_data.sql`
- **方言兼容**：使用标准 SQL（显式主键 `INSERT`、`BEGIN/COMMIT`、`NULL`/`1`/`0`、标准单引号转义与 UTF-8 文本），可同时在 MySQL 8.4 与 SQLite 3.35+ 执行；JSON 列写入合法 JSON 字符串（无转义反斜杠，`ensure_ascii=False` 保留中文）。
- **执行前提**：目标库已由 `script.sql` 或 `script_sqlite.sql` 建表且为空库；本脚本为**一次性静态初始化**，对已有数据的库重复执行将因主键/唯一键冲突失败；运行时幂等种子与存量库升级仍由根目录 `init_data.py` 负责（PRD 5.4.2）。

### 6.1 初始化内容

| 区块 | 表 | 行数 | 说明 |
|------|----|------|------|
| 管理员账号 | `users` | 1 | `admin` / `123456` / `admin@example.com`，`is_active=1`、`is_superuser=1`；bcrypt 哈希与现有 `init_data.py` 一致；**上线后必须修改默认密码** |
| 预设角色 | `roles` | 3 | `admin`（管理员，id=1）、`operator`（运营人员，id=2）、`viewer`（只读用户，id=3）；超级管理员不建为角色 |
| 权限码 | `permissions` | 48 | 按 `PROJECT_SPEC_V3.md` §5.3.2 完整清单，`id` 与清单序号 1–48 一致；模块分布：user 5、role 5、permission 4、provider 5、model 5、prompt 6、knowledge 6、tool 5、agent 7 |
| 用户角色 | `user_roles` | 1 | `admin` 账号绑定 `admin` 角色 |
| 角色权限 | `role_permissions` | 91 | `admin` 绑 48 个；`operator` 绑 34 个（provider 5 + model 5 + prompt 6 + knowledge 6 + tool 5 + agent 7）；`viewer` 绑 9 个 `read` 权限码 |
| 模型供应商 | `model_providers` | 5 | OpenAI、Anthropic、阿里云通义千问、智谱AI、DeepSeek |
| 模型 | `models` | 10 | 含 GPT-4o（唯一 `is_default=1`）、GPT-4o Mini、Claude 3.5 Sonnet 等 |
| Prompt / 版本 | `prompts` / `prompt_versions` | 4 / 4 | 每个 Prompt 一个 `v1.0` 当前版本快照 |
| 知识库 / 文档 / 分段 | `knowledge_bases` / `documents` / `segments` | 3 / 4 / 8 | 文档 `file_size` 已按 D2 换算为 `file_size_bytes`；`segments.keywords` 按 D1 置 `NULL` |
| 工具 | `tools` | 4 | 代码执行器、天气查询、网络搜索、计算器 |
| Agent / 版本 | `agents` / `agent_versions` | 4 / 4 | 每个 Agent 一个当前版本快照；`model_id` 引用上述模型 |
| **合计** | 15 张表 | **194** | — |

### 6.2 数据转换说明（相对旧演示库）

| 字段 | 旧数据（V1 演示库） | 新数据（V3） | 处理规则 |
|------|---------------------|--------------|----------|
| `prompts.tags` / `variables`、`tools.config` / `function_definition`、`agents.config`、`agent_versions.config` | `\uXXXX` 转义 JSON 字符串 | 中文原样 JSON 字符串 | 重新 `json.dumps(ensure_ascii=False)` 并压缩空白，SQLite / MySQL JSON 列均可解析 |
| `documents.file_size` | `"4.2 KB"` 等展示字符串 | `file_size_bytes BIGINT` | 按 1 KB = 1024 B 四舍五入取整换算（与迁移回填公式 `ROUND(... * 1024)` 一致）：4.2 KB→4301、2.8 KB→2867、156 KB→159744、6.5 KB→6656 |
| `segments.keywords` | 字段不存在 | `NULL` | 按 D1 预留 |
| 时间字段 | 带微秒的 ISO 字符串 | `YYYY-MM-DD HH:MM:SS` | 统一去微秒，MySQL `DATETIME` 与 SQLite 均兼容；旧演示库 `prompt_versions.published_at` / `agent_versions.published_at` / `documents.processed_at` 记录了 UTC+8 本地时间（`13:30:02`），已校正为 UTC `05:30:02`（与 `created_at` 同刻），符合「时间统一存 UTC」口径；`users.last_login` 置 `NULL` |
| `users` | 本地演示库含 `admin`、`zhangsan` 两个账号 | 仅初始化 `admin` | `zhangsan` 为本地测试账号，不属于 PRD 规定的初始化种子；如需演示可另行创建 |

### 6.3 运行时幂等种子（`init_data.py`，后续开发任务）

本脚本只解决「空库一次性初始化」；PRD 5.4.2 要求的 `init_data.py` 重构（按 `permissions.code`、`roles.code`、`users.username` 幂等 upsert、存量库清理旧权限码、修正 `operator` 绑定、确保 `admin` 角色等）属于后端代码实施任务，尚未在本次数据库设计文档中修改代码。

---

## 7. 安全、约束与运维建议

1. **凭据与密钥**：`users.hashed_password` 仅存 bcrypt 哈希；`model_providers.api_key` 由应用层加密存储且接口不返回明文；`.env` 不提交仓库；生产 `init_data.sql` 中的演示 API Key 必须替换。
2. **最小权限**：应用连接账号仅授予 `chenguang` 库 DML/DDL 所需权限；迁移使用单独账号；Redis 独立密码、内网访问。
3. **数据完整性**：保持 `PRAGMA foreign_keys = ON`（SQLite 每个连接）与 MySQL InnoDB 外键；禁止在业务代码中绕过 D5 单例约束（切换 `is_default` / `is_current` 时在同一事务中先取消旧值或按「先清后设」执行）。
4. **字符集与时区**：MySQL 库/表统一 `utf8mb4`，连接串指定 `charset=utf8mb4`；应用与数据库统一 UTC 存储（MySQL 服务器/连接会话 `time_zone` 设为 `+00:00`，`script.sql` 已内置 `SET time_zone = '+00:00'`），展示层转换时区。
5. **迁移发布**：存量库升级严格按「`precheck_v3_1.sql` 预检 → `_up` Expand → 数据回填 → `_contract` 收口 → 验收」顺序；任一预检失败不得执行迁移。
6. **备份恢复**：MySQL 每日全量 + binlog 增量；SQLite 开发库可直接文件备份（`bootstrap_db.py` 损坏时备份重建）；Redis 启用 RDB/AOF。

---

## 8. 验证与验收记录

| 验证项 | 方法 | 结果 |
|--------|------|------|
| SQLite 建表脚本 | 在临时 SQLite 库执行 `script_sqlite.sql` | 通过：15 张表、`PRAGMA integrity_check` = ok |
| SQLite 初始化数据 | 继续执行 `init_data.sql` | 通过：`users=1, roles=3, permissions=48, user_roles=1, role_permissions=91 (48/34/9), model_providers=5, models=10, prompts=4, prompt_versions=4, knowledge_bases=3, documents=4, segments=8, tools=4, agents=4, agent_versions=4`；`PRAGMA foreign_key_check` 无异常 |
| 初始化数据约束验证 | 尝试写入第二个 `is_default=1` 模型；尝试将 `tools.success_rate` 设为 101 | 分别触发 `UNIQUE constraint failed: models.is_default` 与 `CHECK constraint failed: chk_tools_success_rate`，约束生效 |
| 旧演示数据转换 | 解析 JSON 列并核对文档字节数、关键词空值 | 通过：JSON 均可解析且无转义反斜杠；`file_size_bytes = 4301/2867/159744/6656`；8 条 `segments.keywords IS NULL` |
| 建表脚本可重复性 | 对同一 SQLite 库再次执行 `script_sqlite.sql` + `init_data.sql` | 通过：重建后数据一致 |
| 概念 ER 图自动检查 | `python .claude/skills/diagram-design/scripts/self_check.py docs/design/db/er_conceptual_model.html` | 通过（0 findings） |
| 概念 ER 图几何检查 | `python .claude/skills/diagram-design/scripts/verify_geometry.py docs/design/db/er_conceptual_model.html` | 通过（0 findings） |
| 物理 ER 图自动检查 | `self_check.py docs/design/db/er_physical_model.html` | 通过（0 findings） |
| 物理 ER 图几何检查 | `verify_geometry.py docs/design/db/er_physical_model.html` | 通过（0 findings） |
| ER 图 PNG 输出 | Edge headless（`--force-device-scale-factor=2`）对居中 HTML 截图，并目视检查 | `er_conceptual_model.png` 3600×2640、`er_physical_model.png` 4400×3560；版面无裁切/重叠，图形在页面中水平垂直居中 |
| MySQL 脚本 | 审查环节在 MySQL 8.0.43 临时库实测执行 `script.sql` + `init_data.sql`（测后已清理） | 通过：15 张表、194 行数据；重复写入第二个 `is_default=1` 报 `1062`、`success_rate=101` 报 `3819`（CHECK 生效）、删除模型后 `agents.model_id` 自动置 `NULL`（`ON DELETE SET NULL` 生效）；MySQL 8.4 目标版本待上线前做一次空库验收 |

> ER 图渲染说明：diagram-design 的 `export_png.py` 依赖 Playwright（当前环境未安装），因此采用本机 Edge 无头截图方式输出同源 PNG；HTML/SVG 源文件与自动检查均使用该 skill 的脚本完成。

---

## 9. 产物清单

| 产物 | 路径 | 类型 |
|------|------|------|
| 数据库设计报告（本文档） | `docs/design/db/DATABASE_DESIGN_REPORT.md` | Markdown |
| V3 详细设计说明书（数据字典、V3.1 决策全文、迁移设计） | `docs/design/db/DATABASE_DESIGN_V3.md` | Markdown |
| 建库建表脚本（MySQL 8.4） | `docs/design/db/script.sql` | SQL |
| 建表脚本（SQLite 开发） | `docs/design/db/script_sqlite.sql` | SQL |
| 初始化数据脚本（MySQL/SQLite 通用） | `docs/design/db/init_data.sql` | SQL |
| 概念 ER 图（高清居中 PNG） | `docs/design/db/er_conceptual_model.png` | PNG（3600×2640） |
| 概念 ER 图（HTML/SVG 源） | `docs/design/db/er_conceptual_model.html` | HTML |
| 物理 ER 图（高清居中 PNG） | `docs/design/db/er_physical_model.png` | PNG（4400×3560） |
| 物理 ER 图（HTML/SVG 源） | `docs/design/db/er_physical_model.html` | HTML |
| 基线目标 DDL / 迁移 / 预检 / F4-F5 预留 | `docs/design/db/ddl/*.sql` | SQL |
| Mermaid ER 来源与预览 | `docs/design/db/er/domain_er.mmd`、`reserved_f4_f5_er.mmd`、`er_diagrams.html` | Mermaid / HTML |

---

## 10. 遗留事项

1. **代码层实施**：SQLAlchemy ORM 模型、`init_data.py` 幂等重构、权限校验中间件、MySQL 异步驱动切换等属于后续开发任务，本次仅交付数据库设计与脚本/图表产物。
2. **MySQL 实机验证**：在具备 MySQL 8.4 的环境执行 `script.sql` + `init_data.sql` 并运行 `ddl/precheck_v3_1.sql`；建议纳入 CI 的数据库契约测试。
3. **F4/F5 预留表**：待对应功能进入迭代后，从 `ddl/reserved_f4_f5_mysql.sql` 取用并补充专属幂等种子与 Redis 命名空间设计。
4. **Redis 生产化**：上线前完成独立 Redis 实例、密码、持久化与监控告警配置；若后端启用多 worker，必须切换真实 Redis 并移除 fakeredis 分支。
