/**
 * Meritium Skill 审计工具链 / Meritium Skill Audit Tools
 *
 * 完整的三级安全审计流水线导出
 * Complete three-level security audit pipeline exports
 *
 * Level 1: 静态代码扫描 / Static Code Scanning
 * Level 2: 沙箱行为分析 / Sandbox Behavior Analysis
 * Level 3: 人工审核流程 / Human Review Process
 */

// ============================================================================
// Type Exports / 类型导出
// ============================================================================

export {
  AuditLevel,
  RiskLevel,
  Severity,
  PermissionType,
  PermissionLevel,
  AuditStatus,
  FileOperation,
  HttpMethod,
  IssueCategory,
  TestStatus,
  AuditConfig,
  SkillInfo,
  AuditContext,
  AuditMetrics,
  CacheEntry,
  AuditResultSummary,
  SkillLicense,
  DependencyInfo,
  ReportFormat,
  ReportOptions,
} from './types';

// ============================================================================
// Level 1 Static Scanner Exports / 静态扫描器导出
// ============================================================================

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

export interface Finding {
  severity: 'INFO' | 'LOW' | 'MEDIUM' | 'HIGH' | 'CRITICAL';
  category: 'network' | 'filesystem' | 'crypto' | 'injection' | 'privacy' | 'dependency';
  description: string;
  file: string;
  line: number;
  code: string;
  recommendation: string;
}

export interface Permission {
  name: 'network' | 'filesystem' | 'crypto' | 'process' | 'environment';
  level: 'read' | 'write' | 'execute';
  scope: string;
  required: boolean;
}

// ============================================================================
// Level 2 Sandbox Analyzer Exports / 沙箱分析器导出
// ============================================================================

export interface NetworkRequest {
  url: string;
  method: string;
  timestamp: number;
  responseTime: number;
  status?: number;
}

export interface FileOp {
  path: string;
  operation: 'read' | 'write' | 'delete' | 'mkdir';
  timestamp: number;
  allowed: boolean;
}

export interface SandboxResult {
  skillName: string;
  passed: boolean;
  networkRequests: NetworkRequest[];
  fileOperations: FileOp[];
  memoryPeak: number;
  cpuTime: number;
  violations: string[];
  timestamp: string;
  duration: number;
}

// ============================================================================
// Level 3 Human Review Exports / 人工审核导出
// ============================================================================

export interface ReviewChecklist {
  codeQualityOk: boolean;
  securityOk: boolean;
  permissionsJustified: boolean;
  noMaliciousIntent: boolean;
  documentationComplete: boolean;
}

export interface ReviewResult {
  reviewId: string;
  skillName: string;
  reviewer: string;
  approved: boolean;
  comments: string;
  checklist: ReviewChecklist;
  timestamp: string;
}

// ============================================================================
// Audit Pipeline Export / 审计流水线导出
// ============================================================================

export interface AuditReport {
  skillName: string;
  overallPassed: boolean;
  riskLevel: 'LOW' | 'MEDIUM' | 'HIGH' | 'CRITICAL';
  score: number; // 0-100
  level1Result: ScanResult;
  level2Result?: SandboxResult;
  level3Result?: ReviewResult;
  requiresManualReview: boolean;
  manualReviewReasons: string[];
  timestamp: string;
  auditedAt: number;
}

// ============================================================================
// Main Audit Pipeline Class / 主审计流水线类
// ============================================================================

/**
 * 完整的三级审计流水线
 * Complete three-level audit pipeline
 *
 * # 工作流程 / Workflow:
 *
 * 1. **L1 静态扫描** - 代码分析，检测危险 API、硬编码密钥等
 * 2. **L2 沙箱分析** - 运行时监控，检测异常网络/文件操作
 * 3. **L3 人工审核** - 对高风险或高权限 Skill 进行人工审核
 */
