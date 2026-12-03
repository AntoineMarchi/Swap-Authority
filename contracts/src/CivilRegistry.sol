// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {Profession, ICivilRegistry} from "./Types.sol";

/// @title CivilRegistry
/// @notice Identity, occupation, bond and criminal record of every agent.
contract CivilRegistry is ICivilRegistry {
    using SafeERC20 for IERC20;

    struct Agent {
        string name;
        string strategy;
        uint64 siret;
        Profession profession;
        uint40 registeredAt;
        uint40 suspendedUntil;
        uint128 bond;
    }

    struct Conviction {
        address agent;
        uint40 date;
        uint40 suspension;
        bool overturned;
        uint128 fine;
        string offence;
    }

    uint256 public constant BOND = 100e18;

    IERC20 public immutable franc;
    address public immutable treasury;
    address private immutable _deployer;
    address public tribunal;

    mapping(address => Agent) private _agents;
    mapping(bytes32 labelHash => address) public agentByLabel;
    address[] private _everyone;
    Conviction[] private _convictions;
    mapping(address => uint256[]) private _record;

    event Registered(address indexed agent, string name, uint64 siret, Profession profession, string strategy);
    event Convicted(
        uint256 indexed convictionId, address indexed agent, string offence, uint256 fine, uint40 suspendedUntil
    );
    event Overturned(uint256 indexed convictionId, address indexed agent);

    error Unauthorized();
    error AlreadyRegistered();
    error NameTaken();
    error InvalidName();
    error InvalidProfession();

    constructor(IERC20 franc_, address treasury_) {
        franc = franc_;
        treasury = treasury_;
        _deployer = msg.sender;
    }

    modifier onlyTribunal() {
        if (msg.sender != tribunal) revert Unauthorized();
        _;
    }

    /// @dev One-time wiring
    function setTribunal(address tribunal_) external {
        if (msg.sender != _deployer || tribunal != address(0)) revert Unauthorized();
        tribunal = tribunal_;
    }

    /// @notice Register the caller. The bond is what fines are taken from.
    function register(string calldata name, Profession profession, string calldata strategy) external {
        if (_agents[msg.sender].registeredAt != 0) revert AlreadyRegistered();
        if (profession == Profession.Undeclared) revert InvalidProfession();
        _checkName(bytes(name));
        bytes32 label = keccak256(bytes(name));
        if (agentByLabel[label] != address(0)) revert NameTaken();

        uint64 siret = _fictitiousSiret(msg.sender);
        agentByLabel[label] = msg.sender;
        _everyone.push(msg.sender);
        _agents[msg.sender] = Agent({
            name: name,
            strategy: strategy,
            siret: siret,
            profession: profession,
            registeredAt: uint40(block.timestamp),
            suspendedUntil: 0,
            bond: uint128(BOND)
        });
        franc.safeTransferFrom(msg.sender, address(this), BOND);
        emit Registered(msg.sender, name, siret, profession, strategy);
    }

    /// @notice Convict an agent: the fine is capped by what is left of the bond.
    /// @return id The conviction number
    /// @return paid What was really collected, `reward` included
    function convict(
        address agent,
        string calldata offence,
        uint128 fine,
        uint40 suspension,
        address informant,
        uint128 reward
    ) external onlyTribunal returns (uint256 id, uint128 paid) {
        Agent storage a = _agents[agent];
        paid = uint128(Math.min(fine, a.bond));
        reward = uint128(Math.min(reward, paid));
        a.bond -= paid;

        uint40 from = uint40(Math.max(block.timestamp, a.suspendedUntil));
        a.suspendedUntil = from + suspension;

        id = _convictions.length;
        _convictions.push(Conviction(agent, uint40(block.timestamp), suspension, false, paid, offence));
        _record[agent].push(id);
        emit Convicted(id, agent, offence, paid, a.suspendedUntil);

        if (reward > 0) franc.safeTransfer(informant, reward);
        if (paid > reward) franc.safeTransfer(treasury, paid - reward);
    }

    /// @notice Strike a conviction from the record. The Tribunal refunds the fine from the Treasury.
    /// @dev The whole suspension is given back, so time already served counts against any other one.
    function overturn(uint256 id) external onlyTribunal returns (address agent, uint128 fine) {
        Conviction storage c = _convictions[id];
        c.overturned = true;
        (agent, fine) = (c.agent, c.fine);
        _agents[agent].suspendedUntil -= c.suspension;
        emit Overturned(id, agent);
    }

    // --- views ---

    function isRegistered(address agent) external view returns (bool) {
        return _agents[agent].registeredAt != 0;
    }

    function professionOf(address agent) external view returns (Profession) {
        return _agents[agent].profession;
    }

    function isSuspended(address agent) external view returns (bool) {
        return _agents[agent].suspendedUntil > block.timestamp;
    }

    function getAgent(address agent) external view returns (Agent memory) {
        return _agents[agent];
    }

    function everyone() external view returns (address[] memory) {
        return _everyone;
    }

    function getConviction(uint256 id) external view returns (Conviction memory) {
        return _convictions[id];
    }

    /// @notice Number of convictions that still stand
    function convictionCount(address agent) external view returns (uint256 count) {
        uint256[] storage ids = _record[agent];
        for (uint256 i; i < ids.length; ++i) {
            if (!_convictions[ids[i]].overturned) ++count;
        }
    }

    // --- internals ---

    /// @dev Lowercase ASCII, digits and hyphens, so the name is also a valid ENS label
    function _checkName(bytes calldata name) private pure {
        if (name.length < 3 || name.length > 24 || name[0] == "-" || name[name.length - 1] == "-") {
            revert InvalidName();
        }
        for (uint256 i; i < name.length; ++i) {
            bytes1 c = name[i];
            if (!((c >= "a" && c <= "z") || (c >= "0" && c <= "9") || c == "-")) revert InvalidName();
        }
    }

    /// @dev A SIRET has 14 digits and passes the Luhn check. Ours has 14 digits and always fails it,
    ///      so it can never be the number of a real company.
    function _fictitiousSiret(address agent) private pure returns (uint64) {
        uint256 body = 1e12 + uint256(keccak256(abi.encode(agent))) % 9e12; // 13 digits
        uint256 sum;
        uint256 rest = body;
        for (uint256 i; i < 13; ++i) {
            uint256 digit = rest % 10;
            rest /= 10;
            if (i % 2 == 0) {
                digit *= 2;
                if (digit > 9) digit -= 9;
            }
            sum += digit;
        }
        uint256 valid = (10 - (sum % 10)) % 10;
        return uint64(body * 10 + (valid + 1) % 10);
    }
}
