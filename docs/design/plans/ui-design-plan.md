# UI 页面设计计划书（UI Design Plan）

> **已被取代（2026-12-18）**：本项目 UI 原型与视觉基线已更新为 `docs/design/ui/` 下的淡蓝色系独立静态原型库（HTML / CSS / JS 分文件 + 每页全页高清 PNG，说明见 `docs/design/ui/ChenguangAgentDesign.md`）。本文档中旧暖色令牌（`#2C3E50` / `#EFA47F` / `#D7393B`）、`docs/ui/` 单文件内联原型、1440 基线、240px 侧栏与 56px 顶栏等描述仅作 V2 历史规划参考，不再作为实现或评审依据；**本文元信息与任务步骤中的所有旧设计基线字段均已失效**。页面清单与路由仍与 PRD V3 保持一致。

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 文档版本：V1.0 ｜ 编写日期：2026-12-17 ｜ 状态：待评审
> 需求依据：`docs/prd/PROJECT_SPEC_V2.md`（V2.0）第 5.6、9、10.4 章
> 关联计划：`architecture-plan.md`、`rbac-plan.md`、各业务模块 `*-plan.md`
> 设计基线：现行基线为 `docs/design/ui/` 与 `docs/design/ui/ChenguangAgentDesign.md`（旧 `docs/ui/ChenguangAgentPrototype.json`、`docs/ui/v1..v9*.html` 仅作历史参考）
> 文档性质：**设计计划书，不含实现代码**；本文规定页面设计、交互与原型文件规范。

**Goal:** 定义辰光 Agent 平台 PC Web 端（React 生态）的页面设计基线、静态原型（HTML + CSS + JavaScript）组织规范、设计系统、全量页面清单与菜单级权限联动方案。

**Architecture:** 原型层使用独立静态 HTML + CSS + 原生 JavaScript（内联 mock 数据、无构建依赖、双击可开），与 React 生产页面共用同一套设计令牌与页面结构；React 页面按 `pages/<module>/` 组织，外层由 `DashboardLayout`（侧边栏 + 顶栏 + 面包屑）承载，`AuthGuard` 负责登录态；登录页独立于布局。原型与页面一一映射，原型先行验证布局与交互，再落地 React 组件。

**Tech Stack:** 原型：HTML5 + CSS3（CSS 变量）+ 原生 JavaScript；生产：React 19 + TypeScript 5.9 + Vite 7 + React Router 7 + Tailwind CSS 4 + shadcn/Radix + lucide-react。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`

## 全局约束（Global Constraints）

- 目标端：**仅 PC Web**；不做移动端（无鸿蒙/Android/iOS/微信小程序）、不做移动端断点、不做底部导航、不做响应式移动布局。
- 视口基线：设计基线 1440×900；最小支持 1280×720；主内容区可横向滚动而不截断表格。
- 视觉令牌沿用 `ChenguangAgentDesign.md`：主色 `#2C3E50`、强调 `#EFA47F`、辅助 `#1ABC9C`、中性 `#F5F5F5`、警示 `#D7393B`；字体 Inter（正文）+ Playfair Display（标题）。
- 布局：侧边栏固定 240px；顶栏高度 56px；内容区 24px 内边距、12 栅格；卡片圆角 4px、阴影、16px 内边距。
- 原型文件位置：`docs/ui/`，命名 `vN_<模块>.html`；静态页面使用 mock 数据，不调用真实后端，不引入外部 CDN 资源。
- 原型技术限制：单文件自包含（HTML + `<style>` + `<script>`），原生 JavaScript 实现筛选、分页、弹窗、表单校验、权限菜单模拟；不得使用 JSX/TSX 构建步骤。
- 无障碍：文本与背景对比度 ≥ 4.5:1；语义化标签；支持 `prefers-reduced-motion`；弹窗支持 Esc 关闭与焦点约束。
- 权限联动仅到**菜单级**（PRD R6，F2 按钮级本期不做）；前端隐藏不替代后端校验。
- 所有原型页面的侧边栏菜单需支持角色模拟（超级管理员 / admin / operator / viewer），以验证菜单显隐。
- 本计划书系列不编写实现代码；以下描述页面结构、交互与验收口径。

## Review Focus

