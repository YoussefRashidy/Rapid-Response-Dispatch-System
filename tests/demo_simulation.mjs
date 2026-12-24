/**
 * 5-minute live demo simulation script for Rapid Response Dispatch System.
 *
 * Simulates background operators (operator3..operator8) and citizens (citizen2..citizen10)
 * in Alexandria so the Admin Dashboard map stays active while keeping citizen1@example.com
 * and operator11@dispatch.local free for your phone demo.
 *
 * Usage:
 *   node tests/demo_simulation.mjs
 *   node tests/demo_simulation.mjs --duration=300
 *   API_URL=http://localhost:8080 OSRM_URL=http://localhost:5001 node tests/demo_simulation.mjs
 */

const API_URL = (process.env.API_URL || "http://localhost:8080").replace(/\/$/, "");
const OSRM_URL = (process.env.OSRM_URL || "http://localhost:5001").replace(/\/$/, "");

const durationArg = process.argv.find((a) => a.startsWith("--duration="));
const DURATION_SEC = Number(durationArg ? durationArg.split("=")[1] : process.env.DURATION_SEC || 300);

const PASSWORD = "password123";
const TICK_MS = 2000;
const SPEED_MPS = 33.33; // ~120 km/h (matches V13__routing_config.sql)
const ON_SCENE_MS = 8000;
const INCIDENT_INTERVAL_MS = 18000;
const MAX_ACTIVE_SIM_INCIDENTS = 4;

const SIM_OPERATORS = [
  { email: "operator3@dispatch.local", lat: 31.1982, lng: 29.9145 },
  { email: "operator4@dispatch.local", lat: 31.206, lng: 29.924 },
  { email: "operator5@dispatch.local", lat: 31.1955, lng: 29.9198 },
  { email: "operator6@dispatch.local", lat: 31.2028, lng: 29.9115 },
  { email: "operator7@dispatch.local", lat: 31.1971, lng: 29.9259 },
  { email: "operator8@dispatch.local", lat: 31.2074, lng: 29.9152 },
];

const SIM_CITIZENS = [
  "citizen2@example.com",
  "citizen3@example.com",
  "citizen4@example.com",
  "citizen5@example.com",
  "citizen6@example.com",
  "citizen7@example.com",
  "citizen8@example.com",
  "citizen9@example.com",
  "citizen10@example.com",
];

const SCENARIOS = [
  { severity: 5, description: "Multi-vehicle collision near Corniche intersection, injuries reported" },
  { severity: 4, description: "Electrical transformer fire next to apartment building" },
  { severity: 5, description: "Cardiac arrest emergency at public transit stop" },
  { severity: 3, description: "Minor traffic accident blocking one lane" },
  { severity: 4, description: "Smoke reported from commercial kitchen ventilation" },
  { severity: 2, description: "Fallen tree branch obstructing neighborhood street" },
  { severity: 3, description: "Cyclist injured after skidding on wet pavement" },
  { severity: 5, description: "Gas leak odor reported inside residential lobby" },
  { severity: 4, description: "Motorcycle crash at roundabout, rider conscious" },
  { severity: 1, description: "Broken water main causing shallow street flooding" },
];

// Alexandria bounding box matching V5__seed.sql
const ALEX_BOUNDS = {
  minLat: 31.193,
  maxLat: 31.211,
  minLng: 29.908,
  maxLng: 29.932,
};

let osrmAvailable = false;
let stopping = false;

function round6(n) {
  return Math.round(n * 1e6) / 1e6;
}

