# RBAC 授权与权限体系设计计划书（RBAC Plan）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 文档版本：V1.0 ｜ 编写日期：2026-12-17 ｜ 状态：待评审
> 需求依据：`docs/prd/PROJECT_SPEC_V2.md`（V2.0）第 4、5、7、8、9、10 章
> 关联计划：`architecture-plan.md`、`database-plan.md`、`ui-design-plan.md`、`auth-plan.md`、`user-plan.md`、`role-plan.md`、`permission-plan.md` 及 6 个业务模块计划
> 文档性质：**设计计划书，不含实现代码**；本文定义授权机制、权限码、错误约定、种子数据、接口映射与前端联动。

**Goal:** 落地 PRD V2 的 RBAC 能力：全接口认证保护（R1）、功能级授权依赖（R2）、48 个统一权限码（R3）、4 档角色与幂等种子数据（R4）、HTTP 401/403 错误约定（R5）、`/users/me` 增强与前端菜单级联动（R6）。

**Architecture:** 标准 RBAC 校验链「用户 → 角色（多对多）→ 权限码（多对多）→ 接口所需权限码」。所有受保护路由通过 FastAPI 依赖 `require_permission(permission_code: str)` 声明所需权限；依赖内部先复用 `get_current_user` 完成认证，再按 `is_superuser` 优先放行、否则比对用户所有角色权限码全集。认证失败统一 HTTP 401、授权失败统一 HTTP 403，与前端 `client.ts` 的 401 清 token 跳转逻辑对齐。

**Tech Stack:** FastAPI 依赖注入、SQLAlchemy 2.0 Async（`User.roles` / `Role.permissions` 均为 `lazy="selectin"`）、Pydantic v2、JWT HS256、`init_data.py` 幂等种子、React 19 前端菜单过滤。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`

## 全局约束（Global Constraints）

- 权限粒度：**功能级/操作级**；不做行级/数据级权限（F3），不做按钮级显隐（F2）。
- 权限码格式：`模块:操作`，全小写；标准操作 `create/read/update/delete`；特例动作仅允许 `assign_roles`、`assign_permissions`、`publish`、`test`、`upload`、`rollback`。
- 权限码总数：**48 个**（user 5 + role 5 + permission 4 + provider 5 + model 5 + prompt 6 + knowledge 6 + tool 5 + agent 7）。
- 废弃 `模块:*` 通配符与 `user:list` 式 `list` 动词。
- 角色：`admin`、`operator`、`viewer` 三个角色（**超级管理员不建角色**，由账号 `is_superuser=true` 表达）。
- 角色绑定：`admin` 绑全部 48 个；`operator` 绑 34 个业务权限码（provider/model/prompt/knowledge/tool/agent 全权限，无 user/role/permission）；`viewer` 绑 9 个 `read` 权限码。
- 校验优先级：① `is_superuser=true` 直接放行，不查权限码；② 收集用户所有角色权限码集合；③ 权限码 ∈ 集合 → 放行，否则 HTTP 403。
- 错误约定：未认证/token 无效或过期/账号禁用 → **HTTP 401**，body `{"code":401,"message":"未登录或 token 已过期","data":null}`；已登录无权限 → **HTTP 403**，body `{"code":403,"message":"无权限执行此操作","data":null}`；其他业务异常保持 HTTP 200 + 业务 code。
- 公开接口白名单仅三项：`GET /health`、`POST /api/v1/auth/login`、`GET /api/v1/captcha`。
- 权限码以字符串字面量声明在接口上（可读、可 grep、可审计），不依赖运行时配置表动态决定接口所需权限。
- 后端校验是硬约束；前端菜单隐藏仅为体验优化，不替代后端校验。
- 本计划书不含实现代码。

## Review Focus

- **鉴权顺序**：未携带 token、token 过期/伪造、用户不存在、账号禁用都必须先返回 HTTP 401，不得提前返回 403；已登录但缺权限才返回 403。
- **缺失 Authorization 头的响应体**：`OAuth2PasswordBearer` 默认 `auto_error=true` 会直接返回 `{"detail":"Not authenticated"}`，不符合 PRD 统一 body。必须改为 `auto_error=false`，由 `get_current_user` 在 token 为空时抛出统一 401（或注册 HTTPException 归一化处理器）。
- **`OPTIONS` 预检**：CORS 预检请求不带 token，不能被认证依赖拦截；CORSMiddleware 需在路由/依赖之前处理预检。
- **超级管理员绕过**：`is_superuser=true` 即使用户没有任何角色绑定也必须放行；同时不得因角色为空误判为 403。
- **权限变更生效时机**：每次请求实时读取用户角色与角色权限（`lazy="selectin"` 立即加载），角色/权限调整后下一次请求即生效，不做跨请求缓存。
- **被禁用/被删除用户**：token 仍有效但用户已被禁用或删除时，下一次请求必须 401，而不是 500 或放行。
- **重复权限码**：用户拥有多个角色时权限码取并集并去重；角色无需按 `code` 排序，去重后再返回给 `/users/me`。
- **路由顺序**：`/users/me`、`/users/search` 必须注册在 `/users/{user_id}` 之前，否则会被路径参数吞掉；`/permissions/` 与 `/permissions/search` 同理。
- **PRD 基线接口与实际路由不一致**：`POST /models/{id}/test`、`POST /agents/{id}/test` 当前后端未实现；`agent`/`prompt` 回滚实际路径为 `POST /{id}/rollback`（请求体携带版本），不是 `/versions/{vid}/rollback`。实施以实际 `api.py` 路由为准声明权限码，未实现路由的权限码保留在权限码表中（`model:test`、`agent:test`），不删除。
- **`POST /api/v1/captcha`（校验验证码）**：PRD 白名单只公开 `GET /api/v1/captcha`，该接口按“仅需认证”处理；登录流程由 `AuthService.login` 内部校验验证码，前端不调用该 POST 接口。
- **种子数据幂等性**：存量库已有用户时旧 `seed_auth` 会整体跳过，导致 48 个权限码/3 个角色/新绑定不会写入；必须按 `code`/`username` 分别 upsert 并清理旧内置权限码，且重复执行不产生重复行。
- **`/users/me` 权限列表来源**：超级管理员可返回其绑定角色的权限码并集（默认绑定 admin 角色即 48 个）；前端以 `is_superuser` 标志为准显示全部菜单，不依赖权限数组是否完整。
- **前端 403 不跳登录**：`client.ts` 仅对 401 清 token 跳转；403 必须作为普通错误提示，不能清 token。

---

## 1. 需求追溯（PRD R1–R6）

| PRD 编号 | 需求 | 本计划落点 | 验收依据 |
|----------|------|------------|----------|
| R1 | 认证落地：所有受保护接口强制登录校验，未登录返回 401 | 第 2 章依赖链路、第 6 章接口映射、`auth-plan.md` | PRD 10.1 |
| R2 | 授权机制：功能级权限校验链 | 第 2 章 `require_permission` 设计、第 6 章逐接口声明 | PRD 10.2 |
| R3 | 权限码体系：统一 `模块:操作`，废弃通配符 | 第 3 章 48 个权限码清单 | PRD 10.3 |
| R4 | 角色与种子数据：4 档角色、重构 `init_data.py` | 第 3.3 节角色、第 5 章种子与迁移 | PRD 10.3 |
| R5 | 错误与响应约定：401/403 标准 HTTP 状态码 | 第 4 章错误契约 | PRD 10.1、10.2 |
| R6 | 前端联动（菜单级）：`/users/me` 返回权限码，菜单过滤 | 第 7 章、`ui-design-plan.md` 第 4 章 | PRD 10.4 |

## 2. 授权架构与校验机制

### 2.1 授权模型

```mermaid
flowchart LR
    U["User 用户"] -->|"M:N user_roles"| R["Role 角色<br/>admin / operator / viewer"]
    R -->|"M:N role_permissions"| P["Permission 权限码<br/>48 个"]
    P -->|"匹配"| API["接口声明<br/>require_permission('agent:delete')"]
    U -.->|"is_superuser=true<br/>无条件放行"| API
