import * as fs from 'fs';
import * as path from 'path';
import { Logger } from 'winston';

/**
 * ValidatorConfigGenerator - Creates and manages validator node configuration
 * ~200 lines covering config file generation and management
 */

export interface ValidatorNodeConfig {
  nodeId: string;
  moniker: string;
  chainId: number;
  validatorAddress: string;
  publicKey: string;
  rpcPort: number;
  p2pPort: number;
  prometheusPort: number;
  dataDir: string;
  stake: string;
  commissionRate: number;
  minCommissionRate: number;
  maxCommissionRate: number;
  maxChangeCommissionRate: number;
  website?: string;
  securityContact?: string;
  details?: string;
}

export interface ValidatorTomlConfig {
  server: ServerConfig;
  instrumentation: InstrumentationConfig;
  node: NodeConfig;
  sync: SyncConfig;
  consensus: ConsensusConfig;
}

export interface ServerConfig {
  addr: string;
  port: number;
  readTimeout: number;
  writeTimeout: number;
}

export interface InstrumentationConfig {
  prometheus: boolean;
  prometheusPort: number;
}

export interface NodeConfig {
  moniker: string;
  nodeId: string;
  p2pPort: number;
  externalAddress: string;
  seeds: string[];
  persistentPeers: string[];
}

export interface SyncConfig {
  syncMode: 'full' | 'light' | 'archive';
  enableFastSync: boolean;
  chunkSize: number;
}

export interface ConsensusConfig {
  consensusTimeout: number;
  timeoutPropose: number;
  timeoutPrevote: number;
  timeoutPrecommit: number;
  timeoutCommit: number;
}

export class ValidatorConfigGenerator {
  private logger: Logger;
  // Manifest-aligned devnet chain ID (see deploy/protocol/protocol-manifest.v1.json)
  private readonly CHAIN_ID = 20260401;
  private readonly DEFAULT_RPC_PORT = 26657;
  private readonly DEFAULT_P2P_PORT = 26656;
  private readonly DEFAULT_PROMETHEUS_PORT = 26660;

  constructor(logger: Logger) {
    this.logger = logger;
  }

  /**
   * Generate validator node configuration
   */
  generateValidatorConfig(
    validatorName: string,
    validatorAddress: string,
    publicKey: string,
    stake: string,
    dataDir?: string
  ): ValidatorNodeConfig {
    const nodeId = this.generateNodeId();

    const config: ValidatorNodeConfig = {
      nodeId,
      moniker: validatorName,
      chainId: this.CHAIN_ID,
      validatorAddress,
      publicKey,
      rpcPort: this.DEFAULT_RPC_PORT,
      p2pPort: this.DEFAULT_P2P_PORT,
      prometheusPort: this.DEFAULT_PROMETHEUS_PORT,
      dataDir: dataDir || this.getDefaultDataDir(),
      stake,
      commissionRate: 0.05, // 5%
      minCommissionRate: 0.0,
      maxCommissionRate: 0.2, // 20%
      maxChangeCommissionRate: 0.01, // 1%
    };

    this.logger.info('Validator configuration generated', { moniker: validatorName });
    return config;
  }

  /**
   * Generate TOML configuration file
   */
  generateTomlConfig(
    nodeConfig: ValidatorNodeConfig,
    seeds: string[] = [],
    persistentPeers: string[] = []
  ): ValidatorTomlConfig {
    return {
      server: {
        addr: '127.0.0.1',
        port: nodeConfig.rpcPort,
        readTimeout: 15,
        writeTimeout: 15,
      },
      instrumentation: {
        prometheus: true,
        prometheusPort: nodeConfig.prometheusPort,
      },
      node: {
        moniker: nodeConfig.moniker,
        nodeId: nodeConfig.nodeId,
        p2pPort: nodeConfig.p2pPort,
        externalAddress: '', // To be configured by user
        seeds,
        persistentPeers,
      },
      sync: {
        syncMode: 'full',
        enableFastSync: true,
        chunkSize: 128,
      },
      consensus: {
        consensusTimeout: 30000,
        timeoutPropose: 3000,
        timeoutPrevote: 1000,
        timeoutPrecommit: 1000,
        timeoutCommit: 1000,
      },
    };
  }

  /**
   * Write configuration to file
   */
  writeConfigToFile(config: ValidatorTomlConfig, filePath: string): void {
    try {
      const tomlContent = this.convertToToml(config);
      fs.writeFileSync(filePath, tomlContent, 'utf-8');
      this.logger.info(`Configuration written to ${filePath}`);
    } catch (error) {
      this.logger.error('Error writing configuration file', { error, filePath });
      throw error;
    }
  }

  /**
   * Read configuration from file
   */
  readConfigFromFile(filePath: string): ValidatorTomlConfig {
    try {
      const content = fs.readFileSync(filePath, 'utf-8');
      return this.parseToml(content);
    } catch (error) {
      this.logger.error('Error reading configuration file', { error, filePath });
      throw error;
    }
  }

