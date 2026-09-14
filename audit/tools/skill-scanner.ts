/**
 * Meritium Skill 静态代码扫描器 / Skill Static Code Scanner
 *
 * Level 1 安全审计 / Level 1 Security Audit
 * 扫描 OpenClaw Skill 源码，检测安全风险
 * Scans OpenClaw Skill source code for security vulnerabilities
 */

import * as fs from 'fs';
import * as path from 'path';

// ============================================================================
// Types / 类型定义
// ============================================================================

/**
 * 扫描结果 / Scan Result
 */
export interface ScanResult {
  skillName: string;
  version: string;
  riskLevel: 'LOW' | 'MEDIUM' | 'HIGH' | 'CRITICAL';
  findings: Finding[];
  permissions: Permission[];
  score: number; // 0-100
  passLevel1: boolean;
  timestamp: string;
  scanDuration: number; // ms
}

/**
 * 发现的问题 / Finding
 */
export interface Finding {
  severity: 'INFO' | 'LOW' | 'MEDIUM' | 'HIGH' | 'CRITICAL';
  category: 'network' | 'filesystem' | 'crypto' | 'injection' | 'privacy' | 'dependency';
  description: string;
  file: string;
  line: number;
  code: string; // 代码片段
  recommendation: string;
}

/**
 * 权限声明 / Permission
 */
export interface Permission {
  name: 'network' | 'filesystem' | 'crypto' | 'process' | 'environment';
  level: 'read' | 'write' | 'execute';
  scope: string; // e.g., "http://*", "/tmp/*"
  required: boolean;
}

/**
 * 扫描规则 / Scan Rule
 */
interface ScanRule {
  category: string;
  severity: 'INFO' | 'LOW' | 'MEDIUM' | 'HIGH' | 'CRITICAL';
  pattern: RegExp;
  message: string;
  recommendation: string;
}

// ============================================================================
// 代码扫描规则 / Scan Rules
// ============================================================================

