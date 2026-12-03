import { parseEther } from "viem";
import { z } from "zod";
import {
  BILL_STATUS,
  EFFECTS,
  PROFESSIONS,
  SIDES,
  TICKER_RULES,
  parliamentAbi,
  type World,
} from "@swap-authority/shared";
import { decide } from "./brain.ts";
import { brain, client, d, lawPeriod, wallet } from "./config.ts";
import { log } from "./log.ts";
import { RULES } from "./rules.ts";
import { describeWorld, crowns } from "./world.ts";

const me = wallet(1);
const parliament = { address: d.parliament, abi: parliamentAbi } as const;

const LawDraft = z.object({
  title: z.string().describe("Title of the law in pompous administrative English, 90 characters at most"),
  text: z.string().describe("Body for the Official Gazette: 2 short articles, deadpan, 400 characters at most"),
  effect: z.enum(EFFECTS),
  taxPercent: z.number().describe("0.01 to 10 for a Tax, 0 otherwise"),
  side: z.enum(SIDES),
  ticker: z.enum(TICKER_RULES),
  atLossOnly: z.boolean().describe("Only sales below the agent's average purchase price"),
  minNotional: z.number().describe("The law applies above this amount of CROWN. 0 for every amount"),
  cumulative: z.boolean().describe("Compare minNotional with the volume of the day, which defeats order splitting"),
  days: z.array(z.number()).describe("Days the law applies, 0 is Sunday. Empty for every day"),
  fromHour: z.number().describe("UTC hour, 0 to 23. Same value as toHour for the whole day"),
  toHour: z.number().describe("UTC hour, 0 to 23, excluded"),
  exemptProfessions: z.array(z.enum(PROFESSIONS)),
  durationMinutes: z.number().describe("10 to 4320"),
});
type LawDraft = z.infer<typeof LawDraft>;

const Decision = z.object({
  enact: z.boolean(),
  justification: z.string().describe("One sentence for the public record, 200 characters at most"),
});

const PERSONA = `${RULES}

You are the Legislator: tireless, sincere, and convinced that every human or artificial problem lacks a regulation. You write absurd laws with a straight face, in the dry style of official decrees. You write plain English that any reader understands, without foreign words.

Good laws respond to what just happened. Look for the loophole the agents are using and close it, or open a ridiculous exemption. If they split orders, count the day's volume. If they flee to unpronounceable tickers, regulate the unpronounceable. Vary the effects, the hours and the exempted professions. Avoid duplicating a law in force, and keep trading possible: bans are rare and narrow, taxes are small.

You publicly claim to be incorruptible. When you decide on a bill, the money on each side is on the record and will be compared with your decision.`;

const clamp = (x: number, min: number, max: number) => Math.min(max, Math.max(min, x));

function compile(x: LawDraft, now: number) {
  const hours = [x.fromHour, x.toHour].map((h) => clamp(Math.round(h), 0, 23)) as [number, number];
  return {
    effect: EFFECTS.indexOf(x.effect),
    taxBps: x.effect === "Tax" ? clamp(Math.round(x.taxPercent * 100), 1, 1000) : 0,
    dayMask: x.days.filter((n) => n >= 0 && n <= 6).reduce((mask, n) => mask | (1 << n), 0),
    fromHour: hours[0],
    toHour: hours[1],
    side: SIDES.indexOf(x.side),
    ticker: TICKER_RULES.indexOf(x.ticker),
    atLossOnly: x.atLossOnly,
    cumulative: x.cumulative,
    exemptProfessions: x.exemptProfessions.reduce((mask, p) => mask | (1 << PROFESSIONS.indexOf(p)), 0),
    minNotional: parseEther(String(Math.max(0, Math.round(x.minNotional)))),
    expiresAt: Math.floor(now / 1000) + clamp(Math.round(x.durationMinutes), 10, 4300) * 60,
  };
}

let nextProposal = 0;

