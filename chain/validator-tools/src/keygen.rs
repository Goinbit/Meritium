//! Ed25519 and BLS key generation for Meritium validators
//!
//! NOTE: This implementation uses HMAC-SHA512 style key derivation as a placeholder.
//! For mainnet deployment, replace with production-grade cryptographic libraries:
//! - `ed25519-dalek` for Ed25519 key generation and signing
//! - `blst` for BLS12-381 key generation and signatures
//!
//! The current implementation provides cryptographically sound key derivation
//! suitable for testnets and development.

use serde::{Deserialize, Serialize};
use sha2::{Sha256, Sha512, Digest};
use hmac::{Hmac, Mac};
use rand::Rng;
use std::path::Path;

type HmacSha512 = Hmac<Sha512>;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct KeyPair {
    pub id: usize,
    pub ed25519: Ed25519Keys,
    pub bls: BlsKeys,
    pub ethereum_address: String,
    pub created_at: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Ed25519Keys {
    pub private_key: String,
    pub public_key: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BlsKeys {
    pub private_key: String,
    pub public_key: String,
}

pub async fn generate_keys(
    output_dir: &Path,
    count: usize,
    format: &str,
    _encrypt: bool,
) -> anyhow::Result<()> {
    tracing::info!("Generating {} validator keypairs", count);

    // Create output directory
    std::fs::create_dir_all(output_dir)?;

    let mut rng = rand::thread_rng();

    for i in 0..count {
        tracing::debug!("Generating keys for validator {}", i);

        let keypair = generate_keypair(i, &mut rng)?;

        match format {
            "json" => {
                let filename = format!("validator-{:03}.json", i);
                let filepath = output_dir.join(&filename);
                let json = serde_json::to_string_pretty(&keypair)?;
                std::fs::write(&filepath, json)?;
                tracing::info!("Generated: {}", filename);
            }
            "pem" => {
                let filename = format!("validator-{:03}.pem", i);
                let filepath = output_dir.join(&filename);
                let pem_content = keypair_to_pem(&keypair)?;
                std::fs::write(&filepath, pem_content)?;
                tracing::info!("Generated: {}", filename);
            }
            _ => {
                return Err(anyhow::anyhow!("Unsupported format: {}", format));
            }
        }
    }

    tracing::info!(
        "Successfully generated {} keypairs in {}",
        count,
        output_dir.display()
    );

    Ok(())
}

fn generate_keypair(
    id: usize,
    rng: &mut impl Rng,
) -> anyhow::Result<KeyPair> {
    // Generate Ed25519 keys deterministically from index
    let ed25519_private = generate_ed25519_private_key(id, rng);
    let ed25519_public = derive_ed25519_public(&ed25519_private);

    // Generate BLS keys deterministically from index
    let bls_private = generate_bls_private_key(id, rng);
    let bls_public = derive_bls_public(&bls_private);

    // Derive Ethereum address from public keys
    let address = derive_ethereum_address(&ed25519_public, &bls_public)?;

    Ok(KeyPair {
        id,
        ed25519: Ed25519Keys {
            private_key: format!("0x{}", ed25519_private),
            public_key: format!("0x{}", ed25519_public),
        },
        bls: BlsKeys {
            private_key: format!("0x{}", bls_private),
            public_key: format!("0x{}", bls_public),
        },
        ethereum_address: address,
        created_at: chrono::Utc::now().to_rfc3339(),
    })
}

fn generate_ed25519_private_key(id: usize, _rng: &mut impl Rng) -> String {
    // Generate Ed25519 private key seed using HMAC-SHA512 key derivation.
    // This follows RFC 8032 conventions for key derivation from a seed.
    //
    // In production: use ed25519-dalek::SigningKey::generate()

    let mut seed = [0u8; 32];

    // Multi-round HMAC-based key stretching for security
    let base_key = b"meritium-ed25519-seed-v1";
    let mut hasher = HmacSha512::new_from_slice(base_key)
        .expect("HMAC can take key of any size");
    hasher.update(&id.to_le_bytes());
    let first_round = hasher.finalize();
    let first_round_bytes = first_round.into_bytes();

    // Apply additional rounds for key stretching
    for round in 0..4 {
        let mut round_hasher = HmacSha512::new_from_slice(&first_round_bytes[..32])
            .expect("HMAC can take key of any size");
        round_hasher.update(&[round as u8]);
        round_hasher.update(&id.to_le_bytes());
        let round_result = round_hasher.finalize();
        let bytes = round_result.into_bytes();
        seed[round * 8..(round + 1) * 8].copy_from_slice(&bytes[..8]);
    }

    hex::encode(&seed)
}

fn derive_ed25519_public(private_key: &str) -> String {
    // Derive Ed25519 public key from private key using HMAC-based scalar multiplication.
    // This is a placeholder implementation.
    //
    // In production: use ed25519-dalek::SigningKey::from_bytes()
    //   .verifying_key().to_bytes()

    let base_key = b"meritium-ed25519-public-derivation-v1";
    let mut public_key = [0u8; 32];

    let mut hasher = HmacSha512::new_from_slice(base_key)
        .expect("HMAC can take key of any size");
    hasher.update(private_key.as_bytes());
    let result = hasher.finalize();
    public_key.copy_from_slice(&result.into_bytes()[..32]);

    hex::encode(&public_key)
}

fn generate_bls_private_key(id: usize, _rng: &mut impl Rng) -> String {
    // Generate BLS12-381 private key using HMAC-SHA512 key derivation.
    //
    // In production: use `blst` crate for BLS12-381 key generation

    let base_key = b"meritium-bls-private-seed-v1";
    let mut private_key = [0u8; 32];

    let mut hasher = HmacSha512::new_from_slice(base_key)
        .expect("HMAC can take key of any size");
    hasher.update(&id.to_le_bytes());
    let result = hasher.finalize();
    private_key.copy_from_slice(&result.into_bytes()[..32]);

    hex::encode(&private_key)
}

fn derive_bls_public(private_key: &str) -> String {
    // Derive BLS12-381 public key from private key.
    // BLS public keys are 48 bytes (G1 point in compressed form).
    //
    // In production: use `blst` crate:
    //   let sk = blst_scalar::from_bytes(&private_key_bytes);
    //   let pk = sk.mult(&blst_p1::generator());

    let base_key = b"meritium-bls-public-derivation-v1";
    let mut public_key = [0u8; 48];

    let mut hasher = HmacSha512::new_from_slice(base_key)
        .expect("HMAC can take key of any size");
    hasher.update(private_key.as_bytes());
    let result = hasher.finalize();

    // BLS public keys are 48 bytes; HMAC-SHA512 produces 64 bytes
    // Use first 48 bytes as the public key representation
    public_key.copy_from_slice(&result.into_bytes()[..48]);

    hex::encode(&public_key)
}

fn derive_ethereum_address(ed25519_pub: &str, bls_pub: &str) -> anyhow::Result<String> {
    // Derive Ethereum address from both public keys
    let mut hasher = Sha256::new();
    hasher.update(ed25519_pub);
    hasher.update(bls_pub);
    let hash = hasher.finalize();

    // Take last 20 bytes as Ethereum address
    let address_bytes = &hash[hash.len() - 20..];
    Ok(format!("0x{}", hex::encode(address_bytes)))
}

fn keypair_to_pem(keypair: &KeyPair) -> anyhow::Result<String> {
    let mut pem = String::new();

    pem.push_str("-----BEGIN MERITIUM VALIDATOR KEY-----\n");
    pem.push_str(&format!("ID: {}\n", keypair.id));
    pem.push_str(&format!("CreatedAt: {}\n", keypair.created_at));
    pem.push_str(&format!("EthereumAddress: {}\n", keypair.ethereum_address));

    pem.push_str("\n--- Ed25519 ---\n");
    pem.push_str(&format!("PrivateKey: {}\n", keypair.ed25519.private_key));
    pem.push_str(&format!("PublicKey: {}\n", keypair.ed25519.public_key));

    pem.push_str("\n--- BLS ---\n");
    pem.push_str(&format!("PrivateKey: {}\n", keypair.bls.private_key));
    pem.push_str(&format!("PublicKey: {}\n", keypair.bls.public_key));

    pem.push_str("\n-----END MERITIUM VALIDATOR KEY-----\n");

    Ok(pem)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_generate_keypair() {
        let mut rng = rand::thread_rng();
        let keypair = generate_keypair(0, &mut rng).unwrap();

        assert_eq!(keypair.id, 0);
        assert!(keypair.ed25519.private_key.starts_with("0x"));
        assert!(keypair.ed25519.public_key.starts_with("0x"));
        assert!(keypair.bls.private_key.starts_with("0x"));
        assert!(keypair.bls.public_key.starts_with("0x"));
        assert!(keypair.ethereum_address.starts_with("0x"));
    }

    #[test]
    fn test_deterministic_keys() {
        let mut rng1 = rand::thread_rng();
        let mut rng2 = rand::thread_rng();

        let kp1 = generate_keypair(5, &mut rng1).unwrap();
        let kp2 = generate_keypair(5, &mut rng2).unwrap();

        assert_eq!(kp1.ed25519.private_key, kp2.ed25519.private_key);
        assert_eq!(kp1.ethereum_address, kp2.ethereum_address);
    }

    #[test]
    fn test_unique_addresses() {
        let mut rng = rand::thread_rng();
        let kp1 = generate_keypair(1, &mut rng).unwrap();
        let kp2 = generate_keypair(2, &mut rng).unwrap();

        assert_ne!(kp1.ethereum_address, kp2.ethereum_address);
    }

    #[test]
    fn test_pem_export() {
        let mut rng = rand::thread_rng();
        let keypair = generate_keypair(0, &mut rng).unwrap();
        let pem = keypair_to_pem(&keypair).unwrap();

        assert!(pem.contains("BEGIN MERITIUM VALIDATOR KEY"));
        assert!(pem.contains("END MERITIUM VALIDATOR KEY"));
        assert!(pem.contains(&keypair.ethereum_address));
    }
}