- 1280×720 下表格列较多时的溢出处理：Agent/模型/权限等宽表必须提供横向滚动容器，操作列固定在右侧或始终可见，不能挤压到不可点击。
- 登录页的验证码加载失败、验证码错误、密码错误、账号禁用四种状态都要有明确提示与“可重试”路径，且刷新验证码不丢失已输入的用户名/密码。
- 401 会话过期时，任何页面上的 API 请求都应清除 token 并跳转 `/login`；跳转后不出现死循环（登录页请求验证码接口必须免鉴权）。
- 403 无权限时给出统一提示（如“无权限执行此操作”），不白屏、不持续重试；直接访问无权限路由时显示无权限页而不是空内容。
- operator 登录后系统管理下的用户/角色/权限菜单必须隐藏，但对话日志、数据统计、API 密钥、审计日志、告警规则、系统配置维持现状显示。
- viewer 登录后 9 个只读菜单全部可见；写操作按钮点击后由后端返回 403 并提示，本期不隐藏按钮（F2 范围外）。
- 长文本（Prompt 正文、知识库描述、错误信息）在列表与详情页的截断/换行/展开规则要统一，避免撑破卡片。
- 空列表、加载中、加载失败、删除确认、分页边界（删除最后一条后回退到上一页）等状态在原型中均有静态演示。
- 中文与英文混排、数字/价格/时间格式统一（价格按货币单位、时间 `YYYY-MM-DD HH:mm`）。

---

## 1. 设计范围与页面清单

### 1.1 页面总量口径

- React 页面文件 **38 个**（`app/src/pages/**/` 下除 `index.ts` 与 `README.md`）。
- 前端路由 **41 条**（`app/src/App.tsx`）。
- 静态原型文件现有 **9 个**（`docs/ui/v1_dashboard.html` ～ `v9_system.html`）；本期计划补充登录页原型 `v0_login.html`，并在既有原型的系统管理页补充用户/角色/权限三个子页面视图与角色模拟开关。

### 1.2 全量页面清单与原型映射

