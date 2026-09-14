// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {MTCToken} from "../src/MTCToken.sol";
import {AgentRegistry} from "../src/AgentRegistry.sol";
import {IMTCToken} from "../src/interfaces/IMTCToken.sol";
import {IAgentRegistry} from "../src/interfaces/IAgentRegistry.sol";

/**
 * @title MTCTokenTest
 * @dev MTCToken                    / Comprehensive test suite for MTCToken
 */
contract MTCTokenTest is Test {
    // =========================================================================
    // Test State /             
    // =========================================================================

    MTCToken public mtcToken;
    AgentRegistry public agentRegistry;

    address public owner;
    address public minter1;
    address public minter2;
    address public agent1Wallet;
    address public agent2Wallet;
    address public agent3Wallet;
    address public user1;
    address public user2;

    bytes32 public agentId1;
    bytes32 public agentId2;
    bytes32 public agentId3;
    bytes32 public taskId1;
    bytes32 public taskId2;

    // =========================================================================
    // Setup /                
    // =========================================================================

    function setUp() public {
        // Setup addresses
        owner = address(this);
        minter1 = address(0x1111);
        minter2 = address(0x2222);
        agent1Wallet = address(0x3333);
        agent2Wallet = address(0x4444);
        agent3Wallet = address(0x5555);
        user1 = address(0x6666);
        user2 = address(0x7777);

        // Setup IDs
        agentId1 = keccak256(abi.encodePacked("agent1"));
        agentId2 = keccak256(abi.encodePacked("agent2"));
        agentId3 = keccak256(abi.encodePacked("agent3"));
        taskId1 = keccak256(abi.encodePacked("task1"));
        taskId2 = keccak256(abi.encodePacked("task2"));

        // Deploy AgentRegistry
        agentRegistry = new AgentRegistry();

        // Deploy MTCToken
        mtcToken = new MTCToken(address(agentRegistry));

        // Fund test accounts
        vm.deal(agent1Wallet, 20000 ether);
        vm.deal(agent2Wallet, 20000 ether);
        vm.deal(agent3Wallet, 20000 ether);
        vm.deal(minter1, 1 ether);
        vm.deal(minter2, 1 ether);

        // Register agents
        vm.prank(agent1Wallet);
        agentRegistry.registerAgent{value: 500 ether}(agentId1);

        vm.prank(agent2Wallet);
        agentRegistry.registerAgent{value: 2000 ether}(agentId2);

        vm.prank(agent3Wallet);
        agentRegistry.registerAgent{value: 5000 ether}(agentId3);

        // Add minters
        mtcToken.addMinter(minter1);
        mtcToken.addMinter(minter2);
    }

    // =========================================================================
    // Token Metadata Tests /                      
    // =========================================================================

    /**
     * @dev                   
     * Test token name
     */
    function testTokenName() public view {
        assertEq(mtcToken.name(), "Meritium Coin");
    }

    /**
     * @dev                   
     * Test token symbol
     */
    function testTokenSymbol() public view {
        assertEq(mtcToken.symbol(), "MTC");
    }

    /**
     * @dev                      
     * Test token decimals
     */
    function testTokenDecimals() public view {
        assertEq(mtcToken.decimals(), 18);
    }

    /**
     * @dev                      
     * Test maximum supply cap
     */
    function testMaxSupply() public view {
        assertEq(mtcToken.getMaxSupply(), 1_000_000_000 * 10 ** 18);
    }

    /**
     * @dev                               
     * Test initial state: zero pre-mine
     */
    function testInitialState() public view {
        assertEq(mtcToken.totalSupply(), 0);
        assertEq(mtcToken.totalMinted(), 0);
        assertEq(mtcToken.totalBurned(), 0);
        assertEq(mtcToken.remainingMintable(), 1_000_000_000 * 10 ** 18);
    }

    // =========================================================================
    // ERC20 Transfer Tests / ERC20             
    // =========================================================================

    /**
     * @dev                   
     * Test basic transfer
     */
    function testTransfer() public {
        // First, mint some tokens to user1
        vm.prank(minter1);
        mtcToken.mintReward(agentId1, 1000 * 10 ** 18, taskId1);

        uint256 balanceBefore = 1000 * 10 ** 18;
        assertEq(mtcToken.balanceOf(agent1Wallet), balanceBefore);

        // Transfer from agent1Wallet to user1
        vm.prank(agent1Wallet);
        bool success = mtcToken.transfer(user1, 100 * 10 ** 18);

        assertTrue(success);
        assertEq(mtcToken.balanceOf(agent1Wallet), 900 * 10 ** 18);
        assertEq(mtcToken.balanceOf(user1), 100 * 10 ** 18);
    }

    /**
     * @dev                      
     * Test approve and transferFrom
     */
    function testApproveAndTransferFrom() public {
        // Mint tokens to agent1Wallet
        vm.prank(minter1);
        mtcToken.mintReward(agentId1, 1000 * 10 ** 18, taskId1);

        // Approve user1 to spend 500 tokens
        vm.prank(agent1Wallet);
        bool approveSuccess = mtcToken.approve(user1, 500 * 10 ** 18);
        assertTrue(approveSuccess);

        // Check allowance
        assertEq(mtcToken.allowance(agent1Wallet, user1), 500 * 10 ** 18);

        // transferFrom
        vm.prank(user1);
        bool transferSuccess = mtcToken.transferFrom(
            agent1Wallet,
            user2,
            300 * 10 ** 18
        );
        assertTrue(transferSuccess);

        assertEq(mtcToken.balanceOf(agent1Wallet), 700 * 10 ** 18);
        assertEq(mtcToken.balanceOf(user2), 300 * 10 ** 18);
        assertEq(mtcToken.allowance(agent1Wallet, user1), 200 * 10 ** 18);
    }

    /**
     * @dev                                  
     * Test transfer failure: insufficient balance
     */
    function testTransferInsufficientBalance() public {
        vm.prank(minter1);
        mtcToken.mintReward(agentId1, 100 * 10 ** 18, taskId1);

        vm.prank(agent1Wallet);
        vm.expectRevert("MTCToken: insufficient balance");
        mtcToken.transfer(user1, 200 * 10 ** 18);
    }

    /**
     * @dev        transferFrom                      
     * Test transferFrom failure: insufficient allowance
     */
    function testTransferFromInsufficientAllowance() public {
        vm.prank(minter1);
        mtcToken.mintReward(agentId1, 1000 * 10 ** 18, taskId1);

        vm.prank(agent1Wallet);
        mtcToken.approve(user1, 100 * 10 ** 18);

        vm.prank(user1);
        vm.expectRevert("MTCToken: insufficient allowance");
        mtcToken.transferFrom(agent1Wallet, user2, 200 * 10 ** 18);
    }

    // =========================================================================
    // PoAW Minting Tests / PoAW             
    // =========================================================================

    /**
     * @dev        PoAW                      
     * Test PoAW minting: basic functionality
     */
    function testMintReward() public {
        vm.prank(minter1);
        mtcToken.mintReward(agentId1, 1000 * 10 ** 18, taskId1);

        assertEq(mtcToken.totalMinted(), 1000 * 10 ** 18);
        assertEq(mtcToken.totalSupply(), 1000 * 10 ** 18);
        assertEq(mtcToken.balanceOf(agent1Wallet), 1000 * 10 ** 18);
    }

    /**
     * @dev        PoAW                       masterWallet
     * Test PoAW minting: to correct masterWallet
     */
    function testMintRewardToMasterWallet() public {
        vm.prank(minter1);
        mtcToken.mintReward(agentId2, 5000 * 10 ** 18, taskId1);

        assertEq(mtcToken.balanceOf(agent2Wallet), 5000 * 10 ** 18);
        assertEq(mtcToken.balanceOf(agent1Wallet), 0);
        assertEq(mtcToken.balanceOf(agent3Wallet), 0);
    }

    /**
     * @dev        PoAW                            
     * Test PoAW minting failure: exceeds max supply
     */
    function testMintRewardExceedsMaxSupply() public {
        vm.prank(minter1);
        vm.expectRevert("MTCToken: exceeds max supply");
        mtcToken.mintReward(
            agentId1,
            1_000_000_001 * 10 ** 18,
            taskId1
        );
    }

    /**
     * @dev        PoAW                                  
     * Test PoAW minting failure: unauthorized caller
     */
    function testMintRewardUnauthorized() public {
        vm.prank(user1);
        vm.expectRevert("MTCToken: unauthorized minter");
        mtcToken.mintReward(agentId1, 1000 * 10 ** 18, taskId1);
    }

    /**
     * @dev        PoAW                Agent          
     * Test PoAW minting failure: agent not found
     */
    function testMintRewardAgentNotFound() public {
        bytes32 nonExistentAgent = keccak256(abi.encodePacked("nonexistent"));

        vm.prank(minter1);
        vm.expectRevert("MTCToken: agent not found");
        mtcToken.mintReward(nonExistentAgent, 1000 * 10 ** 18, taskId1);
    }

    /**
     * @dev        PoAW                            
     * Test PoAW minting failure: zero amount
     */
    function testMintRewardZeroAmount() public {
        vm.prank(minter1);
        vm.expectRevert("MTCToken: amount must be positive");
        mtcToken.mintReward(agentId1, 0, taskId1);
    }

    // =========================================================================
    // Burn Tests /             
    // =========================================================================

    /**
     * @dev                   
     * Test burning tokens
     */
    function testBurn() public {
        // Mint tokens
        vm.prank(minter1);
        mtcToken.mintReward(agentId1, 1000 * 10 ** 18, taskId1);

        uint256 balanceBefore = mtcToken.balanceOf(agent1Wallet);
        uint256 totalSupplyBefore = mtcToken.totalSupply();

        // Burn tokens
        vm.prank(agent1Wallet);
        bool success = mtcToken.burn(100 * 10 ** 18);

        assertTrue(success);
        assertEq(
            mtcToken.balanceOf(agent1Wallet),
            balanceBefore - 100 * 10 ** 18
        );
        assertEq(mtcToken.totalSupply(), totalSupplyBefore - 100 * 10 ** 18);
        assertEq(mtcToken.totalBurned(), 100 * 10 ** 18);
    }

    /**
     * @dev                   
     * Test burning tokens with authorization
     */
    function testBurnFrom() public {
        // Mint tokens
        vm.prank(minter1);
        mtcToken.mintReward(agentId1, 1000 * 10 ** 18, taskId1);

        // Approve user1
        vm.prank(agent1Wallet);
        mtcToken.approve(user1, 500 * 10 ** 18);

        // Burn from
        vm.prank(user1);
        bool success = mtcToken.burnFrom(agent1Wallet, 200 * 10 ** 18);

        assertTrue(success);
        assertEq(mtcToken.balanceOf(agent1Wallet), 800 * 10 ** 18);
        assertEq(mtcToken.totalBurned(), 200 * 10 ** 18);
    }

    /**
     * @dev                                  
     * Test burn failure: insufficient balance
     */
    function testBurnInsufficientBalance() public {
        vm.prank(minter1);
        mtcToken.mintReward(agentId1, 100 * 10 ** 18, taskId1);

        vm.prank(agent1Wallet);
        vm.expectRevert("MTCToken: insufficient balance");
        mtcToken.burn(200 * 10 ** 18);
    }

    // =========================================================================
    // Minter Management Tests / Minter             
    // =========================================================================

    /**
     * @dev              Minter
     * Test adding minter
     */
    function testAddMinter() public {
        address newMinter = address(0x8888);

        mtcToken.addMinter(newMinter);

        assertTrue(mtcToken.isMinter(newMinter));
    }

    /**
     * @dev              Minter
     * Test removing minter
     */
    function testRemoveMinter() public {
        mtcToken.removeMinter(minter1);

        assertFalse(mtcToken.isMinter(minter1));
    }

    /**
     * @dev              Minter                      
     * Test add minter failure: not owner
     */
    function testAddMinterNotOwner() public {
        vm.prank(user1);
        vm.expectRevert();
        mtcToken.addMinter(address(0x8888));
    }

    // =========================================================================
    // Emission Control Tests /                   
    // =========================================================================

    /**
     * @dev                         
     * Test remaining mintable amount
     */
    function testRemainingMintable() public {
        assertEq(
            mtcToken.remainingMintable(),
            1_000_000_000 * 10 ** 18
        );

        vm.prank(minter1);
        mtcToken.mintReward(agentId1, 9_000_000 * 10 ** 18, taskId1);

        assertEq(
            mtcToken.remainingMintable(),
            991_000_000 * 10 ** 18
        );
    }

    /**
     * @dev                         
     * Test current emission phase
     */
    function testGetCurrentPhase() public view {
        // Should start at Genesis phase
        assertEq(uint8(mtcToken.getCurrentPhase()), uint8(MTCToken.EmissionPhase.Genesis));
    }

    /**
     * @dev                   
     * Test emission rate
     */
    function testGetEmissionRate() public view {
        uint256 emissionRate = mtcToken.getEmissionRate();
        assertEq(emissionRate, 10_000_000 * 10 ** 18); // Genesis phase rate
    }

    /**
     * @dev        Epoch       
     * Test epoch numbering
     */
    function testGetCurrentEpoch() public view {
        uint256 epoch = mtcToken.getCurrentEpoch();
        assertEq(epoch, 0);
    }

    /**
     * @dev        Epoch                      
     * Test minted amount tracking in epoch
     */
    function testMintedInEpoch() public {
        uint256 epoch = mtcToken.getCurrentEpoch();
        assertEq(mtcToken.mintedInEpoch(epoch), 0);

        vm.prank(minter1);
        mtcToken.mintReward(agentId1, 1000 * 10 ** 18, taskId1);

        assertEq(mtcToken.mintedInEpoch(epoch), 1000 * 10 ** 18);
    }

    /**
     * @dev                         
     * Test emission phase transition
     */
    function testEmissionPhaseTransition() public {
        // Mint across many epochs because each epoch has an emission cap.
        mtcToken.setEpochLength(1);
        uint256 epochCap = mtcToken.getEmissionRate();
        uint256 minted = 0;
        uint256 nonce = 1;
        while (minted < 125_000_000 * 10 ** 18) {
            uint256 remaining = 125_000_000 * 10 ** 18 - minted;
            uint256 amount = remaining > epochCap ? epochCap : remaining;
            vm.prank(minter1);
            mtcToken.mintReward(agentId1, amount, keccak256(abi.encodePacked("phase-transition", nonce++)));
            minted += amount;
            vm.roll(block.number + 1);
        }

        // Should have transitioned to ColdStart phase
        assertEq(
            uint8(mtcToken.getCurrentPhase()),
            uint8(MTCToken.EmissionPhase.ColdStart)
        );
    }

    // =========================================================================
    // Full Economic Cycle Test /                         
    // =========================================================================

    /**
     * @dev                                                                         
     * Test full economic cycle: mint -> transfer -> burn -> verify net supply
     */
    function testFullEconomicCycle() public {
        // Step 1: Mint tokens for multiple agents
        vm.prank(minter1);
        mtcToken.mintReward(agentId1, 1000 * 10 ** 18, taskId1);

        vm.prank(minter1);
        mtcToken.mintReward(agentId2, 2000 * 10 ** 18, taskId2);

        assertEq(mtcToken.totalMinted(), 3000 * 10 ** 18);
        assertEq(mtcToken.totalSupply(), 3000 * 10 ** 18);

        // Step 2: Transfer tokens between agents
        vm.prank(agent1Wallet);
        mtcToken.transfer(user1, 500 * 10 ** 18);

        assertEq(mtcToken.balanceOf(agent1Wallet), 500 * 10 ** 18);
        assertEq(mtcToken.balanceOf(user1), 500 * 10 ** 18);
        assertEq(mtcToken.totalSupply(), 3000 * 10 ** 18); // unchanged

        // Step 3: Burn tokens
        vm.prank(user1);
        mtcToken.burn(200 * 10 ** 18);

        assertEq(mtcToken.balanceOf(user1), 300 * 10 ** 18);
        assertEq(mtcToken.totalBurned(), 200 * 10 ** 18);
        assertEq(mtcToken.totalSupply(), 2800 * 10 ** 18); // reduced by burn

        // Step 4: Verify net supply
        // net = _totalMinted - _totalBurned
        uint256 expectedNetSupply = 3000 * 10 ** 18 - 200 * 10 ** 18;
        assertEq(mtcToken.totalSupply(), expectedNetSupply);

        // Step 5: Verify total balance sum equals net supply
        uint256 totalBalance = mtcToken.balanceOf(agent1Wallet)
            + mtcToken.balanceOf(agent2Wallet)
            + mtcToken.balanceOf(user1);

        assertEq(totalBalance, expectedNetSupply);
    }

    // =========================================================================
    // Edge Cases /                   
    // =========================================================================

    /**
     * @dev              Minter             
     * Test multiple minters minting simultaneously
     */
    function testMultipleMintersMinting() public {
        vm.prank(minter1);
        mtcToken.mintReward(agentId1, 1000 * 10 ** 18, taskId1);

        vm.prank(minter2);
        mtcToken.mintReward(agentId2, 2000 * 10 ** 18, taskId2);

        assertEq(mtcToken.totalMinted(), 3000 * 10 ** 18);
        assertEq(mtcToken.balanceOf(agent1Wallet), 1000 * 10 ** 18);
        assertEq(mtcToken.balanceOf(agent2Wallet), 2000 * 10 ** 18);
    }

    /**
     * @dev                   
     * Test large transfer
     */
    function testLargeTransfer() public {
        uint256 largeAmount = 5_000_000 * 10 ** 18;

        vm.prank(minter1);
        mtcToken.mintReward(agentId1, largeAmount, taskId1);

        assertEq(mtcToken.balanceOf(agent1Wallet), largeAmount);

        vm.prank(agent1Wallet);
        mtcToken.transfer(user1, largeAmount / 2);

        assertEq(mtcToken.balanceOf(agent1Wallet), largeAmount / 2);
        assertEq(mtcToken.balanceOf(user1), largeAmount / 2);
    }

    /**
     * @dev                   
     * Test successive burns
     */
    function testSuccessiveBurns() public {
        vm.prank(minter1);
        mtcToken.mintReward(agentId1, 10_000 * 10 ** 18, taskId1);

        vm.startPrank(agent1Wallet);
        for (uint256 i = 0; i < 10; i++) {
            mtcToken.burn(1000 * 10 ** 18);
        }
        vm.stopPrank();

        assertEq(mtcToken.balanceOf(agent1Wallet), 0);
        assertEq(mtcToken.totalBurned(), 10_000 * 10 ** 18);
    }
}
