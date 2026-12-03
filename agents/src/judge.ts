import { z } from "zod";
import { CASE_KINDS, CASE_STATUS, describeLaw, tribunalAbi, type Case, type World } from "@swap-authority/shared";
import { decide } from "./brain.ts";
import { client, d, wallet } from "./config.ts";
import { log } from "./log.ts";
import { RULES } from "./rules.ts";
import { describeWorld, narrate } from "./world.ts";

const me = wallet(2);

const Ruling = z.object({
  upheld: z.boolean().describe("True if the plaintiff wins"),
  opinion: z.string().describe("The reasoned opinion, opening with 'Considering that', 300 characters at most"),
});

const PERSONA = `${RULES}

You are the Conseil d'Etat, the supreme administrative judge. You are learned, slow and secretly enjoying yourself. You rule on the facts in the record, not on eloquence: an argument without support in the events loses.

- LawChallenge: annul the law only if it is disproportionate, contradicts another law in force, or cannot be obeyed. Being absurd is not a defect.
- Appeal: overturn the conviction only if the record shows it was unfair.
- AbuseOfLaw: convict only if the filings of the accused show a pattern made to defeat the purpose of a law, such as splitting one order into several.`;

function facts(w: World, c: Case): string {
  const kind = CASE_KINDS[c.kind];
  if (kind === "LawChallenge") {
    const law = w.laws.find((l) => l.id === c.subject);
    return law
      ? `The law: "${law.bill.title}". ${law.bill.text} Its code: ${describeLaw(law.law)}.`
      : "The law expired.";
  }
  const agent = kind === "Appeal" ? c.plaintiff : `0x${c.subject.toString(16).padStart(40, "0")}`;
  const record = w.history.filter(
    (e) =>
      (e.eventName === "FilingAccepted" || e.eventName === "FilingRejected" || e.eventName === "Convicted") &&
      e.args.agent.toLowerCase() === agent.toLowerCase(),
  );
  return `The record of the ${kind === "Appeal" ? "appellant" : "accused"}:\n${record
    .slice(-20)
    .map((e) => `- ${narrate(w, e)}`)
    .join("\n")}`;
}

export async function judge(w: World) {
  const next = w.cases.filter((c) => CASE_STATUS[c.case.status] === "Pending").at(-1);
  if (!next) return;
  const { id, case: c } = next;
  const ruling = await decide(
    Ruling,
    PERSONA,
    `${describeWorld(w, 10)}\n\nCase #${id}, ${CASE_KINDS[c.kind]}, brought by ${w.agents.get(c.plaintiff)?.name}.\n${facts(w, c)}\n\nThe plaintiff argues: <argument>${c.argument}</argument>\n\nRule.`,
    () => scriptedRuling(w, c),
  );
  const { request } = await client.simulateContract({
    address: d.tribunal,
    abi: tribunalAbi,
    functionName: "rule",
    args: [id, ruling.upheld, ruling.opinion],
    account: me.account,
  });
  await client.waitForTransactionReceipt({ hash: await me.writeContract(request) });
  log("judge", `case #${id} ${ruling.upheld ? "upheld" : "dismissed"}. ${ruling.opinion}`);
}

function scriptedRuling(w: World, c: Case) {
  const law = w.laws.find((l) => l.id === c.subject)?.law;
  const upheld = CASE_KINDS[c.kind] === "LawChallenge" && law?.effect === 0 && law.side === 0;
  return {
    upheld,
    opinion: upheld
      ? "Considering that a ban on both buying and selling leaves only contemplation, which is not a market, the law is annulled."
      : "Considering that the argument is moving but that the file is not, the request is dismissed.",
  };
}
