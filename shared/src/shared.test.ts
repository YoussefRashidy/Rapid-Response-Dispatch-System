import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { connectLive, createApi, recolorMapStyle, type LiveMessage } from './index';

class FakeSocket {
  static all: FakeSocket[] = [];
  onopen?: () => void;
  onmessage?: (event: { data: string }) => void;
  onclose?: (event: { code: number }) => void;
  sent: string[] = [];
  close = vi.fn();
  constructor(readonly url: string) {
    FakeSocket.all.push(this);
  }
  send(text: string) {
    this.sent.push(text);
  }
  receive(type: string) {
    this.onmessage?.({ data: JSON.stringify({ type, data: {} }) });
  }
}

describe('connectLive', () => {
  beforeEach(() => {
    FakeSocket.all = [];
    vi.useFakeTimers();
    vi.stubGlobal('WebSocket', FakeSocket);
    vi.spyOn(Math, 'random').mockReturnValue(0.5); // no variation in the waits
  });
  afterEach(() => {
    vi.useRealTimers();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  function connect(silenceMs?: number) {
    const events: string[] = [];
    const connection = connectLive({
      baseUrl: 'http://server:8080', token: 'abc', silenceMs,
      onReady: () => events.push('ready'),
      onMessage: (message: LiveMessage) => events.push(message.type),
      onDisconnected: () => events.push('disconnected'),
      onInvalidToken: () => events.push('invalid'),
    });
    return { connection, events, last: () => FakeSocket.all.at(-1)! };
  }

  it('sends the token first and passes messages on', () => {
    const { events, last } = connect();
    last().onopen!();
    expect(last().url).toBe('ws://server:8080/ws');
    expect(JSON.parse(last().sent[0]!)).toEqual({ type: 'auth', token: 'abc' });
    last().receive('ready');
    last().receive('stats');
    expect(events).toEqual(['ready', 'stats']);
  });

  it('waits longer after every failure and starts over once it works', () => {
    const { last } = connect();
    for (const wait of [1000, 2000, 4000, 8000, 15000, 15000]) {
      const count = FakeSocket.all.length;
      last().onclose!({ code: 1006 });
      vi.advanceTimersByTime(wait - 1);
      expect(FakeSocket.all).toHaveLength(count);
      vi.advanceTimersByTime(1);
      expect(FakeSocket.all).toHaveLength(count + 1);
    }
    last().receive('stats');
    last().onclose!({ code: 1006 });
    vi.advanceTimersByTime(1000);
    expect(FakeSocket.all).toHaveLength(8);
  });

  it('does not reconnect with a refused token, or after close', () => {
    const refused = connect();
    refused.last().onclose!({ code: 4401 });
    const closed = connect();
    closed.connection.close();
    closed.last().onclose?.({ code: 1000 });
    vi.advanceTimersByTime(60_000);
    expect(refused.events).toEqual(['invalid']);
    expect(closed.events).toEqual([]);
    expect(FakeSocket.all).toHaveLength(2);
  });

  it('replaces a connection that went silent', () => {
    const { events, last } = connect(15_000);
    const silent = last();
    silent.receive('ready');
    vi.advanceTimersByTime(15_000);
    expect(silent.close).toHaveBeenCalled();
    vi.advanceTimersByTime(1000);
    expect(FakeSocket.all).toHaveLength(2);
    silent.receive('stats'); // late, from the old connection
    silent.onclose!({ code: 1006 });
    expect(events).toEqual(['ready', 'disconnected']);
  });
});

describe('the API client', () => {
  afterEach(() => vi.unstubAllGlobals());

  it('sends the token and turns every failure into an ApiError', async () => {
    const fetch = vi.fn();
    vi.stubGlobal('fetch', fetch);
    const api = createApi('http://server', () => 'abc');

    fetch.mockResolvedValueOnce(new Response('[]'));
    expect(await api.units()).toEqual([]);
    expect(fetch.mock.calls[0]![1].headers.Authorization).toBe('Bearer abc');

    fetch.mockResolvedValueOnce(new Response('{"message":"Invalid email or password"}', { status: 401 }));
    await expect(api.login('a', 'b')).rejects.toMatchObject({ status: 401, message: 'Invalid email or password' });
    fetch.mockResolvedValueOnce(new Response('<html>', { status: 502 }));
    await expect(api.units()).rejects.toMatchObject({ status: 502 });
    fetch.mockRejectedValueOnce(new TypeError('Failed to fetch'));
    await expect(api.units()).rejects.toMatchObject({ status: 0, message: 'Could not reach the server' });
  });
});

it('recolours the map and keeps everything else', () => {
  const style = recolorMapStyle({
    version: 8, sources: { a: 1 }, glyphs: 'g',
    layers: [
      { id: 'water', type: 'fill', paint: { 'fill-color': 'grey', 'fill-antialias': true } },
      { id: 'highway_major_inner', type: 'line', paint: { 'line-width': 3 } },
      { id: 'label_town', type: 'symbol', layout: { 'text-field': ['get', 'name'], 'text-size': 9 } },
      { id: 'highway-shield-non-us', type: 'symbol', layout: { 'text-field': ['get', 'ref'] } },
    ],
  });
  expect(style).toMatchObject({ glyphs: 'g', sources: { a: 1 } });
  expect(style.layers[0]!.paint).toEqual({ 'fill-color': '#DBEAFE', 'fill-antialias': true });
  expect(style.layers[1]!.paint).toEqual({ 'line-color': '#FEF3C7', 'line-width': 3 });
  expect(style.layers[2]!.layout).toMatchObject({ 'text-size': 9, 'text-field': ['coalesce', ['get', 'name:en'], ['get', 'name:latin']] });
  expect(style.layers[3]!.layout).toEqual({ 'text-field': ['get', 'ref'] });
});
