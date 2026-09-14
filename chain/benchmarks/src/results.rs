use serde::{Deserialize, Serialize};
use std::fmt;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BenchmarkResults {
    pub name: String,
    pub unit: String,
    pub samples: Vec<u64>,
    pub statistics: Statistics,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Statistics {
    pub mean: f64,
    pub median: f64,
    pub p50: f64,
    pub p95: f64,
    pub p99: f64,
    pub p99_9: f64,
    pub stddev: f64,
    pub min: u64,
    pub max: u64,
    pub count: usize,
}

impl BenchmarkResults {
    pub fn new(name: String, unit: String, samples: Vec<u64>) -> Self {
        let stats = Statistics::from_samples(&samples);
        BenchmarkResults {
            name,
            unit,
            samples,
            statistics: stats,
        }
    }

    pub fn display_human(&self) -> String {
        format!(
            "{} ({})\n  Mean: {:.2}, Median: {:.2}, P95: {:.2}, P99: {:.2}\n  StdDev: {:.2}, Min: {}, Max: {}",
            self.name,
            self.unit,
            self.statistics.mean,
            self.statistics.median,
            self.statistics.p95,
            self.statistics.p99,
            self.statistics.stddev,
            self.statistics.min,
            self.statistics.max
        )
    }
}

impl Statistics {
    pub fn from_samples(samples: &[u64]) -> Self {
        if samples.is_empty() {
            return Statistics {
                mean: 0.0,
                median: 0.0,
                p50: 0.0,
                p95: 0.0,
                p99: 0.0,
                p99_9: 0.0,
                stddev: 0.0,
                min: 0,
                max: 0,
                count: 0,
            };
        }

        let mut sorted = samples.to_vec();
        sorted.sort_unstable();

        let count = sorted.len();
        let mean = samples.iter().sum::<u64>() as f64 / count as f64;

        let variance = samples
            .iter()
            .map(|&x| {
                let diff = x as f64 - mean;
                diff * diff
            })
            .sum::<f64>()
            / count as f64;
        let stddev = variance.sqrt();

        let percentile = |p: f64| {
            let idx = ((p / 100.0) * (count - 1) as f64).ceil() as usize;
            sorted[idx.min(count - 1)] as f64
        };

        Statistics {
            mean,
            median: percentile(50.0),
            p50: percentile(50.0),
            p95: percentile(95.0),
            p99: percentile(99.0),
            p99_9: percentile(99.9),
            stddev,
            min: sorted[0],
            max: sorted[count - 1],
            count,
        }
    }
}

impl fmt::Display for BenchmarkResults {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}", self.display_human())
    }
}

impl fmt::Display for Statistics {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(
            f,
            "mean={:.2}, p50={:.2}, p95={:.2}, p99={:.2}, stddev={:.2}",
            self.mean, self.p50, self.p95, self.p99, self.stddev
        )
    }
}

/// Warm-up runner to stabilize measurements
pub struct WarmupRunner {
    iterations: usize,
}

impl WarmupRunner {
    pub fn new(iterations: usize) -> Self {
        WarmupRunner { iterations }
    }

    pub async fn run<F, Fut>(&self, mut f: F) -> anyhow::Result<()>
    where
        F: FnMut() -> Fut,
        Fut: std::future::Future<Output = anyhow::Result<()>>,
    {
        tracing::debug!("Running {} warmup iterations", self.iterations);
        for i in 0..self.iterations {
            f().await?;
            if (i + 1) % (self.iterations / 10).max(1) == 0 {
                tracing::trace!("Warmup progress: {}/{}", i + 1, self.iterations);
            }
        }
        Ok(())
    }
}

/// Timer for high-precision measurements
#[derive(Clone)]
pub struct PrecisionTimer {
    start: std::time::Instant,
}

impl PrecisionTimer {
    pub fn start() -> Self {
        PrecisionTimer {
            start: std::time::Instant::now(),
        }
    }

    pub fn elapsed_nanos(&self) -> u64 {
        self.start.elapsed().as_nanos() as u64
    }

    pub fn elapsed_micros(&self) -> u64 {
        self.start.elapsed().as_micros() as u64
    }

    pub fn elapsed_millis(&self) -> u64 {
        self.start.elapsed().as_millis() as u64
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_statistics() {
        let samples = vec![100, 110, 120, 130, 140, 150, 160, 170, 180, 190];
        let stats = Statistics::from_samples(&samples);

        assert_eq!(stats.min, 100);
        assert_eq!(stats.max, 190);
        assert!(stats.mean > 140.0 && stats.mean < 150.0);
        assert!(stats.stddev > 0.0);
    }

    #[test]
    fn test_empty_samples() {
        let stats = Statistics::from_samples(&[]);
        assert_eq!(stats.count, 0);
        assert_eq!(stats.mean, 0.0);
    }
}
