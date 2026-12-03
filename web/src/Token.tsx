import type { Ticker } from "@swap-authority/shared";

export function TokenIcon({ ticker }: { ticker: Ticker | "FRANC" | "token" }) {
  return (
    <span className={`token-icon token-${ticker}`} aria-hidden>
      {ticker === "FRANC" ? "F" : ticker[0]}
    </span>
  );
}
