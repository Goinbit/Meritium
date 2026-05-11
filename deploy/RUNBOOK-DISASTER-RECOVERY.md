# Meritium 灾难恢复 Runbook

**最后更新:** 2026-05-11
**适用范围:** 主网 + 测试网
**配套文档:** `RUNBOOK-NEW-VALIDATOR.md` (register/exit lifecycle), `AUDIT-FIRM-PACKAGE/01-CONTRACTS-SELF-REVIEW.md`

---

## 0. 何时翻开本文档?

- 🚨 节点服务器整体挂(43 / 47 / 任何 validator down)
- 🚨 链 stall(`eth_blockNumber` 多次返回相同值)
- 🚨 BFT panic 循环重启
- 🚨 triedb / ledger / forkpoint 文件损坏
- 🚨 误操作(`rm -rf`、误 reset、误 redeploy 合约)
- 🚨 主网级别 fork(2 个 validator 的 view 不一致)
- 🚨 多签私钥丢失 / 被盗
- 🚨 安全事件(可疑 tx / 资金被转移)

---

## 1. 黄金法则(冷静期 5 分钟)

**在任何 destructive 操作前:**

1. **截图当前 RPC `eth_blockNumber`** — 后续 forensic 用
2. **`systemctl status meritium*`** — 别 stop / restart 任何 service 直到搞清楚状况
3. **`journalctl -u meritium.service --since "30 minutes ago" > /tmp/forensic.log`** — 抓 crash 上下文
4. **`pgrep -af monad`** — 哪些进程还在
5. **`df -h /` + `free -m`** — 资源压力?
6. **看 Grafana 47.82.156.191:3002** — 上次出块时刻

**只有理解了状况后,才能执行恢复。**

---

## 2. 场景 A:43 服务器整体挂(主验证者宕机)

### 2.1 症状
- ssh `root@43.103.2.62` 不通
- 公网 RPC `http://43.103.2.62:8545` 超时
- Grafana 显示 last block 时间戳 > 5 分钟前
- 47 RPC mirror (`http://47.82.156.191:8545`) 仍可查历史 — 但 frozen at last snapshot block

### 2.2 立即响应(0-30 分钟)

**Step 1: 确认是真挂还是临时网络抖动**

```bash
# 从多个公网地点 ping 43
ping 43.103.2.62
# 如果 5 次都 timeout → 真挂

# 检查阿里云 console / 服务商 dashboard
# https://ecs.console.aliyun.com → 查 43.103.2.62 VM 状态
```

**Step 2: 尝试 console 救援(如阿里云 VNC)**

如果 VM 在但 SSH 死:
- 阿里云 console → VNC 进 43
- `df -h` 查是否磁盘满
- `free -m` 查是否 OOM
- 如果是 OOM → `oom-killer` 杀了 monad → 重启 service

**Step 3: 如果 VM 完全 dead**

激活 47 failover(详见场景 D)。

### 2.3 短期(30 分钟 - 24 小时)

- 联系 IDC / 云服务商,要 ETA + 数据恢复保证
- 把对外通告改成"维护中"(Grafana 公开 dashboard 加 banner)
- 让所有依赖 Meritium 的 dApp 暂停服务

### 2.4 长期(24+ 小时)

- 主网:激活 multi-validator (V2/V3/... 都已 register 的话) — chain 持续推进
- 单 validator 测试网:接受 chain stall,等服务器恢复
- 写事故报告(`incidents/YYYY-MM-DD-43-outage.md`)

---

## 3. 场景 B:triedb 损坏

### 3.1 症状
- 启动后 C++ exec.log 报 `Storage pool source ... was initialised with a configuration different`
- 或 `MONAD_ABORT called` + `Mismatching storage pool`
- 或 `pre-state verification failed: block N` (state root 不匹配 ledger)

### 3.2 恢复路径

**3.2.1 优先:从最近 weekly snapshot 恢复**

