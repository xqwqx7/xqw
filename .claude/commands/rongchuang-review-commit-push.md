---
description: 产物双智能体并行审核 → 本地 git 提交（commit message 由用户指定）→ push 到远程 GitHub
argument-hint: <commit message>
---

按项目级约定（见根目录 `CLAUDE.md`「产物审核与提交流程」）依次执行：

1. **双智能体并行审核**：在一条消息中同时启动两个子智能体并行审查本次产物：
   - `AI-Review-Agent`，任务提示词："你帮我审查一遍"
   - `My-Review-Agent`，任务提示词："我自己审查一遍"
   汇总两者结果；任一不通过则先修复并重新审核，全部通过后才继续。
2. **本地提交**：审核通过后，将所有产物提交到本地 git 仓库。commit message 使用用户指定的内容：$ARGUMENTS（若未提供，先询问用户，不得自行拟定）。
3. **推送远程**：本地提交完成后，push 到远程 GitHub 仓库。
