# 验证码模块设计计划书（captcha-plan）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 文档版本：V1.0 ｜ 编写日期：2026-12-17 ｜ 状态：待评审
> 需求依据：`docs/prd/PROJECT_SPEC_V2.md`（V2.0）第 5.1、5.5、9.1、10.1 章
> 关联计划：`architecture-plan.md`、`rbac-plan.md`、`auth-plan.md`、`database-plan.md`
> 文档性质：**设计计划书，不含实现代码**。

**Goal:** 设计验证码模块的架构、登录页验证码组件交互与 Redis 存储模型，确保 `GET /api/v1/captcha` 保持公开、验证码 5 分钟过期且一次性消费。

**Architecture:** 后端 `src/modules/captcha/` 提供 `GET /api/v1/captcha`（公开）与 `POST /api/v1/captcha`（仅认证，PRD 白名单未公开该 POST）；`CaptchaService` 通过 `src/infra/redis_cache.py:get_redis_client` 读写 Redis（本地为 fakeredis，接口与 Redis 一致）。验证码为 4 位大写字母/数字（替换易混淆字符 0→O、1→I、5→S），键为 `captcha:{uuid}`、TTL 300 秒，返回 base64 PNG 图片与 `key`；校验成功后立即删除键。前端无独立页面，作为登录页（`Login.tsx`）内嵌组件。

**Tech Stack:** FastAPI、Pydantic v2、redis.asyncio / fakeredis.aioredis、captcha（ImageCaptcha，162×54 PNG）、React 19 登录页。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`

## 全局约束（Global Constraints）

- `GET /api/v1/captcha` 属公开白名单，不得挂认证依赖。
- `POST /api/v1/captcha`（校验验证码）不在 PRD 公开白名单内，按“仅需认证”处理（挂 `get_current_user`，不要求权限码）；登录流程由 `AuthService.login` 内部校验，前端不调用该 POST。
- 验证码有效期 300 秒；只保存于 Redis，不落数据库。
- 验证码一次性：校验成功后删除 `captcha:{key}`；校验失败返回业务码（不存在/过期 `10001`，错误 `10002`）并保留/按现有逻辑处理。
- 验证码字符 4 位，取自大写字母与数字，`0`→`O`、`1`→`I`、`5`→`S`。
- 验证码图片为 PNG，以 `data:image/png;base64,...` 形式返回；尺寸 162×54。
- 本地开发使用 fakeredis 内存实现，无需 Docker；接口与真实 Redis 一致。
- 前端仅 PC Web。
- 本计划书不含实现代码。

## Review Focus

- 本地默认 `fakeredis` 为**进程内内存实现**：若后端以多 worker 启动，不同 worker 验证码不共享，会出现“刚获取就过期/错误”；开发默认单 worker，若启用多进程必须切换真实 Redis。该约束需写入运行说明。
- 验证码校验成功后立即删除键，防止重复提交；同一验证码用于第二次登录应提示“验证码不存在或已过期”。
- 验证码不区分大小写（`lower()` 比较）；前端输入大写/小写均可通过。
- 验证码字符生成后进行了替换（0→O、1→I、5→S），不会出现数字 0、1、5，前端提示无需特殊处理。
- `CaptchaService.verify_captcha` 当前有 `print(stored_code)` / `print(captcha.code)` 调试输出，实施时需删除，避免验证码真值进入日志/控制台。
- 登录页点击刷新验证码时保留用户名/密码输入，仅清空验证码输入；连续快速点击刷新只采纳最后一次响应（防止旧图覆盖新图）。
- Redis 不可用（或 fakeredis 异常）时 `GET /captcha` 应返回明确错误而非 500 堆栈；登录页显示“验证码加载失败，点击重试”。
- 验证码过期时间与 JWT 30 分钟无关，不要复用 token 过期配置。
- `POST /api/v1/captcha` 返回 `true`/`false` 的现状保持不变；异常路径仍以业务码抛出。

---

## 1. 模块概述

### 1.1 职责与边界

| 职责 | 说明 |
|------|------|
| 生成验证码 | 4 位随机字符 + UUID → 写 Redis（300s）→ 生成 PNG → base64 |
| 校验验证码 | 按 `key` 从 Redis 取值 → 比对（忽略大小写）→ 成功删除键 |
| 登录联动 | 供 `AuthService.login` 在密码校验前调用校验 |

范围内：验证码生成、校验、Redis 存储、登录页组件交互。范围外：图形/短信/邮箱多因子认证、行为验证码、防刷限流（后续迭代）。

### 1.2 涉及文件

| 路径 | 角色 |
|------|------|
| `src/modules/captcha/api.py` | `GET /captcha`、`POST /captcha` |
| `src/modules/captcha/schema.py` | `CaptchaRead{key,image}`、`CaptchaVerifyRequest{key,code}` |
| `src/modules/captcha/service.py` | `CaptchaService`（生成、校验、常量 `CAPTCHA_EXPIRE=300`、`CAPTCHA_KEY_PREFIX="captcha:"`） |
| `src/infra/redis_cache.py` | `get_redis_client`（fakeredis/Redis） |
| `src/modules/auth/service.py` | 登录时调用 `verify_captcha` |
| `app/src/pages/Login.tsx` | 验证码图片、输入、刷新 |
| `docs/ui/v0_login.html` | 登录页原型中的验证码组件 |

## 2. 架构设计

### 2.1 组件关系

```mermaid
flowchart LR
    subgraph FE["Login.tsx（登录页）"]
        IMG["验证码图片点击刷新"]
        INPUT["验证码输入框"]
        SUBMIT["登录提交"]
    end
    subgraph BE["captcha 模块"]
        GET["GET /api/v1/captcha（公开）"]
        POST["POST /api/v1/captcha（仅认证）"]
        SVC["CaptchaService"]
    end
    REDIS[("Redis / fakeredis<br/>captcha:{uuid} = code<br/>TTL 300s")]
    AUTH["AuthService.login"]

    IMG --> GET --> SVC --> REDIS
    SVC -->|"base64 PNG + key"| IMG
    SUBMIT --> AUTH --> SVC
    SVC --> REDIS
    INPUT --> POST --> SVC
