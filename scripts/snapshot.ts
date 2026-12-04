// Writes the event history of the testnet deployment where the site can fetch it. Public RPCs either forget old
// blocks or serve them 1,000 at a time, so a visitor cannot read days of history from the chain.
// Continues from the snapshot already online when PUBLISHED gives the address of the site.
import { readFileSync, writeFileSync } from "node:fs";
import { createPublicClient, http, type PublicClient } from "viem";
import { unichainSepolia } from "viem/chains";
import { readLogs, type Deployment, type RawHistory } from "../shared/src/index.ts";

const d: Deployment = JSON.parse(readFileSync("deployments/1301.json", "utf8"));
const file = `history-${d.chainId}-${d.hook}.json`;
const client = createPublicClient({
  chain: unichainSepolia,
  transport: http("https://sepolia.unichain.org", { retryCount: 8, retryDelay: 500 }),
}) as PublicClient;

let history: RawHistory = { toBlock: d.fromBlock - 1, logs: [] };
if (process.env.PUBLISHED) {
  const response = await fetch(`${process.env.PUBLISHED}/${file}`).catch(() => undefined);
  if (response?.ok) history = (await response.json()) as RawHistory;
}
const start = history.logs.length;
for await (const step of readLogs(client, d, BigInt(history.toBlock) + 1n)) {
  history = { toBlock: step.toBlock, logs: [...history.logs, ...step.logs] };
}
writeFileSync(`web/public/${file}`, JSON.stringify(history));
console.log(
  `${file}: ${history.logs.length} logs (${history.logs.length - start} new), up to block ${history.toBlock}`,
);
