# 证据基线 · Evidence Baseline — 2026-11-25

> 目的：把"这个项目现在能被证明什么"和"不能被证明什么"分开写清楚。
> 本文只收录**本次会话中我自己在当前机器上重新跑出结果**的条目，每条附一条可直接粘贴复现的命令。
> 任何我没能复现的说法，一律放进 §4「不可验证」，不放进结论。
> 复核时间：2026-11-25 08:33 (GMT+8) / 00:33 (UTC)。机器：macOS arm64，仓库 `main` @ `9cfc9e8` + 未提交改动。

---

## 1. 结论摘要

| # | 事实 | 分档 | 依据 |
|---|------|------|------|
| F-1 | 唯一存留的二进制归档 4/4 文件与 MANIFEST 记录的 MD5 一致 | **VERIFIED-TRUE** | §2.1 |
| F-1b | `MANIFEST.txt` 里给自己记的哈希是过期的（文件后来被改过） | **VERIFIED-FALSE**（对"manifest 自锁"这一说法） | §2.1 |
| F-2 | 归档里的 `monad` 二进制编译进的是**伪造的 ABI 选择器**（M-09），真实 Keccak256 选择器一种字节序都搜不到 | **VERIFIED-TRUE** | §2.2 |
| F-3 | `mainnet-broadcast-latest.evidence.json` 里 8 个合约地址 **8/8** 是 Anvil 默认账户 #0 的确定性 CREATE 序列 | **VERIFIED-TRUE** | §2.3 |
| F-4 | 对外材料中"已部署合约"的 4 个地址，在仓库里只出现在叙述性文档，没有任何证据文件 | **VERIFIED-TRUE** | §2.4 |
| F-5 | 担保函引用的 `VestingVault.sol` 不存在；真实合约是 `FounderVesting.sol`，其部署记录无法再复核 | **VERIFIED-TRUE** | §2.5 |
| F-6 | 链的公开证据面（RPC / 浏览器 / Grafana）已全部下线，反向代理返回 502 | **VERIFIED-TRUE** | §3 |
| F-7 | `Goinbit/Meritium` 仓库是 **PRIVATE**，两个 Monad fork 仓库是 PUBLIC | **VERIFIED-TRUE**（"已开源"→ VERIFIED-FALSE） | §2.6 |
| F-8 | 测试用系统私钥明文挂在 PUBLIC 的 `Goinbit/monad-bft`；生产路径已 fail-closed | **VERIFIED-TRUE**（两半都要写） | §2.7 |
| C-* | 块高、已铸造量、Agent 余额、守恒误差、运行天数、验证者数 | **UNVERIFIABLE** | §4 |

一句话：**代码与二进制层面的事实可以证明；链上经济数据层面的事实目前一条都证明不了。**

---

## 2. 本地可复现核验

### 2.1 F-1 / F-1b — 二进制归档完整性

```bash
cd build-artifacts/v1.1-phase-a-2026-04-24
diff <(md5 -r monad monad-mpt monad-node monad-rpc) \
     <(sed -n '/^MD5:/,$p' MANIFEST.txt | tail -n +2 | grep -v ' MANIFEST.txt') \
  && echo "RESULT: 4/4 MATCH"
md5 -r MANIFEST.txt; grep ' MANIFEST.txt' MANIFEST.txt
```

实测输出：

- `RESULT: 4/4 MATCH` — `monad` / `monad-mpt` / `monad-node` / `monad-rpc` 四个 ELF 文件与 MANIFEST 记录逐字节一致，归档未被篡改。
- MANIFEST 自锁**失效**：记录 `d5b3edbe3a635794fb7aa0d1524261a5`，实际 `4a78b0e8d70ceafb4f2bbcf1e53289cf`。
  ⇒ 说明 MANIFEST.txt 在算哈希之后被编辑过（补写文件名/size 那类改动），且"md5 lock"这句话对 MANIFEST 自身不成立。
  ⇒ 修正成本极低（重跑一次 `md5 -r * > MANIFEST.txt`），但在修正前不应对外声称"第三方二进制备份已 MD5 锁定"。

