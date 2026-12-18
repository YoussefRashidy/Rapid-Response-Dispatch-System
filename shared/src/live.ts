import type { LiveMessage } from './types';

const INVALID_TOKEN = 4401;
const FIRST_WAIT_MS = 1_000;
const LONGEST_WAIT_MS = 15_000;

export interface LiveOptions {
  /** The server's REST address, for example http://192.168.1.5:8080 */
  baseUrl: string;
  token: string;
  /** Signed in. Load the state over REST here, every time: missed messages are not sent again. */
  onReady(): void;
  onMessage(message: LiveMessage): void;
  /** The connection ended; another attempt follows by itself. */
  onDisconnected(): void;
  onInvalidToken(): void;
  /** Reconnect after this long without a message. Only for users who get messages all the time (admins). */
  silenceMs?: number;
}

export interface LiveConnection {
  /** Reconnects now if the wait is over. Android stops timers while the app is in the background. */
  wake(): void;
  /** Drops the current connection and tries again, with the usual growing wait. */
  retry(): void;
  close(): void;
}

/** Keeps a connection to /ws open until close() is called. */
export function connectLive(options: LiveOptions): LiveConnection {
  const url = `${options.baseUrl.replace(/^http/, 'ws')}/ws`;
  let socket: WebSocket | null = null;
  let timer: ReturnType<typeof setTimeout> | undefined;
  let silence: ReturnType<typeof setTimeout> | undefined;
  let attempts = 0;
  let openAt = 0; // when the next attempt is due
  let closed = false;

  function open() {
    const current = new WebSocket(url);
    socket = current;
    watchSilence();
    current.onopen = () => current.send(JSON.stringify({ type: 'auth', token: options.token }));
    current.onmessage = (event) => {
      if (socket !== current) return;
      watchSilence();
      const message = JSON.parse(event.data as string) as LiveMessage;
      if (message.type === 'ready') {
        options.onReady();
      } else {
        attempts = 0; // "ready" alone is not proof: loading the state may keep failing
        options.onMessage(message);
      }
    };
    current.onclose = (event) => {
      if (socket === current) ended(event.code);
    };
  }

  function ended(code: number) {
    clearTimeout(silence);
    socket = null;
    if (closed) return;
    if (code === INVALID_TOKEN) {
      closed = true;
      options.onInvalidToken();
      return;
    }
    options.onDisconnected();
    // The random part keeps hundreds of clients from returning in the same moment after a restart
    const wait = Math.min(LONGEST_WAIT_MS, FIRST_WAIT_MS * 2 ** attempts++) * (0.75 + Math.random() / 2);
    openAt = Date.now() + wait;
    timer = setTimeout(open, wait);
  }

  function drop() {
    const current = socket;
    if (!current) return;
    ended(0); // a dead connection can take minutes to report that it closed, so do not wait for it
    current.close();
  }

  function watchSilence() {
    if (!options.silenceMs) return;
    clearTimeout(silence);
    silence = setTimeout(drop, options.silenceMs);
  }

  open();
  return {
    wake() {
      if (closed || socket || Date.now() < openAt) return;
      clearTimeout(timer);
      open();
    },
    retry: drop,
    close() {
      closed = true;
      clearTimeout(timer);
      clearTimeout(silence);
      const current = socket;
      socket = null;
      current?.close();
    },
  };
}
