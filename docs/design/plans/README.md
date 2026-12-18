# 辰光 Agent 平台 V2 — 设计计划书索引

> **口径更新（2026-12-18）**：UI 原型与视觉基线已由 `docs/design/ui/` 的淡蓝色系独立静态原型库取代（见 `docs/design/ui/ChenguangAgentDesign.md` 与 `docs/prd/PROJECT_SPEC_V3.md` 第 16.1 节）。本目录下的 `ui-design-plan.md` 与旧 `docs/ui/` 单文件原型保留为 V2 历史规划参考，其中暖色令牌与内联原型规范不再适用。

> 文档版本：V1.0 ｜ 编写日期：2026-12-17 ｜ 状态：待评审
> 需求依据：`docs/prd/PROJECT_SPEC_V2.md`（V2.0）
> 目录：`docs/design/plans/`

本目录存放辰光 Agent 平台 V2 的**设计计划书**。每份计划书均覆盖三个设计要素——**架构设计、UI 页面设计、数据库设计（概念类图 + 物理 ER 模型）**，并遵循项目约定：**只写文档，不编写实现代码**（Mermaid 图示除外）。

## 1. 计划书清单

### 1.1 总纲类（跨模块）

| 计划书 | 范围 | 对应 PRD |
|--------|------|----------|
| [architecture-plan.md](architecture-plan.md) | 前后端分离总体架构、技术栈、模块边界、请求链路、认证授权接入点、运行与部署、已知风险 | 第 2、3、4、5.5 章 |
| [database-plan.md](database-plan.md) | 全域数据库设计：概念模型（13 实体类图） + 物理模型（15 张表 ER）、枚举、约束索引、V2 影响 | 第 3、5.4、7、8、10.3 章 |
| [ui-design-plan.md](ui-design-plan.md) | PC Web 设计系统、全量页面清单（41 条路由 / 38 个页面组件）、静态原型（HTML+CSS+JS）规范、菜单权限联动 | 第 5.6、9、10.4 章 |
| [rbac-plan.md](rbac-plan.md) | RBAC 授权机制、48 个权限码、4 档角色、401/403 错误约定、种子数据与存量迁移、接口权限映射总表、`/users/me` 与前端联动 | 第 4、5、7、8、9、10 章 |

### 1.2 业务模块类（11 个后端模块）

| 计划书 | 对应后端模块 | 路由前缀 | 权限码 | 数据表 | 前端页面 | PRD |
|--------|--------------|----------|--------|--------|----------|-----|
| [auth-plan.md](auth-plan.md) | `src/modules/auth` | `/api/v1/auth` | 无（公开登录） | 读 `users`（更新 `last_login`） | `/login` | 5.1.1、5.1.2、5.5 |
| [captcha-plan.md](captcha-plan.md) | `src/modules/captcha` | `/api/v1/captcha` | 无（GET 公开） | 无（Redis） | 登录页内组件 | 5.1.1、9.1 |
| [user-plan.md](user-plan.md) | `src/modules/user` | `/api/v1/users` | `user:*`（5） | `users`、`user_roles`、`roles`、`permissions` | `/system/users`、`/profile` | 5.2–5.6、7、9.2 |
| [role-plan.md](role-plan.md) | `src/modules/role` | `/api/v1/roles` | `role:*`（5） | `roles`、`role_permissions`、`permissions`、`user_roles` | `/system/roles` | 5.2–5.4、7、8 |
| [permission-plan.md](permission-plan.md) | `src/modules/permission` | `/api/v1/permissions` | `permission:*`（4） | `permissions`、`role_permissions` | `/system/permissions` | 5.3、5.4、7 |
| [provider-plan.md](provider-plan.md) | `src/modules/provider` | `/api/v1/providers` | `provider:*`（5） | `model_providers`、`models` | `/models/providers` | 5.2–5.4、7、8 |
| [model-plan.md](model-plan.md) | `src/modules/model` | `/api/v1/models` | `model:*`（5，含预留 `model:test`） | `models`、`model_providers`、`agents` | `/models`、`/models/create`、`/models/:id/edit`、`/models/:id/test` | 5.2–5.4、7、8 |
| [prompt-plan.md](prompt-plan.md) | `src/modules/prompt` | `/api/v1/prompts` | `prompt:*`（6） | `prompts`、`prompt_versions` | `/prompts`、`/prompts/create`、`/prompts/:id/edit`、`/prompts/:id/versions` | 5.2–5.4、7、8 |
| [knowledge-plan.md](knowledge-plan.md) | `src/modules/knowledge` | `/api/v1/knowledge-bases` | `knowledge:*`（6） | `knowledge_bases`、`documents`、`segments` | `/knowledge` 等 6 页 | 5.2–5.4、7、8 |
| [tool-plan.md](tool-plan.md) | `src/modules/tool` | `/api/v1/tools` | `tool:*`（5） | `tools` | `/tools`、`/tools/create`、`/tools/:id` | 5.2–5.4、7、8 |
| [agent-plan.md](agent-plan.md) | `src/modules/agent` | `/api/v1/agents` | `agent:*`（7，含预留 `agent:test`） | `agents`、`agent_versions`、`models` | `/agents` 等 6 页 | 5.2–5.4、7、8 |

