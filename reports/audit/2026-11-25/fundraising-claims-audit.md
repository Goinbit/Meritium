# 对外融资材料 · 失实/待修正清单 — 2026-11-25

> 范围：`fundraising/` 全部 9 个 markdown + 已导出的 deck/PDF。
> 本文**只做一件事**：把"哪些句子当场可被证伪 / 哪些数字口径互斥 / 哪些格子还是空的"标出来，每条给 file:line。
> **2026-12-06 注**：被审计的 `fundraising/03-personal-guarantee-letter.md` 已删除（该募资方案放弃）。
> 本文对它的 file:line 引用现在指向历史；`fundraising/deck/` 与 `fundraising/pdf/` 导出件同时删除。核对方式：
> `git show 4a4a877:fundraising/03-personal-guarantee-letter.md`（删除前的最后一个版本）。
> 我不代拟对外法律或融资措辞——`03-personal-guarantee-letter.md` 与 `01` 的退款承诺属创始人个人意思表示，
> 怎么改由本人决定；这里只标注其技术前提的事实状态。
>
> 所有行号都是我在当前工作区逐行打印核对过的（`awk 'NR==n'`），不是转述。
> 配套可复现证据：[`./evidence-baseline.md`](./evidence-baseline.md)。

---

## 结论摘要

| 档 | 含义 | 条数 |
|---|------|-----|
| **A** | **当场可证伪**：任何人按材料里给的地址/链接去查就会失败 | 8 组 |
| **B** | **口径互斥**：同一事实多套数值，至少一半必为错 | 11 组 |
| **C** | **无出处**：算术自洽，但支撑它的链已下线 | 9 项 |
| **D** | **模板未填**：一旦发出即暴露"没写完" | 7 处 |
| **E** | **法律/合规**：只标注事实，措辞归本人 | 4 处 |
| **F** | **已导出产物未同步**：PDF/HTML 仍是旧内容 | 3 类 |

---

## A. 当场可证伪（最高优先）

A 类的共同点：材料把"你可以自己验证"当成反诈骗的核心论据，而**按它给的地址去验证，现在必然失败**。

### A-1 「链上数据现在就能查」

| 位置 | 原文（截取） |
|------|-------------|
| `01-project-brief.md:29` | 技术现状（不是 PPT，是现在就能 MetaMask 查的链上数据） |
| `01-project-brief.md:75` | 你现在打开 MetaMask 就能看到 |
| `02-seed-validator-recruitment.md:58` | 用 MetaMask 添加后查 Agent 1 钱包 … 余额每秒涨 0.594 MTC |
| `03-personal-guarantee-letter.md:62` | 投资人可用 MetaMask 添加测试网 RPC `http://43.103.2.62:8545` 验证余额 |
| `04-faq.md:144` | 测试网是公开可访问的（浏览器 / RPC 你能连） |
| `05-outreach-templates.md:127` | 链上数据公开，谁都能查 |
| `06-vision-deck.md:613` | RPC http://43.103.2.62:8545 · EXPLORER goinmax.com:3000 |
| `07-developer-positioning-blog.md:151,176-177` | MetaMask 连接、ethers/Foundry 交互、Otterscan 浏览区块 |
| `06-execution-tracker.md:127,130,141-148` | `http://47.82.156.191:3000/3002` + 一条可直接粘贴的 `eth_getBalance` curl |

**实测（2026-11-25 00:33 UTC，见 baseline §3）**：`43.103.2.62:8545`、`goinmax.com:3000/3001/3002` 全部 **HTTP 502**；`47.82.156.191` 连接超时。
**风险点**：`04-faq.md:142-146` 那一整块是"我是不是骗子"的回答，其四条论据里有两条（可连的 RPC、可查的合约地址）现在**反作用**——投资人照着做打不开，观感比不写更差。
**修法方向**（不代拟）：要么把"现在就能查"降级为"某时段可查、证据文件在此"，要么先把链重新起来再保留这句。

### A-2 「代码 100% 开源」——仓库是 PRIVATE

