import { Stack } from 'expo-router';
import { CitizenProvider } from '../../src/citizen';
import { colors } from '../../src/ui';

export const unstable_settings = { anchor: '(tabs)' };

export default function CitizenLayout() {
  return (
    <CitizenProvider>
      <Stack screenOptions={{ headerShown: false, contentStyle: { backgroundColor: colors.surface } }} />
    </CitizenProvider>
  );
}
