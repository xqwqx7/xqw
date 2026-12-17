# 工具模块设计计划书（tool-plan）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 文档版本：V1.0 ｜ 编写日期：2026-12-17 ｜ 状态：待评审
> 需求依据：`docs/prd/PROJECT_SPEC_V2.md`（V2.0）第 5.2–5.4、7、8、9.2、10 章
> 关联计划：`architecture-plan.md`、`rbac-plan.md`、`database-plan.md`、`ui-design-plan.md`、`agent-plan.md`
> 文档性质：**设计计划书，不含实现代码**。

**Goal:** 设计工具模块（工具注册、CRUD、启用/禁用、测试）的架构、页面 UI 与数据模型，并按 `tool:*` 权限码完成接口授权声明。

**Architecture:** 后端 `src/modules/tool/` 五件套提供 `/api/v1/tools` 下的 8 个路由；`Tool` 以 `type`（`builtin`/`http_api`/`custom_function`）区分工具来源，`config` 与 `function_definition`（OpenAI Function Calling 格式）为 JSON 配置；创建默认 `status=disabled`，通过 enable/disable 切换状态；`tool:test` 调用测试接口返回 `{success, output?, error?, latency_ms}`。前端页面 `tool/List.tsx`（`/tools`）、`tool/Create.tsx`（新建）、`tool/Detail.tsx`（详情/测试），原型 `docs/ui/v6_tools.html`。数据库复用 `tools` 表，V2 无结构变更；种子数据 4 个演示工具（天气查询、网络搜索、计算器、代码执行器）。