| 位置 | 原文 | 实测 |
|------|------|------|
| `02-seed-validator-recruitment.md:309` | **代码 100% 开源**（已在 GitHub） | `gh repo view Goinbit/Meritium` → **PRIVATE** |
| `04-faq.md:145` | 代码开源（GitHub 地址） | 同上（投资人点击 404） |
| `06-execution-tracker.md:27` | ✅ 开源代码, GPL-3.0,完整可审计 \| github.com/Goinbit/Meritium | 同上 |

旁证（baseline §2.6）：两个 fork `Goinbit/monad`、`Goinbit/monad-bft` 反而是 **PUBLIC**。
即：GPL-3.0 的上游义务层面公开，Meritium 自有代码不公开。这句要么改口径，要么真的开仓——由本人定。

### A-3 「已部署合约」的 4 个地址没有任何证据文件

`01-project-brief.md:68-73`、`04-faq.md:146`、`03-personal-guarantee-letter.md:93` 列/引用：
`0xbd5a…3675`(AgentRegistry)、`0xD84D…9590`(TaskMarket)、`0x2458…4713`(ReputationOracle)、`0x3088…B86B`(ProtocolFund)。

```bash
rg -l -i "bd5aC7c7691a6fDdf|D84D5aD2467B72e9|2458da5Fa4a1aC46|30887b409B695EB1" .
```
实测只命中 `AGENTS.md`、`CLAUDE.md`、`fundraising/01-project-brief.md`——**全是叙述文档，没有一个证据文件**。
`deploy/deployments/local.json` 是空地址模板（`"address": ""`、`"verified": false`）。
⇒ 这 4 个地址属"文档互相引用"，链下线后连事后核验路径都没有。

### A-4 担保函的锁仓合约名不存在，且与"无权限"表述矛盾

`03-personal-guarantee-letter.md:79`：「锁仓通过智能合约 `VestingVault.sol` 链上执行，担保人**无权提前解锁或冻结**」

- `contracts/src/VestingVault.sol` → **不存在**；实际是 `contracts/src/FounderVesting.sol`。
- 唯一部署记录 `deploy/deployments/founder-vesting.20260523T050822Z.json`：`admin` 与 `beneficiary` **同为创始人钱包 `0x2E84…02FA`** ⇒ "担保人无权"在这份记录层面不成立。
- 该记录的 RPC（43.103.2.62）现已 502，tx `0x7fc9ff…` / block `2127778` **无法再复核**。

### A-5 「主网合约已部署」不成立

`04-faq.md:317`「4 个核心合约部署 ✅」、`03:93`、`01:161` 语境均指向已部署。
实测（baseline §2.3）：唯一带"mainnet"字样的记录 `mainnet-broadcast-latest.evidence.json`（`network: mainnet`、`chain_id: 888`）里
**8/8 地址 = Anvil 默认账户 #0（`0xf39f…2266`）的确定性 CREATE 序列**，18 条记录名字重复（`ReputationOracle` ×4、`SlashManager` ×4）。
文件自己已标 `class: "local-suspected"`、`rpc.chain_id_verified: false`、`verification_note: "unverified (no --rpc provided)"`。
⇒ 仓库内**不存在任何主网部署证据**（这条早于本次，`deploy/deployments/README.md` "Known findings (2026-11-13)" 已如此定性）。

### A-6 「链已就绪 / 技术就绪 / 全栈完成」

| 位置 | 原文 |
|------|------|
| `06-vision-deck.md:580` | This is **not a pitch deck.** The code is tested. The audit is prepped. **The chain is ready.** |
| `01-project-brief.md:213` | 2026 Q1 \| L1-L7 全栈实现 \| ✅ 已完成 |
| `01-project-brief.md:137` | Phase A 经济模型已链上验证…当前处于审计准备 + 技术就绪阶段 |
| `04-faq.md:362` | 主网按时上线（技术上已经 80% 就绪） |
| `06-execution-tracker.md:15` | ✅ 现状(2026-11-05 · 技术就绪) |
| `07-developer-positioning-blog.md:164` | 链上能验证的，我们才讲 |

