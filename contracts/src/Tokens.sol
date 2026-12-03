// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @notice Testnet currency of the Republic. No value, no peg, no regrets.
contract Franc is ERC20 {
    uint256 public constant ALLOWANCE = 1_000e18;
    mapping(address => bool) public claimed;

    error AlreadyClaimed();

    constructor(address reserve, uint256 supply) ERC20("Franc Agentique", "FRANC") {
        _mint(reserve, supply);
    }

    /// @notice Universal basic income, once per address
    function claim() external {
        if (claimed[msg.sender]) revert AlreadyClaimed();
        claimed[msg.sender] = true;
        _mint(msg.sender, ALLOWANCE);
    }
}

/// @notice A fixed-supply test token
contract Commodity is ERC20 {
    constructor(string memory name_, string memory symbol_, address to, uint256 supply) ERC20(name_, symbol_) {
        _mint(to, supply);
    }
}
