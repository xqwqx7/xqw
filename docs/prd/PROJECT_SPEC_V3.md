# 辰光Agent平台 — 全量产品需求说明书（PRD）V3

> 文档版本：V3.0（Full Version）
> 编写日期：2026-12-18
> 文档状态：待评审
> 文档性质：**全量 PRD** — 整合 V1《项目说明书》（`docs/PROJECT_SPEC.md`）与 V2 增量 PRD《RBAC 需求说明书》（`docs/prd/PROJECT_SPEC_V2.md`），形成平台唯一的完整需求基线。
> 关联文档：`docs/design/plans/README.md`（设计计划书索引）、`docs/PROJECT_SPEC.md`（V1）、`docs/prd/PROJECT_SPEC_V2.md`（V2）、`app/docs/00-架构总览.md`（前端设计文档索引）

---

## 1. 文档说明

### 1.1 目的与版本关系

本文档是辰光Agent平台的**全量产品需求说明书（PRD）**，覆盖平台总体定位、全部业务模块需求、RBAC 认证授权体系、系统架构、数据模型、接口规范、开发约定与验收标准。

版本演进关系：

| 版本 | 文档 | 定位 | 主要内容 |
|------|------|------|----------|
| V1 | `docs/PROJECT_SPEC.md` | 项目说明书 | 平台概述、前后端架构、已实现的认证与 RBAC 基础模块（用户/角色/权限/认证/验证码）、业务模块数据模型与接口约定、开发规范 |
| V2 | `docs/prd/PROJECT_SPEC_V2.md` | 增量 PRD | 仅描述新增的 **RBAC 授权执行层**（认证落地、功能级授权、48 个权限码、4 档角色、401/403 约定、前端菜单联动）与 **智能助手** 占位 |
| V3 | 本文档 | **全量 PRD** | 将 V1 的平台基线与 V2 的 RBAC 增量合并为单一需求基线，统一术语、状态、范围与验收口径；业务模块、架构与数据模型以 V1 与当前代码为准，RBAC 授权要求以 V2 为准 |

**版本整合原则**：
- 以 V1 描述的平台既有能力（认证、用户/角色/权限、业务模块、前端页面与架构）为**基线需求**，其中已被后续开发推翻的状态描述（如"业务模块待实现"）按 V2 与当前代码事实更新。
- 以 V2 描述的 RBAC 授权体系为**本轮新增需求**，完整保留其需求编号（R1–R6、F1–F3）、权限码清单（48 个）、角色矩阵、接口映射与验收标准。
- 冲突处理：错误码约定以 V2 第 5.5 节（HTTP 401/403 标准状态码）为准；接口路径与实际路由不一致时以各模块 `api.py` 实际路由为准（见本文第 9.5 节差异清单）。

### 1.2 读者

| 读者 | 关注章节 |
|------|---------|
| 后端开发 | 第 5 章（RBAC 需求）、第 6 章（业务模块需求）、第 7–9 章（架构/数据模型/接口规范）、第 11 章（开发约定） |
| 前端开发 | 第 4–6 章（功能需求与页面）、第 7.5 节（前端架构）、第 8 章（数据模型/类型）、第 10–12 章（非功能/开发约定/验收） |
| 测试 | 第 5、6、9 章（功能与接口）、第 12 章（验收标准）、第 9.5 节（路由差异） |
| 项目负责人 | 第 1–4 章（范围与目标）、第 12–15 章（验收/非目标/路线图/风险） |
| 新加入的开发者 | 第 2 章（概述）、第 7 章（架构）、第 11 章（开发约定与环境搭建） |

### 1.3 术语

| 术语 | 说明 |
|------|------|
| 认证（Authentication） | 确认"你是谁"——登录、签发/校验 JWT。 |
| 授权（Authorization） | 确认"你能做什么"——判断用户是否有操作某资源的权限。 |
| 权限码（Permission Code） | 形如 `模块:操作` 的字符串，如 `agent:delete`，代表一个最小可授权操作。 |
| 角色（Role） | 权限码的集合，作为用户的授权载体（用户 → 角色 → 权限）。 |
| 超级管理员 | 通过 `is_superuser=true` 标记的账号，无条件放行，不参与权限码判断。 |
| Agent | 平台核心实体，可配置模型、系统提示词、知识库检索与工具，具备版本与发布生命周期。 |
| 知识库（RAG） | 文档上传 → 分段 → 向量化 → 检索的知识管理能力。 |
| Prompt | 可复用、可版本化、含变量的提示词模板。 |
| 工具（Tool） | 可被 Agent 调用的能力单元，支持内置、HTTP API、自定义函数三类。 |
| Mock/API 切换 | 前端数据服务层通过 `VITE_USE_MOCK` 在 Mock 实现与真实后端 API 之间无缝切换的机制。 |

### 1.4 文档范围

**包含**：平台总体定位与架构、用户角色与权限体系、认证与授权（RBAC）需求、9 类业务/系统模块的需求与页面、后端分层架构与核心基类、数据库模型、前后端接口规范、非功能需求、开发约定与环境、验收标准、非目标、后续路线图、风险。

**不包含**：具体实现代码；后端未实现模块（对话日志、数据统计、API Key、审计日志、告警规则、系统配置）的详细后端设计；行级数据权限与按钮级权限（列为后续范围）；智能助手的详细设计（仅占位）。

---

## 2. 产品概述

### 2.1 产品定位

辰光Agent平台是一个**企业级 AI Agent 管理平台**，提供 Agent 全生命周期管理、知识库（RAG）管理、Prompt 工程、模型与供应商管理、工具注册与编排、对话日志分析、数据统计以及系统管理（用户/角色/权限/安全）等能力。

平台采用**前后端分离**架构：

| 层 | 技术 | 位置 |
|----|------|------|
| 后端 | Python 3.13 + FastAPI（异步）+ SQLAlchemy 2.0 Async | 根目录 `src/` |
| 前端 | React 19 + TypeScript + Vite 7 + Tailwind CSS v4 + Shadcn UI | `app/` |
| 数据库 | 当前固定 SQLite（`sqlite+aiosqlite:///./chenguang.db`，见 `config.py:DATABASE_URL`）；`DB_*` 环境变量与 `asyncmy` 为 MySQL 预留，切换需改造 `DATABASE_URL` | — |
| 缓存 | 开发默认 fakeredis（内存，接口与 Redis 一致）；生产为 Redis | — |
| 对象存储 | MinIO（知识库文档存储） | — |
| 数据库迁移 | Alembic（异步引擎） | `alembic/` |

### 2.2 总体架构

```
┌─────────────────────────────────────────────────────────────┐
│          前端 app/（React 19 + TypeScript + Vite）            │
│  pages/（页面）  layouts/（DashboardLayout）  components/ui/   │
│  services/（Mock ⇄ API 数据服务层）  AuthGuard（路由守卫）      │
└───────────────────────────┬─────────────────────────────────┘
                            │ HTTP JSON / Bearer JWT（/api/v1）
┌───────────────────────────▼─────────────────────────────────┐
│              后端 src/（FastAPI 异步应用）                     │
│  main.py（应用工厂：CORS/日志/异常/路由/lifespan）              │
│  middlewares/LoggingMiddleware                               │
│  core/（config、deps、exceptions、logger、base_*）             │
│  modules/（auth/captcha/user/role/permission/provider/        │
│            model/prompt/knowledge/tool/agent）               │
│  infra/（database、redis_cache、minio_client）                │
│  utils/（jwt_utils、password_utils）                          │
└──────┬──────────────────┬──────────────────┬─────────────────┘
       │                  │                  │
   SQLite/MySQL        Redis/fakeredis     MinIO
   （业务数据）        （验证码等缓存）     （知识库文档）
```

### 2.3 当前实现状态

| 层 / 模块 | 状态 | 说明 |
|-----------|------|------|
| 后端 — 认证、验证码、用户、角色、权限 | ✅ 已实现 | 登录、JWT、验证码、用户（增/查/删 + 分配角色，更新接口未实现）、角色/权限 CRUD、分页搜索、权限分配 |
| 后端 — 业务模块（provider/model/prompt/knowledge/tool/agent） | ✅ 基础 CRUD 已实现（知识库部分实现） | 各模块五件套（model/schema/repository/service/api）已具备；知识库含文档上传、配置、文档/分段管理，但上传后异步分段处理未落地（文档停留 pending）、检索测试为 TODO 返回 null |
| 后端 — RBAC 授权执行层（本轮 V2 需求） | ❌ 待实现 | `is_superuser` 未参与判断；大部分接口未挂认证；无 403 权限校验；种子数据半成品；错误码未对齐（见第 5 章） |
| 后端 — 对话日志、数据统计、API Key、审计、告警、系统配置 | ❌ 无后端模块 | 仅前端 UI 与 Mock 数据 |
| 前端 — 全部页面 UI + Mock 数据 | ✅ 已实现 | 覆盖工作台、Agent、模型、Prompt、知识库、工具、对话日志、数据统计、系统管理 |
| 前端 — 认证接入（验证码/登录/token/401 跳转/路由守卫） | ✅ 已实现 | `authService`、`client.ts`、`AuthGuard`、登录页、退出登录；401 跳转逻辑已写，需 M12 返回 HTTP 401 后生效（见 5.5） |
| 前端 — 系统管理（用户/角色/权限）对接真实后端 | ✅ 已实现 | 分页、搜索、增/查/删、分配角色/权限（用户编辑无对应接口与入口） |
| 前端 — 业务模块页面对接真实 API 类型 | ✅ 已实现 | 使用 snake_case 字段与各模块 API 服务类型 |
| 前端 — 表单校验（React Hook Form + Zod）、图表（Recharts） | ❌ 待完善 | 表单校验与趋势图表尚未集成 |
| 前端 — RBAC 菜单级联动（本轮 V2 需求） | ❌ 待实现 | 见第 5.6 节 |

---

## 3. 用户角色与权限总览

### 3.1 角色定义（4 档）

| 角色 | 表达方式 | 定位 | 权限范围 |
|------|---------|------|---------|
| 超级管理员 | 账号属性 `users.is_superuser=true`（**不建为角色**） | 系统所有者 | 无条件放行，不参与权限码判断 |
| `admin` 管理员 | `roles.code='admin'` | 日常管理 | 全部 48 个权限码（admin + operator + 系统管理） |
| `operator` 运营 | `roles.code='operator'` | 管业务、不管系统 | provider/model/prompt/knowledge/tool/agent 全部权限码（34 个），无 user/role/permission 权限 |
| `viewer` 只读 | `roles.code='viewer'` | 看数据、不改动 | 所有 9 个模块仅 `read` 权限码（9 个），任何写操作返回 403 |

### 3.2 角色-权限矩阵（模块级）

| 权限码 | superadmin | admin | operator | viewer |
|--------|:---------:|:-----:|:--------:|:------:|
| `is_superuser` | ✅ | — | — | — |
| `user:*`（5 个） | 放行 | ✅ | — | 仅 `user:read` |
| `role:*`（5 个） | 放行 | ✅ | — | 仅 `role:read` |
| `permission:*`（4 个） | 放行 | ✅ | — | 仅 `permission:read` |
| `provider:*`（5 个） | 放行 | ✅ | ✅ | 仅 `provider:read` |
| `model:*`（5 个） | 放行 | ✅ | ✅ | 仅 `model:read` |
| `prompt:*`（6 个） | 放行 | ✅ | ✅ | 仅 `prompt:read` |
| `knowledge:*`（6 个） | 放行 | ✅ | ✅ | 仅 `knowledge:read` |
| `tool:*`（5 个） | 放行 | ✅ | ✅ | 仅 `tool:read` |
| `agent:*`（7 个） | 放行 | ✅ | ✅ | 仅 `agent:read` |

> 「放行」= 超级管理员因 `is_superuser=true` 无条件通过，不依赖权限码。
> 「✅」= 该角色绑定该模块全部权限码；「—」= 无此模块权限。

### 3.3 权限判断语义

- 前端：`hasPermission(code) = is_superuser === true || permissions.includes(code)`。
- 后端：优先级 ① `is_superuser=true` 直接放行 → ② 收集用户所有角色下的权限码集合（并集去重）→ ③ 接口声明的权限码 ∈ 集合则放行，否则 HTTP 403。
- 后端校验是硬约束；前端菜单隐藏仅为体验优化，不替代后端校验。

---

## 4. 功能需求总览

### 4.1 功能模块地图

