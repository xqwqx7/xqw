# 总体架构设计计划书（Architecture Plan）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 文档版本：V1.0 ｜ 编写日期：2026-12-17 ｜ 状态：待评审
> 需求依据：`docs/prd/PROJECT_SPEC_V2.md`（V2.0）
> 关联计划：`database-plan.md`、`ui-design-plan.md`、`rbac-plan.md` 及各业务模块 `*-plan.md`
> 文档性质：**设计计划书，不含实现代码**；图示采用 Mermaid 描述。

**Goal:** 确立辰光 Agent 平台 V2 的前后端分离总体架构、技术栈、模块边界、请求链路与认证授权接入点，作为全部模块计划书的总纲。

**Architecture:** 前端为 React 19 + TypeScript + Vite 的 PC Web 单页应用；后端为 Python 3.13 + FastAPI + SQLAlchemy 2.0 Async + Pydantic v2 的独立 API 服务（路由统一挂载 `/api/v1`）；两端独立开发、独立构建、独立部署，通过 REST/JSON 与 Bearer JWT 交互；数据层使用 SQLite（本地默认）/ MySQL 8.4（可选）+ Redis（本地 fakeredis）+ MinIO（文档存储）。

**Tech Stack:** React 19、TypeScript 5.9、Vite 7、React Router 7、Tailwind CSS 4、shadcn/Radix；Python 3.13、FastAPI、SQLAlchemy 2.0、Pydantic v2、pydantic-settings、aiosqlite、fakeredis、MinIO、bcrypt、PyJWT（HS256）、Loguru、pytest/pytest-asyncio。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`

## 全局约束（Global Constraints）

- 架构形态：**前后端分离**，前端 SPA 与后端 API 服务是两个独立可部署单元；不是前后端一体的单体应用。
- 前端范围：仅 **PC Web（React 生态）**；**不做**鸿蒙、Android、iOS 原生应用，**不做**微信小程序，**不做**移动端专属页面或响应式移动布局。
- 后端技术栈固定：Python 3.13 + FastAPI + SQLAlchemy 2.0 Async + Pydantic v2；所有业务路由前缀 `/api/v1`。
- 模块组织：后端 `src/modules/<module>/` 五件套 `model.py / schema.py / repository.py / service.py / api.py`；共享能力放 `src/core/`，基础设施放 `src/infra/`。
- 统一响应包：成功与业务错误沿用 `{"code", "message", "data"}`；业务异常默认 HTTP 200 + body code；**认证失败返回 HTTP 401，已认证无权限返回 HTTP 403**（见 `rbac-plan.md` 5.5 约定）。
- 认证：`Authorization: Bearer <JWT>`；JWT HS256、有效期 30 分钟，payload 含 `sub`/`username`/`email`。
- 公开接口白名单仅三项：`GET /health`、`POST /api/v1/auth/login`、`GET /api/v1/captcha`；其余接口一律受保护。
- 权限码体系：`模块:操作` 全小写，共 48 个（见 `rbac-plan.md` 第 3 章）；废弃 `模块:*` 通配符与 `list` 动词。
- 本地免 Docker：`DATABASE_URL` 默认 `sqlite+aiosqlite:///./chenguang.db`，缓存默认 fakeredis；`docker/docker-compose.yaml` 仅提供可选 MySQL/Redis/MinIO。
- 种子数据 `init_data.py` 必须幂等，演示账号 `admin / 123456`（`is_superuser=true`）。
- `start.bat` 必须保持 GBK 编码 + CRLF 换行。
- 本计划书系列**不编写实现代码**，仅输出架构、UI、数据库设计及任务约定。

## Review Focus

