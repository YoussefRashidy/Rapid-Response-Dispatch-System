import { describe, expect, it } from 'vitest';
import type { Incident, LiveMessage } from '@dispatch/shared';
import { applyMessage, newestFirst, reportsFrom } from './citizenState';
import { coordinates, distance, eta } from './format';
import { addressFromDevServer, parseServerAddress } from './serverAddress';

const at = (second: number) => new Date(Date.UTC(2026, 11, 18, 10, 0, second)).toISOString();

function incident(id: number, status: Incident['status']): Incident {
  const assigned = status !== 'pending';
  return {
    id, reporterId: 1, operatorId: assigned ? 7 : null, severity: 3, latitude: 31.2, longitude: 29.9, description: 'x',
    status, createdAt: at(id), assignedAt: assigned ? at(id) : null, arrivedAt: null, resolvedAt: null,
    operator: assigned ? { fullName: 'A', callsign: 'OP-7', latitude: 31, longitude: 29, positionAt: at(10) } : null,
  };
}

const updated = (data: Incident): LiveMessage => ({ type: 'incident.updated', at: at(0), data });
const moved = (operatorId: number, second: number, latitude: number): LiveMessage => ({
  type: 'operator.location', at: at(0), data: { incidentId: 1, operatorId, latitude, longitude: 29, recordedAt: at(second) },
});

describe('reports', () => {
  it('follow the status and never go back', () => {
    let reports = applyMessage(reportsFrom([incident(1, 'pending')]), updated(incident(1, 'arrived')));
    reports = applyMessage(reports, updated(incident(1, 'assigned')));
    expect(reports.get(1)?.status).toBe('arrived');
    reports = applyMessage(reports, updated(incident(2, 'pending')));
    expect(newestFirst(reports).map((report) => report.id)).toEqual([2, 1]);
  });

  it('follow only the assigned unit, and skip older positions', () => {
    let reports = applyMessage(reportsFrom([incident(1, 'assigned')]), moved(7, 12, 32));
    reports = applyMessage(reports, moved(7, 11, 33));
    reports = applyMessage(reports, moved(8, 13, 34));
    expect(reports.get(1)?.operator?.latitude).toBe(32);
    const waiting = reportsFrom([incident(1, 'pending')]);
    expect(applyMessage(waiting, moved(7, 12, 32))).toBe(waiting);
  });
});

it('reads server addresses the way people type them', () => {
  expect(parseServerAddress(' 192.168.1.5 ')).toBe('http://192.168.1.5:8080');
  expect(parseServerAddress('http://my-pc:9000/')).toBe('http://my-pc:9000');
  expect(parseServerAddress('https://dispatch.example')).toBe('https://dispatch.example');
  for (const wrong of ['', 'not an address', 'http://', 'ftp://a']) expect(parseServerAddress(wrong)).toBeNull();
  expect(addressFromDevServer('192.168.1.5:8081')).toBe('http://192.168.1.5:8080');
  expect(addressFromDevServer('localhost:8081')).toBe('http://10.0.2.2:8080');
  expect(addressFromDevServer(undefined)).toBe('');
});

it('formats distances, arrival times and positions', () => {
  expect(eta({ etaSeconds: 87, approximate: false })).toBe('ETA: 2 min');
  expect(eta({ etaSeconds: 0, approximate: true })).toBe('ETA: about 1 min');
  expect([distance(454), distance(2871)]).toEqual(['450 m', '2.9 km']);
  expect(coordinates(31.20005, -29.9)).toBe('31.2001° N, 29.9000° W');
});