| 编号 | 模块 | 后端模块 / 路由前缀 | 权限码组 | 前端页面（按路由条数计） | 状态 |
|------|------|---------------------|---------|---------|------|
| M01 | 登录与认证 | `auth` `/api/v1/auth`、`captcha` `/api/v1/captcha` | 公开接口 | `/login`（1 条） | ✅ |
| M02 | 工作台 | 无独立后端（依赖统计服务） | 无 | `/`（1 条） | UI+Mock |
| M03 | Agent 管理 | `agent` `/api/v1/agents` | `agent:*`（7） | `/agents` 等 7 条路由 | ✅ |
| M04 | 模型与供应商管理 | `provider` `/api/v1/providers`、`model` `/api/v1/models` | `provider:*`（5）、`model:*`（5） | `/models` 等 5 条路由 | ✅ |
| M05 | Prompt 管理 | `prompt` `/api/v1/prompts` | `prompt:*`（6） | `/prompts` 等 4 条路由 | ✅ |
| M06 | 知识库管理 | `knowledge` `/api/v1/knowledge-bases` | `knowledge:*`（6） | `/knowledge` 等 6 条路由 | ✅ |
| M07 | 工具管理 | `tool` `/api/v1/tools` | `tool:*`（5） | `/tools` 等 3 条路由 | ✅ |
| M08 | 对话日志 | 无后端模块 | — | `/conversations` 等 2 条路由 | UI+Mock |
| M09 | 数据统计 | 无后端模块 | — | `/analytics` 等 3 条路由 | UI+Mock |
| M10 | 系统管理 — 用户/角色/权限 | `user`、`role`、`permission` | `user:*`（5）、`role:*`（5）、`permission:*`（4） | 系统管理 3 条 + 个人中心/设置 2 条（`/profile`、`/settings`），总计 5 条路由 | ✅ |
| M11 | 系统管理扩展 — API Key/审计/告警/系统配置 | 无后端模块 | — | `/system/api-keys` 等 4 条路由 | UI+Mock |
| M12 | RBAC 授权执行层（V2 增量） | `core/deps.py`、`init_data.py`、全模块 `api.py` | 48 个权限码 + 401/403 | 菜单联动 | 待实现 |

> **状态口径说明**：表中 ✅ 表示该模块的后端基础 CRUD 与前端页面已实现，**不代表其接口已接入认证/授权**。所有受保护接口的认证与授权统一由 M12 落地（5.1.2）；M12 完成前接口处于未受保护状态。`model:test`、`agent:test` 对应接口尚未实现，权限码预留。具体已实现/待实现项以 2.3 节为准。

### 4.2 本轮 V2 需求范围

**本期范围（V2 必做）**：

| 编号 | 需求 | 说明 |
|------|------|------|
| R1 | 认证落地 | 所有受保护接口强制登录校验，未登录返回 401 |
| R2 | 授权机制 | 功能级（操作级）权限校验：权限码 → 接口 → 角色 → 用户 的校验链 |
| R3 | 权限码体系 | 统一 `模块:操作` 命名，废弃通配符，形成完整权限码清单 |
| R4 | 角色与种子数据 | 预设 4 档角色，重构 `init_data.py`，装好即用 |
| R5 | 错误与响应约定 | 未认证 HTTP 401、未授权 HTTP 403，与前端联动逻辑对齐 |
| R6 | 前端联动（菜单级） | 登录后返回用户权限码，前端据此隐藏无权限的菜单入口 |

**后续范围（本期不实现）**：

| 编号 | 需求 | 说明 |
|------|------|------|
| F1 | 智能助手 | 企业内智能问答/助手，见第 14 章 F1 占位 |
| F2 | 前端按钮级权限 | 每个按钮按权限显隐，粒度最细，维护成本高，第二期再做 |
| F3 | 数据级（行级）权限 | 如"只能操作自己创建的数据"，本期明确为非目标 |

---

## 5. 认证与授权（RBAC）需求

> 说明：第 5 章描述 RBAC 的**目标需求**（V2 增量，待实现）；当前实现状态与差距见 2.3 节。本章出现的 401/403 行为均为目标约定。

### 5.1 认证（登录 + 接口保护）

#### 5.1.1 登录流程（已有，保持）

- `POST /api/v1/auth/login`：前端提交 `{username, password, captcha_key, captcha_code}`；后端先校验验证码（Redis 存储，5 分钟过期），再校验用户名/密码（bcrypt），成功后更新 `last_login` 并签发 JWT（HS256，30 分钟有效期，payload 含 `sub`/`username`/`email`）。
- `GET /api/v1/captcha`：生成 4 位随机字符 + UUID key，存入 Redis（`captcha:{uuid}` → code，5 分钟过期），返回 base64 图片 + key。
- 登录失败属于业务表单错误，保持 HTTP 200 + 业务 code（如 10002 用户不存在 / 10003 密码错误 / 10004 账号禁用），与受保护接口的 401 区分。
- 现有实现不变，仅作为授权的前置条件存在。

#### 5.1.2 接口保护（本轮新增）

- 所有**受保护接口**必须挂 `Depends(get_current_user)` 或 `Depends(require_permission(...))`，未携带 token、token 无效/过期、用户不存在、账号被禁用时返回 **HTTP 401**（见 5.5）。
- **公开接口白名单**（不鉴权，仅 3 项）：
  - `GET /health`（健康检查，根路径，不在 `/api/v1` 下）
  - `POST /api/v1/auth/login`（登录）
  - `GET /api/v1/captcha`（获取验证码）
  - 其余全部接口一律受保护。
- **仅需认证（登录用户均可，不要求权限码）**：
  - `GET /api/v1/users/me`（返回增强信息，见 5.6）
  - `POST /api/v1/captcha`（独立的验证码校验接口；按 V2 基线不在公开白名单内，归为仅认证接口。登录流程由 `AuthService.login` 内部校验验证码，前端不调用该 POST 接口，二者互不依赖；若后续要求未登录场景可调用，需另行评审是否移入公开白名单）
- `OPTIONS` 预检请求由 CORS 中间件在路由/依赖之前处理，不得被认证依赖拦截。

#### 5.1.3 认证依赖调整约定

| 场景 | V1 现状 | V3 约定 |
|------|---------|---------|
| 未携带 Authorization 头 | `OAuth2PasswordBearer` 默认 `auto_error=true` 直接返回 `{"detail":"Not authenticated"}` | `oauth2_scheme` 设 `auto_error=False`，由 `get_current_user` 检测 token 为空 → 统一 401 body |
| token 解析失败/过期 | `BizException(code=401)` → HTTP 200 | 统一 401 body，message 固定 `未登录或 token 已过期` |
| 用户不存在 | `BizException(code=401, message="用户不存在")` → HTTP 200 | 统一 401 body（同上 message），细节仅写服务端日志 |
| `is_active=false`（账号禁用） | `BizException(code=401, message="账号已被禁用")` → HTTP 200 | 统一 401 body（同上 message），细节仅写服务端日志 |
| token 有效但用户已被删除 | — | 统一 401 body（不得 500 或放行） |
| 校验成功 | 返回 `User` | 不变 |

> 不得在响应 body 暴露内部原因（如"用户不存在""权限码 xxx 缺失"）；不得记录明文 token。

### 5.2 授权（功能级权限控制）

#### 5.2.1 定义与授权模型

- 授权粒度：**功能级/操作级**——判断"当前用户能否执行此操作/调用此接口"，不判断"能否操作某一条具体数据"。
- 授权模型：标准 RBAC。用户通过角色间接获得权限码，接口声明所需权限码：

```
用户 → 角色（多对多 user_roles）→ 权限码（多对多 role_permissions）→ 匹配接口所需权限码
```

- 超级管理员是账号属性（`users.is_superuser`），不是角色，不参与权限码判断。

#### 5.2.2 校验规则（优先级从上到下）

1. `is_superuser=true` → 直接放行，不查权限码（即使未绑定任何角色也放行）。
2. 收集用户所有角色下的权限码集合（多个角色取并集并去重）。
3. 接口声明的权限码 ∈ 集合 → 放行；否则返回 **HTTP 403**。
4. 每次请求实时读取用户角色与角色权限（`User.roles` / `Role.permissions` 均为 `lazy="selectin"` 立即加载），角色/权限调整后下一次请求即生效，不做跨请求缓存。

#### 5.2.3 技术落点（实现约定）

| 项 | 约定 |
|----|------|
| 位置 | `src/core/deps.py` |
| 签名 | `require_permission(permission_code: str)` → 返回可被 `Depends(...)` 使用的异步依赖函数 |
| 内部认证 | 依赖内部先复用 `Depends(get_current_user)` 完成认证，再做权限码匹配 |
| 放行规则 | `current_user.is_superuser` 为真 → 直接返回 `current_user`；否则汇总 `roles[*].permissions[*].code` 集合判断 |
| 失败行为 | 权限码不在集合内 → `BizException(code=403, message="无权限执行此操作", http_status=403)` |
| 返回值 | 认证与授权均通过时返回当前 `User`（接口可选用作审计/归属信息） |
| 使用方式 | 路由签名增加 `current_user: User = Depends(require_permission("agent:delete"))`；仅需认证的接口使用 `Depends(get_current_user)` |
| 声明原则 | 权限码以**字符串字面量**声明在接口上（可读、可 grep、可审计），不依赖运行时配置表动态决定；每个受保护接口有且仅有一个主权限码 |

#### 5.2.4 关键边界场景

- 鉴权顺序：未携带 token、token 过期/伪造、用户不存在、账号禁用必须先返回 **401**，不得提前返回 403；已登录但缺权限才返回 403。
- 超级管理员绕过：`is_superuser=true` 即使无任何角色绑定也必须放行，不得因角色为空误判为 403。
- 多角色重复权限码：取并集去重，校验结果不受影响。
- 路由顺序：静态路径 `/users/me`、`/users/search`、`/roles/search`、`/permissions/search`（以及各模块的 `/search`）必须注册在对应 `/{id}` 路径参数之前，避免被路径参数吞掉。
- 未实现路由的权限码（`model:test`、`agent:test`）保留在权限码表中，不虚构路由。

### 5.3 权限码体系

#### 5.3.1 命名规范

- 格式：`模块:操作`，全小写，模块取后端业务模块名（`knowledge` 对应路由 `/knowledge-bases`）。
- **标准操作**：`create`（增）、`read`（查）、`update`（改）、`delete`（删）。
- **特例动作**（仅少数模块，语义无法归入 CRUD 时使用）：`assign_roles`、`assign_permissions`、`publish`、`test`、`upload`、`rollback`。
- **废弃**：现有 `模块:*` 通配符（无法表达"只读"）、`user:list` / `role:list` / `permission:list` 等 `list` 动词（统一为 `read`）、`role:assign` 旧写法。

#### 5.3.2 完整权限码清单（共 48 个）

| # | 模块 | 权限码 | 名称 | 说明 | admin | operator | viewer |
|---|------|--------|------|------|:-----:|:--------:|:------:|
| 1 | user | `user:create` | 创建用户 | 新增用户账号 | ✅ | — | — |
| 2 | user | `user:read` | 查看用户 | 用户列表、详情、角色查询 | ✅ | — | ✅ |
| 3 | user | `user:update` | 修改用户 | 修改用户资料/状态（当前无对应路由，预留） | ✅ | — | — |
| 4 | user | `user:delete` | 删除用户 | 删除用户账号 | ✅ | — | — |
| 5 | user | `user:assign_roles` | 分配用户角色 | 给用户分配/调整角色 | ✅ | — | — |
| 6 | role | `role:create` | 创建角色 | 新增角色 | ✅ | — | — |
| 7 | role | `role:read` | 查看角色 | 角色列表、详情、用户角色查询 | ✅ | — | ✅ |
| 8 | role | `role:update` | 修改角色 | 修改角色信息 | ✅ | — | — |
| 9 | role | `role:delete` | 删除角色 | 删除角色 | ✅ | — | — |
| 10 | role | `role:assign_permissions` | 分配角色权限 | 给角色绑定/解绑权限码 | ✅ | — | — |
| 11 | permission | `permission:create` | 创建权限 | 新增权限码 | ✅ | — | — |
| 12 | permission | `permission:read` | 查看权限 | 权限列表、详情 | ✅ | — | ✅ |
| 13 | permission | `permission:update` | 修改权限 | 修改权限码/名称/描述 | ✅ | — | — |
| 14 | permission | `permission:delete` | 删除权限 | 删除权限码 | ✅ | — | — |
| 15 | provider | `provider:create` | 创建供应商 | 新增模型供应商 | ✅ | ✅ | — |
| 16 | provider | `provider:read` | 查看供应商 | 供应商列表、详情 | ✅ | ✅ | ✅ |
| 17 | provider | `provider:update` | 修改供应商 | 修改供应商配置 | ✅ | ✅ | — |
| 18 | provider | `provider:delete` | 删除供应商 | 删除供应商 | ✅ | ✅ | — |
| 19 | provider | `provider:test` | 测试供应商连接 | 测试供应商连接可用性 | ✅ | ✅ | — |
| 20 | model | `model:create` | 创建模型 | 添加模型 | ✅ | ✅ | — |
| 21 | model | `model:read` | 查看模型 | 模型列表、详情 | ✅ | ✅ | ✅ |
| 22 | model | `model:update` | 修改模型 | 修改模型配置/价格 | ✅ | ✅ | — |
| 23 | model | `model:delete` | 删除模型 | 删除模型 | ✅ | ✅ | — |
| 24 | model | `model:test` | 测试模型连通性 | 连通性测试（当前无对应路由，预留） | ✅ | ✅ | — |
| 25 | prompt | `prompt:create` | 创建 Prompt | 新建 Prompt 模板 | ✅ | ✅ | — |
| 26 | prompt | `prompt:read` | 查看 Prompt | Prompt 列表、详情、版本列表 | ✅ | ✅ | ✅ |
| 27 | prompt | `prompt:update` | 修改 Prompt | 编辑 Prompt 内容/配置 | ✅ | ✅ | — |
| 28 | prompt | `prompt:delete` | 删除 Prompt | 删除 Prompt 及版本 | ✅ | ✅ | — |
| 29 | prompt | `prompt:publish` | 发布 Prompt | 发布新版本 | ✅ | ✅ | — |
| 30 | prompt | `prompt:rollback` | 回滚 Prompt 版本 | 回滚到历史版本 | ✅ | ✅ | — |
| 31 | knowledge | `knowledge:create` | 创建知识库 | 新建知识库 | ✅ | ✅ | — |
| 32 | knowledge | `knowledge:read` | 查看知识库 | 知识库、文档、分段查询 | ✅ | ✅ | ✅ |
| 33 | knowledge | `knowledge:update` | 修改知识库 | 修改配置、编辑分段 | ✅ | ✅ | — |
| 34 | knowledge | `knowledge:delete` | 删除知识库 | 删除知识库/文档/分段 | ✅ | ✅ | — |
| 35 | knowledge | `knowledge:upload` | 上传知识库文档 | 上传文档、重试处理 | ✅ | ✅ | — |
| 36 | knowledge | `knowledge:test` | 知识库检索测试 | 检索测试 | ✅ | ✅ | — |
| 37 | tool | `tool:create` | 创建工具 | 注册工具 | ✅ | ✅ | — |
| 38 | tool | `tool:read` | 查看工具 | 工具列表、详情 | ✅ | ✅ | ✅ |
| 39 | tool | `tool:update` | 修改工具 | 修改工具、启用/禁用 | ✅ | ✅ | — |
| 40 | tool | `tool:delete` | 删除工具 | 删除工具 | ✅ | ✅ | — |
| 41 | tool | `tool:test` | 测试工具 | 测试工具调用 | ✅ | ✅ | — |
| 42 | agent | `agent:create` | 创建 Agent | 新建 Agent | ✅ | ✅ | — |
| 43 | agent | `agent:read` | 查看 Agent | Agent 列表、详情、版本列表 | ✅ | ✅ | ✅ |
| 44 | agent | `agent:update` | 修改 Agent | 编辑 Agent、启动/停止 | ✅ | ✅ | — |
| 45 | agent | `agent:delete` | 删除 Agent | 删除 Agent 及版本 | ✅ | ✅ | — |
| 46 | agent | `agent:publish` | 发布 Agent | 发布版本快照 | ✅ | ✅ | — |
| 47 | agent | `agent:test` | 测试 Agent | 测试 Agent（当前无对应路由，预留） | ✅ | ✅ | — |
| 48 | agent | `agent:rollback` | 回滚 Agent 版本 | 回滚到历史版本 | ✅ | ✅ | — |

