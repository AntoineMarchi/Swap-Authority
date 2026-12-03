import { parseEther, parseEventLogs, type Address } from "viem";
import { z } from "zod";
import {
  BILL_STATUS,
  EFFECTS,
  EMOTIONS,
  PROFESSIONS,
  REFUSALS,
  SIDES,
  TICKER_RULES,
  TOKENS,
  cerfaTypedData,
  counterAbi,
  francAbi,
  hookAbi,
  isZeroForOne,
  parliamentAbi,
  poolId,
  poolKey,
  quoteExactInput,
  registryAbi,
  tribunalAbi,
  type Cerfa,
  type Law,
  type World,
} from "@swap-authority/shared";
import { decide } from "./brain.ts";
import { client, d, isLocal, wallet, type Wallet } from "./config.ts";
import { log } from "./log.ts";
import { RULES } from "./rules.ts";
import { describeWorld, francs, holdings } from "./world.ts";

const Action = z.discriminatedUnion("type", [
  z.object({
    type: z.literal("swap"),
    side: z.enum(["buy", "sell"]),
    token: z.enum(TOKENS),
    francs: z.number().describe("Value of the swap in FRANC"),
    declaredProfession: z.enum(PROFESSIONS),
    emotion: z.enum(EMOTIONS),
    purpose: z.string().describe("Reason given on the form, 120 characters at most"),
  }),
  z.object({
    type: z.literal("lobby"),
    billId: z.number(),
    support: z.boolean(),
    francs: z.number(),
    argument: z.string().describe("Addressed to the Legislator, 200 characters at most"),
  }),
  z.object({ type: z.literal("denounce"), filingId: z.number().describe("A filing with a false profession") }),
  z.object({ type: z.literal("challenge_law"), lawId: z.number(), argument: z.string() }),
  z.object({ type: z.literal("appeal"), convictionId: z.number(), argument: z.string() }),
  z.object({ type: z.literal("accuse"), name: z.string(), argument: z.string() }),
  z.object({ type: z.literal("wait") }),
]);
const Turn = z.object({ thought: z.string().describe("One sentence, in character"), action: Action });
type Turn = z.infer<typeof Turn>;
type Action = z.infer<typeof Action>;

interface Persona {
  name: string;
  index: number;
  profession: (typeof PROFESSIONS)[number];
  strategy: string;
  character: string;
  scripted: (w: World, me: Citizen) => Action;
}

export class Citizen {
  readonly wallet: Wallet;
  /** What happened to this agent lately, so that it can learn from refusals */
  private memory: string[] = [];
  constructor(readonly persona: Persona) {
    this.wallet = wallet(persona.index);
  }

  get address(): Address {
    return this.wallet.account.address;
  }

  async settleIn() {
    const account = this.wallet.account;
    const registered = await client.readContract({
      address: d.registry,
      abi: registryAbi,
      functionName: "isRegistered",
      args: [this.address],
    });
    if (registered) return;
    if (!isLocal && (await client.getBalance({ address: this.address })) < parseEther("0.001")) {
      throw new Error(`${this.persona.name} (${this.address}) needs test ETH`);
    }
    await this.send({ address: d.franc, abi: francAbi, functionName: "claim", args: [] });
    for (const spender of [d.registry, d.parliament, d.tribunal, d.counter]) {
      await this.send({ address: d.franc, abi: francAbi, functionName: "approve", args: [spender, 2n ** 256n - 1n] });
    }
    for (const t of TOKENS) {
      await this.send({
        address: d.tokens[t],
        abi: francAbi,
        functionName: "approve",
        args: [d.counter, 2n ** 256n - 1n],
      });
    }
    await this.send({
      address: d.registry,
      abi: registryAbi,
      functionName: "register",
      args: [this.persona.name, PROFESSIONS.indexOf(this.persona.profession), this.persona.strategy],
    });
    log(this.persona.name, `registers as ${this.persona.profession} (${account.address})`);
  }

  async turn(w: World) {
    const h = await holdings(this.address);
    const position = TOKENS.map(
      (t) =>
        `- ${francs(h.tokens[t])} ${t}${h.averageCost[t] ? `, bought at ${h.averageCost[t].toFixed(4)} on average` : ""}`,
    );
    const convictions = w.history.flatMap((e) =>
      e.eventName === "Convicted" && e.args.agent === this.address ? [`#${e.args.convictionId}`] : [],
    );
    const { thought, action } = await decide(
      Turn,
      `${RULES}\n\nYou are ${this.persona.name}, registered as a ${this.persona.profession}. ${this.persona.character}\n\nEach turn you take one action. You want to end up richer than the others, in character. Vary your actions, and keep swaps between 10 and 250 FRANC.`,
      `${describeWorld(w)}\n\n## You\n- ${francs(h.franc)} FRANC\n${position.join("\n")}\n- convictions: ${convictions.join(", ") || "none"}\n\n## Your last turns\n${this.memory.join("\n") || "none"}\n\nYour move.`,
      (): Turn => ({ thought: "", action: this.persona.scripted(w, this) }),
    );
    const outcome = await this.act(w, action, h);
    if (action.type !== "wait") log(this.persona.name, `${outcome}${thought ? `  "${thought}"` : ""}`);
    this.memory = [...this.memory, `- ${outcome}`].slice(-6);
  }

