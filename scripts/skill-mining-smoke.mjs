#!/usr/bin/env node

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { ethers } from "ethers";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(__dirname, "..");
const rpcUrl = process.env.RPC_URL ?? "http://127.0.0.1:8545";

const DEFAULT_KEYS = [
  "0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80",
  "0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d",
  "0x5de4111afa1a4b94908f83103eb1f1706367c2e68ca870fc3fb9a804cdab365a",
];

function artifact(contractPath) {
  return JSON.parse(fs.readFileSync(path.join(root, contractPath), "utf8"));
}

function assert(condition, message) {
  if (!condition) {
    throw new Error(message);
  }
}

export function formatRewardSignalLog(log) {
  return {
    address: log.address,
    blockNumber: Number(log.blockNumber),
    transactionHash: log.transactionHash,
    logIndex: Number(log.index ?? log.logIndex),
    topics: [...log.topics],
    data: log.data,
  };
}

async function deploy(factory, ...args) {
  const contract = await factory.deploy(...args);
  await contract.waitForDeployment();
  return contract;
}

async function main() {
  const provider = new ethers.JsonRpcProvider(rpcUrl);
  const network = await provider.getNetwork();

  const [deployerKey, agentKey, verifierKey] = [
    process.env.DEPLOYER_PRIVATE_KEY ?? DEFAULT_KEYS[0],
    process.env.AGENT_PRIVATE_KEY ?? DEFAULT_KEYS[1],
    process.env.VERIFIER_PRIVATE_KEY ?? DEFAULT_KEYS[2],
  ];

  const deployerWallet = new ethers.Wallet(deployerKey, provider);
  const agentWallet = new ethers.Wallet(agentKey, provider);
  const verifierWallet = new ethers.Wallet(verifierKey, provider);
  const deployer = new ethers.NonceManager(deployerWallet);
  const agent = new ethers.NonceManager(agentWallet);
  const verifier = new ethers.NonceManager(verifierWallet);

  const agentRegistryArtifact = artifact("contracts/out/AgentRegistry.sol/AgentRegistry.json");
  const taskMarketArtifact = artifact("contracts/out/TaskMarket.sol/TaskMarket.json");

  const AgentRegistry = new ethers.ContractFactory(
    agentRegistryArtifact.abi,
    agentRegistryArtifact.bytecode.object,
    deployer
  );
  const agentRegistry = await deploy(AgentRegistry);

  const TaskMarket = new ethers.ContractFactory(
    taskMarketArtifact.abi,
    taskMarketArtifact.bytecode.object,
    deployer
  );
  const taskMarket = await deploy(TaskMarket, await agentRegistry.getAddress());

  await (await taskMarket.connect(deployer).setVerifier(verifierWallet.address)).wait();

  const agentId = ethers.id(`skill-mining-agent:${Date.now()}`);
  const taskId = ethers.id(`skill-mining-task:${Date.now()}`);
  const resultHash = ethers.id("skill-mining-result:v1");
  const resultURI = "ipfs://meritium/skill-mining-smoke-result-v1";
  const taskReward = ethers.parseEther("1");

  await (
    await agentRegistry.connect(agent).registerAgent(agentId, {
      value: ethers.parseEther("500"),
    })
  ).wait();

  await (
    await taskMarket.connect(deployer).createTask(taskId, 0, taskReward, {
      value: taskReward,
    })
  ).wait();

  const openTasksBefore = await taskMarket.getOpenTasks();
  assert(openTasksBefore.includes(taskId), "created task is not listed as open");

  await (await taskMarket.connect(agent).acceptTask(taskId, agentId)).wait();
  const acceptedTask = await taskMarket.getTask(taskId);
  assert(Number(acceptedTask.status) === 1, "task was not assigned after acceptTask");
  assert(acceptedTask.assignee === agentId, "task assignee is not the accepting agent");

  await (await taskMarket.connect(agent).submitTaskResult(taskId, resultHash, resultURI)).wait();
  const completedTask = await taskMarket.getTask(taskId);
  assert(Number(completedTask.status) === 2, "task was not completed after submitTaskResult");

  const [storedHash, storedURI, submittedAt] = await taskMarket.getTaskResult(taskId);
  assert(storedHash === resultHash, "stored resultHash mismatch");
  assert(storedURI === resultURI, "stored resultURI mismatch");
  assert(Number(submittedAt) > 0, "submittedAt was not recorded");

  await (await taskMarket.connect(verifier).verifyTask(taskId, 95)).wait();
  const verifiedTask = await taskMarket.getTask(taskId);
  assert(Number(verifiedTask.status) === 3, "task was not verified");
  assert(Number(verifiedTask.qualityScore) === 95, "qualityScore mismatch");

  const rewardSignals = await taskMarket.queryFilter(
    taskMarket.filters.TaskRewardSignal(taskId, agentId)
  );
  assert(rewardSignals.length === 1, "TaskRewardSignal was not emitted");

  const rewardSignal = rewardSignals[0].args;
  assert(rewardSignal.taskId === taskId, "reward signal taskId mismatch");
  assert(rewardSignal.agentId === agentId, "reward signal agentId mismatch");
  assert(rewardSignal.baseReward === taskReward, "reward signal baseReward mismatch");
  assert(Number(rewardSignal.qualityScore) === 95, "reward signal qualityScore mismatch");
  assert(Number(rewardSignal.createdAt) === Number(verifiedTask.createdAt), "reward signal createdAt mismatch");
  assert(Number(rewardSignal.completedAt) === Number(verifiedTask.completedAt), "reward signal completedAt mismatch");
  assert(rewardSignal.resultHash === resultHash, "reward signal resultHash mismatch");
  assert(rewardSignal.resultURI === resultURI, "reward signal resultURI mismatch");

  const output = {
    ok: true,
    rpcUrl,
    chainId: Number(network.chainId),
    contracts: {
      agentRegistry: await agentRegistry.getAddress(),
      taskMarket: await taskMarket.getAddress(),
    },
    agent: {
      agentId,
      masterWallet: agentWallet.address,
    },
    task: {
      taskId,
      status: Number(verifiedTask.status),
      qualityScore: Number(verifiedTask.qualityScore),
      resultHash: storedHash,
      resultURI: storedURI,
      submittedAt: Number(submittedAt),
      rewardSignal: {
        baseReward: rewardSignal.baseReward.toString(),
        qualityScore: Number(rewardSignal.qualityScore),
        createdAt: Number(rewardSignal.createdAt),
        completedAt: Number(rewardSignal.completedAt),
        resultHash: rewardSignal.resultHash,
        resultURI: rewardSignal.resultURI,
      },
      rewardSignalLog: formatRewardSignalLog(rewardSignals[0]),
    },
    flow: [
      "registerAgent",
      "createTask",
      "getOpenTasks",
      "acceptTask",
      "submitTaskResult",
      "getTaskResult",
      "verifyTask",
    ],
  };

  console.log(JSON.stringify(output, null, 2));
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch((error) => {
    console.error(error);
    process.exit(1);
  });
}
