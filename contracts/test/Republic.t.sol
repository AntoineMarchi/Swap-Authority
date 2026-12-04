// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test, Vm} from "forge-std/Test.sol";
import {PoolManager} from "@uniswap/v4-core/src/PoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId} from "@uniswap/v4-core/src/types/PoolId.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {SwapParams} from "@uniswap/v4-core/src/types/PoolOperation.sol";
import {PoolModifyLiquidityTest} from "@uniswap/v4-core/src/test/PoolModifyLiquidityTest.sol";
import {PoolSwapTest} from "@uniswap/v4-core/src/test/PoolSwapTest.sol";
import {TickMath} from "@uniswap/v4-core/src/libraries/TickMath.sol";
import {Republic} from "../script/Republic.sol";
import {Commodity} from "../src/Tokens.sol";
import {Constitution} from "../src/Constitution.sol";
import {CivilRegistry} from "../src/CivilRegistry.sol";
import {Parliament} from "../src/Parliament.sol";
import {Tribunal} from "../src/Tribunal.sol";
import {Counter} from "../src/Counter.sol";
import {AdministrationHook} from "../src/AdministrationHook.sol";
import "../src/Types.sol";

/// A Law whose enums are plain numbers, for fuzzing
struct RawLaw {
    uint8 effect;
    uint16 taxBps;
    uint8 dayMask;
    uint8 fromHour;
    uint8 toHour;
    uint8 side;
    uint8 ticker;
    bool atLossOnly;
    bool cumulative;
    uint16 exemptProfessions;
    uint128 minNotional;
    uint40 expiresAt;
}