```

- 用户通过角色间接获得权限码；接口声明单一权限码，校验链为「用户 → 角色 → 权限码 → 匹配接口所需权限码」。
- 超级管理员是账号属性（`users.is_superuser`），不是角色，不参与权限码判断。

### 2.2 请求校验时序

```mermaid
sequenceDiagram
    participant C as 前端
    participant API as FastAPI 路由
    participant AUTH as get_current_user
    participant DEP as require_permission(code)
    participant DB as 数据库

    C->>API: HTTP 请求 + Authorization: Bearer token
    API->>DEP: 解析路由依赖
    DEP->>AUTH: 复用认证依赖
    AUTH->>AUTH: 校验 token 存在 / verify_jwt / 解析 sub
    alt token 缺失、无效、过期
        AUTH-->>C: HTTP 401 {code:401, message:"未登录或 token 已过期", data:null}
    end
    AUTH->>DB: 按 sub 查询 User
    alt 用户不存在或 is_active=false
        AUTH-->>C: HTTP 401 同上
    end
    AUTH-->>DEP: 返回 User
    alt user.is_superuser = true
        DEP-->>API: 放行
    else 普通用户
        DEP->>DB: 加载 user.roles（selectin）→ role.permissions（selectin）
        DEP->>DEP: 汇总权限码集合并去重
        alt code 在集合内
            DEP-->>API: 放行（返回 User）
        else code 不在集合内
            DEP-->>C: HTTP 403 {code:403, message:"无权限执行此操作", data:null}
        end
    end
    API->>API: 执行业务处理
    API-->>C: HTTP 200 ResponseSchema{code:200, message, data}
