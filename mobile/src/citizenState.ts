import { isOlder, isOutdated, type Incident, type LiveMessage } from '@dispatch/shared';

/** The citizen's reports by id. Every change makes a new map. */
export type Reports = ReadonlyMap<number, Incident>;

export function reportsFrom(incidents: Incident[]): Reports {
  return new Map(incidents.map((incident) => [incident.id, incident]));
}

/** Repeated and older messages change nothing. */
export function applyMessage(reports: Reports, message: LiveMessage): Reports {
  if (message.type === 'incident.updated') {
    return withReport(reports, message.data);
  }
  if (message.type === 'operator.location') {
    const { incidentId, operatorId, latitude, longitude, recordedAt } = message.data;
    const incident = reports.get(incidentId);
    if (!incident?.operator || incident.operatorId !== operatorId) return reports;
    if (isOlder(recordedAt, incident.operator.positionAt)) return reports;
    const operator = { ...incident.operator, latitude, longitude, positionAt: recordedAt };
    return new Map(reports).set(incidentId, { ...incident, operator });
  }
  return reports;
}

export function withReport(reports: Reports, incident: Incident): Reports {
  return isOutdated(incident, reports.get(incident.id)) ? reports : new Map(reports).set(incident.id, incident);
}

export function newestFirst(reports: Reports): Incident[] {
  return [...reports.values()].sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt) || b.id - a.id);
}
