import { useEffect, useState } from 'react';
import type { Route } from '@dispatch/shared';
import { useSession } from './session';

const REFRESH_MS = 10_000;

/** The way and arrival time of the unit, refreshed while it moves. Null when there is none. */
export function useRoute(incidentId: number | null): Route | null {
  const { api } = useSession();
  const [route, setRoute] = useState<Route | null>(null);

  useEffect(() => {
    if (incidentId === null) return;
    let stopped = false;
    let timer: ReturnType<typeof setTimeout>;
    async function load(id: number) {
      try {
        const next = await api.route(id);
        if (!stopped) setRoute(next);
      } catch {
        // The last one stays. The unit may have just arrived, or the next try works
      }
      if (!stopped) timer = setTimeout(() => void load(id), REFRESH_MS);
    }
    void load(incidentId);
    return () => {
      stopped = true;
      clearTimeout(timer);
    };
  }, [api, incidentId]);

  return route?.incidentId === incidentId ? route : null;
}
