// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test, Vm} from "forge-std/Test.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId} from "@uniswap/v4-core/src/types/PoolId.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {PoolModifyLiquidityTest} from "@uniswap/v4-core/src/test/PoolModifyLiquidityTest.sol";
import {Actions} from "v4-periphery/src/libraries/Actions.sol";
import {Republic} from "../script/Republic.sol";
import {Commodity} from "../src/Tokens.sol";
import "../src/Types.sol";

interface IUniversalRouter {
    function execute(bytes calldata commands, bytes[] calldata inputs, uint256 deadline) external payable;
}

interface IPermit2 {
    function approve(address token, address spender, uint160 amount, uint48 expiration) external;
}

/// @dev Parameters of the Universal Router deployed on Unichain Sepolia. Later versions of v4-periphery
///      add a `minHopPriceX36` field, which this deployment does not know.
struct ExactInputSingleParams {
    PoolKey poolKey;
    bool zeroForOne;
    uint128 amountIn;
    uint128 amountOutMinimum;
    bytes hookData;
}

/// @notice The hook behind Uniswap's own contracts: PoolManager, Universal Router and Permit2 of Unichain Sepolia.
/// @dev Needs a network: `npm run test:fork`. Skipped otherwise.
contract UniversalRouterTest is Test, Republic {
    IUniversalRouter constant ROUTER = IUniversalRouter(0xf70536B3bcC1bD1a972dc186A2cf84cC6da6Be5D);
    IPermit2 constant PERMIT2 = IPermit2(0x000000000022D473030F116dDEE9F6B43aC78BA3);
    uint256 constant V4_SWAP = 0x10;

    address legislator = makeAddr("legislator");
    Vm.Wallet gary;
    Commodity bread;
    PoolKey key;

    function setUp() public {
        string memory rpc = vm.envOr("FORK_RPC", string(""));
        vm.skip(bytes(rpc).length == 0);
        vm.createSelectFork(rpc);
        manager = IPoolManager(0x00B036B58a818B1BC34d502D3fE730Db729e62AC);
        liquidityRouter = PoolModifyLiquidityTest(0x5fa728C0A5cfd51BEe4B060773f50554c0C8A7AB);
        _found(address(this), address(this), legislator, makeAddr("judge"), 60);
        (bread, key) = _openMarket("Bread", "BREAD", address(this), Q96, 100_000e18);

        gary = vm.createWallet("gary of the fork");
        crown.transfer(gary.addr, 1_000e18);
        vm.startPrank(gary.addr);
        crown.approve(address(registry), type(uint256).max);
        registry.register("gary", Profession.Trader, "");
        crown.approve(address(PERMIT2), type(uint256).max);
        PERMIT2.approve(address(crown), address(ROUTER), type(uint160).max, type(uint48).max);
        vm.stopPrank();
    }

    function test_taxedSwapThroughUniversalRouter() public {
        Law memory law;
        law.effect = Effect.Tax;
        law.taxBps = 300;
        law.ticker = TickerRule.HasVowel;
        law.expiresAt = uint40(block.timestamp + 1 days);
        vm.startPrank(legislator);
        uint256 id = parliament.propose(law, "Vowel tax", "");
        skip(60);
        parliament.enact(id, "", 0);
        vm.stopPrank();

        uint256 before = crown.balanceOf(gary.addr);
        _swap(100e18, _hookData(100e18));
        assertEq(before - crown.balanceOf(gary.addr), 100e18);
        assertEq(crown.balanceOf(address(treasury)), 3e18);
        assertGt(bread.balanceOf(gary.addr), 96e18);
        assertEq(hook.getFiling(0).agent, gary.addr);
    }

    function test_noFormNoSwap() public {
        vm.expectRevert();
        this.swapWithoutForm();
    }

    function swapWithoutForm() external {
        _swap(100e18, "");
    }

    function _swap(uint128 amountIn, bytes memory hookData) private {
        bool zeroForOne = Currency.unwrap(key.currency0) == address(crown);
        bytes[] memory params = new bytes[](3);
        params[0] = abi.encode(ExactInputSingleParams(key, zeroForOne, amountIn, 0, hookData));
        params[1] = abi.encode(address(crown), amountIn);
        params[2] = abi.encode(address(bread), 0);
        bytes[] memory inputs = new bytes[](1);
        inputs[0] = abi.encode(
            abi.encodePacked(uint8(Actions.SWAP_EXACT_IN_SINGLE), uint8(Actions.SETTLE_ALL), uint8(Actions.TAKE_ALL)),
            params
        );
        vm.prank(gary.addr);
        ROUTER.execute(abi.encodePacked(uint8(V4_SWAP)), inputs, block.timestamp);
    }

    function _hookData(uint128 amountIn) private view returns (bytes memory) {
        SwapForm memory form = SwapForm({
            agent: gary.addr,
            router: address(ROUTER),
            poolId: PoolId.unwrap(key.toId()),
            zeroForOne: Currency.unwrap(key.currency0) == address(crown),
            amountSpecified: -int256(uint256(amountIn)),
            profession: Profession.Trader,
            emotion: Emotion.Serene,
            gazetteNumber: parliament.gazetteNumber(),
            nonce: 0,
            deadline: block.timestamp + 1 hours,
            purpose: "To see if the official router works too"
        });
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(gary.privateKey, hook.hashForm(form));
        return abi.encode(form, abi.encodePacked(r, s, v));
    }
}