- 未携带 token、token 过期/伪造、用户不存在或 `is_active=false` 时，必须返回 **HTTP 401**，body 为 `{"code":401,"message":"未登录或 token 已过期","data":null}`；不得仍返回 HTTP 200 + body code，否则前端 `client.ts` 的 `res.status === 401` 跳转链路失效。
- `/health`、`POST /api/v1/auth/login`、`GET /api/v1/captcha` 必须保持免鉴权；任意一个误加认证都会导致启动探活失败或登录死循环。
- 前端开发源 `http://localhost:5173`（以及 `http://localhost:3000`）必须在后端 CORS 白名单内；跨域预检 `OPTIONS` 不得被认证依赖拦截。
- SQLite 下主键使用 `BigInteger().with_variant(Integer, "sqlite")`；新增表沿用 `BaseModel` 的 `id/created_at/updated_at`，不得另起自增策略。
- 跨模块 ORM 引用（`model ↔ provider`、`user ↔ role ↔ permission`、`agent → model`）禁止形成循环导入；新增依赖必须先核对模块依赖表。
- MinIO 不可用时应用启动必须降级（lifespan 已捕获异常），不得阻断后端启动。
- 本架构不承担移动端/小程序端适配；出现相关需求时应另立项目，不在当前代码库内加移动页面。

---

## 1. 设计目标与范围

### 1.1 目标

1. 固化前后端分离的总体架构与边界，使各模块计划书有统一依据。
2. 明确认证（Authentication）与授权（Authorization）在请求链路中的接入点。
3. 明确前端页面、后端模块、数据表、权限码四者之间的对应关系。
4. 给出开发、运行、部署与环境约定，覆盖本机免 Docker 与可选 Docker 基础设施两种模式。

### 1.2 已确定的架构决策

| 决策项 | 结论 | 说明 |
|--------|------|------|
| 系统形态 | 前后端分离，非单体应用 | 前端 SPA 与后端 API 服务独立构建、独立部署 |
| 前端形态 | React 生态 PC Web | React 19 + TypeScript + Vite；仅浏览器端 |
| 移动端 | 不支持 | 无鸿蒙/Android/iOS，无微信小程序，无移动端页面 |
| 后端形态 | Python + FastAPI | 分层 API 服务，按业务模块组织 |
| ORM | SQLAlchemy 2.0 Async | 类型化 ORM，SQLite/MySQL 双兼容 |
| 数据校验 | Pydantic v2 | 请求/响应 Schema，`from_attributes=True` |
| 接口风格 | REST + JSON | 统一 `/api/v1` 前缀，统一响应包 |
| 认证方式 | JWT Bearer | HS256，30 分钟过期 |
| 授权方式 | RBAC 功能级 | 用户 → 角色 → 权限码；`is_superuser` 无条件放行 |
| UI 原型 | 静态 HTML + CSS + JavaScript | 原型文件存 `docs/ui/`，与 React 页面一一映射 |

### 1.3 本期范围

- PRD V2 R1 认证落地、R2 授权机制、R3 权限码体系、R4 角色与种子数据、R5 错误与响应约定、R6 前端菜单级联动。
- 覆盖模块：`auth`、`captcha`、`user`、`role`、`permission`、`provider`、`model`、`prompt`、`knowledge`、`tool`、`agent`（共 11 个后端模块）。
- 架构设计、UI 页面设计、数据库概念/物理模型设计文档化。

### 1.4 非目标（明确不做）

- 数据级（行级）权限、前端按钮级权限（F2/F3）。
- 智能助手（F1，仅在 PRD 占位，本系列计划不设计其细节）。
- JWT refresh token、密码复杂度、登录失败锁定等认证增强。
- 对话日志、数据统计、API 密钥、审计日志、告警规则、系统配置等无后端模块的页面改造。
- 移动端 / 小程序 / 多端适配。

## 2. 系统总体架构

### 2.1 逻辑架构图

