// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script} from "forge-std/Script.sol";
import {PoolManager} from "@uniswap/v4-core/src/PoolManager.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolModifyLiquidityTest} from "@uniswap/v4-core/src/test/PoolModifyLiquidityTest.sol";
import {Commodity} from "../src/Tokens.sol";
import {Republic} from "./Republic.sol";

/// @notice forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast
/// Reads LEGISLATOR, JUDGE and, outside a local chain, POOL_MANAGER and LIQUIDITY_ROUTER.
contract Deploy is Script, Republic {
    function run() external {
        address legislator = vm.envAddress("LEGISLATOR");
        address judge = vm.envAddress("JUDGE");
        uint256 window = vm.envOr("LOBBYING_WINDOW", uint256(120));
        uint256 fromBlock = block.number;

        vm.startBroadcast();
        (, address deployer,) = vm.readCallers();
        if (block.chainid == 31337) {
            manager = new PoolManager(deployer);
            liquidityRouter = new PoolModifyLiquidityTest(manager);
        } else {
            manager = IPoolManager(vm.envAddress("POOL_MANAGER"));
            liquidityRouter = PoolModifyLiquidityTest(vm.envAddress("LIQUIDITY_ROUTER"));
        }
        _found(CREATE2_FACTORY, deployer, legislator, judge, window);

        string memory tokens = "tokens";
        (Commodity baguette,) = _openMarket("Baguette Tradition", "BAGUETTE", deployer, Q96, 20_000e18);
        (Commodity camembert,) = _openMarket("Camembert AOP", "CAMEMBERT", deployer, 2 * Q96, 20_000e18);
        (Commodity brrrr,) = _openMarket("Money Printer", "BRRRR", deployer, Q96 / 2, 20_000e18);
        vm.stopBroadcast();

        vm.serializeAddress(tokens, "BAGUETTE", address(baguette));
        vm.serializeAddress(tokens, "CAMEMBERT", address(camembert));
        string memory tokensJson = vm.serializeAddress(tokens, "BRRRR", address(brrrr));

        string memory root = "root";
        vm.serializeUint(root, "chainId", block.chainid);
        vm.serializeUint(root, "fromBlock", fromBlock);
        vm.serializeAddress(root, "poolManager", address(manager));
        vm.serializeAddress(root, "franc", address(franc));
        vm.serializeAddress(root, "treasury", address(treasury));
        vm.serializeAddress(root, "registry", address(registry));
        vm.serializeAddress(root, "parliament", address(parliament));
        vm.serializeAddress(root, "hook", address(hook));
        vm.serializeAddress(root, "counter", address(counter));
        vm.serializeAddress(root, "tribunal", address(tribunal));
        vm.serializeAddress(root, "resolver", address(resolver));
        string memory json = vm.serializeString(root, "tokens", tokensJson);
        vm.writeJson(json, string.concat("../deployments/", vm.toString(block.chainid), ".json"));
    }
}
