use clap::{Parser, Subcommand};
use std::path::PathBuf;
use tracing_subscriber::EnvFilter;

mod config;
mod validator;
mod contracts;
mod output;

use config::MainnetGenesisConfig;

#[derive(Parser)]
#[command(
    name = "meritium-genesis-gen",
    about = "Meritium Mainnet Genesis Block Generator (Chain ID: 888)",
    version = "0.1.0"
)]
struct Args {
    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand)]
enum Commands {
    /// Generate genesis.json with default mainnet configuration
    Generate {
        /// Output file path
        #[arg(short, long, default_value = "genesis.json")]
        output: PathBuf,

        /// Number of validators (15-100)
        #[arg(short, long, default_value = "30")]
        validators: usize,

        /// Validator stake per validator (in wei, 1 MTC = 1e18 wei)
        #[arg(short, long, default_value = "500000000000000000000")]
        stake: u128,

        /// Enable verbose output
        #[arg(short, long)]
        verbose: bool,
    },
    /// Validate an existing genesis.json file
    Validate {
        /// Genesis file path
        #[arg(short, long)]
        input: PathBuf,
    },
    /// Print genesis configuration summary
    Summary {
        /// Genesis file path
        #[arg(short, long)]
        input: PathBuf,
    },
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    tracing_subscriber::fmt()
        .with_env_filter(EnvFilter::from_default_env())
        .init();

    let args = Args::parse();

    match args.command {
        Commands::Generate {
            output,
            validators,
            stake,
            verbose,
        } => {
            if verbose {
                tracing::info!("Genesis generation configuration:");
                tracing::info!("  Output: {}", output.display());
                tracing::info!("  Validators: {}", validators);
                tracing::info!("  Stake per validator: {} wei", stake);
            }

            generate_genesis(&output, validators, stake).await?;

            println!(
                "Genesis generated successfully: {}",
                output.display()
            );
        }
        Commands::Validate { input } => {
            validate_genesis(&input).await?;
            println!("Genesis validation passed!");
        }
        Commands::Summary { input } => {
            print_summary(&input).await?;
        }
    }

    Ok(())
}

async fn generate_genesis(
    output: &PathBuf,
    validator_count: usize,
    stake_per_validator: u128,
) -> anyhow::Result<()> {
    tracing::info!(
        "Generating mainnet genesis for {} validators",
        validator_count
    );

    let config = MainnetGenesisConfig::new(validator_count, stake_per_validator)?;
    let genesis_json = config.to_genesis_json()?;

    std::fs::write(output, genesis_json)?;
    tracing::info!("Genesis written to: {}", output.display());

    Ok(())
}

async fn validate_genesis(input: &PathBuf) -> anyhow::Result<()> {
    tracing::info!("Validating genesis: {}", input.display());

    let content = std::fs::read_to_string(input)?;
    let config: MainnetGenesisConfig = serde_json::from_str(&content)?;

    config.validate()?;

    tracing::info!("Genesis validation complete");
    Ok(())
}

async fn print_summary(input: &PathBuf) -> anyhow::Result<()> {
    let content = std::fs::read_to_string(input)?;
    let config: MainnetGenesisConfig = serde_json::from_str(&content)?;

    config.print_summary();

    Ok(())
}