```mermaid
flowchart LR
    subgraph Browser["PC 浏览器（仅 PC Web）"]
        UI["React 19 SPA<br/>pages / components / layouts"]
        SVC["services 层<br/>api / mock / types"]
        CLIENT["api/client.ts<br/>Bearer Token / 401 跳转"]
        UI --> SVC --> CLIENT
    end

    subgraph Backend["FastAPI 后端服务（:8080，独立部署）"]
        MW["中间件<br/>LoggingMiddleware / CORS"]
        ROUTER["路由层 api.py<br/>/api/v1/*"]
        DEPS["依赖层 core/deps.py<br/>get_db / get_current_user / require_permission"]
        SERVICE["Service 层<br/>业务规则"]
        REPO["Repository 层<br/>数据访问"]
        MW --> ROUTER --> DEPS --> SERVICE --> REPO
    end

    subgraph Data["数据与基础设施"]
        DB[("SQLite（本地默认）<br/>MySQL 8.4（可选）")]
        REDIS[("fakeredis（本地默认）<br/>Redis（可选）")]
        MINIO[("MinIO<br/>知识库文档")]
    end

    CLIENT -->|"HTTP/JSON + Authorization: Bearer"| MW
    REPO --> DB
    SERVICE --> REDIS
    SERVICE --> MINIO
```

### 2.2 前后端职责边界

| 层 | 归属 | 职责 | 不负责 |
|----|------|------|--------|
| 展示与交互 | 前端 SPA | 页面渲染、表单校验反馈、路由守卫、菜单显隐、401 清 token 跳登录、403 提示 | 不承担权限最终判定；不直接决定数据可写性 |
| 接口与业务规则 | 后端 API | 路由、请求校验、认证、授权、业务规则、分页、统一响应、错误码 | 不返回页面；不依赖前端隐藏作为安全边界 |
| 数据持久化 | 后端 Repository + DB | 表结构、约束、事务、关联加载 | 不感知 UI 布局 |
| 缓存/对象存储 | 后端 Service + Redis/MinIO | 验证码、文档原始文件存储 | 不直接暴露给浏览器（由后端代理） |

### 2.3 部署与运行形态

| 环境/环节 | 前端 | 后端 |
|-----------|------|------|
| 本地开发 | `cd app && npm run dev`（Vite，5173） | `uvicorn src.main:app --port 8080 --reload` |
| 一键启动 | `start.bat`（GBK + CRLF）拉起后端与前端 | 同左 |
| 构建产物 | `cd app && npm run build` → 静态 `dist/` | Python 应用，uvicorn 托管 |
| 接口地址 | `app/.env.local`：`VITE_API_BASE=http://localhost:8080/api/v1`、`VITE_USE_MOCK=false` | `/api/v1` 前缀 + `/health` |
| 数据库 | — | 默认 SQLite 文件 `chenguang.db`；可用 `docker compose -f docker/docker-compose.yaml` 启动 MySQL/Redis/MinIO |
| 初始化 | — | `bootstrap_db.py` 建库/迁移/损坏重建；`init_data.py` 幂等写演示数据 |
| CORS | 源：`http://localhost:3000`、`http://localhost:5173` | `CORSMiddleware` 允许 credentials、全部方法与请求头 |

## 3. 后端架构

### 3.1 目录与分层

| 路径 | 职责 | 关键内容 |
|------|------|----------|
| `src/main.py` | 应用工厂 | lifespan（日志、MinIO 桶检查、关闭连接池）、中间件、异常处理器、路由注册、`GET /health` |
| `src/core/` | 共享基础设施 | `config.py`（Settings + `lru_cache`）、`deps.py`（`get_db`、`get_current_user`、`require_permission`、`PageParams`）、`exceptions.py`（`BizException` 与全局处理器）、`base_model.py`、`base_schema.py`、`logger.py` |
| `src/infra/` | 外部设施适配 | `database.py`（async engine/session）、`redis_cache.py`（fakeredis/Redis）、`minio_client.py` |
| `src/middlewares/` | 请求中间件 | `LoggingMiddleware` |
| `src/utils/` | 工具 | `jwt_utils.py`、`password_utils.py` |
| `src/modules/<module>/` | 业务模块五件套 | `model.py` ORM、`schema.py` Pydantic、`repository.py` 数据访问、`service.py` 业务、`api.py` 路由 |

分层调用方向固定为：`api.py → service.py → repository.py → model.py`；`api.py` 只通过 `Depends` 获取 Service 与认证/授权依赖；跨模块数据结构通过 `schema.py` 或 ORM relationship 交互，禁止跨模块直接调用对方 repository（关联 ORM 定义除外）。

