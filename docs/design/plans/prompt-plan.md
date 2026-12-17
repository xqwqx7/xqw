# Prompt 模块设计计划书（prompt-plan）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 文档版本：V1.0 ｜ 编写日期：2026-12-17 ｜ 状态：待评审
> 需求依据：`docs/prd/PROJECT_SPEC_V2.md`（V2.0）第 5.2–5.4、7、8、9.2、10 章
> 关联计划：`architecture-plan.md`、`rbac-plan.md`、`database-plan.md`、`ui-design-plan.md`、`agent-plan.md`
> 文档性质：**设计计划书，不含实现代码**。

**Goal:** 设计 Prompt 模板管理模块（Prompt CRUD、发布版本、版本列表、版本回滚）的架构、页面 UI 与数据模型，并按 `prompt:*` 权限码完成接口授权声明。

**Architecture:** 后端 `src/modules/prompt/` 五件套提供 `/api/v1/prompts` 下的 8 个路由；`Prompt` 为当前模板主体（`content`/`variables`/`tags`/`version`/`status`），`PromptVersion` 保存发布时的内容快照（`content`/`changelog`/`is_current`/`published_by`/`published_at`），删除 Prompt 级联删除版本。发布时递增语义化版本号（`v1.2` → `v1.3`）、取消旧版本 `is_current`、写入新版本快照并置 `status=published`；回滚用目标版本内容覆盖当前 Prompt 并切换 `is_current`。前端页面 `prompt/List.tsx`（`/prompts`）、`prompt/Create.tsx`（新建/编辑，含变量定义）、`prompt/Versions.tsx`（版本列表/回滚）。数据库复用 `prompts`、`prompt_versions`，V2 无结构变更；种子数据 4 个 Prompt 及初始 `v1.0` 版本。

