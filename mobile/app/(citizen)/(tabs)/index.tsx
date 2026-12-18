import { Camera, Marker, ViewAnnotation, type CameraRef } from '@maplibre/maplibre-react-native';
import { router, useIsFocused } from 'expo-router';
import { useEffect, useRef, useState } from 'react';
import { KeyboardAvoidingView, Pressable, ScrollView, StyleSheet, TextInput, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { ApiError, CITY_CENTER, CITY_ZOOM, severityColors, severityContainers, severityLabels, type Severity } from '@dispatch/shared';
import { useCitizen } from '../../../src/citizen';
import { EmergencyIcon } from '../../../src/EmergencyIcon';
import { coordinates } from '../../../src/format';
import { SESSION_ENDED, useSession, useUser } from '../../../src/session';
import { StreetMap } from '../../../src/StreetMap';
import { Badge, Button, colors, Icon, IconButton, Message, SeverityBadge, Text } from '../../../src/ui';
import { useGps, type GpsStatus } from '../../../src/useGps';

interface Draft {
  severity: Severity;
  description: string;
  pin: [number, number] | null; // [longitude, latitude], null while the pin follows the phone
}

const emptyDraft: Draft = { severity: 3, description: '', pin: null };
// Outside the screen, so the text survives when the session ends while sending
const savedDrafts = new Map<number, Draft>();

export default function Report() {
  const insets = useSafeAreaInsets();
  const { api, signOut } = useSession();
  const { userId } = useUser();
  const { addReport } = useCitizen();
  const gps = useGps(useIsFocused());
  const camera = useRef<CameraRef>(null);

  const [draft, setDraft] = useState(() => savedDrafts.get(userId) ?? emptyDraft);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => void savedDrafts.set(userId, draft), [userId, draft]);

  const change = (changes: Partial<Draft>) => {
    setError(null);
    setDraft((current) => ({ ...current, ...changes }));
  };
  const place = draft.pin ?? gps.position; // null: nobody has said where it is yet
  const following = draft.pin === null && gps.position !== null;

  // Once: show the phone's surroundings. After that the citizen moves the map
  const centred = useRef(false);
  const [longitude, latitude] = gps.position ?? [];
  useEffect(() => {
    if (centred.current || draft.pin || longitude === undefined || latitude === undefined) return;
    centred.current = true;
    camera.current?.easeTo({ center: [longitude, latitude], zoom: 16, duration: 600 });
  }, [longitude, latitude, draft.pin]);

  function recenter() {
    if (gps.position) {
      change({ pin: null });
      camera.current?.easeTo({ center: gps.position, zoom: 16, duration: 400 });
    } else {
      void gps.retry();
    }
  }

  async function send() {
    if (!place) return setError('Tap the map, or hold and drag the pin, to show where the emergency is.');
    if (!draft.description.trim()) return setError('Describe what is happening.');
    setBusy(true);
    setError(null);
    try {
      const incident = await api.report({
        longitude: place[0],
        latitude: place[1],
        severity: draft.severity,
        description: draft.description.trim(),
      });
      addReport(incident);
      setDraft(emptyDraft);
      router.push({ pathname: '/incident/[id]', params: { id: String(incident.id) } });
    } catch (failure) {
      if (!(failure instanceof ApiError)) throw failure;
      if (failure.status === 401) signOut(SESSION_ENDED);
      else if (failure.status === 0) setError('No answer from the server. Check My Reports before sending again.');
      else setError(Object.values(failure.fields)[0] ?? failure.message);
    } finally {
      setBusy(false);
    }
  }

  return (
    <KeyboardAvoidingView behavior="padding" style={styles.screen}>
      <View style={styles.map}>
        <StreetMap onPress={(event) => change({ pin: event.nativeEvent.lngLat })}>
          <Camera ref={camera} initialViewState={{ center: draft.pin ?? CITY_CENTER, zoom: draft.pin ? 16 : CITY_ZOOM }} />
          {gps.position && (
            <Marker id="gps" lngLat={gps.position}>
              <View style={styles.gpsHalo}><View style={styles.gpsDot} /></View>
            </Marker>
          )}
          <ViewAnnotation
            id="pin"
            lngLat={place ?? CITY_CENTER}
            anchor="bottom"
            draggable
            onDragEnd={(event) => change({ pin: event.nativeEvent.lngLat })}
          >
            <View style={styles.pin} collapsable={false}>
              <View style={styles.pinLabel}>
                <Icon name="drag-indicator" size={14} color="#FFFFFF" />
                <Text type="small" color="#FFFFFF">Hold to drag</Text>
              </View>
              <View style={styles.pinHead}><Icon name="location-on" size={22} color="#FFFFFF" /></View>
              <View style={styles.pinTip} />
            </View>
          </ViewAnnotation>
        </StreetMap>
        <View style={[styles.chips, { top: insets.top + 12 }]} pointerEvents="box-none">
          <View style={styles.brand}>
            <EmergencyIcon size={16} />
            <Text type="label" color="#FFFFFF">Rapid Response</Text>
          </View>
          <GpsChip status={gps.status} />
        </View>
        <IconButton icon="my-location" label="Use my current location" color={colors.blue} onPress={recenter} style={styles.recenter} />
      </View>

      <ScrollView style={styles.sheet} contentContainerStyle={styles.sheetContent} keyboardShouldPersistTaps="handled">
        <View style={styles.row}>
          <Text type="headline" accessibilityRole="header">Report Emergency</Text>
          <SeverityBadge severity={draft.severity} />
        </View>

        <View style={styles.group}>
          <Text type="label">Severity level (1 Low – 5 Critical)</Text>
          <View style={styles.severities} accessibilityRole="radiogroup">
            {([1, 2, 3, 4, 5] as const).map((severity) => (
              <SeverityButton key={severity} severity={severity} selected={severity === draft.severity} onPress={() => change({ severity })} />
            ))}
          </View>
        </View>

        <View style={styles.group}>
          <Text type="label">Short description</Text>
          <TextInput
            accessibilityLabel="Short description"
            multiline
            maxLength={500}
            value={draft.description}
            onChangeText={(description) => change({ description })}
            placeholder="What is happening? (e.g., medical aid, road hazard, fire)"
            placeholderTextColor={colors.muted}
            style={styles.description}
          />
        </View>

        <View style={[styles.row, styles.location]}>
          <Icon name={following ? 'my-location' : 'location-on'} color={place ? colors.blue : colors.amber} />
          <View style={styles.locationText}>
            <Text type="label">{following ? 'Using current location' : place ? 'Using the pin' : 'Place the pin on the map'}</Text>
            {place && <Text type="mono" color={colors.muted}>{coordinates(place[1], place[0])}</Text>}
          </View>
          {following && <Badge label="Live GPS" background={colors.blueContainer} color={colors.onBlue} />}
        </View>

        {error && <Message kind="error">{error}</Message>}
        <Button label="Report Emergency" icon="emergency-share" emergency busy={busy} onPress={() => void send()} />
      </ScrollView>
    </KeyboardAvoidingView>
  );
}