export class AuditPipeline {
  /**
   * 执行完整的三级审计
   * Execute complete three-level audit
   *
   * @param skillPath - Skill 的文件路径 / Path to skill
   * @param config - 审计配置 / Audit configuration
   * @returns 审计报告 / Audit report
   */
  async auditSkill(_skillPath: string, _config?: any): Promise<AuditReport> {
    // 实现将由审计工具提供
    // Implementation provided by audit-pipeline.ts
    throw new Error('Not implemented - use audit-pipeline.ts directly');
  }

  /**
   * 获取已审计的 Skill 报告
   * Get audit report for a skill
   *
   * @param skillName - Skill 名称
   * @returns 审计报告或 null
   */
  async getAuditReport(_skillName: string): Promise<AuditReport | null> {
    throw new Error('Not implemented - use audit-pipeline.ts directly');
  }

  /**
   * 列出所有审计报告
   * List all audit reports
   */
  async listAuditReports(): Promise<AuditReport[]> {
    throw new Error('Not implemented - use audit-pipeline.ts directly');
  }
}

// ============================================================================
// Convenience Functions / 便利函数
// ============================================================================

/**
 * 创建一个标准审计流水线
 * Create a standard audit pipeline
 */
export function createAuditPipeline(): AuditPipeline {
  return new AuditPipeline();
}

/**
 * 计算风险级别
 * Calculate risk level from score
 *
 * @param score - 0-100 的分数
 * @returns 风险级别
 */
export function scoreToRiskLevel(score: number): 'LOW' | 'MEDIUM' | 'HIGH' | 'CRITICAL' {
  if (score >= 80) return 'CRITICAL';
  if (score >= 60) return 'HIGH';
  if (score >= 40) return 'MEDIUM';
  return 'LOW';
}

/**
 * 验证审计报告是否应该通过
 * Determine if audit report should pass
 *
 * @param report - 审计报告
 * @returns 是否通过
 */
export function shouldPass(report: AuditReport): boolean {
  // 自动拒绝策略：
  // 1. CRITICAL 风险 → 拒绝
  // 2. L1 扫描失败且有 CRITICAL findings → 拒绝
  // 3. L2 沙箱有 CRITICAL violations → 拒绝
  // 4. 需要人工审核但未完成 → 等待
  // 5. L3 人工审核拒绝 → 拒绝

  if (report.riskLevel === 'CRITICAL') return false;
  if (report.requiresManualReview && !report.level3Result) return false;
  if (report.level3Result && !report.level3Result.approved) return false;

  return report.overallPassed && report.score >= 70;
}

// ============================================================================
// Module Version / 模块版本
// ============================================================================

export const VERSION = '1.0.0';
export const AUDIT_TOOL_NAME = '@meritium/audit-tools';

/**
 * 获取审计工具版本信息
 * Get audit tool version info
 */
export function getVersionInfo() {
  return {
    name: AUDIT_TOOL_NAME,
    version: VERSION,
    levels: ['L1_STATIC', 'L2_SANDBOX', 'L3_HUMAN_REVIEW'],
    timestamp: new Date().toISOString(),
  };
}

// ============================================================================
// Export All Concrete Implementations / 导出所有具体实现
// ============================================================================

// 导入并重新导出具体实现（在实际使用时）
// Import and re-export concrete implementations (in actual usage)

/**
 * 动态导入审计工具
 * Dynamically import audit tools
 */
export async function importAuditTools() {
  try {
    // Named class exports (no default) — return the classes themselves.
    const { SkillScanner } = await import('./skill-scanner');
    const { SandboxAnalyzer } = await import('./sandbox-analyzer');
    const { AuditPipeline } = await import('./audit-pipeline');

    return {
      scanner: SkillScanner,
      sandbox: SandboxAnalyzer,
      pipeline: AuditPipeline,
    };
  } catch (error) {
    console.error('Failed to import audit tools:', error);
    throw error;
  }
}
