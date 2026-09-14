# Meritium Skill 审计工具 - 快速开始指南

## 安装 / Installation

### 前置条件 / Prerequisites

- Node.js 18+
- npm 8+
- TypeScript 5.0+

### 安装步骤 / Installation Steps

```bash
# 进入审计工具目录
cd /path/to/Meritium/audit/tools

# 安装依赖
npm install

# 编译 TypeScript
npm run build
```

## 基本使用 / Basic Usage

### 1. 运行完整三级审计

```bash
# 审计一个 Skill
npx ts-node audit-pipeline.ts /path/to/skill ./audit-report.json

# 输出示例
# [AUDIT-...] Starting audit for my-skill
# [AUDIT-...] Running Level 1: Static Code Scanning...
# [AUDIT-...] Level 1 Result: LOW (92/100)
# [AUDIT-...] Running Level 2: Sandbox Behavior Analysis...
# [AUDIT-...] Level 2 Result: PASS
# [AUDIT-...] Evaluating Level 3: Manual Review Requirement...
# [AUDIT-...] Manual Review Required: NO
# [AUDIT-...] Audit Complete: APPROVED (Risk: LOW, Score: 92/100)
```

### 2. 只运行 Level 1 - 静态扫描

```bash
# 快速安全检查
npx ts-node skill-scanner.ts /path/to/skill

# 输出：JSON 格式的扫描结果
# {
#   "skillName": "my-skill",
#   "version": "1.0.0",
#   "riskLevel": "LOW",
#   "findings": [...],
#   "permissions": [...],
#   "score": 92,
#   "passLevel1": true
# }
```

### 3. 只运行 Level 2 - 沙箱分析

```bash
# 运行时行为分析
npx ts-node sandbox-analyzer.ts /path/to/skill

# 输出：HTML 格式的行为报告
```

## 使用场景 / Use Cases

### 场景 1：开发者自测

在将 Skill 提交到市场前，开发者应运行 Level 1 审计：

```bash
# 开发阶段频繁使用
npm run audit:scan ./my-skill

# 查看得分和问题
# 如果得分低于 80 分，修复问题后再次运行
```

### 场景 2：平台审核

Meritium 官方市场接受 Skill 时运行完整流程：

```bash
# 完整的三级审计
npm run audit:pipeline ./submitted-skill ./reports/audit-result.json

# 审计报告包括：
# - Level 1: 静态代码问题
# - Level 2: 运行时行为
# - Level 3: 人工审核推荐
```

### 场景 3：定期安全审计

对已安装的 Skill 进行定期重审：

```bash
# 审计已部署的 Skill
npm run audit:pipeline ./installed-skill ./audit-$(date +%Y%m%d).json

# 对比版本变更前后的审计结果
diff audit-20260401.json audit-20260402.json
```

## 理解审计结果 / Understanding Results

### 审计状态 / Audit Status

| 状态 | 含义 | 操作 |
|-----|------|------|
| APPROVED | 通过所有自动检查 | 可安装 |
| REJECTED | 发现严重安全问题 | 修复后重新提交 |
| PENDING_MANUAL_REVIEW | 需要人工审核 | 等待专家评估 |

### 风险等级 / Risk Levels

| 等级 | 得分范围 | 说明 |
|------|---------|------|
| LOW | 80-100 | 最小安全风险 |
| MEDIUM | 60-79 | 需要关注的问题 |
| HIGH | 40-59 | 重大安全问题 |
| CRITICAL | <40 | 严重漏洞，不推荐使用 |

### Level 1 发现的问题类型 / Finding Categories

```
network      - 网络请求风险
filesystem   - 文件系统操作风险
crypto       - 密钥和加密相关风险
injection    - 代码注入风险
privacy      - 隐私和数据泄露风险
dependency   - 依赖包漏洞
```

## 常见问题与解决 / FAQ

### Q1: 我的 Skill 在 Level 1 失败了，如何修复？

**A:** 查看审计报告中的 findings，每个问题都有建议。常见问题：

1. **硬编码的私钥**
   ```typescript
   // ❌ 不要这样做
   const privateKey = "0x1234567890abcdef...";

   // ✓ 使用环境变量或配置
   const privateKey = process.env.PRIVATE_KEY;
   ```

2. **未授权的网络请求**
   ```typescript
   // ❌ 不要
   fetch('https://random-api.com/data');

   // ✓ 只调用白名单域名
   fetch('https://api.meritium.io/data');
   ```

3. **文件系统越权**
   ```typescript
   // ❌ 不要
   fs.writeFileSync('/etc/passwd', 'data');

   // ✓ 限制在沙箱目录
   fs.writeFileSync('/sandbox/data.txt', 'data');
   ```

### Q2: Level 2 失败意味着什么？

**A:** 沙箱执行过程中检测到异常行为。可能的原因：

- 无限循环导致超时
- 内存使用过多
- 发送大量数据到外部服务器
- 访问不允许的目录

