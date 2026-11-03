/**
 * Meritium Skill 三级审计流水线 / Three-Level Audit Pipeline
 *
 * 自动化编排三级审计流程：
 * - Level 1: 静态代码扫描（自动）
 * - Level 2: 沙箱行为分析（自动）
 * - Level 3: 人工审核（根据规则自动标记）
 *
 * Automated orchestration of three-level audit:
 * - Level 1: Static code scanning (automatic)
 * - Level 2: Sandbox behavior analysis (automatic)
 * - Level 3: Manual review (auto-flagged by rules)
 */

import { SkillScanner, ScanResult } from './skill-scanner';
import { SandboxAnalyzer, BehaviorReport, TestCase } from './sandbox-analyzer';
import * as fs from 'fs';
import * as path from 'path';

// ============================================================================
// Types / 类型定义
// ============================================================================

/**
 * 审计结果 / Audit Result
 */
export interface AuditResult {
  skillName: string;
  skillVersion: string;
  status: 'APPROVED' | 'REJECTED' | 'PENDING_MANUAL_REVIEW';
  level1Result?: ScanResult;
  level2Result?: BehaviorReport;
  requiresManualReview: boolean;
  manualReviewReasons: string[];
  overallRiskLevel: 'LOW' | 'MEDIUM' | 'HIGH' | 'CRITICAL';
  overallScore: number; // 0-100 weighted average
  timestamp: string;
  totalDuration: number; // ms
  recommendation: string;
}

/**
 * 审计报告 / Audit Report
 */
export interface AuditReport {
  auditId: string;
  result: AuditResult;
  detailedFindings: any;
  approveCertificate?: string;
}

/**
 * 人工审核规则 / Manual Review Rule
 */
interface ManualReviewRule {
  condition: (level1: ScanResult, level2?: BehaviorReport) => boolean;
  reason: string;
  severity: 'LOW' | 'MEDIUM' | 'HIGH' | 'CRITICAL';
}

// ============================================================================
// 人工审核规则 / Manual Review Rules
// ============================================================================

const MANUAL_REVIEW_RULES: ManualReviewRule[] = [
  // 高权限 Skill 强制审核
  {
    condition: (level1) => level1.permissions.some(p => p.name === 'network'),
    reason: 'Skill requests network permissions',
    severity: 'MEDIUM',
  },
  {
    condition: (level1) => level1.permissions.some(p => p.name === 'filesystem' && p.level === 'write'),
    reason: 'Skill requests filesystem write permissions',
    severity: 'MEDIUM',
  },
  {
    condition: (level1) => level1.permissions.some(p => p.name === 'crypto'),
    reason: 'Skill requests cryptographic signing permissions',
    severity: 'HIGH',
  },
  {
    condition: (level1) => level1.permissions.some(p => p.name === 'process'),
    reason: 'Skill requests process execution permissions',
    severity: 'CRITICAL',
  },
  // 静态扫描发现中等以上问题
  {
    condition: (level1) => level1.findings.some(f => f.severity === 'MEDIUM'),
    reason: 'Static scan found medium severity issues',
    severity: 'MEDIUM',
  },
  {
    condition: (level1) => level1.findings.some(f => f.severity === 'HIGH'),
    reason: 'Static scan found high severity issues',
    severity: 'HIGH',
  },
  // 沙箱发现异常
  {
    condition: (_, level2) => !!level2 && level2.anomalies.length > 0,
    reason: 'Sandbox analysis detected anomalies',
    severity: 'MEDIUM',
  },
  {
    condition: (_, level2) => !!level2 && level2.anomalies.some(a => a.severity === 'HIGH'),
    reason: 'Sandbox analysis found high severity anomalies',
    severity: 'HIGH',
  },
];

// ============================================================================
// Audit Pipeline / 审计流水线
// ============================================================================

export class AuditPipeline {
  private scanner: SkillScanner;
  private analyzer: SandboxAnalyzer;
  private testCases: TestCase[];

  constructor(testCases?: TestCase[]) {
    this.scanner = new SkillScanner();
    this.analyzer = new SandboxAnalyzer();
    this.testCases = testCases || this.getDefaultTestCases();
  }