注：这是仓库里**唯一**存留的构建产物目录（`build-artifacts/` 下只有 `v1.1-phase-a-2026-04-24/`，其余构建已随 goinmax 上的目录一起消失）。

### 2.2 F-2 — 伪造 ABI 选择器确实进了发布二进制

背景：M-09（`deploy/MAINNET_BLOCKERS.md`）记录 C++ 侧 6 个函数选择器是手工编造值，
真实值应为 `Keccak256(signature)[0:4]`。编造值与真实值对照：

| 函数 | 编造（v1.1 发布版） | 真实 Keccak256[0:4] |
|------|--------------------|---------------------|
| `verifyAgent(bytes32,address)` | `85504c3f` | `d7f64027` |
| `getAgentId(address)` | `736f42f1` | `042324b6` |
| `getWallet(bytes32)` | `697b79e5` | `789d392a` |
| `isRegistered(bytes32)` | `3d3e1996` | `27258b22` |
| `getAgentTier(bytes32)` | `8ca719ce` | `f31ec6c1` |
| `getReputation(bytes32)` | `5a1c253b` | `d14519d2` |

复现命令（对发布二进制做字节扫描，**两种字节序都搜**）：

```bash
cd build-artifacts/v1.1-phase-a-2026-04-24 && python3 - <<'PY'
fab = ["85504c3f","736f42f1","697b79e5","3d3e1996","8ca719ce","5a1c253b"]
real= ["d7f64027","042324b6","789d392a","27258b22","f31ec6c1","d14519d2"]
b = open("monad","rb").read()
for name, keys in (("FABRICATED", fab), ("REAL-KECCAK", real)):
    print("---", name)
    for k in keys:
        v = bytes.fromhex(k)
        print(f"  {k}  big-endian-form hits={b.count(v):3d}   little-endian-form hits={b.count(v[::-1]):3d}")
PY
```

实测输出（`monad`，15,792,568 字节）：

- 6 个编造值：大端字节形式各命中 **2 次**；
- 6 个真实值：大端 **0 次**、小端 **0 次**。

命中位置的反汇编上下文证明这是真的比较指令，不是巧合字节（偏移 `0x6de598` 附近）：

```
... 0f c8   3d 3f 4c 50 85   77 4f  81 fa 69 7b 79 e5 74 ...
    BSWAP   CMP EAX, 0x85504C3F        CMP EDX, imm32
    EAX     (即 SELECTOR_VERIFY_AGENT)  (即 SELECTOR_GET_WALLET 的字节序形式)
```

`0f c8` = `bswap eax`，紧接 `cmp eax, 0x85504c3f` —— 正是"读入 calldata 前 4 字节、翻转、与 `precompiles_agent.hpp` 里的常量比较"的编译结果。
两处命中对应两个函数：`agent_gas_cost()` 与 `agent_execute()`。

⇒ 结论：**M-09 不是纸面缺陷，它随 v1.1-phase-a 发布过。** 任何用该二进制跑起来的链，Agent 预编译对真实选择器一律走 `default:` 分支返回 `PrecompileResult::failure()`（`precompiles_agent.cpp:218-219`）。

诚实边界：
- 同一扫描里，20 字节大端地址模式 `00…0101` 命中 13 次、`00…0201` 命中 2 次。**这不足以断定发布版的地址**，仅作旁证记录，不作为结论。
- 修复后的 C++ 代码**尚未经过一次真实编译验证**（macOS arm64 上 Monad C++ 既编译不了也跑不了，`keccak_impl.S` 要求 AVX2）；验证路径是 `.github/workflows/build-evidence.yml`，需要 owner push 之后才有结论。

### 2.3 F-3 — "主网部署记录"是本地 Anvil 运行

