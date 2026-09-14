# Meritium 三级审计流水线 / Three-Level Audit Pipeline

## 概述 / Overview

Meritium 的 OpenClaw Skill 安装需要经过三级强制安全审计，确保 Agent 不会危害链的安全。

Meritium enforces a three-level mandatory security audit for OpenClaw Skill installations to ensure Agents cannot compromise blockchain security.

## 三级审计流程 / Three-Level Audit Process

### Level 1: 静态代码扫描 / Static Code Scanning (~100-500ms)

**工具 / Tool:** `skill-scanner.ts`

**扫描内容 / Scanning:**
- 危险 API 调用 (eval, exec, fs.write, child_process, net.connect)
- 权限越界 (访问非授权路径、敏感环境变量)
- 依赖安全 (已知漏洞包检测，对标 npm audit)
- 代码复杂度 (圈复杂度过高警告)
- 硬编码密钥/私钥检测

**输出 / Output:**
- 发现列表 (Finding[] with severity: INFO | LOW | MEDIUM | HIGH | CRITICAL)
- 权限声明 (Permission[] with name, level, scope)
- 风险分数 (0-100, 分数 ≥ 80 = 自动拒绝)
- Level 1 通过/失败

**自动拒绝条件 / Auto-Reject Conditions:**
```
if (riskScore >= 80) → REJECT
if (findings.some(f => f.severity === 'CRITICAL')) → REJECT
```

---

### Level 2: 沙箱行为分析 (~5-30秒)

**工具 / Tool:** `sandbox-analyzer.ts`

**运行时监控 / Runtime Monitoring:**
- **网络请求** - 记录所有 HTTP/HTTPS 请求
  - 检测到非白名单域名→ HIGH 风险
  - 检测到数据外泄模式→ CRITICAL 风险

- **文件操作** - 监控读写删除
  - 访问敏感目录 (/root, ~/.ssh)→ HIGH 风险
  - 写入系统目录→ CRITICAL 风险

- **资源使用** - 监测内存、CPU、时间
  - 内存溢出→ MEDIUM 风险
  - CPU 一直占用 100%→ HIGH 风险
  - 执行超时 (>30秒)→ MEDIUM 风险

**输出 / Output:**
- 网络请求列表 (url, method, status, responseTime)
- 文件操作列表 (path, operation, allowed)
- 内存峰值 (MB)
- CPU 总时间 (ms)
- 违规列表 (违反规则的行为)

**自动拒绝条件 / Auto-Reject Conditions:**
```
if (violations.some(v => v.severity === 'CRITICAL')) → REJECT
if (memoryPeak > maxMemory) → REJECT
```

---

### Level 3: 人工审核 / Human Review (~1-24小时)

**强制人工审核条件 / Manual Review Required If:**
1. Level 1 分数 ≥ 60 (HIGH 风险)
2. 请求高权限 (network write, filesystem write, crypto)
3. Level 2 有 HIGH 或更高严重性违规
4. 代码来自未认可的作者
5. 审核者主观判断需要深度检查

**人工审核清单 / Review Checklist:**
- [ ] 代码质量无明显问题 / Code quality is acceptable
- [ ] 没有明显恶意意图 / No obvious malicious intent
- [ ] 权限声明合理且必要 / Permissions are justified and necessary
- [ ] 文档完整清晰 / Documentation is complete and clear
- [ ] 依赖库都是可信来源 / Dependencies are from trusted sources

**输出 / Output:**
- 审核 ID (review ID for tracking)
- 批准/拒绝决定
- 审核留言 (评论和建议)
- 审核人签署

---

## 完整审计流水线 / Complete Audit Pipeline

```
┌─────────────────────┐
│   Skill 提交        │
│  (skill.tar.gz)     │
└──────────┬──────────┘
           │
           ▼
┌──────────────────────────┐
│  L1: 静态代码扫描        │
│  (risk_score)            │
└──────────┬───────────────┘
           │
      ┌────┴──────────┐
      │               │
    score ≥ 80?    score < 80?
      │               │
      ▼               ▼
   [REJECT]      ┌──────────────────┐
                 │ L2: 沙箱分析      │
                 │ (behavior check)  │
                 └────────┬──────────┘
                          │
                   ┌──────┴──────┐
                   │             │
            critical_found?   pass?
                   │             │
                   ▼             ▼
                [REJECT]    ┌─────────────┐
                            │ 需要L3审核？ │
                            └────┬────────┘
                                 │
                         ┌───────┴────────┐
                         │                │
                      需要            不需要
                         │                │
                         ▼                ▼
                    ┌──────────┐     [APPROVED]
                    │ L3: 人工 │
                    │   审核   │
                    └────┬─────┘
                         │
                    ┌────┴────┐
                    │          │
                 批准      拒绝
                    │          │
                    ▼          ▼
              [APPROVED]   [REJECTED]
```

---

## API 使用示例 / API Usage Examples

### 执行完整审计 / Run Complete Audit

```typescript
import { AuditPipeline, shouldPass } from '@meritium/audit-tools';

const pipeline = new AuditPipeline();

// 审计一个 Skill
const report = await pipeline.auditSkill('/path/to/skill.tar.gz', {
  level1: { enableCVECheck: true },
  level2: { timeout: 30000, maxMemory: 512 },
  level3: { forceManualReview: false }
});

// 检查是否通过
if (shouldPass(report)) {
  console.log('✓ Skill 已批准 / Skill approved');
  // 可以安装 Skill
} else {
  console.log('✗ Skill 被拒绝 / Skill rejected');
  console.log('原因 / Reason:', report.manualReviewReasons);
}
```