| 分组 | 路由 | 页面组件（`app/src/pages/`） | 对应原型 | 页面类型 | 权限（菜单级） |
|------|------|------------------------------|----------|----------|----------------|
| 登录 | `/login` | `Login.tsx` | `v0_login.html`（**待补充**） | 表单页 | 公开 |
| 工作台 | `/` | `Dashboard.tsx` | `v1_dashboard.html` | 统计看板 | 仅认证 |
| 个人中心 | `/profile` | `Profile.tsx` | 纳入顶栏用户下拉原型说明 | 详情/表单 | 仅认证 |
| 个人设置 | `/settings` | `Settings.tsx` | 纳入顶栏用户下拉原型说明 | 表单 | 仅认证 |
| Agent 列表 | `/agents` | `agent/List.tsx` | `v2_agents.html` | 列表页 | `agent:read` |
| Agent 新建 | `/agents/create` | `agent/Create.tsx` | `v2_agents.html`（新建态） | 表单页 | `agent:read` |
| Agent 详情 | `/agents/:id` | `agent/Detail.tsx` | `v2_agents.html`（详情抽屉/页） | 详情页 | `agent:read` |
| Agent 编辑 | `/agents/:id/edit` | `agent/Create.tsx` | `v2_agents.html`（编辑态） | 表单页 | `agent:read` |
| Agent 测试 | `/agents/:id/test` | `agent/Test.tsx` | `v2_agents.html`（测试视图） | 交互测试 | `agent:read` |
| Agent 版本 | `/agents/:id/versions` | `agent/Versions.tsx` | `v2_agents.html`（版本视图） | 列表/时间线 | `agent:read` |
| Agent 监控 | `/agents/:id/monitor` | `agent/Monitor.tsx` | `v2_agents.html`（监控视图） | 看板 | `agent:read` |
| 模型列表 | `/models` | `model/List.tsx` | `v3_models.html` | 列表页 | `model:read` |
| 模型新建 | `/models/create` | `model/Create.tsx` | `v3_models.html`（表单） | 表单页 | `model:read` |
| 模型编辑 | `/models/:id/edit` | `model/Create.tsx` | `v3_models.html`（表单） | 表单页 | `model:read` |
| 模型测试 | `/models/:id/test` | `model/Test.tsx` | `v3_models.html`（测试弹窗） | 交互测试 | `model:read` |
| 供应商管理 | `/models/providers` | `model/Providers.tsx` | `v3_models.html`（供应商分区） | 列表+弹窗 | `provider:read`（含于模型管理菜单，见 4.2） |
| Prompt 列表 | `/prompts` | `prompt/List.tsx` | `v4_prompts.html` | 列表页 | `prompt:read` |
| Prompt 新建 | `/prompts/create` | `prompt/Create.tsx` | `v4_prompts.html`（编辑器） | 编辑器页 | `prompt:read` |
| Prompt 编辑 | `/prompts/:id/edit` | `prompt/Create.tsx` | `v4_prompts.html`（编辑器） | 编辑器页 | `prompt:read` |
| Prompt 版本 | `/prompts/:id/versions` | `prompt/Versions.tsx` | `v4_prompts.html`（版本抽屉） | 列表/对比 | `prompt:read` |
| 知识库列表 | `/knowledge` | `knowledge/List.tsx` | `v5_kb.html` | 列表页 | `knowledge:read` |
| 知识库新建 | `/knowledge/create` | `knowledge/Create.tsx` | `v5_kb.html`（新建向导） | 表单/向导 | `knowledge:read` |
| 知识库详情 | `/knowledge/:id` | `knowledge/Detail.tsx` | `v5_kb.html`（详情） | 详情页 | `knowledge:read` |
| 文档管理 | `/knowledge/:id/documents` | `knowledge/Documents.tsx` | `v5_kb.html`（文档列表+上传） | 列表+上传 | `knowledge:read` |
| 分段管理 | `/knowledge/:id/segments` | `knowledge/Segments.tsx` | `v5_kb.html`（分段列表） | 列表+编辑 | `knowledge:read` |
| 检索测试 | `/knowledge/:id/test` | `knowledge/Test.tsx` | `v5_kb.html`（检索测试） | 交互测试 | `knowledge:read` |
| 工具列表 | `/tools` | `tool/List.tsx` | `v6_tools.html` | 列表页 | `tool:read` |
| 工具新建 | `/tools/create` | `tool/Create.tsx` | `v6_tools.html`（表单） | 表单页 | `tool:read` |
| 工具详情 | `/tools/:id` | `tool/Detail.tsx` | `v6_tools.html`（详情/测试） | 详情页 | `tool:read` |
| 对话日志列表 | `/conversations` | `conversation/List.tsx` | `v7_conversations.html` | 列表页 | 维持现状（无后端模块） |
| 对话详情 | `/conversations/:id` | `conversation/Detail.tsx` | `v7_conversations.html`（详情） | 详情页 | 维持现状 |
| 用量统计 | `/analytics` | `analytics/Usage.tsx` | `v8_analytics.html` | 看板 | 维持现状 |
| 费用分析 | `/analytics/costs` | `analytics/Costs.tsx` | `v8_analytics.html`（费用视图） | 看板 | 维持现状 |
| 效果评估 | `/analytics/evaluation` | `analytics/Evaluation.tsx` | `v8_analytics.html`（评估视图） | 看板 | 维持现状 |
| 用户管理 | `/system/users` | `system/Users.tsx` | `v9_system.html`（用户分区） | 列表+弹窗 | `user:read` |
| 角色管理 | `/system/roles` | `system/Roles.tsx` | `v9_system.html`（角色分区） | 列表+权限分配 | `role:read` |
| 权限管理 | `/system/permissions` | `system/Permissions.tsx` | `v9_system.html`（权限分区） | 列表+弹窗 | `permission:read` |
| API 密钥 | `/system/api-keys` | `system/ApiKeys.tsx` | `v9_system.html`（入口卡片） | 列表页 | 维持现状 |
| 审计日志 | `/system/audit` | `system/Audit.tsx` | `v9_system.html`（入口卡片） | 列表页 | 维持现状 |
| 告警规则 | `/system/alerts` | `system/Alerts.tsx` | `v9_system.html`（入口卡片） | 列表页 | 维持现状 |
| 系统配置 | `/system/settings` | `system/Settings.tsx` | `v9_system.html`（入口卡片） | 表单页 | 维持现状 |

> 当前 `v9_system.html` 仅包含系统管理入口卡片与用户/权限表格，需在本期原型补充中拆分为“用户管理 / 角色管理 / 权限管理”三个可切换视图，并加入角色模拟开关。

## 2. 设计系统（Design System）

### 2.1 颜色令牌

| 令牌 | 色值 | 用途 |
|------|------|------|
| `--color-primary` | `#2C3E50` | 侧边栏、主标题、主按钮悬停态 |
| `--color-accent` | `#EFA47F` | 强调按钮、选中态、统计卡点缀 |
| `--color-teal` | `#1ABC9C` | 成功/已连接/已发布状态 |
| `--color-neutral` | `#F5F5F5` | 页面背景、卡片底色 |
| `--color-danger` | `#D7393B` | 删除、错误、禁用状态 |
| `--color-text` | `#1F2937` | 正文文字 |
| `--color-muted` | `#6B7280` | 辅助说明、面包屑、占位符 |
| `--color-border` | `#E5E7EB` | 分割线、输入框边框 |
| `--color-surface` | `#FFFFFF` | 卡片、表格背景 |