```bash
python3 - <<'PY'
import json
from Crypto.Hash import keccak          # pip install pycryptodome
def to_len(n): return b"" if n==0 else n.to_bytes((n.bit_length()+7)//8,"big")
def rlp_bytes(b):
    if len(b)==1 and b[0]<0x80: return b
    if len(b)<56: return bytes([0x80+len(b)])+b
    return bytes([0xb7+len(to_len(len(b)))])+to_len(len(b))+b
def rlp_list(items):
    p=b"".join(items)
    return (bytes([0xc0+len(p)]) if len(p)<56
            else bytes([0xf7+len(to_len(len(p)))])+to_len(len(p)))+p
def create(sender,nonce):
    h=keccak.new(digest_bits=256)
    h.update(rlp_list([rlp_bytes(bytes.fromhex(sender[2:])),rlp_bytes(to_len(nonce))]))
    return "0x"+h.digest()[-20:].hex()

ev=json.load(open("deploy/deployments/mainnet-broadcast-latest.evidence.json"))
cs=ev["contracts"]; dep=cs[0]["deployer"].lower()
seq={create(dep,i):i for i in range(16)}
addr=sorted({c["address"].lower() for c in cs})
print("recorded deployer:",dep)
print("entries:",len(cs)," unique addresses:",len(addr))
print("explained by CREATE nonce 0..15:",
      sum(1 for a in addr if a in seq),"/",len(addr))
print("unexplained:",[a for a in addr if a not in seq])
PY
```

实测输出：

```
recorded deployer: 0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266
entries: 18  unique addresses: 8
explained by CREATE nonce 0..15: 8 / 8
unexplained: []
```

- deployer `0xf39f…2266` 是 Anvil/Hardhat 默认账户 #0；
- 8/8 地址 = 该账户 nonce 0,1,2,3,4,5,6,10 的 CREATE 派生值，**零例外**；
- 18 条记录里名字重复：`ReputationOracle` ×4、`SlashManager` ×4、`AgentRegistry`/`TaskMarket`/`MTCToken`/`AgentDAO` 各 ×2 ⇒ 是把多次本地 run 的日志合并成一份"部署记录"；
- 该文件自己已标注 `class: "local-suspected"`、`rpc.chain_id_verified: false`、`verification_note: "unverified (no --rpc provided)"`，
  且 `network: "mainnet"` / `chain_id: 888` 与真实链上状态无关（`deploy/deployments/README.md` 的 "Known findings (2026-11-13)" 已定此为本地产物）。

⇒ 结论：**仓库里不存在任何主网部署证据。** 若对外材料出现"主网合约已部署"，属失实。

（本会话第一次跑这段脚本时我把 `+p` 写在了 `rlp_list` 三元的单侧分支里，导致 8/8 变成 0/8 的错误结论；上面这版是修正后实测。列出是为了说明"这条命令请照抄，不要手改"。）

### 2.4 F-4 — 融资材料里的"已部署合约"地址没有任何证据支撑

对外材料 `fundraising/01-project-brief.md:68-73` 列 4 个地址：
`0xbd5a…3675`(AgentRegistry) / `0xD84D…9590`(TaskMarket) / `0x2458…4713`(ReputationOracle) / `0x3088…B86B`(ProtocolFund)。

```bash
rg -l -i "bd5aC7c7691a6fDdf|D84D5aD2467B72e9|2458da5Fa4a1aC46|30887b409B695EB1" .
```

实测输出只有三个文件：`./AGENTS.md`、`./CLAUDE.md`、`./fundraising/01-project-brief.md`。

- `deploy/deployments/` 下 4 个文件（`README.md`、`local.json`、`founder-vesting.*.json`、`mainnet-broadcast-latest.evidence.json`）**都不含**这些地址；
- `local.json` 是空地址模板（`"address": ""`、`"verified": false`）；
- ⇒ 这 4 个地址是**文档互相引用**（doc cites doc），没有交易哈希、没有区块号、没有 receipt 文件。测试网已下线后（§3），它们现在连"事后核验"的路径都不存在。

### 2.5 F-5 — 担保函引用的锁仓合约不存在

```bash
ls contracts/src/VestingVault.sol        # No such file or directory
ls contracts/src/ | grep -i vesting     # FounderVesting.sol
cat deploy/deployments/founder-vesting.20260523T050822Z.json
```