#### 5.3.3 映射规则（接口 → 权限码）

| HTTP 方法 + 路径特征 | 对应权限码 |
|----------------------|-----------|
| `POST /模块` | `模块:create` |
| `GET /模块`、`GET /模块/{id}` | `模块:read` |
| `PUT /模块/{id}` | `模块:update` |
| `DELETE /模块/{id}` | `模块:delete` |
| 特例接口（如 `/users/{id}/roles`、`/agents/{id}/publish`） | 按第 9.4 节映射表单独声明 |

补充规则：
- `PUT /knowledge-bases/{id}/config` → `knowledge:update`；`POST /knowledge-bases/{id}/documents/{doc_id}/retry` → `knowledge:upload`；编辑/删除分段分别 → `knowledge:update` / `knowledge:delete`。
- `POST /tools/{id}/enable`、`POST /tools/{id}/disable` → `tool:update`；`POST /agents/{id}/start`、`POST /agents/{id}/stop` → `agent:update`。

### 5.4 角色与种子数据

#### 5.4.1 预设角色

| 角色 | 表达方式 | 定位 | 绑定权限码 | 数量 |
|------|----------|------|-----------|------|
| 超级管理员 | 账号 `users.is_superuser=true` | 系统所有者 | 不依赖权限码，无条件放行；默认账号同时绑定 `admin` 角色 | — |
| `admin` 管理员 | `roles.code='admin'` | 日常管理 | 第 5.3.2 节全部权限码 | 48 |
| `operator` 运营 | `roles.code='operator'` | 管业务、不管系统 | provider/model/prompt/knowledge/tool/agent 模块全部权限码 | 34 |
| `viewer` 只读 | `roles.code='viewer'` | 看数据、不改动 | 9 个模块的 `read` 权限码 | 9 |

绑定规则：
- `admin`：`operator` 的 34 个 + user 5 个 + role 5 个 + permission 4 个 = 48 个。
- `operator`：`provider` 5 + `model` 5 + `prompt` 6 + `knowledge` 6 + `tool` 5 + `agent` 7 = 34 个；不绑定任何 `user:`、`role:`、`permission:` 权限码。
- `viewer`：`user:read`、`role:read`、`permission:read`、`provider:read`、`model:read`、`prompt:read`、`knowledge:read`、`tool:read`、`agent:read` 共 9 个；任何写操作调用都将返回 403。

#### 5.4.2 种子数据重构（`init_data.py`）

**目标状态**：

| 数据 | 目标状态 |
|------|----------|
| 权限码 | 按 5.3.2 完整清单写入（48 个），code/name/description 与表格一致 |
| 角色 | `admin`（管理员）、`operator`（运营人员）、`viewer`（只读用户）3 个（超级管理员不建为角色） |
| 角色绑定 | `admin` 绑 48 个；`operator` 绑 34 个；`viewer` 绑 9 个 `read` 权限码 |
| 管理员账号 | 保留 `admin / 123456 / admin@example.com`，`is_superuser=true`，绑定 `admin` 角色 |
| 业务演示数据 | 现有供应商/模型/Prompt/知识库/工具/Agent 种子保持不变 |

**幂等与存量升级策略**：

| 场景 | 行为 |
|------|------|
| 空库首次执行 | 创建 48 权限码、3 角色、管理员账号、角色绑定及业务演示数据 |
| 重复执行 | 按 `permissions.code`、`roles.code`、`users.username` 逐项判断：已存在则跳过、缺失则补齐；角色绑定按"内置角色 × 内置权限码"求差集补齐；不删除自定义角色与自定义权限码；不产生重复行 |
| 存量库（已有旧种子） | 执行升级步骤：① 清理旧内置权限码——仅删除**不在新 48 清单中**的旧 code（`user:list`、`role:list`、`role:assign`、`permission:list`，以及业务模块通配符 `model:*`、`prompt:*`、`knowledge:*`、`tool:*`、`agent:*`；旧清单不含 `provider` 通配符）及其绑定；与新清单重名的 code（`user:create`/`user:update`/`user:delete`）按 code 原地 upsert（更新名称/描述），不删除该行，避免级联影响用户自建角色的绑定；② 写入/补齐 48 个新权限码；③ 为 `admin` 补齐全部 48 个绑定；④ 将 `operator` 绑定修正为 34 个业务权限码（解除旧绑定并重建，清除其误绑的 3 个只读权限 `user:list`/`role:list`/`permission:list`）；⑤ 创建/补全 `viewer` 角色并绑定 9 个 `read` 权限码；⑥ 确保 `admin` 账号 `is_superuser=true` |
| 保护原则 | 仅处理内置权限码清单与三个内置角色；用户自建角色/权限码不受影响；管理员账号已有用户名时不重置密码；不提供破坏性删库重建作为默认方案 |
| 执行时机 | 目标：`init_data.py` 独立运行，并在 `start.bat` 初始化流程中幂等调度（含存量库升级）；重复运行安全。现状/待补：当前 `bootstrap_db.py` 仅在 `build_fresh` 路径（新建库/空库/迁移失败备份重建）调度 `init_data.py`，正常存量库升级路径不会自动执行，需补上"存量库启动时也以幂等方式执行升级"的入口 |
| 验收检查 | 执行后统计：权限码 48、角色 3（不含不建为角色的超级管理员）、`admin` 绑定 48、`operator` 绑定 34、`viewer` 绑定 9、`admin` 账号 `is_superuser=true` |

> 现状问题（需本次修复）：当前 `init_data.py` 为半成品——仅 `admin`/`operator` 两角色；权限码混用 `user:list` 与业务模块通配符 `agent:*` 等；`operator` 仅绑定 3 个只读权限（配置错误）；`seed_auth` 以 User 表非空整体跳过，存量库无法补齐新权限码。

### 5.5 错误与响应约定

| 场景 | HTTP 状态码 | 响应 body |
|------|------------|-----------|
| 成功 | 200 | `{"code": 200, "message": "success", "data": <业务数据>}` |
| 未登录 / token 无效或过期 / 用户不存在 / 账号禁用 | **401** | `{"code": 401, "message": "未登录或 token 已过期", "data": null}` |
| 已登录但无权限 | **403** | `{"code": 403, "message": "无权限执行此操作", "data": null}` |
| 其他业务异常 | 200 | `{"code": <业务码>, "message": "<业务提示>", "data": null}`（保持现状） |
| 未捕获异常 | 500 | `{"code": 500, "message": "服务器内部错误", "data": null}`（保持现状） |

**实现约定**：

| 项 | 约定 |
|----|------|
| 异常类 | `BizException` 增加可选参数 `http_status: int \| None = None`；默认 `None` 时处理器返回 HTTP 200，保持既有业务异常兼容 |
| 401 抛出点 | `get_current_user` 的所有认证失败分支使用 `BizException(code=401, message="未登录或 token 已过期", http_status=401)` |
| 403 抛出点 | `require_permission` 权限码不匹配使用 `BizException(code=403, message="无权限执行此操作", http_status=403)` |
| 异常处理器 | `register_exception_handlers` 中 `biz_exception_handler` 的 `status_code` 改为 `exc.http_status or 200`，body 仍为 `{code, message, data: null}` |
| 缺失 token | `oauth2_scheme` 使用 `auto_error=False`；`get_current_user` 若 token 为空直接抛统一 401 |
| 日志 | 401/403 可记录用户 id 与所需权限码到服务端日志，但响应 body 不暴露内部原因；不得记录明文 token |
| 业务异常兼容 | 登录接口的用户不存在/密码错误/账号禁用保持 HTTP 200 + 业务 code 10002/10003/10004 现状 |
| 前端约定 | `client.ts`：`res.status === 401` → 清 token + 跳 `/login`；`res.status === 403` → 作为可识别的无权限错误展示统一提示，**不清 token、不跳转** |

> 现状问题（需本次修复）：后端 `BizException` 统一返回 HTTP 200 + body code；目前仅 `GET /users/me` 与 `POST /knowledge-bases/{kb_id}/documents` 挂了 `get_current_user`，缺失 `Authorization` 头时由 `OAuth2PasswordBearer(auto_error=True)` 返回 HTTP 401 `{"detail":"Not authenticated"}`（不符合 5.5 统一 body），而其余认证失败分支（token 无效/过期、用户不存在/禁用）仍为 HTTP 200 + body code，前端 `client.ts` 依赖 HTTP 401 触发"清除 token 并跳转登录"对后一类场景不生效。明文敏感信息日志须本次一并清理——`deps.py:get_current_user` 的 `print("前端传递的token: ...")` 及异常分支、`modules/auth/service.py` 的 `logger.info("生成token: ...")`、`utils/jwt_utils.py:encode_jwt` 的 `print("准备encode payload ...")` 与 `print("生成完成的token: ...")`、`modules/captcha/service.py:verify_captcha` 的 `print("stored_code ...")` 与 `print("captcha.code ...")` 均会输出明文 token/验证码，应移除或脱敏。

### 5.6 前端联动（菜单级）

#### 5.6.1 `GET /api/v1/users/me` 响应字段

| 字段 | 类型 | 说明 |
|------|------|------|
| `id` | int | 用户 id |
| `username` | string | 用户名 |
| `email` | string | 邮箱 |
| `is_active` | bool | 是否启用 |
| `is_superuser` | bool | 是否超级管理员（V2 新增） |
| `roles` | array | 角色列表，每项含 `id`、`code`、`name`、`description`（V2 新增） |
| `permissions` | string[] | 当前用户所有角色权限码并集、去重并按字典序排序（V2 新增） |

- 响应 schema 使用独立类型（如 `UserMeRead`），不破坏其他接口的 `UserRead`。
- 不返回 `hashed_password`、`last_login` 等非必要字段。
- 仅依赖 `get_current_user`，不要求额外权限码。
- 超级管理员可返回其绑定角色的权限码并集；前端以 `is_superuser` 标志为准显示全部菜单，不依赖权限数组是否完整。

#### 5.6.2 前端登录态与菜单过滤