```bash
ssh root@43.103.2.62

# 找最新的 weekly snapshot
ls -la /root/snapshots/meritium-*.tar.zst | tail -3

# 停 service
systemctl stop meritium.service
sleep 5

# 备份当前损坏的 triedb(forensic 用,30 天后可删)
mv /root/devnet/validator-1/triedb /root/devnet/validator-1/triedb.broken-$(date +%Y%m%d)

# 重新创建 + 恢复
mkdir -p /root/devnet/validator-1/triedb
truncate -s 600G /root/devnet/validator-1/triedb/test.db
/root/Meritium/monad-fork/monad/build/category/mpt/monad-mpt \
    --storage /root/devnet/validator-1/triedb/test.db \
    --restore /root/snapshots/meritium-blkXXX-YYYYMMDD-HHMM.tar.zst \
    --root-offsets-chunk-count=2 \
    --yes
# 5-15 秒后完成

# 恢复 forkpoint pristine (BFT 从 round 0 重新启动,通过 blocksync 追)
cp /root/genesis-forkpoint-pristine.toml /root/devnet/validator-1/config/forkpoint.genesis.toml

# 启动
PRESERVE_FORKPOINT=0 systemctl start meritium.service
# 注意 PRESERVE_FORKPOINT=0,因为我们刚做了 restore,要从 pristine 起

# 监控
journalctl -u meritium.service -f
# 等 "still syncing... db_status: Waiting" 转 "committed block"
```

**3.2.2 如果 weekly snapshot 也坏 / 太旧**

- 协调其他 validator(主网时有 N 个)拉一份 fresh `monad-mpt --archive` 输出
- 或 BFT statesync 重新同步(慢,但能用)

---

## 4. 场景 C:链 stall (BFT round 卡住,不产 block)

### 4.1 症状
- `eth_blockNumber` 多次返回相同值
- node.log: `"next valset not ready, sleeping"` 反复
- node.log: `"no eth_header found, can't propose"` + TimeoutCertificate
- 但 procs 都活着

### 4.2 诊断

```bash
# 查 BFT 卡在哪个 round
ssh root@43.103.2.62 'tail -50 /root/devnet/validator-1/node.log | grep -E "round|propose|TimeoutCertificate"'

# 查 C++ 是否在执行 block(triedb mtime 更新?)
ssh root@43.103.2.62 'stat /root/devnet/validator-1/triedb/test.db'

# 查 valset
ssh root@43.103.2.62 'cat /root/devnet/validator-1/config/validators.toml'
cast call $VALIDATOR_REGISTRY "snapshot()((bytes32[],bytes[],uint128[],string[]))" --rpc-url http://...
```

### 4.3 常见原因 + 修复

**4.3.1 valset mismatch**

如果 validators.toml [43, 47] 但 47 离线 → BFT 永远等不到 2/3 quorum。
修复:用 `requestExit()` 把离线 validator 排除(详见 RUNBOOK-NEW-VALIDATOR §第二部分)。

**4.3.2 forkpoint 污染**

```bash
ssh root@43.103.2.62 '
systemctl stop meritium.service
sleep 5
cp /root/genesis-forkpoint-pristine.toml /root/devnet/validator-1/config/forkpoint.genesis.toml
PRESERVE_FORKPOINT=0 systemctl start meritium.service
'
```

**4.3.3 C++ 拒绝某个 block(snapshot tx 等)**

```bash
# 看 exec.log 错误
ssh root@43.103.2.62 'tail -20 /root/devnet/validator-1/exec.log'

# 如果是 "Called snapshot twice in epoch" 类型 → 应该今天 idempotent patch 已 handle
# 如果不是 → 这是 mainnet-level bug,**立即** stop service + 拉 Telegram 群讨论
```

---

## 5. 场景 D:43 死,47 failover 接管

### 5.1 前置条件
- 47 上已部署 staged validator-standby(见 CLAUDE.md "47 热备升级")
- 47 binary 跟 43 同 commit
- 43 的密钥安全(不用 47 复制 43 keys)

### 5.2 执行(EXECUTE=1 真跑)

