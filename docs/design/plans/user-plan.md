# 用户模块设计计划书（user-plan）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 文档版本：V1.0 ｜ 编写日期：2026-12-17 ｜ 状态：待评审
> 需求依据：`docs/prd/PROJECT_SPEC_V2.md`（V2.0）第 5.2、5.6、7、8、9.2、10 章
> 关联计划：`architecture-plan.md`、`rbac-plan.md`、`database-plan.md`、`ui-design-plan.md`、`role-plan.md`
> 文档性质：**设计计划书，不含实现代码**。

**Goal:** 设计用户管理模块（用户 CRUD、分配角色、查看用户角色、`/users/me` 增强）的架构、页面 UI 与数据模型，并按权限码 `user:*` 完成接口授权声明。

**Architecture:** 后端 `src/modules/user/` 五件套提供 `/api/v1/users` 下的 8 个路由：`/me` 仅认证，其余按 `user:read` / `user:create` / `user:delete` / `user:assign_roles` 授权；用户与角色通过 `user_roles` 多对多关联（`User.roles` 为 `selectin` 加载）。前端页面为系统管理下的 `Users.tsx`（`/system/users`）及个人中心 `Profile.tsx`；登录后调用 `/users/me` 获取 `is_superuser`、`roles`、`permissions` 作为菜单过滤依据。数据库复用 `users`、`user_roles`、`roles`，V2 无结构变更，仅种子数据写入 `admin` 超级管理员。

