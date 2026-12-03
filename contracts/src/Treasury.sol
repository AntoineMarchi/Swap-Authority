// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @notice Receives taxes, fines and bribes. Only the Tribunal can make it pay, to refund overturned fines.
contract Treasury {
    using SafeERC20 for IERC20;

    IERC20 public immutable crown;
    address private immutable _deployer;
    address public tribunal;

    error Unauthorized();

    constructor(IERC20 crown_) {
        crown = crown_;
        _deployer = msg.sender;
    }

    /// @dev One-time wiring
    function setTribunal(address tribunal_) external {
        if (msg.sender != _deployer || tribunal != address(0)) revert Unauthorized();
        tribunal = tribunal_;
    }

    function refund(address to, uint256 amount) external {
        if (msg.sender != tribunal) revert Unauthorized();
        crown.safeTransfer(to, amount);
    }
}
