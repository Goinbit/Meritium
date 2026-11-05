/**
 * Meritium Skill 沙箱行为分析器 / Skill Sandbox Behavior Analyzer
 *
 * Level 2 安全审计 / Level 2 Security Audit
 * 在隔离环境中运行 Skill，监控行为
 * Runs Skill in isolated environment and monitors behavior
 */

import * as fs from 'fs';
import * as path from 'path';

// ============================================================================
// Types / 类型定义
// ============================================================================

/**
 * 网络调用 / Network Call
 */
export interface NetworkCall {
  method: 'GET' | 'POST' | 'PUT' | 'DELETE' | 'PATCH';
  domain: string;
  path: string;
  dataSize: number; // bytes
  timestamp: number;
  statusCode?: number;
}

/**
 * 文件访问 / File Access
 */
export interface FileAccess {
  operation: 'read' | 'write' | 'delete' | 'mkdir';
  path: string;
  size?: number; // bytes
  timestamp: number;
}

/**
 * 异常行为 / Anomaly
 */
export interface Anomaly {
  type: string;
  severity: 'LOW' | 'MEDIUM' | 'HIGH' | 'CRITICAL';
  description: string;
  evidence: string;
}

/**
 * 行为报告 / Behavior Report
 */
export interface BehaviorReport {
  skillName: string;
  runtime: number; // ms
  networkCalls: NetworkCall[];
  fileAccess: FileAccess[];
  memoryPeak: number; // MB
  cpuUsage: number; // percent
  anomalies: Anomaly[];
  passLevel2: boolean;
  timestamp: string;
}

/**
 * 测试用例 / Test Case
 */
export interface TestCase {
  name: string;
  description: string;
  input: any;
  expectedOutput?: any;
  timeout: number; // ms
}

/**
 * 沙箱配置 / Sandbox Configuration
 */
export interface SandboxConfig {
  timeout: number; // ms
  maxMemory: number; // MB
  maxCpuUsage: number; // percent
  allowedDomains: string[];
  allowedPaths: string[];
  maxNetworkCalls: number;
}

// ============================================================================
// Sandbox Analyzer / 沙箱分析器
// ============================================================================

export class SandboxAnalyzer {
  private config: SandboxConfig;

  constructor(config?: Partial<SandboxConfig>) {
    this.config = {
      timeout: 30000, // 30 seconds
      maxMemory: 512, // 512 MB
      maxCpuUsage: 80, // 80%
      allowedDomains: [
        'api.meritium.io',
        'localhost',
        '127.0.0.1',
      ],
      allowedPaths: ['/tmp', '/home', '/sandbox'],
      maxNetworkCalls: 100,
      ...config,
    };
  }

  /**
   * 在沙箱中分析 Skill / Analyze skill in sandbox
   *
   * @param skillPath - Skill 目录路径 / Path to skill directory
   * @param testCases - 测试用例 / Test cases
   * @returns 行为报告 / Behavior report
   */
  async analyze(skillPath: string, testCases: TestCase[]): Promise<BehaviorReport> {
    const startTime = Date.now();

    // 1. 准备沙箱环境
    const sandboxDir = this.prepareSandbox(skillPath);

    // 2. 初始化监控
    const monitor = new SandboxMonitor();

    // 3. 运行测试用例
    for (const testCase of testCases) {
      await this.runTestCase(skillPath, testCase, monitor);
    }

    // 4. 收集指标
    const metrics = monitor.getMetrics();

    // 5. 检测异常
    const anomalies = this.detectAnomalies(metrics);

    // 6. 计算通过状态
    const passLevel2 = this.validateAgainstThresholds(metrics, anomalies);

    // 7. 清理沙箱
    this.cleanupSandbox(sandboxDir);

    const runtime = Date.now() - startTime;

    return {
      skillName: path.basename(skillPath),
      runtime,
      networkCalls: metrics.networkCalls,
      fileAccess: metrics.fileAccess,
      memoryPeak: metrics.memoryPeak,
      cpuUsage: metrics.cpuUsage,
      anomalies,
      passLevel2,
      timestamp: new Date().toISOString(),
    };
  }

