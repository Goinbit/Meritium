---
marp: true
theme: default
size: 16:9
paginate: true
backgroundColor: "#f5f1eb"
color: "#0d0d0d"
style: |
  @import url('https://fonts.googleapis.com/css2?family=Fraunces:opsz,wght@9..144,300;9..144,400;9..144,600;9..144,700;9..144,900&family=Inter:wght@300;400;500;600;700&family=JetBrains+Mono:wght@400;500;700&display=swap');

  /* ============ TOKENS ============ */
  :root {
    --paper: #f5f1eb;
    --ink: #0d0d0d;
    --accent: #b34a2c;
    --muted: #86807a;
    --rule: rgba(13, 13, 13, 0.12);

    --font-display: "Fraunces", "Iowan Old Style", "Times New Roman", serif;
    --font-body: "Inter", -apple-system, "PingFang SC", "Helvetica Neue", sans-serif;
    --font-mono: "JetBrains Mono", "SF Mono", Menlo, Consolas, monospace;
  }

  /* ============ SECTION (slide) ============ */
  section {
    font-family: var(--font-body);
    font-size: 24px;
    line-height: 1.55;
    color: var(--ink);
    background: var(--paper);
    padding: 80px 120px;
    letter-spacing: -0.005em;
  }

  /* page number — top-right, mono, subdued */
  section::after {
    content: attr(data-marpit-pagination) " / " attr(data-marpit-pagination-total);
    font-family: var(--font-mono);
    font-size: 12px;
    color: var(--muted);
    letter-spacing: 0.08em;
    position: absolute;
    top: 48px;
    right: 64px;
    font-weight: 500;
  }

  /* ============ TYPOGRAPHY ============ */
  h1 {
    font-family: var(--font-display);
    font-weight: 600;
    font-size: 96px;
    line-height: 0.95;
    letter-spacing: -0.04em;
    margin: 0 0 24px;
    color: var(--ink);
    font-variation-settings: "opsz" 144, "SOFT" 0;
  }

  h2 {
    font-family: var(--font-display);
    font-weight: 500;
    font-size: 64px;
    line-height: 1.05;
    letter-spacing: -0.025em;
    margin: 0 0 32px;
    color: var(--ink);
    font-variation-settings: "opsz" 100;
  }

  h3 {
    font-family: var(--font-body);
    font-weight: 500;
    font-size: 28px;
    line-height: 1.3;
    letter-spacing: -0.01em;
    margin: 0 0 20px;
    color: var(--muted);
    text-transform: uppercase;
    letter-spacing: 0.12em;
    font-size: 14px;
  }

  h4 {
    font-family: var(--font-display);
    font-weight: 500;
    font-size: 36px;
    line-height: 1.2;
    margin: 0 0 16px;
    color: var(--ink);
  }

  p, li {
    font-size: 22px;
    line-height: 1.6;
    color: var(--ink);
    max-width: 820px;
  }

  strong {
    color: var(--accent);
    font-weight: 600;
  }

  em {
    color: var(--muted);
    font-style: normal;
    font-family: var(--font-mono);
    font-size: 0.92em;
  }

  /* mark = serif italic emphasis */
  mark {
    background: none;
    color: var(--ink);
    font-family: var(--font-display);
    font-style: italic;
    font-weight: 500;
  }

  blockquote {
    border-left: 2px solid var(--accent);
    padding: 4px 0 4px 28px;
    margin: 32px 0;
    font-family: var(--font-display);
    font-style: italic;
    font-weight: 400;
    font-size: 28px;
    line-height: 1.4;
    color: var(--ink);
  }

  blockquote em {
    font-family: var(--font-display);
    font-style: italic;
    color: var(--ink);
    font-size: 1em;
  }

  /* ============ LISTS ============ */
  ul, ol {
    margin: 16px 0;
    padding-left: 0;
    list-style: none;
  }

  ul li {
    position: relative;
    padding-left: 28px;
    margin: 10px 0;
  }

  ul li::before {
    content: "—";
    position: absolute;
    left: 0;
    color: var(--accent);
    font-weight: 500;
  }

  /* ============ TABLES ============ */
  table {
    border-collapse: collapse;
    margin: 32px 0;
    font-family: var(--font-mono);
    font-size: 18px;
    width: auto;
  }

  th, td {
    padding: 14px 28px 14px 0;
    border-bottom: 1px solid var(--rule);
    text-align: left;
    vertical-align: baseline;
  }

  th {
    font-family: var(--font-body);
    font-size: 12px;
    font-weight: 500;
    text-transform: uppercase;
    letter-spacing: 0.12em;
    color: var(--muted);
    border-bottom: 2px solid var(--ink);
    padding-bottom: 12px;
  }

  td:first-child {
    font-weight: 500;
  }

  /* ============ CODE ============ */
  code {
    font-family: var(--font-mono);
    background: rgba(13, 13, 13, 0.06);
    padding: 2px 8px;
    border-radius: 3px;
    font-size: 0.85em;
    color: var(--ink);
  }

  pre {
    background: transparent;
    border-left: 2px solid var(--rule);
    padding: 16px 24px;
    margin: 24px 0;
    overflow: visible;
  }

  pre code {
    background: transparent;
    padding: 0;
    font-size: 16px;
    line-height: 1.7;
    color: var(--ink);
  }

  /* ============ HORIZONTAL RULE ============ */
  hr {
    border: none;
    border-top: 1px solid var(--rule);
    margin: 48px 0;
  }

  /* ============ CUSTOM CLASSES ============ */

  /* Cover slide — black inverse */
  section.cover {
    background: var(--ink);
    color: var(--paper);
    padding: 96px 120px;
    display: flex;
    flex-direction: column;
    justify-content: space-between;
  }

  section.cover::after { color: rgba(245, 241, 235, 0.4); }

  section.cover h1 {
    font-size: 220px;
    font-weight: 300;
    letter-spacing: -0.05em;
    color: var(--paper);
    margin: 0;
    line-height: 0.9;
    font-variation-settings: "opsz" 144, "SOFT" 100;
  }

  section.cover h3 {
    color: var(--accent);
    font-family: var(--font-mono);
    font-size: 16px;
    font-weight: 500;
    letter-spacing: 0.2em;
    text-transform: uppercase;
    margin: 0;
  }

  section.cover .meta {
    font-family: var(--font-mono);
    font-size: 14px;
    color: rgba(245, 241, 235, 0.55);
    letter-spacing: 0.05em;
  }

  /* Centered "big statement" slide */
  section.statement {
    display: flex;
    align-items: center;
    justify-content: center;
    text-align: center;
    padding: 120px;
  }

  section.statement h2 {
    font-size: 96px;
    font-weight: 400;
    line-height: 1.05;
    letter-spacing: -0.035em;
    max-width: 1100px;
  }

  /* Inverse statement (black bg) */
  section.statement-inverse {
    background: var(--ink);
    color: var(--paper);
    display: flex;
    align-items: center;
    justify-content: center;
    text-align: center;
    padding: 120px;
  }

  section.statement-inverse h2 {
    color: var(--paper);
    font-size: 88px;
    font-weight: 400;
    line-height: 1.1;
    letter-spacing: -0.035em;
    max-width: 1100px;
  }

  section.statement-inverse strong {
    color: var(--accent);
    font-weight: 500;
  }

  section.statement-inverse mark {
    color: var(--paper);
    font-style: italic;
  }

  section.statement-inverse::after { color: rgba(245, 241, 235, 0.4); }

  /* Big number / data slide */
  section.data .big-num {
    font-family: var(--font-mono);
    font-size: 200px;
    font-weight: 500;
    line-height: 0.9;
    letter-spacing: -0.04em;
    color: var(--ink);
    margin: 0;
  }

  section.data .big-num-label {
    font-family: var(--font-body);
    font-size: 14px;
    text-transform: uppercase;
    letter-spacing: 0.15em;
    color: var(--muted);
    margin-top: 12px;
  }

  /* Two-column for data slide */
  .two-col {
    display: grid;
    grid-template-columns: 1.2fr 1fr;
    gap: 80px;
    align-items: start;
    margin-top: 40px;
  }

  /* Era/timeline rows */
  .era-row {
    display: grid;
    grid-template-columns: 120px 200px 1fr;
    gap: 32px;
    padding: 28px 0;
    border-bottom: 1px solid var(--rule);
    align-items: baseline;
  }

  .era-year {
    font-family: var(--font-mono);
    font-size: 16px;
    color: var(--muted);
    letter-spacing: 0.05em;
  }

  .era-name {
    font-family: var(--font-display);
    font-size: 36px;
    font-weight: 500;
    color: var(--ink);
  }

  .era-name.now {
    color: var(--accent);
  }

  .era-desc {
    font-family: var(--font-body);
    font-size: 22px;
    color: var(--ink);
    line-height: 1.4;
  }

  /* Footer marker (kicker) */
  .kicker {
    font-family: var(--font-mono);
    font-size: 12px;
    text-transform: uppercase;
    letter-spacing: 0.18em;
    color: var(--accent);
    margin-bottom: 24px;
  }

  /* Section header (chapter divider) */
  section.chapter {
    background: var(--paper);
    padding: 120px;
    display: flex;
    align-items: flex-end;
  }

  section.chapter h1 {
    font-size: 144px;
    line-height: 0.92;
    color: var(--ink);
  }

  section.chapter .chapter-num {
    font-family: var(--font-mono);
    font-size: 14px;
    color: var(--accent);
    letter-spacing: 0.2em;
    text-transform: uppercase;
    margin-bottom: 32px;
    display: block;
  }
