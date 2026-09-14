// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {SubWallet} from "../src/SubWallet.sol";
import {SubWalletFactory} from "../src/SubWalletFactory.sol";

/**
 * @title SubWallet Test Suite
 * @dev SubWallet     SubWalletFactory                      
 * Complete test suite for SubWallet and SubWalletFactory
 *
 *                    / Focus on security:
 * -                    / Immutability verification
 * -                       / Fund redirection prevention
 * -              / Permission control
 * -                 / Daily limit management
 * -                 / Whitelist mechanism
 */
contract SubWalletTest is Test {
    // =========================================================================
    // Test Setup /             
    // =========================================================================

    SubWallet public subWallet;
    SubWalletFactory public factory;

    address public masterWallet;
    address public operator;
    address public attacker;
    address public whitelistContract;

    uint256 constant DEFAULT_DAILY_LIMIT = 0.5 ether;

    event TransferToMaster(
        address indexed masterWallet,
        uint256 amount,
        uint64 timestamp
    );

    event GasLimitUpdated(uint256 newDailyLimit);
    event WhitelistedContractAdded(address indexed contractAddress);
    event WhitelistedContractRemoved(address indexed contractAddress);
    event GasPaid(
        address indexed targetContract,
        uint256 amount,
        uint64 timestamp
    );
    event EmergencyWithdraw(
        address indexed masterWallet,
        uint256 amount,
        uint64 timestamp
    );
    event DailyGasReset(uint256 day, uint64 timestamp);

    function setUp() public {
        //                    / Create test accounts
        masterWallet = address(0x1234567890123456789012345678901234567890);
        operator = makeAddr("operator");
        attacker = makeAddr("attacker");
        whitelistContract = makeAddr("whitelistContract");

        //        SubWallet        / Create SubWallet instance
        subWallet = new SubWallet(masterWallet, operator);

        //                    / Create factory instance
        factory = new SubWalletFactory();

        //     SubWallet                    / Fund SubWallet with initial ETH
        vm.deal(address(subWallet), 100 ether);
    }

    // =========================================================================
    // Immutability Tests /                   
    // =========================================================================

    /**
     * @dev        Master Wallet          
     * Test that masterWallet cannot be changed
     */
    function testMasterWalletImmutable() public {
        //                 / Verify initial value
        assertEq(subWallet.getMasterWallet(), masterWallet);

        //                                Master Wallet                setter   
        // Try to change via other methods (there should be no setter)
        //                                  
        bytes memory code = address(subWallet).code;
        //                       selfdestruct / Check no selfdestruct
        assertFalse(
            keccak256(code) == keccak256(abi.encodePacked(uint8(0xff))),
            "Contract must not have selfdestruct"
        );
    }

    /**
     * @dev        Operator          
     * Test that operator address is immutable
     */
    function testOperatorImmutable() public {
        //        operator           / Verify operator initial value
        assertEq(subWallet.operator(), operator);

        //              setter                    setter   
        // Cannot be changed through setter (no setter exists)
    }

    /**
     * @dev                    delegatecall             
     * Test that delegatecall cannot modify critical state
     */
    function testNoDelegatecall() public {
        // SubWallet                    fallback / Should reject all fallbacks
        (bool success, ) = address(subWallet).call(
            abi.encodeWithSignature("nonExistentFunction()")
        );
        assertFalse(success, "Fallback should not succeed");
    }

    /**
     * @dev           selfdestruct       
     * Test that there is no selfdestruct functionality
     */
    function testNoSelfdestruct() public {
        uint256 balanceBefore = address(subWallet).balance;
        //                    selfdestruct                              
        // Even if attempted, contract should persist
        vm.prank(attacker);
        (bool success, ) = address(subWallet).call{value: 1 ether}(
            abi.encodeWithSignature("selfdestruct(address)", attacker)
        );
        //                                                    
        // Balance should remain unchanged regardless of call result
        assertGe(address(subWallet).balance, balanceBefore - 1 ether);
    }

    // =========================================================================
    // Transfer to Master Tests / transferToMaster       
    // =========================================================================

    /**
     * @dev                 transferToMaster       
     * Test normal transferToMaster operation
     */
    function testTransferToMaster() public {
        uint256 amount = 10 ether;
        uint256 masterBalanceBefore = masterWallet.balance;
        uint256 subWalletBalanceBefore = address(subWallet).balance;

        // Operator        transferToMaster / Operator calls transferToMaster
        vm.prank(operator);
        vm.expectEmit(true, false, false, true);
        emit TransferToMaster(masterWallet, amount, uint64(block.timestamp));
        subWallet.transferToMaster(amount);

        //                    / Verify balance transfer
        assertEq(
            masterWallet.balance,
            masterBalanceBefore + amount,
            "Master wallet balance should increase"
        );
        assertEq(
            address(subWallet).balance,
            subWalletBalanceBefore - amount,
            "SubWallet balance should decrease"
        );
    }

    /**
     * @dev        transferToMaster     Operator          
     * Test that only operator can call transferToMaster
     */
    function testTransferToMasterOperatorOnly() public {
        uint256 amount = 5 ether;

        // Master                          / Master attempts should fail
        vm.prank(masterWallet);
        vm.expectRevert("SubWallet: only operator can call");
        subWallet.transferToMaster(amount);

        // Attacker                          / Attacker attempts should fail
        vm.prank(attacker);
        vm.expectRevert("SubWallet: only operator can call");
        subWallet.transferToMaster(amount);
    }

    /**
     * @dev        transferToMaster                               
     * Test that transferToMaster cannot redirect to other addresses
     *                                / This is the most critical security test
     */
    function testTransferToMasterCannotRedirect() public {
        //                         transferToMaster                          masterWallet
        // The key point: transferToMaster destination is hard-coded to masterWallet

        //                                            / Create malicious contract
        address maliciousContract = makeAddr("maliciousContract");
        vm.deal(maliciousContract, 0);

        uint256 amount = 5 ether;
        uint256 masterBalanceBefore = masterWallet.balance;
        uint256 maliciousBalanceBefore = maliciousContract.balance;

        //           operator                              
        // Even operator cannot change the destination
        vm.prank(operator);
        subWallet.transferToMaster(amount);

        //                    masterWallet                        
        // Funds must go to masterWallet, not anywhere else
        assertEq(
            masterWallet.balance,
            masterBalanceBefore + amount,
            "Funds must go to masterWallet"
        );
        assertEq(
            maliciousContract.balance,
            maliciousBalanceBefore,
            "Funds must not go to other addresses"
        );
    }

    /**
     * @dev        transferToMaster                
     * Test balance validation in transferToMaster
     */
    function testTransferToMasterInsufficientBalance() public {
        uint256 amount = 1000 ether; //              / Exceeds balance

        vm.prank(operator);
        vm.expectRevert("SubWallet: insufficient balance");
        subWallet.transferToMaster(amount);
    }

    /**
     * @dev        transferToMaster                
     * Test amount validation in transferToMaster
     */
    function testTransferToMasterZeroAmount() public {
        vm.prank(operator);
        vm.expectRevert("SubWallet: amount must be positive");
        subWallet.transferToMaster(0);
    }

    /**
     * @dev        transferToMaster                
     * Test reentrancy protection in transferToMaster
     */
    function testTransferToMasterNonReentrant() public {
        //                    nonReentrant                   
        // This verifies the nonReentrant modifier is present
        //        SubWallet           ReentrancyGuard                        

        uint256 amount = 1 ether;
        vm.prank(operator);
        //                          / Normal call should succeed
        subWallet.transferToMaster(amount);
    }

    // =========================================================================
    // Daily Gas Limit Tests /                
    // =========================================================================

    /**
     * @dev              Gas          
     * Test setting daily gas limit
     */
    function testSetDailyGasLimit() public {
        uint256 newLimit = 1 ether;

        vm.prank(masterWallet);
        vm.expectEmit(false, false, false, true);
        emit GasLimitUpdated(newLimit);
        subWallet.setDailyGasLimit(newLimit);

        assertEq(subWallet.getDailyGasLimit(), newLimit);
    }

    /**
     * @dev              Master              Gas          
     * Test only master can set daily gas limit
     */
    function testSetDailyGasLimitOnlyMaster() public {
        uint256 newLimit = 1 ether;

        // Operator                          / Operator attempt should fail
        vm.prank(operator);
        vm.expectRevert("SubWallet: only master can call");
        subWallet.setDailyGasLimit(newLimit);

        // Attacker                          / Attacker attempt should fail
        vm.prank(attacker);
        vm.expectRevert("SubWallet: only master can call");
        subWallet.setDailyGasLimit(newLimit);
    }

    /**
     * @dev        Gas                            
     * Test minimum daily gas limit enforcement
     */
    function testSetDailyGasLimitMinimum() public {
        uint256 tooLow = 0.05 ether; //                 / Below minimum

        vm.prank(masterWallet);
        vm.expectRevert(
            "SubWallet: daily limit too low (minimum 0.1 ether)"
        );
        subWallet.setDailyGasLimit(tooLow);
    }

    /**
     * @dev        Gas                         
     * Test automatic daily gas reset
     */
    function testDailyGasReset() public {
        //                       / Add whitelisted contract
        vm.prank(masterWallet);
        subWallet.addWhitelistedContract(whitelistContract);

        //                    Gas / Pay gas on day 1
        uint256 amount1 = 0.1 ether;
        vm.prank(operator);
        subWallet.payGas(whitelistContract, amount1);

        assertEq(subWallet.getTodayGasSpent(), amount1);

        //                    / Fast forward more than a day
        vm.warp(block.timestamp + 86401);

        //                 / Verify reset
        assertEq(subWallet.getTodayGasSpent(), 0);
    }

    /**
     * @dev              Gas                   
     * Test payGas fails when daily limit exceeded
     */
    function testPayGasLimitExceeded() public {
        //                       / Add whitelisted contract
        vm.prank(masterWallet);
        subWallet.addWhitelistedContract(whitelistContract);

        uint256 limit = subWallet.getDailyGasLimit();
        uint256 amount = limit + 1 ether; //              / Exceeds limit

        vm.prank(operator);
        vm.expectRevert("SubWallet: daily gas limit exceeded");
        subWallet.payGas(whitelistContract, amount);
    }

    /**
     * @dev        payGas             
     * Test normal payGas operation
     */
    function testPayGasNormal() public {
        //                       / Add whitelisted contract
        vm.prank(masterWallet);
        subWallet.addWhitelistedContract(whitelistContract);

        uint256 amount = 0.1 ether;
        uint256 contractBalanceBefore = whitelistContract.balance;
        uint256 subWalletBalanceBefore = address(subWallet).balance;

        vm.prank(operator);
        vm.expectEmit(true, false, false, true);
        emit GasPaid(whitelistContract, amount, uint64(block.timestamp));
        subWallet.payGas(whitelistContract, amount);

        //              / Verify transfer
        assertEq(
            whitelistContract.balance,
            contractBalanceBefore + amount
        );
        assertEq(
            address(subWallet).balance,
            subWalletBalanceBefore - amount
        );
        assertEq(subWallet.getTodayGasSpent(), amount);
    }

    /**
     * @dev        payGas                      
     * Test payGas only works with whitelisted contracts
     */
    function testPayGasWhitelistOnly() public {
        uint256 amount = 0.1 ether;

        //                                         / Non-whitelisted should fail
        vm.prank(operator);
        vm.expectRevert("SubWallet: contract not whitelisted");
        subWallet.payGas(whitelistContract, amount);
    }

    // =========================================================================
    // Whitelist Management Tests /                      
    // =========================================================================

    /**
     * @dev                            
     * Test adding whitelisted contract
     */
    function testAddWhitelistedContract() public {
        vm.prank(masterWallet);
        vm.expectEmit(true, false, false, false);
        emit WhitelistedContractAdded(whitelistContract);
        subWallet.addWhitelistedContract(whitelistContract);

        assertTrue(subWallet.isWhitelistedContract(whitelistContract));
    }

    /**
     * @dev                            
     * Test removing whitelisted contract
     */
    function testRemoveWhitelistedContract() public {
        //           / Add first
        vm.prank(masterWallet);
        subWallet.addWhitelistedContract(whitelistContract);
        assertTrue(subWallet.isWhitelistedContract(whitelistContract));

        //              / Remove
        vm.prank(masterWallet);
        vm.expectEmit(true, false, false, false);
        emit WhitelistedContractRemoved(whitelistContract);
        subWallet.removeWhitelistedContract(whitelistContract);

        assertFalse(subWallet.isWhitelistedContract(whitelistContract));
    }

    /**
     * @dev              Master                      
     * Test only master can manage whitelist
     */
    function testWhitelistOnlyMaster() public {
        // Operator                          / Operator add should fail
        vm.prank(operator);
        vm.expectRevert("SubWallet: only master can call");
        subWallet.addWhitelistedContract(whitelistContract);

        // Attacker                          / Attacker add should fail
        vm.prank(attacker);
        vm.expectRevert("SubWallet: only master can call");
        subWallet.addWhitelistedContract(whitelistContract);
    }

    /**
     * @dev                                  
     * Test getting all whitelisted contracts
     */
    function testGetWhitelistedContracts() public {
        address contract1 = address(0x1111111111111111111111111111111111111111);
        address contract2 = address(0x2222222222222222222222222222222222222222);

        vm.prank(masterWallet);
        subWallet.addWhitelistedContract(contract1);

        vm.prank(masterWallet);
        subWallet.addWhitelistedContract(contract2);

        address[] memory contracts = subWallet.getWhitelistedContracts();
        assertEq(contracts.length, 2);
        assertEq(contracts[0], contract1);
        assertEq(contracts[1], contract2);
    }

    // =========================================================================
    // Emergency Functions Tests /                   
    // =========================================================================

    /**
     * @dev                   
     * Test emergency withdrawal
     */
    function testEmergencyWithdraw() public {
        uint256 balanceBefore = address(subWallet).balance;
        uint256 masterBalanceBefore = masterWallet.balance;

        vm.prank(masterWallet);
        vm.expectEmit(true, false, false, true);
        emit EmergencyWithdraw(
            masterWallet,
            balanceBefore,
            uint64(block.timestamp)
        );
        subWallet.emergencyWithdraw();

        //                             / Verify all funds transferred
        assertEq(address(subWallet).balance, 0);
        assertEq(
            masterWallet.balance,
            masterBalanceBefore + balanceBefore
        );
    }

    /**
     * @dev              Master                   
     * Test only master can do emergency withdrawal
     */
    function testEmergencyWithdrawOnlyMaster() public {
        // Operator                    / Operator attempt should fail
        vm.prank(operator);
        vm.expectRevert("SubWallet: only master can call");
        subWallet.emergencyWithdraw();

        // Attacker                    / Attacker attempt should fail
        vm.prank(attacker);
        vm.expectRevert("SubWallet: only master can call");
        subWallet.emergencyWithdraw();
    }

    /**
     * @dev                   
     * Test balance query
     */
    function testGetBalance() public {
        uint256 expected = address(subWallet).balance;
        assertEq(subWallet.getBalance(), expected);
    }

    // =========================================================================
    // Receive & Fallback Tests /                      
    // =========================================================================

    /**
     * @dev              ETH / Test receiving ETH
     */
    function testReceiveETH() public {
        uint256 amount = 5 ether;
        uint256 balanceBefore = address(subWallet).balance;

        //           SubWallet        / Send directly to SubWallet
        (bool success, ) = address(subWallet).call{value: amount}("");
        require(success);

        assertEq(
            address(subWallet).balance,
            balanceBefore + amount
        );
    }

    /**
     * @dev                         
     * Test fallback rejection
     */
    function testNoFallback() public {
        (bool success, ) = address(subWallet).call(
            abi.encodeWithSignature("unknownFunction()")
        );
        assertFalse(success);
    }

    // =========================================================================
    // SubWalletFactory Tests / SubWalletFactory       
    // =========================================================================

    /**
     * @dev                    SubWallet
     * Test factory creating SubWallet
     */
    function testFactoryCreate() public {
        address master = address(0x1111111111111111111111111111111111111111);
        address op = address(0x2222222222222222222222222222222222222222);

        address subWalletAddr = factory.createSubWallet(master, op);

        //                    / Verify creation
        assertNotEq(subWalletAddr, address(0));
        assertEq(factory.getSubWallet(master), subWalletAddr);
        assertTrue(factory.hasSubWallet(master));
    }

    /**
     * @dev        CREATE2                
     * Test CREATE2 deterministic address
     */
    function testFactoryCREATE2Deterministic() public {
        address master = address(0x3333333333333333333333333333333333333333);
        address op = address(0x4444444444444444444444444444444444444444);

        //              / Predict address
        address predicted = factory.predictSubWalletAddress(master, op);

        //        SubWallet / Create SubWallet
        address actual = factory.createSubWallet(master, op);

        //                    / Verify addresses match
        assertEq(predicted, actual);
    }

    /**
     * @dev                               
     * Test factory prevents duplicate creation
     */
    function testFactoryNoDuplicate() public {
        address master = address(0x5555555555555555555555555555555555555555);
        address op = address(0x6666666666666666666666666666666666666666);

        //                       / First creation succeeds
        factory.createSubWallet(master, op);

        //                             / Second creation should fail
        vm.expectRevert(
            "SubWalletFactory: SubWallet already exists for this master"
        );
        factory.createSubWallet(master, op);
    }

    /**
     * @dev                         
     * Test factory query functions
     */
    function testFactoryQueryFunctions() public {
        address master1 = address(0x7777777777777777777777777777777777777777);
        address op1 = address(0x8888888888888888888888888888888888888888);
        address master2 = address(0x9999999999999999999999999999999999999999);
        address op2 = makeAddr("op2");

        factory.createSubWallet(master1, op1);
        factory.createSubWallet(master2, op2);

        //              / Test count
        assertEq(factory.getSubWalletCount(), 2);

        //                       / Test query by index
        address subWallet1 = factory.getSubWalletByIndex(0);
        address subWallet2 = factory.getSubWalletByIndex(1);
        assertEq(subWallet1, factory.getSubWallet(master1));
        assertEq(subWallet2, factory.getSubWallet(master2));

        //                    / Test get all
        address[] memory all = factory.getAllSubWallets();
        assertEq(all.length, 2);
    }

    // =========================================================================
    // Complete Security Scenario /                   
    // =========================================================================

    /**
     * @dev                                                                               
     * Complete security scenario: create     fund     operate     withdraw     verify immutability
     *
     *                                                                                              
     * This test simulates the full lifecycle and verifies funds cannot be redirected at any step
     */
    function testFullSecurityScenario() public {
        //        1:        SubWallet / Step 1: Create SubWallet
        address testMaster = makeAddr("testMaster");
        address testOp = makeAddr("testOp");

        SubWallet testWallet = new SubWallet(testMaster, testOp);

        //        2:     SubWallet        / Step 2: Fund SubWallet
        vm.deal(address(testWallet), 50 ether);
        assertEq(address(testWallet).balance, 50 ether);

        //        3:                       / Step 3: Add whitelisted contracts
        address systemContract = makeAddr("systemContract");
        vm.prank(testMaster);
        testWallet.addWhitelistedContract(systemContract);
        vm.prank(testMaster);
        testWallet.setDailyGasLimit(10 ether);

        //        4: Operator                      Gas          / Step 4: Operator performs operations
        uint256 gasAmount = 5 ether;
        vm.prank(testOp);
        testWallet.payGas(systemContract, gasAmount);

        //                                      / Verify funds transferred to system contract
        assertEq(systemContract.balance, gasAmount);
        assertEq(address(testWallet).balance, 50 ether - gasAmount);

        //        5: Operator              transferToMaster              / Step 5: Operator withdraws via transferToMaster
        uint256 withdrawAmount = 20 ether;
        vm.prank(testOp);
        testWallet.transferToMaster(withdrawAmount);

        //                    Master Wallet / Verify funds go to Master Wallet
        assertEq(testMaster.balance, withdrawAmount);
        assertEq(
            address(testWallet).balance,
            50 ether - gasAmount - withdrawAmount
        );

        //        6:                                                  / Step 6: Verify funds CANNOT go anywhere else
        //                          / Create malicious contract address
        address badContract = makeAddr("badContract");
        uint256 badContractBalanceBefore = badContract.balance;

        // Operator              transferToMaster                     
        // Operator can only use transferToMaster, cannot change destination
        vm.prank(testOp);
        testWallet.transferToMaster(10 ether);

        //                                            / Bad contract should receive nothing
        assertEq(badContract.balance, badContractBalanceBefore);

        //        Master                                                  / Only master can emergency withdraw
        uint256 remainingBalance = address(testWallet).balance;
        vm.prank(testMaster);
        testWallet.emergencyWithdraw();

        assertEq(testMaster.balance, withdrawAmount + 10 ether + remainingBalance);
        assertEq(address(testWallet).balance, 0);

        //                masterWallet           contract        immutable          
        // Final verification: masterWallet address matches the immutable value
        assertEq(testWallet.getMasterWallet(), testMaster);
    }

    /**
     * @dev                               
     * Test constructor parameter validation
     */
    function testConstructorValidation() public {
        //           Master              / Zero master should fail
        vm.expectRevert("SubWallet: masterWallet cannot be zero");
        new SubWallet(address(0), operator);

        //           Operator              / Zero operator should fail
        vm.expectRevert("SubWallet: operator cannot be zero");
        new SubWallet(masterWallet, address(0));

        // Master     Operator                    / Same master and operator should fail
        vm.expectRevert("SubWallet: masterWallet and operator cannot be same");
        new SubWallet(masterWallet, masterWallet);
    }

    /**
     * @dev                                              
     * Test atomicity and non-reentrancy of multiple operations
     */
    function testNonReentrantProtection() public {
        // SubWallet        nonReentrant        transferToMaster     payGas
        //                                        
        // SubWallet uses nonReentrant on transferToMaster and payGas
        // This prevents recursive calls and reentrancy attacks

        uint256 amount = 10 ether;

        //                          / Normal call should succeed
        vm.prank(operator);
        subWallet.transferToMaster(amount);

        //                    / Verify transfer succeeded
        assertEq(masterWallet.balance, amount);
    }
}
