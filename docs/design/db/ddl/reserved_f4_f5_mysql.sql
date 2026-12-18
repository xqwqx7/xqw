-- ============================================================================
-- 辰光 Agent 平台 V3 — F4/F5 后续模块预留数据模型（规划阶段，非本期落地）
-- 文档依据: docs/design/db/DATABASE_DESIGN_V3.md 附录 B
-- 生成日期: 2026-12-18
--
-- 警告: 本文件仅作数据架构预留与评审参考，对应 PRD V3 第 13/14 章
--       非目标模块（PRD V3 第 6.7/6.8/6.9.4/14 章：F4 系统管理扩展、F5 对话日志与数据统计）。
--       未立项评审前请勿执行本脚本，不纳入 V3 本期迁移。
--
-- 命名沿用目标基线约定：InnoDB / utf8mb4 / utf8mb4_0900_ai_ci。
-- SQLite 版本结构相同：BIGINT→INTEGER、JSON 保持 JSON、DATE 以 TEXT 存储。
-- ============================================================================

SET NAMES utf8mb4;

-- ----------------------------------------------------------------------------
-- F4 系统管理扩展
-- ----------------------------------------------------------------------------

CREATE TABLE api_keys (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  name VARCHAR(100) NOT NULL COMMENT '名称',
  key_prefix VARCHAR(20) NOT NULL COMMENT '密钥前缀（列表展示/定位，非明文主体）',
  key_hash CHAR(64) NOT NULL COMMENT '密钥 SHA-256 十六进制哈希（仅存哈希，明文仅创建时返回一次）',
  scope VARCHAR(20) NOT NULL DEFAULT 'readonly' COMMENT '权限范围: all/readonly/agent_only',
  status VARCHAR(20) NOT NULL DEFAULT 'active' COMMENT '状态: active/disabled/expired',
  rate_limit_per_min INT NOT NULL DEFAULT 60 COMMENT '每分钟限流次数',
  call_count BIGINT NOT NULL DEFAULT 0 COMMENT '累计调用次数',
  last_used_at DATETIME NULL COMMENT '最后使用时间',
  expires_at DATETIME NULL COMMENT '过期时间（NULL 表示不过期）',
  created_by BIGINT NULL COMMENT '创建人ID',
  created_by_name VARCHAR(50) NULL COMMENT '创建人名称快照',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  UNIQUE KEY ux_api_keys_key_hash (key_hash),
  KEY idx_api_keys_prefix (key_prefix),
  KEY idx_api_keys_status (status),
  KEY idx_api_keys_created_by (created_by),
  CONSTRAINT fk_api_keys_created_by FOREIGN KEY (created_by) REFERENCES users (id) ON DELETE SET NULL,
  CONSTRAINT chk_api_keys_scope CHECK (scope IN ('all','readonly','agent_only')),
  CONSTRAINT chk_api_keys_status CHECK (status IN ('active','disabled','expired')),
  CONSTRAINT chk_api_keys_rate_limit CHECK (rate_limit_per_min >= 0),
  CONSTRAINT chk_api_keys_call_count CHECK (call_count >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='API Key 表（F4）';

CREATE TABLE audit_logs (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  user_id BIGINT NULL COMMENT '操作用户ID',
  username VARCHAR(50) NOT NULL COMMENT '操作时用户名快照',
  action VARCHAR(30) NOT NULL COMMENT '动作: create/update/delete/publish/login/logout/config/upload',
  module VARCHAR(30) NOT NULL COMMENT '模块: agent/model/prompt/knowledge/tool/system/user/role/permission/provider',
  target_id VARCHAR(64) NULL COMMENT '操作对象ID',
  target_name VARCHAR(200) NULL COMMENT '操作对象名称快照',
  detail TEXT NULL COMMENT '详情（JSON 或可读文本；写入前按脱敏规则处理敏感字段）',
  ip_address VARCHAR(45) NULL COMMENT '客户端 IP（支持 IPv6）',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '发生时间',
  PRIMARY KEY (id),
  KEY idx_audit_logs_created_at (created_at),
  KEY idx_audit_logs_user_time (user_id, created_at),
  KEY idx_audit_logs_module_action_time (module, action, created_at),
  KEY idx_audit_logs_target (module, target_id),
  CONSTRAINT fk_audit_logs_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE SET NULL,
  CONSTRAINT chk_audit_logs_action CHECK (action IN ('create','update','delete','publish','login','logout','config','upload')),
  CONSTRAINT chk_audit_logs_module CHECK (module IN ('agent','model','prompt','knowledge','tool','system','user','role','permission','provider'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='审计日志表（F4，追加写不可变，无 updated_at）';

CREATE TABLE alert_rules (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  name VARCHAR(100) NOT NULL COMMENT '规则名称',
  description VARCHAR(500) NULL COMMENT '规则描述',
  metric VARCHAR(100) NOT NULL COMMENT '监控指标标识（如 error_rate/latency_p95/token_usage）',
  operator VARCHAR(10) NOT NULL COMMENT '比较符: gt/lt/eq/gte/lte',
  threshold DECIMAL(14,4) NOT NULL COMMENT '阈值',
  duration_seconds INT NOT NULL DEFAULT 300 COMMENT '持续时间窗口（秒）',
  status VARCHAR(20) NOT NULL DEFAULT 'disabled' COMMENT '状态: enabled/disabled',
  created_by BIGINT NULL COMMENT '创建人ID',
  created_by_name VARCHAR(50) NULL COMMENT '创建人名称快照',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  UNIQUE KEY ux_alert_rules_name (name),
  KEY idx_alert_rules_status (status),
  KEY idx_alert_rules_created_by (created_by),
  CONSTRAINT fk_alert_rules_created_by FOREIGN KEY (created_by) REFERENCES users (id) ON DELETE SET NULL,
  CONSTRAINT chk_alert_rules_operator CHECK (operator IN ('gt','lt','eq','gte','lte')),
  CONSTRAINT chk_alert_rules_status CHECK (status IN ('enabled','disabled')),
  CONSTRAINT chk_alert_rules_duration_seconds CHECK (duration_seconds >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='告警规则表（F4）';

CREATE TABLE alert_instances (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  rule_id BIGINT NULL COMMENT '关联告警规则ID',
  rule_name VARCHAR(100) NOT NULL COMMENT '规则名称快照',
  level VARCHAR(20) NOT NULL DEFAULT 'warning' COMMENT '级别: info/warning/error/critical',
  category VARCHAR(50) NULL COMMENT '告警分类（如 system/agent/model）',
  title VARCHAR(200) NULL COMMENT '标题',
  message TEXT NOT NULL COMMENT '告警消息',
  source VARCHAR(100) NULL COMMENT '来源组件/服务',
  status VARCHAR(20) NOT NULL DEFAULT 'active' COMMENT '状态: active/acknowledged/resolved',
  occurrence_count INT NOT NULL DEFAULT 1 COMMENT '累计触发次数',
  first_occurred_at DATETIME NOT NULL COMMENT '首次触发时间',
  last_occurred_at DATETIME NOT NULL COMMENT '最近触发时间',
  acknowledged_by BIGINT NULL COMMENT '确认人ID',
  acknowledged_by_name VARCHAR(50) NULL COMMENT '确认人名称快照',
  acknowledged_at DATETIME NULL COMMENT '确认时间',
  resolved_at DATETIME NULL COMMENT '解决时间',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  KEY idx_alert_instances_status_last (status, last_occurred_at),
  KEY idx_alert_instances_rule_status (rule_id, status),
  KEY idx_alert_instances_level_status (level, status),
  KEY idx_alert_instances_acknowledged_by (acknowledged_by),
  CONSTRAINT fk_alert_instances_rule FOREIGN KEY (rule_id) REFERENCES alert_rules (id) ON DELETE SET NULL,
  CONSTRAINT fk_alert_instances_ack_by FOREIGN KEY (acknowledged_by) REFERENCES users (id) ON DELETE SET NULL,
  CONSTRAINT chk_alert_instances_level CHECK (level IN ('info','warning','error','critical')),
  CONSTRAINT chk_alert_instances_status CHECK (status IN ('active','acknowledged','resolved')),
  CONSTRAINT chk_alert_instances_occurrence_count CHECK (occurrence_count >= 1)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='告警实例表（F4，统一承载 ActiveAlert/SystemAlert 口径）';

CREATE TABLE system_settings (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  setting_key VARCHAR(100) NOT NULL COMMENT '配置键（如 system_name/default_model_id/smtp_server）',
  setting_value JSON NOT NULL COMMENT '配置值（JSON；is_secret=TRUE 时须应用层加密后写入，禁止明文落库）',
  is_secret BOOLEAN NOT NULL DEFAULT FALSE COMMENT '是否敏感配置（接口返回需脱敏）',
  description VARCHAR(255) NULL COMMENT '配置说明',
  updated_by BIGINT NULL COMMENT '最后修改人ID',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  UNIQUE KEY ux_system_settings_key (setting_key),
  KEY idx_system_settings_updated_by (updated_by),
  CONSTRAINT fk_system_settings_updated_by FOREIGN KEY (updated_by) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='系统配置表（F4，KV 模型）';

-- ----------------------------------------------------------------------------
-- F5 对话日志与数据统计
-- ----------------------------------------------------------------------------

CREATE TABLE conversations (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  agent_id BIGINT NULL COMMENT 'Agent ID',
  agent_name VARCHAR(200) NOT NULL COMMENT 'Agent 名称快照（Agent 删除后保留历史可读性）',
  user_id BIGINT NULL COMMENT '用户ID',
  user_name VARCHAR(50) NULL COMMENT '用户名快照',
  status VARCHAR(20) NOT NULL DEFAULT 'active' COMMENT '状态: active/completed/error',
  turn_count INT NOT NULL DEFAULT 0 COMMENT '轮次数（冗余计数）',
  total_tokens BIGINT NOT NULL DEFAULT 0 COMMENT '总 Token 数（input+output）',
  total_cost DECIMAL(12,6) NOT NULL DEFAULT 0 COMMENT '总费用',
  total_duration_ms INT NOT NULL DEFAULT 0 COMMENT '总耗时（ms）',
  satisfaction VARCHAR(20) NULL COMMENT '满意度快评: positive/negative（由标注同步）',
  started_at DATETIME NOT NULL COMMENT '会话开始时间',
  ended_at DATETIME NULL COMMENT '会话结束时间',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  KEY idx_conversations_agent_started (agent_id, started_at),
  KEY idx_conversations_user_started (user_id, started_at),
  KEY idx_conversations_status_started (status, started_at),
  CONSTRAINT fk_conversations_agent FOREIGN KEY (agent_id) REFERENCES agents (id) ON DELETE SET NULL,
  CONSTRAINT fk_conversations_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE SET NULL,
  CONSTRAINT chk_conversations_status CHECK (status IN ('active','completed','error')),
  CONSTRAINT chk_conversations_turn_count CHECK (turn_count >= 0),
  CONSTRAINT chk_conversations_total_tokens CHECK (total_tokens >= 0),
  CONSTRAINT chk_conversations_total_cost CHECK (total_cost >= 0),
  CONSTRAINT chk_conversations_total_duration_ms CHECK (total_duration_ms >= 0),
  CONSTRAINT chk_conversations_satisfaction CHECK (satisfaction IS NULL OR satisfaction IN ('positive','negative'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='对话会话表（F5）';

CREATE TABLE conversation_turns (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  conversation_id BIGINT NOT NULL COMMENT '所属会话ID',
  turn_index INT NOT NULL COMMENT '会话内顺序号（从 0 或 1 递增，会话内唯一）',
  role VARCHAR(20) NOT NULL COMMENT '角色: user/assistant/system',
  content MEDIUMTEXT NOT NULL COMMENT '消息内容',
  input_tokens INT NOT NULL DEFAULT 0 COMMENT '输入 Token 数',
  output_tokens INT NOT NULL DEFAULT 0 COMMENT '输出 Token 数',
  total_duration_ms INT NOT NULL DEFAULT 0 COMMENT '本轮耗时（ms）',
  model_id BIGINT NULL COMMENT '本轮使用的模型ID（快照关联）',
  model_name VARCHAR(100) NULL COMMENT '模型名称快照',
  error_message TEXT NULL COMMENT '错误信息（出错轮次）',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  PRIMARY KEY (id),
  UNIQUE KEY ux_conversation_turns_conv_turn (conversation_id, turn_index),
  KEY idx_conversation_turns_model_created (model_id, created_at),
  CONSTRAINT fk_conversation_turns_conversation FOREIGN KEY (conversation_id) REFERENCES conversations (id) ON DELETE CASCADE,
  CONSTRAINT fk_conversation_turns_model FOREIGN KEY (model_id) REFERENCES models (id) ON DELETE SET NULL,
  CONSTRAINT chk_conversation_turns_role CHECK (role IN ('user','assistant','system')),
  CONSTRAINT chk_conversation_turns_index CHECK (turn_index >= 0),
  CONSTRAINT chk_conversation_turns_input_tokens CHECK (input_tokens >= 0),
  CONSTRAINT chk_conversation_turns_output_tokens CHECK (output_tokens >= 0),
  CONSTRAINT chk_conversation_turns_duration CHECK (total_duration_ms >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='对话轮次表（F5，追加写不可变，无 updated_at）';

CREATE TABLE turn_trace_steps (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  turn_id BIGINT NOT NULL COMMENT '所属轮次ID',
  step_index INT NOT NULL COMMENT '轮次内步骤顺序号',
  type VARCHAR(30) NOT NULL COMMENT '步骤类型: receive/retrieval/tool_call/prompt_build/llm_call/response',
  name VARCHAR(100) NOT NULL COMMENT '步骤名称',
  duration_ms INT NOT NULL DEFAULT 0 COMMENT '步骤耗时（ms）',
  detail JSON NULL COMMENT '步骤明细（如检索命中、工具调用参数等）',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  PRIMARY KEY (id),
  UNIQUE KEY ux_turn_trace_steps_turn_step (turn_id, step_index),
  KEY idx_turn_trace_steps_type (type),
  CONSTRAINT fk_turn_trace_steps_turn FOREIGN KEY (turn_id) REFERENCES conversation_turns (id) ON DELETE CASCADE,
  CONSTRAINT chk_turn_trace_steps_index CHECK (step_index >= 0),
  CONSTRAINT chk_turn_trace_steps_type CHECK (type IN ('receive','retrieval','tool_call','prompt_build','llm_call','response')),
  CONSTRAINT chk_turn_trace_steps_duration CHECK (duration_ms >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='链路追踪步骤表（F5，规范化替代 JSON 数组）';

CREATE TABLE conversation_annotations (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  conversation_id BIGINT NOT NULL COMMENT '所属会话ID（1:1）',
  rating SMALLINT NOT NULL COMMENT '评分 1-5',
  tags JSON NULL COMMENT '标签数组（JSON string[]）',
  notes TEXT NULL COMMENT '备注',
  annotated_by BIGINT NULL COMMENT '标注人ID',
  annotated_by_name VARCHAR(50) NULL COMMENT '标注人名称快照',
  annotated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '标注时间',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  UNIQUE KEY ux_conversation_annotations_conversation (conversation_id),
  KEY idx_conversation_annotations_annotated_by (annotated_by),
  CONSTRAINT fk_conversation_annotations_conversation FOREIGN KEY (conversation_id) REFERENCES conversations (id) ON DELETE CASCADE,
  CONSTRAINT fk_conversation_annotations_annotated_by FOREIGN KEY (annotated_by) REFERENCES users (id) ON DELETE SET NULL,
  CONSTRAINT chk_conversation_annotations_rating CHECK (rating BETWEEN 1 AND 5)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='对话标注表（F5）';

CREATE TABLE daily_usage_stats (
  id BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  stat_date DATE NOT NULL COMMENT '统计日期（UTC）',
  agent_id BIGINT NOT NULL DEFAULT 0 COMMENT 'Agent 维度ID；0 = 全部 Agent 汇总',
  model_id BIGINT NOT NULL DEFAULT 0 COMMENT '模型维度ID；0 = 全部模型汇总',
  calls INT NOT NULL DEFAULT 0 COMMENT '调用次数',
  input_tokens BIGINT NOT NULL DEFAULT 0 COMMENT '输入 Token 总量',
  output_tokens BIGINT NOT NULL DEFAULT 0 COMMENT '输出 Token 总量',
  total_tokens BIGINT NOT NULL DEFAULT 0 COMMENT 'Token 总量',
  total_cost DECIMAL(14,6) NOT NULL DEFAULT 0 COMMENT '总费用',
  total_latency_ms BIGINT NOT NULL DEFAULT 0 COMMENT '总耗时（ms），avgLatency = total_latency_ms / calls',
  success_count INT NOT NULL DEFAULT 0 COMMENT '成功次数，successRate = success_count / calls * 100',
  error_count INT NOT NULL DEFAULT 0 COMMENT '失败次数',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  UNIQUE KEY ux_daily_usage_stats_dim (stat_date, agent_id, model_id),
  CONSTRAINT chk_daily_usage_stats_calls CHECK (calls >= 0),
  CONSTRAINT chk_daily_usage_stats_input_tokens CHECK (input_tokens >= 0),
  CONSTRAINT chk_daily_usage_stats_output_tokens CHECK (output_tokens >= 0),
  CONSTRAINT chk_daily_usage_stats_total_tokens CHECK (total_tokens >= 0),
  CONSTRAINT chk_daily_usage_stats_total_cost CHECK (total_cost >= 0),
  CONSTRAINT chk_daily_usage_stats_total_latency CHECK (total_latency_ms >= 0),
  CONSTRAINT chk_daily_usage_stats_success_count CHECK (success_count >= 0),
  CONSTRAINT chk_daily_usage_stats_error_count CHECK (error_count >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='日用量汇总表（F5，OLAP 聚合，维度 0 表示全部；不设外键）';
