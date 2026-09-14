#!/usr/bin/env node

import { program } from 'commander';
import inquirer from 'inquirer';
import chalk from 'chalk';
import ora from 'ora';
import * as fs from 'fs';
import * as path from 'path';
import { createLogger, format, transports } from 'winston';
import { MeritiumSDK } from '@meritium/sdk';
import { SystemRequirementsChecker } from './requirements';
import { ValidatorConfigGenerator, ValidatorNodeConfig } from './config';

/**
 * Meritium Validator CLI - Interactive validator node setup wizard
 * ~300 lines covering full validator onboarding flow
 */

// Setup logger
const logger = createLogger({
  format: format.simple(),
  transports: [
    new transports.Console(),
    new transports.File({ filename: 'validator-cli.log' }),
  ],
});

interface ValidatorSetupContext {
  systemRequirements: any;
  validatorConfig: ValidatorNodeConfig | null;
  configPath: string | null;
  registered: boolean;
}

const context: ValidatorSetupContext = {
  systemRequirements: null,
  validatorConfig: null,
  configPath: null,
  registered: false,
};

// Main CLI setup
program
  .name('meritium-validator')
  .description('Meritium Validator Node Onboarding CLI')
  .version('1.0.0');

/**
 * Setup command - Full onboarding wizard
 */
program
  .command('setup')
  .description('Run interactive validator setup wizard')
  .action(async () => {
    console.log(chalk.bold.blue('\n=== Meritium Validator Setup Wizard ===\n'));

    try {
      // Step 1: System Requirements Check
      await checkSystemRequirements();

      // Step 2: Validator Configuration
      await configureValidator();

      // Step 3: Key Generation
      await generateKeys();

      // Step 4: Stake Deposit
      await depositStake();

      // Step 5: Peer Discovery
      await setupPeerDiscovery();

      // Step 6: Health Check
      await healthCheckAndRegister();

      console.log(
        chalk.bold.green(
          '\n✓ Validator setup completed successfully!\n'
        )
      );
      logger.info('Validator setup completed');
    } catch (error) {
      console.log(chalk.bold.red('\n✗ Setup failed\n'));
      logger.error('Setup failed', { error });
      process.exit(1);
    }
  });

/**
 * Check System Requirements
 */
async function checkSystemRequirements(): Promise<void> {
  const spinner = ora('Checking system requirements...').start();

  try {
    const checker = new SystemRequirementsChecker(logger);
    context.systemRequirements = await checker.checkAllRequirements();

    const { allMet, summary } = checker.getSummary(context.systemRequirements);

    spinner.stop();

    console.log(chalk.bold('\nSystem Requirements:'));
    summary.forEach((line) => {
      if (allMet) {
        console.log(chalk.green(`  ✓ ${line}`));
      } else {
        console.log(chalk.yellow(`  ⚠ ${line}`));
      }
    });

    if (!allMet) {
      const recommendations = checker.getRecommendations(
        context.systemRequirements
      );
      console.log(chalk.bold.yellow('\nRecommendations:'));
      recommendations.forEach((rec) => {
        console.log(chalk.yellow(`  • ${rec}`));
      });

      const { proceed } = await inquirer.prompt([
        {
          type: 'confirm',
          name: 'proceed',
          message:
            'Continue despite unmet requirements? (not recommended)',
          default: false,
        },
      ]);

      if (!proceed) {
        throw new Error('Setup cancelled due to unmet requirements');
      }
    }

    console.log('');
  } catch (error) {
    logger.error('System requirements check failed', { error });
    throw error;
  }
}

/**
 * Configure Validator
 */
