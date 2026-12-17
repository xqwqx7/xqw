# 认证模块设计计划书（auth-plan）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 文档版本：V1.0 ｜ 编写日期：2026-12-17 ｜ 状态：待评审
> 需求依据：`docs/prd/PROJECT_SPEC_V2.md`（V2.0）第 5.1、5.5、9.1、10.1 章
> 关联计划：`architecture-plan.md`、`rbac-plan.md`、`database-plan.md`、`ui-design-plan.md`、`captcha-plan.md`
> 文档性质：**设计计划书，不含实现代码**。

**Goal:** 设计认证模块（登录 + JWT 签发 + 接口保护）的架构、登录页 UI 与涉及的用户数据模型；保持 PRD 5.1.1 现有登录实现不变，并把认证保护落地到全部受保护接口。

**Architecture:** 后端 `src/modules/auth/`（`api.py`、`schema.py`、`service.py`）负责 `POST /api/v1/auth/login`：验证码校验（复用 `CaptchaService`）→ 用户名/密码校验（bcrypt）→ 更新 `users.last_login` → 签发 HS256 JWT（30 分钟，payload `sub`/`username`/`email`）。接口保护由 `src/core/deps.py:get_current_user` 承担：所有受保护路由统一挂载认证依赖，认证失败返回 HTTP 401。前端 `Login.tsx` 为独立于主布局的公开页面，成功后将 token 写入 `localStorage`，随后拉取 `/users/me` 获取权限。