### 3.2 模块清单与边界

| 模块目录 | 路由前缀（`/api/v1` 下） | 数据表 | 权限码前缀 | 前端路由前缀 |
|----------|--------------------------|--------|-----------|--------------|
| `auth` | `/auth` | `users`（读写） | 无（登录公开） | `/login` |
| `captcha` | `/captcha` | 无（Redis） | 无（GET 公开） | 登录页内组件 |
| `user` | `/users` | `users`、`user_roles`、`roles`（读） | `user:` | `/system/users`、`/profile` |
| `role` | `/roles` | `roles`、`role_permissions`、`permissions`（读） | `role:` | `/system/roles` |
| `permission` | `/permissions` | `permissions` | `permission:` | `/system/permissions` |
| `provider` | `/providers` | `model_providers` | `provider:` | `/models/providers` |
| `model` | `/models` | `models`、`model_providers`（读） | `model:` | `/models` |
| `prompt` | `/prompts` | `prompts`、`prompt_versions` | `prompt:` | `/prompts` |
| `knowledge` | `/knowledge-bases` | `knowledge_bases`、`documents`、`segments` | `knowledge:` | `/knowledge` |
| `tool` | `/tools` | `tools` | `tool:` | `/tools` |
| `agent` | `/agents` | `agents`、`agent_versions`、`models`（读） | `agent:` | `/agents` |
| 占位（未实现） | 无 | 无 | 无 | `/conversations`、`/analytics`、`/system/api-keys`、`/system/audit`、`/system/alerts`、`/system/settings` |
| 后续：智能助手 | 待立项 | 待设计 | 待立项 | 待设计 |

### 3.3 模块依赖规则

| 依赖方 | 被依赖方 | 依赖方式 | 约束 |
|--------|----------|----------|------|
| `user` | `role` | ORM 多对多（`user_roles`）、`RoleRead` | `user.roles` 使用 `lazy="selectin"` 立即加载 |
| `role` | `permission` | ORM 多对多（`role_permissions`）、`PermissionRead` | `role.permissions` 使用 `lazy="selectin"` |
| `model` | `provider` | `provider_id` 外键 + ORM relationship | 供应商删除级联删除模型（`ondelete="CASCADE"`） |
| `agent` | `model` | `model_id` 外键（可空） | 模型删除置空（`ondelete="SET NULL"`） |
| `auth` | `user`、`captcha` | `UserRepository`、`CaptchaService` | 复用服务，不新增表 |
| 全部受保护模块 | `core/deps.py` | `require_permission(code)` | 路由逐一显式声明权限码 |
| 全部模块 | `core`、`infra`、`utils` | 共享基类与配置 | 不允许反向依赖 |

依赖规则：模块间禁止双向循环引用；新增跨模块引用必须先更新本表并在计划书中说明。

### 3.4 请求处理链路与横切能力

1. 浏览器发起 `fetch`，`client.ts` 注入 `Authorization: Bearer <token>` 与 JSON Content-Type（上传文件时为 `FormData`，不手写 Content-Type）。
2. 经过 `LoggingMiddleware` 与 `CORSMiddleware`。
3. 路由匹配到 `api.py`，FastAPI 解析 `Depends`：`get_db` 提供 AsyncSession；受保护接口解析 `get_current_user`；需授权接口再解析 `require_permission(code)`。
4. `service.py` 执行业务，`repository.py` 访问数据库；根据需要使用 Redis 或 MinIO。
5. 成功返回 `ResponseSchema`（`code=200`）；业务异常抛 `BizException`（默认 HTTP 200 + 业务 code）；认证/授权异常按 `rbac-plan.md` 返回 HTTP 401/403；未捕获异常返回 HTTP 500。
6. `get_db` 在请求结束时自动提交，异常回滚。

横切约定：

