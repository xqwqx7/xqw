# 权限模块设计计划书（permission-plan）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 文档版本：V1.0 ｜ 编写日期：2026-12-17 ｜ 状态：待评审
> 需求依据：`docs/prd/PROJECT_SPEC_V2.md`（V2.0）第 5.2–5.4、7、8、9.2、10 章
> 关联计划：`architecture-plan.md`、`rbac-plan.md`、`database-plan.md`、`ui-design-plan.md`、`role-plan.md`
> 文档性质：**设计计划书，不含实现代码**。

**Goal:** 设计权限码管理模块（权限 CRUD）的架构、页面 UI 与数据模型，并按 `permission:*` 权限码完成接口授权声明；内置 48 个 `模块:操作` 权限码由种子数据写入。

**Architecture:** 后端 `src/modules/permission/` 五件套提供 `/api/v1/permissions` 下的 6 个路由；权限是授权的最小单元，通过 `role_permissions` 被角色引用。前端页面 `system/Permissions.tsx`（`/system/permissions`）：权限列表（权限码/名称/描述/操作）+ 新建/编辑/删除弹窗；新建时校验 `模块:操作` 格式并提示。数据库复用 `permissions`，V2 无结构变更；`init_data.py` 幂等写入 48 个内置权限码（清单一见 `rbac-plan.md` 3.2 节）。