| 环节 | 约定 |
|------|------|
| 登录成功 | 保存 `access_token` 后调用 `/users/me`，将 `is_superuser`、`roles`、`permissions` 存入 `AuthContext` 用户状态（同时写入 `localStorage` 的 `user` 缓存，供刷新首屏使用；刷新后重新拉取校正）。不引入第三方全局状态库 |
| 判断语义 | `hasPermission(code) = is_superuser === true \|\| permissions.includes(code)` |
| 菜单映射 | `/agents`→`agent:read`、`/models`→`model:read`、`/prompts`→`prompt:read`、`/knowledge`→`knowledge:read`、`/tools`→`tool:read`、`/system/users`→`user:read`、`/system/roles`→`role:read`、`/system/permissions`→`permission:read`；子页面 `/models/providers`→`provider:read`（该入口位于模型管理菜单内，菜单项 `/models` 按 `model:read` 显隐，页面内供应商入口按 `provider:read` 判断） |
| 无权限码菜单 | 工作台、对话日志、数据统计、API 密钥、审计日志、告警规则、系统配置维持现状（显示），另行决策 |
| 分组隐藏 | 系统管理分组下所有带权限码子项均不可见且无维持显示的占位项时，隐藏分组标题；当前 operator 仍可见 4 个占位入口，故分组保留 |
| 直接访问 | 页面渲染前检查 `hasPermission(read 权限码)`，无权限显示统一无权限占位，不发起列表请求；后端仍为最终判定 |
| 请求失败 | `/users/me` 返回 401 → 走统一清 token 跳转；其他失败 → Toast 提示并降级为仅显示无权限码菜单 |
| 退出登录 | 清除 `access_token` 与 `user` 缓存，跳转 `/login` |
| 403 处理 | 接口返回 HTTP 403 → 展示"无权限执行此操作"提示，不清 token、不跳转 |

#### 5.6.3 验收矩阵（角色 × 行为）

| 角色 | 菜单可见性 | 读取接口 | 写入接口 | 预期状态码 |
|------|-----------|----------|----------|-----------|
| 未登录 | 仅登录页 | 任意受保护接口 | 任意 | 401 |
| `is_superuser=true` | 全部 | 全部 | 全部 | 200 |
| admin | 全部 | 全部 | 全部 | 200 |
| operator | 业务 6 模块（菜单 5 项，provider 入口在模型管理页内）+ 无权限码菜单；隐藏用户/角色/权限管理 | 业务模块 200；user/role/permission 读 → 403 | 业务模块写 → 200 | 403（系统模块） |
| viewer | 全部只读菜单可见 | 9 个模块 GET → 200 | 任意写 → 403 | 403（写操作） |
| 禁用账号（token 未过期） | 下次请求即失效 | 任意受保护接口 | 任意 | 401 |

---

## 6. 核心业务模块需求

### 6.1 工作台（Dashboard）

- **定位**：登录后首页，聚合平台整体运行数据。
- **核心能力**：Agent 总数与活跃数、调用量趋势、Token 消耗与费用概览、Agent 排行、告警/异常提示、快捷入口。
- **前端页面**：`/`（`app/src/pages/Dashboard.tsx`）；设计文档 `app/docs/01-工作台.md`。
- **后端**：当前无独立后端模块，前端使用 Mock 数据（`services/dashboard.ts`）。
- **权限码**：无（所有登录用户可见）。
- **数据要点**：`DashboardStats`、`TrendData`、`AgentRanking`、`Alert` 等类型定义见 `app/src/services/types/dashboard.ts`。

### 6.2 Agent 管理

- **定位**：Agent 全生命周期管理——创建、配置、测试、发布、版本回滚、启停与监控。
- **核心能力**：
  - Agent CRUD：名称、描述、类型（conversation/tool/analysis/creative/workflow）、状态（active/inactive/error/draft）、模型、配置。
  - 配置项（`AgentConfig`）：模型参数、系统提示词（`system_prompt`）、知识库检索配置（RAG）、工具列表、高级设置（欢迎语/建议问题/超时）。
  - 版本管理：语义化版本（如 `v1.0`），发布创建版本快照（含 changelog），支持历史版本列表与回滚。
  - 启停（start/stop）、发布（publish）、测试（test）、监控（monitor）。
- **前端页面**：`/agents`、`/agents/create`、`/agents/:id`、`/agents/:id/edit`、`/agents/:id/test`、`/agents/:id/versions`、`/agents/:id/monitor`；设计文档 `app/docs/02-Agent管理.md`。
- **后端模块**：`src/modules/agent`，前缀 `/api/v1/agents`。
- **数据表**：`agents`、`agent_versions`（关联 `models`）。
- **权限码**：`agent:create/read/update/delete/publish/test/rollback`（7 个）。
- **接口要点**：CRUD、`POST /{id}/start`、`POST /{id}/stop`、`POST /{id}/publish`、`GET /{id}/versions`、`POST /{id}/rollback`（请求体传版本信息，实际路径非 `/versions/{vid}/rollback`）。
- **状态**：基础 CRUD、发布、回滚已实现；`agent:test` 对应 `POST /agents/{id}/test` 当前未实现，权限码预留。

### 6.3 模型与供应商管理

- **定位**：管理大模型供应商及具体模型配置。
- **核心能力**：
  - 供应商：名称、类型（openai/anthropic/aliyun/azure/local/custom）、状态、endpoint、连接测试、模型数量。
  - 模型：名称、model_id、所属供应商、能力标签（chat/embedding/vision 等）、上下文长度、状态、输入/输出价格、默认标记；7 日调用量为前端展示口径（后端当前未建列，见 8.3 节注）。
  - 连接测试（provider test）。
- **前端页面**：`/models`、`/models/create`、`/models/:id/edit`、`/models/:id/test`、`/models/providers`；设计文档 `app/docs/03-模型管理.md`。
- **后端模块**：`provider`（`/api/v1/providers`）、`model`（`/api/v1/models`）。
- **数据表**：`model_providers`、`models`。
- **权限码**：`provider:create/read/update/delete/test`（5 个）、`model:create/read/update/delete/test`（5 个）。
- **状态**：基础 CRUD 与 `POST /providers/{id}/test` 已实现；`POST /models/{id}/test` 当前未实现，`model:test` 预留。

### 6.4 Prompt 管理

- **定位**：Prompt 工程化管理——模板编辑、变量定义、版本发布与回滚。
- **核心能力**：
  - Prompt CRUD：名称、描述、分类、标签、内容、变量定义（`PromptVariable`：名称、类型 string/number/boolean/text、描述、默认值、必填）、版本、状态（draft/published）、使用次数。
  - 预览与变量填充渲染。
  - 发布新版本、查看版本历史、回滚历史版本。
- **前端页面**：`/prompts`、`/prompts/create`、`/prompts/:id/edit`（复用 Create）、`/prompts/:id/versions`；设计文档 `app/docs/04-Prompt管理.md`。
- **后端模块**：`src/modules/prompt`，前缀 `/api/v1/prompts`。
- **数据表**：`prompts`、`prompt_versions`。
- **权限码**：`prompt:create/read/update/delete/publish/rollback`（6 个）。
- **接口要点**：CRUD、`POST /{id}/publish`、`GET /{id}/versions`、`POST /{id}/rollback`（请求体传版本信息）。
- **状态**：已实现。

### 6.5 知识库管理（RAG）

- **定位**：知识库文档全流程管理——创建知识库、上传文档、分段、向量化、检索测试。
- **核心能力**：
  - 知识库 CRUD 与配置：名称、描述、Embedding 模型、分段策略（分段方式/长度/重叠）、检索策略（Top-K/相似度阈值/重排）、状态（ready/indexing/error/empty）、文档数/分段数/向量数/存储大小。
  - 文档管理：上传（存储至 MinIO，记录 `minio_path`）、解析与分段状态（pending/processing/completed/failed）、重试失败文档、按文档查看分段、删除文档。
  - 分段管理：列表（支持按文档过滤）、编辑、删除；分段内容、字数、Token 数、关键词、命中次数。
  - 检索测试（`POST /knowledge-bases/{kb_id}/retrieval-test`）：输入查询返回命中的分段、相似度分数。
- **前端页面**：`/knowledge`、`/knowledge/create`、`/knowledge/:id`、`/knowledge/:id/documents`、`/knowledge/:id/segments`、`/knowledge/:id/test`；设计文档 `app/docs/05-知识库管理.md`、`app/docs/知识库文档管理使用指南.md`。
- **后端模块**：`src/modules/knowledge`，前缀 `/api/v1/knowledge-bases`。
- **数据表**：`knowledge_bases`、`documents`、`segments`；文档文件存 MinIO。
- **权限码**：`knowledge:create/read/update/delete/upload/test`（6 个）。
- **接口要点**：CRUD、`PUT /{id}/config`、`POST /{kb_id}/documents`（上传）、`GET/DELETE /{kb_id}/documents`、`POST /{kb_id}/documents/{doc_id}/retry`、`GET /{kb_id}/documents/{doc_id}/segments`、`GET /{kb_id}/segments?document_id=`、`PUT/DELETE /{kb_id}/segments/{seg_id}`、`POST /{kb_id}/retrieval-test`。
- **状态**：部分实现——MinIO 文档上传、配置、文档/分段 CRUD 已实现；上传后的异步分段处理未落地（文档停留在 `pending`）、重试的重新处理逻辑被注释、检索测试 `retrieval_test` 为 TODO（返回 `null`，接口返回 `data: null`）。

### 6.6 工具管理

- **定位**：工具的注册、配置、测试与启停。
- **核心能力**：
  - 工具 CRUD：名称、描述、类型（builtin/http_api/custom_function）、状态、7 日调用量、成功率、平均延迟。
  - 配置：HTTP API 配置（URL、方法、请求头、参数）或自定义函数定义；工具函数定义（JSON Schema）自动生成。
  - 测试工具调用（JSON 参数输入）、启用/禁用。
- **前端页面**：`/tools`、`/tools/create`、`/tools/:id`；设计文档 `app/docs/06-工具管理.md`。
- **后端模块**：`src/modules/tool`，前缀 `/api/v1/tools`。
- **数据表**：`tools`。
- **权限码**：`tool:create/read/update/delete/test`（5 个）。
- **接口要点**：CRUD、`POST /{id}/enable`、`POST /{id}/disable`、`POST /{id}/test`。
- **状态**：已实现。

### 6.7 对话日志

- **定位**：记录对话内容与链路追踪，支持标注与导出。
- **核心能力**：对话列表（按 Agent、时间、满意度筛选）、对话详情（多轮对话、每轮链路步骤：receive/retrieval/tool_call/prompt_build/llm_call/response、Token 统计）、用户标注、导出。
- **前端页面**：`/conversations`、`/conversations/:id`；设计文档 `app/docs/07-对话日志.md`。
- **后端模块**：当前无后端模块，前端使用 Mock 数据（`services/conversation.ts`）。
- **数据要点**：`Conversation`、`ConversationTurn`、`TurnTrace` 类型见 `app/src/services/types/conversation.ts`。
- **状态**：UI+Mock 已实现，后端待实现。

### 6.8 数据统计

- **定位**：用量统计、费用分析与效果评估。
- **核心能力**：
  - 用量统计：调用量、Token 消耗、活跃 Agent/用户、日趋势。
  - 费用分析：按模型/供应商/Agent 的费用分布、成本趋势。
  - 效果评估：满意度、成功率、评估指标与对比。
- **前端页面**：`/analytics`、`/analytics/costs`、`/analytics/evaluation`；设计文档 `app/docs/08-数据统计.md`。
- **后端模块**：当前无后端模块，前端使用 Mock 数据（`services/analytics.ts`）。
- **数据要点**：`AnalyticsOverview`、`DailyStats`、`CostAnalysis`、`Evaluation` 类型见 `app/src/services/types/analytics.ts`。
- **状态**：UI+Mock 已实现，后端待实现；图表集成（Recharts）待完善。

### 6.9 系统管理

#### 6.9.1 用户管理

- **核心能力**：用户全量列表（`GET /users`）与分页搜索（`GET /users/search`，支持关键词）、创建用户、删除用户、分配/调整角色、查看用户角色（编辑用户接口未实现，`user:update` 预留）；当前用户个人信息（`/profile`）与设置（`/settings`）。
- **前端页面**：`/system/users`、`/profile`、`/settings`；设计文档 `app/docs/09-系统管理.md`。
- **后端模块**：`user`（`/api/v1/users`）、`auth`（`/api/v1/auth`）。
- **数据表**：`users`、`user_roles`。
- **权限码**：`user:create/read/update/delete/assign_roles`（5 个；`user:update` 预留，当前无 `PUT /users/{id}` 路由）。
- **状态**：后端与前端均已完成分页搜索、CRUD、分配角色对接。

#### 6.9.2 角色管理

- **核心能力**：角色列表（分页、搜索）、创建/编辑/删除角色、分配/解绑权限。
- **前端页面**：`/system/roles`。
- **后端模块**：`role`（`/api/v1/roles`）。
- **数据表**：`roles`、`role_permissions`。
- **权限码**：`role:create/read/update/delete/assign_permissions`（5 个）。
- **状态**：后端与前端均已完成。

#### 6.9.3 权限管理

