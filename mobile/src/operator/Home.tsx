import { Camera, Marker } from '@maplibre/maplibre-react-native';
import { Pressable, StyleSheet, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { CITY_CENTER, CITY_ZOOM } from '@dispatch/shared';
import { duty, useDuty } from '.';
import { useSession, useUser } from '../session';
import { StreetMap, useMapCamera } from '../StreetMap';
import { Badge, colors, Icon, IconButton, Message, Text, type IconName } from '../ui';
import { useGps } from '../useGps';
import { LocationWarning } from './LocationWarning';
import { useAction } from './useAction';

/** On or off duty, waiting for a mission. */
export function Home() {
  const insets = useSafeAreaInsets();
  const { signOut } = useSession();
  const { fullName } = useUser();
  const { unit, live, position, sharing } = useDuty();
  const { busy, error, setError, run } = useAction();
  const onDuty = unit !== null && unit.status !== 'OFF_DUTY';
  const gps = useGps(unit?.status === 'OFF_DUTY'); // on duty, the shared position is shown
  const place: [number, number] | null = onDuty ? position && [position.longitude, position.latitude] : gps.position;

  const { camera, mapProps, recenter } = useMapCamera((view) => {
    if (place) view.easeTo({ center: place, zoom: 15, duration: 500 });
  }, [place?.[0], place?.[1]]);

  function goOnDuty() {
    if (gps.position) {
      const [longitude, latitude] = gps.position;
      return void run(() => duty.goOnDuty({ longitude, latitude }));
    }
    if (gps.status === 'searching') return setError('Still looking for your location. Please try again in a moment.');
    setError(gps.status === 'denied' ? 'Allow the location to go on duty.' : 'Turn on the location of this phone to go on duty.');
    void gps.retry();
  }

  return (
    <View style={styles.screen}>
      <View style={StyleSheet.absoluteFill}>
        <StreetMap {...mapProps}>
          <Camera ref={camera} initialViewState={{ center: place ?? CITY_CENTER, zoom: place ? 15 : CITY_ZOOM }} />
          {place && (
            <Marker id="me" lngLat={place}>
              <View style={styles.me} accessibilityLabel="Your location">
                <View style={styles.halo}>
                  <View style={[styles.marker, !onDuty && styles.markerOff]}><Icon name="navigation" size={18} color="#FFFFFF" /></View>
                </View>
                <View style={styles.markerLabel}><Text type="small">You{unit && ` • ${unit.callsign}`}</Text></View>
              </View>
            </Marker>
          )}
        </StreetMap>
      </View>

      <View style={[styles.top, { paddingTop: insets.top + 12 }]} pointerEvents="box-none">
        <View style={styles.duty} accessibilityRole="radiogroup" accessibilityLabel="Duty status">
          <DutyButton
            label="On Duty"
            icon="check-circle"
            selected={onDuty}
            background={colors.green}
            color={colors.onGreen}
            disabled={!unit || busy}
            onPress={goOnDuty}
          />
          <DutyButton
            label="Off Duty"
            icon="pause-circle-filled"
            selected={unit !== null && !onDuty}
            background={colors.navy}
            color="#FFFFFF"
            disabled={!unit || busy}
            onPress={() => void run(duty.goOffDuty)}
          />
        </View>
        {!live && <Message kind="warning">{unit ? 'No connection. Reconnecting…' : 'Connecting to the server…'}</Message>}
        {onDuty && sharing === 'failed' && <LocationWarning />}
        {error && <Message kind="error">{error}</Message>}
      </View>

      <View style={styles.bottom} pointerEvents="box-none">
        <IconButton
          icon="my-location"
          label="Show my location"
          color={colors.blue}
          style={styles.recenter}
          onPress={() => {
            recenter();
            if (!place && !onDuty) void gps.retry();
          }}
        />
        <View style={[styles.card, { paddingBottom: 16 + insets.bottom }]}>
          <View style={styles.row}>
            <Icon name={onDuty ? 'radar' : 'bedtime'} size={24} color={onDuty ? colors.blue : colors.muted} />
            <Text type="title" accessibilityRole="header" style={styles.grow}>{onDuty ? 'Waiting for assignment' : 'You are off duty'}</Text>
            {onDuty ? (
              <Badge label="Available" background={colors.greenContainer} color={colors.onGreen} />
            ) : (
              <IconButton icon="logout" label="Log out" onPress={() => signOut()} style={styles.logout} />
            )}
          </View>
          <View style={styles.details}>
            <View style={styles.row}>
              <Icon name={sharing === 'on' ? 'sensors' : 'sensors-off'} size={16} color={sharing === 'on' ? colors.blue : colors.muted} />
              <Text type="small" color={colors.muted}>
                {sharing === 'on' ? 'Sharing location every 3 seconds' : sharing === 'searching' ? 'Looking for your location…' : 'Not sharing your location'}
              </Text>
            </View>
            <View style={styles.between}>
              <Text type="label">{fullName}</Text>
              <View style={styles.completed}>
                <Icon name="check-circle" size={16} color={colors.green} />
                <Text type="small" color={colors.muted}>{unit?.completedToday ?? 0} completed today</Text>
              </View>
            </View>
          </View>
        </View>
      </View>
    </View>
  );
}

interface DutyButtonProps {
  label: string;
  icon: IconName;
  selected: boolean;
  background: string;
  color: string;
  disabled: boolean;
  onPress(): void;
}

function DutyButton({ label, icon, selected, background, color, disabled, onPress }: DutyButtonProps) {
  const foreground = selected ? color : colors.muted;
  return (
    <Pressable
      accessibilityRole="radio"
      accessibilityState={{ checked: selected, disabled }}
      disabled={disabled || selected}
      onPress={onPress}
      style={({ pressed }) => [
        styles.dutyButton,
        { backgroundColor: selected ? background : pressed ? colors.border : colors.surfaceLow },
        disabled && styles.disabled,
      ]}
    >
      <Icon name={icon} size={22} color={foreground} />
      <Text type="button" color={foreground}>{label}</Text>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, justifyContent: 'space-between' },
  top: { paddingHorizontal: 16, gap: 8 },
  duty: { flexDirection: 'row', gap: 6, padding: 6, borderRadius: 18, borderWidth: 1, borderColor: colors.border, backgroundColor: colors.surface, elevation: 4 },
  dutyButton: { flex: 1, minHeight: 56, flexDirection: 'row', alignItems: 'center', justifyContent: 'center', gap: 8, borderRadius: 12 },
  disabled: { opacity: 0.6 },
  bottom: { gap: 12 },
  recenter: { alignSelf: 'flex-end', marginRight: 16, borderWidth: 1, borderColor: colors.border, elevation: 4 },
  card: { padding: 16, gap: 12, borderTopLeftRadius: 24, borderTopRightRadius: 24, borderTopWidth: 1, borderColor: colors.border, backgroundColor: colors.surface },
  row: { flexDirection: 'row', alignItems: 'center', gap: 8, minHeight: 20 },
  between: { flexDirection: 'row', flexWrap: 'wrap', alignItems: 'center', justifyContent: 'space-between', gap: 8 },
  grow: { flex: 1 },
  logout: { backgroundColor: colors.surfaceLow },
  details: { padding: 12, gap: 8, borderRadius: 12, backgroundColor: colors.surfaceLow },
  completed: { flexDirection: 'row', alignItems: 'center', gap: 4 },
  // As much above the marker as below it, so that the marker itself is on the position
  me: { width: 140, alignItems: 'center', gap: 2, paddingTop: 24 },
  halo: { width: 56, height: 56, borderRadius: 28, alignItems: 'center', justifyContent: 'center', backgroundColor: 'rgba(59,130,246,0.25)' },
  marker: { width: 36, height: 36, borderRadius: 18, borderWidth: 2, borderColor: '#FFFFFF', alignItems: 'center', justifyContent: 'center', backgroundColor: colors.blue },
  markerOff: { backgroundColor: colors.muted },
  markerLabel: { height: 22, justifyContent: 'center', paddingHorizontal: 8, borderRadius: 99, borderWidth: 1, borderColor: colors.border, backgroundColor: colors.surface },
});
