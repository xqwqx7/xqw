# 模型供应商模块设计计划书（provider-plan）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 文档版本：V1.0 ｜ 编写日期：2026-12-17 ｜ 状态：待评审
> 需求依据：`docs/prd/PROJECT_SPEC_V2.md`（V2.0）第 5.2–5.4、7、8、9.2、10 章
> 关联计划：`architecture-plan.md`、`rbac-plan.md`、`database-plan.md`、`ui-design-plan.md`、`model-plan.md`
> 文档性质：**设计计划书，不含实现代码**。

**Goal:** 设计模型供应商模块（供应商 CRUD + 连接测试）的架构、页面 UI 与数据模型，并按 `provider:*` 权限码完成接口授权声明。

**Architecture:** 后端 `src/modules/provider/` 五件套提供 `/api/v1/providers` 下的 6 个路由；供应商是模型的归属方（`models.provider_id` 外键 `CASCADE`），新建默认 `status="disconnected"`，连接测试成功/失败更新为 `connected`/`error`。前端页面 `model/Providers.tsx`（`/models/providers`），以列表 + 新建/编辑弹窗 + 测试连接构成；`ProviderRead` 返回 `model_count` 关联模型数，不返回 `api_key`。数据库复用 `model_providers`，V2 无结构变更；`init_data.py` 幂等写入 5 个演示供应商。

