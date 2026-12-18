import { memo, useEffect, useState } from 'react';
import { severityColors, type FeedEvent, type IncidentStatus, type Stats } from '@dispatch/shared';

export const StatsPanel = memo(function StatsPanel({ stats }: { stats: Stats | null }) {
  const { counts, responseTime, utilization } = stats ?? {};
  const now = utilization?.now ?? null;
  return (
    <>
      <section aria-label="Live operational counts" className="cards">
        <div className="card card-blue"><span>Active</span><strong>{counts?.activeIncidents ?? '–'}</strong></div>
        <div className="card card-amber"><span>Waiting</span><strong>{counts?.waitingIncidents ?? '–'}</strong></div>
        <div className="card card-green"><span>Available</span><strong>{counts?.availableUnits ?? '–'}</strong></div>
      </section>

      <section>
        <h2>Response Time <small>last 24 hours</small></h2>
        <div className="cards">
          <div className="card"><span>Average</span><b>{duration(responseTime?.averageSeconds)}</b></div>
          <div className="card"><span>Minimum</span><b>{duration(responseTime?.minSeconds)}</b></div>
          <div className="card"><span>Maximum</span><b>{duration(responseTime?.maxSeconds)}</b></div>
        </div>
      </section>

      <section aria-label="Utilization and hourly volume" className="cards cards-2">
        <div className="card utilization">
          <div className="ring">
            <svg viewBox="0 0 64 64" aria-hidden="true">
              <circle cx="32" cy="32" r="26" />
              {now !== null && now > 0 && <circle cx="32" cy="32" r="26" pathLength={100} className="ring-value" strokeDasharray={`${now * 100} 100`} />}
            </svg>
            <b>{percent(now)}</b>
          </div>
          <span className="card-title">Unit Utilization</span>
          <span>{counts ? `${counts.busyUnits} / ${counts.onDutyUnits} busy now` : '–'}</span>
          <span title="Mission time divided by on-duty time">{percent(utilization?.overTime)} over 24 h</span>
        </div>
        <HourlyChart hours={stats?.incidentsPerHour ?? []} />
      </section>
    </>
  );
});

const HOURS_SHOWN = 12;

function HourlyChart({ hours }: { hours: Stats['incidentsPerHour'] }) {
  const shown = hours.slice(-HOURS_SHOWN);
  const highest = Math.max(1, ...shown.map((hour) => hour.incidents));
  const label = (hour: string) => String(new Date(hour).getHours()).padStart(2, '0');
  return (
    <div className="card hourly">
      <span className="card-title">Incidents / hr <span className="hourly-max">max {highest}</span></span>
      <div className="bars" role="img" aria-label={`Incidents per hour: ${shown.map((hour) => `${label(hour.hour)}:00 ${hour.incidents}`).join(', ')}`}>
        {shown.map((hour, index) => (
          <div key={hour.hour} title={`${label(hour.hour)}:00 – ${hour.incidents} incidents`}>
            <i style={{ height: `${(hour.incidents / highest) * 100}%` }} className={index === shown.length - 1 ? 'current' : ''} />
            <span>{(shown.length - 1 - index) % 3 === 0 ? label(hour.hour) : ''}</span>
          </div>
        ))}
      </div>
    </div>
  );
}

interface FeedProps {
  events: readonly FeedEvent[];
  hasMore: boolean;
  selectedIncident: number | null;
  onSelect(event: FeedEvent): void;
  onLoadOlder(): Promise<void>;
}

export const Feed = memo(function Feed({ events, hasMore, selectedIncident, onSelect, onLoadOlder }: FeedProps) {
  const now = useNow();
  const [loading, setLoading] = useState(false);
  const [failed, setFailed] = useState(false);

  async function loadOlder() {
    setLoading(true);
    setFailed(false);
    try {
      await onLoadOlder();
    } catch {
      setFailed(true);
    } finally {
      setLoading(false);
    }
  }

  return (
    <section aria-label="Live event feed" className="feed">
      <h2>Live Event Feed <small>Auto-updating</small></h2>
      <ol>
        {events.map((event) => (
          <li key={event.id}>
            <button type="button" aria-pressed={event.incidentId === selectedIncident} onClick={() => onSelect(event)}>
              <i style={{ background: dotColor(event) }} aria-hidden="true" />
              <span>
                {sentence(event)}
                <small title={new Date(event.at).toLocaleString()}>
                  {timeAgo(event.at, now)} · Level {event.severity} · {statusLabels[event.incidentStatus]}
                </small>
              </span>
            </button>
          </li>
        ))}
        {events.length === 0 && <li className="feed-empty">No events yet</li>}
        {hasMore && (
          <li>
            <button type="button" className="load-older" disabled={loading} onClick={() => void loadOlder()}>
              {loading ? 'Loading…' : failed ? 'Could not load. Try again' : 'Load older'}
            </button>
          </li>
        )}
      </ol>
    </section>
  );
});

export const statusLabels: Record<IncidentStatus, string> = {
  pending: 'Waiting',
  assigned: 'Assigned',
  arrived: 'Unit on site',
  resolved: 'Resolved',
};

function sentence({ type, incidentId, severity, operatorCallsign }: FeedEvent): string {
  const unit = operatorCallsign ?? 'a unit';
  switch (type) {
    case 'REPORTED': return `Incident #${incidentId} reported (Level ${severity})`;
    case 'ASSIGNED': return `Incident #${incidentId} assigned to ${unit}`;
    case 'ARRIVED': return `${unit} arrived at Incident #${incidentId}`;
    case 'RESOLVED': return `Incident #${incidentId} resolved by ${unit}`;
  }
}

function dotColor({ type, severity }: FeedEvent): string {
  if (type === 'REPORTED') return severityColors[severity].fill;
  return type === 'RESOLVED' ? '#22C55E' : '#3B82F6';
}

/** The current time, so that "1 min ago" stays right. */
function useNow(): number {
  const [now, setNow] = useState(Date.now);
  useEffect(() => {
    const timer = setInterval(() => setNow(Date.now()), 10_000);
    return () => clearInterval(timer);
  }, []);
  return now;
}

export function timeAgo(at: string, now: number): string {
  const minutes = Math.floor((now - Date.parse(at)) / 60_000);
  if (minutes < 1) return 'Just now';
  if (minutes < 60) return `${minutes} min ago`;
  if (minutes < 24 * 60) return `${Math.floor(minutes / 60)} h ago`;
  return `${Math.floor(minutes / (24 * 60))} d ago`;
}

export function duration(seconds: number | null | undefined): string {
  if (seconds === null || seconds === undefined) return '–';
  const whole = Math.round(seconds);
  if (whole < 60) return `${whole}s`;
  if (whole < 3600) return `${Math.floor(whole / 60)}m ${whole % 60}s`;
  return `${Math.floor(whole / 3600)}h ${Math.floor((whole % 3600) / 60)}m`;
}

function percent(fraction: number | null | undefined): string {
  return fraction === null || fraction === undefined ? '–' : `${Math.round(fraction * 100)}%`;
}