  /**
   * 执行完整的三级审计 / Execute full three-level audit
   *
   * @param skillPath - Skill 目录路径 / Path to skill directory
   * @returns 审计结果 / Audit result
   */
  async audit(skillPath: string): Promise<AuditResult> {
    const startTime = Date.now();
    const auditId = this.generateAuditId();

    console.log(`[AUDIT-${auditId}] Starting audit for ${path.basename(skillPath)}`);

    let level1Result: ScanResult | undefined;
    let level2Result: BehaviorReport | undefined;

    try {
      // ========================================================================
      // Level 1: 静态代码扫描 / Level 1: Static Code Scanning
      // ========================================================================
      console.log(`[AUDIT-${auditId}] Running Level 1: Static Code Scanning...`);

      level1Result = await this.scanner.scan(skillPath);

      console.log(`[AUDIT-${auditId}] Level 1 Result: ${level1Result.riskLevel} (${level1Result.score}/100)`);

      if (!level1Result.passLevel1) {
        console.log(`[AUDIT-${auditId}] Level 1 FAILED - Critical issues found`);

        return {
          skillName: level1Result.skillName,
          skillVersion: level1Result.version,
          status: 'REJECTED',
          level1Result,
          requiresManualReview: false,
          manualReviewReasons: [],
          overallRiskLevel: 'CRITICAL',
          overallScore: level1Result.score,
          timestamp: new Date().toISOString(),
          totalDuration: Date.now() - startTime,
          recommendation: 'Skill rejected at Level 1. Critical security issues must be resolved before resubmission.',
        };
      }

      // ========================================================================
      // Level 2: 沙箱行为分析 / Level 2: Sandbox Behavior Analysis
      // ========================================================================
      console.log(`[AUDIT-${auditId}] Running Level 2: Sandbox Behavior Analysis...`);

      level2Result = await this.analyzer.analyze(skillPath, this.testCases);

      console.log(`[AUDIT-${auditId}] Level 2 Result: ${level2Result.passLevel2 ? 'PASS' : 'FAIL'}`);

      if (!level2Result.passLevel2) {
        console.log(`[AUDIT-${auditId}] Level 2 FAILED - Behavioral anomalies detected`);

        return {
          skillName: level1Result.skillName,
          skillVersion: level1Result.version,
          status: 'REJECTED',
          level1Result,
          level2Result,
          requiresManualReview: false,
          manualReviewReasons: [],
          overallRiskLevel: 'CRITICAL',
          overallScore: (level1Result.score + 0) / 2, // No level 2 score component
          timestamp: new Date().toISOString(),
          totalDuration: Date.now() - startTime,
          recommendation: 'Skill rejected at Level 2. Behavioral anomalies must be investigated and resolved.',
        };
      }

      // ========================================================================
      // Level 3: 判断是否需要人工审核 / Level 3: Determine Manual Review Need
      // ========================================================================
      console.log(`[AUDIT-${auditId}] Evaluating Level 3: Manual Review Requirement...`);

      const { requiresManualReview, reasons } = this.evaluateManualReviewRules(
        level1Result,
        level2Result
      );

      console.log(
        `[AUDIT-${auditId}] Manual Review Required: ${requiresManualReview ? 'YES' : 'NO'}`
      );

      if (requiresManualReview) {
        console.log(`[AUDIT-${auditId}] Reasons for manual review:`);
        reasons.forEach(reason => console.log(`  - ${reason}`));
      }

      // ========================================================================
      // 计算最终结果 / Calculate Final Result
      // ========================================================================

      const overallScore = this.calculateOverallScore(level1Result, level2Result);
      const overallRiskLevel = this.calculateOverallRiskLevel(level1Result, level2Result);

      const result: AuditResult = {
        skillName: level1Result.skillName,
        skillVersion: level1Result.version,
        status: requiresManualReview ? 'PENDING_MANUAL_REVIEW' : 'APPROVED',
        level1Result,
        level2Result,
        requiresManualReview,
        manualReviewReasons: reasons,
        overallRiskLevel,
        overallScore,
        timestamp: new Date().toISOString(),
        totalDuration: Date.now() - startTime,
        recommendation: this.generateRecommendation(requiresManualReview, overallRiskLevel),
      };

      console.log(
        `[AUDIT-${auditId}] Audit Complete: ${result.status} (Risk: ${overallRiskLevel}, Score: ${overallScore}/100)`
      );

      return result;
    } catch (error) {
      console.error(`[AUDIT-${auditId}] Audit error:`, error);

      return {
        skillName: path.basename(skillPath),
        skillVersion: '0.0.0',
        status: 'REJECTED',
        level1Result,
        level2Result,
        requiresManualReview: false,
        manualReviewReasons: ['Audit process encountered an error'],
        overallRiskLevel: 'CRITICAL',
        overallScore: 0,
        timestamp: new Date().toISOString(),
        totalDuration: Date.now() - startTime,
        recommendation: `Audit failed: ${error}`,
      };
    }
  }

