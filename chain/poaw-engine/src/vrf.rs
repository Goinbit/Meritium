/// Meritium VRF 引擎 / Verifiable Random Function (VRF) Engine
///
/// 用于 Agent 随机抽查和验证者选择的可验证随机函数实现
/// VRF implementation for Agent random sampling and validator selection
///
/// # VRF 概述 / VRF Overview
///
/// VRF 是一种密码学原语，允许证明者生成对输入的随机输出，
/// 并让验证者确定性地验证输出的真实性。
///
/// VRF is a cryptographic primitive that allows a prover to generate a random output
/// for an input and allows a verifier to deterministically verify the authenticity of the output.
///
/// # Meritium 应用 / Meritium Applications
///
/// 1. **Agent 随机抽查** / Agent Random Sampling
///    - 每周约 3% 的 Agent 被深度审计
///    - 基于 VRF 证明，不可被预测或篡改
///
/// 2. **验证者选择** / Validator Selection
///    - 随机选择验证者子集验证任务
///    - 防止验证者共谋
///
/// 3. **任务分配** / Task Assignment
///    - 公平地随机分配任务给 Agent

use serde::{Deserialize, Serialize};
use std::error::Error;
use std::fmt;

// M-02 (2026-05-08): replaced hand-rolled placeholder with schnorrkel.
// See deploy/M02-VRF-SCHNORRKEL-DESIGN.md for migration design.
use merlin::Transcript;
use schnorrkel::{
    vrf::{VRFPreOut, VRFProof as SchnorrkelVRFProof},
    ExpansionMode, Keypair, MiniSecretKey, PublicKey,
};

/// Domain separation tag for Meritium VRF transcripts.
/// Changing this breaks compatibility with previously generated proofs.
const VRF_DOMAIN_TAG: &[u8] = b"meritium-vrf-v1";

// ============================================================================
// 常量 / Constants
// ============================================================================

/// VRF 输出大小 / VRF output size (bytes)
pub const VRF_OUTPUT_SIZE: usize = 32;

/// 随机数大小 / Nonce size (bytes)
pub const VRF_NONCE_SIZE: usize = 32;

/// 公钥大小 / Public key size (bytes)
pub const PUBLIC_KEY_SIZE: usize = 32;

/// 私钥大小 / Private key size (bytes)
pub const SECRET_KEY_SIZE: usize = 32;

/// Gamma 大小（VRF 输出点）/ Gamma size (VRF output point)
pub const GAMMA_SIZE: usize = 32;

/// Schnorr 挑战大小 / Schnorr challenge size
pub const SCHNORR_CHALLENGE_SIZE: usize = 32;

/// Schnorr 响应大小 / Schnorr response size
pub const SCHNORR_RESPONSE_SIZE: usize = 32;

// ============================================================================
// 错误类型 / Error Types
// ============================================================================

/// VRF 错误 / VRF Error
#[derive(Debug, Clone)]
pub enum VRFError {
    /// 无效的密钥大小 / Invalid key size
    InvalidKeySize,
    /// 无效的证明 / Invalid proof
    InvalidProof,
    /// 无效的输入 / Invalid input
    InvalidInput,
    /// 验证失败 / Verification failed
    VerificationFailed,
    /// 内部错误 / Internal error
    InternalError(String),
}

impl fmt::Display for VRFError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            VRFError::InvalidKeySize => write!(f, "Invalid key size"),
            VRFError::InvalidProof => write!(f, "Invalid VRF proof"),
            VRFError::InvalidInput => write!(f, "Invalid input"),
            VRFError::VerificationFailed => write!(f, "VRF verification failed"),
            VRFError::InternalError(msg) => write!(f, "Internal error: {}", msg),
        }
    }
}

impl Error for VRFError {}

// ============================================================================
// VRF 证明 / VRF Proof
// ============================================================================

/// VRF 证明结构 / VRF Proof
///
/// 包含 VRF 输出的完整证明，可被独立验证
/// Complete proof of VRF output that can be independently verified
#[derive(Debug, Clone, Copy, Serialize, Deserialize)]
pub struct VRFProof {
    /// VRF 输出点（椭圆曲线点） / VRF output point (EC point)
    pub gamma: [u8; GAMMA_SIZE],

    /// Schnorr 零知识证明中的挑战 / Challenge in Schnorr zero-knowledge proof
    pub c: [u8; SCHNORR_CHALLENGE_SIZE],

    /// Schnorr 零知识证明中的响应 / Response in Schnorr zero-knowledge proof
    pub s: [u8; SCHNORR_RESPONSE_SIZE],