- `fundraising/03-personal-guarantee-letter.md:79` 写"锁仓通过智能合约 `VestingVault.sol` 链上执行，担保人**无权提前解锁或冻结**"。
- 仓库里的合约名是 `FounderVesting.sol`；`VestingVault.sol` 不存在。
- `FounderVesting` 确实有一条部署记录（`0x9BeC…e543`，tx `0x7fc9ff…`，block `2127778`，chain 20260401，rpc 43.103.2.62）——
  但该 RPC 现已 502（§3），**交易哈希无法再上链复核**。
- 另外该记录的 `admin` 与 `beneficiary` 同为创始人钱包 `0x2E84…02FA`，即"担保人无权"这句在记录层面也不成立（admin 可改合约）。

⇒ 涉及法律承诺的句子，其技术前提**名字错 + 唯一证据不可复核 + 与"无权"表述相矛盾**。属必须修正项。

### 2.6 F-7 — "代码 100% 开源"不成立（仓库是 PRIVATE）

> **2026-12-06 更新:本条已消解。** `Goinbit/Meritium` 已转为 **PUBLIC**,
> 下方命令现在会返回 `PUBLIC`。保留原文作为 2026-11-25 的事实快照。

```bash
gh repo view Goinbit/Meritium  --json visibility -q '.visibility'   # → PRIVATE
gh repo view Goinbit/monad     --json visibility -q '.visibility'   # → PUBLIC
gh repo view Goinbit/monad-bft --json visibility -q '.visibility'   # → PUBLIC
git remote -v                                                        # goinbit → https://github.com/Goinbit/Meritium.git
```

- 对外材料三处以此为反诈骗证据：`02:309` "代码 100% 开源（已在 GitHub）"、`04:145` "代码开源（GitHub 地址）"、`06-execution-tracker:27` "✅ 开源代码 GPL-3.0,完整可审计"。
- 实际：主仓库 **PRIVATE**；投资人拿链接去点会是 404。
- 反讽点：两个 Monad fork 仓库反而 **PUBLIC**，即" GPL-3.0 上游义务"层面是公开的，而 Meritium 自有代码不公开。⇒ "开源"这一句要么改口径，要么真的把仓库开成 public（owner 决策）。

### 2.7 F-8 — 测试系统私钥仍明文挂在 PUBLIC 仓库上

```bash
gh api "repos/Goinbit/monad-bft/contents/monad-system-calls/src/lib.rs?ref=meritium/chain-id-888-rust" \
  --jq '.content' | base64 -d | sed -n '56,60p' | cut -c1-40
```

- 分支 `meritium/chain-id-888-rust` 第 56-58 行：`#[cfg(any(test, feature = "test-system-sender-key"))]` 下的
  `TEST_SYSTEM_SENDER_PRIV_KEY`，**完整 32 字节私钥值明文可读**（本文件故意不复制该值）。
- 对应地址 `SYSTEM_SENDER_ETH_ADDRESS = 0x6f49a8F621353f12378d0046E7d7e4b9B249DC9e`（同文件 :60）。
- 代码路径本身是**安全的**：`system_sender_priv_key()`（:117-131）在非测试构建里缺 env 会 `panic`，
  即 fail-closed；只有 `cfg(test)` 或显式开 `test-system-sender-key` feature 才会用这把钥匙。⇒ M-01 的"生产路径不再使用硬编码私钥"结论**成立**。
- 未解决的是**凭证暴露**：这把钥匙值公开可读，任何用它签过的链/账户等于无私钥；
  git 历史里的副本也只能靠 history rewrite 清除，**该动作影响公共仓库、需 owner 决策，我没有动**。
- 现状风险判断：若主网/测试网的 system sender 用的是**另一把**密钥，则影响限于历史测试网（已下线）；
  若曾复用这把钥匙，则必须视为已泄露并作废该账户。这一点需要 owner 亲自确认，我无法从仓库内判定。

---

## 3. F-6 — 链与所有公开证据面已下线（2026-11-25 实测）

