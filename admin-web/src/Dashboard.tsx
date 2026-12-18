import { useCallback, useEffect, useState, useSyncExternalStore } from 'react';
import { severityColors, unitColors, unitLabels, type FeedEvent, type Session, type UnitStatus } from '@dispatch/shared';
import { api, apiUrl } from './config';
import { DashboardStore, type ConnectionStatus, type DashboardSnapshot } from './dashboardStore';
import { DispatchMap, type Selection } from './DispatchMap';
import { EmergencyIcon } from './EmergencyIcon';
import { Feed, StatsPanel, statusLabels } from './Sidebar';

interface Props {
  session: Session;
  onLogout(reason?: string): void;
}

const connectionLabels: Record<ConnectionStatus, string> = {
  connecting: 'Connecting…',
  live: 'Live',
  reconnecting: 'Reconnecting…',
};

export function Dashboard({ session, onLogout }: Props) {
  const [store] = useState(() => new DashboardStore({
    baseUrl: apiUrl, token: session.token, api,
    onSessionEnded: () => onLogout('Your session has ended. Please sign in again.'),
  }));
  useEffect(() => {
    store.start();
    return () => store.stop();
  }, [store]);
  const state = useSyncExternalStore(store.subscribe, store.getSnapshot);

  const [selection, setSelection] = useState<Selection | null>(null);
  const [focus, setFocus] = useState(0);
  const showEvent = useCallback((event: FeedEvent) => {
    setSelection({ kind: 'incident', id: event.incidentId, at: [event.longitude, event.latitude] });
    setFocus((count) => count + 1);
  }, []);
  const loadOlder = useCallback(() => store.loadOlder(), [store]);

  return (
    <div className="dashboard">
      <header>
        <div className="brand">
          <span className="logo"><EmergencyIcon /></span>
          <div>
            <h1>Rapid Response Dispatch</h1>
            <p>Alexandria Operations</p>
          </div>
        </div>
        <div className="account">
          <span className={`live live-${state.connection}`} role="status">{connectionLabels[state.connection]}</span>
          <span className="user">{session.fullName}</span>
          <button type="button" onClick={() => onLogout()}>Log out</button>
        </div>
      </header>

      <main>
        <section aria-label="Alexandria live dispatch map" className="map-area">
          <DispatchMap incidents={state.incidents} units={state.units} selection={selection} focus={focus} onSelect={setSelection} />
          <Legend />
          {selection && <Details selection={selection} state={state} onClose={() => setSelection(null)} />}
        </section>
        <aside aria-label="Dispatch statistics and live feed">
          <StatsPanel stats={state.stats} />
          <Feed
            events={state.feed}
            hasMore={state.feedCursor !== null}
            selectedIncident={selection?.kind === 'incident' ? selection.id : null}
            onSelect={showEvent}
            onLoadOlder={loadOlder}
          />
        </aside>
      </main>
    </div>
  );
}

function Legend() {
  return (
    <div className="legend" role="group" aria-label="Map legend">
      <h2>Map Legend</h2>
      <p>Severity (1–5 · Pulse = Unassigned)</p>
      <div className="legend-row">
        {Object.entries(severityColors).map(([level, color]) => (
          <span key={level} className="severity" style={{ background: color.fill, color: color.text }}>{level}</span>
        ))}
      </div>
      <div className="legend-row legend-units">
        {(Object.keys(unitColors) as UnitStatus[]).map((status) => (
          <span key={status}><i style={{ background: unitColors[status] }} />{unitLabels[status]}</span>
        ))}
      </div>
    </div>
  );
}

/** What is known about the selected incident or unit. It follows the live state. */
function Details({ selection, state, onClose }: { selection: Selection; state: DashboardSnapshot; onClose(): void }) {
  let title: string;
  let rows: [string, string][];
  if (selection.kind === 'unit') {
    const unit = state.units.get(selection.id);
    if (!unit) return null;
    const mission = [...state.incidents.values()].find((incident) => incident.operatorId === unit.userId);
    title = unit.callsign;
    rows = [['Status', unitLabels[unit.status] + (unit.pendingOffDuty ? ', off duty after this mission' : '')]];
    if (mission) rows.push(['Incident', `#${mission.id} (Level ${mission.severity})`]);
    if (unit.lastRecordedAt) rows.push(['Last position', clock(unit.lastRecordedAt)]);
  } else {
    const incident = state.incidents.get(selection.id);
    title = `Incident #${selection.id}`;
    if (incident) {
      rows = [['Severity', `Level ${incident.severity}`], ['Status', statusLabels[incident.status]], ['Reported', clock(incident.createdAt)]];
      if (incident.operator) rows.push(['Unit', `${incident.operator.callsign} · ${incident.operator.fullName}`]);
      rows.push(['Description', incident.description]);
    } else {
      const last = state.feed.find((event) => event.incidentId === selection.id);
      rows = last
        ? [['Severity', `Level ${last.severity}`], ['Status', statusLabels[last.incidentStatus]], ['Unit', last.operatorCallsign ?? '–']]
        : [['Status', statusLabels.resolved]];
    }
  }
  return (
    <div className="details" role="region" aria-label={title}>
      <div className="details-title">
        <h2>{title}</h2>
        <button type="button" aria-label="Close" onClick={onClose}>×</button>
      </div>
      <dl>
        {rows.map(([name, value]) => <div key={name}><dt>{name}</dt><dd>{value}</dd></div>)}
      </dl>
    </div>
  );
}

function clock(at: string): string {
  const date = new Date(at);
  const today = date.toDateString() === new Date().toDateString();
  return today ? date.toLocaleTimeString() : date.toLocaleString();
}