```bash
ssh root@47.82.156.191

# Step 1: dry-run pre-flight 检查
/root/promote-to-validator.sh

# 检查输出:
# - 43 RPC 不可达 (split-brain check 反向)
# - 47 ledger / triedb 完整性
# - validator-standby/ 配置可读
# - meritium-rpc.service 可停

# Step 2: 真跑
EXECUTE=1 /root/promote-to-validator.sh
# 这会:
# 1. systemctl stop meritium-rpc
# 2. cp -a /root/devnet/validator-1/data → validator-standby/data
# 3. cp -a /root/devnet/validator-1/triedb → validator-standby/triedb (如 needed)
# 4. systemctl start meritium-validator
# 5. 等出块确认

# Step 3: 验证链推进
sleep 30
curl -s -X POST -H 'Content-Type: application/json' \
    --data '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}' \
    http://localhost:8545
# 应该看到块号在增长

# Step 4: 切 systemd 让 meritium-validator 成为默认
EXECUTE=1 /root/promote-to-validator.sh --switch-systemd
```

### 5.3 后续
- 公告对外 RPC 从 43 切到 47(`http://47.82.156.191:8545`)
- 等 43 服务器修好后,把 43 重置为 RPC mirror(类似 47 之前角色)

详见 `/root/RUNBOOK-failover.md` (在 47 上)。

---

## 6. 场景 E:Fork 出现(2 个 validator view 不一致)

### 6.1 症状
- 主网两个 validator 报不同 `latest` block hash
- 部分 explorer 显示 chain A,部分显示 chain B
- BFT 进入 view-change 风暴

### 6.2 立即响应(15 分钟内)

**这是 critical 安全事件。**

1. **不要 panic restart 任何节点**(可能加深 fork)
2. **截图所有 validator 的 block_hash + epoch + round**:
   ```bash
   for v in validator-1 validator-2 validator-3; do
       echo === $v ===
       curl http://$v_ip:8545 ... eth_getBlockByNumber latest
   done > /tmp/fork-forensic.log
   ```
3. **通知所有 validator 运营者**(Telegram 群,SMS,电话)
4. **暂停所有 dApp / bridge / exchange 接入**

### 6.3 诊断

- 哪个 validator 在哪个 branch?
- Branch 分叉点的 block_num + tx 内容?
- 是 software bug(BFT 漏洞)还是 hardware issue(某 validator 内存损坏)还是 attack?

### 6.4 恢复

如果是孤立 branch(只有 1 个 validator 偏离):
- 把 outlier validator 视为 byzantine,从 active set 移除 (`requestExit` + 紧急 epoch advance)
- 其他 validator 继续主 branch

如果是 2-2 split:
- **协调多签紧急 stop 所有 validator**
- Forensic 分析根因
- 投票决定 canonical chain
- 重启时强制所有 validator 用同 forkpoint

---

## 7. 场景 F:多签私钥丢失 / 被盗

### 7.1 ProtocolFund 单 member key 丢失
- 仍可 2/3 quorum,正常 propose / execute
- **立即**:剩余 2 member 通过提案给 ProtocolFund 转空(转给新的临时多签合约)
- 部署 ProtocolFund V2 with 新 3 members
- 投票把 V1 → V2 迁移

### 7.2 ProtocolFund 2 member key 丢失
- 链上资金永久卡死(无法 2/3 quorum)
- ProtocolFund.sol immutable members → **彻底 no recovery**
- 这就是为什么 `01-CONTRACTS-SELF-REVIEW.md PF-H-02` 建议加 emergency mechanism

### 7.3 Validator operator wallet 私钥被盗

```bash
# 立即(秒级):
# Attacker 可以 requestExit() + claimExit() 偷你的 15K MTC stake
# 但 claimExit 需要 EXIT_NOTICE_EPOCHS=2 ≈ 13 小时 mainnet 等待
# → 这 13 小时是黄金窗口

# 操作:
# 你(没被偷的某 wallet) → 紧急通知 SlashManager:
#   slashManager.slashOperator(stolen_operator, full_stake, "key-compromised")
# → stake 被 burn 到 0xdEaD,贼拿不到
# → operator 自动 unregister
```

如果 SlashManager 没部署或没紧急 slash 路径 — `01-CONTRACTS-SELF-REVIEW.md` 建议补这个。

### 7.4 Agent operator wallet 私钥被盗