**Tech Stack:** FastAPI、SQLAlchemy 2.0 Async、Pydantic v2、React 19、Tailwind/shadcn。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`

## 全局约束（Global Constraints）

- 权限码：`tool:create`、`tool:read`、`tool:update`、`tool:delete`、`tool:test`，共 5 个；`admin`、`operator` 全有，`viewer` 仅 `tool:read`。
- 工具名称 `tools.name` 全局唯一；重复创建返回业务码 `44001`；工具不存在 `44002`。
- 工具类型：`builtin` / `http_api` / `custom_function`（`ToolUpdate` 不允许修改类型与状态）。
- 状态：`enabled` / `disabled` / `error`，创建默认 `disabled`；`POST /{id}/enable` 置 `enabled`，`POST /{id}/disable` 置 `disabled`（均映射 `tool:update`）。
- `function_definition` 为 `{name, description, parameters(JSON Schema)}`；`config` 因类型而异。
- 统计字段 `call_count_7d`、`success_rate`（`Numeric(5,2)`）、`avg_latency`（ms）当前为只读展示数据，不由 CRUD 修改。
- 前端仅 PC；工具管理菜单按 `tool:read` 显隐。
- 本计划书不含实现代码。

## Review Focus

- 工具测试当前为**模拟实现**（返回成功并回显输入，无实际 HTTP/内置函数调用，`latency_ms` 仅为本地耗时）；界面需标注“测试结果为模拟返回/执行能力待完善”，避免误导为真实调用。真实执行按 `type` 分派的逻辑为 TODO，后续补齐时权限码仍为 `tool:test`。
- `ToolCreate.type` 无枚举强制校验（Pydantic `str`），非法类型可入库；前端下拉限定三种类型，后端建议校验枚举值并返回业务错误。
- `ToolUpdate` 不包含 `type`：类型创建后不可变更；前端编辑时类型只读。
- 创建工具固定 `status="disabled"` 且不接受客户端传入 `status`；`error` 状态在当前接口中无写入路径（预留）。
- `function_definition` 的 `parameters` 为任意 JSON Schema 对象；前端需校验必填 `name`、`description`、`parameters` 为 JSON 对象，提交前解析 JSON 失败要提示，不得原样发送非法结构。
- 名称唯一性依赖唯一约束 + Service 查重；更新工具名称时未查重（`update_tool` 直接赋值），可能写入重复名称导致数据库唯一约束异常（500）；需在 Service 更新时同样查重并返回 `44001`。
- `enable`/`disable` 没有状态机限制（已启用可再启用、未禁用可再禁用），重复调用幂等返回当前对象即可；不要让重复操作返回错误。
- 测试接口请求体 `{input: dict}` 必填；前端在 `function_definition.parameters.required` 存在时校验必填参数，未填完不允许测试。
- 删除工具后，若 Agent 配置的 `tools` 引用了该工具 id，当前无外键关联（`agents.config` JSON），不会自动清理；前端删除提示“已配置该工具的 Agent 可能受影响”，后续 Agent 运行时需容忍失效工具 id。
- 分页搜索字段：工具名称/描述等按 Repository `SEARCH_FIELDS` 执行；空关键词返回全量分页。

---

## 1. 模块概述

### 1.1 职责与边界

| 职责 | 说明 |
|------|------|
| 工具管理 | 注册、分页列表、详情、更新、删除 |
| 启停控制 | 启用/禁用工具（`status` 切换） |
| 函数定义 | 维护 OpenAI Function Calling 格式的 `function_definition` 与工具配置 `config` |
| 测试 | 按输入参数测试工具执行（当前模拟） |

范围内：工具元数据、配置、启停与测试入口。范围外：真实内置工具执行器、HTTP API 安全网关（SSRF 防护等）、自定义代码沙箱、工具调用统计的实时计算。

### 1.2 涉及文件

| 路径 | 角色 |
|------|------|
| `src/modules/tool/model.py` | `Tool` |
| `src/modules/tool/schema.py` | `FunctionDefinitionSchema`、`ToolCreate`、`ToolUpdate`、`ToolRead`、`ToolTestRequest`、`ToolTestResponse` |
| `src/modules/tool/repository.py` | `ToolRepository`（`get_by_name`、`search_page`） |
| `src/modules/tool/service.py` | `ToolService`（查重、CRUD、启停、测试） |
| `src/modules/tool/api.py` | 8 个路由 |
| `app/src/pages/tool/List.tsx`、`Create.tsx`、`Detail.tsx` | 工具页面 |
| `docs/ui/v6_tools.html` | 原型 |

## 2. 架构设计

### 2.1 后端分层

| 层 | 职责与约定 |
|----|-----------|
| `api.py` | 路由与 `get_tool_service(db)`；8 个路由声明 `tool:*`；创建/更新/测试传当前用户（如需要） |
| `schema.py` | `ToolCreate{name,description?,type,config?,function_definition?}`、`ToolUpdate{name?,description?,config?,function_definition?}`、`ToolRead`、`ToolTestRequest{input}`、`ToolTestResponse{success,output?,error?,latency_ms}` |
| `service.py` | 名称查重（`44001`）、存在性检查（`44002`）、CRUD、启停、测试、`_to_read` 转换 |
| `repository.py` | 按名称查询、分页搜索、基础 CRUD |
| `model.py` | `Tool`（不修改字段） |

### 2.2 接口清单与权限码映射

| 方法 | 路径 | 权限码 | 请求/响应要点 |
|------|------|--------|---------------|
| POST | `/api/v1/tools` | `tool:create` | 请求 `ToolCreate`；响应 `ToolRead`，初始 `status=disabled` |
| GET | `/api/v1/tools` | `tool:read` | 分页 `page/page_size/keyword`；响应 `PageResult<ToolRead>` |
| GET | `/api/v1/tools/{tool_id}` | `tool:read` | 响应 `ToolRead` |
| PUT | `/api/v1/tools/{tool_id}` | `tool:update` | 请求 `ToolUpdate`；响应 `ToolRead` |
| DELETE | `/api/v1/tools/{tool_id}` | `tool:delete` | 响应 `data: null` |
| POST | `/api/v1/tools/{tool_id}/enable` | `tool:update` | 置 `status=enabled`；响应 `ToolRead` |
| POST | `/api/v1/tools/{tool_id}/disable` | `tool:update` | 置 `status=disabled`；响应 `ToolRead` |
| POST | `/api/v1/tools/{tool_id}/test` | `tool:test` | 请求 `{input: dict}`；响应 `ToolTestResponse` |

### 2.3 关键业务流程

| 流程 | 规则 |
|------|------|
| 注册工具 | 名称查重（`44001`）→ 写入 name/description/type/config/function_definition/status=disabled/created_by → 返回 `ToolRead` |
| 更新工具 | 存在性检查 → 更新非 None 的 name/description/config/function_definition（name 同样查重）→ 返回 |
| 启用/禁用 | 存在性检查 → 置 `enabled`/`disabled` → 返回；重复调用幂等 |
| 测试工具 | 存在性检查 → 按 `type` 执行测试（当前模拟）→ 返回 `success/output/error/latency_ms`（业务失败以 `success=false` 返回而不是抛异常） |
| 删除工具 | 存在性检查 → 删除；Agent 配置中的工具引用需前端提示影响 |
| 列表/详情 | 分页关键词搜索；`success_rate` 转 `float`，空值按 0 展示 |

### 2.4 前端架构

| 项 | 约定 |
|----|------|
| 页面组件 | `tool/List.tsx`（`/tools`）、`Create.tsx`（`/tools/create`）、`Detail.tsx`（`/tools/:id`） |
| 服务层 | `services/api/tool.ts`、`services/types/tool.ts` |
| 菜单权限 | “工具管理”按 `tool:read` 显隐；无权限直达显示占位 |
| 测试交互 | 详情页根据 `function_definition.parameters` 生成简单输入表单；测试结果显示成功/失败、输出 JSON、耗时 |

## 3. UI 设计

### 3.1 页面清单

| 路由 | 组件 | 原型 | 说明 |
|------|------|------|------|
| `/tools` | `tool/List.tsx` | `docs/ui/v6_tools.html` | 工具列表 |
| `/tools/create` | `tool/Create.tsx` | `docs/ui/v6_tools.html`（表单） | 注册工具 |
| `/tools/:id` | `tool/Detail.tsx` | `docs/ui/v6_tools.html`（详情/测试） | 工具详情、配置查看、启停、测试 |

### 3.2 工具列表页面设计

| 区块 | 内容与交互 |
|------|-----------|
| 页头 | 标题“工具管理” + 主按钮“注册工具” |
| 搜索栏 | 关键词（工具名称/描述），防抖 500ms 或回车 |
| 表格列 | 工具名称、类型（内置/HTTP API/自定义函数徽标）、近 7 天调用次数、成功率（百分比）、平均延迟（ms）、状态（已启用/已禁用/异常徽标）、操作 |
| 操作列 | “查看”、启用/禁用切换按钮（带确认/防误触）、删除（确认弹窗） |
| 状态 | 加载骨架、空态（“暂无工具”+ 注册引导）、搜索无结果、错误重试、分页 |
| 权限 | 无 `tool:read` 菜单隐藏 + 直达占位；写操作 403 统一提示 |

### 3.3 注册/编辑表单

| 区块 | 内容与交互 |
|------|-----------|
| 基础信息 | 工具名称（必填，唯一）、描述、类型（下拉：`builtin`/`http_api`/`custom_function`；编辑只读） |
| 配置（config） | JSON 文本编辑区（等宽字体）；按类型给出示例占位（如 `http_api`：`method/url/headers`；`builtin`：参数配置）；提交前解析校验 JSON 对象 |
| 函数定义（function_definition） | 名称、描述、参数（JSON Schema 对象文本区）；可折叠；编辑时回显；校验必填与 JSON 合法性 |
| 提交 | 保存 loading；服务端业务错误（名称重复）置顶；成功后跳详情或返回列表 |
| 状态 | 新建/编辑回显、校验错误、保存中、保存失败 |

### 3.4 工具详情与测试页面（`Detail.tsx`）

| 区块 | 内容与交互 |
|------|-----------|
| 概览 | 名称、类型、状态徽标、描述、创建者、统计（调用次数/成功率/延迟） |
| 配置展示 | `config` 与 `function_definition` 以格式化 JSON 展示（只读），可切换编辑 |
| 启停 | 顶部“启用/禁用”按钮；操作后刷新状态与列表 |
| 测试区 | 根据 `function_definition.parameters.properties` 生成输入表单（或兜底 JSON 输入）；必填校验；“执行测试”按钮 loading；结果区展示 success/error、output（格式化 JSON）、latency_ms；明确标注当前为模拟执行（若保持模拟） |
| 删除 | 危险区或操作菜单删除，确认弹窗提示影响 |

### 3.5 原型要求（`v6_tools.html`）

补齐列表、表单、详情/测试、启停确认、删除确认、空/加载/错误态；测试结果需展示成功与失败两种静态态。

## 4. 数据库设计

### 4.1 概念模型（类图）

```mermaid
classDiagram
    class Tool {
        +int id
        +string name
        +string description
        +string type
        +string status
        +json config
        +json function_definition
        +int call_count_7d
        +decimal success_rate
        +int avg_latency
        +string created_by
        +datetime created_at
        +datetime updated_at
    }