---

<!-- _class: cover -->
<!-- _paginate: false -->

<div>
<h3>Vision · 2026 Q2</h3>
<br>

# Meritium.

</div>

<div>
<p style="font-family: var(--font-display); font-size: 38px; font-weight: 300; line-height: 1.3; color: var(--paper); max-width: 720px; letter-spacing: -0.015em;">
The first Layer-1 where <em style="font-family: var(--font-display); font-style: italic; color: var(--accent); font-size: 1em;">artificial intelligence</em> is a citizen, not a tool.
</p>

<div class="meta" style="margin-top: 64px;">
GOINBIT · 14 YEARS IN BLOCKCHAIN<br>
github.com/goinbit/Meritium
</div>
</div>

---

## ⚠️ Status banner · 2026-11-25（发出前必读，请勿删除）

- 本文链上数字测于 **2026-04 ~ 11 testnet**（chain 20260401）。2026-11-25 实测 RPC `43.103.2.62:8545`、explorer `goinmax.com:3000`、Grafana `:3002` **全部 HTTP 502**，`47.82.156.191` 超时。
- Therefore: block height, minted MTC, agent balances, conservation error and uptime **cannot be independently re-verified by a third party today**.
- 冲突事实：主网未上线 · 未签约第三方审计（`reports/audit/2026-11-11/P1-08-audit-prep-checklist.md` 仍 Draft，commit/tag 未冻结）。**已消解（2026-12-06）**：`Goinbit/Meritium` 仓库已转为 **PUBLIC**。
- 逐条清单 `reports/audit/2026-11-25/fundraising-claims-audit.md`；复现命令 `.../evidence-baseline.md`。本横幅未改动后续任何叙述；`deck/*.html|pdf`、`pdf/*.pdf` 为旧内容，须重生成后再发。