类似 7.3,但需要 SlashManager.unregister(agentId)。

---

## 8. 场景 G:误操作 / 部署回滚

### 8.1 误删 triedb
→ 见场景 B,从 snapshot 恢复。

### 8.2 误部署 buggy 合约 V2 覆盖 V1
→ Solidity 合约部署后地址固定,**无法回滚**。
- 如果是 `ValidatorRegistry`:**主网级灾难**。需要重新部署 V3 + 协调所有 validator 重新 register
- 如果是 `AgentRegistry`:中等。所有 Agent 重新 register
- 如果是 `ProtocolFund`:小。Fund 还在 V1 合约 — V2 部署不影响 V1 余额

### 8.3 误推 buggy binary
```bash
# 立即回滚 binary
ssh root@43.103.2.62 '
systemctl stop meritium.service
mv /root/Meritium/monad-fork/monad-bft/target/release/monad-node \
   /root/Meritium/monad-fork/monad-bft/target/release/monad-node.bad
cp /root/binary-backups/monad-node.last-known-good \
   /root/Meritium/monad-fork/monad-bft/target/release/monad-node
PRESERVE_FORKPOINT=1 systemctl start meritium.service
'
```

**前提:你已经维护了 binary backup**(`/root/binary-backups/` 每周备份)。

---

## 9. Post-Incident 流程

事件解决后,**24 小时内**完成:

1. **事故报告**(`incidents/YYYY-MM-DD-incident-name.md`)
   - 时间线(timestamps)
   - 根因分析(5-why)
   - 影响范围 + 数据丢失评估
   - 恢复步骤(每一步都记录)
   - 经验教训
2. **更新本 runbook** — 新场景加进来
3. **代码 / 配置修复** + commit (引用 incident 报告)
4. **测试网验证修复**
5. **如果是 critical bug → 优先级提到 audit Phase A 范围**

---

## 10. 备份策略 checklist

### 主网

| 备份对象 | 频率 | 保留 | 位置 |
|---------|------|------|------|
| triedb snapshot | weekly cron Sun 03:00 UTC | 4 周 | `/root/snapshots/` 主机 + 47 mirror |
| ledger headers/bodies | daily cron | 30 天 | 主机 + 异地(47 / S3) |
| forkpoint (pristine) | 一次性,never overwrite | 永久 | `/root/genesis-forkpoint-pristine.toml` + git |
| node.toml / validators.toml | 每次改动 git commit | 永久 | `deploy/` + git |
| BLS/secp keystore | 一次性 | 永久 | HSM + 离线 USB + 加密云盘 |
| ProtocolFund 多签 keys | 一次性 | 永久 | 3 个 member 各自 HSM,**不复制** |
| 创世配置 + 合约部署地址 | 一次性 | 永久 | git + 阿里云 OSS + IPFS |

### 测试网

简化版,daily snapshot 即可。

---

## 11. 监控 + 告警(预防胜于恢复)

参见 `deploy/grafana/` 和 `deploy/prometheus-rules/meritium-alerts.yml`。

关键 alert(触发立即翻本 runbook):

- `BlockProductionStalled`: 30 秒无新块
- `ValidatorCountDropped`: active validator 数下降
- `TriedbWriteFailed`: C++ exec.log 报错
- `DiskUsageHigh`: > 85%
- `MemoryUsageHigh`: > 90%
- `MultiSigUnusualActivity`: ProtocolFund propose 频率异常

---

## 12. 引用

- `RUNBOOK-NEW-VALIDATOR.md` — 加入 / 退出流程
- `47 RUNBOOK-failover.md` — 47 接管 43 的详细脚本(`/root/RUNBOOK-failover.md` on 47)
- `AUDIT-FIRM-PACKAGE/01-CONTRACTS-SELF-REVIEW.md` — 已知合约风险
- `CLAUDE.md` 章节"47 Co-Validator 迁移尝试" — failover 实测教训
- `CLAUDE.md` 章节"Phase A 上链 + 单节点精简 + 运维硬化" — 日常运维基线
- Grafana: http://47.82.156.191:3002 (admin / 见 ops vault)
- Otterscan: http://47.82.156.191:3000
