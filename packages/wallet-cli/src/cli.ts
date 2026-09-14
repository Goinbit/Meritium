#!/usr/bin/env node

/**
 * Meritium Master Wallet CLI / Meritium 主钱包命令行工具
 * 完全本地生成和管理以太坊格式钱包
 * Fully local wallet generation and management
 */

import { program } from "commander";
import chalk from "chalk";
import inquirer from "inquirer";
import * as fs from "fs";
import * as path from "path";
import { MeritiumWallet } from "./wallet";
import { KeystoreManager } from "./keystore";
import {
  validatePassword,
  validateMnemonic,
} from "./security";

// 全局变量 / Global variables
const keystore = new KeystoreManager();

/**
 * 生成新钱包命令 / Generate new wallet command
 */
program
  .command("generate")
  .description("Generate a new Meritium Master Wallet 生成新的 Meritium 主钱包")
  .option(
    "-n, --name <name>",
    "Wallet name 钱包名称 (optional, default: address prefix)"
  )
  .option("-o, --output <file>", "Output file for mnemonic 输出文件 (optional)")
  .option("--no-save", "Do not save to keystore 不保存到密钥库")
  .action(async (options) => {
    try {
      console.log(chalk.blue.bold("\n🔐 Generating New Meritium Wallet...\n"));

      // 生成新钱包 / Generate wallet
      const wallet = MeritiumWallet.generate();
      const mnemonic = wallet.getMnemonic();
      const address = wallet.getAddress();
      const agentId = wallet.generateAgentId();

      console.log(chalk.green.bold("✓ Wallet Generated Successfully!\n"));

      // 显示信息 / Display information
      console.log(chalk.yellow("Mnemonic Phrase (12 words):"));
      console.log(chalk.cyan.bold(`${mnemonic}\n`));

      console.log(chalk.yellow("Address:"));
      console.log(chalk.cyan.bold(`${address}\n`));

      console.log(chalk.yellow("Agent ID:"));
      console.log(chalk.cyan.bold(`${agentId}\n`));

      // 警告信息 / Warning
      console.log(chalk.red.bold("⚠️  IMPORTANT SECURITY NOTICE:\n"));
      console.log(
        chalk.white("1. Write down your mnemonic phrase and store it securely offline")
      );
      console.log(
        chalk.white("2. NEVER share your mnemonic phrase with anyone")
      );
      console.log(
        chalk.white("3. NEVER share your private key with anyone")
      );
      console.log(
        chalk.white("4. Anyone with your mnemonic phrase can access all funds\n")
      );

      // 保存助记词到文件（可选）/ Save mnemonic to file (optional)
      if (options.output) {
        const output = path.resolve(options.output);
        fs.writeFileSync(output, mnemonic ?? "", { mode: 0o600 });
        console.log(chalk.green(`✓ Mnemonic saved to: ${output}\n`));
      }

      // 保存到密钥库 / Save to keystore
      if (options.save !== false) {
        const { password, passwordConfirm } = await inquirer.prompt([
          {
            type: "password",
            name: "password",
            message: "Set a password to encrypt this wallet: 设置密码加密钱包",
            validate: (input) => {
              if (!input) return "Password is required 密码不能为空";
              const result = validatePassword(input);
              if (!result.valid) {
                return `Password too weak: ${result.issues[0]}`;
              }
              return true;
            },
          },
          {
            type: "password",
            name: "passwordConfirm",
            message: "Confirm password: 确认密码",
            validate: (input) => input ? true : "Password confirmation is required",
          },
        ]);

        if (password !== passwordConfirm) {
          throw new Error("Passwords do not match 密码不匹配");
        }

        const walletName = options.name || address.slice(2, 8);
        await keystore.saveWallet(wallet, password, walletName);
        console.log(
          chalk.green(`✓ Wallet saved to keystore as: ${walletName}\n`)
        );
      }

      wallet.destroy();
    } catch (error) {
      console.error(chalk.red(`✗ Error: ${(error as Error).message}\n`));
      process.exit(1);
    }
  });

/**
 * 从助记词导入钱包命令 / Import wallet from mnemonic command
 */