状态色约定：草稿/未启用灰、就绪/启用/已连接/已发布绿（teal）、处理中/索引中橙（accent）、失败/错误红（danger）、不可用/限流红或灰。

### 2.2 字体与排版

| 项 | 规格 |
|----|------|
| 正文 | Inter，16px 基准，行高 1.5；表格/表单辅助文字 14px（最小 12px） |
| 标题 | Playfair Display；页面标题 32px / 行高 1.2；卡片标题 18px / 600；区块标题 16px / 600 |
| 代码/模板内容 | 等宽字体（`JetBrains Mono`/`Consolas` 回退），Prompt 编辑器与 JSON 配置使用 |
| 价格 | 保留 2 位小数显示，单位按 `currency`（USD/CNY） |
| 时间 | `YYYY-MM-DD HH:mm`；相对时间仅用于监控统计 |

### 2.3 布局与栅格

| 区域 | 规格 |
|------|------|
| 侧边栏 | 固定宽度 240px，深色背景 `#2C3E50`，顶部品牌区，主菜单 8 项 + 系统管理分组 7 项；悬停高亮、当前项左侧强调条 |
| 顶栏 | 高度 56px，左侧面包屑（`>` 分隔），右侧用户头像下拉（个人中心、个人设置、退出登录） |
| 内容区 | 24px 内边距，最大宽度自适应；统计卡 4 列（12 栅格各占 3 列）；表格卡占满 12 列 |
| 响应策略 | 仅 PC；最小宽度 1280px；内容区不足时表格横向滚动，不折叠侧边栏为移动抽屉 |

### 2.4 通用组件规范

| 组件 | 设计要点 | 状态 |
|------|----------|------|
| 按钮 | 主按钮（accent 底）、次按钮（描边）、危险按钮（红字无底或红底仅用于确认弹窗）、文字按钮；高度 36px，圆角 4px | 默认/悬停/加载（禁用+spinner）/禁用 |
| 统计卡片 | 标题 + 大数字 + 趋势徽标（增长/下降）；4 列等宽 | 正常/加载骨架/空值显示 `—` |
| 数据表格 | 固定表头、斑马纹、行悬停；操作列按钮默认低对比悬停显现；行内操作：查看/编辑/删除/测试/发布等 | 加载/空态（插画+操作引导）/错误重试/正常 |
| 搜索栏 | 输入框 + 搜索按钮；输入防抖 500ms 或回车触发；可清空；与筛选下拉并排 | 正常/禁用加载 |
| 分页器 | 上一页/页码/下一页 + 每页条数 + 总数 | 单页时仍显示总数；边界按钮禁用 |
| 弹窗 | 400–560px 宽；标题、内容、取消/确认；删除确认按钮红色；Esc 关闭、遮罩点击关闭（表单脏数据时二次确认） | 打开/提交中/错误 |
| 表单 | 标签在上或左对齐；必填星号；blur 校验 + 提交前整体校验；错误红字紧贴控件；服务端业务错误显示在表单顶部 | 默认/聚焦/错误/禁用 |
| 状态徽标 | 圆角胶囊，配合状态色 | 各枚举值统一文案映射 |
| 空态 | 图标 + 一句话说明 + 主操作按钮（如“新建 Agent”） | — |
| 加载态 | 列表用骨架行；按钮用 spinner；全局首屏用居中加载 | — |
| 提示（Toast） | 右上角，成功 3s 自动消失；错误 5s；无权限/网络错误带重试或关闭 | — |
| 权限树 | 按模块分组的复选树，全选/半选；显示权限码与名称；用于角色分配权限 | 展开/收起/勾选 |
| 代码/模板编辑器 | 等宽字体、行号（可选）、变量高亮提示、字数统计 | — |
| 上传区 | 拖拽 + 点击选择；限制类型与大小提示；上传进度条；失败重试 | 空闲/上传中/成功/失败 |
| 标签输入 | 回车添加、点 × 删除，最多数量提示 | — |

### 2.5 交互规范