## 2. 设计三要素覆盖矩阵

| 计划书 | 架构设计 | UI 页面设计（原型） | 概念模型（类图） | 物理模型（ER） | 任务分解 | 验收标准 |
|--------|:--------:|:------------------:|:----------------:|:--------------:|:--------:|:--------:|
| architecture-plan | ✅ | 概述 | — | — | ✅ | ✅ |
| database-plan | ✅ | — | ✅ 全域 13 类 | ✅ 全域 15 表 | ✅ | ✅ |
| ui-design-plan | ✅ 前端 | ✅ 全域页面/原型规范 | — | — | ✅ | ✅ |
| rbac-plan | ✅ | 菜单联动 | 用户/角色/权限链 | 接口映射表 | ✅ | ✅ |
| auth-plan | ✅ | ✅ `v0_login.html` | ✅ | ✅ `users` 等 | ✅ | ✅ |
| captcha-plan | ✅ | ✅ 登录页组件 | ✅（Redis 对象，无表） | ✅（明确无表） | ✅ | ✅ |
| user-plan | ✅ | ✅ `v9_system.html` 用户视图 | ✅ | ✅ `users` 等 | ✅ | ✅ |
| role-plan | ✅ | ✅ `v9_system.html` 角色视图 | ✅ | ✅ `roles` 等 | ✅ | ✅ |
| permission-plan | ✅ | ✅ `v9_system.html` 权限视图 | ✅ | ✅ `permissions` 等 | ✅ | ✅ |
| provider-plan | ✅ | ✅ `v3_models.html` 供应商分区 | ✅ | ✅ `model_providers` | ✅ | ✅ |
| model-plan | ✅ | ✅ `v3_models.html` | ✅ | ✅ `models` | ✅ | ✅ |
| prompt-plan | ✅ | ✅ `v4_prompts.html` | ✅ | ✅ `prompts`/`prompt_versions` | ✅ | ✅ |
| knowledge-plan | ✅ | ✅ `v5_kb.html` | ✅ | ✅ `knowledge_bases`/`documents`/`segments` | ✅ | ✅ |
| tool-plan | ✅ | ✅ `v6_tools.html` | ✅ | ✅ `tools` | ✅ | ✅ |
| agent-plan | ✅ | ✅ `v2_agents.html` | ✅ | ✅ `agents`/`agent_versions` | ✅ | ✅ |

> `architecture-plan.md` 作为总纲提供全系统逻辑架构图与部署架构；`database-plan.md` 提供全域类图与 ER 图；各模块计划书提供模块级类图与 ER 图。

## 3. PRD V2 需求追溯矩阵