contract RepublicTest is Test, Republic {
    address legislator = makeAddr("legislator");
    address judge = makeAddr("judge");
    Vm.Wallet gary;
    Vm.Wallet betty;

    Commodity bread;
    Commodity brrrr;
    PoolKey breadKey;
    PoolKey brrrrKey;

    uint256 constant WINDOW = 60;
    // Thursday 3 December 2026, 14:00 UTC
    uint256 constant THURSDAY_2PM = 1_796_306_400;

    function setUp() public {
        vm.warp(THURSDAY_2PM);
        manager = new PoolManager(address(this));
        liquidityRouter = new PoolModifyLiquidityTest(manager);
        _found(address(this), address(this), legislator, judge, WINDOW);
        (bread, breadKey) = _openMarket("Bread", "BREAD", address(this), Q96, 100_000e18);
        (brrrr, brrrrKey) = _openMarket("Printer", "BRRRR", address(this), Q96, 100_000e18);
        gary = _citizen("gary", Profession.Trader);
        betty = _citizen("betty", Profession.Baker);
    }

    // --- forms ---

    function test_acceptsACompleteForm() public {
        assertTrue(_buy(gary, breadKey, 100e18));
        assertGt(bread.balanceOf(gary.addr), 99e18);
        AdministrationHook.Filing memory f = hook.getFiling(0);
        assertEq(f.agent, gary.addr);
        assertEq(f.notional, 100e18);
    }

    function test_refusesWithoutForm() public {
        PoolSwapTest router = new PoolSwapTest(manager);
        vm.expectRevert();
        router.swap(
            breadKey, SwapParams(true, -1e18, TickMath.MIN_SQRT_PRICE + 1), PoolSwapTest.TestSettings(false, false), ""
        );
    }

    /// The signature identifies the agent, so a router we did not write works as well
    function test_worksThroughAThirdPartyRouter() public {
        PoolSwapTest router = new PoolSwapTest(manager);
        SwapForm memory c = _form(gary, breadKey, true, -100e18);
        c.router = address(router);
        vm.startPrank(gary.addr);
        crown.approve(address(router), type(uint256).max);
        router.swap(
            breadKey,
            SwapParams(
                c.zeroForOne,
                c.amountSpecified,
                c.zeroForOne ? TickMath.MIN_SQRT_PRICE + 1 : TickMath.MAX_SQRT_PRICE - 1
            ),
            PoolSwapTest.TestSettings(false, false),
            abi.encode(c, _sign(gary, c))
        );
        vm.stopPrank();
        assertEq(hook.getFiling(0).agent, gary.addr);
    }

    function test_refusesMissingDocuments() public {
        SwapForm memory c = _form(gary, breadKey, true, -10e18);
        c.purpose = "";
        _expectRefusal(gary, breadKey, c, Refusal.MissingDocument);
        c = _form(gary, breadKey, true, -10e18);
        c.profession = Profession.Undeclared;
        _expectRefusal(gary, breadKey, c, Refusal.MissingDocument);
    }

    function test_refusesAnotherAgentsSignature() public {
        SwapForm memory c = _form(gary, breadKey, true, -10e18);
        bytes memory signature = _sign(betty, c);
        vm.prank(gary.addr);
        assertFalse(counter.file(breadKey, c, signature, 0));
    }

    function test_refusesAReusedForm() public {
        SwapForm memory c = _form(gary, breadKey, true, -10e18);
        bytes memory signature = _sign(gary, c);
        vm.startPrank(gary.addr);
        assertTrue(counter.file(breadKey, c, signature, 0));
        assertFalse(counter.file(breadKey, c, signature, 0));
        vm.stopPrank();
    }

    function test_refusesAnOutdatedGazette() public {
        SwapForm memory c = _form(gary, breadKey, true, -10e18);
        _enact(_tax(300));
        _expectRefusal(gary, breadKey, c, Refusal.GazetteOutdated);
    }

    function test_refusesUnregisteredAgents() public {
        Vm.Wallet memory ghost = vm.createWallet("ghost");
        _expectRefusal(ghost, breadKey, _form(ghost, breadKey, true, -10e18), Refusal.NotRegistered);
    }

    // --- laws ---

    function test_vowelTaxSparesTheUnpronounceable() public {
        Law memory law = _tax(300);
        law.ticker = TickerRule.HasVowel;
        _enact(law);
        _buy(gary, breadKey, 100e18);
        assertEq(crown.balanceOf(address(treasury)), 3e18);
        _buy(gary, brrrrKey, 100e18);
        assertEq(crown.balanceOf(address(treasury)), 3e18);
    }

    /// Tax is always collected in CROWN, for the four combinations of direction and exactness
    function test_taxIsInCrownInEveryDirection() public {
        _enact(_tax(1000));
        uint256 before;
        uint256 spent;

        before = crown.balanceOf(gary.addr);
        _file(gary, breadKey, true, -100e18);
        assertEq(before - crown.balanceOf(gary.addr), 100e18, "exact-in buy pays what it said");
        assertEq(hook.getFiling(0).tax, 10e18);

        before = crown.balanceOf(gary.addr);
        _file(gary, breadKey, true, 20e18);
        spent = before - crown.balanceOf(gary.addr);
        assertApproxEqAbs(hook.getFiling(1).tax * 11, spent, 11, "exact-out buy pays 10% on top");

        before = crown.balanceOf(gary.addr);
        _file(gary, breadKey, false, -20e18);
        uint256 got = crown.balanceOf(gary.addr) - before;
        assertApproxEqAbs(hook.getFiling(2).tax * 9, got, 9, "exact-in sell keeps 90%");

        before = crown.balanceOf(gary.addr);
        _file(gary, breadKey, false, 20e18);
        assertEq(crown.balanceOf(gary.addr) - before, 20e18, "exact-out sell receives what it asked");
        assertEq(hook.getFiling(3).tax, 2e18);
    }

    function test_sundayBanSparesBakers() public {
        Law memory law = _law(Effect.Prohibit);
        law.dayMask = 1;
        law.expiresAt = uint40(block.timestamp + 3 days);
        law.minNotional = 100e18;
        law.exemptProfessions = uint16(1 << uint8(Profession.Baker));
        _enact(law);
        assertTrue(_buy(gary, breadKey, 101e18), "Thursday");

        vm.warp(THURSDAY_2PM + 3 days - 1 hours);
        _expectRefusal(gary, breadKey, _form(gary, breadKey, true, -101e18), Refusal.Prohibited);
        assertTrue(_buy(gary, breadKey, 100e18), "at the limit");
        assertTrue(_buy(betty, breadKey, 101e18), "baker");
    }

    function test_splittingBeatsAPlainCapButNotACumulativeOne() public {
        Law memory law = _law(Effect.Prohibit);
        law.minNotional = 100e18;
        _enact(law);
        assertTrue(_buy(gary, breadKey, 90e18));
        assertTrue(_buy(gary, breadKey, 90e18));

        law.cumulative = true;
        law.minNotional = 200e18;
        _enact(law);
        _expectRefusal(gary, breadKey, _form(gary, breadKey, true, -90e18), Refusal.Prohibited);
    }

    function test_lunchBreakAndNightHours() public {
        Law memory law = _law(Effect.Prohibit);
        (law.fromHour, law.toHour) = (12, 14);
        _enact(law);
        assertTrue(_buy(gary, breadKey, 10e18), "14:00 is open again");
        vm.warp(THURSDAY_2PM + 22 hours + 30 minutes);
        _expectRefusal(gary, breadKey, _form(gary, breadKey, true, -10e18), Refusal.Prohibited);

        law.expiresAt = uint40(block.timestamp + 1 days);
        (law.fromHour, law.toHour) = (22, 6);
        _enact(law);
        vm.warp(THURSDAY_2PM + 1 days + 9 hours);
        _expectRefusal(gary, breadKey, _form(gary, breadKey, true, -10e18), Refusal.Prohibited);
    }

    function test_sellingAtALossRequiresFeelings() public {
        Law memory law = _law(Effect.RequireEmotion);
        law.atLossOnly = true;
        law.side = Side.Sell;
        _enact(law);
        _buy(gary, breadKey, 400e18);

        // Price impact and fees are not a loss at spot, so the price has to really fall
        bread.transfer(betty.addr, 10_000e18);
        _file(betty, breadKey, false, -10_000e18);

        SwapForm memory c = _form(gary, breadKey, false, -10e18);
        _expectRefusal(gary, breadKey, c, Refusal.EmotionUndeclared);
        c.emotion = Emotion.Remorseful;
        bytes memory signature = _sign(gary, c);
        vm.prank(gary.addr);
        assertTrue(counter.file(breadKey, c, signature, 0));
    }

    function test_lawsExpire() public {
        _enact(_law(Effect.Prohibit));
        _expectRefusal(gary, breadKey, _form(gary, breadKey, true, -10e18), Refusal.Prohibited);
        skip(2 days);
        assertTrue(_buy(gary, breadKey, 10e18));
    }

    // --- constitution ---

    /// @dev Takes a Law without enums: the fuzzer may draw values outside an enum, which would revert while decoding.
    function testFuzz_noLawEscapesTheConstitution(RawLaw memory raw, uint96 amount) public {
        amount = uint96(bound(amount, 1e15, Constitution.PROTECTED_EXIT * 99 / 100));
        Law memory law = Law({
            effect: Effect(bound(raw.effect, 0, 2)),
            taxBps: raw.taxBps,
            dayMask: raw.dayMask,
            fromHour: raw.fromHour,
            toHour: raw.toHour,
            side: Side(bound(raw.side, 0, 2)),
            ticker: TickerRule(bound(raw.ticker, 0, 2)),
            atLossOnly: raw.atLossOnly,
            cumulative: raw.cumulative,
            exemptProfessions: raw.exemptProfessions,
            minNotional: raw.minNotional,
            expiresAt: raw.expiresAt
        });
        // Any law the legislator can really enact
        law.taxBps = law.effect == Effect.Tax ? uint16(bound(law.taxBps, 1, 1000)) : 0;
        law.dayMask = uint8(bound(law.dayMask, 0, 127));
        law.fromHour = uint8(bound(law.fromHour, 0, 23));
        law.toHour = uint8(bound(law.toHour, 0, 23));
        law.minNotional = uint128(bound(law.minNotional, 0, 60e18));
        law.expiresAt = uint40(block.timestamp + bound(law.expiresAt, 1 hours, 3 days));
        assertTrue(parliament.isInForce(_enact(law)));
        bread.transfer(gary.addr, amount);
        SwapForm memory c = _form(gary, breadKey, false, -int256(uint256(amount)));
        c.emotion = Emotion.Serene;
        bytes memory signature = _sign(gary, c);
        uint256 before = crown.balanceOf(gary.addr);
        vm.prank(gary.addr);
        assertTrue(counter.file(breadKey, c, signature, 0), "small sells always go through");
        assertGt(crown.balanceOf(gary.addr) - before, uint256(amount) * 88 / 100, "tax cap");
    }

    function test_taxesAreCappedInTotal() public {
        for (uint256 i; i < 4; ++i) {
            _enact(_tax(900));
        }
        _buy(gary, breadKey, 100e18);
        assertEq(hook.getFiling(0).tax, 10e18);
    }

    function test_rejectsUnconstitutionalBills() public {
        Law memory law = _tax(1001);
        vm.prank(legislator);
        vm.expectRevert(abi.encodeWithSelector(Constitution.Unconstitutional.selector, "Article 1: tax cap"));
        parliament.propose(law, "", "");
        law = _law(Effect.Prohibit);
        law.expiresAt = uint40(block.timestamp + 4 days);
        vm.prank(legislator);
        vm.expectRevert(abi.encodeWithSelector(Constitution.Unconstitutional.selector, "Article 2: every law expires"));
        parliament.propose(law, "", "");
    }

    function test_onlyTheLegislatorLegislates() public {
        vm.expectRevert(Parliament.Unauthorized.selector);
        parliament.propose(_tax(100), "", "");
    }

    /// The worst case the Constitution allows still costs a bounded amount of gas
    function test_gasWithAFullBookOfLaws() public {
        for (uint256 i; i < Constitution.MAX_ACTIVE_LAWS; ++i) {
            _enact(_tax(100));
        }
        SwapForm memory c = _form(gary, breadKey, true, -10e18);
        bytes memory signature = _sign(gary, c);
        vm.prank(gary.addr);
        uint256 gas = gasleft();
        counter.file(breadKey, c, signature, 0);
        assertLt(gas - gasleft(), 700_000);

        Law memory ninth = _tax(100);
        vm.startPrank(legislator);
        uint256 id = parliament.propose(ninth, "", "");
        skip(WINDOW);
        vm.expectRevert(Parliament.TooManyLaws.selector);
        parliament.enact(id, "", 0);
        vm.stopPrank();
    }

    // --- lobbying ---

    function test_bribesArePublicAndKept() public {
        vm.prank(legislator);
        uint256 id = parliament.propose(_tax(300), "Vowel tax", "");
        vm.prank(gary.addr);
        parliament.lobby(id, false, 50e18, "Think of the vowels");

        vm.prank(legislator);
        vm.expectRevert(Parliament.LobbyingStillOpen.selector);
        parliament.enact(id, "", 0);

        skip(WINDOW);
        vm.prank(legislator);
        parliament.enact(id, "The Republic is not for sale", 0);
        assertEq(parliament.getBill(id).moneyAgainst, 50e18);
        assertEq(crown.balanceOf(address(treasury)), 50e18);
        assertTrue(parliament.isInForce(id));
    }

    // --- justice ---

    function test_falseDeclarationIsProvenOnchain() public {
        _buyAs(gary, breadKey, 10e18, Profession.Baker);
        uint256 before = crown.balanceOf(betty.addr);
        vm.prank(betty.addr);
        tribunal.denounce(0);
        assertEq(crown.balanceOf(betty.addr) - before, tribunal.REWARD());
        assertEq(registry.convictionCount(gary.addr), 1);
        _expectRefusal(gary, breadKey, _form(gary, breadKey, true, -10e18), Refusal.LicenceSuspended);
        assertTrue(_file(gary, breadKey, false, -5e18), "a convict keeps the right of exit");

        vm.prank(betty.addr);
        vm.expectRevert(Tribunal.AlreadyProsecuted.selector);
        tribunal.denounce(0);
        skip(tribunal.SUSPENSION());
        assertTrue(_buy(gary, breadKey, 10e18));
    }

    function test_honestAgentsCannotBeDenounced() public {
        _buy(gary, breadKey, 10e18);
        vm.prank(betty.addr);
        vm.expectRevert(Tribunal.DeclarationWasTrue.selector);
        tribunal.denounce(0);
    }

    function test_appealRefundsAndClearsTheRecord() public {
        _buyAs(gary, breadKey, 10e18, Profession.Baker);
        vm.prank(betty.addr);
        uint256 conviction = tribunal.denounce(0);
        _enact(_tax(1000));
        _buy(betty, breadKey, 500e18); // the Treasury needs money to refund

        uint256 before = crown.balanceOf(gary.addr);
        vm.prank(gary.addr);
        uint256 id = tribunal.open(Tribunal.Kind.Appeal, conviction, "I bake at home");
        vm.prank(judge);
        tribunal.rule(id, true, "The croissant was convincing");
        assertEq(crown.balanceOf(gary.addr) - before, tribunal.FINE());
        assertEq(registry.convictionCount(gary.addr), 0);
        assertTrue(_buy(gary, breadKey, 10e18));
    }

    function test_judgeCanAnnulALaw() public {
        uint256 law = _enact(_law(Effect.Prohibit));
        vm.prank(betty.addr);
        uint256 id = tribunal.open(Tribunal.Kind.LawChallenge, law, "Disproportionate");
        vm.prank(judge);
        tribunal.rule(id, true, "Manifest error of assessment");
        assertFalse(parliament.isInForce(law));
        assertEq(parliament.gazetteNumber(), 2);
        assertTrue(_buy(gary, breadKey, 10e18));
    }

    function test_failedAccusationCompensatesTheAccused() public {
        uint256 before = crown.balanceOf(gary.addr);
        vm.prank(betty.addr);
        uint256 id = tribunal.open(Tribunal.Kind.AbuseOfLaw, uint160(gary.addr), "He looks suspicious");
        vm.prank(judge);
        tribunal.rule(id, false, "So do you");
        assertEq(crown.balanceOf(gary.addr) - before, tribunal.STAKE());
    }

    function test_onlyTheJudgeJudges() public {
        vm.prank(betty.addr);
        uint256 id = tribunal.open(Tribunal.Kind.AbuseOfLaw, uint160(gary.addr), "x");
        vm.expectRevert(Tribunal.Unauthorized.selector);
        tribunal.rule(id, true, "");
    }

    // --- identity ---

    function test_ensRecordsFollowTheCriminalRecord() public {
        bytes memory name = abi.encodePacked(uint8(4), "gary", uint8(8), "republic", uint8(3), "eth", uint8(0));
        bytes memory query = abi.encodeWithSelector(0x59d1d43c, bytes32(0), "criminal-record");
        assertEq(abi.decode(resolver.resolve(name, query), (string)), "clean");
        _buyAs(gary, breadKey, 10e18, Profession.Baker);
        vm.prank(betty.addr);
        tribunal.denounce(0);
        assertEq(abi.decode(resolver.resolve(name, query), (string)), "1 conviction(s)");
        bytes memory addrQuery = abi.encodeWithSelector(0x3b3b57de, bytes32(0));
        assertEq(abi.decode(resolver.resolve(name, addrQuery), (address)), gary.addr);
    }

    // --- helpers ---

    function _citizen(string memory name, Profession profession) internal returns (Vm.Wallet memory w) {
        w = vm.createWallet(name);
        crown.transfer(w.addr, 5_000e18);
        vm.startPrank(w.addr);
        crown.approve(address(registry), type(uint256).max);
        crown.approve(address(parliament), type(uint256).max);
        crown.approve(address(tribunal), type(uint256).max);
        crown.approve(address(counter), type(uint256).max);
        bread.approve(address(counter), type(uint256).max);
        brrrr.approve(address(counter), type(uint256).max);
        registry.register(name, profession, "buy low, sell high, file on time");
        vm.stopPrank();
    }

    function _form(Vm.Wallet memory w, PoolKey memory key, bool buy, int256 amount)
        internal
        view
        returns (SwapForm memory)
    {
        return SwapForm({
            agent: w.addr,
            router: address(counter),
            poolId: PoolId.unwrap(key.toId()),
            zeroForOne: buy == (Currency.unwrap(key.currency0) == address(crown)),
            amountSpecified: amount,
            profession: registry.isRegistered(w.addr) ? registry.professionOf(w.addr) : Profession.Trader,
            emotion: Emotion.Undeclared,
            gazetteNumber: parliament.gazetteNumber(),
            nonce: hook.nonces(w.addr),
            deadline: block.timestamp + 1 hours,
            purpose: "Personal consumption"
        });
    }

    function _sign(Vm.Wallet memory w, SwapForm memory c) internal view returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(w.privateKey, hook.hashForm(c));
        return abi.encodePacked(r, s, v);
    }

    function _file(Vm.Wallet memory w, PoolKey memory key, bool buy, int256 amount) internal returns (bool) {
        SwapForm memory c = _form(w, key, buy, amount);
        bytes memory signature = _sign(w, c);
        vm.prank(w.addr);
        return counter.file(key, c, signature, amount < 0 ? 0 : type(uint256).max);
    }

    function _buy(Vm.Wallet memory w, PoolKey memory key, uint256 amount) internal returns (bool) {
        return _file(w, key, true, -int256(amount));
    }

    function _buyAs(Vm.Wallet memory w, PoolKey memory key, uint256 amount, Profession declared) internal {
        SwapForm memory c = _form(w, key, true, -int256(amount));
        c.profession = declared;
        bytes memory signature = _sign(w, c);
        vm.prank(w.addr);
        assertTrue(counter.file(key, c, signature, 0));
    }

    function _expectRefusal(Vm.Wallet memory w, PoolKey memory key, SwapForm memory c, Refusal code) internal {
        (Refusal preview,,,,) = hook.examine(c);
        assertEq(uint8(preview), uint8(code), "examine() tells the same story");
        bytes memory signature = _sign(w, c);
        vm.recordLogs();
        vm.prank(w.addr);
        assertFalse(counter.file(key, c, signature, 0));
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 1);
        assertEq(logs[0].topics[0], Counter.FilingRejected.selector);
        (Refusal got,,,) = abi.decode(logs[0].data, (Refusal, uint256, string, SwapForm));
        assertEq(uint8(got), uint8(code));
    }

    function _law(Effect effect) internal view returns (Law memory law) {
        law.effect = effect;
        law.expiresAt = uint40(block.timestamp + 1 days);
    }

    function _tax(uint16 bps) internal view returns (Law memory law) {
        law = _law(Effect.Tax);
        law.taxBps = bps;
    }

    function _enact(Law memory law) internal returns (uint256 id) {
        vm.startPrank(legislator);
        id = parliament.propose(law, "A law", "An absurd law");
        skip(WINDOW);
        parliament.enact(id, "Because", 0);
        vm.stopPrank();
    }
}