对照当前 `deploy/MAINNET_BLOCKERS.md`：**16 条目中 9 ✅、4 🟡、1 🔴（M-09）、2 未标状态（H-02/H-05）**。
其中 M-09 是 2026-11-25 才发现的：C++ Agent 预编译 6 个 ABI 选择器全是编造值，且**已随 v1.1 发布二进制出货**（baseline §2.2）——
即"预编译可用"这件事在发布物层面是坏的。M-08 的 "CODE COMPLETE" 判定同时被推翻。
⇒ "ready / 已完成 / 80% 就绪" 与清单自身状态直接冲突。

### A-7 「11/14 mainnet blockers resolved」

`06-vision-deck.md:599`（大字号数字，deck 里最容易被记住的一处）。
实测分母分子都对不上：文件里是 **9 个 M + 7 个 H = 16** 条目，✅ 是 **9** 个。
（`11/14` 可能取自某个旧版本，但该版本无记录。）
⇒ 建议 deck 里这个数字改成可复核形式（"16 项，9 项已闭合，7 项未闭合，清单见 <路径>"），或干脆不放。

### A-8 「审计已准备好 / Q3 2026 签约」

| 位置 | 原文 | 事实 |
|------|------|------|
| `06-vision-deck.md:580` | The audit is prepped | `reports/audit/2026-11-11/P1-08-audit-prep-checklist.md` 状态 = **Draft / evidence collection pending**，第 1 节 checkbox **全未勾**（commit/tag 未冻结、子模块仍 dirty） |
| `06-vision-deck.md:707` | Engagement Q3 2026 | Q3 已过（今天 11-25），无审计合同、无机构名、无报告 |
| `06-vision-deck.md:663` | Audit & hardening — *now* | 同上 |
| `04-faq.md:187` | 主网上线前做第三方安全审计（¥10,000 预算已列入） | 这句是**诚实的将来时**，与上面几句口径不一致 |

另需澄清一个易误读点：`qa/phase6/final-security-audit.md`（2026-04-01，"Critical Issues: 0"、"Proceed to mainnet"）
**没有任何外部机构署名**，是内部报告；而 2026-11-11 的多 Agent 内部审计修掉过 10 CRITICAL + 20 HIGH。
若有人拿这份文件当"已有审计报告"对外用，会与 `04:187`（还没做）直接打架。

---

## B. 口径互斥（同一事实，多套数值）

B 类不必然"造假"，但**至少一半必为错**，且投资人只要并列读两份材料就会发现。

| # | 主题 | 各处口径（已逐行核对） |
|---|------|----------------------|
| B-1 | 守恒误差 | `<0.001%`（`01:57`、`02:49`、`04:41`、`07:83`）· `<0.00001%`（`01:137`、`tracker:48`）· `0.0001%`（`05:201`、`deck:604`）· `0.00000%`（`tracker:26`、`deck:658`）· "精确等于 0"（`tracker:111`）⇒ **5 种数值 / 11 处** |
| B-2 | 稳定运行时长 | 24 小时（`01:57`、`04:41`）· 5 天（`01:42`、`02:43`）· 8 天（`05:141`）· 9 天（`05:65,127,179,201`）· 20 天（`tracker:111`）⇒ **5 种** |
| B-3 | 区块高度 | `189,363+`（`01:35`、`02:38`）· block `189,600`（`tracker:26,48`） |
| B-4 | 合约数 / 测试数 | 24 合约 · 349 测试 · 17 套件（`01:63`、`tracker:19`）vs 9 合约 · 242 测试（`02:64`、`04:186`） |
| B-5 | 验证者/节点数 | 1（`01:38`、`02:41`）· 3（`04:316`、`02:162`）· 15（`03:90`） |
| B-6 | 创始团队席位 | 3（`02:17`）· 5（`03:90`、`01:38`） |
| B-7 | 招募席位 | 15 席（`00:14`）· 对外 12（`02:11`）· "12 seats remaining"（`deck:698`）· 剩 ___（`tracker:182`）· 0 / 15（`00:169`） |
| B-8 | 主网时间 | 2026 Q1（`01:213` 语境）· 2026-08-01（`02:228`）· Q3（`04:43,80`）· Q4（`01:147`）· 12-31（`01:161`、`03:87`、`tracker:178`）· deck 页眉 "Vision · 2026 Q2"（`418`）vs "Technical readiness · 2026-11-05"（`584`）vs 页脚 `2026-04-27`（`748`） |
| B-9 | 基础设施地址 | `43.103.2.62`（6 处）· `47.82.156.191`（仅 `tracker:127,130,142,145`）· `goinmax.com:3000`（`deck:613`、`07:177`）⇒ **三套互不相认的"公开网络"** |
| B-10 | 空投出资钱包 | 从 **Agent 1 钱包**（`01:230`）vs 从 **创始人主钱包 `0x2E84…02FA`**（`03:60`） |
| B-11 | 余额涨速 | 每秒 +0.594（`01:75`、`02:58`、`05:211`）vs 每 3 秒涨 0.6（`05:139`） |

