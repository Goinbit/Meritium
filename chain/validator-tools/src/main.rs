use clap::{Parser, Subcommand};
use std::path::PathBuf;
use tracing_subscriber::EnvFilter;

mod keygen;
mod config;
mod verify;

#[derive(Parser)]
#[command(
    name = "meritium-validator-tools",
    about = "Meritium Validator Key Generation and Configuration Tool",
    version = "0.1.0"
)]
struct Args {
    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand)]
enum Commands {
    /// Generate validator keypairs (Ed25519 + BLS)
    Keygen {
        /// Output directory for keys
        #[arg(short, long, default_value = "./validator-keys")]
        output: PathBuf,

        /// Number of validators to generate keys for
        #[arg(short, long, default_value = "1")]
        count: usize,

        /// Output format (json, pem)
        #[arg(short, long, default_value = "json")]
        format: String,

        /// Encrypt private keys with password
        #[arg(short, long)]
        encrypt: bool,
    },
    /// Generate validator configuration file
    Config {
        /// Path to public key file
        #[arg(short, long)]
        pubkey: PathBuf,

        /// Node ID (usually matches validator index)
        #[arg(short, long)]
        node_id: u64,

        /// P2P listen port
        #[arg(short, long, default_value = "30303")]
        p2p_port: u16,

        /// RPC listen port
        #[arg(short, long, default_value = "8545")]
        rpc_port: u16,

        /// Stake amount in wei
        #[arg(short, long, default_value = "500000000000000000000")]
        stake: u128,

        /// Output config file path
        #[arg(short, long)]
        output: PathBuf,
    },
    /// Verify validator keys and configuration
    Verify {
        /// Directory containing validator keys
        #[arg(short, long)]
        keys: PathBuf,

        /// Configuration file to verify
        #[arg(short, long)]
        config: Option<PathBuf>,

        /// Verbose output
        #[arg(short, long)]
        verbose: bool,
    },
    /// List existing validator configurations
    List {
        /// Directory to search
        #[arg(short, long, default_value = ".")]
        path: PathBuf,
    },
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    tracing_subscriber::fmt()
        .with_env_filter(EnvFilter::from_default_env())
        .init();

    let args = Args::parse();

    match args.command {
        Commands::Keygen {
            output,
            count,
            format,
            encrypt,
        } => {
            keygen::generate_keys(&output, count, &format, encrypt).await?;
        }
        Commands::Config {
            pubkey,
            node_id,
            p2p_port,
            rpc_port,
            stake,
            output,
        } => {
            config::generate_config(&pubkey, node_id, p2p_port, rpc_port, stake, &output)
                .await?;
        }
        Commands::Verify {
            keys,
            config: config_path,
            verbose,
        } => {
            verify::verify_keys(&keys, config_path.as_deref(), verbose).await?;
        }
        Commands::List { path } => {
            config::list_validators(&path).await?;
        }
    }

    Ok(())
}