  /**
   * Update configuration file
   */
  updateConfigFile(
    filePath: string,
    updates: Partial<ValidatorTomlConfig>
  ): void {
    try {
      const existingConfig = this.readConfigFromFile(filePath);
      const mergedConfig = { ...existingConfig, ...updates };
      this.writeConfigToFile(mergedConfig, filePath);
      this.logger.info('Configuration updated', { filePath });
    } catch (error) {
      this.logger.error('Error updating configuration file', { error });
      throw error;
    }
  }

  /**
   * Validate configuration
   */
  validateConfig(config: ValidatorTomlConfig): {
    valid: boolean;
    errors: string[];
  } {
    const errors: string[] = [];

    if (!config.server?.port || config.server.port < 1024) {
      errors.push('Invalid RPC port number');
    }

    if (!config.node?.moniker || config.node.moniker.length === 0) {
      errors.push('Validator moniker is required');
    }

    if (!config.node?.nodeId || config.node.nodeId.length !== 40) {
      errors.push('Invalid node ID format');
    }

    if (
      !config.consensus?.consensusTimeout ||
      config.consensus.consensusTimeout <= 0
    ) {
      errors.push('Invalid consensus timeout');
    }

    return {
      valid: errors.length === 0,
      errors,
    };
  }

  /**
   * Create data directory structure
   */
  createDataDirectory(dataDir: string): void {
    const dirs = [
      dataDir,
      path.join(dataDir, 'config'),
      path.join(dataDir, 'data'),
      path.join(dataDir, 'keyring'),
    ];

    for (const dir of dirs) {
      if (!fs.existsSync(dir)) {
        fs.mkdirSync(dir, { recursive: true });
        this.logger.info(`Created directory: ${dir}`);
      }
    }
  }

  /**
   * Get default data directory
   */
  private getDefaultDataDir(): string {
    const home = process.env.HOME || process.env.USERPROFILE || '';
    return path.join(home, '.meritium', 'validator');
  }

  /**
   * Generate random node ID
   */
  private generateNodeId(): string {
    const chars = 'abcdef0123456789';
    let nodeId = '';
    for (let i = 0; i < 40; i++) {
      nodeId += chars.charAt(Math.floor(Math.random() * chars.length));
    }
    return nodeId;
  }

  /**
   * Convert config to TOML format
   */
  private convertToToml(config: ValidatorTomlConfig): string {
    let toml = '';

    toml += '[server]\n';
    toml += `addr = "${config.server.addr}"\n`;
    toml += `port = ${config.server.port}\n`;
    toml += `read_timeout = ${config.server.readTimeout}\n`;
    toml += `write_timeout = ${config.server.writeTimeout}\n`;
    toml += '\n';

    toml += '[instrumentation]\n';
    toml += `prometheus = ${config.instrumentation.prometheus}\n`;
    toml += `prometheus_port = ${config.instrumentation.prometheusPort}\n`;
    toml += '\n';

    toml += '[node]\n';
    toml += `moniker = "${config.node.moniker}"\n`;
    toml += `node_id = "${config.node.nodeId}"\n`;
    toml += `p2p_port = ${config.node.p2pPort}\n`;
    if (config.node.externalAddress) {
      toml += `external_address = "${config.node.externalAddress}"\n`;
    }
    if (config.node.seeds.length > 0) {
      toml += `seeds = [${config.node.seeds.map((s) => `"${s}"`).join(', ')}]\n`;
    }
    if (config.node.persistentPeers.length > 0) {
      toml += `persistent_peers = [${config.node.persistentPeers
        .map((p) => `"${p}"`)
        .join(', ')}]\n`;
    }
    toml += '\n';

    toml += '[sync]\n';
    toml += `sync_mode = "${config.sync.syncMode}"\n`;
    toml += `enable_fast_sync = ${config.sync.enableFastSync}\n`;
    toml += `chunk_size = ${config.sync.chunkSize}\n`;
    toml += '\n';

    toml += '[consensus]\n';
    toml += `consensus_timeout = ${config.consensus.consensusTimeout}\n`;
    toml += `timeout_propose = ${config.consensus.timeoutPropose}\n`;
    toml += `timeout_prevote = ${config.consensus.timeoutPrevote}\n`;
    toml += `timeout_precommit = ${config.consensus.timeoutPrecommit}\n`;
    toml += `timeout_commit = ${config.consensus.timeoutCommit}\n`;

    return toml;
  }

  /**
   * Parse TOML format
   */
  private parseToml(content: string): ValidatorTomlConfig {
    // Simplified TOML parser for basic key-value pairs
    // In production, use a proper TOML library
    const config: any = {};

    let currentSection = '';
    const lines = content.split('\n');

    for (const line of lines) {
      const trimmed = line.trim();

      if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
        currentSection = trimmed.slice(1, -1);
        config[currentSection] = {};
      } else if (trimmed && !trimmed.startsWith('#')) {
        const [key, value] = trimmed.split('=').map((s) => s.trim());
        if (key && value && currentSection) {
          config[currentSection][key] = this.parseValue(value);
        }
      }
    }

    return config as ValidatorTomlConfig;
  }

  /**
   * Parse TOML value
   */
  private parseValue(value: string): any {
    if (value === 'true') return true;
    if (value === 'false') return false;
    if (!isNaN(Number(value))) return Number(value);
    return value.replace(/^["']|["']$/g, '');
  }
}
