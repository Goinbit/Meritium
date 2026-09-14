# M-02 VRF Placeholder → schnorrkel 迁移设计

> 用 audited 密码学库替代 hand-rolled VRF placeholder
>
> 版本 1.0 · 2026-05-08
> 状态: 调研完成 · 待实施

---

## 1. 当前状态(placeholder)

**位置**: `chain/poaw-engine/src/vrf.rs`(672 行 hand-rolled)

**API surface**:
```rust
pub struct VRFEngine { secret_key: [u8; 32] }
impl VRFEngine {
    pub fn new(secret_key: [u8; 32]) -> Result<Self, VRFError>;
    pub fn public_key(&self) -> [u8; 32];
    pub fn generate(&self, input: &[u8]) -> Result<VRFProof, VRFError>;
    pub fn verify(&self, proof: &VRFProof, input: &[u8], pubkey: &[u8; 32]) -> Result<(), VRFError>;
}

pub struct VRFProof {
    pub gamma: [u8; 32],
    pub challenge: [u8; 32],
    pub nonce: [u8; 32],
    pub output: [u8; 32],
}

pub fn should_audit(proof: &VRFProof, threshold: f64) -> bool;
pub fn select_verifiers(seed: u64, candidates: &[Address], n: usize) -> Vec<Address>;
```

**自我承认非标准** — 文件内 2 处显式注释:

```rust
// vrf.rs:283
// 反推 nonce 并复算 challenge。这不是标准 Schnorr,是 placeholder VRF 的
// 内部一致性修复 ...

// vrf.rs:348
// ⚠️ 这不是标准 Schnorr 证明,只是 placeholder VRF 的内部一致性修复。
```

**问题**:
- 无外部审计 → 主网经济安全性零保证
- "challenge" 用 SHA256 哈希而非真 Schnorr DLog 证明
- 攻击者可能找到不需要私钥就能伪造 valid proof 的路径
- 用于"随机抽查 3% Agent" → 攻击者可挑选自己 Agent 不被抽中
- 用于"验证者选择" → 操控选择能让坏 validator 总被选中

**主网阻塞性**: 高 — 经济模型核心依赖随机性,placeholder 不可上主网。

---

## 2. 选型 — schnorrkel