**Tech Stack:** FastAPI、SQLAlchemy 2.0 Async、Pydantic v2、React 19、Tailwind/shadcn。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`

## 全局约束（Global Constraints）

- 权限码：`prompt:create`、`prompt:read`、`prompt:update`、`prompt:delete`、`prompt:publish`、`prompt:rollback`，共 6 个；`admin`、`operator` 全有，`viewer` 仅 `prompt:read`。
- 接口路径以实际路由为准：发布 `POST /api/v1/prompts/{prompt_id}/publish`；回滚 `POST /api/v1/prompts/{prompt_id}/rollback`（请求体 `{version_id: int}`）；版本列表 `GET /api/v1/prompts/{prompt_id}/versions`。
- `PromptCreate` 初始 `version="v0.1"`、`status="draft"`；创建不自动生成版本快照，只有发布生成 `PromptVersion`。
- 发布：新版本号按 `v<major>.<minor>` 次版本号 +1（解析失败回退 `v1.0`）；同一 Prompt 至多一个 `is_current=true`；`published_by` 记录当前登录用户名/id。
- 回滚目标 `version_id` 必须存在且属于该 Prompt；回滚覆盖 `content` 与 `version`，并切换 `is_current`。
- 版本号字符串、状态 `draft/published`、分类默认 `general`、标签与变量以 JSON 数组存储。
- 前端仅 PC；Prompt 管理菜单按 `prompt:read` 显隐。
- 本计划书不含实现代码。

## Review Focus

- `PromptCreate.created_by` 与 `publish.published_by` 当前 API 未传入当前用户（Service 默认 `None`）；接入 `require_permission` 后应将当前登录用户标识（`username` 或 `id` 字符串，全项目统一）传给 Service 记录，避免审计字段长期为空。种子数据使用 `admin`。
- 版本快照不完整：`publish` 只快照 `content`，不包含 `variables`/`name`/`category`/`tags`；回滚只覆盖 `content` 与 `version`，不恢复变量定义。这是当前实现约定，本期保持；若业务要求完整快照需另行设计（记录为已知限制，不擅自改表）。
- 发布后继续编辑 `content` 会立即影响当前 Prompt 内容但未生成新版本，直到再次发布；界面上 `version` 与 `status` 仍显示上次发布状态，需在编辑器提示“有未发布修改”或至少明确 `status=published` 不等于内容已同步（后续可记录内容哈希，本期不新增字段）。
- 回滚后 `status` 保持原值（通常为 `published`）；如果对从未发布的 Prompt 发起回滚会因无版本而失败（`42002` 版本不存在），前端需在无版本时禁用回滚入口。
- 回滚请求使用 `version_id`（版本主键）而非版本号字符串；前端版本列表必须传 `PromptVersionRead.id`，不要误传 `version` 文本。
- 版本号递增 `_next_version` 只解析 `v<major>.<minor>`；非法历史版本号会回退到 `v1.0`，可能造成版本号重复，需保证初始版本与种子均为 `vX.Y` 格式。
- 并发发布：两个请求同时发布可能生成相同新版本号或双 `is_current`；在单事务内先清旧 `is_current` 再创建新版本，必要时依赖数据库事务隔离（本期单用户低并发，记录风险）。
- 删除 Prompt 级联删除所有 `prompt_versions`（ORM `delete-orphan` + 外键 `CASCADE`）；SQLite 外键 PRAGMA 需开启，且删除前确认弹窗提示“将删除全部版本且不可恢复”。
- 分页搜索字段与 `PromptRead` 转换：`tags`/`variables` 为 `None` 时返回 `[]`；`variables` 每项含 `name/type/description/default_value/required`。
- 变量定义与正文引用一致性：前端应提示正文使用 `{{变量名}}` 与变量列表对应关系，本期不做强校验。
- 路由顺序：`/{prompt_id}` 与 `/{prompt_id}/versions` 等按 FastAPI 标准匹配无冲突；`/prompts` 根路径精确匹配。

---

## 1. 模块概述

### 1.1 职责与边界

| 职责 | 说明 |
|------|------|
| Prompt CRUD | 创建、分页列表、详情、更新、删除 |
| 变量与标签 | 定义变量（name/type/description/default_value/required）与标签数组 |
| 版本管理 | 发布新版本快照、版本列表、回滚到历史版本 |
| 分类 | `category` 默认 `general`（如 customer_service/development/writing/translation） |

范围内：Prompt 模板与版本。范围外：Prompt 在线试运行/调试（依赖模型调用，未实现）、变量渲染引擎、版本 diff 对比后端计算、模板市场。

### 1.2 涉及文件

| 路径 | 角色 |
|------|------|
| `src/modules/prompt/model.py` | `Prompt`、`PromptVersion` |
| `src/modules/prompt/schema.py` | `PromptVariableSchema`、`PromptCreate`、`PromptUpdate`、`PromptRead`、`PromptVersionRead`、`PublishRequest`、`RollbackRequest` |
| `src/modules/prompt/repository.py` | `PromptRepository`、`PromptVersionRepository`（`clear_current`、`get_versions_by_prompt`） |
| `src/modules/prompt/service.py` | `PromptService`（CRUD、发布、回滚、版本号递增） |
| `src/modules/prompt/api.py` | 8 个路由 |
| `app/src/pages/prompt/List.tsx`、`Create.tsx`、`Versions.tsx` | Prompt 页面 |
| `docs/ui/v4_prompts.html` | 原型 |

## 2. 架构设计

### 2.1 后端分层

| 层 | 职责与约定 |
|----|-----------|
| `api.py` | 路由与 `get_prompt_service(db)`；8 个路由声明 `prompt:*` 权限；创建/发布传递当前用户标识 |
| `schema.py` | 请求/响应模型；`PublishRequest{changelog=""}`、`RollbackRequest{version_id:int}` |
| `service.py` | CRUD、发布（版本号递增、清当前、建快照、更新主表）、回滚（校验归属、覆盖内容、切当前）、版本列表 |
| `repository.py` | 分页搜索（`name` 等）、版本按 Prompt 查询（`id desc`）、`clear_current` |
| `model.py` | `Prompt` 与 `versions` 关系（`delete-orphan`、按 id 倒序、`selectin`） |

### 2.2 接口清单与权限码映射

| 方法 | 路径 | 权限码 | 请求/响应要点 |
|------|------|--------|---------------|
| POST | `/api/v1/prompts` | `prompt:create` | 请求 `PromptCreate`；响应 `PromptRead` |
| GET | `/api/v1/prompts` | `prompt:read` | 分页 `page/page_size/keyword`；响应 `PageResult<PromptRead>` |
| GET | `/api/v1/prompts/{prompt_id}` | `prompt:read` | 响应 `PromptRead` |
| PUT | `/api/v1/prompts/{prompt_id}` | `prompt:update` | 请求 `PromptUpdate`；响应 `PromptRead` |
| DELETE | `/api/v1/prompts/{prompt_id}` | `prompt:delete` | 级联删除版本；响应 `data: null` |
| POST | `/api/v1/prompts/{prompt_id}/publish` | `prompt:publish` | 请求 `{changelog}`；响应 `PromptRead`（新版本号、published） |
| GET | `/api/v1/prompts/{prompt_id}/versions` | `prompt:read` | 响应 `list<PromptVersionRead>`（id 倒序） |
| POST | `/api/v1/prompts/{prompt_id}/rollback` | `prompt:rollback` | 请求 `{version_id}`；响应 `PromptRead` |

### 2.3 关键业务流程

| 流程 | 规则 |
|------|------|
| 创建 | 写入 `name/description/category/tags/content/variables`，固定 `version=v0.1`、`status=draft`、`created_by=当前用户` |
| 更新 | 存在性检查（`42001`）→ 非 None 字段更新（name/description/category/tags/content/variables）→ 返回 |
| 发布 | 存在性检查 → 计算新版本号 → `clear_current(prompt_id)` → 新建 `PromptVersion(is_current=true, content=prompt.content, changelog, published_by=当前用户, published_at=now)` → 更新 `prompt.version/status=published` → 返回 |
| 回滚 | Prompt 存在 → 按 `version_id` 查版本并校验 `prompt_id` 归属（`42002`）→ `prompt.content=target.content`、`prompt.version=target.version` → `clear_current` → `target.is_current=true` → 返回 |
| 版本列表 | 按 `id` 倒序返回该 Prompt 全部版本（不存在 Prompt 时返回空列表，按当前实现） |
| 删除 | 存在性检查（`42001`）→ 删除；级联删除版本 |

### 2.4 前端架构

| 项 | 约定 |
|----|------|
| 页面组件 | `prompt/List.tsx`（`/prompts`）、`Create.tsx`（`/prompts/create`、`/prompts/:id/edit`）、`Versions.tsx`（`/prompts/:id/versions`） |
| 服务层 | `services/api/prompt.ts`、`services/types/prompt.ts` 镜像后端 Schema |
| 菜单权限 | “Prompt 管理”按 `prompt:read` 显隐；无权限直达显示占位 |
| 错误处理 | 发布/回滚失败展示业务 message；401/403 按统一约定处理 |

## 3. UI 设计

### 3.1 页面清单

| 路由 | 组件 | 原型 | 说明 |
|------|------|------|------|
| `/prompts` | `prompt/List.tsx` | `docs/ui/v4_prompts.html` | Prompt 列表 + 发布/删除/进入版本 |
| `/prompts/create` | `prompt/Create.tsx` | `docs/ui/v4_prompts.html`（编辑器） | 新建 Prompt |
| `/prompts/:id/edit` | `prompt/Create.tsx` | `docs/ui/v4_prompts.html`（编辑器） | 编辑 Prompt |
| `/prompts/:id/versions` | `prompt/Versions.tsx` | `docs/ui/v4_prompts.html`（版本抽屉/页） | 版本列表 + 回滚 |

### 3.2 列表页面设计

| 区块 | 内容与交互 |
|------|-----------|
| 页头 | 标题“Prompt 管理” + 主按钮“新建 Prompt” |
| 搜索栏 | 关键词（名称），防抖 500ms 或回车 |
| 表格列 | 名称、分类（徽标/文案映射）、版本号（如 `v1.2`）、变量数、标签（前 2 个 + `+N`）、状态（草稿/已发布徽标）、操作 |
| 操作列 | “编辑”、“发布”（弹窗填变更说明）、“版本”（跳版本页）、“删除”（确认弹窗） |
| 发布弹窗 | 显示当前版本号与预计新版本号、变更说明（changelog，可空）；提交 loading；成功后刷新行版本号与状态 |
| 删除确认 | 显示 Prompt 名称与“将删除全部历史版本且不可恢复”；红色确认按钮 |
| 状态 | 加载骨架、空态（“暂无 Prompt”+ 新建引导）、搜索无结果、错误重试、分页 |
| 权限 | 无 `prompt:read` 菜单隐藏 + 直达占位；写操作 403 统一提示 |

### 3.3 编辑器页面设计（`Create.tsx`）

| 区块 | 内容与交互 |
|------|-----------|
| 基本信息 | 名称（必填）、描述、分类（下拉或可输入，默认 `general`）、标签（标签输入组件，可增删） |
| 正文编辑 | 大文本区域（等宽字体），支持 `{{变量名}}` 语法；字数统计；编辑时 `version`/`status` 只读展示 |
| 变量定义 | 列表/表格：变量名、类型（string/number/boolean/text）、说明、默认值、是否必填；新增/删除变量行；变量名唯一校验；与正文引用不一致时给出非阻断提示 |
| 保存 | 新建/编辑共用表单；保存成功返回列表或停留并提示；未保存离开提示 |
| 状态 | 加载中（编辑回显）、保存中、保存失败错误提示、字段校验错误 |

### 3.4 版本页面设计（`Versions.tsx`）

| 区块 | 内容与交互 |
|------|-----------|
| 页头 | 标题“版本管理” + 返回 Prompt 列表 + 当前 Prompt 名称与当前版本 |
| 版本时间线/列表 | 版本号、是否当前（徽标）、变更说明、发布者、发布时间；操作“回滚到此版本” |
| 回滚确认 | 提示“将用该版本内容覆盖当前 Prompt（版本号回退为 vX.Y）”，确认后调回滚接口并刷新列表与当前标记 |
| 版本内容查看 | 展开/抽屉查看该版本 `content` 快照（只读、等宽字体） |
| 状态 | 加载骨架、空态（“尚未发布任何版本”）、错误重试、回滚中禁用 |

## 4. 数据库设计

### 4.1 概念模型（类图）

```mermaid
classDiagram
    class Prompt {
        +int id
        +string name
        +string description
        +string category
        +json tags
        +text content
        +json variables
        +string version
        +string status
        +string created_by
        +datetime created_at
        +datetime updated_at
    }
    class PromptVersion {
        +int id
        +int prompt_id
        +string version
        +text content
        +string changelog
        +bool is_current
        +string published_by
        +datetime published_at
        +datetime created_at
        +datetime updated_at
    }
    Prompt "1" *-- "0..*" PromptVersion : 版本快照
