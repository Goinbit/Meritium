# Meritium 主网上线硬阻塞清单

> 本文件列出所有**主网启动前必须消除的技术债、workaround、 placeholder**。
> 每次 release 前强制核对本清单。
>
> 最后更新: 2026-12-21 (M-06 4 验证者 run
> [`50738228491`](https://github.com/Goinbit/Meritium/actions/runs/50738228491)
> (`77d0f12`,30m03s 全绿,`node_count=4`):4 个等额验证者 + 1 个离线 spare 各 5000 MTC;
> 边界块 319 安装 5 成员、`requestExit()` 后块 383 缩回 4 成员;等 `epoch_start_delay=32`
> 激活后停掉正在投票的 node-4(`own_log=55 vote(s)`),剩余 3/4 权益仍 >2/3,链继续出块
> 486 → 501;重启后 `slash(node-4, 1 wei)`(`stake=4999999999999999999999`、
> `exitsAtEpoch=10`、`totalSlashed=1`),边界块 575 仅活跃成员 node-1..3 安装 3 成员集合,
> 块 435/527/625/740 排放精确(`1305 = 3×435`、`1581 = 3×527`、`1875 = 3×625`、`2220 = 3×740`),
> 被过滤 node-4 离线时 3 个活跃成员继续出块 688 → 703。**限制**:crash-stop 不是网络分区;
> 重启后的 node-4 仍停在块 436(跨 epoch 自动追块未证明);无多机/物理密钥隔离/50,000 块
> 公开边界/第三方审计,故 M-06 仍 PARTIAL。证据:
> [`docs/evidence/2026-12-21-m06-four-validator-active-voter.md`](../docs/evidence/2026-12-21-m06-four-validator-active-voter.md)。
> 更早更新见下。历史条目保留如下,注明日期的部分若与后面的实况核对冲突,以后者为准。
>
> 最后更新(此前): 2026-12-19 (M-13 方案 D 闭环并复验:devnet 真链 E2E run
> [`50247631641`](https://github.com/Goinbit/Meritium/actions/runs/50247631641)
> 通过——部署 `AgentRegistry` 到冻结地址、注册 Agent、经 `0x0101` 读到存储值、
> 写声誉 750、`devnet.sh down/up` 重启后仍保留;过渡分支与 0x1004 在 C++
> (`monad 0df5e68`) 与 Rust (`monad-bft 139801fa`) 两侧删除;M-13b 随 0x1004
> 退役而消解。删除后修 `State::get_storage` 未缓存账户断言(`monad c71f5f3` +
> `cc5aa5b`),最终代码复验:Build Evidence
> [`50262296105`](https://github.com/Goinbit/Meritium/actions/runs/50262296105) 4/4 绿
> (`test_agent_precompile` 38/38 含 `GasConstantsMatchRust`)、Devnet Smoke
> [`50262301164`](https://github.com/Goinbit/Meritium/actions/runs/50262301164) 全绿、
> CI [`50262283270`](https://github.com/Goinbit/Meritium/actions/runs/50262283270) 9/9 绿。
> 本地门禁 `check-mainnet-blockers.sh` 72 PASS / 0 FAIL,`forge test` 388 passed。
> gas 已重定价为 4700/2600(C++ + `chain/precompile/gas.rs` 同步),协议 manifest 已切
> devnet 20260402 并删除 0x1004 `agent_registration`;2026-12-18 Devnet Smoke
> [`50310480047`](https://github.com/Goinbit/Meritium/actions/runs/50310480047) 在
> 3 验证者 devnet(独立密钥/name record/triedb/C++ 引擎,stake 1 each → 3-of-3)
> 上出块并跨 3 次 64 块边界,观察到 3/3 proposer 与 voter、`585 MTC = 3 × 195`
> (详见 [`docs/evidence/2026-12-18-m06-multi-validator-devnet.md`](../docs/evidence/2026-12-18-m06-multi-validator-devnet.md));
> 随后 Devnet Smoke [`50326851428`](https://github.com/Goinbit/Meritium/actions/runs/50326851428)
> (`b599638`,26m22s 全绿)在同一 devnet 部署 `ValidatorRegistry`,边界块 255 三节点安装
> 4 成员集合(3 在线 + 1 离线 spare,链继续出块),`requestExit()` 后边界块 319 缩回 3 成员,
> 块 332 仍 `996 MTC = 3 × 332`(详见
> [`docs/evidence/2026-12-18-m06-registry-membership-change.md`](../docs/evidence/2026-12-18-m06-registry-membership-change.md));
> 随后 Devnet Smoke [`50439433958`](https://github.com/Goinbit/Meritium/actions/runs/50439433958)
> (`23fc22b`,34m26s 全绿)在同一 devnet 执行 `slash(operator 3, 1 wei, ...)` 并验证边界块 447
> 安装 2 成员集合(被 slash 的 node-3 与 spare 均被过滤,回读 `exitsAtEpoch=8`/`totalSlashed=1`),
> 3 成员集合中停 node-3 后链停在 434、重启同一链数据后恢复到 438,被过滤 node-3 离线时剩余
> 2 成员继续出块(558 → 574),块 431/496/617 排放精确(`1293 = 3×431`、`1488 = 3×496`、
> `1851 = 3×617`)(详见
> [`docs/evidence/2026-12-19-m06-registry-slash-restart-recovery.md`](../docs/evidence/2026-12-19-m06-registry-slash-restart-recovery.md));
> M-06 仍 PARTIAL(未在 >2/3 法定人数内对曾在线投票成员做故障注入/分区、无多机 H-05/
> 物理密钥隔离 H-02、无 50,000 块公开测试网边界、第三方审计未做)。
> **当前进度的单页快照见 [`docs/STATUS.md`](../docs/STATUS.md);本轮汇总见
> [`docs/evidence/2026-12-12-progress-roundup.md`](../docs/evidence/2026-12-12-progress-roundup.md)。**
> 历史条目保留如下，注明日期的部分若与后面的实况核对冲突，以后者为准。
>
> **项目状态快照(2026-11-11 二次刷新):** 09-15 起的 6 周暂停已于 **11/04 结束**——
> 11/04-11/05 两日 23 commits:六条 CI workflow 全修复(Rust/Solidity/TS 三线全绿)、
> 主网 genesis 定稿(chain_id 888)、MainnetDeploy 首次实跑 + Anvil 冒烟 7/7、
> MeritiumProxy constructor bug + 42-test 升级套件、8 包 lint 清零、SDK 重写对齐
> 真实 MeritiumClient API(33/33)、fundraising 追踪表 v2.0"技术就绪"
> (`fundraising/06-execution-tracker.md`)。**该 fundraising 计划后来整体废弃，
> 相关导出已删除，此行只保留历史，不再作为进度依据。**
> **11/11 本日**:M-06 按实际代码复核回调为 🟡 PARTIAL/TRACKED(1M epoch workaround
> 仍在 mainnet/testnet 配置中,勿误判已消除);`deploy/protocol/` protocol manifest
> v1 草案落盘(跨层对齐门禁,P0 验证门前 draft)。
> **硬阻塞未消**:M-08(0x0101 E2E)仍待 Linux x86 服务器,H-05/H-07 同批;
> monad-fork 子模块保持 dirty。下个里程碑 = 众筹启动(30 天 ≥5 人入局)。
>
> **2026-11-25 实况核对(逐条验证,非文档转述)——本文件多处结论已失真:**
> - **链已不存在**:43.103.2.62 主机密钥变更且为 Ubuntu 24.04(实例被回收/重分配),
>   47.239.143.161 / 47.107.70.183 拒绝登录,goinmax.com 上 Meritium 目录已删除,
>   本地无 `.tar.zst` 快照。H-05:231 行"43/47 块高持续增长"、H-07 的快照路径
>   **均已过期**,不得再作为证据引用。
> - **新增 M-09**:Agent 预编译六个 ABI 选择器全是编造值,C++ 与 Rust 两侧自证式
>   测试一起绿,`cast call 0x0101` 必然 revert → M-08 的 "CODE COMPLETE" 不成立。
> - **H-06 结论被推翻**:C++ 自 2026-05-21 commit `056a021` 起实际用 `0x0201`,
>   "地址已统一"仅在 Rust/SDK/manifest 侧成立,持续 6 个月且无门可查。
> - **门禁已补真**:C++/Rust/manifest 地址绑定检查、`rg`/`jq` 缺失即 FAIL(原为
>   空扫描 → 虚假 PASS)。**"缺 Linux x86 服务器"不再是理由**——GitHub Actions
>   `ubuntu-24.04` 即 x86-64+AVX2,见 `.github/workflows/build-evidence.yml`。
> - **公开证据面已实测归零**:2026-11-25 00:33 UTC,`43.103.2.62:8545`、
>   `goinmax.com:3000/3001/3002` **全部 HTTP 502**,`47.82.156.191` 连接超时。
>   所有块高/余额/守恒类对外数字自此**不可由第三方复核**。
> - **M-01 只修了一半**:代码路径已 fail-closed,但测试私钥值仍在**公开**仓库
>   `Goinbit/monad-bft` 分支 `meritium/chain-id-888-rust` 的 `lib.rs:57` 明文可读
>   (对应地址 `0x6f49a8F6…DC9e`)。历史清除属 owner 决策,未擅动。
>   → **2026-12-04 更新:密钥/地址已轮换,旧密钥变为启动即拒绝的绊线;仅剩 git 历史清除与重新出包,见下方 M-01。**
> - **仓库可见性(2026-12-06 已消解)**:当时 `Goinbit/Meritium` = **PRIVATE**,而两个 fork
>   `Goinbit/monad` / `Goinbit/monad-bft` = **PUBLIC** ⇒ 融资材料"代码 100% 开源"
>   不成立(证据见 `reports/audit/2026-11-25/evidence-baseline.md` §2.6)。
>   **现已转为 PUBLIC**——转公开同时解决了私有仓库 Actions 分钟用尽、Linux 构建无法验证的问题。
>   转公开前对**全部 2,354 个 blob**(含 `git filter-repo` 重写前的历史)做过密钥扫描:
>   PEM 私钥 / AWS / GitHub / OpenAI / Slack / Google API key / JWT 命中数均为 0;
>   仅剩 anvil-hardhat 公开测试私钥、全零占位符与 `test ... junk` 标准测试助记词。
> - **可复现事实基线已建立**:`reports/audit/2026-11-25/evidence-baseline.md`
>   (每条附复现命令)+ `reports/audit/2026-11-25/fundraising-claims-audit.md`
>   (对外材料逐条失实/待修正清单,已逐行核对 file:line)。

---

## 🔴 CRITICAL — 主网启动前必须全部解决

### M-01. 共享系统交易私钥公开可读 (`SYSTEM_SENDER_PRIV_KEY`) ✅ RESOLVED (2026-12-04)
- **修复位置**:
  - `monad-fork/monad-bft/monad-system-calls/src/lib.rs`（密钥校验 + 吊销名单 + 地址轮换）
  - `monad-fork/monad/category/execution/monad/system_sender.hpp`（C++ 权威常量）
  - `monad-fork/monad/category/execution/monad/execute_system_transaction_test.cpp`（夹具）
  - `deploy/mainnet/system-sender-history.txt`（地址历史，唯一事实源）
  - `deploy/scripts/rotate-system-sender.sh`（生成/应用/校验）
  - `deploy/scripts/check-system-sender-consistency.sh`（CI 门禁）
- **2026-12-04 已完成（本地可复现）**:
  - **地址已轮换**：旧 `0x6f49a8F6…DC9e` → 新 `0xc2D01287263cCC540858DbFc5B517fd35833D915`。
    新私钥只存在于操作者环境文件（`~/.meritium/system-sender.env`，mode 600，已在 `.gitignore`），
    从未打印、从未入库。
  - **旧密钥变成绊线**（地址级）：`REVOKED_SYSTEM_SENDER_ADDRESS` 是公开地址，`validate_system_sender_key`
    先派生地址再拒绝（fail-closed）。**私钥本身不再存放在本仓库任何位置**——此前它必须以明文常量存在才
    能比较，这正是它一直留在树里的原因。
  - **修掉一个真实共识地雷**：此前 `Recovered::new_unchecked(..., SYSTEM_SENDER_ETH_ADDRESS)` 直接把常量当签名者
    盖章，**从不校验私钥派生地址是否等于该常量**。若操作者换了 env 密钥但忘改常量，本地生成的系统交易会带着
    「别人的地址」通过本地校验，只在跨节点恢复签名时才炸。现在启动即 fail-closed，且盖章地址取自 signer 派生值。
  - **测试与生产地址分离**：`cfg(test)` / `test-system-sender-key` 下 `SYSTEM_SENDER_ETH_ADDRESS` 指向公开测试对，
    release 构建指向轮换后的网络地址；两者被门禁强制不相等（`check-system-sender-consistency.sh`，现 PASS=10）。
- **2026-12-04 补充事实：这把密钥从来不是 Meritium 独有的泄漏**
  - 它是 **Category Labs / Monad 上游开源仓库硬编码的 devnet system-sender 私钥**。上游
    `monad-system-calls/src/lib.rs` 的注释原文是 "Hardcoding the private key in the client is an
    intentional design decision"；Meritium 只是原样继承。
  - 实测证据：`Goinbit/monad-bft` 的 565 个分支中有 400 个含该密钥，而 `dmitry/tx-ingestion`、
    `andre/ws-session`、`staging-v0.16.1` 等分支的 SHA 与 `category-labs/monad-bft` **逐字节相同**——
    这些分支里的密钥来自上游，不是我们推上去的。
  - 因此**重写我们自己的历史无法"清除"这把密钥**：上游永远公开可读。唯一真实的修复是轮换 + 拒绝，已完成。
  - 已完成的清理（属卫生，不是安全控制）：
    - `Goinbit/Meritium`：`main` 与 `claude/friendly-hypatia-825e8a` 分支、3 个 `archive/*` tag 已 `git filter-repo` 重写
      并 force-push（`main` `55db073` → `0110803`）。
    - `Goinbit/monad-bft`：`meritium/chain-id-888-rust` 已重写并 force-push（`c0d2806` → `cd3ca1a`），
      父仓库各历史 commit 的 gitlink 一并重映射，旧 commit 仍能解析到对应子模块。
    - 历史中的密钥字面量统一替换为 64 个 `0`（长度不变、显然非密钥）。
    - **上游同步的 400 个分支故意不动**：它们与上游同 SHA，改写只会让 fork 与上游脱钩，暴露面一点不减。
  - **GitHub 侧残留**：force-push 后旧 commit 仍可按 SHA 直接访问，直到 GitHub 回收；彻底清除需联系
    GitHub Support 或删除重建仓库。因为密钥在上游本来就公开，这点残留不增加任何暴露面。
- **验证（2026-12-04 本地）**:
  - `cargo test -p monad-system-calls --lib` → **17 passed / 0 failed**（含地址级吊销测试与轮换不变量）。
  - `./deploy/scripts/check-system-sender-consistency.sh` → **PASS=10 FAIL=0**（新增"不得再有 `REVOKED_*_PRIV_KEY` 常量"
    与"吊销地址必须等于 history 文件记录"两条）。
  - 重写后全历史扫描：父仓库 143 个 commit、`meritium/chain-id-888-rust` 10 个 commit，命中密钥字面量的文件数均为 **0**。
  - `cargo test -p monad-eth-txpool --tests` → **44 passed**；`chain/meritium-node` → **113 passed**。
- **已重新出 release（2026-12-05）**: run `47266850088`（`1525017`）四个 job 全绿，
  `monad` sha256 `7b8d2acf…e18d062`。独立复核：revoked 地址原始字节命中 0、rotated 地址命中 6、
  revoked 私钥命中 0、M-09 选择器门禁通过。记录见 `deploy/RELEASE.md`。
- **2026-12-06 补充：系统发送者地址改为可运行时覆盖（仅 devnet/testnet）**
  - **动机**：`deploy/scripts/devnet.sh` 第一次真机起链时，`monad-node` 在出第一个 proposal 时 panic：
    `MERITIUM_SYSTEM_SENDER_PRIV_KEY is required in non-test builds`。给 devnet 用网络密钥是错的
    （那正是 M-01 要杜绝的），所以只能让「系统发送者地址」像 chain id 一样成为部署参数。
  - **实现**：Rust (`monad-system-calls::system_sender_eth_address()`) 与 C++ (`system_sender_address()`)
    都读取同一个环境变量 `MERITIUM_SYSTEM_SENDER_ADDRESS`，缺省仍是编译进二进制的网络地址
    `0xc2d0…d915`。所有调用点（txpool 生成、txpool 校验、block-validator 的 EIP-7702 授权检查、
    C++ dispatch/`static_validate_monad_body`）都改走访问器，不再直接比较常量。
  - **主网拒绝**：`ensure_system_sender_override_allowed()` 在 `chain_id == 888` 且变量存在时启动即失败。
    理由：地址不一致只会让该节点拒收全网区块（自孤立），拖到出块停滞再排查代价太大。
  - **devnet 用一次性的公开密钥对**：`deploy/config/devnet/system-sender.key`（Anvil 第一把公开测试密钥，
    地址 `0xf39F…2266`）。它与网络地址、吊销地址都不同，由
    `check-system-sender-consistency.sh` 强制（现 **PASS=17**）。密钥与地址必须成对匹配，
    节点启动时用 `classify_system_sender_address()` 复核，不匹配就拒绝启动。
  - **安全边界**：这个覆盖不增加任何伪造能力——想签系统交易仍然需要私钥，而私钥从未离开操作者环境。
    最坏情况是配置错误导致节点自孤立（fail-stop）。
- **仍未关闭（阻塞主网，不阻塞测试网）**:
  1. **主网前的密钥托管**：新私钥当前只在开发机 env 文件，主网前需进硬件钱包/密钥管理，
     见 `deploy/mainnet/H02-key-isolation-runbook.md`。
  2. **`monad` 二进制不可复现**：同一 submodule、同一编译器参数，不同父 commit 会产出不同 sha256
     （`f21e33b` → `d58c3b77…`，`1525017` → `7b8d2acf…`，而 `monad-mpt` 稳定为 `1f435eae…`）。
     所以发布物只能按「这次 run 的字节」引用，不能靠本地重建比对。若主网要求可复现构建，需先消掉
     C++ 侧的嵌入时间戳/路径 — 属独立工程项，未做。

### M-02. VRF 是 placeholder,非真正可验证随机函数 ✅ RESOLVED (2026-05-22)
- **修复位置**:
  - `chain/poaw-engine/src/vrf.rs:31-310`
  - `chain/poaw-engine/Cargo.toml` (`schnorrkel` + `merlin` 依赖)
- **现状**:
  - `VRFEngine::generate()` 走 `schnorrkel` `vrf_sign` 路径，输出 `VRFPreOut + VRFProof`。
  - `VRFEngine::verify()` 走 `vrf_verify`，并二次校验 `output` 字段防篡改。
  - 已移除旧的 placeholder helper，注释明确标记由 schnorrkel 替代。
- **验证**:
  - `cargo test vrf::tests --lib` 通过（9/9）。
  - `cargo test --lib` 全通过（125/125，2026-05-22），VRF 与 emission/heartbeat/scoring 路径一致性已收敛。

### M-03. Agent State Table 全局单例回退路径 ✅ RESOLVED (2026-05-22)
- **修复位置**:
  - `monad-fork/monad/category/execution/ethereum/agent_state.cpp:37-50`
  - `monad-fork/monad/category/execution/ethereum/precompiles_agent.cpp:153-156`
  - `monad-fork/monad/category/execution/ethereum/execute_transaction.cpp:430,458`
  - `monad-fork/monad/category/execution/monad/execute_system_transaction.cpp:155,193`
- **旧风险**: `AgentStateTable::current()` 可隐式回退到全局 `instance()`，并行执行时容易把“无上下文读”悄悄导向进程级状态。
- **现状**:
  - `current()` 无 scoped context 时直接断言，不再回退全局 singleton。
  - precompile 读取改为 `try_current()`，无 context 直接 `EVMC_PRECOMPILE_FAILURE`。
  - 生产执行路径统一由 `ScopedAgentStateTableContext` 绑定 block-scoped table。
  - 回归测试新增“无 scoped context 必须失败”。

### M-04. M5 Write Path 断链: AgentRegistry → AgentStateTable ✅ RESOLVED (2026-05-22)
- **修复位置**:
  - `monad-fork/monad/category/execution/monad/execute_system_transaction.cpp:66,152-206`
  - `monad-fork/monad/cmd/monad/main.cpp:355,454`
  - `monad-fork/monad/cmd/monad/runloop_monad.cpp:321`
- **现状**:
  - `0x1004` Agent 注册系统交易会解析并写入 `block_state_.agent_state_table().register_agent(...)`。
  - 节点启动时先 `warm_from_triedb`，每块提交时 `export_to_commit` 持久化到 AGENT 分区。
  - precompile 读取走同一 block-scoped table，上下文一致。

### M-08. M5 Read Path: monad-rpc 进程 0x0101 查询返回空 ✅ RESOLVED (2026-12-12)
- **背景**: `M5-READ-PATH-RFC.md`（2026-05-10）判定需要 ~13h C++ 基础设施（RODb vs Db 不匹配）。
- **复核结论（2026-09-15 逐文件核实）**: RFC 所述架构问题已被后续 B1 工作解决，**实现已完整落地**，RFC 文档状态过时：
  - `category/execution/ethereum/db/trie_rodb.hpp` — 新建 `TrieRODb` 只读包装（RFC §3 担心的 "Cannot construct TrieDb(RODb&)" 已绕开）
  - `agent_state.cpp:214` — `warm_from_triedb(TrieRODb&)` 已实现（enumerate + 锁内 swap + version bump）
  - `monad_executor.cpp:261-263`（eth_call）与 `:1235-1237`（trace 路径）— **每次调用**构造块作用域 table 并按查询块热加载，优于 RFC 推荐的 R1/R2/R3（块精确、永远新鲜、无缓存失效窗口）
  - `main.cpp:355` — daemon 启动 warm 保持不变
- **单元测试**: `test/test_agent_sync.cpp` 8 个 fixture（含 RoundTrip fingerprint 等价、wallet 反查索引重建）— 需 Linux 构建运行
- **剩余**: Linux x86 机器重编 C++ → 单测跑绿 → 测试网 E2E（`cast call 0x0101 verifyAgent` 返回 0x01 + 新注册 Agent 无需重启 RPC 即可查到）→ 本条目转 ✅。与 H-05/H-07 同批处理。
- **2026-11-25 更正（地址 + 阻塞前提）**:
  - 本条目假设 `0x0101` 就是执行层实际地址，但 C++ 早在 2026-05-21 commit `056a021` 已把 `AGENT_PRECOMPILE_ADDRESS` 移到 **`0x0201`**（理由：`0x0101` 撞上测试 fixture）。manifest / SDK / Rust 一直写 `0x0101`，**跨语言不一致且无任何门检查**——按 `0x0101` 做的 `cast call` 在旧二进制上永远不会命中预编译。
  - 已按「manifest 为权威」把 C++ 统一回 `0x0101`（`precompiles_agent.hpp:43`、`precompiles.cpp:112-118`），并在 `validate-protocol-manifest.sh` 增加跨语言绑定检查（负向验证过：改回 `0x0201` 即 `[FAIL]`）。
  - **夹具冲突已消除（工作区，未提交）**: 通用可执行合约夹具 `ADDR_B` 迁到 `0x0201`；新增 `ADDR_B_TRIE_FIXTURE=0x0101` 仅供 `load_db()` 使用。这样 `test_call_trace` / `monad_executor_test` 不再把 Agent 预编译当普通合约，而 `test_db.cpp:772` 的期望 JSON 与 statesync 硬编码状态根保持字节级不变。`test_call_trace` 两处硬编码 topic 改为 `abi_encode_address(ADDR_*)`；`test_resource_data.h.in` 加 `static_assert` 防回流；`validate-protocol-manifest.sh` 加跨层夹具隔离门。
  - 阻塞前提已变：GitHub Actions `ubuntu-24.04` 自带 x86-64 + AVX2，`.github/workflows/build-evidence.yml` 默认构建并直接运行 6 个 C++ 测试二进制（`test_agent_precompile`、`test_agent_sync`、`test_call_trace`、`test_db`、`monad_executor_test`、`test_statesync`）。**"缺服务器" 不再是理由**，缺的是把改动 push 上去跑一次。

- **2026-12-11 运行证据（空状态半边已闭环）**:
  - `.github/workflows/devnet-smoke.yml` 新增 `Agent precompile E2E at 0x0101`，
    执行 `deploy/scripts/devnet-agent-precompile.sh`：对运行中的 devnet 发原始
    `eth_call`，六个**真实 keccak256 选择器**全部返回精确 32 字节零字；M-09 的
    假选择器 `0x85504c3f` 返回 `execution reverted`。
  - run [48837588926](https://github.com/Goinbit/Meritium/actions/runs/48837588926)
    全绿，同一次运行还跑完排放对账、3 次 epoch 边界和链上 `ValidatorRegistry`
    读取。证据与六次失败的根因见
    [`docs/evidence/2026-12-11-agent-precompile.md`](../docs/evidence/2026-12-11-agent-precompile.md)。
  - 此前六次红跑根因是脚本把 `0x0101` 写成 **42 位十六进制数**（应为 40 位），
    `Address` 反序列化直接 `-32602`；对照组证明 `eth_call` 与 calldata 本身正常。
- **2026-12-12 结案（读写往返已在真链证明）**:
  - `monad-bft` commit `4fd958a6` 补齐 Rust 侧生产者:0x1004 系统交易进入
    `SystemCall` / `SystemTransaction` / restricted-call 检测 / 逐笔校验 /
    生成器的第四路 iterator,验证者侧在**同一位置**追加。C++ 侧无需改动。
  - 父仓库 `2e7d78f` / `0f54e70` 在 devnet 打开 `[meritium].registrations_enabled`,
    用**同一个确定性 fixture**同时喂给 proposer oracle 与 validator expected list。
  - run [48907748916](https://github.com/Goinbit/Meritium/actions/runs/48907748916)
    全绿:注册后 `verifyAgent` / `isRegistered` / `getAgentTier` 均返回 `0x01`,
    未注册对照仍为零字,M-09 假选择器仍 revert;同次运行排放、三次 epoch
    边界与链上注册表边界全部通过。构建证据
    [48847143452](https://github.com/Goinbit/Meritium/actions/runs/48847143452) 4/4。
    完整记录见 [`docs/evidence/2026-12-12-agent-registration-e2e.md`](../docs/evidence/2026-12-12-agent-registration-e2e.md)。
  - **边界**:devnet 用的是静态 fixture,不是读 `AgentRegistry.sol` 存储的
    live oracle;那部分另立 M-13,主网不得在未修复前打开这个 flag。
  - **2026-12-12 追加跨语言绑定**:0x1004 的 calldata 由 Rust 编码、由 C++
    按**裸字节偏移**解析(`cd[99]` 取 tier、`cd[130..132]` 大端取 reputation、
    `cd + 36 + 12` 取钱包),任何一侧改顺序/对齐/字节序都不会报错,只会把错误的
    tier/reputation 写进 AgentStateTable,再由 0x0101 当真理返回(与 M-09 同型)。
    新增 `deploy/scripts/check-agent-registration-abi.sh`:从 ABI 形状反推四个
    word 的偏移(`4/36/68/100`,钱包低 20 字节 `48..68`,tier 低字节 `99`,
    reputation 大端 `130..132`),再要求 C++ 解析器与该推导逐项一致,并检查
    Rust 编码器的书写顺序与 Rust 测试钉住的字面量(13 项)。
    负向验证:把 `cd[130]` 改成 `cd[131]`、`size() < 132` 改 136、目标地址改
    `0x1005`、Rust 两个 word 调序,四种改动各自都会 FAIL,复原后 13/13 PASS。
    已接入 `check-mainnet-blockers.sh`(现 70 PASS / 0 FAIL)与 `verify-all.sh`;
    `monad-bft af485694` 另加两个 Rust 测试:7 组边界值(0/1/255/256/500/1000/
    65535)按 C++ 规则往返解码,以及 tier > 4 编码为原值、执行层折成
    `Unregistered` 的哨兵语义。
- **历史说明（已解决）**: 此前"没有任何生产路径生成 `0x1004`"的问题已由上述
  Rust 侧模块解决;验收步骤见
  [`M08-e2e-acceptance-runbook.md`](mainnet/M08-e2e-acceptance-runbook.md)。

### M-13. AgentRegistry.sol live 存储 oracle ✅ RESOLVED (2026-12-18; 方案 D live E2E run `50247631641`)

- **2026-12-17 决策:方案 D** —— `0x0101` 预编译直接读 `AgentRegistry` 合约存储
  (`State::get_storage`),不再读 `AgentStateTable`,从而删掉 0x1004 这条系统交易路径。
  - A(验证者同源读取)不成立:`EthBlockPolicy` 没有 state 句柄,且 execution delay
    让验证区块 N 时 N-1 的状态不一定已产生。
  - B(0x1004 交执行层校验)在延迟执行下是 halt 风险,且不解决每块全量重发。
  - 详细记录与复现命令:[`docs/evidence/2026-12-17-m13-option-d-precompile-reads-registry.md`](../docs/evidence/2026-12-17-m13-option-d-precompile-reads-registry.md)。
  - C++ 改动(未本地验证,只能 Linux CI 构建):`precompiles_agent.{hpp,cpp}` 新增
    `AgentStorageReader` + `agent_execute(input, reader)`;`precompiles.cpp` 移除
    0x0101;`monad_precompiles.cpp` 拦截并按 `State &` 读槽;`test_agent_precompile.cpp`
    改用 slot-map reader(测试自己重算槽位)。`AGENT_REGISTRY_ADDRESS =
    0x663F3ad617193148711d28f5334eE4Ed07016602`(创世冻结参数,`cast compute-address`
    可复算)。
  - **过渡分支已删**:`AGENT_REGISTRY_ADDRESS` 无字节码时回退 `AgentStateTable`
    的分支及 `agent_execute(byte_string_view)` 已在 `monad 0df5e68` 删除;0x1004
    的 C++ 解析/白名单(`execute_system_transaction.cpp` / `validate_system_transaction.cpp`)
    一并删除。
  - **Rust 侧 0x1004 已删**:`monad-bft 139801fa` 删除
    `agent_registration_contract.rs`、`AgentRegistration*` 系统交易、
    `registrations_enabled` 配置、txpool 注入与
    `chain/meritium-node/src/agent_registration_oracle.rs`。
  - **真链 E2E(2026-12-18,run [`50247631641`](https://github.com/Goinbit/Meritium/actions/runs/50247631641),
    commit `e864cfa`,21m27s 全绿)**:`deploy/scripts/devnet-agent-registry.sh`
    用 Anvil key #2 nonce 0 部署 `AgentRegistry` 到 `0x663F…6602`(创世冻结地址),
    `registerAgent` 质押 500 MTC(Tier1),raw `eth_call` 断言 `0x0101` 返回
    tier=1 / reputation=500 / `verifyAgent=true` / 未注册零字;
    `setReputationWriter` + `setReputation(agentId,750)` 后 `0x0101.getReputation`
    立刻返回 750(13 项断言全过);`devnet.sh down/up` 重启后 tier 1 与声誉 750
    仍从合约存储读到。`devnet-agent-precompile.sh` 改为只在未部署注册表时验证
    空状态六选择器零字 + M-09 假选择器非零字;`devnet.sh` 不再写
    `registrations_enabled`。
  - **CI 验证**:初始 C++ 实现由 Build Evidence
    [`50095575630`](https://github.com/Goinbit/Meritium/actions/runs/50095575630)
    四 job 全绿验证(代码 commit `94139ea`, `test_agent_precompile` 38/38)。
    删除后首跑 devnet smoke(`50251835240`)在空链第一条 `getAgentId` 上暴露
    `State::get_storage` 未缓存账户断言(`it2 != original_.end()`);`monad c71f5f3`
    在 `StateAgentStorageReader::read_storage` 先 `account_exists`,未部署返回零字,
    `cc5aa5b` 修新回归测试 `Address` 构造。最终代码复验(gas 重定价 + manifest
    同步,父 `2c5e6d6` / monad `ba43936`):Build Evidence
    [`50262296105`](https://github.com/Goinbit/Meritium/actions/runs/50262296105)
    (4/4 绿,`test_agent_precompile` 38/38 含 `GasConstantsMatchRust`)、Devnet Smoke
    [`50262301164`](https://github.com/Goinbit/Meritium/actions/runs/50262301164)
    (全绿:空态六选择器 + M-09 假选择器、三次 epoch 边界、`ValidatorRegistry`、
    AgentRegistry 部署/注册/读存储/写 750/重启保留)、CI
    [`50262283270`](https://github.com/Goinbit/Meritium/actions/runs/50262283270)
    (9/9 绿)。
  - **本地门禁**:`check-agent-registry-layout.sh` 11/11(C++ 常量 ↔ `forge inspect`),
    `check-mainnet-blockers.sh` 72/0,`forge test` 388 passed,
    `verify-all.sh --quick` 6 PASS/0 FAIL/1 SKIP;证据文档
    [`docs/evidence/2026-12-17-m13-option-d-precompile-reads-registry.md`](../docs/evidence/2026-12-17-m13-option-d-precompile-reads-registry.md)。
  - **gas 重定价已完成**:`monad ba43936` + `chain/precompile/gas.rs` 将双槽
    选择器定价 4700(2 × 2100 冷 SLOAD + 500),`isRegistered` 2600(1 × 2100 + 500);
    C++ `GasConstantsMatchRust` 与 Rust 单测同步。
  - **协议 manifest 已同步**:`2c5e6d6` 将 devnet chain id 改为 20260402
    (`0x1352632`),删除 0x1004 `agent_registration`,重新生成 `manifest.sha256`、
    `packages/sdk/src/protocol.ts` 与 config markers;SDK/skill/faucet/
    validator-cli/explorer 的 devnet 默认值同步。

- **背景**: M-08 结案用的是 devnet 静态注册 fixture(proposer 与 validator 共享
  同一条目),不是从链上 `AgentRegistry.sol` 读状态。
- **已修（2026-12-12）**: `chain/meritium-node/src/agent_registration_oracle.rs`
  曾是不可编译草稿,slot 常量 0/1 与真实合约不符。按
  `forge inspect src/AgentRegistry.sol:AgentRegistry storageLayout` 改成
  `_agents` slot 1 / `_agentIds` slot 3,并按真实 `AgentInfo` 布局解码:
  wallet+tier 在 base+1 打包字(bytes 12..32 / byte 11),**reputation 是
  base+2 的完整 uint256**,`registeredAt`/`isActive` 在 base+4。
  新增 3 个单测(常量钉死、完整解码、非活跃跳过),本地 `cargo test --lib
  agent_registration_oracle` 3/3 通过;
  `check-mainnet-blockers.sh` 加了两项常量门禁(现 PASS=63 / FAIL=0)。
  CI 复核:Build Evidence
  [48911592134](https://github.com/Goinbit/Meritium/actions/runs/48911592134) 4/4 全绿。
- **仍未闭环**: 解码器尚未接入 bundle(模块已声明但未在
  `build_oracle_bundle` 中构造),也没有一次"部署 AgentRegistry →
  registerAgent → 节点读取 → 0x0101 可查"的真链 E2E。
- **2026-12-12 复核后新增三道锁**:
  - `deploy/scripts/check-agent-registry-layout.sh` 不再依赖人写注释,而是
    跑 `forge inspect … storageLayout --json`,把 slot / 结构体偏移 / 打包字节
    位置从编译器输出反推,再与 Rust 常量逐项比对(10 项)。人为把
    `SLOT_AGENTS_MAPPING` 改成 2 会立刻 FAIL,复原后 10/10 PASS。
  - `contracts/test/AgentRegistryLayout.t.sol` 用真实注册流程 + `vm.load`
    读出解码器会读的那几个字,与 `getAgent()` 逐字段对上,并断言 slot 0 仍是
    OZ `_owner`、`_agentIds` 在 slot 3、reputation 在 base+2。
    两者已接入 `ci.yml` 的 Solidity job;CI run
    [48921130223](https://github.com/Goinbit/Meritium/actions/runs/48921130223)
    九个 job 全绿,布局门禁与 `forge test` 均实际执行(不再被 fmt 挡掉)。
  - **验证路径的尾部顺序也被钉住**:`monad-system-calls/src/lib.rs` 新增两个
    单测(`registration_tail_matches_the_bundle_order` /
    `registration_on_one_side_only_is_a_length_mismatch`)。前者把验证者的
    expected tail 与 proposer 的 bundle 用同一 seq num 各生成一遍,再逐项跑
    `validate_system_transaction_input`;后者证明只上游、不装 oracle 的
    proposer 产出的列表**正好少一笔**,即长度检查先失败。任何一侧改动顺序或
    编码都会在这里红,而不是等出块时才 `UnexpectedSystemTransaction`。
    跑在 `build-evidence.yml` 的 `cargo test -p … monad-system-calls --lib`
    步骤里(本地 29 passed);Build Evidence
    [48927445183](https://github.com/Goinbit/Meritium/actions/runs/48927445183)
    四个 job 全绿,日志中两个测试均为 `ok`。
- **两个语义缺口(不是解码问题,单靠接 bundle 解决不了)**:
  1. **验证者是逐位比对 expected list**:`validate_system_transactions_input`
     调 `generate_expected_system_calls_for_validation`,注册项来自
     `MeritiumSystemCallConfig.registration`(节点本地配置),数量/顺序必须
     一致。只给 proposer 装 live oracle,验证者就少一笔 → 长度不匹配 →
     `UnexpectedSystemTransaction`。所以 live 路径必须让验证者也读同一个
     区块的同一份注册表状态,而不是"把 oracle 塞进 bundle"就完事。
  2. **`AgentInfo.reputation`(✅ 已决策 2026-12-12,剩写穿)**:原实现
     `registerAgent` 写一次 `0`,`ReputationOracle` 的分数(默认 500)存在它自己的
     mapping 里且不回写,`AgentStateTable::update_reputation` 也没有调用者。于是
     live 注册会把 reputation=0 写进 AgentStateTable(`0x0101.getReputation` 永远 0),
     同时 `packages/skill/src/middleware/auth.ts` 的 `requireReputation` 读 registry
     的 0,导致所有 Agent 的门禁永远拒绝。
     **决策**:注册时写 `AgentRegistry.INITIAL_REPUTATION = 500`,与
     `ReputationOracle.DEFAULT_REPUTATION` 同值;`0x1004` 的语义定义为**注册时刻
     快照**。未采纳"解码器读 ReputationOracle"(共识路径多一个合约地址 + 复制
     `!initialized → 500` 语义,而 wallet/tier 本来就得从 registry 读)。
     `contracts/test/ReputationSource.t.sol` 从"钉住分裂"翻转为"钉住 t0 一致",
     并在 2026-12-17 写穿落地后扩到 8 项(写穿、clamp、批量、衰减、未授权 revert);
     `check-mainnet-blockers.sh` 加两条常量门禁(现 **70 PASS / 0 FAIL**);
     本地 `forge test` **388 passed / 0 failed**;CI run
     [48930382407](https://github.com/Goinbit/Meritium/actions/runs/48930382407)
     九个 job 全绿。
     **写穿已做(2026-12-17,M-13b 第 1 项)**:`ReputationOracle` 的
     `updateReputation` / `batchUpdateReputation` / `applyReputationDecay` 都调用
     `agentRegistry.setReputation(agentId, …)`;`AgentRegistry` 新增 owner 授权的
     `reputation writer` 角色(`setReputationWriter` / `isReputationWriter` /
     `setReputation`),`setReputation` 不随 `pause` 停止、拒绝未注册 Agent 与
     >1000 的分数。未授权时评分交易直接 revert(不静默留旧值)。部署脚本
     (`DeployAll` / `MainnetDeploy` / `DeployReputationOracle` /
     `deploy-mainnet-ready.sh`)都已授权。**仍未做**:`registrations_for_block`
     是每块全量重发,`AgentStateTable::register_agent` 每次覆盖并 `++version_`,
     即 `O(agents)` 笔系统交易/块,主网前必须改成事件驱动(见 M-13b)。
- **已顺带修复的 CI 红灯**: `ci.yml` 的 Solidity job 自 C4 改动后一直卡在
  `forge fmt --check`(`ValidatorRegistry.sol` / `IValidatorRegistry.sol` /
  `ValidatorRegistry.t.sol` 三处仅换行差异),导致 `forge test` 被跳过。
  已 `forge fmt` 修复,本地全量 **388 tests passed / 0 failed**。
- **主网约束(更新 2026-12-18)**: `registrations_enabled` 已在 `139801fa`
  删除;`agent_registry_address` 仅为旧配置兼容字段,`0x0101` 按创世冻结常量
  `0x663F…6602` 直读合约存储,不再有静态注册 fixture。

### M-13b. Agent 状态同步是每块全量重发 + 声誉不写穿 ✅ RESOLVED (2026-12-18,随方案 D 0x1004 退役而消解;写穿 2026-12-17)

- **来源**: 复核 M-13 时读代码发现的两件事,与解码器无关,但都在主网路径上。
- **事实 1 — `O(agents)` 笔系统交易/块(✅ 2026-12-18 随 0x1004 退役消解)**: 原
  `ContractAgentRegistrationOracle::registrations_for_block` 每个块把 `_agentIds`
  全量读出并逐条 emit 0x1004;`AgentStateTable::register_agent` 无条件下写。
  方案 D 落地后 0x0101 直读合约存储,不再需要同步副本;`monad 0df5e68` +
  `monad-bft 139801fa` 已删除过渡分支、0x1004 生产者、oracle 与
  `AgentStateTable` 预编译读取路径,每块系统交易只剩 5 Agent reward + 1 协议费
  共 6 笔(与 Agent 总数无关)。
- **事实 2 — 声誉曾是注册时刻快照(✅ 2026-12-17 写穿已落地)**:
  原 `ReputationOracle.updateReputation` 只写自己的 `_reputations`,不回写
  `AgentRegistry`,`isAuthorizedCaller(AgentRegistry) == false`;
  `AgentStateTable::update_reputation` 没有调用者,所以 0x0101 看到的分数停在
  注册时的 500。现在:
  - `AgentRegistry` 新增 `_reputationWriters`(追加在 `_slashers` 之后,**不改**
    任何既有 slot / 结构体偏移,布局门禁仍 10/10)与
    `setReputationWriter(address,bool)`(onlyOwner)、`isReputationWriter(address)`、
    `setReputation(bytes32,uint256)`(onlyReputationWriter);
  - `setReputation` 校验 Agent 已注册、`newReputation <= MAX_REPUTATION = 1000`
    (与 `ReputationOracle.MAX_REPUTATION` 钉平),**不**受 `whenNotPaused` 影响,
    避免 registry 暂停连带冻结评分;发出 `ReputationSynchronized` 事件;
  - `ReputationOracle.updateReputation` / `batchUpdateReputation` /
    `applyReputationDecay` 在状态更新后调用 `agentRegistry.setReputation`;
  - **fail loud**:未授权 writer 时评分路径 revert(不回滚出静默旧值),部署脚本
    `DeployAll.s.sol` / `MainnetDeploy.s.sol` / `DeployReputationOracle.s.sol` /
    `deploy/scripts/deploy-mainnet-ready.sh` 全部调用 `setReputationWriter`;
  - 测试:`ReputationSource.t.sol` 8 项(注册一致、常量一致、oracle 布局、写穿、
    clamp 后写穿、batch 写穿、decay 写穿、未授权 revert),`AgentRegistry.t.sol`
    新增 8 项(角色仅 owner、零地址拒绝、开关与事件、仅 writer、存储字+事件,
    未知 Agent、越界、暂停时仍可写);`forge test` **388 passed / 0 failed**;
  - 门禁:`check-mainnet-blockers.sh` 新增 4 条(现 **70 PASS / 0 FAIL**);
    `verify-all.sh` 17 步全绿;CI run
    [49950272086](https://github.com/Goinbit/Meritium/actions/runs/49950272086)
    见证据文档 [`docs/evidence/2026-12-17-m13b-reputation-write-through.md`](../docs/evidence/2026-12-17-m13b-reputation-write-through.md)。
  - 语义边界(更新):这修的是 **合约层**;方案 D 之后 `0x0101` 直接读
    `AgentRegistry` 存储,写穿结果下一笔即可见,不再依赖 0x1004 重发。
- **已决策的边界**: 注册时写 500(与 oracle 默认值同值)解决"新 Agent 两个答案";
  **不**采用"解码器读 ReputationOracle"(共识路径多一个地址,且要复制
  `!initialized → 500` 语义)。
- **待做**:
  1. ~~`ReputationOracle` 写穿 `AgentRegistry.setReputation`~~ ✅ 2026-12-17;
  2. ~~0x1004 同步改为按变更/事件驱动~~ ✅ 2026-12-18 随方案 D 直接删除 0x1004,
     不再需要同步;
  3. ~~真链 devnet 证据:注册 → 打分 → 0x0101 读到新值~~ ✅ run
     [`50247631641`](https://github.com/Goinbit/Meritium/actions/runs/50247631641):
     注册(500)→ 写声誉 750 → `0x0101` 读到 750 → 重启后仍为 750;块内系统交易
     固定 6 笔,不随 Agent 总数增长。
- **结论**:本项随 M-13 方案 D 一起结案,无剩余代码工作。

### M-09. Agent 预编译 ABI 选择器是编造值 ✅ RESOLVED (2026-12-04)
- **事实**: C++ `monad-fork/monad/category/execution/ethereum/precompiles_agent.hpp:54-59` 与 Rust `chain/precompile/agent_precompile.rs:27-47` 都注释为 `Keccak256(sig)[0:4]`，但**六个常量没有一个等于真实 keccak256**。用 ethers v6 与 pycryptodome 两套独立实现核对：`verifyAgent(bytes32,address)` 应为 `0xd7f64027`，代码写的是 `0x85504c3f`。穷举带参数名/空格/`uint256` 等签名变体，以及 sha256 / sha3_256 / blake2b 都无法推出这批值 → 判定为手打（或生成）的假常量，从未真正计算过。
- **影响**: 真实 Solidity/ethers 调用会落到 `agent_gas_cost` 的 default 分支（500 gas）→ `agent_execute` default → `PrecompileResult::failure()`（`precompiles_agent.cpp:218-219`），**一律 revert**。M-08 的验收命令 `cast call 0x0101 'verifyAgent(bytes32,address)'` 在旧代码上不可能通过，其 "CODE COMPLETE" 判定不成立。
- **为何长期未暴露**: C++ 单测 `test_agent_precompile.cpp` 用同一批常量拼 calldata（自证式测试，常量错了测试照样绿）；Rust `abi.rs::test_compute_selector` 只断言"长度=4 / 结果稳定 / 互不相同"，从不断言具体值。
- **已修（工作区，未提交）**: 两侧常量改为真实 keccak256 值；`test_agent_precompile.cpp` 新增 `SelectorsAreRealKeccak256`（测试内调用 `keccak256()` 现算）与 `RegisteredAtProtocolAddress`（验证 `0x0101` 注册、`0x0201` 不再是预编译）；`abi.rs` 新增已知向量断言与"派生 == 常量表"一致性断言。
- **附带发现**: `chain/precompile` **此前根本不是可编译 crate**——无 `[lib]` 目标、`[[test]]` 指向不存在的 `tests/integration.rs`、`abi.rs:201` 引用了不存在的 `tiny_keccak::sha3`，`cargo check` 直接 "Finished" 是真空通过。现已可编译。首跑 `cargo test` = **65 passed / 2 failed**（`test_execute_verify_agent`、`test_execute_get_agent_id` 按 wallet 反查/绑定校验返回全 0）。2026-11-25 定位：**缺陷在测试夹具而非生产代码**——三处 `agent_precompile.rs` 测试把地址写成左对齐（`encode_address(...)[12..]` 后补零），而 `abi::decode_address`（`abi.rs:53`）与 C++ `read_address_abi`（`precompiles_agent.cpp:44`）都按标准右对齐读 `offset+12..offset+32`。`bench.rs` 的 `encode_verify_agent_input` 一直是对的，所以走 bench 编码的往返测试从未失败；`test_execute_verify_agent_mismatch` 此前是**真空通过**（编码错所以必然查不到，断言 0 恒真）。已修 3 处夹具 → **67 passed / 0 failed**（另有 4 个 `#[ignore]`）。
- **另**: `bench.rs` 曾维护**第三份独立漂移的**选择器表（本次改为复用 `agent_precompile::selectors`）；`chain/precompile/Cargo.toml:7` 声明 `Apache-2.0`，与仓库 `GPL-3.0-or-later` 冲突，属许可决策，需所有者裁定，未擅自改动。
- **剩余**: 决定该镜像 crate 去留（执行层权威是 C++）；2 个反查 bug 已闭合（见上一条，属测试夹具）；C++ 侧改动需 `build-evidence.yml` 在 Linux x86-64 上跑绿才算验证。
- **🔴 地址迁移的连带代价（2026-11-25 量化，2026-11-26 已修）**: 统一到 `0x0101` 之后，上游 C++ 测试把该地址当作**普通带代码账户**用的夹具全部失去前提。`cmake/test_resource_data.h.in` 原定义 `ADDR_B = 0x…0101` 并给它挂 `B_CODE_HASH`；Meritium 的 Agent 预编译注册是**无条件常开**（`precompiles.cpp:115-118`，对比 0x0100/P256 的 `if constexpr (traits::eip_7951_active())`），于是
  - `evmc_host.hpp:197` 的 `access_account(ADDR_B)` 会直接返回 `EVMC_ACCESS_WARM`（不再查 state，冷/热 gas 变了）；
  - `state_tracer.cpp:238` 用 `is_precompile` 判定"是否已部署"，trace 输出随之改变；
  - 任何 `.to = ADDR_B` 的调用会被预编译接管，不再执行 `B_CODE`。
  命中面（`grep -o` 实测）：`test_call_trace.cpp` 28 处 / 其中 **11 处是调用目标**、`monad_executor_test.cpp` 8 / **3**、`db/test/test_db.cpp` 6 / 1（该文件是 trie 层不执行，风险最低）。都是 `TYPED_TEST(TraitsTest, …)`，在**每个 traits 配置**下都会跑。
  - **修复方式（不改变协议地址、不改变历史状态根）**: `ADDR_B=0x0201` 供执行层测试；`ADDR_B_TRIE_FIXTURE=0x0101` 仅供 `load_db()`。`test_db.cpp:772` 的期望 JSON 因此无需重算，statesync 的 `0xb9eda41f…` 状态根也保持不变。两处 trace topic 改用 `abi_encode_address(ADDR_*)`，避免再次硬编码。
  - **此前文档更正**: `TrieDb::to_json()` 的外层键是**地址的 Keccak-256**，不是 Blake3（`trie_db.cpp:477-516`）。已用 pycryptodome 复算 `0x0100 -> 0x227a7374…`、`0x0101 -> 0x45998286…`，与期望 JSON 完全一致。
  - **门禁**: `test_resource_data.h.in` 加编译期 `static_assert`；`validate-protocol-manifest.sh` 新增"可执行 ADDR_B 必须不同于 Agent 预编译、load_db 必须使用 trie-only 夹具"检查。
- **CI 覆盖（2026-11-26 新增）**: `build-evidence.yml` 已加 `agent-precompile-mirror` job（`cargo test --all-features`，纯 Rust 无原生依赖，与 monad-bft workspace 隔离），标准 `ci.yml` 也新增 `precompile-mirror-check`（每次 push/PR 跑 `cargo fmt --check` + 67 个测试）。`validate-protocol-manifest.sh` 新增 C++ ↔ Rust 六个选择器一致性门。C++ job 默认 6 个目标，并**直接运行构建出的测试二进制**——原 `ctest -R <CMake目标名>` 匹配的是 GTest 用例名，可能零匹配却返回成功，已移除。Rust job 现在把 `monad-bft/monad-execution` 覆盖为指向 Meritium C++ fork 的 symlink，带 `TRIEDB_TARGET=triedb_driver` 实际构建 `monad-node + monad-rpc`，不再只做 Rust 侧检查；两个 job 都先断言 checkout 的 C++ revision 含 `0x0101` 与真实选择器，防止 parent gitlink 忘更新时静默验证旧代码。
- **P0-05 编译阻塞已修复（2026-11-26）**: 修复 `dedupe_task_reward_signal_logs_with_store_for_block` 的可变绑定、测试 provider 的 `Clone`、`TaskRewardSignalOwnedLog::with_block_hash`；并把 checked+store 路径改为**先做连续性校验，再写 seen-store**，避免哈希不匹配的失败重试被误去重。同步修复旧集成测试的 alloy 依赖/API 漂移。本地验证：`cargo test --lib --tests`（meritium-node）**91 passed / 0 failed**（68 lib + 23 integration）、`cargo test -p monad-eth-txpool --tests` **50 passed / 0 failed**、`cargo test -p monad-eth-txpool-executor --lib` **12 passed / 0 failed**、`cargo test -p monad-system-calls --lib` **13 passed / 0 failed**，`cargo check --lib` 通过。标准 `ci.yml` 已新增 `meritium-node-check`，每次 push/PR 都跑生产库检查与 91 个测试。生产接线、持久化重组回滚编排与指标导出仍未完成，P0-05 整体仍为 DOING。
- **物证（2026-11-25 新增，可复现）**: 仓库唯一存留的发布产物 `build-artifacts/v1.1-phase-a-2026-04-24/monad`
  （15,792,568 B，MD5 与 MANIFEST 一致）**编译的就是这批假常量**：六个假选择器各命中 2 次，
  六个真实 keccak256 选择器在大小两种字节序下**各 0 次**；命中点反汇编是
  `0f c8`（`bswap eax`）+ `3d 3f4c5085`（`cmp eax, 0x85504C3F`）的比较链，即
  `agent_gas_cost()` / `agent_execute()` 两处。⇒ 本条不是纸面缺陷，**v1.1 发布版一旦有人调用 Agent 预编译就是全 revert**。
  复现命令与上下文：`reports/audit/2026-11-25/evidence-baseline.md` §2.2。
- **结案证据（2026-12-04，全部可复现）**:
  - **源码**: C++ `precompiles_agent.hpp` 六个选择器为真实 keccak256；Rust `agent_precompile::selectors` 同值，`validate-protocol-manifest.sh` 强制两侧一致。
  - **C++ 测试在 Linux x86-64 实跑**: `Build Evidence` run `47249584006` 的 `C++ execution tests` job **success**（`test_agent_precompile` / `test_agent_sync` / `test_call_trace` / `test_db` / `monad_executor_test` / `test_statesync` 全部执行，不再因 huge page 缺失而 abort）。
  - **Rust 镜像 crate 测试**: 同 run 的 `chain/precompile mirror crate` job **success**（67 passed）。
  - **产物级门禁**: `deploy/scripts/verify-release-artifact.sh` 扫二进制而非源码——六个真选择器全部命中、六个假选择器命中数为 0。首个通过该门禁的产物记录在 `deploy/RELEASE.md` "Verified artifacts"（`monad` sha256 `84e1542b…`，run `47239569690`）。旧的 `build-artifacts/v1.1-phase-a-2026-04-24/monad` 仍被该门禁判为失败（`DO-NOT-DEPLOY.txt` 已在同目录）。
  - **门禁接入**: `.github/workflows/ci.yml`（每次 push/PR）、`release-candidate.yml`、`build-evidence.yml` 的 `release-artifact-gate` job 三处都会跑，产物不通过就不上传。
- **仍未决（与缺陷本身无关，属所有权/许可决策）**: `chain/precompile` 镜像 crate 是否保留、其 `Cargo.toml` 声明的 `Apache-2.0` 与仓库 `GPL-3.0-or-later` 的冲突——需仓库所有者裁定，未擅自改动。

### M-05. 1% 协议费在 C++ 执行层未校验 ✅ RESOLVED (2026-05-22)
- **修复位置**:
  - `monad-fork/monad/category/execution/monad/validate_monad_block.cpp:93-148`
  - `monad-fork/monad/category/execution/monad/validate_monad_block_test.cpp`
- **现状**:
  - C++ 在 `static_validate_monad_body` 聚合 system reward tx，先校验每块累计 reward 不超过 `MAXIMUM_BLOCK_REWARD`。
  - 对 `to=0x1001` 的奖励交易，按 calldata 中 wallet(32-byte agent_id 的后 20 字节)区分 Agent 与 ProtocolFund。
  - 强制执行 `protocol_fund_total * 99 ~= agent_reward_total`，容差 `10 wei`；不满足直接 `InvalidRewardValue`。
  - 因此“只发 Agent 奖励不发 ProtocolFund 奖励”的区块会在 C++ 验证层被拒绝。
- **回归测试**:
  - 允许多 reward 且总量受限: `multiple_reward_txns_ok_within_maximum`
  - 比例正确通过: `meritium_phase_a_reward_ratio_valid`
  - 比例错误拒绝: `meritium_phase_a_reward_ratio_invalid`
  - 缺失 protocol fund 拒绝: `meritium_phase_a_missing_protocol_fund_fails`

### M-06. `epoch_length` 目标值恢复（50k）🟡 PARTIAL / DEVNET RUNTIME EVIDENCE (Option B, D-008 2026-11-13; 2026-12-10; 2026-12-18 multi-validator devnet + registry membership change; 2026-12-19 slash filtering + restart/offline recovery; 2026-12-21 4-validator active-voter crash-stop + slash filtering)
- **修复位置/相关代码**:
  - `monad-fork/monad-bft/monad-chain-config/src/lib.rs`（`MERITIUM_MAINNET_CHAIN_CONFIG` / `MERITIUM_TESTNET_CHAIN_CONFIG` 已改为 `SeqNum(50_000)`，对齐 Monad mainnet/testnet 基线；`MERITIUM_DEVNET_CHAIN_CONFIG` 仍为 `SeqNum(10_000)`）
  - `monad-fork/monad-bft/monad-updaters/src/triedb_val_set.rs`（epoch 边界读取/验证者集切换路径需与实际配置联动验证）
- **现状（2026-11-13，确认推进）**:
  - 已按 O-007 授权执行 **Option B 代码配置恢复**：移除 `1_000_000` workaround，mainnet/testnet 目标 epoch 恢复为 `50_000`；`deploy/mainnet/waivers/active.md` 中 M-06 waiver 已移除。
  - 2026-12-08：C4 的链上验证者集来源已接线（`monad-node` → `ValidatorRegistry`，
    见 M-10 的 "C4 已接线"）。episode 边界现在**有数据源**，不再是"读不到验证者集"。
  - **尚未形成闭环证据**：需在可用 testnet/devnet 环境完成 epoch-boundary 验证（ValidatorRegistry/epoch-end snapshot/validator-set transition、跨多 epoch、重启/恢复、与 H-05/H-07 联动场景）后方可标记 RESOLVED。
  - 在验证证据缺失前，不应宣称主网 epoch 语义已安全验证。
- **验证（当前）**:
  - `MERITIUM_MAINNET_CHAIN_CONFIG` / `MERITIUM_TESTNET_CHAIN_CONFIG` 包含 `epoch_length: SeqNum(50_000)`。
  - `./deploy/scripts/check-mainnet-blockers.sh` 第 2 项通过（无 `1_000_000` workaround）。
  - 仍需补充：target 环境构建/测试、epoch-boundary 运行证据与审计记录。
- **运行证据（2026-12-10，devnet 侧）**:
  - devnet 现在有自己的 chain id `20260402`（此前 C++ 误报 `20260401`，导致
    `--devnet-chain-config-override` 永远不生效，epoch 边界在真链上从未执行过）。
    `deploy/config/devnet/chain-config.override.toml` 把 epoch 缩到 64 块。
  - run [48295003630](https://github.com/Goinbit/Meritium/actions/runs/48295003630):
    边界块 63/127/191 各触发一次验证者集读取与安装，块高 195 时
    `585 MTC = 3 × 195`，3/3 进程存活。该次读取来自 `validators.toml` 兜底。
  - run [48464997128](https://github.com/Goinbit/Meritium/actions/runs/48464997128):
    在真链上部署 `ValidatorRegistry`（`0x8464135c8F25Da09e49BC8782676a84730C318bC`）、
    注册 33 字节 secp 公钥的 fixture 验证者、带
    `[meritium].validator_registry_address` 重启节点，边界块 319 触发
    `valset sourced from C4 oracle (option B)`、`valset_len=1`，随后到块 335
    仍满足 `1005 MTC = 3 × 335`。即 Solidity 存储布局解码 → BFT 安装 → 继续出块
    的完整路径已在真链执行。复现见
    [`docs/evidence/2026-12-10-epoch-boundary.md`](../docs/evidence/2026-12-10-epoch-boundary.md)。
  - run [50310480047](https://github.com/Goinbit/Meritium/actions/runs/50310480047)
    (2026-12-18, `b7da177`): 新增 `deploy/scripts/devnet-multi.sh`,在同机 loopback
    上启动 3 个独立验证者(各自 BLS+secp 密钥、签名 name record、triedb/ledger/socket、
    C++ 执行引擎;p2p/auth 8000/8001、9000/9001、10000/10001;stake 1 each,QC 阈值
    3-of-3)。`verify` 在块 49 逐笔 `147 MTC = 3 × 49`,5s 内 36→49;`verify-epoch` 到
    块 195:每节点日志 3 次边界读取(63/127/191)各含全部 3 个 secp + 3 个 BLS 公钥、
    3 次 `fallback_len=3`、3 次 `received validator set data`,每个节点都看到 3/3
    验证者的 proposal/vote 作者,`585 MTC = 3 × 195`,3 个节点进程对 + RPC 全存活。
    该 devnet 未配置 `validator_registry_address`,边界集合来自 `validators.toml` 兜底。
    复现与原始日志摘要见
    [`docs/evidence/2026-12-18-m06-multi-validator-devnet.md`](../docs/evidence/2026-12-18-m06-multi-validator-devnet.md)。
  - run [50326851428](https://github.com/Goinbit/Meritium/actions/runs/50326851428)
    (2026-12-18, `b599638`,26m22s 全绿): 新增 `deploy/scripts/devnet-multi-registry.sh`,
    在同一 3 验证者 devnet 上部署 `ValidatorRegistry(64, deployer)` 到
    `0x8464135c8F25Da09e49BC8782676a84730C318bC`,用公开 Anvil keys #1..#4 注册 3 个
    在线节点 + 1 个离线 spare(各 5000 MTC stake,4 笔 `register` 均收到成功 receipt);
    三节点 `node.toml` 注入 `validator_registry_address` 并重启(保留链数据),启动日志
    均为 `sourcing BFT validator sets from on-chain ValidatorRegistry (C4)`。边界块 255
    (epoch 5)三节点都从注册表安装 `valset_len=4` 集合,triedb 读取事件包含全部 4 个
    secp + 4 个 BLS 公钥;此时只有 3 个节点在线(15000 > 4 成员阈值 13334),链继续出块。
    对 spare 调用 `requestExit()`(tx `0xde909d7d…67bc042`),`exitsAtEpoch=6`;边界块 319
    (epoch 6)三节点安装 `valset_len=3`,spare 公钥 `03c71816…0ea0cea3` 从集合中消失。
    块 332 时排放仍精确 `996 MTC = 3 × 332`(每 Agent `0.594 × 332 = 197.208`,Fund
    `0.03 × 332 = 9.96`),5s 内块高 325→332,3 个节点进程对 + RPC 全存活。证据:
    [`docs/evidence/2026-12-18-m06-registry-membership-change.md`](../docs/evidence/2026-12-18-m06-registry-membership-change.md)。
  - run [50439433958](https://github.com/Goinbit/Meritium/actions/runs/50439433958)
    (2026-12-19, `23fc22b`,34m26s 全绿): 在同一 3 验证者 devnet 上验证 `slash()` 过滤与
    停启/离线恢复。边界块 319(epoch 6)安装 4 成员,`requestExit()` 后边界块 383(epoch 7)
    缩回 3 成员;等待 `epoch_start_delay=32` 使集合同步激活(块 418)后核对块 431 排放
    `1293 MTC = 3 × 431`(每 Agent `256.014`,Fund `12.93`)。停在线成员 node-3 后链在块 434
    停住(3-of-3 等权益集需 3 票,符合预期),重启 node-3 并保留原链数据后恢复到块 438。
    由 `slashManager` 对 node-3 的 operator `0x90F7…b906` 调 `slash(..., 1 wei, ...)`(tx
    `0x376bd313…f51ee9`),回读 `stake=4999999999999999999999 < MIN_STAKE`、`exitsAtEpoch=8`、
    `totalSlashed=1`;边界块 447(epoch 8)三节点安装 2 成员集合(仅 node-1/node-2),node-3
    `02e03610…fd7c0c3e` 与 spare `03c71816…0ea0cea3` 均不在 triedb 读取中,边界块 511/575
    仍为同一 2 成员集合。等待激活(块 483)后核对块 496 排放 `1488 MTC = 3 × 496`。停掉已被
    过滤的 node-3 后剩余 2 个活跃成员继续出块(558 → 574),重启 node-3 后块 617 排放仍为
    `1851 MTC = 3 × 617`,全部 3 个节点进程对 + RPC 存活。证据:
    [`docs/evidence/2026-12-19-m06-registry-slash-restart-recovery.md`](../docs/evidence/2026-12-19-m06-registry-slash-restart-recovery.md)。
  - run [50738228491](https://github.com/Goinbit/Meritium/actions/runs/50738228491)
    (2026-12-21, `77d0f12`,30m03s 全绿,`node_count=4`): 同一注册表场景扩到 4 个在线
    等额验证者 + 1 个离线 spare(各 5000 MTC,operator #5 在 127.0.0.1:12000)。registry
    部署等到 early-epoch 窗口(块 258 起,部署 tx 块 261,5 笔 register 到块 290 全部在边界
    319 之前完成)。边界块 319(epoch 6)四节点安装 5 成员(4 在线 + spare `03b8b0b3…`),
    块 383(epoch 7)经 `requestExit()`/`exitsAtEpoch=7` 缩回 4 成员;等
    `epoch_start_delay=32` 激活(块 421)后块 435 排放精确 `1305 = 3 × 435`。此时 node-4
    确认为活跃投票成员(`node-4 active-voter check: own_log=55 vote(s); peer logs
    observing author=147/3`),停掉 node-4 后剩余 3/4 权益 = 15000 > 2/3×20000,链继续出块
    486 → 501;重启同链数据(块 514)后块 527 `1581 = 3 × 527`。随后从 `slashManager` 调
    `slash(node-4 operator 0x15d34A…6A65, 1 wei, reason)`(tx `0xe049ca9d…a31f6b`,
    `stake=4999999999999999999999`、`exitsAtEpoch=10`、`totalSlashed=1`),边界块 575
    (epoch 10)仅 node-1..3 安装 3 成员集合(node-4 `03c71816…` 与 spare 均不在 triedb
    读取中;块 639/703 仍为 3 成员)。等激活(块 612)后块 625 `1875 = 3 × 625`;停掉被过滤
    node-4,3 个活跃成员继续出块 688 → 703;重启 node-4 后块 740 `2220 = 3 × 740`,
    全部 4 个节点进程对 + RPC 存活。限制:被停节点是 crash-stop 不是网络分区;重启后的
    node-4 日志停在块 436,未自动追上跨 epoch 的链(只确认进程存活/链数据保留)。证据:
    [`docs/evidence/2026-12-21-m06-four-validator-active-voter.md`](../docs/evidence/2026-12-21-m06-four-validator-active-voter.md)。
- **仍未消除（因此保持 PARTIAL，不能标 RESOLVED）**: devnet 仍只是单机 loopback,
  64 块加速 epoch,3/4 个在线验证者 + 1 个离线 spare;成员切换与过滤覆盖了离线 spare
  的 `requestExit()`/`exitsAtEpoch` 以及 `slash()` 后移出曾经投票的成员,停/启测试覆盖
  了 3-of-3 停 1 会停链、重启恢复、4-of-4 停 1 个活跃投票成员仍继续出块(3/4 > 2/3)
  以及被过滤节点离线时活跃成员继续出块;但仍缺网络分区容错(当前只是 crash-stop)、
  同时失去 >1 个活跃成员、跨 epoch 边界落后节点的自动追块/重同步(重启后停在旧块)、
  多机部署(H-05)、物理密钥隔离(H-02)、50,000 块 epoch 的公开测试网/主网跨边界,
  以及主网治理/部署脚本下的 15+ 验证者集合与第三方审计。这些需要种子验证者/多机
  上线后按
  [`M06-epoch-boundary-validation-runbook.md`](mainnet/M06-epoch-boundary-validation-runbook.md)
  补证据。

### M-07. 启动时 `reset` 清 checkpoint 风险 ✅ RESOLVED (2026-05-22)
- **修复位置**:
  - 运行态调度从 `@reboot meritium-restart.sh reset` 转为 systemd 接管（43: `meritium.service` + `meritium-watchdog.service`；47: `meritium-co-validator.service` + `meritium-co-watchdog.service`）。
  - 日常任务保留为 `clean-forkpoints` / WAL prune，不再在开机路径执行 `reset`。
- **现状**:
  - 43.103.2.62: systemd 双服务 `enabled` + `active`；crontab 无 `@reboot reset`。
  - 47.82.156.191: co-validator 双服务 `enabled` + `active`；crontab 无 `@reboot reset`。
  - `/root/meritium-restart.sh` 保留 `reset` 子命令仅用于人工紧急处置，不在自动启动链路调用。
- **验证（2026-05-22 UTC）**:
  - 两机 `crontab -l` 均无 `@reboot meritium-restart.sh reset`。
  - 两机 systemd 服务状态检查通过（对应各自 unit 名）。

---

### M-10. `monad-node` 二进制无法编译（B1 补丁从未落地）✅ RESOLVED (2026-12-09)
- **发现方式**: `Build Evidence` 的 `monad-bft Rust crates + integrated node build` job（唯一会真正构建 `monad-node` / `monad-rpc` 的地方）报出两个硬错误：
  - `monad-node/src/main.rs:425`: `no function or associated item named 'try_new_with_fallback' found for struct 'TriedbReader'`
  - `monad-node/src/main.rs:187`: `missing field 'confirmation_depth_blocks' in initializer of 'TaskRewardSignalIndexPolicy'`
- **根因（都是漂移，不是新写的 bug）**:
  - `try_new_with_fallback` 只存在于 `deploy/B1-monad-bft-patches/monad-triedb-utils/src/lib.rs`（B1 Phase 5 的镜像副本），**从未复制进 submodule**；而 `main.rs` 自 C4 fallback 改动起就在调用它。
  - `TaskRewardSignalIndexPolicy` 后来在 `meritium-node` 增加了 `confirmation_depth_blocks`（`0` = 既有"head 即可安全"语义，其 `Default` 也是 0），`main.rs` 的初始化没跟上。
- **为什么长期没暴露**: C++ 的 `monad` / `monad-mpt` 一直能编译，而没有任何流水线构建 Rust 节点二进制——"节点能跑"的说法此前只依赖 2026-04 在 43 机器上的手工构建产物。
- **修复**:
  - 把镜像补丁按原样应用到 `monad-fork/monad-bft/monad-triedb-utils/src/lib.rs`（diff 除 `validator_set_at_block` 外全为新增；该函数改为 C4 valset oracle → FFI → `validators.toml` 兜底的三级读取）。
  - `main.rs` 补 `confirmation_depth_blocks: 0`，并在注释里写明"没有 `[meritium]` 配置项，改成别的值会静默改变奖励索引延迟"。
  - 镜像与已应用文件保持字节一致（`cp` 回去）。
- **验证**: submodule commit `2a4cefd`；以 `Build Evidence` 的 rust job 变绿为准（`cargo check` 在 macOS arm64 上无法跑这几个 crate）。
- **闭环（2026-12-09）**: `Build Evidence` run
  [48279604770](https://github.com/Goinbit/Meritium/actions/runs/48279604770) 在
  `e888f63` 上 4/4 全绿，其中 `monad-bft Rust crates + integrated node build`
  真正构建出 `monad-node` / `monad-rpc`。同一 commit 的 `Devnet Smoke`
  run [48283749210](https://github.com/Goinbit/Meritium/actions/runs/48283749210)
  把链跑起来并逐笔对账（47 块，`141 MTC = 3 × 47`），证明二进制不仅编得过、还能出块。
  细节与过程中修掉的两个失败见
  [`docs/evidence/2026-12-09-c4-wiring.md`](../docs/evidence/2026-12-09-c4-wiring.md)。
- **主网兜底策略（2026-12-04 决策：按 chain_id 分流）**: `main.rs` 只在 `chain_id != MERITIUM_MAINNET_CHAIN_ID(888)` 时构建并传入 `validators.toml` 兜底；主网不读本地文件。这样本地文件不可能在主网静默顶替链上验证者集。
- **C4 已接线（2026-12-08）**: 主网的验证者集来源落地，三级路径变成
  `ValidatorRegistry` 存储 → triedb FFI → 空（主网无本地兜底）。
  - `chain/meritium-node/src/validator_registry.rs`：新增 `read_validator_set(registry_address, &dyn StorageReader, epoch)`，
    使调用方可以借用自己已持有的 triedb handle（`ValsetFn` 的 `ValsetTriedbAccess`），
    不必打开第二个 `TriedbHandle`（同线程第二个 handle 会触发 `monad::async::AsyncIO` 断言）。
  - `monad-fork/monad-bft/monad-node/src/meritium_valset.rs`（新建）：`registry_valset_fn(address)`，
    解码失败/空注册表时返回 `None` 走既有兜底，而不是静默停链。
  - `main.rs`：配置了 `[meritium].validator_registry_address` 就调 `TriedbReader::try_new_with_meritium`
    （此前这个函数存在但从未被调用）。
  - `state.rs`：**主网缺少该地址直接拒绝启动**（否则第一个 epoch 边界必然 `EmptyValidatorSet`）。
  - 同时修正合约侧一个真实缺陷：`Validator.secpPubkey` 由 32 字节（去 prefix）改为完整
    33 字节（`0x02/0x03 ‖ x`）。前者有损——`(x,02)` 与 `(x,03)` 是同一私钥的两个点，
    去掉 prefix 后链上再也无法还原 node_id，而这个 bit 无法从本地配置补回来。
    `secpToOperator` 改以 x 坐标为键，防止一人占两席。
- **验证**: `forge test` 368/368；`cargo test --lib validator_registry::` 11/11（含完整存储布局
  round-trip）；`check-mainnet-blockers.sh` 60/60，其中 6 条为 C4 断言，包含"`try_new_with_meritium`
  真的被调用"。**部分完成**：devnet 上已有 epoch 边界运行证据（含 run `50326851428` 的
  注册表成员变更与 `slash()`/停启恢复），主网 50,000 块 epoch / 多机 / 审计仍缺 —— 见 M-06。

### M-11. 打开 reward-signal 索引器会让链在第一个块停住 🟡 GUARDED / B-1 ✅ DONE (发现于 2026-12-05, B-1 完成 2026-12-06)
- **触发条件**: `[meritium]` 里同时设置 `task_market_address` + `reward_signal_rpc_url`
  （`reward_signal_indexing_enabled()` 为真）。这两个字段出现在
  `deploy/config/node-config.meritium.example.toml` 的示例段落里，看起来是一个"可选项"。
- **机制（proposer 与 validator 用了两套不同的代码）**:
  - **Proposer**：`monad-node/src/state.rs` 检测到索引器就构造 `SharedPendingRewardBatch::default()`，
    `build_oracle_bundle` 因此使用 `SharedPoawAgentRewardOracle` → `rewards_from_pending_batch()`，
    奖励来自本机索引器攒下的 TaskRewardSignal 批次。
  - **Validator**：`monad-system-calls/src/lib.rs::append_meritium_system_calls_for_validation`
    始终用 `build_meritium_reward_entries_for_seq()` 重建期望列表（5 个 Agent + 协议基金 = 6 笔）。
  - 新链上索引器批次是空的 → proposer 发 **0 笔** reward，validator 期望 **6 笔** →
    `validate_system_transactions_input` 的 `expected_sys_calls.len() != sys_txns.len()`
    立刻不匹配 → 每个 validator 拒绝每个块 → 无 quorum，链停在第一个块。
- **与 2026-04 devnet 的同型事故**: 当时是 `validator.rs` 缺少 Meritium/G5 分区，导致 proposer 多出的
  oracle 交易被 validator 拒绝。那次靠"分区 + 只做结构校验"解决；本分支改成了"精确重建"，
  于是同样的分歧以相反的形状回来了——现在容不下"proposer 有动态来源"。
- **已做（2026-12-05）**: `MeritiumConfig::validate()` 在检测到索引器时**直接报错拒绝启动**，
  错误信息指向 M-11 并说明如何退回系统调用对齐模式。这样从"配置被接受、几秒后链停"变成
  "启动即失败"，且不删除任何已有代码路径。
- **回归钉子**: `chain/meritium-node/src/node_bundle.rs::pending_reward_source_cannot_reproduce_the_validator_list`
  断言 proposer 0 笔 / validator 6 笔。若有人把两套路径改成一致，这个测试先红，再去拆守卫。
- **未做（需要设计决策，故未擅自改）**: 两条路二选一——
  1. **精确重建 + 确定性来源**：把 pending batch 变成区块数据（或从链上状态重建），
     validator 用同一批数据算；奖励来源必须全网可见。适合"PoAW 结果先上链"。
  2. **分区 + 边界校验**：恢复 2026-04 `master` 分支的做法（validator 只做结构校验 +
     `MAX_REWARD_PER_BLOCK` 价值上限 + calldata 形状校验），代价是 proposer 能塞入任意
     上限内的分账，需要额外的不变量证明。
     **那份实现的代码已导出**：`deploy/archive/phase-a-2026-04/monad-bft-phase-a.patch`
     （23 文件 / 1,992 行，旧私钥已替换为 64 个 0，已验证可 `git apply` 到上游 `7bff1fc0`，见同目录 README）。
     源分支是本地 `monad-bft` 的 `master`（`d03214bf`，基于上游 `7bff1fc0`），从未推送过。
     **不再考虑"清洗后推成 archive 分支"**：旧私钥硬编码在**上游**树里，这条线的
     2382 个 commit 每一个的 tree 都含它，清洗会重写全部 2382 个 → 等于往 fork 里塞
     一整套平行历史，只为保 7 个 Meritium commit。所以改为只导出 patch。
     完整谱系仍在 `~/meritium-rewrite-backup-20261204/monad-bft-pre-rewrite.bundle`（同机单点）。
  当前 release 走的是 (1) 的静态特例（`build_meritium_reward_entries_for_seq` 确定性），
  所以两条路都还没真正落地 PoAW 动态奖励 —— 这与 M-05（PoAW 真实评分未上链）是同一件事的两面。

- **决策 + B-1 落地（2026-12-06）**: 用户选定"先不搭 TaskMarket，走 B-1 + 文档"，且 B-1 的
  金额检查用**等式**（`== 该块应发额`），不用上限。已实现：
  - `monad/category/execution/monad/validate_monad_block.cpp` 现在按
    `(chain_id, block_number)` 自己算应发额：5 × 0.594 MTC + 0.030 MTC，按
    `halving_interval_blocks` 减半，与 Rust 同一公式。旧规则"累计 ≤ 25 × MON"
    （真实排放的 8.3 倍）在 Meritium 链上被删除。
  - 每一笔带 value 的系统交易必须满足：目的地址只能是 `0x1001`；金额必须**恰好**等于该槽位的
    应发额（不是 ≤）；5 个 Agent 槽 + 1 个基金槽的上限；收款地址集合必须是 5 个创世钱包
    各一次（或 H-04 归属期下的单一地址 ×5）；`poaw_score`/calldata 身份仍由 Rust validator 比对。
  - `0.03 MTC` (1%) 比 per-agent 的 `0.594` 小 20 倍，会比 Agent 奖励早 5 次减半归零；
    Rust builder 在金额归零时**不发**该槽位，C++ 侧同样按"零额槽位必须缺席"校验，
    否则第 55 次减半起两侧会永久分叉。
  - 非 Meritium chain id（`--chain monad_mainnet`/`monad_testnet` 的上游 id）保持上游规则
    原样（单笔 ≤ 25 MON），避免这个 fork 静默改掉它不拥有的链的语义。
  - 跨语言一致性由新脚本 `deploy/scripts/check-reward-schedule-consistency.sh` 钉住：
    收款地址、两个金额、两个减半间隔、三个 chain id、99:1 比例、3 MTC 总量，
    Rust / C++ 校验器 / C++ 测试 / `monad_chain.hpp` 四份拷贝必须逐字相等（17 项）。
    `check-mainnet-blockers.sh` 调它，本地 `PASS=54 FAIL=0`。
  - C++ 测试 `validate_monad_block_test` 重写：等式（多 1 wei / 少 1 wei 都拒）、
    错地址、错地址集合、多一笔、缺基金、上游 chain id 保持旧规则、主网/devnet 各自减半点、
    以及"基金槽先归零"的边界，共 20 个 typed test。
- **B-1 仍不能替代 A**: 它让"金额"不可伪造，但奖励**来源**仍是确定性的静态 table
  （`build_meritium_reward_entries_for_seq`），不是真实 PoAW 结果。要开放动态奖励仍需
  方案 1 或 2，即 M-05。守卫（`MeritiumConfig::validate()` 拒绝索引器配置）因此保留：
  现在放开它仍然会让 proposer 发 0 笔、validator 期望 6 笔 → 链停。
- **验证（Linux x86-64 / gcc-15，本地无法复现）**:
  - [Build Evidence run 47606979944](https://github.com/Goinbit/Meritium/actions/runs/47606979944)
    四个 job 全绿；`validate_monad_block_test` **220/220**（20 个 typed test × 11 个
    trait revision）。首次编译失败于 GCC 的 `-Werror=return-type`——重写函数体时漏掉了
    末尾 `return outcome::success()`，已修（`d3a1149`）。
  - 该 run 产出 `monad` sha256 `e84d20a0…`，是**第一个执行层按计划表校验的二进制**；
    旧的 `7b8d2acf…` 仍是 25 MON 逻辑，已在 `deploy/RELEASE.md` 标为不可部署。
  - 工作流本身也加了门：两个产出证据的 job 都断言 fork 含 `meritium_expected_reward`，
    打包 job 在 `total_reward > MAXIMUM_BLOCK_REWARD` 回潮时报错——submodule 指针
    停在旧提交不可能悄悄发出能铸 25 MON 的二进制。

### M-12. 减半间隔 `2_000_000` 块与白皮书差 32 倍 ✅ RESOLVED (发现 2026-12-05, 修复 2026-12-06)
- **事实（修复前）**: `monad-system-calls/src/lib.rs` 是
  `const MERITIUM_HALVING_INTERVAL_BLOCKS: u64 = 2_000_000;`，而白皮书写的减半周期是
  **2 年**。按 1 秒块算 2 年 = 63,072,000 块；2,000,000 块 ≈ **23 天**
  （2026-04 实测 2.15 块/秒时约 **10.8 天**）。
- **影响（算术，不是估计）**:
  - 终身排放 = 3 MTC × 2,000,000 × 2（等比求和）= **1,200 万 MTC**，
    是 10 亿硬顶的 **1.2%**；
  - 第一年 ≈ **600 万 MTC**，白皮书对应 9,461 万，**约 1/16**；
  - 第 5 年后每块奖励降到 0.09 MTC 量级，PoAW 的激励结构基本消失。
- **为什么不是共识 bug**: proposer 与 validator 都调用同一个
  `build_meritium_reward_entries_for_seq`（减半在函数内部完成），所以两条路径永远一致，
  不会分叉。这是纯经济参数错误，正因如此它不会被任何一致性测试发现。
- **修复（按 chain_id 分流，与 M-10 同一做法）**:
  - `MERITIUM_HALVING_INTERVAL_MAINNET_BLOCKS = 63_072_000`（2 年 × 365 天 × 86_400 秒）；
  - `MERITIUM_HALVING_INTERVAL_DEVNET_BLOCKS = 2_000_000`（保留原值：devnet 若按两年才减半
    就永远测不到减半，而已发出的 testnet 数据要保持它当时的含义）；
  - `halving_interval_blocks(chain_id)` 是唯一选择点：testnet / devnet 取短间隔，
    **其余（含主网与任何未识别 chain id）取主网间隔** —— 未识别时宁可少发，
    多发是不可回收的通胀；
  - chain_id 在两个方向都显式传递：validator 侧 `MeritiumSystemCallConfig.chain_id`，
    proposer 侧 `MeritiumBundleInputs.chain_id`，两者都来自 `node_config.chain_id`
    （`monad-node/src/state.rs`）。proposer 与 validator 的 chain_id 若不一致，
    只会在第一个减半点分叉——所以两侧都从同一个配置字段取，不另设参数；
  - 钉子测试：`mainnet_ignores_the_devnet_halving_boundary`、
    `reward_entries_apply_halving_at_mainnet_boundary`、
    `halving_interval_routing_is_explicit_per_network`（unit）+
    `bundle_reward_halving_follows_the_inputs_chain_id`（bundle 层，验证 chain_id
    真的从输入传到了 oracle）；
  - `MeritiumBundleInputs` 去掉了 `Default` —— 结构体更新语法漏写 `chain_id`
    正是这次 bug 的形状（静默继承某个网络的间隔），现在漏写是编译错误；
  - `chain/poaw-engine` 还有一份 `HALVING_INTERVAL = 2_000_000`（早于本次拆分）。
    它不在出块路径上，但新增测试把这份常量钉在 devnet 值上，并断言它与主网不同，
    这样以后把 `EmissionSchedule` 接进 proposer 时不会悄悄把 32 倍短间隔带回来。
- **残留（不属于 M-12，已记在别处）**: 间隔正确 ≠ 排放曲线被链上强制执行。C++ 侧原先
  只校验 `25 * staking::MON` 的累计上限；**该点已由 M-11 B-1 于 2026-12-06 修掉**
  （执行层现在按 `(chain_id, block_number)` 校验等式）。仍未完成的是
  `EmissionSchedule` 未接入 proposer 排放路径（差距清单 #11）与 PoAW 动态奖励（M-05/M-11 A）。
- **耦合**: M-11 的两个方案都要用到"该块应发额"（B 的等式、A 的可重算性），
  所以这个数必须先定，否则改两次。分析与推荐见
  `deploy/mainnet/M11-reward-source-design.md`。

## 🟠 HIGH — 主网启动前应解决(延后到众筹后修)

### H-08. 验证者 keystore 的处理方式会让新节点从第一天就被冒充 🟡 PARTIAL (发现于 2026-12-04,事实于 2026-12-05 更正)
- **原记录有一处事实错误（已更正）**: 曾写作"这两个文件从 2026-04 起就在仓库里（含历史）"。
  **不成立**。全历史扫描（`git log --all --diff-filter=A --name-only` 展开所有 ref）
  没有任何 `id-secp` / `id-bls` 路径，`git ls-files` 里也没有，它们只在**一台机器的
  工作区**里存在过，且被 `.gitignore` 挡住了。也就是说：**仓库从来没有泄露过验证者密钥**，
  不存在需要清洗的历史（这与 M-01 是两回事——M-01 的密钥是真的进了 commit）。
  之所以要改这条记录：错的阻塞项描述会驱动错的工作——照原写法，下一个人会去重写历史，
  而历史里根本没有东西可删。
- **真正的问题（三条，都已修）**:
  1. `deploy/RUNBOOK-NEW-VALIDATOR.md` 教新验证者 `--password ""`（空口令 = 明文 keystore），
     而且用的 CLI 参数名是错的（`--type`/`--output`/`--pubkey-format`，实际是
     `--keystore-path`/`--key-type`）——照着敲根本跑不起来，跑起来也是明文身份。
  2. `deploy/README.md` 写"不要复用仓库里的 id-bls / id-secp"，等于暗示仓库里有；
     `deploy/docker-compose.yml` 的 node-1 直接挂 `config/meritium` 读这两个文件，
     新克隆必然启动失败。
  3. 只有 `.gitignore` 防提交，而 `git add -f` 绕过它——没有任何门禁看"已跟踪文件里有没有 keystore"。
- **已做（2026-12-05）**:
  - 两个文件从工作区移出仓库（`~/.meritium/retired-testnet-2026-04/`，0600），仓库里不再有它。
  - RUNBOOK 步骤 3 重写：非空随机口令落在 `$NODE/config/keystore.password`（0600）、
    正确的 `monad-keystore create --keystore-path --password --key-type`、公钥提取改为
    "重定向到 0600 临时文件 → 只摘 public key 行 → `shred`"（因为 `create`/`recover`
    会把 IKM 和私钥打到 stdout），并写明 `--keystore-password` 在 `argv` 里对 `ps` 可见，
    所以节点必须单租户。步骤 4 的 `--password ""` 同步改掉。
  - compose node-1 改为与其他两个节点一致的 `./keys/*-1.json` 约定，三个节点都传
    `--keystore-password ${MERITIUM_KEYSTORE_PASSWORD:-meritium-devnet}`（devnet 口令，
    非机密），node-1 顺手修掉 `--persisted-peers-path` 指向只读挂载的 bug。
  - `deploy/scripts/check-no-keystores.sh`：扫**已跟踪**文件，路径（`id-secp`/`id-bls`/
    `*.keystore`/`keys/*.json`）+ JSON 结构（`cipher`+`ciphertext`+`kdf`）双重判定，
    已接入 `check-mainnet-blockers.sh`，`git add -f` 也拦得住。
- **仍未解决（保留 OPEN 的部分，属运维而非代码）**:
  - keystore 与口令现在**同机同目录**（`$NODE/config/`），只是 0600。主机被拿就等于身份被拿 ——
    与 H-02（所有密钥在 goinmax.com）同源，要一起解决（HSM / 离线签名 / 分机保管）。
  - `monad-keystore` 自己打印 "This tool is currently not fit for production use."，
    主网前需要经审计的密钥生成/签名流程。


### H-01. PoAW 排放模型参数未做博弈仿真校准 ✅ RESOLVED (2026-05-23)
- **修复位置**:
  - `chain/poaw-engine/src/simulation.rs`（新增 H-01 仿真模块）
  - `chain/poaw-engine/src/lib.rs`（对外导出仿真 API）
- **现状**:
  - 已实现 `run_h01_monte_carlo(MonteCarloConfig)`，默认配置固定 `30%` 恶意 Agent (`malicious_ratio_bps=3000`)。
  - 覆盖 10 种对抗策略：`TaskConcentrationWhale`、`SybilSwarm`、`SpeedGaming`、`QualityInflation`、`ReputationStuffing`、`LowEffortSpam`、`CollusiveApproval`、`EpochBoundaryBurst`、`RewardSplitEvasion`、`MixedAdaptive`。
  - 每个策略输出接受率、诚实/恶意奖励份额、是否 collapse（含原因），并用统一阈值判定韧性：
    - honest reward share ≥ 55%
    - acceptance rate ≥ 60%
- **验证**:
  - `cargo test simulation::tests::test_monte_carlo_resilience_at_30_percent_malicious --lib`
  - `cargo test simulation::tests::test_attack_strategy_count --lib`

### H-02. 所有密钥存在同一台 goinmax.com 服务器
- **影响**: 一次 SSH 私钥泄漏 = 全盘通杀
- **2026-05-24 进展**:
  - 新增执行手册 `deploy/mainnet/H02-key-isolation-runbook.md`，明确了 `EnvironmentFile=/etc/meritium/system-sender.env`、权限 `600`、以及 founder/multisig 物理隔离步骤。
  - 新增检查脚本 `deploy/scripts/check-key-isolation-readiness.sh`：
    - 本地静态检查：生产路径无硬编码系统私钥、deploy 脚本无明文私钥赋值、`founders.json` 无私钥字段；
    - 远端可选检查（提供 `SSH_PASSWORD` 时）：验证 `/etc/meritium/system-sender.env` 存在且权限为 `600`。
- **2026-05-26 进展**:
  - 已执行 `SSH_PASSWORD=*** ./deploy/scripts/check-key-isolation-readiness.sh`，结果 `PASS=5 FAIL=0 WARN=0`。
  - 远端两机（43/47）`/etc/meritium/system-sender.env` 存在且权限符合 `600`。
  - 说明当前“系统交易私钥从仓库剥离 + 运行态文件权限”链路已收敛；剩余风险聚焦于“物理隔离”本身（见下方方案）。
- **方案**: validator BLS 用 HSM/KMS,创始人主钱包用 Ledger,多签成员物理分离
- **2026-12-11 工具更正（仍未关闭）**: `check-key-isolation-readiness.sh` 原先默认
  检查已退役的 `47.82.156.191,43.103.2.62`，且远端失败只报 WARN 仍以 0 退出，
  等于对死主机也能给出"就绪"绿色。现在必须显式传 `TARGET_HOSTS`，优先用
  `SSH_KEY`（或 agent）而非 `SSH_PASSWORD`，远端失败改判 FAIL，未指定目标时明确
  WARN "H-02 physical isolation NOT verified"。验收手册同步更新。
  这只是让检查诚实，**物理隔离本身仍未做**——需要 HSM/KMS + Ledger + 分离运营者，
  不是零成本项，H-02 继续阻塞主网。

### H-03. Docker QEMU build 不稳定,Apple Silicon 上 v1-v16 迭代 ✅ RESOLVED (2026-05-26)
- **现状**: 20GB buildx 缓存 + 7 次失败后成功
- **2026-05-22 进展**: `deploy/scripts/buildx-build.sh` 已支持 `BUILDER=default` 与 `DOCKER_CONTEXT` 回退，能绕过 `docker-container` builder 的 bootstrapping 卡死；但 DockerHub layer 下载仍存在长时间无进展（linux/amd64 on arm64/QEMU）。
- **2026-05-23 进展**: `deploy/scripts/buildx-build.sh` 新增 `BUILD_RETRIES`/`RETRY_SLEEP_SEC` 自动重试，并在首轮失败时自动切换到 `default` builder + context fallback，减少“卡住后整轮重跑”成本。
- **2026-05-26 进展**:
  - 新增 `deploy/scripts/check-amd64-builder-readiness.sh`，可远端校验 `x86_64 + docker + buildx` 并执行 `linux/amd64` smoke build。
  - 新增执行手册 `deploy/mainnet/H03-amd64-build-reliability-runbook.md`，当时把 47 机作为 native amd64 构建主机。
  - 历史实测：`TARGET_HOSTS=47.82.156.191 RUN_REMOTE_SMOKE=1` 检查通过（`PASS=7 FAIL=0 WARN=0`）。
  - 历史实测：47 上 runtime 构建已越过历史失败点（`COPY monad-fork/monad/scripts/ubuntu-build`），进入真实依赖安装与编译阶段；该路径已不依赖 Apple Silicon QEMU。
  - 新增 preflight：`check-amd64-builder-readiness.sh` 会检查远端 `third_party/blst/build/assembly.S`，避免 `monad-cxx` 在编译后段因缺失源文件失败。
  - 根因修复：47 机源码缺失 `monad-fork/monad/third_party/blst/build` 目录（历史同步不完整），已补齐后重跑构建通过。
  - 验收结果：`buildx-build.sh runtime` 完成，镜像产物 `meritium-node:h03-canary-20260526-runtime`（image id `c27e991ad693`）已生成。
- **结论**:
  - 主网发布构建已切换到 native amd64 主机路径，H-03 不再阻塞主网。
- **2026-06-13 现实状态更新**:
  - `47.239.143.161` 已到期，不再作为构建目标。
  - 当前只剩一台服务器时，禁止把唯一生产/运行服务器当作重型 buildx 构建机。
  - `deploy/scripts/check-amd64-builder-readiness.sh` 已取消默认目标，必须显式传 `TARGET_HOSTS=<new-builder-ip>`，防止误连旧主机。
  - SMC-07/SMC-08 的 live proof 仍需要新 native amd64 构建机重新跑完整 `monad-node` 构建。
- **方案**: 租 x86-64 CI runner (GitHub Actions self-hosted / Hetzner ~¥100/月)

### H-04. 创始人奖励直进 EOA,没有 vesting 包装 ✅ RESOLVED (2026-05-26)
- **位置**: `chain/meritium-node/src/node_bundle.rs` (Phase A 后) + execute_system_transaction.cpp
- **风险**: 众筹法律审查可能被定性为变相预挖
- **2026-05-23 进展**:
  - 已新增 `contracts/src/FounderVesting.sol`（**原生 MTC 托管**，24 月线性 + 6 月 cliff，可由 founder/admin 触发释放，支持 beneficiary 轮换）。
  - 已新增 `contracts/test/FounderVesting.t.sol`（8 个单测通过，覆盖 cliff 前不可释放、分段线性释放、到期全额释放、权限控制）。
  - 已新增 `contracts/script/DeployFounderVesting.s.sol`，支持通过环境变量配置 beneficiary/admin/start/cliff/duration 并广播部署。
  - 已新增 `deploy/scripts/deploy-founder-vesting.sh`，将部署结果写入 `deploy/deployments/founder-vesting.<timestamp>.json`，并自动回填 `deploy/config/founders.json` 的 `founder_vesting.address`。
  - 已新增 `deploy/scripts/apply-founder-vesting-address.sh`，可一键把 `founder_vesting_address` 写入 `43/47` 两台节点 `node.toml` 并重启服务后做块高差采样。
  - `monad-node-config` 新增可选字段 `founder_vesting_address`（40 hex + 非零地址校验），并透传到 oracle bundle。
  - `chain/meritium-node/src/node_bundle.rs` 已支持当 `founder_vesting_address` 配置时，将 99% founder 奖励路由到该单地址（保留 5 笔 reward 结构以维持兼容）。
  - 验证命令：`FOUNDRY_OFFLINE=true forge test --offline --match-path test/FounderVesting.t.sol --skip test/ProtocolFund.t.sol`
  - 验证命令：`cargo test -p monad-node-config --lib`；`MERITIUM_SYSTEM_SENDER_PRIV_KEY=0x... cargo test` (in `chain/meritium-node`)
- **2026-05-24 进展**:
  - `deploy/scripts/apply-founder-vesting-address.sh` 新增 `TARGETS=both|a|b`/`--targets`，支持在“43 冷备、47 主运行”拓扑下仅对目标节点切换，避免双机强依赖导致 cutover 失败。
  - `deploy/scripts/deploy-founder-vesting.sh` 新增 `RPC_URL_CANDIDATES`（默认 `47 -> 43`）自动可用 RPC 选择，43 冷备时无需手工改脚本默认值。
  - `deploy/scripts/check-mainnet-blockers.sh` 已加入上述两项能力的发布前回归检查（H-04 自动化闭环）。
- **2026-05-26 进展**:
  - 新增验证侧对齐: `monad-system-calls` 在 `validate_system_transactions_input` 路径会按运行时 `MeritiumSystemCallConfig` 追加并校验 Meritium system calls（reward/audit/verification），避免“提案侧有 Meritium tx、验证侧 expected=[]”导致 `unexpected system transactions length` 停高。
  - `monad-node` 启动时已把 `[meritium]` 配置注入验证侧配置（`set_meritium_system_call_config`），与 txpool 生成侧开关一致。
  - 已支持按区块高度切换 founder vesting：`founder_vesting_activation_seq`（`monad-node-config` + proposer/validator 两侧 reward 生成路径），可在切换前保持旧地址、到达激活高度后再切到 vesting 地址。
  - `deploy/scripts/apply-founder-vesting-address.sh` 已支持 `--activation-seq <u64>` / `--clear-activation-seq`，并可与 `--targets both|a|b` 组合使用。
  - `deploy/scripts/apply-founder-vesting-address.sh` 二进制预检新增 validation-alignment marker（`configured meritium system-call validation alignment`），防止误切到仅支持 `founder_vesting_address` 但验证侧未对齐的旧二进制。
  - 2026-05-26 09:25~09:45 CST 冷切换演练（双机停机窗口 + 同轮写入）结果: 仍在 `seq_num=338113` 停高，日志持续出现 `qc.block_id not coherent, not proposing`。
  - 已执行低风险回滚（恢复 `node.toml.bak.20260526-042515` / `node.toml.bak.20260526-042545` + 重启）后恢复出块。
  - 2026-05-26 12:40~12:55 CST 二次演练（仅切换 43，47 停机隔离）仍复现停高：卡在 `seq_num=340366`，日志稳定重复 `qc.block_id not coherent, not proposing`，说明不是 47 干扰导致。
  - 进一步尝试 `restart-pristine`（仅重置 forkpoint，不清 triedb）在当前链高度下会触发 `no validator set <= block.epoch` panic，不能作为 H-04 切换手段。
  - 恢复路径已验证：回填切换前 `node.toml` + 回填 `forkpoint.genesis.toml.<seq>.<round>` 备份后重启，链可恢复连续出块。
  - 运维硬化：43/47 service `TimeoutStopSec` 已上调到 `120s`，减少 cutover 期间 stop 超时强杀概率。
  - 运维硬化补充：47 `meritium-co-validator.service` 的 `KillMode` 已从 `mixed` 调整为 `control-group`，避免失败重启窗口残留 `monad`/`monad-rpc` 孤儿进程。
  - 启动器硬化：47 `/root/launch-validator-co.sh` 已增加 fail-fast + trap 清理逻辑（`monad-node` 早退时主动终止 `monad`/`monad-rpc`），避免服务异常循环时进程泄漏。
  - 演练验收（2026-05-26 UTC）：47 重启后 `monad-node/monad/monad-rpc=1/1/1`，两机块高差采样 `4 -> 2 -> 2`，均持续增长。
  - 历史结论(旧): H-04 代码能力已具备，但生产切换验收未通过，曾属于主网前阻塞项。
  - 2026-05-26 16:30~17:10 CST 最终修复与验收:
    - 根因修复: proposer/validator 奖励构造路径统一到 `monad-system-calls::build_meritium_reward_entries_for_seq(...)`，消除切换时 system-tx 预期漂移。
    - 运行态修复: 43/47 两机 launcher 生成 `node.rpc.toml` 时统一剔除 `founder_vesting_(address|activation_seq)`，避免 `monad-rpc` 解析未知字段崩溃。
    - 双机二进制指纹一致: `a93d921539af7d575d174d3928e6c849`。
    - 激活序列演练: 两机写入 `founder_vesting_activation_seq=365089` 后跨越激活高度仍持续出块（跨越采样: `h43=365132`, `h47=365134`, `gap=2`）。
    - 奖励路由验收(激活后):
      - 43 RPC 20s 采样: `blocks +70`, `vesting +204.93 MTC`, `fund +2.07 MTC`, `legacy founder wallets delta=0`。
      - 47 RPC 20s 采样: `blocks +69`, `vesting +204.93 MTC`, `fund +2.07 MTC`, `legacy founder wallets delta=0`。
  - 结论(现): H-04 已通过生产链路验收，不再是主网阻塞项。
- **方案**: Phase C 决策 C1 后实施 FounderVesting.sol(24 月线性 + 6 月 cliff)

### H-05. 验证者身份仍未物理去中心化（当前为同一 identity 的双机 HA）
- **风险**:
  - 当前 43/47 运行的是同一 `node_id`，属于高可用副本，不是独立验证者去中心化。
  - 任一身份密钥泄漏仍可能导致共识层单点风险。
- **2026-05-26 进展**:
  - 新增 `deploy/scripts/check-validator-distribution-readiness.sh`，按运行中 `monad-node --node-config` 自动定位活跃 `validators.toml` 并统计 unique validator identities。
  - 新增执行手册 `deploy/mainnet/H05-validator-distribution-plan.md`。
  - 实测：`TARGET_HOSTS=43,47 MIN_UNIQUE_VALIDATORS=3` 返回 `PASS=2 FAIL=1 WARN=1`，当前 unique validator identities = `1`（两机同一 `node_id`）。
  - 最新复核（2026-05-26 UTC）：43/47 块高持续增长（`h43=0x5d763`, `h47=0x5d771`, `gap=14`），但身份拓扑仍为单 identity HA，H-05 继续阻塞。
- **方案**: 按 H05 runbook 扩容到至少 3 个独立 validator identities（不同主机 + 不同密钥 + 同步 validator set）

### H-06. `chain/precompile/mod.rs` 历史 0x10 地址常量 ✅ RESOLVED (2026-05-22) — ⚠️ 结论曾长期失真 (2026-11-25 复核)
- **现状**: 主地址常量已统一为 `0x0101`，旧 `0x0010` 仅保留为 `#[deprecated]` 兼容说明，不作为默认地址路径。
- **位置**: `chain/precompile/mod.rs:57-65`
- **2026-11-25 更正**: 本条只修了 Rust 侧。**C++ 执行层自 2026-05-21 commit `056a021` 起实际使用 `0x0201`**，"已统一" 在 Rust/SDK/manifest 与 C++ 之间并不成立，且当时无任何门能发现（`validate-protocol-manifest.sh` 只扫 `packages/` 的 legacy `0x10`，不比对 C++ 常量）。
- **已做**: C++ 统一回 `0x0101`；`validate-protocol-manifest.sh` 新增 manifest ↔ C++ ↔ Rust 三方地址绑定检查（`[FAIL]` 级，负向验证有效）。
- **仍未闭环**: 该改动未经 Linux x86-64 C++ 构建验证，且 `test_call_trace.cpp` / `test_db.cpp` 夹具需调整——见 M-08。

### H-07. 单节点 ledger/forkpoint 恢复链路不完整 🟡 PARTIAL (portable restore + boot drill passed 2026-06-16)
- **风险**:
  - `43.103.2.62` 是当前生产/测试网运行节点；`47.239.143.161` 已恢复为恢复演练机，但资源紧张（约 3.4GiB RAM、根分区约 90%），不能作为重型 build target。
  - 43 已通过用户授权的 full reset 从 genesis 恢复出块，但这是测试网兜底处置，不是主网可接受的历史恢复方案。
  - 事故根因是 forkpoint 指向的 ledger body 文件存在但为 `0` 字节，单节点无 peer 时 blocksync 无法补齐。
  - 现有 `/root/snapshots/meritium-blk1278933-20260531-0300.tar.zst` 只是 `monad-mpt --archive` triedb 包，不包含 `data/ledger` 或 `config/forkpoint`，不能作为完整节点恢复源。
- **证据（2026-06-14）**:
  - 缺失 payload: `23503c27cd409cf0b309ce52a951a7965b4b62157b02654cdec0c72d42aaa942`
  - body 文件: `/root/devnet/validator-1/data/ledger/bodies/23503c27cd409cf0b309ce52a951a7965b4b62157b02654cdec0c72d42aaa942`，大小 `0`
  - triedb 仍可读: history `394504 -> 1508727`，latest finalized `1508725`
  - 5/31 快照 SHA256 通过，但顶层仅 `cnv/` 和 `seq/`
  - 用户选择 option `3` full reset 后，43 验证块高持续增长：`55 -> 93`（15s +38），`166 -> 241`（30s +75），最新复核 `705 -> 730`（10s +25）
  - reset 后额外修复：`validators.toml` 从 epoch 31 运行配置恢复为 `validators.toml.1`，匹配 genesis forkpoint epoch 1
  - 2026-06-15 已创建 reset 后第一份完整节点快照：`/root/snapshots/meritium-full-node-283327-20260615-123103.tar.zst`，大小 `1.9G`，SHA256 `a3b194e00bef5e80266a49f77715a535429730e8fb4b841eeb14b1de455a76ef`
  - 快照结构验证通过：包含 `triedb/`、`data/ledger/`、`config/forkpoint.genesis.toml`、`config/forkpoint.genesis.rlp`、`data/ledger/bodies`
  - 快照后服务恢复验证：`meritium.service`/`meritium-watchdog.service` active，精确进程 `monad-node=1 monad=1 monad-rpc=1`，块高 `283807 -> 283832`（10s +25）
  - 2026-06-15 已完成非破坏性 restore drill：`/root/recovery-tools/deploy/scripts/drill-node-recovery-snapshot.sh` 对该快照执行 checksum、结构检查、关键 `forkpoint.genesis.{toml,rlp}` 抽取，结果 `PASS=6 FAIL=0`
  - 2026-06-15 跨机 drill 发现 raw `triedb/test.db` tar 不可作为 portable 恢复源：`monad-mpt` 报错 `You should use the monad-mpt tool to copy and move databases around, NOT by copying partition contents!`
  - 2026-06-15 已创建 portable 恢复包：`/root/snapshots/meritium-portable-node-296064-20260615-140635.tar.zst`，大小 `2.0G`，SHA256 `3edf20c1716f1753c1d22c6bae049a075456c19224fb857698aa011a9eb15f8f`
  - portable 包结构验证通过：包含 `triedb.monad-mpt.archive.zst`、`data/ledger/`、`config/forkpoint.genesis.toml`、`config/forkpoint.genesis.rlp`
  - 47.239.143.161 portable restore drill 通过：`monad-mpt --restore` 后 MPT history `0 -> 296064`，latest finalized `296062`
  - 47.239.143.161 本地 RPC 读验证通过：`eth_chainId=0x1352631`，`eth_blockNumber=0x4847f`
  - 2026-06-16 用户明确授权后，43 的 `/etc/meritium/system-sender.env` 已复制到 47，权限 `600 root:root`，hash 匹配；诊断日志已确认无未脱敏私钥残留。
  - 47.239.143.161 validator boot drill 通过：从 portable restore 目录短时启动 `monad-node + monad + monad-rpc`，本地 RPC `eth_chainId=0x1352631`，块高 `296072 -> 296122`（20s +50）。
  - boot drill 的两个关键运维前提：不要改 `peer_discovery.self_address`（它绑定 name-record 签名）；启动前临时设置 `net.core.rmem_max/wmem_max >= 62500000`。
  - boot drill 后收尾验证：47 无演练进程残留，`net.core.rmem_max/wmem_max/vm.nr_hugepages` 已恢复；43 服务仍 active，精确三进程运行，块高 `415940 -> 415965`（10s +25）。
- **当前决策**:
  - 不在 43 或 47 上运行重型 build / C++ 编译 / buildx。
  - 不把 triedb-only archive 当完整节点快照恢复。
  - 不把 raw triedb tar 当跨机 portable 恢复方案；跨机恢复必须使用 `monad-mpt --archive/--restore`。
  - 旧测试网历史与余额已在本次 full reset 中作废；后续不能把 reset 当作主网恢复手段。
- **主网前必须补齐**:
  - 至少一个可长期运行、可 blocksync 的 peer/独立 validator，避免单节点缺 payload 后无法自救；该事项继续由 H-05 去中心化/独立 validator 任务承接。
  - 下一台正式备用机上线后，使用 `deploy/scripts/drill-portable-node-validator-boot.sh` 重跑 portable restore + validator boot drill。
- **Runbook**: `deploy/mainnet/H06-single-node-ledger-recovery-runbook.md`

---

### AUDIT-01. 第三方安全审计 ❌ NOT STARTED (2026-12-11)

- **状态**: 未签约、未启动;内部多角色审计与外部审计不能互相替代。
- **已就绪(零成本)**: `deploy/AUDIT-FIRM-PACKAGE/` 包含自查报告、Slither 分诊、
  RFP 模板(CN/EN)、scope 清单,以及新增的
  [`04-RUNTIME-EVIDENCE-INDEX.md`](AUDIT-FIRM-PACKAGE/04-RUNTIME-EVIDENCE-INDEX.md)
  ——列出每个可复核 run id、复现命令和明确的能力边界。
- **未就绪**: RFP 模板里的 `[占位符]` 仍需创始人填写;预算、NDA、审计方 GitHub
  handles、audit-only branch 均未安排。审计意见不能由本仓库自证。
- **成本边界**: 这一项无法用零成本关闭,只能把资料包和可复现证据准备到"给钱即可启动"。

---

## 📋 MEDIUM — Year 1 Q1 前修

- `[✅ 2026-05-22 已修复] scoring.rs` 接受 quality_score=0 (无效任务)
- `[✅ 2026-05-22 已修复] emission.rs:115` 基础排放已对齐为 3 MTC/块
- `[✅ 2026-05-22 已修复] emission.rs:27` EPOCH_LENGTH 已对齐运行时 50k
- `[✅ 2026-05-22 已确认] emission.rs supply_percentage` 计算路径已使用 `u128`，`get_progress_percentage` 最终值范围 0..=100 后再转 `u64`
- `[✅ 2026-05-23 已修复] agent_state.cpp` `compute_root()` 已降级为 deprecated 兼容别名，语义改名为 `compute_fingerprint()`；文档与调用侧明确“canonical MPT root 只能来自 TrieDb::agent_state_root()`
- `[✅ 2026-05-23 已修复] block.hpp` ABI 断言从“宽松 OR”改为按 STL 实现分支的精确 size pin（libc++/libstdc++）
- `[✅ 2026-05-22 已收敛] chain/poaw-engine` 历史 11 个失败测试已清零 (`cargo test --lib` = 125/125)

---

## Release 核对脚本(建议)

每次 git tag 前运行:

```bash
./deploy/scripts/check-mainnet-blockers.sh
```

脚本检查:
1. `rg -n "DEV_FALLBACK_SYSTEM_SENDER_PRIV_KEY|const SYSTEM_SENDER_PRIV_KEY" monad-fork/monad-bft/monad-system-calls/src` 应为空
2. `grep -n "epoch_length: SeqNum(1_000_000)" monad-fork/monad-bft/monad-chain-config/src/lib.rs` 主网分支不应出现
3. `rg -n "vrf_sign|vrf_verify|use schnorrkel" chain/poaw-engine/src/vrf.rs` 应命中
4. `grep -n "meritium-restart.sh reset" deploy/` crontab 应已改成不 reset
5. `git log --oneline MAINNET_BLOCKERS.md` 应有 M-01 ~ M-07 全部"resolved"标记

---

*本文件只增不删(已解决的条目保留并标 ✅),主网上线后归档到 `deploy/archive/`*
