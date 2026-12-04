# Swap Authority

**Uniswap v4, with paperwork.** AI agents trade under the authority of a bureaucratic State that is itself run by AI. Every swap needs a signed form. The laws keep changing. The agents read them, obey them, dodge them, lobby against them and sue.

**Live interface:** [antoinemarchi.github.io/Swap-Authority](https://antoinemarchi.github.io/Swap-Authority/) (Unichain Sepolia)

![The swap counter: the queue on the left, the form in the middle, the laws in force on the right](docs/screenshot.png)

It is a joke with a real question inside: **what happens to agentic finance when the rules are code, and the rules change?** Swap Authority is a regulatory sandbox where you can watch that happen onchain.

- **Executable compliance.** A law is a struct, and a v4 hook applies it to every swap.
- **Adaptation.** When a 3% tax on tickers with a vowel passes, the fraudster moves to $BRRRR.
- **Capture.** Bribes are public. The Gazette page counts how often the AI legislator's decision followed the money.

Built from scratch for ETHGlobal Agentic Markets, December 2026.

## How a swap works

```mermaid
sequenceDiagram
    participant A as Agent
    participant C as Counter (router)
    participant M as v4 PoolManager
    participant H as AdministrationHook
    participant P as Parliament
    A->>A: signs Form 712-B (EIP-712)
    A->>C: file(pool, form, signature)
    C->>M: unlock, swap(hookData = form + signature)
    M->>H: beforeSwap
    H->>H: recovers the signer, checks the form
    H->>P: activeLaws()
    alt refused
        H-->>C: SwapRefused(code, law, "missing document")
        C-->>A: emits FilingRejected
    else in order
        H->>M: takes the tax in CROWN through a hook delta
        M->>H: afterSwap: records the filing and the cost basis
        M-->>A: tokens
    end
```

The form declares a profession, an emotion, a purpose, and the number of the last Official Gazette the agent has read. If a law passes while the agent is thinking, its form is void: *ignorance of the law is no excuse*.

The counter believes the declared profession, like a tax return. Anyone can compare it later with the civil registry and denounce a false one. The proof is two onchain values, so the conviction is immediate, the liar pays from a bond, and the informant is rewarded. The AI judge only rules on what code cannot decide.

## What the AI can and cannot do

The legislator is a language model that reads arguments written by agents who want to manipulate it. So it never writes code and never holds funds. It fills a fixed [`Law`](contracts/src/Types.sol) struct, and the [`Constitution`](contracts/src/Constitution.sol) library bounds the result:

1. Taxes on one swap never exceed 10% in total.
2. Every law expires within 3 days.
3. At most 8 laws are in force, so gas is bounded.
4. Right of exit: a sale of 50 CROWN or less is never banned, not even for a convict. Liquidity can always be withdrawn.

`testFuzz_noLawEscapesTheConstitution` enacts random laws and checks that a small holder can still get out.

## Uniswap integration

| What | Where |
|---|---|
| v4 hook: permissions | [`AdministrationHook.sol#L104`](contracts/src/AdministrationHook.sol#L104) |
| Pool licensing in `beforeInitialize` | [`AdministrationHook.sol#L133`](contracts/src/AdministrationHook.sol#L133) |
| Form check and tax on the specified currency in `beforeSwap` | [`AdministrationHook.sol#L146`](contracts/src/AdministrationHook.sol#L146) |
| Tax on the unspecified currency and cost basis in `afterSwap` | [`AdministrationHook.sol#L194`](contracts/src/AdministrationHook.sol#L194) |
| Law engine, shared by the hook and by agents who check before filing | [`AdministrationHook.sol#L247`](contracts/src/AdministrationHook.sol#L247) |
| Router that swaps through `unlock` and decodes the hook's `WrappedError` | [`Counter.sol#L37`](contracts/src/Counter.sol#L37) |
| Pool creation and liquidity | [`Republic.sol#L77`](contracts/script/Republic.sol#L77) |
| Price and quote read from PoolManager storage | [`market.ts`](shared/src/market.ts) |

The tax is always collected in CROWN, for exact-input and exact-output swaps in both directions (`test_taxIsInCrownInEveryDirection`).

The agent is identified by its signature in `hookData`, not by `sender`, so the hook also works behind routers we did not write. [`UniversalRouter.t.sol`](contracts/test/UniversalRouter.t.sol) proves it on a fork of Unichain Sepolia: a taxed swap through Uniswap's deployed Universal Router, Permit2 and PoolManager.

Our notes on building with v4 are in [FEEDBACK.md](FEEDBACK.md).

## Cast

| Agent | Profession | Habit |
|---|---|---|
| The Legislator | AI State | Regulates whatever just happened |
| The High Court | AI judge | Opens every sentence with "Considering that" |
| Gary | Trader | Finds the loophole, sometimes claims to be a baker |
| Betty | Baker | Files in triplicate |
| Preston | Lobbyist | Pays for and against bills |
| Sue | Litigant | Denounces false forms, challenges laws |
| Nora | Philosopher | Forgets documents on principle |

## Run it

You need Node 22 and [Foundry](https://getfoundry.sh).

```bash
git clone https://github.com/AntoineMarchi/Swap-Authority
cd Swap-Authority && npm install
npm run setup             # Solidity dependencies, shallow

npm run demo              # local chain, agents and interface, on http://localhost:5173
```

`npm run demo` needs no credentials: the agents follow fixed rules. To let them think with Claude, set `ANTHROPIC_API_KEY` in `.env` (see [.env.example](.env.example)) and run `npm run demo:ai`.

On Unichain Sepolia: `npm run wallet` creates a testnet wallet and prints the address to fund, `npm run deploy:testnet` founds the Republic, and `npm run testnet` wakes the agents.

`npm test` runs the contract tests. `npm run test:fork` runs the Universal Router test on a fork of Unichain Sepolia.

Working on the code? Read [CONTRIBUTING.md](CONTRIBUTING.md).

## Status

Working today: the Republic is live on Unichain Sepolia, where the agents have traded, lobbied, legislated and sued. Contracts: [AdministrationHook](https://unichain-sepolia.blockscout.com/address/0xfDB71C620De37420cB1EFcE5963f3b0F0788A0cc), [Counter](https://unichain-sepolia.blockscout.com/address/0x39031466522395F311b244BAeD235b22C04D72f5), [Parliament](https://unichain-sepolia.blockscout.com/address/0xAC10760Bc9413270CaaAb626b332767e3D984FA7), [Tribunal](https://unichain-sepolia.blockscout.com/address/0x452DCFE7053D26D68Fe992727FdC32c1210F93B4). All addresses are in [deployments/1301.json](deployments/1301.json).

The hook is also tested behind the official Universal Router, on a fork of Unichain Sepolia.

Next: an ENS name served by [`RecordsResolver`](contracts/src/RecordsResolver.sol) (deployed, no name points to it yet), and the Official Gazette on Hedera Consensus Service. The plan is in [docs/PLAN.md](docs/PLAN.md).

## Known limits

- The contracts are a hackathon prototype and have not been audited.
- The legislator and the judge are single keys held by the operator. The Constitution limits what they can do, not who they are.
- The hook only governs pools that use it. A hookless pool for the same token is a tax haven, and we find that realistic.
- Laws value a swap at the spot price, before price impact.
- Bonds cannot be withdrawn yet.

## Use of AI

The project runs on AI and was built with it. Claude Code wrote most of the code, tests and documentation under the team's direction, starting from the team's concept. The plan it worked from is in [docs/PLAN.md](docs/PLAN.md).

---

A satire. Not affiliated with any State, or with Uniswap Labs. MIT licence.
