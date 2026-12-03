// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @notice Occupations known to the State. The value is also the bit index used in law exemptions.
enum Profession {
    Undeclared,
    Trader,
    Baker,
    Lobbyist,
    Litigant,
    Philosopher
}

enum Emotion {
    Undeclared,
    Serene,
    Anxious,
    Greedy,
    Remorseful,
    Patriotic
}

enum Side {
    Any,
    Buy,
    Sell
}

enum TickerRule {
    Any,
    HasVowel,
    NoVowel
}

enum Effect {
    Prohibit,
    Tax,
    RequireEmotion
}

/// @notice A law the hook can execute. The conditions are cumulative: the effect applies when all of them match.
/// @dev The legislator (an LLM) can only fill this struct. It never writes code.
struct Law {
    Effect effect;
    /// Tax rate, only for Effect.Tax
    uint16 taxBps;
    /// Bit 0 is Sunday, bit 6 is Saturday. Zero means every day.
    uint8 dayMask;
    /// UTC hours, [fromHour, toHour). Equal values mean the whole day. The range may cross midnight.
    uint8 fromHour;
    uint8 toHour;
    Side side;
    TickerRule ticker;
    /// Only swaps the counter values below the agent's average purchase price
    bool atLossOnly;
    /// Compare `minNotional` with the agent's volume of the day, so that splitting an order does not help
    bool cumulative;
    /// Bitmask of `1 << Profession`
    uint16 exemptProfessions;
    /// The law applies strictly above this amount of CROWN
    uint128 minNotional;
    uint40 expiresAt;
}

/// @notice The form every swap needs. The agent signs it as EIP-712 typed data.
/// @dev Form 712-B, naturally. Forms 712 and 712-A were lost.
struct SwapForm {
    address agent;
    /// The contract that will call the PoolManager. Binds the form to one router.
    address router;
    bytes32 poolId;
    bool zeroForOne;
    int256 amountSpecified;
    /// Declared on the honour system. Lying here is an offence, see Tribunal.
    Profession profession;
    Emotion emotion;
    /// The latest Official Gazette issue the agent has read
    uint64 gazetteNumber;
    uint256 nonce;
    uint256 deadline;
    string purpose;
}

enum Refusal {
    None,
    NotRegistered,
    MissingDocument,
    InvalidSignature,
    FormMismatch,
    FormExpired,
    GazetteOutdated,
    LicenceSuspended,
    Prohibited,
    EmotionUndeclared
}

/// @notice The only error the administration knows
error SwapRefused(Refusal code, uint256 lawId, string reason);

interface ICivilRegistry {
    function isRegistered(address agent) external view returns (bool);
    function professionOf(address agent) external view returns (Profession);
    function isSuspended(address agent) external view returns (bool);
}

interface IParliament {
    function gazetteNumber() external view returns (uint64);
    function activeLaws() external view returns (uint256[] memory ids, Law[] memory laws);
}
