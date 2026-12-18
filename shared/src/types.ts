// What the server sends. Times are UTC strings ending in Z.

export type Role = 'CITIZEN' | 'OPERATOR' | 'ADMIN';
export type Severity = 1 | 2 | 3 | 4 | 5;
export type IncidentStatus = 'pending' | 'assigned' | 'arrived' | 'resolved';
export type UnitStatus = 'AVAILABLE' | 'BUSY' | 'OFF_DUTY';

export interface Session {
  token: string;
  userId: number;
  role: Role;
  fullName: string;
}

export interface AssignedOperator {
  fullName: string;
  callsign: string;
  latitude: number | null;
  longitude: number | null;
  positionAt: string | null;
}

export interface Incident {
  id: number;
  reporterId: number;
  operatorId: number | null;
  severity: Severity;
  latitude: number;
  longitude: number;
  description: string;
  status: IncidentStatus;
  createdAt: string;
  assignedAt: string | null;
  arrivedAt: string | null;
  resolvedAt: string | null;
  operator: AssignedOperator | null;
}

export interface Unit {
  userId: number;
  callsign: string;
  status: UnitStatus;
  pendingOffDuty: boolean;
  latitude: number | null;
  longitude: number | null;
  lastRecordedAt: string | null;
}

/** What an operator sees about their own unit. */
export interface MyUnit extends Unit {
  completedToday: number;
}

export interface Place {
  latitude: number;
  longitude: number;
}

export interface UnitPosition {
  operatorId: number;
  latitude: number;
  longitude: number;
  recordedAt: string;
}

export interface Stats {
  from: string;
  to: string;
  counts: {
    activeIncidents: number;
    waitingIncidents: number;
    availableUnits: number;
    busyUnits: number;
    onDutyUnits: number;
  };
  responseTime: {
    averageSeconds: number | null;
    minSeconds: number | null;
    maxSeconds: number | null;
    arrivedIncidents: number;
  };
  utilization: { now: number | null; overTime: number | null };
  incidentsPerHour: { hour: string; incidents: number }[];
}

// In lifecycle order, which also decides which event is newer when the times are equal
export const FEED_EVENT_TYPES = ['REPORTED', 'ASSIGNED', 'ARRIVED', 'RESOLVED'] as const;
export type FeedEventType = (typeof FEED_EVENT_TYPES)[number];

export interface FeedEvent {
  id: string; // "<incident id>-<type>"
  type: FeedEventType;
  at: string;
  incidentId: number;
  severity: Severity;
  incidentStatus: IncidentStatus;
  latitude: number;
  longitude: number;
  operatorCallsign: string | null;
}

/** The way from the unit to the incident. */
export interface Route {
  incidentId: number;
  distanceMeters: number;
  etaSeconds: number;
  approximate: boolean; // a straight line, because no street route was available
  line: { type: 'LineString'; coordinates: [number, number][] }; // [longitude, latitude]
}

export interface NewAccount {
  fullName: string;
  email: string;
  password: string;
  role: Exclude<Role, 'ADMIN'>;
}

export interface NewReport extends Place {
  severity: Severity;
  description: string;
}

export interface FeedPage {
  events: FeedEvent[];
  nextCursor: string | null;
}

// docs/realtime_messages.md
export type LiveMessage = { at: string } & (
  | { type: 'ready'; data: { userId: number; role: Role } }
  | { type: 'mission.assigned'; data: Incident }
  | { type: 'incident.updated'; data: Incident }
  | { type: 'operator.location'; data: UnitPosition & { incidentId: number } }
  | { type: 'operator.updated'; data: Unit }
  | { type: 'locations'; data: UnitPosition[] }
  | { type: 'stats'; data: Stats }
);
