# 角色模块设计计划书（role-plan）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 文档版本：V1.0 ｜ 编写日期：2026-12-17 ｜ 状态：待评审
> 需求依据：`docs/prd/PROJECT_SPEC_V2.md`（V2.0）第 5.2–5.4、7、8、9.2、10 章
> 关联计划：`architecture-plan.md`、`rbac-plan.md`、`database-plan.md`、`ui-design-plan.md`、`permission-plan.md`
> 文档性质：**设计计划书，不含实现代码**。

**Goal:** 设计角色管理模块（角色 CRUD、给角色分配权限）的架构、页面 UI 与数据模型，并按 `role:*` 权限码完成接口授权声明；预置 `admin`/`operator`/`viewer` 三个角色（超级管理员不建角色）。

**Architecture:** 后端 `src/modules/role/` 五件套提供 `/api/v1/roles` 下的 7 个路由；角色与权限通过 `role_permissions` 多对多关联（`Role.permissions` 为 `selectin` 加载），角色详情与分配权限响应内嵌 `permissions` 权限列表。前端页面 `system/Roles.tsx`（`/system/roles`）：角色列表 + 新建/编辑 + 权限分配树（按 9 个模块分组展示 48 个权限码）。数据库复用 `roles`、`role_permissions`、`permissions`，V2 无结构变更；`init_data.py` 幂等写入三个内置角色及绑定（admin 48、operator 34、viewer 9）。

