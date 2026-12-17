// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Test } from "forge-std/Test.sol";
import { AgentRegistry } from "../../src/AgentRegistry.sol";
import { TaskMarket } from "../../src/TaskMarket.sol";
import { ReputationOracle } from "../../src/ReputationOracle.sol";
import { SlashManager } from "../../src/SlashManager.sol";
import { ITaskMarket } from "../../src/interfaces/ITaskMarket.sol";
import { ISlashManager } from "../../src/interfaces/ISlashManager.sol";

contract MeritiumStressTest is Test {
    uint256 private constant NUM_AGENTS = 30;
    uint256 private constant NUM_TASKS = 20;

    AgentRegistry private registry;
    TaskMarket private taskMarket;
    ReputationOracle private oracle;
    SlashManager private slashManager;

    address private creator;
    address private verifier;
    address[] private agents;
    bytes32[] private agentIds;
    bytes32[] private taskIds;

    function setUp() public {
        creator = makeAddr("stress-creator");
        verifier = makeAddr("stress-verifier");
        vm.deal(creator, 100_000 ether);

        agents = new address[](NUM_AGENTS);
        agentIds = new bytes32[](NUM_AGENTS);
        taskIds = new bytes32[](NUM_TASKS);

        for (uint256 i = 0; i < NUM_AGENTS; i++) {
            agents[i] = makeAddr(string.concat("stress-agent-", vm.toString(i)));
            agentIds[i] = keccak256(abi.encodePacked("stress-agent-id-", i));
            vm.deal(agents[i], 10_000 ether);
        }
        for (uint256 i = 0; i < NUM_TASKS; i++) {
            taskIds[i] = keccak256(abi.encodePacked("stress-task-id-", i));
        }

        registry = new AgentRegistry();
        oracle = new ReputationOracle(address(registry));
        taskMarket = new TaskMarket(address(registry));
        slashManager = new SlashManager(address(registry), address(oracle));

        taskMarket.setVerifier(verifier);
        oracle.addAuthorizedCaller(address(taskMarket));
        oracle.addAuthorizedCaller(address(slashManager));
        registry.setSlasher(address(slashManager), true);
        registry.setReputationWriter(address(oracle), true);
    }

    function test_stress_register_30_agents() public {
        for (uint256 i = 0; i < NUM_AGENTS; i++) {
            vm.prank(agents[i]);
            registry.registerAgent{ value: 500 ether }(agentIds[i]);
        }
        assertEq(registry.totalAgents(), NUM_AGENTS);
    }

    function test_stress_task_pipeline_20_tasks() public {
        for (uint256 i = 0; i < NUM_TASKS; i++) {
            vm.prank(agents[i]);
            registry.registerAgent{ value: 500 ether }(agentIds[i]);

            vm.prank(creator);
            taskMarket.createTask{ value: 120 ether }(
                taskIds[i], ITaskMarket.TaskType.Data, 120 ether
            );

            vm.prank(creator);
            taskMarket.assignTask(taskIds[i], agentIds[i]);

            vm.prank(agents[i]);
            taskMarket.completeTask(taskIds[i]);

            vm.prank(verifier);
            taskMarket.verifyTask(taskIds[i], 80 + (i % 20));
        }

        for (uint256 i = 0; i < NUM_TASKS; i++) {
            assertEq(
                uint8(taskMarket.getTask(taskIds[i]).status), uint8(ITaskMarket.TaskStatus.Verified)
            );
        }
    }

    function test_stress_batch_slash() public {
        for (uint256 i = 0; i < NUM_AGENTS; i++) {
            vm.prank(agents[i]);
            registry.registerAgent{ value: 500 ether }(agentIds[i]);
        }

        for (uint256 i = 0; i < 10; i++) {
            slashManager.slash(agentIds[i], ISlashManager.SlashLevel.MINOR, "stress-slash");
        }

        for (uint256 i = 0; i < 10; i++) {
            assertLt(registry.getAgent(agentIds[i]).stakedAmount, 500 ether);
        }
    }
}
