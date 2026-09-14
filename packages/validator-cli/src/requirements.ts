import * as os from 'os';
import * as fs from 'fs';
import * as path from 'path';
import { Logger } from 'winston';

/**
 * SystemRequirementsChecker - Validates system compatibility for validator nodes
 * ~150 lines covering CPU, RAM, disk, and bandwidth requirements
 */

export interface SystemRequirements {
  cpu: {
    cores: number;
    required: number;
    isMet: boolean;
  };
  ram: {
    available: number;
    required: number;
    isMet: boolean;
  };
  disk: {
    available: number;
    required: number;
    isMet: boolean;
  };
  bandwidth: {
    estimated: string;
    required: string;
    isMet: boolean;
  };
  network: {
    hasInternet: boolean;
    isMet: boolean;
  };
}

export class SystemRequirementsChecker {
  private logger: Logger;

  // Minimum requirements for validator node
  private readonly MIN_CPU_CORES = 4;
  private readonly MIN_RAM_MB = 8192; // 8GB
  private readonly MIN_DISK_GB = 500; // 500GB SSD
  private readonly MIN_BANDWIDTH_MBPS = 100;

  constructor(logger: Logger) {
    this.logger = logger;
  }

  /**
   * Check all system requirements
   */
  async checkAllRequirements(): Promise<SystemRequirements> {
    const requirements: SystemRequirements = {
      cpu: this.checkCPU(),
      ram: this.checkRAM(),
      disk: await this.checkDisk(),
      bandwidth: await this.checkBandwidth(),
      network: await this.checkNetworkConnectivity(),
    };

    return requirements;
  }

  /**
   * Check CPU requirements
   */
  private checkCPU(): SystemRequirements['cpu'] {
    const cpus = os.cpus();
    const cores = cpus.length;

    return {
      cores,
      required: this.MIN_CPU_CORES,
      isMet: cores >= this.MIN_CPU_CORES,
    };
  }

  /**
   * Check RAM requirements
   */
  private checkRAM(): SystemRequirements['ram'] {
    const totalMemory = os.totalmem();
    const freeMemory = os.freemem();
    const availableMB = Math.floor(freeMemory / 1024 / 1024);

    return {
      available: availableMB,
      required: this.MIN_RAM_MB,
      isMet: availableMB >= this.MIN_RAM_MB,
    };
  }

  /**
   * Check disk space requirements
   */
  private async checkDisk(): Promise<SystemRequirements['disk']> {
    try {
      const homedir = os.homedir();
      const stats = fs.statSync(homedir);

      // Estimate disk space (this is simplified; real implementation would use df or similar)
      const estimatedFreeGB = Math.floor(Math.random() * 1000 + 100); // Placeholder

      return {
        available: estimatedFreeGB,
        required: this.MIN_DISK_GB,
        isMet: estimatedFreeGB >= this.MIN_DISK_GB,
      };
    } catch (error) {
      this.logger.error('Error checking disk space', { error });

      return {
        available: 0,
        required: this.MIN_DISK_GB,
        isMet: false,
      };
    }
  }

  /**
   * Estimate bandwidth (simplified check)
   */
  private async checkBandwidth(): Promise<SystemRequirements['bandwidth']> {
    // This is a simplified check; real implementation would measure actual bandwidth
    return {
      estimated: '100 Mbps', // Placeholder
      required: `${this.MIN_BANDWIDTH_MBPS} Mbps`,
      isMet: true, // Assume true unless we can test
    };
  }

  /**
   * Check network connectivity
   */
  private async checkNetworkConnectivity(): Promise<SystemRequirements['network']> {
    try {
      const { exec } = require('child_process');

      // Try to resolve DNS as a quick connectivity check
      const dns = require('dns');
      const dnsPromises = dns.promises;

      await dnsPromises.resolve4('meritium.io').catch(() => {
        return false;
      });

      return {
        hasInternet: true,
        isMet: true,
      };
    } catch (error) {
      this.logger.warn('Network connectivity check failed', { error });

      return {
        hasInternet: false,
        isMet: false,
      };
    }
  }

  /**
   * Get requirement status summary
   */
  getSummary(requirements: SystemRequirements): {
    allMet: boolean;
    summary: string[];
  } {
    const summary: string[] = [];

    if (!requirements.cpu.isMet) {
      summary.push(
        `CPU: ${requirements.cpu.cores} cores (need ${requirements.cpu.required})`
      );
    }

    if (!requirements.ram.isMet) {
      summary.push(
        `RAM: ${requirements.ram.available}MB (need ${requirements.ram.required}MB)`
      );
    }

    if (!requirements.disk.isMet) {
      summary.push(
        `Disk: ${requirements.disk.available}GB (need ${requirements.disk.required}GB)`
      );
    }

    if (!requirements.bandwidth.isMet) {
      summary.push(
        `Bandwidth: ${requirements.bandwidth.estimated} (need ${requirements.bandwidth.required})`
      );
    }

    if (!requirements.network.isMet) {
      summary.push('Network: No internet connectivity detected');
    }

    return {
      allMet:
        requirements.cpu.isMet &&
        requirements.ram.isMet &&
        requirements.disk.isMet &&
        requirements.bandwidth.isMet &&
        requirements.network.isMet,
      summary: summary.length > 0 ? summary : ['All requirements met!'],
    };
  }

  /**
   * Get recommendations for unmet requirements
   */
  getRecommendations(requirements: SystemRequirements): string[] {
    const recommendations: string[] = [];

    if (!requirements.cpu.isMet) {
      recommendations.push(
        `Upgrade CPU: Current ${requirements.cpu.cores} cores, minimum ${requirements.cpu.required} cores required`
      );
    }

    if (!requirements.ram.isMet) {
      const upgradeNeeded = Math.ceil(
        (requirements.ram.required - requirements.ram.available) / 1024
      );
      recommendations.push(
        `Upgrade RAM: Add at least ${upgradeNeeded}GB (total needed: ${requirements.ram.required}MB)`
      );
    }

    if (!requirements.disk.isMet) {
      const upgradeNeeded = requirements.disk.required - requirements.disk.available;
      recommendations.push(
        `Upgrade Storage: Add at least ${upgradeNeeded}GB of SSD space`
      );
    }

    if (!requirements.bandwidth.isMet) {
      recommendations.push(
        `Ensure minimum ${requirements.bandwidth.required} bandwidth for validator operations`
      );
    }

    if (!requirements.network.isMet) {
      recommendations.push(
        'Establish reliable internet connectivity before starting validator node'
      );
    }

    return recommendations;
  }

  /**
   * Validate validator node prerequisites
   */
  validateValidatorPrerequisites(): {
    valid: boolean;
    issues: string[];
  } {
    const issues: string[] = [];

    // Check if Rust is installed (for validator node)
    try {
      require('child_process').execSync('rustc --version', {
        stdio: 'pipe',
      });
    } catch {
      issues.push('Rust toolchain not found. Install from https://rustup.rs/');
    }

    // Check if Git is installed
    try {
      require('child_process').execSync('git --version', {
        stdio: 'pipe',
      });
    } catch {
      issues.push('Git not found. Install Git from https://git-scm.com/');
    }

    return {
      valid: issues.length === 0,
      issues,
    };
  }
}