```

### 2.2 接口清单与权限

| 方法 | 路径 | 认证 | 权限码 | 说明 |
|------|------|------|--------|------|
| GET | `/api/v1/captcha` | 公开（白名单） | 无 | 生成验证码，返回 `{key, image}` |
| POST | `/api/v1/captcha` | 仅认证 | 无 | 校验验证码，请求体 `{key, code}`，成功返回 `true` |

### 2.3 关键流程与规则

| 流程 | 步骤 |
|------|------|
| 生成 | ① 随机取 4 位（`A-Z` + `0-9`）并按 `0→O`、`1→I`、`5→S` 替换 → ② 生成 UUID 作为 `key` → ③ 写 Redis `captcha:{uuid}` = code，`EX=300` → ④ 用 `ImageCaptcha(162×54)` 生成 PNG 并 base64 编码 → ⑤ 返回 `{key: uuid, image: "data:image/png;base64,..."}` |
| 校验 | ① 读取 `captcha:{request.key}` → ② 不存在 → 业务码 `10001`“验证码不存在或已过期” → ③ 忽略大小写比较，不一致 → `10002`“验证码错误” → ④ 成功 → 删除键并返回 `true` |
| 登录联动 | `AuthService.login` 构造 `CaptchaVerifyRequest(key=captcha_key, code=captcha_code)` 调用 `verify_captcha`，失败直接返回业务错误，不进行密码校验 |
| 防重放 | 校验成功即删除键；前端在登录失败后重新调用 `GET /captcha` 获取新图 |

### 2.4 Schema 约定

| Schema | 字段 | 说明 |
|--------|------|------|
| `CaptchaRead` | `key: str`、`image: str` | `image` 为 `data:image/png;base64,...` |
| `CaptchaVerifyRequest` | `key: str`、`code: str` | 来自前端输入 |

## 3. UI 设计

### 3.1 页面归属

验证码无独立路由/页面，归属登录页 `/login`（`app/src/pages/Login.tsx`，静态原型 `docs/ui/v0_login.html`）。

### 3.2 组件设计与交互

| 元素 | 设计 | 状态/交互 |
|------|------|-----------|
| 验证码图片 | 宽约 120–140px、高 40–48px 展示 `image`（等比）；右侧或下方“换一张”文字按钮 | 默认/加载中（骨架占位）/加载失败（显示“点击重试”） |
| 输入框 | 4 位字符，与用户名/密码同宽布局；不自动转大写，校验时忽略大小写 | 空值提示“请输入验证码”；blur/提交校验 |
| 刷新 | 点击图片或“换一张”调用 `GET /captcha` | 清空验证码输入；保留用户名与密码；快速连点仅采纳最后一次响应（请求序号或取消前次） |
| 提交 | 登录请求体携带 `captcha_key`（当前 `key`）与 `captcha_code`（输入值） | 提交中按钮禁用 |
| 失败反馈 | 后端业务码 `10001`/`10002` 展示对应 `message` | 自动刷新验证码并清空验证码输入 |

### 3.3 原型要求

- 在 `docs/ui/v0_login.html` 中以本地 JS 模拟验证码字符与图片区域（可用内联 SVG/canvas 风格替代真实图片），演示刷新、错误、过期与加载失败界面。
- 仅 PC 布局，不设计移动端样式。

## 4. 数据库设计

### 4.1 概念模型（类图）

```mermaid
classDiagram
    class Captcha {
        <<Redis 缓存对象，非数据库表>>
        +string key "captcha:{uuid}"
        +string code "4位验证码"
        +int ttl "300秒"
    }
    class User
    Captcha ..> User : "登录时由 AuthService 消费\n校验用户身份"
