// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Law, Effect} from "./Types.sol";

/// @title Constitution
/// @notice Limits that no law can cross, whatever the legislator was told, prompted or paid.
library Constitution {
    /// Article 1. The taxes on one swap never exceed 10% in total.
    uint256 internal constant MAX_TOTAL_TAX_BPS = 1_000;
    /// Article 2. Every law expires.
    uint256 internal constant MAX_LAW_DURATION = 3 days;
    /// Article 3. The number of laws in force is bounded, so the cost of a swap is too.
    uint256 internal constant MAX_ACTIVE_LAWS = 8;
    /// Article 4. Right of exit: selling up to this amount of CROWN can be taxed, never prohibited.
    uint256 internal constant PROTECTED_EXIT = 50e18;

    error Unconstitutional(string article);

    function check(Law memory law) internal view {
        if (law.effect == Effect.Tax) {
            if (law.taxBps == 0 || law.taxBps > MAX_TOTAL_TAX_BPS) revert Unconstitutional("Article 1: tax cap");
        } else if (law.taxBps != 0) {
            revert Unconstitutional("Article 1: only a tax law sets a rate");
        }
        if (law.expiresAt <= block.timestamp || law.expiresAt > block.timestamp + MAX_LAW_DURATION) {
            revert Unconstitutional("Article 2: every law expires");
        }
        if (law.fromHour > 23 || law.toHour > 23 || law.dayMask > 127) {
            revert Unconstitutional("The calendar is not negotiable");
        }
    }
}
