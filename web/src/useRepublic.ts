import { useCallback, useEffect, useState } from "react";
import { createObserver, type RawHistory, type World } from "@swap-authority/shared";
import { client, d, isLocal } from "./chain.ts";

/** Published next to the site by the Pages workflow. Without it, the whole history is read from the chain. */
async function snapshot(): Promise<RawHistory> {
  const response = await fetch(`${import.meta.env.BASE_URL}history-${d!.chainId}-${d!.hook}.json`, {
    cache: "no-cache",
  });
  if (!response.ok) throw new Error(`no snapshot (${response.status})`);
  return response.json();
}

const observe = d && createObserver(client, d, 50, isLocal ? undefined : snapshot);

/** The state of the Republic, refreshed for as long as the page is visible. */
export function useRepublic() {
  const [world, setWorld] = useState<World>();
  const [error, setError] = useState(false);

  const refresh = useCallback(async () => {
    if (!observe) return;
    try {
      setWorld(await observe());
      setError(false);
    } catch {
      setError(true);
    }
  }, []);

  useEffect(() => {
    let timer: ReturnType<typeof setTimeout>;
    let stopped = false;
    const loop = async () => {
      if (!document.hidden) await refresh();
      if (!stopped) timer = setTimeout(loop, isLocal ? 1_500 : 4_000);
    };
    void loop();
    return () => {
      stopped = true;
      clearTimeout(timer);
    };
  }, [refresh]);

  return { world, error, refresh };
}