| 场景 | 规范 |
|------|------|
| 登录 | 用户名、密码、验证码、登录按钮；验证码图片点击/“换一张”刷新；回车提交；错误提示在表单顶部；成功后跳转工作台 |
| 侧边栏折叠 | PC 端可折叠为 64px 图标栏（悬停展开），状态记忆在本地；非移动端抽屉 |
| 面包屑 | 首页 > 模块 > 详情；与侧边栏选中态同步 |
| 删除操作 | 统一二次确认弹窗，标题写明对象名称与影响范围（如“删除供应商将同时删除其下模型”）；确认后禁用按钮直至请求结束 |
| 行点击 | 点击整行进入详情；行尾操作按钮阻止冒泡 |
| 发布/回滚 | 发布弹版本号与变更说明；回滚需选择目标版本并确认；成功后刷新当前版本展示 |
| 分配角色/权限 | 弹窗内勾选，保存后立即刷新详情；不允许取消自己的最后一个管理员角色（服务端兜底） |
| 上传文档 | 支持 txt/md/pdf/docx/html/csv，展示单文件大小上限提示；完成后轮询/刷新处理状态 |
| 检索测试 | 输入问题 + top_k/阈值（可折叠高级设置），展示命中分段、得分、来源文档；空结果给出提示 |
| 只读状态 | viewer 角色：写操作按钮本期不隐藏，点击后由后端 403 触发统一无权限提示 |
| 会话过期 | 任意接口返回 401 → 清除 token → 跳转 `/login`，登录页不弹错误（可带“登录已过期”提示） |

## 3. 静态原型（HTML + CSS + JavaScript）规范

### 3.1 文件组织

| 文件 | 覆盖页面 | 本期动作 |
|------|----------|----------|
| `docs/ui/v0_login.html` | 登录页 | **新增** |
| `docs/ui/v1_dashboard.html` | 工作台 | 保持；核对设计令牌与侧边栏 |
| `docs/ui/v2_agents.html` | Agent 列表/新建/详情/测试/版本/监控 | 保持；补充版本与监控视图静态态 |
| `docs/ui/v3_models.html` | 模型列表/新建/测试 + 供应商管理 | 保持；补充供应商分区与测试连接弹窗 |
| `docs/ui/v4_prompts.html` | Prompt 列表/编辑器/版本 | 保持；补充版本对比/回滚弹窗 |
| `docs/ui/v5_kb.html` | 知识库列表/新建/详情/文档/分段/测试 | 保持；补充上传与检索测试状态 |
| `docs/ui/v6_tools.html` | 工具列表/新建/详情/测试 | 保持；补充启用/禁用与测试结果态 |
| `docs/ui/v7_conversations.html` | 对话日志（无后端模块） | 维持现状 |
| `docs/ui/v8_analytics.html` | 数据统计（无后端模块） | 维持现状 |
| `docs/ui/v9_system.html` | 系统管理：用户/角色/权限 + 4 个占位入口 | 补充用户/角色/权限三视图、角色分配弹窗、菜单权限模拟 |
| `docs/design/ui/ChenguangAgentDesign.md` | 设计系统说明 | 同步 PC-only 约束与权限菜单规则 |

### 3.2 原型技术要求

- 单文件 HTML；CSS 使用 `:root` 变量定义 2.1 设计令牌；不依赖外部字体/图标 CDN，图标用内联 SVG 或字符符号。
- 原生 JavaScript 实现：列表搜索/筛选、分页、行操作弹窗、删除确认、表单校验、标签页切换、模拟数据渲染。
- 每个原型页面顶部或侧边栏底部提供“角色模拟”切换（superadmin / admin / operator / viewer），切换后按 `rbac-plan.md` 4.3 节的菜单映射即时显隐菜单项。
- 使用 URL 查询参数（如 `?role=operator`）或本地状态保持当前模拟角色，便于评审直接打开指定角色视图。
- 设计基准宽度 1440px；在 1280px 宽度下检查表格横向滚动与按钮可见性。
- 原型仅用于设计评审与前端实现对照，不连接真实后端，不引入构建工具。

### 3.3 页面设计要点（V2 重点页面）

