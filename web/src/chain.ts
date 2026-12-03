import {
  createPublicClient,
  createWalletClient,
  custom,
  http,
  type Account,
  type PublicClient,
  type WalletClient,
} from "viem";
import { generatePrivateKey, privateKeyToAccount } from "viem/accounts";
import { foundry, sepolia } from "viem/chains";
import type { Deployment } from "@swap-authority/shared";

const files = import.meta.glob<Deployment>("../../deployments/*.json", { eager: true, import: "default" });
const deployments = new Map(Object.values(files).map((x) => [x.chainId, x]));

// In development, the local chain comes first. A build only knows the public one.
const order = import.meta.env.DEV ? [foundry, sepolia] : [sepolia, foundry];
export const chain = order.find((c) => deployments.has(c.id)) ?? foundry;
export const d = deployments.get(chain.id);
export const isLocal = chain.id === foundry.id;

const transport = http(isLocal ? undefined : import.meta.env.VITE_RPC_URL, { batch: true });
export const client = createPublicClient({ chain, transport, pollingInterval: isLocal ? 500 : 4_000 }) as PublicClient;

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
  if ((await wallet.getChainId()) !== chain.id) await wallet.switchChain({ id: chain.id });
  return createWalletClient({ chain, transport: custom(ethereum), account: address! });
}
