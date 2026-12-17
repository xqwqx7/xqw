# 知识库模块设计计划书（knowledge-plan）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 文档版本：V1.0 ｜ 编写日期：2026-12-17 ｜ 状态：待评审
> 需求依据：`docs/prd/PROJECT_SPEC_V2.md`（V2.0）第 5.2–5.4、7、8、9.2、10 章
> 关联计划：`architecture-plan.md`、`rbac-plan.md`、`database-plan.md`、`ui-design-plan.md`、`agent-plan.md`
> 文档性质：**设计计划书，不含实现代码**。

**Goal:** 设计知识库模块（知识库 CRUD、文档上传/管理、分段管理、检索测试）的架构、页面 UI 与数据模型，并按 `knowledge:*` 权限码完成接口授权声明。

**Architecture:** 后端 `src/modules/knowledge/` 五件套提供 `/api/v1/knowledge-bases` 下的 15 个路由；`KnowledgeBase` → `Document` → `Segment` 三段式聚合，文档原始文件存 MinIO（对象路径 `kb/{kb_id}/{uuid}.{ext}`），数据库保存元数据与分段；知识库维护 `document_count`/`segment_count` 冗余计数；上传按 MIME 白名单校验并将文件写入 MinIO 后落库，删除文档同步删除 MinIO 对象并修正计数；分段支持列表、编辑、删除；`retrieval-test` 接口当前为占位（Service 返回 `None`，待实现）。前端页面 `knowledge/List.tsx`、`Create.tsx`、`Detail.tsx`、`Documents.tsx`、`Segments.tsx`、`Test.tsx`，原型 `docs/ui/v5_kb.html`。数据库复用 `knowledge_bases`、`documents`、`segments`，V2 无结构变更；种子数据 3 个知识库、4 篇文档、8 个分段。

