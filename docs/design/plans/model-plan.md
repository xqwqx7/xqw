# 模型模块设计计划书（model-plan）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 文档版本：V1.0 ｜ 编写日期：2026-12-17 ｜ 状态：待评审
> 需求依据：`docs/prd/PROJECT_SPEC_V2.md`（V2.0）第 5.2–5.4、7、8、9.2、10 章
> 关联计划：`architecture-plan.md`、`rbac-plan.md`、`database-plan.md`、`ui-design-plan.md`、`provider-plan.md`、`agent-plan.md`
> 文档性质：**设计计划书，不含实现代码**。

**Goal:** 设计模型管理模块（模型 CRUD + 按供应商筛选）的架构、页面 UI 与数据模型，并按 `model:*` 权限码完成接口授权声明；明确 `model:test` 权限码保留但当前无对应后端路由的现状。

**Architecture:** 后端 `src/modules/model/` 五件套提供 `/api/v1/models` 下的 5 个路由；模型归属供应商（`provider_id` 外键 `CASCADE`），可被 Agent 绑定（`agents.model_id` 外键 `SET NULL`）；`capabilities` 以逗号分隔字符串存储，`ModelRead` 转换为 `list[str]` 并补充 `provider_name`；`is_default` 全局至多一个，创建/更新为默认时在同一事务内取消旧默认。前端页面 `model/List.tsx`（`/models`）、`model/Create.tsx`（新建/编辑）、`model/Test.tsx`（连通测试页）与 `model/Providers.tsx`（供应商管理，见 `provider-plan.md`）。数据库复用 `models`、`model_providers`，V2 无结构变更；种子数据 10 个演示模型。