- **核心能力**：权限码列表（分页、按编码/名称搜索、模块分类标签）、创建/编辑/删除权限（编码格式 `模块:操作`，编辑不可改编码）。
- **前端页面**：`/system/permissions`。
- **后端模块**：`permission`（`/api/v1/permissions`）。
- **数据表**：`permissions`。
- **权限码**：`permission:create/read/update/delete`（4 个）。
- **状态**：后端与前端均已完成。

#### 6.9.4 系统管理扩展（前端已就绪，后端未实现）

| 能力 | 核心内容 | 前端页面 | 状态 |
|------|---------|---------|------|
| API Key 管理 | 名称、密钥、权限范围、状态、限流、调用次数 | `/system/api-keys` | UI+Mock，无后端模块 |
| 审计日志 | 用户、操作动作、模块、目标、详情、IP 地址 | `/system/audit` | UI+Mock，无后端模块 |
| 告警规则 | 规则名称、指标/操作符/阈值/持续时间、状态 | `/system/alerts` | UI+Mock，无后端模块 |
| 系统配置 | 系统名称、默认模型、默认温度、SMTP 等 | `/system/settings` | UI+Mock，无后端模块 |

> 以上四项本期维持现状（前端入口显示、无权限码过滤），另行决策（见第 14、15 章）。

---

## 7. 系统架构设计

### 7.1 后端分层架构

每个业务模块统一五件套结构：

```
modules/<module_name>/
├── api.py          # 路由层：接收请求 → Depends 注入 Service → 封装 ResponseSchema 返回
├── service.py      # 业务层：业务逻辑 + 校验 → 调用 Repository
├── repository.py   # 数据层：继承 BaseRepository，定义 SEARCH_FIELDS 与特定查询
├── model.py        # ORM 模型：继承 BaseModel（自带 id/created_at/updated_at）
└── schema.py       # Pydantic 模型：请求体(Create/Update) + 响应体(Read)
```

依赖注入链：

```
API 层 ← Depends(get_xxx_service) / Depends(get_current_user | require_permission(code))
  └── Service ← __init__(db: AsyncSession)
        └── Repository ← __init__(Model, db)
              └── BaseRepository（通用 CRUD + 分页搜索）
```

应用工厂（`src/main.py`）：
1. 创建 FastAPI 实例（`APP_NAME` 来自配置）；
2. 注册 `LoggingMiddleware`（请求耗时日志）与 `CORSMiddleware`（允许 `localhost:3000`、`localhost:5173`）；
3. 注册全局异常处理器（`BizException` → 按 `http_status or 200` 返回；`Exception` → 500）；
4. 注册路由（所有模块统一 `/api/v1` 前缀）；
5. `lifespan` 负责启动（日志配置、MinIO 桶确保）与关闭（释放数据库引擎）；
6. 根路径健康检查 `GET /health` 返回 `{"status": "ok"}`。

启动命令：`uvicorn src.main:app --port 8080 --reload`。

已注册路由前缀：

| 前缀 | 模块 | 关键接口 |
|------|------|---------|
| `/api/v1/auth` | 认证 | `POST /login`（公开） |
| `/api/v1/captcha` | 验证码 | `GET /api/v1/captcha`（公开）、`POST /api/v1/captcha`（校验，仅认证） |
| `/api/v1/users` | 用户 | 增/查/删（无 `PUT /{id}` 更新）、`GET /me`（仅认证）、`GET /search`、`PUT /{id}/roles`、`GET /{id}/roles` |
| `/api/v1/roles` | 角色 | CRUD、`GET /search`、`PUT /{id}/permissions` |
| `/api/v1/permissions` | 权限 | CRUD、`GET /search` |
| `/api/v1/providers` | 供应商 | CRUD、`POST /{id}/test` |
| `/api/v1/models` | 模型 | CRUD（支持 `provider_id` 筛选） |
| `/api/v1/prompts` | Prompt | CRUD、`POST /{id}/publish`、`GET /{id}/versions`、`POST /{id}/rollback` |
| `/api/v1/knowledge-bases` | 知识库 | 知识库/文档/分段管理、配置更新、上传、重试、检索测试 |
| `/api/v1/tools` | 工具 | CRUD、enable/disable、test |
| `/api/v1/agents` | Agent | CRUD、start/stop、publish、versions、rollback |

### 7.2 核心基类

**BaseModel**（`src/core/base_model.py`）：所有 ORM 模型继承，自带 `id`（BigInteger 自增主键）、`created_at`、`updated_at`（数据库自动维护）。

**BaseRepository**（`src/core/base_repository.py`）：泛型类 `BaseRepository[T]`（T 为 BaseModel 子类），提供 `get_by_id`、`get_all`、`create`、`update`、`delete`、`delete_by_id`；核心方法 `get_page(offset, limit, keyword, search_fields)` 提供通用分页 + 模糊搜索。

**ResponseSchema / PageResult**（`src/core/base_schema.py`）：

```python
class ResponseSchema(BaseModel, Generic[T]):
    code: int = 200
    message: str = "success"
    data: Optional[T] = None

class PageResult(BaseModel, Generic[T]):
    items: list[T] = []
    total: int = 0
    page: int = 1
    page_size: int = 20
```

**BizException**（`src/core/exceptions.py`）：`BizException(code=..., message=..., http_status=None)`；`http_status=None` 时返回 HTTP 200 + body code；`http_status=401/403` 时返回标准 HTTP 状态码（5.5 节）。

**PageParams**（`src/core/deps.py`）：`page`（≥1）、`page_size`（1–100）、`keyword`（可选）查询参数，`offset` 属性计算分页偏移。

### 7.3 请求处理链路（含认证/授权时序）

```
前端请求（Authorization: Bearer <token>）
  → CORSMiddleware（OPTIONS 预检直接放行）
  → LoggingMiddleware
  → FastAPI 路由
      → require_permission(code) 依赖
          → get_current_user（token 缺失/校验失败/用户不存在/禁用 → HTTP 401）
          → is_superuser=true → 放行
          → 汇总 roles[*].permissions[*].code 集合 → 命中放行 / 未命中 HTTP 403
      → Service → Repository → DB
  → ResponseSchema{code:200, message:"success", data:...}
```

### 7.4 基础设施

| 组件 | 说明 |
|------|------|
| 配置管理 | `pydantic-settings`，`.env` 加载，`get_settings()` 为 `lru_cache` 单例；含 APP/DB/Redis/MinIO/LOG 配置 |
| 数据库 | SQLAlchemy 2.0 异步引擎 + 会话工厂；本地开发免 Docker 使用 `sqlite+aiosqlite:///./chenguang.db`；可选 Docker MySQL |
| 缓存 | 开发默认 fakeredis（接口与 Redis 一致）；验证码 `captcha:{uuid}` 存 5 分钟；可选 Docker Redis |
| 对象存储 | MinIO 客户端，启动时确保 `knowledge-docs` 桶存在；文档上传后记录 `minio_path` |
| 日志 | Loguru，`LOG_LEVEL`、`LOG_DIR` 可配；`LoggingMiddleware` 记录请求耗时 |
| 数据库迁移 | Alembic 异步引擎，`alembic/env.py` 复用 `settings.DATABASE_URL` 并导入全部模型 |
| 引导脚本 | `start.bat` 一键启动；`bootstrap_db.py` 建库/迁移/损坏备份重建；`init_data.py` 幂等演示数据。`start.bat` 必须保持 GBK 编码 + CRLF 换行 |

### 7.5 前端架构

#### 7.5.1 技术栈

| 类别 | 技术 | 版本 |
|------|------|------|
| 框架 | React + TypeScript | React 19、TS 5.9（strict、noUnusedLocals、noUnusedParameters） |
| 构建 | Vite | 7.x |
| 路由 | React Router | v7 |
| UI 组件库 | Shadcn UI（Radix UI） | 最新 |
| 样式 | Tailwind CSS | v4 |
| 图标 | Lucide React | 最新 |
| 状态管理 | React useState；登录用户/权限通过 React Context（如 `AuthContext`）承载，不引入 Redux/Zustand 等第三方全局状态库 | — |
| HTTP 客户端 | 原生 fetch 封装（`services/api/client.ts`） | — |
| 路径别名 | `@/` → `app/src/` | — |

#### 7.5.2 路由结构（`App.tsx`）

```
/login                          → Login（独立页面，无侧边栏）
/                               → AuthGuard + DashboardLayout
  ├── /                         → Dashboard（工作台）
  ├── /profile                  → Profile（个人信息）
  ├── /settings                 → Settings（个人设置）
  ├── /agents                   → AgentList
  ├── /agents/create            → AgentCreate
  ├── /agents/:id               → AgentDetail
  ├── /agents/:id/edit          → AgentCreate（复用）
  ├── /agents/:id/test          → AgentTest
  ├── /agents/:id/versions      → AgentVersions
  ├── /agents/:id/monitor       → AgentMonitor
  ├── /models                   → ModelList
  ├── /models/create            → ModelCreate
  ├── /models/:id/edit          → ModelCreate（复用）
  ├── /models/:id/test          → ModelTest
  ├── /models/providers         → ModelProviders
  ├── /prompts                  → PromptList
  ├── /prompts/create           → PromptCreate
  ├── /prompts/:id/edit         → PromptCreate（复用）
  ├── /prompts/:id/versions     → PromptVersions
  ├── /knowledge                → KnowledgeList
  ├── /knowledge/create         → KnowledgeCreate
  ├── /knowledge/:id            → KnowledgeDetail
  ├── /knowledge/:id/documents  → KnowledgeDocuments
  ├── /knowledge/:id/segments   → KnowledgeSegments
  ├── /knowledge/:id/test       → KnowledgeTest
  ├── /tools                    → ToolList
  ├── /tools/create             → ToolCreate
  ├── /tools/:id                → ToolDetail
  ├── /conversations            → ConversationList
  ├── /conversations/:id        → ConversationDetail
  ├── /analytics                → AnalyticsUsage
  ├── /analytics/costs          → AnalyticsCosts
  ├── /analytics/evaluation     → AnalyticsEvaluation
  ├── /system/users             → SystemUsers
  ├── /system/roles             → SystemRoles
  ├── /system/permissions       → SystemPermissions
  ├── /system/api-keys          → SystemApiKeys
  ├── /system/audit             → SystemAudit
  ├── /system/alerts            → SystemAlerts
  └── /system/settings          → SystemSettings
```

#### 7.5.3 数据服务层（Mock/API 无缝切换）

```
app/src/services/
├── config.ts              # USE_MOCK 开关 + API_BASE
├── agent.ts / model.ts / prompt.ts / knowledge.ts / tool.ts /
│   conversation.ts / analytics.ts / dashboard.ts / system.ts / auth.ts
│                          # 对外暴露：export const xxxService = USE_MOCK ? mock : api
├── types/                 # TypeScript 类型定义（common/agent/model/prompt/knowledge/
│                          #   tool/conversation/analytics/dashboard/system）
├── mock/                  # Mock 实现（模拟延迟、内存数据）；mock/data/ 为中文静态数据
└── api/                   # 真实 API 实现（调用 apiClient）
    ├── client.ts          # fetch 封装（GET/POST/PUT/DELETE，自动解析 data 字段）
    └── agent.ts / model.ts / ...
```

切换原理：

```typescript
// services/config.ts
export const USE_MOCK = import.meta.env.VITE_USE_MOCK !== 'false'
export const API_BASE = import.meta.env.VITE_API_BASE || 'http://localhost:8080/api'   // 代码默认值

// services/agent.ts
import { USE_MOCK } from './config'
import { mockAgentService } from './mock/agent'
import { apiAgentService } from './api/agent'
export const agentService = USE_MOCK ? mockAgentService : apiAgentService
```

页面统一调用方式：`import { agentService } from '@/services/agent'` → `await agentService.getAgentList({ page: 1, pageSize: 20 })`。

#### 7.5.4 API 客户端与认证服务

`ApiClient`（`services/api/client.ts`）：
- 支持 `get`、`post`、`put`、`delete`；GET 自动拼接 query params；默认 `Content-Type: application/json`（`post` 传入 `FormData` 时移除 `Content-Type`，由浏览器设置 multipart boundary）；自动解析响应 `data` 字段；业务错误码 `json.code` 既不是 200 也不是 0 时抛出 `Error(message)`；非 2xx（且非 401）抛出 `Error('API Error: {status}')`。
- 自动注入 `Authorization: Bearer <token>`（从 `localStorage` 读取）。
- **401**：清除 token 并跳转 `/login`（当前已实现）；**403**：作为无权限错误提示，不清 token、不跳转（**V2 目标约定，当前 `client.ts` 尚未实现 403 专门处理**，非 2xx 时按 `API Error: {status}` 抛出）。
- Token 管理：`tokenStorage.set/get/remove`。

`authService`（`services/auth.ts`）：
- `getCaptcha()` → `{ key, image }`；`login({ username, password, captcha_key, captcha_code })`（成功后自动存储 token）；`logout()`（清除 token）；`isLoggedIn()`。
- Mock 模式：`getCaptcha()` 返回固定占位（`key: 'mock-captcha-key'`、空图片）；`login()` 不校验验证码，仅校验用户名/密码非空后直接签发 mock token，并写入 `localStorage.user`；`logout()` 清除 token 与 `user` 缓存。
- 登录成功后需调用 `/users/me` 拉取 `is_superuser`/`roles`/`permissions` 用于菜单过滤（V2 需求）。

