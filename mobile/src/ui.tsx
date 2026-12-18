import MaterialIcons from '@expo/vector-icons/MaterialIcons';
import type { ComponentProps, ReactNode } from 'react';
import { ActivityIndicator, Pressable, StyleSheet, Text as NativeText, View, type TextProps, type ViewProps } from 'react-native';
import { severityColors, severityContainers, severityLabels, type IncidentStatus, type Severity } from '@dispatch/shared';

// From stitch_emergency_incident_reporting_app/resq_map_design_system.md
export const colors = {
  navy: '#0F172A',
  navyLight: '#283044',
  surface: '#FFFFFF',
  surfaceLow: '#F8FAFC',
  surfaceMid: '#F1F0F8',
  border: '#E2E2E9',
  muted: '#45464D',
  emergency: '#DC2626',
  red: '#EF4444',
  redContainer: '#FFEDEB',
  onRed: '#68000A',
  amber: '#F59E0B',
  amberContainer: '#FFEEDE',
  onAmber: '#472A00',
  green: '#22C55E',
  greenContainer: '#C5FFC9',
  onGreen: '#003915',
  blue: '#3B82F6',
  blueContainer: '#EDF0FF',
  onBlue: '#002E6A',
};

const text = StyleSheet.create({
  headlineLarge: { fontFamily: 'RedHatText_700Bold', fontSize: 28, lineHeight: 34 },
  headline: { fontFamily: 'RedHatText_700Bold', fontSize: 22, lineHeight: 28 },
  title: { fontFamily: 'RedHatText_600SemiBold', fontSize: 18, lineHeight: 24 },
  subtitle: { fontFamily: 'RedHatText_600SemiBold', fontSize: 16, lineHeight: 22 },
  button: { fontFamily: 'RedHatText_600SemiBold', fontSize: 16, lineHeight: 20 },
  body: { fontFamily: 'InstrumentSans_400Regular', fontSize: 14, lineHeight: 20 },
  label: { fontFamily: 'InstrumentSans_600SemiBold', fontSize: 13, lineHeight: 18 },
  small: { fontFamily: 'InstrumentSans_500Medium', fontSize: 12, lineHeight: 16 },
  mono: { fontFamily: 'SplineSansMono_500Medium', fontSize: 12, lineHeight: 16 },
});

interface TextOptions extends TextProps {
  type?: keyof typeof text;
  color?: string;
}

export function Text({ type = 'body', color = colors.navy, style, ...props }: TextOptions) {
  return <NativeText maxFontSizeMultiplier={1.4} {...props} style={[text[type], { color }, style]} />;
}

export type IconName = ComponentProps<typeof MaterialIcons>['name'];

export function Icon({ name, size = 20, color = colors.muted }: { name: IconName; size?: number; color?: string }) {
  return <MaterialIcons name={name} size={size} color={color} importantForAccessibility="no" accessible={false} />;
}

interface ButtonProps {
  label: string;
  icon?: IconName;
  emergency?: boolean;
  light?: boolean;
  busy?: boolean;
  onPress(): void;
}

export function Button({ label, icon, emergency, light, busy = false, onPress }: ButtonProps) {
  const color = light ? colors.navy : '#FFFFFF';
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityState={{ busy, disabled: busy }}
      disabled={busy}
      onPress={onPress}
      style={({ pressed }) => [
        styles.button,
        { backgroundColor: emergency ? colors.emergency : pressed ? colors.navyLight : colors.navy },
        light && styles.light,
        pressed && styles.pressed,
        busy && styles.busy,
      ]}
    >
      {busy ? <ActivityIndicator color={color} /> : icon && <Icon name={icon} size={22} color={color} />}
      <Text type="button" color={color}>{label}</Text>
    </Pressable>
  );
}

interface IconButtonProps {
  icon: IconName;
  label: string;
  color?: string;
  onPress(): void;
  style?: ViewProps['style'];
}

export function IconButton({ icon, label, color = colors.navy, onPress, style }: IconButtonProps) {
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={label}
      onPress={onPress}
      style={({ pressed }) => [styles.iconButton, pressed && { backgroundColor: colors.surfaceMid }, style]}
    >
      <Icon name={icon} size={22} color={color} />
    </Pressable>
  );
}

interface BadgeProps {
  label: string;
  background: string;
  color: string;
  dot?: string;
  icon?: IconName;
}

export function Badge({ label, background, color, dot, icon }: BadgeProps) {
  return (
    <View style={[styles.badge, { backgroundColor: background }]}>
      {dot && <View style={[styles.dot, { backgroundColor: dot }]} />}
      {icon && <Icon name={icon} size={14} color={color} />}
      <Text type="small" color={color}>{label}</Text>
    </View>
  );
}

export function SeverityBadge({ severity }: { severity: Severity }) {
  return (
    <Badge
      label={`Level ${severity} • ${severityLabels[severity]}`}
      background={severityContainers[severity]}
      color={severityColors[severity].text}
    />
  );
}

export function StatusBadge({ status }: { status: IncidentStatus }) {
  switch (status) {
    case 'pending': return <Badge label="Waiting" dot={colors.amber} background={colors.amberContainer} color={colors.onAmber} />;
    case 'assigned': return <Badge label="Assigned" dot={colors.blue} background={colors.blueContainer} color={colors.onBlue} />;
    case 'arrived': return <Badge label="Arrived" icon="where-to-vote" background={colors.blueContainer} color={colors.onBlue} />;
    case 'resolved': return <Badge label="Resolved" dot={colors.green} background={colors.greenContainer} color={colors.onGreen} />;
  }
}

export function Message({ kind, children }: { kind: 'error' | 'warning'; children: ReactNode }) {
  const error = kind === 'error';
  const color = error ? colors.onRed : colors.onAmber;
  return (
    <View
      accessibilityRole="alert"
      accessibilityLiveRegion="polite"
      style={[styles.message, { backgroundColor: error ? colors.redContainer : colors.amberContainer }]}
    >
      <Icon name={error ? 'error-outline' : 'sync-problem'} color={color} />
      <Text type="label" color={color} style={styles.messageText}>{children}</Text>
    </View>
  );
}

const styles = StyleSheet.create({
  button: { minHeight: 54, paddingHorizontal: 24, borderRadius: 12, flexDirection: 'row', alignItems: 'center', justifyContent: 'center', gap: 8 },
  light: { borderWidth: 1, borderColor: colors.border, backgroundColor: colors.surface },
  pressed: { transform: [{ scale: 0.98 }] },
  busy: { opacity: 0.7 },
  iconButton: { width: 48, height: 48, borderRadius: 24, alignItems: 'center', justifyContent: 'center', backgroundColor: colors.surface },
  badge: { flexDirection: 'row', alignItems: 'center', gap: 5, paddingHorizontal: 8, paddingVertical: 4, borderRadius: 99 },
  dot: { width: 8, height: 8, borderRadius: 4 },
  message: { flexDirection: 'row', alignItems: 'center', gap: 8, paddingHorizontal: 12, paddingVertical: 8, borderRadius: 12 },
  messageText: { flex: 1 },
});