| PRD 需求 | 说明 | 主要落点 |
|----------|------|----------|
| R1 认证落地 | 所有受保护接口强制登录校验，未登录 401 | `rbac-plan.md` 第 2、4、6.3 节；`auth-plan.md` 第 2 章；各模块计划 2.2 节接口映射 |
| R2 授权机制 | 功能级权限校验链 | `rbac-plan.md` 第 2 章（`require_permission`）；各模块计划接口权限表 |
| R3 权限码体系 | 统一 `模块:操作`，48 个权限码，废弃通配符 | `rbac-plan.md` 第 3 章；`permission-plan.md`；`database-plan.md` 4.4 节 |
| R4 角色与种子数据 | 4 档角色、重构 `init_data.py` | `rbac-plan.md` 第 3.3、5 章；`role-plan.md` 2.4 节；`database-plan.md` 4.1/4.4 节 |
| R5 错误与响应约定 | 标准 HTTP 401/403，与前端对齐 | `rbac-plan.md` 第 4 章；`auth-plan.md`；`ui-design-plan.md` 4.4 节 |
| R6 前端菜单联动 | `/users/me` 返回权限码，侧边栏过滤 | `rbac-plan.md` 第 7 章；`ui-design-plan.md` 第 4 章；`user-plan.md` 2.4 节 |
| F1 智能助手 | 后续迭代占位 | `architecture-plan.md` 1.4 节（不设计细节） |
| F2 按钮级权限 | 非本期目标 | 各计划明确范围外；`ui-design-plan.md` 4.3 节说明 viewer 按钮行为 |
| F3 行级权限 | 非本期目标 | `architecture-plan.md` 1.4 节；`rbac-plan.md` 全局约束 |

## 4. 一致性基线（跨计划固定值）

| 基线项 | 固定值 | 权威来源 |
|--------|--------|----------|
| 后端模块 | 11 个：auth/captcha/user/role/permission/provider/model/prompt/knowledge/tool/agent | `architecture-plan.md` 3.2 节 |
| 权限码 | 48 个（user 5 + role 5 + permission 4 + provider 5 + model 5 + prompt 6 + knowledge 6 + tool 5 + agent 7） | `rbac-plan.md` 3.2 节 |
| 角色 | `admin`（48）、`operator`（34）、`viewer`（9）+ 超级管理员（`is_superuser=true`，不建角色） | `rbac-plan.md` 3.3 节 |
| 数据表 | 15 张（见 `database-plan.md` 4.1 节） | `database-plan.md` |
| 前端路由 / 页面组件 | 41 条路由 / 38 个页面组件文件 | `ui-design-plan.md` 1.1 节 |
| 静态原型 | `docs/ui/v1..v9*.html` 9 个现有 + 新增 `v0_login.html` | `ui-design-plan.md` 3.1 节 |
| 公开接口 | `GET /health`、`POST /api/v1/auth/login`、`GET /api/v1/captcha` | `rbac-plan.md` 6.1 节 |
| 仅认证接口 | `GET /api/v1/users/me`、`POST /api/v1/captcha` | `rbac-plan.md` 6.2 节 |
| 401/403 响应体 | `{"code":401,"message":"未登录或 token 已过期","data":null}` / `{"code":403,"message":"无权限执行此操作","data":null}` | `rbac-plan.md` 4.1 节 |
| 架构形态 | 前后端分离；前端 React 19 PC Web（无移动端/小程序）；后端 Python 3.13 + FastAPI + SQLAlchemy 2.0 + Pydantic v2 | `architecture-plan.md` 1.2 节 |

## 5. 已知差异与待确认项（实施前需关注）

| 项 | 说明 | 依据 |
|----|------|------|
| `POST /models/{id}/test`、`POST /agents/{id}/test` 未实现 | 权限码 `model:test` / `agent:test` 保留；前端测试页需显示占位态，不虚构接口 | `rbac-plan.md` 6.4 节；`model-plan.md`；`agent-plan.md` |
| 回滚接口路径差异 | 实际为 `POST /prompts/{id}/rollback`、`POST /agents/{id}/rollback`（请求体传 `version_id`），非 PRD 9.2 的 `/versions/{vid}/rollback` | `rbac-plan.md` 6.4 节 |
| `GET /roles/{id}/permissions` 无独立路由 | 角色详情/PUT 响应已含 `permissions` | `role-plan.md` Review Focus |
| `user:update` 无对应路由 | 权限码保留，本期不新增接口 | `rbac-plan.md` 3.2 节；`user-plan.md` |
| 知识库检索测试未实现 | `retrieval-test` 当前返回 `null`；前端需处理占位态 | `knowledge-plan.md` Review Focus |
| `POST /api/v1/captcha` 白名单归属 | PRD 白名单只公开 GET，该 POST 按“仅认证”处理；登录内部校验验证码 | `rbac-plan.md` 6.2 节；`captcha-plan.md` |
| SQLite 外键 PRAGMA 未开启 | 需在连接层开启，否则级联与 SET NULL 不生效 | `database-plan.md` Review Focus |
| 既有代码缺陷 | `RoleService` 异常位置参数、`/users/me` 缺字段、日志打印 token/验证码、评估数据等 | 各模块计划 Review Focus 与任务 |

