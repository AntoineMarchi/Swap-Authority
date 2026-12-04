import { formatLog, numberToHex, parseEventLogs, type PublicClient, type RpcLog } from "viem";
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

/** The largest block range every public RPC accepts in eth_getLogs */
const RANGE = 1_000n;
const PARALLEL = 5;

export interface RawHistory {
  /** Last block read */
  toBlock: number;
  logs: RpcLog[];
}

/**
 * Reads the logs of the Republic from `fromBlock` to the head, a few ranges at a time, oldest first.
 * Each step is complete, so a caller that keeps what it received can resume after a failure.
 */
export async function* readLogs(client: PublicClient, d: Deployment, fromBlock: bigint): AsyncGenerator<RawHistory> {
  const head = await client.getBlockNumber({ cacheTime: 0 });
  for (let from = fromBlock; from <= head; from += RANGE * BigInt(PARALLEL)) {
    const starts = Array.from({ length: PARALLEL }, (_, i) => from + RANGE * BigInt(i)).filter((x) => x <= head);
    const end = (x: bigint) => (x + RANGE - 1n < head ? x + RANGE - 1n : head);
    const logs = await Promise.all(
      starts.map((x) =>
        client.request({
          method: "eth_getLogs",
          params: [
            {
              address: [d.hook, d.counter, d.parliament, d.registry, d.tribunal],
              fromBlock: numberToHex(x),
              toBlock: numberToHex(end(x)),
            },
          ],
        }),
      ),
    );
    yield { toBlock: Number(end(starts.at(-1)!)), logs: logs.flat() };
  }
}

export const parseHistory = (logs: RpcLog[]): RepublicEvent[] => parse(logs.map((l) => formatLog(l)) as never);
