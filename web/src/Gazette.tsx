import { BILL_STATUS, describeLaw, type World } from "@swap-authority/shared";
import { clock, crowns } from "./format.ts";

export function Gazette({ world }: { world: World }) {
  const decisions = world.history.flatMap((e) => (e.eventName === "BillDecided" ? [e.args] : []));
  const contested = decisions.filter((x) => x.moneyFor !== x.moneyAgainst);
  const obeyed = contested.filter((x) => x.enacted === x.moneyFor > x.moneyAgainst);
  const bribes = decisions.reduce((sum, x) => sum + x.moneyFor + x.moneyAgainst, 0n);
  const issues = world.history.flatMap((e) => (e.eventName === "GazettePublished" ? [e] : [])).reverse();

  return (
    <div className="page">
      <h1>Official Gazette</h1>
      <dl className="stats">
        <div>
          <dt>Decisions that followed the money</dt>
          <dd>
            {obeyed.length}
            <small> of {contested.length} where one side paid more</small>
          </dd>
        </div>
        <div>
          <dt>Public bribes on decided bills</dt>
          <dd>
            {crowns(bribes)}
            <small> CROWN</small>
          </dd>
        </div>
      </dl>
      {!issues.length && <p className="empty">The first issue is at the printer.</p>}
      {issues.map((e) => {
        const bill = world.bills.find((b) => b.id === e.args.billId)?.bill;
        return (
          <article className="issue" key={String(e.args.number)}>
            <header>
              <strong>No. {String(e.args.number)}</strong>
              <span>
                {BILL_STATUS[e.args.status]}
                {e.blockTimestamp != null && ` at ${clock(e.blockTimestamp)}`}
              </span>
            </header>
            <h2>{e.args.title}</h2>
            <p>{e.args.text}</p>
            {bill && <code>{describeLaw(bill.law)}</code>}
          </article>
        );
      })}
    </div>
  );
}