**库**: [`schnorrkel` v0.11.x](https://crates.io/crates/schnorrkel)

**优势**:
- ✅ Polkadot / Substrate 在用(主网级使用 5+ 年,billions of $ TVL)
- ✅ 实现 IETF 标准化 RFC 9381 VRF(Verifiable Random Functions)
- ✅ 基于 Ristretto25519(Curve25519 的 prime-order subgroup)
- ✅ 通过 dalek-cryptography 生态审计
- ✅ Const-time impl(防 timing attack)
- ✅ MIT 许可,GPL-3.0 兼容(reverse compat)

**vs 其它候选**:

| 候选 | 优 | 劣 |
|------|----|----|
| `schnorrkel` | Polkadot 实战 + RFC 9381 + Ristretto | (无明显劣) |
| `ecvrf` (RFC 9381 Curve25519) | 标准化更早 | 维护频率低 |
| `cl-eddsa-vrf` | 简单 | EdDSA 不是 VRF 标准 |
| 自己继续 hand-roll | 可控 | **审计成本 ≥ 用现成库** |

**选 schnorrkel** — 跟 Substrate 生态共审计,主网信任度直接转移。

---

## 3. API 映射

| 当前 placeholder API | schnorrkel 等价 | 备注 |
|----------------------|-----------------|------|
| `VRFEngine::new(sk)` | `Keypair::from_bytes(...)` | sk 长度可能换(32→64),需要 migration |
| `engine.public_key()` | `kp.public.to_bytes()` | 32 → 32 ✓ |
| `engine.generate(input)` | `kp.vrf_sign(transcript)` → `(VRFInOut, VRFProof)` | 输出格式不同 |
| `engine.verify(proof, input, pk)` | `pk.vrf_verify(transcript, &out, &proof)` | 接口对齐 |
| `should_audit(proof, threshold)` | `out.make_bytes::<[u8; 32]>(b"audit")` 后做阈值比较 | bookkeeping 层不变 |
| `select_verifiers(seed, ...)` | 用 vrf_output 当 seed,Fisher-Yates shuffle | 跟 schnorrkel 无关 |

---

## 4. 迁移影响范围

**主代码**(7 个文件需要改):
- `chain/poaw-engine/src/vrf.rs` — 整个文件重写,672 → ~250 行(schnorrkel 帮我们省了一大半)
- `chain/poaw-engine/Cargo.toml` — 加 `schnorrkel = "0.11"` 依赖
- `chain/poaw-engine/src/lib.rs` — `pub use vrf::{VRFEngine, VRFProof, VRFError}` 不变
- `chain/poaw-engine/src/scoring.rs` — 检查 VRF 用法是否依赖具体 byte layout
- `chain/poaw-engine/src/heartbeat.rs` — VRF 用于挑战,需 transcript 适配
- `chain/poaw-engine/src/integration.rs` — 端到端测试更新
- `chain/poaw-engine/src/types.rs` — 如果 VRFProof 字段名变化,types.rs 同步

**测试**:
- `chain/poaw-engine/tests/vrf_test.rs`(新建,跑 schnorrkel 的 known-answer test vectors)
- 现有 vrf 单元测试需要更新 fixture(因为 byte layout 变)

---

## 5. 实施步骤

### Step 1: 添加依赖,空跑测试(0.5 天)

```toml
# chain/poaw-engine/Cargo.toml
[dependencies]
schnorrkel = { version = "0.11", default-features = false, features = ["alloc"] }
merlin = "3.0"  # transcript primitive used by schnorrkel
```

跑 `cargo build` 确认 deps 解析无冲突。

### Step 2: 重写 VRFEngine(2-3 天)

完整替换 `chain/poaw-engine/src/vrf.rs` 内部实现:

```rust
use schnorrkel::{Keypair, MiniSecretKey, PublicKey, vrf::{VRFInOut, VRFProof}};
use merlin::Transcript;

pub struct VRFEngine {
    keypair: Keypair,
}

impl VRFEngine {
    pub fn new(secret_seed: [u8; 32]) -> Result<Self, VRFError> {
        let mini = MiniSecretKey::from_bytes(&secret_seed)
            .map_err(|_| VRFError::InvalidKeySize)?;
        let keypair = mini.expand_to_keypair(schnorrkel::ExpansionMode::Uniform);
        Ok(Self { keypair })
    }

    pub fn public_key(&self) -> [u8; 32] {
        self.keypair.public.to_bytes()
    }

    pub fn generate(&self, input: &[u8]) -> Result<VRFProofOutput, VRFError> {
        let mut t = Transcript::new(b"meritium-vrf");
        t.append_message(b"input", input);
        let (inout, proof, _) = self.keypair.vrf_sign(t);
        Ok(VRFProofOutput {
            output: inout.make_bytes::<[u8; 32]>(b"out"),
            gamma: inout.to_output().to_bytes(),
            proof_bytes: proof.to_bytes(),
        })
    }

    pub fn verify(&self, proof: &VRFProofOutput, input: &[u8], pubkey: &[u8; 32]) -> Result<(), VRFError> {
        let pk = PublicKey::from_bytes(pubkey).map_err(|_| VRFError::InvalidKeySize)?;
        let mut t = Transcript::new(b"meritium-vrf");
        t.append_message(b"input", input);
        let stored_proof = schnorrkel::vrf::VRFProof::from_bytes(&proof.proof_bytes)
            .map_err(|_| VRFError::InvalidProof)?;
        let stored_inout = schnorrkel::vrf::VRFOutput::from_bytes(&proof.gamma)
            .map_err(|_| VRFError::InvalidProof)?
            .attach_input_hash(&pk, t)
            .map_err(|_| VRFError::InvalidProof)?;
        pk.vrf_verify(stored_inout.to_transcript(), &stored_inout.to_output(), &stored_proof)
            .map_err(|_| VRFError::InvalidProof)?;
        Ok(())
    }
}
```

### Step 3: 测试(1-2 天)

- 加 RFC 9381 test vectors(`chain/poaw-engine/tests/vrf_rfc9381.rs`)
- 现有单元测试更新 byte fixture
- 跨 prover/verifier 一致性测试(同 input + key → 同 output + valid proof)
- Property-based test:`proptest!` 100 个随机 keypair × 10 input → 100% verify pass

### Step 4: 迁移 byte format(0.5 天)

VRFProof byte layout:
- 旧: `gamma(32) + challenge(32) + nonce(32) + output(32) = 128 bytes`
- 新(schnorrkel): `gamma(32) + proof(64) + output(32) = 128 bytes(碰巧一样!)`

虽然总长一样,内部含义不同。链上若有持久化 VRFProof(系统交易里),需要 hard fork 或重 sign。**当前 testnet 没真用 VRF**(rewards_enabled=true 但 audits_enabled=false,verifications_enabled=false),所以可以**直接换不需要兼容旧 proof**。

### Step 5: 主网启动前安全审计(2-3 天 + 外部审计)

- 内部 review(我 + claude-code-guide 双重检查)
- 外部审计公司 review(同 #6 安全审计的 scope)

---

## 6. 风险

### Risk 1: schnorrkel API 不匹配现有 caller

**缓解**: `VRFEngine` 公开 API 完全保留(`new/public_key/generate/verify`),只换内部实现。caller 代码无需改动。

### Risk 2: 性能差异

**评估**:
- schnorrkel sign: ~50µs(Ristretto255 单次乘法)
- placeholder sign: ~10µs(SHA256 哈希)
- 5x 慢但绝对值仍很快(每秒可做 20k+ proof)
- 链上每 epoch 几次 audit 决策,完全够用

### Risk 3: 存储 byte format 不兼容历史

**评估**: 当前 `audits_enabled=false`,链上无历史 VRF proof。**迁移成本零**。

### Risk 4: schnorrkel 0.11 vs 0.12 等小版本变化

**缓解**: pin 到具体版本(`schnorrkel = "=0.11.4"`),并在 Cargo.lock 锁住。

---

## 7. 时间预算

| 阶段 | 工时 | 累计 |
|------|------|------|
| Step 1 添加依赖 | 0.5 天 | 0.5 |
| Step 2 重写 VRFEngine | 2-3 天 | 3.5 |
| Step 3 测试 | 1-2 天 | 5.5 |
| Step 4 byte format 迁移 | 0.5 天 | 6 |
| Step 5 内部 review + 外部审计 | 2-3 天 + 审计排期 | 9 |
| **合计(不含外部审计)** | **6-9 天** | |

---

## 8. 验收标准

- [ ] `chain/poaw-engine` cargo test 全过(包括新加的 RFC 9381 vectors)
- [ ] `cargo audit` 0 RUSTSEC 漏洞
- [ ] `cargo deny check` 通过(license / advisory / 重复版本)
- [ ] schnorrkel 版本 pin 到具体版本(在 Cargo.lock + Cargo.toml `=` 前缀)
- [ ] 至少 100 个随机 keypair × 10 input 跑通 proptest verify
- [ ] vrf.rs 文件内**0 处** "placeholder" / "TODO" / "FIXME" 注释
- [ ] CLAUDE.md 主网清单 #10 切到 ✅

---

## 9. 与其它工作的关系

| 关联项 | 关系 |
|--------|------|
| **#6 第三方安全审计** | M-02 完成后,VRF 必须进入审计范围 |
| **B5 排放减半** | 不依赖 |
| **C4 ValidatorRegistry** | 不依赖,但 ValidatorRegistry slash 触发逻辑可能用 VRF 做 sample-based audit |
| **C5 招募** | 不依赖,但招募信里"VRF 随机抽查 3%"的承诺 M-02 后才真生效 |

---

## 10. 后续(V2 扩展)

- **批量 VRF**: schnorrkel 支持多 input batch sign,提升吞吐
- **门限 VRF**: 把 VRF 私钥分片到多个 validator(无单点信任)
- **VRF Beacon**: 链级 VRF beacon(每块产 32 字节随机),供 dApp 用作 oracle 替代