## 6. 阅读顺序建议

1. `architecture-plan.md` — 了解前后端分离总体架构与模块边界。
2. `database-plan.md` — 了解 15 张表的全域概念模型与物理 ER。
3. `ui-design-plan.md` — 了解 PC 端设计系统、页面清单与原型规范。
4. `rbac-plan.md` — 了解 V2 核心：权限码、角色、401/403、种子数据、接口映射与菜单联动。
5. 按需阅读 11 个业务模块计划书。

## 7. 现状与计划边界说明

本目录是 **V2 设计计划书（待评审）**，描述目标设计与后续实施任务；它不改变当前代码运行状态，实施前请知悉：

| 项 | 当前状态 | 计划目标 |
|----|----------|----------|
| `init_data.py` 种子数据 | 仍为 V1 旧版：旧式权限码（`user:list`、`agent:*` 等）与 `admin`/`operator` 两个角色，`operator` 仅 3 个只读权限 | 按 `rbac-plan.md` 第 5 章重构为 48 个权限码、`admin`/`operator`/`viewer` 三角色（48/34/9 绑定）与超级管理员账号 |
| 接口认证/授权 | 多数接口未挂认证；认证错误返回 HTTP 200 + body code | 按 `rbac-plan.md` 接入 `get_current_user` / `require_permission`，认证/授权错误改 HTTP 401/403 |
| `docs/ui/v0_login.html` | 计划新增，当前尚不存在 | 按 `ui-design-plan.md` 3.3 节与 `auth-plan.md` 3.3 节新增登录页静态原型 |
| 静态原型 `v1`–`v9` | 已存在；侧边栏 `<span>` 闭合缺陷已修复 | 按 `ui-design-plan.md` Task 2 补充角色模拟与缺失视图 |

### 实施前置代码整改项（审查发现，属后续实施阶段，不在本计划书内修改）

以下问题在本次双智能体审查中被提及，均位于既有代码/配置中，**本轮遵循“只写文档、不写代码”的要求未作修改**，记录在此供实施阶段处理：

| 优先级 | 项 | 说明 |
|--------|----|------|
| 高 | Alembic 迁移主键类型未适配 SQLite | `alembic/versions/*.py` 主键仍为 `sa.BigInteger()`，SQLite 自增需 `INTEGER PRIMARY KEY`；或明确 SQLite 仅走 `bootstrap_db.py` 路径并在空库实测 |
| 中 | SQLite 外键 PRAGMA 未开启 | `src/infra/database.py` 需注册连接事件执行 `PRAGMA foreign_keys=ON`，否则 `CASCADE`/`SET NULL` 失效 |
| 中 | `bootstrap_db.py` 未捕获损坏库异常 | `sqlite3.DatabaseError` 时应走备份重建流程，与文档“损坏时备份重建”一致 |
| 中 | 备份库未加入 `.gitignore` | 建议忽略 `chenguang.db.bak_*`，避免含密码哈希的备份被误提交 |
| 中 | `start.bat` 依赖检查遗漏 `minio` 等包 | 老 `.venv` 可能通过检查后启动时报 ImportError |
| 中 | `.claude/agents` 名称规范 | 审查提示 frontmatter `name` 建议小写连字符（实际本会话已能加载，可按需调整） |
| 低 | `docker-compose.yaml` MinIO 镜像 | `elestio/minio:latest` 建议固定版本/摘要 |
| 低 | `redis_cache.py` | 移除未使用 `settings`、更新返回类型注解与 fakeredis 多 worker 不共享说明 |
| 低 | `base_model.py` / `init_data.py` 小问题 | 文件末尾补换行；`init_data.py` 使用局部副本避免 `pop` 修改模块常量、精简重复导入；`wait_ready.py` 总超时与连接关闭 |
| 低 | `requirements.txt` 编码 | 当前为 UTF-16 LE，建议转 UTF-8 便于 diff |