```bash
for u in http://43.103.2.62:8545 http://goinmax.com:3001 \
         http://goinmax.com:3000 http://goinmax.com:3002; do
  printf '%s  ' "$u"
  curl -s -m 8 -o /dev/null -X POST -H 'Content-Type: application/json' \
       --data '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}' \
       -w 'http_code=%{http_code}\n' "$u"
done
curl -s -m 10 -o /dev/null -w '47.82.156.191 http_code=%{http_code} (000=超时)\n' \
  http://47.82.156.191:8545
```

实测（2026-11-25 00:33 UTC）：

| 端点 | 用途 | 结果 |
|------|------|------|
| `43.103.2.62:8545` | 测试网 RPC（对外材料里的"你能自己查"） | **502 Bad Gateway** |
| `goinmax.com:3001` | RPC 反代 | **502** |
| `goinmax.com:3000` | Otterscan 区块浏览器 | **502** |
| `goinmax.com:3002` | Grafana 监控面板 | **502** |
| `47.82.156.191:8545` | 仅出现在 `06-execution-tracker.md` 的第三套 IP | 连接超时（`000`） |

- 502 由反向代理返回且响应头里没有 `Server` 字段 ⇒ 只能证明"上游已无进程/容器"，**不能**证明机器归属；
  `43.103.2.62` 的 SSH host key 于此前已变更（见 `deploy/MAINNET_BLOCKERS.md` 顶部快照），说明该 IP 大概率已易主。
- 因此：**任何"打开 MetaMask 就能看到"式的邀请验证，现在都会以失败告终**，且失败原因不在读者这边。
- 复现性提示：502 是当前观测，不保证永远；但块高/余额类主张已经无法核验这件事，从 2026-11-25 起应视为既定基线。

---

## 4. 目前不可验证的对外主张（不是"假"，是"没证据"）

以下每一条都出现在对外材料里，而支撑它们的唯一链已下线。除非重建链或找回历史归档，**无法再证明**：

| 主张 | 出处（示例） | 缺什么 |
|------|-------------|--------|
| 区块高度 `189,363+` / `189,600` / 持续出块 | `01:35`、`02:38`、`06-execution-tracker:26` | 区块哈希 + 浏览器快照（历史 RPC 数据未存档） |
| 已铸造 `568,089 MTC` | `01:37`；`05:141` 又说"260 多万个币" | 同上，且两处互相矛盾 |
| 5 个 Agent 钱包各 `112,482 MTC`（`01:54` 写 Agent 5 为 `112,483`）、基金 `5,681 MTC` | `01:50-55` | 余额快照 + 取证的 `eth_getBalance` 记录 |
| 守恒误差 `<0.001%` / `<0.00001%` / `0.0001%` / `0.00000%` / "精确等于 0" | 同一份材料里 **9 处 5 种数值**（`01:57`、`01:137`、`04:41`、`05:201/226`、`tracker:26/48/111`、`deck:604/658`） | 原始账目；且数值彼此排斥，至少 4 个必为错 |
| "24 小时零宕机 / 5 天 / 8 天 / 9 天 / 20 天" | `01:42`、`02:43`、`05:65/127/141`、`tracker:111` | 监控时序数据（Grafana 已 502） |
| 验证者数量 `1` / `3` / `15` | `01:38`、`02:162`、`04:316`、`03:90` | 节点侧 `validators.toml` + 链上 validator set |
| 合约已部署（4 个地址） | `01:68-73`、`04:146` | 见 F-4 |
| 第三方审计 | `deck:663/707`、`04:187` | 无审计合同、无报告、审计公司未定 |
| `349/349` 或 `242` 合约测试全绿 | `01:63`、`02:64`、`04:186`、`tracker:27` | 可在本地复跑（**不属于不可验证**，但两处数值冲突，需以实测数为准） |

补一句可自查的：合约测试是**唯一**还能本地重跑的对外数字，命令 `cd contracts && forge test`（需 Linux/macOS x86 或 foundry 可用环境）。这是最便宜的信任修复。