**Tech Stack:** FastAPI、SQLAlchemy 2.0 Async、Pydantic v2、React 19、Tailwind/shadcn。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`

## 全局约束（Global Constraints）

- 权限码：`model:create`、`model:read`、`model:update`、`model:delete`、`model:test`（预留），共 5 个；`admin`、`operator` 全有，`viewer` 仅 `model:read`。
- `models.model_id` 全局唯一；重复返回业务码 `41001`；供应商不存在返回 `41002`；模型不存在 `41003`。
- `provider_id` 必填且必须为已存在供应商；不支持修改模型所属供应商（`ModelUpdate` 无 `provider_id`）。
- `is_default` 业务上全局至多一个为 true；设置默认时取消其他模型默认标记。
- `capabilities` 以逗号分隔存储；对外返回数组；空值返回 `[]`。
- 金额字段 `input_price`/`output_price` 为每 1K tokens 价格，`Numeric(10,6)`，`currency` 默认 `USD`。
- 前端仅 PC；模型管理菜单位于侧边栏“模型管理”，按 `model:read` 显隐。
- 本计划书不含实现代码。

## Review Focus

- `POST /api/v1/models/{id}/test` 当前后端**未实现**，前端已有 `/models/:id/test` 页面与 `model:test` 权限码。本期不虚构后端路由：页面对无接口可调时的表现需明确（提示“模型连通测试接口暂未开放”或隐藏测试入口），并在后续补齐路由时按 `model:test` 授权；不得前端伪造成功结果。
- 模型唯一标识 `model_id` 大小写敏感（如 `gpt-4o` 与 `GPT-4o` 视为不同）；前端提示统一使用供应商官方标识；唯一性依赖数据库唯一约束 + Service 查重。
- 默认模型切换事务：创建/更新 `is_default=true` 时先取消旧默认再设置新默认；若同一次请求失败需回滚，避免出现零个或多个默认模型（允许零个）。
- 更新接口 `ModelUpdate` 不含 `model_id` 与 `provider_id`，不能通过更新改归属；前端编辑表单对应字段置为只读。
- 删除模型后 `agents.model_id` 通过 `ON DELETE SET NULL` 置空；SQLite 需开启外键 PRAGMA 才生效，否则 Agent 会保留悬空 `model_id`，读取详情/列表时需能容忍无效关联（或修复数据）。
- `capabilities` 参数解析：输入数组转逗号拼接，`[]` 存为 `NULL`/空；读取时 `None` 返回 `[]`，并去除空项。
- 价格精度：响应通过 `float(Numeric)` 返回，前端展示保留 2–6 位小数按统一规则；避免在浮点误差下把“免费 0”显示为异常。
- 按 `provider_id` 筛选时当前实现不走分页（返回 `page=1`、`page_size=len(items)`）；前端分页组件需兼容该返回，避免显示错误总页数。
- 模型列表与供应商管理页面共享“模型管理”菜单；供应商页受 `provider:read` 约束，普通模型页受 `model:read` 约束。
- 种子数据 10 个模型包含 GPT-4o（默认模型），模型标识与供应商 id 对应关系以 `init_data.py` 为准。

---

## 1. 模块概述

### 1.1 职责与边界

| 职责 | 说明 |
|------|------|
| 模型管理 | 添加、分页列表/筛选、详情、更新、删除 |
| 默认模型 | 全局默认模型标记互斥切换 |
| 能力与价格 | 能力标签、上下文长度、输入/输出价格与货币 |
| 连通测试 | `model:test` 权限码预留；真实测试接口未实现（见 Review Focus） |

范围内：模型 CRUD 与供应商关联。范围外：真实模型调用/连通性测试实现（后续迭代）、模型计费账单、模型能力自动探测。

### 1.2 涉及文件

| 路径 | 角色 |
|------|------|
| `src/modules/model/model.py` | `LLMModel`、`ModelProvider` 关系 |
| `src/modules/model/schema.py` | `ModelCreate`、`ModelUpdate`、`ModelRead` |
| `src/modules/model/repository.py` | `ModelRepository`（`get_by_model_id`、`get_default_model`、`get_by_provider`、`search_page`） |
| `src/modules/model/service.py` | `ModelService`（唯一性、供应商校验、默认切换、`_to_read`） |
| `src/modules/model/api.py` | 5 个路由 |
| `app/src/pages/model/List.tsx`、`Create.tsx`、`Test.tsx` | 模型页面 |
| `docs/ui/v3_models.html` | 原型 |

## 2. 架构设计

### 2.1 后端分层

| 层 | 职责与约定 |
|----|-----------|
| `api.py` | 路由与 `get_model_service(db)`；5 个路由声明 `model:*` 权限；列表支持 `provider_id` 查询参数 |
| `schema.py` | `ModelCreate{name,model_id,provider_id,capabilities[],context_length,input_price,output_price,currency,is_default,description?}`、`ModelUpdate`（除 model_id/provider_id 外可选）、`ModelRead`（含 `provider_name`、数组能力、float 价格） |
| `service.py` | `model_id` 查重（`41001`）、供应商存在校验（`41002`）、默认互斥、ORM→Read 转换 |
| `repository.py` | 按 model_id / 默认 / 供应商查询、分页搜索（`name`、`model_id`） |
| `model.py` | `LLMModel` 与 `provider` 关系（`selectin`，不修改字段） |

### 2.2 接口清单与权限码映射

| 方法 | 路径 | 权限码 | 请求/响应要点 |
|------|------|--------|---------------|
| POST | `/api/v1/models` | `model:create` | 请求 `ModelCreate`；响应 `ModelRead` |
| GET | `/api/v1/models` | `model:read` | 参数 `page/page_size/keyword` + 可选 `provider_id`；响应 `PageResult<ModelRead>` |
| GET | `/api/v1/models/{model_id}` | `model:read` | 响应 `ModelRead` |
| PUT | `/api/v1/models/{model_id}` | `model:update` | 请求 `ModelUpdate`；响应 `ModelRead` |
| DELETE | `/api/v1/models/{model_id}` | `model:delete` | 响应 `data: null`，message “删除成功” |
| （预留）POST | `/api/v1/models/{model_id}/test` | `model:test` | 当前无此路由；未来实现时用于连通测试 |

### 2.3 关键业务流程

| 流程 | 规则 |
|------|------|
| 添加模型 | `model_id` 查重 → 校验供应商存在 → 若 `is_default` 取消旧默认 → 写库（capabilities 逗号拼接）→ 返回 `ModelRead` |
| 更新模型 | 存在性检查 → 非 None 字段更新（name/capabilities/context_length/status/价格/currency/is_default/description）→ 若设为默认先取消旧默认 → 返回 |
| 删除模型 | 存在性检查 → 删除 → Agent 绑定置空（外键 SET NULL） |
| 列表 | 无 `provider_id`：关键词分页搜索；有 `provider_id`：按供应商全量返回 |
| 详情/响应转换 | `provider_name` 取关联供应商名（空则 `""`）；`capabilities` 字符串按逗号切分（空则 `[]`） |

### 2.4 前端架构

| 项 | 约定 |
|----|------|
| 页面组件 | `model/List.tsx`（`/models`）、`Create.tsx`（`/models/create`、`/models/:id/edit`）、`Test.tsx`（`/models/:id/test`）、`Providers.tsx`（`/models/providers`） |
| 服务层 | `services/api/model.ts`、`services/types/model.ts` 镜像后端 Schema |
| 菜单权限 | “模型管理”按 `model:read` 显隐；模型新建/编辑页受同菜单控制 |
| 测试页 | 因后端无 `/models/{id}/test` 路由，页面展示“接口暂未开放”说明或隐藏入口（按 Review Focus 决定），不得伪造成功 |

## 3. UI 设计

### 3.1 页面清单

| 路由 | 组件 | 原型 | 说明 |
|------|------|------|------|
| `/models` | `model/List.tsx` | `docs/ui/v3_models.html` | 模型列表 + 筛选 + 操作 |
| `/models/create` | `model/Create.tsx` | `docs/ui/v3_models.html`（表单） | 添加模型 |
| `/models/:id/edit` | `model/Create.tsx` | `docs/ui/v3_models.html`（表单） | 编辑模型 |
| `/models/:id/test` | `model/Test.tsx` | `docs/ui/v3_models.html`（测试视图） | 连通测试（接口待实现） |
| `/models/providers` | `model/Providers.tsx` | `docs/ui/v3_models.html`（供应商分区） | 供应商管理，详见 `provider-plan.md` |

### 3.2 模型列表页面设计

| 区块 | 内容与交互 |
|------|-----------|
| 页头 | 标题“模型管理” + 次级按钮“供应商管理” + 主按钮“添加模型” |
| 筛选栏 | 关键词（名称/Model ID）+ 供应商下拉（“全部供应商”/各供应商名）；切换即筛选（可配合查询按钮） |
| 表格列 | 模型名称、Model ID（等宽）、供应商、能力（标签：function_call/vision/streaming）、上下文长度（如 `128K` 格式化或数字）、价格（输入/输出 每1K tokens，带货币）、状态徽标、操作 |
| 操作列 | “编辑”、“删除”；默认模型显示“默认”徽标；“测试”入口视后端接口状态展示（提示暂未开放或隐藏） |
| 添加/编辑表单 | 模型名称、Model ID（编辑只读）、供应商下拉（编辑只读）、能力多选/标签输入（function_call、vision、streaming 可自由输入）、上下文长度（数字，默认 4096）、输入价格、输出价格、货币（USD/CNY）、设为默认（开关）、描述；必填与数值校验；提交 loading；错误置顶 |
| 删除确认 | 显示模型名称与“删除后绑定该模型的 Agent 将解除绑定”提示；红色确认按钮 |
| 状态 | 加载骨架、空态（“暂无模型”+ 添加引导）、筛选无结果、错误重试、分页（`provider_id` 筛选时展示全量结果，不显示不可信分页） |
| 权限 | 无 `model:read` 菜单隐藏且直达显示无权限占位；写操作 403 统一提示 |

### 3.3 测试页设计（接口未实现期间）

- 路由存在但后端无对应接口：页面显示说明“模型连通测试接口尚未开放”，展示模型基本信息（名称、Model ID、供应商、端点可在供应商页查看），不发出不存在的 API 调用。
- 后续实现 `POST /models/{id}/test` 后，补充“发起测试”按钮、loading、成功（延迟/响应示例）与失败原因展示；权限码固定为 `model:test`。

## 4. 数据库设计

### 4.1 概念模型（类图）

```mermaid
classDiagram
    class LLMModel {
        +int id
        +string name
        +string model_id
        +int provider_id
        +string capabilities
        +int context_length
        +string status
        +decimal input_price
        +decimal output_price
        +string currency
        +bool is_default
        +string description
        +datetime created_at
        +datetime updated_at
    }
    class ModelProvider {
        +int id
        +string name
        +string type
        +string endpoint
    }
    class Agent {
        +int id
        +string name
        +int model_id
    }
    ModelProvider "1" -- "0..*" LLMModel : 提供（CASCADE）
    LLMModel "0..1" -- "0..*" Agent : 被绑定（SET NULL）