```

> 验证码模块**无数据库表**，也不读写任何关系表；状态仅存在于 Redis。

### 4.2 物理模型（ER 模型）

```mermaid
erDiagram
    CAPTCHA_REDIS {
        string key PK "captcha:{uuid}，TTL 300s"
        string value "4位大写字母/数字验证码"
    }
```

> 上图为逻辑示意（Redis 键值结构），不产生数据库表；数据库 ER 模型见 `database-plan.md`（15 张表不包含验证码表）。

### 4.3 存储规则

| 规则 | 取值 |
|------|------|
| 键格式 | `captcha:{uuid}` |
| 值 | 4 位验证码字符串（大写字母/数字，不含 0/1/5） |
| 过期 | 300 秒（`CAPTCHA_EXPIRE = 60 * 5`） |
| 消费 | 校验成功立即 `DELETE`；过期由 Redis 自动淘汰 |
| 本地实现 | `fakeredis.aioredis.FakeRedis(decode_responses=True)`，进程内、单 worker 有效 |
| 生产实现 | 真实 Redis（docker-compose 可选），多 worker/多实例必须使用 |
| 敏感信息 | 不写日志、不写入数据库、不在接口响应中返回真值 |

## 5. 任务分解（Tasks）

### Task 1: 验证码服务与接口保护设计确认

**Files:**
- Review: `src/modules/captcha/api.py`、`src/modules/captcha/service.py`、`src/modules/captcha/schema.py`、`src/infra/redis_cache.py`
- Create: `docs/design/plans/captcha-plan.md`（本文件）

**Interfaces:**
- Consumes: `get_redis_client`、`Redis` 异步客户端、`ImageCaptcha`
- Produces: `CaptchaService.create_captcha() -> CaptchaRead`、`CaptchaService.verify_captcha(CaptchaVerifyRequest) -> bool`、`GET /api/v1/captcha` 公开、`POST /api/v1/captcha` 仅认证

- [ ] **Step 1: 核对生成与校验规则**

确认字符集、4 位长度、易混淆字符替换、UUID 键、TTL 300 秒、162×54 PNG、base64 前缀与本文 2.3 节一致。

- [ ] **Step 2: 接入认证依赖**

确认 `GET /captcha` 无认证依赖；`POST /captcha` 增加 `Depends(get_current_user)`；确认登录接口内部仍直接调用 `verify_captcha` 不受影响。

- [ ] **Step 3: 清理调试输出**

删除 `CaptchaService.verify_captcha` 中打印验证码真值与存储值的 `print` 调用。

- [ ] **Step 4: 验证**

- 无 token 调用 `GET /captcha` → 200 且 `data.key`、`data.image` 存在，`image` 以 `data:image/png;base64,` 开头。
- 无 token 调用 `POST /captcha` → 401；带 token 调用 → 按校验结果返回 `true` 或业务错误。
- 同一验证码连续登录两次：第二次提示“验证码不存在或已过期”。
- 等待超过 300 秒后校验 → 提示“验证码不存在或已过期”。
- 输入小写验证码 → 校验通过。

- [ ] **Step 5: 提交**

提交验证码模块改动（提交信息由用户指定）。

### Task 2: 登录页验证码组件原型与前端交互设计

**Files:**
- Modify: `docs/ui/v0_login.html`（验证码组件原型）
- Review: `app/src/pages/Login.tsx`、`app/src/services/api/auth.ts`
- Create: `docs/design/plans/captcha-plan.md` 第 3 章（已完成初稿）

**Interfaces:**
- Consumes: `GET /api/v1/captcha` 响应 `{key, image}`；登录请求字段 `captcha_key`、`captcha_code`
- Produces: 验证码刷新、输入、错误提示、加载/失败态交互约定

- [ ] **Step 1: 原型补充**

在 `v0_login.html` 中实现验证码区域静态演示：点击刷新、错误提示、加载失败重试。

- [ ] **Step 2: 前端交互核对**

确认刷新时保留用户名/密码、清空验证码；仅采纳最后一次请求结果；登录失败自动刷新验证码；加载失败显示重试。

- [ ] **Step 3: 验证**

`cd app && npm run lint`、`cd app && npm run build` 通过；手工验证验证码过期、错误、刷新、小写输入四类场景。

- [ ] **Step 4: 提交**

提交原型与前端改动（提交信息由用户指定）。

## 6. 验收标准

- [ ] `GET /api/v1/captcha` 免鉴权可访问；返回 `{key, image}`，图片为 base64 PNG。
- [ ] `POST /api/v1/captcha` 未登录返回 401；已登录可按规则校验。
- [ ] 验证码 300 秒过期、一次性消费、忽略大小写；错误码 `10001`/`10002` 语义正确。
- [ ] 验证码不落库、日志与响应不泄露真值。
- [ ] 登录页原型含验证码组件且覆盖刷新、错误、加载失败状态。
- [ ] 数据库设计章节明确“无独立表”，与 `database-plan.md` 的 15 张表不冲突。
