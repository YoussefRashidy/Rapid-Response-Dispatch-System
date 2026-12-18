import { createContext, useCallback, useContext, useEffect, useMemo, useState, type ReactNode } from 'react';
import { ApiError, connectLive, type Incident, type LiveMessage } from '@dispatch/shared';
import { applyMessage, reportsFrom, withReport, type Reports } from './citizenState';
import { SESSION_ENDED, useSession, useUser } from './session';
import { useForeground } from './useForeground';

interface CitizenContext {
  reports: Reports | null; // null until the first load
  live: boolean;
  /** Shows a new report at once, without waiting for its message. */
  addReport(incident: Incident): void;
}

const Context = createContext<CitizenContext | null>(null);

export function useCitizen(): CitizenContext {
  const value = useContext(Context);
  if (!value) throw new Error('CitizenProvider is missing');
  return value;
}

/** Keeps the citizen's reports up to date while the app is open. */
export function CitizenProvider({ children }: { children: ReactNode }) {
  const { api, serverUrl, signOut } = useSession();
  const { token } = useUser();
  const foreground = useForeground();
  const [reports, setReports] = useState<Reports | null>(null);
  const [live, setLive] = useState(false);

  useEffect(() => {
    if (!foreground) return; // reconnects, and loads again, when the app is back
    let load = 0; // counts the loads, so the answer to an old one is ignored
    let waiting: LiveMessage[] | null = []; // null once the load is done

    const connection = connectLive({
      baseUrl: serverUrl,
      token,
      onReady: () => void reload(),
      onMessage: (message) => {
        if (waiting) waiting.push(message);
        else setReports((current) => current && applyMessage(current, message));
      },
      onDisconnected: () => {
        load++;
        waiting = [];
        setLive(false);
      },
      onInvalidToken: () => signOut(SESSION_ENDED),
    });

    async function reload() {
      const current = ++load;
      try {
        const incidents = await api.myIncidents();
        if (current !== load) return;
        setReports((waiting ?? []).reduce(applyMessage, reportsFrom(incidents)));
        waiting = null;
        setLive(true);
      } catch (error) {
        if (current !== load) return;
        if (error instanceof ApiError && error.status === 401) signOut(SESSION_ENDED);
        else connection.retry();
      }
    }

    return () => {
      load++;
      connection.close();
      setLive(false);
    };
  }, [api, serverUrl, token, foreground, signOut]);

  const addReport = useCallback(
    (incident: Incident) => setReports((current) => withReport(current ?? new Map(), incident)),
    [],
  );
  const value = useMemo(() => ({ reports, live, addReport }), [reports, live, addReport]);
  return <Context value={value}>{children}</Context>;
}
