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
  chunk = 5_000n,
): Promise<RepublicEvent[]> {
  const events: RepublicEvent[] = [];
  for (let from = fromBlock; from <= toBlock; from += chunk) {
    const to = from + chunk - 1n < toBlock ? from + chunk - 1n : toBlock;
    const logs = await client.getLogs({
      address: [d.hook, d.counter, d.parliament, d.registry, d.tribunal],
      fromBlock: from,
      toBlock: to,
    });
    events.push(...parse(logs));
  }
  return events;
}
