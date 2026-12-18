import type { Incident, IncidentStatus } from './types';

const STATUS_ORDER: Record<IncidentStatus, number> = { pending: 0, assigned: 1, arrived: 2, resolved: 3 };

/** An incident only moves forward, so a lower status than the known one is an old message. */
export function isOutdated(incident: Incident, known: Incident | undefined): boolean {
  return known !== undefined && STATUS_ORDER[incident.status] < STATUS_ORDER[known.status];
}

export function isOlder(time: string, than: string | null): boolean {
  return than !== null && Date.parse(time) < Date.parse(than);
}