program
  .command("import <mnemonic>")
  .description(
    "Import wallet from mnemonic phrase 从助记词导入钱包"
  )
  .option(
    "-n, --name <name>",
    "Wallet name 钱包名称 (optional)"
  )
  .action(async (mnemonic, options) => {
    try {
      console.log(chalk.blue.bold("\n📥 Importing Wallet from Mnemonic...\n"));

      // 验证助记词 / Validate mnemonic
      if (!validateMnemonic(mnemonic)) {
        throw new Error(
          "Invalid mnemonic phrase 无效的助记词短语。请提供 12 或 24 个有效的英文单词"
        );
      }

      // 导入钱包 / Import wallet
      const wallet = MeritiumWallet.fromMnemonic(mnemonic);
      const address = wallet.getAddress();
      const agentId = wallet.generateAgentId();

      console.log(chalk.green.bold("✓ Wallet Imported Successfully!\n"));

      console.log(chalk.yellow("Address:"));
      console.log(chalk.cyan.bold(`${address}\n`));

      console.log(chalk.yellow("Agent ID:"));
      console.log(chalk.cyan.bold(`${agentId}\n`));

      // 保存到密钥库 / Save to keystore
      const { saveToKeystore } = await inquirer.prompt([
        {
          type: "confirm",
          name: "saveToKeystore",
          message: "Save wallet to keystore? 保存到密钥库?",
          default: true,
        },
      ]);

      if (saveToKeystore) {
        const { password, passwordConfirm } = await inquirer.prompt([
          {
            type: "password",
            name: "password",
            message: "Set password: 设置密码",
            validate: (input) => {
              const result = validatePassword(input);
              return result.valid ? true : `Password too weak: ${result.issues[0]}`;
            },
          },
          {
            type: "password",
            name: "passwordConfirm",
            message: "Confirm password: 确认密码",
          },
        ]);

        if (password !== passwordConfirm) {
          throw new Error("Passwords do not match");
        }

        const walletName = options.name || address.slice(2, 8);
        await keystore.saveWallet(wallet, password, walletName);
        console.log(chalk.green(`✓ Wallet saved as: ${walletName}\n`));
      }

      wallet.destroy();
    } catch (error) {
      console.error(chalk.red(`✗ Error: ${(error as Error).message}\n`));
      process.exit(1);
    }
  });

/**
 * 导出密钥库命令 / Export keystore command
 */
program
  .command("export <name>")
  .description(
    "Export wallet as encrypted keystore JSON 导出加密密钥库 JSON"
  )
  .option(
    "-o, --output <file>",
    "Output file path 输出文件路径 (default: wallet_name.json)"
  )
  .action(async (name, options) => {
    try {
      console.log(chalk.blue.bold("\n📤 Exporting Wallet...\n"));

      const { password } = await inquirer.prompt([
        {
          type: "password",
          name: "password",
          message: "Enter wallet password: 输入钱包密码",
        },
      ]);

      const wallet = await keystore.loadWallet(name, password);
      const exported = await wallet.exportKeystore(password);

      const outputFile = options.output || `${name}.json`;
      fs.writeFileSync(outputFile, exported, { mode: 0o600 });

      console.log(chalk.green(`✓ Wallet exported to: ${outputFile}\n`));
      console.log(chalk.yellow("⚠️  Store this file securely!"));
      console.log(chalk.white("   Password-protected keystore can be imported later\n"));

      wallet.destroy();
    } catch (error) {
      console.error(chalk.red(`✗ Error: ${(error as Error).message}\n`));
      process.exit(1);
    }
  });

/**
 * 显示钱包信息命令 / Display wallet info command
 */
