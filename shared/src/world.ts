import type { Address, PublicClient } from "viem";
import { parliamentAbi, registryAbi, tribunalAbi } from "./abi.ts";
import { parseHistory, readLogs, type RawHistory, type RepublicEvent } from "./history.ts";
import { readMarket, type Market } from "./market.ts";
import { TOKENS, type Agent, type Bill, type Case, type Deployment, type Law, type Ticker } from "./types.ts";

export interface World {
  time: Date;
  gazetteNumber: bigint;
  laws: { id: bigint; law: Law; bill: Bill }[];
  bills: { id: bigint; bill: Bill }[];
  agents: Map<Address, Agent>;
  cases: { id: bigint; case: Case }[];
  markets: Record<Ticker, Market>;
  history: RepublicEvent[];
}

/** Returns a function that reads the state of the Republic. `depth` bounds the number of bills and cases.
 * `snapshot` gives the history up to some block, so that only the rest is read from the chain. */
export function createObserver(
  client: PublicClient,
  d: Deployment,
  depth = 10,
  snapshot?: () => Promise<RawHistory>,
): () => Promise<World> {
  const history: RepublicEvent[] = [];
  let nextBlock = BigInt(d.fromBlock);
  let reading: Promise<void> = Promise.resolve();

  /** Callers share one copy of the history, extended by one reader at a time. */
  function updateHistory(): Promise<void> {
    reading = reading
      .catch(() => {})
      .then(async () => {
        if (nextBlock === BigInt(d.fromBlock) && snapshot) {
          const past = await snapshot().catch(() => undefined);
          if (past) {
            history.push(...parseHistory(past.logs));
            nextBlock = BigInt(past.toBlock) + 1n;
          }
        }
        for await (const step of readLogs(client, d, nextBlock)) {
          history.push(...parseHistory(step.logs));
          nextBlock = BigInt(step.toBlock) + 1n;
        }
      });
    return reading;
  }

  return async function observe(): Promise<World> {
    const parliament = { address: d.parliament, abi: parliamentAbi } as const;
    const tribunal = { address: d.tribunal, abi: tribunalAbi } as const;
    const registry = { address: d.registry, abi: registryAbi } as const;

    const [, block, gazetteNumber, [ids], billCount, caseCount, everyone, markets] = await Promise.all([
      updateHistory(),
      client.getBlock(),
      client.readContract({ ...parliament, functionName: "gazetteNumber" }),
      client.readContract({ ...parliament, functionName: "activeLaws" }),
      client.readContract({ ...parliament, functionName: "billCount" }),
      client.readContract({ ...tribunal, functionName: "caseCount" }),
      client.readContract({ ...registry, functionName: "everyone" }),
      Promise.all(TOKENS.map((t) => readMarket(client, d, d.tokens[t]))),
    ]);

    const last = (count: bigint, n: number) =>
      Array.from({ length: Math.min(Number(count), n) }, (_, i) => count - 1n - BigInt(i));
    const getBill = async (id: bigint) => ({
      id,
      bill: await client.readContract({ ...parliament, functionName: "getBill", args: [id] }),
    });
    const [laws, bills, agents, cases] = await Promise.all([
      Promise.all(ids.map(getBill)),
      Promise.all(last(billCount, depth).map(getBill)),
      Promise.all(
        everyone.map(
          async (a) => [a, await client.readContract({ ...registry, functionName: "getAgent", args: [a] })] as const,
        ),
      ),
      Promise.all(
        last(caseCount, depth).map(async (id) => ({
          id,
          case: await client.readContract({ ...tribunal, functionName: "getCase", args: [id] }),
        })),
      ),
    ]);

    return {
      time: new Date(Number(block.timestamp) * 1000),
      gazetteNumber,
      laws: laws.map(({ id, bill }) => ({ id, law: bill.law, bill })),
      bills,
      agents: new Map(agents),
      cases,
      markets: Object.fromEntries(TOKENS.map((t, i) => [t, markets[i]])) as Record<Ticker, Market>,
      history: [...history],
    };
  };
}
