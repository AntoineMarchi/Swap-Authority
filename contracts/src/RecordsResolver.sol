// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {CivilRegistry} from "./CivilRegistry.sol";
import {Profession} from "./Types.sol";

/// @title RecordsResolver
/// @notice ENSIP-10 wildcard resolver: `gary.<parent>.eth` reads straight from the CivilRegistry.
/// @dev Nothing is copied into ENS. The criminal record an integrator reads through ENS is the one
///      the hook enforces, in the same block.
contract RecordsResolver {
    CivilRegistry public immutable registry;

    error UnsupportedRecord(bytes4 selector);

    constructor(CivilRegistry registry_) {
        registry = registry_;
    }

    function supportsInterface(bytes4 id) external pure returns (bool) {
        return id == 0x9061b923 || id == 0x01ffc9a7; // IExtendedResolver, ERC-165
    }

    /// @param name DNS-encoded name. The first label is the agent.
    function resolve(bytes calldata name, bytes calldata data) external view returns (bytes memory) {
        uint256 length = uint8(name[0]);
        address agent = registry.agentByLabel(keccak256(name[1:1 + length]));
        bytes4 selector = bytes4(data[:4]);

        if (selector == 0x3b3b57de) return abi.encode(agent); // addr(bytes32)
        if (selector == 0xf1cb7e06) {
            // addr(bytes32,uint256): same address on Ethereum only
            (, uint256 coinType) = abi.decode(data[4:], (bytes32, uint256));
            return abi.encode(coinType == 60 && agent != address(0) ? abi.encodePacked(agent) : bytes(""));
        }
        if (selector == 0x59d1d43c) {
            (, string memory key) = abi.decode(data[4:], (bytes32, string)); // text(bytes32,string)
            return abi.encode(_text(agent, key));
        }
        revert UnsupportedRecord(selector);
    }

    function _text(address agent, string memory key) private view returns (string memory) {
        if (!registry.isRegistered(agent)) return "";
        CivilRegistry.Agent memory a = registry.getAgent(agent);
        bytes32 k = keccak256(bytes(key));
        if (k == keccak256("citizen-number")) return Strings.toString(a.number);
        if (k == keccak256("strategy") || k == keccak256("description")) return a.strategy;
        if (k == keccak256("profession")) return _profession(a.profession);
        if (k == keccak256("criminal-record")) {
            uint256 count = registry.convictionCount(agent);
            return count == 0 ? "clean" : string.concat(Strings.toString(count), " conviction(s)");
        }
        if (k == keccak256("suspended-until")) return Strings.toString(a.suspendedUntil);
        return "";
    }

    function _profession(Profession p) private pure returns (string memory) {
        if (p == Profession.Trader) return "trader";
        if (p == Profession.Baker) return "baker";
        if (p == Profession.Lobbyist) return "lobbyist";
        if (p == Profession.Litigant) return "litigant";
        return "philosopher";
    }
}
