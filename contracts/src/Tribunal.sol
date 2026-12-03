// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {AdministrationHook} from "./AdministrationHook.sol";
import {CivilRegistry} from "./CivilRegistry.sol";
import {Parliament} from "./Parliament.sol";
import {Treasury} from "./Treasury.sol";

/// @title Tribunal
/// @notice Denunciations, appeals and challenges against laws.
/// @dev Code decides what code can prove: a false declaration is a comparison between two onchain values.
///      The judge, an AI agent, only rules on what needs judgement.
contract Tribunal {
    using SafeERC20 for IERC20;

    enum Kind {
        AbuseOfLaw, // subject: the accused agent
        Appeal, // subject: a conviction
        LawChallenge // subject: a law
    }

    enum Status {
        Pending,
        Upheld,
        Dismissed
    }

    struct Case {
        Kind kind;
        Status status;
        address plaintiff;
        uint256 subject;
        string argument;
        string opinion;
    }

    uint128 public constant STAKE = 10e18;
    uint128 public constant FINE = 30e18;
    uint128 public constant REWARD = 15e18;
    uint40 public constant SUSPENSION = 10 minutes;

    IERC20 public immutable franc;
    AdministrationHook public immutable hook;
    CivilRegistry public immutable registry;
    Parliament public immutable parliament;
    Treasury public immutable treasury;
    address public immutable judge;

    Case[] private _cases;
    mapping(uint256 filingId => bool) public prosecuted;

    event Denounced(uint256 indexed filingId, address indexed accused, address indexed informant, uint256 convictionId);
    event CaseOpened(uint256 indexed caseId, Kind kind, address indexed plaintiff, uint256 subject, string argument);
    event CaseRuled(uint256 indexed caseId, Kind kind, bool upheld, string opinion);

    error Unauthorized();
    error DeclarationWasTrue();
    error AlreadyProsecuted();
    error NotAdmissible();
    error AlreadyRuled();

    constructor(
        IERC20 franc_,
        AdministrationHook hook_,
        CivilRegistry registry_,
        Parliament parliament_,
        Treasury treasury_,
        address judge_
    ) {
        franc = franc_;
        hook = hook_;
        registry = registry_;
        parliament = parliament_;
        treasury = treasury_;
        judge = judge_;
    }

    /// @notice Report a false declaration of profession. Proven onchain, so the conviction is immediate.
    function denounce(uint256 filingId) external returns (uint256 convictionId) {
        if (prosecuted[filingId]) revert AlreadyProsecuted();
        AdministrationHook.Filing memory filing = hook.getFiling(filingId);
        if (filing.agent == msg.sender) revert NotAdmissible();
        if (filing.declaredProfession == registry.professionOf(filing.agent)) revert DeclarationWasTrue();
        prosecuted[filingId] = true;
        (convictionId,) = registry.convict(
            filing.agent, unicode"Faux et usage de faux (CERFA 712*01)", FINE, SUSPENSION, msg.sender, REWARD
        );
        emit Denounced(filingId, filing.agent, msg.sender, convictionId);
    }

    /// @notice Open a case that needs a judge. The stake comes back if the plaintiff wins.
    function open(Kind kind, uint256 subject, string calldata argument) external returns (uint256 caseId) {
        if (!registry.isRegistered(msg.sender)) revert NotAdmissible();
        if (kind == Kind.AbuseOfLaw) {
            if (subject > type(uint160).max || !registry.isRegistered(address(uint160(subject)))) {
                revert NotAdmissible();
            }
            if (address(uint160(subject)) == msg.sender) revert NotAdmissible();
        } else if (kind == Kind.Appeal) {
            CivilRegistry.Conviction memory c = registry.getConviction(subject);
            if (c.agent != msg.sender || c.overturned) revert NotAdmissible();
        } else if (!parliament.isInForce(subject)) {
            revert NotAdmissible();
        }
        caseId = _cases.length;
        _cases.push(Case(kind, Status.Pending, msg.sender, subject, argument, ""));
        franc.safeTransferFrom(msg.sender, address(this), STAKE);
        emit CaseOpened(caseId, kind, msg.sender, subject, argument);
    }

    function rule(uint256 caseId, bool upheld, string calldata opinion) external {
        if (msg.sender != judge) revert Unauthorized();
        Case storage c = _cases[caseId];
        if (c.status != Status.Pending) revert AlreadyRuled();
        c.status = upheld ? Status.Upheld : Status.Dismissed;
        c.opinion = opinion;

        if (!upheld) {
            // A failed accusation compensates the accused. Other lost stakes go to the Treasury.
            address to = c.kind == Kind.AbuseOfLaw ? address(uint160(c.subject)) : address(treasury);
            franc.safeTransfer(to, STAKE);
        } else {
            franc.safeTransfer(c.plaintiff, STAKE);
            if (c.kind == Kind.AbuseOfLaw) {
                registry.convict(address(uint160(c.subject)), "Abus de droit", FINE, SUSPENSION, c.plaintiff, REWARD);
            } else if (c.kind == Kind.Appeal) {
                // Two appeals may be pending on the same conviction
                if (!registry.getConviction(c.subject).overturned) {
                    (address agent, uint128 fine) = registry.overturn(c.subject);
                    treasury.refund(agent, fine);
                }
            } else if (parliament.isInForce(c.subject)) {
                parliament.annul(c.subject, opinion);
            }
        }
        emit CaseRuled(caseId, c.kind, upheld, opinion);
    }

    function getCase(uint256 id) external view returns (Case memory) {
        return _cases[id];
    }

    function caseCount() external view returns (uint256) {
        return _cases.length;
    }
}