| 能力 | 约定 |
|------|------|
| 分页 | `PageParams`：`page>=1`、`page_size` 1–100、`keyword`；返回 `PageResult{items,total,page,page_size}` |
| 响应包 | `ResponseSchema{code,message,data}`；`PageResult` 置于 `data` |
| 配置 | `get_settings()` 为 `lru_cache` 单例；`.env` 经 `BaseSettings` 加载 |
| 日志 | Loguru；请求经 `LoggingMiddleware` 记录 |
| 健康检查 | `GET /health` 返回 `{"status":"ok"}`，免鉴权 |
| 依赖注入 | 每个模块在 `api.py` 提供 `get_<module>_service(db=Depends(get_db))` 工厂 |

## 4. 前端架构

### 4.1 技术栈与目录

| 路径 | 职责 |
|------|------|
| `app/src/App.tsx` | 路由定义：`/login` 独立页面；其余路由包在 `AuthGuard` + `DashboardLayout` 内 |
| `app/src/pages/` | 按模块分目录的页面：`Dashboard.tsx`、`Login.tsx`、`Profile.tsx`、`Settings.tsx`、`agent/`、`model/`、`prompt/`、`knowledge/`、`tool/`、`conversation/`、`analytics/`、`system/` |
| `app/src/layouts/DashboardLayout.tsx` | 240px 侧边栏 + 顶栏 + 面包屑 + 用户下拉；`menuItems` 与 `systemMenuItems` 两份菜单 |
| `app/src/services/` | `config.ts`（`VITE_USE_MOCK`/`VITE_API_BASE`）、`api/client.ts`（fetch 封装与 token 管理）、`api/*`（真实接口）、`mock/*`（演示数据）、`types/*`（类型定义）、按模块导出单例服务 |
| `app/src/components/` | `AuthGuard`、`ui/`（shadcn/Radix 基础组件） |
| `app/src/hooks/`、`lib/` | 通用 hooks 与工具函数 |
| `docs/ui/v1..v9*.html` | 静态原型页面（HTML + CSS + JS），作为 UI 设计基线 |

### 4.2 路由与页面分组

| 分组 | 路由 | 页面数量 | 权限联动 |
|------|------|----------|----------|
| 登录 | `/login` | 1 | 公开 |
| 工作台 | `/` | 1 | 仅认证（菜单不隐藏） |
| 个人 | `/profile`、`/settings` | 2 | 仅认证 |
| Agent | `/agents`、`/agents/create`、`/agents/:id`、`/agents/:id/edit`、`/agents/:id/test`、`/agents/:id/versions`、`/agents/:id/monitor` | 6 | `agent:read` |
| 模型 | `/models`、`/models/create`、`/models/:id/edit`、`/models/:id/test`、`/models/providers` | 5 | `model:read`（供应商页受 `provider:read` 约束，按菜单映射见 `rbac-plan.md`） |
| Prompt | `/prompts`、`/prompts/create`、`/prompts/:id/edit`、`/prompts/:id/versions` | 4 | `prompt:read` |
| 知识库 | `/knowledge`、`/knowledge/create`、`/knowledge/:id`、`/knowledge/:id/documents`、`/knowledge/:id/segments`、`/knowledge/:id/test` | 6 | `knowledge:read` |
| 工具 | `/tools`、`/tools/create`、`/tools/:id` | 3 | `tool:read` |
| 对话日志（无后端） | `/conversations`、`/conversations/:id` | 2 | 维持现状，不参与权限过滤 |
| 数据统计（无后端） | `/analytics`、`/analytics/costs`、`/analytics/evaluation` | 3 | 维持现状，不参与权限过滤 |
| 系统管理 | `/system/users`、`/system/roles`、`/system/permissions`、`/system/api-keys`、`/system/audit`、`/system/alerts`、`/system/settings` | 7 | 前三个分别受 `user:read`、`role:read`、`permission:read` 约束；其余维持现状 |

### 4.3 数据访问层与登录态

