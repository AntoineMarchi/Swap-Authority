import { BaseError } from "viem";
import type { World } from "@swap-authority/shared";
import { brain, chain, model, turnPeriod } from "./config.ts";
import { citizens } from "./citizens.ts";
import { judge } from "./judge.ts";
import { legislate } from "./legislator.ts";
import { log } from "./log.ts";
import { observe } from "./world.ts";

log("republic", `${chain.name}, brain: ${brain === "scripted" ? brain : `${model} (${brain})`}`);
for (const c of citizens) await c.settleIn();

/** Each agent lives at its own pace. A failed turn is logged and the agent tries again later. */
async function live(name: string, turn: (w: World) => Promise<unknown>, delay: number) {
  await new Promise((r) => setTimeout(r, delay));
  for (;;) {
    try {
      await turn(await observe());
    } catch (e) {
      log(name, `lost a turn: ${e instanceof BaseError ? e.shortMessage : e instanceof Error ? e.message : e}`);
    }
    await new Promise((r) => setTimeout(r, turnPeriod * (0.7 + Math.random() * 0.6)));
  }
}

await Promise.all([
  live("legislator", legislate, 0),
  live("judge", judge, turnPeriod / 2),
  ...citizens.map((c, i) => live(c.persona.name, (w) => c.turn(w), (turnPeriod * (i + 1)) / citizens.length)),
]);