| 页面 | 关键区块 | 必须覆盖的状态/交互 |
|------|----------|---------------------|
| 登录页 `v0_login.html` | 品牌区 + 登录卡片（用户名、密码、验证码图片、登录按钮） | 空提交校验、验证码刷新、验证码错误、密码错误、账号禁用、加载中 |
| 用户管理 | 搜索栏、用户表格（用户名/邮箱/状态/角色/最后登录/操作）、新建用户弹窗、分配角色弹窗 | 分页、搜索、空态、删除确认、角色多选 |
| 角色管理 | 角色表格（编码/名称/描述/权限数/操作）、新建编辑弹窗、权限分配树 | 权限树全选/半选、保存成功提示、删除确认 |
| 权限管理 | 权限表格（权限码/名称/描述/操作）、新建编辑弹窗 | 权限码格式提示（`模块:操作`）、重复编码错误提示 |
| Agent 页面族 | 列表（名称/类型/状态/成功率/调用量/版本/操作）、创建/编辑表单（模型、Prompt、知识库、工具多选、配置 JSON）、测试对话、版本列表与回滚、监控图表 | 测试输入/输出、发布弹窗、回滚确认、无模型可选时的引导 |
| 模型/供应商 | 模型列表（名称/Model ID/供应商/能力/上下文/价格/状态/操作）、供应商列表与连接测试 | 测试连接 loading/成功/失败、API Key 掩码显示 |
| Prompt | 列表（名称/分类/版本/变量数/标签/状态/操作）、编辑器（正文 + 变量定义 + 实时预览）、版本列表 | 发布新版本、版本对比、回滚确认、未保存离开提示 |
| 知识库 | 列表（名称/描述/模型/文档数/状态/操作）、详情（配置摘要）、文档列表（上传/状态/重试/删除）、分段列表（编辑/删除）、检索测试 | 上传进度、处理失败重试、分段编辑保存、检索无结果 |
| 工具 | 列表（名称/类型/调用次数/成功率/延迟/状态/操作）、详情（配置/函数定义/测试） | 启停切换确认、测试参数填写与结果展示 |
| 系统管理入口 | 4 个未实现模块的占位卡片保持现状 | 不纳入权限过滤 |

## 4. 菜单级权限联动设计（PRD R6）

### 4.1 菜单数据来源

- 登录成功后调用 `GET /api/v1/users/me` 获取 `is_superuser`、`roles`、`permissions`（详见 `rbac-plan.md` 第 7 章）。
- 前端持有 `currentUser` 状态；判断函数语义：`hasPermission(code) = is_superuser || permissions.includes(code)`。
- `/users/me` 请求失败时：若为 401 则走登录跳转；其他错误按最小权限降级（仅显示不依赖权限码的菜单 + 退出登录入口），并在控制台/Toast 提示。

### 4.2 菜单与权限码映射

| 菜单项 | 路径 | 所需权限码 | 无权限时 | 说明 |
|--------|------|-----------|----------|------|
| 工作台 | `/` | 无（仅认证） | 显示 | 所有登录用户可见 |
| Agent 管理 | `/agents` | `agent:read` | 隐藏 | 子路由同属该菜单 |
| 模型管理 | `/models` | `model:read` | 隐藏 | 供应商管理页 `/models/providers` 同属“模型管理”菜单，进入后接口受 `provider:read` 约束 |
| Prompt 管理 | `/prompts` | `prompt:read` | 隐藏 | — |
| 知识库 | `/knowledge` | `knowledge:read` | 隐藏 | — |
| 工具管理 | `/tools` | `tool:read` | 隐藏 | — |
| 对话日志 | `/conversations` | 无后端权限码 | 维持现状显示 | PRD 第 12 章：另行决策 |
| 数据统计 | `/analytics` | 无后端权限码 | 维持现状显示 | 同上 |
| 系统管理 → 用户管理 | `/system/users` | `user:read` | 隐藏 | 系统管理分组无可见子项时整组隐藏 |
| 系统管理 → 角色管理 | `/system/roles` | `role:read` | 隐藏 | 同上 |
| 系统管理 → 权限管理 | `/system/permissions` | `permission:read` | 隐藏 | 同上 |
| 系统管理 → API 密钥 | `/system/api-keys` | 无后端权限码 | 维持现状显示 | 另行决策 |
| 系统管理 → 审计日志 | `/system/audit` | 无后端权限码 | 维持现状显示 | 另行决策 |
| 系统管理 → 告警规则 | `/system/alerts` | 无后端权限码 | 维持现状显示 | 另行决策 |
| 系统管理 → 系统配置 | `/system/settings` | 无后端权限码 | 维持现状显示 | 另行决策 |

### 4.3 各角色菜单可见性矩阵（原型与前端验收依据）

