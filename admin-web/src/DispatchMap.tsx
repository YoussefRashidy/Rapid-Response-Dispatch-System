import { useEffect, useRef, useState } from 'react';
import {
  AttributionControl, Map as MapLibre, NavigationControl, setWorkerUrl,
  type ExpressionSpecification, type GeoJSONSource, type StyleSpecification,
} from 'maplibre-gl';
import workerUrl from 'maplibre-gl/dist/maplibre-gl-worker.mjs?worker&url';
import 'maplibre-gl/dist/maplibre-gl.css';
import {
  CITY_CENTER, CITY_ZOOM, emptyMapStyle, recolorMapStyle, severityColors, unitColors,
  type Incident, type MapStyle, type Unit,
} from '@dispatch/shared';
import { mapStyleUrl } from './config';

setWorkerUrl(workerUrl);

export type Selection = { kind: 'incident'; id: number; at: [number, number] } | { kind: 'unit'; id: number };

interface Props {
  incidents: ReadonlyMap<number, Incident>;
  units: ReadonlyMap<number, Unit>;
  selection: Selection | null;
  /** Changes when the map should move to the selection. */
  focus: number;
  onSelect(selection: Selection | null): void;
}

const bySeverity = (part: 'fill' | 'text') =>
  ['match', ['get', 'severity'], ...Object.entries(severityColors).flatMap(([level, color]) => [Number(level), color[part]]),
    '#000'] as unknown as ExpressionSpecification;
const byStatus = ['match', ['get', 'status'], ...Object.entries(unitColors).flat(), '#000'] as unknown as ExpressionSpecification;

/** Full size on streets, smaller when the whole city is in view. */
const size = (pixels: number) =>
  ['interpolate', ['linear'], ['zoom'], 11, pixels * 0.4, 14, pixels] as unknown as ExpressionSpecification;