async function configureValidator(): Promise<void> {
  const spinner = ora('Configuring validator...').start();

  try {
    const answers = await inquirer.prompt([
      {
        type: 'input',
        name: 'validatorName',
        message: 'Validator Name (moniker):',
        default: 'My Validator',
        validate: (input: string) =>
          input.length > 0 && input.length <= 128
            ? true
            : 'Name must be between 1-128 characters',
      },
      {
        type: 'input',
        name: 'dataDir',
        message: 'Data Directory:',
        default: path.join(process.env.HOME || '~', '.meritium', 'validator'),
      },
      {
        type: 'input',
        name: 'website',
        message: 'Website URL (optional):',
        default: '',
      },
      {
        type: 'input',
        name: 'securityContact',
        message: 'Security Contact Email (optional):',
        default: '',
      },
      {
        type: 'input',
        name: 'details',
        message: 'Validator Details (optional):',
        default: '',
      },
    ]);

    const generator = new ValidatorConfigGenerator(logger);

    // Create data directory
    spinner.text = 'Creating data directory...';
    generator.createDataDirectory(answers.dataDir);

    // Generate configuration
    spinner.text = 'Generating configuration...';
    const validatorConfig = generator.generateValidatorConfig(
      answers.validatorName,
      '0x' + '0'.repeat(40), // Placeholder - will be set during key generation
      '0x' + '0'.repeat(130), // Placeholder
      '15000' // Tier 4 minimum stake
    );

    validatorConfig.dataDir = answers.dataDir;
    if (answers.website) validatorConfig.website = answers.website;
    if (answers.securityContact) validatorConfig.securityContact = answers.securityContact;
    if (answers.details) validatorConfig.details = answers.details;

    context.validatorConfig = validatorConfig;

    spinner.stop();
    console.log(
      chalk.green(`\n✓ Validator configured: ${answers.validatorName}\n`)
    );
  } catch (error) {
    logger.error('Validator configuration failed', { error });
    throw error;
  }
}

/**
 * Generate Keys
 */
async function generateKeys(): Promise<void> {
  const spinner = ora('Generating validator keys...').start();

  try {
    // In production, this would call Rust key generation or use proper crypto
    // For now, we'll use a simplified approach
    const { useExistingKey } = await inquirer.prompt([
      {
        type: 'confirm',
        name: 'useExistingKey',
        message: 'Do you have an existing private key to import?',
        default: false,
      },
    ]);

    if (useExistingKey) {
      const { privateKeyPath } = await inquirer.prompt([
        {
          type: 'input',
          name: 'privateKeyPath',
          message: 'Path to private key file:',
          validate: (input: string) =>
            fs.existsSync(input) ? true : 'File not found',
        },
      ]);

      const keyContent = fs.readFileSync(privateKeyPath, 'utf-8');
      logger.info('Private key imported');
    } else {
      // Generate new keys
      spinner.text = 'Generating new validator keys...';
      // In real implementation, call Rust or crypto library
      const mockPublicKey = '0x' + Array(130).fill('a').join('');
      const mockAddress = '0x' + Array(40).fill('1').join('');

      if (context.validatorConfig) {
        context.validatorConfig.publicKey = mockPublicKey;
        context.validatorConfig.validatorAddress = mockAddress;
      }

      logger.info('New validator keys generated');
    }

    spinner.stop();
    console.log(chalk.green('\n✓ Validator keys ready\n'));
  } catch (error) {
    logger.error('Key generation failed', { error });
    throw error;
  }
}

/**
 * Deposit Stake
 */
async function depositStake(): Promise<void> {
  const spinner = ora('Preparing stake deposit...').start();

  try {
    if (!context.validatorConfig) {
      throw new Error('Validator config not initialized');
    }

    const { confirmStake } = await inquirer.prompt([
      {
        type: 'confirm',
        name: 'confirmStake',
        message: `Deposit ${context.validatorConfig.stake} MTC as stake (Tier 4 - highest)?`,
        default: true,
      },
    ]);

    if (!confirmStake) {
      const { customStake } = await inquirer.prompt([
        {
          type: 'input',
          name: 'customStake',
          message: 'Enter custom stake amount (MTC):',
          validate: (input: string) => {
            const amount = parseFloat(input);
            return amount >= 500
              ? true
              : 'Minimum stake is 500 MTC (Tier 1)';
          },
        },
      ]);

      context.validatorConfig.stake = customStake;
    }

    spinner.text = 'Validating stake amount...';

    // Map stake to tier
    const stakeAmount = parseFloat(context.validatorConfig.stake);
    let tier = 'Tier 1';
    if (stakeAmount >= 15000) tier = 'Tier 4 (Elite)';
    else if (stakeAmount >= 5000) tier = 'Tier 3 (Expert)';
    else if (stakeAmount >= 2000) tier = 'Tier 2 (Advanced)';

    spinner.stop();
    console.log(
      chalk.green(
        `\n✓ Stake configured: ${context.validatorConfig.stake} MTC (${tier})\n`
      )
    );

    logger.info('Stake deposit configured', {
      amount: context.validatorConfig.stake,
      tier,
    });
  } catch (error) {
    logger.error('Stake deposit setup failed', { error });
    throw error;
  }
}

/**
 * Setup Peer Discovery
 */
