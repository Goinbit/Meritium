# Runtime Evidence Index — what an auditor can reproduce

**目的:** 给审计公司一份「运行证据清单」。每条声明都对应一个 GitHub Actions
run id 或一条任何人可执行的命令;不能复核的数字不列在此。审计方无需信任仓库
作者,只需按命令重跑或下载 artifact。

**最后更新:** 2026-12-11

---

## 1. 环境

所有运行证据来自 GitHub Actions `ubuntu-24.04`(原生 x86-64 + AVX2),因为
C++ 执行引擎的 `keccak_impl.S` 要求 AVX2,Apple Silicon 不能编译/运行。
工作流按 commit SHA checkout 两个子模块:

```bash
gh run list -R Goinbit/Meritium --workflow build-evidence.yml --limit 5
gh run list -R Goinbit/Meritium --workflow devnet-smoke.yml   --limit 10
gh run view  <id> -R Goinbit/Meritium --log
gh run download <id> -R Goinbit/Meritium -n devnet-smoke-logs
```

源码锚点见 [`docs/STATUS.md`](../../docs/STATUS.md)(父仓库 HEAD 以
`git rev-parse HEAD` 为准);`monad-fork/monad` 在 `meritium/main`,
`monad-fork/monad-bft` 在 `meritium/chain-id-888-rust`,两者的 commit 由
父仓库 gitlink 固定并在每个 run 的 checkout 日志中可见。

## 2. 构建证据

