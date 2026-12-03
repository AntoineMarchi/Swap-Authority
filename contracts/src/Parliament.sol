// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Law, ICivilRegistry, IParliament} from "./Types.sol";
import {Constitution} from "./Constitution.sol";

/// @title Parliament
/// @notice Bills, public lobbying, laws in force and the Official Gazette counter.
/// @dev The legislator is an AI agent. It proposes a bill, agents lobby with money in the open,
///      then it enacts or withdraws. Each decision is stored next to the money on both sides.
contract Parliament is IParliament {
    using SafeERC20 for IERC20;

    enum Status {
        None,
        Proposed,
        Enacted,
        Withdrawn,
        Repealed,
        Annulled
    }

    struct Bill {
        Law law;
        Status status;
        uint40 proposedAt;
        uint128 moneyFor;
        uint128 moneyAgainst;
        string title;
        string text;
    }

    IERC20 public immutable franc;
    ICivilRegistry public immutable registry;
    address public immutable treasury;
    address public immutable legislator;
    uint256 public immutable lobbyingWindow;
    address private immutable _deployer;
    address public tribunal;

    /// @notice Issue number of the latest Official Gazette. Every CERFA must quote it.
    uint64 public gazetteNumber;

    Bill[] private _bills;
    uint256[] private _active;

    event BillProposed(uint256 indexed billId, string title, string text, Law law);
    event Lobbied(uint256 indexed billId, address indexed agent, bool support, uint256 amount, string argument);
    event BillDecided(
        uint256 indexed billId, bool enacted, uint256 moneyFor, uint256 moneyAgainst, string justification
    );
    /// @param hcsSequence Sequence number of the same text on Hedera Consensus Service, 0 if not published there
    event GazettePublished(
        uint64 indexed number, uint256 indexed billId, Status status, string title, string text, uint64 hcsSequence
    );

    error Unauthorized();
    error WrongStatus();
    error LobbyingStillOpen();
    error TooManyLaws();
    error NotRegistered();

    constructor(
        IERC20 franc_,
        ICivilRegistry registry_,
        address treasury_,
        address legislator_,
        uint256 lobbyingWindow_
    ) {
        franc = franc_;
        registry = registry_;
        treasury = treasury_;
        legislator = legislator_;
        lobbyingWindow = lobbyingWindow_;
        _deployer = msg.sender;
    }

    modifier onlyLegislator() {
        if (msg.sender != legislator) revert Unauthorized();
        _;
    }

    /// @dev One-time wiring
    function setTribunal(address tribunal_) external {
        if (msg.sender != _deployer || tribunal != address(0)) revert Unauthorized();
        tribunal = tribunal_;
    }

    function propose(Law calldata law, string calldata title, string calldata text)
        external
        onlyLegislator
        returns (uint256 billId)
    {
        Constitution.check(law);
        billId = _bills.length;
        _bills.push(Bill(law, Status.Proposed, uint40(block.timestamp), 0, 0, title, text));
        emit BillProposed(billId, title, text, law);
    }

    /// @notice Pay to be heard. The money goes to the Treasury whatever the outcome.
    function lobby(uint256 billId, bool support, uint128 amount, string calldata argument) external {
        if (!registry.isRegistered(msg.sender)) revert NotRegistered();
        Bill storage bill = _bills[billId];
        if (bill.status != Status.Proposed) revert WrongStatus();
        if (support) bill.moneyFor += amount;
        else bill.moneyAgainst += amount;
        franc.safeTransferFrom(msg.sender, treasury, amount);
        emit Lobbied(billId, msg.sender, support, amount, argument);
    }

    function enact(uint256 billId, string calldata justification, uint64 hcsSequence) external onlyLegislator {
        Bill storage bill = _bills[billId];
        if (bill.status != Status.Proposed) revert WrongStatus();
        if (block.timestamp < bill.proposedAt + lobbyingWindow) revert LobbyingStillOpen();
        Constitution.check(bill.law);
        _prune();
        if (_active.length == Constitution.MAX_ACTIVE_LAWS) revert TooManyLaws();

        _active.push(billId);
        emit BillDecided(billId, true, bill.moneyFor, bill.moneyAgainst, justification);
        _publish(billId, Status.Enacted, bill.text, hcsSequence);
    }

    function withdraw(uint256 billId, string calldata justification) external onlyLegislator {
        Bill storage bill = _bills[billId];
        if (bill.status != Status.Proposed) revert WrongStatus();
        bill.status = Status.Withdrawn;
        emit BillDecided(billId, false, bill.moneyFor, bill.moneyAgainst, justification);
    }

    function repeal(uint256 lawId, string calldata reason, uint64 hcsSequence) external onlyLegislator {
        _remove(lawId, Status.Repealed, reason, hcsSequence);
    }

    /// @notice The Tribunal strikes a law down
    function annul(uint256 lawId, string calldata reason) external {
        if (msg.sender != tribunal) revert Unauthorized();
        _remove(lawId, Status.Annulled, reason, 0);
    }

    // --- views ---

    function activeLaws() external view returns (uint256[] memory ids, Law[] memory laws) {
        uint256 count;
        for (uint256 i; i < _active.length; ++i) {
            if (_inForce(_active[i])) ++count;
        }
        ids = new uint256[](count);
        laws = new Law[](count);
        uint256 j;
        for (uint256 i; i < _active.length; ++i) {
            uint256 id = _active[i];
            if (!_inForce(id)) continue;
            ids[j] = id;
            laws[j++] = _bills[id].law;
        }
    }

    function getBill(uint256 id) external view returns (Bill memory) {
        return _bills[id];
    }

    function billCount() external view returns (uint256) {
        return _bills.length;
    }

    function isInForce(uint256 id) external view returns (bool) {
        return id < _bills.length && _bills[id].status == Status.Enacted && _inForce(id);
    }

    // --- internals ---

    function _inForce(uint256 id) private view returns (bool) {
        return _bills[id].law.expiresAt > block.timestamp;
    }

    function _publish(uint256 billId, Status status, string memory text, uint64 hcsSequence) private {
        _bills[billId].status = status;
        emit GazettePublished(++gazetteNumber, billId, status, _bills[billId].title, text, hcsSequence);
    }

    function _remove(uint256 lawId, Status status, string calldata reason, uint64 hcsSequence) private {
        if (lawId >= _bills.length || _bills[lawId].status != Status.Enacted) revert WrongStatus();
        for (uint256 i; i < _active.length; ++i) {
            if (_active[i] == lawId) {
                _active[i] = _active[_active.length - 1];
                _active.pop();
                break;
            }
        }
        _publish(lawId, status, reason, hcsSequence);
    }

    function _prune() private {
        uint256 i;
        while (i < _active.length) {
            if (_inForce(_active[i])) {
                ++i;
            } else {
                _active[i] = _active[_active.length - 1];
                _active.pop();
            }
        }
    }
}