    /// 最终的随机输出（Gamma 的哈希值） / Final random output (hash of gamma)
    pub output: [u8; VRF_OUTPUT_SIZE],
}

impl VRFProof {
    /// 创建新的 VRF 证明 / Create a new VRF proof
    pub fn new(
        gamma: [u8; GAMMA_SIZE],
        c: [u8; SCHNORR_CHALLENGE_SIZE],
        s: [u8; SCHNORR_RESPONSE_SIZE],
        output: [u8; VRF_OUTPUT_SIZE],
    ) -> Self {
        VRFProof { gamma, c, s, output }
    }

    /// 获取输出作为整数（用于比较和取模）/ Get output as integer
    pub fn as_u256(&self) -> u256 {
        u256::from_bytes(&self.output)
    }

    /// 获取输出作为浮点数概率（0.0-1.0）/ Get output as float probability
    pub fn as_probability(&self) -> f64 {
        let value = self.as_u256();
        // Normalize to 0.0-1.0
        let max_u256 = u256::max_value();
        (value.as_f64()) / (max_u256.as_f64())
    }
}

// ============================================================================
// VRF 引擎 / VRF Engine
// ============================================================================

/// VRF 引擎 / VRF Engine
///
/// 生成和验证 VRF 证明
/// Generates and verifies VRF proofs
pub struct VRFEngine {
    /// 验证者的私钥种子(32 字节)。schnorrkel MiniSecretKey 的 IKM 来源。
    /// Validator's 32-byte secret seed (input to schnorrkel MiniSecretKey).
    secret_key: [u8; SECRET_KEY_SIZE],

    /// 对应的公钥(Ristretto25519 压缩点的 32 字节编码)。
    /// Public key (Ristretto25519 compressed-point bytes, 32 bytes).
    public_key: [u8; PUBLIC_KEY_SIZE],

    /// 缓存的 schnorrkel 密钥对,避免每次 generate 都重新展开。
    /// Cached schnorrkel keypair to avoid re-expanding on every generate.
    keypair: Keypair,
}

impl VRFEngine {
    /// 创建新的 VRF 引擎 / Create a new VRF engine
    ///
    /// # 参数 / Parameters
    /// - `secret_key`: 验证者的私钥（32 字节）/ Validator's secret key (32 bytes)
    ///
    /// # 返回 / Returns
    /// VRF 引擎实例 / VRF engine instance
    ///
    /// # 错误 / Errors
    /// 如果密钥大小不正确，返回 `VRFError::InvalidKeySize`
    pub fn new(secret_key: [u8; SECRET_KEY_SIZE]) -> Result<Self, VRFError> {
        // M-02: derive a real Ristretto25519 keypair from the 32-byte seed
        // via schnorrkel's MiniSecretKey expansion. The resulting public key
        // is a curve point — semantically real, not the placeholder XOR.
        let mini = MiniSecretKey::from_bytes(&secret_key)
            .map_err(|_| VRFError::InvalidKeySize)?;
        let keypair = mini.expand_to_keypair(ExpansionMode::Uniform);
        let public_key = keypair.public.to_bytes();

        Ok(VRFEngine {
            secret_key,
            public_key,
            keypair,
        })
    }

    /// 获取公钥 / Get public key
    pub fn public_key(&self) -> [u8; PUBLIC_KEY_SIZE] {
        self.public_key
    }

