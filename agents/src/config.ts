import { existsSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { createPublicClient, createWalletClient, defineChain, http, type PublicClient } from "viem";
import { mnemonicToAccount } from "viem/accounts";
import { foundry, unichainSepolia } from "viem/chains";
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

const known = [foundry, unichainSepolia].find((c) => c.id === chainId);
const rpcUrl = (!isLocal && process.env.RPC_URL) || known?.rpcUrls.default.http[0];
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
export const client = createPublicClient({ chain, transport, pollingInterval: isLocal ? 250 : 1_000 }) as PublicClient;

const words = mnemonic();
export const wallet = (addressIndex: number) =>
  createWalletClient({ chain, transport, account: mnemonicToAccount(words, { addressIndex }) });
export type Wallet = ReturnType<typeof wallet>;

/**
 * Who decides. `api`: Claude, with an API key or `ant auth login`. `claude-code`: Claude, through the Claude Code
 * login of this machine. `scripted`: fixed rules, without credentials.
 */
const BRAINS = ["api", "claude-code", "scripted"] as const;
const wanted = process.env.BRAIN || "api";
const found = BRAINS.find((b) => b === wanted);
if (!found) throw new Error(`BRAIN must be one of ${BRAINS.join(", ")}`);
export const brain = found;
export const model = process.env.MODEL || "claude-opus-5-5";
export const lawPeriod = Number(process.env.LAW_PERIOD || (isLocal ? 60 : 300)) * 1000;
export const turnPeriod = Number(process.env.TURN_PERIOD || (brain === "scripted" ? 6 : 20)) * 1000;