```

### 4.2 物理模型（ER 模型）

```mermaid
erDiagram
    MODELS {
        bigint id PK
        string name "显示名称"
        string model_id UK "模型标识符唯一"
        bigint provider_id FK "model_providers.id CASCADE"
        string capabilities "可空，逗号分隔"
        int context_length "默认4096"
        string status "available/unavailable/rate_limited"
        decimal input_price "Numeric(10,6)"
        decimal output_price "Numeric(10,6)"
        string currency "默认USD"
        bool is_default "默认false"
        text description "可空"
        datetime created_at
        datetime updated_at
    }
    MODEL_PROVIDERS {
        bigint id PK
        string name
        string type
        string status
        string endpoint
        text api_key "可空"
        string description "可空"
        datetime created_at
        datetime updated_at
    }
    AGENTS {
        bigint id PK
        string name
        bigint model_id FK "models.id SET NULL，可空"
        datetime created_at
        datetime updated_at
    }
    MODEL_PROVIDERS ||--o{ MODELS : "提供模型"
    MODELS |o--o{ AGENTS : "被 Agent 绑定"
```

### 4.3 表结构与数据规则

| 字段 | 类型/长度 | 可空 | 默认 | 说明 |
|------|-----------|------|------|------|
| `name` | String(100) | 否 | — | 模型显示名称 |
| `model_id` | String(100) | 否 | — | 唯一索引；模型标识符 |
| `provider_id` | BigInteger | 否 | — | 外键 `model_providers.id`，`CASCADE` |
| `capabilities` | String(500) | 是 | — | 逗号分隔能力标签 |
| `context_length` | Integer | 否 | 4096 | 上下文窗口 |
| `status` | String(50) | 否 | `available` | 模型状态 |
| `input_price` / `output_price` | Numeric(10,6) | 否 | 0 | 每 1K tokens 价格 |
| `currency` | String(10) | 否 | `USD` | 货币单位 |
| `is_default` | Boolean | 否 | false | 默认模型标记 |
| `description` | Text | 是 | — | 描述 |

- V2 无表结构变更；种子数据 10 个演示模型（`init_data.py` 的 `MODEL_DEFS`）。
- 建议索引：`models.provider_id`、`agents.model_id`（如采纳，按 `database-plan.md` 迁移）。

## 5. 任务分解（Tasks）

### Task 1: 模型模块接口授权与业务设计确认

**Files:**
- Modify: `src/modules/model/api.py`（5 个路由声明 `model:*` 权限）
- Modify: `src/modules/model/service.py`（按需补充默认互斥事务一致性、能力字符串清洗）
- Test: `test/`（模型接口权限、默认模型互斥、供应商校验断言）
- Create: `docs/design/plans/model-plan.md`（本文件）

**Interfaces:**
- Consumes: `require_permission(permission_code: str)`、`ProviderRepository.get_by_id`、`ModelRepository.get_default_model/get_by_provider/search_page`
- Produces: 5 个路由权限码（2.2 节）；`ModelRead` 转换规则；默认模型互斥规则；`model:test` 预留说明

- [ ] **Step 1: 逐路由声明权限**

按 2.2 节为 5 个路由挂载 `require_permission`；确认 `/models/{model_id}` 与路由顺序无冲突。

- [ ] **Step 2: 核对业务规则**

确认 `model_id` 查重、供应商存在校验、默认模型互斥、capabilities 转换、按供应商筛选返回结构；按 Review Focus 修复或记录问题。

- [ ] **Step 3: 明确测试接口现状**

确认后端不新增 `/models/{id}/test` 路由；在代码 TODO/文档中记录 `model:test` 权限码保留；前端测试页按 3.3 节处理。

- [ ] **Step 4: 验证**

- 未登录 → 401；viewer 读 200、写 403；operator/admin 全通。
- 重复 `model_id` → `41001`；无效 `provider_id` → `41002`；不存在模型 → `41003`。
- 连续将两个模型设为默认，最终仅后一个 `is_default=true`。
- 按 `provider_id` 筛选返回该供应商全部模型；capabilities 空值返回 `[]`。
- 删除模型后关联 Agent 的 `model_id` 置空（外键生效前提下）。
- 运行 `pytest` 通过。

- [ ] **Step 5: 提交**

提交后端改动与测试，提交信息由用户指定。

### Task 2: 模型管理页面原型与前端设计落位

**Files:**
- Modify: `docs/ui/v3_models.html`（模型列表、筛选、表单、测试页说明态、删除确认）
- Review/Modify: `app/src/pages/model/List.tsx`、`Create.tsx`、`Test.tsx`；`app/src/services/api/model.ts`、`types/model.ts`
- Create: `docs/design/plans/model-plan.md` 第 3 章（已完成初稿）

**Interfaces:**
- Consumes: 本文 2.2 节接口约定、`ui-design-plan.md` 2.4 节组件规范、`provider-plan.md` 供应商页
- Produces: 模型列表/筛选/表单页面规格；测试页接口未开放说明态；按 `model:read` 的菜单显隐行为

- [ ] **Step 1: 完善原型**

在 `v3_models.html` 补齐模型列表（关键词 + 供应商筛选、能力徽标、价格与上下文格式化、默认徽标）、新建/编辑表单（供应商下拉、能力标签、默认开关）、删除确认、空/加载/错误态；标注测试入口状态。

- [ ] **Step 2: 核对前端页面**

编辑时 `model_id`/`provider_id` 只读；筛选交互；分页在 `provider_id` 筛选下的展示；测试页说明态；403 统一提示。

- [ ] **Step 3: 验证**

`cd app && npm run lint`、`cd app && npm run build` 通过；手工以 admin/viewer/operator 走查列表、筛选、添加、编辑、默认切换、删除与 403。

- [ ] **Step 4: 提交**

提交原型与前端改动，提交信息由用户指定。

## 6. 验收标准

- [ ] 5 个路由权限声明与 `rbac-plan.md` 6.3.5 节一致；`model:test` 保留且不虚构路由。
- [ ] `model_id` 唯一、供应商校验、默认模型互斥、capabilities 转换、按供应商筛选行为符合本文描述。
- [ ] 模型不存在/重复/供应商不存在分别返回 `41003`/`41001`/`41002`。
- [ ] 模型列表与表单页面、原型覆盖筛选、分页、表单校验、默认徽标、删除确认及各类状态。
- [ ] 数据库设计仅复用 `models`、`model_providers` 及与 `agents` 的外键关系，字段与 `database-plan.md` 一致。
