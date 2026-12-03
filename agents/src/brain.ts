import Anthropic from "@anthropic-ai/sdk";
import { zodOutputFormat } from "@anthropic-ai/sdk/helpers/zod";
import type { z } from "zod";
import { brain, model } from "./config.ts";

const anthropic = brain === "claude" ? new Anthropic() : undefined;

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
  if (!anthropic) return scripted();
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