    /// 为输入生成 VRF 证明 / Generate VRF proof for input
    ///
    /// # 参数 / Parameters
    /// - `input`: 要证明的输入数据 / Input data to prove
    ///
    /// # 返回 / Returns
    /// VRF 证明 / VRF proof
    ///
    /// # 工作流程 / Workflow
    /// 1. 计算 gamma = H(secret_key || input)（哈希基础方法）
    /// 2. 生成 Schnorr 零知识证明
    /// 3. 计算最终输出 = H(gamma)
    pub fn generate(&self, input: &[u8]) -> Result<VRFProof, VRFError> {
        if input.is_empty() {
            return Err(VRFError::InvalidInput);
        }

        // M-02: schnorrkel vrf_sign over Ristretto25519, RFC 9381.
        let mut transcript = Transcript::new(VRF_DOMAIN_TAG);
        transcript.append_message(b"input", input);

        // vrf_sign returns (VRFInOut, VRFProof, VRFProofBatchable). We use
        // the non-batchable path; the third return value is unused here.
        let (inout, proof, _batchable) = self.keypair.vrf_sign(transcript);

        // Pack schnorrkel's outputs into our 4-field 128-byte VRFProof:
        //   gamma  = VRFPreOut bytes (32)              ← curve-point output
        //   c      = first 32 bytes of proof.to_bytes() (64)
        //   s      = last  32 bytes of proof.to_bytes()
        //   output = derived 32-byte hash (`make_bytes` with our domain)
        //
        // The c/s split is opaque storage — verifiers reassemble proof.to_bytes()
        // by concatenating c||s, so the split point is irrelevant to security.
        let gamma = inout.to_preout().to_bytes();
        let proof_bytes = proof.to_bytes(); // [u8; 64]

        let mut c = [0u8; SCHNORR_CHALLENGE_SIZE];
        let mut s = [0u8; SCHNORR_RESPONSE_SIZE];
        c.copy_from_slice(&proof_bytes[..32]);
        s.copy_from_slice(&proof_bytes[32..]);

        // Domain-separated final output ("out") — distinct from gamma so
        // gamma can be re-checked against pubkey while output drives sampling.
        let output = inout.make_bytes::<[u8; VRF_OUTPUT_SIZE]>(b"out");

        Ok(VRFProof::new(gamma, c, s, output))
    }

    // M-02 (2026-05-08): removed dead helpers compute_gamma /
    // generate_schnorr_proof / hash_output — superseded by schnorrkel.

    /// 验证 VRF 证明（静态方法）/ Verify VRF proof (static method)
    ///
    /// # 参数 / Parameters
    /// - `public_key`: 证明者的公钥 / Prover's public key
    /// - `input`: 原始输入数据 / Original input data
    /// - `proof`: VRF 证明 / VRF proof
    ///
    /// # 返回 / Returns
    /// 如果证明有效则返回 true，否则返回 false
    /// Returns true if proof is valid, false otherwise
    pub fn verify(
        public_key: [u8; PUBLIC_KEY_SIZE],
        input: &[u8],
        proof: &VRFProof,
    ) -> bool {
        // M-02: real schnorrkel verify path (RFC 9381 over Ristretto25519).
        if input.is_empty() {
            return false;
        }

        // Reconstruct schnorrkel public key from 32-byte Ristretto encoding.
        let pk = match PublicKey::from_bytes(&public_key) {
            Ok(p) => p,
            Err(_) => return false,
        };

        // Reconstruct VRFOutput (gamma) from 32-byte point encoding.
        let pre_output = match VRFPreOut::from_bytes(&proof.gamma) {
            Ok(o) => o,
            Err(_) => return false,
        };

        // Reassemble the 64-byte schnorrkel proof from the 32+32 split.
        let mut proof_bytes = [0u8; 64];
        proof_bytes[..32].copy_from_slice(&proof.c);
        proof_bytes[32..].copy_from_slice(&proof.s);
        let schnorrkel_proof = match SchnorrkelVRFProof::from_bytes(&proof_bytes) {
            Ok(p) => p,
            Err(_) => return false,
        };

        // Build the same transcript the prover used.
        let mut transcript = Transcript::new(VRF_DOMAIN_TAG);
        transcript.append_message(b"input", input);

        // Verify proof; on success vrf_verify returns the (input, output) pair
        // we can re-derive the named output from.
        let (inout, _) = match pk.vrf_verify(transcript, &pre_output, &schnorrkel_proof) {
            Ok(v) => v,
            Err(_) => return false,
        };

        // Defense in depth: re-derive the named output and compare to the
        // proof's stored `output` field. A mismatch means the proof was
        // valid for the gamma but the recorded output bytes were tampered.
        let expected_output = inout.make_bytes::<[u8; VRF_OUTPUT_SIZE]>(b"out");
        expected_output == proof.output
    }
}

// ============================================================================
// 抽查和验证者选择 / Sampling and Validator Selection
// ============================================================================

/// 判断 Agent 是否被选中进行审计 / Determine if Agent should be audited
///
/// 使用 VRF 输出和阈值（约 3%）
/// Uses VRF output and threshold (approximately 3%)
///
/// # 参数 / Parameters
/// - `proof`: VRF 证明 / VRF proof
/// - `threshold`: 审计概率（0.0-1.0）/ Audit probability (0.0-1.0)
///
/// # 返回 / Returns
/// 如果 Agent 应该被审计则返回 true / True if Agent should be audited
pub fn should_audit(proof: &VRFProof, threshold: f64) -> bool {
    if !(0.0..=1.0).contains(&threshold) {
        return false;
    }

    proof.as_probability() < threshold
}

