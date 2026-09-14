import { HardhatUserConfig } from "hardhat/config";
import "@nomicfoundation/hardhat-toolbox";
import "@nomicfoundation/hardhat-foundry";
import "hardhat-gas-reporter";
import "solidity-coverage";
import * as dotenv from "dotenv";

dotenv.config();

const config: HardhatUserConfig = {
  solidity: {
    version: "0.8.24",
    settings: {
      optimizer: {
        enabled: true,
        runs: 200,
      },
      viaIR: true, // Enable IR compilation for gas optimization
    },
  },
  networks: {
    // Local development network
    hardhat: {
      chainId: 31337,
      allowUnlimitedContractSize: false,
      mining: {
        auto: true,
        interval: 0,
      },
    },
    // Meritium testnet
    "meritium-testnet": {
      url: process.env.TESTNET_RPC_URL || "http://localhost:8545",
      chainId: 12345, // Testnet Chain ID
      accounts: process.env.TESTNET_PRIVATE_KEY
        ? [process.env.TESTNET_PRIVATE_KEY]
        : [],
    },
    // Meritium mainnet
    "meritium-mainnet": {
      url: process.env.MAINNET_RPC_URL || "http://localhost:8545",
      chainId: 77777, // Mainnet Chain ID (to be determined)
      accounts: process.env.MAINNET_PRIVATE_KEY
        ? [process.env.MAINNET_PRIVATE_KEY]
        : [],
    },
  },
  gasReporter: {
    enabled: process.env.REPORT_GAS !== undefined,
    currency: "USD",
    gasPrice: 50, // Gwei
    coinmarketcap: process.env.COINMARKETCAP_API_KEY,
  },
  etherscan: {
    apiKey: {
      "meritium-testnet": process.env.TESTNET_EXPLORER_API_KEY || "",
      "meritium-mainnet": process.env.MAINNET_EXPLORER_API_KEY || "",
    },
    customChains: [
      {
        network: "meritium-testnet",
        chainId: 12345,
        urls: {
          apiURL: process.env.TESTNET_EXPLORER_API_URL || "",
          browserURL: process.env.TESTNET_EXPLORER_URL || "",
        },
      },
      {
        network: "meritium-mainnet",
        chainId: 77777,
        urls: {
          apiURL: process.env.MAINNET_EXPLORER_API_URL || "",
          browserURL: process.env.MAINNET_EXPLORER_URL || "",
        },
      },
    ],
  },
  paths: {
    sources: "./src",
    tests: "./test",
    cache: "./cache",
    artifacts: "./artifacts",
  },
  mocha: {
    timeout: 40000,
  },
};

export default config;