### 获取审计历史 / Get Audit History

```typescript
const reports = await pipeline.listAuditReports();

for (const report of reports) {
  console.log(`${report.skillName}: ${report.riskLevel} (score: ${report.score})`);
}
```

### 生成审计报告 / Generate Report

```typescript
import { AuditPipeline, ReportFormat } from '@meritium/audit-tools';

const pipeline = new AuditPipeline();
const report = await pipeline.auditSkill('/path/to/skill');

// 导出不同格式的报告
await pipeline.exportReport(report, {
  format: 'html',
  includeDetails: true,
  includeRecommendations: true,
  outputPath: './audit-report.html'
});
```

---

## 配置选项 / Configuration Options

### Level 1 配置

```typescript
interface Level1Config {
  enableCVECheck?: boolean;        // 启用 CVE 漏洞检查 (default: true)
  ignoredRules?: string[];         // 忽略特定规则 (default: [])
}
```

### Level 2 配置

```typescript
interface Level2Config {
  timeout?: number;                // 沙箱执行超时 (ms, default: 30000)
  maxMemory?: number;              // 最大内存使用 (MB, default: 512)
  maxCpuUsage?: number;            // 最大 CPU 使用率 (%, default: 90)
  allowedDomains?: string[];       // 白名单域名 (default: ['localhost'])
  allowedPaths?: string[];         // 白名单路径 (default: [])
}
```

### Level 3 配置

```typescript
interface Level3Config {
  forceManualReview?: boolean;     // 强制所有 Skill 都进行人工审核 (default: false)
  reviewerEmail?: string;          // 审核者邮箱 (用于通知)
}
```

---

## 风险分数计算 / Risk Score Calculation

风险分数 = 加权风险和 / 100

```
Risk Score Breakdown:
┌────────────────────┬──────────┬───────────┐
│ 风险类别           │ 发现数   │ 权重      │
├────────────────────┼──────────┼───────────┤
│ CRITICAL findings  │    1     │ 40        │
│ HIGH findings      │    2     │ 15        │
│ MEDIUM findings    │    3     │ 5         │
│ LOW findings       │    5     │ 1         │
│ INFO findings      │   10     │ 0.1       │
│ 高权限声明         │    2     │ 10        │
│ 已知漏洞包         │    1     │ 30        │
└────────────────────┴──────────┴───────────┘

Final Score = min(max(accumulated_risk), 100)

Level 分类:
0-30:   LOW (绿色)
31-60:  MEDIUM (黄色)
61-79:  HIGH (橙色)
80-100: CRITICAL (红色)
```

---

## VRF 随机抽查集成 / VRF Random Sampling Integration

审计工具可与 Meritium 的 VRF 随机审计集成：

```rust
// 在 Meritium 引擎中，每个 Epoch 约 3% 的 Agent 被选中进行深度代码审计
// 使用相同的审计工具对历史部署的 Skill 进行重新审核

let vrf_selection = should_audit(&vrf_proof, 0.03);
if vrf_selection {
  // 对这个 Agent 的所有已部署 Skill 进行 L1-L3 审计
  let skills = fetch_agent_skills(agent_id);
  for skill in skills {
    pipeline.auditSkill(skill).await?;
  }
}
```

---

## 最佳实践 / Best Practices

### 开发者指南 / For Developers

1. **编写可审计的代码**
   - 避免使用危险 API (eval, exec)
   - 明确声明需要的权限
   - 提供清晰的代码注释和文档

2. **依赖管理**
   - 定期更新依赖
   - 使用 `npm audit` 检查漏洞
   - 尽量使用官方、维护良好的包

3. **测试覆盖**
   - 编写单元测试
   - 手动测试所有权限路径
   - 在沙箱环境中验证行为

### 审核者指南 / For Reviewers

1. **充分时间**
   - 至少花 15 分钟审读代码
   - 理解每个权限的用途
   - 查证关键依赖的安全记录

2. **红旗检查**
   - 混淆/压缩的代码
   - 很少或没有文档
   - 来自未知作者的代码
   - 涉及财务或私钥的操作

3. **文档记录**
   - 清楚记录批准理由
   - 列出任何条件或限制
   - 如果有疑虑，拒绝

---

## 故障排查 / Troubleshooting

### 问题: L1 扫描误报很多

**解决方案:**
- 检查 `ignoredRules` 配置，排除不适用的规则
- 确认依赖列表已更新 (npm audit fix)

### 问题: L2 沙箱超时

**解决方案:**
- 增加 `timeout` 配置 (最多 60 秒)
- 检查是否有死循环或 I/O 阻塞

### 问题: L3 审核卡住

**解决方案:**
- 确保审核者邮箱配置正确
- 检查通知系统是否正常工作
- 设置 SLA 以加快审核流程

---

## 相关文档 / Related Documentation

- [Meritium CLAUDE.md](../../CLAUDE.md) - 项目总体架构
- [安全政策](../reports/SECURITY_POLICY.md) - 详细安全规范
- [Skill 开发指南](../../docs/SKILL_DEVELOPMENT.md) - 如何编写安全的 Skill

---

**最后更新 / Last Updated:** 2026-04-01
**维护者 / Maintainer:** Meritium QA Squad
