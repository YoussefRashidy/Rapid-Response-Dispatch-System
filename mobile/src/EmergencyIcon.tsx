import { StyleSheet, View } from 'react-native';
import { colors } from './ui';

/** The six-armed emergency star of the logo. */
export function EmergencyIcon({ size = 32 }: { size?: number }) {
  return (
    <View style={{ width: size, height: size }}>
      {[0, 60, 120].map((angle) => (
        <View
          key={angle}
          style={[
            styles.arm,
            { width: size * 0.24, left: size * 0.38, borderRadius: size * 0.05, transform: [{ rotate: `${angle}deg` }] },
          ]}
        />
      ))}
    </View>
  );
}

const styles = StyleSheet.create({
  arm: { position: 'absolute', top: 0, bottom: 0, backgroundColor: colors.red },
});
