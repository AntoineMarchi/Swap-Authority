import { encodeAbiParameters, keccak256, type Address, type Hex } from "viem";
import type { SwapForm, Deployment } from "./types.ts";

export const FORM_TYPES = {
  SwapForm: [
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
export function formTypedData(d: Deployment, form: SwapForm) {
  return {
    domain: { name: "Swap Authority", version: "1", chainId: d.chainId, verifyingContract: d.hook },
    types: FORM_TYPES,
    primaryType: "SwapForm" as const,
    message: form,
  };
}

export function poolKey(d: Deployment, token: Address) {
  const crownIsZero = BigInt(d.crown) < BigInt(token);
  return {
    currency0: crownIsZero ? d.crown : token,
    currency1: crownIsZero ? token : d.crown,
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
  return buy === BigInt(d.crown) < BigInt(token);
}
