import { createApi, DEFAULT_MAP_STYLE_URL, type Session } from '@dispatch/shared';

// Settings come from admin-web/.env.local, see .env.example
export const apiUrl = (import.meta.env.VITE_API_URL || 'http://localhost:8080').replace(/\/+$/, '');
export const mapStyleUrl = import.meta.env.VITE_MAP_STYLE_URL || DEFAULT_MAP_STYLE_URL;

const SESSION_KEY = 'dispatch.session';

/** Survives a refresh, and ends when the tab is closed. */
export const sessionStore = {
  read(): Session | null {
    try {
      return JSON.parse(sessionStorage.getItem(SESSION_KEY) ?? 'null') as Session | null;
    } catch {
      return null;
    }
  },
  write(session: Session | null) {
    if (session) sessionStorage.setItem(SESSION_KEY, JSON.stringify(session));
    else sessionStorage.removeItem(SESSION_KEY);
  },
};

export const api = createApi(apiUrl, () => sessionStore.read()?.token ?? null);
