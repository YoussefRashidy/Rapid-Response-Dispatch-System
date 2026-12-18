import type { FeedPage, Incident, MyUnit, NewAccount, NewReport, Place, Route, Session, Stats, Unit } from './types';

export class ApiError extends Error {
  /** status is 0 when the server could not be reached. */
  constructor(
    readonly status: number,
    message: string,
    readonly fields: Record<string, string> = {},
  ) {
    super(message);
  }
}

const TIMEOUT_MS = 15_000;

/** The REST calls. `token` is read on every call, so it can change after a login. */
export function createApi(baseUrl: string, token: () => string | null) {
  async function request<T>(method: 'GET' | 'POST', path: string, body?: unknown): Promise<T> {
    const headers: Record<string, string> = {};
    const currentToken = token();
    if (currentToken) headers.Authorization = `Bearer ${currentToken}`;
    if (body !== undefined) headers['Content-Type'] = 'application/json';

    const timeout = new AbortController();
    const timer = setTimeout(() => timeout.abort(), TIMEOUT_MS);
    try {
      const response = await fetch(baseUrl + path, {
        method,
        headers,
        body: body === undefined ? undefined : JSON.stringify(body),
        signal: timeout.signal,
      });
      const text = await response.text();
      if (!response.ok) {
        throw errorFrom(response.status, text);
      }
      return (text ? JSON.parse(text) : null) as T;
    } catch (error) {
      if (error instanceof ApiError) throw error;
      throw new ApiError(0, 'Could not reach the server');
    } finally {
      clearTimeout(timer);
    }
  }

  return {
    login: (email: string, password: string) => request<Session>('POST', '/api/auth/login', { email, password }),
    signUp: (account: NewAccount) => request<Session>('POST', '/api/auth/signup', account),

    report: (report: NewReport) =>
      request<Incident>('POST', '/api/incidents', { ...report, ...rounded(report) }),
    myIncidents: () => request<Incident[]>('GET', '/api/incidents/mine'),
    /** Fails with 409 when no unit is on the way. */
    route: (incidentId: number) => request<Route>('GET', `/api/incidents/${incidentId}/route`),

    myUnit: () => request<MyUnit>('GET', '/api/operators/me'),
    /** Null when the operator has no active incident. */
    mission: () => request<Incident | null>('GET', '/api/operators/me/mission'),
    goOnDuty: (place: Place) => request<unknown>('POST', '/api/operators/me/duty/on', rounded(place)),
    /** A busy operator goes off duty after the current mission. */
    goOffDuty: () => request<unknown>('POST', '/api/operators/me/duty/off'),
    /** Fails with 409 when the operator is off duty. */
    sendLocation: (place: Place) => request<unknown>('POST', '/api/operators/me/location', rounded(place)),
    arrive: () => request<unknown>('POST', '/api/operators/me/arrive'),
    resolve: () => request<unknown>('POST', '/api/operators/me/resolve'),

    activeIncidents: () => request<Incident[]>('GET', '/api/admin/incidents/active'),
    units: () => request<Unit[]>('GET', '/api/admin/operators'),
    stats: () => request<Stats>('GET', '/api/admin/stats'),
    feed: (before?: string) =>
      request<FeedPage>('GET', `/api/admin/feed?limit=50${before ? `&before=${encodeURIComponent(before)}` : ''}`),
  };
}

export type Api = ReturnType<typeof createApi>;

/** The server refuses more than six decimals. */
function rounded({ latitude, longitude }: Place): Place {
  return { latitude: Math.round(latitude * 1e6) / 1e6, longitude: Math.round(longitude * 1e6) / 1e6 };
}

function errorFrom(status: number, text: string): ApiError {
  try {
    const { message, fields } = JSON.parse(text) as { message?: string; fields?: Record<string, string> };
    return new ApiError(status, message || `Request failed (${status})`, fields ?? {});
  } catch {
    return new ApiError(status, `Request failed (${status})`);
  }
}
