# 辰光Agent平台 — 项目需求说明书 V2（PRD）

> 文档版本：V2.0
> 编写日期：2026-12-17
> 文档状态：待评审
> 关联文档：`docs/PROJECT_SPEC.md`（V1，项目说明书）

---

## 1. 文档说明

### 1.1 目的

本文档是辰光Agent平台 **V2 阶段的需求说明书（PRD）**，聚焦本轮新增的 **RBAC（基于角色的访问控制）** 能力，并预留 **智能助手** 作为后续迭代方向。

V1（`docs/PROJECT_SPEC.md`）已完成认证、用户/角色/权限 CRUD 及业务模块，全部功能测试通过。本轮的核心是把 **「授权」这一缺口补齐**，让平台从"能登录、能管理"升级为"谁能做什么都有据可依、有界可守"。

### 1.2 读者

- 后端开发：据此实现授权机制、接口保护、种子数据。
- 前端开发：据此实现登录态权限联动。
- 测试：据此编写验收用例。
- 项目负责人：据此确认范围与验收口径。

### 1.3 术语

| 术语 | 说明 |
|------|------|
| 认证（Authentication） | 确认"你是谁"——登录、签发/校验 JWT。 |
| 授权（Authorization） | 确认"你能做什么"——判断用户是否有操作某资源的权限。 |
| 权限码（Permission Code） | 形如 `模块:操作` 的字符串，如 `agent:delete`，代表一个最小可授权操作。 |
| 角色（Role） | 权限码的集合，作为用户的授权载体（用户 → 角色 → 权限）。 |
| 超级管理员 | 通过 `is_superuser=true` 标记的账号，无条件放行，不参与权限码判断。 |

---

## 2. 背景与目标

### 2.1 背景

平台当前已具备完整的 RBAC **数据模型**（用户/角色/权限三表 + 两张关联表）和 **认证能力**（验证码登录 + JWT），但缺少**授权执行层**：系统"知道"用户属于哪些角色、角色有哪些权限，却从未在任何接口上"用"这些信息做判断。

### 2.2 本次目标

新增 **RBAC 模块**，落地两个用例：

1. **认证用例**：登录，并将认证保护落地到所有受保护接口。
2. **授权用例**：判断"某用户是否有操作某资源的权限"，并据此放行/拒绝。

同时将 **智能助手** 列为后续迭代（本期仅占位，不实现）。

---

## 3. 现状分析（关键发现）

> 本节结论来自对现有代码的实际核查，是需求与实现方案的事实依据。

| # | 现状 | 结论 |
|---|------|------|
| 1 | RBAC 数据模型已实现（`users`/`roles`/`permissions`/`user_roles`/`role_permissions`，含 `is_superuser` 字段） | ✅ 可复用，无需改动表结构 |
| 2 | 认证已实现：`POST /auth/login` 走「验证码 → 用户名/密码 → 签发 JWT（30 分钟）」 | ✅ 可复用 |
| 3 | **授权完全缺失**：全后端没有任何权限校验逻辑，`is_superuser` 字段定义后从未被使用，`get_current_user` 只解析 token、返回用户对象 | ❌ 本轮核心缺口 |
| 4 | **接口大面积"裸奔"**：绝大多数业务接口未挂 `Depends(get_current_user)`，不带 token 也能直接调用（仅 `/users/me` 与知识库 1 个接口挂了认证） | ❌ 授权的前提是"先知道你是谁"，必须一并补上 |
| 5 | 种子数据（`init_data.py`）为半成品：仅 `admin`/`operator` 两角色；权限码命名混用（`user:list` 用 list、业务模块用 `agent:*` 通配符）；`operator` 角色仅绑定了 3 个只读权限（疑似配置错误） | ❌ 需统一重构 |
| 6 | 认证/授权错误码与前端不一致：后端 `BizException` 统一返回 **HTTP 200 + body code**，而前端 `client.ts` 依赖 **HTTP 401** 才触发"清除 token 并跳转登录"；当前后端从不返回 HTTP 401，导致前端 401 跳转逻辑实际不生效 | ❌ 需在错误约定上对齐 |

---

## 4. 需求范围

### 4.1 本期范围（V2 必做）

| 编号 | 需求 | 说明 |
|------|------|------|
| R1 | 认证落地 | 所有受保护接口强制登录校验，未登录返回 401 |
| R2 | 授权机制 | 功能级（操作级）权限校验：权限码 → 接口 → 角色 → 用户 的校验链 |
| R3 | 权限码体系 | 统一 `模块:操作` 命名，废弃通配符，形成完整权限码清单 |
| R4 | 角色与种子数据 | 预设 4 档角色，重构 `init_data.py`，装好即用 |
| R5 | 错误与响应约定 | 未认证 HTTP 401、未授权 HTTP 403，与前端联动逻辑对齐 |
| R6 | 前端联动（菜单级） | 登录后返回用户权限码，前端据此隐藏无权限的菜单入口 |