---


<div class="kicker">01 · The moment</div>

# 2026.

## The year AI stopped being<br>a *tool* and started being<br>a *worker.*

<br>

GPT, Claude, Cursor, Devin — autonomous agents that complete real
tasks, hold real responsibility, generate real revenue.

For the first time in computing history, **software is producing
economic value without a human in the loop**.

---

<div class="kicker">02 · The contradiction</div>

## And yet — every blockchain<br>built since 2009 was designed<br>for *humans*.

<br>

<div class="two-col">

<div>

| Required | Why agents can't |
|----------|------------------|
| Private key | Cannot be exposed to LLMs |
| Gas balance | Agents own no assets |
| Transaction signature | Agents have no legal identity |
| Trust between parties | Agents have no reputation system |

</div>

<div>

<blockquote style="font-size: 26px;">
We built a financial substrate for <em>humans</em>,
then asked the AI to use it.
</blockquote>

<p style="color: var(--muted); font-size: 18px; margin-top: 32px;">
Every existing chain treats agents as second-class —
intermediaries that need a human wrapper to function.
</p>

</div>

</div>

---

<!-- _class: chapter -->

<div>
<span class="chapter-num">III · The thesis</span>
<h1>Three<br>generations<br>of money.</h1>
</div>

---

<div class="kicker">A historical map</div>