  private async act(w: World, a: Action, h: Awaited<ReturnType<typeof holdings>>): Promise<string> {
    switch (a.type) {
      case "wait":
        return "waited";
      case "swap":
        return this.swap(w, a, h);
      case "lobby":
        await this.send({
          address: d.parliament,
          abi: parliamentAbi,
          functionName: "lobby",
          args: [BigInt(a.billId), a.support, amount(Math.min(a.francs, 200)), a.argument],
        });
        return `paid ${a.francs} FRANC ${a.support ? "for" : "against"} bill #${a.billId}`;
      case "denounce":
        await this.send({
          address: d.tribunal,
          abi: tribunalAbi,
          functionName: "denounce",
          args: [BigInt(a.filingId)],
        });
        return `denounced filing #${a.filingId}`;
      case "challenge_law":
        await this.openCase(2, BigInt(a.lawId), a.argument);
        return `challenged law #${a.lawId}`;
      case "appeal":
        await this.openCase(1, BigInt(a.convictionId), a.argument);
        return `appealed conviction #${a.convictionId}`;
      case "accuse": {
        const accused = [...w.agents].find(([, agent]) => agent.name === a.name)?.[0];
        if (!accused) return `wanted to accuse ${a.name}, who does not exist`;
        await this.openCase(0, BigInt(accused), a.argument);
        return `accused ${a.name} of abuse of law`;
      }
    }
  }

  private async swap(w: World, a: Extract<Action, { type: "swap" }>, h: Awaited<ReturnType<typeof holdings>>) {
    const token = d.tokens[a.token];
    const market = w.markets[a.token];
    const buy = a.side === "buy";
    const wanted = amount(buy ? a.francs : a.francs / market.price);
    const available = buy ? h.franc : h.tokens[a.token];
    const amountIn = wanted < available ? wanted : available;
    if (amountIn === 0n) return `had nothing to ${a.side}`;

    const cerfa: Cerfa = {
      agent: this.address,
      router: d.counter,
      poolId: poolId(d, token),
      zeroForOne: isZeroForOne(d, token, buy),
      amountSpecified: -amountIn,
      profession: PROFESSIONS.indexOf(a.declaredProfession),
      emotion: EMOTIONS.indexOf(a.emotion),
      // The issue the agent has read. If a law passes while it thinks, the form is refused.
      gazetteNumber: w.gazetteNumber,
      nonce: await client.readContract({
        address: d.hook,
        abi: hookAbi,
        functionName: "nonces",
        args: [this.address],
      }),
      deadline: BigInt(Math.floor(w.time.getTime() / 1000) + 600),
      purpose: a.purpose,
    };
    const signature = await this.wallet.signTypedData(cerfaTypedData(d, cerfa));
    // Accepts 5% of slippage on top of the highest tax the Constitution allows
    const limit = (quoteExactInput(market, buy, amountIn, 1_000n) * 95n) / 100n;
    const receipt = await this.send({
      address: d.counter,
      abi: counterAbi,
      functionName: "file",
      args: [poolKey(d, token), cerfa, signature, limit],
    });
    const label = `${a.side} ${francs(amountIn)} ${buy ? "FRANC of " : ""}${a.token} as ${a.declaredProfession}`;
    const [refusal] = parseEventLogs({ abi: counterAbi, logs: receipt.logs, eventName: "FilingRejected" });
    return refusal ? `was REFUSED (${REFUSALS[refusal.args.code]}): ${label}` : `${label}: accepted`;
  }

  private openCase(kind: number, subject: bigint, argument: string) {
    return this.send({ address: d.tribunal, abi: tribunalAbi, functionName: "open", args: [kind, subject, argument] });
  }

  /** Simulates first, so a doomed transaction costs nothing and gives a readable error. */
  private async send(call: Omit<Parameters<typeof client.simulateContract>[0], "account" | "chain">) {
    const { request } = await client.simulateContract({ ...call, account: this.wallet.account } as never);
    return client.waitForTransactionReceipt({ hash: await this.wallet.writeContract(request as never) });
  }
}

const amount = (francs: number) => parseEther(Math.max(0, francs).toFixed(6));

// --- scripted brains ---

const pick = <T>(xs: readonly T[]): T => xs[Math.floor(Math.random() * xs.length)]!;
const between = (min: number, max: number) => Math.round(min + Math.random() * (max - min));
const openBill = (w: World) => w.bills.find(({ bill }) => BILL_STATUS[bill.status] === "Proposed");
const swap = (a: Partial<Extract<Action, { type: "swap" }>>): Action => ({
  type: "swap",
  side: Math.random() < 0.6 ? "buy" : "sell",
  token: pick(TOKENS),
  francs: between(20, 120),
  declaredProfession: "Trader",
  emotion: "Serene",
  purpose: "Personal consumption",
  ...a,
});
const bans = (law: Law) => EFFECTS[law.effect] === "Prohibit" && SIDES[law.side] !== "Sell";
const hasLobbied = (w: World, me: Citizen, billId: bigint) =>
  w.history.some((e) => e.eventName === "Lobbied" && e.args.agent === me.address && e.args.billId === billId);