**Tech Stack:** FastAPI、SQLAlchemy 2.0 Async、Pydantic v2、React 19、Tailwind/shadcn。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`

## 全局约束（Global Constraints）

- 权限码：`permission:create`、`permission:read`、`permission:update`、`permission:delete`，共 4 个；`admin` 全部，`operator` 无，`viewer` 仅 `permission:read`。
- 权限码格式 `模块:操作`，全小写；标准动词 `create/read/update/delete`，特例动作白名单 `assign_roles`/`assign_permissions`/`publish`/`test`/`upload`/`rollback`；禁止 `模块:*` 通配符与 `list` 动词（新建/编辑校验）。
- `permissions.code` 全局唯一；`code` 创建后不可修改（更新接口仅允许 `name`、`description`）。
- 内置 48 个权限码见 `rbac-plan.md` 3.2 节，与种子数据一致。
- 前端仅 PC；权限管理菜单位于系统管理分组，按 `permission:read` 显隐。
- 本计划书不含实现代码。

## Review Focus

- 删除仍被角色绑定的权限码：当前 `delete_permission` 直接 `delete_by_id`，级联清除 `role_permissions`（SQLite 未开外键 PRAGMA 时可能残留）。删除内置权限码会导致角色授权静默缺失；实施时内置 48 个权限码应禁止删除，删除被引用的自定义权限码前需确认并提示影响范围。
- 权限码格式校验：当前 `PermissionCreate.code` 无格式约束，`user:list`、`agent:*` 等旧式编码可被创建；前端表单与后端 Service 均应校验 `^[a-z][a-z0-9_]*:(create|read|update|delete|assign_roles|assign_permissions|publish|test|upload|rollback)$`（正则仅作为约束说明，不写成代码）。
- `PermissionUpdate` 不包含 `code`，后端 `update_permission` 仅更新非空 `name`/`description`；明确传入空描述不生效的现状，避免前端误以为可清空。
- 重复 `code` 创建返回业务码 `30001`“权限码已存在”；大小写不同（如 `User:Read`）应被格式校验拒绝，避免权限码大小写敏感导致不匹配。
- 删除不存在的权限 id 当前无存在性校验直接删除；应返回明确业务错误或按幂等处理（建议返回“权限不存在”）。
- 分页搜索字段 `code`、`name`；`/permissions/search` 与 `/permissions/` 顺序在 `/{permission_id}` 之前（当前 `/search` 在前，`/` 与 `/{permission_id}` 需确保根路径精确匹配）。
- 权限列表接口 `GET /api/v1/permissions/` 返回 `data` 为数组，不套 `PageResult`；角色权限分配树依赖此接口，需与前端类型一致。
- `rbac-plan.md` 中 `user:update`、`model:test`、`agent:test` 为预留权限码，无对应路由但仍是 48 个内置权限的一部分，不得从种子删除。

---

## 1. 模块概述

### 1.1 职责与边界

| 职责 | 说明 |
|------|------|
| 权限码管理 | 分页搜索、列表、详情、创建、更新、删除 |
| 权限码规范 | 维护 `模块:操作` 命名规范与内置 48 个权限码 |
| 授权支撑 | 为角色分配权限（role 模块）与接口授权（`require_permission`）提供数据 |

范围内：权限码 CRUD 与数据规范。范围外：权限分组元数据、权限继承、接口与权限码的自动绑定、权限码国际化（本期名称/描述为中文固定文案）。

### 1.2 涉及文件

| 路径 | 角色 |
|------|------|
| `src/modules/permission/model.py` | `Permission` |
| `src/modules/permission/schema.py` | `PermissionCreate`、`PermissionUpdate`、`PermissionRead` |
| `src/modules/permission/repository.py` | `PermissionRepository`（`get_by_code`、`get_by_ids`、`search_page`） |
| `src/modules/permission/service.py` | `PermissionService` |
| `src/modules/permission/api.py` | 6 个路由 |
| `init_data.py` | 48 个内置权限码种子（与 `rbac-plan.md` 3.2 节一致） |
| `app/src/pages/system/Permissions.tsx` | 权限管理页 |
| `docs/ui/v9_system.html`（权限视图） | 静态原型 |

## 2. 架构设计

### 2.1 后端分层

| 层 | 职责与约定 |
|----|-----------|
| `api.py` | 路由与 `get_permission_service(db)`；6 个路由声明 `permission:*` 权限 |
| `schema.py` | `PermissionCreate{code,name,description?}`、`PermissionUpdate{name?,description?}`（不含 `code`）、`PermissionRead{id,code,name,description}` |
| `service.py` | `code` 唯一性校验、格式校验、存在性校验、内置权限删除保护 |
| `repository.py` | 按 `code` 查询、按 id 批量查询、分页搜索（`code`、`name`） |
| `model.py` | `Permission`（不修改字段） |

### 2.2 接口清单与权限码映射

| 方法 | 路径 | 权限码 | 请求/响应要点 |
|------|------|--------|---------------|
| GET | `/api/v1/permissions/search` | `permission:read` | 分页 `page/page_size/keyword`；响应 `PageResult<PermissionRead>` |
| GET | `/api/v1/permissions/{permission_id}` | `permission:read` | 响应 `PermissionRead` |
| GET | `/api/v1/permissions/` | `permission:read` | 全量列表 `list<PermissionRead>` |
| POST | `/api/v1/permissions` | `permission:create` | 请求 `PermissionCreate`；响应 `PermissionRead` |
| PUT | `/api/v1/permissions/{permission_id}` | `permission:update` | 请求 `PermissionUpdate`；`code` 不可改；响应 `PermissionRead` |
| DELETE | `/api/v1/permissions/{permission_id}` | `permission:delete` | 删除权限；响应 `{message:"permission 删除成功"}` |

### 2.3 关键业务流程

| 流程 | 规则 |
|------|------|
| 创建权限 | 校验并规范化（全小写、`模块:操作`）→ 查重 `code`（已存在 `30001`）→ 校验格式 → 写入 |
| 更新权限 | 权限存在性检查（不存在 `40003`/“权限不存在”）→ 仅更新 `name`/`description` 非空字段 |
| 删除权限 | 内置 48 个权限码禁止删除；自定义权限删除前检查是否被角色绑定，提示影响；响应成功消息 |
| 搜索/列表 | 关键词匹配 `code`/`name`；全量列表用于角色权限树与前端权限码展示 |

### 2.4 内置权限码分组（与 `rbac-plan.md` 3.2 节一致）

| 模块 | 内置权限码 | 数量 |
|------|-----------|------|
| user | `user:create/read/update/delete/assign_roles` | 5 |
| role | `role:create/read/update/delete/assign_permissions` | 5 |
| permission | `permission:create/read/update/delete` | 4 |
| provider | `provider:create/read/update/delete/test` | 5 |
| model | `model:create/read/update/delete/test` | 5 |
| prompt | `prompt:create/read/update/delete/publish/rollback` | 6 |
| knowledge | `knowledge:create/read/update/delete/upload/test` | 6 |
| tool | `tool:create/read/update/delete/test` | 5 |
| agent | `agent:create/read/update/delete/publish/test/rollback` | 7 |
| **合计** | — | **48** |

### 2.5 前端架构

| 项 | 约定 |
|----|------|
| 页面组件 | `system/Permissions.tsx`（`/system/permissions`） |
| 数据 | 分页搜索 `/permissions/search`；全量列表 `/permissions/` 供角色权限树复用 |
| 菜单权限 | 系统管理 → 权限管理按 `permission:read` 显隐；无权限直达显示无权限占位 |

## 3. UI 设计

### 3.1 页面清单

| 路由 | 组件 | 原型 | 说明 |
|------|------|------|------|
| `/system/permissions` | `system/Permissions.tsx` | `docs/ui/v9_system.html` 权限视图（需补充） | 权限列表 + 新建/编辑/删除弹窗 |

### 3.2 权限管理页面设计

| 区块 | 内容与交互 |
|------|-----------|
| 页头 | 标题“权限管理” + 说明文案“权限码格式为 `模块:操作`，共 48 个内置权限码”；主按钮“新建权限” |
| 搜索栏 | 关键词（权限码/名称），防抖 500ms 或回车 |
| 表格列 | 权限码（等宽徽标，如 `agent:delete`）、名称、描述、操作 |
| 操作列 | “编辑”、“删除”；内置权限删除按钮禁用并 tooltip“内置权限码不可删除” |
| 新建弹窗 | 权限码（格式提示 + 实时校验 `模块:操作`，模块小写、动词白名单）、名称、描述；提交 loading；重复/格式错误展示在字段下或表单顶部 |
| 编辑弹窗 | 权限码只读；可改名称、描述 |
| 删除确认 | 显示权限码与名称；若被角色引用提示“删除后相关角色将失去该权限”；内置权限不可删除 |
| 状态 | 加载骨架、空态、搜索无结果、错误重试、分页 |
| 权限 | 无 `permission:read` 菜单隐藏 + 直达占位；写操作 403 统一提示（按钮不隐藏，F2 范围外） |

### 3.3 权限码格式提示文案

- 合法示例：`agent:delete`、`prompt:publish`、`knowledge:upload`。
- 非法示例：`agent:*`（通配符已废弃）、`user:list`（统一用 `read`）、`Agent:Delete`（须全小写）。
- 前端校验规则与 2.3 节/Review Focus 一致；后端同样校验，不依赖前端。

## 4. 数据库设计

### 4.1 概念模型（类图）

```mermaid
classDiagram
    class Permission {
        +int id
        +string code
        +string name
        +string description
        +datetime created_at
        +datetime updated_at
    }
    class Role {
        +int id
        +string code
        +string name
        +string description
    }
    Permission "0..*" -- "0..*" Role : 被授予（role_permissions）