**Tech Stack:** FastAPI、Pydantic v2、SQLAlchemy 2.0 Async、PyJWT（HS256）、bcrypt、Redis（fakeredis）、React 19 + React Router 7。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`

## 全局约束（Global Constraints）

- 登录接口 `POST /api/v1/auth/login` 与验证码接口 `GET /api/v1/captcha` 保持公开，不挂认证依赖。
- JWT：HS256、过期 30 分钟、payload 必含 `sub`（用户 id 字符串）、`username`、`email`；前端以 `Authorization: Bearer <token>` 携带。
- 登录表单业务错误保持现有约定：HTTP 200 + body 业务码（用户不存在 `10002`、密码错误 `10003`、账号禁用 `10004`、验证码不存在/过期 `10001`、验证码错误 `10002`）。
- 已签发 token 的后续受保护接口认证失败（token 缺失/无效/过期/用户不存在/禁用）统一 HTTP 401 + body `{"code":401,"message":"未登录或 token 已过期","data":null}`（详见 `rbac-plan.md` 第 4 章）。
- 密码仅存 bcrypt 哈希（`hashed_password`），任何响应不得返回。
- 演示账号 `admin / 123456`（`is_superuser=true`），由 `init_data.py` 幂等创建。
- 前端仅 PC Web；登录页需在桌面浏览器 1280×720 以上正常展示。
- 本计划书不含实现代码。

## Review Focus

- 登录失败时不得泄露“用户名不存在”与“密码错误”之外的敏感信息；业务码 `10002` 同时被验证码错误与用户不存在使用，前端提示需以 message 为准，后续可拆分码值但本期不改变现状。
- 验证码必须在密码校验之前消费：验证码错误/过期时直接返回，且验证码成功校验后即删除（一次性）；登录失败后前端必须刷新验证码。
- 账号禁用（`is_active=false`）登录时返回业务码 `10004`（HTTP 200）；而持有效 token 访问受保护接口时必须返回 HTTP 401，两者不矛盾，不能混用。
- `get_current_user` 中当前存在 `print(token)` 与登录服务 `logger.info(f"生成token: {token}")`：实施时不得在日志/控制台输出明文 token 或验证码。
- 登录成功更新 `last_login` 使用本地无时区时间 `datetime.now()`，与既有字段及 `processed_at`/`published_at` 保持一致；不要引入混用时区。
- 前端 401 跳转依赖 `client.ts` 判断 `res.status === 401`；登录页自身请求 `/auth/login` 与 `/captcha` 不应被 401 拦截器误触发跳转循环。
- 超级管理员与普通用户登录流程完全一致；权限差异仅体现在登录后 `/users/me` 与菜单显隐。
- token 过期后前端应清除 `access_token` 与 `user` 缓存并跳转 `/login`，再次登录成功后重新拉取权限。

---

## 1. 模块概述

### 1.1 职责与边界

| 职责 | 说明 |
|------|------|
| 用户登录 | 校验验证码、用户名、密码、账号状态，签发 JWT |
| 登录状态查询 | 通过 `GET /api/v1/users/me`（归属 user 模块）返回当前用户与权限，供前端使用 |
| 接口保护 | 通过 `core/deps.py:get_current_user` 为所有受保护接口提供认证依赖 |
| 错误约定 | 认证失败统一 HTTP 401；登录表单业务错误保持 HTTP 200 + 业务码 |

范围内：登录、JWT、认证依赖、登录页。范围外：注册、找回密码、刷新令牌、密码复杂度、登录失败锁定、第三方 OAuth、智能助手登录（后续迭代）。

### 1.2 涉及文件

| 路径 | 角色 |
|------|------|
| `src/modules/auth/api.py` | 路由 `POST /auth/login` |
| `src/modules/auth/schema.py` | `LoginRequest`、`TokenResponse` |
| `src/modules/auth/service.py` | `AuthService.login` |
| `src/modules/captcha/` | 验证码生成与校验（见 `captcha-plan.md`） |
| `src/modules/user/repository.py` | 按用户名查询用户 |
| `src/utils/jwt_utils.py` | `encode_jwt`、`verify_jwt`、`oauth2_scheme` |
| `src/utils/password_utils.py` | bcrypt 哈希/校验 |
| `src/core/deps.py` | `get_current_user`（认证依赖） |
| `app/src/pages/Login.tsx`、`app/src/services/api/auth.ts` | 登录页与登录接口调用 |
| `docs/ui/v0_login.html` | 登录页静态原型（待补充） |

## 2. 架构设计

### 2.1 登录时序

```mermaid
sequenceDiagram
    participant U as 用户（Login.tsx）
    participant C as 后端 /auth/login
    participant CAP as CaptchaService
    participant DB as users 表
    participant JWT as jwt_utils

    U->>C: POST /api/v1/auth/login {username, password, captcha_key, captcha_code}
    C->>CAP: verify_captcha(key, code)
    alt 验证码不存在/过期
        CAP-->>U: HTTP 200 {code:10001, message:"验证码不存在或已过期"}
    else 验证码错误
        CAP-->>U: HTTP 200 {code:10002, message:"验证码错误"}
    else 通过（一次性删除 key）
        CAP-->>C: true
    end
    C->>DB: 按 username 查询用户（含角色 selectin）
    alt 用户不存在
        C-->>U: HTTP 200 {code:10002, message:"用户不存在"}
    else is_active=false
        C-->>U: HTTP 200 {code:10004, message:"用户已被禁用"}
    else 密码错误
        C-->>U: HTTP 200 {code:10003, message:"密码错误"}
    else 成功
        C->>DB: 更新 last_login
        C->>JWT: encode_jwt({sub: str(id), username, email}) HS256 30min
        C-->>U: HTTP 200 {code:200, data:{access_token, token_type:"bearer"}}
    end