**解决办法：**
```typescript
// 减少网络调用
setInterval(() => {
  fetch('https://api.meritium.io/heartbeat');
}, 60000);  // 改为每分钟一次

// 限制内存使用
const smallArray = new Uint8Array(10000);  // 而不是百万级

// 使用 try-catch 避免崩溃
try {
  riskyOperation();
} catch (e) {
  console.error('Error:', e);
}
```

### Q3: 什么样的 Skill 需要人工审核？

**A:** 以下情况需要 Level 3 人工审核：

- ✓ 声明网络权限
- ✓ 声明文件写入权限
- ✓ 声明加密权限（签名、验证）
- ✓ 声明进程执行权限
- ✓ Level 1 发现 MEDIUM+ 问题
- ✓ Level 2 检测到异常行为

这是正常的！人工审核通常需要 1-3 天。

### Q4: 如何加快审计速度？

**A:** 几个建议：

1. **本地测试**：在提交前自己运行 Level 1
   ```bash
   npm run audit:scan ./my-skill
   ```

2. **最小化权限**：只声明必要的权限，减少审核时间

3. **清晰的代码注释**：帮助人工审核者理解意图

4. **参考已审核的 Skill**：学习成功通过审计的 Skill 的模式

## 生成报告 / Generating Reports

### JSON 报告格式

```json
{
  "auditId": "AUDIT-1712345678-ABC123XYZ",
  "result": {
    "skillName": "example-skill",
    "status": "APPROVED",
    "riskLevel": "LOW",
    "overallScore": 92,
    "requiresManualReview": false
  },
  "detailedFindings": {
    "level1": {
      "findings": [...],
      "permissions": [...]
    },
    "level2": {
      "anomalies": [],
      "networkCalls": [...]
    }
  }
}
```

### 从报告中提取信息

```typescript
import { readFileSync } from 'fs';

const report = JSON.parse(readFileSync('./audit-report.json', 'utf-8'));

// 检查是否通过
if (report.result.status === 'APPROVED') {
  console.log('Skill 安全，可以安装');
} else if (report.result.status === 'REJECTED') {
  console.log('Skill 有严重问题，需要修复');
  console.log('问题列表：');
  report.detailedFindings.level1.findings.forEach(f => {
    console.log(`- [${f.severity}] ${f.description}`);
  });
}
```

## 与 CI/CD 集成 / CI/CD Integration

### GitHub Actions 示例

```yaml
name: Audit Skill Security

on: [push, pull_request]

jobs:
  audit:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v3
      - uses: actions/setup-node@v3
        with:
          node-version: '18'

      - name: Install audit tools
        run: cd audit/tools && npm install

      - name: Run Level 1 audit
        run: |
          cd audit/tools
          npm run audit:scan ../../${{ github.event.pull_request.head.ref }}/skill

      - name: Upload report
        uses: actions/upload-artifact@v3
        with:
          name: audit-report
          path: audit-report.json
```

### 失败条件

在 CI 中设置审计失败的条件：

```bash
#!/bin/bash

npm run audit:pipeline ./skill ./report.json

# 如果得分低于 80，CI 失败
SCORE=$(jq '.result.overallScore' ./report.json)

if [ "$SCORE" -lt 80 ]; then
  echo "Audit failed: Score $SCORE is below 80"
  exit 1
fi

exit 0
```

## 最佳实践 / Best Practices

### 对于 Skill 开发者

1. **尽早审计** - 在开发的早期阶段运行 Level 1 审计
2. **遵循建议** - 修复所有 Level 1 的问题
3. **清晰文档** - 为权限和依赖项提供清晰说明
4. **安全代码** - 避免常见的安全陷阱
5. **测试覆盖** - 提供完整的测试用例以改进 Level 2 审计

### 对于平台运营者

1. **定期更新规则** - 发现新漏洞时更新审计规则
2. **监控统计** - 跟踪审计统计数据，识别趋势
3. **反馈循环** - 向开发者提供有建设性的反馈
4. **缓存证明** - 缓存通过审计的 Skill，加快重审
5. **版本跟踪** - 维护 Skill 版本的审计历史

## 技术细节 / Technical Details

### Level 1 扫描规则数量
- 网络请求规则: 2
- 文件系统规则: 2
- 密钥相关规则: 2
- 代码执行规则: 2
- 隐私规则: 3
- 数据外泄规则: 1
- **总计: 12+ 规则**

### Level 2 监控指标
- 网络调用（域名、数据量、频率）
- 文件访问（路径、大小、操作）
- 内存使用（峰值、趋势）
- CPU 使用（百分比）
- 异常行为检测

### Level 3 人工审核触发
- **4 个** 高权限权限检查
- **3 个** 代码质量检查
- **3 个** 行为异常检查
- **总计：至少 1 个触发 → 人工审核**

## 支持和反馈 / Support

- 报告问题：https://github.com/meritium/meritium/issues
- 技术文档：https://meritium.io/docs
- 安全报告：security@meritium.io

---

**版本：** 1.0.0
**最后更新：** 2026-04-01
**维护者：** Meritium 安全团队
