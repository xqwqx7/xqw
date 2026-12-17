# Agent 模块设计计划书（agent-plan）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 文档版本：V1.0 ｜ 编写日期：2026-12-17 ｜ 状态：待评审
> 需求依据：`docs/prd/PROJECT_SPEC_V2.md`（V2.0）第 5.2–5.4、7、8、9.2、10 章
> 关联计划：`architecture-plan.md`、`rbac-plan.md`、`database-plan.md`、`ui-design-plan.md`、`model-plan.md`、`prompt-plan.md`、`knowledge-plan.md`、`tool-plan.md`
> 文档性质：**设计计划书，不含实现代码**。

**Goal:** 设计 Agent 管理模块（Agent CRUD、启动/停止、发布版本、版本列表、回滚版本）的架构、页面 UI 与数据模型，并按 `agent:*` 权限码完成接口授权声明；明确 `agent:test` 权限码保留但当前无对应后端测试路由的现状。

**Architecture:** 后端 `src/modules/agent/` 五件套提供 `/api/v1/agents` 下的 10 个路由；`Agent` 保存当前配置（`model_id` 可空外键 `SET NULL`、`config` JSON 含 model/prompt/rag/tools/advanced 分组、`version`、`status`、统计字段），`AgentVersion` 保存发布时的配置快照（`config`/`changelog`/`is_current`/`published_by`/`published_at`），删除 Agent 级联删除全部版本。状态流转：创建 `draft` → 启动 `active` → 停止 `inactive`；发布递增版本号、取消旧 `is_current`、写入新版本快照并置 `inactive`（发布后需手动启动）。回滚用目标版本 `config` 覆盖当前配置并切换 `is_current`。前端页面 `agent/List.tsx`、`Create.tsx`、`Detail.tsx`、`Test.tsx`、`Versions.tsx`、`Monitor.tsx`，原型 `docs/ui/v2_agents.html`。数据库复用 `agents`、`agent_versions`，V2 无结构变更；种子数据 4 个 Agent 及初始版本。

