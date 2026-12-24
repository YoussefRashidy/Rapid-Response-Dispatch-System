/**
 * Single-pair (1 operator + 1 citizen) live demo script for Rapid Response Dispatch System.
 *
 * Keeps `citizen1@example.com` and `operator3@dispatch.local` in sync so every incident
 * shows up on that one citizen account and is handled by that one operator.
 *
 * Usage:
 *   node tests/demo_single_pair.mjs
 *   node tests/demo_single_pair.mjs --no-auto-report   # report manually from phone as citizen1
 *   node tests/demo_single_pair.mjs --duration=300 --citizen=citizen1@example.com --operator=operator3@dispatch.local
 */

const API_URL = (process.env.API_URL || "http://localhost:8080").replace(/\/$/, "");
const OSRM_URL = (process.env.OSRM_URL || "http://localhost:5001").replace(/\/$/, "");

function getArg(prefix, fallback) {
  const match = process.argv.find((a) => a.startsWith(prefix));
  return match ? match.slice(prefix.length) : fallback;
}

const DURATION_SEC = Number(getArg("--duration=", process.env.DURATION_SEC || "300"));
const CITIZEN_EMAIL = getArg("--citizen=", "citizen1@example.com");
const OPERATOR_EMAIL = getArg("--operator=", "operator3@dispatch.local");
const AUTO_REPORT = !process.argv.includes("--no-auto-report");

const PASSWORD = "password123";
const TICK_MS = 2000;
const SPEED_MPS = 33.33; // ~120 km/h
const ON_SCENE_MS = 6000;
const COOLDOWN_AFTER_RESOLVE_MS = 5000;

const SCENARIOS = [
  { severity: 5, description: "Multi-vehicle collision near Corniche, injuries reported" },
  { severity: 4, description: "Electrical transformer fire next to apartment building" },
  { severity: 5, description: "Cardiac arrest emergency at public transit stop" },
  { severity: 3, description: "Traffic accident blocking one lane" },
];

const ALEX_BOUNDS = {
  minLat: 31.195,
  maxLat: 31.209,
  minLng: 29.910,
  maxLng: 29.929,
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
      // Fall back to straight-line interpolation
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

  const opToken = await login(OPERATOR_EMAIL);
  const profile = await api("/api/operators/me", { token: opToken });
  const op = {
    email: OPERATOR_EMAIL,
    callsign: profile.callsign,
    token: opToken,
    lat: round6(Number(profile.latitude ?? 31.1982)),
    lng: round6(Number(profile.longitude ?? 29.9145)),
    incidentId: null,
    route: [],
    arrivedAtMs: null,
  };

  if (profile.status === "off_duty") {
    await api("/api/operators/me/duty/on", {
      method: "POST",
      token: op.token,
      body: { latitude: op.lat, longitude: op.lng },
    });
    log(`${op.callsign} (${op.email}) went ON DUTY`);
  } else {
    log(`${op.callsign} (${op.email}) ready (status: ${profile.status})`);
  }

  let citizenToken = null;
  if (AUTO_REPORT) {
    citizenToken = await login(CITIZEN_EMAIL);
    log(`Auto-reporting enabled as ${CITIZEN_EMAIL}`);
  } else {
    log(`Auto-reporting OFF — report manually on your phone as ${CITIZEN_EMAIL}`);
  }

  const endTime = Date.now() + DURATION_SEC * 1000;
  let lastResolvedAt = 0;
  let scenarioIdx = 0;

  while (!stopping && Date.now() < endTime) {
    const tickStart = Date.now();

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

        if (AUTO_REPORT && Date.now() - lastResolvedAt >= COOLDOWN_AFTER_RESOLVE_MS) {
          const scenario = SCENARIOS[scenarioIdx % SCENARIOS.length];
          scenarioIdx++;
          const coord = randomAlexCoord();
          const inc = await api("/api/incidents", {
            method: "POST",
            token: citizenToken,
            body: {
              latitude: coord.lat,
              longitude: coord.lng,
              severity: scenario.severity,
              description: scenario.description,
            },
          });
          lastResolvedAt = Date.now();
          log(`Created incident #${inc.id} for ${CITIZEN_EMAIL} (status: ${inc.status})`);
        }
      } else if (mission.status === "assigned") {
        if (op.incidentId !== mission.id) {
          op.incidentId = mission.id;
          op.arrivedAtMs = null;
          op.route = await fetchRouteWaypoints(
            op.lat,
            op.lng,
            Number(mission.latitude),
            Number(mission.longitude)
          );
          log(`${op.callsign} dispatched to incident #${mission.id}`);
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
          lastResolvedAt = Date.now();
          log(`${op.callsign} RESOLVED incident #${mission.id}`);
          op.incidentId = null;
          op.route = [];
          op.arrivedAtMs = null;
        }
      }
    } catch (err) {
      log(`[WARN] ${err.message}`);
    }

    const elapsed = Date.now() - tickStart;
    await new Promise((r) => setTimeout(r, Math.max(200, TICK_MS - elapsed)));
  }

  log("Single-pair demo finished.");
}

process.on("SIGINT", () => {
  if (!stopping) {
    stopping = true;
    log("Stopping...");
  }
});

main().catch((err) => {
  console.error("Failed:", err);
  process.exit(1);
});
