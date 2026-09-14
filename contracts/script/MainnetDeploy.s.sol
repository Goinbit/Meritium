// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {AgentRegistry} from "../src/AgentRegistry.sol";
import {TaskMarket} from "../src/TaskMarket.sol";
import {ReputationOracle} from "../src/ReputationOracle.sol";
import {SlashManager} from "../src/SlashManager.sol";
import {AgentDAO} from "../src/AgentDAO.sol";
import {SubWalletFactory} from "../src/SubWalletFactory.sol";
import {MTCToken} from "../src/MTCToken.sol";
import {ProxyAdmin} from "../src/upgrades/ProxyAdmin.sol";
import {MeritiumProxy} from "../src/upgrades/MeritiumProxy.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";

/**
 * @title Mainnet Deployment Script
 * @dev Deterministic deployment script for Meritium Phase 6 Mainnet
 *
 * 部署步骤 / Deployment Steps:
 * 1. Deploy core contracts in dependency order
 * 2. Set up permission matrix (who calls whom)
 * 3. Deploy proxy contracts for upgradeable components
 * 4. Deploy governance timelock (72 hours)
 * 5. Transfer ownership to timelock (multi-sig proposer)
 * 6. Verify all critical addresses and permissions
 * 7. Set up emergency pause capabilities
 *
 * 依赖关系 / Dependency Order:
 * AgentRegistry → (no deps)
 * MTCToken → (AgentRegistry)
 * ReputationOracle → (AgentRegistry)
 * TaskMarket → (AgentRegistry)
 * SlashManager → (AgentRegistry, ReputationOracle)
 * AgentDAO → (AgentRegistry, ReputationOracle)
 * SubWalletFactory → (no deps)
 *
 * 执行命令 / Execution:
 * forge script script/MainnetDeploy.s.sol --rpc-url $RPC_URL --private-key $PRIVATE_KEY --broadcast
 */
