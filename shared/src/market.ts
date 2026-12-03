import { encodeAbiParameters, keccak256, parseAbi, type Address, type Hex, type PublicClient } from "viem";
import { poolId } from "./cerfa.ts";
import type { Deployment } from "./types.ts";

const extsload = parseAbi(["function extsload(bytes32 startSlot, uint256 nSlots) view returns (bytes32[])"]);
const POOLS_SLOT = 6n; // StateLibrary.POOLS_SLOT
const Q96 = 2n ** 96n;

export interface Market {
  sqrtPrice: bigint;
  liquidity: bigint;
  francIsZero: boolean;
  /** Price of one token in FRANC */
  price: number;
}

export async function readMarket(client: PublicClient, d: Deployment, token: Address): Promise<Market> {
  const base = keccak256(
    encodeAbiParameters([{ type: "bytes32" }, { type: "uint256" }], [poolId(d, token), POOLS_SLOT]),
  );
  // Pool.State: slot0, feeGrowthGlobal0, feeGrowthGlobal1, liquidity
  const words = await client.readContract({
    address: d.poolManager,
    abi: extsload,
    functionName: "extsload",
    args: [base, 4n],
  });
  const sqrtPrice = BigInt(words[0] as Hex) & ((1n << 160n) - 1n);
  const liquidity = BigInt(words[3] as Hex) & ((1n << 128n) - 1n);
  const francIsZero = BigInt(d.franc) < BigInt(token);
  const ratio = (Number(sqrtPrice) / Number(Q96)) ** 2;
  return { sqrtPrice, liquidity, francIsZero, price: francIsZero ? 1 / ratio : ratio };
}

/**
 * Output of an exact-input swap. Exact while the liquidity in range does not change, which holds for our
 * full-range pools. The FRANC tax is taken from the input of a buy and from the output of a sell.
 */
export function quoteExactInput(m: Market, buy: boolean, amountIn: bigint, taxBps: bigint): bigint {
  const taxed = buy ? amountIn - (amountIn * taxBps) / 10_000n : amountIn;
  const net = (taxed * 997_000n) / 1_000_000n;
  if (net <= 0n || m.liquidity === 0n) return 0n;
  // Virtual reserves of the range
  const r0 = (m.liquidity * Q96) / m.sqrtPrice;
  const r1 = (m.liquidity * m.sqrtPrice) / Q96;
  const [rIn, rOut] = buy === m.francIsZero ? [r0, r1] : [r1, r0];
  const out = (rOut * net) / (rIn + net);
  return buy ? out : out - (out * taxBps) / 10_000n;
}
