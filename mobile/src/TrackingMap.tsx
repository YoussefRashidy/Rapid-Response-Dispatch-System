import { Camera, GeoJSONSource, Layer, Marker } from '@maplibre/maplibre-react-native';
import { useEffect } from 'react';
import { StyleSheet, View } from 'react-native';
import type { Incident, Route } from '@dispatch/shared';
import { StreetMap, useMapCamera } from './StreetMap';
import { colors, Icon, Text } from './ui';

const roundLine = { 'line-cap': 'round', 'line-join': 'round' } as const;

interface TrackingMapProps {
  incident: Incident;
  route: Route | null;
  unitLabel?: string;
  /** Space covered by cards above and below. */
  covered?: { top: number; bottom: number };
  /** Every new number shows the incident and the unit again. */
  recenter?: number;
}

/** The incident, and the unit on its way to it. */
export function TrackingMap({ incident, route, unitLabel, covered, recenter = 0 }: TrackingMapProps) {
  const { longitude, latitude, operator, status } = incident;
  const unit: [number, number] | null =
    operator && operator.longitude !== null && operator.latitude !== null && status !== 'resolved'
      ? [operator.longitude, operator.latitude]
      : null;
  const [unitLongitude, unitLatitude] = unit ?? [];
  const line = status === 'assigned' ? route?.line.coordinates : undefined;

  const { camera, mapProps, recenter: showAgain } = useMapCamera((view) => {
    if (unitLongitude === undefined || unitLatitude === undefined) return;
    const places = [[longitude, latitude], [unitLongitude, unitLatitude], ...(line ?? [])];
    const longitudes = places.map((place) => place[0]!);
    const latitudes = places.map((place) => place[1]!);
    view.fitBounds(
      [Math.min(...longitudes), Math.min(...latitudes), Math.max(...longitudes), Math.max(...latitudes)],
      { padding: { top: (covered?.top ?? 24) + 40, right: 48, bottom: (covered?.bottom ?? 0) + 40, left: 48 }, duration: 500 },
    );
  }, [longitude, latitude, unitLongitude, unitLatitude, line, covered?.top, covered?.bottom]);
  useEffect(showAgain, [recenter]);

  return (
    <StreetMap {...mapProps}>
      <Camera ref={camera} maxZoom={17} initialViewState={{ center: [longitude, latitude], zoom: 15 }} />
      {route && status === 'assigned' && (
        <GeoJSONSource id="route" data={{ type: 'Feature', geometry: route.line, properties: {} }}>
          <Layer id="route-edge" type="line" layout={roundLine} paint={{ 'line-color': '#FFFFFF', 'line-width': 7 }} />
          <Layer
            key={String(route.approximate)} // a changed layer would keep its dashes
            id={route.approximate ? 'route-estimate' : 'route-line'}
            type="line"
            layout={roundLine}
            paint={{ 'line-color': colors.blue, 'line-width': 4, ...(route.approximate && { 'line-dasharray': [1.5, 2] }) }}
          />
        </GeoJSONSource>
      )}
      <Marker id="incident" lngLat={[longitude, latitude]}>
        <View style={[styles.marker, { backgroundColor: colors.emergency }]} accessibilityLabel="Incident">
          <Icon name="location-on" size={18} color="#FFFFFF" />
        </View>
      </Marker>
      {unit && (
        <Marker id="unit" lngLat={unit}>
          <View style={styles.halo} accessibilityLabel="Unit">
            <View style={[styles.marker, { backgroundColor: colors.blue }]}><Icon name="directions-car" size={16} color="#FFFFFF" /></View>
            {unitLabel && <View style={styles.label}><Text type="small">{unitLabel}</Text></View>}
          </View>
        </Marker>
      )}
    </StreetMap>
  );
}

const styles = StyleSheet.create({
  marker: { width: 32, height: 32, borderRadius: 16, borderWidth: 2, borderColor: '#FFFFFF', alignItems: 'center', justifyContent: 'center' },
  halo: { width: 48, height: 48, borderRadius: 24, alignItems: 'center', justifyContent: 'center', backgroundColor: 'rgba(59,130,246,0.25)' },
  label: { position: 'absolute', top: 46, paddingHorizontal: 8, paddingVertical: 2, borderRadius: 99, borderWidth: 1, borderColor: colors.border, backgroundColor: colors.surface },
});