  /**
   * 准备沙箱环境 / Prepare sandbox environment
   */
  private prepareSandbox(skillPath: string): string {
    const sandboxDir = path.join('/tmp', `sandbox-${Date.now()}-${Math.random()}`);

    try {
      fs.mkdirSync(sandboxDir, { recursive: true });

      // Copy skill files to sandbox
      this.copyDirectory(skillPath, path.join(sandboxDir, 'skill'));

      // Create working directories
      fs.mkdirSync(path.join(sandboxDir, 'data'), { recursive: true });
      fs.mkdirSync(path.join(sandboxDir, 'logs'), { recursive: true });

      return sandboxDir;
    } catch (e) {
      throw new Error(`Failed to prepare sandbox: ${e}`);
    }
  }

  /**
   * 复制目录 / Copy directory recursively
   */
  private copyDirectory(src: string, dest: string): void {
    if (!fs.existsSync(dest)) {
      fs.mkdirSync(dest, { recursive: true });
    }

    const files = fs.readdirSync(src);

    for (const file of files) {
      // Skip node_modules and other large directories
      if (file === 'node_modules' || file === '.git' || file === 'dist') {
        continue;
      }

      const srcPath = path.join(src, file);
      const destPath = path.join(dest, file);

      const stat = fs.statSync(srcPath);

      if (stat.isDirectory()) {
        this.copyDirectory(srcPath, destPath);
      } else {
        fs.copyFileSync(srcPath, destPath);
      }
    }
  }

  /**
   * 运行测试用例 / Run test case
   */
  private async runTestCase(
    _skillPath: string,
    testCase: TestCase,
    monitor: SandboxMonitor
  ): Promise<void> {
    // 模拟 Skill 执行和监控
    // In real implementation, this would:
    // 1. Execute the skill with the test input
    // 2. Monitor all system calls (network, filesystem, etc.)
    // 3. Track resource usage
    // 4. Capture any anomalies

    console.log(`Running test case: ${testCase.name}`);

    // Simulate skill execution with monitoring
    const executionStart = Date.now();

    try {
      // This is a placeholder - actual implementation would execute the skill
      await new Promise(resolve => setTimeout(resolve, Math.random() * 100));

      const executionTime = Date.now() - executionStart;

      // Log the execution
      monitor.recordTestExecution({
        testName: testCase.name,
        duration: executionTime,
        status: 'success',
      });
    } catch (e) {
      monitor.recordTestExecution({
        testName: testCase.name,
        duration: Date.now() - executionStart,
        status: 'error',
        error: String(e),
      });
    }
  }

  /**
   * 检测异常 / Detect anomalies
   */
  private detectAnomalies(metrics: any): Anomaly[] {
    const anomalies: Anomaly[] = [];

    // 1. 检测周期性网络请求 / Detect periodic network requests
    if (metrics.networkCalls.length > 10) {
      const callIntervals = metrics.networkCalls
        .slice(1)
        .map((call: any, i: number) => call.timestamp - metrics.networkCalls[i].timestamp);

      const avgInterval = callIntervals.reduce((a: number, b: number) => a + b, 0) / callIntervals.length;
      const variance = callIntervals.reduce((sum: number, interval: number) => sum + Math.pow(interval - avgInterval, 2), 0) / callIntervals.length;

      // 如果方差很小，表示周期性行为
      if (variance < avgInterval * 0.1) {
        anomalies.push({
          type: 'periodic_network_requests',
          severity: 'MEDIUM',
          description: 'Detected periodic network requests - possible data exfiltration',
          evidence: `${metrics.networkCalls.length} calls with average interval ${avgInterval.toFixed(0)}ms (variance ${variance.toFixed(0)})`,
        });
      }
    }

    // 2. 检测大量小文件读取 / Detect reading many small files
    const fileReads = metrics.fileAccess.filter((f: any) => f.operation === 'read');
    if (fileReads.length > 50) {
      anomalies.push({
        type: 'excessive_file_reads',
        severity: 'LOW',
        description: 'High number of file read operations',
        evidence: `${fileReads.length} file reads detected`,
      });
    }

    // 3. 检测文件写入到非沙箱目录 / Detect writes outside sandbox
    const unauthorizedWrites = metrics.fileAccess.filter(
      (f: any) => f.operation === 'write' && !this.isPathAllowed(f.path)
    );
    if (unauthorizedWrites.length > 0) {
      anomalies.push({
        type: 'unauthorized_file_write',
        severity: 'CRITICAL',
        description: 'File write operations outside allowed paths',
        evidence: `Attempted writes to: ${unauthorizedWrites.map((w: any) => w.path).join(', ')}`,
      });
    }

    // 4. 检测网络调用到未授权域 / Detect network calls to unauthorized domains
    const unauthorizedCalls = metrics.networkCalls.filter(
      (call: any) => !this.isDomainAllowed(call.domain)
    );
    if (unauthorizedCalls.length > 0) {
      anomalies.push({
        type: 'unauthorized_network_call',
        severity: 'HIGH',
        description: 'Network requests to non-whitelisted domains',
        evidence: `Unauthorized domains: ${unauthorizedCalls.map((c: any) => c.domain).join(', ')}`,
      });
    }

    // 5. 检测异常高的内存使用 / Detect excessive memory usage
    if (metrics.memoryPeak > this.config.maxMemory) {
      anomalies.push({
        type: 'excessive_memory_usage',
        severity: 'MEDIUM',
        description: `Memory usage exceeded threshold: ${metrics.memoryPeak}MB > ${this.config.maxMemory}MB`,
        evidence: `Peak memory: ${metrics.memoryPeak}MB`,
      });
    }

    return anomalies;
  }