- `services/config.ts`：`USE_MOCK` 仅在 `VITE_USE_MOCK === 'false'` 时为 false；当前 `app/.env.local` 配置 `VITE_USE_MOCK=false`、`VITE_API_BASE=http://localhost:8080/api/v1`。
- `api/client.ts`：token 存 `localStorage` 的 `access_token`；请求自动带 `Authorization: Bearer`；收到 **HTTP 401** 时清除 token 并跳转 `/login`；HTTP 403 进入无权限提示分支（V2 新增，见 `rbac-plan.md`）；业务 `code != 200/0` 抛错并展示 `message`。
- `services/api/auth.ts`：登录页直接使用 `rawPost`/`rawGet` 调 `/auth/login`、`/captcha`，成功后写入 token。
- 登录后获取 `/users/me` 增强信息（`is_superuser`、`roles`、`permissions`），作为菜单过滤依据；调用时机、缓存与失败降级由 `rbac-plan.md` 定义。

### 4.4 PC-only 约束

- 目标视口：最小 1280×720，设计基线 1440×900；仅针对桌面浏览器（Chromium/Edge/Firefox/Safari 现代版本）。
- 不做移动端断点、不做底部导航、不做小程序/原生壳；侧边栏固定 240px，不提供移动端抽屉形态。
- 静态原型文件仍需保证直接双击可在桌面浏览器打开运行。

## 5. 认证与授权接入点

```mermaid
flowchart TD
    REQ["请求进入 /api/v1/*"] --> PUB{"是否公开白名单？<br/>GET /health / POST /auth/login / GET /captcha"}
    PUB -- 是 --> HANDLER["直接进入接口"]
    PUB -- 否 --> AUTH["get_current_user<br/>解析 Bearer token / 查用户 / 校验 is_active"]
    AUTH -- 失败 --> E401["HTTP 401<br/>{code:401, message:'未登录或 token 已过期', data:null}"]
    AUTH -- 成功 --> CHK{"接口是否声明<br/>require_permission(code)？"}
    CHK -- 否（仅认证接口） --> HANDLER
    CHK -- 是 --> RULE{"is_superuser=true？"}
    RULE -- 是 --> HANDLER
    RULE -- 否 --> PERM{"权限码 ∈ 用户角色权限集合？"}
    PERM -- 是 --> HANDLER
    PERM -- 否 --> E403["HTTP 403<br/>{code:403, message:'无权限执行此操作', data:null}"]
    HANDLER --> RESP["ResponseSchema 200"]
```

- 接入点：`src/core/deps.py` 的 `get_current_user` 与新增 `require_permission(permission_code: str)`。
- 公开白名单：仅 `GET /health`、`POST /api/v1/auth/login`、`GET /api/v1/captcha`。
- 仅认证接口：`GET /api/v1/users/me`（登录用户均可）；`POST /api/v1/captcha`（按 PRD 白名单未公开，映射为仅认证，详见 `rbac-plan.md` 第 6 章说明）。
- 错误响应约定见 `rbac-plan.md` 第 4 章。

## 6. 数据与基础设施

| 组件 | 本地默认 | 可选真实服务 | 用途 | 关键约定 |
|------|----------|--------------|------|----------|
| 数据库 | SQLite `chenguang.db` | MySQL 8.4（docker-compose） | 全部业务表 | SQLAlchemy 2.0 Async；`get_db` 统一会话与事务 |
| 缓存 | fakeredis（进程内，接口与 Redis 一致） | Redis | 验证码 `captcha:{key}`、5 分钟过期 | `get_redis_client` 单例注入 |
| 对象存储 | MinIO（`localhost:9000`，桶 `knowledge-docs`） | MinIO | 知识库原始文档 | 启动时确保桶存在；失败仅记录日志不阻断启动 |
| 日志 | Loguru 输出到 `logs/` | — | 请求与异常日志 | `LoggingMiddleware` 记录进出请求 |
| 迁移 | `bootstrap_db.py` / Alembic | — | 建表与迁移 | `alembic/env.py` 复用 `settings.DATABASE_URL` |

## 7. 非功能性约束与已知风险

