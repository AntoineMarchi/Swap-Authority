// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "@uniswap/v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {TickMath} from "@uniswap/v4-core/src/libraries/TickMath.sol";
import {CustomRevert} from "@uniswap/v4-core/src/libraries/CustomRevert.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {SwapParams} from "@uniswap/v4-core/src/types/PoolOperation.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {SwapForm, Refusal, SwapRefused} from "./Types.sol";

/// @title Counter
/// @notice The one-stop counter: a small v4 router that keeps a public trace of refused swaps.
/// @dev A refused swap reverts, and a revert leaves no event. The counter catches the administration's
///      refusal and logs it. Any other failure is passed on unchanged. ERC-20 pools only.
contract Counter is IUnlockCallback {
    using SafeERC20 for IERC20;

    IPoolManager public immutable poolManager;

    event FilingRejected(address indexed agent, Refusal code, uint256 lawId, string reason, SwapForm form);

    error NotYourForm();
    error OnlyPoolManager();
    error Slippage(uint256 amount, uint256 limit);

    constructor(IPoolManager poolManager_) {
        poolManager = poolManager_;
    }

    /// @param limit Minimum received for an exact-input swap, maximum paid for an exact-output swap
    /// @return accepted False if the administration refused the form
    function file(PoolKey calldata key, SwapForm calldata form, bytes calldata signature, uint256 limit)
        external
        returns (bool accepted)
    {
        if (msg.sender != form.agent) revert NotYourForm();
        try poolManager.unlock(abi.encode(key, form, signature, limit)) {
            return true;
        } catch (bytes memory err) {
            (bool refused, Refusal code, uint256 lawId, string memory reason) = _parse(err);
            if (!refused) {
                assembly ("memory-safe") {
                    revert(add(err, 0x20), mload(err))
                }
            }
            emit FilingRejected(form.agent, code, lawId, reason, form);
        }
    }

    function unlockCallback(bytes calldata data) external returns (bytes memory) {
        if (msg.sender != address(poolManager)) revert OnlyPoolManager();
        (PoolKey memory key, SwapForm memory form, bytes memory signature, uint256 limit) =
            abi.decode(data, (PoolKey, SwapForm, bytes, uint256));

        BalanceDelta delta = poolManager.swap(
            key,
            SwapParams({
                zeroForOne: form.zeroForOne,
                amountSpecified: form.amountSpecified,
                sqrtPriceLimitX96: form.zeroForOne ? TickMath.MIN_SQRT_PRICE + 1 : TickMath.MAX_SQRT_PRICE - 1
            }),
            abi.encode(form, signature)
        );

        (Currency input, Currency output, int128 inDelta, int128 outDelta) = form.zeroForOne
            ? (key.currency0, key.currency1, delta.amount0(), delta.amount1())
            : (key.currency1, key.currency0, delta.amount1(), delta.amount0());
        uint256 paid = uint128(-inDelta);
        uint256 received = uint128(outDelta);

        if (form.amountSpecified < 0) {
            if (received < limit) revert Slippage(received, limit);
        } else if (paid > limit) {
            revert Slippage(paid, limit);
        }

        poolManager.sync(input);
        IERC20(Currency.unwrap(input)).safeTransferFrom(form.agent, address(poolManager), paid);
        poolManager.settle();
        poolManager.take(output, form.agent, received);
        return "";
    }

    /// @dev The PoolManager wraps hook reverts in WrappedError(target, selector, reason, details)
    function _parse(bytes memory err)
        private
        pure
        returns (bool refused, Refusal code, uint256 lawId, string memory reason)
    {
        if (bytes4(err) != CustomRevert.WrappedError.selector) return (false, code, 0, "");
        (,, bytes memory inner,) = abi.decode(_skipSelector(err), (address, bytes4, bytes, bytes));
        if (bytes4(inner) != SwapRefused.selector) return (false, code, 0, "");
        (code, lawId, reason) = abi.decode(_skipSelector(inner), (Refusal, uint256, string));
        refused = true;
    }

    function _skipSelector(bytes memory data) private pure returns (bytes memory body) {
        body = new bytes(data.length - 4);
        assembly ("memory-safe") {
            mcopy(add(body, 0x20), add(data, 0x24), mload(body))
        }
    }
}
