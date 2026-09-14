# Meritium Skill Security Audit Tools / Meritium Skill 安全审计工具

Complete three-level automated security audit pipeline for OpenClaw Skills on the Meritium blockchain.

完整的三级自动化安全审计流水线，用于 Meritium 区块链上的 OpenClaw Skills。

## Overview / 概述

The Meritium Skill Audit Tools provide a comprehensive, three-level security audit mechanism designed to protect Agent integrity and user safety:

Meritium Skill 审计工具提供了一个全面的三级安全审计机制，用于保护 Agent 完整性和用户安全：

### Three-Level Audit Pipeline

1. **Level 1: Static Code Scanning** (Automatic)
   - Source code pattern matching for known vulnerabilities
   - Permission detection (network, filesystem, crypto, etc.)
   - Dependency vulnerability checking
   - Pass/Fail: Instant feedback, ~400 lines of TypeScript

2. **Level 2: Sandbox Behavior Analysis** (Automatic)
   - Runtime behavior monitoring in isolated environment
   - Network call tracking and domain validation
   - File access monitoring
   - Resource usage (memory, CPU)
   - Anomaly detection (periodic requests, unauthorized writes, etc.)
   - Pass/Fail: Empirical evidence from actual execution

3. **Level 3: Manual Review** (Human Expert Review - Auto-flagged)
   - Automatic flagging for:
     - Network permission requests
     - Filesystem write permissions
     - Cryptographic operations
     - Process execution permissions
     - Medium/High severity findings from Level 1
     - Any anomalies from Level 2
   - Human experts review flagged Skills before approval

## Installation / 安装

```bash
npm install @meritium/audit-tools

# Or build from source
git clone https://github.com/meritium/meritium.git
cd meritium/audit/tools
npm install
npm run build
```

## Quick Start / 快速开始

### Run Complete Audit Pipeline

```bash
# Run full three-level audit
npx ts-node audit-pipeline.ts /path/to/skill ./audit-report.json

# Or using npm script
npm run audit:pipeline /path/to/skill ./audit-report.json
```

### Run Individual Audit Levels

```bash
# Level 1: Static Code Scanning
npm run audit:scan /path/to/skill

# Level 2: Sandbox Behavior Analysis
npm run audit:sandbox /path/to/skill
```

### Output

The audit produces:
- **JSON Report**: Structured audit results with all findings
- **HTML Report**: Human-readable dashboard with metrics
- **Audit Certificate**: For approved Skills
- **Recommendations**: For remediation if needed

## Usage Examples / 使用示例

### TypeScript API

```typescript
import { AuditPipeline } from '@meritium/audit-tools';

// Create pipeline
const pipeline = new AuditPipeline();

// Run full audit
const result = await pipeline.audit('/path/to/skill');

// Generate report
const report = pipeline.generateAuditReport(result);
pipeline.saveAuditReport(report, './audit-report.json');

// Get certificate
const certificate = pipeline.generateAuditCertificate(result);
console.log(certificate);
```

### Static Code Scanning

```typescript
import { SkillScanner } from '@meritium/audit-tools';

const scanner = new SkillScanner();
const result = await scanner.scan('/path/to/skill');

console.log(`Risk Level: ${result.riskLevel}`);
console.log(`Security Score: ${result.score}/100`);
console.log(`Pass Level 1: ${result.passLevel1}`);

// Generate human-readable report
const report = scanner.generateReport(result);
console.log(report);
```

### Sandbox Analysis

```typescript
import { SandboxAnalyzer, TestCase } from '@meritium/audit-tools';

const analyzer = new SandboxAnalyzer();
const testCases: TestCase[] = [
  {
    name: 'basic_test',
    description: 'Basic functionality test',
    input: { test: true },
    timeout: 5000,
  },
];

const report = await analyzer.analyze('/path/to/skill', testCases);

console.log(`Network Calls: ${report.networkCalls.length}`);
console.log(`Anomalies: ${report.anomalies.length}`);
console.log(`Pass Level 2: ${report.passLevel2}`);
```

## Audit Rules / 审计规则

### Level 1: Static Code Patterns

The scanner detects:
- Hardcoded private keys and secrets
- Unauthorized network requests (non-whitelisted domains)
- Filesystem escape attempts (writing outside sandbox)
- Access to sensitive system files
- Dynamic code execution (eval, Function)
- Process execution (spawn, exec)
- Browser storage access (localStorage, cookies)
- Dependency CVEs

### Level 2: Runtime Anomalies

The sandbox monitors:
- Network request patterns (periodic requests → data exfiltration risk)
- File access patterns (excessive reads)
- Unauthorized file writes (writes outside allowed paths)
- Unauthorized network calls (non-whitelisted domains)
- Memory usage (exceeds threshold)
- CPU usage (exceeds threshold)

### Level 3: Manual Review Triggers

A Skill automatically requires human review if:

**High-Risk Permissions:**
- Network requests (`network` permission)
- Filesystem writes (`filesystem` write)
- Cryptographic operations (`crypto` permission)
- Process execution (`process` permission)

