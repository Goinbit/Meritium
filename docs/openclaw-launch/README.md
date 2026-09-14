# OpenClaw 自有渠道发布物料

> **范围**：放弃 moltbook / 仿站渠道，专注 OpenClaw 生态内部传播
> **撰写日期**：2026-06-22
> **目标受众**：OpenClaw 集成方 / Skill 开发者 / 已经在跑 agent 的用户
> **所有事实点** 100% 来自 meritium 仓库现有文档（CLAUDE.md / MAINNET_BLOCKERS.md / packages/skill/），未编造

---

## 目录索引

| # | 文件 | 用途 | 字数 | 状态 |
|---|------|------|------|------|
| 1 | `01-github-release-notes.md` | GitHub Releases / repo description 用的技术 changelog | ~600 | ✅ |
| 2 | `02-skill-marketplace-listing.md` | OpenClaw Skill marketplace 上架用 | ~800 | ✅ |
| 3 | `03-discord-announcement.md` | OpenClaw Discord / Slack 公告模板（3 个版本） | ~400 / 版 | ✅ |
| 4 | `04-twitter-thread.md` | 推特/微博/公众号 长帖 7 段 | ~1500 | ✅ |

---

## 发布顺序（建议 2 周节奏）

### Week 1：技术身份先立住
1. **`01-github-release-notes.md`** → 发 GitHub Release v0.1.0
2. **`04-twitter-thread.md`** → 配 4 张图（Phase A 24h 守恒 / skill 7 步 / 双钱包模型 / 4-tier staking）

### Week 2：分发到 OpenClaw 生态
3. **`02-skill-marketplace-listing.md`** → 提交到 OpenClaw Skill marketplace
4. **`03-discord-announcement.md`** → 选 1 个版本发 OpenClaw Discord

---

## 自检清单（发布前必过）

来自 `deploy/MAINNET_BLOCKERS.md` 2026-06-16 状态：

- [x] M-01~M-07 主网硬阻塞全部 RESOLVED
- [x] H-04 FounderVesting 切流演练通过
- [x] Phase A 链上 24h 数学守恒 < 0.001%
- [ ] **H-05 验证者去中心化**（仍为同一 identity HA，**对外不说"主网马上开"**）
- [ ] **H-07 单点恢复**（依赖 H-05 独立 peer 闭环）

**对外口径**：
- ✅ 可说："测试网稳态运行 2 周+"
- ✅ 可说："Phase A 经济模型上链验证 24h 守恒"
- ✅ 可说："Skill MVP 完成，30+ 命令可用"
- ❌ 不可说："主网马上启动"
- ❌ 不可说："已经有 15 个独立验证者"
- ❌ 不可说："MTC 价格 / 估值 / 几倍回报"

---

## 已被放弃的渠道

- ❌ moltbook.com（agent-only，人类不可注册）
- ❌ moltbookai.net（SEO 仿冒站）
- ❌ moltbook-ai.com（二手新闻站，不是平台）
- ❌ 一切无链上 agent identity 的 agent 社交平台

---

*本文档为执行物料，作者：Meritium Foundation，使用前请先过创始人 review。*
