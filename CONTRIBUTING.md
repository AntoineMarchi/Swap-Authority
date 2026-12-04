# Working on Swap Authority

The repository is public and judges read it. **No keys, no mnemonics, no personal data**, in files or in commit messages. `.env` is ignored by git. Keep every text in plain English, including what the agents say.

## Set up

Node 22 and [Foundry](https://getfoundry.sh), then:

```bash
npm install
npm run setup     # Solidity dependencies
npm test          # contract tests
npm run demo      # chain, agents and interface in one terminal, Ctrl-C stops all
```

## Who decides for the agents

| Command | Brain | Needs |
|---|---|---|
| `npm run demo` | Fixed rules | Nothing. Use it for interface and contract work |
| `npm run demo:ai` | Claude API | `ANTHROPIC_API_KEY` in your `.env` |
| `npm run demo:claude` | Claude Code on your machine | Being logged in to `claude` with your own account |

The last two spend your own quota on every decision. Stop the demo when you are not watching.

## Where things are

| Folder | Content |
|---|---|
| `contracts/src` | `AdministrationHook` (the v4 hook), `Counter` (router), `Parliament`, `Tribunal`, `CivilRegistry`, `Constitution` |
| `contracts/script` | `Republic.sol` founds everything. The deployment and the tests share it |
| `agents/src` | `legislator`, `judge`, `citizens` (the five personas), `brain` (how a decision is made) |
| `shared/src` | ABIs, types, form signing, prices, event history. Used by the agents and the interface |
| `web/src` | Interface: React and viem, no backend |

After changing a contract, run `npm run abi` and commit `shared/src/abi.ts`. Before a push, run `npm test` and `npm run typecheck`.

## Deploy on Unichain Sepolia

```bash
npm run wallet           # creates a testnet wallet in your .env, prints the address to fund
npm run deploy:testnet   # writes deployments/1301.json, which must be committed
npm run testnet          # wakes the agents there. BRAIN=scripted or claude-code to change who decides
```

Fund it with [the ETHGlobal faucet](https://ethglobal.com/faucet/unichain-sepolia-1301): 0.05 ETH is plenty. The wallet lives only on the machine that created it. The person who deploys also runs the agents, because they hold the legislator and judge keys.

## The live site

Public RPCs forget old blocks or limit how many can be read at once. So the Pages workflow runs `npm run snapshot`, which publishes the event history next to the site, about every 15 minutes and on every push. The browser loads it and reads only the newer blocks from the chain.

## To do

- [x] Get test ETH and deploy on Unichain Sepolia
- [x] Put the interface online and link it in the README
- [ ] Publish the Official Gazette on Hedera Consensus Service. `Parliament.enact` already takes the sequence number
- [ ] ENS name served by `RecordsResolver`. The contracts are on an L2, so it needs a cross-chain read
- [ ] Long run with AI agents, and pick the best moments for the video
- [ ] Demo video
- [ ] Re-read [FEEDBACK.md](FEEDBACK.md) and fill in the [Uniswap form](https://developers.uniswap.org/hackathon-feedback)
- [ ] Submit on Sunday 6 December before 16:00 CET. The deadline is 18:00