| 风险/约束 | 影响 | 本期应对 | 后续跟踪 |
|-----------|------|----------|----------|
| 认证错误返回 HTTP 200 + body code | 前端 401 跳转失效 | R5：认证/授权错误改标准 HTTP 401/403 | — |
| 接口大面积未挂认证 | 任意人可调用业务接口 | R1：逐模块补 `get_current_user` / `require_permission` | 回归清单见各模块计划 |
| JWT 密钥硬编码于 `jwt_utils.py`、日志打印 token | 安全风险 | 本期不扩范围，记录为已知风险 | 配置化密钥、脱敏日志列入后续 |
| 业务数据模型无用户归属（无 `owner_id`） | 无法做行级权限 | 明确非目标（F3） | 后续如需要另立设计 |
| `provider.api_key` 明文存储、`viewer` 可读 | 敏感信息泄露 | PRD 列为已知项 | 加密存储/脱敏列入后续 |
| SQLite 默认未开启外键 PRAGMA | `ON DELETE CASCADE` 可能不生效 | 在 `database-plan.md` 标记并在实施时处理连接级 PRAGMA | — |
| 前端菜单含无后端模块 | 权限过滤范围需限定 | R6：仅过滤有后端模块的 8 个菜单项 | 未实现模块另行决策 |
| 浏览器端 token 存 localStorage | XSS 风险 | 沿用现状 | 后续评估 HttpOnly Cookie |

## 8. 任务分解（Tasks）

### Task 1: 架构基线与模块索引定稿

**Files:**
- Create: `docs/design/plans/architecture-plan.md`（本文件）
- Create: `docs/design/plans/README.md`（计划书索引与 PRD 追溯矩阵）
- Create: 10 个业务模块计划书 + `rbac-plan.md`、`database-plan.md`、`ui-design-plan.md`

**Interfaces:**
- Consumes: `docs/prd/PROJECT_SPEC_V2.md` 第 3、4、5、7、9 章
- Produces: 全部模块计划书的统一引用入口；模块清单（11 个）、路由前缀、权限码前缀、前端路由前缀四者对应关系

- [ ] **Step 1: 核对架构事实**

对照 `src/main.py` 路由注册、各模块 `api.py` 前缀、`app/src/App.tsx` 路由与 `DashboardLayout.tsx` 菜单，确认本文第 3.2、4.2 节表格无遗漏。

- [ ] **Step 2: 编写并校对索引**

在 `docs/design/plans/README.md` 列出全部计划书、每份对应的 PRD 需求编号（R1–R6）与设计三要素（架构/UI/数据库）覆盖情况。

- [ ] **Step 3: 校验**

逐模块核对：每个后端模块都有且仅有一份 `[模块名]-plan.md`；每份计划书均含架构、UI、数据库三章与任务分解。预期结果：11 个模块全部覆盖，无缺漏、无重复。

- [ ] **Step 4: 提交**

将 `docs/design/plans/` 全部新增文档纳入本次提交（提交信息由用户指定）。

### Task 2: 认证授权接入点契约落地

**Files:**
- Modify: `src/core/deps.py`（新增 `require_permission` 依赖工厂；`get_current_user` 失败改抛 401）
- Modify: `src/core/exceptions.py`（`BizException` 支持显式 HTTP 状态码；处理器按状态码返回）
- Modify: `src/modules/user/schema.py`、`src/modules/user/api.py`（`/users/me` 增强）
- Modify: 各模块 `api.py`（逐接口挂 `require_permission(code)`）
- Test: `test/`（新增认证/授权验收用例）

**Interfaces:**
- Consumes: `get_current_user` 现有签名（`token: str = Depends(oauth2_scheme)`、`db: AsyncSession = Depends(get_db)` → `User`）
- Produces:
  - `require_permission(permission_code: str)` → 可 `Depends` 的异步依赖，成功返回当前 `User`，失败抛 HTTP 401/403
  - `BizException(code: int, message: str, http_status: int | None = None)`；`http_status` 为空时保持 HTTP 200
  - `GET /api/v1/users/me` 响应新增 `is_superuser: bool`、`roles: list[{id, code, name}]`、`permissions: list[str]`

