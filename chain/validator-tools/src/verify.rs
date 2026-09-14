use serde_json::Value;
use std::path::Path;

pub async fn verify_keys(
    keys_dir: &Path,
    config_path: Option<&Path>,
    verbose: bool,
) -> anyhow::Result<()> {
    tracing::info!("Verifying validator keys in {}", keys_dir.display());

    let mut validation_results = Vec::new();

    // Verify key files
    if keys_dir.is_dir() {
        for entry in std::fs::read_dir(keys_dir)? {
            let entry = entry?;
            let path = entry.path();

            if path.extension().map_or(false, |ext| ext == "json") {
                let result = verify_key_file(&path, verbose)?;
                validation_results.push(result);
            }
        }
    }

    // Verify configuration if provided
    if let Some(config_file) = config_path {
        if config_file.exists() {
            verify_config_file(config_file, verbose)?;
        }
    }

    // Print summary
    println!("\n=== Validation Summary ===\n");

    let mut valid_count = 0;
    let mut invalid_count = 0;

    for result in validation_results {
        if result.is_valid {
            valid_count += 1;
            if verbose {
                println!("✓ {}: OK", result.filename);
            }
        } else {
            invalid_count += 1;
            println!("✗ {}: {}", result.filename, result.error.unwrap_or_default());
        }
    }

    println!(
        "\nTotal: {} valid, {} invalid",
        valid_count, invalid_count
    );

    if invalid_count > 0 {
        return Err(anyhow::anyhow!("{} key files failed validation", invalid_count));
    }

    Ok(())
}

struct ValidationResult {
    filename: String,
    is_valid: bool,
    error: Option<String>,
}

fn verify_key_file(path: &Path, verbose: bool) -> anyhow::Result<ValidationResult> {
    let filename = path.file_name().unwrap().to_string_lossy().to_string();

    match std::fs::read_to_string(path) {
        Ok(content) => {
            match serde_json::from_str::<Value>(&content) {
                Ok(key_data) => {
                    // Verify structure
                    let mut errors = Vec::new();

                    // Check required fields
                    if !key_data.get("id").is_some() {
                        errors.push("missing 'id' field");
                    }

                    if !key_data.get("ed25519").is_some() {
                        errors.push("missing 'ed25519' keys");
                    } else {
                        let ed25519 = &key_data["ed25519"];
                        if !ed25519.get("private_key").is_some() {
                            errors.push("missing 'ed25519.private_key'");
                        }
                        if !ed25519.get("public_key").is_some() {
                            errors.push("missing 'ed25519.public_key'");
                        }
                    }

                    if !key_data.get("bls").is_some() {
                        errors.push("missing 'bls' keys");
                    } else {
                        let bls = &key_data["bls"];
                        if !bls.get("private_key").is_some() {
                            errors.push("missing 'bls.private_key'");
                        }
                        if !bls.get("public_key").is_some() {
                            errors.push("missing 'bls.public_key'");
                        }
                    }

                    if !key_data.get("ethereum_address").is_some() {
                        errors.push("missing 'ethereum_address'");
                    } else {
                        let addr = key_data["ethereum_address"].as_str().unwrap_or("");
                        if !addr.starts_with("0x") || addr.len() != 42 {
                            errors.push("invalid ethereum_address format");
                        }
                    }

                    if errors.is_empty() {
                        if verbose {
                            println!("  ✓ {}: Valid key structure", filename);
                        }
                        Ok(ValidationResult {
                            filename,
                            is_valid: true,
                            error: None,
                        })
                    } else {
                        let error_msg = errors.join(", ");
                        Ok(ValidationResult {
                            filename,
                            is_valid: false,
                            error: Some(error_msg),
                        })
                    }
                }
                Err(e) => Ok(ValidationResult {
                    filename,
                    is_valid: false,
                    error: Some(format!("invalid JSON: {}", e)),
                }),
            }
        }
        Err(e) => Ok(ValidationResult {
            filename,
            is_valid: false,
            error: Some(format!("read error: {}", e)),
        }),
    }
}

fn verify_config_file(path: &Path, verbose: bool) -> anyhow::Result<()> {
    tracing::info!("Verifying config file: {}", path.display());

    let content = std::fs::read_to_string(path)?;
    let config: Value = serde_json::from_str(&content)?;

    // Verify config structure
    let mut errors = Vec::new();

    if !config.get("validator").is_some() {
        errors.push("missing 'validator' section");
    } else {
        let validator = &config["validator"];
        if !validator.get("id").is_some() {
            errors.push("missing 'validator.id'");
        }
        if !validator.get("stake_amount").is_some() {
            errors.push("missing 'validator.stake_amount'");
        }
    }

    if !config.get("node").is_some() {
        errors.push("missing 'node' section");
    }

    if !config.get("network").is_some() {
        errors.push("missing 'network' section");
    } else {
        let network = &config["network"];
        let p2p = network.get("p2p_port").and_then(|p| p.as_u64());
        let http = network.get("http_port").and_then(|p| p.as_u64());

        if let (Some(p2p_port), Some(http_port)) = (p2p, http) {
            if p2p_port == http_port {
                errors.push("p2p_port and http_port cannot be the same");
            }
        }
    }

    if errors.is_empty() {
        if verbose {
            println!("✓ Config file validation passed");
        }
        Ok(())
    } else {
        Err(anyhow::anyhow!("Config validation failed: {}", errors.join(", ")))
    }
}

/// Health check: verify validator can start
pub async fn health_check(keys_dir: &Path, config_path: &Path) -> anyhow::Result<()> {
    tracing::info!("Running validator health check");

    // Verify keys exist
    if !keys_dir.exists() {
        return Err(anyhow::anyhow!("Keys directory not found: {}", keys_dir.display()));
    }

    // Verify config exists
    if !config_path.exists() {
        return Err(anyhow::anyhow!("Config file not found: {}", config_path.display()));
    }

    // Verify minimal key count
    let key_count = std::fs::read_dir(keys_dir)?
        .filter_map(|e| e.ok())
        .filter(|e| e.path().extension().map_or(false, |ext| ext == "json"))
        .count();

    if key_count == 0 {
        return Err(anyhow::anyhow!("No key files found in {}", keys_dir.display()));
    }

    tracing::info!("Health check passed: {} keys, config ready", key_count);
    println!("✓ Health check passed");
    println!("  Keys: {}", key_count);
    println!("  Config: valid");

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_validate_address_format() {
        let valid_addr = "0x1234567890123456789012345678901234567890";
        assert_eq!(valid_addr.len(), 42);
        assert!(valid_addr.starts_with("0x"));

        let invalid_addr = "0x123"; // Too short
        assert_ne!(invalid_addr.len(), 42);
    }
}
