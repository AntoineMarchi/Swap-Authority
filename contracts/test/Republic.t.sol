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

contract RepublicTest is Test, Republic {
    address legislator = makeAddr("legislator");
    address judge = makeAddr("judge");
    Vm.Wallet gerard;
    Vm.Wallet colette;

    Commodity baguette;
    Commodity brrrr;
    PoolKey baguetteKey;
    PoolKey brrrrKey;

    uint256 constant WINDOW = 60;
    // Thursday 3 December 2026, 14:00 UTC
    uint256 constant THURSDAY_2PM = 1_796_306_400;

    function setUp() public {
        vm.warp(THURSDAY_2PM);
        manager = new PoolManager(address(this));
        liquidityRouter = new PoolModifyLiquidityTest(manager);
        _found(address(this), address(this), legislator, judge, WINDOW);
        (baguette, baguetteKey) = _openMarket("Baguette", "BAGUETTE", address(this), Q96, 100_000e18);
        (brrrr, brrrrKey) = _openMarket("Printer", "BRRRR", address(this), Q96, 100_000e18);
        gerard = _citizen("gerard", Profession.Trader);
        colette = _citizen("colette", Profession.Baker);
    }

    // --- forms ---

    function test_acceptsACompleteForm() public {
        assertTrue(_buy(gerard, baguetteKey, 100e18));
        assertGt(baguette.balanceOf(gerard.addr), 99e18);
        AdministrationHook.Filing memory f = hook.getFiling(0);
        assertEq(f.agent, gerard.addr);
        assertEq(f.notional, 100e18);
    }

    function test_refusesWithoutForm() public {
        PoolSwapTest router = new PoolSwapTest(manager);
        vm.expectRevert();
        router.swap(
            baguetteKey,
            SwapParams(true, -1e18, TickMath.MIN_SQRT_PRICE + 1),
            PoolSwapTest.TestSettings(false, false),
            ""
        );
    }

    /// The signature identifies the agent, so a router we did not write works as well
    function test_worksThroughAThirdPartyRouter() public {
        PoolSwapTest router = new PoolSwapTest(manager);
        Cerfa memory c = _form(gerard, baguetteKey, true, -100e18);
        c.router = address(router);
        vm.startPrank(gerard.addr);
        franc.approve(address(router), type(uint256).max);
        router.swap(
            baguetteKey,
            SwapParams(
                c.zeroForOne,
                c.amountSpecified,
                c.zeroForOne ? TickMath.MIN_SQRT_PRICE + 1 : TickMath.MAX_SQRT_PRICE - 1
            ),
            PoolSwapTest.TestSettings(false, false),
            abi.encode(c, _sign(gerard, c))
        );
        vm.stopPrank();
        assertEq(hook.getFiling(0).agent, gerard.addr);
    }

    function test_refusesMissingDocuments() public {
        Cerfa memory c = _form(gerard, baguetteKey, true, -10e18);
        c.purpose = "";
        _expectRefusal(gerard, baguetteKey, c, Refusal.MissingDocument);
        c = _form(gerard, baguetteKey, true, -10e18);
        c.profession = Profession.Undeclared;
        _expectRefusal(gerard, baguetteKey, c, Refusal.MissingDocument);
    }

    function test_refusesAnotherAgentsSignature() public {
        Cerfa memory c = _form(gerard, baguetteKey, true, -10e18);
        bytes memory signature = _sign(colette, c);
        vm.prank(gerard.addr);
        assertFalse(counter.file(baguetteKey, c, signature, 0));
    }

    function test_refusesAReusedForm() public {
        Cerfa memory c = _form(gerard, baguetteKey, true, -10e18);
        bytes memory signature = _sign(gerard, c);
        vm.startPrank(gerard.addr);
        assertTrue(counter.file(baguetteKey, c, signature, 0));
        assertFalse(counter.file(baguetteKey, c, signature, 0));
        vm.stopPrank();
    }

    function test_refusesAnOutdatedGazette() public {
        Cerfa memory c = _form(gerard, baguetteKey, true, -10e18);
        _enact(_tax(300));
        _expectRefusal(gerard, baguetteKey, c, Refusal.GazetteOutdated);
    }

    function test_refusesUnregisteredAgents() public {
        Vm.Wallet memory ghost = vm.createWallet("ghost");
        _expectRefusal(ghost, baguetteKey, _form(ghost, baguetteKey, true, -10e18), Refusal.NotRegistered);
    }

    // --- laws ---

    function test_vowelTaxSparesTheUnpronounceable() public {
        Law memory law = _tax(300);
        law.ticker = TickerRule.HasVowel;
        _enact(law);
        _buy(gerard, baguetteKey, 100e18);
        assertEq(franc.balanceOf(address(treasury)), 3e18);
        _buy(gerard, brrrrKey, 100e18);
        assertEq(franc.balanceOf(address(treasury)), 3e18);
    }

    /// Tax is always collected in FRANC, for the four combinations of direction and exactness
    function test_taxIsInFrancInEveryDirection() public {
        _enact(_tax(1000));
        uint256 before;
        uint256 spent;

        before = franc.balanceOf(gerard.addr);
        _file(gerard, baguetteKey, true, -100e18);
        assertEq(before - franc.balanceOf(gerard.addr), 100e18, "exact-in buy pays what it said");
        assertEq(hook.getFiling(0).tax, 10e18);

        before = franc.balanceOf(gerard.addr);
        _file(gerard, baguetteKey, true, 20e18);
        spent = before - franc.balanceOf(gerard.addr);
        assertApproxEqAbs(hook.getFiling(1).tax * 11, spent, 11, "exact-out buy pays 10% on top");

        before = franc.balanceOf(gerard.addr);
        _file(gerard, baguetteKey, false, -20e18);
        uint256 got = franc.balanceOf(gerard.addr) - before;
        assertApproxEqAbs(hook.getFiling(2).tax * 9, got, 9, "exact-in sell keeps 90%");

        before = franc.balanceOf(gerard.addr);
        _file(gerard, baguetteKey, false, 20e18);
        assertEq(franc.balanceOf(gerard.addr) - before, 20e18, "exact-out sell receives what it asked");
        assertEq(hook.getFiling(3).tax, 2e18);
    }

    function test_sundayBanSparesBakers() public {
        Law memory law = _law(Effect.Prohibit);
        law.dayMask = 1;
        law.expiresAt = uint40(block.timestamp + 3 days);
        law.minNotional = 100e18;
        law.exemptProfessions = uint16(1 << uint8(Profession.Baker));
        _enact(law);
        assertTrue(_buy(gerard, baguetteKey, 101e18), "Thursday");

        vm.warp(THURSDAY_2PM + 3 days - 1 hours);
        _expectRefusal(gerard, baguetteKey, _form(gerard, baguetteKey, true, -101e18), Refusal.Prohibited);
        assertTrue(_buy(gerard, baguetteKey, 100e18), "at the limit");
        assertTrue(_buy(colette, baguetteKey, 101e18), "baker");
    }

    function test_splittingBeatsAPlainCapButNotACumulativeOne() public {
        Law memory law = _law(Effect.Prohibit);
        law.minNotional = 100e18;
        _enact(law);
        assertTrue(_buy(gerard, baguetteKey, 90e18));
        assertTrue(_buy(gerard, baguetteKey, 90e18));

        law.cumulative = true;
        law.minNotional = 200e18;
        _enact(law);
        _expectRefusal(gerard, baguetteKey, _form(gerard, baguetteKey, true, -90e18), Refusal.Prohibited);
    }

    function test_lunchBreakAndNightHours() public {
        Law memory law = _law(Effect.Prohibit);
        (law.fromHour, law.toHour) = (12, 14);
        _enact(law);
        assertTrue(_buy(gerard, baguetteKey, 10e18), "14:00 is open again");
        vm.warp(THURSDAY_2PM + 22 hours + 30 minutes);
        _expectRefusal(gerard, baguetteKey, _form(gerard, baguetteKey, true, -10e18), Refusal.Prohibited);

        law.expiresAt = uint40(block.timestamp + 1 days);
        (law.fromHour, law.toHour) = (22, 6);
        _enact(law);
        vm.warp(THURSDAY_2PM + 1 days + 9 hours);
        _expectRefusal(gerard, baguetteKey, _form(gerard, baguetteKey, true, -10e18), Refusal.Prohibited);
    }

    function test_sellingAtALossRequiresFeelings() public {
        Law memory law = _law(Effect.RequireEmotion);
        law.atLossOnly = true;
        law.side = Side.Sell;
        _enact(law);
        _buy(gerard, baguetteKey, 400e18);

        // Price impact and fees are not a loss at spot, so the price has to really fall
        baguette.transfer(colette.addr, 10_000e18);
        _file(colette, baguetteKey, false, -10_000e18);

        Cerfa memory c = _form(gerard, baguetteKey, false, -10e18);
        _expectRefusal(gerard, baguetteKey, c, Refusal.EmotionUndeclared);
        c.emotion = Emotion.Remorseful;
        bytes memory signature = _sign(gerard, c);
        vm.prank(gerard.addr);
        assertTrue(counter.file(baguetteKey, c, signature, 0));
    }

    function test_lawsExpire() public {
        _enact(_law(Effect.Prohibit));
        _expectRefusal(gerard, baguetteKey, _form(gerard, baguetteKey, true, -10e18), Refusal.Prohibited);
        skip(2 days);
        assertTrue(_buy(gerard, baguetteKey, 10e18));
    }

    // --- constitution ---

    function testFuzz_noLawEscapesTheConstitution(Law memory law, uint96 amount) public {
        amount = uint96(bound(amount, 1e15, Constitution.PROTECTED_EXIT * 99 / 100));
        // Any law the legislator can really enact
        law.taxBps = law.effect == Effect.Tax ? uint16(bound(law.taxBps, 1, 1000)) : 0;
        law.dayMask = uint8(bound(law.dayMask, 0, 127));
        law.fromHour = uint8(bound(law.fromHour, 0, 23));
        law.toHour = uint8(bound(law.toHour, 0, 23));
        law.minNotional = uint128(bound(law.minNotional, 0, 60e18));
        law.expiresAt = uint40(block.timestamp + bound(law.expiresAt, 1 hours, 3 days));
        assertTrue(parliament.isInForce(_enact(law)));
        baguette.transfer(gerard.addr, amount);
        Cerfa memory c = _form(gerard, baguetteKey, false, -int256(uint256(amount)));
        c.emotion = Emotion.Serene;
        bytes memory signature = _sign(gerard, c);
        uint256 before = franc.balanceOf(gerard.addr);
        vm.prank(gerard.addr);
        assertTrue(counter.file(baguetteKey, c, signature, 0), "small sells always go through");
        assertGt(franc.balanceOf(gerard.addr) - before, uint256(amount) * 88 / 100, "tax cap");
    }

    function test_taxesAreCappedInTotal() public {
        for (uint256 i; i < 4; ++i) {
            _enact(_tax(900));
        }
        _buy(gerard, baguetteKey, 100e18);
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
        Cerfa memory c = _form(gerard, baguetteKey, true, -10e18);
        bytes memory signature = _sign(gerard, c);
        vm.prank(gerard.addr);
        uint256 gas = gasleft();
        counter.file(baguetteKey, c, signature, 0);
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
        vm.prank(gerard.addr);
        parliament.lobby(id, false, 50e18, "Think of the vowels");

        vm.prank(legislator);
        vm.expectRevert(Parliament.LobbyingStillOpen.selector);
        parliament.enact(id, "", 0);

        skip(WINDOW);
        vm.prank(legislator);
        parliament.enact(id, "The Republic is not for sale", 0);
        assertEq(parliament.getBill(id).moneyAgainst, 50e18);
        assertEq(franc.balanceOf(address(treasury)), 50e18);
        assertTrue(parliament.isInForce(id));
    }

    // --- justice ---

    function test_falseDeclarationIsProvenOnchain() public {
        _buyAs(gerard, baguetteKey, 10e18, Profession.Baker);
        uint256 before = franc.balanceOf(colette.addr);
        vm.prank(colette.addr);
        tribunal.denounce(0);
        assertEq(franc.balanceOf(colette.addr) - before, tribunal.REWARD());
        assertEq(registry.convictionCount(gerard.addr), 1);
        _expectRefusal(gerard, baguetteKey, _form(gerard, baguetteKey, true, -10e18), Refusal.LicenceSuspended);
        assertTrue(_file(gerard, baguetteKey, false, -5e18), "a convict keeps the right of exit");

        vm.prank(colette.addr);
        vm.expectRevert(Tribunal.AlreadyProsecuted.selector);
        tribunal.denounce(0);
        skip(tribunal.SUSPENSION());
        assertTrue(_buy(gerard, baguetteKey, 10e18));
    }

    function test_honestAgentsCannotBeDenounced() public {
        _buy(gerard, baguetteKey, 10e18);
        vm.prank(colette.addr);
        vm.expectRevert(Tribunal.DeclarationWasTrue.selector);
        tribunal.denounce(0);
    }

    function test_appealRefundsAndClearsTheRecord() public {
        _buyAs(gerard, baguetteKey, 10e18, Profession.Baker);
        vm.prank(colette.addr);
        uint256 conviction = tribunal.denounce(0);
        _enact(_tax(1000));
        _buy(colette, baguetteKey, 500e18); // the Treasury needs money to refund

        uint256 before = franc.balanceOf(gerard.addr);
        vm.prank(gerard.addr);
        uint256 id = tribunal.open(Tribunal.Kind.Appeal, conviction, "I bake at home");
        vm.prank(judge);
        tribunal.rule(id, true, "The croissant was convincing");
        assertEq(franc.balanceOf(gerard.addr) - before, tribunal.FINE());
        assertEq(registry.convictionCount(gerard.addr), 0);
        assertTrue(_buy(gerard, baguetteKey, 10e18));
    }

    function test_judgeCanAnnulALaw() public {
        uint256 law = _enact(_law(Effect.Prohibit));
        vm.prank(colette.addr);
        uint256 id = tribunal.open(Tribunal.Kind.LawChallenge, law, "Disproportionate");
        vm.prank(judge);
        tribunal.rule(id, true, "Manifest error of assessment");
        assertFalse(parliament.isInForce(law));
        assertEq(parliament.gazetteNumber(), 2);
        assertTrue(_buy(gerard, baguetteKey, 10e18));
    }

    function test_failedAccusationCompensatesTheAccused() public {
        uint256 before = franc.balanceOf(gerard.addr);
        vm.prank(colette.addr);
        uint256 id = tribunal.open(Tribunal.Kind.AbuseOfLaw, uint160(gerard.addr), "He looks suspicious");
        vm.prank(judge);
        tribunal.rule(id, false, "So do you");
        assertEq(franc.balanceOf(gerard.addr) - before, tribunal.STAKE());
    }

    function test_onlyTheJudgeJudges() public {
        vm.prank(colette.addr);
        uint256 id = tribunal.open(Tribunal.Kind.AbuseOfLaw, uint160(gerard.addr), "x");
        vm.expectRevert(Tribunal.Unauthorized.selector);
        tribunal.rule(id, true, "");
    }

    // --- identity ---

    function test_siretIsNeverReal() public {
        for (uint256 i = 1; i < 50; ++i) {
            Vm.Wallet memory w = _citizen(string.concat("agent", vm.toString(i)), Profession.Trader);
            uint256 siret = registry.getAgent(w.addr).siret;
            assertEq(bytes(vm.toString(siret)).length, 14);
            uint256 sum;
            for (uint256 p; p < 14; ++p) {
                uint256 d = siret % 10;
                siret /= 10;
                if (p % 2 == 1) d = d * 2 > 9 ? d * 2 - 9 : d * 2;
                sum += d;
            }
            assertTrue(sum % 10 != 0, "Luhn must fail");
        }
    }

    function test_ensRecordsFollowTheCriminalRecord() public {
        bytes memory name = abi.encodePacked(uint8(6), "gerard", uint8(8), "republic", uint8(3), "eth", uint8(0));
        bytes memory query = abi.encodeWithSelector(0x59d1d43c, bytes32(0), "casier");
        assertEq(abi.decode(resolver.resolve(name, query), (string)), unicode"néant");
        _buyAs(gerard, baguetteKey, 10e18, Profession.Baker);
        vm.prank(colette.addr);
        tribunal.denounce(0);
        assertEq(abi.decode(resolver.resolve(name, query), (string)), "1 condamnation(s)");
        bytes memory addrQuery = abi.encodeWithSelector(0x3b3b57de, bytes32(0));
        assertEq(abi.decode(resolver.resolve(name, addrQuery), (address)), gerard.addr);
    }

    // --- helpers ---

    function _citizen(string memory name, Profession profession) internal returns (Vm.Wallet memory w) {
        w = vm.createWallet(name);
        franc.transfer(w.addr, 5_000e18);
        vm.startPrank(w.addr);
        franc.approve(address(registry), type(uint256).max);
        franc.approve(address(parliament), type(uint256).max);
        franc.approve(address(tribunal), type(uint256).max);
        franc.approve(address(counter), type(uint256).max);
        baguette.approve(address(counter), type(uint256).max);
        brrrr.approve(address(counter), type(uint256).max);
        registry.register(name, profession, "buy low, sell high, file on time");
        vm.stopPrank();
    }

    function _form(Vm.Wallet memory w, PoolKey memory key, bool buy, int256 amount)
        internal
        view
        returns (Cerfa memory)
    {
        return Cerfa({
            agent: w.addr,
            router: address(counter),
            poolId: PoolId.unwrap(key.toId()),
            zeroForOne: buy == (Currency.unwrap(key.currency0) == address(franc)),
            amountSpecified: amount,
            profession: registry.isRegistered(w.addr) ? registry.professionOf(w.addr) : Profession.Trader,
            emotion: Emotion.Undeclared,
            gazetteNumber: parliament.gazetteNumber(),
            nonce: hook.nonces(w.addr),
            deadline: block.timestamp + 1 hours,
            purpose: "Personal consumption"
        });
    }

    function _sign(Vm.Wallet memory w, Cerfa memory c) internal view returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(w.privateKey, hook.hashCerfa(c));
        return abi.encodePacked(r, s, v);
    }

    function _file(Vm.Wallet memory w, PoolKey memory key, bool buy, int256 amount) internal returns (bool) {
        Cerfa memory c = _form(w, key, buy, amount);
        bytes memory signature = _sign(w, c);
        vm.prank(w.addr);
        return counter.file(key, c, signature, amount < 0 ? 0 : type(uint256).max);
    }

    function _buy(Vm.Wallet memory w, PoolKey memory key, uint256 amount) internal returns (bool) {
        return _file(w, key, true, -int256(amount));
    }

    function _buyAs(Vm.Wallet memory w, PoolKey memory key, uint256 amount, Profession declared) internal {
        Cerfa memory c = _form(w, key, true, -int256(amount));
        c.profession = declared;
        bytes memory signature = _sign(w, c);
        vm.prank(w.addr);
        assertTrue(counter.file(key, c, signature, 0));
    }

    function _expectRefusal(Vm.Wallet memory w, PoolKey memory key, Cerfa memory c, Refusal code) internal {
        (Refusal preview,,,,) = hook.examine(c);
        assertEq(uint8(preview), uint8(code), "examine() tells the same story");
        bytes memory signature = _sign(w, c);
        vm.recordLogs();
        vm.prank(w.addr);
        assertFalse(counter.file(key, c, signature, 0));
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 1);
        assertEq(logs[0].topics[0], Counter.FilingRejected.selector);
        (Refusal got,,,) = abi.decode(logs[0].data, (Refusal, uint256, string, Cerfa));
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