**Tech Stack:** FastAPI、SQLAlchemy 2.0 Async、Pydantic v2、React 19、Tailwind/shadcn。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`

## 全局约束（Global Constraints）

- 权限码：`provider:create`、`provider:read`、`provider:update`、`provider:delete`、`provider:test`，共 5 个；`admin`、`operator` 全有，`viewer` 仅 `provider:read`。
- 供应商名称唯一（创建时查重，重复返回业务码 `40001`）；删除供应商级联删除其下模型（前端二次确认需提示影响）。
- `api_key` 仅写入/更新时接收，任何读取响应（`ProviderRead`）不得返回明文 `api_key`。
- 供应商类型枚举：`openai`/`anthropic`/`aliyun`/`azure`/`local`/`custom`；状态：`connected`/`disconnected`/`error`。
- 连接测试：`POST /api/v1/providers/{id}/test` 返回 `{success, message, latency_ms?}` 并更新 `status`。
- 前端仅 PC；供应商管理入口位于“模型管理”菜单下（`/models/providers`），页面可见性受 `provider:read` 约束（见 `ui-design-plan.md` 4.2 节）。
- 本计划书不含实现代码。

## Review Focus

- 删除供应商会级联删除其全部模型，且被 Agent 绑定的模型删除后 Agent `model_id` 置空：确认弹窗必须写明“将同时删除 N 个模型”，并提供明确的模型数量；后端删除前应统计模型数或返回影响提示。
- `api_key` 安全：当前 `ProviderRead` 不含 `api_key`，更新接口 `ProviderUpdate.api_key` 可选；前端编辑时留空表示不修改（需与后端 `None` 语义一致），不得在响应或日志中回显明文密钥。PRD 12 章记录的“viewer 可读 provider api_key”风险在本设计下通过响应字段裁剪规避，后续如增加字段必须脱敏。
- 供应商名称唯一性：数据库层没有唯一约束（`model_providers.name` 非 unique），仅 Service 层查重；并发创建可能产生重名，评估是否补充唯一约束（V2 不改表，记录为已知项）。
- 连接测试当前为模拟实现（固定返回成功并置 `connected`）；不得让“测试成功”误导为真实可达；实施时保留 TODO 标注，前端展示“连接成功/失败”与延迟，不依赖测试结果做删除等破坏性操作。
- 状态字段由系统维护：创建时不允许客户端直接设置 `status`；更新接口也不包含 `status`。
- 更新接口使用 `is not None` 判断，空字符串会覆盖；前端做必填校验（name/type/endpoint）。
- 供应商列表分页搜索字段以 `name` 为主；`model_count` 需要在 Service 层统计并填入，未统计时默认 0，不得为 null。
- 页面路由 `/models/providers` 与 `/models/:id/edit` 不冲突；前端路由顺序保持 `/models/providers` 在前或精确匹配。
- `provider:read` 对应的菜单项是“模型管理”下的子页面，operator/viewer 都具备 `provider:read`（operator 全有、viewer 只读），不存在只有 `model:read` 而无 `provider:read` 的内置角色；若自定义角色仅授 `model:read`，模型管理菜单可见但供应商页需按 `provider:read` 做页内权限提示。

---

## 1. 模块概述

### 1.1 职责与边界

| 职责 | 说明 |
|------|------|
| 供应商管理 | 创建、分页列表、详情、更新、删除 |
| 连接测试 | 测试供应商端点连通性并更新状态 |
| 模型归属 | 作为模型的上游，提供 `model_count` 统计 |

范围内：供应商 CRUD 与连接测试。范围外：真实 SDK 连通性校验实现细节、密钥加密存储（当前明文/后续加密，PRD 已知项）、供应商配额与计费。

### 1.2 涉及文件

| 路径 | 角色 |
|------|------|
| `src/modules/provider/model.py` | `ModelProvider` |
| `src/modules/provider/schema.py` | `ProviderCreate`、`ProviderUpdate`、`ProviderRead` |
| `src/modules/provider/repository.py` | `ProviderRepository`（`get_by_name`、`search_page`） |
| `src/modules/provider/service.py` | `ProviderService`（查重、连接测试、级联影响） |
| `src/modules/provider/api.py` | 6 个路由 |
| `app/src/pages/model/Providers.tsx` | 供应商管理页 |
| `docs/ui/v3_models.html` | 原型（供应商分区） |

## 2. 架构设计

### 2.1 后端分层

| 层 | 职责与约定 |
|----|-----------|
| `api.py` | 路由与 `get_provider_service(db)`；6 个路由声明 `provider:*` 权限 |
| `schema.py` | `ProviderCreate{name,type,endpoint,api_key?,description?}`、`ProviderUpdate` 全字段可选、`ProviderRead{id,name,type,status,endpoint,description,model_count}` |
| `service.py` | 创建查重（`40001`）、存在性检查（`40002`）、仅非 None 字段更新、连接测试状态更新、删除影响统计 |
| `repository.py` | 名称查询、分页搜索（`name`）、基础 CRUD |
| `model.py` | `ModelProvider`（不修改字段） |

### 2.2 接口清单与权限码映射

| 方法 | 路径 | 权限码 | 请求/响应要点 |
|------|------|--------|---------------|
| POST | `/api/v1/providers` | `provider:create` | 请求 `ProviderCreate`；响应 `ProviderRead`，初始 `status=disconnected` |
| GET | `/api/v1/providers` | `provider:read` | 分页 `page/page_size/keyword`；响应 `PageResult<ProviderRead>` |
| GET | `/api/v1/providers/{provider_id}` | `provider:read` | 响应 `ProviderRead`（不含 `api_key`） |
| PUT | `/api/v1/providers/{provider_id}` | `provider:update` | 请求 `ProviderUpdate`（可选字段）；响应 `ProviderRead` |
| DELETE | `/api/v1/providers/{provider_id}` | `provider:delete` | 级联删除其下模型；响应 `data: null` |
| POST | `/api/v1/providers/{provider_id}/test` | `provider:test` | 响应 `{success: bool, message: str, latency_ms?: int}`；更新 `status` |

### 2.3 关键业务流程

| 流程 | 规则 |
|------|------|
| 创建供应商 | 按名称查重 → 写入（`status="disconnected"`）→ 返回 `ProviderRead`（`model_count=0`） |
| 更新供应商 | 存在性检查 → 仅更新非 None 的 name/type/endpoint/api_key/description → 返回 |
| 删除供应商 | 存在性检查 → （前端确认影响范围）→ 删除；其下模型级联删除，Agent 绑定置空 |
| 连接测试 | 读取供应商 → 调用测试逻辑（当前模拟）→ 成功置 `connected` / 失败置 `error` → 返回成功标记、消息与延迟 |
| 列表/详情 | 分页关键词匹配；`model_count` 由 Service 统计关联模型数量填入 |

### 2.4 前端架构

| 项 | 约定 |
|----|------|
| 页面组件 | `model/Providers.tsx`（`/models/providers`） |
| 服务层 | `services/api/model.ts` / 对应 provider 方法；类型镜像 `ProviderCreate/Update/Read` |
| 路由 | `/models/providers` 置于模型子路由中；从模型列表页提供“供应商管理”入口 |
| 权限 | 菜单“模型管理”需 `model:read`；页面数据请求受 `provider:read` 约束（无权限时 403 统一提示） |

## 3. UI 设计

### 3.1 页面清单

| 路由 | 组件 | 原型 | 说明 |
|------|------|------|------|
| `/models/providers` | `model/Providers.tsx` | `docs/ui/v3_models.html` 供应商分区（需补充） | 供应商列表 + 新建/编辑弹窗 + 测试连接 |

### 3.2 供应商管理页面设计

| 区块 | 内容与交互 |
|------|-----------|
| 页头 | 标题“供应商管理” + 返回“模型管理”链接 + 主按钮“新建供应商” |
| 搜索栏 | 关键词（供应商名称），防抖 500ms 或回车 |
| 表格列 | 供应商名称、类型（徽标：OpenAI/Anthropic/阿里云/自定义等映射文案）、端点（截断 + title 完整）、状态（已连接/未连接/异常徽标）、模型数、操作 |
| 操作列 | “测试连接”（loading 态，展示成功/失败与延迟）、“编辑”、“删除” |
| 新建/编辑弹窗 | 名称、类型（下拉：openai/anthropic/aliyun/azure/local/custom）、API 端点、API Key（密码框；编辑时占位“留空则不修改”）、描述；必填校验；提交 loading；服务端错误展示 |
| 删除确认 | 显示供应商名称与关联模型数量；文案“删除后其下 N 个模型将一并删除，绑定这些模型的 Agent 将解除模型绑定”；红色确认按钮 |
| 状态 | 加载骨架、空态（“暂无供应商”+ 新建引导）、搜索无结果、请求失败重试、分页 |
| 权限 | 无 `provider:read` 时页面渲染无权限占位；写操作 403 统一提示（按钮不隐藏，F2 范围外） |

### 3.3 原型要求

- 在 `v3_models.html` 中区分“模型列表”与“供应商管理”两个视图（标签页或独立区块）。
- 覆盖连接测试 loading/成功/失败三种静态演示；API Key 仅显示掩码（如 `sk-****-key`）或“已配置”。

## 4. 数据库设计

### 4.1 概念模型（类图）

```mermaid
classDiagram
    class ModelProvider {
        +int id
        +string name
        +string type
        +string status
        +string endpoint
        +string api_key
        +string description
        +datetime created_at
        +datetime updated_at
    }
    class LLMModel {
        +int id
        +string name
        +string model_id
        +int provider_id
        +string status
        +bool is_default
    }
    ModelProvider "1" -- "0..*" LLMModel : 提供（provider_id CASCADE）
