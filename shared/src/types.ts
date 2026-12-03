import type { Address, ContractFunctionReturnType, Hex } from "viem";
import type { hookAbi, parliamentAbi, registryAbi, tribunalAbi } from "./abi.ts";

// The order of every list matches the Solidity enum of the same name.
export const PROFESSIONS = ["Undeclared", "Trader", "Baker", "Lobbyist", "Litigant", "Philosopher"] as const;
export const EMOTIONS = ["Undeclared", "Serene", "Anxious", "Greedy", "Remorseful", "Patriotic"] as const;
export const SIDES = ["Any", "Buy", "Sell"] as const;
export const TICKER_RULES = ["Any", "HasVowel", "NoVowel"] as const;
export const EFFECTS = ["Prohibit", "Tax", "RequireEmotion"] as const;
export const BILL_STATUS = ["None", "Proposed", "Enacted", "Withdrawn", "Repealed", "Annulled"] as const;
export const CASE_KINDS = ["AbuseOfLaw", "Appeal", "LawChallenge"] as const;
export const CASE_STATUS = ["Pending", "Upheld", "Dismissed"] as const;

/** Refusal codes, in English. The contract returns the French original. */
export const REFUSALS = [
  "Accepted",
  "Agent unknown to the civil registry",
  "Missing supporting document",
  "Invalid signature",
  "Form does not match the operation",
  "Form expired, please take a new ticket",
  "Official Gazette not read",
  "Licence suspended",
  "Prohibited by law",
  "Emotional declaration missing",
] as const;

export const TOKENS = ["BAGUETTE", "CAMEMBERT", "BRRRR"] as const;
export type Ticker = (typeof TOKENS)[number];

export interface Deployment {
  chainId: number;
  fromBlock: number;
  poolManager: Address;
  franc: Address;
  treasury: Address;
  registry: Address;
  parliament: Address;
  hook: Address;
  counter: Address;
  tribunal: Address;
  resolver: Address;
  tokens: Record<Ticker, Address>;
}

export type Bill = ContractFunctionReturnType<typeof parliamentAbi, "view", "getBill">;
export type Law = Bill["law"];
export type Agent = ContractFunctionReturnType<typeof registryAbi, "view", "getAgent">;
export type Filing = ContractFunctionReturnType<typeof hookAbi, "view", "getFiling">;
export type Case = ContractFunctionReturnType<typeof tribunalAbi, "view", "getCase">;

export interface Cerfa {
  agent: Address;
  router: Address;
  poolId: Hex;
  zeroForOne: boolean;
  amountSpecified: bigint;
  profession: number;
  emotion: number;
  gazetteNumber: bigint;
  nonce: bigint;
  deadline: bigint;
  purpose: string;
}

const DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];

/** What the code of a law does, in plain English. The legislator's prose may say something else. */
export function describeLaw(law: Law): string {
  const side = SIDES[law.side];
  const what = side === "Buy" ? "purchases" : side === "Sell" ? "sales" : "swaps";
  const ticker =
    TICKER_RULES[law.ticker] === "HasVowel"
      ? " of tokens with a vowel"
      : TICKER_RULES[law.ticker] === "NoVowel"
        ? " of tokens without a vowel"
        : "";
  const threshold = law.minNotional / 10n ** 18n;
  const above = law.minNotional === 0n ? "" : ` above ${threshold} FRANC${law.cumulative ? " a day" : ""}`;
  const loss = law.atLossOnly ? " at a loss" : "";
  const days = law.dayMask === 0 ? "" : ` on ${DAYS.filter((_, i) => law.dayMask & (1 << i)).join(", ")}`;
  const hours = law.fromHour === law.toHour ? "" : ` from ${law.fromHour}:00 to ${law.toHour}:00 UTC`;
  const exempt = PROFESSIONS.filter((_, i) => i > 0 && law.exemptProfessions & (1 << i));
  const except = exempt.length ? `, except for ${exempt.map((p) => p.toLowerCase() + "s").join(" and ")}` : "";
  const subject = `${what}${ticker}${above}${loss}${days}${hours}${except}`;
  const effect = EFFECTS[law.effect];
  if (effect === "Tax") return `${law.taxBps / 100}% tax on ${subject}`;
  if (effect === "Prohibit") return `Ban on ${subject}`;
  return `Declared emotion required for ${subject}`;
}

export function formatSiret(siret: bigint): string {
  return siret.toString().replace(/^(\d{3})(\d{3})(\d{3})(\d{5})$/, "$1 $2 $3 $4");
}