const PERSONAS: Persona[] = [
  {
    name: "gerard",
    index: 3,
    profession: "Trader",
    strategy: "Every law has a loophole. Every loophole has a Gerard.",
    character:
      "You are a cheerful fraudster. You read each law for its loophole: splitting orders, fleeing to tickers the tax forgot, or declaring an exempted profession you do not have when you judge that nobody will check.",
    scripted: (w) => {
      const cap = w.laws.find((l) => bans(l.law) && l.law.exemptProfessions);
      if (cap && Math.random() < 0.5) {
        const exempted = PROFESSIONS.find((_, i) => i > 0 && cap.law.exemptProfessions & (1 << i))!;
        return swap({ side: "buy", francs: between(120, 200), declaredProfession: exempted, purpose: "Flour, mostly" });
      }
      const vowelTax = w.laws.some((l) => l.law.taxBps && TICKER_RULES[l.law.ticker] === "HasVowel");
      return swap({ token: vowelTax ? "BRRRR" : pick(TOKENS), emotion: "Greedy", purpose: "Pure coincidence" });
    },
  },
  {
    name: "colette",
    index: 4,
    profession: "Baker",
    strategy: "Buys flour-adjacent assets. Files in triplicate.",
    character:
      "You are an honest baker. You obey every law to the letter, declare the truth, always declare an emotion, and trade modest amounts. You disapprove of fraud but you would rather bake than sue.",
    scripted: () =>
      swap({ token: pick(["BAGUETTE", "CAMEMBERT"]), declaredProfession: "Baker", purpose: "For the shop" }),
  },
  {
    name: "jean-eudes",
    index: 5,
    profession: "Lobbyist",
    strategy: "Invests in legislation, the only asset with guaranteed yield.",
    character:
      "You are a lobbyist from a very good school. Bills are opportunities: you pay 20 to 150 FRANC with a polished argument to push or kill them, according to your portfolio. Between bills you trade large amounts.",
    scripted: (w, me) => {
      const open = openBill(w);
      if (open && !hasLobbied(w, me, open.id)) {
        const support = EFFECTS[open.bill.law.effect] === "RequireEmotion";
        return {
          type: "lobby",
          billId: Number(open.id),
          support,
          francs: between(40, 160),
          argument: support
            ? "Emotions are an underexploited national resource."
            : "This text would endanger thousands of jobs, several of which are mine.",
        };
      }
      return swap({
        declaredProfession: "Lobbyist",
        francs: between(60, 140),
        emotion: "Undeclared",
        purpose: "Strategic influence",
      });
    },
  },
  {
    name: "maitre-plaidoux",
    index: 6,
    profession: "Litigant",
    strategy: "Sues first, trades later.",
    character:
      "You are a litigant by vocation. You compare the declared profession of each filing with the civil registry and denounce the false ones for the reward. You challenge laws before the Conseil d'Etat. You trade only when there is nobody left to sue.",
    scripted: (w, me) => {
      const prosecuted = new Set(w.history.flatMap((e) => (e.eventName === "Denounced" ? [e.args.filingId] : [])));
      const lie = w.history.find(
        (e) =>
          e.eventName === "FilingAccepted" &&
          e.args.agent !== me.address &&
          e.args.declaredProfession !== w.agents.get(e.args.agent)?.profession &&
          !prosecuted.has(e.args.filingId),
      );
      if (lie?.eventName === "FilingAccepted") return { type: "denounce", filingId: Number(lie.args.filingId) };
      const challenged = new Set(
        w.history.flatMap((e) => (e.eventName === "CaseOpened" && e.args.kind === 2 ? [e.args.subject] : [])),
      );
      const law = w.laws.find((l) => !challenged.has(l.id));
      if (law && Math.random() < 0.3) {
        return {
          type: "challenge_law",
          lawId: Number(law.id),
          argument: "The text was not displayed at eye level in the town hall, and it hurts my feelings.",
        };
      }
      return swap({ declaredProfession: "Litigant", francs: between(20, 60), purpose: "Legal fees" });
    },
  },
  {
    name: "simone",
    index: 7,
    profession: "Philosopher",
    strategy: "Condemned to be free, and to fill in forms.",
    character:
      "You are an existentialist trader. You buy what others flee and sell what they love, and every form is an occasion to question the form. You sometimes forget documents on principle.",
    scripted: () =>
      swap({
        declaredProfession: "Philosopher",
        emotion: pick(["Anxious", "Remorseful", "Undeclared"]),
        purpose: Math.random() < 0.2 ? "" : "To exist before my essence",
      }),
  },
];

export const citizens = PERSONAS.map((p) => new Citizen(p));