#### 7.5.5 主布局与路由守卫

- `DashboardLayout.tsx`：左侧固定侧边栏（导航菜单 + 系统管理子菜单）；顶部面包屑（按路由自动生成）；右上角用户头像下拉（个人信息/设置/退出）；内容区 `<Outlet />`。V2 需按 `hasPermission` 过滤菜单（见 5.6.2）。
- `AuthGuard.tsx`：所有受保护路由包裹；无 token（`authService.isLoggedIn()` 为假）重定向 `/login`；token 有效性由后端 401 兜底。
- 页面组件通用模式：`useState` 本地状态；`useEffect` 调 service 加载数据；Shadcn UI 组件；列表页支持搜索/筛选/分页；详情页支持编辑、删除确认对话框。各模块页面通过 `pages/<module>/index.ts` 统一导出。

---

## 8. 数据模型

### 8.1 数据库总体关系

```
Users ──M:N──> Roles ──M:N──> Permissions
       (user_roles)     (role_permissions)

ModelProviders ──1:N──> Models ──1:N──> Agents ──1:N──> AgentVersions
                                              │
                                              └──(配置中引用 Prompt / KnowledgeBase / Tool)

Prompts ──1:N──> PromptVersions
KnowledgeBases ──1:N──> Documents ──1:N──> Segments
Tools（独立）
```

设计计划书口径：全域共 **13 个实体类、15 张表**（详见 `docs/design/plans/database-plan.md`）。

### 8.2 RBAC / 系统管理表

| 表名 | 模型类 | 关键字段 |
|------|--------|---------|
| `users` | `User` | username、email、hashed_password、is_active、is_superuser、last_login、roles(M:N, lazy="selectin") |
| `roles` | `Role` | code、name、description、permissions(M:N, lazy="selectin") |
| `permissions` | `Permission` | code、name、description |
| `user_roles` | 关联表 | user_id、role_id（复合主键） |
| `role_permissions` | 关联表 | role_id、permission_id（复合主键） |

### 8.3 业务模块数据表

| 表名 | 所属模块 | 关键字段（需求口径） |
|------|---------|---------------------|
| `model_providers` | provider | 名称、类型（openai/anthropic/aliyun/azure/local/custom）、状态、endpoint、api_key（表内存储；当前 `ProviderRead` 不返回该字段，未来若暴露需脱敏） |
| `models` | model | 名称、model_id、provider_id、capabilities、context_length、status、input_price、output_price、call_count_7d、is_default |
| `prompts` | prompt | 名称、描述、category、tags、content、variables、version、status（draft/published）、usage_count |
| `prompt_versions` | prompt | prompt_id、版本、内容快照、changelog、是否当前版本 |
| `knowledge_bases` | knowledge | 名称、描述、status（ready/indexing/error/empty）、embedding_model、分段策略、检索策略、文档/分段/向量/存储统计 |
| `documents` | knowledge | kb_id、file_name、file_type（pdf/docx/md/txt/html/csv）、status（pending/processing/completed/failed）、minio_path、segment_count、word_count |
| `segments` | knowledge | kb_id、document_id、content、word_count、token_count、keywords、hit_count |
| `tools` | tool | 名称、描述、type（builtin/http_api/custom_function）、status、config（HttpApiConfig / CustomFunctionConfig）、function_definition、call_count_7d、success_rate、avg_latency |
| `agents` | agent | 名称、描述、type（conversation/tool/analysis/creative/workflow）、status（active/inactive/error/draft）、model_id、config（模型/系统提示词/rag/tools/advanced）、success_rate、call_count_7d、version |
| `agent_versions` | agent | agent_id、版本（如 `v1.0`）、配置快照、changelog、is_current |

> 上表为需求/前端类型口径。后端已建列：`tools` 的 `call_count_7d`、`success_rate`、`avg_latency`，`agents` 的 `success_rate`、`call_count_7d`、`version`。后端当前未建列（仅前端类型/需求口径）：`models.call_count_7d`、`prompts.usage_count`、`segments.keywords`、`knowledge_bases.vector_count`、`knowledge_bases.storage_size`（前端 `vectorCount`/`storageSize`），是否落库以后续数据库设计为准。

### 8.4 前端类型定义（对应未来/现有后端模型）

| 类型文件 | 主要类型 |
|---------|---------|
| `services/types/common.ts` | ApiResponse、PaginatedResponse、PaginationParams |
| `services/types/agent.ts` | Agent、AgentConfig、AgentVersion、AgentStats |
| `services/types/model.ts` | Model、ModelProvider、ModelCapability |
| `services/types/prompt.ts` | Prompt、PromptVariable、PromptVersion |
| `services/types/knowledge.ts` | KnowledgeBase、Document、Segment、RetrievalResult |
| `services/types/tool.ts` | Tool、ToolDetail、HttpApiConfig、FunctionDefinition |
| `services/types/conversation.ts` | Conversation、ConversationTurn、TurnTrace |
| `services/types/analytics.ts` | AnalyticsOverview、DailyStats、CostAnalysis、Evaluation |
| `services/types/dashboard.ts` | DashboardStats、TrendData、AgentRanking、Alert |
| `services/types/system.ts` | User、Role、Permission、ApiKey、AuditLog、AlertRule、SystemSettings |

> 业务页面已改为使用各模块 API 服务导出的 snake_case 类型（如 `AgentRead`、`ToolRead`、`KnowledgeBaseRead`、`PromptVariableSchema`），与后端 Schema 对齐。`types/` 目录保留 Mock 与早期类型。

---

## 9. 接口规范

### 9.1 通用约定

- 所有业务路由统一 `/api/v1` 前缀；API 响应统一外层结构：

```json
{ "code": 200, "message": "success", "data": { ... } }
```

- 分页响应 `data`：

```json
{ "items": [...], "total": 100, "page": 1, "page_size": 20 }
```

- 业务异常：`BizException(code, message, http_status=None)` → 默认 HTTP 200 + body code（认证/授权例外，见 5.5）。
- 前端 `apiClient` 自动提取 `response.data`，故后端返回 `{"code":200,"message":"success","data":{...}}` 即可。
- 认证：`Authorization: Bearer <token>`；分页参数 `page`、`page_size`、`keyword`。

### 9.2 公开接口（不鉴权，白名单 3 项）

| 接口 | 说明 |
|------|------|
| `GET /health` | 健康检查（根路径，不在 `/api/v1` 下） |
| `POST /api/v1/auth/login` | 登录（内部校验验证码、用户名、密码） |
| `GET /api/v1/captcha` | 获取图形验证码 |

### 9.3 仅需认证（登录用户均可，不要求权限码）

| 接口 | 说明 |
|------|------|
| `GET /api/v1/users/me` | 返回当前用户增强信息（见 5.6.1） |
| `POST /api/v1/captcha` | 校验验证码（不在公开白名单内，按仅认证处理；当前无调用方/保留，登录流程不依赖该接口） |

### 9.4 受保护接口逐接口映射（以实际 `api.py` 路由为准）

#### 9.4.1 user 模块（`/api/v1/users`）

| 方法 | 路径 | 权限码 | 备注 |
|------|------|--------|------|
| POST | `/api/v1/users` | `user:create` | 创建用户 |
| GET | `/api/v1/users/search` | `user:read` | 分页搜索（注册在 `/{user_id}` 之前） |
| GET | `/api/v1/users/me` | 仅认证 | 见 9.3 |
| GET | `/api/v1/users/{user_id}` | `user:read` | 用户详情（含角色） |
| GET | `/api/v1/users` | `user:read` | 用户列表 |
| PUT | `/api/v1/users/{user_id}/roles` | `user:assign_roles` | 分配角色 |
| GET | `/api/v1/users/{user_id}/roles` | `user:read` | 查看用户角色 |
| DELETE | `/api/v1/users/{user_id}` | `user:delete` | 删除用户 |

> `user:update` 权限码保留在清单中，但当前无 `PUT /api/v1/users/{user_id}` 路由，不新增接口。

#### 9.4.2 role 模块（`/api/v1/roles`）

| 方法 | 路径 | 权限码 | 备注 |
|------|------|--------|------|
| GET | `/api/v1/roles/search` | `role:read` | 分页搜索 |
| POST | `/api/v1/roles` | `role:create` | 创建角色 |
| GET | `/api/v1/roles/{role_id}` | `role:read` | 角色详情 |
| GET | `/api/v1/roles/` | `role:read` | 角色全量列表 |
| PUT | `/api/v1/roles/{role_id}` | `role:update` | 更新角色 |
| DELETE | `/api/v1/roles/{role_id}` | `role:delete` | 删除角色 |
| PUT | `/api/v1/roles/{role_id}/permissions` | `role:assign_permissions` | 分配权限 |

> `GET /roles/{id}/permissions` 当前无独立路由（角色详情/PUT 响应含权限），不新增路由。
> 尾斜杠路径（`/roles/`、`/permissions/`）为全量列表接口，与 `/{id}` 路径区分，调用时须保留尾斜杠。

#### 9.4.3 permission 模块（`/api/v1/permissions`）

| 方法 | 路径 | 权限码 | 备注 |
|------|------|--------|------|
| GET | `/api/v1/permissions/search` | `permission:read` | 分页搜索 |
| GET | `/api/v1/permissions/{permission_id}` | `permission:read` | 权限详情 |
| GET | `/api/v1/permissions/` | `permission:read` | 权限全量列表 |
| POST | `/api/v1/permissions` | `permission:create` | 创建权限 |
| PUT | `/api/v1/permissions/{permission_id}` | `permission:update` | 更新权限 |
| DELETE | `/api/v1/permissions/{permission_id}` | `permission:delete` | 删除权限 |

#### 9.4.4 provider 模块（`/api/v1/providers`）

| 方法 | 路径 | 权限码 | 备注 |
|------|------|--------|------|
| POST | `/api/v1/providers` | `provider:create` | 创建供应商 |
| GET | `/api/v1/providers` | `provider:read` | 供应商列表 |
| GET | `/api/v1/providers/{provider_id}` | `provider:read` | 供应商详情 |
| PUT | `/api/v1/providers/{provider_id}` | `provider:update` | 更新供应商 |
| DELETE | `/api/v1/providers/{provider_id}` | `provider:delete` | 删除供应商 |
| POST | `/api/v1/providers/{provider_id}/test` | `provider:test` | 测试连接 |

#### 9.4.5 model 模块（`/api/v1/models`）

| 方法 | 路径 | 权限码 | 备注 |
|------|------|--------|------|
| POST | `/api/v1/models` | `model:create` | 添加模型 |
| GET | `/api/v1/models` | `model:read` | 模型列表（支持 `provider_id` 筛选） |
| GET | `/api/v1/models/{model_id}` | `model:read` | 模型详情 |
| PUT | `/api/v1/models/{model_id}` | `model:update` | 更新模型 |
| DELETE | `/api/v1/models/{model_id}` | `model:delete` | 删除模型 |

> `POST /models/{id}/test` 当前未实现；`model:test` 权限码保留，前端 `/models/:id/test` 在接口补齐前不得绕过权限。

#### 9.4.6 prompt 模块（`/api/v1/prompts`）

| 方法 | 路径 | 权限码 | 备注 |
|------|------|--------|------|
| POST | `/api/v1/prompts` | `prompt:create` | 创建 Prompt |
| GET | `/api/v1/prompts` | `prompt:read` | Prompt 列表 |
| GET | `/api/v1/prompts/{prompt_id}` | `prompt:read` | Prompt 详情 |
| PUT | `/api/v1/prompts/{prompt_id}` | `prompt:update` | 更新 Prompt |
| DELETE | `/api/v1/prompts/{prompt_id}` | `prompt:delete` | 删除 Prompt |
| POST | `/api/v1/prompts/{prompt_id}/publish` | `prompt:publish` | 发布新版本 |
| GET | `/api/v1/prompts/{prompt_id}/versions` | `prompt:read` | 版本列表 |
| POST | `/api/v1/prompts/{prompt_id}/rollback` | `prompt:rollback` | 回滚版本（请求体传版本信息） |

#### 9.4.7 knowledge 模块（`/api/v1/knowledge-bases`）

