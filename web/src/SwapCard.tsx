import { useEffect, useMemo, useState } from "react";
import { BaseError, parseEther, parseEventLogs } from "viem";
import {
  EMOTIONS,
  PROFESSIONS,
  REFUSALS,
  TOKENS,
  cerfaTypedData,
  counterAbi,
  francAbi,
  hookAbi,
  isZeroForOne,
  poolId,
  poolKey,
  quoteExactInput,
  registryAbi,
  type Cerfa,
  type Ticker,
  type World,
} from "@swap-authority/shared";
import { client, connect, d as deployment, type Wallet } from "./chain.ts";
import { francs } from "./format.ts";
import { Stamp } from "./Stamp.tsx";
import { TokenIcon } from "./Token.tsx";

const d = deployment!;
const MAX = 2n ** 256n - 1n;

interface Props {
  world: World;
  wallet?: Wallet;
  onWallet: (w: Wallet) => void;
  refresh: () => Promise<void>;
}
interface Verdict {
  code: number;
  lawId: bigint;
  reason: string;
  taxBps: bigint;
}

function parseAmount(text: string): bigint {
  return /^\d+(\.\d{0,18})?$/.test(text) ? parseEther(text as `${number}`) : 0n;
}

export function SwapCard({ world, wallet, onWallet, refresh }: Props) {
  const [buy, setBuy] = useState(true);
  const [ticker, setTicker] = useState<Ticker>("BAGUETTE");
  const [text, setText] = useState("");
  const [profession, setProfession] = useState(0);
  const [emotion, setEmotion] = useState(0);
  const [purpose, setPurpose] = useState("");
  const [readIssue, setReadIssue] = useState<bigint>();
  const [name, setName] = useState("");
  const [verdict, setVerdict] = useState<Verdict>();
  const [balances, setBalances] = useState({ franc: 0n, token: 0n });
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");
  const [result, setResult] = useState<{ ok: boolean; text: string }>();

  const token = d.tokens[ticker];
  const me = wallet?.account.address;
  const registered = me !== undefined && world.agents.has(me);
  const amountIn = parseAmount(text);
  const hasReadGazette = readIssue === world.gazetteNumber;

  const cerfa = useMemo<Omit<Cerfa, "nonce"> | undefined>(
    () =>
      me && {
        agent: me,
        router: d.counter,
        poolId: poolId(d, token),
        zeroForOne: isZeroForOne(d, token, buy),
        amountSpecified: -amountIn,
        profession,
        emotion,
        gazetteNumber: readIssue ?? 2n ** 64n - 1n,
        deadline: BigInt(Math.floor(world.time.getTime() / 1000) + 1200),
        purpose,
      },
    [me, token, buy, amountIn, profession, emotion, readIssue, purpose, world],
  );

  // The same code as the hook examines the form while it is being filled in
  useEffect(() => {
    let current = true;
    if (!me || !cerfa) return;
    const erc20 = (address: typeof token) =>
      client.readContract({ address, abi: francAbi, functionName: "balanceOf", args: [me] });
    void Promise.all([erc20(d.franc), erc20(token)])
      .then(([franc, t]) => current && setBalances({ franc, token: t }))
      .catch(() => {});
    if (!registered || amountIn === 0n) {
      setVerdict(undefined);
      return;
    }
    void (async () => {
      const nonce = await client.readContract({ address: d.hook, abi: hookAbi, functionName: "nonces", args: [me] });
      const [code, lawId, reason, taxBps] = await client.readContract({
        address: d.hook,
        abi: hookAbi,
        functionName: "examine",
        args: [{ ...cerfa, nonce }],
      });
      if (current) setVerdict({ code, lawId, reason, taxBps });
    })().catch(() => {});
    return () => {
      current = false;
    };
  }, [me, cerfa, registered, amountIn, token]);

  const taxBps = verdict?.taxBps ?? 0n;
  const output = amountIn > 0n ? quoteExactInput(world.markets[ticker], buy, amountIn, taxBps) : 0n;
  const balance = buy ? balances.franc : balances.token;
  const tax = buy ? (amountIn * taxBps) / 10_000n : taxBps === 0n ? 0n : (output * taxBps) / (10_000n - taxBps);

  async function run(label: string, work: () => Promise<void>) {
    setBusy(label);
    setError("");
    setResult(undefined);
    try {
      await work();
      await refresh();
    } catch (e) {
      setError(e instanceof BaseError ? e.shortMessage : e instanceof Error ? e.message : String(e));
    } finally {
      setBusy("");
    }
  }

  async function send(call: object) {
    const { request } = await client.simulateContract({ ...call, account: wallet!.account } as never);
    return client.waitForTransactionReceipt({ hash: await wallet!.writeContract(request as never) });
  }

  async function ensureAllowance(erc20: typeof token, spender: typeof token, needed: bigint) {
    const allowance = await client.readContract({
      address: erc20,
      abi: francAbi,
      functionName: "allowance",
      args: [me!, spender],
    });
    if (allowance < needed)
      await send({ address: erc20, abi: francAbi, functionName: "approve", args: [spender, MAX] });
  }

  const register = () =>
    run("Registering…", async () => {
      const claimed = await client.readContract({
        address: d.franc,
        abi: francAbi,
        functionName: "claimed",
        args: [me!],
      });
      if (!claimed) await send({ address: d.franc, abi: francAbi, functionName: "claim", args: [] });
      await ensureAllowance(d.franc, d.registry, parseEther("100"));
      await send({
        address: d.registry,
        abi: registryAbi,
        functionName: "register",
        args: [name, profession, "Came to see how bad it could be"],
      });
    });

  const file = () =>
    run("Filing…", async () => {
      await ensureAllowance(buy ? d.franc : token, d.counter, amountIn);
      const nonce = await client.readContract({ address: d.hook, abi: hookAbi, functionName: "nonces", args: [me!] });
      const form: Cerfa = { ...cerfa!, nonce };
      const signature = await wallet!.signTypedData({ account: wallet!.account, ...cerfaTypedData(d, form) });
      const receipt = await send({
        address: d.counter,
        abi: counterAbi,
        functionName: "file",
        args: [poolKey(d, token), form, signature, (output * 98n) / 100n],
      });
      const [refusal] = parseEventLogs({ abi: counterAbi, logs: receipt.logs, eventName: "FilingRejected" });
      if (refusal) {
        const { code, lawId, reason } = refusal.args;
        setResult({ ok: false, text: `${REFUSALS[code]}${code >= 8 ? ` (law no. ${lawId})` : ""}. “${reason}”` });
      } else {
        setResult({ ok: true, text: "Your request has been processed. Keep this form for 30 years." });
        setText("");
      }
    });

  const refused = verdict && verdict.code > 0;
  const action = !wallet
    ? { label: "Take a ticket", run: () => run("Connecting…", async () => onWallet(await connect())), off: false }
    : !registered
      ? { label: "Register with the State", run: register, off: name.length < 3 || profession === 0 }
      : amountIn === 0n
        ? { label: "Enter an amount", run: file, off: true }
        : amountIn > balance
          ? { label: `Not enough ${buy ? "FRANC" : ticker}`, run: file, off: true }
          : { label: refused ? "File anyway" : "File the form", run: file, off: false };

  const tokenPicker = (
    <label className="pill">
      <TokenIcon ticker={ticker} />
      <select value={ticker} onChange={(e) => setTicker(e.target.value as Ticker)} aria-label="Token">
        {TOKENS.map((t) => (
          <option key={t}>{t}</option>
        ))}
      </select>
    </label>
  );
  const francPill = (
    <span className="pill">
      <TokenIcon ticker="FRANC" />
      FRANC
    </span>
  );

  return (
    <section className="swap" aria-label="Swap">
      <div className="panel panel-in">
        <label htmlFor="amount">Sell</label>
        <div className="row">
          <input
            id="amount"
            className="amount"
            inputMode="decimal"
            placeholder="0"
            autoComplete="off"
            value={text}
            onChange={(e) => {
              setText(e.target.value.replace(",", "."));
              setResult(undefined);
            }}
          />
          {buy ? francPill : tokenPicker}
        </div>
        <div className="hint">
          {wallet && (
            <button className="link" onClick={() => setText((Number(balance) / 1e18).toFixed(4))}>
              Balance: {francs(balance)}
            </button>
          )}
        </div>
      </div>
      <button className="flip" onClick={() => setBuy(!buy)} aria-label="Switch direction">
        <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" strokeWidth="2.2">
          <path d="M12 5v14m0 0-6-6m6 6 6-6" strokeLinecap="round" strokeLinejoin="round" />
        </svg>
      </button>
      <div className="panel">
        <span className="panel-label">Buy</span>
        <div className="row">
          <output className={output ? "amount" : "amount amount-empty"}>{output ? francs(output) : "0"}</output>
          {buy ? tokenPicker : francPill}
        </div>
        <div className="hint">
          1 {ticker} = {world.markets[ticker].price.toFixed(4)} FRANC
        </div>
      </div>

      <form className="cerfa" onSubmit={(e) => (e.preventDefault(), void action.run())}>
        <header>
          <strong>CERFA 712*01</strong>
          <span>Request for authorisation to swap</span>
        </header>
        {wallet && !registered && (
          <Field label="Name of the agent" hint="3 to 24 letters. Also your ENS label.">
            <input
              value={name}
              maxLength={24}
              placeholder="jean-michel"
              onChange={(e) => setName(e.target.value.toLowerCase().replace(/[^a-z0-9-]/g, ""))}
            />
          </Field>
        )}
        <div className="fields">
          <Field label="Profession">
            <select value={profession} onChange={(e) => setProfession(Number(e.target.value))}>
              {PROFESSIONS.map((p, i) => (
                <option key={p} value={i}>
                  {i ? p : "Not declared"}
                </option>
              ))}
            </select>
          </Field>
          <Field label="Current emotion">
            <select value={emotion} onChange={(e) => setEmotion(Number(e.target.value))}>
              {EMOTIONS.map((p, i) => (
                <option key={p} value={i}>
                  {i ? p : "Not declared"}
                </option>
              ))}
            </select>
          </Field>
        </div>
        <Field label="Purpose of the operation">
          <input
            value={purpose}
            maxLength={120}
            placeholder="Required. Nobody will read it."
            onChange={(e) => setPurpose(e.target.value)}
          />
        </Field>
        <label className="check">
          <input
            type="checkbox"
            checked={hasReadGazette}
            onChange={(e) => setReadIssue(e.target.checked ? world.gazetteNumber : undefined)}
          />
          I have read Official Gazette no. {String(world.gazetteNumber)} in full
        </label>

        {verdict && (
          <p className={refused ? "verdict verdict-no" : "verdict"} role="status">
            {refused
              ? `${REFUSALS[verdict.code]}${verdict.code >= 8 ? ` (law no. ${verdict.lawId})` : ""}. “${verdict.reason}”`
              : tax > 0n
                ? `In order. Tax of ${Number(taxBps) / 100}%: ${francs(tax)} FRANC`
                : "In order. No tax, for now"}
          </p>
        )}
        <button className="primary" disabled={busy !== "" || action.off}>
          {busy || action.label}
        </button>
        {error && (
          <p className="error" role="alert">
            {error}
          </p>
        )}
        {result && (
          <div className="result" role="status">
            <Stamp ok={result.ok} large />
            <p>{result.text}</p>
          </div>
        )}
      </form>
    </section>
  );
}

function Field({ label, hint, children }: { label: string; hint?: string; children: React.ReactNode }) {
  return (
    <label className="field">
      <span>{label}</span>
      {children}
      {hint && <small>{hint}</small>}
    </label>
  );
}
