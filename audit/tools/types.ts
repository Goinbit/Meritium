/**
 * Meritium Skill 审计工具 - 共享类型定义 / Shared Type Definitions
 */

/**
 * 审计等级 / Audit Level
 */
export type AuditLevel = 1 | 2 | 3;

/**
 * 风险等级 / Risk Level
 */
export type RiskLevel = 'LOW' | 'MEDIUM' | 'HIGH' | 'CRITICAL';

/**
 * 严重程度 / Severity
 */
export type Severity = 'INFO' | 'LOW' | 'MEDIUM' | 'HIGH' | 'CRITICAL';

/**
 * 权限类型 / Permission Type
 */
export type PermissionType = 'network' | 'filesystem' | 'crypto' | 'process' | 'environment';

/**
 * 权限级别 / Permission Level
 */
export type PermissionLevel = 'read' | 'write' | 'execute';

/**
 * 审计状态 / Audit Status
 */
export type AuditStatus = 'APPROVED' | 'REJECTED' | 'PENDING_MANUAL_REVIEW';

/**
 * 文件操作类型 / File Operation Type
 */
export type FileOperation = 'read' | 'write' | 'delete' | 'mkdir';

/**
 * HTTP 方法 / HTTP Method
 */
export type HttpMethod = 'GET' | 'POST' | 'PUT' | 'DELETE' | 'PATCH' | 'HEAD' | 'OPTIONS';

/**
 * 问题分类 / Issue Category
 */
export type IssueCategory = 'network' | 'filesystem' | 'crypto' | 'injection' | 'privacy' | 'dependency';

/**
 * 测试执行状态 / Test Execution Status
 */
export type TestStatus = 'success' | 'error' | 'timeout';

/**
 * 审计配置 / Audit Configuration
 */
export interface AuditConfig {
  /** Level 1 静态扫描配置 / Level 1 static scan config */
  level1?: {
    /** 是否启用 CVE 检查 / Enable CVE checking */
    enableCVECheck?: boolean;
    /** 忽略的规则 / Ignored rules */
    ignoredRules?: string[];
  };

  /** Level 2 沙箱配置 / Level 2 sandbox config */
  level2?: {
    /** 沙箱超时时间（毫秒）/ Sandbox timeout (ms) */
    timeout?: number;
    /** 最大内存使用（MB）/ Max memory (MB) */
    maxMemory?: number;
    /** 最大 CPU 使用率（百分比）/ Max CPU usage (%) */
    maxCpuUsage?: number;
    /** 允许的域名列表 / Allowed domains */
    allowedDomains?: string[];
    /** 允许的路径列表 / Allowed paths */
    allowedPaths?: string[];
  };

  /** Level 3 人工审核配置 / Level 3 manual review config */
  level3?: {
    /** 是否强制人工审核 / Force manual review */
    forceManualReview?: boolean;
    /** 审核者邮箱 / Reviewer email */
    reviewerEmail?: string;
  };
}

/**
 * Skill 信息 / Skill Information
 */
export interface SkillInfo {
  /** Skill 名称 / Skill name */
  name: string;
  /** Skill 版本 / Skill version */
  version: string;
  /** Skill 描述 / Skill description */
  description?: string;
  /** Skill 作者 / Skill author */
  author?: string;
  /** 最后修改时间 / Last modified time */
  lastModified?: string;
  /** Skill 大小（字节）/ Skill size (bytes) */
  size?: number;
}

/**
 * 审计上下文 / Audit Context
 */
export interface AuditContext {
  /** 审计 ID / Audit ID */
  auditId: string;
  /** 审计开始时间 / Audit start time */
  startTime: Date;
  /** 当前审计级别 / Current audit level */
  currentLevel: AuditLevel;
  /** 审计配置 / Audit configuration */
  config: AuditConfig;
  /** Skill 信息 / Skill information */
  skillInfo: SkillInfo;
}

/**
 * 审计指标 / Audit Metrics
 */
export interface AuditMetrics {
  /** Level 1 耗时（毫秒）/ Level 1 duration (ms) */
  level1Duration: number;
  /** Level 2 耗时（毫秒）/ Level 2 duration (ms) */
  level2Duration?: number;
  /** 总耗时（毫秒）/ Total duration (ms) */
  totalDuration: number;
  /** 发现的问题数 / Number of findings */
  totalFindings: number;
  /** CRITICAL 问题数 / Number of critical findings */
  criticalFindings: number;
  /** HIGH 问题数 / Number of high findings */
  highFindings: number;
  /** 权限数 / Number of permissions */
  permissionsCount: number;
  /** 异常行为数 / Number of anomalies */
  anomaliesCount: number;
}

/**
 * 缓存条目 / Cache Entry
 */
export interface CacheEntry<T> {
  /** 缓存值 / Cached value */
  value: T;
  /** 缓存时间 / Cache time */
  timestamp: number;
  /** 过期时间（毫秒）/ Expiration time (ms) */
  ttl: number;
}

/**
 * 审计结果摘要 / Audit Result Summary
 */
export interface AuditResultSummary {
  /** 审计 ID / Audit ID */
  auditId: string;
  /** Skill 名称 / Skill name */
  skillName: string;
  /** 审计状态 / Audit status */
  status: AuditStatus;
  /** 总体风险等级 / Overall risk level */
  riskLevel: RiskLevel;
  /** 总体得分 / Overall score */
  score: number;
  /** 需要人工审核 / Requires manual review */
  requiresManualReview: boolean;
  /** 人工审核原因列表 / Manual review reasons */
  manualReviewReasons: string[];
  /** 审计时间戳 / Audit timestamp */
  timestamp: string;
  /** 建议 / Recommendation */
  recommendation: string;
}

/**
 * Skill 许可证信息 / Skill License Information
 */
export interface SkillLicense {
  /** 许可证类型 / License type */
  type: 'MIT' | 'Apache-2.0' | 'GPL-3.0' | 'BSD-3-Clause' | 'ISC' | 'Other';
  /** 许可证文本 / License text */
  text?: string;
  /** 许可证 URL / License URL */
  url?: string;
}

/**
 * 依赖项信息 / Dependency Information
 */
export interface DependencyInfo {
  /** 依赖项名称 / Dependency name */
  name: string;
  /** 版本 / Version */
  version: string;
  /** 是否有已知漏洞 / Has known vulnerabilities */
  hasVulnerabilities?: boolean;
  /** 漏洞列表 / Vulnerabilities */
  vulnerabilities?: string[];
  /** 许可证 / License */
  license?: string;
}

/**
 * 报告格式 / Report Format
 */
export type ReportFormat = 'json' | 'html' | 'markdown' | 'pdf';

/**
 * 审计报告选项 / Report Options
 */
export interface ReportOptions {
  /** 报告格式 / Report format */
  format: ReportFormat;
  /** 包含详细信息 / Include detailed information */
  includeDetails?: boolean;
  /** 包含建议 / Include recommendations */
  includeRecommendations?: boolean;
  /** 包含权限列表 / Include permissions */
  includePermissions?: boolean;
  /** 输出路径 / Output path */
  outputPath: string;
}