const gpsLabels: Record<GpsStatus, [label: string, dot: string]> = {
  ready: ['GPS Ready', colors.green],
  searching: ['Finding GPS…', colors.amber],
  denied: ['GPS not allowed', colors.red],
  off: ['GPS is off', colors.red],
};

function GpsChip({ status }: { status: GpsStatus }) {
  const [label, dot] = gpsLabels[status];
  return (
    <View style={styles.gpsChip} accessibilityLiveRegion="polite">
      <View style={[styles.gpsChipDot, { backgroundColor: dot }]} />
      <Text type="small">{label}</Text>
    </View>
  );
}

function SeverityButton({ severity, selected, onPress }: { severity: Severity; selected: boolean; onPress(): void }) {
  const { fill, text } = severityColors[severity];
  return (
    <View style={[styles.severityRing, selected && styles.severitySelected]}>
      <Pressable
        accessibilityRole="radio"
        accessibilityState={{ checked: selected }}
        accessibilityLabel={`Level ${severity}, ${severityLabels[severity]}`}
        onPress={onPress}
        style={({ pressed }) => [
          styles.severity,
          { backgroundColor: selected ? fill : severityContainers[severity], borderColor: fill },
          pressed && styles.severityPressed,
        ]}
      >
        <Text type="title" color={text}>{severity}</Text>
        <Text type="small" color={text} numberOfLines={1} maxFontSizeMultiplier={1}>{severityLabels[severity]}</Text>
      </Pressable>
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.surface },
  map: { flex: 1, minHeight: 120 },
  chips: { position: 'absolute', left: 16, right: 16, flexDirection: 'row', justifyContent: 'space-between' },
  brand: { flexDirection: 'row', alignItems: 'center', gap: 8, paddingHorizontal: 12, paddingVertical: 8, borderRadius: 99, backgroundColor: colors.navy },
  gpsChip: { flexDirection: 'row', alignItems: 'center', gap: 6, paddingHorizontal: 12, paddingVertical: 8, borderRadius: 99, backgroundColor: colors.surface, borderWidth: 1, borderColor: colors.border },
  gpsChipDot: { width: 10, height: 10, borderRadius: 5 },
  recenter: { position: 'absolute', right: 16, bottom: 28, borderWidth: 1, borderColor: colors.border, elevation: 4 },
  gpsHalo: { width: 40, height: 40, borderRadius: 20, alignItems: 'center', justifyContent: 'center', backgroundColor: 'rgba(59,130,246,0.25)' },
  gpsDot: { width: 16, height: 16, borderRadius: 8, borderWidth: 2, borderColor: '#FFFFFF', backgroundColor: colors.blue },
  pin: { alignItems: 'center', width: 100 },
  pinLabel: { flexDirection: 'row', alignItems: 'center', gap: 2, marginBottom: 4, paddingHorizontal: 8, paddingVertical: 4, borderRadius: 99, backgroundColor: colors.navy },
  pinHead: { width: 40, height: 40, borderRadius: 20, borderWidth: 2, borderColor: '#FFFFFF', backgroundColor: colors.emergency, alignItems: 'center', justifyContent: 'center' },
  pinTip: { width: 4, height: 8, backgroundColor: colors.emergency },
  sheet: { flexGrow: 0, flexShrink: 1, marginTop: -16, borderTopLeftRadius: 24, borderTopRightRadius: 24, borderTopWidth: 1, borderColor: colors.border, backgroundColor: colors.surface },
  sheetContent: { padding: 16, gap: 12 },
  row: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: 8 },
  group: { gap: 4 },
  severities: { flexDirection: 'row', gap: 2 },
  severityRing: { flex: 1, padding: 2, borderWidth: 2, borderColor: 'transparent', borderRadius: 15 },
  severitySelected: { borderColor: colors.navy },
  severity: { minHeight: 54, borderWidth: 1, borderRadius: 11, alignItems: 'center', justifyContent: 'center' },
  severityPressed: { opacity: 0.8 },
  description: { minHeight: 58, maxHeight: 100, paddingHorizontal: 12, paddingVertical: 8, textAlignVertical: 'top', borderWidth: 1, borderColor: colors.border, borderRadius: 12, backgroundColor: colors.surfaceLow, fontFamily: 'InstrumentSans_400Regular', fontSize: 14, color: colors.navy },
  location: { flexWrap: 'nowrap', minHeight: 54, paddingHorizontal: 12, paddingVertical: 8, borderWidth: 1, borderColor: colors.border, borderRadius: 12, backgroundColor: colors.surfaceLow },
  locationText: { flex: 1 },
});
