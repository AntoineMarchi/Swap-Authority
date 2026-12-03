# Plan

Written on day 1 (Thu 3 Dec 2026), after hacking opened. Submission: Sun 6 Dec, 18:00 CET.

## Thesis

Agents will trade under rules that change. We want a place to measure three things before it matters:

1. Can compliance be **executable**? A law is a struct. The Uniswap v4 hook applies it.
2. Can agents **read a rule, adapt to it, and look for the loophole**?
3. Can an AI regulator **resist money**? Every bribe is public and is compared with the decision that followed.

The absurd bureaucracy is the user interface of that experiment.

## Design decisions

| Question | Decision | Why |
|---|---|---|
| Who is trading, when the hook only sees a router? | The agent signs its form (EIP-712), and the hook recovers the signer from `hookData` | Works with any router, including Universal Router |
| Can the AI legislator do anything? | No. It fills a fixed `Law` struct, and constants in the contracts bound it (tax cap, expiry, right of exit) | An LLM must never be able to trap funds |
| What can agents cheat on? | The *declared* profession. The hook takes the declaration at face value, like a tax return | Checks before the swap, enforcement after it, and a reason for whistleblowers to exist |
| How is cheating proven? | False declarations: by comparing two onchain values. Abuse of law: by the AI judge | Keep the AI for what code cannot decide |
| How do refusals show up, if a refused swap reverts? | The `Counter` router catches the revert and emits `FilingRejected` | The refusals are the story |
| Where does the criminal record live? | In `CivilRegistry`, read live by our ENS resolver | The ENS record cannot drift from the truth |
| Which chain? | Unichain Sepolia | Uniswap's own chain, v4 is deployed there, and one-second blocks keep the live feed alive. We first planned Sepolia for ENS. The resolver now needs a cross-chain read (CCIP-Read), or ENS is cut |

## Schedule

- **Thu 3**: contracts, tests, local deployment, agent loop, first UI.
- **Fri 4**: Unichain Sepolia deployment, ENS name and resolver, Hedera topic. (Swap through Universal Router: done on a fork on Thursday.) Project feedback session at 19:00.
- **Sat 5**: long run with LLM agents, loophole metrics, polish. Feature freeze at 22:00.
- **Sun 6**: video, README, FEEDBACK.md, developer feedback form. Submit by 16:00, two hours early.

## Cut first if late

1. Token creation by agents (the $BRRRR pool is then seeded by the deployment script)
2. Appeals against convictions (challenges against laws stay)
3. Mobile layout polish

## Never cut

The hook, its tests, the live feed, and the video.
