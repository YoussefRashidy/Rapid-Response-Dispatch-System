/**
 * Live demo simulation: 50 incidents in 1 minute with 40 operators in a 2km x 2km Alexandria area,
 * moving along OSRM streets (with straight-line fallback if OSRM is offline), then draining until
 * all incidents are resolved.
 *
 * Usage:
 *   node tests/demo_simulation.mjs
 *   node tests/demo_simulation.mjs --operators=40 --incidents=50 --window=60
 *   API_URL=http://localhost:8080 OSRM_URL=http://localhost:5001 node tests/demo_simulation.mjs
 */

const API_URL = (process.env.API_URL || "http://localhost:8080").replace(/\/$/, "");
const OSRM_URL = (process.env.OSRM_URL || "http://localhost:5001").replace(/\/$/, "");

function getNumArg(prefix, fallback) {
  const match = process.argv.find((a) => a.startsWith(prefix));
  return match ? Number(match.slice(prefix.length)) : fallback;
}

const NUM_OPERATORS = getNumArg("--operators=", 40);
const NUM_INCIDENTS = getNumArg("--incidents=", 50);
const WINDOW_SEC = getNumArg("--window=", 60);
const NUM_CITIZENS = 10;

const PASSWORD = "demo-pass-1";
const TICK_MS = 2000;
const SPEED_MPS = 33.33; // ~120 km/h (matches V13__routing_config.sql)
const ON_SCENE_MS = 4000;
const DRAIN_CAP_MS = 300_000;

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