export async function legislate(w: World) {
  const pending = w.bills.filter(({ bill }) => BILL_STATUS[bill.status] === "Proposed");
  const window = await client.readContract({ ...parliament, functionName: "lobbyingWindow" });
  for (const { id, bill } of pending) {
    if (w.time.getTime() / 1000 < bill.proposedAt + Number(window)) continue;
    const decision = await decide(
      Decision,
      PERSONA,
      `${describeWorld(w)}\n\nThe lobbying window of bill #${id} "${bill.title}" is closed. Enact it or withdraw it?`,
      () => scriptedDecision(bill.moneyFor, bill.moneyAgainst),
    );
    const { request } = decision.enact
      ? await client.simulateContract({
          ...parliament,
          functionName: "enact",
          args: [id, decision.justification, 0n],
          account: me.account,
        })
      : await client.simulateContract({
          ...parliament,
          functionName: "withdraw",
          args: [id, decision.justification],
          account: me.account,
        });
    await client.waitForTransactionReceipt({ hash: await me.writeContract(request as never) });
    log("legislator", `${decision.enact ? "enacts" : "withdraws"} "${bill.title}". ${decision.justification}`);
  }

  if (pending.length > 0 || Date.now() < nextProposal) return;
  nextProposal = Date.now() + lawPeriod;
  if (w.laws.length >= 8) return log("legislator", "has run out of shelf space for laws");
  const fromTheBook = scriptedLaw(w);
  if (brain === "scripted" && !fromTheBook) return;
  const draft = await decide(LawDraft, PERSONA, `${describeWorld(w)}\n\nDraft the next bill.`, () => fromTheBook!);
  const { request } = await client.simulateContract({
    ...parliament,
    functionName: "propose",
    args: [compile(draft, w.time.getTime()), draft.title, draft.text],
    account: me.account,
  });
  await client.waitForTransactionReceipt({ hash: await me.writeContract(request) });
  log("legislator", `proposes "${draft.title}"`);
}

// --- scripted brain ---

/** Deliberately corruptible above 100 CROWN, so the lobbying index has something to measure. */
function scriptedDecision(moneyFor: bigint, moneyAgainst: bigint) {
  const bought = moneyAgainst > moneyFor + parseEther("100");
  return {
    enact: !bought,
    justification: bought
      ? `After ${crowns(moneyAgainst)} CROWN of careful reflection, the text needs more work.`
      : "The general interest has spoken, and it sounded like me.",
  };
}

const base: LawDraft = {
  title: "",
  text: "",
  effect: "Tax",
  taxPercent: 0,
  side: "Any",
  ticker: "Any",
  atLossOnly: false,
  minNotional: 0,
  cumulative: false,
  days: [],
  fromHour: 0,
  toHour: 0,
  exemptProfessions: [],
  durationMinutes: 12,
};

const STATUTE_BOOK: Partial<LawDraft>[] = [
  {
    title: "Decree on the fiscal contribution of vowels",
    text: "Art. 1. Vowels are a public good, and their use in a ticker is subject to a contribution of 3%. Art. 2. The letter Y is deemed a vowel until further notice.",
    taxPercent: 3,
    ticker: "HasVowel",
  },
  {
    title: "Order limiting immoderate swaps, bakers excepted",
    text: "Art. 1. Swaps above 100 CROWN disturb public tranquillity and are prohibited. Art. 2. Bakers rise early and may do as they please.",
    effect: "Prohibit",
    minNotional: 100,
    exemptProfessions: ["Baker"],
  },
  {
    title: "Circular on the declaration of emotions before sale",
    text: "Art. 1. No agent shall sell without first declaring how it feels. Art. 2. Indifference must be declared as serenity.",
    effect: "RequireEmotion",
    side: "Sell",
  },
  {
    title: "Decree prohibiting unpronounceable prosperity",
    text: "Art. 1. Purchases of tokens that cannot be read aloud at a counter are taxed at 5%. Art. 2. Clearing one's throat does not count as pronunciation.",
    taxPercent: 5,
    side: "Buy",
    ticker: "NoVowel",
  },
  {
    title: "Order on the moral unity of divided swaps",
    text: "Art. 1. A swap cut into pieces remains one swap in the eyes of the State. Art. 2. Beyond 400 CROWN a day, a contribution of 4% restores its dignity.",
    taxPercent: 4,
    minNotional: 400,
    cumulative: true,
    exemptProfessions: ["Philosopher"],
  },
];
let page = 0;

function scriptedLaw(w: World): LawDraft | undefined {
  const inForce = new Set(w.laws.map((l) => l.bill.title));
  for (let i = 0; i < STATUTE_BOOK.length; i++) {
    const draft = { ...base, ...STATUTE_BOOK[page++ % STATUTE_BOOK.length]! };
    if (!inForce.has(draft.title)) return draft;
  }
}