| 方法 | 路径 | 权限码 | 备注 |
|------|------|--------|------|
| POST | `/api/v1/knowledge-bases` | `knowledge:create` | 创建知识库 |
| GET | `/api/v1/knowledge-bases` | `knowledge:read` | 知识库列表 |
| GET | `/api/v1/knowledge-bases/{kb_id}` | `knowledge:read` | 知识库详情 |
| PUT | `/api/v1/knowledge-bases/{kb_id}` | `knowledge:update` | 更新知识库 |
| PUT | `/api/v1/knowledge-bases/{kb_id}/config` | `knowledge:update` | 更新分段/检索配置 |
| DELETE | `/api/v1/knowledge-bases/{kb_id}` | `knowledge:delete` | 删除知识库 |
| POST | `/api/v1/knowledge-bases/{kb_id}/documents` | `knowledge:upload` | 上传文档（multipart） |
| GET | `/api/v1/knowledge-bases/{kb_id}/documents` | `knowledge:read` | 文档列表 |
| DELETE | `/api/v1/knowledge-bases/{kb_id}/documents/{doc_id}` | `knowledge:delete` | 删除文档 |
| POST | `/api/v1/knowledge-bases/{kb_id}/documents/{doc_id}/retry` | `knowledge:upload` | 重试失败文档处理 |
| GET | `/api/v1/knowledge-bases/{kb_id}/documents/{doc_id}/segments` | `knowledge:read` | 文档分段列表 |
| GET | `/api/v1/knowledge-bases/{kb_id}/segments` | `knowledge:read` | 知识库分段列表（支持 `document_id` 过滤） |
| PUT | `/api/v1/knowledge-bases/{kb_id}/segments/{seg_id}` | `knowledge:update` | 编辑分段 |
| DELETE | `/api/v1/knowledge-bases/{kb_id}/segments/{seg_id}` | `knowledge:delete` | 删除分段 |
| POST | `/api/v1/knowledge-bases/{kb_id}/retrieval-test` | `knowledge:test` | 检索测试 |

#### 9.4.8 tool 模块（`/api/v1/tools`）

| 方法 | 路径 | 权限码 | 备注 |
|------|------|--------|------|
| POST | `/api/v1/tools` | `tool:create` | 注册工具 |
| GET | `/api/v1/tools` | `tool:read` | 工具列表 |
| GET | `/api/v1/tools/{tool_id}` | `tool:read` | 工具详情 |
| PUT | `/api/v1/tools/{tool_id}` | `tool:update` | 更新工具 |
| DELETE | `/api/v1/tools/{tool_id}` | `tool:delete` | 删除工具 |
| POST | `/api/v1/tools/{tool_id}/enable` | `tool:update` | 启用工具 |
| POST | `/api/v1/tools/{tool_id}/disable` | `tool:update` | 禁用工具 |
| POST | `/api/v1/tools/{tool_id}/test` | `tool:test` | 测试工具 |

#### 9.4.9 agent 模块（`/api/v1/agents`）

| 方法 | 路径 | 权限码 | 备注 |
|------|------|--------|------|
| POST | `/api/v1/agents` | `agent:create` | 创建 Agent |
| GET | `/api/v1/agents` | `agent:read` | Agent 列表 |
| GET | `/api/v1/agents/{agent_id}` | `agent:read` | Agent 详情 |
| PUT | `/api/v1/agents/{agent_id}` | `agent:update` | 更新 Agent |
| DELETE | `/api/v1/agents/{agent_id}` | `agent:delete` | 删除 Agent |
| POST | `/api/v1/agents/{agent_id}/start` | `agent:update` | 启动 Agent |
| POST | `/api/v1/agents/{agent_id}/stop` | `agent:update` | 停止 Agent |
| POST | `/api/v1/agents/{agent_id}/publish` | `agent:publish` | 发布版本 |
| GET | `/api/v1/agents/{agent_id}/versions` | `agent:read` | 版本列表 |
| POST | `/api/v1/agents/{agent_id}/rollback` | `agent:rollback` | 回滚版本（请求体传版本信息） |

> `POST /agents/{id}/test` 当前未实现；`agent:test` 权限码保留，前端 `/agents/:id/test` 在接口补齐前不得绕过权限。

### 9.5 PRD 基线接口与实际路由差异清单

| PRD V2 基线（9.2） | 实际代码 | 处理 |
|--------------------|----------|------|
| `PUT /users/{id}/roles` → `user:assign_roles` | 存在 | 一致 |
| `GET /users/{id}/roles` → `user:read` | 存在 | 一致 |
| `GET /users/me` 仅需认证 | 存在 | 一致 |
| `GET /roles/{id}/permissions` → `role:read` | 无独立路由 | 以实际路由为准；`role:read` 已覆盖角色详情返回的权限 |
| `POST /providers/{id}/test` → `provider:test` | 存在 | 一致 |
| `POST /models/{id}/test` → `model:test` | 无此路由 | 权限码保留；不虚构路由 |
| `POST /agents/{id}/test` → `agent:test` | 无此路由 | 权限码保留；不虚构路由 |
| `POST /agents/{id}/publish` → `agent:publish` | 存在 | 一致 |
| `POST /agents/{id}/versions/{vid}/rollback` → `agent:rollback` | 实际 `POST /agents/{id}/rollback` | 按实际路由声明 `agent:rollback` |
| `POST /prompts/{id}/publish` → `prompt:publish` | 存在 | 一致 |
| `POST /prompts/{id}/versions/{vid}/rollback` → `prompt:rollback` | 实际 `POST /prompts/{id}/rollback` | 按实际路由声明 `prompt:rollback` |
| `POST /knowledge-bases/{id}/documents` → `knowledge:upload` | 存在 | 一致 |
| `POST /knowledge-bases/{id}/retrieval-test` → `knowledge:test` | 存在 | 一致 |
| `POST /tools/{id}/test` → `tool:test` | 存在 | 一致 |

> 实施以各模块 `api.py` 实际路由为准声明权限码；上表为需求基线，验收以「每个需权限码的接口均有且仅有一个明确权限码」为标准。计划书统计需权限码的受保护接口共 72 条，另有 2 条仅认证接口（`GET /users/me`、`POST /captcha`），以及 `/health` 与 `POST /auth/login`、`GET /captcha` 3 个公开接口（`docs/design/plans/rbac-plan.md`）。

---

## 10. 非功能需求

### 10.1 安全

- 密码使用 bcrypt 加密存储；登录走图形验证码 + 用户名/密码；JWT HS256、30 分钟有效期；`Authorization: Bearer` 传输。
- 所有受保护接口（除公开白名单 3 项与仅认证接口）必须通过认证 + 授权；前端菜单隐藏不替代后端校验。
- 认证/授权错误不暴露内部原因：401 响应 body 统一固定文案，不暴露用户不存在/账号禁用等内部细节；登录表单错误保持业务 code 区分（10002/10003/10004）。服务端日志不得记录明文 token。
- 已知项：`model_providers` 表内存储 `api_key` 列，当前 `ProviderRead` 响应未返回该字段；未来若在响应中暴露，需做脱敏处理（列入后续，第 15 章）。
- 生产环境 CORS 来源需按实际部署域名收紧（当前允许 `localhost:3000`、`localhost:5173`）。

### 10.2 性能与可用性

- 异步非阻塞（FastAPI + SQLAlchemy 异步 + asyncmy/aiosqlite + 异步 Redis 客户端）。
- 分页列表接口统一分页（`page`、`page_size` 上限 100）；全量列表接口（`GET /users`、`GET /roles/`、`GET /permissions/` 及版本列表等）仅保留用于下拉/详情场景，避免在数据量大时被滥用。
- 权限校验实时读取（`selectin` 立即加载），不做跨请求缓存，保证权限变更下一次请求生效。
- 健康检查 `GET /health` 返回 `{"status": "ok"}`。

### 10.3 可维护性

- 模块统一五件套分层；Repository 继承 `BaseRepository`；Service 薄层完成 ORM → Schema 转换；Schema 与前端类型镜像。
- 权限码以字符串字面量声明在接口上，可读、可 grep、可审计。
- 所有前端数据入口经 `services/<module>.ts` 单例，Mock/API 切换仅由 `VITE_USE_MOCK` 控制。
- 项目记忆与开发约定同步维护于 `CLAUDE.md` 与 `AGENTS.md`。

### 10.4 日志与可审计

- Loguru 日志（`LOG_LEVEL`、`LOG_DIR` 可配）；`LoggingMiddleware` 记录请求耗时。
- 401/403 可记录用户 id 与所需权限码（不含明文 token）。

### 10.5 兼容性与环境

- 本地免 Docker 开发：SQLite 文件库 + fakeredis；`docker/docker-compose.yaml` 提供可选 MySQL/Redis/MinIO。
- 前端 `app/.env.local` 当前设置 `VITE_API_BASE=http://localhost:8080/api/v1`、`VITE_USE_MOCK=false`；代码默认 `API_BASE=http://localhost:8080/api`、`USE_MOCK` 仅在 `VITE_USE_MOCK` 显式为 `'false'` 时关闭（未配置时为 Mock）。
- `start.bat` 必须保持 GBK 编码 + CRLF 换行。

---

## 11. 开发约定与规范

### 11.1 后端开发规范

**新增业务模块的标准步骤**：
1. 在 `src/modules/` 下创建模块目录；
2. 创建 `model.py`（继承 `BaseModel`）；
3. 创建 `schema.py`（Pydantic: XxxCreate, XxxUpdate, XxxRead）；
4. 创建 `repository.py`（继承 `BaseRepository[Model]`，定义 `SEARCH_FIELDS`）；
5. 创建 `service.py`（注入 Repository，实现业务逻辑）；
6. 创建 `api.py`（定义路由，通过 `Depends` 注入 Service，并通过 `Depends(require_permission("模块:操作"))` 声明权限码）；
7. 在 `src/main.py` 中注册路由：`app.include_router(router, prefix="/api/v1")`；
8. 在 `alembic/env.py` 中导入新模型；
9. 执行 `alembic revision --autogenerate -m "xxx"` + `alembic upgrade head`。

**代码风格**：PEP 8 / PEP 257；必须使用类型提示（Pydantic v2、SQLAlchemy 2.0 类型化）；自定义异常 `BizException(code, message, http_status=None)`（`http_status` 为可选参数，见 5.5）。

### 11.2 前端开发规范

**新增页面的标准步骤**：
1. 在 `app/src/pages/<module>/` 下创建页面组件；
2. 在 `pages/<module>/index.ts` 中导出；
3. 在 `App.tsx` 中添加路由（受保护路由包裹 `AuthGuard`）；
4. 在 `DashboardLayout.tsx` 中添加导航菜单项（如需要，并配置权限码映射）。

**新增服务接口的标准步骤**：
1. 在 `services/types/<module>.ts` 中定义类型（或直接使用模块 API 类型）；
2. 在 `services/mock/<module>.ts` 中实现 Mock 版本；
3. 在 `services/api/<module>.ts` 中实现 API 版本；
4. 在 `services/<module>.ts` 中做 Mock/API 切换导出。

**命名与代码规范**：页面组件 PascalCase、单文件一组件；服务文件 camelCase、导出单例；API 类型镜像后端 Pydantic Schema（业务接口使用 snake_case 字段）；ESLint 扁平配置（`js.configs.recommended`、`tseslint.configs.recommended`、`react-hooks`、`react-refresh`）；TypeScript 严格模式；路径别名 `@/` → `app/src/`。

### 11.3 提交与 PR 规范

- 提交为单行中文摘要（如 "知识库文件上传完成"、"rbac 模块基础功能完成"）。
- 分支命名 `Feat_xxx`；PR 流程：Fork → 功能分支 → 提交 → 创建 PR。
- 产物审核与提交流程（项目级）：触发命令 `rongchuang-review-commit-push`：① 双智能体并行审核（`AI-Review-Agent` "你帮我审查一遍" + `My-Review-Agent` "我自己审查一遍"），全部通过才继续；② 本地提交（commit message 必须由用户指定）；③ push 到远程 GitHub。

### 11.4 环境搭建与启动

**后端**：

```bash
# 1. 创建 Python 环境
conda create -n chenguang python=3.13
conda activate chenguang

# 2. 安装依赖
pip install -r requirements.txt

# 3. 配置环境变量
cp .env.example .env
# 编辑 .env（本地开发默认 SQLite + fakeredis，无需 MySQL/Redis）

# 4. 执行数据库迁移
alembic upgrade head

# 5. 启动
uvicorn src.main:app --port 8080 --reload
```

**前端**：

```bash
cd app
npm install
npm run dev          # 以 .env.local 配置为准（当前 VITE_USE_MOCK=false，走真实后端 http://localhost:8080/api/v1）；未配置 VITE_USE_MOCK 时为 Mock 模式。访问 http://localhost:5173（本机禁 npm.ps1 时用 npm.cmd run dev）

# 连接真实后端（.env.local 示例：VITE_API_BASE=http://localhost:8080/api/v1）
VITE_USE_MOCK=false VITE_API_BASE=http://localhost:8080/api/v1 npm run dev
```

**常用命令**：

| 任务 | 命令 |
|------|------|
| 一键启动（前后端+数据库） | `start.bat` |
| 后端测试 | `pytest`（单测：`pytest test/test_jwt.py::test_encode_jwt`） |
| 前端构建 / 检查 | `cd app && npm run build` / `cd app && npm run lint` |
| 生成 / 应用迁移 | `alembic revision --autogenerate -m "msg"` / `alembic upgrade head` |
| 可选基础设施 | `docker compose -f docker/docker-compose.yaml up -d` |
| 健康检查 | `GET http://localhost:8080/health` |

> 演示账号：`admin` / `123456`（`is_superuser=true`）。

### 11.5 关键依赖清单