program
  .command("info <name>")
  .description("Display wallet information 显示钱包信息")
  .action(async (name) => {
    try {
      console.log(chalk.blue.bold("\n📋 Wallet Information\n"));

      const { password } = await inquirer.prompt([
        {
          type: "password",
          name: "password",
          message: "Enter wallet password: 输入钱包密码",
        },
      ]);

      const wallet = await keystore.loadWallet(name, password);
      const info = wallet.getKeyInfo();

      console.log(chalk.yellow("Address:"));
      console.log(chalk.cyan(`${info.address}\n`));

      console.log(chalk.yellow("Agent ID:"));
      console.log(chalk.cyan(`${info.agentId}\n`));

      console.log(chalk.yellow("Public Key:"));
      console.log(chalk.cyan(`${info.publicKey}\n`));

      // 可选：显示私钥（需要额外确认）
      const { showPrivateKey } = await inquirer.prompt([
        {
          type: "confirm",
          name: "showPrivateKey",
          message: "Show private key? (⚠️  Be careful!) 显示私钥?",
          default: false,
        },
      ]);

      if (showPrivateKey) {
        console.log(chalk.red.bold("⚠️  PRIVATE KEY (KEEP SECRET):"));
        console.log(chalk.cyan(`${info.privateKey}\n`));
      }

      wallet.destroy();
    } catch (error) {
      console.error(chalk.red(`✗ Error: ${(error as Error).message}\n`));
      process.exit(1);
    }
  });

/**
 * 列出钱包命令 / List wallets command
 */
program
  .command("list")
  .description("List all wallets in keystore 列出密钥库中的所有钱包")
  .action(() => {
    try {
      const wallets = keystore.listWallets();

      if (wallets.length === 0) {
        console.log(chalk.yellow("No wallets found. 没有找到钱包。\n"));
        console.log(chalk.white("Run 'meritium-wallet generate' to create one.\n"));
        return;
      }

      console.log(chalk.blue.bold("\n📦 Saved Wallets\n"));

      wallets.forEach((wallet, index) => {
        const createdDate = new Date(wallet.createdAt).toLocaleString();
        const lastUsedDate = new Date(wallet.lastUsed).toLocaleString();

        console.log(chalk.cyan(`${index + 1}. ${wallet.name}`));
        console.log(chalk.gray(`   Address: ${wallet.address}`));
        console.log(chalk.gray(`   Created: ${createdDate}`));
        console.log(chalk.gray(`   Last used: ${lastUsedDate}\n`));
      });
    } catch (error) {
      console.error(chalk.red(`✗ Error: ${(error as Error).message}\n`));
      process.exit(1);
    }
  });

/**
 * 签名消息命令 / Sign message command
 */
program
  .command("sign <name> <message>")
  .description("Sign a message with wallet 使用钱包签名消息")
  .action(async (name, message) => {
    try {
      console.log(chalk.blue.bold("\n✍️  Signing Message...\n"));

      const { password } = await inquirer.prompt([
        {
          type: "password",
          name: "password",
          message: "Enter wallet password: 输入钱包密码",
        },
      ]);

      const wallet = await keystore.loadWallet(name, password);
      const signature = await wallet.signMessage(message);

      console.log(chalk.yellow("Message:"));
      console.log(chalk.cyan(`${message}\n`));

      console.log(chalk.yellow("Signature:"));
      console.log(chalk.cyan(`${signature}\n`));

      wallet.destroy();
    } catch (error) {
      console.error(chalk.red(`✗ Error: ${(error as Error).message}\n`));
      process.exit(1);
    }
  });

/**
 * 删除钱包命令 / Delete wallet command
 */
program
  .command("delete <name>")
  .description("Delete wallet from keystore 从密钥库删除钱包")
  .action(async (name) => {
    try {
      const { confirm } = await inquirer.prompt([
        {
          type: "confirm",
          name: "confirm",
          message: `Delete wallet '${name}'? 删除钱包? This cannot be undone! 无法撤销!`,
          default: false,
        },
      ]);

      if (!confirm) {
        console.log(chalk.yellow("Cancelled. 已取消。\n"));
        return;
      }

      await keystore.deleteWallet(name);
      console.log(chalk.green(`✓ Wallet '${name}' deleted. 钱包已删除。\n`));
    } catch (error) {
      console.error(chalk.red(`✗ Error: ${(error as Error).message}\n`));
      process.exit(1);
    }
  });

/**
 * 显示帮助信息 / Show help
 */
program
  .name("meritium-wallet")
  .description(
    chalk.cyan.bold(
      "\n🔐 Meritium Master Wallet CLI - Local wallet generation and management\n"
    )
  )
  .version("0.1.0")
  .helpOption("-h, --help", "Show this help message 显示帮助");

program.parse(process.argv);

// 如果没有提供命令，显示帮助 / Show help if no command provided
if (!process.argv.slice(2).length) {
  program.outputHelp();
}