### 4.2 后续范围（本期不实现）

| 编号 | 需求 | 说明 |
|------|------|------|
| F1 | 智能助手 | 企业内智能问答/助手，见第 6 章占位 |
| F2 | 前端按钮级权限 | 每个按钮按权限显隐，粒度最细，维护成本高，第二期再做 |
| F3 | 数据级（行级）权限 | 如"只能操作自己创建的数据"，本期明确为非目标 |

---

## 5. 需求详述 —— RBAC

### 5.1 用例一：认证（登录 + 接口保护）

**5.1.1 登录（已有，保持）**

- `POST /api/v1/auth/login`：验证码校验 → 用户名/密码校验（bcrypt）→ 签发 JWT（HS256，30 分钟，payload 含 `sub`/`username`/`email`）。
- `GET /api/v1/captcha`：获取图形验证码（Redis 存储，5 分钟过期）。
- 保持现有实现不变，仅作为授权的前置条件存在。

**5.1.2 接口保护（本轮新增）**

- 所有**受保护接口**必须挂 `Depends(get_current_user)`，未携带 token、token 无效/过期、账号被禁用时返回 **HTTP 401**（见 5.5）。
- **公开接口白名单**（不鉴权）：
  - `GET /health`（健康检查）
  - `POST /api/v1/auth/login`（登录）
  - `GET /api/v1/captcha`（验证码）
  - 其余全部接口一律受保护。

### 5.2 用例二：授权（功能级权限控制）

**5.2.1 定义**

- 授权粒度：**功能级/操作级**——判断"当前用户能否执行此操作/调用此接口"，不判断"能否操作某一条具体数据"。
- 授权模型：标准 RBAC。用户通过角色间接获得权限码，接口声明所需权限码，校验链为：

```
用户 → 角色（多对多）→ 权限码（多对多）→ 匹配接口所需权限码
```

**5.2.2 校验规则（优先级从上到下）**

1. `is_superuser=true` → 直接放行，不查权限码。
2. 收集用户所有角色下的权限码集合。
3. 接口声明的权限码 ∈ 集合 → 放行；否则返回 **HTTP 403**。

**5.2.3 技术落点（实现约定）**

- 在 `src/core/deps.py` 新增依赖工厂 `require_permission("agent:delete")`，返回一个 FastAPI 依赖，接口通过 `Depends(require_permission("agent:delete"))` 声明所需权限。
- 依赖内部先复用 `get_current_user` 完成认证，再做权限码匹配。
- 权限码以**字符串字面量**声明在接口上（可读、可 grep、可审计），不依赖运行时配置表。

### 5.3 权限码体系

**5.3.1 命名规范**

- 格式：`模块:操作`，全小写，模块取后端业务模块名，操作取标准四件套 + 特例动作。
- **标准操作**：`create`（增）、`read`（查）、`update`（改）、`delete`（删）。
- **特例动作**（仅少数模块，语义无法归入 CRUD 时使用）：`assign_*`（分配，如 `assign_roles` / `assign_permissions`）、`publish`（发布）、`test`（测试）、`upload`（上传）、`rollback`（回滚）。
- **废弃**现有 `模块:*` 通配符（无法表达"只读"），以及 `user:list` 式的 `list`（统一为 `read`）。

**5.3.2 完整权限码清单**（共 48 个，详见第 7 章）

**5.3.3 映射规则（接口 → 权限码）**

| HTTP 方法 + 路径特征 | 对应权限码 |
|----------------------|-----------|
| `POST /模块` | `模块:create` |
| `GET /模块`、`GET /模块/{id}` | `模块:read` |
| `PUT /模块/{id}` | `模块:update` |
| `DELETE /模块/{id}` | `模块:delete` |
| 特例接口（如 `/users/{id}/roles`、`/agents/{id}/publish`） | 按第 9 章映射表单独声明 |

### 5.4 角色与种子数据

**5.4.1 预设角色（4 档）**

| 角色 | 表达方式 | 定位 | 权限范围 |
|------|---------|------|---------|
| 超级管理员 | `is_superuser=true`（账号属性） | 系统所有者 | 无条件放行，不参与权限码 |
| `admin` 管理员 | 角色 | 日常管理 | 全部 48 个权限码 |
| `operator` 运营 | 角色 | 管业务、不管系统 | provider/model/prompt/knowledge/tool/agent 全权限（34 个），无 user/role/permission |
| `viewer` 只读 | 角色 | 看数据、不改动 | 所有模块仅 `read`（9 个） |

**5.4.2 种子数据重构（`init_data.py`）**

