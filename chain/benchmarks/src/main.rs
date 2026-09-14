use clap::{Parser, Subcommand};
use std::path::PathBuf;
use tracing_subscriber::EnvFilter;

mod tps_bench;
mod precompile_bench;
mod state_bench;
mod poaw_bench;
mod consensus_bench;
mod results;

#[derive(Parser)]
#[command(
    name = "meritium-benchmarks",
    about = "Meritium Mainnet Performance Benchmark Suite",
    version = "0.1.0"
)]
struct Args {
    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand)]
enum Commands {
    /// Run all benchmarks
    All {
        /// Output file for results (JSON)
        #[arg(short, long)]
        output: Option<PathBuf>,

        /// Number of warmup iterations
        #[arg(short, long, default_value = "100")]
        warmup: usize,

        /// Number of benchmark iterations
        #[arg(short, long, default_value = "1000")]
        iterations: usize,
    },
    /// Run TPS benchmark (target: 10,000 tx/s)
    Tps {
        #[arg(short, long, default_value = "100")]
        warmup: usize,

        #[arg(short, long, default_value = "1000")]
        iterations: usize,
    },
    /// Run Agent Precompile 0x10 benchmarks
    Precompile {
        #[arg(short, long, default_value = "100")]
        warmup: usize,

        #[arg(short, long, default_value = "1000")]
        iterations: usize,
    },
    /// Run State partition benchmarks
    State {
        #[arg(short, long, default_value = "100")]
        warmup: usize,

        #[arg(short, long, default_value = "1000")]
        iterations: usize,
    },
    /// Run PoAW scoring engine benchmarks
    PoAW {
        #[arg(short, long, default_value = "100")]
        warmup: usize,

        #[arg(short, long, default_value = "1000")]
        iterations: usize,
    },
    /// Run consensus layer benchmarks
    Consensus {
        #[arg(short, long, default_value = "100")]
        warmup: usize,

        #[arg(short, long, default_value = "1000")]
        iterations: usize,
    },
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    tracing_subscriber::fmt()
        .with_env_filter(EnvFilter::from_default_env())
        .init();

    let args = Args::parse();

    match args.command {
        Commands::All {
            output,
            warmup,
            iterations,
        } => {
            run_all_benchmarks(output, warmup, iterations).await?;
        }
        Commands::Tps {
            warmup,
            iterations,
        } => {
            let result = tps_bench::run(warmup, iterations).await?;
            println!("{}", serde_json::to_string_pretty(&result)?);
        }
        Commands::Precompile {
            warmup,
            iterations,
        } => {
            let result = precompile_bench::run(warmup, iterations).await?;
            println!("{}", serde_json::to_string_pretty(&result)?);
        }
        Commands::State {
            warmup,
            iterations,
        } => {
            let result = state_bench::run(warmup, iterations).await?;
            println!("{}", serde_json::to_string_pretty(&result)?);
        }
        Commands::PoAW {
            warmup,
            iterations,
        } => {
            let result = poaw_bench::run(warmup, iterations).await?;
            println!("{}", serde_json::to_string_pretty(&result)?);
        }
        Commands::Consensus {
            warmup,
            iterations,
        } => {
            let result = consensus_bench::run(warmup, iterations).await?;
            println!("{}", serde_json::to_string_pretty(&result)?);
        }
    }

    Ok(())
}

async fn run_all_benchmarks(
    output: Option<PathBuf>,
    warmup: usize,
    iterations: usize,
) -> anyhow::Result<()> {
    tracing::info!("Starting comprehensive mainnet benchmark suite");
    tracing::info!(
        "Configuration: warmup={}, iterations={}",
        warmup,
        iterations
    );

    let tps = tps_bench::run(warmup, iterations).await?;
    let precompile = precompile_bench::run(warmup, iterations).await?;
    let state = state_bench::run(warmup, iterations).await?;
    let poaw = poaw_bench::run(warmup, iterations).await?;
    let consensus = consensus_bench::run(warmup, iterations).await?;

    let combined = serde_json::json!({
        "timestamp": chrono::Utc::now().to_rfc3339(),
        "configuration": {
            "warmup_iterations": warmup,
            "benchmark_iterations": iterations
        },
        "results": {
            "tps": tps,
            "precompile": precompile,
            "state": state,
            "poaw": poaw,
            "consensus": consensus
        }
    });

    if let Some(out_path) = output {
        std::fs::write(
            &out_path,
            serde_json::to_string_pretty(&combined)?,
        )?;
        tracing::info!("Results written to {}", out_path.display());
    }

    println!("{}", serde_json::to_string_pretty(&combined)?);
    Ok(())
}