```

### 2.3 依赖工厂 `require_permission` 设计

| 项 | 约定 |
|----|------|
| 位置 | `src/core/deps.py` |
| 签名 | `require_permission(permission_code: str)` → 返回一个可被 `Depends(...)` 使用的异步依赖函数 |
| 内部认证 | 依赖函数内部以 `current_user: User = Depends(get_current_user)` 获取当前用户 |
| 放行规则 | `current_user.is_superuser` 为真 → 直接返回 `current_user`，不查询权限码 |
| 权限集合 | 遍历 `current_user.roles`（`lazy="selectin"` 立即加载）→ 遍历 `role.permissions`（`lazy="selectin"` 立即加载）→ 汇总 `permission.code` 为集合去重 |
| 失败行为 | 权限码不在集合内 → 抛出带 `http_status=403` 的 `BizException`，code=403，message=`无权限执行此操作` |
| 返回值 | 认证与授权均通过时返回当前 `User`（接口可选用作审计/归属信息） |
| 使用方式 | 路由函数签名增加 `current_user: User = Depends(require_permission("agent:delete"))`；仅需认证的接口继续使用 `Depends(get_current_user)` |
| 声明原则 | 每个受保护接口有且仅有一个主权限码；权限码写字符串字面量，不做配置化 |

### 2.4 认证依赖 `get_current_user` 调整

| 场景 | 现状 | V2 约定 |
|------|------|---------|
| 未携带 Authorization 头 | 框架返回 401 `{"detail":"Not authenticated"}` | `oauth2_scheme` 设 `auto_error=False`，`get_current_user` 检测 token 为空 → 统一 401 body |
| token 解析失败/过期 | `BizException(code=401, message=...)` → HTTP 200 | 统一 401 body，message 固定 `未登录或 token 已过期` |
| 用户不存在 | `BizException(code=401, message="用户不存在")` → HTTP 200 | 统一 401 body（同上 message），细节仅写日志 |
| `is_active=false` | `BizException(code=401, message="账号已被禁用")` → HTTP 200 | 统一 401 body（同上 message），细节仅写日志 |
| 校验成功 | 返回 `User` | 不变 |

## 3. 权限码体系与角色矩阵

### 3.1 命名规范

- 格式：`模块:操作`，全小写，模块取后端业务模块名（`knowledge` 对应路由 `/knowledge-bases`）。
- 标准操作：`create`（增）、`read`（查）、`update`（改）、`delete`（删）。
- 特例动作：`assign_roles`、`assign_permissions`、`publish`、`test`、`upload`、`rollback`。
- 废弃：`模块:*` 通配符、`user:list` / `role:list` / `permission:list` 等 `list` 动词、`role:assign` 旧写法。

### 3.2 完整权限码清单（48 个）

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

### 3.3 角色定义与绑定汇总

| 角色 | 表达方式 | 定位 | 绑定权限码 | 数量 |
|------|----------|------|-----------|------|
| 超级管理员 | 账号 `users.is_superuser=true` | 系统所有者 | 不依赖权限码，无条件放行；默认账号同时绑定 `admin` 角色 | — |
| `admin` 管理员 | `roles.code='admin'` | 日常管理 | 第 3.2 节全部权限码 | 48 |
| `operator` 运营 | `roles.code='operator'` | 管业务、不管系统 | provider/model/prompt/knowledge/tool/agent 模块全部权限码 | 34 |
| `viewer` 只读 | `roles.code='viewer'` | 看数据、不改动 | 9 个模块的 `read` 权限码：`user:read`、`role:read`、`permission:read`、`provider:read`、`model:read`、`prompt:read`、`knowledge:read`、`tool:read`、`agent:read` | 9 |

绑定规则：

- `admin`：`operator` 的 34 个 + user 5 个 + role 5 个 + permission 4 个 = 48 个。
- `operator`：`provider` 5 + `model` 5 + `prompt` 6 + `knowledge` 6 + `tool` 5 + `agent` 7 = 34 个；不绑定任何 `user:`、`role:`、`permission:` 权限码。
- `viewer`：仅 9 个 `read` 权限码；任何写操作调用都将返回 403。

## 4. 错误与响应约定

### 4.1 响应约定表

| 场景 | HTTP 状态码 | 响应 body |
|------|------------|-----------|
| 成功 | 200 | `{"code": 200, "message": "success", "data": <业务数据>}` |
| 未登录 / token 无效或过期 / 用户不存在 / 账号禁用 | **401** | `{"code": 401, "message": "未登录或 token 已过期", "data": null}` |
| 已登录但无权限 | **403** | `{"code": 403, "message": "无权限执行此操作", "data": null}` |
| 其他业务异常 | 200 | `{"code": <业务码>, "message": "<业务提示>", "data": null}`（保持现状） |
| 未捕获异常 | 500 | `{"code": 500, "message": "服务器内部错误", "data": null}`（保持现状） |

### 4.2 实现约定

| 项 | 约定 |
|----|------|
| 异常类 | `BizException` 增加可选参数 `http_status: int | None = None`；默认 `None` 时处理器返回 HTTP 200，保持既有业务异常兼容 |
| 401 抛出点 | `get_current_user` 的所有认证失败分支：`BizException(code=401, message="未登录或 token 已过期", http_status=401)` |
| 403 抛出点 | `require_permission` 权限码不匹配：`BizException(code=403, message="无权限执行此操作", http_status=403)` |
| 异常处理器 | `register_exception_handlers` 中 `biz_exception_handler` 的 `status_code` 改为 `exc.http_status or 200`，body 仍为 `{code, message, data: null}` |
| 缺失 token | `oauth2_scheme` 使用 `auto_error=False`；`get_current_user` 若 token 为空直接抛统一 401 |
| 日志 | 401/403 可记录用户 id 与所需权限码到服务端日志，但响应 body 不暴露内部原因（如“用户不存在”“权限码 xxx 缺失”）；不得记录明文 token |
| 业务异常兼容 | 登录接口的用户不存在/密码错误/账号禁用（`AuthService.login`）属于登录表单业务错误，保持 HTTP 200 + 业务 code 10002/10003/10004 现状（PRD 5.5 其他业务异常） |
| 前端约定 | `client.ts`：`res.status === 401` → 清 token + 跳 `/login`；`res.status === 403` → 抛出可识别无权限错误并展示统一提示，不清 token、不跳转 |

## 5. 种子数据重构（`init_data.py`）与存量迁移

### 5.1 目标状态

| 数据 | 目标状态 |
|------|----------|
| 权限码 | 写入第 3.2 节 48 个权限码（code、name、description 与表格一致） |
| 角色 | `admin`（管理员）、`operator`（运营人员）、`viewer`（只读用户）3 个 |
| 角色绑定 | `admin` 绑 48 个；`operator` 绑 34 个；`viewer` 绑 9 个 `read` 权限码 |
| 管理员账号 | 保留 `admin / 123456 / admin@example.com`，`is_superuser=true`，绑定 `admin` 角色 |
| 业务演示数据 | 现有供应商/模型/Prompt/知识库/工具/Agent 种子保持不变 |

### 5.2 幂等与升级策略

| 场景 | 行为 |
|------|------|
| 空库首次执行 | 创建 48 权限码、3 角色、管理员账号、角色绑定及业务演示数据 |
| 重复执行 | 按 `permissions.code`、`roles.code`、`users.username` 逐项判断：已存在则跳过、缺失则补齐；角色绑定按“内置角色 × 内置权限码”求差集补齐；不删除自定义角色与自定义权限码；不产生重复行 |
| 存量库（已有旧种子） | 执行升级步骤：① 删除旧内置通配符/旧命名权限码（`user:list`、`role:list`、`role:assign`、`permission:list`、`agent:*`、`model:*`、`prompt:*`、`knowledge:*`、`tool:*`）及其关联绑定；② 写入 48 个新权限码；③ 为 `admin` 补齐全部 48 个绑定；④ 将 `operator` 绑定修正为 34 个业务权限码（清除误绑的 3 个只读权限或按新清单重建）；⑤ 创建/补全 `viewer` 角色并绑定 9 个 `read` 权限码；⑥ 确保 `admin` 账号 `is_superuser=true` |
| 保护原则 | 仅处理内置权限码清单与三个内置角色；用户自建角色/权限码不受影响；管理员账号已有用户名时不重置密码 |
| 执行时机 | `init_data.py` 独立运行；`start.bat`/`bootstrap_db.py` 初始化流程中调度；重复运行安全 |
| 验收检查 | 执行后统计：权限码 48、角色 3（不含不建为角色的超级管理员）、`admin` 绑定 48、`operator` 绑定 34、`viewer` 绑定 9、`admin` 账号 `is_superuser=true` |

> 存量库迁移需在发布说明/迁移文档中写明以上步骤；不提供破坏性删库重建作为默认方案。

## 6. 接口授权映射总表

### 6.1 公开接口（不鉴权，白名单 3 项）

| 接口 | 说明 |
|------|------|
| `GET /health` | 健康检查（根路径，不在 `/api/v1` 下） |
| `POST /api/v1/auth/login` | 登录（内部校验验证码、用户名、密码） |
| `GET /api/v1/captcha` | 获取图形验证码 |

### 6.2 仅需认证（登录用户均可，不要求权限码）

| 接口 | 说明 |
|------|------|
| `GET /api/v1/users/me` | 返回当前用户增强信息（见第 7 章） |
| `POST /api/v1/captcha` | 校验验证码；PRD 白名单未公开该 POST，按仅认证处理；登录流程不依赖前端调用该接口 |

### 6.3 受保护接口逐接口映射（以当前 `api.py` 实际路由为准）

#### 6.3.1 user 模块（前缀 `/api/v1/users`）

| 方法 | 路径 | 权限码 | 备注 |
|------|------|--------|------|
| POST | `/api/v1/users` | `user:create` | 创建用户 |
| GET | `/api/v1/users/search` | `user:read` | 分页搜索（注册在 `/{user_id}` 之前） |
| GET | `/api/v1/users/me` | 仅认证 | 见 6.2 |
| GET | `/api/v1/users/{user_id}` | `user:read` | 用户详情（含角色） |
| GET | `/api/v1/users` | `user:read` | 用户列表 |
| PUT | `/api/v1/users/{user_id}/roles` | `user:assign_roles` | 分配角色 |
| GET | `/api/v1/users/{user_id}/roles` | `user:read` | 查看用户角色 |
| DELETE | `/api/v1/users/{user_id}` | `user:delete` | 删除用户 |

> `user:update` 权限码在清单中保留，但当前后端没有 `PUT /api/v1/users/{user_id}` 路由；不在本期新增接口，映射表不虚构路由。

#### 6.3.2 role 模块（前缀 `/api/v1/roles`）

| 方法 | 路径 | 权限码 | 备注 |
|------|------|--------|------|
| GET | `/api/v1/roles/search` | `role:read` | 分页搜索 |
| POST | `/api/v1/roles` | `role:create` | 创建角色 |
| GET | `/api/v1/roles/{role_id}` | `role:read` | 角色详情 |
| GET | `/api/v1/roles/` | `role:read` | 角色全量列表 |
| PUT | `/api/v1/roles/{role_id}` | `role:update` | 更新角色 |
| DELETE | `/api/v1/roles/{role_id}` | `role:delete` | 删除角色 |
| PUT | `/api/v1/roles/{role_id}/permissions` | `role:assign_permissions` | 分配权限 |

> PRD 9.2 基线里的 `GET /roles/{id}/permissions` 当前无独立路由（角色详情/PUT 响应含权限），不新增路由。

#### 6.3.3 permission 模块（前缀 `/api/v1/permissions`）

| 方法 | 路径 | 权限码 | 备注 |
|------|------|--------|------|
| GET | `/api/v1/permissions/search` | `permission:read` | 分页搜索 |
| GET | `/api/v1/permissions/{permission_id}` | `permission:read` | 权限详情 |
| GET | `/api/v1/permissions/` | `permission:read` | 权限全量列表 |
| POST | `/api/v1/permissions` | `permission:create` | 创建权限 |
| PUT | `/api/v1/permissions/{permission_id}` | `permission:update` | 更新权限 |
| DELETE | `/api/v1/permissions/{permission_id}` | `permission:delete` | 删除权限 |

#### 6.3.4 provider 模块（前缀 `/api/v1/providers`）

| 方法 | 路径 | 权限码 | 备注 |
|------|------|--------|------|
| POST | `/api/v1/providers` | `provider:create` | 创建供应商 |
| GET | `/api/v1/providers` | `provider:read` | 供应商列表 |
| GET | `/api/v1/providers/{provider_id}` | `provider:read` | 供应商详情 |
| PUT | `/api/v1/providers/{provider_id}` | `provider:update` | 更新供应商 |
| DELETE | `/api/v1/providers/{provider_id}` | `provider:delete` | 删除供应商 |
| POST | `/api/v1/providers/{provider_id}/test` | `provider:test` | 测试连接 |

#### 6.3.5 model 模块（前缀 `/api/v1/models`）

| 方法 | 路径 | 权限码 | 备注 |
|------|------|--------|------|
| POST | `/api/v1/models` | `model:create` | 添加模型 |
| GET | `/api/v1/models` | `model:read` | 模型列表（支持 `provider_id` 筛选） |
| GET | `/api/v1/models/{model_id}` | `model:read` | 模型详情 |
| PUT | `/api/v1/models/{model_id}` | `model:update` | 更新模型 |
| DELETE | `/api/v1/models/{model_id}` | `model:delete` | 删除模型 |

> PRD 9.2 基线 `POST /models/{id}/test` 当前后端未实现；`model:test` 权限码保留。前端 `/models/:id/test` 页面在接口补齐前仅可展示本地提示，不得绕过权限。

#### 6.3.6 prompt 模块（前缀 `/api/v1/prompts`）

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

> 实际回滚路径为 `/{prompt_id}/rollback`，与 PRD 9.2 示例 `/versions/{vid}/rollback` 不同；按实际路由声明。

#### 6.3.7 knowledge 模块（前缀 `/api/v1/knowledge-bases`）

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
| GET | `/api/v1/knowledge-bases/{kb_id}/segments` | `knowledge:read` | 知识库分段列表 |
| PUT | `/api/v1/knowledge-bases/{kb_id}/segments/{seg_id}` | `knowledge:update` | 编辑分段 |
| DELETE | `/api/v1/knowledge-bases/{kb_id}/segments/{seg_id}` | `knowledge:delete` | 删除分段 |
| POST | `/api/v1/knowledge-bases/{kb_id}/retrieval-test` | `knowledge:test` | 检索测试 |

#### 6.3.8 tool 模块（前缀 `/api/v1/tools`）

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

#### 6.3.9 agent 模块（前缀 `/api/v1/agents`）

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

> PRD 9.2 基线 `POST /agents/{id}/test` 当前后端未实现；`agent:test` 权限码保留。实际回滚路径为 `/{agent_id}/rollback`。

### 6.4 PRD 基线与实际路由差异清单

| PRD 9.2 基线 | 实际代码 | 处理 |
|--------------|----------|------|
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

## 7. `/users/me` 增强与前端菜单联动

### 7.1 `GET /api/v1/users/me` 响应字段

| 字段 | 类型 | 说明 |
|------|------|------|
| `id` | int | 用户 id |
| `username` | string | 用户名 |
| `email` | string | 邮箱 |
| `is_active` | bool | 是否启用 |
| `is_superuser` | bool | 是否超级管理员（V2 新增） |
| `roles` | array | 角色列表，每项含 `id`、`code`、`name`、`description`（V2 新增） |
| `permissions` | string[] | 当前用户所有角色权限码并集、去重并按字典序排序（V2 新增） |

- 响应 schema 使用独立类型（例如 `UserMeRead`，具体命名由实施确定并在前后端类型中保持一致），不破坏其他接口的 `UserRead`。
- 不返回 `hashed_password`、`last_login` 等非必要字段。
- 仅依赖 `get_current_user`，不要求额外权限码。
- 查询需确保 `user.roles` 与 `role.permissions` 已加载（`lazy="selectin"`）。

### 7.2 前端登录态与菜单过滤

| 环节 | 约定 |
|------|------|
| 登录成功 | 保存 `access_token` 后调用 `/users/me`，将 `is_superuser`、`roles`、`permissions` 存入全局用户状态（同时写入 `localStorage` 的 `user` 缓存，供刷新首屏使用；刷新后重新拉取校正） |
| 判断语义 | `hasPermission(code) = is_superuser === true || permissions.includes(code)` |
| 菜单映射 | 与 `ui-design-plan.md` 4.2 节一致：`/agents`→`agent:read`、`/models`→`model:read`、`/prompts`→`prompt:read`、`/knowledge`→`knowledge:read`、`/tools`→`tool:read`、`/system/users`→`user:read`、`/system/roles`→`role:read`、`/system/permissions`→`permission:read`；无权限码菜单项（工作台、对话日志、数据统计、API 密钥、审计日志、告警规则、系统配置）维持显示 |
| 分组隐藏 | 系统管理分组下所有带权限码子项均不可见且无维持显示的占位项时，隐藏分组标题；当前 operator 仍可见 4 个占位入口，故分组保留 |
| 直接访问 | 页面渲染前检查 `hasPermission(read 权限码)`，无权限显示统一无权限占位，不发起列表请求；后端仍为最终判定 |
| 请求失败 | `/users/me` 返回 401 → 走统一清 token 跳转；其他失败 → Toast 提示并降级为仅显示无权限码菜单 |
| 退出登录 | 清除 `access_token` 与 `user` 缓存，跳转 `/login` |
| 403 处理 | 接口返回 HTTP 403 → 展示“无权限执行此操作”提示，不清 token、不跳转 |

### 7.3 验收矩阵（角色 × 行为）

| 角色 | 菜单可见性 | 读取接口 | 写入接口 | 预期状态码 |
|------|-----------|----------|----------|-----------|
| 未登录 | 仅登录页 | 任意受保护接口 | 任意 | 401 |
| `is_superuser=true` | 全部 | 全部 | 全部 | 200 |
| admin | 全部 | 全部 | 全部 | 200 |
| operator | 业务 5 模块 + 无权限码菜单；隐藏用户/角色/权限管理 | 业务模块 200；user/role/permission 读 → 403 | 业务模块写 200（凭动态状态） | 403（系统模块） |
| viewer | 全部只读菜单可见 | 9 个模块 GET → 200 | 任意写 → 403 | 403（写操作） |
| 禁用账号（token 未过期） | 下次请求即失效 | 任意受保护接口 | 任意 | 401 |

## 8. 任务分解（Tasks）

### Task 1: 统一认证/授权错误契约

**Files:**
- Modify: `src/core/exceptions.py`（`BizException` 增加 `http_status` 可选参数；`biz_exception_handler` 按 `exc.http_status or 200` 返回状态码）
- Modify: `src/core/deps.py`（`oauth2_scheme` / `get_current_user` 认证失败统一抛 401）
- Modify: `src/utils/jwt_utils.py`（按需将 `OAuth2PasswordBearer` 调整为 `auto_error=False`，或由 `deps` 侧处理）
- Test: `test/`（新增 401 响应状态码与 body 字段断言）

**Interfaces:**
- Consumes: 现有 `BizException(code: int = 400, message: str = "业务异常")`、`get_current_user`、`register_exception_handlers`
- Produces:
  - `BizException(code: int, message: str, http_status: int | None = None)`
  - `get_current_user(token: str | None = Depends(oauth2_scheme), db: AsyncSession = Depends(get_db)) -> User`：失败统一抛 `BizException(code=401, message="未登录或 token 已过期", http_status=401)`
  - HTTP 401/403 响应 body 固定为 `{"code": <状态码>, "message": <固定文案>, "data": null}`

- [ ] **Step 1: 扩展异常契约**

为 `BizException` 增加 `http_status`；处理器在 `http_status` 为空时维持 HTTP 200，否则使用指定状态码；业务 code 与 HTTP 状态码均可被 body 读取。

- [ ] **Step 2: 统一认证失败响应**

将 `get_current_user` 的“token 缺失/解析失败/用户不存在/账号禁用”四条路径统一为 HTTP 401 与固定 message；不再打印明文 token。

- [ ] **Step 3: 验证**

不带 token、带伪造 token、带过期 token、带禁用用户 token 访问任一受保护接口，均返回 HTTP 401 且 body 严格等于约定结构；`POST /auth/login` 的错误仍为 HTTP 200 + 业务 code 10002/10003/10004；既有 `pytest` 用例全部通过。

- [ ] **Step 4: 提交**

提交 `src/core/`、`src/utils/` 及新增测试，提交信息由用户指定。

### Task 2: 实现 `require_permission` 依赖工厂

**Files:**
- Modify: `src/core/deps.py`（新增 `require_permission`）
- Test: `test/`（覆盖超管放行、普通角色命中、权限缺失 403、多角色权限并集）

**Interfaces:**
- Consumes: Task 1 的 `get_current_user`、`BizException(..., http_status=403)`；`User.roles`、`Role.permissions` 的 `selectin` 加载
- Produces: `require_permission(permission_code: str)` → `Callable[..., Awaitable[User]]` 形式的 FastAPI 依赖

- [ ] **Step 1: 编写依赖工厂**

按第 2.3 节实现：先取 `current_user`；`is_superuser` 直接返回；否则收集 `roles[*].permissions[*].code` 形成集合判断；不在集合抛 403。

- [ ] **Step 2: 验证**

- 超级管理员（无角色绑定场景）访问任意声明权限的接口 → 200。
- admin 访问全部 48 权限码对应接口 → 200。
- operator 访问 provider 接口 → 200；访问 `/users`、`/roles`、`/permissions` → HTTP 403 且 body 符合约定。
- viewer 访问任意 GET 接口 → 200；访问任意写接口 → HTTP 403。
- 同一用户多角色存在重复权限码时校验结果不受影响。

- [ ] **Step 3: 提交**

提交 `src/core/deps.py` 与测试，提交信息由用户指定。

### Task 3: 逐模块接口声明权限码

**Files:**
- Modify: `src/modules/auth/api.py`（确认登录保持公开）
- Modify: `src/modules/captcha/api.py`（GET 公开；POST 仅认证）
- Modify: `src/modules/user/api.py`（`/me` 仅认证；其余按 6.3.1 声明）
- Modify: `src/modules/role/api.py`、`src/modules/permission/api.py`
- Modify: `src/modules/provider/api.py`、`src/modules/model/api.py`
- Modify: `src/modules/prompt/api.py`、`src/modules/knowledge/api.py`
- Modify: `src/modules/tool/api.py`、`src/modules/agent/api.py`

**Interfaces:**
- Consumes: Task 2 的 `require_permission(permission_code: str)`
- Produces: 每个受保护路由函数具备 `current_user: User = Depends(require_permission("<code>"))` 或仅认证的 `Depends(get_current_user)` 参数；完整映射与第 6.3 节一致

- [ ] **Step 1: 按映射表逐接口接入**

从第 6.3.1 至 6.3.9 逐表核对，每个路由声明且仅声明一个主权限码；顺序敏感的静态路径（`/search`、`/me`）保持在 `/{id}` 之前。

- [ ] **Step 2: 验证覆盖度**

逐一列出所有受保护路由（共 72 条）与所声明权限码，确认：无遗漏路由、无重复声明、无接口仍“裸奔”；`GET /health`、`POST /auth/login`、`GET /captcha` 无认证依赖。

- [ ] **Step 3: 回归**

以未登录方式遍历所有受保护路由，均返回 401；以 viewer 与 operator 账号按第 7.3 节矩阵抽检读写请求状态码；运行 `pytest` 既有用例通过。

- [ ] **Step 4: 提交**

按模块分批或合并提交，提交信息由用户指定。

### Task 4: 重构 `init_data.py` 种子数据与存量迁移

**Files:**
- Modify: `init_data.py`（`ROLE_DEFS`、`PERM_DEFS`、`seed_auth` 及绑定逻辑）
- Create: `docs/design/plans/rbac-plan.md` 第 5 章（已完成初稿）
- Review: `bootstrap_db.py`、`start.bat` 对 `init_data.py` 的调用

**Interfaces:**
- Consumes: 第 3.2 节 48 个权限码（code/name/description）、第 3.3 节绑定清单、现有 `Permission`/`Role`/`User`/`user_roles`/`role_permissions`
- Produces: 幂等的权限/角色/绑定/管理员账号种子；存量库升级路径说明

- [ ] **Step 1: 写入新权限码清单**

将 `PERM_DEFS` 替换为 48 个新权限码，名称与描述取自第 3.2 节；删除通配符与 `list` 旧编码。

- [ ] **Step 2: 写入角色与绑定**

`ROLE_DEFS` 为 admin/operator/viewer；按第 3.3 节绑定：admin 48、operator 34、viewer 9；`admin` 账号 `is_superuser=true` 并绑定 admin 角色。

- [ ] **Step 3: 改写幂等逻辑**

不再以 `User` 表非空作为 `seed_auth` 整体开关；按 code/username 逐项 upsert；清理旧内置权限码及绑定；保留自定义角色/权限与业务演示数据种子行为。

- [ ] **Step 4: 验证**

- 空库执行后统计：权限码 48、角色 3、admin 绑定 48、operator 绑定 34、viewer 绑定 9、admin 账号 `is_superuser=true`。
- 重复执行两次后行数不增加。
- 模拟旧种子库（含 `user:list`、`agent:*` 等）：执行后旧码及绑定被清理，新码与新绑定正确，自定义权限码保留。

- [ ] **Step 5: 提交**

提交 `init_data.py`，提交信息由用户指定。

### Task 5: 增强 `GET /users/me` 并接入前端菜单联动

**Files:**
- Modify: `src/modules/user/schema.py`（新增 `UserMeRead` 或等价响应 schema）
- Modify: `src/modules/user/api.py`（`/users/me` 返回增强字段）
- Modify: `app/src/services/types/*`、`app/src/services/auth.ts`、`app/src/services/api/auth.ts`、`app/src/services/api/client.ts`
- Modify: `app/src/layouts/DashboardLayout.tsx`、`app/src/components/AuthGuard.tsx` 及相关 hooks
- Test: 后端新增 `/users/me` 字段断言；前端无测试运行器则按手工验收

**Interfaces:**
- Consumes: 第 7.1 节字段清单、第 7.2 节判断语义与菜单映射
- Produces: `/users/me` 返回 `is_superuser`、`roles`、`permissions`；前端 `hasPermission(code)` 与按权限过滤后的侧边栏菜单；403 统一提示

- [ ] **Step 1: 后端增强 `/users/me`**

按第 7.1 节返回字段；权限码并集去重排序；仅认证不要求权限码。

- [ ] **Step 2: 前端拉取与保存**

登录成功后调用 `/users/me` 保存 `is_superuser`/`roles`/`permissions`；刷新页面重新拉取；退出清除。

- [ ] **Step 3: 菜单过滤与 403 处理**

按 `ui-design-plan.md` 4.2/4.3 节映射过滤菜单；403 在 `client.ts` 中作为无权限错误展示提示且不清 token；直接访问无权限路由显示无权限占位。

- [ ] **Step 4: 验证**

四个角色登录验证菜单显隐与第 7.3 节矩阵一致；operator 访问 `/system/users` 显示无权限占位；viewer 触发写接口显示“无权限执行此操作”；后端 `pytest` 通过、前端 `npm run lint` 与 `npm run build` 通过。

- [ ] **Step 5: 提交**

提交前后端改动，提交信息由用户指定。

### Task 6: RBAC 全量回归与验收

**Files:**
- Review: `docs/design/plans/rbac-plan.md`
- Review: 各模块 `api.py`、`init_data.py`、`/users/me`、`DashboardLayout.tsx`

**Interfaces:**
- Consumes: PRD 第 10 章验收标准
- Produces: 验收记录与问题清单

- [ ] **Step 1: 认证验收（PRD 10.1）**

逐条验证：未带 token → 401；过期/伪造 token → 401；禁用账号 → 401；三个公开接口无 token 可访问；前端收到 401 清 token 并跳 `/login`。

- [ ] **Step 2: 授权验收（PRD 10.2）**

逐条验证：superadmin 任意接口；admin 全部接口；operator 业务接口 200、系统接口 403；viewer GET 200、写操作 403；403 body 符合约定。

- [ ] **Step 3: 种子与前端验收（PRD 10.3、10.4）**

执行 `init_data.py` 验证数量；登录后获取 `/users/me` 权限码；侧边栏按角色显隐；超管全部可见。

- [ ] **Step 4: 回归（PRD 10.5）**

原有登录、验证码、用户/角色/权限 CRUD、各业务模块基本功能（增删改查、发布、回滚、上传、测试）不回归；`pytest`、`npm run lint`、`npm run build` 通过。

- [ ] **Step 5: 评审与提交**

执行项目级双智能体审核；通过后提交并推送（提交信息由用户指定）。

## 9. 验收标准

- [ ] 48 个权限码、3 个角色、绑定数量（48/34/9）、1 个超级管理员账号全部与第 3 章一致。
- [ ] 所有受保护接口（72 条）均有且仅有一个明确权限码或明确“仅认证”标记；公开白名单仅 3 项。
- [ ] 401/403 返回标准 HTTP 状态码且 body 结构严格符合第 4.1 节。
- [ ] 超级管理员无条件放行；operator 访问 user/role/permission 接口返回 403；viewer 写操作返回 403。
- [ ] `/users/me` 返回 `is_superuser`、`roles`、`permissions`；前端菜单按权限码正确显隐。
- [ ] `init_data.py` 空库与存量库均幂等、可重复执行，旧内置权限码清理且不误删自定义数据。
- [ ] 无实现代码写入本计划书。