---

## C. 数字自洽、但已无出处（应降级为"历史快照"）

我核过算术，**这几处不是算错**（baseline §4 末尾）：
`01:57` 的 `5×112,482 + 5,681 = 568,091 ≈ 189,363×3 = 568,089`（误差 0.000352%，确实 <0.001%）；
`01:50-54` 的 `189,363×0.594 = 112,481.6 ≈ 112,482`；
`tracker:148` 的 `0x17d945c504f391200000 = 112,622.4 MTC`。

问题统一是同一个：**没有"测于哪个 chain / 哪个区块 / 什么时间 / 证据文件在哪"**，而能核对它们的链已经 502。

| 主张 | 位置 |
|------|------|
| 区块高度 189,363+ / 2.15 块/秒 | `01:35`、`02:38` |
| 已铸造 568,089 MTC | `01:37` |
| Agent 1-5 各 112,482 MTC（`01:54` 又写 Agent 5 = 112,483） | `01:50-54` |
| ProtocolFund 5,681 MTC | `01:55`、`02:48` |
| "24 小时链上稳态" | `01:57`、`04:41`、`07:83` |
| 每块 3 MTC = 5×0.594 + 0.030 分账 | `01:44-56`、`02:47-49` |
| 监控面板可用 | `02:107,114` |
| 单节点 RAM/磁盘占用（7.5GB/97GB、磁盘 35%） | `01:145` |
| 112,622.40 MTC 的具体 `eth_getBalance` 返回 | `tracker:141-148` |

**统一修法（一句话即可，不涉法律措辞）**：在表格加一列「快照区块/时间/证据」，
并在文首写「以下链上数字为 2026-04-24 测试网（chain 20260401）历史快照，当前该网已下线，暂不可第三方复核」。

---

## D. 模板未填（发出即暴露"没写完"）

| 位置 | 状态 |
|------|------|
| `03-personal-guarantee-letter.md:197` | 身份证号：**[全号]** —— 占位符 |
| `03:215` | 签字：`_______________________` —— 空 |
| `03:77` | `[数量] MTC` —— 数量占位符 |
| `03:229` | 附件 3：创始人钱包余额截图 —— 未附（且现已无法截图） |
| `01:161` / `03:95` | `¥[金额]` 类金额占位（每份需逐人填） |
| `00-README.md:161,167,169` | `¥0 / ¥50,000`、进度表全 `—`、`0 / 15 席位` —— 融资进度为零的真实记录 |
| `tracker:182` | "12 个验证者位置剩 ___ 个" |
| `tracker:175` | "今天: 2026-05-08 距主网 207 天" —— 与文档自身日期 11-05 矛盾（模板未更新） |

D 类里最有价值的是 `00:161/169`：它诚实记录了"还没收到钱、还没招募"。
它和 A 类那些"就绪/可查/已部署"的句子放在一起，就是整份材料最大的内部张力。

---

## E. 法律/合规相关（只标注，不代拟）