**Tech Stack:** FastAPI、SQLAlchemy 2.0 Async、Pydantic v2、React 19、Tailwind/shadcn。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`

## 全局约束（Global Constraints）

- 权限码：`agent:create`、`agent:read`、`agent:update`、`agent:delete`、`agent:publish`、`agent:test`（预留）、`agent:rollback`，共 7 个；`admin`、`operator` 全有，`viewer` 仅 `agent:read`。
- 接口路径以实际路由为准：`POST /api/v1/agents/{agent_id}/start`、`/stop`、`/publish`（映射 `agent:update`/`agent:update`/`agent:publish`）；`GET /api/v1/agents/{agent_id}/versions`（映射 `agent:read`）；`POST /api/v1/agents/{agent_id}/rollback`（请求体 `{version_id:int}`，映射 `agent:rollback`）。
- `AgentCreate` 初始 `status="draft"`、`version="v0.1"`；创建不自动生成版本快照，只有发布生成 `AgentVersion`。
- 发布：版本号 `v<major>.<minor>` 次版本 +1（解析失败回退 `v1.0`）；同一 Agent 至多一个 `is_current=true`；发布后 `status="inactive"`；`published_by` 记录当前用户。
- 回滚目标 `version_id` 必须存在且属于该 Agent（否则 `45004`）；回滚覆盖 `config` 与 `version` 并切换 `is_current`（不恢复 `model_id`）。
- 状态规则：`start` 时已是 `active` 返回 `45002`；`stop` 时已是 `inactive` 返回 `45003`。
- 前端仅 PC；Agent 管理菜单按 `agent:read` 显隐。
- 本计划书不含实现代码。

## Review Focus

- `POST /api/v1/agents/{agent_id}/test` 当前后端**未实现**，但 `agent:test` 权限码已定义、前端存在 `/agents/:id/test` 页面。本期不虚构后端路由：测试页在无后端接口时显示“Agent 测试接口暂未开放”或提供本地说明，不伪造调用结果；后续实现时按 `agent:test` 授权。
- 发布快照只包含 `Agent.config`，不包含 `model_id`；回滚只恢复 `config` 与 `version`，不恢复 `model_id`。这是当前实现的已知限制，本期保持；若业务要求完整快照需另行设计（不擅自改表）。
- 发布后 Agent 状态被置为 `inactive`（需手动启动），前端发布弹窗需说明“发布后 Agent 将处于未启动状态”；启动前若 `model_id` 为空（草稿未绑定模型），当前 `start_agent` 不校验，建议实施时校验并返回业务错误（如“请先绑定模型”）。
- `model_id` 引用 `models.id` 且 `ondelete="SET NULL"`：删除模型后 Agent 可能无模型；详情/列表需能展示“未绑定模型”，启动前校验。`create/update` 传无效 `model_id` 时 SQLite 若未开外键不会报错，需在 Service 校验模型存在性。
- 回滚请求使用 `version_id`（版本主键）而非版本号；前端版本列表传 `AgentVersionRead.id`。
- 版本号递增与并发发布风险同 Prompt：非法历史版本号会回退 `v1.0` 导致重复版本号；单事务内先清旧 `is_current` 再建新版本。
- `config` JSON 结构为 `{model, prompt, rag, tools, advanced}` 五个可空分组；`AgentConfigSchema` 中各分组为自由 `dict`，前端表单按分组编辑时需保证结构稳定（不丢失未展示分组字段），更新时若只传部分分组会整体覆盖其他分组——编辑器需回显完整 config 合并后再提交，或后端明确整体替换语义。
- `created_by` 与 `published_by`：API 当前未传当前用户；接入 `require_permission` 后传当前用户名/id（全项目统一），种子使用 `admin`。
- `delete_agent` 使用 `repo.delete(agent)`（ORM 级联 `all, delete-orphan` 删除版本）；SQLite 外键 PRAGMA 未开启时依赖 ORM 关系级联，需验证版本已清理。
- `Monitor.tsx` 监控页依赖统计字段（`success_rate`/`call_count_7d`），当前无实时监控后端接口，仅展示 Agent 列表返回的统计值；页面需明确数据来源与空值展示。
- 路由顺序：`/agents/{agent_id}` 与 `/agents/{agent_id}/versions` 等不冲突；前端 `/agents/create` 需在 `/agents/:id` 之前匹配（`App.tsx` 当前顺序已满足）。

---

## 1. 模块概述

### 1.1 职责与边界

| 职责 | 说明 |
|------|------|
| Agent 管理 | 创建、分页列表、详情、更新、删除 |
| 生命周期 | 启动（active）/停止（inactive）状态切换 |
| 版本管理 | 发布版本快照、版本列表、回滚到历史版本 |
| 配置编排 | `model_id` 绑定模型；`config` 保存模型参数、Prompt、RAG、工具、高级设置 |
| 测试与监控 | 页面已规划（`Test.tsx`/`Monitor.tsx`）；后端测试接口未实现，监控仅基于列表统计字段 |

范围内：Agent 元数据、配置、生命周期与版本。范围外：Agent 运行时引擎（对话推理、RAG 调用、工具调用）、真实测试接口实现、实时监控指标采集、工作流编排引擎。

### 1.2 涉及文件

| 路径 | 角色 |
|------|------|
| `src/modules/agent/model.py` | `Agent`、`AgentVersion`、`model_id` 外键 |
| `src/modules/agent/schema.py` | `AgentConfigSchema`、`AgentCreate`、`AgentUpdate`、`AgentRead`、`AgentVersionRead`、`PublishRequest`、`RollbackRequest` |
| `src/modules/agent/repository.py` | `AgentRepository`、`AgentVersionRepository`（`clear_current`、`get_versions_by_agent`） |
| `src/modules/agent/service.py` | `AgentService`（CRUD、启停、发布、回滚） |
| `src/modules/agent/api.py` | 10 个路由 |
| `app/src/pages/agent/*` | 6 个页面组件 |
| `docs/ui/v2_agents.html` | 原型 |

## 2. 架构设计

### 2.1 后端分层

| 层 | 职责与约定 |
|----|-----------|
| `api.py` | 路由与 `get_agent_service(db)`；10 个路由按 2.2 节声明 `agent:*`；创建/更新/发布传当前用户 |
| `schema.py` | 创建/更新/Read/版本/发布/回滚 Schema；`config` 五个可空分组 |
| `service.py` | CRUD、启停状态机、发布（版本号递增、清当前、快照、置 inactive）、回滚（校验归属、覆盖 config/version、切当前）、`model_id` 校验（V2 补充） |
| `repository.py` | 分页搜索（名称等）、版本按 Agent 查询（id 倒序）、`clear_current` |
| `model.py` | `Agent`/`versions` 关系（`delete-orphan`、id 倒序） |

### 2.2 接口清单与权限码映射

| 方法 | 路径 | 权限码 | 请求/响应要点 |
|------|------|--------|---------------|
| POST | `/api/v1/agents` | `agent:create` | 请求 `AgentCreate`；响应 `AgentRead`（`draft`、`v0.1`） |
| GET | `/api/v1/agents` | `agent:read` | 分页 `page/page_size/keyword`；响应 `PageResult<AgentRead>` |
| GET | `/api/v1/agents/{agent_id}` | `agent:read` | 响应 `AgentRead` |
| PUT | `/api/v1/agents/{agent_id}` | `agent:update` | 请求 `AgentUpdate`；响应 `AgentRead` |
| DELETE | `/api/v1/agents/{agent_id}` | `agent:delete` | 级联删除版本；响应 `data: null` |
| POST | `/api/v1/agents/{agent_id}/start` | `agent:update` | 置 `active`；已是 active 返回 `45002` |
| POST | `/api/v1/agents/{agent_id}/stop` | `agent:update` | 置 `inactive`；已是 inactive 返回 `45003` |
| POST | `/api/v1/agents/{agent_id}/publish` | `agent:publish` | 请求 `{changelog}`；发布新版本，置 `inactive` |
| GET | `/api/v1/agents/{agent_id}/versions` | `agent:read` | 响应 `list<AgentVersionRead>`（id 倒序） |
| POST | `/api/v1/agents/{agent_id}/rollback` | `agent:rollback` | 请求 `{version_id}`；响应 `AgentRead` |
| （预留）POST | `/api/v1/agents/{agent_id}/test` | `agent:test` | 当前无此路由；后续用于测试 Agent |

### 2.3 关键业务流程

| 流程 | 规则 |
|------|------|
| 创建 Agent | 校验 `model_id`（若提供则必须存在，V2 补充）→ 写入 name/description/type/model_id/config、`status=draft`、`version=v0.1`、`created_by=当前用户` |
| 更新 Agent | 存在性检查（`45001`）→ 非 None 字段更新（name/description/type/model_id/config）→ 返回 |
| 启动/停止 | 存在性检查 → 启动：若已 `active` 抛 `45002`，否则置 `active`（V2 补充校验 `model_id` 非空）；停止：若已 `inactive` 抛 `45003`，否则置 `inactive` |
| 发布 | 存在性检查 → 计算新版本号 → `clear_current(agent_id)` → 新建 `AgentVersion(is_current=true, config=agent.config, changelog, published_by=当前用户, published_at=now)` → `agent.version=new_version`、`status="inactive"` → 返回 |
| 回滚 | 存在性检查 → 按 `version_id` 查版本并校验 `agent_id` 归属（`45004`）→ `agent.config=target.config`、`agent.version=target.version` → `clear_current` → `target.is_current=true` → 返回 |
| 版本列表 | 按 id 倒序返回该 Agent 版本 |
| 删除 | 存在性检查 → 删除；级联删除 `agent_versions` |

### 2.4 前端架构

| 项 | 约定 |
|----|------|
| 页面组件 | `agent/List.tsx`、`Create.tsx`、`Detail.tsx`、`Test.tsx`、`Versions.tsx`、`Monitor.tsx` |
| 路由 | `/agents`、`/agents/create`、`/agents/:id`、`/agents/:id/edit`、`/agents/:id/test`、`/agents/:id/versions`、`/agents/:id/monitor` |
| 服务层 | `services/api/agent.ts`、`services/types/agent.ts` 镜像后端 Schema |
| 菜单权限 | “Agent 管理”按 `agent:read` 显隐 |
| 关联数据 | 创建/编辑表单的下拉数据来自 `/models`、`/prompts`、`/knowledge-bases`、`/tools`（各需对应 read 权限，无权限时给出提示/降级） |

## 3. UI 设计

### 3.1 页面清单

| 路由 | 组件 | 原型 | 说明 |
|------|------|------|------|
| `/agents` | `agent/List.tsx` | `docs/ui/v2_agents.html` | Agent 列表 |
| `/agents/create` | `agent/Create.tsx` | `docs/ui/v2_agents.html`（表单） | 创建 Agent |
| `/agents/:id` | `agent/Detail.tsx` | `docs/ui/v2_agents.html`（详情） | Agent 详情与操作入口 |
| `/agents/:id/edit` | `agent/Create.tsx` | `docs/ui/v2_agents.html`（表单） | 编辑 Agent |
| `/agents/:id/test` | `agent/Test.tsx` | `docs/ui/v2_agents.html`（测试视图） | 测试对话（接口待实现） |
| `/agents/:id/versions` | `agent/Versions.tsx` | `docs/ui/v2_agents.html`（版本视图） | 版本列表/回滚 |
| `/agents/:id/monitor` | `agent/Monitor.tsx` | `docs/ui/v2_agents.html`（监控视图） | 统计监控 |

### 3.2 Agent 列表页面设计

| 区块 | 内容与交互 |
|------|-----------|
| 页头 | 标题“Agent 管理” + 主按钮“新建 Agent” |
| 搜索栏 | 关键词（名称），防抖 500ms 或回车 |
| 表格列 | 名称、类型（对话/工具/分析/创意/工作流文案映射）、状态（草稿/运行中/已停止/异常徽标）、绑定模型、成功率、近 7 天调用量、版本、操作 |
| 操作列 | “查看”、“编辑”、“测试”、“版本”、“启动/停止”（按状态显示对应动作并确认）、“删除”（确认弹窗） |
| 状态 | 加载骨架、空态（“暂无 Agent”+ 新建引导）、搜索无结果、错误重试、分页 |
| 权限 | 无 `agent:read` 菜单隐藏 + 直达占位；写操作 403 统一提示 |

### 3.3 创建/编辑页面设计

| 区块 | 内容与交互 |
|------|-----------|
| 基础信息 | 名称（必填）、描述、类型（下拉：conversation/tool/analysis/creative/workflow） |
| 模型绑定 | 模型下拉（来自 `/models`，允许不选=草稿；展示供应商 + 名称）；编辑时回显 `model_id` |
| 配置（分分组表单，对应 `AgentConfigSchema`） | ① 模型参数 `model`：temperature、maxTokens、topP（可空）；② 提示词 `prompt`：systemPrompt、promptTemplateId（Prompt 下拉，来自 `/prompts`）；③ RAG `rag`：enabled、knowledgeBaseIds（多选，来自 `/knowledge-bases`）；④ 工具 `tools`：enabled、toolIds（多选，来自 `/tools`）；⑤ 高级 `advanced`：welcomeMessage、suggestedQuestions |
| 配置合并 | 编辑时必须保留未编辑分组字段（完整回显 `config` 后再合并提交），避免覆盖丢失 |
| 提交 | 保存 loading；字段校验错误提示；成功后跳详情或列表 |
| 状态 | 回显加载、下拉数据加载/失败降级（无权限或无数据提示）、未保存离开提示 |

### 3.4 详情页面设计

| 区块 | 内容与交互 |
|------|-----------|
| 头部 | 名称、类型、状态徽标、版本徽标、绑定模型；操作按钮：编辑、启动/停止、发布、版本、测试、监控、删除 |
| 配置摘要 | 模型参数、系统提示词（截断展开）、RAG 开关与知识库数、工具开关与工具数、欢迎语 |
| 发布弹窗 | 当前版本与预计新版本、变更说明；提示“发布后 Agent 将处于未启动状态”；提交 loading |
| 启停确认 | 启动前若未绑定模型给出引导；停止确认；成功后刷新状态 |
| 删除确认 | 提示“将删除全部历史版本且不可恢复”；红色确认按钮 |

### 3.5 版本页面设计（`Versions.tsx`）

| 区块 | 内容与交互 |
|------|-----------|
| 页头 | 标题“版本管理” + 返回详情 + 当前版本标识 |
| 版本列表/时间线 | 版本号、当前徽标、变更说明、发布者、发布时间；操作“查看配置快照”、“回滚到此版本” |
| 快照查看 | 只读格式化 JSON 展示 `config` |
| 回滚确认 | 提示“将用该版本配置覆盖当前 Agent 配置（版本号回退为 vX.Y）”；确认后调用回滚接口刷新 |
| 状态 | 空态（“尚未发布任何版本”）、加载、错误重试、回滚中禁用 |

### 3.6 测试页与监控页设计

| 页面 | 设计 |
|------|------|
| 测试页 `Test.tsx` | 后端无测试接口期间：展示 Agent 基本信息与说明“测试接口暂未开放”，或提供本地只读的提示；不发起不存在的 API 请求。后续接口开放后：对话输入区、发送按钮、流式/非流式输出区、清空会话、错误提示；权限码 `agent:test` |
| 监控页 `Monitor.tsx` | 展示 Agent 统计卡片（成功率、近 7 天调用量、版本、状态）与占位图表；数据来源为 `/agents/{id}` 的统计字段；无监控接口时明确标注“暂无实时监控数据（待后端监控接口开放）”；不虚构曲线数据 |

### 3.7 原型要求（`v2_agents.html`）

补齐列表、创建/编辑（五分组配置）、详情、发布弹窗、启停确认、版本列表/回滚、测试页说明态、监控页空数据态，以及空/加载/错误/删除确认状态。

## 4. 数据库设计

### 4.1 概念模型（类图）

```mermaid
classDiagram
    class Agent {
        +int id
        +string name
        +string description
        +string type
        +string status
        +int model_id
        +json config
        +decimal success_rate
        +int call_count_7d
        +string version
        +string created_by
        +datetime created_at
        +datetime updated_at
    }
    class AgentVersion {
        +int id
        +int agent_id
        +string version
        +json config
        +string changelog
        +bool is_current
        +string published_by
        +datetime published_at
        +datetime created_at
        +datetime updated_at
    }
    class LLMModel {
        +int id
        +string name
        +string model_id
        +string status
    }
    class Prompt {
        +int id
        +string name
        +string version
    }
    class KnowledgeBase {
        +int id
        +string name
    }
    class Tool {
        +int id
        +string name
        +string status
    }
    Agent "1" *-- "0..*" AgentVersion : 版本快照
    LLMModel "0..1" -- "0..*" Agent : 被绑定（model_id SET NULL）
    Agent ..> Prompt : config.prompt 引用（JSON，无外键）
    Agent ..> KnowledgeBase : config.rag 引用（JSON，无外键）
    Agent ..> Tool : config.tools 引用（JSON，无外键）
```

### 4.2 物理模型（ER 模型）

```mermaid
erDiagram
    AGENTS {
        bigint id PK
        string name "Agent 名称，最长200"
        text description "可空"
        string type "conversation/tool/analysis/creative/workflow"
        string status "active/inactive/error/draft，默认 draft"
        bigint model_id FK "models.id SET NULL，可空"
        json config "可空，完整配置"
        decimal success_rate "Numeric(5,2)，默认0"
        int call_count_7d "默认0"
        string version "默认 v0.1"
        string created_by "可空"
        datetime created_at
        datetime updated_at
    }
    AGENT_VERSIONS {
        bigint id PK
        bigint agent_id FK "agents.id CASCADE"
        string version "版本号"
        json config "可空，该版本配置快照"
        string changelog "可空，最长500"
        bool is_current "默认 false"
        string published_by "可空"
        datetime published_at "可空"
        datetime created_at
        datetime updated_at
    }
    MODELS {
        bigint id PK
        string name
        string model_id UK
        string status
        datetime created_at
        datetime updated_at
    }
    MODELS |o--o{ AGENTS : "被 Agent 绑定 SET NULL"
    AGENTS ||--o{ AGENT_VERSIONS : "版本快照 CASCADE"
```

### 4.3 表结构与数据规则

| 表 | 规则 |
|----|------|
| `agents` | `name` String(200)；`description` Text 可空；`type` String(50)；`status` String(50) 默认 `draft`；`model_id` 外键 `models.id` `SET NULL` 可空；`config` JSON 可空；`success_rate` Numeric(5,2)；`call_count_7d` Integer；`version` String(50) 默认 `v0.1`；`created_by` String(100) 可空 |
| `agent_versions` | `agent_id` 外键 `CASCADE`；`version` String(50)；`config` JSON 可空；`changelog` String(500) 可空；`is_current` Boolean；`published_by` String(100)；`published_at` DateTime 可空 |
| 唯一当前版本 | 同一 `agent_id` 至多一个 `is_current=true`，由发布/回滚事务维护 |
| 级联 | 删除 Agent 删除全部版本；删除模型置空 `agents.model_id` |

- V2 无表结构变更；种子数据 4 个 Agent + 每个 1 个初始版本（见 `init_data.py` 的 `AGENT_DEFS`）。
- 建议索引：`agents.model_id`、`agent_versions.agent_id`（如采纳，按 `database-plan.md` 迁移）。

## 5. 任务分解（Tasks）

### Task 1: Agent 模块接口授权与业务规则完善

**Files:**
- Modify: `src/modules/agent/api.py`（10 个路由声明 `agent:*`；创建/更新/发布传当前用户）
- Modify: `src/modules/agent/service.py`（`model_id` 存在性校验、启动前模型校验、发布/回滚规则确认）
- Test: `test/`（Agent 接口权限、启停状态机、发布/回滚断言）
- Create: `docs/design/plans/agent-plan.md`（本文件）

**Interfaces:**
- Consumes: `require_permission(permission_code: str)`、`AgentRepository`、`AgentVersionRepository.clear_current/get_versions_by_agent`、模型存在性校验（只读）
- Produces: 10 个路由权限码（2.2 节）；创建/发布/回滚规则；`model_id` 校验与启动前校验；`agent:test` 预留说明

- [ ] **Step 1: 逐路由声明权限**

按 2.2 节为 10 个路由挂载 `require_permission`；start/stop 用 `agent:update`、publish 用 `agent:publish`、rollback 用 `agent:rollback`、versions 用 `agent:read`。

- [ ] **Step 2: 传递当前用户**

创建/更新传 `current_user` 作为 `created_by`；发布传当前用户作为 `published_by`；统一标识方式（`username` 或 id 字符串）。

- [ ] **Step 3: 补齐模型校验与状态规则**

创建/更新时若 `model_id` 非空校验模型存在；启动前校验 `model_id` 非空（未绑定返回明确业务错误）；确认发布置 `inactive`、回滚不恢复 `model_id` 的现有语义并在文档/接口说明中体现。

- [ ] **Step 4: 明确测试接口现状**

确认后端不新增 `/agents/{id}/test` 路由；保留 `agent:test` 权限码；前端测试页按 3.6 节处理。

- [ ] **Step 5: 验证**

- 未登录 → 401；viewer 读 200、写/启停/发布/回滚 403；operator/admin 全通。
- 启动已运行 Agent 返回 `45002`；停止已停止 Agent 返回 `45003`；未绑定模型启动被拒绝。
- 发布后版本号递增、旧版本 `is_current=false`、新版本当前、状态 `inactive`。
- 回滚跨 Agent 的 `version_id` 返回 `45004`；回滚后 `config`/`version` 恢复且唯一 `is_current`。
- 删除 Agent 清理版本；不存在返回 `45001`；无效 `model_id` 创建/更新被拒绝。
- 运行 `pytest` 通过。

- [ ] **Step 6: 提交**

提交后端改动与测试，提交信息由用户指定。

### Task 2: Agent 页面原型与前端设计落位

**Files:**
- Modify: `docs/ui/v2_agents.html`（列表、五分组创建/编辑、详情、发布弹窗、启停确认、版本/回滚、测试说明态、监控空态）
- Review/Modify: `app/src/pages/agent/List.tsx`、`Create.tsx`、`Detail.tsx`、`Test.tsx`、`Versions.tsx`、`Monitor.tsx`；`app/src/services/api/agent.ts`、`types/agent.ts`
- Create: `docs/design/plans/agent-plan.md` 第 3 章（已完成初稿）

**Interfaces:**
- Consumes: 本文 2.2 节接口约定、`ui-design-plan.md` 2.4 节组件规范、模型/Prompt/知识库/工具列表接口
- Produces: Agent 6 个页面规格；配置分组表单合并规则；版本回滚传 `version_id`；测试/监控占位态；按 `agent:read` 的菜单显隐行为

- [ ] **Step 1: 完善原型**

在 `v2_agents.html` 补齐列表、创建/编辑（五分组配置、下拉数据）、详情、发布弹窗、启停确认、版本列表/快照查看/回滚确认、测试说明态、监控空态、删除确认及空/加载/错误态。

- [ ] **Step 2: 核对前端页面**

配置分组完整合并提交、编辑回显、版本回滚传 `version_id`、无版本时禁用回滚、测试/监控占位文案、403 统一提示与原型一致。

- [ ] **Step 3: 验证**

`cd app && npm run lint`、`cd app && npm run build` 通过；手工以 admin/viewer/operator 走查列表、创建（含不绑模型）、编辑、启动/停止、发布、版本、回滚、删除与 403。

- [ ] **Step 4: 提交**

提交原型与前端改动，提交信息由用户指定。

## 6. 验收标准

- [ ] 10 个路由权限声明与 `rbac-plan.md` 6.3.9 节一致；`agent:test` 保留且不虚构路由。
- [ ] 启停状态机（`45002`/`45003`）、未绑定模型启动拦截、`model_id` 校验符合本文规则。
- [ ] 发布生成快照、版本号递增、唯一 `is_current`、状态 `inactive`；回滚校验归属并按 `version_id` 恢复 `config`/`version`。
- [ ] Agent 6 个页面与原型覆盖列表、创建/编辑五分组、详情、发布、启停、版本、回滚、测试/监控占位及各类状态。
- [ ] 数据库设计仅复用 `agents`、`agent_versions` 及与 `models` 的外键关系，字段与 `database-plan.md` 一致。
