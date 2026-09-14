# Meritium 推广深度分析 — 协同工作流文档

> 创建于 2026-06-25 13:42 CST
> 任务: 多 Agent 协同跑 meritium 主网发布前 90 天推广分析

## 一、协同架构

```
                    ┌──────────────────────────┐
                    │   🎯 Orchestrator (主会话) │
                    │   - 任务分发               │
                    │   - 报告合并               │
                    │   - 知识库沉淀             │
                    └────────────┬─────────────┘
                                 │
        ┌────────────┬───────────┼───────────┬────────────┐
        ▼            ▼           ▼           ▼            │
   ┌─────────┐ ┌─────────┐ ┌─────────┐ ┌─────────┐        │
   │ Market  │ │Competitor│ │ Growth  │ │  Risk   │        │
   │ Research│ │ Analysis │ │Strategy │ │Schedule │        │
   │ Agent   │ │  Agent   │ │  Agent  │ │  Agent  │        │
   └────┬────┘ └────┬─────┘ └────┬────┘ └────┬────┘        │
        │           │           │           │             │
        ▼           ▼           ▼           ▼             │
   reports/01  reports/02  reports/03  reports/04  ←──────┘
                                            │
                                            ▼
                                  reports/99_final_synthesis.md
                                            │
                                            ▼
                                  long-term-memory 知识库
```

## 二、4 个子 Agent 职责边界

| Agent | 任务 | 输入材料 | 输出文件 | 不做什么 |
|---|---|---|---|---|
| 1. Market Research | 市场总盘 / 细分赛道 / 三层受众 / TAM-SAM-SOM | fundraising/01, 04, 07 + CLAUDE.md | 01_market_research.md | 不写策略不评估竞品 |
| 2. Competitor Analysis | 5-8 竞品对比 / 5 大差异化 / 护城河 / 弱点 | 启动指南 + 合约结构 + fundraising | 02_competitor_analysis.md | 不写市场总盘不写 GTM |
| 3. Growth Strategy | 90 天 GTM / 10+ 渠道 / 12 周内容日历 / KPI | fundraising/05, 06, 07, 02 | 03_growth_strategy.md | 不评估风险不分析竞品 |
| 4. Risk & Schedule | 15+ 风险登记 / 监管 / 90 天排期 | MAINNET_BLOCKERS.md + CLAUDE.md + fundraising/03, 04 | 04_risk_schedule.md | 不写市场分析不写 GTM |

**强约束**:
- 4 个 agent **互相不可见**（隔离执行，避免互相污染）
- 各自只读自己范围内的材料
- 各自输出**完整可独立读的**报告（orchestrator 不必回头查原文）

## 三、合并阶段（orchestrator 干的事）

读 4 份报告后，输出 `99_final_synthesis.md`：
- **执行摘要** (1 页): 90 天内必须做的 3 件事
- **跨报告洞察**: 4 份报告中重复出现的 3 个核心问题
- **优先级矩阵**: P0/P1/P2 行动项，每条带 owner / 截止日 / 验收标准
- **风险-策略映射**: 高风险项对应的策略调整
- **成功指标**: 主网上线时需要达到的 5 个数字

## 四、沉淀到知识库

把以下 3 类内容写入 `long-term-memory`：
1. **项目模板** — meritium 是 L1 区块链推广，下次 L2/L3/AI 项目可复用
2. **4 份报告的执行摘要** — 关键洞察索引（不复制全文，太长）
3. **方法论** — 多 Agent 协同推广分析 SOP

## 五、时间预期

- 4 个 subagent 并行跑: 10-20 分钟
- orchestrator 合并 + 写 synthesis: 5-10 分钟
- 知识库写入: 1 分钟
- **总计**: 15-30 分钟

## 六、产出清单

```
~/desktop/claude/meritium/
├── workflow.md                        # 本文件
├── reports/
│   ├── 01_market_research.md          # [Agent 1]
│   ├── 02_competitor_analysis.md      # [Agent 2]
│   ├── 03_growth_strategy.md          # [Agent 3]
│   ├── 04_risk_schedule.md            # [Agent 4]
│   └── 99_final_synthesis.md          # [Orchestrator]
├── knowledge/
│   ├── project_template.md            # L1/AI 项目推广模板
│   ├── meritium_executive_summary.md  # meritium 关键洞察索引
│   └── multi_agent_promotion_sop.md   # 方法论 SOP
└── (其他原有项目文件不动)
```