**Tech Stack:** FastAPI（`UploadFile` + `BackgroundTasks`）、SQLAlchemy 2.0 Async、Pydantic v2、MinIO、React 19、Tailwind/shadcn。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`

## 全局约束（Global Constraints）

- 权限码：`knowledge:create`、`knowledge:read`、`knowledge:update`、`knowledge:delete`、`knowledge:upload`、`knowledge:test`，共 6 个；`admin`、`operator` 全有，`viewer` 仅 `knowledge:read`。
- 接口路径前缀为 `/api/v1/knowledge-bases`；文档删除/分段删除分别映射 `knowledge:delete`；分段编辑/知识库配置更新映射 `knowledge:update`；文档上传与失败重试映射 `knowledge:upload`；检索测试映射 `knowledge:test`。
- 上传文件类型白名单（MIME）：PDF、DOC/DOCX、TXT、Markdown、HTML、CSV、XLS/XLSX；不支持类型返回 `43002`；单文件大小上限按前端提示 10MB（后端当前未强制，见 Review Focus）。
- 文件对象名使用 UUID 避免路径穿越与重名；`documents.file_type` 存扩展名（如 `pdf`/`md`），`file_size` 存人类可读字符串。
- 分段策略字段范围：`chunk_size` 100–2000、`chunk_overlap` 0–500、`top_k` 1–20、`similarity_threshold` 0.0–1.0。
- 冗余计数 `document_count`/`segment_count` 由 Service 维护，删除时不得为负。
- 前端仅 PC；知识库菜单按 `knowledge:read` 显隐。
- 本计划书不含实现代码。

## Review Focus

- 检索测试 `POST /knowledge-bases/{kb_id}/retrieval-test` 当前 Service 直接返回 `None`（TODO 未实现），前端调用会得到 `data: null`。本期接口必须挂 `knowledge:test` 权限；页面需能处理空结果并明确显示“检索测试功能暂未开放/无匹配结果”，不得崩溃；后续实现文本/向量检索后再补齐得分展示。
- 上传大小限制：后端当前把整个文件读入内存（`await file.read()`）且未校验大小；存在大文件内存占用风险。前端按 10MB 限制提示；后端建议补充 `content_length`/字节长度校验并返回业务错误（不新增字段，属实现约束）。
- MIME 信任客户端 `content_type` 可能被伪造；扩展名由文件名提取并写入 DB；需同时校验扩展名白名单（pdf/doc/docx/md/txt/html/csv/xls/xlsx），并拒绝空文件名/异常扩展名。
- 删除知识库的 MinIO 清理：ORM `cascade="all, delete-orphan"` 只删除数据库文档/分段，**不会删除 MinIO 对象**，会留下孤儿文件；`delete_kb` 需先遍历文档 `minio_path` 调用 MinIO 删除（容忍对象不存在），并注意删除前需加载 documents 关系。
- 删除文档时 `delete_object` 失败是否阻断数据库删除：当前先同步调用删除 MinIO 再删库，MinIO 异常会中断删除；需明确策略（建议记录日志并继续删除数据库记录，或先删库后异步清理）。
- 上传接口当前已挂 `get_current_user`，需替换为 `require_permission("knowledge:upload")` 并继续使用 `current_user` 记录 `uploaded_by`；其余上传相关接口（重试）同样限定 `knowledge:upload`。
- 删除文档后计数更新：`document_count - 1`、`segment_count - doc.segment_count`，并用 `max(0, ...)` 防止负数；分段删除同时递减文档与知识库计数，注意与文档级联删除可能重复计数（ORM 级联删除分段不会走 `delete_segment`，不重复；但需确认）。
- 文档状态流转：上传后 `pending`；处理/重试任务当前为 TODO（`background_tasks` 未实际调度），`retry` 仅允许 `status="failed"` 的文档（`43011`），非失败状态返回业务错误；前端重试按钮仅在失败行展示。
- `DocumentRead.uploaded_at` 来自 `doc.created_at`（别名转换），后端没有独立 `uploaded_at` 列，前端类型需对应。
- 分段列表接口有两个：按知识库 `GET /{kb_id}/segments` 与按文档 `GET /{kb_id}/documents/{doc_id}/segments`；前端分段管理页需明确入口与返回的 `PageResult` 结构。
- 更新知识库基础信息 `PUT /{kb_id}` 与服务配置 `PUT /{kb_id}/config` 均映射 `knowledge:update`；配置字段校验范围由 Pydantic 约束，更新为部分字段可选。
- 路径顺序：`/knowledge-bases/{kb_id}/documents/{doc_id}/segments` 与 `/{kb_id}/segments` 不冲突，FastAPI 按路径长度/注册顺序匹配，实施时保持现有顺序。

---

## 1. 模块概述

### 1.1 职责与边界

| 职责 | 说明 |
|------|------|
| 知识库管理 | 创建、分页列表、详情、更新名称/描述/向量模型、更新分段/检索配置、删除 |
| 文档管理 | 上传文档到 MinIO、文档分页列表、删除文档（同步清理对象与计数）、失败重试 |
| 分段管理 | 按知识库/文档分页查询分段、编辑分段内容、删除分段并修正计数 |
| 检索测试 | `knowledge:test` 权限与接口占位（真实检索待实现） |

范围内：知识库、文档、分段的元数据管理与 MinIO 文件存取。范围外：文档解析/分词/向量化任务实现（TODO）、真实向量检索、OCR、文档预览下载接口。

### 1.2 涉及文件

| 路径 | 角色 |
|------|------|
| `src/modules/knowledge/model.py` | `KnowledgeBase`、`Document`、`Segment` |
| `src/modules/knowledge/schema.py` | 知识库/文档/分段/检索测试 Schema |
| `src/modules/knowledge/repository.py` | `KnowledgeBaseRepository`、`DocumentRepository`、`SegmentRepository` |
| `src/modules/knowledge/service.py` | `KnowledgeService`（CRUD、上传、删除、重试、分段、检索测试占位） |
| `src/modules/knowledge/api.py` | 15 个路由（上传接口已依赖 `get_current_user`，需替换为权限依赖） |
| `src/infra/minio_client.py` | `upload_file`、`delete_object`、`ensure_bucket_exists` |
| `app/src/pages/knowledge/*` | 6 个页面组件 |
| `docs/ui/v5_kb.html` | 原型 |

## 2. 架构设计

### 2.1 后端分层

| 层 | 职责与约定 |
|----|-----------|
| `api.py` | 路由与 `get_knowledge_service(db)`；15 个路由按 2.2 节声明 `knowledge:*`；上传接收 `UploadFile` 与 `BackgroundTasks`，传当前用户 |
| `schema.py` | 创建/更新/配置更新、Read 模型；分页与范围校验；`DocumentRead.from_orm_with_alias` 映射 `uploaded_at` |
| `service.py` | 知识库 CRUD、上传（MIME/扩展名校验、MinIO 上传、计数）、删除（MinIO 清理、计数）、重试（清分段、重置状态）、分段 CRUD（计数修正）、检索测试占位 |
| `repository.py` | 知识库分页搜索；文档按知识库分页/按 id+知识库查询；分段按知识库/文档分页、按文档删除 |
| `model.py` | 三表关系（`documents`/`segments` `delete-orphan`、`CASCADE`） |

### 2.2 接口清单与权限码映射

| 方法 | 路径 | 权限码 | 请求/响应要点 |
|------|------|--------|---------------|
| POST | `/api/v1/knowledge-bases` | `knowledge:create` | 请求 `KnowledgeBaseCreate`；响应 `KnowledgeBaseRead`（初始 `status=empty`） |
| GET | `/api/v1/knowledge-bases` | `knowledge:read` | 分页 `page/page_size/keyword`；响应 `PageResult<KnowledgeBaseRead>` |
| GET | `/api/v1/knowledge-bases/{kb_id}` | `knowledge:read` | 响应 `KnowledgeBaseRead` |
| PUT | `/api/v1/knowledge-bases/{kb_id}` | `knowledge:update` | 请求 `KnowledgeBaseUpdate{name?,description?,embedding_model?}` |
| PUT | `/api/v1/knowledge-bases/{kb_id}/config` | `knowledge:update` | 请求 `KnowledgeBaseConfigUpdate`（分段/检索配置） |
| DELETE | `/api/v1/knowledge-bases/{kb_id}` | `knowledge:delete` | 删除知识库；需清理文档/分段与 MinIO 对象 |
| POST | `/api/v1/knowledge-bases/{kb_id}/documents` | `knowledge:upload` | multipart `file`；响应 `DocumentRead`；记录 `uploaded_by` |
| GET | `/api/v1/knowledge-bases/{kb_id}/documents` | `knowledge:read` | 分页；响应 `PageResult<DocumentRead>` |
| DELETE | `/api/v1/knowledge-bases/{kb_id}/documents/{doc_id}` | `knowledge:delete` | 删除文档 + MinIO 对象 + 计数 |
| POST | `/api/v1/knowledge-bases/{kb_id}/documents/{doc_id}/retry` | `knowledge:upload` | 仅 `failed` 文档可重试（`43011`）；清旧分段、重置 `pending` |
| GET | `/api/v1/knowledge-bases/{kb_id}/documents/{doc_id}/segments` | `knowledge:read` | 文档分段分页；响应 `PageResult<SegmentRead>` |
| GET | `/api/v1/knowledge-bases/{kb_id}/segments` | `knowledge:read` | 知识库分段分页；响应 `PageResult<SegmentRead>` |
| PUT | `/api/v1/knowledge-bases/{kb_id}/segments/{seg_id}` | `knowledge:update` | 请求 `{content}`；更新 `word_count`/`token_count` |
| DELETE | `/api/v1/knowledge-bases/{kb_id}/segments/{seg_id}` | `knowledge:delete` | 删除分段并递减文档/知识库计数 |
| POST | `/api/v1/knowledge-bases/{kb_id}/retrieval-test` | `knowledge:test` | 请求 `RetrievalTestRequest{query,strategy,top_k,similarity_threshold}`；响应 `list<RetrievalTestResult>`（当前未实现，返回 null） |

### 2.3 关键业务流程

| 流程 | 规则 |
|------|------|
| 创建知识库 | 写入名称、描述、embedding_model、分段/检索配置；初始 `status=empty`、计数 0、`created_by=当前用户` |
| 更新配置 | `PUT /{kb_id}` 改基础信息；`PUT /{kb_id}/config` 改分段/检索参数；均部分更新、范围校验 |
| 上传文档 | 校验知识库存在（`43001`）→ 校验 MIME 白名单（`43002`）→ 提取/校验扩展名 → 生成 `kb/{kb_id}/{uuid}.{ext}` 上传 MinIO → 写 `documents`（`status=pending`）→ `document_count+1` → 返回 `DocumentRead` |
| 删除文档 | 按 `(kb_id, doc_id)` 查文档（不存在 `43002`）→ 删除 MinIO 对象 → 计数回退 → 删除文档（级联删除分段） |
| 重试文档 | 查文档 → 非 `failed` 返回 `43011` → 删除该文档旧分段 → 状态重置 `pending`、清空 `error_message`、`segment_count=0` → 返回（实际处理任务为 TODO） |
| 编辑分段 | 查分段并校验 `knowledge_base_id`（不存在 `43003`）→ 更新 `content`、`word_count`、`token_count`（当前 token 近似为字符数，TODO） |
| 删除分段 | 查分段并校验归属 → 文档计数 `-1`、知识库计数 `-1`（`max(0, ...)`）→ 删除分段 |
| 删除知识库 | 存在性检查（`43001`）→ 遍历文档清理 MinIO → 删除知识库（级联删除文档/分段）→ 返回 |
| 检索测试 | 校验知识库存在 → 当前返回 `None`（占位）；真实文本/向量检索待后续实现 |

### 2.4 前端架构

| 项 | 约定 |
|----|------|
| 页面组件 | `knowledge/List.tsx`、`Create.tsx`、`Detail.tsx`、`Documents.tsx`、`Segments.tsx`、`Test.tsx` |
| 路由 | `/knowledge`、`/knowledge/create`、`/knowledge/:id`、`/knowledge/:id/documents`、`/knowledge/:id/segments`、`/knowledge/:id/test` |
| 服务层 | `services/api/knowledge.ts`、`services/types/knowledge.ts` 镜像后端 Schema |
| 菜单权限 | “知识库”按 `knowledge:read` 显隐；上传/检索测试等操作按 403 统一提示 |
| 401/403 | 沿用统一约定（401 跳登录、403 提示无权限） |

## 3. UI 设计

### 3.1 页面清单

| 路由 | 组件 | 原型 | 说明 |
|------|------|------|------|
| `/knowledge` | `knowledge/List.tsx` | `docs/ui/v5_kb.html` | 知识库列表 |
| `/knowledge/create` | `knowledge/Create.tsx` | `docs/ui/v5_kb.html`（新建向导） | 创建知识库（基础信息 + 分段/检索配置） |
| `/knowledge/:id` | `knowledge/Detail.tsx` | `docs/ui/v5_kb.html`（详情） | 知识库详情与配置摘要，子页入口 |
| `/knowledge/:id/documents` | `knowledge/Documents.tsx` | `docs/ui/v5_kb.html`（文档列表+上传） | 文档上传/列表/删除/重试 |
| `/knowledge/:id/segments` | `knowledge/Segments.tsx` | `docs/ui/v5_kb.html`（分段列表） | 分段列表/编辑/删除 |
| `/knowledge/:id/test` | `knowledge/Test.tsx` | `docs/ui/v5_kb.html`（检索测试） | 检索测试（占位态处理） |

### 3.2 知识库列表与创建

| 页面 | 区块与交互 |
|------|-----------|
| 列表 | 页头“知识库管理”+ 新建按钮；搜索栏；表格列：名称、描述（截断）、向量模型、文档数、分段数、状态（空/索引中/就绪/异常）、更新时间、操作（查看、文档、分段、检索测试、删除）；删除确认文案含“将删除全部文档与分段（及 MinIO 文件）”；空态/加载/搜索无结果/错误重试/分页 |
| 创建 | 第一步基础信息：名称、描述、向量化模型（默认 `text-embedding-ada-002`）；第二步分段与检索：分段方式（fixed/sentence/paragraph）、分段大小（100–2000，默认 500）、重叠（0–500，默认 50）、检索策略（vector/fulltext/hybrid）、top_k（1–20，默认 5）、相似度阈值（0–1，默认 0.7）；表单校验与提交 loading |
| 详情 | 基础信息、状态徽标、配置摘要（分段方式/大小/重叠、检索策略/top_k/阈值）、计数；快捷入口“文档管理”“分段管理”“检索测试”；可编辑基础信息与配置 |

### 3.3 文档管理页面

| 区块 | 内容与交互 |
|------|-----------|
| 上传区 | 拖拽/点击上传；提示支持格式（PDF/DOC/DOCX/TXT/MD/HTML/CSV/XLS/XLSX）与单文件 10MB 建议上限；上传中进度条；成功后刷新列表 |
| 文档表格 | 文件名、类型（扩展名徽标）、大小、状态（待处理/处理中/已完成/失败）、分段数、字数、上传者、上传时间、处理时间、操作（查看分段、重试（仅失败）、删除） |
| 错误展示 | 失败文档在状态旁展示 `error_message`（截断 + 悬浮完整） |
| 删除确认 | 展示文件名与“将同时删除该文档的分段与原始文件”；确认后刷新列表与知识库计数 |
| 状态 | 加载骨架、空态（引导上传）、分页、上传/重试/删除失败提示 |

### 3.4 分段管理页面

| 区块 | 内容与交互 |
|------|-----------|
| 筛选 | 按文档筛选（可选下拉，调用文档列表或按文档分段接口） |
| 分段列表 | 序号 `position`、内容预览（多行截断 + 展开）、字数、token 数、命中次数、操作（编辑、删除） |
| 编辑弹窗/抽屉 | 大文本区域编辑 `content`；字数实时统计；保存 loading；成功后刷新该分段字数/token |
| 删除确认 | 提示删除分段将影响知识库检索结果；确认后刷新列表与计数 |
| 状态 | 空态（“暂无分段，上传文档并完成处理后生成”）、加载、错误重试、分页 |

### 3.5 检索测试页面

| 区块 | 内容与交互 |
|------|-----------|
| 查询区 | 查询文本、检索策略（默认继承知识库配置）、top_k（1–20）、相似度阈值（0–1）；“开始检索”按钮 |
| 结果区 | 命中分段列表：得分、来源文档名、序号、内容（高亮关键片段可选）；无结果提示 |
| 占位态 | 后端返回 `null`/空时显示“未获取到检索结果（检索测试能力待完善）”，不报错、不白屏 |
| 状态 | 加载中、空结果、错误重试 |

### 3.6 原型要求（`v5_kb.html`）

覆盖知识库列表、创建向导、详情、文档上传与状态、分段编辑、检索测试占位/结果态，以及空/加载/错误/删除确认状态；按 `?role=operator` 等模拟隐藏无权限菜单。

## 4. 数据库设计

### 4.1 概念模型（类图）

```mermaid
classDiagram
    class KnowledgeBase {
        +int id
        +string name
        +string description
        +string status
        +int document_count
        +int segment_count
        +string embedding_model
        +string chunk_method
        +int chunk_size
        +int chunk_overlap
        +string retrieval_strategy
        +int top_k
        +float similarity_threshold
        +string created_by
        +datetime created_at
        +datetime updated_at
    }
    class Document {
        +int id
        +int knowledge_base_id
        +string file_name
        +string file_type
        +string file_size
        +string minio_path
        +string status
        +int segment_count
        +int word_count
        +string error_message
        +string uploaded_by
        +datetime processed_at
        +datetime created_at
        +datetime updated_at
    }
    class Segment {
        +int id
        +int knowledge_base_id
        +int document_id
        +int position
        +text content
        +int word_count
        +int token_count
        +int hit_count
        +datetime created_at
        +datetime updated_at
    }
    KnowledgeBase "1" *-- "0..*" Document : 包含文档
    Document "1" *-- "0..*" Segment : 切分为分段
    KnowledgeBase "1" -- "0..*" Segment : 归属知识库
```

### 4.2 物理模型（ER 模型）

```mermaid
erDiagram
    KNOWLEDGE_BASES {
        bigint id PK
        string name "名称，最长200"
        string description "可空，最长500"
        string status "empty/indexing/ready/error，默认 empty"
        int document_count "默认0"
        int segment_count "默认0"
        string embedding_model "默认 text-embedding-ada-002"
        string chunk_method "fixed/sentence/paragraph，默认 fixed"
        int chunk_size "100-2000，默认500"
        int chunk_overlap "0-500，默认50"
        string retrieval_strategy "vector/fulltext/hybrid，默认 hybrid"
        int top_k "1-20，默认5"
        float similarity_threshold "0.0-1.0，默认0.7"
        string created_by "可空"
        datetime created_at
        datetime updated_at
    }
    DOCUMENTS {
        bigint id PK
        bigint knowledge_base_id FK "knowledge_bases.id CASCADE"
        string file_name "最长500"
        string file_type "pdf/docx/md/txt/html/csv 等扩展名"
        string file_size "可空，人类可读"
        string minio_path "可空，MinIO 对象路径"
        string status "pending/processing/completed/failed"
        int segment_count "默认0"
        int word_count "默认0"
        text error_message "可空"
        string uploaded_by "可空"
        datetime processed_at "可空"
        datetime created_at
        datetime updated_at
    }
    SEGMENTS {
        bigint id PK
        bigint knowledge_base_id FK "knowledge_bases.id CASCADE"
        bigint document_id FK "documents.id CASCADE"
        int position "文档内序号"
        text content "分段内容"
        int word_count "默认0"
        int token_count "默认0"
        int hit_count "默认0"
        datetime created_at
        datetime updated_at
    }
    KNOWLEDGE_BASES ||--o{ DOCUMENTS : "包含文档 CASCADE"
    DOCUMENTS ||--o{ SEGMENTS : "切分为分段 CASCADE"
    KNOWLEDGE_BASES ||--o{ SEGMENTS : "归属知识库 CASCADE"
```

### 4.3 表结构与数据规则

| 表 | 规则 |
|----|------|
| `knowledge_bases` | 名称/描述/向量模型/分段策略/检索策略字段及范围见 ER；`status` 由业务流程维护；`document_count`/`segment_count` 冗余计数 |
| `documents` | `knowledge_base_id` 外键 `CASCADE`；`file_type` 存扩展名；`minio_path` 存对象路径不对外下载；状态流转 `pending → processing → completed/failed` |
| `segments` | 同时冗余 `knowledge_base_id` 与 `document_id`；两个外键均 `CASCADE`；`position` 为文档内序号 |
| 级联 | 删除知识库 → 文档/分段级联删除；删除文档 → 分段级联删除；MinIO 对象需 Service 同步清理 |
| 对象存储 | 桶 `knowledge-docs`；对象名 `kb/{kb_id}/{uuid}.{ext}` |

- V2 无表结构变更；种子数据 3 个知识库、4 篇文档、8 个分段（含状态/配置示例，见 `init_data.py`）。
- 建议索引：`documents.knowledge_base_id`、`segments.knowledge_base_id`、`segments.document_id`（如采纳，按 `database-plan.md` 迁移）。

## 5. 任务分解（Tasks）

### Task 1: 知识库模块接口授权与安全/一致性修正

**Files:**
- Modify: `src/modules/knowledge/api.py`（15 个路由声明 `knowledge:*`；上传从 `get_current_user` 改为 `require_permission("knowledge:upload")` 并传当前用户）
- Modify: `src/modules/knowledge/service.py`（扩展名校验、文件大小上限、删除知识库清理 MinIO、删除文档 MinIO 容错、计数一致性）
- Test: `test/`（知识库接口权限、上传类型校验、级联与计数断言）
- Create: `docs/design/plans/knowledge-plan.md`（本文件）

**Interfaces:**
- Consumes: `require_permission(permission_code: str)`、`get_current_user`、MinIO `upload_file/delete_object`、`KnowledgeService` 现有方法
- Produces: 15 个路由权限码（2.2 节）；上传扩展名/大小校验；删除知识库/文档的 MinIO 清理策略；计数修正规则

- [ ] **Step 1: 逐路由声明权限**

按 2.2 节为 15 个路由挂载对应 `require_permission`；上传/重试使用 `knowledge:upload`；检索测试使用 `knowledge:test`；删除类使用 `knowledge:delete`；更新类使用 `knowledge:update`；查询类使用 `knowledge:read`。

- [ ] **Step 2: 记录当前用户**

上传依赖返回 `User`，将 `current_user` 传给 Service（统一使用 `username` 或 id 字符串）；重试/分段编辑若有操作人字段（当前无）不新增。

- [ ] **Step 3: 修正删除与上传规则**

- 删除知识库：加载其文档并逐个删除 MinIO 对象（对象不存在不报错），再删除知识库（级联文档/分段）。
- 删除文档：MinIO 删除失败记录日志但不阻断数据库删除（或按评审结论统一策略）。
- 上传：同时校验 MIME 与扩展名白名单；字节长度超过 10MB 返回明确业务错误。
- 检索测试：保持占位返回并确保前端可处理 `null`；在文档/注释中标注未实现。

- [ ] **Step 4: 验证**

- 未登录 → 401；viewer 仅 GET 类 200，上传/编辑/删除/检索测试 403；operator/admin 全通。
- 上传合法文件成功、非法 MIME/扩展名返回 `43002`、超限返回明确错误；上传后 `document_count` 增加。
- 删除文档后 MinIO 对象删除、计数回退、分段被清理；对象不存在不报错。
- 删除知识库后其文档/分段清理且 MinIO 对象清理。
- 重试仅对 `failed` 文档生效（`43011` 对其他状态）。
- 检索测试接口按权限可访问，返回结构不报 500。
- 运行 `pytest` 通过。

- [ ] **Step 5: 提交**

提交后端改动与测试，提交信息由用户指定。

### Task 2: 知识库页面原型与前端设计落位

**Files:**
- Modify: `docs/ui/v5_kb.html`（知识库列表、创建向导、详情、文档上传与状态、分段编辑、检索测试占位/结果态）
- Review/Modify: `app/src/pages/knowledge/List.tsx`、`Create.tsx`、`Detail.tsx`、`Documents.tsx`、`Segments.tsx`、`Test.tsx`；`app/src/services/api/knowledge.ts`、`types/knowledge.ts`
- Create: `docs/design/plans/knowledge-plan.md` 第 3 章（已完成初稿）

**Interfaces:**
- Consumes: 本文 2.2 节接口约定、`ui-design-plan.md` 2.4 节组件规范
- Produces: 知识库 6 个页面的结构/交互/状态规格；上传区与检索测试占位态；按 `knowledge:read` 的菜单显隐行为

- [ ] **Step 1: 完善原型**

在 `v5_kb.html` 补齐列表、创建向导（两段配置）、详情、文档上传区与状态、分段编辑弹窗、检索测试查询与占位/结果态、删除确认及空/加载/错误状态。

- [ ] **Step 2: 核对前端页面**

字段与校验范围、上传类型/大小提示、`uploaded_at` 展示、重试仅失败行可见、检索测试空结果展示、403 统一提示与原型一致。

- [ ] **Step 3: 验证**

`cd app && npm run lint`、`cd app && npm run build` 通过；手工以 admin/viewer/operator 走查列表、创建、上传（合法/非法/超限）、删除（文档/知识库）、分段编辑、检索测试与 403。

- [ ] **Step 4: 提交**

提交原型与前端改动，提交信息由用户指定。

## 6. 验收标准

- [ ] 15 个路由权限声明与 `rbac-plan.md` 6.3.7 节一致；viewer 仅读、operator/admin 全通。
- [ ] 上传校验 MIME + 扩展名 + 大小；`uploaded_by` 记录当前用户；文档计数正确。
- [ ] 删除文档/知识库同步清理 MinIO 对象（缺对象不报错）；级联清理文档/分段；计数不为负。
- [ ] 重试仅 `failed` 文档；分段编辑/删除计数正确；检索测试占位返回可被前端安全处理。
- [ ] 知识库 6 个页面与原型覆盖列表、创建向导、详情、文档上传/管理、分段编辑、检索测试及各类状态。
- [ ] 数据库设计仅复用 `knowledge_bases`、`documents`、`segments` 及级联关系，字段与 `database-plan.md` 一致。