export function DispatchMap({ incidents, units, selection, focus, onSelect }: Props) {
  const container = useRef<HTMLDivElement>(null);
  const [map, setMap] = useState<MapLibre | null>(null);
  const [offline, setOffline] = useState(false);
  const select = useRef(onSelect);
  select.current = onSelect;

  useEffect(() => {
    let created: MapLibre | null = null;
    let cancelled = false;
    void loadStyle().then((style) => {
      if (cancelled) return;
      setOffline(style === emptyMapStyle);
      const current = new MapLibre({
        container: container.current!,
        style: style as unknown as StyleSpecification,
        center: CITY_CENTER,
        zoom: CITY_ZOOM,
        attributionControl: false,
        dragRotate: false,
        pitchWithRotate: false,
      });
      created = current;
      current.touchZoomRotate.disableRotation();
      current.addControl(new AttributionControl({ compact: false }), 'bottom-right');
      current.addControl(new NavigationControl({ showCompass: false }), 'top-right');
      current.on('load', () => {
        addLayers(current, style !== emptyMapStyle);
        current.on('click', (event) => {
          const feature = current.queryRenderedFeatures(event.point, { layers: ['units', 'incidents'] })[0];
          if (!feature || feature.geometry.type !== 'Point') return select.current(null);
          const id = feature.properties.id as number;
          select.current(
            feature.layer.id === 'units'
              ? { kind: 'unit', id }
              : { kind: 'incident', id, at: feature.geometry.coordinates as [number, number] },
          );
        });
        for (const layer of ['units', 'incidents']) {
          current.on('mouseenter', layer, () => (current.getCanvas().style.cursor = 'pointer'));
          current.on('mouseleave', layer, () => (current.getCanvas().style.cursor = ''));
        }
        setMap(current);
      });
    });
    return () => {
      cancelled = true;
      created?.remove();
    };
  }, []);

  useEffect(() => {
    if (map) setData(map, 'incidents', [...incidents.values()].map(incidentPoint));
  }, [map, incidents]);

  useEffect(() => {
    if (map) setData(map, 'units', [...units.values()].flatMap(unitPoint));
  }, [map, units]);

  useEffect(() => {
    if (map) setData(map, 'missions', [...incidents.values()].flatMap((incident) => missionLine(incident, units)));
  }, [map, incidents, units]);

  const place = selectedPlace(selection, incidents, units);
  const [longitude, latitude] = place ?? [];
  useEffect(() => {
    if (!map) return;
    const shown = longitude !== undefined && latitude !== undefined;
    setData(map, 'selection', shown ? [point([longitude, latitude], {})] : []);
  }, [map, longitude, latitude]);

  useEffect(() => {
    if (map && focus > 0 && place) map.flyTo({ center: place, zoom: Math.max(map.getZoom(), 15), duration: 800 });
    // Only when asked: following a moving unit would take the map away from the admin
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [map, focus]);

  const waiting = [...incidents.values()].some((incident) => incident.status === 'pending');
  useEffect(() => {
    if (map && waiting) return pulse(map);
  }, [map, waiting]);

  return (
    <>
      <div ref={container} className="map" />
      {offline && <p className="map-offline" role="status">The street map could not be loaded. Incidents and units are still live.</p>}
    </>
  );
}

async function loadStyle(): Promise<MapStyle> {
  try {
    const response = await fetch(mapStyleUrl, { signal: AbortSignal.timeout(10_000) });
    if (!response.ok) throw new Error(`Map style: ${response.status}`);
    return recolorMapStyle((await response.json()) as MapStyle);
  } catch (error) {
    console.warn('Using an empty map', error);
    return emptyMapStyle;
  }
}

/** Layers instead of HTML markers: the graphics card draws them, so thousands stay smooth. */
function addLayers(map: MapLibre, hasFonts: boolean) {
  const empty: GeoJSON.FeatureCollection = { type: 'FeatureCollection', features: [] };
  for (const id of ['missions', 'incidents', 'units', 'selection']) {
    map.addSource(id, { type: 'geojson', data: empty });
  }
  map.addImage('unit-car', carIcon(), { pixelRatio: 4 });
  map.addImage('unit-pause', pauseIcon(), { pixelRatio: 4 });

  const line = { 'line-cap': 'round' } as const;
  map.addLayer({ id: 'missions-edge', type: 'line', source: 'missions', layout: line, paint: { 'line-color': '#FFFFFF', 'line-width': 4.5 } });
  map.addLayer({
    id: 'missions', type: 'line', source: 'missions', layout: line,
    paint: { 'line-color': unitColors.BUSY, 'line-width': 2.2, 'line-dasharray': [2.7, 1.8] },
  });
  map.addLayer({
    id: 'waiting', type: 'circle', source: 'incidents', filter: ['==', ['get', 'status'], 'pending'],
    paint: { 'circle-color': bySeverity('fill'), 'circle-radius': size(24), 'circle-opacity': 0.4 },
  });
  map.addLayer({
    id: 'selection', type: 'circle', source: 'selection',
    paint: { 'circle-radius': size(21), 'circle-opacity': 0, 'circle-stroke-color': '#0F172A', 'circle-stroke-width': 3 },
  });
  // The most severe incidents and the busy units are drawn on top
  map.addLayer({
    id: 'incidents', type: 'circle', source: 'incidents', layout: { 'circle-sort-key': ['get', 'severity'] },
    paint: { 'circle-color': bySeverity('fill'), 'circle-radius': size(14), 'circle-stroke-color': '#FFFFFF', 'circle-stroke-width': 2 },
  });
  if (hasFonts) {
    map.addLayer({
      id: 'severity', type: 'symbol', source: 'incidents',
      layout: {
        'text-field': ['to-string', ['get', 'severity']], 'text-font': ['Noto Sans Bold'], 'text-size': size(13),
        'text-allow-overlap': true, 'text-ignore-placement': true, 'symbol-sort-key': ['get', 'severity'],
      },
      paint: { 'text-color': bySeverity('text') },
    });
  }
  map.addLayer({
    id: 'units', type: 'circle', source: 'units', layout: { 'circle-sort-key': ['get', 'order'] },
    paint: { 'circle-color': byStatus, 'circle-radius': size(12), 'circle-stroke-color': '#FFFFFF', 'circle-stroke-width': 2 },
  });
  map.addLayer({
    id: 'unit-icons', type: 'symbol', source: 'units',
    layout: {
      'icon-image': ['match', ['get', 'status'], 'OFF_DUTY', 'unit-pause', 'unit-car'],
      'icon-size': size(1),
      'icon-allow-overlap': true, 'icon-ignore-placement': true, 'symbol-sort-key': ['get', 'order'],
    },
  });
  if (hasFonts) {
    map.addLayer({
      id: 'callsigns', type: 'symbol', source: 'units', minzoom: 13, // overlapping names are left out
      layout: {
        'text-field': ['get', 'callsign'], 'text-font': ['Noto Sans Bold'], 'text-size': 11,
        'text-anchor': 'top', 'text-offset': [0, 1.4], 'symbol-sort-key': ['-', 0, ['get', 'order']],
      },
      paint: { 'text-color': '#0F172A', 'text-halo-color': '#FFFFFF', 'text-halo-width': 2 },
    });
  }
}

/** Makes waiting incidents pulse. Returns the function that stops it. */
function pulse(map: MapLibre): () => void {
  if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return () => {};
  let frame = 0;
  let last = 0;
  const draw = (now: number) => {
    frame = requestAnimationFrame(draw);
    if (now - last < 60) return; // about 16 steps per second are enough
    last = now;
    const wave = (1 - Math.cos((now / 1800) * 2 * Math.PI)) / 2;
    map.setPaintProperty('waiting', 'circle-radius', size(18 + wave * 16));
    map.setPaintProperty('waiting', 'circle-opacity', 0.45 - wave * 0.35);
  };
  frame = requestAnimationFrame(draw);
  return () => cancelAnimationFrame(frame);
}

function setData(map: MapLibre, source: string, features: GeoJSON.Feature[]) {
  map.getSource<GeoJSONSource>(source)?.setData({ type: 'FeatureCollection', features });
}

function point(coordinates: [number, number], properties: Record<string, unknown>): GeoJSON.Feature {
  return { type: 'Feature', geometry: { type: 'Point', coordinates }, properties };
}

function incidentPoint({ id, severity, status, longitude, latitude }: Incident): GeoJSON.Feature {
  return point([longitude, latitude], { id, severity, status });
}

function unitPoint(unit: Unit): GeoJSON.Feature[] {
  if (unit.longitude === null || unit.latitude === null) return []; // never went on duty
  const order = unit.status === 'OFF_DUTY' ? 0 : unit.status === 'AVAILABLE' ? 1 : 2;
  return [point([unit.longitude, unit.latitude], { id: unit.userId, callsign: unit.callsign, status: unit.status, order })];
}

function missionLine(incident: Incident, units: ReadonlyMap<number, Unit>): GeoJSON.Feature[] {
  const unit = incident.operatorId === null ? undefined : units.get(incident.operatorId);
  if (!unit || unit.longitude === null || unit.latitude === null) return [];
  const coordinates = [[unit.longitude, unit.latitude], [incident.longitude, incident.latitude]];
  return [{ type: 'Feature', geometry: { type: 'LineString', coordinates }, properties: {} }];
}

function selectedPlace(
  selection: Selection | null, incidents: ReadonlyMap<number, Incident>, units: ReadonlyMap<number, Unit>,
): [number, number] | null {
  if (!selection) return null;
  if (selection.kind === 'incident') {
    const incident = incidents.get(selection.id);
    return incident ? [incident.longitude, incident.latitude] : selection.at;
  }
  const unit = units.get(selection.id);
  return unit && unit.longitude !== null && unit.latitude !== null ? [unit.longitude, unit.latitude] : null;
}

const ICON_SIZE = 60;

function drawIcon(draw: (context: CanvasRenderingContext2D) => void): ImageData {
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = ICON_SIZE;
  const context = canvas.getContext('2d')!;
  context.fillStyle = '#FFFFFF';
  draw(context);
  return context.getImageData(0, 0, ICON_SIZE, ICON_SIZE);
}

function carIcon() {
  return drawIcon((context) => {
    context.scale(2.5, 2.5); // the path uses a 24 x 24 grid
    context.fill(new Path2D(
      'M5.5 5h13l2.5 7v7a1 1 0 0 1-1 1h-1a1 1 0 0 1-1-1v-1H6v1a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1v-7zM7 7l-1.5 4.5h13L17 7z' +
      'M6.5 13.5a1.5 1.5 0 1 0 0 3 1.5 1.5 0 0 0 0-3zM17.5 13.5a1.5 1.5 0 1 0 0 3 1.5 1.5 0 0 0 0-3z',
    ), 'evenodd');
  });
}

function pauseIcon() {
  return drawIcon((context) => {
    context.fillRect(18, 14, 8, 32);
    context.fillRect(34, 14, 8, 32);
  });
}
