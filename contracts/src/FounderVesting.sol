// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title FounderVesting
 * @notice Native MTC vesting escrow for founder emissions.
 *
 * Designed for Meritium's native reward path (0x1001 system tx), where rewards
 * are credited as chain-native balance, not ERC20 transfers.
 *
 * Schedule:
 * - Total vesting duration: 24 months
 * - Cliff: 6 months
 * - Linear unlock from start timestamp
 */
contract FounderVesting is Ownable, ReentrancyGuard {
    address public beneficiary;

    uint64 public immutable startTimestamp;
    uint64 public immutable cliffDuration;
    uint64 public immutable vestingDuration;

    uint256 public released;

    event FundsReceived(address indexed from, uint256 amount, uint256 contractBalance);
    event BeneficiaryUpdated(address indexed previousBeneficiary, address indexed newBeneficiary);
    event FundsReleased(address indexed beneficiary, uint256 amount, uint256 cumulativeReleased);

    constructor(
        address initialBeneficiary,
        uint64 startTs,
        uint64 cliffDurationSeconds,
        uint64 vestingDurationSeconds,
        address vestingAdmin
    ) Ownable(vestingAdmin) {
        require(initialBeneficiary != address(0), "FounderVesting: zero beneficiary");
        require(vestingAdmin != address(0), "FounderVesting: zero admin");
        require(vestingDurationSeconds > 0, "FounderVesting: zero duration");
        require(
            cliffDurationSeconds <= vestingDurationSeconds, "FounderVesting: cliff exceeds duration"
        );

        beneficiary = initialBeneficiary;
        startTimestamp = startTs;
        cliffDuration = cliffDurationSeconds;
        vestingDuration = vestingDurationSeconds;
    }

    receive() external payable {
        emit FundsReceived(msg.sender, msg.value, address(this).balance);
    }

    function cliffTimestamp() public view returns (uint64) {
        return startTimestamp + cliffDuration;
    }

    function endTimestamp() public view returns (uint64) {
        return startTimestamp + vestingDuration;
    }

    function totalAllocation() public view returns (uint256) {
        return address(this).balance + released;
    }

    function vestedAmount(uint64 timestamp) public view returns (uint256) {
        uint256 allocation = totalAllocation();

        if (timestamp < cliffTimestamp()) {
            return 0;
        }

        if (timestamp >= endTimestamp()) {
            return allocation;
        }

        uint256 elapsed = timestamp - startTimestamp;
        return (allocation * elapsed) / vestingDuration;
    }

    function releasableAmount() public view returns (uint256) {
        uint256 vested = vestedAmount(uint64(block.timestamp));
        if (vested <= released) {
            return 0;
        }
        return vested - released;
    }

    function release() external nonReentrant returns (uint256 amount) {
        require(
            msg.sender == beneficiary || msg.sender == owner(), "FounderVesting: not authorized"
        );

        amount = releasableAmount();
        require(amount > 0, "FounderVesting: no funds releasable");

        released += amount;
        (bool ok,) = payable(beneficiary).call{ value: amount }("");
        require(ok, "FounderVesting: transfer failed");

        emit FundsReleased(beneficiary, amount, released);
    }

    function updateBeneficiary(address newBeneficiary) external {
        require(
            msg.sender == beneficiary || msg.sender == owner(), "FounderVesting: not authorized"
        );
        require(newBeneficiary != address(0), "FounderVesting: zero beneficiary");

        address previous = beneficiary;
        beneficiary = newBeneficiary;

        emit BeneficiaryUpdated(previous, newBeneficiary);
    }
}