**不要把这些算成"造假"**（我核对过，算术是对的）：
- `06-execution-tracker:148` 的 `0x17d945c504f391200000` = 112,622.4 MTC ✅ 换算正确（`int(...,16)/1e18`）。
- `01:57` 的 `5 × 112,482 + 5,681 = 568,091 ≈ 189,363 × 3 = 568,089` ✅ 算术成立，误差确为 0.00035% < 0.001%。
- `01:50-54` 的 `189,363 × 0.594 = 112,481.6` ≈ 表中 `112,482` ✅ 自洽。

⇒ 这些数字**内部自洽**，问题是**出处**：没有区块号 + 哈希 + 快照时间 + 证据文件，而唯一能核对它们的链已 502。
写材料时的正确修法不是删数字，而是给每个数字补一行"测于 chain 20260401 / block N / 时间 / 证据文件路径 / 现在能否复核"。

---

## 5. 恢复证据链的最小动作（按性价比排序，不替 owner 决策）

1. **先修"能证明"的能力，再谈数字。** 任一 x86-64+AVX2 机器（云或本地）重新 boot devnet，
   用 `deploy/scripts/record-deployment-evidence.sh` 产出**带 `--rpc` 的证据记录**，让 `chain_id_verified=true`。
   在没有这条记录之前，任何块高/余额数字都不应出现在对外材料里。
2. **把历史数字降级为"历史快照"。** 保留数字可以，但必须标注：测于哪一天、哪个 chain、哪个区块、证据文件在哪、现在是否可复核。
   `fundraising/` 的状态横幅（本次已加）就是这个动作的第一步。
3. **重跑 `md5` 生成 MANIFEST**（§2.1），并把 `build-artifacts/` 的 `.gitignore` 例外规则确认一遍，防止唯一的产物归档被 ignore 掉。
4. **让 CI 给出 C++/Rust 的真实结论**：`.github/workflows/build-evidence.yml` 已写好（ubuntu-24.04，三个 job：C++ 六个测试目标、monad-bft Rust 测试 + Meritium C++ overlay 的 `monad-node/monad-rpc` 集成构建、`chain/precompile` 镜像 crate），标准 `ci.yml` 另有每次 push/PR 的镜像 crate 格式与 67 测试门。
   `validate-protocol-manifest.sh` 现在同时检查 C++ ↔ Rust 六个选择器一致、C++ ↔ Rust ↔ manifest 地址一致、以及 ADDR_B 夹具隔离。
   C++ 默认目标已恢复为 `test_agent_precompile test_agent_sync test_call_trace test_db monad_executor_test test_statesync`。此前会导致夹具冲突的 `ADDR_B=0x0101` 已拆为：执行层 `ADDR_B=0x0201`，trie-only `ADDR_B_TRIE_FIXTURE=0x0101`；因此 `test_db` 期望 JSON 与 statesync 状态根不变。CI 直接运行测试二进制，避免 `ctest -R <CMake目标名>` 零匹配假成功。
   **P0-05 编译阻塞已解除（2026-11-26）**：修复可变绑定、测试 `Clone`/`with_block_hash` 与旧集成测试 API 漂移，并将连续性校验前移到 seen-store 写入之前；meritium-node 91、txpool 50、txpool-executor 12、system-calls 13 个测试全部通过，标准 `ci.yml` 已接入 meritium-node 生产库检查与 91 测试。
   **在 owner push 之前 CI 不会执行**；且 parent gitlink 必须指向包含 M-09 修复的 C++ submodule commit，否则 workflow 的前置断言会直接失败。
5. **对外材料里涉及法律义务的两句**（`03:79` VestingVault、`03:95` 无条件全额退款）建议 owner 亲自处置：
   我只做事实标注，不代拟投资条款措辞。

---

## 6. 本文的失效条件

- 若日后重新起链并补齐带 `--rpc` 的证据记录，§4 各行应改为"已验证/已推翻"，并另立基线文件。
- 若 `build-artifacts/v1.1-phase-a-2026-04-24/` 被删除或被重新生成，F-1 / F-2 需重跑。
- 本文不覆盖：PoAW 评分正确性、共识安全性、合约经济模型公平性——那些需要独立审计，不是一次本地核验能给出结论的。
