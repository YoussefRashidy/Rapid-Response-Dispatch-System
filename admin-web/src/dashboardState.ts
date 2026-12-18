import {
  FEED_EVENT_TYPES,
  type FeedEvent,
  type FeedPage,
  type Incident,
  type IncidentStatus,
  type LiveMessage,
  type Stats,
  type Unit,
} from '@dispatch/shared';

/** What the dashboard shows. Every change makes a new object, so React and the map can compare by reference. */
export interface DashboardState {
  incidents: ReadonlyMap<number, Incident>; // not resolved yet
  units: ReadonlyMap<number, Unit>;
  stats: Stats | null;
  feed: readonly FeedEvent[]; // newest first
  feedCursor: string | null; // where "Load older" continues, null at the end of the history
  feedLimit: number;
}

export const LIVE_FEED_LIMIT = 200;

export const emptyState: DashboardState = {
  incidents: new Map(),
  units: new Map(),
  stats: null,
  feed: [],
  feedCursor: null,
  feedLimit: LIVE_FEED_LIMIT,
};

const STATUS_ORDER: Record<IncidentStatus, number> = { pending: 0, assigned: 1, arrived: 2, resolved: 3 };

export function loadedState(incidents: Incident[], units: Unit[], stats: Stats, feed: FeedPage): DashboardState {
  return {
    ...emptyState,
    incidents: new Map(incidents.map((incident) => [incident.id, incident])),
    units: new Map(units.map((unit) => [unit.userId, unit])),
    stats,
    feed: feed.events,
    feedCursor: feed.nextCursor,
  };
}

/** Applies messages in the order they arrived. Repeated and older messages change nothing. */
export function applyMessages(state: DashboardState, messages: readonly LiveMessage[]): DashboardState {
  let incidents: Map<number, Incident> | null = null;
  let units: Map<number, Unit> | null = null;
  let stats = state.stats;
  const changed = new Map<number, Incident>();

  for (const message of messages) {
    if (message.type === 'incident.updated') {
      const incident = message.data;
      incidents ??= new Map(state.incidents);
      const known = incidents.get(incident.id);
      // An incident only moves forward, so a lower status is an old message
      if (known && STATUS_ORDER[incident.status] < STATUS_ORDER[known.status]) continue;
      if (incident.status === 'resolved') incidents.delete(incident.id);
      else incidents.set(incident.id, incident);
      changed.set(incident.id, incident);
    } else if (message.type === 'operator.updated') {
      units ??= new Map(state.units);
      units.set(message.data.userId, message.data);
    } else if (message.type === 'locations') {
      units ??= new Map(state.units);
      for (const position of message.data) {
        const unit = units.get(position.operatorId);
        if (!unit || isOlder(position.recordedAt, unit.lastRecordedAt)) continue;
        units.set(position.operatorId, {
          ...unit,
          latitude: position.latitude,
          longitude: position.longitude,
          lastRecordedAt: position.recordedAt,
        });
      }
    } else if (message.type === 'stats') {
      stats = message.data;
    }
  }

  const next = { ...state, incidents: incidents ?? state.incidents, units: units ?? state.units, stats };
  return changed.size === 0 ? next : addToFeed(next, changed);
}

export function appendOlder(state: DashboardState, page: FeedPage): DashboardState {
  const known = new Set(state.feed.map((event) => event.id));
  const older = page.events.filter((event) => !known.has(event.id));
  const feed = [...state.feed, ...older].sort(newestFirst);
  return {
    ...state,
    feed,
    feedCursor: page.nextCursor,
    // Keep what the admin asked for, and still leave room for new events
    feedLimit: Math.max(state.feedLimit, feed.length + LIVE_FEED_LIMIT),
  };
}

function addToFeed(state: DashboardState, changed: Map<number, Incident>): DashboardState {
  const known = new Set(state.feed.map((event) => event.id));
  const oldest = state.feed.at(-1);
  const added = [...changed.values()]
    .flatMap(eventsOf)
    .filter((event) => !known.has(event.id))
    // Older than the loaded part: it belongs to a page that is not loaded yet, and "Load older" will bring it
    .filter((event) => state.feedCursor === null || !oldest || newestFirst(event, oldest) < 0);

  const feed = state.feed.map((event) => {
    const incident = changed.get(event.incidentId);
    return incident ? { ...event, incidentStatus: incident.status } : event;
  });
  feed.push(...added);
  feed.sort(newestFirst);
  if (feed.length <= state.feedLimit) {
    return { ...state, feed };
  }
  const kept = feed.slice(0, state.feedLimit);
  return { ...state, feed: kept, feedCursor: cursorAfter(kept.at(-1)!) };
}

/** The same events, with the same ids, that GET /api/admin/feed returns for this incident. */
function eventsOf(incident: Incident): FeedEvent[] {
  const times = [incident.createdAt, incident.assignedAt, incident.arrivedAt, incident.resolvedAt];
  return FEED_EVENT_TYPES.flatMap((type, index) => {
    const at = times[index];
    if (!at) return [];
    return {
      id: `${incident.id}-${type}`,
      type,
      at,
      incidentId: incident.id,
      severity: incident.severity,
      incidentStatus: incident.status,
      latitude: incident.latitude,
      longitude: incident.longitude,
      operatorCallsign: incident.operator?.callsign ?? null,
    };
  });
}

/** The order of the server's feed: time, then incident, then event type. */
function newestFirst(a: FeedEvent, b: FeedEvent): number {
  return (
    Date.parse(b.at) - Date.parse(a.at) ||
    b.incidentId - a.incidentId ||
    FEED_EVENT_TYPES.indexOf(b.type) - FEED_EVENT_TYPES.indexOf(a.type)
  );
}

/** Same format as FeedCursor.java. */
function cursorAfter(event: FeedEvent): string {
  return `${Date.parse(event.at)}-${event.incidentId}-${FEED_EVENT_TYPES.indexOf(event.type)}`;
}

function isOlder(time: string, than: string | null): boolean {
  return than !== null && Date.parse(time) < Date.parse(than);
}