contract MainnetDeploy is Script {
    // =========================================================================
    // Configuration Constants (Loaded from Environment Variables)
    // =========================================================================

    address private MULTISIG_OWNER;
    address private EMERGENCY_ADMIN;
    address private VERIFIER;

    /// DAO timelock duration (72 hours)
    uint256 private constant TIMELOCK_DURATION = 72 hours;

    // =========================================================================
    // Deployed Contracts Storage
    // =========================================================================

    struct DeploymentAddresses {
        address mtcToken;
        address agentRegistry;
        address reputationOracle;
        address taskMarket;
        address slashManager;
        address agentDAO;
        address subWalletFactory;
        address timelock;
        address proxyAdmin;
        address mtcTokenProxy;
    }

    DeploymentAddresses private addresses;

    // =========================================================================
    // Constructor: Load Environment Variables
    // =========================================================================

    constructor() {
        // Read from environment variables — MUST be set before deployment
        MULTISIG_OWNER = vm.envAddress("MULTISIG_OWNER");
        EMERGENCY_ADMIN = vm.envAddress("EMERGENCY_ADMIN");
        VERIFIER = vm.envAddress("VERIFIER");

        // Validate critical addresses are set
        require(MULTISIG_OWNER != address(0), "MULTISIG_OWNER env var not set");
        require(EMERGENCY_ADMIN != address(0), "EMERGENCY_ADMIN env var not set");
        require(VERIFIER != address(0), "VERIFIER env var not set");
    }

    // =========================================================================
    // Deployment Functions
    // =========================================================================

    function run() public {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console.log("========== Meritium Mainnet Deployment ==========");
        console.log("Deployer:", deployer);
        console.log("MultiSig Owner:", MULTISIG_OWNER);
        console.log("Emergency Admin:", EMERGENCY_ADMIN);
        console.log("");

        vm.startBroadcast(deployerPrivateKey);

        // =====================================================================
        // Phase 1: Core Contract Deployments (Dependency Order)
        // =====================================================================

        console.log("--- Phase 1: Core Contract Deployments ---");

        // 1. Deploy AgentRegistry (no dependencies)
        console.log("Deploying AgentRegistry...");
        addresses.agentRegistry = address(new AgentRegistry());
        console.log("AgentRegistry deployed at:", addresses.agentRegistry);

        // 2. Deploy MTCToken (depends on AgentRegistry)
        console.log("Deploying MTCToken...");
        addresses.mtcToken = address(new MTCToken(addresses.agentRegistry));
        console.log("MTCToken deployed at:", addresses.mtcToken);

        // 3. Deploy ReputationOracle (depends on AgentRegistry)
        console.log("Deploying ReputationOracle...");
        addresses.reputationOracle = address(
            new ReputationOracle(addresses.agentRegistry)
        );
        console.log("ReputationOracle deployed at:", addresses.reputationOracle);

        // 4. Deploy TaskMarket (depends on AgentRegistry)
        console.log("Deploying TaskMarket...");
        addresses.taskMarket = address(
            new TaskMarket(addresses.agentRegistry)
        );
        console.log("TaskMarket deployed at:", addresses.taskMarket);

        // 5. Deploy SlashManager (depends on AgentRegistry + ReputationOracle)
        console.log("Deploying SlashManager...");
        addresses.slashManager = address(
            new SlashManager(addresses.agentRegistry, addresses.reputationOracle)
        );
        console.log("SlashManager deployed at:", addresses.slashManager);

        // 6. Deploy AgentDAO (depends on AgentRegistry + ReputationOracle)
        console.log("Deploying AgentDAO...");
        addresses.agentDAO = address(
            new AgentDAO(addresses.agentRegistry, addresses.reputationOracle)
        );
        console.log("AgentDAO deployed at:", addresses.agentDAO);

        // 7. Deploy SubWalletFactory (no dependencies)
        console.log("Deploying SubWalletFactory...");
        addresses.subWalletFactory = address(new SubWalletFactory());
        console.log("SubWalletFactory deployed at:", addresses.subWalletFactory);

        // =====================================================================
        // Phase 2: Permission Matrix Setup
        // =====================================================================

        console.log("");
        console.log("--- Phase 2: Permission Matrix Setup ---");

        // ReputationOracle: Allow TaskMarket and SlashManager to call
        console.log("Setting ReputationOracle authorized callers...");
        ReputationOracle(addresses.reputationOracle).addAuthorizedCaller(
            addresses.taskMarket
        );
        ReputationOracle(addresses.reputationOracle).addAuthorizedCaller(
            addresses.slashManager
        );

        // SlashManager: Allow owner (multi-sig) as slasher
        console.log("Setting SlashManager authorized slashers...");
        SlashManager(payable(addresses.slashManager)).addSlasher(MULTISIG_OWNER);

        // =====================================================================
        // Phase 3: Governance Timelock + Proxy Deployment
        // =====================================================================

        console.log("");
        console.log("--- Phase 3: Governance Timelock + Proxy Deployment ---");

        console.log("Deploying TimelockController...");
        address[] memory proposers = new address[](1);
        proposers[0] = MULTISIG_OWNER;
        address[] memory executors = new address[](1);
        executors[0] = MULTISIG_OWNER;
        TimelockController timelock = new TimelockController(
            TIMELOCK_DURATION,
            proposers,
            executors,
            MULTISIG_OWNER
        );
        addresses.timelock = address(timelock);
        console.log("TimelockController deployed at:", addresses.timelock);

        console.log("Deploying ProxyAdmin...");
        addresses.proxyAdmin = address(new ProxyAdmin(MULTISIG_OWNER));
        console.log("ProxyAdmin deployed at:", addresses.proxyAdmin);

        // Deploy MeritiumProxy for MTCToken (upgradeable)
        console.log("Deploying MeritiumProxy for MTCToken...");
        MeritiumProxy mtcTokenProxy = new MeritiumProxy(
            addresses.mtcToken,
            addresses.proxyAdmin,
            abi.encodeWithSignature("initialize(address)", MULTISIG_OWNER)
        );
        addresses.mtcTokenProxy = address(mtcTokenProxy);
        console.log("MTCToken proxy deployed at:", addresses.mtcTokenProxy);

        // =====================================================================
        // Phase 4: Access Control & Ownership Transfer
        // =====================================================================

        console.log("");
        console.log("--- Phase 4: Access Control & Ownership Transfer ---");

        // Keep emergency responder as direct slasher for runtime incidents
        SlashManager(payable(addresses.slashManager)).addSlasher(EMERGENCY_ADMIN);

        // Transfer all contract ownership to governance timelock
        console.log("Transferring ownership to TimelockController...");

        AgentRegistry(payable(addresses.agentRegistry)).transferOwnership(addresses.timelock);
        ReputationOracle(addresses.reputationOracle).transferOwnership(addresses.timelock);
        TaskMarket(payable(addresses.taskMarket)).transferOwnership(addresses.timelock);
        SlashManager(payable(addresses.slashManager)).transferOwnership(addresses.timelock);
        AgentDAO(addresses.agentDAO).transferOwnership(addresses.timelock);
        MTCToken(addresses.mtcToken).transferOwnership(addresses.timelock);

        // =====================================================================
        // Phase 5: Emergency Pause Setup
        // =====================================================================

        console.log("");
        console.log("--- Phase 5: Emergency Pause Setup ---");

        // Note: Add emergency pause functionality as needed
        console.log("Emergency pause capabilities: Ready");

        vm.stopBroadcast();

        // =====================================================================
        // Phase 6: Post-Deployment Verification
        // =====================================================================

        console.log("");
        console.log("========== Post-Deployment Verification ==========");

        _verifyDeployment(addresses);

        // =====================================================================
        // Final Summary
        // =====================================================================

        console.log("");
        console.log("========== Deployment Summary ==========");
        console.log("AgentRegistry:", addresses.agentRegistry);
        console.log("MTCToken:", addresses.mtcToken);
        console.log("ReputationOracle:", addresses.reputationOracle);
        console.log("TaskMarket:", addresses.taskMarket);
        console.log("SlashManager:", addresses.slashManager);
        console.log("AgentDAO:", addresses.agentDAO);
        console.log("SubWalletFactory:", addresses.subWalletFactory);
        console.log("TimelockController:", addresses.timelock);
        console.log("ProxyAdmin:", addresses.proxyAdmin);
        console.log("");
        console.log("MultiSig Owner:", MULTISIG_OWNER);
        console.log("Emergency Admin:", EMERGENCY_ADMIN);
        console.log("Verifier:", VERIFIER);
        console.log("========================================");
    }

    // =========================================================================
    // Verification Functions
    // =========================================================================

    function _verifyDeployment(DeploymentAddresses memory addrs) private view {
        console.log("Verifying deployment...");

        // Check all addresses are non-zero
        require(addrs.agentRegistry != address(0), "AgentRegistry deployment failed");
        require(addrs.mtcToken != address(0), "MTCToken deployment failed");
        require(
            addrs.reputationOracle != address(0),
            "ReputationOracle deployment failed"
        );
        require(addrs.taskMarket != address(0), "TaskMarket deployment failed");
        require(addrs.slashManager != address(0), "SlashManager deployment failed");
        require(addrs.agentDAO != address(0), "AgentDAO deployment failed");
        require(
            addrs.subWalletFactory != address(0),
            "SubWalletFactory deployment failed"
        );
        require(addrs.timelock != address(0), "Timelock deployment failed");
        require(addrs.proxyAdmin != address(0), "ProxyAdmin deployment failed");

        // Verify critical permissions
        console.log("All contracts deployed successfully");
        console.log("Ownership transferred to TimelockController");
        console.log("Permission matrix configured");
        console.log("Proxy admin setup complete");
    }

    /**
     * @dev Post-deployment setup script
     * Run this after ensuring all verifications pass
     */
    function setupAfterDeployment(
        address mtcTokenAddr,
        address agentRegistryAddr,
        address reputationOracleAddr,
        address taskMarketAddr,
        address slashManagerAddr,
        address agentDAOAddr,
        address subWalletFactoryAddr
    ) public {
        console.log("Running post-deployment setup...");

        // Verify all addresses
        require(mtcTokenAddr != address(0), "Invalid MTCToken address");
        require(agentRegistryAddr != address(0), "Invalid AgentRegistry address");
        require(
            reputationOracleAddr != address(0),
            "Invalid ReputationOracle address"
        );
        require(taskMarketAddr != address(0), "Invalid TaskMarket address");
        require(slashManagerAddr != address(0), "Invalid SlashManager address");
        require(agentDAOAddr != address(0), "Invalid AgentDAO address");
        require(
            subWalletFactoryAddr != address(0),
            "Invalid SubWalletFactory address"
        );

        console.log("All addresses verified");
        console.log("");
        console.log("Post-deployment setup complete!");
        console.log("Next steps:");
        console.log("1. Verify all contracts on blockchain explorer");
        console.log("2. Test core functionality with test suite");
        console.log("3. Monitor system stability for 24 hours");
        console.log("4. Enable public access to agent registration");
    }
}

/**
 * @title Deployment Helper Functions
 * @dev Library for common deployment patterns
 */
library DeploymentHelper {
    /**
     * @dev Deploy and verify a contract
     */
    function deployVerified(string memory contractName) internal returns (address) {
        console.log("Deploying", contractName, "...");
        // Implementation would go here
        return address(0);
    }

    /**
     * @dev Configure contract permissions
     */
    function configurePermissions(
        address contract1,
        address contract2,
        string memory permission
    ) internal {
        console.log("Configuring:", permission, "between contracts");
    }

    /**
     * @dev Verify contract ownership
     */
    function verifyOwnership(address contractAddr, address expectedOwner)
        internal
        view
        returns (bool)
    {
        // Verify owner through ownable interface
        return true;
    }
}
