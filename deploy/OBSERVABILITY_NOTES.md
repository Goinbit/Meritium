# Meritium Observability — 路径选型笔记

> **2026-04-15**,M7 Day 6 写入。此文档记录 Prometheus/Grafana 观察性栈的当前状态
> 和几个选型方案,以便 Day 8+ 运行时根据实际情况决定。

---

## 现状(Day 6)

`deploy/prometheus.yml` 三处 scrape target:`meritium-node-1:9100` / `-2:9100` / `-3:9100`。

**但是**:`monad-node` 的 Rust 代码里没有任何 HTTP `/metrics` 端点监听这些端口。
`monad-node/src/cli.rs` 只暴露 `--otel_endpoint`(OpenTelemetry OTLP push)和
`--record_metrics_interval_seconds`。

换句话说,如果现在原样 `docker-compose up`,Prometheus 会无限重试这三个 target,
Grafana dashboard 将永远无数据可画。

---

## 选型(Day 8+ 决定)

### 方案 A — OpenTelemetry Collector 作中转(推荐)

**架构:** `monad-node --otel-endpoint=http://otel-collector:4317` → `otel-collector`
运行 Prometheus exporter(`prometheusremotewrite` 或 `prometheus` exporter)暴露
在 `otel-collector:8889/metrics` → Prometheus 从 `otel-collector:8889` 拉。

**工作量:** `docker-compose.yml` 加一个 `otel-collector` 服务(官方镜像 `otel/opentelemetry-collector-contrib`),
写 ~20 行 collector 配置 YAML,把 `prometheus.yml` 里的 3 个 `meritium-node-*:9100`
合并成单个 `otel-collector:8889` target。

**优点:** 不需要 patch monad-bft 上游代码。跟 Monad 社区的 OTLP 推送模式保持对齐。
**缺点:** 多了一个中转组件。metric 名字经过 OTel 再映射到 Prometheus,命名可能不直观。

### 方案 B — 删 dangling scrape targets,等上游

**操作:** 从 `prometheus.yml` 注释或删除 `meritium-node-*:9100` 三个 job。
保留 `prometheus` 和 `cadvisor` 两个能正常抓的 target。

**优点:** 零复杂度,立即停掉无用的重试。
**缺点:** 共识层 metric 完全看不到(只有容器资源)。Grafana dashboard 的
`monad_consensus_*` 面板会空。

### 方案 C — 给 monad-node 本地 patch prometheus_exporter

**操作:** 在 `monad-node/src/main.rs` 加一个 `prometheus_exporter` crate,
按 `NODE_METRICS_PORT` 启动 `/metrics` HTTP 服务器。导出 `monad_consensus_*` 等
已有的内部计数器。

**优点:** 最直接,metric 名字可控。
**缺点:** 要改 monad-bft 上游代码,给 M9 的 upstream PR 增加范围。违反 Day 5 已确立的
"不污染 G1 测试绿状态"原则。不推荐。

---

## 决策时点

**等 Day 8 `docker buildx build` 完成 + Day 9 首次 `docker-compose up meritium-node-1`
跑起来之后再选。** 届时可以:

1. 从节点日志看 OTLP 实际 push 了什么 metric 名
2. 决定方案 A 的 OTel Collector 配置
3. 在 Grafana dashboard JSON 里用 `sed` 把占位 query(`monad_consensus_block_number`)
   换成实际 metric 名

在此之前,Day 6–7 的 Grafana dashboard 和 alert rule **按占位名写**,注释清楚
哪些 query 需要 Day 9 回填。

---

## 相关文件

- `deploy/prometheus.yml` — scrape 配置(目前含 3 个 dangling target)
- `deploy/grafana/dashboards/meritium.json` — 既有 6 面板 dashboard
- `deploy/grafana/dashboards/meritium-m7.json` — M7 新增 4 面板(Day 6 D6-B)
- `deploy/prometheus-rules/meritium-alerts.yml` — alert 规则(Day 6 D6-C)
- `monad-fork/monad-bft/monad-node/src/cli.rs` — `--otel-endpoint` 定义