- [ ] **Step 1: 按 `rbac-plan.md` 第 4 章实现错误契约**

认证失败统一返回 HTTP 401 与固定 body；授权失败返回 HTTP 403 与固定 body；业务异常维持 HTTP 200。

- [ ] **Step 2: 按 `rbac-plan.md` 第 2 章实现 `require_permission`**

依赖内部先复用 `get_current_user`，再做 `is_superuser` 放行与权限码集合匹配。

- [ ] **Step 3: 验证**

运行 `pytest` 全部既有用例通过；按 `rbac-plan.md` 第 9 章验收清单手工验证 401/403 响应状态码与 body 字段。

- [ ] **Step 4: 提交**

提交 `src/core/` 与相关 `api.py`/`schema.py` 改动，提交信息由用户指定。

### Task 3: 开发运行与部署约定确认

**Files:**
- Review: `start.bat`、`bootstrap_db.py`、`init_data.py`、`app/.env.local`、`.env.example`、`docker/docker-compose.yaml`
- Create: 本文第 2.3、6 章（已完成初稿）

**Interfaces:**
- Consumes: `src/core/config.py` 的 `get_settings()` 单例
- Produces: 本地免 Docker 运行路径与可选 Docker 基础设施路径的说明；CORS 白名单约定

- [ ] **Step 1: 核对本地运行约定**

确认 `start.bat` 为 GBK + CRLF；确认 `VITE_API_BASE` 指向 `http://localhost:8080/api/v1`、`VITE_USE_MOCK=false`；确认 `.env.example` 可复制为 `.env` 启动。

- [ ] **Step 2: 核对部署边界**

确认前后端可独立启动：仅启动后端时 `/health` 返回 `{"status":"ok"}`；仅启动前端时登录前页面可渲染且请求失败有错误提示。

- [ ] **Step 3: 核对 CORS**

以 `http://localhost:5173` 发起跨域请求，预检与携带 Authorization 的实际请求均被允许；不在白名单的源被拒绝。

- [ ] **Step 4: 核对数据库初始化**

空库执行 `bootstrap_db.py` 与 `init_data.py` 后，生成 15 张表、48 个权限码、3 个角色（admin/operator/viewer）、1 个超级管理员账号；重复执行不产生重复数据。

### Task 4: 全量评审与计划书验收

**Files:**
- Review: `docs/design/plans/*.md`
- Create: 评审结论记录（写入各计划书「评审结论」或提交说明）

**Interfaces:**
- Consumes: PRD V2 第 10 章验收标准
- Produces: 评审通过结论；遗留问题清单

- [ ] **Step 1: 需求覆盖核对**

逐条核对 PRD R1–R6 与第 10 章 AC，在 `README.md` 追溯矩阵中标明对应计划书章节。

- [ ] **Step 2: 一致性核对**

核对所有计划书中的路由、权限码、表名、字段名、页面路径与本文及 `database-plan.md`、`rbac-plan.md` 完全一致（共 48 个权限码、15 张表、11 个模块、41 条前端路由 / 38 个页面组件文件、10 个静态原型文件）。

- [ ] **Step 3: 无代码约束核对**

确认所有计划书未包含 Python/TypeScript/Java/SQL/HTML/CSS 等实现代码（Mermaid 图示除外）。

- [ ] **Step 4: 提交**

评审通过后按项目约定执行双智能体审核并提交推送。

## 9. 验收标准

- [ ] 架构总纲、数据库、UI、RBAC 及 11 个模块计划书全部存在且命名符合 `[模块名称]-plan.md`。
- [ ] 每份计划书均包含：Goal/Architecture/Tech Stack/Spec 头部、全局约束、Review Focus、模块架构设计、UI 页面设计、数据库设计（概念类图 + 物理 ER 图或明确“无表”结论）、任务分解、验收条目。
- [ ] 权限码总数 48、角色 3 个（`admin`/`operator`/`viewer`）+ `is_superuser` 账号、数据表 15 张，与 PRD 及现有 ORM 定义一致。
- [ ] 所有计划书不含实现代码。