```

### 2.2 接口清单与权限

| 方法 | 路径 | 认证 | 权限码 | 说明 |
|------|------|------|--------|------|
| POST | `/api/v1/auth/login` | 公开（白名单） | 无 | 登录，返回 token |
| GET | `/api/v1/captcha` | 公开（白名单） | 无 | 获取验证码（captcha 模块） |
| GET | `/api/v1/users/me` | 仅认证 | 无 | 登录用户信息 + 权限（user 模块，见 `rbac-plan.md` 第 7 章） |

### 2.3 请求/响应 Schema

| Schema | 字段 | 校验/说明 |
|--------|------|-----------|
| `LoginRequest` | `username: str`、`password: str`、`captcha_key: str`、`captcha_code: str` | 均必填；前端空值在本页校验 |
| `TokenResponse` | `access_token: str`、`token_type: str = "bearer"` | 登录成功 `data` 字段 |

### 2.4 认证依赖约定

| 项 | 约定 |
|----|------|
| 位置 | `src/core/deps.py:get_current_user` |
| 输入 | `Authorization: Bearer <token>`（`oauth2_scheme` 设 `auto_error=False`，缺失时由依赖内统一抛 401） |
| 处理 | 校验 token → 解析 `sub` 转 int → 查询 `User` → 校验 `is_active` |
| 失败 | 统一 HTTP 401（`rbac-plan.md` 4.1 节） |
| 成功 | 返回 `User` ORM 对象（`roles`/`permissions` 由 `selectin` 加载，供授权依赖使用） |
| 使用 | 仅认证接口挂 `Depends(get_current_user)`；需授权接口挂 `Depends(require_permission(code))` |

## 3. UI 设计

### 3.1 页面清单

| 路由 | 组件 | 原型 | 布局 |
|------|------|------|------|
| `/login` | `app/src/pages/Login.tsx` | `docs/ui/v0_login.html`（**待新增**） | 全屏居中：品牌区（Logo + 平台名 + 副标题）+ 登录卡片 |

### 3.2 页面结构与交互

| 区块 | 内容 | 交互/状态 |
|------|------|-----------|
| 品牌区 | 图标 + “辰光 Agent” + “企业级智能Agent管理平台” | 静态 |
| 登录卡片 | 标题“登录”、说明；用户名、密码、验证码（图片 + 输入框 + 刷新）、登录按钮 | 回车提交；提交中按钮禁用 + loading |
| 验证码 | `GET /captcha` 返回 `{key, image}`（data URL）；点击图片或“换一张”重新获取 | 加载中占位；加载失败显示“点击重试”；刷新时保留已输入用户名/密码，清空验证码输入 |
| 表单校验 | 用户名/密码/验证码非空校验；错误文案置顶 | 空提交提示“请输入用户名和密码”/“请输入验证码” |
| 登录失败 | 展示后端返回 `message`（验证码错误/密码错误/账号禁用等），自动刷新验证码 | 不清除用户名 |
| 已登录访问 | 已有 token 时直接跳转 `/`（由登录页初始化逻辑判断） | 避免重复登录 |
| 登录成功 | 写入 `access_token` → 跳转 `/` → 拉取 `/users/me` 保存权限 → 渲染侧边栏 | 若 `/users/me` 失败走降级逻辑 |
| 会话过期 | 任意接口返回 HTTP 401 → 清 token 与用户缓存 → 跳转 `/login` | 登录页可提示“登录已过期，请重新登录” |

### 3.3 原型要求（`v0_login.html`）

- 单文件 HTML + CSS + 原生 JS，使用 `ui-design-plan.md` 2.1 设计令牌。
- 静态演示：空提交校验、验证码刷新（本地随机字符模拟）、验证码错误、密码错误、账号禁用、加载态。
- 仅 PC 布局：登录卡片宽约 400–440px，1280×720 下居中无滚动条。

## 4. 数据库设计

### 4.1 概念模型（类图）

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
    }
    User "0..*" -- "0..*" Role : 拥有（user_roles）
    class CaptchaSession {
        <<Redis 临时数据>>
        +string key "captcha:{uuid}"
        +string code "4位验证码"
        +int ttl "300秒"
    }
```

> 认证模块**无独立业务表**；读取 `users`，登录成功更新 `users.last_login`；验证码保存在 Redis（非数据库表）；`user.roles` 为后续授权与 `/users/me` 返回所用。

### 4.2 物理模型（ER 模型）

```mermaid
erDiagram
    USERS {
        bigint id PK
        string username UK "唯一，索引"
        string email UK "唯一，索引"
        string hashed_password "bcrypt 哈希"
        bool is_active "默认 true"
        bool is_superuser "默认 false"
        datetime last_login "可空，登录成功时更新"
        datetime created_at
        datetime updated_at
    }
    ROLES {
        bigint id PK
        string code UK
        string name
        string description
    }
    USER_ROLES {
        bigint user_id PK,FK "users.id CASCADE"
        bigint role_id PK,FK "roles.id CASCADE"
    }
    USERS ||--o{ USER_ROLES : "拥有角色"
    ROLES ||--o{ USER_ROLES : "被授予用户"
```

### 4.3 数据规则

| 规则 | 说明 |
|------|------|
| 读/写字段 | 登录读取 `users.username`、`hashed_password`、`is_active`、`is_superuser`、`roles`；成功更新 `last_login` |
| 无结构变更 | V2 不新增/修改任何表或列；`is_superuser` 字段定义后首次被授权逻辑使用 |
| 验证码存储 | Redis 键 `captcha:{uuid}`，值 4 位验证码，TTL 300 秒；校验成功后删除 |
| 密码存储 | bcrypt 哈希，禁止明文；演示账号由 `init_data.py` 创建 |
| 种子数据 | `admin / 123456 / admin@example.com`，`is_superuser=true`，绑定 `admin` 角色 |