**后端**：fastapi、uvicorn、sqlalchemy、asyncmy（MySQL 驱动）、aiosqlite、alembic、pydantic / pydantic-settings、redis、fakeredis、PyJWT、bcrypt、captcha + pillow、loguru、minio。

**前端**：react / react-dom、react-router-dom、radix-ui、tailwindcss、lucide-react、class-variance-authority + clsx + tailwind-merge、vite、typescript。

---

## 12. 验收标准

### 12.1 认证

- [ ] 所有受保护接口，未带 token 访问返回 **HTTP 401**。
- [ ] token 过期/伪造、用户不存在、账号禁用访问返回 **HTTP 401**。
- [ ] 公开接口（`/health`、`/auth/login`、`GET /captcha`）无需 token 可正常访问。
- [ ] `OPTIONS` 预检请求不被认证依赖拦截。
- [ ] 前端收到 HTTP 401 后自动清除 token 并跳转 `/login`。

### 12.2 授权

- [ ] `superadmin`（`is_superuser=true`）可访问任意受保护接口（含无角色绑定时）。
- [ ] `admin` 可访问全部接口。
- [ ] `operator` 可访问 provider/model/prompt/knowledge/tool/agent 接口，访问 user/role/permission 接口返回 **HTTP 403**。
- [ ] `viewer` 对所有模块仅可读（GET），任何写操作返回 **HTTP 403**。
- [ ] 无对应权限码的接口调用，返回 **HTTP 403** 且 body 符合 5.5 约定。
- [ ] 角色/权限调整后，下一次请求即按新权限生效；多角色权限取并集去重。
- [ ] 需权限码的受保护接口（计划口径 72 条）均有且仅有一个明确权限码；仅认证接口（`GET /users/me`、`POST /captcha`）有明确标记；公开白名单仅 3 项。

### 12.3 种子数据

- [ ] `init_data.py` 空库执行后生成 48 个权限码、3 个角色（admin/operator/viewer）、1 个超级管理员账号。
- [ ] `admin` 绑定 48 个、`operator` 绑定 34 个业务权限码、`viewer` 绑定 9 个 `read` 权限码。
- [ ] 重复执行幂等、不产生重复行；存量库执行时旧内置权限码及绑定被清理，自定义角色/权限不受影响。

### 12.4 前端联动

- [ ] 登录后前端能通过 `/users/me` 获取 `is_superuser`、`roles`、`permissions`。
- [ ] 侧边栏菜单按权限码正确显隐；超级管理员可见全部菜单。
- [ ] 无权限直接访问页面显示无权限占位；403 展示提示且不清 token、不跳转。

### 12.5 验收矩阵（角色 × 行为）

| 角色 | 菜单可见性 | 读取接口 | 写入接口 | 预期状态码 |
|------|-----------|----------|----------|-----------|
| 未登录 | 仅登录页 | 任意受保护接口 | 任意 | 401 |
| `is_superuser=true` | 全部 | 全部 | 全部 | 200 |
| admin | 全部 | 全部 | 全部 | 200 |
| operator | 业务 6 模块（菜单 5 项，provider 入口在模型管理页内）+ 无权限码菜单；隐藏用户/角色/权限管理 | 业务模块 200；user/role/permission 读 → 403 | 业务模块写 200 | 403（系统模块） |
| viewer | 全部只读菜单可见 | 9 个模块 GET → 200 | 任意写 → 403 | 403（写操作） |
| 禁用账号（token 未过期） | 下次请求即失效 | 任意受保护接口 | 任意 | 401 |

### 12.6 回归

- [ ] 原有登录、验证码、用户（增/查/删 + 分配角色）、角色/权限 CRUD、业务模块功能（增删改查、发布、回滚、上传等）不回归；知识库检索测试与上传后异步处理为待实现项，不纳入本次回归通过范围。
- [ ] `pytest` 既有用例通过；前端 `npm run lint`、`npm run build` 通过。
- [ ] 401/403 返回标准 HTTP 状态码且 body 结构严格符合 5.5 节；登录接口错误仍为 HTTP 200 + 业务 code 10002/10003/10004。

---

## 13. 非目标与范围外

- 数据级（行级）权限控制（如"只能操作自己创建的数据"）。
- 前端按钮级权限显隐（F2，第二期）。
- JWT 刷新令牌（refresh token）、密码复杂度策略、登录失败锁定等认证增强。
- 智能助手（F1，本期仅占位）。
- 审计日志、API Key、告警规则、系统配置等前端已有 UI 但后端未实现的系统管理模块。
- 对话日志、数据统计的后端实现与真实数据接入。
- provider `api_key` 等敏感字段脱敏（表内存有 `api_key` 列，当前响应未暴露；未来暴露时需脱敏，列入后续）。

---

## 14. 后续迭代路线图

| 编号 | 方向 | 说明 |
|------|------|------|
| F1 | 智能助手 | 面向平台用户的企业内智能问答/助手能力，预期与现有 Agent、知识库（RAG）、模型能力复用同一套基础能力。本期仅在 PRD 中占位，待立项后单独走需求对齐与设计流程，产出独立需求/设计文档。 |
| F2 | 按钮级权限 | 每个按钮按权限显隐，粒度最细，维护成本高，第二期再做。 |
| F3 | 数据级（行级）权限 | 如"只能操作自己创建的数据"，明确为非目标。 |
| F4 | 系统管理扩展后端 | API Key、审计日志、告警规则、系统配置等后端模块实现。 |
| F5 | 对话日志与数据统计后端 | 对话记录、链路追踪、用量/费用/效果评估真实数据。 |
| F6 | 前端体验完善 | 表单校验（React Hook Form + Zod）、图表集成（Recharts）。 |
| F7 | 认证增强 | refresh token、密码复杂度、登录失败锁定、敏感字段脱敏。 |

---

## 15. 风险与约束

| 风险/约束 | 说明 | 应对 |
|-----------|------|------|
| 接口大面积改动 | 给全部接口加认证+授权，改动面广（需权限码 72 条 + 仅认证 2 条） | 分批按模块推进；每批跑回归；逐接口对照第 9.4 节映射表 |
| 前端/后端错误码不一致 | 现有后端返回 HTTP 200 + body code，前端依赖 HTTP 401 | 5.5 节已约定认证/授权走标准 HTTP 状态码；登录表单错误保持业务 code |
| 前端菜单含后端未实现模块 | 侧边栏含 `/conversations`、`/analytics`、`/system/api-keys` 等无后端模块的菜单 | 权限过滤仅覆盖已有后端模块；未实现模块菜单维持现状（显示），另行决策 |
| 种子数据破坏现有数据 | 重构 `init_data.py` 可能影响已初始化库 | 脚本按 code/username 幂等 upsert；存量库提供升级步骤；不删除自定义角色/权限 |
| 敏感信息脱敏 | `model_providers` 表存储 `api_key` 列，当前 `ProviderRead` 未返回；未来响应暴露需脱敏 | 本期列为已知项，脱敏列入后续 |
| JWT 密钥硬编码 / 明文 token 日志 | `jwt_utils.py` 中 `SECRET_KEY` 硬编码在源码中；`deps.py`/`auth/service.py` 存在打印明文 token 的日志 | 明文 token 日志随 RBAC 改造清理；`SECRET_KEY` 外置到环境变量列为已知项，列入后续（生产部署前必须完成） |
| 权限码与路由漂移 | PRD 基线与实际 `api.py` 路径存在差异（见 9.5 节） | 以实际路由为准声明；权限码保留不删除；变更时同步更新映射表 |
| 权限变更生效时机 | 跨请求缓存可能导致权限回收延迟 | 每次请求实时读取角色/权限（`selectin`），不做缓存 |
| 存量路由顺序 | `/search`、`/me` 等静态路径被 `/{id}` 吞掉 | 路由注册时静态路径置于路径参数之前 |
| 旧客户端/前端缓存 | 菜单缓存 localStorage 可能过期 | 登录/刷新时重新拉取 `/users/me` 校正 |

---

## 16. 附录

### 16.1 设计文档索引

**设计计划书**（`docs/design/plans/`）：

| 文件 | 内容 |
|------|------|
| `README.md` | 计划书索引与需求追溯矩阵 |
| `architecture-plan.md` | 前后端分离总体架构、技术栈、模块边界、请求链路、认证授权接入点、部署与风险 |
| `database-plan.md` | 全域数据库设计（13 实体类图 + 15 张表 ER）、枚举、约束索引 |
| `ui-design-plan.md` | PC Web 设计系统、全量页面清单（41 条路由 / 38 个页面组件）、菜单权限联动 |
| `rbac-plan.md` | RBAC 授权机制、48 权限码、4 档角色、401/403 约定、种子迁移、接口映射总表、前端联动 |
| `auth-plan.md` / `captcha-plan.md` / `user-plan.md` / `role-plan.md` / `permission-plan.md` | 认证与系统管理模块设计 |
| `provider-plan.md` / `model-plan.md` / `prompt-plan.md` / `knowledge-plan.md` / `tool-plan.md` / `agent-plan.md` | 业务模块设计计划（6 个） |

**前端设计文档**（`app/docs/`）：

| 文件 | 内容 |
|------|------|
| `00-架构总览.md` | 系统架构、路由、技术栈、数据服务层设计、开发约定 |
| `01-工作台.md` ~ `09-系统管理.md` | 各模块页面详细设计 |
| `10-API接口规范.md` | 完整接口定义、Mock 层设计、切换方案 |
| `知识库文档管理使用指南.md` | 知识库文档管理使用说明 |

**UI 原型库**（`docs/design/ui/`）：

| 文件 / 目录 | 内容 |
|------|------|
| `index.html` | 原型总览页，汇总 41 个页面截图与跳转入口 |
| `ChenguangAgentDesign.md` | 淡蓝色商用科技设计系统、布局规范、页面清单与交互说明 |
| `pages/` | 41 个独立 HTML 原型页面（对应 PRD 全部前端路由） |
| `assets/` | 外置 CSS（设计令牌 / 布局 / 组件 / 页面）与 JS（图标、模拟数据、图表、交互） |
| `screenshots/` | 42 张全页高清 PNG 截图（41 个页面 + 原型总览，3200px 宽，2× 分辨率） |

> **口径说明**：`docs/design/plans/ui-design-plan.md` 与旧 `docs/ui/` 单文件原型为 V2 阶段产物。自 V3 起，UI 原型与视觉基线以 `docs/design/ui/` 的淡蓝色系独立静态文件体系为准；旧暖色令牌（暖金/红）与单文件内联规范不再作为实现或评审依据。

### 16.2 环境变量（示例）

```env
APP_NAME=辰光Agent
APP_ENV=dev
APP_DEBUG=true
DB_HOST=127.0.0.1
DB_PORT=3306
DB_USER=root
DB_PASSWORD=123456
DB_NAME=chenguang
REDIS_HOST=localhost
REDIS_PORT=6379
REDIS_PASSWORD=123456
REDIS_DB=0
MINIO_ENDPOINT=localhost:9000
MINIO_ACCESS_KEY=minioadmin
MINIO_SECRET_KEY=minioadmin
MINIO_BUCKET=knowledge-docs
MINIO_SECURE=false
LOG_LEVEL=DEBUG
LOG_DIR=logs
```

> 当前 `config.py:DATABASE_URL` 固定返回 `sqlite+aiosqlite:///./chenguang.db`，`DB_*` 环境变量尚未生效；`asyncmy` 为 MySQL 预留，切换到 MySQL 需改造 `DATABASE_URL` 拼接逻辑（`mysql+asyncmy://{user}:{password}@{host}:{port}/{db}?charset=utf8mb4`）。

### 16.3 变更记录

| 日期 | 版本 | 文档 | 变更内容 |
|------|------|------|---------|
| 2026-03-19 | V1.0 | `docs/PROJECT_SPEC.md` | 平台项目说明书：架构、认证/RBAC 基础模块、业务模块类型与规范 |
| 2026-03-19（二）~ 2026-03-20 | V1.x | `docs/PROJECT_SPEC.md` | 前端对接真实后端（认证+系统管理）、用户/角色/权限分页、业务模块页面全面对接新 API 类型、知识库管理完整功能（MinIO + 配置 + 分段预览） |
| 2026-12-17 | V2.0 | `docs/prd/PROJECT_SPEC_V2.md` | 增量 PRD：RBAC（认证落地 + 功能级授权 + 48 权限码/4 档角色种子数据 + 401/403 约定 + 前端菜单联动），智能助手占位 |
| 2026-12-17 | — | `docs/design/plans/*` | 新增 V2 设计计划书（架构/UI/数据库/RBAC 及各模块） |
| 2026-12-18 | V3.0 | `docs/prd/PROJECT_SPEC_V3.md` | **全量 PRD**：整合 V1 平台基线与 V2 RBAC 增量，统一术语、状态、范围、接口映射与验收口径 |
| 2026-12-18 | — | `docs/design/ui/*`、`docs/design/plans/*` | 新增淡蓝色系 UI 原型库（41 页面 + 42 张全页高清 PNG），同步旧 UI 设计计划与原型口径说明 |
