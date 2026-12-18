import { ApiError, connectLive, type Api, type LiveConnection, type LiveMessage } from '@dispatch/shared';
import { appendOlder, applyMessages, emptyState, loadedState, type DashboardState } from './dashboardState';

export type ConnectionStatus = 'connecting' | 'live' | 'reconnecting';

export interface DashboardSnapshot extends DashboardState {
  connection: ConnectionStatus;
}

// Hundreds of units can cause many messages per second. Drawing them together keeps the page smooth
const APPLY_EVERY_MS = 150;
// The server sends statistics every 5 seconds, so a longer silence means the connection is dead
const SILENCE_MS = 15_000;

interface StoreOptions {
  baseUrl: string;
  token: string;
  api: Api;
  onSessionEnded(): void;
  connect?: typeof connectLive;
}

/** Loads the state, keeps it up to date, and tells the page when it changed. */
export class DashboardStore {
  private snapshot: DashboardSnapshot = { ...emptyState, connection: 'connecting' };
  private readonly listeners = new Set<() => void>();
  private waiting: LiveMessage[] = [];
  private timer: ReturnType<typeof setTimeout> | undefined;
  private connection: LiveConnection | null = null;
  private load = 0; // counts the loads, so the answer to an old one is ignored
  private loaded = false;

  constructor(private readonly options: StoreOptions) {}

  start() {
    this.connection = (this.options.connect ?? connectLive)({
      baseUrl: this.options.baseUrl,
      token: this.options.token,
      silenceMs: SILENCE_MS,
      onReady: () => void this.reload(),
      onMessage: (message) => {
        this.waiting.push(message);
        if (this.loaded) this.applySoon();
      },
      onDisconnected: () => {
        this.load++;
        this.loaded = false;
        this.waiting = [];
        this.update({ connection: this.snapshot.stats ? 'reconnecting' : 'connecting' });
      },
      onInvalidToken: () => this.options.onSessionEnded(),
    });
  }

  stop() {
    this.load++;
    clearTimeout(this.timer);
    this.connection?.close();
  }

  // Arrow functions, because React calls them without the object
  subscribe = (listener: () => void) => {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  };

  getSnapshot = () => this.snapshot;

  async loadOlder(): Promise<void> {
    const cursor = this.snapshot.feedCursor;
    if (!cursor) return;
    const load = this.load;
    const page = await this.guard(this.options.api.feed(cursor));
    // Skip the page if the feed was reloaded or trimmed meanwhile; the button then continues from the new end
    if (load === this.load && cursor === this.snapshot.feedCursor) {
      this.update(appendOlder(this.snapshot, page));
    }
  }

  /**
   * Messages that arrive during the load wait, and are applied on top of it. A change is therefore in the load,
   * in a message or in both, never in neither.
   */
  private async reload() {
    const load = ++this.load;
    const { api } = this.options;
    try {
      const [incidents, units, stats, feed] = await this.guard(
        Promise.all([api.activeIncidents(), api.units(), api.stats(), api.feed()]),
      );
      if (load !== this.load) return;
      this.loaded = true;
      const messages = this.waiting;
      this.waiting = [];
      this.update({ ...applyMessages(loadedState(incidents, units, stats, feed), messages), connection: 'live' });
    } catch {
      if (load === this.load) this.connection?.retry();
    }
  }

  private async guard<T>(request: Promise<T>): Promise<T> {
    try {
      return await request;
    } catch (error) {
      if (error instanceof ApiError && error.status === 401) this.options.onSessionEnded();
      throw error;
    }
  }

  private applySoon() {
    this.timer ??= setTimeout(() => {
      this.timer = undefined;
      if (!this.loaded) return;
      const messages = this.waiting;
      this.waiting = [];
      this.update(applyMessages(this.snapshot, messages));
    }, APPLY_EVERY_MS);
  }

  private update(changes: Partial<DashboardSnapshot>) {
    this.snapshot = { ...this.snapshot, ...changes };
    this.listeners.forEach((listener) => listener());
  }
}