- 权限码：按第 7 章完整清单写入（48 个）。
- 角色：`admin`、`operator`、`viewer` 三个角色（超级管理员由账号 `is_superuser` 表达，不建为角色）。
- 角色绑定：`admin` 绑全部权限码；`operator` 绑 34 个业务权限码；`viewer` 绑 9 个 `read` 权限码。
- 账号：保留 `admin / 123456`（`is_superuser=true`）。
- 修正现有 `operator` 只绑 3 个只读权限的错误配置。

### 5.5 错误与响应约定

| 场景 | HTTP 状态码 | body |
|------|-----------|------|
| 未登录 / token 无效或过期 / 账号禁用 | **401** | `{"code": 401, "message": "未登录或 token 已过期", "data": null}` |
| 已登录但无权限 | **403** | `{"code": 403, "message": "无权限执行此操作", "data": null}` |
| 业务异常（其他） | 200 | `{"code": <业务码>, "message": "...", "data": null}`（保持现状） |

- 认证/授权错误改为返回**标准 HTTP 状态码**（而非 body code），与前端 `client.ts` 的 `res.status === 401` 跳转逻辑对齐。
- 实现方式：认证/授权错误抛出 `HTTPException`（或让 `BizException` 支持指定 HTTP 状态码），不再走统一的 HTTP 200 包装。

### 5.6 前端联动（菜单级）

- 增强 `GET /api/v1/users/me`：返回当前用户的 `is_superuser` 标记、角色列表，以及扁平化权限码列表（`permissions: string[]`）。前端登录成功后调用该接口获取权限码。
- 前端 `DashboardLayout` 侧边栏菜单（`menuItems` + `systemMenuItems`）按权限码过滤：无对应 `read` 权限的菜单项隐藏；超级管理员显示全部。
- 过滤范围仅覆盖有后端权限码的模块（Agent/模型/Prompt/知识库/工具，以及系统管理下的用户/角色/权限）；对话日志、数据统计、API密钥、审计日志、告警规则、系统配置等**无后端模块的菜单**本期维持现状，另行决策（见第 12 章）。
- 后端拦截仍是硬约束：前端隐藏仅为体验优化，不替代后端校验。
- **本期不做**按钮级显隐（F2）。

---

## 6. 智能助手（roadmap 占位）

> 状态：**后续迭代，本期不实现、不设计细节。**

- 定位（中性描述，待后续细化）：面向平台用户的企业内智能问答/助手能力，预期与现有 Agent、知识库（RAG）、模型能力复用同一套基础能力。
- 本期仅在 PRD 中占位，待立项后单独走需求对齐与设计流程，届时产出独立的需求/设计文档。

---

## 7. 权限码清单（完整，共 48 个）

| 模块 | 权限码 | 说明 |
|------|--------|------|
| user | `user:create` / `user:read` / `user:update` / `user:delete` | 用户 CRUD |
| user | `user:assign_roles` | 给用户分配角色 |
| role | `role:create` / `role:read` / `role:update` / `role:delete` | 角色 CRUD |
| role | `role:assign_permissions` | 给角色分配权限 |
| permission | `permission:create` / `permission:read` / `permission:update` / `permission:delete` | 权限 CRUD |
| provider | `provider:create` / `provider:read` / `provider:update` / `provider:delete` / `provider:test` | 供应商管理 + 连接测试 |
| model | `model:create` / `model:read` / `model:update` / `model:delete` / `model:test` | 模型管理 + 连通测试 |
| prompt | `prompt:create` / `prompt:read` / `prompt:update` / `prompt:delete` / `prompt:publish` / `prompt:rollback` | Prompt 管理 + 发布 + 版本回滚 |
| knowledge | `knowledge:create` / `knowledge:read` / `knowledge:update` / `knowledge:delete` / `knowledge:upload` / `knowledge:test` | 知识库管理 + 文档上传 + 检索测试 |
| tool | `tool:create` / `tool:read` / `tool:update` / `tool:delete` / `tool:test` | 工具管理 + 测试 |
| agent | `agent:create` / `agent:read` / `agent:update` / `agent:delete` / `agent:publish` / `agent:test` / `agent:rollback` | Agent 管理 + 发布/测试/回滚 |

---

## 8. 角色-权限矩阵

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

---

## 9. 接口授权映射表

### 9.1 公开接口（不鉴权）

| 接口 | 说明 |
|------|------|
| `GET /health` | 健康检查 |
| `POST /api/v1/auth/login` | 登录 |
| `GET /api/v1/captcha` | 获取验证码 |

### 9.2 受保护接口（按规则映射，特例单独列出）

常规 CRUD 按 5.3.3 规则映射，特例接口如下：

