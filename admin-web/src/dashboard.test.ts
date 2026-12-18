import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { ApiError, type Api, type FeedEvent, type Incident, type LiveOptions, type LiveMessage, type Stats, type Unit } from '@dispatch/shared';
import { appendOlder, applyMessages, loadedState } from './dashboardState';
import { DashboardStore } from './dashboardStore';

const stats = { counts: {} } as Stats;
const time = (second: number) => new Date(Date.UTC(2026, 11, 18, 10, 0, second)).toISOString();

function incident(id: number, status: Incident['status'], second = id): Incident {
  const step = ['pending', 'assigned', 'arrived', 'resolved'].indexOf(status);
  return {
    id, reporterId: 1, operatorId: step > 0 ? 7 : null, severity: 5, latitude: 31.2, longitude: 29.9,
    description: 'x', status, createdAt: time(second),
    assignedAt: step > 0 ? time(second + 1) : null,
    arrivedAt: step > 1 ? time(second + 2) : null,
    resolvedAt: step > 2 ? time(second + 3) : null,
    operator: step > 0 ? { fullName: 'A', callsign: 'OP-7', latitude: null, longitude: null, positionAt: null } : null,
  };
}

const unit = (status: Unit['status'], second: number): Unit => ({
  userId: 7, callsign: 'OP-7', status, pendingOffDuty: false, latitude: 31, longitude: 29, lastRecordedAt: time(second),
});

const updated = (data: Incident): LiveMessage => ({ type: 'incident.updated', at: time(0), data });

const reported = (id: number): FeedEvent => ({
  id: `${id}-REPORTED`, type: 'REPORTED', at: time(id), incidentId: id, severity: 1, incidentStatus: 'pending',
  latitude: 0, longitude: 0, operatorCallsign: null,
});

const ids = (events: readonly FeedEvent[]) => events.map((event) => event.id);

describe('applying messages', () => {
  const empty = loadedState([], [], stats, { events: [], nextCursor: null });

  it('follows an incident until it is resolved', () => {
    let state = applyMessages(empty, [updated(incident(1, 'pending'))]);
    expect(state.incidents.get(1)?.status).toBe('pending');
    state = applyMessages(state, [updated(incident(1, 'assigned')), updated(incident(1, 'resolved'))]);
    expect(state.incidents.size).toBe(0);
    // "arrived" had no message of its own, but its time is in the last one
    expect(ids(state.feed)).toEqual(['1-RESOLVED', '1-ARRIVED', '1-ASSIGNED', '1-REPORTED']);
    expect(state.feed.every((event) => event.incidentStatus === 'resolved')).toBe(true);
  });

  it('ignores repeated and old messages', () => {
    const once = applyMessages(empty, [updated(incident(1, 'arrived'))]);
    const again = applyMessages(once, [updated(incident(1, 'arrived')), updated(incident(1, 'assigned'))]);
    expect(again.incidents.get(1)?.status).toBe('arrived');
    expect(ids(again.feed)).toEqual(ids(once.feed));
  });

  it('moves units, but never back to an older position', () => {
    const start = loadedState([], [unit('AVAILABLE', 10)], stats, { events: [], nextCursor: null });
    const at = (second: number, latitude: number): LiveMessage => ({
      type: 'locations', at: time(0), data: [
        { operatorId: 7, latitude, longitude: 30, recordedAt: time(second) },
        { operatorId: 99, latitude, longitude: 30, recordedAt: time(second) }, // not known yet
      ],
    });
    const state = applyMessages(start, [at(12, 32), at(11, 33)]);
    expect(state.units.get(7)).toMatchObject({ latitude: 32, status: 'AVAILABLE' });
    expect(state.units.size).toBe(1);
  });

  it('leaves no gap between live events and the loaded page', () => {
    const start = loadedState([incident(3, 'pending')], [], stats, {
      events: [reported(60), reported(50)], nextCursor: 'more',
    });
    const state = applyMessages(start, [updated({ ...incident(3, 'assigned'), assignedAt: time(61) })]);
    expect(ids(state.feed)).toEqual(['3-ASSIGNED', '60-REPORTED', '50-REPORTED']); // 3-REPORTED comes with "Load older"
    const older = appendOlder(state, { events: [reported(50), reported(3)], nextCursor: null });
    expect(ids(older.feed)).toEqual(['3-ASSIGNED', '60-REPORTED', '50-REPORTED', '3-REPORTED']);
  });

  it('keeps 200 live events and continues after the last one', () => {
    const many = Array.from({ length: 250 }, (_, i) => updated(incident(i + 1, 'pending')));
    const state = applyMessages(empty, many);
    expect(state.feed).toHaveLength(200);
    expect(state.feed.at(-1)?.id).toBe('51-REPORTED');
    expect(state.feedCursor).toBe(`${Date.parse(time(51))}-51-0`);
  });
});