| 菜单项 | superadmin（`is_superuser`） | admin | operator | viewer |
|--------|:---:|:---:|:---:|:---:|
| 工作台 | ✅ | ✅ | ✅ | ✅ |
| Agent 管理 | ✅ | ✅ | ✅ | ✅ |
| 模型管理 | ✅ | ✅ | ✅ | ✅ |
| Prompt 管理 | ✅ | ✅ | ✅ | ✅ |
| 知识库 | ✅ | ✅ | ✅ | ✅ |
| 工具管理 | ✅ | ✅ | ✅ | ✅ |
| 对话日志 / 数据统计 | ✅（维持现状） | ✅ | ✅ | ✅ |
| 系统管理 → 用户管理 | ✅ | ✅ | ❌ | ✅ |
| 系统管理 → 角色管理 | ✅ | ✅ | ❌ | ✅ |
| 系统管理 → 权限管理 | ✅ | ✅ | ❌ | ✅ |
| 系统管理 → API 密钥/审计日志/告警规则/系统配置 | ✅（维持现状） | ✅ | ✅ | ✅ |

> viewer 拥有全部 9 个 `read` 权限码，因此只读菜单均可见；写操作由后端 403 拦截，按钮级显隐属 F2 后续范围。
> operator 无 user/role/permission 权限码，系统管理分组仅剩 4 个维持现状的占位入口。

### 4.4 直接访问无权限路由的处理

- 菜单隐藏只解决入口问题；用户手动输入 URL 访问 `/system/users` 等时：
  - 页面渲染前先检查 `hasPermission(对应 read 权限码)`；无权限时渲染统一的“无权限访问”占位（说明缺少的权限码 + 返回工作台按钮），不发起列表请求。
  - 若页面内操作触发后端 403，展示统一 Toast“无权限执行此操作”，不跳转、不清 token。
- 后端始终为硬约束：任何 GET/POST/PUT/DELETE 请求都必须携带有效 token 并通过 `require_permission` 校验。

## 5. 任务分解（Tasks）

### Task 1: 设计系统与原型基线核对

**Files:**
- Review: `docs/design/ui/ChenguangAgentDesign.md`、`docs/ui/v1..v9*.html`
- Modify: `docs/design/ui/ChenguangAgentDesign.md`（同步 PC-only 约束与权限菜单规则）
- Create: `docs/design/plans/ui-design-plan.md`（本文件）

**Interfaces:**
- Consumes: 设计基线文档的颜色/字体/布局/交互规则
- Produces: 统一设计令牌表、通用组件规范、PC-only 视口约定

- [ ] **Step 1: 核对现有 9 个原型**

逐一打开 `v1`–`v9`，对照本文 1.2 节页面清单，记录缺失视图（登录页、用户/角色/权限三视图、部分弹窗状态）。

- [ ] **Step 2: 更新设计系统文档**

在 `ChenguangAgentDesign.md` 中明确：仅 PC Web、最小 1280×720、侧边栏 240px、设计令牌与本文 2.1/2.2 节一致；删除或标注“移动端 4 栅格”为不适用范围。

- [ ] **Step 3: 验证**

确认设计令牌在全部原型 CSS 变量中一致（主色/强调/辅助/中性/警示五个色值）；记录不一致文件清单供 Task 2 修复。

- [ ] **Step 4: 提交**

文档纳入本次提交。

### Task 2: 补充与完善静态原型页面

**Files:**
- Create: `docs/ui/v0_login.html`
- Modify: `docs/ui/v9_system.html`（用户/角色/权限三视图 + 权限分配弹窗 + 角色模拟）
- Modify: `docs/ui/v2_agents.html`、`v3_models.html`、`v4_prompts.html`、`v5_kb.html`、`v6_tools.html`（按 3.3 节补齐状态与弹窗）
- Modify: `docs/ui/v1_dashboard.html`（核对令牌与侧边栏菜单项）

**Interfaces:**
- Consumes: Task 1 的设计令牌、本文 3.3 节页面要点、`rbac-plan.md` 4.3 节角色菜单矩阵
- Produces: 可直接在 PC 浏览器打开评审的静态原型；统一角色模拟参数 `?role=superadmin|admin|operator|viewer`

- [ ] **Step 1: 新增登录页原型**

按 3.3 节登录页要求制作 `v0_login.html`，包含验证码刷新、表单校验与错误态演示。

- [ ] **Step 2: 完善系统管理原型**

在 `v9_system.html` 增加用户管理、角色管理（含权限分配树）、权限管理三个可切换视图及对应弹窗；按菜单映射实现角色模拟下的菜单显隐。