const SCAN_RULES: ScanRule[] = [
  // 网络请求风险 / Network request risks
  {
    category: 'network',
    severity: 'HIGH',
    pattern: /fetch\s*\(\s*['"`]https?:\/\/(?!localhost|127\.0\.0\.1|internal-api)/,
    message: 'Potential unauthorized network request to external domain',
    recommendation: 'Verify that all network requests are to whitelisted domains',
  },
  {
    category: 'network',
    severity: 'MEDIUM',
    pattern: /eval\s*\(\s*['"`]http/,
    message: 'Network request with eval - potential code injection',
    recommendation: 'Never use eval() with network-fetched code',
  },
  // 文件系统风险 / Filesystem risks
  {
    category: 'filesystem',
    severity: 'CRITICAL',
    pattern: /fs\.writeFileSync?\s*\(\s*['"`](?:\.\.\/|\/)/,
    message: 'Potential filesystem escape attempt - writing outside sandbox',
    recommendation: 'Restrict file operations to designated sandbox directory',
  },
  {
    category: 'filesystem',
    severity: 'HIGH',
    pattern: /fs\.readFileSync?\s*\(\s*['"`](?:\/etc|\/root|\/home)/,
    message: 'Reading sensitive system files',
    recommendation: 'Do not read system configuration or user home directories',
  },
  {
    category: 'filesystem',
    severity: 'HIGH',
    pattern: /process\.env\s*\[|process\.env\./,
    message: 'Accessing process environment variables - may leak secrets',
    recommendation: 'Use only explicitly whitelisted environment variables',
  },
  // 密钥和加密相关风险 / Crypto risks
  {
    category: 'crypto',
    severity: 'CRITICAL',
    pattern: /['"`](0x[a-fA-F0-9]{64}|[a-zA-Z0-9+/]{86}==)['"`]/,
    message: 'Potential hardcoded private key or secret found',
    recommendation: 'Never hardcode private keys or secrets in Skill code',
  },
  {
    category: 'crypto',
    severity: 'HIGH',
    pattern: /mnemonic\s*:|seed\s*:|private[\s_]key\s*:/,
    message: 'Reference to mnemonic seed or private key',
    recommendation: 'Never access or store cryptographic seeds in Skill',
  },
  // 动态代码执行风险 / Code execution risks
  {
    category: 'injection',
    severity: 'CRITICAL',
    pattern: /eval\s*\(|Function\s*\(|require\s*\(\s*['"`][^"'`]*["'`]\s*\)/,
    message: 'Dynamic code execution detected',
    recommendation: 'Never use eval(), Function(), or dynamic require() with user input',
  },
  {
    category: 'injection',
    severity: 'HIGH',
    pattern: /child_process|spawn|exec|execFile/,
    message: 'Process execution capability detected',
    recommendation: 'Skills should not execute external processes',
  },
  // 隐私风险 / Privacy risks
  {
    category: 'privacy',
    severity: 'HIGH',
    pattern: /localStorage|sessionStorage|cookie|document\.cookie/,
    message: 'Accessing browser storage which may contain user data',
    recommendation: 'Do not access localStorage, sessionStorage, or cookies',
  },
  {
    category: 'privacy',
    severity: 'MEDIUM',
    pattern: /JSON\.stringify\s*\([^)]*password|JSON\.stringify\s*\([^)]*secret|JSON\.stringify\s*\([^)]*key/,
    message: 'Potentially serializing sensitive data',
    recommendation: 'Ensure sensitive data is not logged or serialized',
  },
  // 数据外泄模式 / Data exfiltration patterns
  {
    category: 'privacy',
    severity: 'CRITICAL',
    pattern: /(fetch|https?\.request|axios\.post|http\.post)[\s\S]*?(password|secret|key|token|mnemonic)[\s\S]*(fetch|https?\.request|axios\.post|http\.post)/,
    message: 'Pattern suggests potential data exfiltration',
    recommendation: 'Audit network calls to ensure they do not transmit sensitive data',
  },
];

// ============================================================================
// Skill 扫描器 / Skill Scanner
// ============================================================================

export class SkillScanner {
  private rules: ScanRule[];

  constructor() {
    this.rules = SCAN_RULES;
  }

  /**
   * 扫描 Skill 源代码 / Scan skill source code
   *
   * @param skillPath - Skill 目录路径 / Path to skill directory
   * @returns 扫描结果 / Scan result
   */
  async scan(skillPath: string): Promise<ScanResult> {
    const startTime = Date.now();

    // 1. 读取 Skill 元数据
    const skillInfo = this.readSkillMetadata(skillPath);

    // 2. 收集所有 TypeScript/JavaScript 文件
    const sourceFiles = this.collectSourceFiles(skillPath);

    // 3. 扫描源文件寻找安全问题
    const findings = this.scanFiles(sourceFiles);

    // 4. 检测权限
    const permissions = this.detectPermissions(sourceFiles);

    // 5. 计算风险等级和得分
    const { riskLevel, score } = this.calculateRiskProfile(findings);

    // 6. 确定是否通过 Level 1
    const passLevel1 = riskLevel === 'LOW' && score >= 80;

    const duration = Date.now() - startTime;

    return {
      skillName: skillInfo.name,
      version: skillInfo.version,
      riskLevel,
      findings,
      permissions,
      score,
      passLevel1,
      timestamp: new Date().toISOString(),
      scanDuration: duration,
    };
  }

  /**
   * 读取 Skill 元数据 / Read skill metadata
   */
  private readSkillMetadata(skillPath: string): { name: string; version: string } {
    try {
      const packageJsonPath = path.join(skillPath, 'package.json');
      if (fs.existsSync(packageJsonPath)) {
        const content = fs.readFileSync(packageJsonPath, 'utf-8');
        const pkg = JSON.parse(content);
        return {
          name: pkg.name || path.basename(skillPath),
          version: pkg.version || '0.0.0',
        };
      }
    } catch (e) {
      // Fallback to directory name
    }

    return {
      name: path.basename(skillPath),
      version: '0.0.0',
    };
  }

  /**
   * 收集源文件 / Collect source files
   */
  private collectSourceFiles(skillPath: string): { path: string; content: string }[] {
    const files: { path: string; content: string }[] = [];

    const walkDir = (dir: string) => {
      const entries = fs.readdirSync(dir, { withFileTypes: true });

      for (const entry of entries) {
        const fullPath = path.join(dir, entry.name);

        // Skip node_modules and other non-source directories
        if (
          entry.name === 'node_modules' ||
          entry.name === '.git' ||
          entry.name === 'dist' ||
          entry.name === 'build' ||
          entry.name.startsWith('.')
        ) {
          continue;
        }

        if (entry.isDirectory()) {
          walkDir(fullPath);
        } else if (/\.(ts|js|tsx|jsx)$/.test(entry.name)) {
          try {
            const content = fs.readFileSync(fullPath, 'utf-8');
            files.push({
              path: fullPath,
              content,
            });
          } catch (e) {
            // Skip unreadable files
          }
        }
      }
    };

    walkDir(skillPath);
    return files;
  }

  /**
   * 扫描文件 / Scan files
   */
  private scanFiles(files: { path: string; content: string }[]): Finding[] {
    const findings: Finding[] = [];

    for (const file of files) {
      const lines = file.content.split('\n');

      for (let lineNum = 0; lineNum < lines.length; lineNum++) {
        const line = lines[lineNum];

        for (const rule of this.rules) {
          if (rule.pattern.test(line)) {
            findings.push({
              severity: rule.severity,
              category: rule.category as any,
              description: rule.message,
              file: file.path,
              line: lineNum + 1,
              code: line.trim(),
              recommendation: rule.recommendation,
            });
          }
        }
      }
    }

    // Sort by severity
    const severityOrder = { CRITICAL: 0, HIGH: 1, MEDIUM: 2, LOW: 3, INFO: 4 };
    findings.sort(
      (a, b) => severityOrder[a.severity as keyof typeof severityOrder] -
                 severityOrder[b.severity as keyof typeof severityOrder]
    );

    return findings;
  }

  /**
   * 检测权限 / Detect permissions
   */
  private detectPermissions(files: { path: string; content: string }[]): Permission[] {
    const permissions: Permission[] = [];
    const detected = new Set<string>();

    for (const file of files) {
      const content = file.content;

      // 网络权限 / Network permissions
      if (/(fetch|axios|http\.request|https\.request)/.test(content)) {
        detected.add('network');
      }

      // 文件系统权限 / Filesystem permissions
      if (/fs\.(read|write|append|delete|mkdir)/.test(content)) {
        detected.add('filesystem');
      }

      // 加密权限 / Crypto permissions
      if (/(crypto|sign|verify|encrypt|decrypt)/.test(content)) {
        detected.add('crypto');
      }

      // 进程权限 / Process permissions
      if (/(child_process|spawn|exec|fork)/.test(content)) {
        detected.add('process');
      }

      // 环境权限 / Environment permissions
      if (/(process\.env|environment)/.test(content)) {
        detected.add('environment');
      }
    }

    // Convert detected permissions to Permission objects
    if (detected.has('network')) {
      permissions.push({
        name: 'network',
        level: 'read',
        scope: 'http://*',
        required: true,
      });
    }

    if (detected.has('filesystem')) {
      permissions.push({
        name: 'filesystem',
        level: 'write',
        scope: '/sandbox/*',
        required: true,
      });
    }

    if (detected.has('crypto')) {
      permissions.push({
        name: 'crypto',
        level: 'execute',
        scope: 'sign,verify',
        required: true,
      });
    }

    if (detected.has('process')) {
      permissions.push({
        name: 'process',
        level: 'execute',
        scope: 'all',
        required: true,
      });
    }

    if (detected.has('environment')) {
      permissions.push({
        name: 'environment',
        level: 'read',
        scope: 'all',
        required: true,
      });
    }

    return permissions;
  }

  /**
   * 计算风险等级 / Calculate risk profile
   */
  private calculateRiskProfile(findings: Finding[]): { riskLevel: 'LOW' | 'MEDIUM' | 'HIGH' | 'CRITICAL'; score: number } {
    let score = 100;
    let hasHigh = false;
    let hasCritical = false;

    for (const finding of findings) {
      switch (finding.severity) {
        case 'CRITICAL':
          hasCritical = true;
          score -= 30;
          break;
        case 'HIGH':
          hasHigh = true;
          score -= 15;
          break;
        case 'MEDIUM':
          score -= 5;
          break;
        case 'LOW':
          score -= 2;
          break;
        case 'INFO':
          score -= 1;
          break;
      }
    }

    score = Math.max(0, score);

    let riskLevel: 'LOW' | 'MEDIUM' | 'HIGH' | 'CRITICAL';
    if (hasCritical) {
      riskLevel = 'CRITICAL';
    } else if (hasHigh) {
      riskLevel = 'HIGH';
    } else if (findings.some(f => f.severity === 'MEDIUM')) {
      riskLevel = 'MEDIUM';
    } else {
      riskLevel = 'LOW';
    }

    return { riskLevel, score };
  }

  /**
   * 获取 CVE 检查 / Check for known CVEs in dependencies
   */
  async checkDependencies(skillPath: string): Promise<Finding[]> {
    const findings: Finding[] = [];

    try {
      const packageJsonPath = path.join(skillPath, 'package.json');
      if (!fs.existsSync(packageJsonPath)) {
        return findings;
      }

      const content = fs.readFileSync(packageJsonPath, 'utf-8');
      const pkg = JSON.parse(content);

      const dependencies = {
        ...pkg.dependencies,
        ...pkg.devDependencies,
      };

      // 这是一个简化的检查；实际实现会调用 npm audit 或类似工具
      const knownVulnerable: { [key: string]: string } = {
        'lodash': '4.17.15-4.17.20', // CVE-2019-10744
        'serialize-javascript': '1.0.0-4.0.0', // CVE-2020-7660
      };

      for (const [dep, version] of Object.entries(dependencies)) {
        if (knownVulnerable[dep as string]) {
          findings.push({
            severity: 'HIGH',
            category: 'dependency',
            description: `Dependency "${dep}" has known security vulnerabilities`,
            file: packageJsonPath,
            line: 1,
            code: `"${dep}": "${version}"`,
            recommendation: `Update "${dep}" to a patched version`,
          });
        }
      }
    } catch (e) {
      // Ignore errors in dependency checking
    }

    return findings;
  }

  /**
   * 生成扫描报告 / Generate scan report
   */
  generateReport(result: ScanResult): string {
    let report = `
# Meritium Skill Security Audit Report
# Meritium Skill 安全审计报告

## Skill Information / Skill 信息
- Name: ${result.skillName}
- Version: ${result.version}
- Scan Time: ${result.timestamp}
- Duration: ${result.scanDuration}ms

## Risk Assessment / 风险评估
- Overall Risk Level: ${result.riskLevel}
- Security Score: ${result.score}/100
- Pass Level 1: ${result.passLevel1 ? 'YES ✓' : 'NO ✗'}

## Findings Summary / 发现汇总
- Total Findings: ${result.findings.length}
- Critical: ${result.findings.filter(f => f.severity === 'CRITICAL').length}
- High: ${result.findings.filter(f => f.severity === 'HIGH').length}
- Medium: ${result.findings.filter(f => f.severity === 'MEDIUM').length}
- Low: ${result.findings.filter(f => f.severity === 'LOW').length}

## Permissions Required / 所需权限
${result.permissions.map(p => `- ${p.name} (${p.level}): ${p.scope}`).join('\n') || '- None'}

## Detailed Findings / 详细发现
${result.findings.length === 0 ? '- No findings' : result.findings.map(f => `
### [${f.severity}] ${f.description}
- Category: ${f.category}
- File: ${f.file}:${f.line}
- Code: ${f.code}
- Recommendation: ${f.recommendation}
`).join('\n')}

## Audit Recommendation / 审计建议
${result.passLevel1 ? 'This Skill passes Level 1 static analysis and can proceed to Level 2 sandbox testing.' : 'This Skill does NOT pass Level 1. Critical or high-severity issues must be resolved before proceeding.'}

---
Generated by Meritium Skill Audit Tools
`;

    return report;
  }
}

// ============================================================================
// Command Line Interface / 命令行接口
// ============================================================================

if (require.main === module) {
  const skillPath = process.argv[2];

  if (!skillPath) {
    console.error('Usage: npx ts-node skill-scanner.ts <skill-path>');
    process.exit(1);
  }

  const scanner = new SkillScanner();

  scanner.scan(skillPath).then(result => {
    console.log(JSON.stringify(result, null, 2));
    const report = scanner.generateReport(result);
    console.log(report);

    process.exit(result.passLevel1 ? 0 : 1);
  }).catch(err => {
    console.error('Scan error:', err);
    process.exit(1);
  });
}