| Run | 覆盖 | 结论 |
|---|---|---|
| [`48295088926`](https://github.com/Goinbit/Meritium/actions/runs/48295088926) | 4 个 job:`monad` release + M-09 选择器门、C++ 6 个测试二进制、`monad-node`/`monad-rpc` 集成构建、chain/precompile 镜像 crate | 4/4 success。唯一真正编译节点二进制的 CI 路径 |
| [`48279604770`](https://github.com/Goinbit/Meritium/actions/runs/48279604770) | 同一组 job,在 C4 接线 commit `e888f63` 上 | 4/4 success |
| [`47249584006`](https://github.com/Goinbit/Meritium/actions/runs/47249584006) | M-09 修复后的 C++ 单测(`test_agent_precompile` / `test_agent_sync` / `test_call_trace` / `test_db` / `monad_executor_test` / `test_statesync`)与 67 个 Rust 镜像测试 | success |

>  macOS 本地不能替代这些 job:Linux-only 的 `mpscbuf` / `monoio` / `monad-dataplane`,以及 AVX2 汇编。

## 3. 链上运行证据

| Run | 覆盖 | 关键输出 |
|---|---|---|
| [`47619359865`](https://github.com/Goinbit/Meritium/actions/runs/47619359865) | 首次成功出块 | 44 块,`132 MTC = 3 × 44` |
| [`48283749210`](https://github.com/Goinbit/Meritium/actions/runs/48283749210) | C4 接线后重跑 | 47 块,`141 MTC = 3 × 47` |
| [`48295003630`](https://github.com/Goinbit/Meritium/actions/runs/48295003630) | 三次 epoch 边界(devnet 专属 chain id 20260402 + 64 块 override) | 边界块 63/127/191,3 次验证者集读取,块高 195 时 `585 = 3 × 195`,3/3 进程存活 |
| [`48464997128`](https://github.com/Goinbit/Meritium/actions/runs/48464997128) | 真部署 `ValidatorRegistry`,注册 33 字节 secp 公钥的验证者,带注册表地址重启节点,跨边界 | 边界块 319 `valset sourced from C4 oracle (option B)`、`valset_len=1`;块高 335 时 `1005 = 3 × 335` |
| [`48837588926`](https://github.com/Goinbit/Meritium/actions/runs/48837588926) | 上述全部 + `0x0101` EVM 端到端 | 六个真实选择器经 RPC 返回精确零字;M-09 假选择器 `execution reverted`;其余步骤仍全绿 |
| [`48907748916`](https://github.com/Goinbit/Meritium/actions/runs/48907748916) | 上述全部 + 0x1004 注册写入→读取往返 | 注册后 `verifyAgent` / `isRegistered` / `getAgentTier` 均为 `0x01`,未注册对照仍为零字;同一运行排放 `588 = 3×196`、注册表边界 `1005 = 3×335` |
| [`48913647594`](https://github.com/Goinbit/Meritium/actions/runs/48913647594) | 上述全部 + 重启后持久化 | 注册表步骤重启节点/引擎后再次查询,三项仍为 `0x01`,证明 `warm_from_triedb` 恢复了已持久化的 AgentStateTable |

完整原始输出与失败分析:

- [`docs/evidence/2026-12-06-devnet-boot.md`](../../docs/evidence/2026-12-06-devnet-boot.md)
- [`docs/evidence/2026-12-09-c4-wiring.md`](../../docs/evidence/2026-12-09-c4-wiring.md)
- [`docs/evidence/2026-12-10-epoch-boundary.md`](../../docs/evidence/2026-12-10-epoch-boundary.md)
- [`docs/evidence/2026-12-11-agent-precompile.md`](../../docs/evidence/2026-12-11-agent-precompile.md)
- [`docs/evidence/2026-12-12-agent-registration-e2e.md`](../../docs/evidence/2026-12-12-agent-registration-e2e.md)

## 4. 本地零构建门禁

一条命令跑完全部本地检查(缺工具链会显式 SKIP,不会静默通过):

```bash
./deploy/scripts/verify-all.sh            # 16 步全绿(offline gates + Rust + Solidity)
./deploy/scripts/verify-all.sh --quick    # 只跑 offline gates
```

单独执行也可以在仓库根目录逐个跑:

```bash
./deploy/scripts/check-mainnet-blockers.sh            # 65 PASS / 0 FAIL
./deploy/scripts/check-reward-schedule-consistency.sh # 23 checks / 0 problems
./deploy/scripts/check-devnet-chain-config.sh         # 10 PASS / 0 FAIL
./deploy/scripts/check-no-keystores.sh                # PASS(path + JSON shape)
./deploy/scripts/sync-b1-mirror.sh                    # 13 files / 0 drift
./deploy/scripts/validate-protocol-manifest.sh        # 跨语言地址/选择器绑定
./deploy/scripts/check-key-isolation-readiness.sh     # 本地 4 PASS / 2 WARN;远端未验证
./deploy/scripts/check-agent-registry-layout.sh       # 10 PASS / 0 FAIL(需 forge)
cd contracts && forge test                            # 376 passed / 0 failed
cd chain/meritium-node && cargo test --lib --tests     # 125 passed / 0 failed
cd monad-fork/monad-bft && cargo test -p monad-system-calls --lib  # 29 passed / 0 failed
```

这些门禁覆盖:主网/测试网 `epoch_length` 无 `1_000_000` workaround、系统发送者
fail-closed、无生产私钥入库、六处链 id 一致、C4 的 33 字节 secp 公钥解码、
奖励方程在 Rust/C++/测试三份副本中一致、B1 镜像与子模块字节一致。

## 5. 审计方需要知道的能力边界

以下事项**没有**运行证据,不要把它们当成已验证事实:

1. **公网主网**不存在(chain id 888 只有 genesis/脚本);2026-04 测试网已退役,其块高/余额不可复核。
2. **多验证者 BFT 与故障节点**未在这些 run 中覆盖;devnet 只有一个验证者,epoch 边界两侧的验证者集都是同一条目。
3. **AgentRegistry.sol 的 live storage oracle** 尚未接入:解码器已按真实 layout 修正并有单测(run 见 `docs/evidence/2026-12-12-agent-registration-e2e.md`),但 bundle 仍用静态 fixture;主网必须保持 `registrations_enabled=false`(M-13)。
4. **slash / exit-notice 过滤**未跑过。
5. **H-02 物理隔离**未验证:远端检查需要显式 `TARGET_HOSTS`,硬件/KMS 分离未做。
6. **第三方审计尚未签约**;本包是自查 + 可复现证据,不是外部审计结论。

## 6. 建议审计方优先复核的路径

1. `chain/meritium-node/src/validator_registry.rs`——裸 Solidity storage 解码 slot/offset/动态 bytes/位打包,以及 `Send + Sync` marker 的放置理由。
2. `monad-fork/monad-bft/monad-node/src/meritium_valset.rs` + `monad-triedb-utils/src/lib.rs::read_valset_at_block`——oracle → FFI → `validators.toml` 三级回退,空集/零质押过滤,以及 mainnet fail-closed。
3. `monad-fork/monad/category/execution/monad/validate_monad_block.cpp`——每块 3 MTC 相等校验、99:1 协议费、多笔 reward 累计上限。
4. `monad-fork/monad/category/execution/ethereum/precompiles_agent.cpp`——六个函数/选择器、ABI 编解码、块作用域 `AgentStateTable`;以及 `monad-fork/monad/category/execution/monad/execute_system_transaction.cpp:65-92` 的 0x1004 解析偏移(tier 在 byte 99、reputation 在 130..132)。
5. `monad-fork/monad-bft/monad-system-calls/src/agent_registration_contract.rs` + `lib.rs`——Rust 侧 0x1004 生产者与验证者 expected-list 的位置一致性(逐位比较,顺序错即失 quorum)。
6. `chain/meritium-node/src/agent_registration_oracle.rs`——slot 常量与 `AgentInfo` 解码已按真实 layout 修正并有单测,但尚未接入 bundle、未做真链 E2E(M-13)。
7. `deploy/scripts/devnet.sh` / `devnet-registry.sh` / `devnet-agent-precompile.sh`——证据脚本本身是否可能在错误情况下报绿。
