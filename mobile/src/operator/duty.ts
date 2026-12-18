import { ApiError, connectLive, isOutdated, type Api, type Incident, type LiveConnection, type MyUnit, type Place } from '@dispatch/shared';

export interface Account {
  api: Api;
  serverUrl: string;
  token: string;
  onSessionEnded(): void;
}

/** What the operator sees. A change makes a new object. */
export interface DutyState {
  unit: MyUnit | null; // null until the first load
  mission: Incident | null;
  live: boolean;
  position: Place | null; // only while on duty
  sharing: 'off' | 'searching' | 'on' | 'failed'; // failed: the phone does not give a location
}

/** The parts of the phone this needs, so the rules can be tested without one. */
export interface Phone {
  /** Reports the position every few seconds, also with the screen off, until stopSharing(). */
  startSharing(onPosition: (place: Place) => void, onError: () => void): Promise<void>;
  stopSharing(): Promise<void>;
  inForeground(): boolean;
  showAssignment(mission: Incident): void;
  clearAssignments(): void;
}

const SEND_EVERY_MS = 3_000;
const EARLY_MS = 500; // positions do not come at exact times
const SENDING_TOO_LONG_MS = 10_000;
const POSITION_LOST_MS = 12_000; // dispatch skips units after 15 seconds
const CHECK_EVERY_MS = 30_000;

const empty: DutyState = { unit: null, mission: null, live: false, position: null, sharing: 'off' };

/**
 * The operator's connection, location and missions. It lives outside the screens because it must keep working
 * while none is shown. Android stops timers then, so everything that repeats is driven by the positions.
 */
export function createDuty(phone: Phone, connect = connectLive) {
  let state = empty;
  let account: Account | null = null;
  let connection: LiveConnection | null = null;
  let generation = 0; // counts changes, so the answer to an older load is ignored
  let sentAt = 0;
  let sending = false;
  let checkedAt = 0;
  let positionAt = 0;
  let watch: ReturnType<typeof setInterval> | undefined;
  let knownMission: number | null = null;
  const listeners = new Set<() => void>();

  function set(changes: Partial<DutyState>) {
    state = { ...state, ...changes };
    for (const listener of listeners) listener();
  }

  function setMission(mission: Incident | null) {
    if (mission && mission.id === state.mission?.id && isOutdated(mission, state.mission)) return;
    if (mission?.id !== knownMission) {
      knownMission = mission?.id ?? null;
      if (!mission) phone.clearAssignments();
      else if (!phone.inForeground()) phone.showAssignment(mission);
    }
    set({ mission });
  }

  async function load() {
    const user = account;
    if (!user) return;
    const current = ++generation;
    checkedAt = Date.now();
    const [unit, mission] = await Promise.all([user.api.myUnit(), user.api.mission()]);
    if (current !== generation) return;
    setMission(mission);
    set({ unit });
    if (unit.status === 'OFF_DUTY') await stopSharing();
    else await startSharing();
  }

  /** Loads without an error for the user: reconnecting repeats it. */
  async function check(): Promise<boolean> {
    try {
      await load();
      return true;
    } catch (error) {
      if (!sessionEnded(error)) connection?.retry();
      return false;
    }
  }

  function sessionEnded(error: unknown): boolean {
    if (!(error instanceof ApiError)) throw error;
    if (error.status !== 401) return false;
    account?.onSessionEnded();
    return true;
  }

  async function startSharing() {
    if (state.sharing === 'on' || state.sharing === 'searching') return;
    set({ sharing: 'searching' });
    positionAt = Date.now();
    clearInterval(watch);
    watch = setInterval(() => {
      if (Date.now() - positionAt > POSITION_LOST_MS) set({ sharing: 'failed' });
    }, 1000);
    try {
      await phone.startSharing(onPosition, () => set({ sharing: 'failed' }));
      if (!account) await phone.stopSharing(); // logged out meanwhile
    } catch (error) {
      console.warn('Could not share the location', error);
      set({ sharing: 'failed' });
    }
  }

  async function stopSharing() {
    clearInterval(watch);
    set({ sharing: 'off', position: null });
    await phone.stopSharing();
  }

  function onPosition(position: Place) {
    if (!account) return;
    set({ position, sharing: 'on' });
    connection?.wake();
    const now = Date.now();
    positionAt = now;
    if (now - checkedAt >= CHECK_EVERY_MS) void check(); // a lost connection can look open for a while
    if (now - sentAt < SEND_EVERY_MS - EARLY_MS) return;
    if (sending && now - sentAt < SENDING_TOO_LONG_MS) return;
    sentAt = now;
    sending = true;
    account.api
      .sendLocation(position)
      .catch((error: unknown) => {
        if (!sessionEnded(error) && (error as ApiError).status === 409) void check(); // off duty by now
      })
      .finally(() => {
        sending = false;
      });
  }

  /** Runs one of the operator's actions, then shows what the server made of it. */
  async function act(action: (api: Api) => Promise<unknown>) {
    const user = account;
    if (!user) return;
    generation++; // a load from before the action would bring the old state back
    try {
      await action(user.api);
    } catch (error) {
      if (sessionEnded(error)) return;
      if ((error as ApiError).status === 409) await check(); // already done, for example by a repeated tap
      throw error;
    }
    await check();
  }

  return {
    subscribe(listener: () => void) {
      listeners.add(listener);
      return () => void listeners.delete(listener);
    },
    state: () => state,

    start(next: Account) {
      if (account?.token === next.token && account.serverUrl === next.serverUrl) return;
      this.stop();
      account = next;
      connection = connect({
        baseUrl: next.serverUrl,
        token: next.token,
        onReady: () => {
          void check().then((loaded) => {
            if (loaded && account === next) set({ live: true });
          });
        },
        onMessage: (message) => {
          if (message.type !== 'mission.assigned') return;
          generation++;
          setMission(message.data);
          void check(); // the unit is busy now
        },
        onDisconnected: () => set({ live: false }),
        onInvalidToken: () => next.onSessionEnded(),
      });
    },

    stop() {
      if (!account) return;
      account = null;
      generation++;
      knownMission = null;
      clearInterval(watch);
      connection?.close();
      connection = null;
      phone.clearAssignments();
      phone.stopSharing().catch((error: unknown) => console.warn('Could not stop sharing the location', error));
      set(empty);
    },

    /** When the app is opened again. */
    resume() {
      phone.clearAssignments();
      connection?.wake();
      if (state.live) void check();
    },

    goOnDuty: (place: Place) => act((api) => api.goOnDuty(place)),
    goOffDuty: () => act((api) => api.goOffDuty()),
    arrive: () => act((api) => api.arrive()),
    resolve: () => act((api) => api.resolve()),
  };
}

export type Duty = ReturnType<typeof createDuty>;
