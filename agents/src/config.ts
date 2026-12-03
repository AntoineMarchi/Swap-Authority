import { existsSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { createPublicClient, createWalletClient, defineChain, http, type PublicClient } from "viem";
import { mnemonicToAccount } from "viem/accounts";
import { foundry, sepolia } from "viem/chains";
import type { Deployment } from "@swap-authority/shared";

const root = new URL("../../", import.meta.url);
const envFile = fileURLToPath(new URL(".env", root));
if (existsSync(envFile)) process.loadEnvFile(envFile);

const chainId = Number(process.env.CHAIN_ID || 31337);
export const isLocal = chainId === foundry.id;

function mnemonic(): string {
  if (isLocal) return "test test test test test test test test test test test junk";
  if (!process.env.MNEMONIC) throw new Error("MNEMONIC is required outside the local chain, see .env.example");
  return process.env.MNEMONIC;
}

const deploymentFile = new URL(`deployments/${chainId}.json`, root);
if (!existsSync(deploymentFile)) throw new Error(`No deployment for chain ${chainId}. Run \`npm run local\` first.`);
export const d: Deployment = JSON.parse(readFileSync(deploymentFile, "utf8"));

const known = isLocal ? foundry : chainId === sepolia.id ? sepolia : undefined;
const rpcUrl = process.env.RPC_URL || known?.rpcUrls.default.http[0];
if (!rpcUrl) throw new Error("RPC_URL is required for this chain");
export const chain =
  known ??
  defineChain({
    id: chainId,
    name: `Chain ${chainId}`,
    nativeCurrency: { name: "Ether", symbol: "ETH", decimals: 18 },
    rpcUrls: { default: { http: [rpcUrl] } },
  });

const transport = http(rpcUrl);
export const client = createPublicClient({ chain, transport, pollingInterval: isLocal ? 250 : 4_000 }) as PublicClient;

const words = mnemonic();
export const wallet = (addressIndex: number) =>
  createWalletClient({ chain, transport, account: mnemonicToAccount(words, { addressIndex }) });
export type Wallet = ReturnType<typeof wallet>;

/** `claude` asks the model for every decision. `scripted` runs fixed rules, for tests without credentials. */
export const brain = process.env.BRAIN === "scripted" ? "scripted" : "claude";
export const model = process.env.MODEL || "claude-opus-5-5";
export const lawPeriod = Number(process.env.LAW_PERIOD || (isLocal ? 60 : 600)) * 1000;
export const turnPeriod = Number(process.env.TURN_PERIOD || (isLocal ? 6 : 60)) * 1000;