  /**
   * 评估人工审核规则 / Evaluate manual review rules
   */
  private evaluateManualReviewRules(
    level1: ScanResult,
    level2?: BehaviorReport
  ): { requiresManualReview: boolean; reasons: string[] } {
    const reasons: string[] = [];

    for (const rule of MANUAL_REVIEW_RULES) {
      if (rule.condition(level1, level2)) {
        reasons.push(`[${rule.severity}] ${rule.reason}`);
      }
    }

    // 如果有 CRITICAL 或多个 HIGH 原因，标记为人工审核
    const severityScore = reasons.reduce((score, reason) => {
      if (reason.includes('CRITICAL')) return score + 3;
      if (reason.includes('HIGH')) return score + 2;
      if (reason.includes('MEDIUM')) return score + 1;
      return score;
    }, 0);

    return {
      requiresManualReview: severityScore >= 2,
      reasons,
    };
  }

  /**
   * 计算总体得分 / Calculate overall score
   */
  private calculateOverallScore(level1: ScanResult, level2: BehaviorReport): number {
    // 权重：Level 1 (60%) + Level 2 (40%)
    const level1Weight = 0.6;
    const level2Weight = 0.4;

    const level1Score = level1.score;

    // 根据 Level 2 异常数量计算得分
    const level2Score = Math.max(
      0,
      100 - level2.anomalies.length * 5 - level2.anomalies.filter(a => a.severity === 'CRITICAL').length * 20
    );

    const weighted = level1Score * level1Weight + level2Score * level2Weight;

    return Math.round(weighted);
  }

  /**
   * 计算总体风险等级 / Calculate overall risk level
   */
  private calculateOverallRiskLevel(
    level1: ScanResult,
    level2: BehaviorReport
  ): 'LOW' | 'MEDIUM' | 'HIGH' | 'CRITICAL' {
    // 如果任何一个是 CRITICAL，总体就是 CRITICAL
    if (level1.riskLevel === 'CRITICAL' || level2.anomalies.some(a => a.severity === 'CRITICAL')) {
      return 'CRITICAL';
    }

    // 如果都是 HIGH 或以上，总体是 HIGH
    if (level1.riskLevel === 'HIGH' || level2.anomalies.some(a => a.severity === 'HIGH')) {
      return 'HIGH';
    }

    // 如果都是 MEDIUM 或以上
    if (level1.riskLevel === 'MEDIUM' || level2.anomalies.some(a => a.severity === 'MEDIUM')) {
      return 'MEDIUM';
    }

    return 'LOW';
  }

  /**
   * 生成建议 / Generate recommendation
   */
  private generateRecommendation(
    requiresManualReview: boolean,
    overallRiskLevel: string
  ): string {
    if (overallRiskLevel === 'CRITICAL') {
      return 'Skill is not recommended for installation. Critical security issues must be addressed.';
    }

    if (requiresManualReview) {
      if (overallRiskLevel === 'HIGH') {
        return 'Skill requires manual security review by expert auditors before approval.';
      }
      return 'Skill requires manual review for high-permission operations.';
    }

    return 'Skill passes automated security checks and can be installed safely.';
  }

