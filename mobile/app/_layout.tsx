import MaterialIcons from '@expo/vector-icons/MaterialIcons';
import { useFonts } from 'expo-font';
import { Stack } from 'expo-router';
import * as SplashScreen from 'expo-splash-screen';
import { StatusBar } from 'expo-status-bar';
import { useEffect } from 'react';
import { SessionProvider, useSession } from '../src/session';
import { colors } from '../src/ui';

void SplashScreen.preventAutoHideAsync();

export default function RootLayout() {
  // The map pins are turned into pictures once, so the icons must be there before the first screen
  const [loaded, error] = useFonts(MaterialIcons.font);
  const ready = loaded || error !== null;
  useEffect(() => {
    if (ready) SplashScreen.hide();
  }, [ready]);
  if (!ready) return null;

  return (
    <SessionProvider>
      <StatusBar style="dark" />
      <Screens />
    </SessionProvider>
  );
}

/** Each role only has its own screens. After a login or logout, the router opens the first one that is allowed. */
function Screens() {
  const role = useSession().session?.role;
  return (
    <Stack screenOptions={{ headerShown: false, contentStyle: { backgroundColor: colors.surfaceLow } }}>
      <Stack.Protected guard={!role}>
        <Stack.Screen name="login" options={{ animation: 'fade' }} />
      </Stack.Protected>
      <Stack.Protected guard={role === 'CITIZEN'}>
        <Stack.Screen name="(citizen)" options={{ animation: 'fade' }} />
      </Stack.Protected>
      <Stack.Protected guard={role === 'OPERATOR'}>
        <Stack.Screen name="operator" options={{ animation: 'fade' }} />
      </Stack.Protected>
    </Stack>
  );
}
