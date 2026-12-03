// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";
import {FullMath} from "@uniswap/v4-core/src/libraries/FullMath.sol";
import {FixedPoint96} from "@uniswap/v4-core/src/libraries/FixedPoint96.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId} from "@uniswap/v4-core/src/types/PoolId.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {BeforeSwapDelta, toBeforeSwapDelta} from "@uniswap/v4-core/src/types/BeforeSwapDelta.sol";
import {SwapParams} from "@uniswap/v4-core/src/types/PoolOperation.sol";
import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import {SignatureChecker} from "@openzeppelin/contracts/utils/cryptography/SignatureChecker.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {Constitution} from "./Constitution.sol";
import "./Types.sol";

/// @title AdministrationHook
/// @notice A Uniswap v4 hook that behaves like a French administration.
///
/// `beforeSwap` reads a CERFA signed by the agent from `hookData`, checks it against the laws in force,
/// and refuses the swap if anything is wrong. Taxes are collected in FRANC through hook deltas:
/// in `beforeSwap` when FRANC is the specified currency, in `afterSwap` when it is not.
///
/// The identity comes from the signature and not from `sender`, so any router works.
contract AdministrationHook is EIP712 {
    using StateLibrary for IPoolManager;

    /// @notice What the administration keeps of an accepted form
    struct Filing {
        address agent;
        Profession declaredProfession;
        Emotion emotion;
        uint40 date;
        bool buy;
        uint16 taxBps;
        uint128 notional;
        uint128 tax;
    }

    /// @notice The agent's holding bought through the counter, at cost
    struct Position {
        uint128 quantity;
        uint128 cost;
    }

    struct Commodity {
        address token;
        bool hasVowel;
        bool exists;
    }

    bytes32 public constant CERFA_TYPEHASH = keccak256(
        "Cerfa(address agent,address router,bytes32 poolId,bool zeroForOne,int256 amountSpecified,uint8 profession,uint8 emotion,uint64 gazetteNumber,uint256 nonce,uint256 deadline,string purpose)"
    );
    uint256 private constant BPS = 10_000;

    IPoolManager public immutable poolManager;
    ICivilRegistry public immutable registry;
    IParliament public immutable parliament;
    address public immutable treasury;
    address public immutable franc;

    mapping(address => uint256) public nonces;
    mapping(address agent => mapping(uint256 day => uint256)) public dailyVolume;
    mapping(address agent => mapping(address token => Position)) public positions;
    mapping(bytes32 poolId => Commodity) public commodities;
    Filing[] private _filings;

    event FilingAccepted(
        uint256 indexed filingId,
        address indexed agent,
        address indexed token,
        bool buy,
        uint256 notional,
        uint256 quantity,
        uint256 tax,
        Profession declaredProfession,
        Emotion emotion,
        string purpose
    );
    event PoolLicensed(bytes32 indexed poolId, address indexed token, string symbol, bool hasVowel);

    error OnlyPoolManager();
    error PoolMustTradeFranc();
    error PartialFill();

    constructor(
        IPoolManager poolManager_,
        ICivilRegistry registry_,
        IParliament parliament_,
        address treasury_,
        address franc_
    ) EIP712("Swap Authority", "1") {
        poolManager = poolManager_;
        registry = registry_;
        parliament = parliament_;
        treasury = treasury_;
        franc = franc_;
        Hooks.validateHookPermissions(
            IHooks(address(this)),
            Hooks.Permissions({
                beforeInitialize: true,
                afterInitialize: false,
                beforeAddLiquidity: false,
                afterAddLiquidity: false,
                beforeRemoveLiquidity: false,
                afterRemoveLiquidity: false,
                beforeSwap: true,
                afterSwap: true,
                beforeDonate: false,
                afterDonate: false,
                beforeSwapReturnDelta: true,
                afterSwapReturnDelta: true,
                afterAddLiquidityReturnDelta: false,
                afterRemoveLiquidityReturnDelta: false
            })
        );
    }

    modifier onlyPoolManager() {
        if (msg.sender != address(poolManager)) revert OnlyPoolManager();
        _;
    }

    // --- hook callbacks ---

    /// @notice Any pool may open as long as it trades FRANC. Its ticker is inspected once, here.
    function beforeInitialize(address, PoolKey calldata key, uint160) external onlyPoolManager returns (bytes4) {
        address c0 = Currency.unwrap(key.currency0);
        address c1 = Currency.unwrap(key.currency1);
        if (c0 != franc && c1 != franc) revert PoolMustTradeFranc();
        address token = c0 == franc ? c1 : c0;
        string memory symbol = token == address(0) ? "ETH" : IERC20Metadata(token).symbol();
        bool vowel = hasVowel(symbol);
        bytes32 id = PoolId.unwrap(key.toId());
        commodities[id] = Commodity(token, vowel, true);
        emit PoolLicensed(id, token, symbol, vowel);
        return IHooks.beforeInitialize.selector;
    }

    function beforeSwap(address sender, PoolKey calldata key, SwapParams calldata params, bytes calldata hookData)
        external
        onlyPoolManager
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        if (hookData.length == 0) {
            revert SwapRefused(Refusal.MissingDocument, 0, unicode"pièce justificative manquante : CERFA 712*01");
        }
        (Cerfa memory cerfa, bytes memory signature) = abi.decode(hookData, (Cerfa, bytes));

        if (
            cerfa.router != sender || cerfa.poolId != PoolId.unwrap(key.toId()) || cerfa.zeroForOne != params.zeroForOne
                || cerfa.amountSpecified != params.amountSpecified
        ) {
            revert SwapRefused(Refusal.FormMismatch, 0, unicode"le formulaire ne correspond pas à l'opération");
        }
        if (!SignatureChecker.isValidSignatureNow(cerfa.agent, hashCerfa(cerfa), signature)) {
            revert SwapRefused(Refusal.InvalidSignature, 0, unicode"signature non conforme");
        }

        (Refusal code, uint256 lawId, string memory reason, uint256 taxBps, uint256 notional) = examine(cerfa);
        if (code != Refusal.None) revert SwapRefused(code, lawId, reason);

        nonces[cerfa.agent]++;
        dailyVolume[cerfa.agent][block.timestamp / 1 days] += notional;

        bool buy = _isBuy(key, params.zeroForOne);
        uint256 tax;
        if (_francIsSpecified(buy, params.amountSpecified)) {
            tax = _abs(params.amountSpecified) * taxBps / BPS;
            if (tax > 0) poolManager.take(Currency.wrap(franc), treasury, tax);
        }

        _filings.push(
            Filing({
                agent: cerfa.agent,
                declaredProfession: cerfa.profession,
                emotion: cerfa.emotion,
                date: uint40(block.timestamp),
                buy: buy,
                taxBps: uint16(taxBps),
                notional: uint128(notional),
                tax: uint128(tax)
            })
        );
        return (IHooks.beforeSwap.selector, toBeforeSwapDelta(int128(uint128(tax)), 0), 0);
    }

    function afterSwap(
        address,
        PoolKey calldata key,
        SwapParams calldata params,
        BalanceDelta delta,
        bytes calldata hookData
    ) external onlyPoolManager returns (bytes4, int128) {
        // beforeSwap of this same swap pushed the last filing: nothing can re-enter between the two
        uint256 filingId = _filings.length - 1;
        Filing storage filing = _filings[filingId];
        bool francIsZero = Currency.unwrap(key.currency0) == franc;
        uint256 francAmount = _abs(francIsZero ? delta.amount0() : delta.amount1());
        uint256 quantity = _abs(francIsZero ? delta.amount1() : delta.amount0());

        uint256 tax = filing.tax;
        int128 hookDelta;
        if (_francIsSpecified(filing.buy, params.amountSpecified)) {
            // The tax was computed on the full amount, so a swap stopped by its price limit would be overtaxed
            uint256 specified = _abs(params.amountSpecified);
            uint256 expected = params.amountSpecified < 0 ? specified - tax : specified + tax;
            if (tax > 0 && francAmount != expected) revert PartialFill();
        } else {
            tax = francAmount * filing.taxBps / BPS;
            if (tax > 0) {
                filing.tax = uint128(tax);
                poolManager.take(Currency.wrap(franc), treasury, tax);
                hookDelta = int128(uint128(tax));
            }
        }

        address token = commodities[PoolId.unwrap(key.toId())].token;
        _updatePosition(positions[filing.agent][token], filing.buy, quantity, francAmount, tax);

        (Cerfa memory cerfa,) = abi.decode(hookData, (Cerfa, bytes));
        emit FilingAccepted(
            filingId,
            filing.agent,
            token,
            filing.buy,
            francAmount,
            quantity,
            tax,
            filing.declaredProfession,
            filing.emotion,
            cerfa.purpose
        );
        return (IHooks.afterSwap.selector, hookDelta);
    }

    // --- examination ---

    /// @notice Examine a form without filing it. The signature is not checked.
    /// @dev Agents call this to know where they stand. `beforeSwap` runs the same code.
    function examine(Cerfa memory cerfa)
        public
        view
        returns (Refusal code, uint256 lawId, string memory reason, uint256 taxBps, uint256 notional)
    {
        Commodity memory commodity = commodities[cerfa.poolId];
        if (!commodity.exists) return (Refusal.FormMismatch, 0, unicode"marché non agréé", 0, 0);
        if (!registry.isRegistered(cerfa.agent)) {
            return (Refusal.NotRegistered, 0, unicode"agent inconnu de l'état civil", 0, 0);
        }
        if (cerfa.profession == Profession.Undeclared) {
            return (Refusal.MissingDocument, 0, unicode"pièce justificative manquante : profession", 0, 0);
        }
        if (bytes(cerfa.purpose).length == 0) {
            return (Refusal.MissingDocument, 0, unicode"pièce justificative manquante : motif de l'opération", 0, 0);
        }
        if (cerfa.deadline < block.timestamp || cerfa.nonce != nonces[cerfa.agent]) {
            return (Refusal.FormExpired, 0, unicode"formulaire périmé, veuillez reprendre un ticket", 0, 0);
        }
        if (cerfa.gazetteNumber != parliament.gazetteNumber()) {
            return (Refusal.GazetteOutdated, 0, unicode"nul n'est censé ignorer la loi", 0, 0);
        }

        bool buy;
        (buy, notional) = _valuation(cerfa, commodity.token);
        bool protectedExit = !buy && notional <= Constitution.PROTECTED_EXIT;
        if (!protectedExit && registry.isSuspended(cerfa.agent)) {
            return (Refusal.LicenceSuspended, 0, unicode"casier judiciaire incompatible", 0, notional);
        }

        (uint256[] memory ids, Law[] memory laws) = parliament.activeLaws();
        for (uint256 i; i < laws.length; ++i) {
            Law memory law = laws[i];
            if (!_applies(law, cerfa, commodity, buy, notional)) continue;
            if (law.effect == Effect.Tax) {
                taxBps += law.taxBps;
            } else if (law.effect == Effect.Prohibit) {
                if (!protectedExit) {
                    return (Refusal.Prohibited, ids[i], unicode"opération interdite par la loi", 0, notional);
                }
            } else if (cerfa.emotion == Emotion.Undeclared) {
                return
                    (Refusal.EmotionUndeclared, ids[i], unicode"pièce justificative manquante : émotion", 0, notional);
            }
        }
        if (taxBps > Constitution.MAX_TOTAL_TAX_BPS) taxBps = Constitution.MAX_TOTAL_TAX_BPS;
    }

    function hashCerfa(Cerfa memory c) public view returns (bytes32) {
        return _hashTypedDataV4(
            keccak256(
                abi.encode(
                    CERFA_TYPEHASH,
                    c.agent,
                    c.router,
                    c.poolId,
                    c.zeroForOne,
                    c.amountSpecified,
                    c.profession,
                    c.emotion,
                    c.gazetteNumber,
                    c.nonce,
                    c.deadline,
                    keccak256(bytes(c.purpose))
                )
            )
        );
    }

    function getFiling(uint256 id) external view returns (Filing memory) {
        return _filings[id];
    }

    function filingCount() external view returns (uint256) {
        return _filings.length;
    }

    /// @notice In French, Y is a vowel. This was debated.
    function hasVowel(string memory symbol) public pure returns (bool) {
        bytes memory s = bytes(symbol);
        for (uint256 i; i < s.length; ++i) {
            bytes1 c = s[i] | 0x20;
            if (c == "a" || c == "e" || c == "i" || c == "o" || c == "u" || c == "y") return true;
        }
        return false;
    }

    // --- internals ---

    function _applies(Law memory law, Cerfa memory cerfa, Commodity memory commodity, bool buy, uint256 notional)
        private
        view
        returns (bool)
    {
        if (law.side != Side.Any && (law.side == Side.Buy) != buy) return false;
        if (law.ticker != TickerRule.Any && (law.ticker == TickerRule.HasVowel) != commodity.hasVowel) return false;
        // The declaration is taken at face value. See Tribunal.denounce for what happens to liars.
        if (law.exemptProfessions & (1 << uint8(cerfa.profession)) != 0) return false;

        uint256 day = block.timestamp / 1 days;
        if (law.dayMask != 0 && law.dayMask & (1 << ((day + 4) % 7)) == 0) return false;
        if (law.fromHour != law.toHour) {
            uint256 hour = block.timestamp % 1 days / 1 hours;
            bool inside = law.fromHour < law.toHour
                ? hour >= law.fromHour && hour < law.toHour
                : hour >= law.fromHour || hour < law.toHour;
            if (!inside) return false;
        }

        uint256 amount = law.cumulative ? notional + dailyVolume[cerfa.agent][day] : notional;
        if (law.minNotional != 0 && amount <= law.minNotional) return false;
        if (law.atLossOnly && (buy || !_atLoss(cerfa, commodity.token, notional))) return false;
        return true;
    }

    /// @dev Compares the spot value of the quantity sold with its average purchase cost
    function _atLoss(Cerfa memory cerfa, address token, uint256 notional) private view returns (bool) {
        Position memory p = positions[cerfa.agent][token];
        if (p.quantity == 0) return false;
        uint256 quantity =
            cerfa.amountSpecified < 0 ? _abs(cerfa.amountSpecified) : _toToken(cerfa.poolId, token, notional);
        return notional * p.quantity < quantity * p.cost;
    }

    /// @dev Values the swap in FRANC at the spot price, before price impact
    function _valuation(Cerfa memory cerfa, address token) private view returns (bool buy, uint256 notional) {
        buy = cerfa.zeroForOne == (franc < token);
        uint256 amount = _abs(cerfa.amountSpecified);
        notional = _francIsSpecified(buy, cerfa.amountSpecified) ? amount : _toFranc(cerfa.poolId, token, amount);
    }

    function _toFranc(bytes32 poolId, address token, uint256 amount) private view returns (uint256) {
        (uint160 sqrtPrice,,,) = poolManager.getSlot0(PoolId.wrap(poolId));
        return token < franc ? _mulPrice(amount, sqrtPrice) : _divPrice(amount, sqrtPrice);
    }

    function _toToken(bytes32 poolId, address token, uint256 amount) private view returns (uint256) {
        (uint160 sqrtPrice,,,) = poolManager.getSlot0(PoolId.wrap(poolId));
        return token < franc ? _divPrice(amount, sqrtPrice) : _mulPrice(amount, sqrtPrice);
    }

    function _mulPrice(uint256 amount, uint160 sqrtPrice) private pure returns (uint256) {
        return FullMath.mulDiv(FullMath.mulDiv(amount, sqrtPrice, FixedPoint96.Q96), sqrtPrice, FixedPoint96.Q96);
    }

    function _divPrice(uint256 amount, uint160 sqrtPrice) private pure returns (uint256) {
        return FullMath.mulDiv(FullMath.mulDiv(amount, FixedPoint96.Q96, sqrtPrice), FixedPoint96.Q96, sqrtPrice);
    }

    function _updatePosition(Position storage p, bool buy, uint256 quantity, uint256 francAmount, uint256 tax) private {
        if (buy) {
            p.quantity += uint128(quantity);
            p.cost += uint128(francAmount + tax);
        } else if (quantity >= p.quantity) {
            p.quantity = 0;
            p.cost = 0;
        } else {
            p.cost -= uint128(uint256(p.cost) * quantity / p.quantity);
            p.quantity -= uint128(quantity);
        }
    }

    function _isBuy(PoolKey calldata key, bool zeroForOne) private view returns (bool) {
        return zeroForOne == (Currency.unwrap(key.currency0) == franc);
    }

    /// @dev FRANC is the specified currency of an exact-input buy and of an exact-output sell
    function _francIsSpecified(bool buy, int256 amountSpecified) private pure returns (bool) {
        return buy == (amountSpecified < 0);
    }

    function _abs(int256 x) private pure returns (uint256) {
        return x < 0 ? uint256(-x) : uint256(x);
    }
}
