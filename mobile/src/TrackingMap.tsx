import { Camera, GeoJSONSource, Layer, Marker, type CameraRef } from '@maplibre/maplibre-react-native';
import { useEffect, useRef } from 'react';
import { StyleSheet, View } from 'react-native';
import type { Incident, Route } from '@dispatch/shared';
import { StreetMap } from './StreetMap';
import { colors, Icon } from './ui';

const roundLine = { 'line-cap': 'round', 'line-join': 'round' } as const;

/** The incident, and the unit on its way to it. */
export function TrackingMap({ incident, route }: { incident: Incident; route: Route | null }) {
  const camera = useRef<CameraRef>(null);
  const moved = useRef(false); // after the citizen moves the map, it stays where they put it
  const { longitude, latitude, operator, status } = incident;
  const unit: [number, number] | null =
    operator && operator.longitude !== null && operator.latitude !== null && status !== 'resolved'
      ? [operator.longitude, operator.latitude]
      : null;
  const [unitLongitude, unitLatitude] = unit ?? [];

  function showBoth() {
    if (moved.current || unitLongitude === undefined || unitLatitude === undefined) return;
    camera.current?.fitBounds(
      [
        Math.min(longitude, unitLongitude),
        Math.min(latitude, unitLatitude),
        Math.max(longitude, unitLongitude),
        Math.max(latitude, unitLatitude),
      ],
      { padding: { top: 64, right: 48, bottom: 40, left: 48 }, duration: 500 },
    );
  }
  useEffect(showBoth, [longitude, latitude, unitLongitude, unitLatitude]);

  return (
    <StreetMap
      onDidFinishLoadingMap={showBoth}
      onRegionWillChange={(event) => {
        if (event.nativeEvent.userInteraction) moved.current = true;
      }}
    >
      <Camera ref={camera} maxZoom={17} initialViewState={{ center: [longitude, latitude], zoom: 15 }} />
      {route && status === 'assigned' && (
        <GeoJSONSource id="route" data={{ type: 'Feature', geometry: route.line, properties: {} }}>
          <Layer id="route-edge" type="line" layout={roundLine} paint={{ 'line-color': '#FFFFFF', 'line-width': 7 }} />
          <Layer
            id="route-line"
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
          </View>
        </Marker>
      )}
    </StreetMap>
  );
}

const styles = StyleSheet.create({
  marker: { width: 32, height: 32, borderRadius: 16, borderWidth: 2, borderColor: '#FFFFFF', alignItems: 'center', justifyContent: 'center' },
  halo: { width: 48, height: 48, borderRadius: 24, alignItems: 'center', justifyContent: 'center', backgroundColor: 'rgba(59,130,246,0.25)' },
});
