import Constants from 'expo-constants';
import * as SecureStore from 'expo-secure-store';
import { createContext, useCallback, useContext, useMemo, useRef, useState, type ReactNode } from 'react';
import { createApi, type Api, type Session } from '@dispatch/shared';
import { duty } from './operator';
import { addressFromDevServer, parseServerAddress } from './serverAddress';

const SESSION_KEY = 'session';
const SERVER_KEY = 'server';

interface SessionContext {
  session: Session | null;
  /** Why the user is back on the login screen. */
  notice: string | null;
  serverUrl: string; // empty until someone enters it
  api: Api;
  signIn(session: Session): void;
  signOut(notice?: string): void;
  setServerUrl(url: string): void;
}

const Context = createContext<SessionContext | null>(null);

export function useSession(): SessionContext {
  const value = useContext(Context);
  if (!value) throw new Error('SessionProvider is missing');
  return value;
}

/** For screens that only exist after the login. */
export function useUser(): Session {
  const { session } = useSession();
  // The session ends a moment before the screen closes, so the last one is kept until then
  const last = useRef(session);
  if (session) last.current = session;
  if (!last.current) throw new Error('This screen needs a signed-in user');
  return last.current;
}

export function SessionProvider({ children }: { children: ReactNode }) {
  const [session, setSession] = useState(readSession);
  const [notice, setNotice] = useState<string | null>(null);
  const [serverUrl, setUrl] = useState(readServerUrl);
  const token = useRef(session?.token ?? null);

  const api = useMemo(() => createApi(serverUrl, () => token.current), [serverUrl]);

  const signIn = useCallback((next: Session) => {
    token.current = next.token;
    SecureStore.setItem(SESSION_KEY, JSON.stringify(next));
    setNotice(null);
    setSession(next);
  }, []);

  const signOut = useCallback((reason?: string) => {
    duty.stop();
    token.current = null;
    SecureStore.deleteItemAsync(SESSION_KEY).catch((error) => console.warn('Could not delete the session', error));
    setNotice(reason ?? null);
    setSession(null);
  }, []);

  const setServerUrl = useCallback((url: string) => {
    SecureStore.setItem(SERVER_KEY, url);
    setUrl(url);
  }, []);

  const value = useMemo(
    () => ({ session, notice, serverUrl, api, signIn, signOut, setServerUrl }),
    [session, notice, serverUrl, api, signIn, signOut, setServerUrl],
  );
  return <Context value={value}>{children}</Context>;
}

export const SESSION_ENDED = 'Your session has ended. Please log in again.';

function read(key: string): string | null {
  try {
    return SecureStore.getItem(key);
  } catch (error) {
    console.warn(`Could not read "${key}"`, error); // for example after restoring a backup on another phone
    return null;
  }
}

function readSession(): Session | null {
  return JSON.parse(read(SESSION_KEY) ?? 'null') as Session | null;
}

function readServerUrl(): string {
  return (
    read(SERVER_KEY) ??
    parseServerAddress(process.env.EXPO_PUBLIC_API_URL ?? '') ??
    addressFromDevServer(Constants.expoConfig?.hostUri)
  );
}