**Tech Stack:** FastAPI、SQLAlchemy 2.0 Async、Pydantic v2、bcrypt、React 19、Tailwind/shadcn。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`

## 全局约束（Global Constraints）

- 权限码：`user:create`、`user:read`、`user:update`（预留）、`user:delete`、`user:assign_roles`；共 5 个。
- 授权角色：`admin` 拥有全部 5 个；`operator` 无；`viewer` 仅 `user:read`。
- `GET /api/v1/users/me` 仅需认证，返回 `id/username/email/is_active/is_superuser/roles/permissions`（`rbac-plan.md` 7.1 节）。
- 创建/更新响应不得返回 `hashed_password`；密码以 bcrypt 哈希落库。
- 用户名、邮箱全局唯一；重复创建返回业务错误（HTTP 200 + body code），不得抛数据库原生异常。
- 删除用户保留现状：物理删除，关联表依赖外键级联（SQLite 需开启外键 PRAGMA，见 `database-plan.md` Review Focus）。
- 路由静态路径 `/me`、`/search` 必须位于 `/{user_id}` 之前。
- 前端仅 PC；用户管理菜单位于系统管理分组，按 `user:read` 显隐。
- 本计划书不含实现代码。

## Review Focus

- 自己删除自己：当前 `DELETE /users/{user_id}` 不校验目标是否为当前登录用户；删除自己会导致当前会话后续请求 401，且可能移除最后一个超级管理员。实施时应在 Service 层禁止删除当前用户/最后一个 `is_superuser=true` 账号并返回业务错误。
- 删除唯一管理员或清空自己的角色：`PUT /users/{id}/roles` 允许传空数组，会剥夺用户全部角色；若目标是最后一个超级管理员或唯一管理员，应拒绝。该约束需在 Service 层实现。
- `/users/me` 响应兼容：现有 `UserRead` 不含 `is_superuser`/`roles`/`permissions`，需新增独立响应 schema（如 `UserMeRead`）避免影响其他接口与前端旧类型。
- 权限码并集：多角色用户的 `permissions` 需去重并稳定排序；`roles` 为空时返回空数组而非 null。
- SQLite 外键未开启时删除用户不会清理 `user_roles`，残留关联行会导致后续权限判断异常；需在数据库连接启用外键。
- 账号禁用后：登录返回业务码 `10004`（HTTP 200）；已持有 token 访问任意受保护接口返回 HTTP 401（`get_current_user` 校验 `is_active`）。
- 用户列表/详情不返回密码哈希；创建用户时若用户名或邮箱重复，返回可读业务错误且不写入部分数据。
- 角色分配校验：`role_ids` 中存在无效 id 时应整批拒绝（当前 `len` 比对），不得部分写入。
- `user:update` 权限码在当前后端无对应路由；计划中保留权限码，不虚构 `PUT /users/{id}` 接口。
- 分页搜索字段为 `username`、`email`；关键词空串与 `null` 行为一致。

---

## 1. 模块概述

### 1.1 职责与边界

| 职责 | 说明 |
|------|------|
| 用户管理 | 创建用户、分页搜索、列表、详情（含角色）、删除 |
| 角色分配 | 给用户整体替换角色集合、查询用户角色列表 |
| 当前用户信息 | `GET /users/me` 返回身份与扁平权限码，供前端菜单过滤 |
| 账号状态 | `is_active` 控制启用/禁用；禁用账号无法登录、旧 token 失效（401）|

范围内：用户 CRUD 与角色绑定、`/users/me` 增强。范围外：用户资料修改接口（`user:update` 预留）、重置密码、头像管理、用户注册、行级数据权限。

### 1.2 涉及文件

| 路径 | 角色 |
|------|------|
| `src/modules/user/model.py` | `User`（`roles` 多对多 `selectin`） |
| `src/modules/user/schema.py` | `UserCreate`、`UserRead`、`UserWithRolesRead`、`UserAssignRoles`、新增 `UserMeRead`（名称实施时定） |
| `src/modules/user/repository.py` | `UserRepository`（`get_by_username`、`get_by_email`、`search_page`） |
| `src/modules/user/service.py` | `UserService`（创建校验、角色分配、删除） |
| `src/modules/user/api.py` | 8 个路由 |
| `app/src/pages/system/Users.tsx`、`app/src/pages/Profile.tsx` | 用户管理页、个人中心 |
| `docs/ui/v9_system.html`（用户视图） | 静态原型 |

## 2. 架构设计

### 2.1 后端分层

| 层 | 职责与约定 |
|----|-----------|
| `api.py` | 路由与依赖注入：`get_user_service(db)`；`/users/me` 依赖 `get_current_user`；其余依赖 `require_permission("<code>")` |
| `schema.py` | 请求/响应模型；`UserRead` 不含密码；`UserMeRead` 增加 `is_superuser`、`roles`、`permissions` |
| `service.py` | 业务规则：用户名/邮箱唯一性、角色 id 全量校验、权限并集计算、删除保护（V2 补充） |
| `repository.py` | 数据访问：按用户名/邮箱查询、分页搜索（`username`、`email`）、基础 CRUD |
| `model.py` | ORM 映射（不修改字段） |

### 2.2 接口清单与权限码映射

| 方法 | 路径 | 权限码 | 请求/响应要点 |
|------|------|--------|---------------|
| POST | `/api/v1/users` | `user:create` | 请求 `UserCreate{username,email,password}`；响应 `UserRead` |
| GET | `/api/v1/users/search` | `user:read` | 分页参数 `page/page_size/keyword`；响应 `PageResult<UserRead>` |
| GET | `/api/v1/users/me` | 仅认证 | 增强响应见 2.4 节 |
| GET | `/api/v1/users/{user_id}` | `user:read` | 响应 `UserWithRolesRead` |
| GET | `/api/v1/users` | `user:read` | 参数 `offset/limit`；响应 `list<UserRead>` |
| PUT | `/api/v1/users/{user_id}/roles` | `user:assign_roles` | 请求 `{role_ids: int[]}`；整体替换角色；响应 `UserWithRolesRead` |
| GET | `/api/v1/users/{user_id}/roles` | `user:read` | 响应 `list<RoleRead>`；用户无角色返回 `[]` |
| DELETE | `/api/v1/users/{user_id}` | `user:delete` | 物理删除；响应 `data: true` |

> 无 `PUT /api/v1/users/{user_id}` 路由（`user:update` 预留）；实施时不得在本期新增未设计接口。

### 2.3 关键业务流程

| 流程 | 规则 |
|------|------|
| 创建用户 | 用户名查重 → 邮箱查重 → bcrypt 哈希密码 → 写入；默认 `is_active=true`、`is_superuser=false` |
| 分配角色 | 用户存在性检查（`30001`）→ 按 id 批量查角色 → 数量不匹配整批拒绝（`30002`）→ 整体替换 `user.roles` → 返回含角色用户 |
| 查看角色 | `UserRepository.get_by_id` 后读取 `user.roles`（`selectin` 已加载）；空返回空数组 |
| 删除用户 | 校验用户存在 → 禁止删自己/最后超管（V2 保护）→ 删除；`user_roles` 级联清理 |
| `/users/me` | 取当前用户 → 汇总 `roles` → 汇总所有角色 `permissions` 的 `code` → 去重排序返回 |

### 2.4 `/users/me` 增强响应

| 字段 | 类型 | 说明 |
|------|------|------|
| `id` | int | 用户 id |
| `username` | string | 用户名 |
| `email` | string | 邮箱 |
| `is_active` | bool | 启用状态 |
| `is_superuser` | bool | 超级管理员标记 |
| `roles` | array | `{id, code, name, description}` 列表 |
| `permissions` | string[] | 所有角色权限码并集，去重、字典序排序 |

### 2.5 前端架构

| 项 | 约定 |
|----|------|
| 页面组件 | `system/Users.tsx`（`/system/users`）、`Profile.tsx`（`/profile`） |
| 服务层 | `services/api/system.ts` 用户接口；登录态保存 `/users/me` 结果 |
| 菜单权限 | 系统管理 → 用户管理按 `user:read` 显隐；无权限直达路由显示无权限占位 |
| 错误处理 | 401 清 token 跳登录；403 统一提示“无权限执行此操作” |

## 3. UI 设计

### 3.1 页面清单

| 路由 | 组件 | 原型 | 说明 |
|------|------|------|------|
| `/system/users` | `system/Users.tsx` | `docs/ui/v9_system.html` 用户视图（需补充） | 用户列表 + 新建 + 分配角色 + 删除 |
| `/profile` | `Profile.tsx` | 顶栏用户下拉原型说明 | 当前用户信息（含角色）展示 |

### 3.2 用户管理页面设计

| 区块 | 内容与交互 |
|------|-----------|
| 页头 | 标题“用户管理” + 主按钮“新建用户” |
| 搜索栏 | 关键词输入（用户名/邮箱），防抖 500ms 或回车；清空按钮 |
| 表格列 | 用户名、邮箱、状态（启用/禁用徽标）、角色（标签）、最后登录、操作 |
| 操作列 | 查看/分配角色（弹窗）、删除（确认弹窗）；行点击进入详情/角色弹窗 |
| 新建用户弹窗 | 用户名、邮箱、密码（密码框，创建后不可回显）；blur 校验；提交按钮 loading；服务端错误（用户名/邮箱已存在）显示在表单顶部 |
| 分配角色弹窗 | 角色多选（列表含 code/名称/描述），回显当前角色；保存后刷新列表；空选择需确认提示“将清空该用户全部角色” |
| 删除确认 | 展示用户名；“确认删除”红色按钮；删除成功刷新列表 |
| 状态 | 加载骨架、空态（“暂无用户”）、搜索无结果、请求失败重试、分页（每页 10/20/50） |
| 权限 | 无 `user:read` 时菜单隐藏且直达显示无权限占位；本期不隐藏写按钮（F2 范围外），无权限调用返回 403 并提示 |

### 3.3 个人中心页面设计

- 展示：用户名、邮箱、启用状态、角色标签。
- 只读展示为主；不做修改密码/资料表单（本期无 `user:update` 接口）。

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
        +datetime created_at
        +datetime updated_at
    }
    class Permission {
        +int id
        +string code
        +string name
        +string description
    }
    User "0..*" -- "0..*" Role : 拥有（user_roles）
    Role "0..*" -- "0..*" Permission : 拥有（role_permissions）
```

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
        datetime last_login "可空"
        datetime created_at
        datetime updated_at
    }
    ROLES {
        bigint id PK
        string code UK "admin/operator/viewer"
        string name
        string description "可空"
        datetime created_at
        datetime updated_at
    }
    PERMISSIONS {
        bigint id PK
        string code UK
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
    USERS ||--o{ USER_ROLES : "拥有角色"
    ROLES ||--o{ USER_ROLES : "被授予用户"
    ROLES ||--o{ ROLE_PERMISSIONS : "拥有权限"
    PERMISSIONS ||--o{ ROLE_PERMISSIONS : "被授予角色"
```

### 4.3 表结构与数据规则

| 表 | 本模块使用方式 | 规则 |
|----|----------------|------|
| `users` | 主表，增删改查 | 唯一键 `username`、`email`；`hashed_password` 仅服务端使用；`is_superuser` 由种子/管理维护，本模块创建接口不暴露该字段 |
| `user_roles` | 分配角色时整体替换 | 复合主键 `(user_id, role_id)` 防重复；外键 `CASCADE` |
| `roles` | 分配角色时读取校验 | 仅读取 `id/code/name/description` |
| `permissions` | `/users/me` 汇总 | 经 `roles.permissions` 读取 `code` |

- V2 无表结构变更；种子数据确保 `admin` 用户 `is_superuser=true` 且绑定 `admin` 角色。
- 索引：`users.username`、`users.email` 唯一索引；建议补充 `user_roles.role_id` 索引（如采纳，按 `database-plan.md` 迁移）。

## 5. 任务分解（Tasks）

### Task 1: 用户模块接口授权与响应设计

**Files:**
- Modify: `src/modules/user/api.py`（8 个路由挂载认证/授权依赖）
- Modify: `src/modules/user/schema.py`（新增 `UserMeRead` 或等价 schema）
- Modify: `src/modules/user/service.py`（`/users/me` 权限汇总、删除保护）
- Test: `test/`（用户接口权限与 `/users/me` 字段断言）
- Create: `docs/design/plans/user-plan.md`（本文件）

**Interfaces:**
- Consumes: `require_permission(permission_code: str)`、`get_current_user`、`RoleRepository.get_by_ids`、`User.roles`（selectin）
- Produces:
  - `GET /api/v1/users/me` → `UserMeRead`：`id`、`username`、`email`、`is_active`、`is_superuser`、`roles[]`、`permissions: string[]`
  - 各路由权限码按本文 2.2 节声明
  - `UserService` 删除/分配角色保护规则（禁止删除自己/最后超管、禁止清空最后管理员角色）

- [ ] **Step 1: 逐路由声明权限**

按 2.2 节表格为 7 个非 `/me` 路由声明 `require_permission("<code>")`；`/me` 使用 `Depends(get_current_user)`；确认 `/me`、`/search` 路由顺序在 `/{user_id}` 之前。

- [ ] **Step 2: 增强 `/users/me`**

新增响应 schema；查询用户 → 汇总所有角色权限码并去重排序 → 返回；不返回密码哈希。

- [ ] **Step 3: 补充业务保护**

删除用户前检查：目标为当前登录用户、或目标为最后一个 `is_superuser=true` 账号时拒绝并返回业务错误；分配角色为空且用户为最后一个管理员时拒绝。

- [ ] **Step 4: 验证**

- 未登录访问任意 `/users` 路由 → 401（除无公开路由外）。
- operator 访问 `/users` 全部路由 → 403；viewer GET → 200、写 → 403；admin/superadmin → 200。
- `/users/me` 普通多角色用户返回去重权限码与角色列表；admin 返回 48 个；空角色返回 `permissions: []`。
- 重复用户名/邮箱创建返回业务错误且无脏数据；删除自己/最后超管被拒绝。
- 运行 `pytest` 通过。

- [ ] **Step 5: 提交**

提交后端改动与测试，提交信息由用户指定。

### Task 2: 用户管理页面原型与前端设计落位

**Files:**
- Modify: `docs/ui/v9_system.html`（用户管理视图、新建用户弹窗、分配角色弹窗、删除确认）
- Review/Modify: `app/src/pages/system/Users.tsx`、`app/src/pages/Profile.tsx`、`app/src/services/api/system.ts`、`app/src/services/types/system.ts`
- Create: `docs/design/plans/user-plan.md` 第 3 章（已完成初稿）

**Interfaces:**
- Consumes: 本文 2.2 节接口清单与响应结构；`ui-design-plan.md` 2.4 节组件规范；`/users/me` 权限字段
- Produces: 用户列表/弹窗/状态交互规范；菜单与路由权限行为（`user:read`）

- [ ] **Step 1: 完善原型**

在 `v9_system.html` 补齐用户管理视图：搜索、表格（含角色列）、分页、新建弹窗、分配角色弹窗、删除确认、空态/加载态；按 `?role=operator` 隐藏用户管理菜单。

- [ ] **Step 2: 核对前端页面**

确认页面字段、弹窗校验、错误提示与原型一致；`/users/me` 用于个人中心与菜单；无权限直达 `/system/users` 显示占位。

- [ ] **Step 3: 验证**

`cd app && npm run lint`、`cd app && npm run build` 通过；手工以 admin/viewer/operator 走查列表、创建、分配角色、删除、403 提示。

- [ ] **Step 4: 提交**

提交原型与前端改动，提交信息由用户指定。

## 6. 验收标准

- [ ] 8 个路由的认证/权限声明与 `rbac-plan.md` 6.3.1 节一致；`/users/me` 仅认证。
- [ ] `/users/me` 返回 `is_superuser`、`roles`、`permissions`，与 `rbac-plan.md` 7.1 节字段一致。
- [ ] operator 访问用户接口返回 403；viewer 仅 GET 200；admin 全部 200。
- [ ] 用户 CRUD 与角色分配原有行为不回归；用户名/邮箱重复、无效角色 id 均有明确业务错误。
- [ ] 用户管理页面与原型覆盖列表、搜索、分页、新建、分配角色、删除确认、空/加载/错误态。
- [ ] 数据库设计仅复用 `users`/`user_roles`/`roles`/`permissions`，无结构变更，字段与 `database-plan.md` 一致。
