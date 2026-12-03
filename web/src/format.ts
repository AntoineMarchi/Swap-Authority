import { formatEther, type Address } from "viem";
import { TOKENS, type Ticker, type World } from "@swap-authority/shared";
import { d } from "./chain.ts";

const number = new Intl.NumberFormat("en-GB", { maximumFractionDigits: 2 });
export const francs = (wei: bigint) => number.format(Number(formatEther(wei)));
export const num = (x: number) => number.format(x);
export const shortAddress = (a: Address) => `${a.slice(0, 6)}…${a.slice(-4)}`;
export const nameOf = (w: World, a: Address) => w.agents.get(a)?.name ?? shortAddress(a);
export const tickerOf = (token: Address): Ticker | "token" =>
  TOKENS.find((t) => d!.tokens[t].toLowerCase() === token.toLowerCase()) ?? "token";
export const clock = (seconds: number | bigint) =>
  new Date(Number(seconds) * 1000).toLocaleTimeString("en-GB", { hour: "2-digit", minute: "2-digit" });

export function timeLeft(until: number, now: Date): string {
  const minutes = Math.ceil((until * 1000 - now.getTime()) / 60_000);
  if (minutes <= 0) return "expired";
  return minutes < 60 ? `${minutes} min left` : `${Math.round(minutes / 60)} h left`;
}
