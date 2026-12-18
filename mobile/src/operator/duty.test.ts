import { beforeEach, describe, expect, it, vi } from 'vitest';
import { ApiError, type Api, type Incident, type LiveOptions, type MyUnit, type Place } from '@dispatch/shared';
import { createDuty } from './duty';

const here = { latitude: 31.2, longitude: 29.9 };

function incident(id: number, status: Incident['status']): Incident {
  return {
    id, reporterId: 1, operatorId: 7, severity: 5, latitude: 31.2, longitude: 29.9, description: 'Fire', status,
    createdAt: '', assignedAt: '', arrivedAt: null, resolvedAt: null, operator: null,
  };
}

function unit(status: MyUnit['status']): MyUnit {
  return {
    userId: 7, callsign: 'OP-7', status, pendingOffDuty: false, latitude: null, longitude: null, lastRecordedAt: null,
    completedToday: 0,
  };
}

const settle = () => vi.advanceTimersByTimeAsync(0);

function setup() {
  let live!: LiveOptions;
  let move!: (place: Place) => void;
  const server = { unit: unit('OFF_DUTY'), mission: null as Incident | null };
  const api = {
    myUnit: vi.fn(async () => server.unit),
    mission: vi.fn(async () => server.mission),
    goOnDuty: vi.fn(async () => void (server.unit = unit('AVAILABLE'))),
    goOffDuty: vi.fn(async () => void (server.unit = unit('OFF_DUTY'))),
    sendLocation: vi.fn(async () => undefined),
    arrive: vi.fn(async () => void (server.mission = incident(1, 'arrived'))),
    resolve: vi.fn(async () => void (server.mission = null)),
  };
  const phone = {
    startSharing: vi.fn(async (onPosition: typeof move) => void (move = onPosition)),
    stopSharing: vi.fn(async () => undefined),
    inForeground: vi.fn(() => true),
    showAssignment: vi.fn(),
    clearAssignments: vi.fn(),
  };
  const connection = { wake: vi.fn(), retry: vi.fn(), close: vi.fn() };
  const onSessionEnded = vi.fn();
  const duty = createDuty(phone, (options) => ((live = options), connection));
  duty.start({ api: api as unknown as Api, serverUrl: '', token: 't', onSessionEnded });
  return { duty, server, api, phone, connection, onSessionEnded, live, move: () => move(here) };
}

describe('duty', () => {
  beforeEach(() => void vi.useFakeTimers({ now: 1_000_000 }));

  it('shares the location only while on duty, every three seconds, also while standing still', async () => {
    const { duty, api, phone, live, move } = setup();
    live.onReady();
    await settle();
    expect(duty.state().live).toBe(true);
    expect(phone.startSharing).not.toHaveBeenCalled();

    await duty.goOnDuty(here);
    for (let second = 0; second <= 6; second++) {
      move();
      await vi.advanceTimersByTimeAsync(1000);
    }
    expect(api.sendLocation).toHaveBeenCalledTimes(3); // at 0, 3 and 6 seconds

    await duty.goOffDuty();
    expect(phone.stopSharing).toHaveBeenCalled();
    expect(duty.state()).toMatchObject({ sharing: 'off', position: null });
  });

  it('says so when the phone gives no position any more', async () => {
    const { duty, live, move } = setup();
    live.onReady();
    await duty.goOnDuty(here);
    expect(duty.state().sharing).toBe('searching');
    move();
    expect(duty.state().sharing).toBe('on');
    await vi.advanceTimersByTimeAsync(14_000);
    expect(duty.state().sharing).toBe('failed');
    move();
    expect(duty.state().sharing).toBe('on');
  });

  it('opens a new mission, and alerts once when the app is in the background', async () => {
    const { duty, server, phone, live } = setup();
    phone.inForeground.mockReturnValue(false);
    server.unit = unit('BUSY');
    server.mission = incident(1, 'assigned');
    live.onMessage({ type: 'mission.assigned', at: '', data: incident(1, 'assigned') });
    live.onMessage({ type: 'mission.assigned', at: '', data: incident(1, 'assigned') });
    await settle();
    expect(duty.state().mission?.id).toBe(1);
    expect(phone.showAssignment).toHaveBeenCalledOnce();
  });

  it('finds a mission whose message was lost', async () => {
    const { duty, server, phone, live, move } = setup();
    server.unit = unit('AVAILABLE');
    live.onReady();
    await settle();
    phone.inForeground.mockReturnValue(false);
    server.mission = incident(1, 'assigned');
    await vi.advanceTimersByTimeAsync(31_000);
    move();
    await settle();
    expect(phone.showAssignment).toHaveBeenCalledOnce();
    expect(duty.state().mission?.id).toBe(1);
  });

  it('goes from an arrived mission straight to the next one', async () => {
    const { duty, server, api, live } = setup();
    server.unit = unit('BUSY');
    server.mission = incident(1, 'assigned');
    live.onReady();
    await settle();
    await duty.arrive();
    expect(duty.state().mission?.status).toBe('arrived');
    live.onMessage({ type: 'mission.assigned', at: '', data: incident(1, 'assigned') }); // an old message
    expect(duty.state().mission?.status).toBe('arrived');
    api.resolve.mockImplementation(async () => void (server.mission = incident(2, 'assigned')));
    await duty.resolve();
    expect(duty.state().mission).toMatchObject({ id: 2, status: 'assigned' });
  });

  it('ignores an answer from before an action', async () => {
    const { duty, server, api, live } = setup();
    server.unit = unit('BUSY');
    server.mission = incident(1, 'arrived');
    let answer!: (mission: Incident) => void;
    api.mission.mockImplementationOnce(() => new Promise((resolve) => (answer = resolve)));
    live.onReady();
    await duty.resolve();
    answer(incident(1, 'arrived'));
    await settle();
    expect(duty.state().mission).toBeNull();
  });

  it('shows the real state when an action was already done, and passes the error on', async () => {
    const { duty, server, api } = setup();
    server.unit = unit('BUSY');
    server.mission = incident(1, 'arrived');
    api.arrive.mockRejectedValueOnce(new ApiError(409, 'Already arrived'));
    await expect(duty.arrive()).rejects.toThrow('Already arrived');
    expect(duty.state().mission?.status).toBe('arrived');
  });

  it('reports an ended session, and stops everything on logout', async () => {
    const { duty, api, connection, phone, onSessionEnded, live } = setup();
    api.myUnit.mockRejectedValueOnce(new ApiError(401, 'Expired'));
    live.onReady();
    await settle();
    expect(onSessionEnded).toHaveBeenCalledOnce();
    duty.stop();
    expect(connection.close).toHaveBeenCalled();
    expect(phone.stopSharing).toHaveBeenCalled();
    expect(duty.state().unit).toBeNull();
  });
});