**Static Analysis Findings:**
- Any MEDIUM or HIGH severity issues from Level 1
- Multiple LOW severity issues

**Runtime Anomalies:**
- Any anomalies from Level 2 execution
- HIGH severity anomalies

## Audit Report Format / 审计报告格式

```json
{
  "auditId": "AUDIT-1712345678-ABC123XYZ",
  "result": {
    "skillName": "example-skill",
    "skillVersion": "1.0.0",
    "status": "APPROVED|REJECTED|PENDING_MANUAL_REVIEW",
    "level1Result": { /* Static scan results */ },
    "level2Result": { /* Sandbox analysis results */ },
    "requiresManualReview": false,
    "manualReviewReasons": [],
    "overallRiskLevel": "LOW|MEDIUM|HIGH|CRITICAL",
    "overallScore": 92,
    "timestamp": "2024-01-15T10:30:00.000Z",
    "totalDuration": 45000,
    "recommendation": "Skill passes automated security checks..."
  },
  "detailedFindings": {
    "level1": { /* Detailed Level 1 findings */ },
    "level2": { /* Detailed Level 2 findings */ }
  },
  "approveCertificate": "MERITIUM SKILL SECURITY AUDIT CERTIFICATE..."
}
```

## Configuration / 配置

### Sandbox Configuration

```typescript
const analyzer = new SandboxAnalyzer({
  timeout: 30000,           // 30 seconds
  maxMemory: 512,           // 512 MB
  maxCpuUsage: 80,          // 80%
  allowedDomains: [
    'api.meritium.io',
    'localhost',
    '127.0.0.1',
  ],
  allowedPaths: [
    '/tmp',
    '/home',
    '/sandbox',
  ],
  maxNetworkCalls: 100,
});
```

## Security Considerations / 安全考量

### Skill Sandboxing
- Skills execute in isolated environments with limited resource access
- Network access restricted to whitelisted domains
- Filesystem access restricted to designated directories
- No access to cryptographic keys or environment secrets
- No process spawning capability

### Data Isolation
- User data never shared with Skill code
- Skill execution logs isolated per Skill
- Audit reports contain no sensitive user information

### Manual Review
- High-permission Skills reviewed by security experts
- Expert review process requires approval before installation
- Review results cached for repeated audit transparency

## Audit Results Interpretation / 审计结果解读

### Status Codes

- **APPROVED**: Passed all automated checks, safe to install
- **REJECTED**: Failed automated checks, security issues detected
- **PENDING_MANUAL_REVIEW**: Passed automated checks but needs human review

### Risk Levels

- **LOW** (Score 80-100): Minimal security concerns
- **MEDIUM** (Score 60-79): Some concerns requiring attention
- **HIGH** (Score 40-59): Significant security issues
- **CRITICAL** (Score < 40): Critical vulnerabilities must be fixed

### Recommendations

Each audit includes specific remediation recommendations:
- Remove hardcoded secrets
- Restrict permissions to minimum necessary
- Fix dependency vulnerabilities
- Address behavioral anomalies
- Improve error handling

## Development / 开发

### Build

```bash
npm run build
```

### Testing

```bash
npm test                  # Run all tests
npm run test:watch       # Watch mode
```

### Code Quality

```bash
npm run lint             # Check code style
npm run lint:fix         # Auto-fix style issues
```

## Troubleshooting / 故障排除

### Audit Hangs
- Check sandbox timeout configuration
- Verify Skill doesn't have infinite loops
- Check system resource availability

### False Positives
- Review findings with context
- Legitimate patterns may trigger rules
- Use manual review for nuanced cases

### Permission Errors
- Ensure audit tool has read access to Skill files
- Verify sandbox directory creation permissions
- Check system resource limits

## Best Practices / 最佳实践

1. **For Skill Developers:**
   - Run Level 1 scan during development
   - Minimize permissions requested
   - Avoid hardcoding secrets
   - Use only whitelisted APIs

2. **For Skill Reviewers:**
   - Review all Level 1 findings with developer
   - Run sandbox analysis with multiple test cases
   - Check network patterns carefully
   - Verify permission necessity

3. **For Platform Operators:**
   - Run full audit pipeline for all submissions
   - Maintain updated security rules
   - Track audit metrics over time
   - Periodic re-audit of installed Skills

## Contributing / 贡献

We welcome security researchers and developers to contribute:

- Report vulnerabilities responsibly
- Suggest new audit rules
- Improve detection accuracy
- Expand test coverage

## License / 许可

MIT License - See LICENSE file for details

## Support / 支持

- GitHub Issues: https://github.com/meritium/meritium/issues
- Documentation: https://meritium.io/docs
- Security Contact: security@meritium.io

---

**Meritium Skill Audit Tools v1.0.0**

Protecting Agent integrity and user safety on the Meritium blockchain.

在 Meritium 区块链上保护 Agent 完整性和用户安全。
