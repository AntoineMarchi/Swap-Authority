import { BILL_STATUS, describeLaw, type World } from "@swap-authority/shared";
import { crowns, timeLeft } from "./format.ts";

export function Laws({ world }: { world: World }) {
  const open = world.bills.filter((b) => BILL_STATUS[b.bill.status] === "Proposed");
  return (
    <>
      {open.map(({ id, bill }) => {
        const total = bill.moneyFor + bill.moneyAgainst;
        const share = total === 0n ? 50 : Number((bill.moneyFor * 100n) / total);
        return (
          <article className="law law-open" key={String(id)}>
            <header>
              <span>Bill no. {String(id)}</span>
              <span>Lobbying open</span>
            </header>
            <h3>{describeLaw(bill.law)}</h3>
            <p>{bill.title}</p>
            <div className="money">
              <div className="bar" aria-hidden>
                {total > 0n && <i style={{ width: `${share}%` }} />}
              </div>
              <span>For {crowns(bill.moneyFor)}</span>
              <span>Against {crowns(bill.moneyAgainst)}</span>
            </div>
          </article>
        );
      })}
      {world.laws.map(({ id, law, bill }) => (
        <article className="law" key={String(id)}>
          <header>
            <span>Law no. {String(id)}</span>
            <span>{timeLeft(law.expiresAt, world.time)}</span>
          </header>
          <h3>{describeLaw(law)}</h3>
          <p>{bill.title}</p>
        </article>
      ))}
      {!world.laws.length && !open.length && <p className="empty">No law in force. Enjoy it while it lasts.</p>}
    </>
  );
}
