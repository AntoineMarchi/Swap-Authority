import { parseEventLogs, type PublicClient } from "viem";
import { counterAbi, hookAbi, parliamentAbi, registryAbi, tribunalAbi } from "./abi.ts";
import type { Deployment } from "./types.ts";

const allAbis = [...hookAbi, ...counterAbi, ...parliamentAbi, ...registryAbi, ...tribunalAbi] as const;

const parse = (logs: Parameters<typeof parseEventLogs>[0]["logs"]) =>
  parseEventLogs({
    abi: allAbis,
    logs,
    eventName: [
      "FilingAccepted",
      "FilingRejected",
      "BillProposed",
      "Lobbied",
      "BillDecided",
      "GazettePublished",
      "Registered",
      "Convicted",
      "Overturned",
      "Denounced",
      "CaseOpened",
      "CaseRuled",
    ],
  });

export type RepublicEvent = ReturnType<typeof parse>[number];

/** Everything that happened in the Republic between two blocks, oldest first. */
export async function readHistory(
  client: PublicClient,
  d: Deployment,
  fromBlock: bigint,
  toBlock: bigint,
): Promise<RepublicEvent[]> {
  const events: RepublicEvent[] = [];
  let from = fromBlock;
  while (from <= toBlock) {
    const to = from + span - 1n < toBlock ? from + span - 1n : toBlock;
    let logs;
    try {
      logs = await client.getLogs({
        address: [d.hook, d.counter, d.parliament, d.registry, d.tribunal],
        fromBlock: from,
        toBlock: to,
      });
    } catch (error) {
      // RPCs cap the block range of eth_getLogs, from 1,000 blocks (Unichain's public RPC) to 50,000. Find the cap by halving.
      if (span <= MIN_SPAN) throw error;
      span /= 2n;
      continue;
    }
    events.push(...parse(logs));
    from = to + 1n;
  }
  return events;
}

const MIN_SPAN = 100n;
/** The largest block range the RPC accepted, kept between calls */
let span = 50_000n;
