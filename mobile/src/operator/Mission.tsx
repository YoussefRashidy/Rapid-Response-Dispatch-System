import { useEffect, useState } from 'react';
import { StyleSheet, Vibration, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import type { Incident } from '@dispatch/shared';
import { duty, useDuty } from '.';
import { distance, minutes } from '../format';
import { TrackingMap } from '../TrackingMap';
import { Badge, Button, colors, Icon, IconButton, Message, SeverityBadge, Text, type IconName } from '../ui';
import { useRoute } from '../useRoute';
import { LocationWarning } from './LocationWarning';
import { useAction } from './useAction';

const SAME_BUTTON_PAUSE_MS = 1_200;

/** The way to the incident, and one button: Mark Arrived, then Mark Resolved. */
export function Mission({ mission }: { mission: Incident }) {
  const insets = useSafeAreaInsets();
  const { unit, live, position, sharing } = useDuty();
  const { busy, error, run } = useAction();
  const [recenter, setRecenter] = useState(0);
  const [covered, setCovered] = useState({ top: 0, bottom: 0 });
  const arrived = mission.status === 'arrived';
  const route = useRoute(arrived || !live ? null : mission.id);

  useEffect(() => {
    if (!arrived) Vibration.vibrate([0, 400, 200, 400]);
  }, []);

  // The phone knows its own position earlier than the server
  const operator = mission.operator && { ...mission.operator, ...position };

  function next() {
    void run(async () => {
      if (arrived) return duty.resolve();
      await duty.arrive();
      // Both steps use the same button, so a double tap must not resolve the incident
      await new Promise((resolve) => setTimeout(resolve, SAME_BUTTON_PAUSE_MS));
    });
  }

  return (
    <View style={styles.screen}>
      <View style={StyleSheet.absoluteFill}>
        <TrackingMap incident={{ ...mission, operator }} route={route} unitLabel="You" covered={covered} recenter={recenter} />
      </View>

      <View
        style={[styles.top, { paddingTop: insets.top + 12 }]}
        pointerEvents="box-none"
        onLayout={({ nativeEvent: { layout } }) => setCovered((now) => ({ ...now, top: layout.height }))}
      >
        {!arrived && (
          <View style={styles.banner} accessibilityRole="alert" accessibilityLiveRegion="assertive">
            <Icon name="notifications-active" size={18} color={colors.onBlue} />
            <Text type="label" color={colors.onBlue} style={styles.grow}>New assignment</Text>
            <Badge label="Auto-assigned" background={colors.surface} color={colors.onBlue} />
          </View>
        )}
        <View style={styles.card}>
          <View style={styles.between}>
            <SeverityBadge severity={mission.severity} />
            <Text type="mono" color={colors.muted}>#{mission.id}</Text>
          </View>
          <Text type="subtitle" numberOfLines={4}>{mission.description}</Text>
          {!arrived && (
            <View style={styles.metrics}>
              <Metric icon="route" label="Distance" value={route ? distance(route.distanceMeters) : '–'} />
              <Metric icon="schedule" label="ETA" value={route ? minutes(route) : '–'} />
            </View>
          )}
        </View>
        {!live && <Message kind="warning">No connection. Reconnecting…</Message>}
        {sharing === 'failed' && <LocationWarning />}
      </View>

      <View
        style={[styles.bottom, { paddingBottom: 16 + insets.bottom }]}
        pointerEvents="box-none"
        onLayout={({ nativeEvent: { layout } }) => setCovered((now) => ({ ...now, bottom: layout.height }))}
      >
        <IconButton
          icon="my-location"
          label="Show the route"
          color={colors.blue}
          style={styles.recenter}
          onPress={() => setRecenter((count) => count + 1)}
        />
        {error && <Message kind="error">{error}</Message>}
        <Button
          label={arrived ? 'Mark Resolved' : 'Mark Arrived'}
          icon={arrived ? 'task-alt' : 'where-to-vote'}
          busy={busy}
          onPress={next}
        />
        {unit && <OffDuty pending={unit.pendingOffDuty} />}
      </View>
    </View>
  );
}

/** A busy operator can only go off duty after the mission, and the server does not take it back. */
function OffDuty({ pending }: { pending: boolean }) {
  const { busy, error, run } = useAction();
  if (pending) {
    return (
      <View style={styles.pending}>
        <Badge label="Off duty after this mission" icon="bedtime" background={colors.surface} color={colors.navy} />
      </View>
    );
  }
  return (
    <>
      {error && <Message kind="error">{error}</Message>}
      <Button label="Off duty after this mission" icon="bedtime" light busy={busy} onPress={() => void run(duty.goOffDuty)} />
    </>
  );
}

function Metric({ icon, label, value }: { icon: IconName; label: string; value: string }) {
  return (
    <View style={styles.metric} accessible>
      <Icon name={icon} color={colors.blue} />
      <View>
        <Text type="small" color={colors.muted}>{label}</Text>
        <Text type="subtitle">{value}</Text>
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, justifyContent: 'space-between' },
  top: { paddingHorizontal: 16, gap: 8 },
  banner: { flexDirection: 'row', alignItems: 'center', gap: 8, paddingHorizontal: 12, paddingVertical: 8, borderRadius: 12, borderWidth: 1, borderColor: 'rgba(59,130,246,0.3)', backgroundColor: colors.blueContainer },
  grow: { flex: 1 },
  card: { padding: 16, gap: 10, borderRadius: 20, borderWidth: 1, borderColor: colors.border, backgroundColor: colors.surface, elevation: 4 },
  between: { flexDirection: 'row', flexWrap: 'wrap', alignItems: 'center', justifyContent: 'space-between', gap: 8 },
  metrics: { flexDirection: 'row', gap: 8 },
  metric: { flex: 1, flexDirection: 'row', alignItems: 'center', gap: 8, padding: 10, borderRadius: 12, backgroundColor: colors.surfaceLow },
  bottom: { paddingHorizontal: 16, gap: 8 },
  recenter: { alignSelf: 'flex-end', borderWidth: 1, borderColor: colors.border, elevation: 4 },
  pending: { alignItems: 'center' },
});