```

> 工具为独立聚合，无数据库外键；Agent 的 `config.tools` 以工具 id 引用（JSON 内，无外键约束）。

### 4.2 物理模型（ER 模型）

```mermaid
erDiagram
    TOOLS {
        bigint id PK
        string name UK "工具名称唯一"
        text description "可空"
        string type "builtin/http_api/custom_function"
        string status "enabled/disabled/error，默认 disabled"
        json config "可空，因类型而异"
        json function_definition "可空，OpenAI Function Calling 格式"
        int call_count_7d "默认0"
        decimal success_rate "Numeric(5,2)，默认0"
        int avg_latency "默认0，ms"
        string created_by "可空"
        datetime created_at
        datetime updated_at
    }
```

### 4.3 表结构与数据规则

| 字段 | 类型/长度 | 可空 | 默认 | 说明 |
|------|-----------|------|------|------|
| `name` | String(200) | 否 | — | 唯一约束 |
| `description` | Text | 是 | — | 工具描述 |
| `type` | String(50) | 否 | — | 工具类型 |
| `status` | String(50) | 否 | `disabled` | 由启停接口维护 |
| `config` | JSON | 是 | — | 工具配置 |
| `function_definition` | JSON | 是 | — | Function Calling 定义 |
| `call_count_7d` | Integer | 否 | 0 | 近 7 天调用次数（展示） |
| `success_rate` | Numeric(5,2) | 否 | 0 | 成功率 % |
| `avg_latency` | Integer | 否 | 0 | 平均延迟 ms |
| `created_by` | String(100) | 是 | — | 创建者 |

- V2 无表结构变更；种子数据 4 个演示工具（`init_data.py` 的 `TOOL_DEFS`）。

## 5. 任务分解（Tasks）

### Task 1: 工具模块接口授权与业务设计确认

**Files:**
- Modify: `src/modules/tool/api.py`（8 个路由声明 `tool:*`；创建传当前用户）
- Modify: `src/modules/tool/service.py`（更新名称查重、类型枚举校验、测试模拟标注）
- Test: `test/`（工具接口权限、启停、测试断言）
- Create: `docs/design/plans/tool-plan.md`（本文件）

**Interfaces:**
- Consumes: `require_permission(permission_code: str)`、`ToolRepository.get_by_name/search_page`
- Produces: 8 个路由权限码（2.2 节）；创建/更新名称查重；启停幂等；测试响应结构 `ToolTestResponse`

- [ ] **Step 1: 逐路由声明权限**

按 2.2 节为 8 个路由挂载 `require_permission`；enable/disable 使用 `tool:update`，test 使用 `tool:test`。

- [ ] **Step 2: 补充更新查重与类型校验**

`update_tool` 在修改名称时查重返回 `44001`；`create_tool` 校验 `type ∈ {builtin, http_api, custom_function}`；非法返回业务错误。

- [ ] **Step 3: 记录当前用户与标注模拟**

创建/更新传 `current_user` 作为 `created_by`；在测试逻辑 TODO 处明确当前为模拟返回，前端同步标注。

- [ ] **Step 4: 验证**

- 未登录 → 401；viewer 读 200、写与启停/测试 403；operator/admin 全通。
- 重复名称创建/更新返回 `44001`；不存在返回 `44002`。
- 创建后默认 `disabled`；enable/disable 切换正确且重复调用幂等。
- 测试成功返回 `success=true`、输出与 `latency_ms`；模拟失败场景返回 `success=false`、`error` 且 HTTP 200。
- 运行 `pytest` 通过。

- [ ] **Step 5: 提交**

提交后端改动与测试，提交信息由用户指定。

### Task 2: 工具页面原型与前端设计落位

**Files:**
- Modify: `docs/ui/v6_tools.html`（列表、注册/编辑表单、详情/测试、启停确认、删除确认）
- Review/Modify: `app/src/pages/tool/List.tsx`、`Create.tsx`、`Detail.tsx`；`app/src/services/api/tool.ts`、`types/tool.ts`
- Create: `docs/design/plans/tool-plan.md` 第 3 章（已完成初稿）

**Interfaces:**
- Consumes: 本文 2.2 节接口约定、`ui-design-plan.md` 2.4 节组件规范
- Produces: 工具 3 个页面规格与交互；测试区动态输入/JSON 校验/结果展示；按 `tool:read` 的菜单显隐行为

- [ ] **Step 1: 完善原型**

在 `v6_tools.html` 补齐列表、注册表单（config/function_definition JSON 编辑与校验提示）、详情/测试区（成功/失败两种结果）、启停与删除确认、空/加载/错误态。

- [ ] **Step 2: 核对前端页面**

字段、JSON 校验、必填参数测试校验、启停幂等、删除影响提示、403 统一提示与原型一致；测试结果标注模拟状态。

- [ ] **Step 3: 验证**

`cd app && npm run lint`、`cd app && npm run build` 通过；手工以 admin/viewer/operator 走查列表、注册、编辑、启停、测试、删除与 403。

- [ ] **Step 4: 提交**

提交原型与前端改动，提交信息由用户指定。

## 6. 验收标准

- [ ] 8 个路由权限声明与 `rbac-plan.md` 6.3.8 节一致；viewer 仅读、operator/admin 全通。
- [ ] 名称唯一（创建与更新均查重）、类型枚举校验、默认禁用、启停幂等、测试响应结构正确。
- [ ] 工具 3 个页面与原型覆盖列表、注册/编辑、详情、启停、测试、删除确认及各类状态。
- [ ] 数据库设计仅复用 `tools` 表，字段与 `database-plan.md` 一致；无新增表。