```

### 4.2 物理模型（ER 模型）

```mermaid
erDiagram
    PERMISSIONS {
        bigint id PK
        string code UK "模块:操作，唯一"
        string name "权限名称"
        string description "可空，最长200"
        datetime created_at
        datetime updated_at
    }
    ROLE_PERMISSIONS {
        bigint role_id PK,FK "roles.id CASCADE"
        bigint permission_id PK,FK "permissions.id CASCADE"
    }
    ROLES {
        bigint id PK
        string code UK
        string name
        string description
    }
    PERMISSIONS ||--o{ ROLE_PERMISSIONS : "被授予角色"
    ROLES ||--o{ ROLE_PERMISSIONS : "拥有权限"
```

### 4.3 表结构与数据规则

| 表 | 本模块使用方式 | 规则 |
|----|----------------|------|
| `permissions` | 主表，CRUD | `code` 唯一（`String(100)`）；`name` 必填（`String(100)`）；`description` 可空（`String(200)`） |
| `role_permissions` | 删除权限时关联清理 | 复合主键 `(role_id, permission_id)`；外键 `CASCADE` |

- V2 无表结构变更；种子写入 48 个内置权限码（名称与描述见 `rbac-plan.md` 3.2 节）。
- 建议补充索引：`role_permissions.permission_id`（如采纳，按 `database-plan.md` 迁移）。

## 5. 任务分解（Tasks）

### Task 1: 权限模块接口授权与数据校验

**Files:**
- Modify: `src/modules/permission/api.py`（6 个路由声明 `permission:*` 权限）
- Modify: `src/modules/permission/service.py`（格式校验、存在性校验、内置权限删除保护）
- Modify: `src/modules/permission/schema.py`（补充字段说明/约束）
- Test: `test/`（权限接口权限与格式校验断言）
- Create: `docs/design/plans/permission-plan.md`（本文件）

**Interfaces:**
- Consumes: `require_permission(permission_code: str)`、`PermissionRepository.get_by_code/get_by_ids`、`rbac-plan.md` 3.2 节内置清单
- Produces: 6 个路由权限码（2.2 节）；`PermissionService` 创建格式校验与内置权限保护

- [ ] **Step 1: 逐路由声明权限**

按 2.2 节为 6 个路由挂载对应 `require_permission`；确认 `/search`、`/` 路由匹配优先于 `/{permission_id}`。

- [ ] **Step 2: 增加权限码格式校验**

创建权限时校验 `模块:操作` 格式（模块小写、动词白名单、禁止通配符与 `list`）；不合法返回业务错误并说明示例。

- [ ] **Step 3: 补齐删除保护与存在性检查**

内置 48 个权限码禁止删除；删除不存在 id 返回“权限不存在”；更新前先做存在性检查。

- [ ] **Step 4: 验证**

- 未登录 → 401；operator 访问全部 `/permissions` 路由 → 403；viewer 仅 GET → 200；admin/superadmin → 200。
- 创建 `agent:*`、`user:list`、`Agent:Delete` 被拒绝；创建 `custom:read` 成功；重复 code 返回 `30001`。
- 更新只改 name/description，`code` 不变；删除内置权限被拒绝；删除不存在权限返回明确错误。
- 运行 `pytest` 通过。

- [ ] **Step 5: 提交**

提交后端改动与测试，提交信息由用户指定。

### Task 2: 权限管理页面原型与前端设计落位

**Files:**
- Modify: `docs/ui/v9_system.html`（权限视图、新建/编辑弹窗、删除确认、内置权限禁用态）
- Review/Modify: `app/src/pages/system/Permissions.tsx`、`app/src/services/api/system.ts`、`app/src/services/types/system.ts`
- Create: `docs/design/plans/permission-plan.md` 第 3 章（已完成初稿）

**Interfaces:**
- Consumes: 本文 2.2 节接口约定、`ui-design-plan.md` 2.4 节组件规范
- Produces: 权限列表/弹窗/格式校验提示的页面规格；按 `permission:read` 的菜单显隐行为

- [ ] **Step 1: 完善原型**

在 `v9_system.html` 补齐权限视图：搜索、表格（权限码徽标）、分页、新建弹窗（实时格式校验与合法/非法示例）、编辑弹窗（code 只读）、删除确认（内置禁用）、空/加载/错误态。

- [ ] **Step 2: 核对前端页面**

字段、格式校验、错误提示、内置权限禁用与原型一致；无权限直达 `/system/permissions` 显示占位。

- [ ] **Step 3: 验证**

`cd app && npm run lint`、`cd app && npm run build` 通过；手工以 admin/viewer/operator 走查列表、创建非法/合法权限码、编辑、删除与 403。

- [ ] **Step 4: 提交**

提交原型与前端改动，提交信息由用户指定。

## 6. 验收标准

- [ ] 6 个路由权限声明与 `rbac-plan.md` 6.3.3 节一致；operator 403、viewer 仅读、admin 全通。
- [ ] 权限码格式校验拒绝通配符、`list`、大写字母；重复 code 返回正确业务错误。
- [ ] 内置 48 个权限码禁止删除；更新不修改 `code`；删除不存在权限有明确错误。
- [ ] 种子数据生成 48 个权限码（由 `rbac-plan.md` 统一验收）。
- [ ] 权限管理页面与原型覆盖列表、搜索、分页、新建/编辑/删除及各类状态。
- [ ] 数据库设计仅复用 `permissions`/`role_permissions`/`roles`，字段与 `database-plan.md` 一致。
