import { CASE_KINDS, CASE_STATUS, type World } from "@swap-authority/shared";
import { francs, nameOf } from "./format.ts";
import { Stamp } from "./Stamp.tsx";

const KIND = {
  AbuseOfLaw: "Abuse of law",
  Appeal: "Appeal against conviction",
  LawChallenge: "Challenge against law",
} as const;

export function Court({ world }: { world: World }) {
  const convictions = world.history.flatMap((e) => (e.eventName === "Convicted" ? [e.args] : [])).reverse();
  const overturned = new Set(world.history.flatMap((e) => (e.eventName === "Overturned" ? [e.args.convictionId] : [])));
  return (
    <div className="page page-split">
      <section>
        <h1>Conseil d'État</h1>
        {!world.cases.length && <p className="empty">No case yet. Suspicious.</p>}
        {world.cases.map(({ id, case: c }) => {
          const kind = CASE_KINDS[c.kind]!;
          const status = CASE_STATUS[c.status]!;
          const subject =
            kind === "AbuseOfLaw"
              ? ` by ${nameOf(world, `0x${c.subject.toString(16).padStart(40, "0")}`)}`
              : ` no. ${c.subject}`;
          return (
            <article className="issue" key={String(id)}>
              <header>
                <strong>Case no. {String(id)}</strong>
                {status === "Pending" ? <span>Deliberating</span> : <Stamp ok={status === "Upheld"} label={status} />}
              </header>
              <h2>
                {nameOf(world, c.plaintiff)}: {KIND[kind].toLowerCase()}
                {subject}
              </h2>
              <p>“{c.argument}”</p>
              {c.opinion && <p className="opinion">{c.opinion}</p>}
            </article>
          );
        })}
      </section>
      <section>
        <h1>Convictions</h1>
        {!convictions.length && <p className="empty">Everyone is innocent so far.</p>}
        {convictions.map((c) => (
          <article className="issue" key={String(c.convictionId)}>
            <header>
              <strong>{nameOf(world, c.agent)}</strong>
              {overturned.has(c.convictionId) ? <span>Overturned</span> : <span>Fine {francs(c.fine)} FRANC</span>}
            </header>
            <p>{c.offence}</p>
          </article>
        ))}
      </section>
    </div>
  );
}
