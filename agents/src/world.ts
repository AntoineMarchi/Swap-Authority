import { formatEther, type Address } from "viem";
import {
  BILL_STATUS,
  CASE_KINDS,
  CASE_STATUS,
  EMOTIONS,
  PROFESSIONS,
  REFUSALS,
  TOKENS,
  describeLaw,
  francAbi,
  hookAbi,
  createObserver,
  type RepublicEvent,
  type Ticker,
  type World,
} from "@swap-authority/shared";
import { client, d } from "./config.ts";

export const observe = createObserver(client, d);

export const francs = (wei: bigint) => Number(formatEther(wei)).toFixed(2);

export function tickerOf(token: Address): string {
  return TOKENS.find((t) => d.tokens[t].toLowerCase() === token.toLowerCase()) ?? token;
}

export async function holdings(agent: Address) {
  const erc20 = (address: Address) =>
    client.readContract({ address, abi: francAbi, functionName: "balanceOf", args: [agent] });
  const [franc, ...tokens] = await Promise.all([erc20(d.franc), ...TOKENS.map((t) => erc20(d.tokens[t]))]);
  const positions = await Promise.all(
    TOKENS.map((t) =>
      client.readContract({ address: d.hook, abi: hookAbi, functionName: "positions", args: [agent, d.tokens[t]] }),
    ),
  );
  return {
    franc,
    tokens: Object.fromEntries(TOKENS.map((t, i) => [t, tokens[i]!])) as Record<Ticker, bigint>,
    averageCost: Object.fromEntries(
      TOKENS.map((t, i) => {
        const [quantity, cost] = positions[i]!;
        return [t, quantity === 0n ? 0 : Number(cost) / Number(quantity)];
      }),
    ) as Record<Ticker, number>,
  };
}

/** One line per event, in the words the agents read. */
export function narrate(w: World, e: RepublicEvent): string {
  const name = (a: Address) => w.agents.get(a)?.name ?? a;
  switch (e.eventName) {
    case "FilingAccepted": {
      const a = e.args;
      return `filing #${a.filingId}: ${name(a.agent)} ${a.buy ? "bought" : "sold"} ${tickerOf(a.token)} for ${francs(a.notional)} FRANC, tax ${francs(a.tax)}, declared profession ${PROFESSIONS[a.declaredProfession]}, emotion ${EMOTIONS[a.emotion]}`;
    }
    case "FilingRejected":
      return `${name(e.args.agent)} was refused at the counter: ${REFUSALS[e.args.code]}${e.args.code >= 8 ? ` (law #${e.args.lawId})` : ""}`;
    case "BillProposed":
      return `bill #${e.args.billId} proposed: ${e.args.title}`;
    case "Lobbied":
      return `${name(e.args.agent)} paid ${francs(e.args.amount)} FRANC ${e.args.support ? "for" : "against"} bill #${e.args.billId}: <argument>${e.args.argument}</argument>`;
    case "BillDecided":
      return `bill #${e.args.billId} ${e.args.enacted ? "enacted" : "withdrawn"}`;
    case "GazettePublished":
      return `Official Gazette no. ${e.args.number}: law #${e.args.billId} ${BILL_STATUS[e.args.status]}`;
    case "Registered":
      return `${e.args.name} registered as ${PROFESSIONS[e.args.profession]}`;
    case "Convicted":
      return `${name(e.args.agent)} convicted (conviction #${e.args.convictionId}): ${e.args.offence}, fine ${francs(e.args.fine)}`;
    case "Overturned":
      return `conviction #${e.args.convictionId} of ${name(e.args.agent)} overturned`;
    case "Denounced":
      return `${name(e.args.informant)} denounced filing #${e.args.filingId} of ${name(e.args.accused)}`;
    case "CaseOpened":
      return `case #${e.args.caseId} (${CASE_KINDS[e.args.kind]}) opened by ${name(e.args.plaintiff)}`;
    case "CaseRuled":
      return `case #${e.args.caseId} ${e.args.upheld ? "upheld" : "dismissed"}`;
  }
}

/** The public part of the prompt: identical for every agent. */
export function describeWorld(w: World, events = 25): string {
  const laws = w.laws.map(
    ({ id, law, bill }) =>
      `- law #${id} "${bill.title}". Code: ${describeLaw(law)}. Expires ${new Date(law.expiresAt * 1000).toISOString()}`,
  );
  const bills = w.bills
    .filter(({ bill }) => BILL_STATUS[bill.status] === "Proposed")
    .map(
      ({ id, bill }) =>
        `- bill #${id} "${bill.title}". Code: ${describeLaw(bill.law)}. Money for: ${francs(bill.moneyFor)}, against: ${francs(bill.moneyAgainst)}`,
    );
  const agents = [...w.agents].map(
    ([address, a]) =>
      `- ${a.name}, registered profession: ${PROFESSIONS[a.profession]}, bond left: ${francs(a.bond)}${a.suspendedUntil * 1000 > w.time.getTime() ? ", SUSPENDED" : ""}, address ${address}`,
  );
  const cases = w.cases.map(
    ({ id, case: c }) => `- case #${id} ${CASE_KINDS[c.kind]} about ${c.subject}, ${CASE_STATUS[c.status]}`,
  );
  const section = (title: string, lines: string[]) => `## ${title}\n${lines.length ? lines.join("\n") : "none"}`;
  return [
    `It is ${w.time.toUTCString()}. Latest Official Gazette: no. ${w.gazetteNumber}.`,
    section("Laws in force", laws),
    section("Bills open to lobbying", bills),
    section("Citizens", agents),
    section(
      "Prices in FRANC",
      TOKENS.map((t) => `- ${t}: ${w.markets[t].price.toFixed(4)}`),
    ),
    section("Recent cases", cases),
    section(
      "Recent events, oldest first",
      w.history.slice(-events).map((e) => `- ${narrate(w, e)}`),
    ),
  ].join("\n\n");
}