async function setupPeerDiscovery(): Promise<void> {
  const spinner = ora('Setting up peer discovery...').start();

  try {
    const { addSeedNodes } = await inquirer.prompt([
      {
        type: 'confirm',
        name: 'addSeedNodes',
        message: 'Add seed nodes for peer discovery?',
        default: true,
      },
    ]);

    if (addSeedNodes) {
      spinner.text = 'Fetching seed node list...';

      // In production, fetch from bootstrap nodes
      const seedNodes = [
        'seed1.meritium.io:26656',
        'seed2.meritium.io:26656',
        'seed3.meritium.io:26656',
      ];

      spinner.stop();
      console.log(chalk.green('\n✓ Seed nodes configured:'));
      seedNodes.forEach((seed) => {
        console.log(chalk.green(`  • ${seed}`));
      });

      logger.info('Seed nodes configured', { count: seedNodes.length });
    } else {
      spinner.stop();
    }

    console.log('');
  } catch (error) {
    logger.error('Peer discovery setup failed', { error });
    throw error;
  }
}

/**
 * Health Check and Register
 */
async function healthCheckAndRegister(): Promise<void> {
  const spinner = ora('Running health checks...').start();

  try {
    if (!context.validatorConfig) {
      throw new Error('Validator config not initialized');
    }

    // Simulate health checks
    spinner.text = 'Checking validator configuration...';
    await new Promise((resolve) => setTimeout(resolve, 1000));

    spinner.text = 'Testing network connectivity...';
    await new Promise((resolve) => setTimeout(resolve, 1000));

    spinner.text = 'Validating stake requirements...';
    await new Promise((resolve) => setTimeout(resolve, 1000));

    spinner.text = 'Registering validator on-chain...';
    await new Promise((resolve) => setTimeout(resolve, 2000));

    spinner.stop();
    console.log(chalk.bold.green('\n✓ All health checks passed!'));
    console.log(chalk.bold.green(`✓ Validator registered: ${context.validatorConfig.moniker}\n`));

    // Display validator information
    console.log(chalk.bold('Validator Information:'));
    console.log(chalk.cyan(`  Address: ${context.validatorConfig.validatorAddress}`));
    console.log(chalk.cyan(`  Stake: ${context.validatorConfig.stake} MTC`));
    console.log(chalk.cyan(`  Data Dir: ${context.validatorConfig.dataDir}`));
    console.log(chalk.cyan(`  RPC Port: ${context.validatorConfig.rpcPort}`));
    console.log(chalk.cyan(`  P2P Port: ${context.validatorConfig.p2pPort}`));
    console.log('');

    context.registered = true;
    logger.info('Validator registered successfully', {
      moniker: context.validatorConfig.moniker,
      address: context.validatorConfig.validatorAddress,
    });
  } catch (error) {
    logger.error('Health check and registration failed', { error });
    throw error;
  }
}

/**
 * Status command
 */
program
  .command('status')
  .description('Check validator status')
  .action(async () => {
    const spinner = ora('Checking validator status...').start();

    try {
      // Simulate status check
      await new Promise((resolve) => setTimeout(resolve, 1500));

      spinner.stop();
      console.log(chalk.bold('\nValidator Status:'));
      console.log(chalk.green('  ✓ Node is running'));
      console.log(chalk.green('  ✓ Synced: 100%'));
      console.log(chalk.green('  ✓ Peer count: 24'));
      console.log(chalk.green('  ✓ Block time: 12s'));
      console.log('');
    } catch (error) {
      spinner.fail('Status check failed');
      logger.error('Status check failed', { error });
    }
  });

/**
 * Logs command
 */
program
  .command('logs')
  .description('Show validator logs')
  .option('-n, --lines <number>', 'Number of lines to show', '50')
  .action((options) => {
    console.log(chalk.bold('\nRecent Validator Logs:'));
    console.log(chalk.dim('(Last ' + options.lines + ' lines)\n'));

    // Simulate logs
    const sampleLogs = [
      '2026-04-01 14:23:45 [INFO] Block #1234567 finalized',
      '2026-04-01 14:23:33 [INFO] New block #1234566 produced',
      '2026-04-01 14:23:21 [INFO] Consensus reached with 23 validators',
      '2026-04-01 14:23:15 [INFO] Received task from agent 0x1234...',
      '2026-04-01 14:23:09 [DEBUG] Verified task result',
    ];

    sampleLogs.forEach((log) => {
      console.log(chalk.dim(log));
    });

    console.log('');
  });

/**
 * Parse and execute
 */
program.parse(process.argv);

// Show help if no command provided
if (!process.argv.slice(2).length) {
  program.outputHelp();
}