- [ ] **Step 3: 补齐业务模块原型状态**

按 3.3 节为 Agent/模型/Prompt/知识库/工具原型补齐空态、加载态、错误态、删除确认、发布/回滚/测试/上传等关键交互的静态演示。

- [ ] **Step 4: 验证**

在 1280×720 与 1440×900 两种视口下逐页检查：无横向溢出布局破坏、操作按钮可见、菜单按 `?role=operator` 正确隐藏用户/角色/权限项；弹出层可用 Esc 关闭。预期结果：全部页面通过检查。

- [ ] **Step 5: 提交**

仅提交 `docs/ui/` 下本次有意修改的原型文件；不提交无关本地改动。

### Task 3: React 页面与菜单权限联动实现计划落位

**Files:**
- Modify: `app/src/layouts/DashboardLayout.tsx`（菜单按权限码过滤）
- Modify: `app/src/services/api/client.ts`（403 统一提示分支）
- Modify: `app/src/services/auth.ts`、`app/src/services/api/auth.ts`（登录后拉取 `/users/me`）
- Create: 前端用户上下文/权限判断工具（如 `app/src/hooks/` 下新增文件，由实施阶段确定命名）
- Modify: 各页面按本文 1.2 节对照原型落地（实施阶段按模块计划推进）

**Interfaces:**
- Consumes: `GET /api/v1/users/me` 返回的 `is_superuser: bool`、`roles`、`permissions: string[]`；`rbac-plan.md` 4.2 节菜单映射
- Produces: `hasPermission(code: string): boolean` 语义（`is_superuser || permissions.includes(code)`）；菜单渲染前的权限过滤；无权限路由占位页

- [ ] **Step 1: 菜单过滤**

将 `DashboardLayout.tsx` 的 `menuItems` 与 `systemMenuItems` 改为菜单项携带 `permission` 字段，按 `hasPermission` 过滤；无 `permission` 的项维持显示；无可见子项时隐藏“系统管理”分组标题。

- [ ] **Step 2: 登录态联动**

登录成功后调用 `/users/me` 并保存 `is_superuser`、`roles`、`permissions`；退出登录清除；页面刷新时重新拉取；401 时清 token 跳转保持现有行为。

- [ ] **Step 3: 403 处理**

`client.ts` 对 `res.status === 403` 抛出可识别的无权限错误并展示统一提示，不执行清 token/跳转。

- [ ] **Step 4: 验证**

使用四个角色账号登录：superadmin/admin 可见全部菜单；operator 隐藏用户/角色/权限管理；viewer 可见全部只读菜单。以 operator 手动访问 `/system/users` 显示无权限占位；调用写接口返回 403 并出现统一提示。运行 `cd app && npm run lint` 与 `cd app && npm run build` 通过。

- [ ] **Step 5: 提交**

提交前端改动，提交信息由用户指定。

### Task 4: UI 设计评审与验收

**Files:**
- Review: `docs/design/plans/ui-design-plan.md`、`docs/ui/*.html`、`docs/design/ui/ChenguangAgentDesign.md`

**Interfaces:**
- Consumes: PRD V2 第 5.6、10.4 章
- Produces: UI 评审结论与问题清单

- [ ] **Step 1: 需求覆盖核对**

核对 PRD R6 与 AC 10.4：登录后获取权限码、侧边栏按权限码显隐、超管可见全部菜单，均可在本文与原型中找到对应设计。

- [ ] **Step 2: 原型走查**

按 4.3 节矩阵以四个角色走查 `?role=` 原型，确认菜单显隐与矩阵一致；检查 3.3 节状态覆盖。

- [ ] **Step 3: 无代码核对**

确认本计划书不含 HTML/CSS/JS/TSX 实现代码（Mermaid 与表格除外）。

## 6. 验收标准

- [ ] 全量页面清单覆盖 41 条路由、38 个页面组件，并映射到 10 个原型文件（含新增 `v0_login.html`）。
- [ ] 设计系统（颜色、字体、布局、组件、交互）成表且与现有原型一致。
- [ ] 原型技术规范明确：单文件 HTML + CSS + 原生 JS、mock 数据、无构建依赖、PC 视口基线。
- [ ] 菜单权限映射覆盖 8 个有后端模块的菜单项 + 3 个系统管理子项；角色可见性矩阵覆盖四类角色。
- [ ] 无权限路由直达、403 提示、401 跳转三类异常路径均有设计。
- [ ] 全文无实现代码。
