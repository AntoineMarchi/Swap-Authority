import {
  createPublicClient,
  createWalletClient,
  custom,
  fallback,
  http,
  type Account,
  type PublicClient,
  type WalletClient,
} from "viem";
import { generatePrivateKey, privateKeyToAccount } from "viem/accounts";
import { foundry, unichainSepolia } from "viem/chains";
import type { Deployment } from "@swap-authority/shared";

const files = import.meta.glob<Deployment>("../../deployments/*.json", { eager: true, import: "default" });
const deployments = new Map(Object.values(files).map((x) => [x.chainId, x]));

// `npm run dev` shows the local chain and a build shows the public one, unless VITE_CHAIN_ID says otherwise.
const chainId = Number(import.meta.env.VITE_CHAIN_ID || (import.meta.env.DEV ? foundry.id : unichainSepolia.id));
export const chain = [foundry, unichainSepolia].find((c) => c.id === chainId) ?? foundry;
export const d = deployments.get(chain.id);
export const isLocal = chain.id === foundry.id;

// The first one is fast but forgets old blocks. The second one remembers but limits the rate.
const PUBLIC_RPCS = ["https://unichain-sepolia-rpc.publicnode.com", "https://sepolia.unichain.org"];
const transport = isLocal
  ? http(undefined, { batch: true })
  : fallback(PUBLIC_RPCS.map((url) => http(url, { batch: true })));
export const client = createPublicClient({ chain, transport, pollingInterval: isLocal ? 500 : 1_000 }) as PublicClient;

export type Wallet = WalletClient & { account: Account };

/** On the local chain, a throwaway key lives in the browser and gets free gas. Elsewhere, the browser wallet signs. */
export async function connect(): Promise<Wallet> {
  if (isLocal) {
    const stored = localStorage.getItem("local-visitor-key") as `0x${string}` | null;
    const key = stored ?? generatePrivateKey();
    localStorage.setItem("local-visitor-key", key);
    const account = privateKeyToAccount(key);
    await client.request({ method: "anvil_setBalance", params: [account.address, "0x8ac7230489e80000"] } as never);
    return createWalletClient({ chain, transport, account });
  }
  const ethereum = (window as { ethereum?: Parameters<typeof custom>[0] }).ethereum;
  if (!ethereum) throw new Error("No browser wallet found. Install one to file a form.");
  const wallet = createWalletClient({ chain, transport: custom(ethereum) });
  const [address] = await wallet.requestAddresses();
  if ((await wallet.getChainId()) !== chain.id) {
    // Wallets that have never seen the chain refuse to switch to it
    await wallet.switchChain({ id: chain.id }).catch(async () => {
      await wallet.addChain({ chain });
      await wallet.switchChain({ id: chain.id });
    });
  }
  return createWalletClient({ chain, transport: custom(ethereum), account: address! });
}