/// 从候选者中选择验证者子集 / Select subset of verifiers from candidates
///
/// 使用 VRF 证明作为随机性来源进行确定性但不可预测的选择
/// Uses VRF proof as randomness source for deterministic but unpredictable selection
///
/// # 参数 / Parameters
/// - `proof`: VRF 证明 / VRF proof
/// - `candidates`: 候选验证者的公钥列表 / List of candidate validator public keys
/// - `count`: 要选择的数量 / Number to select
///
/// # 返回 / Returns
/// 选中的验证者公钥列表 / List of selected validator public keys
pub fn select_verifiers(
    proof: &VRFProof,
    candidates: &[[u8; PUBLIC_KEY_SIZE]],
    count: usize,
) -> Vec<[u8; PUBLIC_KEY_SIZE]> {
    if candidates.is_empty() || count == 0 {
        return Vec::new();
    }

    let effective_count = count.min(candidates.len());
    let mut selected = Vec::new();

    // 使用 VRF 输出作为伪随机种子
    let mut seed = proof.output;
    let mut used = vec![false; candidates.len()];

    for _ in 0..effective_count {
        // 从种子计算下一个索引
        // 注意：把每个字节先 widen 到 u32，再累加到 usize，避免 u8 求和溢出
        // (32 bytes * 0xff = 8160, well above u8::MAX = 255).
        let index = seed
            .iter()
            .fold(0usize, |acc, &b| acc.wrapping_add(b as usize))
            % candidates.len();

        // 跳过已使用的候选者
        let mut attempts = 0;
        let mut current = index;
        while used[current] && attempts < candidates.len() {
            current = (current + 1) % candidates.len();
            attempts += 1;
        }

        if attempts < candidates.len() {
            selected.push(candidates[current]);
            used[current] = true;

            // 更新种子用于下一轮迭代
            for i in 0..32 {
                seed[i] = seed[i]
                    .wrapping_mul(31)
                    .wrapping_add(candidates[current][i]);
            }
        }
    }

    selected
}

// ============================================================================
// 辅助类型 / Helper Types
// ============================================================================

/// 256 位无符号整数（简化实现）/ 256-bit unsigned integer (simplified)
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub struct u256 {
    data: [u64; 4],
}

impl u256 {
    /// 从字节数组创建 / Create from byte array
    pub fn from_bytes(bytes: &[u8; 32]) -> Self {
        let mut data = [0u64; 4];

        for i in 0..4 {
            let mut val = 0u64;
            for j in 0..8 {
                val = (val << 8) | (bytes[i * 8 + j] as u64);
            }
            data[i] = val;
        }

        u256 { data }
    }

    /// 转换为 f64 / Convert to f64
    ///
    /// A7 修复: 原实现只取 data[0](低 64 位),其余 192 位全丢,导致 as_probability()
    /// 在 output[0..8] 为零但其余非零时返回 0.0,采样概率严重偏斜。
    /// 现用所有 4 个 u64 limb 归一化: 把 256-bit 整数除以 2^256 得到 [0.0, 1.0] 浮点值。
    /// 由于 f64 只有 53 位精度,这个实现的可区分度约 2^-53 (足够采样判定)。
    pub fn as_f64(&self) -> f64 {
        // 用从高到低的 4 limb 累积: data[3] 是最高位 64 bits
        // 注意 from_bytes 把 bytes[0..8] 放到 data[0],所以 data[0] 是最高 64 位。
        // 见上方 from_bytes: `data[i] = big-endian 加载 bytes[i*8 .. (i+1)*8]`。
        // 把 256-bit 视为 big-endian 整数 N = data[0]*2^192 + data[1]*2^128 + data[2]*2^64 + data[3]
        let d0 = self.data[0] as f64;
        let d1 = self.data[1] as f64;
        let d2 = self.data[2] as f64;
        let d3 = self.data[3] as f64;
        // 2^64 = 1.8446744073709552e19
        const POW64: f64 = 18_446_744_073_709_551_616.0;
        d0 * POW64 * POW64 * POW64 + d1 * POW64 * POW64 + d2 * POW64 + d3
    }

    /// 最大值 / Maximum value
    pub fn max_value() -> Self {
        u256 {
            data: [u64::MAX, u64::MAX, u64::MAX, u64::MAX],
        }
    }
}