**Tech Stack:** FastAPI、SQLAlchemy 2.0 Async、Pydantic v2、React 19、Tailwind/shadcn。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`

## 全局约束（Global Constraints）

- 权限码：`role:create`、`role:read`、`role:update`、`role:delete`、`role:assign_permissions`，共 5 个；`admin` 全有，`operator` 无，`viewer` 仅 `role:read`。
- 预设角色只有 `admin`（管理员）、`operator`（运营人员）、`viewer`（只读用户）；超级管理员由账号 `is_superuser=true` 表达，**不建为角色**。
- 角色编码 `roles.code` 全局唯一；创建后不可通过更新接口修改 `code`。
- 角色分配权限为**整体替换**（`permission_ids` 全量覆盖）；权限 id 存在无效项时整批拒绝。
- 角色详情与分配权限响应包含 `permissions: PermissionRead[]`。
- 前端仅 PC；角色管理菜单位于系统管理分组，按 `role:read` 显隐。
- 本计划书不含实现代码。

## Review Focus

- 删除内置角色（`admin`/`operator`/`viewer`）或删除仍被用户绑定的角色会破坏授权：当前 `delete_role` 直接删除，级联清除 `user_roles`/`role_permissions`（SQLite 未开外键 PRAGMA 时可能残留）。实施时应禁止删除三个内置角色；删除被用户绑定的角色前需确认并提示影响，避免误删导致用户失去访问权限。
- 当前 `RoleService.create_role`/`update_role`/`assign_permissions` 抛 `BizException(f"...")` 使用位置参数，实际写入 `code` 字段而非 `message`；需改为关键字 `code=..., message=...` 形式，保证错误响应 body 正确。
- `RoleService.update_role` 使用 `data.name or role.name`，无法把描述清空为 `null`/空串；更新接口约定：未提交字段保持原值，明确提交空串需按业务约定处理（本期保持现状并记录）。
- 分配权限整体替换时，管理员可能误操作清空 `admin` 角色的全部权限：保存前前端二次确认；后端对 `admin` 角色是否允许清空需在评审中确认（建议至少保留 `admin` 角色全量绑定不被清空，或记录告警）。
- 角色删除后用户权限即时失效（下次请求重新加载 `user.roles`）；若用户因此无任何角色且非超管，后续访问业务接口将 403，属预期行为。
- 分配权限传重复 id：去重后再比对数量，避免“重复 id 导致数量相等但权限缺失”的误判（当前 `get_by_ids` 返回去重结果，传入重复 id 会因长度不等被拒，行为可接受但需提示明确）。
- `GET /roles/` 与 `GET /roles/search` 路由顺序：`/search` 必须在 `/{role_id}` 之前（当前 `/search` 已在前）。
- 权限树展示 48 个权限码，按模块分组；权限数据从 `/permissions/` 获取，注意接口返回 `data` 为数组而非分页。
- PRD 9.2 基线中的 `GET /roles/{id}/permissions` 当前无独立路由，角色详情与 PUT 响应已包含权限列表，不新增路由。

---

## 1. 模块概述

### 1.1 职责与边界

| 职责 | 说明 |
|------|------|
| 角色 CRUD | 创建/搜索/列表/详情/更新/删除角色 |
| 权限分配 | 给角色整体替换权限码集合；响应返回含权限的角色 |
| 内置角色 | `admin`/`operator`/`viewer` 由种子数据创建；超级管理员不建角色 |

范围内：角色管理与权限绑定。范围外：组织/部门、角色继承、数据权限范围、角色删除保护策略的完整实现（仅记录约束并在本期补最小保护）。

### 1.2 涉及文件

| 路径 | 角色 |
|------|------|
| `src/modules/role/model.py` | `Role`、`role_permissions`、`user_roles` |
| `src/modules/role/schema.py` | `RoleCreate`、`RoleUpdate`、`RoleRead`、`RoleAssignPermissions` |
| `src/modules/role/repository.py` | `RoleRepository`（`get_by_code`、`get_by_ids`、`search_page`） |
| `src/modules/role/service.py` | `RoleService`（CRUD、`assign_permissions`） |
| `src/modules/role/api.py` | 7 个路由 |
| `src/modules/permission/repository.py` | 分配权限时批量查询权限 |
| `app/src/pages/system/Roles.tsx` | 角色管理页 |
| `docs/ui/v9_system.html`（角色视图） | 静态原型 |

## 2. 架构设计

### 2.1 后端分层

| 层 | 职责与约定 |
|----|-----------|
| `api.py` | 路由与依赖注入：`get_role_service(db)`；7 个路由分别声明 `role:*` 权限 |
| `schema.py` | `RoleCreate{code,name,description?}`、`RoleUpdate{name?,description?}`、`RoleRead{id,code,name,description,permissions[]}`、`RoleAssignPermissions{permission_ids:int[]}` |
| `service.py` | `code` 唯一性校验、角色存在性校验、权限 id 全量校验、整体替换 `role.permissions`、内置角色删除保护 |
| `repository.py` | 按 `code` 查询、按 id 批量查询、分页搜索（`name`、`code`） |
| `model.py` | `Role` 与关联表（不修改字段） |

### 2.2 接口清单与权限码映射

| 方法 | 路径 | 权限码 | 请求/响应要点 |
|------|------|--------|---------------|
| GET | `/api/v1/roles/search` | `role:read` | 分页 `page/page_size/keyword`；响应 `PageResult<RoleRead>` |
| POST | `/api/v1/roles` | `role:create` | 请求 `RoleCreate`；响应 `RoleRead`（含权限列表，新建为空） |
| GET | `/api/v1/roles/{role_id}` | `role:read` | 响应 `RoleRead`（内嵌 `permissions`） |
| GET | `/api/v1/roles/` | `role:read` | 全量列表 `list<RoleRead>` |
| PUT | `/api/v1/roles/{role_id}` | `role:update` | 请求 `RoleUpdate{name?,description?}`；`code` 不可改 |
| DELETE | `/api/v1/roles/{role_id}` | `role:delete` | 删除角色；响应 `data: null` |
| PUT | `/api/v1/roles/{role_id}/permissions` | `role:assign_permissions` | 请求 `{permission_ids: int[]}`；整体替换；响应 `RoleRead` |

> 无 `GET /api/v1/roles/{role_id}/permissions` 独立路由；角色详情/PUT 响应已包含 `permissions`。

### 2.3 关键业务流程

| 流程 | 规则 |
|------|------|
| 创建角色 | 按 `code` 查重（已存在返回业务错误）→ 创建；`permissions` 初始为空 |
| 更新角色 | 角色存在性检查 → 仅更新 `name`/`description`（非空值生效）；`code` 不可修改 |
| 分配权限 | 角色存在性检查 → 按 `permission_ids` 批量查权限 → 数量不匹配整批拒绝 → `role.permissions = permission_list`（整体替换）→ 返回含权限角色 |
| 删除角色 | 存在性检查 → 内置角色（`admin`/`operator`/`viewer`）禁止删除 → 删除；关联绑定清理 |
| 搜索/列表 | 关键词匹配 `name`/`code`；列表含每角色权限信息（`selectin` 加载） |

### 2.4 种子数据（与 `rbac-plan.md` 第 5 章一致）

| 角色 code | 名称 | 描述 | 绑定权限码数量 |
|-----------|------|------|----------------|
| `admin` | 管理员 | 系统管理员，拥有全部权限 | 48 |
| `operator` | 运营人员 | 日常业务操作人员，管业务不管系统 | 34 |
| `viewer` | 只读用户 | 只读查看各模块数据 | 9 |

### 2.5 前端架构

| 项 | 约定 |
|----|------|
| 页面组件 | `system/Roles.tsx`（`/system/roles`） |
| 数据 | 角色列表 `/roles/search` 或 `/roles/`；权限全量 `/permissions/` 构建分组树；分配 `/roles/{id}/permissions` |
| 菜单权限 | 系统管理 → 角色管理按 `role:read` 显隐；无权限直达显示无权限占位 |

## 3. UI 设计

### 3.1 页面清单

| 路由 | 组件 | 原型 | 说明 |
|------|------|------|------|
| `/system/roles` | `system/Roles.tsx` | `docs/ui/v9_system.html` 角色视图（需补充） | 角色列表 + 新建/编辑 + 权限分配弹窗 |

### 3.2 角色管理页面设计

| 区块 | 内容与交互 |
|------|-----------|
| 页头 | 标题“角色管理” + 主按钮“新建角色” |
| 搜索栏 | 关键词（角色名称/编码），防抖 500ms 或回车 |
| 表格列 | 角色编码（code，等宽或徽标）、名称、描述、权限数、更新时间、操作 |
| 操作列 | “分配权限”（主操作）、“编辑”、“删除”（内置角色不可删除，按钮禁用或隐藏并提示） |
| 新建/编辑弹窗 | 新建：code、name、description；编辑：code 只读、name、description；code 建议提示“小写编码，创建后不可修改”；提交 loading |
| 权限分配弹窗 | 顶部显示角色名与已选数量/总数（如 34/48）；按 9 个模块分组的复选树（模块级全选/半选）；支持“全选/清空”；保存二次确认（尤其清空或大幅变更时）；保存后刷新列表权限数 |
| 删除确认 | 提示角色名称与“删除后绑定该角色的用户将失去对应权限”；内置角色不可删除；有用户绑定时的额外提示 |
| 状态 | 加载骨架、空态（“暂无角色”）、搜索无结果、错误重试、分页 |
| 权限 | 无 `role:read` 菜单隐藏 + 直达占位；写操作按钮本期不隐藏（F2 范围外），403 统一提示 |

### 3.3 权限树分组约定

- 分组顺序：user、role、permission、provider、model、prompt、knowledge、tool、agent（与 `rbac-plan.md` 3.2 节清单一致）。
- 每个权限项展示 `code` 与 `name`；分组标题显示模块名与已选/总数。
- 权限列表请求失败时弹窗内显示错误与重试，不清空已选（或按最小实现重新加载）。

## 4. 数据库设计

### 4.1 概念模型（类图）

```mermaid
classDiagram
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
        +datetime created_at
        +datetime updated_at
    }
    class User {
        +int id
        +string username
        +bool is_superuser
    }
    Role "0..*" -- "0..*" Permission : 拥有（role_permissions）
    User "0..*" -- "0..*" Role : 拥有（user_roles）