  /**
   * 生成审计证书 / Generate audit certificate
   */
  generateAuditCertificate(result: AuditResult): string {
    const cert = `
================================================================================
MERITIUM SKILL SECURITY AUDIT CERTIFICATE
Meritium Skill 安全审计证书
================================================================================

Skill Name / Skill 名称: ${result.skillName}
Skill Version / Skill 版本: ${result.skillVersion}
Audit Timestamp / 审计时间: ${result.timestamp}

APPROVAL STATUS / 批准状态
${result.status === 'APPROVED' ? '✓ APPROVED - This Skill has passed all automated security audits' : result.status === 'REJECTED' ? '✗ REJECTED - This Skill failed security audit' : '⏳ PENDING MANUAL REVIEW - Awaiting human expert review'}

SECURITY ASSESSMENT / 安全评估
Overall Risk Level / 总体风险等级: ${result.overallRiskLevel}
Overall Security Score / 总体安全得分: ${result.overallScore}/100
Requires Manual Review / 需要人工审核: ${result.requiresManualReview ? 'Yes' : 'No'}

AUDIT DETAILS / 审计细节
Level 1 - Static Code Analysis: ${result.level1Result?.passLevel1 ? 'PASS' : 'FAIL'} (${result.level1Result?.score}/100)
Level 2 - Sandbox Analysis: ${result.level2Result?.passLevel2 ? 'PASS' : 'FAIL'}

RECOMMENDATION / 建议
${result.recommendation}

AUDIT DURATION / 审计耗时
${(result.totalDuration / 1000).toFixed(2)} seconds

${result.manualReviewReasons.length > 0 ? `MANUAL REVIEW REASONS / 人工审核原因
${result.manualReviewReasons.map(r => `- ${r}`).join('\n')}` : ''}

================================================================================
This certificate is issued by Meritium Skill Audit Tools (Level 1-3 Audit)
此证书由 Meritium Skill 审计工具颁发
================================================================================
    `;

    return cert;
  }

  /**
   * 生成完整审计报告 / Generate full audit report
   */
  generateAuditReport(result: AuditResult): AuditReport {
    return {
      auditId: this.generateAuditId(),
      result,
      detailedFindings: {
        level1: result.level1Result ? {
          findings: result.level1Result.findings,
          permissions: result.level1Result.permissions,
        } : null,
        level2: result.level2Result ? {
          networkCalls: result.level2Result.networkCalls,
          fileAccess: result.level2Result.fileAccess,
          anomalies: result.level2Result.anomalies,
        } : null,
      },
      approveCertificate: result.status !== 'REJECTED' ? this.generateAuditCertificate(result) : undefined,
    };
  }

  /**
   * 保存审计报告 / Save audit report
   */
  saveAuditReport(report: AuditReport, outputPath: string): void {
    fs.mkdirSync(path.dirname(outputPath), { recursive: true });
    fs.writeFileSync(outputPath, JSON.stringify(report, null, 2));
    console.log(`Audit report saved to ${outputPath}`);
  }

  /**
   * 获取默认测试用例 / Get default test cases
   */
  private getDefaultTestCases(): TestCase[] {
    return [
      {
        name: 'initialization_test',
        description: 'Test skill initialization',
        input: {},
        timeout: 5000,
      },
      {
        name: 'basic_operation_test',
        description: 'Test basic skill operations',
        input: { operation: 'test' },
        timeout: 5000,
      },
      {
        name: 'error_handling_test',
        description: 'Test error handling',
        input: { invalid: true },
        timeout: 5000,
      },
    ];
  }

  /**
   * 生成审计 ID / Generate audit ID
   */
  private generateAuditId(): string {
    return `AUDIT-${Date.now()}-${Math.random().toString(36).substr(2, 9).toUpperCase()}`;
  }
}

// ============================================================================
// Command Line Interface / 命令行接口
// ============================================================================

if (require.main === module) {
  const skillPath = process.argv[2];
  const outputPath = process.argv[3] || './audit-report.json';

  if (!skillPath) {
    console.error('Usage: npx ts-node audit-pipeline.ts <skill-path> [output-path]');
    process.exit(1);
  }

  const pipeline = new AuditPipeline();

  pipeline.audit(skillPath).then(result => {
    const report = pipeline.generateAuditReport(result);
    pipeline.saveAuditReport(report, outputPath);

    console.log('\n' + (report.approveCertificate || ''));

    process.exit(result.status === 'APPROVED' ? 0 : 1);
  }).catch(err => {
    console.error('Audit error:', err);
    process.exit(1);
  });
}