// ============================================================================
// 测试 / Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_vrf_engine_creation() {
        let secret_key = [1u8; SECRET_KEY_SIZE];
        let engine = VRFEngine::new(secret_key).expect("Failed to create VRF engine");

        assert_eq!(engine.public_key().len(), PUBLIC_KEY_SIZE);
    }

    #[test]
    fn test_vrf_proof_generation() {
        let secret_key = [1u8; SECRET_KEY_SIZE];
        let engine = VRFEngine::new(secret_key).expect("Failed to create VRF engine");

        let input = b"test input";
        let proof = engine.generate(input).expect("Failed to generate proof");

        assert_eq!(proof.gamma.len(), GAMMA_SIZE);
        assert_eq!(proof.c.len(), SCHNORR_CHALLENGE_SIZE);
        assert_eq!(proof.s.len(), SCHNORR_RESPONSE_SIZE);
        assert_eq!(proof.output.len(), VRF_OUTPUT_SIZE);
    }

    #[test]
    fn test_vrf_proof_verification() {
        let secret_key = [1u8; SECRET_KEY_SIZE];
        let engine = VRFEngine::new(secret_key).expect("Failed to create VRF engine");

        let input = b"test input";
        let proof = engine.generate(input).expect("Failed to generate proof");

        // Verify the proof
        let public_key = engine.public_key();
        assert!(VRFEngine::verify(public_key, input, &proof));
    }

    #[test]
    fn test_vrf_proof_deterministic() {
        let secret_key = [1u8; SECRET_KEY_SIZE];
        let engine = VRFEngine::new(secret_key).expect("Failed to create VRF engine");

        let input = b"test input";
        let proof1 = engine.generate(input).expect("Failed to generate proof");
        let proof2 = engine.generate(input).expect("Failed to generate proof");

        // Same input should produce same output
        assert_eq!(proof1.output, proof2.output);
    }

    #[test]
    fn test_vrf_proof_invalid_input() {
        let secret_key = [1u8; SECRET_KEY_SIZE];
        let engine = VRFEngine::new(secret_key).expect("Failed to create VRF engine");

        let input = b"";
        let result = engine.generate(input);

        assert!(matches!(result, Err(VRFError::InvalidInput)));
    }

    #[test]
    fn test_should_audit() {
        let secret_key = [1u8; SECRET_KEY_SIZE];
        let engine = VRFEngine::new(secret_key).expect("Failed to create VRF engine");

        let input = b"agent_id_1";
        let proof = engine.generate(input).expect("Failed to generate proof");

        // Test different thresholds
        let should_audit_3 = should_audit(&proof, 0.03);
        let should_audit_50 = should_audit(&proof, 0.5);

        // With 0.5 threshold, probability of audit is 50%, so most should be true
        // With 0.03 threshold, most should be false (3% threshold)
        let _ = (should_audit_3, should_audit_50);
    }

    #[test]
    fn test_select_verifiers() {
        let secret_key = [1u8; SECRET_KEY_SIZE];
        let engine = VRFEngine::new(secret_key).expect("Failed to create VRF engine");

        let input = b"task_id";
        let proof = engine.generate(input).expect("Failed to generate proof");

        // Create candidate validators
        let mut candidates = Vec::new();
        for i in 0..10 {
            let mut key = [0u8; PUBLIC_KEY_SIZE];
            key[0] = i as u8;
            candidates.push(key);
        }

        // Select 3 verifiers from 10 candidates
        let selected = select_verifiers(&proof, &candidates, 3);

        assert_eq!(selected.len(), 3);

        // Verify selection is deterministic
        let selected2 = select_verifiers(&proof, &candidates, 3);
        assert_eq!(selected, selected2);
    }

    #[test]
    fn test_vrf_probability() {
        let secret_key = [1u8; SECRET_KEY_SIZE];
        let engine = VRFEngine::new(secret_key).expect("Failed to create VRF engine");

        let input = b"test";
        let proof = engine.generate(input).expect("Failed to generate proof");

        let prob = proof.as_probability();
        assert!(prob >= 0.0 && prob <= 1.0);
    }

    #[test]
    fn test_vrf_multiple_agents() {
        let secret_key = [1u8; SECRET_KEY_SIZE];
        let engine = VRFEngine::new(secret_key).expect("Failed to create VRF engine");

        // Generate proofs for multiple agents
        let mut audit_count = 0;
        for i in 0..100 {
            let input = format!("agent_{}", i).into_bytes();
            let proof = engine
                .generate(&input)
                .expect("Failed to generate proof");

            if should_audit(&proof, 0.03) {
                audit_count += 1;
            }
        }

        // With 3% threshold and 100 agents, expect around 3
        // Allow some variance
        assert!(audit_count > 0 && audit_count < 10);
    }
}
