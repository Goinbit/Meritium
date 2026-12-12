// Copyright (C) 2026 Meritium contributors.
// SPDX-License-Identifier: GPL-3.0-or-later

//! P0-08: Metrics exporter for TaskRewardSignal indexer.
//!
//! Bridges [`crate::TaskRewardSignalIndexMetrics`] to observability backends:
//!
//! * **Prometheus text** — HTTP GET `/metrics` endpoint (for scraping)
//! * **OTLP/HTTP JSON** — push to OTLP collector (for `--otel-endpoint` style)
//!
//! The exporter is intentionally decoupled: it serializes metrics on demand
//! and sends them via HTTP. No background threads — call `export()` from
//! your monitoring loop.

use std::time::Duration;

use crate::TaskRewardSignalIndexMetrics;

/// Configuration for the metrics exporter.
#[derive(Debug, Clone)]
pub struct MetricsExporterConfig {
    /// OTLP/HTTP endpoint URL (e.g. `http://otel-collector:4318/v1/metrics`).
    pub otlp_endpoint: Option<String>,
    /// Prometheus text exposition is always available via `to_prometheus()`.
    /// This flag enables the optional HTTP server for `/metrics` scraping.
    pub prometheus_port: Option<u16>,
    /// HTTP request timeout for OTLP export.
    pub http_timeout: Duration,
    /// Service name for OTLP resource attributes.
    pub service_name: String,
}

impl Default for MetricsExporterConfig {
    fn default() -> Self {
        Self {
            otlp_endpoint: None,
            prometheus_port: None,
            http_timeout: Duration::from_secs(5),
            service_name: "meritium-indexer".to_string(),
        }
    }
}

/// Exporter for indexer metrics (P0-08).
///
/// Usage:
/// ```ignore
/// let config = MetricsExporterConfig {
///     otlp_endpoint: Some("http://localhost:4318/v1/metrics".into()),
///     ..Default::default()
/// };
/// let exporter = MetricsExporter::new(config);
/// exporter.export(&metrics)?; // push to OTLP
/// let text = exporter.to_prometheus(&metrics); // for /metrics endpoint
/// ```
pub struct MetricsExporter {
    config: MetricsExporterConfig,
    client: reqwest::blocking::Client,
}

impl MetricsExporter {
    pub fn new(config: MetricsExporterConfig) -> Self {
        let client = reqwest::blocking::Client::builder()
            .timeout(config.http_timeout)
            .build()
            .unwrap_or_default();
        Self { config, client }
    }

    /// Push metrics to OTLP/HTTP endpoint (P0-08).
    ///
    /// Returns `Ok(bytes_sent)` on success. Does not retry — use
    /// `retry_with_backoff` at the call site if needed.
    pub fn export(
        &self,
        metrics: &TaskRewardSignalIndexMetrics,
    ) -> Result<usize, MetricsExportError> {
        let Some(ref endpoint) = self.config.otlp_endpoint else {
            return Err(MetricsExportError::NotConfigured);
        };

        let payload = metrics.to_otlp_json();
        let json_str = serde_json::to_string(&payload)
            .map_err(|e| MetricsExportError::Serialization(e.to_string()))?;
        let bytes = json_str.len();

        let response = self
            .client
            .post(endpoint)
            .header("Content-Type", "application/json")
            .body(json_str)
            .send()
            .map_err(|e| MetricsExportError::Http(e.to_string()))?;

        if !response.status().is_success() {
            return Err(MetricsExportError::Http(format!(
                "OTLP endpoint returned {}",
                response.status()
            )));
        }

        Ok(bytes)
    }

    /// Generate Prometheus text exposition (for HTTP /metrics endpoint).
    pub fn to_prometheus(&self, metrics: &TaskRewardSignalIndexMetrics) -> String {
        metrics.to_prometheus()
    }

    /// Generate OTLP/JSON payload (for custom transport).
    pub fn to_otlp_json(&self, metrics: &TaskRewardSignalIndexMetrics) -> serde_json::Value {
        metrics.to_otlp_json()
    }

    /// Get the configured service name.
    pub fn service_name(&self) -> &str {
        &self.config.service_name
    }
}

/// Errors from metrics export.
#[derive(Debug)]
pub enum MetricsExportError {
    /// No OTLP endpoint configured.
    NotConfigured,
    /// Serialization failure.
    Serialization(String),
    /// HTTP request failure.
    Http(String),
}

impl std::fmt::Display for MetricsExportError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::NotConfigured => write!(f, "no OTLP endpoint configured"),
            Self::Serialization(e) => write!(f, "serialization failed: {e}"),
            Self::Http(e) => write!(f, "HTTP export failed: {e}"),
        }
    }
}

impl std::error::Error for MetricsExportError {}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn exporter_to_prometheus_contains_series() {
        let exporter = MetricsExporter::new(MetricsExporterConfig::default());
        let mut m = TaskRewardSignalIndexMetrics::default();
        m.blocks_indexed = 5;
        m.logs_seen = 20;

        let text = exporter.to_prometheus(&m);
        assert!(text.contains("meritium_indexer_blocks_indexed 5"));
        assert!(text.contains("meritium_indexer_logs_seen 20"));
    }

    #[test]
    fn exporter_to_otlp_json_valid() {
        let exporter = MetricsExporter::new(MetricsExporterConfig::default());
        let m = TaskRewardSignalIndexMetrics::default();

        let json = exporter.to_otlp_json(&m);
        assert!(json.get("resourceMetrics").is_some());
    }

    #[test]
    fn exporter_export_without_endpoint_fails() {
        let exporter = MetricsExporter::new(MetricsExporterConfig::default());
        let m = TaskRewardSignalIndexMetrics::default();

        let result = exporter.export(&m);
        assert!(matches!(result, Err(MetricsExportError::NotConfigured)));
    }

    #[test]
    fn exporter_config_defaults() {
        let config = MetricsExporterConfig::default();
        assert!(config.otlp_endpoint.is_none());
        assert!(config.prometheus_port.is_none());
        assert_eq!(config.service_name, "meritium-indexer");
        assert_eq!(config.http_timeout, Duration::from_secs(5));
    }
}
