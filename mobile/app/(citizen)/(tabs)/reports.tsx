import { router } from 'expo-router';
import { useMemo } from 'react';
import { ActivityIndicator, FlatList, Pressable, StyleSheet, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import type { Incident } from '@dispatch/shared';
import { useCitizen } from '../../../src/citizen';
import { newestFirst } from '../../../src/citizenState';
import { clock } from '../../../src/format';
import { useSession } from '../../../src/session';
import { colors, Icon, IconButton, Message, SeverityBadge, StatusBadge, Text } from '../../../src/ui';

export default function MyReports() {
  const { reports, live } = useCitizen();
  const { signOut } = useSession();
  const list = useMemo(() => newestFirst(reports ?? new Map()), [reports]);

  return (
    <SafeAreaView edges={['top']} style={styles.screen}>
      <View style={styles.header}>
        <View style={styles.title}>
          <Text type="headline" accessibilityRole="header">My Reports</Text>
          <Text color={colors.muted}>
            {reports ? `${list.length} ${list.length === 1 ? 'report' : 'reports'}, active & past` : 'Track active & past reports'}
          </Text>
        </View>
        <IconButton icon="logout" label="Log out" onPress={() => signOut()} />
      </View>
      {!live && reports && <View style={styles.notice}><Message kind="warning">No connection. Trying again…</Message></View>}
      <FlatList
        data={list}
        keyExtractor={(incident) => String(incident.id)}
        renderItem={({ item }) => <ReportCard incident={item} />}
        contentContainerStyle={styles.list}
        ListEmptyComponent={
          <View style={styles.empty}>
            {!reports && <ActivityIndicator color={colors.navy} />}
            <Text color={colors.muted}>{reports ? 'You have not reported anything yet.' : 'Connecting to the server…'}</Text>
          </View>
        }
      />
    </SafeAreaView>
  );
}

function ReportCard({ incident }: { incident: Incident }) {
  return (
    <Pressable
      accessibilityRole="button"
      onPress={() => router.push({ pathname: '/incident/[id]', params: { id: String(incident.id) } })}
      style={({ pressed }) => [styles.card, pressed && styles.pressed]}
    >
      <View style={styles.row}>
        <StatusBadge status={incident.status} />
        <SeverityBadge severity={incident.severity} />
        <Text type="mono" color={colors.muted} style={styles.id}>#{incident.id}</Text>
      </View>
      <Text numberOfLines={3}>{incident.description}</Text>
      <View style={[styles.row, styles.footer]}>
        <Text type="small" color={colors.muted} style={styles.progress}>{clock(incident.createdAt)} • {progress(incident)}</Text>
        <Icon name="chevron-right" size={18} />
      </View>
    </Pressable>
  );
}

function progress({ status, operator, resolvedAt }: Incident): string {
  const unit = operator?.callsign ?? 'Unit';
  switch (status) {
    case 'pending': return 'Looking for a unit';
    case 'assigned': return `${unit} on the way`;
    case 'arrived': return `${unit} on site`;
    case 'resolved': return resolvedAt ? `Resolved ${clock(resolvedAt)}` : 'Resolved';
  }
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.surface },
  header: { flexDirection: 'row', alignItems: 'center', padding: 16, borderBottomWidth: 1, borderBottomColor: colors.border },
  title: { flex: 1 },
  notice: { paddingHorizontal: 16, paddingTop: 12 },
  list: { padding: 16, gap: 12 },
  empty: { paddingVertical: 48, gap: 12, alignItems: 'center' },
  card: { padding: 16, gap: 8, borderRadius: 16, borderWidth: 1, borderColor: colors.border, backgroundColor: colors.surface },
  pressed: { backgroundColor: colors.surfaceLow },
  row: { flexDirection: 'row', alignItems: 'center', flexWrap: 'wrap', gap: 8 },
  id: { marginLeft: 'auto' },
  footer: { paddingTop: 6, borderTopWidth: 1, borderTopColor: colors.border, flexWrap: 'nowrap' },
  progress: { flex: 1 },
});