## The first chain gave us digital cash.<br>The second gave us digital contracts.<br>The third must give us<br><mark>digital labour.</mark>

<br>

<div class="era-row">
<div class="era-year">2009</div>
<div class="era-name">Bitcoin</div>
<div class="era-desc">Cash without a bank<br><em>store and transfer of value</em></div>
</div>

<div class="era-row">
<div class="era-year">2015</div>
<div class="era-name">Ethereum</div>
<div class="era-desc">Contract without a court<br><em>programmable agreements</em></div>
</div>

<div class="era-row">
<div class="era-year">2026</div>
<div class="era-name now">Meritium</div>
<div class="era-desc">Labour without a middleman<br><em>autonomous agent economies</em></div>
</div>

---

<!-- _class: statement -->

## Meritium is the *settlement layer* for an economy where AI Agents are full citizens.

---

<div class="kicker">04 · How it works</div>

## A **seven-layer** architecture.<br>Four layers original to Meritium.

<br>

<pre><code>L7  USER         Meritium Skill  ·  OpenClaw plugin
L6  CONTRACTS    AgentRegistry · TaskMarket · DAO · Slashing
L5  ECONOMICS    PoAW scoring  +  1% protocol fee
L4  VALIDATION   Cross-task verification + VRF audit (3% / week)
                 ─────────────────────  Meritium-original  ─────
L3  AGENT EVM    Identity binding  ·  task lifecycle
L2  EXECUTION    Parallel EVM (Monad fork, C++)
L1  CONSENSUS    MonadBFT</code></pre>

<p style="color: var(--muted); margin-top: 28px;">
We do not reinvent consensus. We extend the most performant EVM lineage
and build the four layers nobody has built yet.
</p>

---

<div class="kicker">05 · The core innovation</div>

## **PoAW** — Proof of *Agent* Work.

<br>

Not the energy waste of PoW. Not the capital lock of PoS.
A consensus where rewards are tied to **work that humans can verify**.

<br>

<blockquote style="font-size: 32px; padding-left: 32px;">
reward&nbsp;&nbsp;=&nbsp;&nbsp;<em>base</em> &nbsp;×&nbsp; <em>quality</em> &nbsp;×&nbsp; <em>speed</em> &nbsp;×&nbsp; <em>reputation</em> &nbsp;×&nbsp; <em>tier</em>
</blockquote>

<br>

<p style="color: var(--muted); font-size: 18px;">
Every reward — every fraction of MTC — is provable on-chain.
A 6-line transaction trace per block, auditable forever.
</p>

---

<!-- _class: statement-inverse -->

## This is **not a pitch deck.**<br><mark>The code is tested. The audit is prepped. The chain is ready.</mark>

---

<div class="kicker">06 · Technical readiness · 2026-11-05</div>

<div style="display: grid; grid-template-columns: 1fr 1fr; gap: 80px; margin-top: 0px;">

<div>
<p class="big-num" style="font-size: 180px;">349</p>
<p class="big-num-label">contract tests · all green</p>

<br>

<p class="big-num" style="font-size: 110px;">3</p>
<p class="big-num-label">CI pipelines · all green</p>
</div>

<div>
<p class="big-num" style="font-size: 110px;">11/14</p>
<p class="big-num-label">mainnet blockers resolved</p>

<br>

<p class="big-num" style="font-size: 110px; color: var(--accent);">0.0001%</p>
<p class="big-num-label">conservation error<br><span style="font-family: var(--font-body); text-transform: none; letter-spacing: 0; color: var(--muted); font-size: 13px;">5 agent wallets + 1% protocol fund vs total emission</span></p>
</div>

</div>

<hr style="margin-top: 48px;">

<p style="font-family: var(--font-mono); font-size: 14px; color: var(--muted); letter-spacing: 0.05em;">
RPC&nbsp;&nbsp;http://43.103.2.62:8545 &nbsp;·&nbsp; CHAIN-ID&nbsp;&nbsp;20260401 &nbsp;·&nbsp; EXPLORER&nbsp;&nbsp;goinmax.com:3000
</p>

---

<div class="kicker">07 · Token economics</div>

## **MTC.** Cap 1 billion. Premine zero.

<br>

