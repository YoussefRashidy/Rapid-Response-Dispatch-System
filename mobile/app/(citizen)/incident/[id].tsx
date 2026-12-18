import { router, useLocalSearchParams } from 'expo-router';
import { ScrollView, StyleSheet, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import type { Incident } from '@dispatch/shared';
import { useCitizen } from '../../../src/citizen';
import { clock, distance, eta } from '../../../src/format';
import { TrackingMap } from '../../../src/TrackingMap';
import { Badge, colors, Icon, IconButton, Message, SeverityBadge, Text, type IconName } from '../../../src/ui';
import { useRoute } from '../../../src/useRoute';

export default function IncidentStatus() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const { reports, live } = useCitizen();
  const incident = reports?.get(Number(id));
  const route = useRoute(incident?.status === 'assigned' && live ? incident.id : null);

  return (
    <SafeAreaView style={styles.screen}>
      <View style={styles.header}>
        <IconButton
          icon="arrow-back"
          label="Back"
          onPress={() => (router.canGoBack() ? router.back() : router.replace('/reports'))}
          style={styles.back}
        />
        <View style={styles.title}>
          <Text type="title" accessibilityRole="header">Incident Status</Text>
          <Text type="mono" color={colors.muted}>#{id}</Text>
        </View>
        {live && incident && incident.status !== 'resolved' && (
          <Badge label="Live" dot={colors.green} background={colors.greenContainer} color={colors.onGreen} />
        )}
      </View>
      <ScrollView contentContainerStyle={styles.content}>
        {!live && <Message kind="warning">{reports ? 'No connection. This may be out of date.' : 'Connecting to the server…'}</Message>}
        {reports && !incident && <Text>This report was not found.</Text>}
        {incident && (
          <>
            <Timeline incident={incident} />
            <View style={styles.map}>
              <TrackingMap incident={incident} route={route} />
              <View style={styles.eta} accessibilityLiveRegion="polite">
                <Icon name="schedule" size={16} color={colors.blue} />
                <Text type="label">{summary(incident, route && `${eta(route)} • ${distance(route.distanceMeters)}`)}</Text>
              </View>
            </View>
            <View style={styles.card}>
              <View style={styles.row}>
                <SeverityBadge severity={incident.severity} />
                <Text type="small" color={colors.muted}>Reported {clock(incident.createdAt)}</Text>
              </View>
              <Text>{incident.description}</Text>
            </View>
          </>
        )}
      </ScrollView>
    </SafeAreaView>
  );
}

function summary(incident: Incident, arrival: string | null): string {
  switch (incident.status) {
    case 'pending': return 'Looking for a unit';
    case 'assigned': return arrival ?? 'Unit on the way';
    case 'arrived': return 'Unit on site';
    case 'resolved': return 'Resolved';
  }
}

interface Step {
  label: string;
  icon: IconName;
  at: string | null;
  detail?: string;
}

function Timeline({ incident }: { incident: Incident }) {
  const { operator, status } = incident;
  const unit = operator ? `${operator.fullName} • ${operator.callsign}` : undefined;
  const steps: Step[] = [
    { label: 'Reported', icon: 'campaign', at: incident.createdAt, detail: 'Looking for the nearest unit' },
    { label: 'Operator Assigned', icon: 'directions-car', at: incident.assignedAt, detail: unit && `${unit} is on the way` },
    { label: 'Operator Arrived', icon: 'where-to-vote', at: incident.arrivedAt, detail: unit && `${unit} is on site` },
    { label: 'Resolved', icon: 'task-alt', at: incident.resolvedAt },
  ];
  const current = ['pending', 'assigned', 'arrived', 'resolved'].indexOf(status);

  return (
    <View style={styles.card}>
      <View style={styles.row}>
        <Text type="subtitle">Response Timeline</Text>
        <Badge label={`Step ${current + 1} of 4`} background={colors.blueContainer} color={colors.onBlue} />
      </View>
      <View>
        {steps.map((step, index) => {
          const done = index < current || status === 'resolved';
          const now = index === current && !done;
          const last = index === steps.length - 1;
          return (
            <View key={step.label} style={styles.step} accessible accessibilityState={{ selected: now }}>
              <View style={styles.rail}>
                <View style={[styles.stepIcon, done && styles.stepDone, now && styles.stepNow]}>
                  <Icon name={done ? 'check' : step.icon} size={16} color={done ? colors.onGreen : now ? '#FFFFFF' : colors.muted} />
                </View>
                {!last && <View style={[styles.line, index < current && styles.lineDone]} />}
              </View>
              <View style={[styles.stepBody, now && styles.stepBodyNow]}>
                <View style={styles.stepText}>
                  <Text type={done || now ? 'label' : 'body'} color={now ? colors.onBlue : done ? colors.navy : colors.muted}>{step.label}</Text>
                  {now && step.detail && <Text type="small" color={colors.onBlue}>{step.detail}</Text>}
                </View>
                <Text type={step.at ? 'mono' : 'small'} color={colors.muted}>{step.at ? clock(step.at) : 'Pending'}</Text>
              </View>
            </View>
          );
        })}
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.surface },
  header: { flexDirection: 'row', alignItems: 'center', gap: 8, paddingHorizontal: 16, paddingVertical: 8, borderBottomWidth: 1, borderBottomColor: colors.border },
  back: { backgroundColor: colors.surfaceLow },
  title: { flex: 1 },
  content: { padding: 16, gap: 12 },
  card: { padding: 16, gap: 12, borderRadius: 20, borderWidth: 1, borderColor: colors.border, backgroundColor: colors.surface },
  row: { flexDirection: 'row', flexWrap: 'wrap', alignItems: 'center', justifyContent: 'space-between', gap: 8 },
  step: { flexDirection: 'row', gap: 12 },
  rail: { alignItems: 'center', width: 32 },
  stepIcon: { width: 30, height: 30, borderRadius: 15, alignItems: 'center', justifyContent: 'center', borderWidth: 1, borderColor: colors.border, backgroundColor: colors.surfaceMid },
  stepDone: { backgroundColor: colors.greenContainer, borderColor: colors.greenContainer },
  stepNow: { backgroundColor: colors.blue, borderColor: colors.blue },
  line: { flex: 1, width: 2, minHeight: 18, marginVertical: 2, backgroundColor: colors.border },
  lineDone: { backgroundColor: colors.blue },
  stepBody: { flex: 1, minHeight: 32, marginBottom: 8, flexDirection: 'row', alignItems: 'center', gap: 8 },
  stepBodyNow: { paddingHorizontal: 12, paddingVertical: 8, borderRadius: 12, borderWidth: 1, borderColor: 'rgba(59,130,246,0.3)', backgroundColor: colors.blueContainer },
  stepText: { flex: 1 },
  map: { height: 240, borderRadius: 20, borderWidth: 1, borderColor: colors.border, overflow: 'hidden' },
  eta: { position: 'absolute', top: 8, left: 8, flexDirection: 'row', alignItems: 'center', gap: 6, paddingHorizontal: 12, paddingVertical: 6, borderRadius: 99, borderWidth: 1, borderColor: colors.border, backgroundColor: colors.surface },
});
