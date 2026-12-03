// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {ModifyLiquidityParams} from "@uniswap/v4-core/src/types/PoolOperation.sol";
import {PoolModifyLiquidityTest} from "@uniswap/v4-core/src/test/PoolModifyLiquidityTest.sol";
import {HookMiner} from "v4-periphery/test/shared/HookMiner.sol";
import {Franc, Commodity} from "../src/Tokens.sol";
import {Treasury} from "../src/Treasury.sol";
import {CivilRegistry} from "../src/CivilRegistry.sol";
import {Parliament} from "../src/Parliament.sol";
import {AdministrationHook} from "../src/AdministrationHook.sol";
import {Counter} from "../src/Counter.sol";
import {Tribunal} from "../src/Tribunal.sol";
import {RecordsResolver} from "../src/RecordsResolver.sol";

/// @notice Founds the Republic. Shared by the deployment script and the tests.
abstract contract Republic {
    uint160 internal constant Q96 = 2 ** 96;
    uint160 internal constant HOOK_FLAGS = Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_SWAP_FLAG | Hooks.AFTER_SWAP_FLAG
        | Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG;

    IPoolManager internal manager;
    PoolModifyLiquidityTest internal liquidityRouter;
    Franc internal franc;
    Treasury internal treasury;
    CivilRegistry internal registry;
    Parliament internal parliament;
    AdministrationHook internal hook;
    Counter internal counter;
    Tribunal internal tribunal;
    RecordsResolver internal resolver;

    function _found(address create2Deployer, address reserve, address legislator, address judge, uint256 window)
        internal
    {
        franc = new Franc(reserve, 10_000_000e18);
        treasury = new Treasury(franc);
        registry = new CivilRegistry(franc, address(treasury));
        parliament = new Parliament(franc, registry, address(treasury), legislator, window);

        bytes memory args = abi.encode(manager, registry, parliament, address(treasury), address(franc));
        (address expected, bytes32 salt) =
            HookMiner.find(create2Deployer, HOOK_FLAGS, type(AdministrationHook).creationCode, args);
        hook = new AdministrationHook{salt: salt}(manager, registry, parliament, address(treasury), address(franc));
        require(address(hook) == expected, "hook address");

        counter = new Counter(manager);
        tribunal = new Tribunal(franc, hook, registry, parliament, treasury, judge);
        resolver = new RecordsResolver(registry);
        treasury.setTribunal(address(tribunal));
        registry.setTribunal(address(tribunal));
        parliament.setTribunal(address(tribunal));
    }

    /// @param sqrtPrice Square root of the price in FRANC, as a Q64.96
    function _openMarket(
        string memory name,
        string memory symbol,
        address reserve,
        uint160 sqrtPrice,
        uint128 liquidity
    ) internal returns (Commodity token, PoolKey memory key) {
        token = new Commodity(name, symbol, reserve, 10_000_000e18);
        bool francIsZero = address(franc) < address(token);
        key = PoolKey({
            currency0: Currency.wrap(francIsZero ? address(franc) : address(token)),
            currency1: Currency.wrap(francIsZero ? address(token) : address(franc)),
            fee: 3000,
            tickSpacing: 60,
            hooks: IHooks(address(hook))
        });
        manager.initialize(key, francIsZero ? uint160(uint256(Q96) * Q96 / sqrtPrice) : sqrtPrice);
        token.approve(address(liquidityRouter), type(uint256).max);
        franc.approve(address(liquidityRouter), type(uint256).max);
        liquidityRouter.modifyLiquidity(
            key,
            ModifyLiquidityParams({
                tickLower: -887220, tickUpper: 887220, liquidityDelta: int256(uint256(liquidity)), salt: 0
            }),
            ""
        );
    }
}