describe('the store', () => {
  beforeEach(() => void vi.useFakeTimers());
  afterEach(() => void vi.useRealTimers());

  function setup() {
    let live!: LiveOptions;
    const retry = vi.fn();
    const onSessionEnded = vi.fn();
    const api = {
      activeIncidents: vi.fn(async () => [incident(1, 'pending')]),
      units: vi.fn(async () => [unit('AVAILABLE', 1)]),
      stats: vi.fn(async () => stats),
      feed: vi.fn(async () => ({ events: [reported(1)], nextCursor: null })),
    };
    const store = new DashboardStore({
      baseUrl: 'http://test', token: 't', api: api as unknown as Api, onSessionEnded,
      connect: (options) => ((live = options), { wake: vi.fn(), retry, close: vi.fn() }),
    });
    store.start();
    return { store, live: () => live, api, retry, onSessionEnded };
  }

  it('applies what happened during the load', async () => {
    const { store, live } = setup();
    live().onReady();
    live().onMessage(updated(incident(1, 'assigned'))); // the load still says "pending"
    live().onMessage(updated(incident(2, 'pending')));
    expect(store.getSnapshot().connection).toBe('connecting');
    await vi.runAllTimersAsync();
    expect(store.getSnapshot().connection).toBe('live');
    expect(store.getSnapshot().incidents.get(1)?.status).toBe('assigned');
    expect(ids(store.getSnapshot().feed)).toEqual(expect.arrayContaining(['1-REPORTED', '1-ASSIGNED', '2-REPORTED']));
    expect(store.getSnapshot().feed).toHaveLength(3);
  });

  it('loads again after a reconnect and forgets what was resolved meanwhile', async () => {
    const { store, live, api } = setup();
    live().onReady();
    await vi.runAllTimersAsync();
    live().onDisconnected();
    expect(store.getSnapshot().connection).toBe('reconnecting');
    expect(store.getSnapshot().incidents.size).toBe(1); // the last known state stays visible
    api.activeIncidents.mockResolvedValue([]);
    live().onReady();
    await vi.runAllTimersAsync();
    expect(store.getSnapshot().connection).toBe('live');
    expect(store.getSnapshot().incidents.size).toBe(0);
  });

  it('ignores an answer that belongs to a lost connection', async () => {
    const { store, live } = setup();
    live().onReady();
    live().onDisconnected();
    await vi.runAllTimersAsync();
    expect(store.getSnapshot().connection).toBe('connecting');
  });

  it('retries after a failed load, and ends the session when the token is refused', async () => {
    const { live, api, retry, onSessionEnded } = setup();
    api.stats.mockRejectedValueOnce(new ApiError(500, 'x'));
    live().onReady();
    await vi.runAllTimersAsync();
    expect(retry).toHaveBeenCalledOnce();
    expect(onSessionEnded).not.toHaveBeenCalled();
    api.stats.mockRejectedValueOnce(new ApiError(401, 'x'));
    live().onReady();
    await vi.runAllTimersAsync();
    expect(onSessionEnded).toHaveBeenCalledOnce();
  });
});
