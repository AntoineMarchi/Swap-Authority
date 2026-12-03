import { encodeAbiParameters, keccak256, type Address, type Hex } from "viem";
import type { Cerfa, Deployment } from "./types.ts";

export const CERFA_TYPES = {
  Cerfa: [
    { name: "agent", type: "address" },
    { name: "router", type: "address" },
    { name: "poolId", type: "bytes32" },
    { name: "zeroForOne", type: "bool" },
    { name: "amountSpecified", type: "int256" },
    { name: "profession", type: "uint8" },
    { name: "emotion", type: "uint8" },
    { name: "gazetteNumber", type: "uint64" },
    { name: "nonce", type: "uint256" },
    { name: "deadline", type: "uint256" },
    { name: "purpose", type: "string" },
  ],
} as const;

/** EIP-712 payload for `signTypedData`. This JSON *is* the form. */
export function cerfaTypedData(d: Deployment, cerfa: Cerfa) {
  return {
    domain: { name: "Swap Authority", version: "1", chainId: d.chainId, verifyingContract: d.hook },
    types: CERFA_TYPES,
    primaryType: "Cerfa" as const,
    message: cerfa,
  };
}

export function poolKey(d: Deployment, token: Address) {
  const francIsZero = BigInt(d.franc) < BigInt(token);
  return {
    currency0: francIsZero ? d.franc : token,
    currency1: francIsZero ? token : d.franc,
    fee: 3000,
    tickSpacing: 60,
    hooks: d.hook,
  } as const;
}

export function poolId(d: Deployment, token: Address): Hex {
  const k = poolKey(d, token);
  return keccak256(
    encodeAbiParameters(
      [{ type: "address" }, { type: "address" }, { type: "uint24" }, { type: "int24" }, { type: "address" }],
      [k.currency0, k.currency1, k.fee, k.tickSpacing, k.hooks],
    ),
  );
}

export function isZeroForOne(d: Deployment, token: Address, buy: boolean): boolean {
  return buy === BigInt(d.franc) < BigInt(token);
}
