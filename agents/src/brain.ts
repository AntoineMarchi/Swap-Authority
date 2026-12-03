import { execFile } from "node:child_process";
import { tmpdir } from "node:os";
import Anthropic from "@anthropic-ai/sdk";
import { zodOutputFormat } from "@anthropic-ai/sdk/helpers/zod";
import type { z } from "zod";
import { brain, model } from "./config.ts";

const anthropic = brain === "api" ? new Anthropic() : undefined;

/**
 * One decision: a persona, a view of the world, and a schema the answer must fit.
 * With BRAIN=scripted, `scripted` decides instead. A failed call to Claude never falls back to the script:
 * the agent skips its turn, so what is onchain is always the work of the brain that was announced.
 */
export async function decide<T extends z.ZodType>(
  schema: T,
  persona: string,
  world: string,
  scripted: () => z.infer<T>,
): Promise<z.infer<T>> {
  if (brain === "scripted") return scripted();
  if (!anthropic) return schema.parse(await askClaudeCode(zodOutputFormat(schema).schema, persona, world));
  const response = await anthropic.messages.parse({
    model,
    max_tokens: 16_000,
    output_config: { effort: "low", format: zodOutputFormat(schema) },
    system: [{ type: "text", text: persona, cache_control: { type: "ephemeral" } }],
    messages: [{ role: "user", content: world }],
  });
  if (response.stop_reason === "refusal") throw new Error("the model declined");
  if (!response.parsed_output) throw new Error(`no decision (${response.stop_reason})`);
  return response.parsed_output;
}

/** Same question, asked through the Claude Code login of whoever runs the agents. No tools, no files, no memory. */
function askClaudeCode(schema: object, persona: string, world: string): Promise<unknown> {
  const args = ["-p", "--safe-mode", "--tools", "", "--no-session-persistence", "--output-format", "json"];
  args.push("--model", model, "--effort", "low", "--system-prompt", persona, "--json-schema", JSON.stringify(schema));
  // A key in the environment would be billed instead of the login. The wallet mnemonic is none of its business.
  const { ANTHROPIC_API_KEY: _key, MNEMONIC: _mnemonic, ...env } = process.env;
  return new Promise((resolve, reject) => {
    const child = execFile("claude", args, { cwd: tmpdir(), env, timeout: 45_000, maxBuffer: 1e7 }, (error, stdout) => {
      try {
        const answer = JSON.parse(stdout);
        if (answer.is_error || !answer.structured_output) throw new Error(answer.result || answer.subtype);
        resolve(answer.structured_output);
      } catch (e) {
        reject(stdout ? e : new Error(`claude did not answer${error?.code ? ` (${error.code})` : ""}`));
      }
    });
    child.stdin?.on("error", () => {});
    child.stdin?.end(world);
  });
}
