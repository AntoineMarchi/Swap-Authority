import type { Ticker } from "@swap-authority/shared";

export function TokenIcon({ ticker }: { ticker: Ticker | "CROWN" | "token" }) {
  return (
    <span className={`token-icon token-${ticker}`} aria-hidden>
      {ticker === "CROWN" ? "¤" : ticker[0]}
    </span>
  );
}