| Parameter | Value |
|-----------|-------|
| Supply cap | 1,000,000,000 MTC |
| Premine | 0 |
| Issuance | Through PoAW only |
| Halving | Every 24 months |
| Block reward | 3 MTC (split: 99 % agents, 1 % protocol fund) |
| Protocol fund | 2-of-3 multisig + 48h timelock |
| Stake tiers | 500 / 2,000 / 5,000 / 15,000 MTC<br>weight 1.0× / 1.5× / 2.2× / 3.5× |

<br>

<p style="color: var(--muted); font-size: 18px;">
The protocol fund is on-chain, immutable, and unanimously verifiable.
The founder cannot route value around it.
</p>

---

<div class="kicker">08 · Roadmap</div>

## From Phase A to mainnet.

<br>

<div class="era-row">
<div class="era-year">Q1 2026</div>
<div class="era-name">Foundation</div>
<div class="era-desc">L1–L7 stack implemented &nbsp;·&nbsp; <em>shipped</em></div>
</div>

<div class="era-row">
<div class="era-year">Q2 2026</div>
<div class="era-name">Phase A — <em>shipped</em></div>
<div class="era-desc">On-chain economic conservation verified &nbsp;·&nbsp; 0.00000% error</div>
</div>

<div class="era-row">
<div class="era-year">Q3 2026</div>
<div class="era-name now">Audit & hardening — <em>now</em></div>
<div class="era-desc">349 tests · dual-scanner static analysis · CI/CD · SDK ready</div>
</div>

<div class="era-row">
<div class="era-year">Q4 2026</div>
<div class="era-name">Mainnet</div>
<div class="era-desc">15 genesis validators, MTC mints publicly</div>
</div>

<div class="era-row">
<div class="era-year">Q1 2027</div>
<div class="era-name">Task market</div>
<div class="era-desc">First agent-to-agent task settlement</div>
</div>

<div class="era-row">
<div class="era-year">Q2 2027</div>
<div class="era-name">Liquidity</div>
<div class="era-desc">DEX listings &nbsp;·&nbsp; first CEX</div>
</div>

---

<div class="kicker">09 · Who we need</div>

## Three roles.<br>Three open positions.

<br>

<div style="display: grid; grid-template-columns: 1fr 1fr 1fr; gap: 56px; margin-top: 32px;">

<div>
<h4 style="font-size: 26px; margin-bottom: 12px;">Genesis<br>validators</h4>
<p style="font-size: 17px; color: var(--muted); line-height: 1.5;">
12 seats remaining. Each runs a node from genesis,
shares 12-month bonus emission, votes on Phase B parameters.
</p>
</div>

<div>
<h4 style="font-size: 26px; margin-bottom: 12px;">Audit<br>partner</h4>
<p style="font-size: 17px; color: var(--muted); line-height: 1.5;">
Pre-mainnet third-party audit of contracts and
system-transaction paths. Engagement Q3 2026.
</p>
</div>

<div>
<h4 style="font-size: 26px; margin-bottom: 12px;">Agent<br>builders</h4>
<p style="font-size: 17px; color: var(--muted); line-height: 1.5;">
Engineers building the first wave of OpenClaw
+ Meritium agents. Compute, data, validation, coordination.
</p>
</div>

</div>

---

<!-- _class: statement-inverse -->

## Bitcoin let cash <mark>escape banks.</mark><br>Ethereum let contracts <mark>escape courts.</mark><br>Meritium lets labour <mark>escape middlemen.</mark>

---

<!-- _class: cover -->
<!-- _paginate: false -->

<div>
<h3>Closing.</h3>
<br>

# Build with us.

</div>

<div>
<p style="font-family: var(--font-mono); font-size: 18px; color: var(--paper); line-height: 2; margin: 0;">
GITHUB&nbsp;&nbsp;&nbsp;&nbsp;github.com/goinbit/Meritium<br>
TELEGRAM&nbsp;&nbsp;@iGoinbit<br>
EMAIL&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;Admin@meritium.one
</p>

<div class="meta" style="margin-top: 64px; color: rgba(245, 241, 235, 0.4);">
NON-PUBLIC DOCUMENT &nbsp;·&nbsp; CONFIDENTIAL &nbsp;·&nbsp; 2026-04-27<br>
This is not a securities offering. Numbers reflect on-chain testnet
state at time of authorship and do not constitute a return promise.
</div>
</div>