// ~2km x 2km inland Alexandria bounding box
const ALEX_BOUNDS = {
  minLat: 31.190,
  maxLat: 31.208,
  minLng: 29.910,
  maxLng: 29.931,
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

async function snapToRoad(lat, lng) {
  if (!osrmAvailable) return { lat: round6(lat), lng: round6(lng) };
  try {
    const url = `${OSRM_URL}/nearest/v1/driving/${lng},${lat}`;
    const res = await fetch(url, { signal: AbortSignal.timeout(1500) });
    if (res.ok) {
      const json = await res.json();
      const loc = json?.waypoints?.[0]?.location;
      if (Array.isArray(loc) && loc.length >= 2) {
        return { lat: round6(loc[1]), lng: round6(loc[0]) };
      }
    }
  } catch {
    // Fall back to original coordinate
  }
  return { lat: round6(lat), lng: round6(lng) };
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

async function signupOrLogin(email, fullName, role) {
  try {
    const res = await api("/api/auth/signup", {
      method: "POST",
      body: { fullName, email, password: PASSWORD, role },
    });
    return res.token;
  } catch {
    const res = await api("/api/auth/login", {
      method: "POST",
      body: { email, password: PASSWORD },
    });
    return res.token;
  }
}

function log(msg) {
  const ts = new Date().toLocaleTimeString();
  console.log(`[${ts}] ${msg}`);
}

async function stepOperator(op, counters) {
  try {
    const mission = await api("/api/operators/me/mission", { token: op.token });

    if (!mission) {
      op.incidentId = null;
      op.route = [];
      op.arrivedAtMs = null;

      await api("/api/operators/me/location", {
        method: "POST",
        token: op.token,
        body: { latitude: op.lat, longitude: op.lng },
      });
      return;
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
        log(`${op.callsign} dispatched to incident #${mission.id} (sev ${mission.severity})`);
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
        counters.resolved++;
        log(`${op.callsign} RESOLVED incident #${mission.id} (${counters.resolved}/${NUM_INCIDENTS})`);
        op.incidentId = null;
        op.route = [];
        op.arrivedAtMs = null;
      }
    }
  } catch (err) {
    log(`[WARN] ${op.callsign}: ${err.message}`);
  }
}

async function main() {
  log(`Connecting to API at ${API_URL}...`);
  await checkOsrm();
  log(`OSRM street routing: ${osrmAvailable ? `ENABLED (${OSRM_URL})` : "OFF (using straight-line movement)"}`);

  log(`Preparing ${NUM_OPERATORS} operators and ${NUM_CITIZENS} citizens...`);
  const operators = await Promise.all(
    Array.from({ length: NUM_OPERATORS }, async (_, idx) => {
      const n = idx + 1;
      const email = `sim.operator.${n}@demo.test`;
      const token = await signupOrLogin(email, `Sim Operator ${n}`, "OPERATOR");
      const profile = await api("/api/operators/me", { token });
      const raw = profile.latitude != null && profile.longitude != null
        ? { lat: Number(profile.latitude), lng: Number(profile.longitude) }
        : randomAlexCoord();
      const { lat, lng } = await snapToRoad(raw.lat, raw.lng);

      if (String(profile.status).toUpperCase() === "OFF_DUTY") {
        await api("/api/operators/me/duty/on", {
          method: "POST",
          token,
          body: { latitude: lat, longitude: lng },
        });
      }

      return {
        email,
        callsign: profile.callsign,
        token,
        lat,
        lng,
        incidentId: null,
        route: [],
        arrivedAtMs: null,
      };
    })
  );

  const citizens = await Promise.all(
    Array.from({ length: NUM_CITIZENS }, async (_, idx) => {
      const n = idx + 1;
      const email = `sim.citizen.${n}@demo.test`;
      const token = await signupOrLogin(email, `Sim Citizen ${n}`, "CITIZEN");
      return { email, token };
    })
  );

  const counters = { created: 0, resolved: 0 };
  const startMs = Date.now();
  const intervalMs = (WINDOW_SEC * 1000) / NUM_INCIDENTS;
  let nextReportAt = startMs;

  log(`Starting simulation: ${NUM_INCIDENTS} incidents over ${WINDOW_SEC}s with ${NUM_OPERATORS} operators (2km x 2km Alexandria).`);

  try {
    // Phase 1: Inject NUM_INCIDENTS evenly across WINDOW_SEC while stepping operators
    while (!stopping && counters.created < NUM_INCIDENTS) {
      const tickStart = Date.now();

      while (!stopping && counters.created < NUM_INCIDENTS && Date.now() >= nextReportAt) {
        const citizen = citizens[counters.created % citizens.length];
        const scenario = SCENARIOS[counters.created % SCENARIOS.length];
        const coord = randomAlexCoord();
        try {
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
          counters.created++;
          nextReportAt += intervalMs;
          log(`Incident #${inc.id} (${counters.created}/${NUM_INCIDENTS}, sev ${inc.severity}) -> ${inc.status}`);
        } catch (err) {
          log(`[WARN] Failed to create incident: ${err.message}`);
          break;
        }
      }

      await Promise.all(operators.map((op) => stepOperator(op, counters)));

      const sleepMs = Math.max(200, TICK_MS - (Date.now() - tickStart));
      await new Promise((r) => setTimeout(r, sleepMs));
    }

    // Phase 2: Drain remaining active missions
    if (!stopping) {
      log("Injection window finished. Draining remaining active missions...");
      const drainStart = Date.now();
      while (
        !stopping &&
        Date.now() - drainStart < DRAIN_CAP_MS &&
        (counters.resolved < counters.created || operators.some((op) => op.incidentId !== null))
      ) {
        const tickStart = Date.now();
        await Promise.all(operators.map((op) => stepOperator(op, counters)));
        const sleepMs = Math.max(200, TICK_MS - (Date.now() - tickStart));
        await new Promise((r) => setTimeout(r, sleepMs));
      }
    }
  } finally {
    log(`Taking ${operators.length} simulated operators OFF DUTY...`);
    await Promise.allSettled(
      operators.map((op) => api("/api/operators/me/duty/off", { method: "POST", token: op.token }))
    );
  }

  log(`Simulation finished. Created: ${counters.created}, Resolved: ${counters.resolved}.`);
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