```

### 4.2 物理模型（ER 模型）

```mermaid
erDiagram
    ROLES {
        bigint id PK
        string code UK "角色编码唯一"
        string name "角色名称"
        string description "可空，最长200"
        datetime created_at
        datetime updated_at
    }
    PERMISSIONS {
        bigint id PK
        string code UK "权限码唯一"
        string name
        string description "可空"
        datetime created_at
        datetime updated_at
    }
    ROLE_PERMISSIONS {
        bigint role_id PK,FK "roles.id CASCADE"
        bigint permission_id PK,FK "permissions.id CASCADE"
    }
    USER_ROLES {
        bigint user_id PK,FK "users.id CASCADE"
        bigint role_id PK,FK "roles.id CASCADE"
    }
    ROLES ||--o{ ROLE_PERMISSIONS : "拥有权限"
    PERMISSIONS ||--o{ ROLE_PERMISSIONS : "被授予角色"
    ROLES ||--o{ USER_ROLES : "被授予用户"
```

### 4.3 表结构与数据规则

| 表 | 本模块使用方式 | 规则 |
|----|----------------|------|
| `roles` | 主表，CRUD | `code` 唯一；`name` 必填；`description` 可空 |
| `role_permissions` | 分配权限时整体替换 | 复合主键 `(role_id, permission_id)` 防重复；两端外键 `CASCADE` |
| `permissions` | 分配权限时校验存在 | 仅读取 `id/code/name/description` |
| `user_roles` | 删除角色时关联清理 | 复合主键 `(user_id, role_id)`；外键 `CASCADE` |

- V2 无表结构变更；种子写入 3 个角色与绑定（48/34/9）。
- 建议补充索引：`role_permissions.permission_id`、`user_roles.role_id`（如采纳，按 `database-plan.md` 迁移）。

## 5. 任务分解（Tasks）

### Task 1: 角色模块接口授权与业务修正

**Files:**
- Modify: `src/modules/role/api.py`（7 个路由声明 `role:*` 权限）
- Modify: `src/modules/role/service.py`（异常参数修正、内置角色删除保护、空权限校验提示）
- Modify: `src/modules/role/schema.py`（按需补充校验/说明，不新增字段语义）
- Test: `test/`（角色接口权限与分配权限断言）
- Create: `docs/design/plans/role-plan.md`（本文件）

**Interfaces:**
- Consumes: `require_permission(permission_code: str)`、`PermissionRepository.get_by_ids`、`Role.permissions`（selectin）
- Produces: 7 个路由权限码（见 2.2 节）；`RoleService` 内置角色删除保护；业务异常统一使用关键字参数 `code`/`message`

- [ ] **Step 1: 逐路由声明权限**

按 2.2 节为 7 个路由挂载对应 `require_permission`；确认 `/search` 在 `/{role_id}` 之前注册。

- [ ] **Step 2: 修正异常抛出**

将 `RoleService` 中 `BizException(f"...")` 改为 `BizException(code=..., message=...)`，覆盖创建重复、角色不存在、权限 id 无效三类错误。

- [ ] **Step 3: 补充删除保护**

`delete_role` 检查 `code ∈ {admin, operator, viewer}` 时抛出业务错误“内置角色不允许删除”；删除其他角色前检查是否有用户绑定，必要时提示确认策略（至少禁止删除内置角色）。

- [ ] **Step 4: 验证**

- 未登录 → 401；operator 访问全部 `/roles` 路由 → 403；viewer GET → 200、写 → 403；admin/superadmin → 200。
- 创建重复 `code` 返回正确 `message`；分配无效权限 id 返回业务错误且原绑定不变。
- 更新角色不能改 `code`；删除内置角色被拒绝。
- 分配权限整体替换生效；重复 id 请求被明确拒绝。
- 运行 `pytest` 通过。

- [ ] **Step 5: 提交**

提交后端改动与测试，提交信息由用户指定。

### Task 2: 角色管理页面原型与前端设计落位

**Files:**
- Modify: `docs/ui/v9_system.html`（角色视图、新建/编辑弹窗、权限分配树、删除确认）
- Review/Modify: `app/src/pages/system/Roles.tsx`、`app/src/services/api/system.ts`、`app/src/services/types/system.ts`
- Create: `docs/design/plans/role-plan.md` 第 3 章（已完成初稿）

**Interfaces:**
- Consumes: 本文 2.2 节接口约定、`GET /api/v1/permissions/` 全量权限列表、`ui-design-plan.md` 2.4 节组件规范
- Produces: 角色列表/表单/权限树的页面规格与交互；按 `role:read` 的菜单显隐行为

- [ ] **Step 1: 完善原型**

在 `v9_system.html` 增加角色视图：搜索、表格、分页、新建/编辑弹窗、权限分配树（模块分组 + 全选/半选 + 已选计数 + 清空确认）、删除确认、空/加载/错误态；内置角色删除按钮禁用。

- [ ] **Step 2: 核对前端页面**

页面字段、权限树分组、保存后刷新、403 提示与原型一致；无权限直达 `/system/roles` 显示占位。

- [ ] **Step 3: 验证**

`cd app && npm run lint`、`cd app && npm run build` 通过；手工以 admin/viewer/operator 走查列表、创建、编辑、分配权限、删除与 403。

- [ ] **Step 4: 提交**

提交原型与前端改动，提交信息由用户指定。

## 6. 验收标准

- [ ] 7 个路由权限声明与 `rbac-plan.md` 6.3.2 节一致；operator 访问 403、viewer 仅读、admin 全通。
- [ ] 角色详情/分配权限响应包含 `permissions` 列表；分配为整体替换且无效 id 整批拒绝。
- [ ] 内置角色（admin/operator/viewer）不可删除；角色 `code` 创建后不可修改；重复 code 返回正确错误消息。
- [ ] 种子数据生成 3 个角色且绑定数量为 48/34/9（由 `rbac-plan.md` 统一验收）。
- [ ] 角色管理页面与原型覆盖列表、搜索、分页、新建/编辑、权限树、删除确认及各类状态。
- [ ] 数据库设计仅复用 `roles`/`role_permissions`/`permissions`/`user_roles`，字段与 `database-plan.md` 一致。