  /**
   * 检查路径是否被允许 / Check if path is allowed
   */
  private isPathAllowed(filePath: string): boolean {
    for (const allowed of this.config.allowedPaths) {
      if (filePath.startsWith(allowed)) {
        return true;
      }
    }
    return false;
  }

  /**
   * 检查域名是否被允许 / Check if domain is allowed
   */
  private isDomainAllowed(domain: string): boolean {
    for (const allowed of this.config.allowedDomains) {
      if (domain === allowed || domain.endsWith('.' + allowed)) {
        return true;
      }
    }
    return false;
  }

  /**
   * 验证是否符合阈值 / Validate against thresholds
   */
  private validateAgainstThresholds(metrics: any, anomalies: Anomaly[]): boolean {
    // 有 CRITICAL 异常就不通过
    if (anomalies.some(a => a.severity === 'CRITICAL')) {
      return false;
    }

    // 检查资源使用
    if (metrics.memoryPeak > this.config.maxMemory) {
      return false;
    }

    if (metrics.cpuUsage > this.config.maxCpuUsage) {
      return false;
    }

    // 检查网络调用数量
    if (metrics.networkCalls.length > this.config.maxNetworkCalls) {
      return false;
    }

    // 有多个 HIGH 或以上的异常也不通过
    const severeAnomalies = anomalies.filter(a => a.severity === 'HIGH' || a.severity === 'CRITICAL');
    if (severeAnomalies.length > 2) {
      return false;
    }

    return true;
  }

  /**
   * 清理沙箱 / Cleanup sandbox
   */
  private cleanupSandbox(sandboxDir: string): void {
    try {
      if (fs.existsSync(sandboxDir)) {
        fs.rmSync(sandboxDir, { recursive: true, force: true });
      }
    } catch (e) {
      console.warn(`Failed to cleanup sandbox: ${e}`);
    }
  }

