import { useCallback, useEffect, useState } from "react";
import { createObserver, type World } from "@swap-authority/shared";
import { client, d, isLocal } from "./chain.ts";

const observe = d && createObserver(client, d, 50);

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
      if (!stopped) timer = setTimeout(loop, isLocal ? 1_500 : 12_000);
    };
    void loop();
    return () => {
      stopped = true;
      clearTimeout(timer);
    };
  }, [refresh]);

  return { world, error, refresh };
}
