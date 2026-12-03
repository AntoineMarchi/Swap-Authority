import type { ReactNode } from "react";
import { BILL_STATUS, PROFESSIONS, REFUSALS, type RepublicEvent, type World } from "@swap-authority/shared";
import { clock, francs, nameOf, tickerOf } from "./format.ts";
import { Stamp } from "./Stamp.tsx";

const SHOWN = 40;

/** What an event looks like in the queue. Events that only repeat another one return nothing. */
function line(w: World, e: RepublicEvent): { text: ReactNode; note?: string; stamp?: ReactNode } | undefined {
  const who = (a: `0x${string}`) => <b>{nameOf(w, a)}</b>;
  switch (e.eventName) {
    case "FilingAccepted": {
      const a = e.args;
      const registered = w.agents.get(a.agent)?.profession;
      return {
        text: (
          <>
            {who(a.agent)} {a.buy ? "bought" : "sold"} {francs(a.quantity)} {tickerOf(a.token)} for {francs(a.notional)}
          </>
        ),
        note: `${a.declaredProfession === registered ? "" : `Claimed to be a ${PROFESSIONS[a.declaredProfession]?.toLowerCase()}. `}${a.tax ? `Tax ${francs(a.tax)}. ` : ""}“${a.purpose}”`,
        stamp: <Stamp ok />,
      };
    }
    case "FilingRejected":
      return {
        text: <>{who(e.args.agent)} was sent home</>,
        note: `${REFUSALS[e.args.code]}${e.args.code >= 8 ? ` (law no. ${e.args.lawId})` : ""}. “${e.args.reason}”`,
        stamp: <Stamp ok={false} />,
      };
    case "BillProposed":
      return { text: <>New bill: {e.args.title}</>, note: "Lobbying is open" };
    case "Lobbied":
      return {
        text: (
          <>
            {who(e.args.agent)} paid {francs(e.args.amount)} {e.args.support ? "for" : "against"} bill no.{" "}
            {String(e.args.billId)}
          </>
        ),
        note: `“${e.args.argument}”`,
      };
    case "BillDecided":
      return e.args.enacted
        ? undefined
        : { text: <>Bill no. {String(e.args.billId)} withdrawn</>, note: `“${e.args.justification}”` };
    case "GazettePublished":
      return {
        text: (
          <>
            <b>Official Gazette no. {String(e.args.number)}</b>: {e.args.title}
          </>
        ),
        note: `${BILL_STATUS[e.args.status]}. Every form signed before is void.`,
      };
    case "Registered":
      return {
        text: <>{who(e.args.agent)} joined the Republic</>,
        note: PROFESSIONS[e.args.profession],
      };
    case "Convicted":
      return {
        text: <>{who(e.args.agent)} was convicted</>,
        note: `${e.args.offence}. Fine ${francs(e.args.fine)}`,
        stamp: <Stamp ok={false} label="Coupable" />,
      };
    case "Denounced":
      return {
        text: (
          <>
            {who(e.args.informant)} denounced {who(e.args.accused)}
          </>
        ),
        note: "Civic duty, and 15 FRANC",
      };
    case "CaseOpened":
      return { text: <>{who(e.args.plaintiff)} went to court</>, note: `“${e.args.argument}”` };
    case "CaseRuled":
      return {
        text: (
          <>
            Case no. {String(e.args.caseId)} {e.args.upheld ? "upheld" : "dismissed"}
          </>
        ),
        note: e.args.opinion,
      };
    case "Overturned":
      return { text: <>{who(e.args.agent)} was cleared</> };
  }
}

export function Feed({ world }: { world: World }) {
  const lines = [];
  for (let i = world.history.length - 1; i >= 0 && lines.length < SHOWN; i--) {
    const e = world.history[i]!;
    const content = line(world, e);
    if (content) lines.push({ key: `${e.transactionHash}-${e.logIndex}`, at: e.blockTimestamp, ...content });
  }
  if (!lines.length) return <p className="empty">The counter is open. Nobody has come yet.</p>;
  return (
    <ol className="feed">
      {lines.map((l) => (
        <li key={l.key}>
          <div>
            <p>{l.text}</p>
            {l.note && <small>{l.note}</small>}
          </div>
          <aside>
            {l.stamp}
            {l.at != null && <time>{clock(l.at)}</time>}
          </aside>
        </li>
      ))}
    </ol>
  );
}