```

### 4.2 物理模型（ER 模型）

```mermaid
erDiagram
    PROMPTS {
        bigint id PK
        string name "Prompt 名称"
        string description "可空，最长500"
        string category "默认 general"
        json tags "可空，标签数组"
        text content "Prompt 正文"
        json variables "可空，变量定义数组"
        string version "默认 v0.1"
        string status "draft/published"
        string created_by "可空"
        datetime created_at
        datetime updated_at
    }
    PROMPT_VERSIONS {
        bigint id PK
        bigint prompt_id FK "prompts.id CASCADE"
        string version "版本号"
        text content "该版本内容快照"
        string changelog "可空，最长500"
        bool is_current "默认 false"
        string published_by "可空"
        datetime published_at "可空"
        datetime created_at
        datetime updated_at
    }
    PROMPTS ||--o{ PROMPT_VERSIONS : "版本快照 CASCADE"
```

### 4.3 表结构与数据规则

| 表 | 规则 |
|----|------|
| `prompts` | `name` String(200)；`description` String(500) 可空；`category` String(50) 默认 `general`；`tags`/`variables` JSON 可空；`content` Text；`version` String(50) 默认 `v0.1`；`status` String(50) 默认 `draft`；`created_by` String(100) 可空 |
| `prompt_versions` | `prompt_id` 外键 `CASCADE`；`version` String(50)；`content` Text；`changelog` String(500) 可空；`is_current` Boolean 默认 false；`published_by` String(100) 可空；`published_at` DateTime 可空 |
| 唯一当前版本 | 同一 `prompt_id` 至多一个 `is_current=true`，由发布/回滚事务维护 |
| 级联 | 删除 Prompt 删除全部版本 |

- V2 无表结构变更；种子数据 4 个 Prompt + 每个 1 个 `v1.0` 初始版本（见 `init_data.py`）。
- 建议索引：`prompt_versions.prompt_id`（如采纳，按 `database-plan.md` 迁移）。

## 5. 任务分解（Tasks）

### Task 1: Prompt 模块接口授权与审计字段设计确认

**Files:**
- Modify: `src/modules/prompt/api.py`（8 个路由声明 `prompt:*` 权限；创建/发布传递当前用户标识）
- Modify: `src/modules/prompt/service.py`（按需补充当前用户传递、版本归属校验、事务内发布）
- Test: `test/`（Prompt 接口权限、发布/回滚断言）
- Create: `docs/design/plans/prompt-plan.md`（本文件）

**Interfaces:**
- Consumes: `require_permission(permission_code: str)`、`PromptRepository`、`PromptVersionRepository.clear_current/get_versions_by_prompt`、`get_current_user`
- Produces: 8 个路由权限码（2.2 节）；创建 `created_by` 与发布 `published_by` 记录当前用户；发布/回滚业务规则

- [ ] **Step 1: 逐路由声明权限**

按 2.2 节为 8 个路由挂载 `require_permission`；`/publish` 用 `prompt:publish`、`/rollback` 用 `prompt:rollback`、`/versions` 用 `prompt:read`。

- [ ] **Step 2: 传递当前用户**

创建接口传 `current_user` 作为 `created_by`；发布接口传当前用户作为 `published_by`；统一使用 `username`（与种子数据 `admin` 一致）或 `id` 字符串（全项目一致即可）。

- [ ] **Step 3: 核对发布/回滚规则**

确认版本号递增、`clear_current` 与新建版本在同一事务；回滚校验 `target.prompt_id == prompt_id`；回滚后仅一个 `is_current`。

- [ ] **Step 4: 验证**

- 未登录 → 401；viewer 仅 GET 类（列表/详情/版本）200，写与发布/回滚 403；operator/admin 全通。
- 发布后版本号递增（如 `v1.0`→`v1.1`）、状态 `published`、旧版本 `is_current=false`、新版本 `is_current=true`。
- 回滚到旧版本后 Prompt 内容与版本号恢复、`is_current` 切换正确；跨 Prompt 的 `version_id` 返回 `42002`。
- 删除 Prompt 后版本记录被清理；不存在返回 `42001`。
- 运行 `pytest` 通过。

- [ ] **Step 5: 提交**

提交后端改动与测试，提交信息由用户指定。

### Task 2: Prompt 页面原型与前端设计落位

**Files:**
- Modify: `docs/ui/v4_prompts.html`（列表、发布弹窗、编辑器、变量定义、版本列表/回滚确认）
- Review/Modify: `app/src/pages/prompt/List.tsx`、`Create.tsx`、`Versions.tsx`；`app/src/services/api/prompt.ts`、`types/prompt.ts`
- Create: `docs/design/plans/prompt-plan.md` 第 3 章（已完成初稿）

**Interfaces:**
- Consumes: 本文 2.2 节接口约定、`ui-design-plan.md` 2.4 节组件规范
- Produces: Prompt 列表/编辑器/版本页规格与交互；按 `prompt:read` 的菜单显隐行为

- [ ] **Step 1: 完善原型**

在 `v4_prompts.html` 补齐列表（分类/版本/变量数/标签/状态）、发布弹窗、编辑器（正文 + 变量表 + 未保存提示）、版本列表（当前徽标、发布者、时间、内容查看、回滚确认）、删除确认与空/加载/错误态。

- [ ] **Step 2: 核对前端页面**

字段、变量定义、发布/回滚调用（回滚传 `version_id`）、缺少版本时禁用回滚、403 提示与原型一致。

- [ ] **Step 3: 验证**

`cd app && npm run lint`、`cd app && npm run build` 通过；手工以 admin/viewer/operator 走查列表、创建/编辑、发布、查看版本、回滚、删除与 403。

- [ ] **Step 4: 提交**

提交原型与前端改动，提交信息由用户指定。

## 6. 验收标准

- [ ] 8 个路由权限声明与 `rbac-plan.md` 6.3.6 节一致；viewer 仅读、operator/admin 全通。
- [ ] 创建/更新的 `created_by`、发布的 `published_by` 记录当前用户；发布生成快照且唯一的 `is_current`。
- [ ] 回滚按 `version_id` 校验归属并恢复 `content`/`version`；不存在返回 `42001`/`42002`。
- [ ] Prompt 页面与原型覆盖列表、搜索、分页、编辑器、变量定义、发布、版本列表、回滚确认及各类状态。
- [ ] 数据库设计仅复用 `prompts`、`prompt_versions` 及级联关系，字段与 `database-plan.md` 一致。
