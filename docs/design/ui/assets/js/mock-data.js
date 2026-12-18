/* 辰光 Agent · Prototype mock chart data */
(function () {
  "use strict";

  window.CG_CHARTS = {
    "dashboard-spark": {
      type: "spark",
      labels: ["12-12", "12-13", "12-14", "12-15", "12-16", "12-17", "12-18"],
      series: [{ name: "调用量", values: [10234, 11456, 9876, 12345, 11234, 13456, 12847], color: "#8fc3ff" }]
    },
    "dashboard-calls": {
      type: "line",
      labels: ["12-12", "12-13", "12-14", "12-15", "12-16", "12-17", "12-18"],
      series: [{ name: "调用量", values: [10234, 11456, 9876, 12345, 11234, 13456, 12847], color: "#2f6fe4", area: true }],
      yFormat: "number",
      yMax: 16000,
      yTicks: 4
    },
    "dashboard-tokens": {
      type: "bar",
      labels: ["12-12", "12-13", "12-14", "12-15", "12-16", "12-17", "12-18"],
      series: [{ name: "Token 消耗", values: [1.89, 2.1, 1.95, 2.25, 2.05, 2.4, 2.3], color: "#2f6fe4" }],
      yFormat: "millions",
      yMax: 3,
      yTicks: 3
    },
    "agent-monitor-calls": {
      type: "line",
      labels: ["12-12", "12-13", "12-14", "12-15", "12-16", "12-17", "12-18"],
      series: [
        { name: "调用量", values: [1460, 1620, 1510, 1780, 1660, 1910, 1870], color: "#2f6fe4", area: true },
        { name: "失败次数", values: [18, 22, 16, 27, 21, 26, 24], color: "#94c2f7", area: false }
      ],
      yFormat: "number",
      yTicks: 4
    },
    "agent-monitor-latency": {
      type: "line",
      labels: ["12-12", "12-13", "12-14", "12-15", "12-16", "12-17", "12-18"],
      series: [
        { name: "P50", values: [0.82, 0.86, 0.81, 0.9, 0.88, 0.92, 0.86], color: "#2f6fe4" },
        { name: "P95", values: [1.55, 1.68, 1.61, 1.82, 1.74, 1.88, 1.72], color: "#94c2f7" }
      ],
      yFormat: "seconds",
      yMax: 2.2,
      yTicks: 4
    },
    "analytics-usage-calls": {
      type: "line",
      labels: ["12-05", "12-06", "12-07", "12-08", "12-09", "12-10", "12-11", "12-12", "12-13", "12-14", "12-15", "12-16", "12-17", "12-18"],
      series: [
        { name: "调用量", values: [8240, 9120, 8740, 9680, 10420, 9860, 11240, 10234, 11456, 9876, 12345, 11234, 13456, 12847], color: "#2f6fe4", area: true }
      ],
      yFormat: "number",
      yMax: 16000,
      yTicks: 4
    },
    "analytics-usage-donut": {
      type: "donut",
      centerLabel: "45.68M",
      centerSub: "总 Token",
      items: [
        { label: "GPT-4o", value: 42, color: "#2f6fe4" },
        { label: "Claude 3.5", value: 28, color: "#5e98ef" },
        { label: "Qwen-72B", value: 18, color: "#94c2f7" },
        { label: "其他模型", value: 12, color: "#c9e2fb" }
      ]
    },
    "analytics-cost-daily": {
      type: "line",
      labels: ["12-12", "12-13", "12-14", "12-15", "12-16", "12-17", "12-18"],
      series: [
        { name: "日均费用", values: [168, 182, 174, 191, 186, 205, 198], color: "#2f6fe4", area: true }
      ],
      yFormat: "currency",
      yTicks: 4
    },
    "analytics-cost-donut": {
      type: "donut",
      centerLabel: "¥1,234.56",
      centerSub: "本月费用",
      items: [
        { label: "模型调用", value: 80, color: "#2f6fe4" },
        { label: "工具调用", value: 10, color: "#5e98ef" },
        { label: "存储空间", value: 8, color: "#94c2f7" },
        { label: "其他", value: 2, color: "#c9e2fb" }
      ]
    },
    "analytics-cost-agents": {
      type: "hbar",
      items: [
        { label: "智能客服 Agent", value: 456.78, display: "¥456.78" },
        { label: "代码审查 Agent", value: 284.56, display: "¥284.56" },
        { label: "数据分析 Agent", value: 187.65, display: "¥187.65" },
        { label: "内容生成 Agent", value: 123.45, display: "¥123.45" },
        { label: "翻译助手 Agent", value: 98.76, display: "¥98.76" }
      ],
      color: "#2f6fe4"
    },
    "analytics-cost-models": {
      type: "hbar",
      items: [
        { label: "GPT-4o", value: 512.4, display: "¥512.40" },
        { label: "Claude 3.5 Sonnet", value: 356.2, display: "¥356.20" },
        { label: "Qwen-72B-Chat", value: 184.8, display: "¥184.80" },
        { label: "GPT-4o-mini", value: 96.3, display: "¥96.30" },
        { label: "其他", value: 84.86, display: "¥84.86" }
      ],
      color: "#5e98ef"
    },
    "analytics-eval-trend": {
      type: "line",
      labels: ["12-12", "12-13", "12-14", "12-15", "12-16", "12-17", "12-18"],
      series: [
        { name: "平均满意度", values: [4.2, 4.37, 4.3, 4.46, 4.18, 4.35, 4.4], color: "#2f6fe4", area: true }
      ],
      yFormat: "score",
      yMin: 3.5,
      yMax: 5,
      yTicks: 4
    },
    "analytics-eval-distribution": {
      type: "bar",
      labels: ["5 分", "4 分", "3 分", "2 分", "1 分"],
      series: [{ name: "评价数", values: [4567, 2345, 1234, 456, 163], color: "#2f6fe4" }],
      yFormat: "number",
      yTicks: 4
    },
    "provider-latency": {
      type: "hbar",
      items: [
        { label: "OpenAI", value: 820, display: "820 ms" },
        { label: "Anthropic", value: 960, display: "960 ms" },
        { label: "阿里云百炼", value: 640, display: "640 ms" },
        { label: "Azure OpenAI", value: 780, display: "780 ms" },
        { label: "本地推理集群", value: 280, display: "280 ms" }
      ],
      color: "#2f6fe4"
    },
    "knowledge-quality": {
      type: "donut",
      centerLabel: "98.2%",
      centerSub: "索引完成度",
      items: [
        { label: "已完成", value: 92, color: "#2f6fe4" },
        { label: "处理中", value: 5, color: "#94c2f7" },
        { label: "待处理", value: 3, color: "#c9e2fb" }
      ]
    },
    "profile-activity": {
      type: "bar",
      labels: ["12-12", "12-13", "12-14", "12-15", "12-16", "12-17", "12-18"],
      series: [{ name: "操作次数", values: [12, 18, 9, 22, 16, 25, 19], color: "#2f6fe4" }],
      yFormat: "number",
      yTicks: 3
    }
  };
})();