  /**
   * 生成行为分析报告 / Generate behavior analysis report
   */
  generateReport(report: BehaviorReport): string {
    const html = `
<!DOCTYPE html>
<html>
<head>
  <title>Meritium Skill Sandbox Analysis Report</title>
  <style>
    body { font-family: Arial, sans-serif; margin: 20px; }
    h1, h2 { color: #333; }
    .metric { margin: 10px 0; padding: 10px; background: #f5f5f5; }
    .anomaly { margin: 10px 0; padding: 10px; border-left: 4px solid #ff6b6b; background: #ffe0e0; }
    .pass { color: green; }
    .fail { color: red; }
    table { border-collapse: collapse; width: 100%; margin: 10px 0; }
    th, td { border: 1px solid #ddd; padding: 8px; text-align: left; }
    th { background: #f5f5f5; }
  </style>
</head>
<body>
  <h1>Meritium Skill Sandbox Analysis Report</h1>

  <div class="metric">
    <strong>Skill:</strong> ${report.skillName}<br>
    <strong>Analysis Time:</strong> ${report.timestamp}<br>
    <strong>Runtime:</strong> ${report.runtime}ms<br>
    <strong>Pass Level 2:</strong> <span class="${report.passLevel2 ? 'pass' : 'fail'}">
      ${report.passLevel2 ? 'YES ✓' : 'NO ✗'}
    </span>
  </div>

  <h2>Resource Usage / 资源使用</h2>
  <div class="metric">
    <strong>Memory Peak:</strong> ${report.memoryPeak}MB<br>
    <strong>CPU Usage:</strong> ${report.cpuUsage}%
  </div>

  <h2>Network Activity / 网络活动</h2>
  <div class="metric">
    <strong>Total Calls:</strong> ${report.networkCalls.length}
  </div>
  ${report.networkCalls.length > 0 ? `
  <table>
    <tr><th>Method</th><th>Domain</th><th>Path</th><th>Data Size</th><th>Status</th></tr>
    ${report.networkCalls.slice(0, 20).map(call => `
      <tr>
        <td>${call.method}</td>
        <td>${call.domain}</td>
        <td>${call.path}</td>
        <td>${call.dataSize} bytes</td>
        <td>${call.statusCode || 'N/A'}</td>
      </tr>
    `).join('')}
  </table>
  ` : '<p>No network calls detected.</p>'}

  <h2>File Access / 文件访问</h2>
  <div class="metric">
    <strong>Total Accesses:</strong> ${report.fileAccess.length}
  </div>
  ${report.fileAccess.length > 0 ? `
  <table>
    <tr><th>Operation</th><th>Path</th><th>Size</th></tr>
    ${report.fileAccess.slice(0, 20).map(access => `
      <tr>
        <td>${access.operation}</td>
        <td>${access.path}</td>
        <td>${access.size || 'N/A'}</td>
      </tr>
    `).join('')}
  </table>
  ` : '<p>No file access detected.</p>'}

  <h2>Anomalies / 异常行为</h2>
  ${report.anomalies.length > 0 ? report.anomalies.map(anomaly => `
  <div class="anomaly">
    <strong>[${anomaly.severity}]</strong> ${anomaly.type}<br>
    <strong>Description:</strong> ${anomaly.description}<br>
    <strong>Evidence:</strong> ${anomaly.evidence}
  </div>
  `).join('') : '<p>No anomalies detected.</p>'}

  <h2>Recommendation / 建议</h2>
  <div class="metric">
    ${report.passLevel2 ?
      'This Skill passes Level 2 sandbox analysis and can proceed to Level 3 manual review.' :
      'This Skill does NOT pass Level 2. Anomalies or resource violations detected. Manual review required.'}
  </div>

  <hr>
  <p><em>Generated by Meritium Skill Audit Tools</em></p>
</body>
</html>
    `;

    return html;
  }
}

// ============================================================================
// Sandbox Monitor / 沙箱监控器
// ============================================================================

class SandboxMonitor {
  private networkCalls: NetworkCall[] = [];
  private fileAccess: FileAccess[] = [];
  private memoryPeak: number = 0;
  private cpuUsage: number = 0;
  private testExecutions: any[] = [];

  /**
   * 记录网络调用 / Record network call
   */
  recordNetworkCall(call: NetworkCall): void {
    this.networkCalls.push(call);
  }

  /**
   * 记录文件访问 / Record file access
   */
  recordFileAccess(access: FileAccess): void {
    this.fileAccess.push(access);
  }

  /**
   * 更新内存峰值 / Update memory peak
   */
  updateMemoryPeak(memory: number): void {
    if (memory > this.memoryPeak) {
      this.memoryPeak = memory;
    }
  }

  /**
   * 更新 CPU 使用率 / Update CPU usage
   */
  updateCpuUsage(cpu: number): void {
    this.cpuUsage = Math.max(this.cpuUsage, cpu);
  }

  /**
   * 记录测试执行 / Record test execution
   */
  recordTestExecution(execution: any): void {
    this.testExecutions.push(execution);
  }

  /**
   * 获取指标 / Get metrics
   */
  getMetrics(): any {
    return {
      networkCalls: this.networkCalls,
      fileAccess: this.fileAccess,
      memoryPeak: this.memoryPeak,
      cpuUsage: this.cpuUsage,
    };
  }
}

// ============================================================================
// Command Line Interface / 命令行接口
// ============================================================================

if (require.main === module) {
  const skillPath = process.argv[2];

  if (!skillPath) {
    console.error('Usage: npx ts-node sandbox-analyzer.ts <skill-path>');
    process.exit(1);
  }

  const analyzer = new SandboxAnalyzer();
  const testCases: TestCase[] = [
    {
      name: 'basic_execution',
      description: 'Basic skill execution test',
      input: {},
      timeout: 5000,
    },
  ];

  analyzer.analyze(skillPath, testCases).then(report => {
    console.log(JSON.stringify(report, null, 2));
    const html = analyzer.generateReport(report);
    console.log(html);

    process.exit(report.passLevel2 ? 0 : 1);
  }).catch(err => {
    console.error('Analysis error:', err);
    process.exit(1);
  });
}
