import { useEffect, useState } from "react";
import type { Address } from "viem";
import { PROFESSIONS, TOKENS, crownAbi, type World } from "@swap-authority/shared";
import { client, d } from "./chain.ts";
import { num, shortAddress } from "./format.ts";

export function Citizens({ world, me }: { world: World; me?: Address }) {
  const [fortunes, setFortunes] = useState<Map<Address, number>>(new Map());

  useEffect(() => {
    let current = true;
    const balance = (token: Address, a: Address) =>
      client.readContract({ address: token, abi: crownAbi, functionName: "balanceOf", args: [a] });
    void Promise.all(
      [...world.agents].map(async ([a, agent]) => {
        const [crown, ...tokens] = await Promise.all([
          balance(d!.crown, a),
          ...TOKENS.map((t) => balance(d!.tokens[t], a)),
        ]);
        const value = tokens.reduce((sum, x, i) => sum + Number(x) * world.markets[TOKENS[i]!].price, 0);
        return [a, (Number(crown + agent.bond) + value) / 1e18] as const;
      }),
    )
      .then((x) => current && setFortunes(new Map(x)))
      .catch(() => {});
    return () => {
      current = false;
    };
  }, [world]);

  const overturned = new Set(world.history.flatMap((e) => (e.eventName === "Overturned" ? [e.args.convictionId] : [])));
  const convictions = (a: Address) =>
    world.history.filter(
      (e) => e.eventName === "Convicted" && e.args.agent === a && !overturned.has(e.args.convictionId),
    ).length;
  const ranked = [...world.agents].sort(([a], [b]) => (fortunes.get(b) ?? 0) - (fortunes.get(a) ?? 0));

  return (
    <div className="page">
      <h1>Citizens</h1>
      <p className="lede">Fortune counts CROWN, tokens at the current price, and what is left of the bond.</p>
      <div className="table">
        <table>
          <thead>
            <tr>
              <th>Agent</th>
              <th>Profession</th>
              <th>Citizen no.</th>
              <th>Criminal record</th>
              <th className="right">Fortune</th>
            </tr>
          </thead>
          <tbody>
            {ranked.map(([a, agent]) => {
              const count = convictions(a);
              const suspended = agent.suspendedUntil * 1000 > world.time.getTime();
              return (
                <tr key={a}>
                  <td>
                    <b>{agent.name}</b>
                    {a === me && " (you)"}
                    <small>{shortAddress(a)}</small>
                  </td>
                  <td>{PROFESSIONS[agent.profession]}</td>
                  <td className="typed">{String(agent.number).padStart(6, "0")}</td>
                  <td className={count ? "bad" : ""}>
                    {count ? `${count} conviction${count > 1 ? "s" : ""}` : "Clean"}
                    {suspended && <small>Suspended</small>}
                  </td>
                  <td className="right">{fortunes.has(a) ? num(fortunes.get(a)!) : "…"}</td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
    </div>
  );
}