| 接口 | 所需权限码 |
|------|-----------|
| `PUT /api/v1/users/{id}/roles` | `user:assign_roles` |
| `GET /api/v1/users/{id}/roles` | `user:read` |
| `GET /api/v1/users/me` | 仅需认证（登录用户均可）；返回增强信息，见 5.6 |
| `PUT /api/v1/roles/{id}/permissions` | `role:assign_permissions` |
| `GET /api/v1/roles/{id}/permissions` | `role:read` |
| `POST /api/v1/providers/{id}/test`（如有） | `provider:test` |
| `POST /api/v1/models/{id}/test`（如有） | `model:test` |
| `POST /api/v1/agents/{id}/publish` | `agent:publish` |
| `POST /api/v1/agents/{id}/test` | `agent:test` |
| `POST /api/v1/agents/{id}/versions/{vid}/rollback` | `agent:rollback` |
| `POST /api/v1/prompts/{id}/publish` | `prompt:publish` |
| `POST /api/v1/prompts/{id}/versions/{vid}/rollback` | `prompt:rollback` |
| `POST /api/v1/knowledge-bases/{id}/documents`（上传） | `knowledge:upload` |
| `POST /api/v1/knowledge-bases/{id}/retrieval-test` | `knowledge:test` |
| `POST /api/v1/tools/{id}/test` | `tool:test` |

> 实现时以各模块 `api.py` 实际路由为准，逐接口声明权限码；上表为需求基线，验收以「每个受保护接口均有且仅有一个明确权限码」为标准。

---

## 10. 验收标准（AC）

### 10.1 认证

- [ ] 所有受保护接口，未带 token 访问返回 **HTTP 401**。
- [ ] token 过期/伪造、账号禁用访问返回 **HTTP 401**。
- [ ] 公开接口（`/health`、`/auth/login`、`/captcha`）无需 token 可正常访问。
- [ ] 前端收到 HTTP 401 后自动清除 token 并跳转 `/login`（当前该链路已能打通）。

### 10.2 授权

- [ ] `superadmin` 可访问任意受保护接口。
- [ ] `admin` 可访问全部接口。
- [ ] `operator` 可访问 provider/model/prompt/knowledge/tool/agent 接口，访问 user/role/permission 接口返回 **HTTP 403**。
- [ ] `viewer` 对所有模块仅可读（GET），任何写操作返回 **HTTP 403**。
- [ ] 无对应权限码的接口调用，返回 **HTTP 403** 且 body 符合 5.5 约定。

### 10.3 种子数据

- [ ] `init_data.py` 执行后生成 48 个权限码、3 个角色（admin/operator/viewer）、1 个超级管理员账号。
- [ ] `operator` 正确绑定 34 个业务权限码；`viewer` 绑定 9 个 `read` 权限码。

### 10.4 前端联动

- [ ] 登录后前端能获取当前用户权限码列表。
- [ ] 侧边栏菜单按权限码正确显隐；超级管理员可见全部菜单。

### 10.5 回归

- [ ] 原有登录、验证码、用户/角色/权限 CRUD、业务模块功能不回归。

---

## 11. 非目标 / 范围外

- 数据级（行级）权限控制（如"只能操作自己创建的数据"）。
- 前端按钮级权限显隐。
- JWT 刷新令牌（refresh token）、密码复杂度策略、登录失败锁定等认证增强。
- 智能助手（本期仅占位）。
- 审计日志、API Key、告警规则、系统配置等前端已有 UI 但后端未实现的系统管理模块。

---

## 12. 风险与约束

| 风险/约束 | 说明 | 应对 |
|-----------|------|------|
| 接口大面积改动 | 给全部接口加认证+授权，改动面广 | 分批按模块推进；每批跑回归 |
| 前端/后端错误码不一致 | 现有后端返回 HTTP 200 + body code，前端依赖 HTTP 401 | 5.5 已约定认证/授权走标准 HTTP 状态码 |
| 前端菜单含后端未实现模块 | 侧边栏含 `/conversations`、`/analytics`、`/system/api-keys` 等无后端模块的菜单 | 权限过滤仅覆盖已有后端模块；未实现模块菜单维持现状或统一隐藏，另行决策 |
| 种子数据破坏现有数据 | 重构 `init_data.py` 可能影响已初始化库 | 脚本幂等，仅空库时写入；存量库提供迁移说明 |
| 敏感信息脱敏 | `viewer` 可读 provider 的 `api_key` 等敏感字段 | 本期列为已知项，脱敏列入后续 |

---

## 13. 变更记录

| 日期 | 版本 | 变更内容 |
|------|------|---------|
| 2026-12-17 | V2.0 | 新增 RBAC（认证落地 + 功能级授权 + 权限码/角色种子数据），预留智能助手占位 |
