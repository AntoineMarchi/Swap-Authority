import { formatEther, type Address } from "viem";
import { REFUSALS, TOKENS, type Ticker, type World } from "@swap-authority/shared";
import { d } from "./chain.ts";

const number = new Intl.NumberFormat("en-GB", { maximumFractionDigits: 2 });
export const crowns = (wei: bigint) => number.format(Number(formatEther(wei)));
export const num = (x: number) => number.format(x);
export const shortAddress = (a: Address) => `${a.slice(0, 6)}…${a.slice(-4)}`;
export const nameOf = (w: World, a: Address) => w.agents.get(a)?.name ?? shortAddress(a);
export const tickerOf = (token: Address): Ticker | "token" =>
  TOKENS.find((t) => d!.tokens[t].toLowerCase() === token.toLowerCase()) ?? "token";
export function clock(seconds: number | bigint): string {
  const date = new Date(Number(seconds) * 1000);
  const time = date.toLocaleTimeString("en-GB", { hour: "2-digit", minute: "2-digit" });
  const today = date.toDateString() === new Date().toDateString();
  return today ? time : `${date.toLocaleDateString("en-GB", { day: "numeric", month: "short" })}, ${time}`;
}

export function timeLeft(until: number, now: Date): string {
  const minutes = Math.ceil((until * 1000 - now.getTime()) / 60_000);
  if (minutes <= 0) return "expired";
  return minutes < 60 ? `${minutes} min left` : `${Math.round(minutes / 60)} h left`;
}

/** The reason the hook gave, with the law behind it when there is one. */
export function refusal(r: { code: number; lawId: bigint; reason: string }): string {
  const law = r.code >= REFUSALS.indexOf("Prohibited by law") ? ` (law no. ${r.lawId})` : "";
  return r.reason.charAt(0).toUpperCase() + r.reason.slice(1) + law;
}