```

### 4.2 物理模型（ER 模型）

```mermaid
erDiagram
    MODEL_PROVIDERS {
        bigint id PK
        string name "供应商名称"
        string type "openai/anthropic/aliyun/azure/local/custom"
        string status "connected/disconnected/error，默认 disconnected"
        string endpoint "API 端点，最长500"
        text api_key "可空，不对外返回"
        string description "可空，最长500"
        datetime created_at
        datetime updated_at
    }
    MODELS {
        bigint id PK
        string name
        string model_id UK
        bigint provider_id FK "model_providers.id CASCADE"
        string status
        bool is_default
        datetime created_at
        datetime updated_at
    }
    MODEL_PROVIDERS ||--o{ MODELS : "提供模型"
```

### 4.3 表结构与数据规则

| 字段 | 类型/长度 | 可空 | 默认 | 说明 |
|------|-----------|------|------|------|
| `name` | String(100) | 否 | — | 供应商名称；Service 层查重（无数据库唯一约束） |
| `type` | String(50) | 否 | — | 6 种类型 |
| `status` | String(50) | 否 | `disconnected` | 连接状态，由创建/测试维护 |
| `endpoint` | String(500) | 否 | — | API 端点地址 |
| `api_key` | Text | 是 | — | API 密钥；响应不返回 |
| `description` | String(500) | 是 | — | 描述 |
| 外键 | `models.provider_id` | — | — | 引用 `model_providers.id`，删除级联删除模型 |

- V2 无表结构变更；种子数据 5 个演示供应商（OpenAI、Anthropic、阿里云通义千问、智谱AI、DeepSeek，见 `init_data.py`）。
- 建议索引：`models.provider_id`（如采纳，按 `database-plan.md` 迁移）。

## 5. 任务分解（Tasks）

### Task 1: 供应商模块接口授权与业务设计确认

**Files:**
- Modify: `src/modules/provider/api.py`（6 个路由声明 `provider:*` 权限）
- Modify: `src/modules/provider/service.py`（删除影响统计、按需状态校验）
- Test: `test/`（供应商接口权限与响应字段断言）
- Create: `docs/design/plans/provider-plan.md`（本文件）

**Interfaces:**
- Consumes: `require_permission(permission_code: str)`、`ProviderRepository.get_by_name/search_page`
- Produces: 6 个路由权限码（2.2 节）；`ProviderRead` 不暴露 `api_key` 的响应约定；连接测试返回结构 `{success, message, latency_ms?}`

- [ ] **Step 1: 逐路由声明权限**

按 2.2 节为 6 个路由挂载对应 `require_permission`；`POST /{provider_id}/test` 使用 `provider:test`。

- [ ] **Step 2: 核对响应脱敏**

确认 `ProviderRead` 不包含 `api_key`；列表/详情/更新响应均不返回明文密钥；日志不打印 `api_key`。

- [ ] **Step 3: 补充删除提示数据**

删除前可返回/提供关联模型数量（或在详情响应 `model_count` 中已有），供前端确认弹窗展示；删除保持级联行为。

- [ ] **Step 4: 验证**

- 未登录 → 401；viewer 读 → 200、写与 test → 403；operator/admin → 全通。
- 创建重名返回 `40001`；更新不传 `api_key` 时原值保留；响应无 `api_key`。
- 测试连接成功置 `connected`，失败置 `error`（可通过模拟错误验证）。
- 删除供应商后其模型被删除，关联 Agent 的 `model_id` 为空（SQLite 需先开启外键 PRAGMA）。
- 运行 `pytest` 通过。

- [ ] **Step 5: 提交**

提交后端改动与测试，提交信息由用户指定。

### Task 2: 供应商管理页面原型与前端设计落位

**Files:**
- Modify: `docs/ui/v3_models.html`（供应商分区、新建/编辑弹窗、测试连接、删除确认）
- Review/Modify: `app/src/pages/model/Providers.tsx`、`app/src/services/api/model.ts`、`app/src/services/types/model.ts`
- Create: `docs/design/plans/provider-plan.md` 第 3 章（已完成初稿）

**Interfaces:**
- Consumes: 本文 2.2 节接口约定、`ui-design-plan.md` 2.4 节组件规范、`model-plan.md` 模型页入口
- Produces: 供应商页列表/弹窗/测试状态交互规范；`/models/providers` 路由设计

- [ ] **Step 1: 完善原型**

在 `v3_models.html` 增加供应商管理视图：搜索、表格（状态徽标、模型数）、分页、新建/编辑弹窗（API Key 密码框与“留空不修改”）、测试连接 loading/成功/失败、删除确认（含模型数量提示）、空/加载/错误态。

- [ ] **Step 2: 核对前端页面**

字段、脱敏、测试连接交互、403 提示与原型一致；`/models/providers` 路由可达且不与 `/models/:id/edit` 冲突。

- [ ] **Step 3: 验证**

`cd app && npm run lint`、`cd app && npm run build` 通过；手工以 admin/viewer/operator 走查列表、创建、编辑（不改密钥）、测试连接、删除与 403。

- [ ] **Step 4: 提交**

提交原型与前端改动，提交信息由用户指定。

## 6. 验收标准

- [ ] 6 个路由权限声明与 `rbac-plan.md` 6.3.4 节一致；viewer 仅读、operator/admin 全通。
- [ ] `ProviderRead` 不含 `api_key`；更新留空不覆盖原密钥。
- [ ] 创建重名返回 `40001`；不存在供应商返回 `40002`；连接测试返回 success/message 并更新状态。
- [ ] 删除供应商前有模型数量提示；级联删除行为符合 `database-plan.md`。
- [ ] 供应商管理页面与原型覆盖列表、搜索、分页、新建/编辑、测试连接、删除确认及各类状态。
- [ ] 数据库设计仅复用 `model_providers` 及其与 `models` 的外键关系，字段与 `database-plan.md` 一致。