## 5. 任务分解（Tasks）

### Task 1: 认证链路与接口保护设计确认

**Files:**
- Review: `src/modules/auth/api.py`、`src/modules/auth/service.py`、`src/modules/auth/schema.py`、`src/core/deps.py`、`src/utils/jwt_utils.py`
- Create: `docs/design/plans/auth-plan.md`（本文件）

**Interfaces:**
- Consumes: `CaptchaService.verify_captcha`、`UserRepository.get_by_username`、`encode_jwt`、`verify_jwt`、`oauth2_scheme`
- Produces: `POST /api/v1/auth/login`（公开）、`get_current_user`（认证依赖，401 约定）、登录时序与错误码约定

- [ ] **Step 1: 核对登录实现**

对照本文 2.1 节时序核对验证码校验→用户查询→启用状态→密码校验→`last_login` 更新→JWT 签发顺序；确认错误码保持 `10001`/`10002`/`10003`/`10004` 现状。

- [ ] **Step 2: 核对接口保护范围**

确认除 `GET /health`、`POST /api/v1/auth/login`、`GET /api/v1/captcha` 外的全部路由均挂载 `get_current_user` 或 `require_permission`（映射见 `rbac-plan.md` 6.3 节）。

- [ ] **Step 3: 清理敏感日志**

移除 `get_current_user` 中打印 token 的调试输出与 `AuthService` 中打印明文 token 的日志；验证码日志不得打印真值。

- [ ] **Step 4: 验证**

未登录调用受保护接口返回 HTTP 401 + 约定 body；登录成功后携带 token 可访问 `/users/me`；禁用账号持 token 访问返回 401；既有 `test/test_jwt.py`、`test/test_password.py` 等通过。

- [ ] **Step 5: 提交**

提交 `src/core/deps.py`、`src/modules/auth/`、`src/utils/` 相关改动（提交信息由用户指定）。

### Task 2: 登录页 UI 与前端登录态设计

**Files:**
- Create: `docs/ui/v0_login.html`（原型）
- Review: `app/src/pages/Login.tsx`、`app/src/services/api/auth.ts`、`app/src/services/api/client.ts`
- Create: `docs/design/plans/auth-plan.md` 第 3 章（已完成初稿）

**Interfaces:**
- Consumes: `GET /api/v1/captcha` → `{key, image}`；`POST /api/v1/auth/login` → `{access_token, token_type}`；`GET /api/v1/users/me` → 用户与权限字段
- Produces: 登录页状态机（初始化/校验/提交/成功/失败/过期跳转）；token 与用户缓存清理规则

- [ ] **Step 1: 制作登录页原型**

按本文 3.2/3.3 节在 `v0_login.html` 覆盖全部状态；在 1280×720 与 1440×900 视口检查。

- [ ] **Step 2: 核对前端登录流程**

确认登录成功写 token、跳 `/`、拉 `/users/me`；登录失败自动刷新验证码且保留用户名；401 统一清 `access_token` 与 `user` 缓存并跳 `/login`；登录页自身不触发 401 跳转循环。

- [ ] **Step 3: 验证**

`cd app && npm run lint`、`cd app && npm run build` 通过；手工走查：验证码错误、密码错误、成功登录、过期 token 重定向四类路径。

- [ ] **Step 4: 提交**

提交原型与前端改动（提交信息由用户指定）。

## 6. 验收标准

- [ ] `POST /api/v1/auth/login`、`GET /api/v1/captcha`、`GET /health` 无 token 可访问；其余接口未登录返回 HTTP 401 且 body 符合约定。
- [ ] 登录成功返回 JWT（HS256、30 分钟、`sub`/`username`/`email`），并更新 `last_login`。
- [ ] 登录错误码 `10001`–`10004` 语义不变，消息可读；登录页有对应提示。
- [ ] 登录页原型 `v0_login.html` 存在并覆盖表单校验、验证码刷新、错误态、加载态。
- [ ] 日志与响应中不出现明文 token、密码、验证码。
- [ ] 认证模块无新增数据库表；`users`/`roles`/`user_roles` 字段定义与 `database-plan.md` 一致。
