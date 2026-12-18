import { mapColors } from './theme';

export const DEFAULT_MAP_STYLE_URL = 'https://tiles.openfreemap.org/styles/positron';

interface StyleLayer {
  id: string;
  type: string;
  paint?: Record<string, unknown>;
  layout?: Record<string, unknown>;
  [key: string]: unknown;
}

export interface MapStyle {
  version: 8;
  sources: Record<string, unknown>;
  layers: StyleLayer[];
  [key: string]: unknown;
}

/** Used when the map cannot be loaded, so incidents and units still show in the right places. */
export const emptyMapStyle: MapStyle = {
  version: 8,
  sources: {},
  layers: [{ id: 'background', type: 'background', paint: { 'background-color': mapColors.land } }],
};

/** Gives the Positron style the colours of our design, and labels that also work without Arabic text support. */
export function recolorMapStyle(style: MapStyle): MapStyle {
  return { ...style, layers: style.layers.map(recolorLayer) };
}

function recolorLayer(layer: StyleLayer): StyleLayer {
  const { id } = layer;
  const paint = (changes: Record<string, unknown>) => ({ ...layer, paint: { ...layer.paint, ...changes } });

  if (id === 'background') return paint({ 'background-color': mapColors.land });
  if (id === 'water') return paint({ 'fill-color': mapColors.water });
  if (id === 'waterway') return paint({ 'line-color': mapColors.water });
  if (id === 'park' || id === 'landcover_wood') return paint({ 'fill-color': mapColors.park });
  if (id === 'landuse_residential') return paint({ 'fill-color': mapColors.land });
  if (id === 'building') return paint({ 'fill-color': mapColors.building, 'fill-outline-color': mapColors.roadEdge });
  if (id.startsWith('road_area')) return paint({ 'fill-color': mapColors.land });
  if (id.startsWith('highway_minor')) return paint({ 'line-color': mapColors.road });
  if (/^(highway_(major|motorway)|tunnel_motorway)/.test(id) && layer.type === 'line') {
    return paint({ 'line-color': id.endsWith('_casing') ? mapColors.mainRoadEdge : mapColors.mainRoad });
  }
  if (layer.type === 'symbol' && usesName(layer.layout?.['text-field'])) {
    return {
      ...paint({ 'text-color': id.startsWith('water') ? mapColors.waterLabel : mapColors.label }),
      layout: { ...layer.layout, 'text-field': ['coalesce', ['get', 'name:en'], ['get', 'name:latin']] },
    };
  }
  return layer;
}

function usesName(textField: unknown): boolean {
  return JSON.stringify(textField ?? '').includes('name');
}