| 位置 | 内容 | 需要本人知道的事实 |
|------|------|------------------|
| `01-project-brief.md:161` | 如果 2026-12-31 前主网未上线，**本人个人 RMB 全额退款** | 距该日期 **36 天**；触发条件里的"主网上线"当前无任何已完成度支撑（A-6/A-7） |
| `03:87-95` | 5 条退款触发条件（≥1,000,000 块、≥15 独立验证者运行 ≥30 天、MTC 可自由转账、公开浏览器、≥4 核心合约已部署并通过交互测试） | 5 条**全部未满足**，且第 5 条的前提（A-3/A-4）连合约名都是错的；第 2 条受 H-05（验证者未物理去中心化）阻塞 |
| `05-outreach-templates.md:318` | "公开募资"会被定性成 ICO（最高刑事 10 年） | 这句是材料里对合规风险最清醒的自我提醒，应与实际发送范围（"仅限熟人/内部"）一致；`deck:748` 已标 NON-PUBLIC / CONFIDENTIAL，但 `01`/`05` 的发送对象写的是"所有潜在投资人" |
| `03:145` | 承诺定期披露"区块高度 + 验证者数" | 披露义务的技术载体（RPC/浏览器）已 502 ⇒ 需要先解决"怎么披露" |

⇒ 我**不改动**这些句子。只说明：它们现在锚在不可复核的事实上。

---

## F. 已导出产物仍是旧内容

- `fundraising/deck/06-vision-deck.html`、`.pdf`、`.pptx` 与 `fundraising/pdf/*.pdf`（7 份）由 `build-deck.sh` / `build-pdfs.py` 从 md 生成。
- HTML 已核到的同款主张：`4189` "349"、`4196` "11/14"、`4199` "0.0001%"、`4205` RPC、`5076` "0.00000%"。
- **md 加横幅不会自动传导到已导出的 PDF/HTML。** 这些文件是"已经可以直接发出去"的形态，风险高于 md。
- 建议动作（二选一，本人定）：改完 md 立刻重跑 `build-deck.sh` + `build-pdfs.py`；或在重生成之前把 `deck/` 与 `pdf/` 移出可发送目录。
  我没有替你移动或删除任何已导出文件。

---

## G. 修复顺序（按"最小动作 × 最大风险消除"排）

1. **停发 PDF/HTML**（F）——它们是当前唯一"零门槛就能误导"的载体。
2. **A-1/A-2 两句先改**：`04-faq.md:142-146`（反诈骗四条里两条当场失败）与 `02:309`/`tracker:27` 的"开源"表述。这两处改起来最省字，收益最大。
3. **A-4 合约名**：把 `VestingVault.sol` 改成 `FounderVesting.sol`，并按记录重写"权限"一句（admin=beneficiary 这件事投资人一定会问）。
4. **B-1 误差数值统一**为一个带出处的表述（0.000352%，快照区块 189,363，2026-04-24，chain 20260401，现不可复核）。
5. **C 类统一加"历史快照"列**，一次改动覆盖 9 行。
6. **A-6/A-7 deck 两个大数字**：`The chain is ready` → 去掉或改可复核表述；`11/14` → `9/16 + 清单路径`。
7. **E 类由本人处置**，我不代拟。
8. 之后才有意义的事：重新起链 + `record-deployment-evidence.sh --rpc` 产出可复核记录，把 C 类从"历史快照"升回"可验证"。

---

## 附：本清单的核对方式

`while IFS=: read` 形式，bash / zsh 都能直接粘贴（zsh 默认不做词分割，所以不要写 `for n in $list`）：

```bash
cd fundraising
while IFS=: read -r f n; do
  awk -v n="$n" 'FNR==n { printf "%s:%s: %s\n", FILENAME, FNR, $0 }' "$f"
done <<'EOF'
01-project-brief.md:29
01-project-brief.md:70
01-project-brief.md:75
01-project-brief.md:161
01-project-brief.md:213
02-seed-validator-recruitment.md:49
02-seed-validator-recruitment.md:309
03-personal-guarantee-letter.md:79
03-personal-guarantee-letter.md:93
04-faq.md:144
04-faq.md:187
04-faq.md:317
05-outreach-templates.md:127
06-execution-tracker.md:26
06-execution-tracker.md:111
06-vision-deck.md:580
06-vision-deck.md:599
06-vision-deck.md:604
06-vision-deck.md:658
07-developer-positioning-blog.md:164
EOF
```

其余行号同理，把 `file:line` 追加进 heredoc 即可。链路与仓库可见性的核验命令在
[`./evidence-baseline.md`](./evidence-baseline.md) §2.6 / §2.7 / §3。