function haversineMeters(lat1, lng1, lat2, lng2) {
  const R = 6371000;
  const toRad = (d) => (d * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function randomAlexCoord() {
  const lat = ALEX_BOUNDS.minLat + Math.random() * (ALEX_BOUNDS.maxLat - ALEX_BOUNDS.minLat);
  const lng = ALEX_BOUNDS.minLng + Math.random() * (ALEX_BOUNDS.maxLng - ALEX_BOUNDS.minLng);
  return { lat: round6(lat), lng: round6(lng) };
}

async function api(path, { method = "GET", token, body } = {}) {
  const headers = { "Content-Type": "application/json" };
  if (token) headers.Authorization = `Bearer ${token}`;

  const res = await fetch(`${API_URL}${path}`, {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });

  if (res.status === 204) return null;
  const text = await res.text();
  let data = null;
  try {
    data = text ? JSON.parse(text) : null;
  } catch {
    data = text;
  }
  if (!res.ok) {
    throw new Error(`${method} ${path} -> ${res.status}: ${JSON.stringify(data)}`);
  }
  return data;
}

async function checkOsrm() {
  try {
    const url = `${OSRM_URL}/route/v1/driving/29.9145,31.1982;29.9240,31.2060?overview=false`;
    const res = await fetch(url, { signal: AbortSignal.timeout(1500) });
    osrmAvailable = res.ok;
  } catch {
    osrmAvailable = false;
  }
}

async function fetchRouteWaypoints(fromLat, fromLng, toLat, toLng) {
  if (osrmAvailable) {
    try {
      const url = `${OSRM_URL}/route/v1/driving/${fromLng},${fromLat};${toLng},${toLat}?overview=full&geometries=geojson`;
      const res = await fetch(url, { signal: AbortSignal.timeout(2000) });
      if (res.ok) {
        const json = await res.json();
        const coords = json?.routes?.[0]?.geometry?.coordinates;
        if (Array.isArray(coords) && coords.length >= 2) {
          return coords.map(([lng, lat]) => ({ lat: round6(lat), lng: round6(lng) }));
        }
      }
    } catch {
      // Fall back to straight-line interpolation below
    }
  }
  return [
    { lat: round6(fromLat), lng: round6(fromLng) },
    { lat: round6(toLat), lng: round6(toLng) },
  ];
}

function advanceAlongPath(op, meters) {
  let remaining = meters;
  while (op.route.length > 1 && remaining > 0) {
    const next = op.route[1];
    const dist = haversineMeters(op.lat, op.lng, next.lat, next.lng);
    if (dist <= remaining) {
      op.lat = next.lat;
      op.lng = next.lng;
      op.route.shift();
      remaining -= dist;
    } else {
      const ratio = remaining / dist;
      op.lat = round6(op.lat + (next.lat - op.lat) * ratio);
      op.lng = round6(op.lng + (next.lng - op.lng) * ratio);
      remaining = 0;
    }
  }
  return op.route.length <= 1;
}

async function login(email) {
  const res = await api("/api/auth/login", {
    method: "POST",
    body: { email, password: PASSWORD },
  });
  return res.token;
}

function log(msg) {
  const ts = new Date().toLocaleTimeString();
  console.log(`[${ts}] ${msg}`);
}

async function main() {
  log(`Connecting to API at ${API_URL}...`);
  await checkOsrm();
  log(`OSRM street routing: ${osrmAvailable ? `ENABLED (${OSRM_URL})` : "OFF (using straight-line movement)"}`);

  const operators = [];
  for (const cfg of SIM_OPERATORS) {
    const token = await login(cfg.email);
    const profile = await api("/api/operators/me", { token });
    const lat = Number(profile.latitude ?? cfg.lat);
    const lng = Number(profile.longitude ?? cfg.lng);

    if (profile.status === "off_duty") {
      await api("/api/operators/me/duty/on", {
        method: "POST",
        token,
        body: { latitude: round6(lat), longitude: round6(lng) },
      });
      log(`${profile.callsign} (${cfg.email}) went ON DUTY`);
    } else {
      log(`${profile.callsign} (${cfg.email}) ready (status: ${profile.status})`);
    }

    operators.push({
      email: cfg.email,
      callsign: profile.callsign,
      token,
      lat: round6(lat),
      lng: round6(lng),
      baseLat: cfg.lat,
      baseLng: cfg.lng,
      incidentId: null,
      route: [],
      arrivedAtMs: null,
    });
  }

  const citizens = [];
  for (const email of SIM_CITIZENS) {
    const token = await login(email);
    citizens.push({ email, token });
  }
  log(`Logged in ${citizens.length} background citizens. (citizen1 & operator11 left free for your phone)`);

  const endTime = Date.now() + DURATION_SEC * 1000;
  let lastIncidentAt = 0;
  let createdCount = 0;
  let resolvedCount = 0;

  log(`Starting ${DURATION_SEC}s simulation. Press Ctrl+C to stop early.`);

  while (!stopping && Date.now() < endTime) {
    const tickStart = Date.now();

    // 1. Update each simulated operator
    for (const op of operators) {
      try {
        const mission = await api("/api/operators/me/mission", { token: op.token });

        if (!mission) {
          op.incidentId = null;
          op.route = [];
          op.arrivedAtMs = null;

          // Gentle patrol drift around base coordinate
          op.lat = round6(op.lat + (op.baseLat - op.lat) * 0.1 + (Math.random() - 0.5) * 0.0003);
          op.lng = round6(op.lng + (op.baseLng - op.lng) * 0.1 + (Math.random() - 0.5) * 0.0003);
          await api("/api/operators/me/location", {
            method: "POST",
            token: op.token,
            body: { latitude: op.lat, longitude: op.lng },
          });
          continue;
        }

        if (mission.status === "assigned") {
          if (op.incidentId !== mission.id) {
            op.incidentId = mission.id;
            op.arrivedAtMs = null;
            op.route = await fetchRouteWaypoints(
              op.lat,
              op.lng,
              Number(mission.latitude),
              Number(mission.longitude)
            );
            log(`${op.callsign} dispatched to incident #${mission.id} (severity ${mission.severity})`);
          }

          const reachedEnd = advanceAlongPath(op, SPEED_MPS * (TICK_MS / 1000));
          await api("/api/operators/me/location", {
            method: "POST",
            token: op.token,
            body: { latitude: op.lat, longitude: op.lng },
          });

          const distToTarget = haversineMeters(
            op.lat,
            op.lng,
            Number(mission.latitude),
            Number(mission.longitude)
          );

          if (reachedEnd || distToTarget < 35) {
            await api("/api/operators/me/arrive", { method: "POST", token: op.token });
            op.arrivedAtMs = Date.now();
            log(`${op.callsign} ARRIVED at incident #${mission.id}`);
          }
        } else if (mission.status === "arrived") {
          await api("/api/operators/me/location", {
            method: "POST",
            token: op.token,
            body: { latitude: op.lat, longitude: op.lng },
          });

          if (!op.arrivedAtMs) op.arrivedAtMs = Date.now();
          if (Date.now() - op.arrivedAtMs >= ON_SCENE_MS) {
            await api("/api/operators/me/resolve", { method: "POST", token: op.token });
            resolvedCount++;
            log(`${op.callsign} RESOLVED incident #${mission.id}`);
            op.incidentId = null;
            op.route = [];
            op.arrivedAtMs = null;
          }
        }
      } catch (err) {
        log(`[WARN] ${op.callsign}: ${err.message}`);
      }
    }

    // 2. Periodically spawn a new incident
    const activeSimMissions = operators.filter((o) => o.incidentId !== null).length;
    if (
      Date.now() - lastIncidentAt >= INCIDENT_INTERVAL_MS &&
      activeSimMissions < MAX_ACTIVE_SIM_INCIDENTS
    ) {
      try {
        const citizen = citizens[Math.floor(Math.random() * citizens.length)];
        const scenario = SCENARIOS[Math.floor(Math.random() * SCENARIOS.length)];
        const coord = randomAlexCoord();
        const inc = await api("/api/incidents", {
          method: "POST",
          token: citizen.token,
          body: {
            latitude: coord.lat,
            longitude: coord.lng,
            severity: scenario.severity,
            description: scenario.description,
          },
        });
        createdCount++;
        lastIncidentAt = Date.now();
        log(
          `New incident #${inc.id} (sev ${inc.severity}) by ${citizen.email} -> status: ${inc.status}` +
            (inc.operator ? ` (${inc.operator.callsign})` : "")
        );
      } catch (err) {
        log(`[WARN] Failed to create incident: ${err.message}`);
      }
    }

    const elapsed = Date.now() - tickStart;
    const sleepMs = Math.max(200, TICK_MS - elapsed);
    await new Promise((r) => setTimeout(r, sleepMs));
  }

  log(`Simulation finished. Created: ${createdCount} incidents, Resolved: ${resolvedCount} incidents.`);
}

process.on("SIGINT", () => {
  if (!stopping) {
    stopping = true;
    log("Stopping simulation...");
  }
});

main().catch((err) => {
  console.error("Simulation failed:", err);
  process.exit(1);
});
